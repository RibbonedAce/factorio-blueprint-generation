-- scripts/planner/fluid_blocks.lua
-- The plans of the recipes that take or make a fluid: a row of machines that makes a fluid, plants that make an item from a fluid, with the machines
-- that make the fluid, and plants that make a fluid or an item from items and a fluid. Part of the planner (scripts/planner.lua).

local constants = require("scripts.constants")
local throughput = require("scripts.planner.throughput")

local fluid_blocks = {}

local EPSILON = constants.EPSILON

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
  local per_machine = fluid_output_per_machine(request)
  local machines = throughput.whole_machines(request.rate_per_minute / per_machine)
  if machines > most_fluid_machines(request) then
    return nil, "rate-too-high", max_rate
  end
  return {machines = machines, output_per_minute = machines * per_machine, per_machine = per_machine}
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

---@param request bpgen.FluidPlantRequest
---@return integer
local function plant_output_inserters(request)
  local made = throughput.amount_made(request.recipe, request.product)
  return output_inserter_count(60 * request.machine_speed / request.recipe.energy * made, request.inserter_items_per_minute, request.output_inserters_max)
end

-- What one machine of a plant makes a minute: what it makes at full speed, held down to what its output inserter moves and, when it
-- takes an item, to what its input inserter brings (`request.input_inserter_items_per_minute`, of that item).
---@param request bpgen.FluidPlantRequest
---@return number
local function plant_output_each(request)
  local made = throughput.amount_made(request.recipe, request.product)
  local output = math.min(60 * request.machine_speed / request.recipe.energy * made, plant_output_inserters(request) * request.inserter_items_per_minute)
  local item = request.recipe.ingredients[1]
  if not item then
    return output
  end
  return math.min(output, assert(request.input_inserter_items_per_minute, "planner: no input inserter for the item of the plant") / item.amount * made)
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

-- How many machines of the row make the fluid the rate asks for (not what the whole machines of the plant could take), and what the
-- blueprint then makes of the item a minute: what its `plants` machines make, or what the fluid of those machines allows, if less.
---@param request bpgen.FluidPlantRequest
---@param plants integer
---@return integer makers
---@return number output_per_minute
local function fed_by_makers(request, plants)
  local source = fluid_source_request(request)
  local fluid_per_item = assert(source_ingredient(request)).amount / throughput.amount_made(request.recipe, request.product)
  local items_per_maker = fluid_output_per_machine(source) / fluid_per_item
  local makers = throughput.whole_machines(request.rate_per_minute / items_per_maker)
  return makers, math.min(plants * plant_output_each(request), makers * items_per_maker)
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
  local each = plant_output_each(request)
  local plants = throughput.whole_machines(request.rate_per_minute / each)
  if plants > most_plants(request) then
    return nil, "rate-too-high", max_rate
  end
  local makers, output = fed_by_makers(request, plants)
  local crafts = output / throughput.amount_made(request.recipe, request.product)
  local fluid = crafts * assert(source_ingredient(request)).amount
  local maker = request.maker_recipe
  return {
    plants = plants, makers = makers, output_per_minute = output,
    per_plant = each, fluid_per_minute = fluid, output_inserters = plant_output_inserters(request),
    output_winds = output_winds(plant_output_inserters(request), request.output_inserters_max, plants),
    source_per_minute = fluid / throughput.amount_made(maker, maker.products[1].name) * maker.fluids[1].amount,
    supplied = supplied_amounts(request, crafts), items = item_amounts(request, crafts),
  }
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

-- How many output inserters a plant of `request` gets: one for a fluid, which leaves by a pipe (and the field says it takes none), else as
-- many as it takes to move what the machine makes, up to what the request allows (see `output_inserter_count`).
---@param request bpgen.ItemFluidPlantsRequest
---@return integer
local function item_fluid_output_inserters(request)
  if not makes_item(request.recipe) then
    return 1
  end
  local made = 60 * request.machine_speed / request.recipe.energy * throughput.amount_made(request.recipe, request.product)
  local one = throughput.inserter_items_per_minute(request.inserter_rotation_speed, request.inserter_stack_size, request.belt_speed)
  return output_inserter_count(made, one, request.output_inserters_max)
end

-- How many crafts one plant of `request` makes a minute: what its machine does at full speed, held down to what its one inserter brings
-- of the two items of a craft and, when it makes an item, to what its output inserters take away.
---@param request bpgen.ItemFluidPlantsRequest
---@return number
local function item_fluid_crafts_each(request)
  local machine = 60 * request.machine_speed / request.recipe.energy
  local amounts = {}
  for _, item in ipairs(request.recipe.ingredients) do
    amounts[#amounts + 1] = item.amount
  end
  local rotation, stack, belt = request.inserter_rotation_speed, request.inserter_stack_size, request.belt_speed
  local crafts = math.min(machine, throughput.TICKS_PER_SECOND * throughput.SECONDS_PER_MINUTE / throughput.inserter_ticks_for(rotation, stack, belt, amounts))
  if makes_item(request.recipe) then
    local out_ticks = throughput.inserter_ticks_for(rotation, stack, belt, {throughput.amount_made(request.recipe, request.product)})
    crafts = math.min(crafts, item_fluid_output_inserters(request) * throughput.TICKS_PER_SECOND * throughput.SECONDS_PER_MINUTE / out_ticks)
  end
  return crafts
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
  local crafts = item_fluid_crafts_each(request)
  local each = crafts * throughput.amount_made(request.recipe, request.product)
  local plants = throughput.whole_machines(request.rate_per_minute / each)
  if plants > item_fluid_most_plants(request) then
    return nil, "rate-too-high", max_rate
  end
  local items, fluids = item_fluid_amounts(request, plants)
  return {
    plants = plants, crafts_each = crafts, per_plant = each, output_per_minute = plants * each, items = items, fluids = fluids,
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
