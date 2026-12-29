-- scripts/generator/kinds/fluid_plant.lua
-- The kind of an item that plants make from fluids, with the row of machines that makes one of them (scripts/layout/plants/fluid_plant.lua), also as a part of
-- another blueprint. Part of the generator (scripts/generator.lua).

local constants = require("scripts.core.constants")
local planner = require("scripts.planner")
local layout = require("scripts.layout")
local output_side = require("scripts.layout.output_side")
local fluid_row = require("scripts.layout.plants.fluid_row")
local fluid_plant = require("scripts.layout.plants.fluid_plant")
local plants_block = require("scripts.layout.plants.plants_block")
local accounting = require("scripts.generator.accounting")
local belt_flow = require("scripts.generator.belts.belt_flow")
local dispatch = require("scripts.generator.dispatch")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game.game_data")
local job_reader = require("scripts.generator.job_reader")
local recipe_tree = require("scripts.generator.recipes.tree")
local fluid_row_kind = require("scripts.generator.kinds.fluid_row")
local module_data = require("scripts.generator.game.module_data")

local fluid_plant_kind = {}

-- Whether a wire of the blueprint reaches from one pole beside the output inserters of the plants to the next, which stand where they do
-- beside the assembling machines (scripts/layout/output_side.lua). That the pole reaches the inserters it stands beside is `poles_fit_row`'s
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
    return boxes --[[@as {source: integer, supplied: integer}]] -- both are boxes 1 or 2, as `is_input_box` has just said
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

-- The step that makes the fluid the plants take, which every job of a fluid plant has (it is optional on `bpgen.Job`, which every kind reads).
---@param job bpgen.Job
---@return bpgen.StageData
local function maker_of(job)
  return (assert(job.maker, "generator: the job of a fluid plant has no step that makes its fluid"))
end

-- The reason the machines that make the fluid cannot be built, as a message for the player, or nil: a row of the machines of one recipe, or the
-- oil blueprint that makes it with the other oils cracked into it.
---@param job bpgen.Job
---@return LocalisedString|nil
local function makers_problem(job)
  if job.maker_part then
    return dispatch.problem(job.maker_part)
  end
  return fluid_row_kind.fluid_row_problem(job, maker_of(job))
end

-- The reason an item cannot be made from a fluid in plants, with the machines that make the fluid, as a message for the player, or
-- nil: the machines that make the fluid, and the machines and the pipe of the plants, fit.
---@param job bpgen.Job
---@return LocalisedString|nil
function fluid_plant_kind.fluid_plant_problem(job)
  if maker_of(job).item ~= job.made_fluid then
    return messages.fluid_row_recipe(job.made_fluid --[[@as string]])
  end
  return makers_problem(job) or fluid_row_kind.fluid_row_machine_problem(job, job.root) or plant_problem(job, job.root)
end

-- The fluid that comes in at the entry of the machines that make the fluid, which is not water: what a row of them takes, or what the source of the
-- oil blueprint takes in its second box (its first is the water, see `cracking.build`).
---@param job bpgen.Job
---@return string
function fluid_plant_kind.maker_input(job)
  local fluids = maker_of(job).recipe.fluids
  if not job.maker_part then
    return assert(fluids[1], "generator: the recipe that makes the fluid takes no fluid").name
  end
  for place, fluid in ipairs(fluids) do
    if (fluid.fluidbox_index or place) == 2 then
      return fluid.name
    end
  end
  error("generator: the source of the oil blueprint takes nothing in its second box")
end

-- How many output inserters the plants of a step may have: the two that the winding output belt serves for machines of 3 x 3, as for the
-- assembling machines (see scripts/layout/output_side.lua); otherwise one.
---@param stage bpgen.StageData
---@return integer
function fluid_plant_kind.output_inserters_max(stage)
  return stage.machine_size == constants.WINDING_MACHINE_SIZE and constants.WINDING_OUTPUT_INSERTERS or 1
end

-- What each faster inserter the force has researched moves a minute. The plants choose theirs as the assembling machines
-- do (see `inserter_flow.tier_for`): the slowest of which one moves their items, else the best.
---@param job bpgen.Job
---@return {fast?: number, bulk?: number}
local function faster_rates(job)
  local rates = {}
  for tier, inserter in pairs({fast = job.fast_inserter, bulk = job.bulk_inserter}) do
    rates[tier] = planner.inserter_items_per_minute(inserter.rotation_speed, inserter.stack_size, job.belt_speed)
  end
  return rates
end

fluid_plant_kind.faster_rates = faster_rates

-- The faster inserters the force has researched, slowest first, which plants of two items choose from as the assembling
-- machines do.
---@param job bpgen.Job
---@return bpgen.HandInserter[]
function fluid_plant_kind.faster_inserters(job)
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
  return (assert(by_tier[tier], "generator: no inserter for the tier " .. tostring(tier)))
end

-- What the planner is asked of a maker that is the oil blueprint (a block of several columns of machines): the fluid it makes, the most of it a
-- minute, and what it makes of it, planned as a part of the blueprint, when asked for some.
---@param job bpgen.Job  with a `maker_part`
---@return {maker_fluid: string, maker_most: number, maker_supply: fun(fluid_per_minute: number): bpgen.MakerSupply}
local function block_maker(job)
  local part = job.maker_part --[[@as bpgen.Job]]
  return {
    maker_fluid = assert(job.made_fluid, "generator: the job of a fluid plant does not say which fluid it makes"),
    maker_most = assert(dispatch.max_rate_of(part), "generator: the oil blueprint says no most that it makes"),
    maker_supply = function(fluid_per_minute)
      local block = dispatch.plan_whole_block(job_reader.part_of(part, {rate_per_minute = fluid_per_minute}))
      return {output = block.output, block = block}
    end,
  }
end

-- What lets the planner build the plants, and the row of machines that makes their fluid, with beacons between the machines of each pair, when the
-- force has them (the oil blueprint that makes the fluid for the plants has its own).
---@param job bpgen.Job
---@param request bpgen.FluidPlantRequest
local function add_beacons(job, request)
  local stage, maker = job.root, maker_of(job)
  if stage.boosted_speed then
    request.boosted_speed, request.beaconed_that_fit = stage.boosted_speed, fluid_row_kind.beaconed_that_fit(stage)
    request.energy_beacon = stage.energy_beacon
  end
  if maker.boosted_speed and not job.maker_part then
    request.maker_boosted_speed, request.makers_beaconed_that_fit = maker.boosted_speed, fluid_row_kind.beaconed_that_fit(maker)
    request.maker_energy_beacon = maker.energy_beacon
  end
end

-- What the planner is asked for plants that make an item from a fluid, and the machines that make the fluid.
---@param job bpgen.Job
---@return bpgen.FluidPlantRequest
function fluid_plant_kind.fluid_plant_request(job)
  local stage, maker = job.root, maker_of(job)
  local plain = job.inserter
  local with_item = #stage.recipe.ingredients == 1
  local lane = planner.lane_items_per_minute(job.belt_speed)
  local request = {
    product = stage.item, recipe = stage.recipe, machine_speed = stage.machine_speed, slower_speeds = stage.slower_speeds,
    maker_recipe = maker.recipe, maker_speed = maker.machine_speed, maker_slower_speeds = maker.slower_speeds, rate_per_minute = job.rate_per_minute,
    makers_that_fit = fluid_row_kind.machines_that_fit(maker), plants_that_fit = fluid_row_kind.machines_that_fit(stage),
    lane_items_per_minute = lane, output_inserters_max = fluid_plant_kind.output_inserters_max(stage),
    inserter_items_per_minute = planner.inserter_items_per_minute(plain.rotation_speed, plain.stack_size, job.belt_speed),
    input_inserter_items_per_minute = with_item and planner.inserter_items_per_minute(plain.rotation_speed, plain.stack_size, job.belt_speed) or nil,
    item_belt_items_per_minute = with_item and 2 * lane or nil, faster_inserters = faster_rates(job),
  }
  for key, value in pairs(job.maker_part and block_maker(job) or {}) do
    request[key] = value
  end
  add_beacons(job, request)
  return request
end

-- The plan of a recipe in plants and the machines that make its fluid: what the planner gives. For the oil blueprint as the maker, what it
-- takes comes in the plan as `source_per_minute` (the crude oil) and `supplied` (the water, with that of the plants), as for a row of machines.
---@param job bpgen.Job
---@return bpgen.FluidPlantPlan|nil
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
function fluid_plant_kind.plan(job)
  local plan, reason, max_rate = planner.plan_fluid_plant(fluid_plant_kind.fluid_plant_request(job))
  if not (plan and plan.maker_block) then
    return plan, reason, max_rate
  end
  local brought, input = {}, fluid_plant_kind.maker_input(job)
  for _, raw in ipairs(plan.maker_block.raws) do
    if raw.name == input then
      plan.source_per_minute = raw.amount
    else
      brought[#brought + 1] = raw
    end
  end
  plan.supplied = accounting.merged_raws({brought, plan.supplied})
  return plan, nil, nil
end

-- The machines that make the fluid of a plan, for the description of the blueprint.
---@param job bpgen.Job
---@param plan bpgen.FluidPlantPlan
---@return bpgen.StageSummary[]
function fluid_plant_kind.maker_summaries(job, plan)
  if plan.maker_block then
    return plan.maker_block.summaries
  end
  return fluid_row_kind.summaries_of(maker_of(job), {machines = plan.makers, beaconed = plan.makers_beaconed} --[[@as bpgen.FluidRowPlan]]) -- only the counts are read
end

-- The plants of a plan for the description of the blueprint, and their beacons.
---@param job bpgen.Job
---@param plan bpgen.FluidPlantPlan
---@return bpgen.StageSummary[]
function fluid_plant_kind.plant_summaries(job, plan)
  return fluid_row_kind.summaries_of(job.root, {machines = plan.plants, beaconed = plan.plants_beaconed} --[[@as bpgen.FluidRowPlan]]) -- only the counts are read
end

-- The names the layout builds the pipes and the poles of the plants with, for plants beside a block that makes the fluid (a row of machines
-- carries them).
---@param job bpgen.Job
---@return bpgen.FluidRowBuild
local function names_of(job)
  local names = job.names
  return {pipe = names.pipe, pole = names.pole, pole_supply_distance = names.pole_supply_distance, pole_wire_distance = names.pole_wire_distance} --[[@as bpgen.FluidRowBuild]]
end

-- The plants of a plan as `fluid_plant.build` takes them, starting at the row `top` (the first row of the pipe of the block that makes the fluid, or
-- nil when a row of machines does).
---@param job bpgen.Job
---@param plan bpgen.FluidPlantPlan
---@param top integer|nil
---@return bpgen.FluidPlantBuild["plants"]
local function plants_of(job, plan, top)
  local stage = job.root
  local size = recipe_tree.machine_size_of(stage)
  local boxes = game_data.fluid_boxes_of(stage)
  return {
    machine = stage.machine, recipe = stage.recipe.name, size = size, count = plan.plants, boxes = boxes,
    rows = assert(fluid_row.rows_of(boxes, size), "generator: the pipe connections of the machine are not in rows"),
    fluid_boxes = #stage.recipe.fluids == 2 and plant_fluid_boxes(stage.recipe, job.made_fluid --[[@as string]]) or nil,
    modules = module_data.requests(stage, plan.plants, plan.speed_modules), top = top, beacon = module_data.beacon_shape(stage, plan.plants_beaconed),
  } --[[@as bpgen.FluidPlantBuild["plants"] ]] -- the pipes and the poles of the plants are those of `names_of` or of the row, added by `fluid_plant.build`
end

-- The rows the plants of a plan take one under the other: their machines, and the rows of the beacons between the pairs.
---@param stage bpgen.StageData
---@param plan bpgen.FluidPlantPlan
---@return integer
local function plant_rows(stage, plan)
  local size = recipe_tree.machine_size_of(stage)
  return plan.plants * size + (plan.plants_beaconed and math.floor(plan.plants / 2) * constants.BEACON_SIZE or 0)
end

-- What `fluid_plant.build` is asked for: `fluid_plant_problem` has already checked the machines.
---@param job bpgen.Job
---@param plan bpgen.FluidPlantPlan
---@return bpgen.FluidPlantBuild
function fluid_plant_kind.fluid_plant_build(job, plan)
  local stage = job.root
  local block = plan.maker_block and plan.maker_block.build({beside_rows = plant_rows(stage, plan)})
  return {
    makers = block and names_of(job) or fluid_row_kind.fluid_row_build(job, maker_of(job),
      assert(plan.makers, "generator: a plan without a block that makes the fluid has the machines that make it"), plan.maker_speed_modules, plan.makers_beaconed),
    maker_block = block,
    plants = plants_of(job, plan, block and block.product.first_row),
    inserter = job.names.inserter, belt = job.names.belt, output_inserters = plan.output_inserters, output_winds = plan.output_winds,
    output_inserter = fluid_plant_kind.inserter_name(job.names, plan.output_tier),
    item_inserter = fluid_plant_kind.inserter_name(job.names, plan.input_tier),
    item_input = #stage.recipe.ingredients == 1 or nil,
    pipe_to_ground = job.names.pipe_to_ground, underground_reach = job.names.pipe_to_ground_reach, pump = job.names.pump,
  }
end

-- What the blueprint takes a minute of what comes in: the fluid the machines of the row take, then the fluid that comes in beside the
-- plants and the item, when they take them.
---@param job bpgen.Job
---@param plan bpgen.FluidPlantPlan
---@return bpgen.RawAmount[]
local function plant_raws(job, plan)
  local taken = {{name = fluid_plant_kind.maker_input(job), amount = plan.source_per_minute}}
  for _, list in ipairs({plan.supplied, plan.items}) do
    for _, brought in ipairs(list) do
      taken[#taken + 1] = brought
    end
  end
  return taken
end

-- What comes in at each entry of the plants: the fluid the machines of the row take, then the fluid that comes in beside the plants and the item,
-- when they take them.
---@param job bpgen.Job
---@param plan bpgen.FluidPlantPlan
---@return table<string, {name: string, type: "item"|"fluid"}>
local function inlet_things(job, plan)
  ---@type table<string, {name: string, type: "item"|"fluid"}>
  local things = {input = {name = fluid_plant_kind.maker_input(job), type = "fluid"}}
  local supplied, item = plan.supplied[1], plan.items[1]
  if supplied then
    things.supplied = {name = supplied.name, type = "fluid"}
  end
  if item then
    things.items = {name = item.name, type = "item"}
  end
  return things
end

-- Plants for the item asked for, with the machines that make the fluid they take, and the words for the player: what the blueprint
-- makes and the fluid it takes in a minute.
---@param job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
local function generate_fluid_plant(job)
  local plan, reason, max_rate = fluid_plant_kind.plan(job)
  if not plan then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plan
    return nil, messages.plan_problem(reason, max_rate)
  end
  local entities, entries = fluid_plant.build(fluid_plant_kind.fluid_plant_build(job, plan))
  local item = plan.items[1]
  finishing.add_product_chest(job, entities, fluid_row_kind.row_sizes(job), plan.output_per_minute)
  local supplies = finishing.add_inlet_labels(job, entities, entries.inlets, inlet_things(job, plan), fluid_row_kind.row_sizes(job))
  finishing.add_row_lights(job, entities, entries.inlets, fluid_row_kind.row_sizes(job))
  local taken = plant_raws(job, plan)
  local summaries = accounting.merged_summaries({fluid_plant_kind.maker_summaries(job, plan), fluid_plant_kind.plant_summaries(job, plan)})
  return {
    entities = entities,
    description = messages.description(job.item_name, plan.output_per_minute, summaries),
    message = messages.ready(plan.output_per_minute, job.root.item, taken, item and {item.name} or nil),
    inputs = supplies,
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

-- Plants that make an item from a fluid and an item (plastic bar), with the machines that make the fluid, planned for the rate of the job. Nil when the
-- plants cannot make the rate with the belts of a tier of their own that the job has (a slower belt makes the inserters slower).
---@param job bpgen.Job
---@return bpgen.PlannedBlock|nil
local function plan_fluid_plant_block(job)
  local plan = fluid_plant_kind.plan(job)
  if not plan then
    assert(job.tiered, "generator: the plants cannot make what the recipe asks of them, though the most they make said they can")
    return nil
  end
  local item = plan.items[1]
  local by_key, names = fluid_plant_kind.fluids_of(inlet_things(job, plan)) -- the item has no pipe: only its fluids are read
  local sizes = fluid_row_kind.row_sizes(job)
  sizes[job.root.machine] = recipe_tree.machine_size_of(job.root)
  ---@type table<string, bpgen.Feed>
  local feeds = {}
  if item then
    feeds.items = {items = {{name = item.name, amount = item.amount}}}
  end
  return {
    output = plan.output_per_minute, raws = plant_raws(job, plan), fluids = names,
    summaries = accounting.merged_summaries({fluid_plant_kind.maker_summaries(job, plan), fluid_plant_kind.plant_summaries(job, plan)}),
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

-- The most items a minute on a belt of the blueprint: what the plants make and the item they take, or nil when they cannot make the rate (`bpgen.Kind.belt_flow`).
---@param job bpgen.Job
---@return number|nil
function fluid_plant_kind.belt_flow(job)
  local block = plan_fluid_plant_block(job)
  return block and belt_flow.of_block(block) or nil
end

fluid_plant_kind.problem = fluid_plant_kind.fluid_plant_problem
fluid_plant_kind.generate = generate_fluid_plant
fluid_plant_kind.plan_block = plan_fluid_plant_block

return fluid_plant_kind
