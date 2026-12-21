-- scripts/generator/kinds/belts.lua
-- The kind of a recipe on belts, one column of machines for each step: the plan of its tree (the chains plan their steps on belts here too) and the
-- layout of its blueprint. Part of the generator (scripts/generator.lua).

local planner = require("scripts.planner")
local layout = require("scripts.layout")
local rows = require("scripts.layout.rows")
local accounting = require("scripts.generator.accounting")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local job_reader = require("scripts.generator.job_reader")
local recipe_tree = require("scripts.generator.recipe_tree")
local dispatch = require("scripts.generator.dispatch")
local stage_checks = require("scripts.generator.stage_checks")
local module_data = require("scripts.generator.module_data")

local belts_kind = {}

local in_order = accounting.in_order

-- The reason the part that makes the fluid of a step cannot be built, or nil. An oil blueprint that leaves something over needs a chest as a
-- part: the belt of what it leaves over would otherwise end inside the blueprint.
---@param stage bpgen.StageData
---@return LocalisedString|nil
local function supplier_problem(stage)
  local supplier = stage.fluid_supplier
  if not supplier then
    return nil
  end
  if supplier.job.leftover and not supplier.job.chest then
    return messages.made_fluid_chest(stage.item, supplier.fluid)
  end
  return dispatch.problem(supplier.job)
end

-- The reason a step of a recipe on belts cannot be built, as a message for the player, or nil: its own machines, the part that makes it in plants, or the part that
-- makes the fluid it takes.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return LocalisedString|nil
local function stage_part_problem(job, stage)
  if stage.plants then
    return dispatch.problem(stage.plants.job)
  end
  return stage_checks.stage_problem(job, stage) or supplier_problem(stage)
end

-- One step of the tree with the plan the planner made for it: the two always travel
-- together, with the steps that make its ingredients planned in the same way.
---@class bpgen.PlannedStage
---@field stage bpgen.StageData
---@field plan bpgen.Plan
---@field suppliers bpgen.PlannedStage[]  in the order of `stage.suppliers`
---@field demand? bpgen.Demand[]  what the step takes itself of raw items, fuel and fluids a minute, once `raw_amounts` has run
---@field fluid_block? bpgen.PlannedBlock  of a step that takes a fluid that machines make: the part that makes it, planned for what the rate asks of it
---@field block? bpgen.PlannedBlock  of a step made in plants, the part planned for the share of the rate the recipe asks of it

-- Whether the planner may build a step wide (see `bpgen.StageRequest.wide`): the blueprint is of the design with one belt of
-- each material (which has the underground belts the woven input belts need) and the step has no raw item next to a made one. A step
-- that burns fuel needs the pole of the blueprint to reach the inserters of the input side of its machine from the output side;
-- one that burns none (the electric furnace) needs to be a furnace, whose plates and bricks go to other columns and so are the ones
-- that need both lanes. The planner decides the rest: a step fed raw items, or by one that it builds wide (steel plate from iron plate).
---@param job bpgen.Job
---@param stage bpgen.StageData
---@param machine_size integer
---@return boolean
local function may_be_wide(job, stage, machine_size)
  if job.input_options == nil or stage.raw_item ~= nil then
    return false
  end
  if stage.fuel == nil then
    return stage.machine_type == "furnace"
  end
  return layout.pole_reach(job.names.pole_supply_distance) > machine_size
end

-- How many inserters the input side of a step's machines gets, with one belt and with woven ones, and how many belts the step
-- takes from, at most. The pipe of a machine that takes a fluid leaves the top and the bottom row of its input side: from one belt,
-- or one inserter on each of two woven belts (none without the weave).
---@param job bpgen.Job
---@param stage bpgen.StageData
---@param machine_size integer
---@return integer max_input
---@return integer|nil max_woven_input
---@return integer most_belts
local function input_slots(job, stage, machine_size)
  local weaves = stage_checks.can_weave(job)
  if #stage.recipe.fluids > 0 then
    local slots, most_woven, belts = stage_checks.fluid_slots(stage, weaves)
    return assert(slots, "generator: no room for inserters beside the pipes of a machine of size " .. machine_size), most_woven, assert(belts)
  end
  return layout.max_input_inserters(machine_size), weaves and layout.max_woven_inserters(machine_size) or nil, stage_checks.most_input_belts(job)
end

-- How many items a minute one inserter moves, with the belts of the blueprint (see `planner.inserter_items_per_minute`).
---@param job bpgen.Job
---@param inserter bpgen.InserterData
---@return number
local function items_per_minute(job, inserter)
  return planner.inserter_items_per_minute(inserter.rotation_speed, inserter.stack_size, job.belt_speed)
end

-- What the planner is told about one step: the inserters that feed and empty each
-- of its machines, as many as the layout leaves room for.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return bpgen.StageRequest
local function stage_request(job, stage)
  local machine_size = recipe_tree.machine_size_of(stage)
  local max_input, max_woven_input, belts = input_slots(job, stage, machine_size)
  return {
    product = stage.item,
    recipe = stage.recipe,
    machine_speed = stage.machine_speed,
    slower_speeds = stage.slower_speeds, boosted_speed = stage.boosted_speed,
    fuel = stage.fuel,
    inserters = {
      items_per_minute = items_per_minute(job, job.inserter),
      long_items_per_minute = items_per_minute(job, job.long_inserter),
      fast_items_per_minute = job.fast_inserter and items_per_minute(job, job.fast_inserter) or nil,
      bulk_items_per_minute = job.bulk_inserter and items_per_minute(job, job.bulk_inserter) or nil,
      max_input = max_input,
      max_woven_input = max_woven_input,
      most_belts = belts,
      max_output = stage_checks.max_output_inserters(stage, machine_size),
      machine_size = machine_size,
      split_output = stage_checks.can_split_output(job, machine_size),
    },
    wide = may_be_wide(job, stage, machine_size),
    fluid = #stage.recipe.fluids > 0 or nil,
  }
end

-- The most a step made in plants makes a minute: what its part makes at the most (the planner is asked once, and the answer is kept).
---@param stage bpgen.StageData  with `plants`
---@return number
local function plants_max(stage)
  local plants = stage.plants --[[@as {job: bpgen.Job, max_output: number|nil}]]
  plants.max_output = plants.max_output or assert(dispatch.max_rate_of(plants.job), "generator: a part made in plants says no most that it makes")
  return plants.max_output
end

-- The items that the plants of a step make with its item, as the planner is told, each with how many they make of it for one of the item: the
-- uranium-238 of the column of centrifuges that makes the uranium-235 (see `bpgen.ChainStage.coproducts`). Nil when there are none.
---@param stage bpgen.StageData
---@return bpgen.BlockCoproduct[]|nil
local function coproducts_of(stage)
  if not stage.coproducts then
    return nil
  end
  local made, also = planner.amount_made(stage.recipe, stage.item), {}
  for index, name in ipairs(stage.coproducts) do
    also[index] = {name = name, per_product = planner.amount_made(stage.recipe, name) / made}
  end
  return also
end

-- A step made in plants as the planner wants it: one block that makes its item, and what it makes with it, up to what the part makes at the most.
---@param stage bpgen.StageData  with `plants`
---@return bpgen.StageRequest
local function block_request(stage)
  return {
    product = stage.item, recipe = stage.recipe, machine_speed = stage.machine_speed,
    block = {max_output = plants_max(stage), also = coproducts_of(stage)},
  }
end

-- A step as the planner wants it, with the steps that make its ingredients.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return bpgen.StageTree
local function stage_tree(job, stage)
  if stage.plants then
    return {stage = block_request(stage), suppliers = {}}
  end
  local suppliers = {}
  for index, supplier in ipairs(stage.suppliers) do
    suppliers[index] = stage_tree(job, supplier)
  end
  return {stage = stage_request(job, stage), suppliers = suppliers}
end

-- The most the root makes a minute that the part that makes the fluid of a step can supply, `per_root` being how many of the step's item go into one of
-- the root's: what the part makes at the most (the planner is asked once, and the answer is kept) over the fluid that one item of the root takes of it
-- there. Nil when no part makes a fluid of the step.
---@param stage bpgen.StageData
---@param per_root number
---@return number|nil
local function step_fluid_limit(stage, per_root)
  local supplier = stage.fluid_supplier
  if not supplier then
    return nil
  end
  supplier.max_output = supplier.max_output or assert(dispatch.max_rate_of(supplier.job), "generator: a part that makes a fluid says no most that it makes")
  return supplier.max_output / (per_root * supplier.amount / planner.amount_made(stage.recipe, stage.item))
end

-- The most the root makes a minute that the parts that make fluids can supply, the least that any of them allows, for a step and the steps below it. Nil
-- when no part makes a fluid of any of them.
---@param stage bpgen.StageData
---@param per_root number  how many of the step's item go into one of the root's
---@return number|nil
local function fluid_limit(stage, per_root)
  local most = step_fluid_limit(stage, per_root)
  for _, supplier in ipairs(stage.suppliers) do
    local below = fluid_limit(supplier, per_root * planner.taken_per_product(stage.recipe, stage.item, supplier.item))
    if below then
      most = math.min(most or below, below)
    end
  end
  return most
end

-- What the planner is asked for this job: the belt lane, and the inserters of each step.
---@param job bpgen.Job
---@return bpgen.TreeRequest
function belts_kind.tree_request(job)
  return {
    rate_per_minute = job.rate_per_minute,
    lane_items_per_minute = planner.lane_items_per_minute(job.belt_speed),
    root = stage_tree(job, job.root),
    most_per_minute = fluid_limit(job.root, 1),
  }
end

-- Each step of the tree with its plan.
---@param stage bpgen.StageData
---@param plans bpgen.PlanTree  the plans in the shape of `stage`'s tree
---@return bpgen.PlannedStage
local function planned_tree(stage, plans)
  local suppliers = {}
  for index, supplier in ipairs(stage.suppliers) do
    suppliers[index] = planned_tree(supplier, plans.suppliers[index])
  end
  return {stage = stage, plan = plans.plan, suppliers = suppliers}
end

-- Plans the part of every step made in plants for what the rate asks of it: its load is the share of what it makes at the most.
---@param planned bpgen.PlannedStage
local function plan_blocks(planned)
  for _, planned_stage in ipairs(in_order(planned, {})) do
    local plants = planned_stage.stage.plants
    if plants then
      planned_stage.block = dispatch.plan_block(job_reader.part_of(plants.job, {rate_per_minute = planned_stage.plan.load * plants_max(planned_stage.stage)}))
    end
  end
end

-- Plans the part that makes the fluid of a step and of each step below it, for what the rate asked takes of it (not for what the whole machines of
-- the step could take).
---@param planned bpgen.PlannedStage
---@param rate_per_minute number  what the rate asked takes of the step's item
local function plan_fluid_blocks(planned, rate_per_minute)
  local stage = planned.stage
  local supplier = stage.fluid_supplier
  if supplier then
    local crafts = rate_per_minute / planner.amount_made(stage.recipe, stage.item)
    planned.fluid_block = dispatch.plan_block(job_reader.part_of(supplier.job, {rate_per_minute = crafts * supplier.amount}))
  end
  for _, below in ipairs(planned.suppliers) do
    plan_fluid_blocks(below, rate_per_minute * planner.taken_per_product(stage.recipe, stage.item, below.stage.item))
  end
end

-- The most a step makes a minute with what the parts made apart supply, to it and to the steps below it: they are planned for what the
-- rate asks, which can be less than the machines of the steps could take. No limit (`math.huge`) without such a part. What a part makes of its
-- other item is the fixed amount it makes for one of its own, which is more than the part makes when pairs of machines turn that item into more
-- of its own, but the part is planned to leave the step what it takes of that (`bpgen.CentrifugeRequest.other_taken_per_product`), so the other
-- item never decides.
---@param planned bpgen.PlannedStage
---@return number
local function most_from_parts(planned)
  if planned.block then
    return planned.block.output
  end
  local stage, supplies = planned.stage, {}
  if planned.fluid_block then
    supplies[stage.fluid_supplier.fluid] = planned.fluid_block.output
  end
  for _, supplier in ipairs(planned.suppliers) do
    local made = most_from_parts(supplier)
    supplies[supplier.stage.item] = made
    for _, also in ipairs(coproducts_of(supplier.stage) or {}) do
      supplies[also.name] = made * also.per_product
    end
  end
  return planner.most_from(stage.recipe, stage.item, supplies)
end

-- Ask the planner, with the limits the game data gives: the belt lane, and the
-- inserters of each step. Returns each step with its plan, or nil and the message
-- for the player.
---@param job bpgen.Job
---@return bpgen.PlannedStage|nil
---@return LocalisedString|nil error_message
function belts_kind.make_plans(job)
  local plans, reason, max_rate = planner.plan_tree(belts_kind.tree_request(job))
  if not plans then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plans
    return nil, messages.plan_problem(reason, max_rate)
  end
  local planned = planned_tree(job.root, plans)
  plan_blocks(planned)
  plan_fluid_blocks(planned, job.rate_per_minute)
  planned.plan.output_per_minute = math.min(planned.plan.output_per_minute, most_from_parts(planned))
  return planned, nil
end

-- The recipe to set on the machines of a step: an assembling machine is blank until it is
-- told, a furnace picks its recipe from what it is given and the rocket silo has its one fixed: neither has a recipe to set.
---@param stage bpgen.StageData
---@return string|nil
local function recipe_to_set(stage)
  if stage.machine_type == "furnace" or stage.fixed_recipe then
    return nil
  end
  return stage.recipe.name
end

-- What a step takes from the belts that come in, for the design that brings in one belt of each
-- material: its raw ingredients, then the fuel. A step with made ingredients takes either one raw
-- item and no fuel (the feed of its raw column), or only fuel (`fuel_problem` in stage_checks allows nothing else). A fluid does not
-- come in on a belt: the pipes bring it.
---@param planned bpgen.PlannedStage  with its `demand`
---@return bpgen.Feed
local function feed_of(planned)
  local items = {}
  for _, entry in ipairs(planned.demand) do
    if not entry.is_fluid then
      items[#items + 1] = {name = entry.name, amount = entry.amount}
    end
  end
  return {items = items}
end

-- Whether a step takes from two input belts: the planner then gives the four lanes of both.
---@param planned bpgen.PlannedStage
---@return boolean
local function takes_two_belts(planned)
  return planned.plan.wide and #planned.plan.lanes == 4
end

-- How much of what a step takes of an item comes on the first of its two input belts. The fuel comes on it alone. Of
-- the ingredient of a step that burns fuel it takes what one lane carries, since the fuel has the other. A step that
-- burns none has the ingredient on both lanes of both belts and an inserter of each machine on each, so each brings half.
---@param planned bpgen.PlannedStage
---@param entry bpgen.Demand
---@param lane number  what one lane of a belt carries a minute
---@return number
local function on_first_belt(planned, entry, lane)
  if entry.is_fuel then
    return entry.amount
  end
  if planned.stage.fuel == nil then
    return entry.amount / 2
  end
  return math.min(entry.amount, lane)
end

-- What a step takes from its two input belts: what `on_first_belt` says on the first, and the rest of its ingredient on
-- the second.
---@param planned bpgen.PlannedStage  with its `demand`
---@param lane number  what one lane of a belt carries a minute
---@return bpgen.Feed first
---@return bpgen.Feed second
local function wide_feeds(planned, lane)
  local first, second = {}, {}
  for _, entry in ipairs(planned.demand) do
    local on_first = on_first_belt(planned, entry, lane)
    first[#first + 1] = {name = entry.name, amount = on_first}
    if not entry.is_fuel then
      second[#second + 1] = {name = entry.name, amount = entry.amount - on_first}
    end
  end
  return {items = first}, {items = second}
end

-- What a step takes from the belts that come in, by where it rides: a step that eats only raw items takes it on the
-- belt of raw items that ends in it (the first result; for a step built wide, on two belts: the second result is what
-- the second one carries), a step that eats what another step makes and burns fuel takes the fuel on the free lane of
-- the belt between them (the third).
---@param planned bpgen.PlannedStage  with its `demand`
---@param lane number  what one lane of a belt carries a minute
---@return bpgen.Feed|nil feed
---@return bpgen.Feed|nil second_feed
---@return bpgen.Feed|nil fuel_feed
local function feeds_of(planned, lane)
  if #planned.suppliers > 0 then
    return nil, nil, planned.stage.fuel and feed_of(planned) or nil
  end
  if takes_two_belts(planned) then
    local feed, second_feed = wide_feeds(planned, lane)
    return feed, second_feed, nil
  end
  return feed_of(planned), nil, nil
end

-- The belts that a step built wide has besides its output belt: a second input belt, or, for a step fed by another one (steel plate from iron
-- plate), a belt of fuel of its own instead. A step that burns no fuel (the electric furnace) and gets enough from one belt has neither.
---@param planned bpgen.PlannedStage
---@return boolean second_input_belt
---@return boolean fuel_belt
local function belts_of_wide(planned)
  if not takes_two_belts(planned) then
    return false, false
  end
  local fuel_belt = #planned.suppliers > 0
  return not fuel_belt, fuel_belt
end

-- The size of a step's machines and how many inserters each has, as the layout wants it: a step built wide has its output
-- belt winding for machines in twos and, when it takes from two input belts (see `takes_two_belts`), its second input belt,
-- or, fed by another step (steel plate from iron plate), a belt of fuel of its own, woven with the belt before it.
-- The poles of a column stand beside the output side alone when one there reaches the input inserters (a medium pole
-- does for a 2 x 2 machine: they are 3 tiles away) and so also powers the machine and the output inserters, which
-- takes half the poles; a column of 2 x 2 furnaces built wide needs it, as its input side is full (it is only built wide
-- when the pole reaches, see `may_be_wide`). A 3 x 3 furnace keeps a free tile on its input side for a pole. A column that
-- takes a fluid keeps poles of its own beside its pipes, whatever the pole reaches.
---@param planned bpgen.PlannedStage
---@param pole_reach integer  how many tiles away from its own a pole of the blueprint powers (`layout.pole_reach`)
---@return bpgen.Shape
local function shape_of(planned, pole_reach)
  local second_input_belt, fuel_belt = belts_of_wide(planned)
  local machine_size = recipe_tree.machine_size_of(planned.stage)
  local fluid = #planned.stage.recipe.fluids > 0
  return {
    machine_size = machine_size,
    input_inserters = planned.plan.input_inserters,
    input_tier = planned.plan.input_tier,
    long_inserters = planned.plan.long_inserters,
    input_belts = planned.plan.belt_inserters,
    output_inserters = planned.plan.output_inserters,
    output_tier = planned.plan.output_tier,
    output_paired = planned.plan.wide or planned.plan.paired,
    output_split = planned.plan.split,
    output_plain = planned.plan.output_plain,
    input_from_below = planned.plan.two_in,
    powered_from_output = pole_reach > machine_size and not fluid,
    second_input_belt = second_input_belt,
    fuel_belt = fuel_belt,
    fluid_input = fluid or nil,
    fluid_connections = fluid and stage_checks.fluid_connections_of(planned.stage) or nil,
    modules = module_data.requests(planned.stage, planned.plan.machines, planned.plan.speed_modules),
    beacon = module_data.beacon_shape(planned.stage, planned.plan.beaconed),
  }
end

local layout_stage -- defined below: a step is laid out with the steps that make its ingredients

-- What the layout is told about what a step eats: the steps that make its ingredients, each saying which belt of this step it rides, then the raw
-- item that goes with them, if any, which has no machines and only a belt (on belt a).
---@param planned bpgen.PlannedStage  with its `demand`
---@param lane number  what one lane of a belt carries a minute
---@param pole_reach integer
---@return (bpgen.StageLayout|bpgen.RawSupplier)[]
local function layout_suppliers(planned, lane, pole_reach)
  local suppliers = {}
  for index, supplier in ipairs(planned.suppliers) do
    suppliers[index] = layout_stage(supplier, lane, pole_reach)
    suppliers[index].belt = planner.belt_of(planned.plan.belts, supplier.stage.item)
    suppliers[index].second_belt = planner.second_belt_of(planned.plan.belts, supplier.stage.item)
  end
  local raw_item = planned.stage.raw_item
  if raw_item then
    suppliers[#suppliers + 1] = {raw_item = raw_item, feed = feed_of(planned)}
  end
  return suppliers
end

-- The fluid a step takes that comes in from outside, one that no machines of the blueprint make (the water of concrete); nil for any other step.
---@param planned bpgen.PlannedStage
---@return string|nil
local function inlet_fluid_of(planned)
  local fluid = planned.stage.recipe.fluids[1]
  if fluid and not planned.fluid_block then
    return fluid.name
  end
  return nil
end

-- What the layout is told about a step and what it eats: the steps that make its
-- ingredients, each saying which belt of this step it rides, then the raw item that goes
-- with them, if any, which has no machines and only a belt (on belt a). A step that eats only
-- raw items also says what it takes of them (`feed`), which `rows.build_pure` uses.
---@param planned bpgen.PlannedStage  with its `demand`
---@param lane number  what one lane of a belt carries a minute
---@param pole_reach integer  how many tiles away from its own a pole of the blueprint powers (`layout.pole_reach`)
---@return bpgen.StageLayout
function layout_stage(planned, lane, pole_reach)
  if planned.block then
    return {plants = planned.block.build()}
  end
  local suppliers = layout_suppliers(planned, lane, pole_reach)
  local feed, second_feed, fuel_feed = feeds_of(planned, lane)
  return {
    machine_count = planned.plan.machines,
    load = planned.plan.load,
    machine = planned.stage.machine,
    recipe = recipe_to_set(planned.stage),
    shape = shape_of(planned, pole_reach),
    suppliers = suppliers,
    feed = feed,
    second_feed = second_feed,
    fuel_feed = fuel_feed,
    fluid_supplier = planned.fluid_block and planned.fluid_block.build() or nil,
    inlet_fluid = inlet_fluid_of(planned),
  }
end

-- The entities of the blueprint, and the names of the items of the belts the player brings in from
-- the top down (nothing for the original design: there the player brings a belt for each chain, and
-- the message names the raw items).
---@param job bpgen.Job
---@param planned bpgen.PlannedStage  with its `demand`
---@return bpgen.Entity[] entities
---@return string[]|nil belts
---@return bpgen.StageLayout root  what the blueprint was laid out from
---@return bpgen.Supply[] supplies  the belts the player brings in (none for the original design)
local function build_entities(job, planned)
  local root = layout_stage(planned, planner.lane_items_per_minute(job.belt_speed), layout.pole_reach(job.names.pole_supply_distance))
  if not job.input_options then
    local entities, _, entries = rows.build(root, job.names)
    return entities, nil, root, entries
  end
  local entities, supplies = rows.build_pure(root, job.names, job.input_options)
  local belts = {}
  for _, supply in ipairs(supplies) do
    if supply.type ~= "fluid" then
      belts[#belts + 1] = supply.item
    end
  end
  return entities, belts, root, supplies
end

-- Lay out the planned machines and word the results for the player.
---@param job bpgen.Job
---@param planned bpgen.PlannedStage
---@return bpgen.Generated
local function assemble(job, planned)
  local raws = accounting.raw_amounts(planned) -- also notes what each step takes, which the layout needs
  local entities, belts, root, supplies = build_entities(job, planned)
  finishing.add_labels(job, entities, root, supplies)
  finishing.add_lights(job, entities, root, supplies)
  local ready = messages.ready(planned.plan.output_per_minute, planned.stage.item, raws, belts)
  if planned.plan.split then
    ready = messages.on_two_belts(ready)
  end
  return {
    entities = entities,
    description = messages.description(job.item_name, planned.plan.output_per_minute, accounting.stage_summaries(planned)),
    message = messages.with_excess(messages.with_seed(ready, accounting.pairs_to_seed(planned)), accounting.excesses(planned)),
  }
end

-- What the generator asks of this kind (see `bpgen.Kind`): the reason one of the machines of a recipe on belts cannot be built with, as a message for
-- the player, or nil.
---@param job bpgen.Job
---@return LocalisedString|nil
function belts_kind.problem(job)
  for _, stage in ipairs(in_order(job.root, {})) do
    local problem = stage_part_problem(job, stage)
    if problem then
      return problem
    end
  end
  return nil
end

---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function belts_kind.max_rate(job)
  return planner.max_tree_rate(belts_kind.tree_request(job))
end

-- What the blueprint of the job takes a minute, at a rate no higher than the most it makes.
---@param job bpgen.Job
---@return bpgen.RawAmount[]
function belts_kind.raws(job)
  local planned = assert(belts_kind.make_plans(job), "generator: the belts cannot make what is asked of them, though the most they make said they can")
  return accounting.raw_amounts(planned)
end

-- The blueprint of the job, or nil and the message for the player when it cannot be planned.
---@param job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
function belts_kind.generate(job)
  local planned, refusal = belts_kind.make_plans(job)
  if not planned then
    return nil, refusal
  end

  return assemble(job, planned)
end

belts_kind.layout_stage = layout_stage -- the kinds after this one ask it too

return belts_kind
