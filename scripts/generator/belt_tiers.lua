-- scripts/generator/belt_tiers.lua
-- The tier of belts each place of a recipe on belts is drawn with, for the policy of the belts (see .agents/belt-tiers-plan.md). The plan is made with every
-- belt at the blueprint's tier; this asks the policy, for each output belt that may have a tier of its own, among the tiers that carry what the plan puts
-- on it, and plans again with the inserter rates of the belts as they are drawn. Only the plain recipe on belts is refined (the kinds that use its plan
-- for a part of theirs find its belts by the blueprint's names). Part of the generator (scripts/generator.lua).

local accounting = require("scripts.generator.accounting")
local game_data = require("scripts.generator.game_data")
local planner = require("scripts.planner")
local policies = require("scripts.generator.policies")

local belt_tiers = {}

-- How many times the plan is made again: a tier that the new plan does not fit is dropped each time, so a few passes always end.
local MAX_PASSES = 6

-- Whether a step's output belt may have a tier of its own. Not the belt of a step made apart (plants), one that gives a fluid, or one split on two belts
-- (its transfer and its two belts are drawn by two columns), and not the belt a step that burns fuel takes its ingredient and its fuel from (the fuel
-- rides the other lane of it).
---@param planned bpgen.PlannedStage
---@param consumer_burns boolean  the step that takes this one's product burns fuel
---@return boolean
local function may_have_tier(planned, consumer_burns)
  local stage, plan = planned.stage, planned.plan
  return not (planned.block or stage.plants or stage.output_item or plan.split or consumer_burns) and plan.output_per_minute > 0
end

-- The tier the policy gives the output belt of a step, or nil for the blueprint's. The flow counted is all that the step makes on one lane, which is
-- the most any lane of its belt can carry, so a belt is never given less than it needs.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage
---@return bpgen.BeltTier|nil
local function tier_of(job, planned)
  local flow = planned.plan.output_per_minute
  local context = {
    recipe_name = job.root.recipe.name, rate_per_minute = job.rate_per_minute, item_name = planned.stage.item, place = "output", expected_rate = flow,
  }
  local tier = game_data.belt_tier_for(job, flow, context)
  return tier and tier.speed < job.belt_speed and tier or nil
end

-- Forgets every tier chosen for the steps of a tree.
---@param stage bpgen.StageData
local function clear(stage)
  stage.belt_tier, stage.belt_speed = nil, nil
  for _, supplier in ipairs(stage.suppliers) do
    clear(supplier)
  end
end

-- Gives the steps of a tree the tier of their output belt that the policy chooses.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage
---@param consumer_burns boolean
local function choose(job, planned, consumer_burns)
  for _, supplier in ipairs(planned.suppliers) do
    choose(job, supplier, planned.stage.fuel ~= nil)
  end
  planned.stage.belt_tier = may_have_tier(planned, consumer_burns) and tier_of(job, planned) or nil
end

-- The speed of the slowest belt a step takes from or drops on: its inserters wait for the belt, so their rates are counted with it. Nil when the step
-- has only belts of the blueprint's tier.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage
local function set_speeds(job, planned)
  local speed = planned.stage.belt_tier and planned.stage.belt_tier.speed or job.belt_speed
  for _, supplier in ipairs(planned.suppliers) do
    set_speeds(job, supplier)
    speed = math.min(speed, supplier.stage.belt_tier and supplier.stage.belt_tier.speed or job.belt_speed)
  end
  planned.stage.belt_speed = speed < job.belt_speed and speed or nil
end

-- Drops the tier of each step whose belt cannot carry what the plan now puts on it, and says whether any was.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage
---@return boolean dropped
local function drop_those_that_do_not_fit(job, planned)
  local dropped = false
  for _, supplier in ipairs(planned.suppliers) do
    dropped = drop_those_that_do_not_fit(job, supplier) or dropped
  end
  local tier = planned.stage.belt_tier
  if tier and planned.plan.output_per_minute > planner.lane_items_per_minute(tier.speed) + 1e-9 then
    planned.stage.belt_tier, dropped = nil, true
  end
  return dropped
end

-- The tiers a blueprint is drawn with: the blueprint's own and each tier a step was given, which the layout looks belts up by (see scripts/belt_names.lua).
---@param job bpgen.Job
---@param root bpgen.StageData
local function note_tiers(job, root)
  local names, seen = job.names, {}
  local tiers = {{belt = names.belt, underground = names.underground, splitter = names.splitter}}
  for _, stage in ipairs(accounting.in_order(root, {})) do
    local tier = stage.belt_tier
    if tier and not seen[tier.belt] then
      seen[tier.belt] = true
      tiers[#tiers + 1] = {belt = tier.belt, underground = tier.underground, splitter = tier.splitter}
    end
  end
  names.tiers = #tiers > 1 and tiers or nil
end

-- Whether any step of the tree was given a tier.
---@param root bpgen.StageData
---@return boolean
local function any_tier(root)
  for _, stage in ipairs(accounting.in_order(root, {})) do
    if stage.belt_tier then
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
    if not drop_those_that_do_not_fit(job, current) then
      return current
    end
    if not any_tier(job.root) then
      return nil
    end
  end
  return nil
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
  job.names.tiers = nil
  if policies.of("belt") == policies.defaults.belt then
    return planned
  end
  choose(job, planned, false)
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
