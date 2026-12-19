-- scripts/planner/kovarex.lua
-- The pairs of machines that make more of the item a column of centrifuges makes too little of (the uranium-235 of uranium processing) from the
-- excess it makes too much of (the uranium-238), by the recipe that takes both and gives both back with one more of the first: the Kovarex
-- enrichment process takes 40 uranium-235 and 5 uranium-238 and gives 41 and 2. Each craft gains one (and a productivity module only adds to
-- that one) and eats three of the excess. The two machines of a pair hand each other what they make, so that the 40 are never lost; only what
-- they gain leaves (see .agents/kovarex-pair.md). Here: what one machine does a minute, how many ore machines and pairs make a rate with the
-- fewest machines, and the most. Pure arithmetic: the tier of inserter of the pairs is chosen by scripts/planner/centrifuges.lua, which calls
-- this. Part of the planner (scripts/planner.lua).

local constants = require("scripts.constants")

local kovarex = {}

local EPSILON = constants.EPSILON

-- How many batches of the item that goes round a pair keeps in its machines: two crafts running, and two waiting in the inputs of the machines
-- or on their way between them. Three leave a pair out of step and slower, even with the fastest inserters; four keep the weakest at full speed.
local STOCK_BATCHES = 4

-- What the recipe takes and gives of an item. The recipe has to do both.
---@param recipe bpgen.Recipe
---@param name string
---@return number taken
---@return number given
local function amounts_of(recipe, name)
  local taken, given
  for _, ingredient in ipairs(recipe.ingredients) do
    if ingredient.name == name then
      taken = ingredient.amount
    end
  end
  for _, product in ipairs(recipe.products) do
    if product.name == name then
      given = product.amount
    end
  end
  assert(taken and given, "planner: the enrichment recipe " .. recipe.name .. " does not take and give " .. name)
  return taken, given
end

-- The name of the other of the two items a recipe makes, which is not `name`.
---@param recipe bpgen.Recipe
---@param name string
---@return string
local function other_of(recipe, name)
  return recipe.products[1].name == name and recipe.products[2].name or recipe.products[1].name
end

-- What ONE machine of a pair does a minute. The recipe has to take the two items of the column and give them back, with more of the product and
-- less of the other (the plan is then of whole machines, for rates the recipe makes sense of).
---@param request bpgen.CentrifugeRequest  with an `enrichment`
---@return bpgen.PairRates
function kovarex.rates_of(request)
  local recipe = request.enrichment.recipe
  local other = other_of(request.recipe, request.product)
  assert(#recipe.ingredients == 2 and #recipe.products == 2 and #recipe.fluids == 0 and recipe.energy > 0,
    "planner: the enrichment recipe " .. recipe.name .. " takes two items and gives two back")
  local taken, given = amounts_of(recipe, request.product)
  local other_taken, other_given = amounts_of(recipe, other)
  assert(given > taken and other_taken > other_given,
    "planner: the enrichment recipe " .. recipe.name .. " does not make more of " .. request.product .. " from " .. other)
  local crafts = 60 * request.enrichment.machine_speed / recipe.energy
  return {gain = crafts * (given - taken), eaten = crafts * (other_taken - other_given), batch = crafts * given, stock = STOCK_BATCHES * taken, seed = taken}
end

-- How many pairs the excess of `machines` ore machines feeds: whole pairs.
---@param machines integer
---@param ore bpgen.CentrifugeRates
---@param pair bpgen.PairRates
---@return integer
local function pairs_fed(machines, ore, pair)
  return math.floor(machines * ore.other / (2 * pair.eaten) + EPSILON)
end

-- What `machines` ore machines and `count` pairs make a minute of the product.
---@param machines integer
---@param count integer
---@param ore bpgen.CentrifugeRates
---@param pair bpgen.PairRates
---@return number
local function made(machines, count, ore, pair)
  return machines * ore.product + 2 * count * pair.gain
end

-- The most a blueprint makes a minute of the product: as many ore machines as one belt feeds (`most`), with the pairs their excess feeds. Nothing
-- when that excess does not feed a pair, which a blueprint of pairs needs.
---@param ore bpgen.CentrifugeRates  what one ore machine does a minute
---@param pair bpgen.PairRates
---@param most integer  ore machines one belt of ore feeds
---@return number
function kovarex.most_made(ore, pair, most)
  local count = pairs_fed(most, ore, pair)
  return count >= 1 and made(most, count, ore, pair) or 0
end

-- The ore machines and the pairs that make `rate` a minute of the product with the fewest machines altogether: for each number of ore machines,
-- up to what one belt feeds, the pairs the rate needs beyond what they make (at least one) when their excess feeds that many; the first number
-- with the fewest wins. Nil when no number does.
---@param rate number
---@param ore bpgen.CentrifugeRates
---@param pair bpgen.PairRates
---@param most integer  ore machines one belt of ore feeds
---@return {machines: integer, pairs: integer}|nil
function kovarex.fewest(rate, ore, pair, most)
  local best
  for machines = 1, most do
    local needed = math.max(1, math.ceil((rate - machines * ore.product) / (2 * pair.gain) - EPSILON))
    if needed <= pairs_fed(machines, ore, pair) and (not best or machines + 2 * needed < best.machines + 2 * best.pairs) then
      best = {machines = machines, pairs = needed}
    end
  end
  return best
end

-- What a blueprint of `machines` ore machines and `count` pairs makes a minute: of the product, and of the excess that the pairs do not take.
---@param machines integer
---@param count integer
---@param ore bpgen.CentrifugeRates
---@param pair bpgen.PairRates
---@return number product
---@return number leftover
function kovarex.made_by(machines, count, ore, pair)
  return made(machines, count, ore, pair), math.max(0, machines * ore.other - 2 * count * pair.eaten)
end

return kovarex
