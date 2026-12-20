-- scripts/generator/kinds/cracking.lua
-- The kind of a recipe whose other products are cracked, and what is left of them turned into an item, for the one asked for
-- (`config.cracking`: each of the three fluids of advanced oil processing and of coal liquefaction), and of a recipe that takes one of
-- those fluids alone (`config.cracked_fluids`: lubricant), whose plants are the consumer of that blueprint: the oil recipe's column of
-- machines (the source), the columns that crack, the consumer's plants and the plants of the leftover, planned by
-- scripts/planner/cracking.lua and laid out by scripts/cracking.lua, with what comes in by pipe at the top left corner. Coal
-- liquefaction has the boilers that make the steam its source takes (`config.steam_makers`, read by scripts/generator/steam_data.lua)
-- and a belt of coal that comes in with the pipes (scripts/liquefaction.lua). Part of the generator (scripts/generator.lua).

local config = require("scripts.config")
local constants = require("scripts.constants")
local planner = require("scripts.planner")
local cracking = require("scripts.cracking")
local corner_entries = require("scripts.corner_entries")
local poles = require("scripts.poles")
local grid = require("scripts.grid")
local inputs = require("scripts.inputs")
local layout = require("scripts.layout")
local liquefaction = require("scripts.liquefaction")
local plants_block = require("scripts.plants_block")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game_data")
local recipe_tree = require("scripts.generator.recipe_tree")
local module_data = require("scripts.generator.module_data")
local fluid_row_kind = require("scripts.generator.kinds.fluid_row")
local fluid_plant_kind = require("scripts.generator.kinds.fluid_plant")

local cracking_kind = {}

-- The steps after the source that take fluids and give fluids, which the planner counts alike: the crackings in the order the fluids
-- pass them, then the consumer's when there is one.
---@param job bpgen.Job
---@return bpgen.StageData[]
local function fluid_steps_of(job)
  local steps = {}
  for _, stage in ipairs(job.cracking) do
    steps[#steps + 1] = stage
  end
  steps[#steps + 1] = job.consumer
  return steps
end

-- Every step of the job: the source, those of `fluid_steps_of`, then the leftover's.
---@param job bpgen.Job
---@return bpgen.StageData[]
local function stages_of(job)
  local stages = {job.source}
  for _, stage in ipairs(fluid_steps_of(job)) do
    stages[#stages + 1] = stage
  end
  stages[#stages + 1] = job.leftover
  return stages
end

-- The box each of the fluids of a list goes in or comes out of, by the fluid: the one the recipe says, else its place in the list.
---@param list bpgen.RecipeItem[]
---@return table<string, integer>
local function boxes_of(list)
  local found = {}
  for place, entry in ipairs(list) do
    found[entry.name] = entry.fluidbox_index or place
  end
  return found
end

-- The names of the fluids of a list by the box they go in or come out of.
---@param list bpgen.RecipeItem[]
---@return table<integer, string>
local function fluids_by_box(list)
  local found = {}
  for name, box in pairs(boxes_of(list)) do
    found[box] = name
  end
  return found
end

-- The box of the source's recipe that the fluid its blueprint makes comes out of, which picks the layout (see `cracking.LAYOUTS`).
---@param job bpgen.Job
---@return integer
local function product_box(job)
  local source = job.source --[[@as bpgen.StageData]]
  return boxes_of(source.recipe.products)[source.item]
end

-- How much of a fluid a list of a recipe has, by its name: 0 for one it does not have.
---@param list bpgen.RecipeItem[]
---@param name string
---@return number
local function amount_in(list, name)
  for _, entry in ipairs(list) do
    if entry.name == name then
      return entry.amount
    end
  end
  return 0
end

-- Whether the recipe of coal liquefaction is as the layout draws it: one item, which the boilers burn as well, and two fluids, the first
-- of which the recipe makes in its first box too, and more of it than it takes (that is the heavy oil that goes round), and the steam
-- the boilers make in the second.
---@param job bpgen.Job  with boilers
---@return boolean
local function liquefaction_takes_fit(job)
  local recipe = job.source.recipe
  local taken, given = fluids_by_box(recipe.fluids), fluids_by_box(recipe.products)
  return #recipe.ingredients == 1 and #recipe.fluids == 2 and recipe.ingredients[1].name == job.boilers.fuel
    and taken[2] == job.boilers.fluid and taken[1] == given[1] and amount_in(recipe.products, given[1]) > amount_in(recipe.fluids, taken[1])
end

-- Whether the source's recipe takes what the layouts draw: two fluids and nothing else (advanced oil processing), or what
-- `liquefaction_takes_fit` says when it has boilers.
---@param job bpgen.Job
---@return boolean
local function source_takes_fit(job)
  if job.boilers then
    return liquefaction_takes_fit(job)
  end
  return #job.source.recipe.ingredients == 0 and #job.source.recipe.fluids == 2
end

-- Whether the source's recipe is as the layouts draw it, what `source_takes_fit` says taken and three fluids given, and the steps are
-- those of the layout of the product's box: its crackings, and a leftover when it has one.
---@param job bpgen.Job
---@return boolean
local function source_fits(job)
  local shape = cracking.LAYOUTS[product_box(job)]
  return shape ~= nil and source_takes_fit(job) and #job.source.recipe.products == 3
    and #job.cracking == #shape.cracks and (job.leftover ~= nil) == (shape.leftover ~= nil)
end

-- Whether a cracking recipe is as the layout draws it: it takes two fluids, `water` in its first box and `cracked` in its second, and
-- gives `made` alone.
---@param recipe bpgen.Recipe
---@param water string
---@param cracked string
---@param made string
---@return boolean
local function cracking_fits(recipe, water, cracked, made)
  local boxes = boxes_of(recipe.fluids)
  return #recipe.fluids == 2 and boxes[water] == 1 and boxes[cracked] == 2 and #recipe.products == 1 and recipe.products[1].name == made
end

-- Whether the leftover's recipe takes the fluid `left` and nothing else, and makes one item.
---@param recipe bpgen.Recipe
---@param left string
---@return boolean
local function leftover_fits(recipe, left)
  return #recipe.ingredients == 0 and #recipe.fluids == 1 and recipe.fluids[1].name == left and #recipe.products == 1
    and recipe.products[1].type == "item"
end

-- Whether the consumer's recipe takes the fluid the source's blueprint makes and nothing else, and makes the fluid asked for, and the
-- layout has a place for its plants.
---@param job bpgen.Job  with a consumer
---@return boolean
local function consumer_fits(job)
  local recipe = job.consumer.recipe
  return cracking.LAYOUTS[product_box(job)].consumer ~= nil and #recipe.ingredients == 0 and #recipe.fluids == 1
    and recipe.fluids[1].name == job.source.item and #recipe.products == 1 and recipe.products[1].type == "fluid"
end

-- The water the crackings take with the fluid they crack: the first fluid the source takes (advanced oil processing), or the one its
-- boilers take (coal liquefaction, which takes none of its own).
---@param job bpgen.Job
---@return string
local function water_of(job)
  if job.boilers then
    return job.boilers.water
  end
  return fluids_by_box(job.source.recipe.fluids)[1]
end

-- Whether the recipes put their fluids where the layout draws them. Each cracking takes the water and one fluid the source gives, of the
-- box the layout says, which it turns into the one of the source's next box; a leftover takes that of the third box.
---@param job bpgen.Job
---@return boolean
local function recipes_fit(job)
  if not source_fits(job) then
    return false
  end
  local water, given = water_of(job), fluids_by_box(job.source.recipe.products)
  local fit = true
  for position, box in ipairs(cracking.LAYOUTS[product_box(job)].cracks) do
    fit = fit and cracking_fits(job.cracking[position].recipe, water, given[box], given[box + 1])
  end
  return fit and (not job.leftover or leftover_fits(job.leftover.recipe, given[3])) and (not job.consumer or consumer_fits(job))
end

-- Whether the machines are those the layout draws: the source's of the oil refinery's size and connections, the others' of the chemical
-- plant's, and the boilers of coal liquefaction, which the game says fit.
---@param job bpgen.Job
---@return boolean
local function machines_fit(job)
  local fit = not job.boilers or job.boilers.fits
  for position, stage in ipairs(stages_of(job)) do
    fit = fit and cracking.fits(position == 1 and "source" or "plant", stage.machine_size, game_data.fluid_boxes_of(stage))
  end
  return fit
end

-- Whether the pole can power the machines of the layout from beyond their pipes and, with a leftover, its output side.
---@param job bpgen.Job
---@return boolean
local function poles_fit(job)
  if layout.pole_reach(job.names.pole_supply_distance) < 2 then
    return false
  end
  return not job.leftover or fluid_plant_kind.poles_fit_plant(job.names, recipe_tree.machine_size_of(job.leftover))
end

-- The reason the belts and the boilers of coal liquefaction cannot be built, as a message for the player, or nil: the boiler, the splitter
-- and the underground belt exist, the force can build the last two, and the underground belt spans as far as the hop of the belt of the
-- refineries (see scripts/liquefaction.lua).
---@param job bpgen.Job
---@return LocalisedString|nil
local function liquefaction_problem(job)
  if not job.boilers then
    return nil
  end
  if not game_data.all_exist({job.boilers.machine, job.names.splitter, job.names.underground}) then
    return messages.missing_prototype()
  end
  local reach = prototypes.entity[job.names.underground].max_underground_distance
  if not (job.can_split_belts and reach and reach >= liquefaction.belt_reach(job.source.machine_size)) then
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
  if not (machines_fit(job) and recipes_fit(job)) then
    return messages.cracking_shapes(job.item_name)
  end
  if not game_data.all_exist({job.names.pipe_to_ground, job.names.pump}) then
    return messages.missing_prototype()
  end
  if not poles_fit(job) then
    return messages.fluid_row_poles(job.item_name)
  end
  return liquefaction_problem(job)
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
  end
  return request
end

-- What the planner is asked of the plants of the leftover, their output side and what takes their item away.
---@param job bpgen.Job
---@return bpgen.LeftoverRequest
local function leftover_request(job)
  local stage, plain = job.leftover --[[@as bpgen.StageData]], job.inserter
  local unloader = game_data.unloader_of(job)
  local request = column_request(stage, true) --[[@as bpgen.LeftoverRequest]]
  request.product, request.output_inserters_max = stage.item, fluid_plant_kind.output_inserters_max(stage)
  request.inserter_items_per_minute = planner.inserter_items_per_minute(plain.rotation_speed, plain.stack_size, job.belt_speed)
  request.faster_inserters = fluid_plant_kind.faster_rates(job)
  request.lane_items_per_minute = planner.lane_items_per_minute(job.belt_speed)
  request.unload_items_per_minute = unloader and unloader.rate
  return request
end

-- What the planner is asked of the refineries of coal liquefaction besides what it asks of any column of machines: how many crafts a minute
-- the inserter at each refinery feeds with coal, the steam the recipe takes and what makes it, and how much coal a minute the belt brings in
-- (both its lanes), which the boilers' fuel is taken from too.
---@param job bpgen.Job  with boilers
---@param request bpgen.CrackingRequest
local function add_liquefaction(job, request)
  local boilers = job.boilers --[[@as bpgen.BoilerData]]
  request.source.crafts_fed = game_data.best_inserter_of(job).rate / job.source.recipe.ingredients[1].amount
  request.steam = {
    fluid = boilers.fluid, water = boilers.water, fuel = boilers.fuel, per_minute = boilers.per_minute, fuel_per_unit = boilers.fuel_per_unit,
  }
  request.belt_items_per_minute = 2 * planner.lane_items_per_minute(job.belt_speed)
end

-- What the planner is asked for the job.
---@param job bpgen.Job
---@return bpgen.CrackingRequest
local function request_of(job)
  local steps = {}
  for position, stage in ipairs(fluid_steps_of(job)) do
    steps[position] = column_request(stage, true)
  end
  local request = {
    product = job.item_name, source = column_request(job.source, true), steps = steps, leftover = job.leftover and leftover_request(job) or nil,
    rate_per_minute = job.rate_per_minute,
  }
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
    machine = stage.machine, recipe = stage.recipe.name, count = column.machines,
    modules = module_data.requests(stage, column.machines, column.speed_modules), beacon = module_data.beacon_shape(stage, column.beaconed),
  }
end

-- What `cracking.build` is asked of the plants of the leftover, their output side and what takes their item away.
---@param job bpgen.Job
---@param column bpgen.LeftoverPlan
---@return bpgen.LeftoverBuild
local function leftover_build(job, column)
  local unloader = game_data.unloader_of(job)
  local build = machines_of(job.leftover --[[@as bpgen.StageData]], column) --[[@as bpgen.LeftoverBuild]]
  build.belt, build.inserter = job.names.belt, fluid_plant_kind.inserter_name(job.names, column.output_tier)
  build.inserters, build.winds = column.output_inserters, column.output_winds
  build.pole_reach = layout.pole_reach(job.names.pole_supply_distance)
  build.unloaders, build.chest = column.unloaders, job.chest
  build.unloader = unloader and fluid_plant_kind.inserter_name(job.names, unloader.tier)
  return build
end

-- What `cracking.build` is asked of the boilers, the belts and the inserters of coal liquefaction: as many boilers as the plan says, each
-- fed by a plain inserter (which moves more than a boiler burns), and at each refinery the best inserter the force has.
---@param job bpgen.Job  with boilers
---@param plan bpgen.CrackingPlan
---@return bpgen.LiquefactionBuild
local function liquefaction_build(job, plan)
  local boilers, plain = job.boilers --[[@as bpgen.BoilerData]], job.inserter
  assert(planner.inserter_items_per_minute(plain.rotation_speed, plain.stack_size, job.belt_speed) >= boilers.per_minute * boilers.fuel_per_unit,
    "generator: the plain inserter does not move as much fuel as a boiler burns at full load")
  return {
    boilers = {machine = boilers.machine, count = plan.boilers.machines}, fuel_inserter = job.names.inserter,
    coal_inserter = fluid_plant_kind.inserter_name(job.names, game_data.best_inserter_of(job).tier),
    belt = job.names.belt, splitter = job.names.splitter, underground = job.names.underground,
  }
end

-- What `cracking.build` is asked for the machines of a plan.
---@param job bpgen.Job
---@param plan bpgen.CrackingPlan
---@return bpgen.CrackingBuild
local function build_of(job, plan)
  local steps = {}
  for position, stage in ipairs(job.cracking) do
    steps[position] = machines_of(stage, plan.steps[position])
  end
  return {
    product_box = product_box(job), source = machines_of(job.source, plan.source), steps = steps,
    consumer = job.consumer and machines_of(job.consumer, plan.steps[#steps + 1]) or nil,
    leftover = job.leftover and leftover_build(job, plan.leftover) or nil, liquefaction = job.boilers and liquefaction_build(job, plan) or nil,
    pipe = job.names.pipe, pipe_to_ground = job.names.pipe_to_ground, pole = job.names.pole, pole_wire_distance = job.names.pole_wire_distance,
  }
end

-- Where a pipe (or, for the key "items", a belt) that comes in at the top left corner starts, for `corner_entries`.
---@param job bpgen.Job
---@param key string
---@param start {x: integer, y: integer}
---@return bpgen.EntryStart
local function entry_start(job, key, start)
  local belt = key == "items"
  return {key = key, x = start.x, y = start.y, name = belt and job.names.belt or job.names.pipe, belt = belt or nil}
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
---@param job bpgen.Job
---@param plan bpgen.CrackingPlan
---@return table<string, integer|bpgen.MachineTiles> sizes
---@return bpgen.StageSummary[] summaries
local function machine_summaries(job, plan)
  local columns = {plan.source}
  for _, column in ipairs(plan.steps) do
    columns[#columns + 1] = column
  end
  columns[#columns + 1] = plan.leftover
  local sizes, summaries = {}, {}
  for position, stage in ipairs(stages_of(job)) do
    sizes[stage.machine] = recipe_tree.machine_size_of(stage)
    summaries[#summaries + 1] = {machines = columns[position].machines, machine = stage.machine}
    if columns[position].beaconed then
      sizes[stage.beacon.name] = constants.BEACON_SIZE
      summaries[#summaries + 1] = {machines = math.floor(columns[position].machines / 2), machine = stage.beacon.name}
    end
  end
  if job.boilers then
    sizes[job.boilers.machine] = liquefaction.BOILER_TILES
    summaries = boilers_first({machines = plan.boilers.machines, machine = job.boilers.machine}, summaries)
  end
  return sizes, summaries
end

-- The heavy oil that starts the refineries of coal liquefaction, which take it too: its name and how much, what one craft of each of them
-- takes.
---@param job bpgen.Job  with boilers
---@param plan bpgen.CrackingPlan
---@return string fluid
---@return number units
local function oil_seed_of(job, plan)
  local fluid = fluids_by_box(job.source.recipe.fluids)[1]
  return fluid, amount_in(job.source.recipe.fluids, fluid) * plan.source.machines
end

-- The words for the player: what the blueprint makes a minute, of the product and of the leftover's item, and the fluids it takes, and
-- for coal liquefaction the heavy oil that starts it.
---@param job bpgen.Job
---@param plan bpgen.CrackingPlan
---@return LocalisedString
local function ready_message(job, plan)
  local message
  if plan.leftover then
    local item = {name = job.leftover.item, amount = plan.leftover.per_minute}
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
---@param job bpgen.Job
---@return table<string, string>
local function brought_by(job)
  local brought = fluids_by_box(job.source.recipe.fluids)
  if job.boilers then
    return {first = job.boilers.water, second = brought[1], items = job.source.recipe.ingredients[1].name}
  end
  return {first = brought[1], second = brought[2]}
end

-- What each entry brings in, by its key, for the display panels beside them: the fluids by pipes and the item by a belt.
---@param job bpgen.Job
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
---@param job bpgen.Job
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
      return plants_block.of_cracking(made, brought_by(job), sizes, job.names.pipe)
    end,
  }
end

-- The blueprint for the plan, and the words for the player.
---@param job bpgen.Job
---@param plan bpgen.CrackingPlan
---@return bpgen.Generated
local function assemble(job, plan)
  local entities, starts, groups = cracking.build(build_of(job, plan))
  local sizes, summaries = machine_summaries(job, plan)
  local entries = add_entries(job, entities, starts, groups, sizes)
  finishing.add_inlet_labels(job, entities, entries, things_of(job), sizes)
  finishing.add_row_lights(job, entities, entries, sizes)
  return {
    entities = entities,
    description = messages.description(job.item_name, plan.output_per_minute, summaries),
    message = ready_message(job, plan),
  }
end

---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function cracking_kind.max_rate(job)
  return planner.max_cracking_rate(request_of(job))
end

-- What the blueprint takes a minute, at a rate no higher than the most it makes.
---@param job bpgen.Job
---@return bpgen.RawAmount[]
function cracking_kind.raws(job)
  local plan = assert(planner.plan_cracking(request_of(job)), "generator: the cracking cannot make what is asked of it, though the most it makes said it can")
  return plan.taken
end

-- The blueprint of the job, or nil and the message for the player when it cannot be planned.
---@param job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
function cracking_kind.generate(job)
  local plan, reason, max_rate = planner.plan_cracking(request_of(job))
  if not plan then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plan
    return nil, messages.plan_problem(reason, max_rate)
  end
  return assemble(job, plan)
end

cracking_kind.plan_block = plan_cracking_block

return cracking_kind
