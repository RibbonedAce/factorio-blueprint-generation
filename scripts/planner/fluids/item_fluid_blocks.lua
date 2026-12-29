-- scripts/planner/fluids/item_fluid_blocks.lua
-- The plans of plants that make a fluid or an item from two items and a fluid. Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local throughput = require("scripts.planner.throughput")
local inserter_flow = require("scripts.planner.belts.inserter_flow")
local fluid_shared = require("scripts.planner.fluids.fluid_shared")
local modules = require("scripts.planner.modules")
local beacons = require("scripts.planner.beacons")

local item_fluid_blocks = {}

local EPSILON = constants.EPSILON
local plants_able = fluid_shared.plants_able
local slow_lone_machine, output_inserter_count = fluid_shared.slow_lone_machine, fluid_shared.output_inserter_count
local output_winds, plants_carried, plants_needed = fluid_shared.output_winds, fluid_shared.plants_carried, fluid_shared.plants_needed

-- Whether the recipe of plants that make a fluid or an item from two items and a fluid is one the planner handles: two items, one fluid,
-- one product (the fluid of sulfuric acid, or the item of explosives).
---@param recipe bpgen.Recipe
---@param product_name string
---@return boolean
function item_fluid_blocks.is_item_fluid_recipe(recipe, product_name)
  return #recipe.ingredients == 2 and #recipe.fluids == 1 and throughput.is_supported(recipe, product_name)
end

-- Whether the product of the recipe of such plants is an item, which leaves each plant by an inserter onto a belt.
---@param recipe bpgen.Recipe
---@return boolean
local function makes_item(recipe)
  return assert(recipe.products[1], "planner: the recipe makes nothing").type ~= "fluid"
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
  return inserters --[[@as bpgen.HandInserter[] ]] -- the planner reads the tier, the turn and the hand of an inserter, not the filters it can take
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
  ---@type bpgen.HandInserter|nil
  local best
  ---@type number|nil
  local most
  for _, inserter in ipairs(hand_inserters(request)) do
    local moved = crafts_moved(request, inserter, amounts)
    if not most or (most < machine - EPSILON and moved > most) then
      best, most = inserter, moved
    end
  end
  assert(best and most, "planner: a plant of two items has a plain inserter to bring them")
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
  local made = assert(request.recipe.products[1], "planner: the recipe makes nothing")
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

-- What a lane of the output belt of plants of two items takes, in plants' worth, and how the belt winds: no limit for a fluid, which
-- leaves by a pipe, or without a lane given.
---@param request bpgen.ItemFluidPlantsRequest
---@return number one_lane
---@return "double"|"paired"|nil winding
local function item_fluid_belt(request)
  if not (makes_item(request.recipe) and request.lane_items_per_minute) then
    return math.huge, nil
  end
  local winding = throughput.winding_kind(item_fluid_output_inserters(request), request.output_inserters_max == 2)
  if request.one_lane then
    winding = nil -- one lane carries what is asked for (see `throughput.for_rate`)
  end
  return request.lane_items_per_minute / item_fluid_output_each(request), winding
end

-- What a plant of two items that stands alone puts on its belt (or into its pipe) a minute.
---@param request bpgen.ItemFluidPlantsRequest
---@return number
local function lone_item_fluid_output(request)
  return plants_carried(1, item_fluid_belt(request)) * item_fluid_output_each(request)
end

-- How many plants of `request` there can be at most: as many as stand in the length a run of pipes may have and, when they make an item,
-- as the belt it leaves on takes from (see `throughput.belt_most_machines`). At least one.
---@param request bpgen.ItemFluidPlantsRequest
---@return integer
local function item_fluid_most_plants(request)
  local by_lane = throughput.belt_most_machines(item_fluid_belt(request))
  return math.max(1, math.floor(math.min(request.plants_that_fit, by_lane) + EPSILON))
end

-- What `plants` plants' worth of work takes a minute of what the recipe takes, as a list of the amounts, from the item that comes first.
---@param request bpgen.ItemFluidPlantsRequest
---@param plants number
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
function item_fluid_blocks.max_item_fluid_plants_rate(request)
  if not item_fluid_blocks.is_item_fluid_recipe(request.recipe, request.product) then
    return nil, "unsupported-recipe"
  end
  return plants_carried(item_fluid_most_plants(request), item_fluid_belt(request)) * item_fluid_output_each(request), nil
end

-- How many plants' worth of work `plants` plants do: what the belt carries of what they make, no more than one lane when the request says so, and with
-- beacons no more than the plants a beacon reaches do (the last of an odd number does `plain_share` of what the others do).
---@param request bpgen.ItemFluidPlantsRequest
---@param plants integer
---@param plain_share? number
---@return number
local function plants_working(request, plants, plain_share)
  local one_lane, winding = item_fluid_belt(request)
  local working = plants_carried(plants, one_lane, winding)
  if request.one_lane then
    working = math.min(working, one_lane)
  end
  return plain_share and math.min(working, plants_able(plants, plain_share)) or working
end

-- The plan of the plants of two items for `request.rate_per_minute`, without their speed modules.
---@param request bpgen.ItemFluidPlantsRequest  with the speed of the plants as they are built
---@param count? integer  how many plants, when the plan says (with beacons) and not the fewest that make the rate
---@param plain_share? number  with beacons: what the last plant of an odd number does, which has none, of what the others do
---@return bpgen.ItemFluidPlantsPlan
local function item_fluid_plan(request, count, plain_share)
  local each = item_fluid_output_each(request)
  local one_lane, winding = item_fluid_belt(request)
  local plants = count or plants_needed(request.rate_per_minute / each, one_lane, winding)
  local working = plants_working(request, plants, plain_share)
  local items, fluids = item_fluid_amounts(request, working)
  local output_tier = makes_item(request.recipe) and select(2, item_fluid_output(request)).tier or "plain"
  return {
    plants = plants, crafts_each = item_fluid_crafts_each(request), per_plant = each, output_per_minute = working * each, items = items, fluids = fluids,
    input_tier = item_fluid_input(request).tier, output_tier = output_tier,
    output_inserters = item_fluid_output_inserters(request),
    output_winds = not request.one_lane and makes_item(request.recipe)
      and output_winds(item_fluid_output_inserters(request), request.output_inserters_max, plants),
  }
end

-- How many machines make `request.rate_per_minute` of the fluid (a whole number makes a little more than asked), what each makes, and what
-- they take of the two items and the fluid. Nil, the reason and the most they can make when the rate is more than that.
---@param request bpgen.ItemFluidPlantsRequest
---@return bpgen.ItemFluidPlantsPlan|nil plan
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
function item_fluid_blocks.plan_item_fluid_plants(request)
  local max_rate, reason = item_fluid_blocks.max_item_fluid_plants_rate(request)
  if not max_rate then
    return nil, reason
  end
  if request.rate_per_minute > max_rate + EPSILON then
    return nil, "rate-too-high", max_rate
  end
  local speed_modules
  if request.lane_items_per_minute and makes_item(request.recipe) then
    request = throughput.for_rate(request, request.rate_per_minute)
  end
  request, speed_modules = slow_lone_machine(request, "machine_speed", request.slower_speeds, lone_item_fluid_output, request.rate_per_minute)
  local plan = item_fluid_plan(request)
  plan.speed_modules = speed_modules
  return item_fluid_blocks.beaconed_plan(request, plan) or plan
end

-- The plan of the plants of two items when a beacon stands between the two plants of each pair (scripts/planner/beacons.lua): the fewest plants,
-- below those of `plan`, that make the rate asked, the last of an odd number counted at its plain speed. Nil when the request has no
-- `boosted_speed`, the plants are three or fewer, or no fewer plants will do, or fit in the length of the pipes.
---@param request bpgen.ItemFluidPlantsRequest  as planned for the rate
---@param plan bpgen.ItemFluidPlantsPlan  the plan without beacons
---@return bpgen.ItemFluidPlantsPlan|nil
function item_fluid_blocks.beaconed_plan(request, plan)
  if not request.boosted_speed or plan.plants <= beacons.MOST_WITHOUT then
    return nil
  end
  local boosted = modules.at_speed(request, "machine_speed", request.boosted_speed)
  local each = item_fluid_output_each(boosted)
  local share = math.min(plan.per_plant, each) / each
  local load, one_lane, winding = request.rate_per_minute / each, item_fluid_belt(boosted)
  local count = plants_needed(load, one_lane, winding)
  while plants_able(count, share) < load - EPSILON do
    count = count + 1
  end
  local fit = assert(request.beaconed_that_fit, "planner: plants that may have beacons say no number that fit with them")
  if (count >= plan.plants and not request.energy_beacon) or count > fit then
    return nil
  end
  local beaconed = item_fluid_plan(boosted, count, share)
  beaconed.plants_beaconed = true
  return beaconed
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
function item_fluid_blocks.held_to(plan, most)
  ---@type table<string, any>
  local held = {}
  for key, value in pairs(plan) do
    held[key] = value
  end
  held.output_per_minute = math.min(plan.output_per_minute, most)
  local share = held.output_per_minute / plan.output_per_minute
  held.items, held.fluids = shares_of(plan.items, share), shares_of(plan.fluids, share)
  return held --[[@as bpgen.ItemFluidPlantsPlan]]
end

return item_fluid_blocks
