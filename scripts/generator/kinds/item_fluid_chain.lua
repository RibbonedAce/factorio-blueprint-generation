-- scripts/generator/kinds/item_fluid_chain.lua
-- The kind of a recipe that takes items and a fluid, one item made in plants and the other on belts (scripts/layout/plants/item_fluid_chain.lua), also as a part of
-- another blueprint. Part of the generator (scripts/generator.lua).

local constants = require("scripts.core.constants")
local planner = require("scripts.planner")
local layout = require("scripts.layout")
local inputs = require("scripts.layout.inputs.inputs")
local rows = require("scripts.layout.rows")
local fluid_row = require("scripts.layout.plants.fluid_row")
local item_fluid_chain = require("scripts.layout.plants.item_fluid_chain")
local item_fluid_plants = require("scripts.layout.plants.item_fluid_plants")
local plants_block = require("scripts.layout.plants.plants_block")
local accounting = require("scripts.generator.accounting")
local belt_flow = require("scripts.generator.belts.belt_flow")
local belt_tiers = require("scripts.generator.belts.belt_tiers")
local belts_blocks = require("scripts.generator.belts.belts_blocks")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game.game_data")
local recipe_choices = require("scripts.generator.recipes.choices")
local job_reader = require("scripts.generator.job_reader")
local recipe_tree = require("scripts.generator.recipes.tree")
local stage_checks = require("scripts.generator.stage_checks")
local fluid_row_kind = require("scripts.generator.kinds.fluid_row")
local fluid_plant_kind = require("scripts.generator.kinds.fluid_plant")
local belts_kind = require("scripts.generator.kinds.belts")
local module_data = require("scripts.generator.game.module_data")
local shared_names = require("scripts.core.shared_names")

local item_fluid_chain_kind = {}

local in_order = accounting.in_order

-- The plants of a step as `fluid_plant` and `item_fluid_plants` take them: the machine, the recipe, the size, how many, and the pipe
-- connections as the game gives them. `rows` is nil for a machine whose connections are not in rows.
---@param stage bpgen.StageData
---@param count integer
---@return table
local function plants_of(stage, count, output_inserters, output_winds)
  local size = stage.machine_size --[[@as integer]]
  local boxes = game_data.fluid_boxes_of(stage)
  return {
    machine = stage.machine, recipe = stage.recipe.name, size = size, count = count, boxes = boxes, rows = fluid_row.rows_of(boxes, size),
    item_output = assert(stage.recipe.products[1], "generator: a recipe makes nothing").type ~= "fluid", output_inserters = output_inserters, output_winds = output_winds,
  }
end

-- The reason plants that make a fluid from two items and a fluid cannot be built, as a message for the player, or nil: the recipe, the
-- machine, the rows of its pipe connections (the layout needs a row with none, for the inserter), the underground pipe and the pole.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return LocalisedString|nil
function item_fluid_chain_kind.item_fluid_plants_problem(job, stage)
  if not planner.is_item_fluid_recipe(stage.recipe, stage.item) or recipe_choices.supply_of_kind(assert(stage.recipe.fluids[1], "generator: an item and fluid recipe takes no fluid").name, "row") then
    return messages.fluid_row_recipe(stage.item)
  end
  local problem = fluid_row_kind.fluid_row_machine_problem(job, stage)
  if problem then
    return problem
  end
  local plants = plants_of(stage, 1)
  if not (plants.rows and item_fluid_plants.fits(plants)) then
    return messages.fluid_row_pipes(stage.item)
  end
  if not game_data.all_exist({job.names.pipe_to_ground}) then
    return messages.missing_prototype()
  end
  if not fluid_row_kind.poles_fit_row(job.names, plants.size) then
    return messages.fluid_row_poles(stage.item)
  end
  return nil
end

-- The reason a fluid cannot be made from two items and a fluid with the item made in plants and the other on belts, as a message for the
-- player, or nil: the plants of the first item with the machines that make their fluid, the plants of the fluid, and the steps of the belts.
---@param job bpgen.Job
---@return LocalisedString|nil
function item_fluid_chain_kind.item_fluid_chain_problem(job)
  local parts = job.parts --[[@as bpgen.ChainParts]]
  local problem = fluid_plant_kind.fluid_plant_problem(job_reader.part_of(job, {root = parts.plants, kind = "fluid_plant"})) or item_fluid_chain_kind.item_fluid_plants_problem(job, job.root)
  if problem then
    return problem
  end
  for _, stage in ipairs(parts.belts and in_order(parts.belts, {}) or {}) do
    problem = stage_checks.stage_problem(job, stage)
    if problem then
      return problem
    end
  end
  return nil
end

-- What the planner is asked for the final plants of a chain, the ones that make the fluid: as many as `fit`, at most.
---@param job bpgen.Job
---@param fit integer
---@return bpgen.ItemFluidPlantsRequest
function item_fluid_chain_kind.item_fluid_request(job, fit)
  local stage, inserter = job.root, job.inserter
  return {
    product = stage.item, recipe = stage.recipe, machine_speed = stage.machine_speed, rate_per_minute = job.rate_per_minute,
    slower_speeds = stage.slower_speeds, faster_inserters = fluid_plant_kind.faster_inserters(job),
    inserter_rotation_speed = inserter.rotation_speed, inserter_stack_size = inserter.stack_size, belt_speed = job.belt_speed,
    plants_that_fit = fit, lane_items_per_minute = planner.lane_items_per_minute(job.belt_speed), output_inserters_max = fluid_plant_kind.output_inserters_max(stage),
    boosted_speed = stage.boosted_speed, beaconed_that_fit = fluid_row_kind.beaconed_that_fit(stage, fluid_row_kind.CHAIN_RUN_SPARE_TILES),
    energy_beacon = stage.energy_beacon,
  }
end

-- The plan of the final plants of a chain for `fit` plants at most, and the job it was made with: the belts the final plants draw (the item belts they take from
-- and the one they drop on) have the tier of belts the policy of the belts gives the most loaded of them, for all of them, when the plants can make the rate with
-- it, else the blueprint's. The part that makes each item has its own (see `belt_tiers.refine`).
---@param job bpgen.Job
---@param fit integer
---@return bpgen.ItemFluidPlantsPlan|nil plan
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
---@return bpgen.Job final_job
function item_fluid_chain_kind.plan_final(job, fit)
  local plan, reason, max_rate = planner.plan_item_fluid_plants(item_fluid_chain_kind.item_fluid_request(job, fit))
  if not plan then
    return nil, reason, max_rate, job
  end
  local tiered, used = belt_tiers.with_tier_that_works(job, belt_flow.of_final_plants(job, plan), job.root.item, "input", function(part)
    return (planner.plan_item_fluid_plants(item_fluid_chain_kind.item_fluid_request(part, fit))) -- the plan only: `with_tier_that_works` uses the first value
  end)
  return tiered or plan, nil, nil, used
end

-- How much of an item the plants of a plan take a minute.
---@param plan bpgen.ItemFluidPlantsPlan
---@param name string
---@return number
function item_fluid_chain_kind.item_amount(plan, name)
  for _, item in ipairs(plan.items) do
    if item.name == name then
      return item.amount
    end
  end
  error("generator: the plants of the fluid take no " .. name)
end

-- The jobs of the two parts that make the items of a chain: the plants (with the machines that make their fluid) and the steps on belts,
-- each asked for the rate it is given.
---@param job bpgen.Job
---@param plants_rate number
---@param belts_rate number
---@return bpgen.Job plants_job
---@return bpgen.Job|nil belts_job  nil when the other item is raw
local function parts_jobs(job, plants_rate, belts_rate)
  local parts = job.parts --[[@as bpgen.ChainParts]]
  local plants_job = job_reader.part_of(job, {root = parts.plants, kind = "fluid_plant", item_name = parts.plants.item, rate_per_minute = plants_rate})
  if not parts.belts then
    return plants_job, nil
  end
  local belts_fields = {root = parts.belts, kind = "belts", item_name = parts.belts.item, rate_per_minute = belts_rate, one_product_belt = true}
  return plants_job, job_reader.part_of(job, belts_fields)
end

-- The item of the part that is not made in plants: what the steps on belts make, or the raw item that comes in.
---@param parts bpgen.ChainParts
---@return string
local function belts_item_of(parts)
  return parts.belts and parts.belts.item or assert(parts.raw_item, "generator: a chain has no second item")
end

-- What the part of the second item can make a minute at most: what the steps on belts make, or one lane of the belt the raw item comes in
-- on (it is side-loaded onto one lane). Nil when the steps are ones the planner cannot handle.
---@param job bpgen.Job
---@param belts_job bpgen.Job|nil
---@return number|nil
local function most_second_item(job, belts_job)
  if belts_job then
    return (planner.max_tree_rate(belts_kind.tree_request(belts_job))) -- the most only, not the reason that comes with it
  end
  return planner.lane_items_per_minute(job.belt_speed)
end

---@class bpgen.ChainLimit  what limits the plants of a chain
---@field plants integer  at most
---@field most number  what the chain makes a minute at the most

-- What limits the plants of a chain whose parts supply what `supplied` a minute of its product takes: as many plants of
-- `per_plant` a minute as take it, the last of them working part of the time (as the last machine of a column whose belt
-- sets its limit does), at most as many as stand in the length a run of pipes may have; the most is what they are
-- supplied, no more than they make and the belt of an item they make carries.
---@param job bpgen.Job
---@param supplied number
---@param per_plant number  what one plant makes a minute, with a speed module in every slot
---@return bpgen.ChainLimit
function item_fluid_chain_kind.plant_limit(job, supplied, per_plant)
  local fit = fluid_row_kind.machines_that_fit(job.root, fluid_row_kind.CHAIN_RUN_SPARE_TILES)
  local plants = math.max(1, math.min(fit, math.ceil(supplied / per_plant - constants.EPSILON)))
  local made = assert(planner.max_item_fluid_plants_rate(item_fluid_chain_kind.item_fluid_request(job, plants)), "generator: the plants of a chain say no most")
  return {plants = plants, most = math.min(supplied, made)}
end

-- The limit of the plants that make the fluid of a chain (see `plant_limit`): what the plants that make the first item
-- and the steps on belts that make the second supply. Nil and the reason when a part has a recipe the planner cannot handle.
---@param job bpgen.Job
---@return bpgen.ChainLimit|nil
---@return bpgen.PlanReason|nil reason
local function most_item_fluid_plants(job)
  local request = item_fluid_chain_kind.item_fluid_request(job, 1)
  request.rate_per_minute, request.slower_speeds = 0, nil -- the most a plant makes, with a speed module in every slot
  local one, reason = planner.plan_item_fluid_plants(request)
  if not one then
    return nil, reason
  end
  local plants_job, belts_job = parts_jobs(job, 1, 1)
  local made_in_plants, made_on_belts = planner.max_fluid_plant_rate(fluid_plant_kind.fluid_plant_request(plants_job)), most_second_item(job, belts_job)
  if not (made_in_plants and made_on_belts) then
    return nil, "unsupported-recipe"
  end
  -- both items side-load one lane of the belt b, whatever the lanes of their own belts carry
  local lane = planner.lane_items_per_minute(job.belt_speed)
  made_in_plants, made_on_belts = math.min(made_in_plants, lane), math.min(made_on_belts, lane)
  local parts = job.parts --[[@as bpgen.ChainParts]]
  local supplied = planner.most_from(job.root.recipe, job.root.item, {[parts.plants.item] = made_in_plants, [belts_item_of(parts)] = made_on_belts})
  return item_fluid_chain_kind.plant_limit(job, supplied, one.per_plant), nil
end

---@class bpgen.ItemFluidChainPlans
---@field final bpgen.ItemFluidPlantsPlan  the final plants, which make the fluid
---@field final_job bpgen.Job  the job they were planned with and are drawn by: the chain's, or a tiered one (see `item_fluid_chain_kind.plan_final`)
---@field plants bpgen.FluidPlantPlan  the plants that make the item made in plants, with the machines that make their fluid
---@field plants_job bpgen.Job
---@field belts? bpgen.PlannedStage  the steps that make the item made on belts; nil when that item is raw
---@field belts_job? bpgen.Job

-- The plans of the two parts that make the items of a chain, each for what the rate asked takes of its item (not for what the whole final
-- plants could take).
---@param job bpgen.Job
---@return bpgen.ItemFluidChainPlans parts  without `final`
local function plan_parts(job)
  local parts = job.parts --[[@as bpgen.ChainParts]]
  local function taken(name)
    return job.rate_per_minute * planner.taken_per_product(job.root.recipe, job.root.item, name)
  end
  local plants_job, belts_job = parts_jobs(job, taken(parts.plants.item), taken(belts_item_of(parts)))
  local plants, belts = fluid_plant_kind.plan(plants_job), belts_job and belts_kind.make_plans(belts_job)
  assert(plants and (belts or not belts_job), "generator: the parts of a chain cannot make what the plants of the fluid take, though the most they make said they can")
  if belts_job and belts then
    belts = belt_tiers.refine(belts_job, belts, belts_kind.make_plans) -- the steps on belts have the belts the policy of the belts chooses for each place
  end
  return {plants = plants, plants_job = plants_job, belts = belts, belts_job = belts_job} --[[@as bpgen.ItemFluidChainPlans]] -- `plan_item_fluid_chain` adds `final` and `final_job`
end

-- The most the final plants of a chain make a minute with what the planned parts supply (a raw item comes in as much as they take).
---@param job bpgen.Job
---@param plans bpgen.ItemFluidChainPlans
---@return number
local function most_from_parts(job, plans)
  local parts = job.parts --[[@as bpgen.ChainParts]]
  local supplies = {[parts.plants.item] = plans.plants.output_per_minute}
  if plans.belts then
    supplies[assert(parts.belts, "generator: a chain with steps on belts has them in its parts").item] = plans.belts.plan.output_per_minute
  end
  return planner.most_from(job.root.recipe, job.root.item, supplies)
end

-- The plans of the parts of a chain for the rate asked for, or nil, the reason and the most a chain can make.
---@param job bpgen.Job
---@return bpgen.ItemFluidChainPlans|nil
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
function item_fluid_chain_kind.plan_item_fluid_chain(job)
  local limit, reason = most_item_fluid_plants(job)
  if not limit then
    return nil, reason
  end
  if job.rate_per_minute > limit.most + constants.EPSILON then
    return nil, "rate-too-high", limit.most
  end
  local final, why, max_rate, final_job = item_fluid_chain_kind.plan_final(job, limit.plants)
  if not final then
    return nil, why, max_rate
  end
  local plans = plan_parts(job)
  plans.final = planner.held_to(final, most_from_parts(job, plans))
  plans.final_job = final_job
  return plans
end

-- The most a chain makes a minute (see `most_item_fluid_plants`), or nil and why not.
---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function item_fluid_chain_kind.item_fluid_chain_max_rate(job)
  local limit, reason = most_item_fluid_plants(job)
  if not limit then
    return nil, reason
  end
  return limit.most, nil
end

-- What `item_fluid_plants.build` is asked for the plans' plants of the fluid.
---@param job bpgen.Job
---@param plan bpgen.ItemFluidPlantsPlan
---@return bpgen.ItemFluidPlantsBuild
function item_fluid_chain_kind.item_fluid_plants_request(job, plan)
  local names = job.names
  local plants = plants_of(job.root, plan.plants, plan.output_inserters, plan.output_winds)
  plants.modules = module_data.requests(job.root, plan.plants, plan.speed_modules)
  plants.beacon = module_data.beacon_shape(job.root, plan.plants_beaconed)
  return {
    plants = plants --[[@as bpgen.PlantsOfBuild]], -- its modules and its beacon are given above
    inserter = names.inserter, belt = names.belt, pipe = shared_names.required(names, "pipe"), pipe_to_ground = shared_names.required(names, "pipe_to_ground"),
    output_inserter = fluid_plant_kind.inserter_name(names, plan.output_tier),
    item_inserter = fluid_plant_kind.inserter_name(names, plan.input_tier),
    pole = names.pole, pole_supply_distance = names.pole_supply_distance, pole_wire_distance = names.pole_wire_distance,
    underground_reach = assert(names.pipe_to_ground_reach, "generator: the game does not give how far the underground pipe reaches"),
  }
end

-- The block of the steps that make the second item of a chain, made apart (see `bpgen.BeltsBlock`): its entities, its poles, the tile of the end
-- of its product belt and where its belt of raw items comes in, with what the belt takes in the design that brings in one belt of each material
-- (the band that does that is the whole blueprint's, see scripts/layout/inputs/shared_band.lua, so the block is the one the original design draws). Also gives
-- the layout it was made from.
---@param job bpgen.Job  the job of the steps on belts
---@param planned bpgen.PlannedStage  with its `demand`
---@return bpgen.BeltsBlock
---@return bpgen.StageLayout root
function item_fluid_chain_kind.belts_block(job, planned)
  local root = belts_kind.layout_stage(planned, planner.lane_items_per_minute(job.belt_speed), layout.pole_reach(job.names.pole_supply_distance))
  local entities, raw_stages = rows.build(root, job.names)
  assert(#raw_stages == 1, "generator: the steps that make the second item of a chain take raw items on more than one belt")
  local poles = {}
  for _, entity in ipairs(entities) do
    if entity.name == job.names.pole then
      poles[#poles + 1] = entity
    end
  end
  local start = belts_blocks.raw_start(entities, job.names)
  local feed = job.input_options and assert(raw_stages[1].feed, "generator: the step fed raw items has no feed") or nil
  return {entities = entities, poles = poles, product = belts_blocks.product_end(entities, job.names), raw = {{key = "belt", x = start.x, y = start.y, feed = feed}}}, root
end

-- The block of the part of a chain that makes the second item, with what it takes a minute (as `raw_amounts` gives it) and the layout of its
-- steps (nil when the item is raw).
---@param job bpgen.Job
---@param plans bpgen.ItemFluidChainPlans
---@return bpgen.BeltsBlock block
---@return bpgen.StageLayout|nil belts_root
---@return bpgen.RawAmount[] belts_raws
function item_fluid_chain_kind.second_item_block(job, plans)
  if plans.belts then
    local belts_raws = accounting.raw_amounts(plans.belts) -- also notes what each step takes, which the layout needs
    local block, belts_root = item_fluid_chain_kind.belts_block(assert(plans.belts_job, "generator: steps on belts have the job they were planned with"), plans.belts)
    return block, belts_root, belts_raws
  end
  local raw_item = belts_item_of(job.parts --[[@as bpgen.ChainParts]])
  local amount = item_fluid_chain_kind.item_amount(plans.final, raw_item)
  local feed = job.input_options and {items = {{name = raw_item, amount = amount}}} or nil
  return belts_blocks.of_raw_item(raw_item, job.names.belt, feed), nil, {{name = raw_item, amount = amount}}
end

-- The tiles on a side of each machine of a chain, by name.
---@param job bpgen.Job
---@param belts_root bpgen.StageLayout|nil  the layout of the steps on belts, nil when the second item is raw
---@return table<string, integer>
function item_fluid_chain_kind.chain_sizes(job, belts_root)
  local parts = job.parts --[[@as bpgen.ChainParts]]
  local sizes = belts_root and finishing.machine_sizes_of(belts_root, {}) or {}
  for _, stage in ipairs({job.root, parts.plants, job.maker}) do
    sizes[stage.machine] = recipe_tree.machine_size_of(stage)
    if stage.beacon then
      sizes[stage.beacon.name] = constants.BEACON_SIZE
    end
  end
  return sizes
end

-- Whether the fluid that comes in beside the plants part of a chain (the water of the sulfur) is the fluid the final plants take (the water of
-- the acid): then one entry brings it to both (see `item_fluid_chain.build`).
---@param job bpgen.Job
---@param plans bpgen.ItemFluidChainPlans
---@return boolean
local function shares_fluid(job, plans)
  local supplied = plans.plants.supplied[1]
  return supplied ~= nil and supplied.name == assert(job.root.recipe.fluids[1], "generator: the final recipe takes no fluid").name
end

-- What comes in at each entry of a chain that is a pipe, by its key (see `item_fluid_chain.build`): the crude oil, the water of the plants part
-- (which is the water of the final plants too, when they take the same fluid). The fluid the final plants take has an entry of its own,
-- "final_fluid", when it is not the same.
---@param job bpgen.Job
---@param plans bpgen.ItemFluidChainPlans
---@return table<string, {name: string, type: "item"|"fluid"}>
function item_fluid_chain_kind.chain_things(job, plans)
  local supplied = plans.plants.supplied[1]
  ---@type table<string, {name: string, type: "item"|"fluid"}>
  local things = {
    input = {name = fluid_plant_kind.maker_input(job), type = "fluid"},
    final_fluid = {name = assert(job.root.recipe.fluids[1], "generator: the final recipe takes no fluid").name, type = "fluid"},
  }
  if supplied then
    things.supplied = {name = supplied.name, type = "fluid"}
  end
  return things
end

-- What comes in at each entry of a blueprint made of parts: the pipes `things` knows, and, in the design that brings in one belt of each material,
-- a belt of the item whose name is the key of each of the other entries (the band names its belts by their item). The original design has a
-- belt of raw items for each part, which no panel names.
---@param job bpgen.Job
---@param inlets {key: string}[]
---@param things table<string, {name: string, type: "item"|"fluid"}>  the pipes, by the key of their entry
---@return table<string, {name: string, type: "item"|"fluid"}>
function item_fluid_chain_kind.entry_things(job, inlets, things)
  if not job.input_options then
    return things
  end
  local all = {}
  for key, thing in pairs(things) do
    all[key] = thing
  end
  for _, inlet in ipairs(inlets) do
    all[inlet.key] = all[inlet.key] or {name = inlet.key, type = "item"}
  end
  return all
end

---@param job bpgen.Job
---@param plans bpgen.ItemFluidChainPlans
---@param belts_raws bpgen.RawAmount[]
---@return bpgen.RawAmount[]
function item_fluid_chain_kind.chain_raws(job, plans, belts_raws)
  return accounting.merged_raws({belts_raws, plans.final.fluids, plans.plants.supplied, {{name = fluid_plant_kind.maker_input(job), amount = plans.plants.source_per_minute}}})
end

-- The machines of a chain by name, in the order of the steps: those that make the fluid of the first item, those of the first item, the
-- steps on belts and the plants of the fluid; a machine that two steps share (the chemical plant) once, with the sum.
---@param job bpgen.Job
---@param plans bpgen.ItemFluidChainPlans
---@return bpgen.StageSummary[]
function item_fluid_chain_kind.chain_summaries(job, plans)
  local parts = job.parts --[[@as bpgen.ChainParts]]
  return accounting.merged_summaries({
    fluid_plant_kind.maker_summaries(job, plans.plants), fluid_row_kind.summaries_of(parts.plants, {machines = plans.plants.plants, beaconed = plans.plants.plants_beaconed}),
    plans.belts and accounting.stage_summaries(plans.belts) or {}, fluid_row_kind.summaries_of(job.root, {machines = plans.final.plants, beaconed = plans.final.plants_beaconed}),
  })
end

-- What the band that brings in one belt of each material is built with: nil for the original design.
---@param job bpgen.Job
---@return bpgen.BandRequest|nil
function item_fluid_chain_kind.band_of(job)
  return job.input_options and {names = job.names, options = job.input_options} or nil
end

-- What `item_fluid_chain.build` and `item_fluid_chain.build_block` are asked for the plans of a chain, with the block of its second item.
---@param job bpgen.Job
---@param plans bpgen.ItemFluidChainPlans
---@param block bpgen.BeltsBlock
---@param sizes table<string, integer>
---@return bpgen.ItemFluidChainBuild
function item_fluid_chain_kind.chain_request(job, plans, block, sizes)
  return {
    plants_part = fluid_plant_kind.fluid_plant_build(plans.plants_job, plans.plants), belts_part = block, final_plants = item_fluid_chain_kind.item_fluid_plants_request(plans.final_job, plans.final),
    shared_fluid = shares_fluid(job, plans), band = item_fluid_chain_kind.band_of(job), pump = job.names.pump, size_of = function(entity) return inputs.footprint(entity, job.names, sizes) end,
  }
end

-- The names of the belts that come in, from the top of the blueprint down, for the design that brings in one belt of each material; nil for
-- the original design.
---@param job bpgen.Job
---@param inlets {key: string, x: integer, y: integer}[]
---@param things table<string, {name: string, type: "item"|"fluid"}>
---@return string[]|nil
function item_fluid_chain_kind.belts_from_the_top(job, inlets, things)
  if not job.input_options then
    return nil
  end
  local ordered, names = {table.unpack(inlets)}, {}
  table.sort(ordered, function(first, second) return first.y < second.y end)
  for _, inlet in ipairs(ordered) do
    local thing = things[inlet.key]
    names[#names + 1] = thing and thing.type == "item" and thing.name or nil
  end
  return names
end

-- The names of the belts that come in, for the message of a chain: in the design that brings in one belt of each material, those of the band, from
-- the top down; in the original design nothing, unless its second item is raw, which comes in on a belt of its own (the one belt the player
-- brings, which the message names).
---@param job bpgen.Job
---@param plans bpgen.ItemFluidChainPlans
---@param inlets {key: string, x: integer, y: integer}[]
---@param things table<string, {name: string, type: "item"|"fluid"}>
---@return string[]|nil
local function chain_belts(job, plans, inlets, things)
  if job.input_options then
    return item_fluid_chain_kind.belts_from_the_top(job, inlets, things)
  end
  return not plans.belts and {belts_item_of(job.parts --[[@as bpgen.ChainParts]])} or nil
end

-- The fluid asked for, made from two items and a fluid: the blueprint of the plants that make the first item (with the machines that make
-- the fluid they take), the steps that make the second on belts, and the plants of the fluid (see scripts/layout/plants/item_fluid_chain.lua), and the words
-- for the player.
---@param job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
local function generate_item_fluid_chain(job)
  local plans, reason, max_rate = item_fluid_chain_kind.plan_item_fluid_chain(job)
  if not plans then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plan
    return nil, messages.plan_problem(reason, max_rate)
  end
  local block, belts_root, belts_raws = item_fluid_chain_kind.second_item_block(job, plans)
  local sizes = item_fluid_chain_kind.chain_sizes(job, belts_root)
  local built = item_fluid_chain.build(item_fluid_chain_kind.chain_request(job, plans, block, sizes))
  local things = item_fluid_chain_kind.entry_things(job, built.inlets, item_fluid_chain_kind.chain_things(job, plans))
  finishing.add_product_chest(job, built.entities, sizes, plans.final.output_per_minute)
  finishing.add_product_tank(job, built.entities, sizes)
  local supplies = finishing.add_inlet_labels(job, built.entities, built.inlets, things, sizes)
  finishing.add_row_lights(job, built.entities, built.inlets, sizes)
  return {
    entities = built.entities,
    description = messages.description(job.item_name, plans.final.output_per_minute, item_fluid_chain_kind.chain_summaries(job, plans)),
    message = messages.ready(plans.final.output_per_minute, job.root.item, item_fluid_chain_kind.chain_raws(job, plans, belts_raws), chain_belts(job, plans, built.inlets, things)),
    inputs = supplies,
  }
end

-- A chain that makes an item (explosives), planned for the rate of the job.
---@param job bpgen.Job
---@return bpgen.PlannedBlock
local function plan_chain_block(job)
  local plans = assert(item_fluid_chain_kind.plan_item_fluid_chain(job), "generator: the parts of a chain cannot make what the recipe asks of it, though the most they make said they can")
  local block, belts_root, belts_raws = item_fluid_chain_kind.second_item_block(job, plans)
  local sizes = item_fluid_chain_kind.chain_sizes(job, belts_root)
  local by_key, names = fluid_plant_kind.fluids_of(item_fluid_chain_kind.chain_things(job, plans))
  return {
    output = plans.final.output_per_minute, raws = item_fluid_chain_kind.chain_raws(job, plans, belts_raws), fluids = names, summaries = item_fluid_chain_kind.chain_summaries(job, plans),
    build = function() return plants_block.of_chain(item_fluid_chain.build_block(item_fluid_chain_kind.chain_request(job, plans, block, sizes)), by_key, {}, sizes) end,
  }
end

-- What the generator asks of this kind (see `bpgen.Kind`).
item_fluid_chain_kind.problem = item_fluid_chain_kind.item_fluid_chain_problem
item_fluid_chain_kind.max_rate = item_fluid_chain_kind.item_fluid_chain_max_rate
item_fluid_chain_kind.generate = generate_item_fluid_chain
item_fluid_chain_kind.plan_block = plan_chain_block

return item_fluid_chain_kind
