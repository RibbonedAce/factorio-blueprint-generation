-- scripts/planner/fluids/cracking.lua
-- The machines that make a fluid from the products of a source (a row of machines whose recipe makes several fluids) and from
-- cracking its other fluids into it, and the plants of a leftover that turn what is left into an item: the fluids of advanced oil
-- processing. The plants of an item consumer (solid fuel from light oil or from heavy oil) turn the fluid the layout makes into the item asked
-- for, with an output side like the leftover's but a belt that leaves the blueprint. For its petroleum gas the heavy oil is cracked into
-- light oil and all the light oil into petroleum gas; for its light
-- oil the heavy oil is cracked into it and the petroleum gas turned into solid fuel; for its heavy oil the light oil is cracked into
-- petroleum gas and all the gas turned into solid fuel. A last step may turn one of those fluids, which the blueprint would make,
-- into another that it makes instead (lubricant, of the heavy oil): it is counted like a cracking. Each column of machines is as many
-- whole machines as the rate asks of it; what the blueprint makes is what the tightest of them lets through.
--
-- The source may take an item and a fluid that boilers make (coal liquefaction: coal, steam, and the heavy oil it makes itself and takes
-- back). The heavy oil it takes back is not brought in, but taken from what it makes: a craft makes that much less of it for the
-- crackings. The boilers are as many whole machines as the steam of the crafts asks of them, burning the item that rides the belt of
-- the item the source takes, and the item comes in on one belt (`belt_items_per_minute`) by an inserter at each machine
-- (`crafts_fed`), which hold what the blueprint makes to what they carry. Part of the planner (scripts/planner.lua). Pure.

local constants = require("scripts.core.constants")
local fluid_blocks = require("scripts.planner.fluids.fluid_blocks")
local fluid_shared = require("scripts.planner.fluids.fluid_shared")
local modules = require("scripts.planner.modules")
local throughput = require("scripts.planner.throughput")

local cracking = {}

local EPSILON = constants.EPSILON

-- What the fluids do for each craft of the source: how many crafts the source and each cracking make, what is brought in, what of the
-- product comes out, and the items the plants of the leftover make.
---@class bpgen.CrackingFlows
---@field crafts number[]  of the source (1) and then of each cracking
---@field taken bpgen.RawAmount[]  what is brought in, in the order the recipes first take it: the items the source takes, then the fluids
---@field output number  of the product: the fluid the layout makes, or the items the plants of an item consumer make of it
---@field items? number  of the leftover's item; nil without a leftover
---@field steam number  that the source takes of the fluid that boilers make; 0 when it takes none
---@field belt number  of the items that ride the belt that brings the source's item in: what the source takes and what the boilers burn

-- Adds an amount of a fluid to a list of amounts, which keeps the fluids in the order they come.
---@param list bpgen.RawAmount[]
---@param name string
---@param amount number
local function add(list, name, amount)
  for _, entry in ipairs(list) do
    if entry.name == name then
      entry.amount = entry.amount + amount
      return
    end
  end
  list[#list + 1] = {name = name, amount = amount}
end

-- The one fluid a cracking takes of those in the pool, or nil when it takes none of them or more than one.
---@param recipe bpgen.Recipe
---@param pool table<string, number>
---@return bpgen.RecipeItem|nil
local function feed_of(recipe, pool)
  local found, several
  for _, fluid in ipairs(recipe.fluids) do
    if pool[fluid.name] then
      found, several = fluid, found ~= nil
    end
  end
  return not several and found or nil
end

-- One cracking: it takes all of its feed from the pool and puts what it makes there, and the other fluids it takes are brought in.
-- Gives its crafts for a craft of the source, or nil when it has not one feed in the pool or takes an item.
---@param recipe bpgen.Recipe
---@param pool table<string, number>  what there is of each fluid for a craft of the source
---@param taken bpgen.RawAmount[]
---@return number|nil
local function crack(recipe, pool, taken)
  local feed = #recipe.ingredients == 0 and feed_of(recipe, pool)
  if not feed then
    return nil
  end
  local crafts = pool[feed.name] / feed.amount
  pool[feed.name] = nil
  for _, fluid in ipairs(recipe.fluids) do
    if fluid.name ~= feed.name then
      add(taken, fluid.name, crafts * fluid.amount)
    end
  end
  for _, product in ipairs(recipe.products) do
    pool[product.name] = (pool[product.name] or 0) + crafts * product.amount
  end
  return crafts
end

-- The plants of the leftover turn all of one fluid of the pool into their item, and take nothing else. Gives the items for a craft of
-- the source, or nil when their recipe takes something else, none of the pool's fluids, or makes something besides their item.
---@param leftover bpgen.LeftoverRequest
---@param pool table<string, number>
---@return number|nil
local function use_up(leftover, pool)
  local recipe = leftover.recipe
  if #recipe.ingredients > 0 or #recipe.fluids ~= 1 or not throughput.is_supported(recipe, leftover.product) then
    return nil
  end
  local feed = recipe.fluids[1]
  if not pool[feed.name] then
    return nil
  end
  local items = pool[feed.name] / feed.amount * throughput.amount_made(recipe, leftover.product)
  pool[feed.name] = nil
  return items
end

-- The crackings in turn, each taking from the pool the source filled for one of its crafts. Gives the crafts of the source (1) and of
-- each cracking, or nil when one of them cannot take its feed.
---@param steps bpgen.CrackingStep[]
---@param pool table<string, number>
---@param taken bpgen.RawAmount[]
---@return number[]|nil
local function crack_all(steps, pool, taken)
  ---@type number[]
  local crafts = {1}
  for _, step in ipairs(steps) do
    local made = crack(step.recipe, pool, taken)
    if not made then
      return nil
    end
    crafts[#crafts + 1] = made
  end
  return crafts
end

-- What one craft of the source makes of each fluid, and what it takes. A fluid it takes back of what it makes (the heavy oil of coal
-- liquefaction) is not brought in: it leaves that much less of it for the crackings. The fluid that boilers make is brought in as
-- the water they take and the fuel they burn.
---@param request bpgen.CrackingRequest
---@return table<string, number> pool
---@return bpgen.RawAmount[] taken
local function source_pool(request)
  local recipe, steam = request.source.recipe, request.steam
  local pool, taken = {}, {}
  for _, product in ipairs(recipe.products) do
    pool[product.name] = product.amount
  end
  for _, ingredient in ipairs(recipe.ingredients) do
    add(taken, ingredient.name, ingredient.amount)
  end
  for _, fluid in ipairs(recipe.fluids) do
    if pool[fluid.name] then
      pool[fluid.name] = pool[fluid.name] - fluid.amount
      assert(pool[fluid.name] > 0, "cracking: a recipe that takes back a fluid it makes does not make more of it than it takes")
    elseif steam and fluid.name == steam.fluid then
      add(taken, steam.water, fluid.amount)
      add(taken, steam.fuel, fluid.amount * steam.fuel_per_unit)
    else
      add(taken, fluid.name, fluid.amount)
    end
  end
  return pool, taken
end

-- How much of the fluid that boilers make one craft of the source takes, and how many items ride the belt for it: what the source takes
-- of items and what the boilers burn to make that fluid. Both are 0 for a source that takes no such fluid and no item.
---@param request bpgen.CrackingRequest
---@return number steam
---@return number belt
local function steam_and_belt(request)
  local recipe, steam = request.source.recipe, request.steam
  ---@type number, number
  local units, belt = 0, 0
  for _, fluid in ipairs(recipe.fluids) do
    if steam and fluid.name == steam.fluid then
      units = units + fluid.amount
      belt = belt + fluid.amount * steam.fuel_per_unit
    end
  end
  for _, ingredient in ipairs(recipe.ingredients) do
    belt = belt + ingredient.amount
  end
  return units, belt
end

-- What the consumer does with the pool, after the leftover has taken the fluid left of the source's (a cracking consumer makes the same fluid of
-- the leftover's, the petroleum gas, of the light oil): a fluid consumer is one more cracking, whose crafts are added to `crafts`; the plants
-- of an item consumer turn the fluid the layout makes into the product, and with no consumer the product is the fluid in the pool. Gives the
-- product made, or nil when the consumer cannot take its feed or there is none of the product.
---@param request bpgen.CrackingRequest
---@param pool table<string, number>
---@param taken bpgen.RawAmount[]
---@param crafts number[]
---@return number|nil
local function consume(request, pool, taken, crafts)
  if request.fluid_consumer then
    local made = crack(request.fluid_consumer.recipe, pool, taken)
    if not made then
      return nil
    end
    crafts[#crafts + 1] = made
  end
  if request.item_consumer then
    return use_up(request.item_consumer, pool)
  end
  local output = pool[request.product]
  pool[request.product] = nil
  return output
end

-- The flows of the request, or nil when the crackings and the leftover do not turn every other fluid of the source into the product
-- or an item.
---@param request bpgen.CrackingRequest
---@return bpgen.CrackingFlows|nil
local function flows_of(request)
  local pool, taken = source_pool(request)
  local crafts = crack_all(request.steps, pool, taken)
  local items = request.leftover and use_up(request.leftover, pool)
  local output = crafts and consume(request, pool, taken, crafts)
  if not (crafts and output) or (request.leftover and not items) or next(pool) then
    return nil
  end
  local steam, belt = steam_and_belt(request)
  return {crafts = crafts, taken = taken, output = output, items = items, steam = steam, belt = belt}
end

-- The columns of machines of a request that take fluids and give fluids: the source, then the crackings.
---@param request bpgen.CrackingRequest
---@return bpgen.CrackingStep[]
local function columns_of(request)
  local columns = {request.source}
  for _, step in ipairs(request.steps) do
    columns[#columns + 1] = step
  end
  columns[#columns + 1] = request.fluid_consumer
  return columns
end

-- How many crafts a minute a machine of a column makes at a speed: the speed lets it make that many, and the inserter that brings its
-- item in (of the source that takes one) lets it make `crafts_fed` of them at the most.
---@param step bpgen.CrackingStep
---@param speed number
---@return number
local function crafts_a_minute(step, speed)
  return math.min(throughput.SECONDS_PER_MINUTE * speed / step.recipe.energy, step.crafts_fed or math.huge)
end

-- The most crafts of the source a minute that the belt that brings its item in carries, with the boilers' fuel: all of them when the
-- source takes no item.
---@param request bpgen.CrackingRequest
---@param flows bpgen.CrackingFlows
---@return number
local function belt_crafts(request, flows)
  if request.belt_items_per_minute and flows.belt > 0 then
    return request.belt_items_per_minute / flows.belt
  end
  return math.huge
end

-- The fewest machines of a column that needs `machines` of them for `wanted` crafts a minute, when a beacon stands between the two machines of each
-- pair, and the crafts a minute they make at the most; nil for both when the column has no beacons or they take no fewer.
---@class bpgen.CrackingColumnRequest : bpgen.CrackingStep  a step asked for a number of crafts a minute
---@field rate_per_minute number

---@param step bpgen.CrackingStep
---@param wanted number
---@param machines integer
---@return integer|nil
---@return number|nil
local function beaconed_column(step, wanted, machines)
  local asked = modules.at_speed(step, "machine_speed", step.machine_speed) --[[@as bpgen.CrackingColumnRequest]]
  asked.rate_per_minute = wanted
  return fluid_blocks.with_beacons(asked, "machine_speed", function(request) return crafts_a_minute(request, request.machine_speed) end, machines)
end

-- The machines of one column for `wanted` crafts a minute: one with fewer speed modules than it has slots when that is enough, else
-- as many at its full speed as the work takes, with fewer where a beacon between the two machines of each pair takes fewer.
---@param step bpgen.CrackingStep
---@param wanted number
---@return bpgen.CrackingColumn column
---@return number made  what they make at the most, in crafts a minute
local function column_for(step, wanted)
  local count, speed = modules.fewest_for_one(step.slower_speeds, function(at) return crafts_a_minute(step, at) end, wanted)
  if count then
    return {machines = 1, speed_modules = count}, crafts_a_minute(step, speed --[[@as number]])
  end
  local machines = throughput.whole_machines(wanted / crafts_a_minute(step, step.machine_speed))
  local fewer, made = beaconed_column(step, wanted, machines)
  if fewer then
    return {machines = fewer, beaconed = true}, made --[[@as number]]
  end
  return {machines = machines}, machines * crafts_a_minute(step, step.machine_speed)
end

-- The items a minute that so many plants of the leftover put on their belt at the most.
---@param leftover bpgen.LeftoverRequest
---@param plants integer
---@return number
local function items_a_minute(leftover, plants)
  local request = leftover --[[@as bpgen.FluidPlantRequest]]
  return fluid_blocks.plants_on_belt(request, plants) * fluid_blocks.plant_output_each(request)
end

-- The most plants of the leftover: as many as the output belt takes from and as fit in the length of the pipes. At least one.
---@param leftover bpgen.LeftoverRequest
---@return integer
local function most_leftover_plants(leftover)
  local by_belt = throughput.belt_most_machines(fluid_blocks.plant_belt(leftover --[[@as bpgen.FluidPlantRequest]]))
  return math.max(1, math.floor(math.min(by_belt, leftover.machines_that_fit) + EPSILON))
end

-- The most crafts of the source a minute that every column, the belt of its item and the leftover's belt let through.
---@param request bpgen.CrackingRequest
---@param flows bpgen.CrackingFlows
---@return number
local function most_source_crafts(request, flows)
  local most = belt_crafts(request, flows)
  for index, step in ipairs(columns_of(request)) do
    local crafts = assert(flows.crafts[index], "cracking: a column of the request has no crafts in its flows")
    most = math.min(most, step.machines_that_fit * crafts_a_minute(step, step.machine_speed) / crafts)
  end
  local leftover = request.leftover
  if leftover then
    local items = assert(flows.items, "cracking: a request with a leftover has no items in its flows")
    most = math.min(most, items_a_minute(leftover, most_leftover_plants(leftover)) / items)
  end
  local consumer = request.item_consumer
  if consumer then
    most = math.min(most, items_a_minute(consumer, most_leftover_plants(consumer)) / flows.output)
  end
  return most
end

-- The most of the product a minute: what the tightest column makes with as many machines as fit in the length of its pipes (and the
-- leftover's belt takes from). Nil and the reason when the recipes do not turn every other fluid of the source into the product or an item.
---@param request bpgen.CrackingRequest
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function cracking.max_cracking_rate(request)
  local flows = flows_of(request)
  if not flows then
    return nil, "unsupported-recipe"
  end
  return most_source_crafts(request, flows) * flows.output, nil
end

-- The plants of the leftover for `wanted` items a minute, a lone one with fewer speed modules when that is enough, with their output
-- side; and the items a minute they put on their belt at the most.
---@param leftover bpgen.LeftoverRequest
---@param wanted number
---@return bpgen.LeftoverPlan plan  without what it makes at the blueprint's output and the unloaders
---@return number most
local function leftover_for(leftover, wanted)
  local request = throughput.for_rate(leftover --[[@as bpgen.FluidPlantRequest]], wanted)
  local fitted, speed_modules = fluid_shared.slow_lone_machine(request, "machine_speed", leftover.slower_speeds, fluid_blocks.lone_plant_output, wanted)
  local plants = fluid_shared.plants_needed(wanted / fluid_blocks.plant_output_each(fitted), fluid_blocks.plant_belt(fitted))
  local fewer, made, boosted = fluid_blocks.beaconed_plants(fitted, wanted, plants)
  if fewer then
    fitted, plants = assert(boosted, "cracking: fewer beaconed plants come with no request for them"), fewer
  end
  local count, inserter = fluid_blocks.plant_output(fitted)
  local plan = {
    machines = plants, speed_modules = speed_modules, output_inserters = count, output_tier = inserter.tier, beaconed = fewer and true or nil,
    output_winds = not fitted.one_lane and fluid_shared.output_winds(count, fitted.output_inserters_max, plants),
  }
  return plan --[[@as bpgen.LeftoverPlan]], made or items_a_minute(fitted --[[@as bpgen.LeftoverRequest]], plants) -- the unloaders and the output are added by the caller
end

-- The machines of each column for `wanted` crafts of the source a minute, and the crafts of the source a minute that they let through.
---@param request bpgen.CrackingRequest
---@param flows bpgen.CrackingFlows
---@param wanted number
---@return {source: bpgen.CrackingColumn, steps: bpgen.CrackingColumn[], leftover?: bpgen.LeftoverPlan, consumer?: bpgen.LeftoverPlan} columns
---@return number through
local function columns_for(request, flows, wanted)
  local made, through = {}, belt_crafts(request, flows)
  for index, step in ipairs(columns_of(request)) do
    local crafts = assert(flows.crafts[index], "cracking: a column of the request has no crafts in its flows")
    local column, most = column_for(step, wanted * crafts)
    made[index], through = column, math.min(through, most / crafts)
  end
  local columns = {source = table.remove(made, 1), steps = made}
  if request.leftover then
    local per_craft = assert(flows.items, "cracking: a request with a leftover has no items in its flows")
    local column, items = leftover_for(request.leftover, wanted * per_craft)
    columns.leftover, through = column, math.min(through, items / per_craft)
  end
  if request.item_consumer then
    local column, items = leftover_for(request.item_consumer, wanted * flows.output)
    columns.consumer, through = column, math.min(through, items / flows.output)
  end
  return columns, through
end

-- What the blueprint brings in a minute when the source makes `through` crafts a minute.
---@param flows bpgen.CrackingFlows
---@param through number
---@return bpgen.RawAmount[]
local function taken_at(flows, through)
  local taken = {}
  for index, entry in ipairs(flows.taken) do
    taken[index] = {name = entry.name, amount = entry.amount * through}
  end
  return taken
end

-- The boilers for `through` crafts of the source a minute: as many whole ones as the steam of those crafts asks of them. Nil for a
-- source that takes no such fluid.
---@param request bpgen.CrackingRequest
---@param flows bpgen.CrackingFlows
---@param through number
---@return bpgen.BoilersPlan|nil
local function boilers_for(request, flows, through)
  local steam = request.steam
  if not steam then
    return nil
  end
  local units = flows.steam * through
  return {machines = throughput.whole_machines(units / steam.per_minute), steam_per_minute = units}
end

-- The machines of each column for the rate asked, what the blueprint makes of the product (at least the rate: what the tightest column
-- lets through), what it brings in at that, the boilers that make its steam and the inserters that take the leftover's item into chests.
-- Nil, the reason and the most when the rate is more than the machines that fit make.
---@param request bpgen.CrackingRequest
---@return bpgen.CrackingPlan|nil plan
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
function cracking.plan_cracking(request)
  local max_rate, reason = cracking.max_cracking_rate(request)
  if not max_rate then
    return nil, reason
  end
  if request.rate_per_minute > max_rate + EPSILON then
    return nil, "rate-too-high", max_rate
  end
  local flows = flows_of(request) --[[@as bpgen.CrackingFlows]]
  local columns, through = columns_for(request, flows, request.rate_per_minute / flows.output)
  local leftover, consumer = columns.leftover, columns.consumer
  if leftover then
    local unload = assert(request.leftover, "cracking: a plan with a leftover has none in its request").unload_items_per_minute
    leftover.per_minute = through * assert(flows.items, "cracking: a request with a leftover has no items in its flows")
    leftover.unloaders = unload and throughput.inserters_needed(leftover.per_minute, unload) or 0
  end
  if consumer then
    consumer.per_minute, consumer.unloaders = through * flows.output, 0 -- its belt leaves the blueprint, with nothing to take the item off
  end
  return {
    output_per_minute = through * flows.output, source = columns.source, steps = columns.steps, leftover = leftover, consumer = consumer,
    taken = taken_at(flows, through), boilers = boilers_for(request, flows, through),
  }
end

return cracking
