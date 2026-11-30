-- scripts/planner/cracking.lua
-- The machines that make a fluid from the products of a source (a row of machines whose recipe makes several fluids) and from
-- cracking its other fluids into it: the petroleum gas of advanced oil processing, whose heavy oil is cracked into light oil and all
-- the light oil into petroleum gas. Each column of machines is as many whole machines as the rate asks of it; what the blueprint makes
-- is what the tightest of them lets through. Part of the planner (scripts/planner.lua). Pure.

local constants = require("scripts.constants")
local modules = require("scripts.planner.modules")
local throughput = require("scripts.planner.throughput")

local cracking = {}

local EPSILON = constants.EPSILON

-- What the fluids do for each craft of the source: how many crafts the source and each cracking make, what is brought in, and what of the
-- product comes out.
---@class bpgen.CrackingFlows
---@field crafts number[]  of the source (1) and then of each cracking
---@field taken bpgen.RawAmount[]  the fluids brought in, in the order the recipes first take them
---@field output number  of the product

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

-- The flows of the request, or nil when the crackings do not turn every fluid of the source into the product.
---@param request bpgen.CrackingRequest
---@return bpgen.CrackingFlows|nil
local function flows_of(request)
  local pool, taken, crafts = {}, {}, {1}
  for _, product in ipairs(request.source.recipe.products) do
    pool[product.name] = product.amount
  end
  for _, fluid in ipairs(request.source.recipe.fluids) do
    add(taken, fluid.name, fluid.amount)
  end
  for _, step in ipairs(request.steps) do
    local made = crack(step.recipe, pool, taken)
    if not made then
      return nil
    end
    crafts[#crafts + 1] = made
  end
  local output = pool[request.product]
  pool[request.product] = nil
  if not output or next(pool) then
    return nil
  end
  return {crafts = crafts, taken = taken, output = output}
end

-- The columns of machines of a request: the source, then the crackings.
---@param request bpgen.CrackingRequest
---@return bpgen.CrackingStep[]
local function columns_of(request)
  local columns = {request.source}
  for _, step in ipairs(request.steps) do
    columns[#columns + 1] = step
  end
  return columns
end

-- How many crafts a minute a machine of a column makes at a speed.
---@param step bpgen.CrackingStep
---@param speed number
---@return number
local function crafts_a_minute(step, speed)
  return throughput.SECONDS_PER_MINUTE * speed / step.recipe.energy
end

-- The machines of one column for `wanted` crafts a minute: one with fewer speed modules than it has slots when that is enough, else
-- as many at its full speed as the work takes.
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
  return {machines = machines}, machines * crafts_a_minute(step, step.machine_speed)
end

-- The most of the product a minute: what the tightest column makes with as many machines as fit in the length of its pipes. Nil and the
-- reason when the crackings do not turn every fluid of the source into the product.
---@param request bpgen.CrackingRequest
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function cracking.max_cracking_rate(request)
  local flows = flows_of(request)
  if not flows then
    return nil, "unsupported-recipe"
  end
  local most = math.huge
  for index, step in ipairs(columns_of(request)) do
    most = math.min(most, step.machines_that_fit * crafts_a_minute(step, step.machine_speed) / flows.crafts[index])
  end
  return most * flows.output, nil
end

-- The machines of each column for the rate asked, what the blueprint makes of the product (at least the rate: what the tightest column
-- lets through) and what it brings in at that. Nil, the reason and the most when the rate is more than the machines that fit make.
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
  local columns, source_crafts = {}, math.huge
  for index, step in ipairs(columns_of(request)) do
    local column, made = column_for(step, request.rate_per_minute / flows.output * flows.crafts[index])
    columns[index], source_crafts = column, math.min(source_crafts, made / flows.crafts[index])
  end
  local taken = {}
  for index, entry in ipairs(flows.taken) do
    taken[index] = {name = entry.name, amount = entry.amount * source_crafts}
  end
  return {output_per_minute = source_crafts * flows.output, source = table.remove(columns, 1), steps = columns, taken = taken}
end

return cracking
