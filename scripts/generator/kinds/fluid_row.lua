-- scripts/generator/kinds/fluid_row.lua
-- The kind of a product that is a fluid made from a fluid: a row of machines with a pipe along each side (scripts/layout/plants/fluid_row.lua), also as the part of
-- another blueprint that makes its fluid. Part of the generator (scripts/generator.lua).

local config = require("scripts.core.config")
local constants = require("scripts.core.constants")
local planner = require("scripts.planner")
local poles = require("scripts.layout.finishing.poles")
local layout = require("scripts.layout")
local inputs = require("scripts.layout.inputs.inputs")
local fluid_row = require("scripts.layout.plants.fluid_row")
local plants_block = require("scripts.layout.plants.plants_block")
local grid = require("scripts.core.grid")
local corner_entries = require("scripts.layout.inputs.corner_entries")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game.game_data")
local recipe_tree = require("scripts.generator.recipes.tree")
local module_data = require("scripts.generator.game.module_data")
local shared_names = require("scripts.core.shared_names")

local fluid_row_kind = {}

-- The rows of pipes of the machines of a step that makes a fluid (see `fluid_row.rows_of`), or nil when their pipe
-- connections are not in rows of the kind the layout draws.
---@param stage bpgen.StageData  its machine is square
---@return bpgen.FluidRows|nil
function fluid_row_kind.fluid_rows_of(stage)
  local size = stage.machine_size --[[@as integer]]
  return fluid_row.rows_of(game_data.fluid_boxes_of(stage), size)
end

-- Whether the pole of the blueprint can power a machine from beyond the pipes beside it (two tiles away) and reach the pole of the
-- next machine.
---@param names bpgen.SharedNames
---@param size integer  the machine's size
---@return boolean
function fluid_row_kind.poles_fit_row(names, size)
  return layout.pole_reach(names.pole_supply_distance) >= 2 and size <= names.pole_wire_distance
end

-- The reason the machine of a step that makes a fluid cannot be built with, as a message for the player, or nil: it is square,
-- electric, and the pipe exists.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return LocalisedString|nil
function fluid_row_kind.fluid_row_machine_problem(job, stage)
  if not stage.machine_size then
    return messages.unsupported_machine()
  end
  if not (stage.energy_source and stage.energy_source.kind == "electric") then
    return messages.unsupported_energy()
  end
  if not prototypes.entity[job.names.pipe] then
    return messages.missing_prototype()
  end
  return nil
end

-- The reason a fluid cannot be made as a row of machines, as a message for the player, or nil.
---@param job bpgen.Job
---@param stage bpgen.StageData  the step that makes the fluid, whose machines are the row
---@return LocalisedString|nil
function fluid_row_kind.fluid_row_problem(job, stage)
  local problem = fluid_row_kind.fluid_row_machine_problem(job, stage)
  if problem then
    return problem
  end
  if not planner.is_fluid_recipe(stage.recipe, stage.item) then
    return messages.fluid_row_recipe(stage.item)
  end
  if not fluid_row_kind.fluid_rows_of(stage) then
    return messages.fluid_row_pipes(stage.item)
  end
  if not fluid_row_kind.poles_fit_row(job.names, stage.machine_size --[[@as integer]]) then
    return messages.fluid_row_poles(stage.item)
  end
  return nil
end

-- The tiles that the run of pipes of the final plants of a chain spans beyond the plants one under the other: the validator measured
-- 327 tiles for 106 plants of 3 (318), 5.5 above the first and 2.5 below the last.
fluid_row_kind.CHAIN_RUN_SPARE_TILES = 9

-- How many machines of `stage` stand one under the other in the length a run of pipes may have, less `spare_tiles` that the run
-- spans besides them (none for a row of machines).
---@param stage bpgen.StageData
---@param spare_tiles? integer
---@return integer
function fluid_row_kind.machines_that_fit(stage, spare_tiles)
  return math.floor((config.fluid_pipeline_tiles - (spare_tiles or 0)) / recipe_tree.machine_size_of(stage))
end

-- The same for a row with a beacon between the two machines of each pair, or nil for a stage whose machines no beacon reaches.
---@param stage bpgen.StageData
---@param spare_tiles? integer
---@return integer|nil
function fluid_row_kind.beaconed_that_fit(stage, spare_tiles)
  if not stage.boosted_speed then
    return nil
  end
  return planner.machines_that_fit_with_beacons(config.fluid_pipeline_tiles - (spare_tiles or 0), stage.machine_size --[[@as integer]])
end

-- What the planner is asked for a row of machines that make a fluid.
---@param job bpgen.Job
---@return bpgen.FluidRowRequest
local function fluid_row_request(job)
  local stage = job.root
  return {
    product = stage.item, recipe = stage.recipe, machine_speed = stage.machine_speed, slower_speeds = stage.slower_speeds,
    rate_per_minute = job.rate_per_minute, machines_that_fit = fluid_row_kind.machines_that_fit(stage), boosted_speed = stage.boosted_speed,
    beaconed_that_fit = fluid_row_kind.beaconed_that_fit(stage), energy_beacon = stage.energy_beacon,
  }
end

-- What `fluid_row.build` is asked for `count` machines of the step: `fluid_row_problem` has already checked the machine.
---@param job bpgen.Job
---@param stage bpgen.StageData  the step that makes the fluid
---@param count integer
---@param speed_modules integer|nil  of a lone machine, as its plan says (nil for every slot)
---@param beaconed? boolean  whether the plan builds the row with beacons
---@return bpgen.FluidRowBuild
function fluid_row_kind.fluid_row_build(job, stage, count, speed_modules, beaconed)
  local size = recipe_tree.machine_size_of(stage)
  local boxes = game_data.fluid_boxes_of(stage)
  return {
    machine = assert(stage.machine, "generator: a row of machines has a machine"), recipe = assert(stage.recipe.name, "generator: the recipe of a row of machines has a name"),
    size = size, count = count, boxes = boxes,
    rows = assert(fluid_row.rows_of(boxes, size), "generator: the pipe connections of the machine are not in rows"),
    modules = module_data.requests(stage, count, speed_modules), pipe = shared_names.required(job.names, "pipe"), pole = job.names.pole,
    pole_supply_distance = job.names.pole_supply_distance, pole_wire_distance = job.names.pole_wire_distance,
    beacon = module_data.beacon_shape(stage, beaconed),
  }
end

-- The sizes of the machines of a row, or of the plants and the machines that make their fluid, by name, and of the beacons they may have.
---@param job bpgen.Job
---@return table<string, integer>
function fluid_row_kind.row_sizes(job)
  local sizes = {[job.root.machine] = recipe_tree.machine_size_of(job.root)}
  if job.maker then
    sizes[job.maker.machine] = recipe_tree.machine_size_of(job.maker)
  end
  for _, stage in ipairs({job.root, job.maker or job.root}) do
    if stage.beacon then
      sizes[stage.beacon.name] = constants.BEACON_SIZE
    end
  end
  return sizes
end

-- The machines of a row for the description of the blueprint, and its beacons.
---@param stage bpgen.StageData
---@param plan {machines: integer, beaconed?: boolean}  a row's plan, or the count of plants a chain makes in a row
---@return bpgen.StageSummary[]
function fluid_row_kind.summaries_of(stage, plan)
  local summaries = {{machines = plan.machines, machine = stage.machine}}
  if plan.beaconed then
    summaries[#summaries + 1] = {machines = math.floor(plan.machines / 2), machine = assert(stage.beacon, "generator: a row with beacons has none").name}
  end
  return summaries
end

-- Wires the poles of the pumps of the entries to the poles of the row, with poles between them where a wire does not reach.
---@param entities bpgen.Entity[]
---@param inlets {pole?: bpgen.Entity}[]
---@param names bpgen.SharedNames
---@param sizes table<string, integer>
local function join_row_poles(entities, inlets, names, sizes)
  ---@type bpgen.Entity[]
  local row_poles = {}
  ---@type bpgen.Entity[][]
  local groups = {}
  for _, entity in ipairs(entities) do
    if entity.name == names.pole and not (inlets[1] and inlets[1].pole == entity) then
      row_poles[#row_poles + 1] = entity
    end
  end
  groups[1] = {(assert(row_poles[1], "generator: a row of machines has poles"))} -- in parentheses: `assert` also gives its message, which a table would keep
  for _, pole in ipairs(corner_entries.poles_of(inlets)) do
    groups[#groups + 1] = {pole}
  end
  poles.join(groups, {
    entities = entities, taken = grid.taken_tiles(entities, function(entity) return inputs.footprint(entity, names, sizes) end),
    pole = names.pole, wire_distance = names.pole_wire_distance,
  })
end

-- The name of the beacon of a row built with beacons, nil for a row without.
---@param stage bpgen.StageData
---@param plan {beaconed?: boolean}
---@return string|nil
local function beacon_of(stage, plan)
  if not plan.beaconed then
    return nil
  end
  return assert(stage.beacon, "generator: a row with beacons has none").name
end

-- A row of machines for the fluid asked for, and the words for the player: what the row makes and takes a minute.
---@param job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
local function generate_fluid_row(job)
  local stage = job.root
  local fluid = assert(stage.recipe.fluids[1], "generator: a row of machines takes no fluid")
  local plan, reason, max_rate = planner.plan_fluid_row(fluid_row_request(job))
  if not plan then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plan
    return nil, messages.plan_problem(reason, max_rate)
  end
  local entities, entries = fluid_row.build(fluid_row_kind.fluid_row_build(job, stage, plan.machines, plan.speed_modules, plan.beaconed))
  fluid_row.turn(entities, entries, stage.machine, recipe_tree.machine_size_of(stage), beacon_of(stage, plan))
  local pipe = shared_names.required(job.names, "pipe")
  local inlets = corner_entries.add(entities, {{key = "input", x = entries.input.x, y = entries.input.y, name = pipe}}, {pump = job.names.pump, pole = job.names.pole})
  join_row_poles(entities, inlets, job.names, fluid_row_kind.row_sizes(job))
  finishing.add_product_tank(job, entities, fluid_row_kind.row_sizes(job))
  local supplies = finishing.add_inlet_labels(job, entities, inlets, {input = {name = fluid.name, type = "fluid"}}, fluid_row_kind.row_sizes(job))
  finishing.add_row_lights(job, entities, inlets, fluid_row_kind.row_sizes(job))
  local crafts = plan.output_per_minute / planner.amount_made(stage.recipe, stage.item)
  local taken = {name = fluid.name, amount = crafts * fluid.amount}
  return {
    entities = entities,
    description = messages.description(job.item_name, plan.output_per_minute, fluid_row_kind.summaries_of(stage, plan)),
    message = messages.ready(plan.output_per_minute, stage.item, {taken}, nil),
    inputs = supplies,
  }
end

-- A row of machines that make a fluid (the refineries of petroleum gas), planned for the rate of the job, as the part that makes the fluid of a step.
---@param job bpgen.Job
---@return bpgen.PlannedBlock
local function plan_fluid_row_block(job)
  local stage = job.root
  local plan = assert(planner.plan_fluid_row(fluid_row_request(job)), "generator: the row cannot make what the recipe asks of it, though the most it makes said it can")
  local taken = assert(stage.recipe.fluids[1], "generator: a row of machines takes no fluid")
  local crafts = plan.output_per_minute / planner.amount_made(stage.recipe, stage.item)
  local sizes = {[stage.machine] = recipe_tree.machine_size_of(stage)}
  local beacon = beacon_of(stage, plan)
  if beacon then
    sizes[beacon] = constants.BEACON_SIZE
  end
  return {
    output = plan.output_per_minute, raws = {{name = taken.name, amount = crafts * taken.amount}}, fluids = {[taken.name] = true},
    summaries = fluid_row_kind.summaries_of(stage, plan),
    build = function()
      local entities, entries = fluid_row.build(fluid_row_kind.fluid_row_build(job, stage, plan.machines, plan.speed_modules, plan.beaconed))
      fluid_row.turn(entities, entries, stage.machine, sizes[stage.machine], beacon)
      return plants_block.of_fluid_row({entities = entities, entries = entries}, taken.name, sizes,
        {pole = job.names.pole, pipe = shared_names.required(job.names, "pipe")})
    end,
  }
end

-- What the generator asks of this kind (see `bpgen.Kind`).
---@param job bpgen.Job
---@return LocalisedString|nil
function fluid_row_kind.problem(job)
  return fluid_row_kind.fluid_row_problem(job, job.root)
end

---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function fluid_row_kind.max_rate(job)
  return planner.max_fluid_row_rate(fluid_row_request(job))
end

fluid_row_kind.generate = generate_fluid_row
fluid_row_kind.plan_block = plan_fluid_row_block

return fluid_row_kind
