-- scripts/generator/output/fluid_output.lua
-- A step whose machines give a fluid besides the item on their belt: the recipe that empties a barrel gives the fluid back by a pipe and the barrel on the
-- belt (see `bpgen.StageData.output_item`). The planner plans such a step by the item on its belt, in barrels, and the player asks and is told in the fluid,
-- so this file says how many barrels there are for a unit of the fluid, and what the layout is told for the pipe of the fluid and the chests the barrels go
-- into. Part of the generator (scripts/generator.lua).

local planner = require("scripts.planner")
local game_data = require("scripts.generator.game.game_data")
local stage_checks = require("scripts.generator.stage_checks")
local fluid_plant_kind = require("scripts.generator.kinds.fluid_plant")

local fluid_output = {}

-- How many of the item that rides the output belt of a step its machines make for one of its product: 1 for a step whose product rides the belt, and for
-- a step whose product is a fluid the share of the item, a barrel for the 50 units of fluid that its recipe gives.
---@param stage bpgen.StageData
---@return number
function fluid_output.per_product(stage)
  if not stage.output_item then
    return 1
  end
  return planner.amount_made(stage.recipe, stage.output_item) / planner.amount_made(stage.recipe, stage.item)
end

-- What the layout is told of a step whose machines give a fluid besides the item on their belt: the rows of the pipe connections, and the inserters that put
-- the item into chests at the end of its belt, as many as take what the machines make of it. Nil for any other step.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  the root, with its plan
---@return bpgen.FluidOutput|nil
function fluid_output.of(job, planned)
  local stage = planned.stage
  if not stage.output_item then
    return nil
  end
  local unloader = assert(game_data.unloader_of(job, stage.output_item), "generator: a step that gives a fluid besides an item needs a chest for the item")
  local kept = planned.plan.output_per_minute * fluid_output.per_product(stage)
  return {
    rows = assert(stage_checks.fluid_output_rows_of(stage), "generator: the machines of a step that gives a fluid have no connection for it"),
    unloaders = math.max(1, math.ceil(kept / unloader.rate - 1e-9)),
    unloader = fluid_plant_kind.inserter_name(job.names, unloader.tier), chest = assert(game_data.chest_for(job, stage.output_item)),
  }
end

return fluid_output
