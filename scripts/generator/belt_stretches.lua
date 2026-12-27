-- scripts/generator/belt_stretches.lua
-- The stretches of one belt that have a tier of their own (see .agents/belt-tiers-plan.md). The flow of a belt changes along its length: the output belt of a
-- step fills as the machines put their product on it, so its first tiles carry only what the first machines make; a belt that machines take from empties as
-- they do, so its last tiles carry only what the last machines will take. The policy of the belts is asked, for the first 1, 2, ... machines along the flow, for
-- the tier of what they put on the belt (the head), or, counted from the end of the flow, of what they will take from it (the tail), until it gives no tier
-- slower than the rest of the belt's; consecutive machines that get one tier are a stretch, with the tier chosen for its last machine, which carries the most.
-- Which belts have them: the output belt of a step (a head stretch, and a tail one when the column after it takes from that belt) and the first input belt of a
-- step fed raw items (a tail stretch). Part of the generator (scripts/generator.lua).

local game_data = require("scripts.generator.game_data")
local planner = require("scripts.planner")

local belt_stretches = {}

-- A lane that is exactly full can add up to a hair more than it carries; that is not over.
local EPSILON = 1e-9

---@class bpgen.StretchOfStage
---@field first integer
---@field last integer
---@field tail? boolean
---@field tier bpgen.BeltTier

-- The tier the policy gives a belt that carries `flow` a minute on its busiest lane, or nil for the blueprint's.
---@param job bpgen.Job
---@param flow number
---@param item string
---@param place string  "output" or "input": where the belt is
---@return bpgen.BeltTier|nil
function belt_stretches.tier_for(job, flow, item, place)
  local context = {recipe_name = job.root.recipe.name, rate_per_minute = job.rate_per_minute, item_name = item, place = place, expected_rate = flow}
  local tier = game_data.belt_tier_for(job, flow, context)
  return tier and tier.speed < job.belt_speed and tier or nil
end

-- The speed of a belt of a tier, or the blueprint's when it has none of its own.
---@param tier bpgen.BeltTier|nil
---@param job bpgen.Job
---@return number
function belt_stretches.speed_of(tier, job)
  return tier and tier.speed or job.belt_speed
end

-- Whether a belt of a tier carries what the plan puts on it.
---@param tier bpgen.BeltTier|nil
---@param flow number|nil
---@return boolean
function belt_stretches.carries(tier, flow)
  return tier == nil or flow == nil or flow <= planner.lane_items_per_minute(tier.speed) + EPSILON
end

-- How much of the load of a plan `machines` machines do, each doing at most one machine's worth of it.
---@param plan bpgen.Plan
---@param machines integer
---@return number
local function share_of(plan, machines)
  return math.min(1, machines / plan.load)
end

-- What the output belt of a step carries on its busiest lane once the first `machines` machines along it have put their product on it: their share of what
-- the step makes, and at least the fuel that is taken from it, which comes in at its head.
---@param planned bpgen.PlannedStage
---@param fuel number  the fuel the step that takes this one's product takes a minute from the same belt
---@param machines integer  counted along the flow of the belt
---@return number
local function head_flow(planned, fuel, machines)
  return math.max(planned.plan.output_per_minute * share_of(planned.plan, machines), fuel)
end

-- What the output belt of a step carries on its busiest lane where only the last `machines` machines of the column that takes from it are left to take
-- from it: their share of what the belt can carry (what the step makes, or the fuel).
---@param planned bpgen.PlannedStage
---@param consumer bpgen.PlannedStage  the step that takes from the belt
---@param fuel number
---@param machines integer  counted from the end of the flow
---@return number
local function tail_flow(planned, consumer, fuel, machines)
  return math.max(planned.plan.output_per_minute, fuel) * share_of(consumer.plan, machines)
end

-- What the first input belt of a step fed raw items carries on its busiest lane where only its last `machines` machines are left to take from it.
---@param planned bpgen.PlannedStage
---@param flow number  what the whole belt carries on its busiest lane
---@param machines integer  counted from the end of the flow
---@return number
local function input_flow(planned, flow, machines)
  return flow * share_of(planned.plan, machines)
end

-- Adds machine number `machines` (along the flow) to the stretches of a belt: to the last one when it has the same tier, else as a stretch of its own.
---@param stretches bpgen.StretchOfStage[]
---@param machines integer
---@param tier bpgen.BeltTier
---@param tail boolean
local function add_to(stretches, machines, tier, tail)
  local last = stretches[#stretches]
  if last and last.tier.belt == tier.belt then
    last.last = machines
  else
    stretches[#stretches + 1] = {first = machines, last = machines, tier = tier, tail = tail or nil}
  end
end

-- A belt of a step that can have stretches: which one, whether they are counted from the end of its flow, how many machines they are counted along, the tier
-- of the rest of the belt, and what the belt carries on its busiest lane after `machines` machines. There are three kinds, and everything that chooses or checks
-- stretches goes through them: the head of an output belt, the tail of an output belt (for the column that takes from it), and the tail of an input belt.
---@class bpgen.BeltSpec
---@field belt string  "out", or the letter of an input belt
---@field tail boolean
---@field count integer
---@field rest_tier bpgen.BeltTier|nil
---@field item string
---@field place "output"|"input"
---@field flow_of fun(machines: integer): number

-- What the choosing and the checking of stretches are told about a step.
---@class bpgen.StretchRequest
---@field out boolean  whether its output belt may have stretches
---@field consumer bpgen.PlannedStage|nil  the step whose column takes from its output belt
---@field fuel number  the fuel the step after this one takes from its output belt
---@field input_flows table<string, number>|nil  what each input belt that may have stretches carries on its busiest lane
---@field input_tiers table<string, bpgen.BeltTier>|nil  the tier of the whole of each of them

-- The specs of the output belt of a step (nothing for a belt the step splits on two, which run in underground belts a stretch could cut).
---@param planned bpgen.PlannedStage
---@param request bpgen.StretchRequest
---@return bpgen.BeltSpec[]
local function output_specs(planned, request)
  local stage, consumer, fuel = planned.stage, request.consumer, request.fuel
  local specs = {}
  if not request.out or planned.plan.split then
    return specs
  end
  local function spec(tail, count, flow_of)
    return {belt = "out", tail = tail, count = count, rest_tier = stage.belt_tier, item = stage.item, place = "output", flow_of = flow_of}
  end
  specs[1] = spec(false, planned.plan.machines, function(machines)
    return head_flow(planned, fuel, machines)
  end)
  if consumer then
    specs[2] = spec(true, consumer.plan.machines, function(machines)
      return tail_flow(planned, consumer, fuel, machines)
    end)
  end
  return specs
end

-- The specs of the input belts of a step that its column draws itself and whose flow is known.
---@param planned bpgen.PlannedStage
---@param request bpgen.StretchRequest
---@return bpgen.BeltSpec[]
local function input_specs(planned, request)
  local specs = {}
  for belt, flow in pairs(request.input_flows or {}) do
    specs[#specs + 1] = {
      belt = belt, tail = true, count = planned.plan.machines, rest_tier = request.input_tiers and request.input_tiers[belt], item = planned.stage.item, place = "input",
      flow_of = function(machines)
        return input_flow(planned, flow, machines)
      end,
    }
  end
  return specs
end

-- Every belt of a step that can have stretches, as the plan is now.
---@param planned bpgen.PlannedStage
---@param request bpgen.StretchRequest
---@return bpgen.BeltSpec[]
local function specs_of(planned, request)
  local specs = output_specs(planned, request)
  for _, spec in ipairs(input_specs(planned, request)) do
    specs[#specs + 1] = spec
  end
  return specs
end

-- The stretches of a belt for what its spec says it carries, from one machine up to one fewer than the spec's `count` (a stretch never covers all the machines):
-- as many as the policy gives a tier slower than the rest of the belt.
---@param job bpgen.Job
---@param spec bpgen.BeltSpec
---@return bpgen.StretchOfStage[]
local function grouped(job, spec)
  local stretches, rest = {}, belt_stretches.speed_of(spec.rest_tier, job)
  for machines = 1, spec.count - 1 do
    local tier = belt_stretches.tier_for(job, spec.flow_of(machines), spec.item, spec.place)
    if not (tier and tier.speed < rest) then
      break
    end
    add_to(stretches, machines, tier, spec.tail)
  end
  return stretches
end

-- The belts of `found` that have stretches, or nil when none has.
---@param found table<"out"|"a", bpgen.StretchOfStage[]>
---@return table<"out"|"a", bpgen.StretchOfStage[]>|nil
local function nonempty(found)
  local kept = {}
  for belt, list in pairs(found) do
    if #list > 0 then
      kept[belt] = list
    end
  end
  return next(kept) and kept or nil
end

-- The stretches that the policy gives the belts of a step that has a tier of its own for what they carry, by belt: "out", its output belt, and the input belts
-- it draws itself whose flow is known (`input_flows`, by belt: "a" drawn plain, or "a" to "d" woven), each with the tier of the whole belt in `input_tiers`.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage
---@param request bpgen.StretchRequest
---@return table<string, bpgen.StretchOfStage[]>|nil
function belt_stretches.choose(job, planned, request)
  local found = {}
  for _, spec in ipairs(specs_of(planned, request)) do
    found[spec.belt] = found[spec.belt] or {}
    for _, stretch in ipairs(grouped(job, spec)) do
      found[spec.belt][#found[spec.belt] + 1] = stretch
    end
  end
  return nonempty(found)
end

-- What a stretch of a belt of a step carries, with the plan as it is now: what the spec of its belt says for the machines it ends at (math.huge when there
-- is no such spec any more, which no tier carries).
---@param specs bpgen.BeltSpec[]
---@param belt string
---@param stretch bpgen.StretchOfStage
---@return number
local function flow_of(specs, belt, stretch)
  for _, spec in ipairs(specs) do
    if spec.belt == belt and spec.tail == (stretch.tail == true) then
      return spec.flow_of(stretch.last)
    end
  end
  return math.huge
end

-- The stretches of one belt of a step whose tier carries what the plan now puts on them.
---@param specs bpgen.BeltSpec[]
---@param belt string
---@param list bpgen.StretchOfStage[]
---@return bpgen.StretchOfStage[]
local function those_that_carry(specs, belt, list)
  local kept = {}
  for _, stretch in ipairs(list) do
    if belt_stretches.carries(stretch.tier, flow_of(specs, belt, stretch)) then
      kept[#kept + 1] = stretch
    end
  end
  return kept
end

-- Drops the stretches of a step whose tier cannot carry what the plan now puts on them (the stretch is then drawn with the tier of the rest of its belt),
-- and says whether any was.
---@param planned bpgen.PlannedStage
---@param request bpgen.StretchRequest
---@return boolean dropped
function belt_stretches.drop(planned, request)
  local specs, kept, dropped = specs_of(planned, request), {}, false
  for belt, list in pairs(planned.stage.belt_stretches or {}) do
    local carried = those_that_carry(specs, belt, list)
    dropped = dropped or #carried < #list
    kept[belt] = #carried > 0 and carried or nil
  end
  planned.stage.belt_stretches = next(kept) and kept or nil
  return dropped
end

-- The stretches of one belt of a step, in order from the head of the belt (the tail ones after the head ones).
---@param stage bpgen.StageData
---@param belt string  "out", or the letter of an input belt
---@return bpgen.StretchOfStage[]
function belt_stretches.of(stage, belt)
  return stage.belt_stretches and stage.belt_stretches[belt] or {}
end

-- The stretches of the given belts of a step, belt by belt in the order given.
---@param stage bpgen.StageData
---@param belts string[]
---@return bpgen.StretchOfStage[]
local function of_belts(stage, belts)
  local found = {}
  for _, belt in ipairs(belts) do
    for _, stretch in ipairs(belt_stretches.of(stage, belt)) do
      found[#found + 1] = stretch
    end
  end
  return found
end

-- Every stretch of every input belt of a step ("a" to "d").
---@param stage bpgen.StageData
---@return bpgen.StretchOfStage[]
function belt_stretches.of_inputs(stage)
  return of_belts(stage, {"a", "b", "c", "d"})
end

-- Every stretch of every belt of a step.
---@param stage bpgen.StageData
---@return bpgen.StretchOfStage[]
function belt_stretches.all(stage)
  return of_belts(stage, {"out", "a", "b", "c", "d"})
end

return belt_stretches
