-- scripts/generator/belt_tiers.lua
-- The tier of belts each place of a recipe on belts is drawn with, for the policy of the belts (see .agents/belt-tiers-plan.md). The plan is made with every
-- belt at the blueprint's tier; this asks the policy, for each belt a column draws that may have a tier of its own (its output belt, which is the input belt of
-- the column after it, and the input belts of a column fed raw items), among the tiers that carry what the plan puts on it, and plans again with the inserter
-- rates of the belts as they are drawn. The input band has its own chooser (`band_chooser`). Only the plain recipe on belts is refined (the kinds that use
-- its plan for a part of theirs find its belts by the blueprint's names). Part of the generator (scripts/generator.lua).

local accounting = require("scripts.generator.accounting")
local band_flows = require("scripts.band_flows")
local game_data = require("scripts.generator.game_data")
local planner = require("scripts.planner")
local policies = require("scripts.generator.policies")
local stage_feeds = require("scripts.generator.stage_feeds")

local belt_tiers = {}

-- How many times the plan is made again: a tier that the new plan does not fit is dropped each time, so a few passes always end.
local MAX_PASSES = 6

-- A lane that is exactly full can add up to a hair more than it carries; that is not over.
local EPSILON = 1e-9

-- How much fuel a step takes a minute, from its `demand` (see `accounting.raw_amounts`); a step that burns none takes none.
---@param planned bpgen.PlannedStage
---@return number
local function fuel_of(planned)
  local total = 0
  for _, entry in ipairs(planned.demand or {}) do
    total = total + (entry.is_fuel and entry.amount or 0)
  end
  return total
end

-- Whether a step's output belt may have a tier of its own. Not the belt of a step made apart (plants), nor one that keeps a product in chests.
---@param planned bpgen.PlannedStage
---@return boolean
local function may_have_tier(planned)
  local stage = planned.stage
  return not (planned.block or stage.plants or stage.output_item) and planned.plan.output_per_minute > 0
end

-- What the output belt of a step has to carry on its busiest lane: what the step makes, which is on one lane when it is all there is (the machines drop
-- on the far lane, or wind it onto both), and at least the fuel the step after it takes from the free lane of that belt, side-loaded at its head.
---@param planned bpgen.PlannedStage
---@param fuel number  the fuel the step that takes this one's product takes a minute from the same belt
---@return number
local function output_flow(planned, fuel)
  return math.max(planned.plan.output_per_minute, fuel)
end

-- The tier the policy gives a belt that carries `flow` a minute on its busiest lane, or nil for the blueprint's.
---@param job bpgen.Job
---@param flow number
---@param item string
---@param place string  "output" or "input": where the belt is
---@return bpgen.BeltTier|nil
local function tier_for(job, flow, item, place)
  local context = {recipe_name = job.root.recipe.name, rate_per_minute = job.rate_per_minute, item_name = item, place = place, expected_rate = flow}
  local tier = game_data.belt_tier_for(job, flow, context)
  return tier and tier.speed < job.belt_speed and tier or nil
end

-- What one input belt that brings in `feed` carries on its busiest lane; nil when there is no belt or it carries none of an item.
---@param feed bpgen.Feed|nil
---@return number|nil
local function lane_of_feed(feed)
  if feed == nil or #feed.items == 0 then
    return nil
  end
  return band_flows.of_items(feed.items)
end

-- The input belts of a step that a column draws itself, and the policy of the belts may give a tier: the first (a), the second of a step built wide (b), the
-- belt of fuel of a step built wide that eats what another step makes (fuel), and, for a step that takes from woven belts, belts a to d (see scripts/weave.lua).
local INPUT_BELTS = {"a", "b", "c", "d", "fuel"}
belt_tiers.INPUT_BELTS = INPUT_BELTS

-- How much of an item a step takes a minute from the belts that come to it: what the step that makes it makes (the most the belt carries), or what the step
-- takes itself of a raw item. Nil for anything else (a co-product of a step, whose amount the plan does not give here).
---@param planned bpgen.PlannedStage  with its `demand`
---@param item string
---@return number|nil
local function ingredient_flow(planned, item)
  for _, supplier in ipairs(planned.suppliers) do
    if supplier.stage.item == item then
      return supplier.plan.output_per_minute
    end
  end
  for _, entry in ipairs(planned.demand or {}) do
    if entry.name == item then
      return entry.amount
    end
  end
  return nil
end

-- What one belt that carries `items` carries on its busiest lane: the most of them (each on a lane, so none carries more than the larger), and nothing when one of
-- them is not known, which leaves that belt with the blueprint's tier.
---@param planned bpgen.PlannedStage  with its `demand`
---@param items string[]
---@return number|nil
local function flow_of_belt(planned, items)
  local most = 0
  for _, item in ipairs(items) do
    local flow = ingredient_flow(planned, item)
    if flow == nil then
      return nil
    end
    most = math.max(most, flow)
  end
  return most > 0 and most or nil
end

-- What each woven belt of a step carries on its busiest lane.
---@param planned bpgen.PlannedStage  with its `demand`
---@return table<string, number>
local function woven_flows(planned)
  local flows = {}
  for _, belt in ipairs({"a", "b", "c", "d"}) do
    flows[belt] = flow_of_belt(planned, planned.plan.belts[belt] or {})
  end
  return flows
end

-- What the input belts a step's column draws carry on their busiest lane: for a step that takes from woven belts, each of them; for a step fed raw items,
-- the first (a), and, for one built wide with a second belt, that (b); for a step built wide that eats what another step makes and burns fuel, the belt of its
-- fuel (all of it on one lane, which no belt carries more than). Nothing for another step that eats what other steps make, whose belts are theirs.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  with its `demand`
---@return table<string, number>|nil
local function input_flows(job, planned)
  if planned.block or planned.stage.raw_item then
    return nil
  end
  if planned.plan.belt_inserters then
    return woven_flows(planned)
  end
  if #planned.suppliers > 0 then
    local _, has_fuel_belt = stage_feeds.belts_of_wide(planned)
    local fuel = fuel_of(planned)
    return has_fuel_belt and fuel > 0 and {fuel = fuel} or nil
  end
  local feed, second = stage_feeds.feeds_of(planned, planner.lane_items_per_minute(job.belt_speed))
  return {a = lane_of_feed(feed), b = lane_of_feed(second)}
end

-- Forgets every tier chosen for the steps of a tree.
---@param stage bpgen.StageData
local function clear(stage)
  stage.belt_tier, stage.belt_speed, stage.input_tiers = nil, nil, nil
  for _, supplier in ipairs(stage.suppliers) do
    clear(supplier)
  end
end

-- Gives a step fed raw items the tier of its input belts that the policy chooses.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  with its `demand`
local function choose_inputs(job, planned)
  local flows = input_flows(job, planned)
  if not flows then
    return
  end
  local tiers
  for _, belt in ipairs(INPUT_BELTS) do
    local tier = flows[belt] and tier_for(job, flows[belt], planned.stage.item, "input")
    if tier then
      tiers = tiers or {}
      tiers[belt] = tier
    end
  end
  planned.stage.input_tiers = tiers
end

-- Gives the steps of a tree the tiers of their belts that the policy chooses.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  with its `demand`
---@param fuel number  the fuel the step after this one takes from its output belt
local function choose(job, planned, fuel)
  for _, supplier in ipairs(planned.suppliers) do
    choose(job, supplier, fuel_of(planned))
  end
  choose_inputs(job, planned)
  planned.stage.belt_tier = may_have_tier(planned) and tier_for(job, output_flow(planned, fuel), planned.stage.item, "output") or nil
end

-- The speed of a belt of a tier, or the blueprint's when it has none of its own.
---@param tier bpgen.BeltTier|nil
---@param job bpgen.Job
---@return number
local function speed_of(tier, job)
  return tier and tier.speed or job.belt_speed
end

-- The speed of the slowest belt a step takes from or drops on: its inserters wait for the belt, so their rates are counted with it. Nil when the step
-- has only belts of the blueprint's tier.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage
local function set_speeds(job, planned)
  local stage = planned.stage
  local own = stage.input_tiers or {}
  local speed = speed_of(stage.belt_tier, job)
  for _, belt in ipairs(INPUT_BELTS) do
    speed = math.min(speed, speed_of(own[belt], job))
  end
  for _, supplier in ipairs(planned.suppliers) do
    set_speeds(job, supplier)
    speed = math.min(speed, speed_of(supplier.stage.belt_tier, job))
  end
  stage.belt_speed = speed < job.belt_speed and speed or nil
end

-- Whether a belt of a tier carries what the plan puts on it.
---@param tier bpgen.BeltTier|nil
---@param flow number|nil
---@return boolean
local function carries(tier, flow)
  return tier == nil or flow == nil or flow <= planner.lane_items_per_minute(tier.speed) + EPSILON
end

-- Drops the tiers of the input belts of a step that cannot carry what the plan now has it take. Says whether any was.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  with its `demand`
---@return boolean dropped
local function drop_inputs_that_do_not_fit(job, planned)
  local inputs, flows = planned.stage.input_tiers, input_flows(job, planned)
  if not (inputs and flows) then
    return false
  end
  local dropped = false
  for _, belt in ipairs(INPUT_BELTS) do
    if not carries(inputs[belt], flows[belt]) then
      inputs[belt], dropped = nil, true
    end
  end
  return dropped
end

-- Drops the tier of each belt that cannot carry what the plan now puts on it, and says whether any was.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  with its `demand`
---@param fuel number  the fuel the step after this one takes from its output belt
---@return boolean dropped
local function drop_those_that_do_not_fit(job, planned, fuel)
  local dropped = drop_inputs_that_do_not_fit(job, planned)
  for _, supplier in ipairs(planned.suppliers) do
    dropped = drop_those_that_do_not_fit(job, supplier, fuel_of(planned)) or dropped
  end
  if not carries(planned.stage.belt_tier, output_flow(planned, fuel)) then
    planned.stage.belt_tier, dropped = nil, true
  end
  return dropped
end

-- The names of a tier as the layout draws and looks them up (see scripts/belt_names.lua): the entry of `names.tiers` for it, which is added when the
-- tier is not there yet. The list is the blueprint's own tier and each tier a place was given, and is one table for the whole blueprint, since the
-- layout of every column holds the same list.
---@param names bpgen.SharedNames
---@param tier bpgen.BeltTier
---@return bpgen.BeltTierNames
local function known(names, tier)
  for _, entry in ipairs(names.tiers) do
    if entry.belt == tier.belt then
      return entry
    end
  end
  local entry = {belt = tier.belt, underground = tier.underground, splitter = tier.splitter}
  names.tiers[#names.tiers + 1] = entry
  return entry
end

-- The tiers of the belts of a step that a policy gave one of their own, in a list.
---@param stage bpgen.StageData
---@return bpgen.BeltTier[]
local function tiers_of(stage)
  local found, own = {}, stage.input_tiers or {}
  found[1] = stage.belt_tier
  for _, belt in ipairs(INPUT_BELTS) do
    found[#found + 1] = own[belt]
  end
  return found
end

-- The tiers of the belts of the steps are the layout's to look up by name.
---@param job bpgen.Job
---@param root bpgen.StageData
local function note_tiers(job, root)
  for _, stage in ipairs(accounting.in_order(root, {})) do
    for _, tier in ipairs(tiers_of(stage)) do
      known(job.names, tier)
    end
  end
end

-- The chooser the band that brings in the raw items asks for the tier of each of its belts (see scripts/inputs.lua): the policy of the belts chooses
-- among the tiers that carry what the belt carries on its busiest lane, and the blueprint's own tier is nil.
---@param job bpgen.Job
---@return fun(per_lane: number, item: string): bpgen.BeltTierNames|nil
local function band_chooser(job)
  return function(per_lane, item)
    local context = {recipe_name = job.root.recipe.name, rate_per_minute = job.rate_per_minute, item_name = item, place = "band", expected_rate = per_lane}
    local tier = game_data.belt_tier_for(job, per_lane, context)
    return tier and tier.speed < job.belt_speed and known(job.names, tier) or nil
  end
end

-- Whether any belt of the steps of the tree was given a tier.
---@param root bpgen.StageData
---@return boolean
local function any_tier(root)
  for _, stage in ipairs(accounting.in_order(root, {})) do
    if stage.belt_tier or stage.input_tiers then
      return true
    end
  end
  return false
end

-- Plans again with the inserter rates of the belts as drawn, until every belt carries what the plan puts on it: a place whose tier the new plan does not
-- fit goes back to the blueprint's. Nil when the plan cannot be made with the belts, or when no place keeps a tier.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  made with the blueprint's belts
---@param replan fun(job: bpgen.Job): bpgen.PlannedStage|nil
---@return bpgen.PlannedStage|nil
local function settle(job, planned, replan)
  local current = planned
  for _ = 1, MAX_PASSES do
    set_speeds(job, current)
    current = replan(job)
    if not current then
      return nil
    end
    accounting.raw_amounts(current) -- notes what each step takes, the fuel and the raw items its belts carry
    if not drop_those_that_do_not_fit(job, current, 0) then
      return current
    end
    if not any_tier(job.root) then
      return nil
    end
  end
  return nil
end

-- Readies the job for a policy of the belts that is not the default: the list of the tiers the layout looks belts up by, with the blueprint's own first, and
-- the chooser of the band. With the default policy it takes them away (a job may be refined more than once) and says there is nothing to refine.
---@param job bpgen.Job
---@return boolean refine
local function prepare(job)
  local names, options = job.names, job.input_options
  names.tiers = nil
  if options then
    options.tier_for = nil
  end
  if policies.of("belt") == policies.defaults.belt then
    return false
  end
  names.tiers = {{belt = names.belt, underground = names.underground, splitter = names.splitter}}
  if options then
    options.tier_for = band_chooser(job)
  end
  return true
end

-- The plan of the job with the belts the policy of the belts chooses for each place, given the plan made with the blueprint's belts. With the default
-- policy (the best tier carries every flow) that is the plan itself. Otherwise each place is given a tier and the plan is settled with them; if that
-- cannot be done the blueprint keeps its one tier.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  made with the blueprint's belts
---@param replan fun(job: bpgen.Job): bpgen.PlannedStage|nil
---@return bpgen.PlannedStage
function belt_tiers.refine(job, planned, replan)
  clear(job.root)
  if not prepare(job) then
    return planned
  end
  accounting.raw_amounts(planned)
  choose(job, planned, 0)
  if not any_tier(job.root) then
    return planned
  end
  local settled = settle(job, planned, replan)
  if settled then
    note_tiers(job, job.root)
    return settled
  end
  clear(job.root)
  return replan(job) or planned
end

return belt_tiers
