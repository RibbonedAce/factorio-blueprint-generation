-- scripts/planner/fluids/fluid_blocks.lua
-- The plans of the recipes that take or make a fluid: a row of machines that makes a fluid, plants that make an item from a fluid, with the machines
-- that make the fluid. The plants that take two items are in item_fluid_blocks.lua. Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local throughput = require("scripts.planner.throughput")
local inserter_flow = require("scripts.planner.belts.inserter_flow")
local fluid_shared = require("scripts.planner.fluids.fluid_shared")
local modules = require("scripts.planner.modules")
local beacons = require("scripts.planner.beacons")

local fluid_blocks = {}

local EPSILON = constants.EPSILON
local slow_lone_machine, output_inserter_count = fluid_shared.slow_lone_machine, fluid_shared.output_inserter_count
local output_winds, plants_carried, plants_needed = fluid_shared.output_winds, fluid_shared.plants_carried, fluid_shared.plants_needed
local plants_able = fluid_shared.plants_able

-- Whether the recipe takes one fluid and nothing else and makes the product (see `throughput.is_supported`): a row of machines makes a fluid
-- from it, or a plant of machines an item.
---@param recipe bpgen.Recipe
---@param product_name string
---@return boolean
function fluid_blocks.is_fluid_recipe(recipe, product_name)
  return #recipe.ingredients == 0 and #recipe.fluids == 1 and throughput.is_supported(recipe, product_name)
end

-- Whether the recipe takes one fluid or two, or one fluid and one item, and nothing else and makes the product (see `throughput.is_supported`): a
-- plant of machines makes an item from it, from the fluid that machines of a row make and a second that comes in by a pipe, or an item
-- that comes in by a belt, if there is one.
---@param recipe bpgen.Recipe
---@param product_name string
---@return boolean
function fluid_blocks.is_plant_recipe(recipe, product_name)
  local items, fluids = #recipe.ingredients, #recipe.fluids
  local fits = (items == 0 and (fluids == 1 or fluids == 2)) or (items == 1 and fluids == 1)
  return fits and throughput.is_supported(recipe, product_name)
end

-- How many crafts one machine of a row makes in a minute: a craft takes recipe.energy / machine_speed seconds.
---@param request bpgen.FluidRowRequest
---@return number
local function fluid_crafts_per_minute(request)
  return 60 * request.machine_speed / request.recipe.energy
end

-- How much of its fluid one machine of a row makes in a minute.
---@param request bpgen.FluidRowRequest
---@return number
local function fluid_output_per_machine(request)
  return fluid_crafts_per_minute(request) * throughput.amount_made(request.recipe, request.product)
end

-- How many machines a row has at most: as many as stand in the length one run of pipes may have (a pipe carries all the fluid
-- the machines on it need, so there is no limit of its flow). A row always has one.
---@param request bpgen.FluidRowRequest
---@return integer
local function most_fluid_machines(request)
  return math.max(1, request.machines_that_fit)
end

-- The most a row of machines that make a fluid can make a minute: as much as the machines that fit in a run of pipes make. Nil and the
-- reason when the recipe is not one the planner handles.
---@param request bpgen.FluidRowRequest
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function fluid_blocks.max_fluid_row_rate(request)
  if not fluid_blocks.is_fluid_recipe(request.recipe, request.product) then
    return nil, "unsupported-recipe"
  end
  return most_fluid_machines(request) * fluid_output_per_machine(request), nil
end

-- The fewest machines of a column that needs `without` of them for `request.rate_per_minute` when a beacon stands between the two machines of each
-- pair (scripts/planner/beacons.lua), and what they make a minute in all: nil for both when the request has no `boosted_speed`, or the column needs
-- three machines or fewer or no fewer with beacons. The machines run at the speed in the field `speed_field`, or at `boosted_speed` where a beacon
-- reaches them, and `makes` says what one of them makes a minute in a request.
---@generic T: {rate_per_minute: number, boosted_speed?: number, beaconed_that_fit?: integer, energy_beacon?: boolean}
---@param request T
---@param speed_field string
---@param makes fun(request: T): number
---@param without integer
---@return integer|nil machines
---@return number|nil output
function fluid_blocks.with_beacons(request, speed_field, makes, without)
  if not request.boosted_speed then
    return nil, nil
  end
  local plain, better = makes(request), makes(modules.at_speed(request, speed_field, request.boosted_speed))
  local most = assert(request.beaconed_that_fit, "planner: a column that may have beacons says no number of machines that fit with them")
  local fewer = beacons.fewest_for(without, request.rate_per_minute, plain, better, most, request.energy_beacon)
  if not fewer then
    return nil, nil
  end
  return fewer, beacons.capacity(fewer, beacons.in_pairs, plain, better)
end

-- How many machines a row needs for `request.rate_per_minute` units of the fluid a minute, and what they make in all (a whole
-- number of machines makes a little more than asked). Nil, the reason and the most a row can make when the rate is more
-- than the machines that fit make.
---@param request bpgen.FluidRowRequest
---@return bpgen.FluidRowPlan|nil plan
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
function fluid_blocks.plan_fluid_row(request)
  local max_rate, reason = fluid_blocks.max_fluid_row_rate(request)
  if not max_rate then
    return nil, reason
  end
  local speed_modules
  request, speed_modules = slow_lone_machine(request, "machine_speed", request.slower_speeds, fluid_output_per_machine, request.rate_per_minute)
  local per_machine = fluid_output_per_machine(request)
  local machines = throughput.whole_machines(request.rate_per_minute / per_machine)
  if machines > most_fluid_machines(request) then
    return nil, "rate-too-high", max_rate
  end
  local fewer, output = fluid_blocks.with_beacons(request, "machine_speed", fluid_output_per_machine, machines)
  return {
    machines = fewer or machines, output_per_minute = output or machines * per_machine, per_machine = per_machine, speed_modules = speed_modules,
    beaconed = fewer and true or nil,
  }
end

-- The tier of an inserter of a plant that moves `flow` items a minute, with what it moves: of the slowest of which one
-- moves it, of the plain one (`plain_rate`) and the faster ones the request gives, else of the best.
---@param request bpgen.FluidPlantRequest
---@param flow number
---@param plain_rate number
---@return bpgen.TierRate
local function plant_inserter(request, flow, plain_rate)
  local faster = request.faster_inserters or {}
  local limits = {items_per_minute = plain_rate, fast_items_per_minute = faster.fast, bulk_items_per_minute = faster.bulk}
  return inserter_flow.tier_for(flow, limits --[[@as bpgen.InserterLimits]])
end

-- What a machine of a plant takes or makes of `amount` a craft, a minute at full speed.
---@param request bpgen.FluidPlantRequest
---@param amount number
---@return number
local function plant_flow(request, amount)
  return 60 * request.machine_speed / request.recipe.energy * amount
end

-- The output inserters of each machine of a plant, of one tier: as many as take what it makes at full speed.
---@param request bpgen.FluidPlantRequest
---@return integer count
---@return bpgen.TierRate inserter
local function plant_output(request)
  local flow = plant_flow(request, throughput.amount_made(request.recipe, request.product))
  local inserter = plant_inserter(request, flow, request.inserter_items_per_minute)
  return output_inserter_count(flow, inserter.rate, request.output_inserters_max), inserter
end

---@param request bpgen.FluidPlantRequest
---@return integer
local function plant_output_inserters(request)
  return (plant_output(request))
end

-- The input inserter of each machine of a plant that takes an item, for what it takes of it at full speed; nil without one.
---@param request bpgen.FluidPlantRequest
---@return bpgen.TierRate|nil
local function plant_input(request)
  local item = request.recipe.ingredients[1]
  if not item then
    return nil
  end
  local plain = assert(request.input_inserter_items_per_minute, "planner: no input inserter for the item of the plant")
  return plant_inserter(request, plant_flow(request, item.amount), plain)
end

-- What one machine of a plant makes a minute: what it makes at full speed, held down to what its output inserters move and,
-- when it takes an item, to what its input inserter brings of it.
---@param request bpgen.FluidPlantRequest
---@return number
local function plant_output_each(request)
  local made = throughput.amount_made(request.recipe, request.product)
  local count, inserter = plant_output(request)
  local output = math.min(plant_flow(request, made), count * inserter.rate)
  local input = plant_input(request)
  if not input then
    return output
  end
  return math.min(output, input.rate / assert(request.recipe.ingredients[1], "planner: the recipe takes no item").amount * made)
end

-- How many crafts one machine of a plant makes in a minute, making `plant_output_each`.
---@param request bpgen.FluidPlantRequest
---@return number
local function plant_crafts_each(request)
  return plant_output_each(request) / throughput.amount_made(request.recipe, request.product)
end

-- What a lane of the output belt of plants takes, in plants' worth, and how the belt winds.
---@param request bpgen.FluidPlantRequest
---@return number one_lane
---@return "double"|"paired"|nil winding
local function plant_belt(request)
  local winding = throughput.winding_kind(plant_output_inserters(request), request.output_inserters_max == 2)
  if request.one_lane then
    winding = nil -- one lane carries what is asked for (see `throughput.for_rate`)
  end
  return request.lane_items_per_minute / plant_output_each(request), winding
end

-- How many plants' worth of product `plants` plants put on their belt (see `fluid_shared.plants_carried`), no more than one lane takes when
-- the belt is not to wind.
---@param request bpgen.FluidPlantRequest
---@param plants integer
---@return number
local function plants_on_belt(request, plants)
  local one_lane, winding = plant_belt(request)
  local carried = plants_carried(plants, one_lane, winding)
  return request.one_lane and math.min(carried, one_lane) or carried
end

-- What a plant that stands alone puts on its belt a minute.
---@param request bpgen.FluidPlantRequest
---@return number
local function lone_plant_output(request)
  return plants_on_belt(request, 1) * plant_output_each(request)
end

-- The fluid the machines of the row make that the recipe of the plant takes: the fluid ingredient named like their product (or like the fluid
-- they are asked for, when the recipe makes several). Nil when the recipe takes none of that name.
---@param request bpgen.FluidPlantRequest
---@return bpgen.RecipeItem|nil
local function source_ingredient(request)
  local made = request.maker_fluid or assert(request.maker_recipe.products[1], "planner: the recipe that makes the fluid makes nothing").name
  for _, fluid in ipairs(request.recipe.fluids) do
    if fluid.name == made then
      return fluid
    end
  end
  return nil
end

-- How much of the fluid the machines of the row make one machine of a plant takes in a minute.
---@param request bpgen.FluidPlantRequest
---@return number
local function plant_fluid_each(request)
  return plant_crafts_each(request) * assert(source_ingredient(request), "planner: the recipe takes no fluid that the machines of the row make").amount
end

-- The name of the fluid the recipe that makes the plants' fluid makes first.
---@param request bpgen.FluidPlantRequest
---@return string
local function maker_product_name(request)
  return assert(request.maker_recipe.products[1], "planner: the recipe that makes the fluid makes nothing").name
end

-- What the planner is asked for the row of machines that make the fluid the plant takes.
---@param request bpgen.FluidPlantRequest
---@return bpgen.FluidRowRequest
local function fluid_source_request(request)
  return {
    product = maker_product_name(request), recipe = request.maker_recipe, machine_speed = request.maker_speed,
    rate_per_minute = 0, machines_that_fit = request.makers_that_fit,
  }
end

-- Whether the recipe of the plant and the recipe that makes its fluid are ones the planner handles: a row of machines of a recipe that takes
-- one fluid and makes it, or a block that says what it makes.
---@param request bpgen.FluidPlantRequest
---@return boolean
local function fluid_plant_supported(request)
  local makes_fluid = request.maker_supply ~= nil
    or fluid_blocks.is_fluid_recipe(request.maker_recipe, maker_product_name(request))
  return fluid_blocks.is_plant_recipe(request.recipe, request.product) and makes_fluid and source_ingredient(request) ~= nil
end

-- The most of the fluid the makers make a minute: what the machines of a row that fit in the length a run of pipes may have make, or what a
-- block of several columns of machines says it makes at the most.
---@param request bpgen.FluidPlantRequest
---@return number
local function most_fluid(request)
  if request.maker_most then
    return request.maker_most
  end
  local source = fluid_source_request(request)
  return most_fluid_machines(source) * fluid_output_per_machine(source)
end

-- How many machines the plant has at most: as many as the output belt takes from (see `throughput.belt_most_machines`), as many as stand
-- in the length one run of pipes may have, as many as the fluid that the most machines that make it (and fit) make, and, when the plant
-- takes an item, as many as the belt that brings it in carries (`request.item_belt_items_per_minute`). At least one.
---@param request bpgen.FluidPlantRequest
---@return integer
local function most_plants(request)
  local by_lane = throughput.belt_most_machines(plant_belt(request))
  local by_fluid = most_fluid(request) / plant_fluid_each(request)
  local item = request.recipe.ingredients[1]
  local by_item = math.huge
  if item then
    local on_belt = assert(request.item_belt_items_per_minute, "planner: a plant that takes an item says how many its belt carries")
    by_item = on_belt / (plant_crafts_each(request) * item.amount)
  end
  return math.max(1, math.floor(math.min(by_lane, by_fluid, by_item, request.plants_that_fit) + EPSILON))
end

-- The most a plant of machines that make an item from a fluid can make a minute. Nil and the reason when a recipe is not one the
-- planner handles.
---@param request bpgen.FluidPlantRequest
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function fluid_blocks.max_fluid_plant_rate(request)
  if not fluid_plant_supported(request) then
    return nil, "unsupported-recipe"
  end
  return plants_on_belt(request, most_plants(request)) * plant_output_each(request), nil
end

-- What the plants take a minute, when they make `crafts` crafts, of the fluids of the recipe that come in by a pipe (the ones the machines
-- of the row do not make).
---@param request bpgen.FluidPlantRequest
---@param crafts number
---@return bpgen.RawAmount[]
local function supplied_amounts(request, crafts)
  local supplied = {}
  for _, other in ipairs(request.recipe.fluids) do
    if other ~= source_ingredient(request) then
      supplied[#supplied + 1] = {name = other.name, amount = crafts * other.amount}
    end
  end
  return supplied
end

-- What the plants take a minute, when they make `crafts` crafts, of the item of the recipe, which comes in by a belt: a list of one, or none.
---@param request bpgen.FluidPlantRequest
---@param crafts number
---@return bpgen.RawAmount[]
local function item_amounts(request, crafts)
  local item = request.recipe.ingredients[1]
  return {item and {name = item.name, amount = crafts * item.amount} or nil}
end

-- How much of the fluid the makers make the plants take for one of their items.
---@param request bpgen.FluidPlantRequest
---@return number
local function fluid_per_item(request)
  return assert(source_ingredient(request)).amount / throughput.amount_made(request.recipe, request.product)
end

-- How many items of the plants one machine that makes their fluid feeds a minute.
---@param request bpgen.FluidPlantRequest
---@return number
local function items_per_maker(request)
  return fluid_output_per_machine(fluid_source_request(request)) / fluid_per_item(request)
end

-- How many machines of the row make the fluid the rate asks for (not what the whole machines of the plant could take), what
-- the blueprint then makes of the item a minute (what its `plants` machines make, or what the fluid of those machines
-- allows, if less) and the speed modules of a lone one of them (nil for every slot).
---@param request bpgen.FluidPlantRequest
---@param made number  what the plants make a minute at the most
---@return integer makers
---@return number output_per_minute
---@return integer|nil maker_speed_modules
---@return boolean beaconed  whether a beacon stands between the two machines of each pair of the makers
local function fed_by_makers(request, made)
  local fed, speed_modules = slow_lone_machine(request, "maker_speed", request.maker_slower_speeds, items_per_maker, request.rate_per_minute)
  local each = items_per_maker(fed)
  local makers = throughput.whole_machines(request.rate_per_minute / each)
  local view = modules.at_speed(fed, "boosted_speed", fed.maker_boosted_speed) -- the fields that `with_beacons` reads, of the makers
  view.beaconed_that_fit, view.energy_beacon = fed.makers_beaconed_that_fit, fed.maker_energy_beacon
  local fewer, beaconed_output = fluid_blocks.with_beacons(view, "maker_speed", items_per_maker, makers)
  return fewer or makers, math.min(made, beaconed_output or makers * each), speed_modules, fewer ~= nil
end

-- The block that makes the fluid (of several columns of machines), planned for what the rate asks of it, and what the blueprint then makes of the
-- item: what all the plants make, or what the fluid of the block allows, if less.
---@param request bpgen.FluidPlantRequest  with `maker_supply`
---@param made number  what the plants make a minute at the most
---@return bpgen.PlannedBlock block
---@return number output
local function fed_by_block(request, made)
  local per_item = fluid_per_item(request)
  local supply_of = assert(request.maker_supply, "planner: a block that makes the fluid says what it supplies")
  local supply = supply_of(request.rate_per_minute * per_item)
  return supply.block, math.min(made, supply.output / per_item)
end

-- What the makers of the fluid are in a plan: the machines of a row (and the speed modules of a lone one, and whether they have beacons) or the block,
-- and what the blueprint makes of the item with the fluid they make.
---@param request bpgen.FluidPlantRequest
---@param made number  what the plants make a minute at the most
---@return number output
---@return {makers?: integer, maker_speed_modules?: integer, makers_beaconed?: boolean, maker_block?: bpgen.PlannedBlock}
local function makers_of(request, made)
  if request.maker_supply then
    local block, output = fed_by_block(request, made)
    return output, {maker_block = block}
  end
  local makers, output, speed_modules, beaconed = fed_by_makers(request, made)
  return output, {makers = makers, maker_speed_modules = speed_modules, makers_beaconed = beaconed or nil}
end

-- The plan of `plants` plants and of the machines that make their fluid, without what one plant makes and its speed modules.
---@param request bpgen.FluidPlantRequest  with the speed of the plants as they are built
---@param plants integer
---@param made? number  what the plants make a minute at the most, when beacons make it other than the plants of the request do
---@return bpgen.FluidPlantPlan
local function plants_plan(request, plants, made)
  local output, makers = makers_of(request, made or plants_on_belt(request, plants) * plant_output_each(request))
  local crafts = output / throughput.amount_made(request.recipe, request.product)
  local fluid = crafts * assert(source_ingredient(request)).amount
  local maker, input = request.maker_recipe, plant_input(request)
  local count, inserter = plant_output(request)
  local plan = {
    plants = plants, output_per_minute = output, fluid_per_minute = fluid, output_inserters = count, output_tier = inserter.tier,
    input_tier = input and input.tier or "plain", output_winds = not request.one_lane and output_winds(count, request.output_inserters_max, plants),
    supplied = supplied_amounts(request, crafts), items = item_amounts(request, crafts),
  } --[[@as table<string, any>]] -- the fields of `makers` and `source_per_minute` are added below
  for key, value in pairs(makers) do
    plan[key] = value
  end
  if not request.maker_supply then
    local made = assert(maker.products[1], "planner: the recipe that makes the fluid makes nothing")
    plan.source_per_minute = fluid / throughput.amount_made(maker, made.name) * assert(maker.fluids[1], "planner: the recipe that makes the fluid takes none").amount
  end
  return plan --[[@as bpgen.FluidPlantPlan]]
end

-- How many machines a plant needs for `request.rate_per_minute` of the item (a whole number makes a little more than asked), and
-- how many machines of the row that makes the fluid the rate takes. Nil, the reason and the most a plant can make when the rate is more
-- than a lane carries or the fluid allows.
---@param request bpgen.FluidPlantRequest
---@return bpgen.FluidPlantPlan|nil plan
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
function fluid_blocks.plan_fluid_plant(request)
  local max_rate, reason = fluid_blocks.max_fluid_plant_rate(request)
  if not max_rate then
    return nil, reason
  end
  if request.rate_per_minute > max_rate + EPSILON then
    return nil, "rate-too-high", max_rate
  end
  local speed_modules
  request = throughput.for_rate(request, request.rate_per_minute)
  request, speed_modules = slow_lone_machine(request, "machine_speed", request.slower_speeds, lone_plant_output, request.rate_per_minute)
  local each = plant_output_each(request)
  local plants = plants_needed(request.rate_per_minute / each, plant_belt(request))
  local fewer, made, boosted = fluid_blocks.beaconed_plants(request, request.rate_per_minute, plants)
  local plan = plants_plan(boosted or request, fewer or plants, made)
  plan.per_plant, plan.speed_modules, plan.plants_beaconed = each, speed_modules, fewer and true or nil
  return plan
end

-- The plants of a column that make an item, when a beacon stands between the two plants of each pair (scripts/planner/beacons.lua): the fewest plants, below
-- the `plants` that `wanted` items a minute take without beacons, whose output belt takes what they make, the last plant of an odd number counted at its plain
-- speed; what they make a minute at the most; and the request at the speed a beacon gives, which their inserters are chosen for. Nil when the request has no
-- `boosted_speed`, the column needs three plants or fewer, or no fewer plants will do, or fit in the length of the pipes.
---@param request bpgen.FluidPlantRequest  as planned for the rate, with the speed of the plants
---@param wanted number
---@param plants integer
---@return integer|nil count
---@return number|nil made
---@return bpgen.FluidPlantRequest|nil boosted
function fluid_blocks.beaconed_plants(request, wanted, plants)
  if not request.boosted_speed or plants <= beacons.MOST_WITHOUT then
    return nil, nil, nil
  end
  local boosted = modules.at_speed(request, "machine_speed", request.boosted_speed)
  local each = fluid_blocks.plant_output_each(boosted)
  local share = math.min(fluid_blocks.plant_output_each(request), each) / each
  local load, one_lane, winding = wanted / each, fluid_blocks.plant_belt(boosted)
  local count = fluid_shared.plants_needed(load, one_lane, winding)
  while plants_able(count, share) < load - EPSILON do
    count = count + 1
  end
  local fit = assert(request.beaconed_that_fit, "planner: plants that may have beacons say no number that fit with them")
  if (count >= plants and not request.energy_beacon) or count > fit then
    return nil, nil, nil
  end
  return count, math.min(fluid_blocks.plants_on_belt(boosted, count), plants_able(count, share)) * each, boosted
end

-- The output side of plants that make an item, which the plants of the leftover of cracking share (scripts/planner/fluids/cracking.lua).
fluid_blocks.plant_output = plant_output
fluid_blocks.plant_output_each = plant_output_each
fluid_blocks.plant_belt = plant_belt
fluid_blocks.plants_on_belt = plants_on_belt
fluid_blocks.lone_plant_output = lone_plant_output

return fluid_blocks
