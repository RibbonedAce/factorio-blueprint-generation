-- scripts/generator/belt_tiers.lua
-- The tier of belts each place of a recipe on belts is drawn with, for the policy of the belts (see .agents/belt-tiers-plan.md). The plan is made with every
-- belt at the blueprint's tier; this asks the policy, for each belt a column draws that may have a tier of its own (its output belt, which is the input belt of
-- the column after it, and the input belts of a column fed raw items), among the tiers that carry what the plan puts on it, and plans again with the inserter
-- rates of the belts as they are drawn. The input band has its own chooser (`band_chooser`). Only the plain recipe on belts is refined (the kinds that use
-- its plan for a part of theirs find its belts by the blueprint's names). Part of the generator (scripts/generator.lua).

local accounting = require("scripts.generator.accounting")
local band_flows = require("scripts.band_flows")
local belt_stretches = require("scripts.generator.belt_stretches")
local dispatch = require("scripts.generator.dispatch")
local game_data = require("scripts.generator.game_data")
local job_reader = require("scripts.generator.job_reader")
local planner = require("scripts.planner")
local policies = require("scripts.generator.policies")
local stage_feeds = require("scripts.generator.stage_feeds")

local belt_tiers = {}

-- How many times the plan is made again: a tier that the new plan does not fit is dropped each time, so a few passes always end.
local MAX_PASSES = 6

local tier_for, speed_of, carries = belt_stretches.tier_for, belt_stretches.speed_of, belt_stretches.carries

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

-- The kinds of part made in plants whose belts all have flows that are known (what they make, what they have in excess, what they take in: `bpgen.Kind.belt_flow`),
-- and so can have one tier for all of them: plants that make an item from a fluid, a column of centrifuges, and the oil blueprint with its leftover and its coal.
local KINDS_WITH_ONE_TIER = {fluid_plant = true, centrifuges = true, cracking = true}

-- Whether a step made in plants gives its block belts of a tier of its own (see `belt_tiers.tiered_part`).
---@param stage bpgen.StageData
---@return boolean
local function plants_take_a_tier(stage)
  return stage.plants ~= nil and KINDS_WITH_ONE_TIER[stage.plants.job.kind] == true
end

-- Whether a step's output belt may have a tier of its own. A step that gives a fluid besides the item on its belt (`bpgen.StageData.output_item`) is planned by
-- that item, so its output per minute is what its belt carries. A step made apart (plants) has the belt that takes its product on; the belts inside it are its
-- own (`plants_take_a_tier`, and the final plants of a chain, see `item_fluid_chain_kind.plan_final`).
---@param planned bpgen.PlannedStage
---@return boolean
local function may_have_tier(planned)
  return planned.plan.output_per_minute > 0
end

-- What a step makes a minute: what its machines make, or, for a step made in plants, what its plants make (the plan counts them as one machine that makes a whole
-- lane at most, which is more than the rate asks of them).
---@param planned bpgen.PlannedStage
---@return number
local function made_by(planned)
  return planned.block and planned.block.output or planned.plan.output_per_minute
end

-- What the output belt of a step has to carry on its busiest lane: what the step makes, which is on one lane when it is all there is (the machines drop on the
-- far lane, or wind it onto both), and at least the fuel the step after it takes from the free lane of that belt, side-loaded at its head. A step made in plants of
-- a kind that has one tier for all its belts has the most any of them carries (`dispatch.block_belt_flow`).
---@param planned bpgen.PlannedStage
---@param fuel number  the fuel the step that takes this one's product takes a minute from the same belt
---@return number
local function output_flow(planned, fuel)
  local one_tier = planned.block and plants_take_a_tier(planned.stage)
  local made = one_tier and dispatch.block_belt_flow(planned.block --[[@as bpgen.PlannedBlock]]) or made_by(planned)
  return math.max(made, fuel)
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
      return made_by(supplier)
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

-- What the input belts of a step that its column draws itself carry on their busiest lane, when the machines take from them along their length and the layout
-- can draw a stretch of them: each woven belt of a step that takes from several (the belts that come up from below, a second belt and a belt of fuel are drawn
-- another way), and the first input belt of a step fed raw items, when it is drawn plain and has no second belt. Nil for any other step.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  with its `demand`
---@return table<string, number>|nil
local function stretchable_input_flows(job, planned)
  local flows = input_flows(job, planned)
  if not flows or planned.plan.two_in then
    return nil
  end
  if planned.plan.belt_inserters then
    return flows
  end
  if #planned.suppliers > 0 or stage_feeds.belts_of_wide(planned) or not flows.a then
    return nil
  end
  return {a = flows.a}
end

-- Whether the output belt of `supplier` is the belt the next column of a chain takes from, which is `consumer`'s: it takes only that, the supplier is not
-- a block made apart and does not split its output on two belts, and the consumer takes no fluid (see `starts_final_column` in scripts/layout/rows/column_tree.lua).
---@param consumer bpgen.PlannedStage|nil
---@param supplier bpgen.PlannedStage
---@return boolean
local function feeds_next_column(consumer, supplier)
  return consumer ~= nil and #consumer.suppliers == 1 and not consumer.stage.raw_item and not supplier.block
    and #consumer.stage.recipe.fluids == 0 and not supplier.plan.split
end

-- What the stretches of a step's belts are chosen and checked with.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  with its `demand`
---@param fuel number  the fuel the step after this one takes from its output belt
---@param consumer bpgen.PlannedStage|nil  the step that takes what this one makes
---@return {out: boolean, consumer: bpgen.PlannedStage|nil, fuel: number, input_flows: table<string, number>|nil, input_tiers: table<string, bpgen.BeltTier>|nil}
local function stretch_request(job, planned, fuel, consumer)
  return {
    out = may_have_tier(planned) and not planned.stage.plants, consumer = feeds_next_column(consumer, planned) and consumer or nil, fuel = fuel,
    input_flows = stretchable_input_flows(job, planned), input_tiers = planned.stage.input_tiers,
  }
end

-- Forgets every tier chosen for the steps of a tree.
---@param stage bpgen.StageData
local function clear(stage)
  stage.belt_tier, stage.belt_speed, stage.input_tiers, stage.belt_stretches = nil, nil, nil, nil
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
---@param consumer? bpgen.PlannedStage  the step that takes what this one makes
local function choose(job, planned, fuel, consumer)
  for _, supplier in ipairs(planned.suppliers) do
    choose(job, supplier, fuel_of(planned), planned)
  end
  choose_inputs(job, planned)
  local stage = planned.stage
  if may_have_tier(planned) then
    stage.belt_tier = tier_for(job, output_flow(planned, fuel), stage.item, "output")
  end
  stage.belt_stretches = belt_stretches.choose(job, planned, stretch_request(job, planned, fuel, consumer))
end

-- The speed of the slowest part of the output belt of a step: the belt itself and the stretches of it, or the blueprint's.
---@param stage bpgen.StageData
---@param job bpgen.Job
---@return number
local function output_speed(stage, job)
  local speed = speed_of(stage.belt_tier, job)
  for _, stretch in ipairs(belt_stretches.of(stage, "out")) do
    speed = math.min(speed, stretch.tier.speed)
  end
  return speed
end

-- The speed of the slowest belt a step's own column draws: its output belt, with the stretches of it, and its input belts, with the stretches of the first,
-- or the blueprint's.
---@param stage bpgen.StageData
---@param job bpgen.Job
---@return number
local function own_speed(stage, job)
  local own = stage.input_tiers or {}
  local speed = output_speed(stage, job)
  for _, belt in ipairs(INPUT_BELTS) do
    speed = math.min(speed, speed_of(own[belt], job))
  end
  for _, stretch in ipairs(belt_stretches.of_inputs(stage)) do
    speed = math.min(speed, stretch.tier.speed)
  end
  return speed
end

-- The speed of the slowest belt a step takes from or drops on: its inserters wait for the belt, so their rates are counted with it. Nil when the step
-- has only belts of the blueprint's tier.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage
local function set_speeds(job, planned)
  local stage = planned.stage
  local speed = own_speed(stage, job)
  for _, supplier in ipairs(planned.suppliers) do
    set_speeds(job, supplier)
    speed = math.min(speed, output_speed(supplier.stage, job))
  end
  stage.belt_speed = speed < job.belt_speed and speed or nil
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
---@param consumer? bpgen.PlannedStage  the step that takes what this one makes
---@return boolean dropped
local function drop_those_that_do_not_fit(job, planned, fuel, consumer)
  local dropped = drop_inputs_that_do_not_fit(job, planned)
  for _, supplier in ipairs(planned.suppliers) do
    dropped = drop_those_that_do_not_fit(job, supplier, fuel_of(planned), planned) or dropped
  end
  if not carries(planned.stage.belt_tier, output_flow(planned, fuel)) then
    planned.stage.belt_tier, dropped = nil, true
  end
  return belt_stretches.drop(planned, stretch_request(job, planned, fuel, consumer)) or dropped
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
  for _, stretch in ipairs(belt_stretches.all(stage)) do
    found[#found + 1] = stretch.tier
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
    if stage.belt_tier or stage.input_tiers or stage.belt_stretches then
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
-- the chooser of the band. With the default policy it takes them away and says there is nothing to refine. The names are one table for the whole blueprint
-- (the parts of a chain share the job's), and the steps on belts of each part are refined in turn, so the list keeps the tiers of the parts before.
---@param job bpgen.Job
---@return boolean refine
local function prepare(job)
  local names, options = job.names, job.input_options
  if options then
    options.tier_for = nil
  end
  if policies.of("belt") == policies.defaults.belt then
    names.tiers = nil
    return false
  end
  names.tiers = names.tiers or {{belt = names.belt, underground = names.underground, splitter = names.splitter}}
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

-- The job of a part made in plants (or of a blueprint of one of the kinds that are one) with the belts of `tier` for all its belts: its names have that tier's belt,
-- underground belt and splitter, and its belt speed is the tier's, so that it counts its inserters with the belts as they are drawn. The tier is added to the list
-- of the tiers the layout looks belts up by (the list is the blueprint's, which the job reads through its names). It is `tiered`: it may not be able to make what
-- the blueprint's own belts can.
---@param job bpgen.Job  not a tiered one
---@param tier bpgen.BeltTier
---@return bpgen.Job
function belt_tiers.tiered_part(job, tier)
  local names = job.names
  names.tiers = names.tiers or {{belt = names.belt, underground = names.underground, splitter = names.splitter}}
  local entry = known(names, tier)
  local own = setmetatable({belt = entry.belt, underground = entry.underground, splitter = entry.splitter}, {__index = names})
  return job_reader.part_of(job, {names = own, belt_speed = tier.speed, tiered = true})
end

-- Whether a blueprint of the job made with the belts of `tier` for all of them is as good as one with the blueprint's: the machines can still make the rate, the
-- tier carries what the most loaded of its belts then carries, and the machines and belts of the part can still be built.
---@param tiered bpgen.Job  made by `belt_tiers.tiered_part`
---@param tier bpgen.BeltTier
---@return boolean
local function tier_fits(tiered, tier)
  local flow = dispatch.belt_flow_of(tiered)
  return flow ~= nil and carries(tier, flow) and dispatch.problem(tiered) == nil
end

-- The job a part made in plants is planned and drawn with, for a step of a recipe on belts that the policy gave a tier: the part's own, or, for a kind that has one tier
-- for all its belts, the part with that tier (the tier of the others is only that of the belt that takes the product on).
---@param part bpgen.Job  the job of the plants, with its rate
---@param stage bpgen.StageData  the step they make, with `plants`
---@return bpgen.Job
function belt_tiers.block_job(part, stage)
  if stage.belt_tier and plants_take_a_tier(stage) then
    return belt_tiers.tiered_part(part, stage.belt_tier)
  end
  return part
end

-- The job to make a blueprint of a kind with one tier for all its belts (`KINDS_WITH_ONE_TIER`) from: with the policy of the belts' tier for the most any belt
-- carries, when the policy gives one and a blueprint made with it fits, else the job itself.
---@param job bpgen.Job
---@return bpgen.Job
function belt_tiers.for_root(job)
  if not KINDS_WITH_ONE_TIER[job.kind] or policies.of("belt") == policies.defaults.belt then
    return job
  end
  local flow = dispatch.belt_flow_of(job)
  local tier = flow and tier_for(job, flow, job.item_name, "output")
  local tiered = tier and belt_tiers.tiered_part(job, tier)
  return tiered and tier_fits(tiered, tier --[[@as bpgen.BeltTier]]) and tiered or job
end

return belt_tiers
