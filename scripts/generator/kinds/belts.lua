-- scripts/generator/kinds/belts.lua
-- The kind of a recipe on belts, one column of machines for each step: the plan of its tree (the chains plan their steps on belts here too) and the
-- layout of its blueprint. Part of the generator (scripts/generator.lua).

local planner = require("scripts.planner")
local layout = require("scripts.layout")
local rows = require("scripts.layout.rows")
local accounting = require("scripts.generator.accounting")
local belt_tiers = require("scripts.generator.belts.belt_tiers")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game.game_data")
local job_reader = require("scripts.generator.job_reader")
local recipe_tree = require("scripts.generator.recipes.tree")
local dispatch = require("scripts.generator.dispatch")
local stage_checks = require("scripts.generator.stage_checks")
local module_data = require("scripts.generator.game.module_data")
local fluid_output = require("scripts.generator.output.fluid_output")
local stage_feeds = require("scripts.generator.stage_feeds")

local belts_kind = {}

local in_order = accounting.in_order
local belt_per_product = fluid_output.per_product
local feed_of, feeds_of, belts_of_wide = stage_feeds.feed_of, stage_feeds.feeds_of, stage_feeds.belts_of_wide

-- The reason the part that makes the fluid of a step cannot be built, or nil. An oil blueprint that leaves something over needs a chest as a
-- part: the belt of what it leaves over would otherwise end inside the blueprint.
---@param stage bpgen.StageData
---@return LocalisedString|nil
local function supplier_problem(stage)
  local supplier = stage.fluid_supplier
  if not supplier then
    return nil
  end
  if supplier.job.leftover and not game_data.chest_for(supplier.job, supplier.job.leftover.item) then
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
---@field suppliers bpgen.PlannedStage[]  the steps that make its ingredients, in the order of `stage.suppliers`
---@field demand? bpgen.Demand[]  what the step takes itself of raw items, fuel and fluids a minute, once `raw_amounts` has run
---@field fluid_block? bpgen.PlannedBlock  of a step that takes a fluid that machines make: the part that makes it, planned for what the rate asks of it
---@field block? bpgen.PlannedBlock  of a step made in plants, the part planned for the share of the rate the recipe asks of it
---@field fluid_output? bpgen.FluidOutput  of the root, when its machines give a fluid besides the item on their belt (see `fluid_output.of`)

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
  return layout.max_input_inserters(machine_size, stage_checks.pole_reach_of(job)), weaves and layout.max_woven_inserters(machine_size) or nil, stage_checks.most_input_belts(job)
end

-- How many items a minute one inserter moves, with belts of that speed (see `planner.inserter_items_per_minute`).
---@param belt_speed number
---@param inserter bpgen.InserterData
---@return number
local function items_per_minute(belt_speed, inserter)
  return planner.inserter_items_per_minute(inserter.rotation_speed, inserter.stack_size, belt_speed)
end

-- How many items a minute one inserter of each tier moves in a step, with the inserters the policy chose for its row (see `bpgen.StageData.inserters`)
-- and the belts of the blueprint.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return bpgen.InserterLimits  with the rates only: `inserters_of` adds how many the layout leaves room for
local function rates_of_row(job, stage)
  local row = assert(stage.inserters, "generator: the step for " .. stage.item .. " has no inserters")
  local speed = stage.belt_speed or job.belt_speed -- the slowest belt the step takes from or drops on, when a policy gave some belts another tier
  return {
    items_per_minute = items_per_minute(speed, row.plain),
    long_items_per_minute = items_per_minute(speed, row.long),
    fast_items_per_minute = row.fast and items_per_minute(speed, row.fast) or nil,
    bulk_items_per_minute = row.bulk and items_per_minute(speed, row.bulk) or nil,
  } --[[@as bpgen.InserterLimits]]
end

-- The inserters of a step as the planner is told them: what each tier moves a minute (those the policy chose for its row), and how many the layout leaves
-- room for on each side.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@param machine_size integer
---@return bpgen.InserterLimits
local function inserters_of(job, stage, machine_size)
  local max_input, max_woven_input, belts = input_slots(job, stage, machine_size)
  local inserters = rates_of_row(job, stage)
  inserters.max_input, inserters.max_woven_input, inserters.most_belts = max_input, max_woven_input, belts
  inserters.max_output = stage_checks.max_output_inserters(stage, machine_size, job)
  inserters.machine_size = machine_size
  inserters.split_output = not stage.output_item and stage_checks.can_split_output(job, machine_size)
  return inserters
end

-- What the planner is told about one step: the inserters that feed and empty each
-- of its machines, as many as the layout leaves room for.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return bpgen.StageRequest
local function stage_request(job, stage)
  local machine_size = recipe_tree.machine_size_of(stage)
  return {
    product = stage.output_item or stage.item,
    recipe = stage.recipe,
    machine_speed = stage.machine_speed,
    slower_speeds = stage.slower_speeds, boosted_speed = stage.boosted_speed, energy_beacon = stage.energy_beacon,
    fuel = stage.fuel,
    inserters = inserters_of(job, stage, machine_size),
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
  local scale, most = belt_per_product(job.root), fluid_limit(job.root, 1)
  return {
    rate_per_minute = job.rate_per_minute * scale,
    lane_items_per_minute = planner.lane_items_per_minute(job.belt_speed),
    root = stage_tree(job, job.root),
    most_per_minute = most and most * scale,
  }
end

-- Each step of the tree with its plan.
---@param stage bpgen.StageData
---@param plans bpgen.PlanTree  the plans in the shape of `stage`'s tree
---@return bpgen.PlannedStage
local function planned_tree(stage, plans)
  local suppliers = {}
  for index, supplier in ipairs(stage.suppliers) do
    suppliers[index] = planned_tree(supplier, assert(plans.suppliers[index], "generator: the plans of a step have none for one of its suppliers"))
  end
  return {stage = stage, plan = plans.plan, suppliers = suppliers}
end

-- The part of a step made in plants, planned for what the rate asks of it: its load is the share of what it makes at the most. A step whose belts the policy of
-- the belts gave a tier of their own has its plants planned with it; when they cannot make that with it, the step goes back to the blueprint's belts.
---@param planned_stage bpgen.PlannedStage  with `stage.plants`
---@return bpgen.PlannedBlock
local function plan_block_of(planned_stage)
  local stage = planned_stage.stage
  local part = job_reader.part_of(assert(stage.plants, "generator: a step with a block made apart has no plants").job, {rate_per_minute = planned_stage.plan.load * plants_max(stage)})
  local block = dispatch.plan_block(belt_tiers.block_job(part, stage))
  if block then
    return block
  end
  stage.belt_tier = nil
  return dispatch.plan_whole_block(part)
end

-- Plans the part of every step made in plants.
---@param planned bpgen.PlannedStage
local function plan_blocks(planned)
  for _, planned_stage in ipairs(in_order(planned, {})) do
    if planned_stage.stage.plants then
      planned_stage.block = plan_block_of(planned_stage)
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
    planned.fluid_block = dispatch.plan_whole_block(job_reader.part_of(supplier.job, {rate_per_minute = crafts * supplier.amount}))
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
    supplies[assert(stage.fluid_supplier, "generator: a step with a block that makes its fluid has no supplier of it").fluid] = planned.fluid_block.output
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
    return nil, messages.plan_problem(reason, max_rate and max_rate / belt_per_product(job.root))
  end
  local planned = planned_tree(job.root, plans)
  plan_blocks(planned)
  plan_fluid_blocks(planned, job.rate_per_minute)
  planned.plan.output_per_minute = math.min(planned.plan.output_per_minute / belt_per_product(job.root), most_from_parts(planned))
  planned.fluid_output = fluid_output.of(job, planned)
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

-- The size of a step's machines and how many inserters each has, as the layout wants it: a step built wide has its output
-- belt winding for machines in twos and, when it takes from two input belts (see `stage_feeds.belts_of_wide`), its second input belt,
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
    output_inserters = planned.plan.output_inserters, output_tier = planned.plan.output_tier,
    output_paired = planned.plan.wide or planned.plan.paired,
    output_split = planned.plan.split,
    output_plain = planned.plan.output_plain,
    input_from_below = planned.plan.two_in,
    powered_from_output = pole_reach > machine_size and not fluid,
    second_input_belt = second_input_belt,
    fuel_belt = fuel_belt,
    fluid_input = fluid or nil,
    fluid_connections = fluid and stage_checks.fluid_connections_of(planned.stage) or nil,
    fluid_output = planned.fluid_output,
    modules = module_data.requests(planned.stage, planned.plan.machines, planned.plan.speed_modules),
    beacon = module_data.beacon_shape(planned.stage, planned.plan.beaconed),
  }
end

---@type fun(planned: bpgen.PlannedStage, lane: number, pole_reach: integer): bpgen.StageLayout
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

-- The tier of the output belts of the step that makes what a step takes, when that step's output is split on two belts (the two belts are the ones the
-- step takes from below), and it has a tier of its own; nil for any other step.
---@param planned bpgen.PlannedStage
---@return bpgen.BeltTier|nil
local function split_supplier_tier(planned)
  for _, supplier in ipairs(planned.suppliers) do
    if supplier.plan.split and supplier.stage.belt_tier then
      return supplier.stage.belt_tier
    end
  end
  return nil
end

-- The tiers of the belts a step's column draws that the policy of the belts gave one of their own (see scripts/generator/belts/belt_tiers.lua): its output belt
-- ("out"), the input belts of a step fed raw items ("a" and "b"), and the two belts it takes from a step whose output is split on two (they are the belts
-- that step drew, so they have its tier). Nothing for a step with only belts of the blueprint's tier.
---@param planned bpgen.PlannedStage
---@return table<bpgen.BeltWhich, bpgen.BeltTier>|nil
local function belt_tiers_of(planned)
  ---@type table<bpgen.BeltWhich, bpgen.BeltTier>
  local tiers = {}
  if planned.stage.belt_tier then
    tiers.out = planned.stage.belt_tier
  end
  for belt, tier in pairs(planned.stage.input_tiers or {}) do
    tiers[belt] = tier
  end
  local split = split_supplier_tier(planned)
  if split then
    tiers.a, tiers.b = split, split
  end
  return next(tiers) and tiers or nil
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
    local tier = planned.stage.belt_tier
    return {plants = planned.block.build(), belt_tiers = tier and {out = tier} or nil} --[[@as bpgen.StageLayout]] -- a part made in plants has only these
  end
  local suppliers = layout_suppliers(planned, lane, pole_reach)
  local feed, second_feed, fuel_feed = feeds_of(planned, lane)
  return {
    machine_count = planned.plan.machines,
    load = planned.plan.load,
    machine = planned.stage.machine,
    belt_tiers = belt_tiers_of(planned),
    inserter_names = planned.stage.inserters and planned.stage.inserters.names,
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
  finishing.add_product_chest(job, entities, finishing.machine_sizes_of(root, {}), planned.plan.output_per_minute)
  finishing.add_product_tank(job, entities, finishing.machine_sizes_of(root, {}))
  finishing.add_labels(job, entities, root, supplies)
  finishing.add_lights(job, entities, root, supplies)
  local ready = messages.ready(planned.plan.output_per_minute, planned.stage.item, raws, belts)
  if planned.plan.split then
    ready = messages.on_two_belts(ready)
  end
  if planned.fluid_output then
    ready = messages.with_kept(ready, {name = assert(planned.stage.output_item, "generator: a step that keeps a fluid has no item it keeps"), amount = planned.plan.output_per_minute * belt_per_product(planned.stage)})
  end
  return {
    entities = entities,
    description = messages.description(job.item_name, planned.plan.output_per_minute, accounting.stage_summaries(planned)),
    message = messages.with_excess(messages.with_seed(ready, accounting.pairs_to_seed(planned)), accounting.excesses(planned)),
    inputs = job.input_options and supplies or nil,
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
  local most, reason = planner.max_tree_rate(belts_kind.tree_request(job))
  return most and most / belt_per_product(job.root), reason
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
  planned = belt_tiers.refine(job, planned, belts_kind.make_plans)
  return assemble(job, planned)
end

belts_kind.layout_stage = layout_stage -- the kinds after this one ask it too

return belts_kind
