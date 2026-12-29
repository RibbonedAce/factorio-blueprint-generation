-- scripts/generator/kinds/centrifuges.lua
-- The kind of an item that machines make two of from one raw item by chance (the uranium-235 of uranium processing, with the uranium-238 that
-- is left): a column of centrifuges with the belt of ore, the inserters that put the excess into chests and the belt of both items
-- (scripts/layout/uranium/centrifuges.lua). The rate is of the item the recipe makes less of. Part of the generator (scripts/generator.lua).

local constants = require("scripts.core.constants")
local planner = require("scripts.planner")
local layout = require("scripts.layout")
local centrifuges = require("scripts.layout.uranium.centrifuges")
local kovarex = require("scripts.layout.uranium.kovarex")
local plants_block = require("scripts.layout.plants.plants_block")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game.game_data")
local belt_flow = require("scripts.generator.belts.belt_flow")
local module_data = require("scripts.generator.game.module_data")
local finishing = require("scripts.generator.finishing")
local fluid_plant_kind = require("scripts.generator.kinds.fluid_plant")

local centrifuges_kind = {}

-- The inserters of the tiers the force has, by tier.
---@param job bpgen.Job
---@return table<bpgen.InserterTier, bpgen.InserterData>
local function inserters_of(job)
  ---@type table<bpgen.InserterTier, bpgen.InserterData>
  local found = {}
  for tier, inserter in pairs({plain = job.inserter, fast = job.fast_inserter, bulk = job.bulk_inserter}) do -- `pairs` skips the tiers the force lacks
    found[tier --[[@as bpgen.InserterTier]]] = inserter --[[@as bpgen.InserterData]]
  end
  return found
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

-- The reason the buildings the column is made of cannot be had, as a message for the player, or nil: an inserter that can be set to an item, a
-- chest, and a pole that reaches two tiles (to power the inserters of both sides of a machine) with a wire for the poles of the column.
---@param job bpgen.Job
---@return LocalisedString|nil
local function buildings_problem(job)
  local item = job.root.item
  if not has_filtering_inserter(job) then
    return messages.centrifuge_inserters(item)
  end
  if not game_data.chest_for(job, other_item(job.root)) then
    return messages.centrifuge_chest(item)
  end
  if not poles_fit(job) then
    return messages.centrifuge_poles(item)
  end
  return nil
end

-- The reason the pairs of machines that make more of the product from the excess cannot be had, as a message for the player, or nil: no inserter of
-- the force moves what the two machines of a pair hand each other as fast as they make it. A part of a recipe on belts is asked for its most
-- before it is planned, so the player is told here and not by the plan.
---@param job bpgen.Job  with the buildings of `buildings_problem` (the chest the request needs)
---@return LocalisedString|nil
local function pairs_problem(job)
  if not job.enrichment then
    return nil
  end
  local _, reason = centrifuges_kind.max_rate(job)
  if reason == "pair-inserters" then
    return messages.plan_problem("pair-inserters")
  end
  return nil
end

-- The reason the machines of the step cannot be built with, as a message for the player, or nil: a recipe of two items from one, in a square
-- electric machine of 3 x 3 (the size the winding belt is drawn for), the buildings of `buildings_problem` and the underground belt, and, for
-- pairs of machines that enrich the excess, an inserter that moves what they hand each other.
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
  return buildings_problem(job) or pairs_problem(job)
end

-- What the planner is asked for the column of machines of the job: what each tier of inserter moves, which of them can be set to an item, and
-- what the inserter that puts the excess into chests moves.
---@param job bpgen.Job
---@return bpgen.CentrifugeRequest
function centrifuges_kind.request(job)
  local stage, step = job.root, job.enrichment
  local unloader = assert(game_data.unloader_of(job, other_item(stage)), "generator: the excess of the machines has no inserter to put it into a chest")
  return {
    recipe = stage.recipe, product = stage.item, machine_speed = stage.machine_speed, boosted_speed = stage.boosted_speed, energy_beacon = stage.energy_beacon,
    rate_per_minute = job.rate_per_minute,
    other_taken_per_product = job.other_taken_per_product, product_per_final = job.product_per_final,
    lane_items_per_minute = planner.lane_items_per_minute(job.belt_speed),
    inserters = game_data.rates_of(inserters_of(job), job.belt_speed),
    filtering = game_data.rates_of(filtering_inserters(job), job.belt_speed), unload_items_per_minute = unloader.rate,
    enrichment = step and {recipe = step.recipe, machine_speed = step.machine_speed, boosted_speed = step.boosted_speed, energy_beacon = step.energy_beacon} or nil,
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
-- excess (they are the machines of the column), the modules they take, the inserters of their feeds and exports and of the links between the
-- two machines of a pair (a tier of its own), the stock they keep and what a feed lets a machine hold.
---@param job bpgen.Job  with an `enrichment`
---@param plan bpgen.CentrifugePlan  with `pairs`
---@return bpgen.PairsBuild
local function pairs_build_of(job, plan)
  local step = job.enrichment --[[@as bpgen.StageData]]
  assert(step.machine == job.root.machine, "generator: the machines of the pairs that enrich the excess are not those of the column")
  local pairs_count = assert(plan.pairs, "generator: a plan with no pairs has none to build")
  return {
    count = pairs_count, recipe = assert(step.recipe.name, "generator: the recipe of the pairs has no name"), modules = module_data.requests(step, 2 * pairs_count --[[@as integer]], nil),
    beacon = module_data.beacon_shape(step, plan.pairs_beaconed),
    inserter = fluid_plant_kind.inserter_name(job.names, plan.pair_tier --[[@as bpgen.InserterTier]]),
    link_inserter = fluid_plant_kind.inserter_name(job.names, plan.link_tier --[[@as bpgen.InserterTier]]),
    stock = plan.stock --[[@as number]], limit = plan.limit --[[@as number]],
  }
end

-- What the layout is asked for the plan. A column on its own with pairs is for the product alone (`product_only`): the excess goes to the pairs
-- and nothing takes the other item off the belt. The column of a part of a recipe that takes both items has both on its belt, pairs or not.
---@param job bpgen.Job
---@param plan bpgen.CentrifugePlan
---@param product_only boolean  the belt of the column carries the product alone
---@return bpgen.CentrifugesBuild
local function build_of(job, plan, product_only)
  local stage, names = job.root, job.names
  local unloader = assert(game_data.unloader_of(job, other_item(stage)))
  local build = {
    machine = assert(stage.machine, "generator: the column of centrifuges has a machine"), recipe = assert(stage.recipe.name, "generator: the recipe of the column has no name"),
    count = plan.machines, product = stage.item, other = other_item(stage),
    modules = module_data.requests(stage, plan.machines, nil), product_only = product_only, beacon = module_data.beacon_shape(stage, plan.beaconed),
    input_inserter = fluid_plant_kind.inserter_name(names, plan.input_tier), filter_inserter = fluid_plant_kind.inserter_name(names, plan.filter_tier),
    unloader = fluid_plant_kind.inserter_name(names, unloader.tier), unloaders = plan.unloaders, chest = game_data.chest_for(job, other_item(stage)) --[[@as string]],
    belt = names.belt, underground = names.underground --[[@as string]], pole = names.pole,
    pole_supply_distance = names.pole_supply_distance, pole_wire_distance = names.pole_wire_distance,
  }
  if plan.pairs then
    build.enrichment = pairs_build_of(job, plan)
  end
  return build
end

-- What the machines of a plan take a minute: the ore.
---@param job bpgen.Job
---@param plan bpgen.CentrifugePlan
---@return bpgen.RawAmount[]
local function raws_of(job, plan)
  return {{name = assert(job.root.recipe.ingredients[1], "generator: the recipe takes no ore").name, amount = plan.ore_per_minute}}
end

-- How many beacons a build has: one between the two machines of each pair of ore machines, and one between a pair of machines of the Kovarex
-- process and the next.
---@param build bpgen.CentrifugesBuild
---@return integer
local function beacon_count(build)
  local count = build.beacon and math.floor(build.count / 2) or 0
  local pairs_build = build.enrichment
  if pairs_build and pairs_build.beacon then
    count = count + pairs_build.count - 1
  end
  return count
end

-- The machines of a plan for the description of the blueprint: the ore machines, and the machines of the pairs with the recipe they are set to, and
-- the beacons of either.
---@param plan bpgen.CentrifugePlan
---@param build bpgen.CentrifugesBuild
---@return bpgen.StageSummary[]
local function summaries_of(plan, build)
  local summaries = {{machines = plan.machines, machine = build.machine}}
  if build.enrichment then
    summaries[#summaries + 1] = {machines = 2 * build.enrichment.count, machine = build.machine .. " (" .. build.enrichment.recipe .. ")"}
  end
  local beacon = build.beacon or (build.enrichment and build.enrichment.beacon)
  if beacon then
    summaries[#summaries + 1] = {machines = beacon_count(build), machine = beacon.name}
  end
  return summaries
end

-- The tiles on a side of what the build has that covers more than one: the machines, and the beacons of the column or of the pairs.
---@param build bpgen.CentrifugesBuild
---@return table<string, integer>
local function sizes_of(build)
  local sizes = {[build.machine] = constants.WINDING_MACHINE_SIZE}
  local beacon = build.beacon or (build.enrichment and build.enrichment.beacon)
  if beacon then
    sizes[beacon.name] = constants.BEACON_SIZE
  end
  return sizes
end

-- What the player is told of a blueprint: what it makes of both items and the ore it takes in a minute; with pairs of machines that enrich the
-- excess, what to put into them by hand (the excess is not put aside: nothing of it is made for the player).
---@param job bpgen.Job
---@param plan bpgen.CentrifugePlan
---@param other string  the excess
---@param raws bpgen.RawAmount[]
---@return LocalisedString
local function message_of(job, plan, other, raws)
  if not plan.pairs then
    return messages.ready_with_excess(plan.output_per_minute, job.root.item, raws, {name = other, amount = plan.other_per_minute})
  end
  return messages.ready_enriched(plan.output_per_minute, job.root.item, raws, plan.pairs, plan.seed --[[@as number]], plan.stock --[[@as number]])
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
  local build = build_of(job, plan, plan.pairs ~= nil)
  local entities, entries = centrifuges.build(build)
  local raws, sizes = raws_of(job, plan), sizes_of(build)
  finishing.add_product_chest(job, entities, sizes, plan.output_per_minute)
  local supplies = finishing.add_inlet_labels(job, entities, entries, {ore = {name = assert(raws[1], "generator: the column takes no ore").name, type = "item"}}, sizes)
  finishing.add_row_lights(job, entities, entries, sizes)
  return {
    entities = entities,
    description = messages.description(job.item_name, plan.output_per_minute, summaries_of(plan, build)),
    message = message_of(job, plan, build.other, raws),
    inputs = supplies,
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
-- puts into its chests, and the belt carries both items, one on each lane, or the step's item alone when the step takes only that. With the
-- pairs of machines that make more of the product from the excess (the force has the Kovarex process) the step takes the other item first and
-- the pairs get what it leaves, with no chests (what they do not take stays on the belt and the ore machines slow down); the pairs have to be
-- started by hand, which the block says (`bpgen.PlannedBlock.enriched`).
---@param job bpgen.Job
---@return bpgen.PlannedBlock|nil  nil for a job with belts of a tier of its own (`bpgen.Job.tiered`) that the machines cannot make the rate with
local function plan_centrifuge_block(job)
  local plan = centrifuges_kind.plan(job)
  if not plan then
    assert(job.tiered, "generator: the machines cannot make what the part asks of them, though the most they make said they can")
    return nil
  end
  local build, raws = build_of(job, plan, not job.root.coproducts), raws_of(job, plan) -- the step that takes from the column asks for one item of the two
  local sizes = sizes_of(build)
  local ore = assert(raws[1], "generator: the column takes no ore")
  local feeds = {ore = {items = {{name = ore.name, amount = ore.amount}}}}
  local row_below = build.product_only and build.enrichment == nil -- the belt that takes the excess to the chests ends in the last row (the belt of the pairs ends inside)
  return {
    output = plan.output_per_minute, raws = raws, fluids = {}, summaries = summaries_of(plan, build),
    excess = plan.other_per_minute > constants.EPSILON and {name = build.other, amount = plan.other_per_minute} or nil,
    enriched = plan.pairs and {pairs = plan.pairs, item = build.product, seed = plan.seed, stock = plan.stock} or nil,
    build = function() return plants_block.of_centrifuges(centrifuges.build_block(build), feeds, sizes, row_below) end,
  } --[[@as bpgen.PlannedBlock]] -- a plan with pairs has their seed and stock
end

-- The most items a minute on a belt of the blueprint: the ore, what it makes of both items and what it has in excess, or nil when the machines cannot make the
-- rate (`bpgen.Kind.belt_flow`).
---@param job bpgen.Job
---@return number|nil
function centrifuges_kind.belt_flow(job)
  local block = plan_centrifuge_block(job)
  return block and belt_flow.of_block(block) or nil
end

centrifuges_kind.generate = generate_centrifuges
centrifuges_kind.plan_block = plan_centrifuge_block

return centrifuges_kind
