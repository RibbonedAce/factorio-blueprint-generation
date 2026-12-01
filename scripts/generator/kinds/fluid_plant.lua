-- scripts/generator/kinds/fluid_plant.lua
-- The kind of an item that plants make from fluids, with the row of machines that makes one of them (scripts/fluid_plant.lua), also as a part of
-- another blueprint. Part of the generator (scripts/generator.lua).

local config = require("scripts.config")
local constants = require("scripts.constants")
local planner = require("scripts.planner")
local layout = require("scripts.layout")
local output_side = require("scripts.output_side")
local fluid_row = require("scripts.fluid_row")
local fluid_plant = require("scripts.fluid_plant")
local plants_block = require("scripts.plants_block")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game_data")
local recipe_tree = require("scripts.generator.recipe_tree")
local fluid_row_kind = require("scripts.generator.kinds.fluid_row")
local module_data = require("scripts.generator.module_data")

local fluid_plant_kind = {}

-- Whether a wire of the blueprint reaches from one pole beside the output inserters of the plants to the next, which stand where they do
-- beside the assembling machines (scripts/output_side.lua). That the pole reaches the inserters it stands beside is `poles_fit_row`'s
-- (two tiles: the plants come with a row of refineries, which needs the same), so it is not asked again. The final plants of a chain are
-- the same machine as the plants of its first part, which are asked, so they are not asked again either.
---@param names bpgen.SharedNames
---@param size integer  the machine's size
---@return boolean
local function poles_fit_plant(names, size)
  return names.pole_wire_distance >= output_side.longest_wire(size, layout.pole_reach(names.pole_supply_distance))
end

-- Cracking asks both of these of the plants of its leftover (scripts/generator/kinds/cracking.lua).
fluid_plant_kind.poles_fit_plant = poles_fit_plant

-- Whether the index is one of the two input fluid boxes of a plant that takes two fluids.
---@param index integer|nil
---@return boolean
local function is_input_box(index)
  return index == 1 or index == 2
end

-- Which input fluid box of a plant takes each fluid of a recipe that takes two: the one the recipe says (`fluidbox_index`) or else the
-- order of the fluid. Gives the box of the fluid the machines of the row make (`made`) and of the other one, or nil when they are
-- not the two boxes. For a recipe of one fluid, nil.
---@param recipe bpgen.Recipe
---@param made string  the name of the fluid the machines of the row make
---@return {source: integer, supplied: integer}|nil
local function plant_fluid_boxes(recipe, made)
  local boxes = {}
  for order, fluid in ipairs(recipe.fluids) do
    boxes[fluid.name == made and "source" or "supplied"] = fluid.fluidbox_index or order
  end
  local source, supplied = boxes.source, boxes.supplied
  if is_input_box(source) and is_input_box(supplied) and source ~= supplied then
    return boxes
  end
  return nil
end

-- The reason a plant that takes two fluids cannot be built, as a message for the player, or nil: the recipe puts the fluids in the
-- two input boxes of the machine, whose connections are at its top and bottom rows, and the game has the pipe that goes under.
---@param job bpgen.Job
---@param stage bpgen.StageData  the step of the recipe picked
---@param rows bpgen.FluidRows
---@return LocalisedString|nil
local function two_fluids_problem(job, stage, rows)
  local size = stage.machine_size --[[@as integer]]
  local boxes = game_data.fluid_boxes_of(stage)
  if not (plant_fluid_boxes(stage.recipe, job.made_fluid --[[@as string]]) and fluid_plant.two_input_rows(boxes, size, rows)) then
    return messages.fluid_row_pipes(stage.item)
  end
  if not game_data.all_exist({job.names.pipe_to_ground}) then
    return messages.missing_prototype()
  end
  return nil
end

-- The reason the plant itself (not the machines that make its fluid) cannot be built, as a message for the player, or nil: its
-- recipe, the rows of its pipe connections, and the pole.
---@param job bpgen.Job
---@param stage bpgen.StageData  the step of the recipe picked
---@return LocalisedString|nil
local function plant_problem(job, stage)
  if not planner.is_plant_recipe(stage.recipe, stage.item) then
    return messages.fluid_row_recipe(stage.item)
  end
  local rows = fluid_row_kind.fluid_rows_of(stage)
  if not rows then
    return messages.fluid_row_pipes(stage.item)
  end
  local problem = #stage.recipe.fluids == 2 and two_fluids_problem(job, stage, rows)
  if problem then
    return problem
  end
  if #stage.recipe.ingredients == 1 and not game_data.all_exist({job.names.pipe_to_ground}) then
    return messages.missing_prototype()
  end
  if not poles_fit_plant(job.names, stage.machine_size --[[@as integer]]) then
    return messages.fluid_row_poles(stage.item)
  end
  return nil
end

-- The reason an item cannot be made from a fluid in plants, with the machines that make the fluid, as a message for the player, or
-- nil: the row of machines that make the fluid, and the machines and the pipe of the plants, fit.
---@param job bpgen.Job
---@return LocalisedString|nil
function fluid_plant_kind.fluid_plant_problem(job)
  if job.maker.item ~= job.made_fluid then
    return messages.fluid_row_recipe(job.made_fluid --[[@as string]])
  end
  return fluid_row_kind.fluid_row_problem(job, job.maker) or fluid_row_kind.fluid_row_machine_problem(job, job.root) or plant_problem(job, job.root)
end

-- How many output inserters the plants of a step may have: the two that the winding output belt serves for machines of 3 x 3, as for the
-- assembling machines (see scripts/output_side.lua); otherwise one.
---@param stage bpgen.StageData
---@return integer
function fluid_plant_kind.output_inserters_max(stage)
  return stage.machine_size == constants.WINDING_MACHINE_SIZE and constants.WINDING_OUTPUT_INSERTERS or 1
end

-- Whether the plants of a step may take faster inserters than the plain one: when speed modules can go in their machines,
-- which can then make more than plain inserters move.
---@param stage bpgen.StageData
---@return boolean
local function takes_speed(stage)
  return stage.modules ~= nil and stage.modules.speed ~= nil
end

-- What each faster inserter the force has researched moves a minute, for plants that may take one; nil for others.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return {fast?: number, bulk?: number}|nil
local function faster_rates(job, stage)
  if not takes_speed(stage) then
    return nil
  end
  local rates = {}
  for tier, inserter in pairs({fast = job.fast_inserter, bulk = job.bulk_inserter}) do
    rates[tier] = planner.inserter_items_per_minute(inserter.rotation_speed, inserter.stack_size, job.belt_speed)
  end
  return rates
end

fluid_plant_kind.faster_rates = faster_rates

-- The faster inserters the force has researched, slowest first, for plants of two items that may take one; nil for others.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return bpgen.HandInserter[]|nil
function fluid_plant_kind.faster_inserters(job, stage)
  if not takes_speed(stage) then
    return nil
  end
  local faster = {}
  for _, tier in ipairs({"fast", "bulk"}) do
    local inserter = job[tier .. "_inserter"]
    if inserter then
      faster[#faster + 1] = {tier = tier, rotation_speed = inserter.rotation_speed, stack_size = inserter.stack_size}
    end
  end
  return faster
end

-- The prototype name of the inserter of a tier.
---@param names bpgen.SharedNames
---@param tier bpgen.InserterTier
---@return string
function fluid_plant_kind.inserter_name(names, tier)
  local by_tier = {plain = names.inserter, fast = names.fast_inserter, bulk = names.bulk_inserter}
  return assert(by_tier[tier], "generator: no inserter for the tier " .. tostring(tier))
end

-- What the planner is asked for plants that make an item from a fluid, and the machines that make the fluid.
---@param job bpgen.Job
---@return bpgen.FluidPlantRequest
function fluid_plant_kind.fluid_plant_request(job)
  local stage, maker = job.root, job.maker
  local plain = job.inserter
  local with_item = #stage.recipe.ingredients == 1
  local lane = planner.lane_items_per_minute(job.belt_speed)
  return {
    product = stage.item, recipe = stage.recipe, machine_speed = stage.machine_speed, slower_speeds = stage.slower_speeds,
    maker_recipe = maker.recipe, maker_speed = maker.machine_speed, maker_slower_speeds = maker.slower_speeds, rate_per_minute = job.rate_per_minute,
    makers_that_fit = fluid_row_kind.machines_that_fit(maker), plants_that_fit = fluid_row_kind.machines_that_fit(stage),
    lane_items_per_minute = lane, output_inserters_max = fluid_plant_kind.output_inserters_max(stage),
    inserter_items_per_minute = planner.inserter_items_per_minute(plain.rotation_speed, plain.stack_size, job.belt_speed),
    input_inserter_items_per_minute = with_item and planner.inserter_items_per_minute(plain.rotation_speed, plain.stack_size, job.belt_speed) or nil,
    item_belt_items_per_minute = with_item and 2 * lane or nil, faster_inserters = faster_rates(job, stage),
  }
end

-- What `fluid_plant.build` is asked for: `fluid_plant_problem` has already checked the machines.
---@param job bpgen.Job
---@param plan bpgen.FluidPlantPlan
---@return bpgen.FluidPlantBuild
function fluid_plant_kind.fluid_plant_build(job, plan)
  local stage = job.root
  local size = recipe_tree.machine_size_of(stage)
  local boxes = game_data.fluid_boxes_of(stage)
  return {
    makers = fluid_row_kind.fluid_row_build(job, job.maker, plan.makers, plan.maker_speed_modules),
    plants = {
      machine = stage.machine, recipe = stage.recipe.name, size = size, count = plan.plants, boxes = boxes,
      rows = assert(fluid_row.rows_of(boxes, size), "generator: the pipe connections of the machine are not in rows"),
      fluid_boxes = #stage.recipe.fluids == 2 and plant_fluid_boxes(stage.recipe, job.made_fluid --[[@as string]]) or nil,
      modules = module_data.requests(stage, plan.plants, plan.speed_modules),
    },
    inserter = job.names.inserter, belt = job.names.belt, output_inserters = plan.output_inserters, output_winds = plan.output_winds,
    output_inserter = fluid_plant_kind.inserter_name(job.names, plan.output_tier),
    item_inserter = fluid_plant_kind.inserter_name(job.names, plan.input_tier),
    item_input = #stage.recipe.ingredients == 1 or nil,
    pipe_to_ground = job.names.pipe_to_ground, underground_reach = config.pipe_to_ground_reach, pump = job.names.pump,
  }
end

-- What the blueprint takes a minute of what comes in: the fluid the machines of the row take, then the fluid that comes in beside the
-- plants and the item, when they take them.
---@param job bpgen.Job
---@param plan bpgen.FluidPlantPlan
---@return bpgen.RawAmount[]
local function plant_raws(job, plan)
  local taken = {{name = job.maker.recipe.fluids[1].name, amount = plan.source_per_minute}}
  for _, list in ipairs({plan.supplied, plan.items}) do
    for _, brought in ipairs(list) do
      taken[#taken + 1] = brought
    end
  end
  return taken
end

-- Plants for the item asked for, with the machines that make the fluid they take, and the words for the player: what the blueprint
-- makes and the fluid it takes in a minute.
---@param job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
local function generate_fluid_plant(job)
  local plan, reason, max_rate = planner.plan_fluid_plant(fluid_plant_kind.fluid_plant_request(job))
  if not plan then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plan
    return nil, messages.plan_problem(reason, max_rate)
  end
  local entities, entries = fluid_plant.build(fluid_plant_kind.fluid_plant_build(job, plan))
  local supplied, item = plan.supplied[1], plan.items[1]
  finishing.add_inlet_labels(job, entities, entries.inlets, {
    input = {name = job.maker.recipe.fluids[1].name, type = "fluid"}, supplied = supplied and {name = supplied.name, type = "fluid"},
    items = item and {name = item.name, type = "item"},
  }, fluid_row_kind.row_sizes(job))
  finishing.add_row_lights(job, entities, entries.inlets, fluid_row_kind.row_sizes(job))
  local taken = plant_raws(job, plan)
  local summaries = {{machines = plan.makers, machine = job.maker.machine}, {machines = plan.plants, machine = job.root.machine}}
  return {
    entities = entities,
    description = messages.description(job.item_name, plan.output_per_minute, summaries),
    message = messages.ready(plan.output_per_minute, job.root.item, taken, item and {item.name} or nil),
  }
end

-- The names of the fluids of a part made in plants that come in by a pipe, as a set, and the same by the key of the start of each pipe.
---@param things table<string, {name: string, type: "item"|"fluid"}>  what comes in at each entry, by key
---@return table<string, string> by_key
---@return table<string, true> names
function fluid_plant_kind.fluids_of(things)
  local by_key, names = {}, {}
  for key, thing in pairs(things) do
    if thing.type == "fluid" then
      by_key[key], names[thing.name] = thing.name, true
    end
  end
  return by_key, names
end

-- Plants that make an item from a fluid and an item (plastic bar), with the machines that make the fluid, planned for the rate of the job.
---@param job bpgen.Job
---@return bpgen.PlannedBlock
local function plan_fluid_plant_block(job)
  local plan = assert(planner.plan_fluid_plant(fluid_plant_kind.fluid_plant_request(job)), "generator: the plants cannot make what the recipe asks of them, though the most they make said they can")
  local item = plan.items[1]
  local by_key, names = fluid_plant_kind.fluids_of({
    input = {name = job.maker.recipe.fluids[1].name, type = "fluid"}, supplied = plan.supplied[1] and {name = plan.supplied[1].name, type = "fluid"},
  })
  local sizes = {[job.maker.machine] = recipe_tree.machine_size_of(job.maker), [job.root.machine] = recipe_tree.machine_size_of(job.root)}
  local feeds = {items = item and {items = {{name = item.name, amount = item.amount}}} or nil}
  return {
    output = plan.output_per_minute, raws = plant_raws(job, plan), fluids = names, summaries ={{machines = plan.makers, machine = job.maker.machine}, {machines = plan.plants, machine = job.root.machine}},
    build = function() return plants_block.of_fluid_plant(fluid_plant.build_block(fluid_plant_kind.fluid_plant_build(job, plan)), by_key, feeds, sizes) end,
  }
end

-- What the generator asks of this kind (see `bpgen.Kind`).
---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function fluid_plant_kind.max_rate(job)
  return planner.max_fluid_plant_rate(fluid_plant_kind.fluid_plant_request(job))
end

fluid_plant_kind.problem = fluid_plant_kind.fluid_plant_problem
fluid_plant_kind.generate = generate_fluid_plant
fluid_plant_kind.plan_block = plan_fluid_plant_block

return fluid_plant_kind
