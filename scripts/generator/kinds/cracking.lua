-- scripts/generator/kinds/cracking.lua
-- The kind of a recipe whose other products are cracked, and what is left of them turned into an item, for the one asked for
-- (`recipe_choices.cracking`: each of the three fluids of advanced oil processing and of coal liquefaction), and of a recipe that takes one of
-- those fluids (`recipe_choices.cracked_supply`: lubricant, the two crackings and the solid fuel of light and of heavy oil), whose plants are
-- the consumer of that blueprint, of the kind `cracking_fit.consumer_kind_of` says: the oil recipe's column of
-- machines (the source), the columns that crack, the consumer's plants and the plants of the leftover, planned by
-- scripts/planner/fluids/cracking.lua and laid out by scripts/layout/oil/cracking.lua, with what comes in by pipe at the top left corner. Coal
-- liquefaction has the boilers that make the steam its source takes (found in the game by scripts/generator/parts/boilers.lua, read by scripts/generator/game/steam_data.lua)
-- and a belt of coal that comes in with the pipes (scripts/layout/oil/liquefaction.lua). Part of the generator (scripts/generator.lua).

local config = require("scripts.core.config")
local constants = require("scripts.core.constants")
local planner = require("scripts.planner")
local cracking = require("scripts.layout.oil.cracking")
local corner_entries = require("scripts.layout.inputs.corner_entries")
local poles = require("scripts.layout.finishing.poles")
local grid = require("scripts.core.grid")
local inputs = require("scripts.layout.inputs.inputs")
local layout = require("scripts.layout")
local liquefaction = require("scripts.layout.oil.liquefaction")
local plants_block = require("scripts.layout.plants.plants_block")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game.game_data")
local recipe_tree = require("scripts.generator.recipes.tree")
local module_data = require("scripts.generator.game.module_data")
local fluid_row_kind = require("scripts.generator.kinds.fluid_row")
local fluid_plant_kind = require("scripts.generator.kinds.fluid_plant")
local shared_names = require("scripts.core.shared_names")

local cracking_kind = {}

-- The job of a cracking blueprint, which always has the step of the oil recipe and the steps that crack (they are optional on `bpgen.Job`, which every kind reads).
---@class bpgen.CrackingJob : bpgen.Job
---@field source bpgen.StageData
---@field cracking bpgen.StageData[]

-- The job as that of a cracking blueprint, or a stop when it has no oil recipe or no steps that crack.
---@param job bpgen.Job
---@return bpgen.CrackingJob
local function cracking_job(job)
  assert(job.source and job.cracking, "generator: the job of a cracking blueprint has no oil recipe or no steps that crack")
  return job --[[@as bpgen.CrackingJob]]
end

local cracking_fit = require("scripts.generator.cracking_fit")
local consumer_kind_of, fluid_consumer_of, stages_of = cracking_fit.consumer_kind_of, cracking_fit.fluid_consumer_of, cracking_fit.stages_of
local fluids_by_box, product_box, amount_in = cracking_fit.fluids_by_box, cracking_fit.product_box, cracking_fit.amount_in

-- The reason the belts and the boilers of coal liquefaction cannot be built, as a message for the player, or nil: the boiler, the splitter
-- and the underground belt exist, the force can build the last two, and the underground belt spans as far as the hop of the belt of the
-- refineries (see scripts/layout/oil/liquefaction.lua).
---@param job bpgen.CrackingJob
---@return LocalisedString|nil
local function liquefaction_problem(job)
  if not job.boilers then
    return nil
  end
  if not game_data.all_exist({job.boilers.machine, job.names.splitter, job.names.underground}) then
    return messages.missing_prototype()
  end
  local reach = prototypes.entity[job.names.underground].max_underground_distance
  local size = assert(job.source.machine_size, "generator: the oil recipe's machine has no size")
  if not (job.can_split_belts and reach and reach >= liquefaction.belt_reach(size)) then
    return messages.liquefaction_belts(job.item_name)
  end
  return nil
end

-- The reason the machines cannot be built with, as a message for the player, or nil: they are electric, square and of the shapes the
-- layout draws, their recipes put the fluids where it draws them, the pipes and the pump exist, the pole fits, and for coal liquefaction
-- the belts and the boilers can be built.
---@param job bpgen.Job
---@return LocalisedString|nil
function cracking_kind.problem(job)
  for _, stage in ipairs(stages_of(job)) do
    local problem = fluid_row_kind.fluid_row_machine_problem(job, stage)
    if problem then
      return problem
    end
  end
  if not cracking_fit.shapes_fit(job) then
    return messages.cracking_shapes(job.item_name)
  end
  if not game_data.all_exist({job.names.pipe_to_ground, job.names.pump}) then
    return messages.missing_prototype()
  end
  if not cracking_fit.poles_fit(job) then
    return messages.fluid_row_poles(job.item_name)
  end
  return liquefaction_problem(cracking_job(job))
end

-- What the planner is asked of a column of machines of a step.
---@param stage bpgen.StageData
---@param beaconed? boolean  whether the layout draws beacons between the machines of this column
---@return bpgen.CrackingStep
local function column_request(stage, beaconed)
  local length, size = config.fluid_pipeline_tiles - cracking.PIPE_ROWS, recipe_tree.machine_size_of(stage)
  local request = {
    recipe = stage.recipe, machine_speed = stage.machine_speed, slower_speeds = stage.slower_speeds,
    machines_that_fit = math.floor(length / size),
  }
  if beaconed and stage.boosted_speed then
    request.boosted_speed, request.beaconed_that_fit = stage.boosted_speed, planner.machines_that_fit_with_beacons(length, size)
    request.energy_beacon = stage.energy_beacon
  end
  return request
end

-- What the planner is asked of plants that make an item, their output side and what takes their item away: the leftover's, whose belt ends in
-- chests (`unloads`), or an item consumer's, whose belt leaves the blueprint with nothing on it.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@param unloads boolean
---@return bpgen.LeftoverRequest
local function plants_request(job, stage, unloads)
  local plain = job.inserter
  local unloader = unloads and game_data.unloader_of(job, stage.item)
  local request = column_request(stage, true) --[[@as bpgen.LeftoverRequest]]
  request.product, request.output_inserters_max = stage.item, fluid_plant_kind.output_inserters_max(stage)
  request.inserter_items_per_minute = planner.inserter_items_per_minute(plain.rotation_speed, plain.stack_size, job.belt_speed)
  request.faster_inserters = fluid_plant_kind.faster_rates(job)
  request.lane_items_per_minute = planner.lane_items_per_minute(job.belt_speed)
  request.unload_items_per_minute = unloader and unloader.rate or nil
  return request
end

-- What the planner is asked of the refineries of coal liquefaction besides what it asks of any column of machines: how many crafts a minute
-- the inserter at each refinery feeds with coal, the steam the recipe takes and what makes it, and how much coal a minute the belt brings in
-- (both its lanes), which the boilers' fuel is taken from too.
---@param job bpgen.CrackingJob  with boilers
---@param request bpgen.CrackingRequest
local function add_liquefaction(job, request)
  local boilers = job.boilers --[[@as bpgen.BoilerData]]
  local coal = assert(job.source.recipe.ingredients[1], "generator: the oil recipe of coal liquefaction takes no coal")
  request.source.crafts_fed = game_data.best_inserter_of(job).rate / coal.amount
  request.steam = {
    fluid = boilers.fluid, water = boilers.water, fuel = boilers.fuel, per_minute = boilers.per_minute, fuel_per_unit = boilers.fuel_per_unit,
  }
  request.belt_items_per_minute = 2 * planner.lane_items_per_minute(job.belt_speed)
end

-- What the planner is asked of the consumer: the plants that make a fluid, which it counts as a last cracking, or those that make an item, with an
-- output side whose belt leaves the blueprint.
---@param job bpgen.Job
---@param request bpgen.CrackingRequest
local function add_consumer(job, request)
  local fluid, item = fluid_consumer_of(job), cracking_fit.item_consumer_of(job)
  request.fluid_consumer = fluid and column_request(fluid, true) or nil
  request.item_consumer = item and plants_request(job, item, false) or nil
end

-- What the planner is asked for the job.
---@param job bpgen.CrackingJob
---@return bpgen.CrackingRequest
local function request_of(job)
  local steps = {}
  for position, stage in ipairs(job.cracking) do
    steps[position] = column_request(stage, true)
  end
  local request = {
    product = job.item_name, source = column_request(job.source, true), steps = steps, leftover = job.leftover and plants_request(job, job.leftover, true) or nil,
    rate_per_minute = job.rate_per_minute,
  }
  add_consumer(job, request)
  if job.boilers then
    add_liquefaction(job, request)
  end
  return request
end

-- The machines of a column as `cracking.build` takes them.
---@param stage bpgen.StageData
---@param column bpgen.CrackingColumn
---@return bpgen.CrackingMachines
local function machines_of(stage, column)
  return {
    machine = assert(stage.machine, "generator: a step of the cracking has no machine"),
    recipe = assert(stage.recipe.name, "generator: the recipe of a step of the cracking has no name"), count = column.machines,
    modules = module_data.requests(stage, column.machines, column.speed_modules), beacon = module_data.beacon_shape(stage, column.beaconed),
  }
end

-- What `cracking.build` is asked of plants that make an item, their output side and what takes their item away (see `plants_request`).
---@param job bpgen.Job
---@param stage bpgen.StageData
---@param column bpgen.LeftoverPlan
---@param unloads boolean
---@return bpgen.LeftoverBuild
local function plants_build(job, stage, column, unloads)
  local unloader = unloads and game_data.unloader_of(job, stage.item)
  local build = machines_of(stage, column) --[[@as bpgen.LeftoverBuild]]
  build.belt, build.inserter = job.names.belt, fluid_plant_kind.inserter_name(job.names, column.output_tier)
  build.inserters, build.winds = column.output_inserters, column.output_winds
  build.pole_reach = layout.pole_reach(job.names.pole_supply_distance)
  build.unloaders, build.chest = column.unloaders, unloads and game_data.chest_for(job, stage.item) or nil
  build.unloader = unloader and fluid_plant_kind.inserter_name(job.names, unloader.tier) or nil
  return build
end

-- What `cracking.build` is asked of the consumer: its machines, or for plants that make an item their output side as well. Nil without one.
---@param job bpgen.CrackingJob
---@param plan bpgen.CrackingPlan
---@return bpgen.CrackingMachines|bpgen.LeftoverBuild|nil
local function consumer_build(job, plan)
  local kind = consumer_kind_of(job)
  if kind == "item" then
    return plants_build(job, job.consumer --[[@as bpgen.StageData]], plan.consumer --[[@as bpgen.LeftoverPlan]], false)
  end
  return kind and machines_of(job.consumer --[[@as bpgen.StageData]], plan.steps[#job.cracking + 1]) or nil
end

-- What `cracking.build` is asked of the boilers, the belts and the inserters of coal liquefaction: as many boilers as the plan says, each
-- fed by a plain inserter (which moves more than a boiler burns), and at each refinery the best inserter the force has.
---@param job bpgen.CrackingJob  with boilers
---@param plan bpgen.CrackingPlan
---@return bpgen.LiquefactionBuild
local function liquefaction_build(job, plan)
  local boilers, plain = job.boilers --[[@as bpgen.BoilerData]], job.inserter
  assert(planner.inserter_items_per_minute(plain.rotation_speed, plain.stack_size, job.belt_speed) >= boilers.per_minute * boilers.fuel_per_unit,
    "generator: the plain inserter does not move as much fuel as a boiler burns at full load")
  local planned = assert(plan.boilers, "generator: the plan of coal liquefaction has no boilers")
  return {
    boilers = {machine = boilers.machine, count = planned.machines}, fuel_inserter = job.names.inserter,
    coal_inserter = fluid_plant_kind.inserter_name(job.names, game_data.best_inserter_of(job).tier),
    belt = job.names.belt, splitter = shared_names.required(job.names, "splitter"), underground = shared_names.required(job.names, "underground"),
  }
end

-- What `cracking.build` is asked for the machines of a plan.
---@param job bpgen.CrackingJob
---@param plan bpgen.CrackingPlan
---@return bpgen.CrackingBuild
local function build_of(job, plan)
  local steps = {}
  for position, stage in ipairs(job.cracking) do
    steps[position] = machines_of(stage, plan.steps[position])
  end
  return {
    product_box = product_box(job), source = machines_of(job.source, plan.source), steps = steps,
    consumer = consumer_build(job, plan), consumer_kind = consumer_kind_of(job),
    leftover = job.leftover and plants_build(job, job.leftover, assert(plan.leftover, "generator: the plan has no leftover for the step of one"), true) or nil,
    liquefaction = job.boilers and liquefaction_build(job, plan) or nil,
    pipe = shared_names.required(job.names, "pipe"), pipe_to_ground = shared_names.required(job.names, "pipe_to_ground"), pole = job.names.pole,
    pole_wire_distance = job.names.pole_wire_distance,
  }
end

-- Where a pipe (or, for the key "items", a belt) that comes in at the top left corner starts, for `corner_entries`.
---@param job bpgen.Job
---@param key string
---@param start {x: integer, y: integer}
---@return bpgen.EntryStart
local function entry_start(job, key, start)
  local belt = key == "items"
  return {key = key, x = start.x, y = start.y, name = belt and job.names.belt or shared_names.required(job.names, "pipe"), belt = belt or nil}
end

-- The entries at the top left corner, a pipe with a pump for each fluid that comes in and a belt for the item of coal liquefaction, wired
-- to the poles of the layout (with poles between them where a wire does not reach).
---@param job bpgen.Job
---@param entities bpgen.Entity[]
---@param starts {first: {x: integer, y: integer}, second: {x: integer, y: integer}, items?: {x: integer, y: integer}}
---@param groups bpgen.Entity[][]  the poles of the layout, in groups wired inside
---@param sizes table<string, integer|bpgen.MachineTiles>
---@return {key: string, x: integer, y: integer}[]
local function add_entries(job, entities, starts, groups, sizes)
  local pipes = {}
  for _, key in ipairs({"first", "second", "items"}) do
    if starts[key] then
      pipes[#pipes + 1] = entry_start(job, key, starts[key])
    end
  end
  local entries = corner_entries.add(entities, pipes, {pump = job.names.pump, pole = job.names.pole})
  for _, pole in ipairs(corner_entries.poles_of(entries)) do
    groups[#groups + 1] = {pole}
  end
  poles.join(groups, {
    entities = entities, taken = grid.taken_tiles(entities, function(entity) return inputs.footprint(entity, job.names, sizes) end),
    pole = job.names.pole, wire_distance = job.names.pole_wire_distance,
  })
  return entries
end

-- The summaries of the stages with that of the boilers before them.
---@param boilers bpgen.StageSummary
---@param summaries bpgen.StageSummary[]
---@return bpgen.StageSummary[]
local function boilers_first(boilers, summaries)
  local all = {boilers}
  for _, summary in ipairs(summaries) do
    all[#all + 1] = summary
  end
  return all
end

-- The sizes of the machines by name, and the machines of each column of the plan, in the order the fluids pass them (the boilers of coal
-- liquefaction, which make the steam, before the rest).
---@param job bpgen.CrackingJob
---@param plan bpgen.CrackingPlan
---@return table<string, integer|bpgen.MachineTiles> sizes
---@return bpgen.StageSummary[] summaries
local function machine_summaries(job, plan)
  local columns = {plan.source}
  for _, column in ipairs(plan.steps) do
    columns[#columns + 1] = column
  end
  columns[#columns + 1] = plan.leftover
  columns[#columns + 1] = plan.consumer
  local sizes, summaries = {}, {}
  for position, stage in ipairs(stages_of(job)) do
    local column = columns[position] --[[@as bpgen.CrackingColumn]] -- a column for every stage, in the order of `stages_of`
    sizes[stage.machine] = recipe_tree.machine_size_of(stage)
    summaries[#summaries + 1] = {machines = column.machines, machine = stage.machine}
    if column.beaconed then
      local beacon = assert(stage.beacon, "generator: a column with beacons has a step with no beacon")
      sizes[beacon.name] = constants.BEACON_SIZE
      summaries[#summaries + 1] = {machines = math.floor(column.machines / 2), machine = beacon.name}
    end
  end
  if job.boilers then
    sizes[job.boilers.machine] = liquefaction.BOILER_TILES
    summaries = boilers_first({machines = assert(plan.boilers, "generator: the plan of coal liquefaction has no boilers").machines, machine = job.boilers.machine}, summaries)
  end
  return sizes, summaries
end

-- The heavy oil that starts the refineries of coal liquefaction, which take it too: its name and how much, what one craft of each of them
-- takes.
---@param job bpgen.CrackingJob  with boilers
---@param plan bpgen.CrackingPlan
---@return string fluid
---@return number units
local function oil_seed_of(job, plan)
  local fluid = fluids_by_box(job.source.recipe.fluids)[1]
  return fluid, amount_in(job.source.recipe.fluids, fluid) * plan.source.machines
end

-- The words for the player: what the blueprint makes a minute, of the product and of the leftover's item, and the fluids it takes, and
-- for coal liquefaction the heavy oil that starts it.
---@param job bpgen.CrackingJob
---@param plan bpgen.CrackingPlan
---@return LocalisedString
local function ready_message(job, plan)
  local message
  if plan.leftover then
    local item = {name = assert(job.leftover, "generator: the plan has a leftover for a job with no step of one").item, amount = plan.leftover.per_minute}
    message = messages.ready_with_leftover(plan.output_per_minute, job.item_name, plan.taken, item)
  else
    message = messages.ready(plan.output_per_minute, job.item_name, plan.taken, nil)
  end
  if job.boilers then
    return messages.with_oil_seed(message, oil_seed_of(job, plan))
  end
  return message
end

-- What the source takes, by the key of its entry: the fluids by their box (of coal liquefaction: the water of its boilers, then the
-- heavy oil that starts it), and the item it takes on a belt as "items".
---@param job bpgen.CrackingJob
---@return table<string, string>
local function brought_by(job)
  local brought = fluids_by_box(job.source.recipe.fluids)
  if job.boilers then
    local coal = assert(job.source.recipe.ingredients[1], "generator: the oil recipe of coal liquefaction takes no coal")
    return {first = job.boilers.water, second = brought[1], items = coal.name}
  end
  return {first = brought[1], second = brought[2]}
end

-- What each entry brings in, by its key, for the display panels beside them: the fluids by pipes and the item by a belt.
---@param job bpgen.CrackingJob
---@return table<string, {name: string, type: "item"|"fluid"}>
local function things_of(job)
  local brought = brought_by(job)
  local things = {first = {name = brought.first, type = "fluid"}, second = {name = brought.second, type = "fluid"}}
  if brought.items then
    things.items = {name = brought.items, type = "item"}
  end
  return things
end

-- The blueprint as a part of another, which takes its fluid (a barrel of it), planned for the rate of the job.
---@param job bpgen.CrackingJob
---@return bpgen.PlannedBlock
local function plan_cracking_block(job)
  local plan = assert(planner.plan_cracking(request_of(job)), "generator: the cracking cannot make what is asked of it, though the most it makes said it can")
  local sizes, summaries = machine_summaries(job, plan)
  local fluids = {}
  for _, taken in ipairs(plan.taken) do
    fluids[taken.name] = true
  end
  return {
    output = plan.output_per_minute, raws = plan.taken, fluids = fluids, summaries = summaries,
    build = function(options)
      local build = build_of(job, plan)
      build.outlet, build.beside_rows = true, options and options.beside_rows
      local entities, starts, groups, product = cracking.build(build)
      local made = {entities = entities, starts = starts, groups = groups, product = assert(product, "generator: a block of cracking says no pipe it makes its fluid by")}
      return plants_block.of_cracking(made, brought_by(job), sizes, shared_names.required(job.names, "pipe"))
    end,
  }
end

-- The blueprint for the plan, and the words for the player.
---@param job bpgen.CrackingJob
---@param plan bpgen.CrackingPlan
---@return bpgen.Generated
local function assemble(job, plan)
  local entities, starts, groups = cracking.build(build_of(job, plan))
  local sizes, summaries = machine_summaries(job, plan)
  local entries = add_entries(job, entities, starts, groups, sizes)
  finishing.add_product_chest(job, entities, sizes, plan.output_per_minute)
  finishing.add_product_tank(job, entities, sizes)
  local supplies = finishing.add_inlet_labels(job, entities, entries, things_of(job), sizes)
  finishing.add_row_lights(job, entities, entries, sizes)
  return {
    entities = entities,
    description = messages.description(job.item_name, plan.output_per_minute, summaries),
    message = ready_message(job, plan),
    inputs = supplies,
  }
end

---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function cracking_kind.max_rate(job)
  return planner.max_cracking_rate(request_of(cracking_job(job)))
end

-- What the blueprint takes a minute, at a rate no higher than the most it makes.
---@param job bpgen.Job
---@return bpgen.RawAmount[]
function cracking_kind.raws(job)
  local plan = assert(planner.plan_cracking(request_of(cracking_job(job))), "generator: the cracking cannot make what is asked of it, though the most it makes said it can")
  return plan.taken
end

-- Whether the recipe the consumer's plants make makes an item, which then rides a belt of the blueprint.
---@param job bpgen.CrackingJob
---@return boolean
local function consumer_makes_item(job)
  if not job.consumer then
    return false
  end
  return assert(job.consumer.recipe.products[1], "generator: the consumer's recipe makes nothing").type ~= "fluid"
end

-- The most items a minute on a belt of the blueprint: the coal that coal liquefaction takes, what the leftover's plants make for the chests, and the item of the
-- consumer's plants (the item the recipe picked makes, when it makes one). Nil when the blueprint cannot be planned (`bpgen.Kind.belt_flow`).
---@param plain_job bpgen.Job
---@return number|nil
function cracking_kind.belt_flow(plain_job)
  local job = cracking_job(plain_job)
  local plan = planner.plan_cracking(request_of(job))
  if not plan then
    return nil
  end
  local coal, most = brought_by(job).items, plan.leftover and plan.leftover.per_minute or 0
  for _, taken in ipairs(plan.taken) do
    if taken.name == coal then
      most = math.max(most, taken.amount)
    end
  end
  if consumer_makes_item(job) then
    most = math.max(most, plan.output_per_minute)
  end
  return most
end

-- The blueprint of the job, or nil and the message for the player when it cannot be planned.
---@param plain_job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
function cracking_kind.generate(plain_job)
  local job = cracking_job(plain_job)
  local plan, reason, max_rate = planner.plan_cracking(request_of(job))
  if not plan then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plan
    return nil, messages.plan_problem(reason, max_rate)
  end
  return assemble(job, plan)
end

---@param job bpgen.Job
---@return bpgen.PlannedBlock
function cracking_kind.plan_block(job)
  return plan_cracking_block(cracking_job(job))
end

return cracking_kind
