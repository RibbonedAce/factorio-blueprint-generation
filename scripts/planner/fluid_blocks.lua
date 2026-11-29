-- scripts/planner/fluid_blocks.lua
-- The plans of the recipes that take or make a fluid: a row of machines that makes a fluid, plants that make an item from a fluid, with the machines
-- that make the fluid, and plants that make a fluid or an item from items and a fluid. Part of the planner (scripts/planner.lua).

local constants = require("scripts.constants")
local throughput = require("scripts.planner.throughput")
local inserter_flow = require("scripts.planner.inserter_flow")
local modules = require("scripts.planner.modules")

local fluid_blocks = {}

local EPSILON = constants.EPSILON

-- Gives machines that one with fewer speed modules than it has slots is enough for (see `modules.fewest_for_one`) that one's
-- speed: the request at it and how many speed modules it takes, or the request as it is and nil for every slot.
---@generic T: table
---@param request T
---@param speed_field string  the field of the request with the speed of these machines
---@param slower_speeds number[]|nil  their speeds with fewer speed modules
---@param makes fun(request: T): number  what one of them makes a minute, in a request
---@param wanted number  a minute
---@return T
---@return integer|nil speed_modules
local function slow_lone_machine(request, speed_field, slower_speeds, makes, wanted)
  local count, speed = modules.fewest_for_one(slower_speeds, function(speed) return makes(modules.at_speed(request, speed_field, speed)) end, wanted)
  if not count then
    return request, nil
  end
  return modules.at_speed(request, speed_field, speed --[[@as number]]), count
end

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
  return {machines = machines, output_per_minute = machines * per_machine, per_machine = per_machine, speed_modules = speed_modules}
end

-- How many output inserters a machine of a plant gets: as many as it takes to move what it makes at full speed, at most the
-- `output_inserters_max` the request allows (the two that a winding output belt serves, for a 3 x 3 machine; one when the request says
-- nothing). Two of them fill a lane each, so the belt carries two lanes of the product.
---@param machine_items_per_minute number  what the machine makes at full speed
---@param inserter_items_per_minute number
---@param most integer|nil
---@return integer
local function output_inserter_count(machine_items_per_minute, inserter_items_per_minute, most)
  return math.min(most or 1, throughput.inserters_needed(machine_items_per_minute, inserter_items_per_minute))
end

-- Whether the output belt of plants winds: with two inserters for each, or with one when the request allows winding and the plants go in
-- twos, which needs two of them (see `throughput.winding_kind`).
---@param inserters integer  for each plant
---@param most integer|nil  `output_inserters_max` of the request
---@param plants integer
---@return boolean
local function output_winds(inserters, most, plants)
  local kind = throughput.winding_kind(inserters, most == 2)
  return kind == "double" or (kind == "paired" and plants >= 2)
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
  return math.min(output, input.rate / request.recipe.ingredients[1].amount * made)
end

-- How many crafts one machine of a plant makes in a minute, making `plant_output_each`.
---@param request bpgen.FluidPlantRequest
---@return number
local function plant_crafts_each(request)
  return plant_output_each(request) / throughput.amount_made(request.recipe, request.product)
end

-- The fluid the machines of the row make that the recipe of the plant takes: the fluid ingredient named like their product. Nil when
-- the recipe takes none of that name.
---@param request bpgen.FluidPlantRequest
---@return bpgen.RecipeItem|nil
local function source_ingredient(request)
  local made = request.maker_recipe.products[1].name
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

-- What the planner is asked for the row of machines that make the fluid the plant takes.
---@param request bpgen.FluidPlantRequest
---@return bpgen.FluidRowRequest
local function fluid_source_request(request)
  return {
    product = request.maker_recipe.products[1].name, recipe = request.maker_recipe, machine_speed = request.maker_speed,
    rate_per_minute = 0, machines_that_fit = request.makers_that_fit,
  }
end

-- Whether the recipe of the plant and the recipe that makes its fluid are ones the planner handles.
---@param request bpgen.FluidPlantRequest
---@return boolean
local function fluid_plant_supported(request)
  return fluid_blocks.is_plant_recipe(request.recipe, request.product)
    and fluid_blocks.is_fluid_recipe(request.maker_recipe, request.maker_recipe.products[1].name)
    and source_ingredient(request) ~= nil
end

-- How many machines the plant has at most: as many as a lane of the output belt carries, as many as stand in the length one run of
-- pipes may have, as many as the fluid that the most machines that make it (and fit) make, and, when the plant takes an item, as many
-- as the belt that brings it in carries (`request.item_belt_items_per_minute`). At least one.
---@param request bpgen.FluidPlantRequest
---@return integer
local function most_plants(request)
  local source = fluid_source_request(request)
  local winding = throughput.winding_kind(plant_output_inserters(request), request.output_inserters_max == 2)
  local by_lane = throughput.belt_machines_worth(request.lane_items_per_minute / plant_output_each(request), winding)
  local by_fluid = most_fluid_machines(source) * fluid_output_per_machine(source) / plant_fluid_each(request)
  local item = request.recipe.ingredients[1]
  local by_item = item and request.item_belt_items_per_minute / (plant_crafts_each(request) * item.amount) or math.huge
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
  return most_plants(request) * plant_output_each(request), nil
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

-- How many items of the plants one machine that makes their fluid feeds a minute.
---@param request bpgen.FluidPlantRequest
---@return number
local function items_per_maker(request)
  local fluid_per_item = assert(source_ingredient(request)).amount / throughput.amount_made(request.recipe, request.product)
  return fluid_output_per_machine(fluid_source_request(request)) / fluid_per_item
end

-- How many machines of the row make the fluid the rate asks for (not what the whole machines of the plant could take), what
-- the blueprint then makes of the item a minute (what its `plants` machines make, or what the fluid of those machines
-- allows, if less) and the speed modules of a lone one of them (nil for every slot).
---@param request bpgen.FluidPlantRequest
---@param plants integer
---@return integer makers
---@return number output_per_minute
---@return integer|nil maker_speed_modules
local function fed_by_makers(request, plants)
  local fed, speed_modules = slow_lone_machine(request, "maker_speed", request.maker_slower_speeds, items_per_maker, request.rate_per_minute)
  local each = items_per_maker(fed)
  local makers = throughput.whole_machines(request.rate_per_minute / each)
  return makers, math.min(plants * plant_output_each(request), makers * each), speed_modules
end

-- The plan of `plants` plants and of the machines that make their fluid, without what one plant makes and its speed modules.
---@param request bpgen.FluidPlantRequest  with the speed of the plants as they are built
---@param plants integer
---@return bpgen.FluidPlantPlan
local function plants_plan(request, plants)
  local makers, output, maker_speed_modules = fed_by_makers(request, plants)
  local crafts = output / throughput.amount_made(request.recipe, request.product)
  local fluid = crafts * assert(source_ingredient(request)).amount
  local maker, input = request.maker_recipe, plant_input(request)
  local count, inserter = plant_output(request)
  return {
    plants = plants, makers = makers, output_per_minute = output, maker_speed_modules = maker_speed_modules,
    fluid_per_minute = fluid, output_inserters = count, output_tier = inserter.tier, input_tier = input and input.tier or "plain",
    output_winds = output_winds(count, request.output_inserters_max, plants),
    source_per_minute = fluid / throughput.amount_made(maker, maker.products[1].name) * maker.fluids[1].amount,
    supplied = supplied_amounts(request, crafts), items = item_amounts(request, crafts),
  }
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
  local speed_modules
  request, speed_modules = slow_lone_machine(request, "machine_speed", request.slower_speeds, plant_output_each, request.rate_per_minute)
  local each = plant_output_each(request)
  local plants = throughput.whole_machines(request.rate_per_minute / each)
  if plants > most_plants(request) then
    return nil, "rate-too-high", max_rate
  end
  local plan = plants_plan(request, plants)
  plan.per_plant, plan.speed_modules = each, speed_modules
  return plan
end

-- Whether the recipe of plants that make a fluid or an item from two items and a fluid is one the planner handles: two items, one fluid,
-- one product (the fluid of sulfuric acid, or the item of explosives).
---@param recipe bpgen.Recipe
---@param product_name string
---@return boolean
function fluid_blocks.is_item_fluid_recipe(recipe, product_name)
  return #recipe.ingredients == 2 and #recipe.fluids == 1 and throughput.is_supported(recipe, product_name)
end

-- Whether the product of the recipe of such plants is an item, which leaves each plant by an inserter onto a belt.
---@param recipe bpgen.Recipe
---@return boolean
local function makes_item(recipe)
  return recipe.products[1].type ~= "fluid"
end

-- The inserters a plant of two items may take its items with and give its product with, slowest first: the plain one, then
-- the faster ones the request gives.
---@param request bpgen.ItemFluidPlantsRequest
---@return bpgen.HandInserter[]
local function hand_inserters(request)
  local inserters = {{tier = "plain", rotation_speed = request.inserter_rotation_speed, stack_size = request.inserter_stack_size}}
  for _, faster in ipairs(request.faster_inserters or {}) do
    inserters[#inserters + 1] = faster
  end
  return inserters
end

-- How many crafts a minute one inserter keeps up with, when a craft takes it the swings for `amounts` of each item.
---@param request bpgen.ItemFluidPlantsRequest
---@param inserter bpgen.HandInserter
---@param amounts number[]
---@return number
local function crafts_moved(request, inserter, amounts)
  local ticks = throughput.inserter_ticks_for(inserter.rotation_speed, inserter.stack_size, request.belt_speed, amounts)
  return throughput.TICKS_PER_SECOND * throughput.SECONDS_PER_MINUTE / ticks
end

-- The inserter that brings the two items into a plant: the slowest that brings them as fast as its machine crafts, else the
-- one that brings them fastest. Gives the crafts a minute it brings them for.
---@param request bpgen.ItemFluidPlantsRequest
---@return bpgen.HandInserter inserter
---@return number crafts
local function item_fluid_input(request)
  local amounts = {}
  for _, item in ipairs(request.recipe.ingredients) do
    amounts[#amounts + 1] = item.amount
  end
  local machine = 60 * request.machine_speed / request.recipe.energy
  local best, most
  for _, inserter in ipairs(hand_inserters(request)) do
    local moved = crafts_moved(request, inserter, amounts)
    if not most or (most < machine - EPSILON and moved > most) then
      best, most = inserter, moved
    end
  end
  return best, most
end

-- The inserters that take the product out of a plant that makes an item: how many of which tier, as many as it takes to move
-- what the machine makes, up to what the request allows (see `output_inserter_count`).
---@param request bpgen.ItemFluidPlantsRequest
---@return integer count
---@return bpgen.HandInserter inserter
local function item_fluid_output(request)
  local made = 60 * request.machine_speed / request.recipe.energy * throughput.amount_made(request.recipe, request.product)
  local rates, by_tier = {}, {}
  for _, inserter in ipairs(hand_inserters(request)) do
    rates[inserter.tier] = throughput.inserter_items_per_minute(inserter.rotation_speed, inserter.stack_size, request.belt_speed)
    by_tier[inserter.tier] = inserter
  end
  local limits = {items_per_minute = rates.plain, fast_items_per_minute = rates.fast, bulk_items_per_minute = rates.bulk}
  local chosen = inserter_flow.tier_for(made, limits --[[@as bpgen.InserterLimits]])
  return output_inserter_count(made, chosen.rate, request.output_inserters_max), by_tier[chosen.tier]
end

-- How many output inserters a plant of `request` gets: one for a fluid, which leaves by a pipe (and the field says it takes none).
---@param request bpgen.ItemFluidPlantsRequest
---@return integer
local function item_fluid_output_inserters(request)
  if not makes_item(request.recipe) then
    return 1
  end
  return (item_fluid_output(request))
end

-- How many crafts a minute the output inserters of a plant that makes an item keep up with. They take the product away as
-- many at once as a craft makes before productivity, which adds crafts' worth of it (`batch` of `bpgen.RecipeItem`).
---@param request bpgen.ItemFluidPlantsRequest
---@return number
local function crafts_taken_away(request)
  local made = request.recipe.products[1]
  local batch = made.batch or made.amount -- a product productivity adds nothing to has no batch of its own
  local count, inserter = item_fluid_output(request)
  return count * crafts_moved(request, inserter, {batch}) * batch / made.amount
end

-- How many crafts one plant of `request` makes a minute: what its machine does at full speed, held down to what its input
-- inserter brings of the two items of a craft and, when it makes an item, to what its output inserters take away.
---@param request bpgen.ItemFluidPlantsRequest
---@return number
local function item_fluid_crafts_each(request)
  local _, brought = item_fluid_input(request)
  local crafts = math.min(60 * request.machine_speed / request.recipe.energy, brought)
  if makes_item(request.recipe) then
    crafts = math.min(crafts, crafts_taken_away(request))
  end
  return crafts
end

-- What one plant of `request` makes a minute.
---@param request bpgen.ItemFluidPlantsRequest
---@return number
local function item_fluid_output_each(request)
  return item_fluid_crafts_each(request) * throughput.amount_made(request.recipe, request.product)
end

-- How many plants of `request` there can be at most: as many as stand in the length a run of pipes may have and, when they make an item,
-- as a lane of the belt it leaves on carries. At least one.
---@param request bpgen.ItemFluidPlantsRequest
---@return integer
local function item_fluid_most_plants(request)
  local most = math.max(1, request.plants_that_fit)
  if makes_item(request.recipe) and request.lane_items_per_minute then
    local each = item_fluid_crafts_each(request) * throughput.amount_made(request.recipe, request.product)
    local winding = throughput.winding_kind(item_fluid_output_inserters(request), request.output_inserters_max == 2)
    local worth = throughput.belt_machines_worth(request.lane_items_per_minute / each, winding)
    most = math.max(1, math.min(most, math.floor(worth + EPSILON)))
  end
  return most
end

-- What `plants` plants take a minute of what their recipe takes, as a list of the amounts, from the item that comes first.
---@param request bpgen.ItemFluidPlantsRequest
---@param plants integer
---@return bpgen.RawAmount[] items
---@return bpgen.RawAmount[] fluids
local function item_fluid_amounts(request, plants)
  local crafts = plants * item_fluid_crafts_each(request)
  local items, fluids = {}, {}
  for _, item in ipairs(request.recipe.ingredients) do
    items[#items + 1] = {name = item.name, amount = crafts * item.amount}
  end
  for _, fluid in ipairs(request.recipe.fluids) do
    fluids[#fluids + 1] = {name = fluid.name, amount = crafts * fluid.amount}
  end
  return items, fluids
end

-- The most a plant of machines that make a fluid from two items and a fluid can make a minute: as many machines as stand in the length one
-- run of pipes may have, each making what its inserter brings the items of. Nil and the reason when the recipe is not one the planner
-- handles.
---@param request bpgen.ItemFluidPlantsRequest
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function fluid_blocks.max_item_fluid_plants_rate(request)
  if not fluid_blocks.is_item_fluid_recipe(request.recipe, request.product) then
    return nil, "unsupported-recipe"
  end
  return item_fluid_most_plants(request) * item_fluid_crafts_each(request) * throughput.amount_made(request.recipe, request.product), nil
end

-- How many machines make `request.rate_per_minute` of the fluid (a whole number makes a little more than asked), what each makes, and what
-- they take of the two items and the fluid. Nil, the reason and the most they can make when the rate is more than stand in the length of a
-- run of pipes.
---@param request bpgen.ItemFluidPlantsRequest
---@return bpgen.ItemFluidPlantsPlan|nil plan
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
function fluid_blocks.plan_item_fluid_plants(request)
  local max_rate, reason = fluid_blocks.max_item_fluid_plants_rate(request)
  if not max_rate then
    return nil, reason
  end
  local speed_modules
  request, speed_modules = slow_lone_machine(request, "machine_speed", request.slower_speeds, item_fluid_output_each, request.rate_per_minute)
  local each = item_fluid_output_each(request)
  local plants = throughput.whole_machines(request.rate_per_minute / each)
  if plants > item_fluid_most_plants(request) then
    return nil, "rate-too-high", max_rate
  end
  local items, fluids = item_fluid_amounts(request, plants)
  local output_tier = makes_item(request.recipe) and select(2, item_fluid_output(request)).tier or "plain"
  return {
    plants = plants, crafts_each = item_fluid_crafts_each(request), per_plant = each, output_per_minute = plants * each, items = items, fluids = fluids,
    speed_modules = speed_modules, input_tier = item_fluid_input(request).tier, output_tier = output_tier,
    output_inserters = item_fluid_output_inserters(request),
    output_winds = makes_item(request.recipe) and output_winds(item_fluid_output_inserters(request), request.output_inserters_max, plants),
  }
end

-- Each amount times `share`.
---@param amounts bpgen.RawAmount[]
---@param share number
---@return bpgen.RawAmount[]
local function shares_of(amounts, share)
  local scaled = {}
  for index, entry in ipairs(amounts) do
    scaled[index] = {name = entry.name, amount = entry.amount * share}
  end
  return scaled
end

-- A copy of the plan of the plants held down to `most` of their product a minute, as much as the parts that feed them supply, with what
-- they take of the items and the fluid held down alike. What one plant can do is as before.
---@param plan bpgen.ItemFluidPlantsPlan
---@param most number
---@return bpgen.ItemFluidPlantsPlan
function fluid_blocks.held_to(plan, most)
  local held = {}
  for key, value in pairs(plan) do
    held[key] = value
  end
  held.output_per_minute = math.min(plan.output_per_minute, most)
  local share = held.output_per_minute / plan.output_per_minute
  held.items, held.fluids = shares_of(plan.items, share), shares_of(plan.fluids, share)
  return held
end

return fluid_blocks
