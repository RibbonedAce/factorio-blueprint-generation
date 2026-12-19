-- scripts/generator/kinds/centrifuges.lua
-- The kind of an item that machines make two of from one raw item by chance (the uranium-235 of uranium processing, with the uranium-238 that
-- is left): a column of centrifuges with the belt of ore, the inserters that put the excess into chests and the belt of both items
-- (scripts/centrifuges.lua). The rate is of the item the recipe makes less of. Part of the generator (scripts/generator.lua).

local constants = require("scripts.constants")
local planner = require("scripts.planner")
local layout = require("scripts.layout")
local centrifuges = require("scripts.centrifuges")
local kovarex = require("scripts.kovarex")
local plants_block = require("scripts.plants_block")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game_data")
local module_data = require("scripts.generator.module_data")
local finishing = require("scripts.generator.finishing")
local fluid_plant_kind = require("scripts.generator.kinds.fluid_plant")

local centrifuges_kind = {}

-- The inserters of the tiers the force has, by tier.
---@param job bpgen.Job
---@return table<bpgen.InserterTier, bpgen.InserterData>
local function inserters_of(job)
  return {plain = job.inserter, fast = job.fast_inserter, bulk = job.bulk_inserter}
end

-- Those of them that the game says can be set to an item: every inserter of the base game and Space Age can (its `filter_count` is 5), so
-- these are the tiers of the usual ladder; a game that gives some no filters leaves them out.
---@param job bpgen.Job
---@return table<bpgen.InserterTier, bpgen.InserterData>
local function filtering_inserters(job)
  local found = {}
  for tier, inserter in pairs(inserters_of(job)) do
    if inserter.filters > 0 then
      found[tier] = inserter
    end
  end
  return found
end

-- Whether the force has an inserter that can be set to an item.
---@param job bpgen.Job
---@return boolean
local function has_filtering_inserter(job)
  return next(filtering_inserters(job)) ~= nil
end

-- Whether the pole of the blueprint powers what the column has: it reaches two tiles (to power the inserters of both sides of a machine) and its
-- wire reaches from the poles of one machine to the next and, with pairs of machines that enrich the excess, from the pole of one pair to the next.
---@param job bpgen.Job
---@return boolean
local function poles_fit(job)
  local names = job.names
  if layout.pole_reach(names.pole_supply_distance) < 2 or not fluid_plant_kind.poles_fit_plant(names, constants.WINDING_MACHINE_SIZE) then
    return false
  end
  return not job.enrichment or names.pole_wire_distance >= kovarex.PAIR_HEIGHT
end

-- The reason the buildings the column is made of cannot be had, as a message for the player, or nil: an inserter that can be set to an item, a
-- chest, and a pole that reaches two tiles (to power the inserters of both sides of a machine) with a wire for the poles of the column.
---@param job bpgen.Job
---@return LocalisedString|nil
local function buildings_problem(job)
  local item = job.root.item
  if not has_filtering_inserter(job) then
    return messages.centrifuge_inserters(item)
  end
  if not job.chest then
    return messages.centrifuge_chest(item)
  end
  if not poles_fit(job) then
    return messages.centrifuge_poles(item)
  end
  return nil
end

-- The reason the machines of the step cannot be built with, as a message for the player, or nil: a recipe of two items from one, in a square
-- electric machine of 3 x 3 (the size the winding belt is drawn for), and the buildings of `buildings_problem` and the underground belt.
---@param job bpgen.Job
---@return LocalisedString|nil
function centrifuges_kind.problem(job)
  local stage = job.root
  if stage.machine_size ~= constants.WINDING_MACHINE_SIZE then
    return messages.unsupported_machine()
  end
  if not (stage.energy_source and stage.energy_source.kind == "electric") then
    return messages.unsupported_energy()
  end
  if not planner.is_centrifuge_recipe(stage.recipe, stage.item) then
    return messages.unsupported_recipe()
  end
  if not game_data.all_exist({job.names.underground}) then
    return messages.missing_prototype()
  end
  return buildings_problem(job)
end

-- The item of the recipe that the rate is not of: the excess.
---@param stage bpgen.StageData
---@return string
local function other_item(stage)
  for _, product in ipairs(stage.recipe.products) do
    if product.name ~= stage.item then
      return product.name
    end
  end
  error("generator: the recipe " .. stage.recipe.name .. " makes one item only")
end

-- What the planner is asked for the column of machines of the job: what each tier of inserter moves, which of them can be set to an item, and
-- what the inserter that puts the excess into chests moves.
---@param job bpgen.Job
---@return bpgen.CentrifugeRequest
function centrifuges_kind.request(job)
  local stage, step = job.root, job.enrichment
  local unloader = assert(game_data.unloader_of(job), "generator: the excess of the machines has no inserter to put it into a chest")
  return {
    recipe = stage.recipe, product = stage.item, machine_speed = stage.machine_speed, rate_per_minute = job.rate_per_minute,
    lane_items_per_minute = planner.lane_items_per_minute(job.belt_speed),
    inserters = game_data.rates_of(inserters_of(job), job.belt_speed),
    filtering = game_data.rates_of(filtering_inserters(job), job.belt_speed), unload_items_per_minute = unloader.rate,
    enrichment = step and {recipe = step.recipe, machine_speed = step.machine_speed} or nil,
  }
end

-- The plan of the column for the job: what the planner gives.
---@param job bpgen.Job
---@return bpgen.CentrifugePlan|nil
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
function centrifuges_kind.plan(job)
  return planner.plan_centrifuges(centrifuges_kind.request(job))
end

-- The pairs of machines of a plan that has them, as the layout is asked for them: the machines of the step that makes more of the product from the
-- excess (they are the machines of the column), the modules they take, and the one tier of inserter all their inserters are.
---@param job bpgen.Job  with an `enrichment`
---@param plan bpgen.CentrifugePlan  with `pairs`
---@return bpgen.PairsBuild
local function pairs_build_of(job, plan)
  local step = job.enrichment --[[@as bpgen.StageData]]
  assert(step.machine == job.root.machine, "generator: the machines of the pairs that enrich the excess are not those of the column")
  return {
    count = plan.pairs --[[@as integer]], recipe = step.recipe.name, modules = module_data.requests(step, 2 * plan.pairs, nil),
    inserter = fluid_plant_kind.inserter_name(job.names, plan.pair_tier --[[@as bpgen.InserterTier]]), stock = plan.stock --[[@as number]],
  }
end

-- What the layout is asked for the plan. A plan with pairs is of a column for the product alone: the excess goes to them.
---@param job bpgen.Job
---@param plan bpgen.CentrifugePlan
---@return bpgen.CentrifugesBuild
local function build_of(job, plan)
  local stage, names = job.root, job.names
  local unloader = assert(game_data.unloader_of(job))
  local build = {
    machine = stage.machine, recipe = stage.recipe.name, count = plan.machines, product = stage.item, other = other_item(stage),
    modules = module_data.requests(stage, plan.machines, nil),
    input_inserter = fluid_plant_kind.inserter_name(names, plan.input_tier), filter_inserter = fluid_plant_kind.inserter_name(names, plan.filter_tier),
    unloader = fluid_plant_kind.inserter_name(names, unloader.tier), unloaders = plan.unloaders, chest = job.chest --[[@as string]],
    belt = names.belt, underground = names.underground --[[@as string]], pole = names.pole,
    pole_supply_distance = names.pole_supply_distance, pole_wire_distance = names.pole_wire_distance,
  }
  if plan.pairs then
    build.product_only, build.enrichment = true, pairs_build_of(job, plan)
  end
  return build
end

-- What the machines of a plan take a minute: the ore.
---@param job bpgen.Job
---@param plan bpgen.CentrifugePlan
---@return bpgen.RawAmount[]
local function raws_of(job, plan)
  return {{name = job.root.recipe.ingredients[1].name, amount = plan.ore_per_minute}}
end

-- The machines of a plan for the description of the blueprint: the ore machines, and the machines of the pairs with the recipe they are set to.
---@param plan bpgen.CentrifugePlan
---@param build bpgen.CentrifugesBuild
---@return bpgen.StageSummary[]
local function summaries_of(plan, build)
  local summaries = {{machines = plan.machines, machine = build.machine}}
  if build.enrichment then
    summaries[2] = {machines = 2 * build.enrichment.count, machine = build.machine .. " (" .. build.enrichment.recipe .. ")"}
  end
  return summaries
end

-- What the player is told of a blueprint: what it makes of both items and the ore it takes in a minute; with pairs of machines that enrich the
-- excess, what to put into them by hand and what of the excess is left for the chests.
---@param job bpgen.Job
---@param plan bpgen.CentrifugePlan
---@param other string  the excess
---@param raws bpgen.RawAmount[]
---@return LocalisedString
local function message_of(job, plan, other, raws)
  local excess = {name = other, amount = plan.other_per_minute}
  if not plan.pairs then
    return messages.ready_with_excess(plan.output_per_minute, job.root.item, raws, excess)
  end
  local ready = messages.ready_enriched(plan.output_per_minute, job.root.item, raws, plan.pairs, plan.seed --[[@as number]], plan.stock --[[@as number]])
  return messages.with_excess(ready, excess.amount > constants.EPSILON and {excess} or {})
end

-- The column of machines for the item asked for, and the words for the player: what the blueprint makes of both items and the ore it takes in a
-- minute.
---@param job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
local function generate_centrifuges(job)
  local plan, reason, max_rate = centrifuges_kind.plan(job)
  if not plan then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plan
    return nil, messages.plan_problem(reason, max_rate)
  end
  local build = build_of(job, plan)
  local entities, entries = centrifuges.build(build)
  local raws, sizes = raws_of(job, plan), {[build.machine] = constants.WINDING_MACHINE_SIZE}
  finishing.add_inlet_labels(job, entities, entries, {ore = {name = raws[1].name, type = "item"}}, sizes)
  finishing.add_row_lights(job, entities, entries, sizes)
  return {
    entities = entities,
    description = messages.description(job.item_name, plan.output_per_minute, summaries_of(plan, build)),
    message = message_of(job, plan, build.other, raws),
  }
end

-- What the generator asks of this kind (see `bpgen.Kind`).
---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function centrifuges_kind.max_rate(job)
  return planner.max_centrifuge_rate(centrifuges_kind.request(job))
end

-- What a blueprint of the job takes a minute at its rate (the pump limit asks every kind).
---@param job bpgen.Job
---@return bpgen.RawAmount[]
function centrifuges_kind.raws(job)
  local plan = assert(centrifuges_kind.plan(job), "generator: the machines cannot make what the job asks of them, though the most they make said they can")
  return raws_of(job, plan)
end

-- The column of machines as a block among the columns of a recipe on belts (the fuel cell takes both uranium items from it, on one belt): planned
-- for the rate of the job, with the belt of ore that comes in beside it. What it makes of the other item is what it has in excess, which it
-- puts into its chests, and the belt carries both items, one on each lane, or the step's item alone when the step takes only that.
---@param job bpgen.Job
---@return bpgen.PlannedBlock
local function plan_centrifuge_block(job)
  local plan = assert(centrifuges_kind.plan(job), "generator: the machines cannot make what the part asks of them, though the most they make said they can")
  local build, raws = build_of(job, plan), raws_of(job, plan)
  build.product_only = not job.root.coproducts -- the step that takes from the column asks for one item of the two
  local sizes = {[build.machine] = constants.WINDING_MACHINE_SIZE}
  local feeds = {ore = {items = {{name = raws[1].name, amount = raws[1].amount}}}}
  return {
    output = plan.output_per_minute, raws = raws, fluids = {}, summaries = {{machines = plan.machines, machine = build.machine}},
    excess = {name = build.other, amount = plan.other_per_minute},
    build = function() return plants_block.of_centrifuges(centrifuges.build_block(build), feeds, sizes, build.product_only) end,
  }
end

centrifuges_kind.generate = generate_centrifuges
centrifuges_kind.plan_block = plan_centrifuge_block

return centrifuges_kind
