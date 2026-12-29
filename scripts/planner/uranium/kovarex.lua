-- scripts/planner/uranium/kovarex.lua
-- The pairs of machines that make more of the item a column of centrifuges makes too little of (the uranium-235 of uranium processing) from the
-- excess it makes too much of (the uranium-238), by the recipe that takes both and gives both back with one more of the first: the Kovarex
-- enrichment process takes 40 uranium-235 and 5 uranium-238 and gives 41 and 2. Each craft gains one (and a productivity module only adds to
-- that one) and eats three of the excess. The two machines of a pair hand each other what they make, both items, so that the 40 are never lost;
-- only what they gain leaves (see .agents/kovarex-pair.md). Here: what one machine does a minute, how many ore machines and pairs make a rate
-- with the fewest machines, and the most. A consumer of the excess (the fuel cell takes 19 uranium-238 for each uranium-235) is a number of the
-- excess for each of the product, which it takes before the pairs do: the pairs get what it leaves, 0 for a blueprint that has no consumer. A
-- pair may get less of the excess than it could eat, and then runs slower: whole pairs do not have to be fed. With beacons (`bpgen.BoostedRates`)
-- the ore machines are counted as the other columns are (a beacon between the two machines of each pair of them), and the pairs have a beacon
-- between one pair and the next only: the two machines of a pair hand each other everything, so a pair runs at its slower machine's speed, and
-- the first and the last pair, each with a machine that no beacon reaches, run at the plain speed. Pure arithmetic: the tiers of inserter of
-- the pairs are chosen by scripts/planner/uranium/centrifuges.lua, which calls this. Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local beacons = require("scripts.planner.beacons")

local kovarex = {}

local EPSILON = constants.EPSILON

-- How many batches of the item that goes round a pair keeps in its machines: two crafts running, and two waiting in the inputs of the machines
-- or on their way between them. Three leave a pair out of step and slower, even with the fastest inserters; four keep the weakest at full speed.
local STOCK_BATCHES = 4

-- How many crafts' worth of the other item the feed of a machine lets it hold (counting the craft that is running): the one it is making and the
-- one it makes next, so that the next craft finds what it eats in the input the moment it can begin.
local LIMIT_CRAFTS = 2

-- What the recipe takes and gives of an item. The recipe has to do both.
---@param recipe bpgen.Recipe
---@param name string
---@return number taken
---@return number given
local function amounts_of(recipe, name)
  ---@type number|nil, number|nil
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
  local first, second = recipe.products[1], recipe.products[2]
  assert(first and second, "planner: a recipe of the Kovarex process makes two items")
  return first.name == name and second.name or first.name
end

-- What ONE machine of a pair does a minute. The recipe has to take the two items of the column and give them back, with more of the product and
-- less of the other (the plan is then of whole machines, for rates the recipe makes sense of). The links carry both items a craft makes to the
-- other machine, so the batch is the two of them. At the speed of the request's machines, or at `speed` (what a beacon gives them).
---@param request bpgen.CentrifugeRequest  with an `enrichment`
---@param speed? number
---@return bpgen.PairRates
function kovarex.rates_of(request, speed)
  local enrichment = assert(request.enrichment, "planner: a request for the Kovarex process has its enrichment")
  local recipe = enrichment.recipe
  local other = other_of(request.recipe, request.product)
  assert(#recipe.ingredients == 2 and #recipe.products == 2 and #recipe.fluids == 0 and recipe.energy > 0,
    "planner: the enrichment recipe " .. recipe.name .. " takes two items and gives two back")
  local taken, given = amounts_of(recipe, request.product)
  local other_taken, other_given = amounts_of(recipe, other)
  assert(given > taken and other_taken > other_given,
    "planner: the enrichment recipe " .. recipe.name .. " does not make more of " .. request.product .. " from " .. other)
  local crafts = 60 * (speed or enrichment.machine_speed) / recipe.energy
  return {
    gain = crafts * (given - taken), eaten = crafts * (other_taken - other_given), batch = crafts * (given + other_given),
    stock = STOCK_BATCHES * taken, seed = taken, limit = LIMIT_CRAFTS * other_taken,
  }
end

-- What one ore machine gives of the product a minute, and what one pair gives. The other item the ore machines make has nowhere to go but the pairs
-- and a consumer that takes `taken` of it for each one of the product, before the pairs do (0 without one), so whichever of the two kinds of machine
-- there are fewer of slows the other down until all the other item that is made is eaten (the belt of the excess is full, or the pairs wait for it).
-- With `worth` the other item an ore machine makes times what a machine of a pair gains, plus the product it makes times what a machine of a pair
-- eats:
--   * for each ore machine, when the pairs are slowed: the ore machines run at full speed and the pairs eat what the consumer leaves, so the
--     product is `worth / (eaten + taken x gain)` for each ore machine, however many pairs there are;
--   * for each pair, when the ore machines are slowed: the pairs run at full speed, and the product is `2 x worth / spare` for each pair, however many
--     ore machines there are, where `spare` is the other item an ore machine makes less what the consumer takes for the product that machine makes.
-- The product of a blueprint is the less of the two sums, and the fewest machines for a rate are the least of each kind that gives it.
---@param ore bpgen.CentrifugeRates
---@param pair bpgen.PairRates
---@param taken number
---@return number per_ore_machine
---@return number per_pair
local function yields(ore, pair, taken)
  local worth = ore.other * pair.gain + ore.product * pair.eaten
  local spare = ore.other - taken * ore.product
  assert(spare > EPSILON, "planner: a consumer takes more of the other item than the ore machines make")
  return worth / (pair.eaten + taken * pair.gain), 2 * worth / spare
end

-- What `machines` ore machines give of the product by themselves (see `yields`): the pairs of them that a beacon reaches, with a beacon
-- between the two machines of each pair, at the rates it gives them (the plain ones without `boosted`).
---@param machines integer
---@param rates {ore: bpgen.CentrifugeRates, pair: bpgen.PairRates, taken: number}  of a plain machine of each kind
---@param boosted? bpgen.CentrifugeRates  of an ore machine a beacon reaches, when the column has beacons
---@return number
local function ore_made(machines, rates, boosted)
  local plain = yields(rates.ore, rates.pair, rates.taken)
  if not boosted then
    return machines * plain
  end
  return beacons.capacity(machines, beacons.in_pairs, plain, (yields(boosted, rates.pair, rates.taken)))
end

-- What `count` pairs give of the product by themselves (see `yields`): with a beacon between one pair and the next only, all but the first and
-- the last pair run at the rates it gives them (the plain ones without `boosted`).
---@param count integer
---@param rates {ore: bpgen.CentrifugeRates, pair: bpgen.PairRates, taken: number}  of a plain machine of each kind
---@param boosted? bpgen.PairRates  of a machine of a pair a beacon reaches, when the pairs have beacons
---@return number
local function pairs_made(count, rates, boosted)
  local _, plain = yields(rates.ore, rates.pair, rates.taken)
  if not boosted then
    return count * plain
  end
  local _, better = yields(rates.ore, boosted, rates.taken)
  return beacons.capacity(count, beacons.between_pairs, plain, better)
end

-- What a blueprint of `machines` ore machines and `count` pairs makes a minute of the product, which a consumer of the other item can have: the
-- less of what the ore machines give and what the pairs give (see `yields`). The ore machines' own product is counted at the speed they run. For
-- a kind that has beacons `boosted` gives the rates of its machines when one reaches them.
---@param machines integer
---@param count integer
---@param ore bpgen.CentrifugeRates
---@param pair bpgen.PairRates
---@param taken number  of the other item that a consumer takes for each one of the product (0 without a consumer)
---@param boosted? bpgen.BoostedRates
---@return number product
function kovarex.made_by(machines, count, ore, pair, taken, boosted)
  local rates, better = {ore = ore, pair = pair, taken = taken}, boosted or {}
  return math.min(ore_made(machines, rates, better.ore), pairs_made(count, rates, better.pair))
end

-- The most a blueprint makes a minute of the product: as many ore machines as one belt feeds (`most`), with pairs enough to eat all of their excess,
-- which they are then slowed by (or which a consumer, `taken` of the other item for each one of the product, takes first).
---@param ore bpgen.CentrifugeRates  what one ore machine does a minute
---@param pair bpgen.PairRates
---@param most integer  ore machines one belt of ore feeds
---@param taken number  of the other item that a consumer takes for each one of the product (0 without a consumer)
---@return number
function kovarex.most_made(ore, pair, most, taken)
  local per_ore_machine = yields(ore, pair, taken)
  return most * per_ore_machine
end

-- The ore machines that make `rate` with beacons between the two machines of each pair of them, when that takes fewer than the `without` they take
-- without, and the column has more than three of them without; nil when it does not.
---@param rate number
---@param without integer
---@param rates {ore: bpgen.CentrifugeRates, pair: bpgen.PairRates, taken: number}  of a plain machine of each kind
---@param boosted? bpgen.CentrifugeRates  of an ore machine a beacon reaches
---@param energy? boolean  whether the beacons are for the energy: the ore machines then keep their number
---@return integer|nil
local function beaconed_machines(rate, without, rates, boosted, energy)
  if not boosted or without <= beacons.MOST_WITHOUT then
    return nil
  end
  return beacons.fewest(without, function(count) return ore_made(count, rates, boosted) >= rate - EPSILON end, energy)
end

-- The pairs that make `rate` with a beacon between one pair and the next, when that takes fewer than the `without` they take without; nil when it
-- does not.
---@param rate number
---@param without integer
---@param rates {ore: bpgen.CentrifugeRates, pair: bpgen.PairRates, taken: number}  of a plain machine of each kind
---@param boosted? bpgen.PairRates  of a machine of a pair a beacon reaches
---@param energy? boolean  whether the beacons are for the energy: the pairs then keep their number, when a beacon stands between two of them
---@return integer|nil
local function beaconed_pairs(rate, without, rates, boosted, energy)
  if not boosted then
    return nil
  end
  local reached = beacons.between_pairs(without)
  return beacons.fewest(without, function(count) return pairs_made(count, rates, boosted) >= rate - EPSILON end, energy and reached > 0)
end

-- The counts `found` without beacons, with the fewer that beacons allow, and which kinds of machine have them.
---@param found {machines: integer, pairs: integer, boosted?: bpgen.BoostedRates}  gets its `boosted`
---@param rate number
---@param rates {ore: bpgen.CentrifugeRates, pair: bpgen.PairRates, taken: number}  of a plain machine of each kind
---@param offered bpgen.BoostedRates
---@return {machines: integer, pairs: integer, boosted: bpgen.BoostedRates}
local function with_beacons(found, rate, rates, offered)
  local machines = beaconed_machines(rate, found.machines, rates, offered.ore, offered.ore_energy)
  local pair_count = beaconed_pairs(rate, found.pairs, rates, offered.pair, offered.pair_energy)
  found.boosted = {ore = machines and offered.ore, pair = pair_count and offered.pair}
  found.machines, found.pairs = machines or found.machines, pair_count or found.pairs
  return found --[[@as {machines: integer, pairs: integer, boosted: bpgen.BoostedRates}]] -- `boosted` is given just above
end

-- The ore machines and the pairs that make `rate` a minute of the product with the fewest machines altogether: each kind of machine gives the
-- rate by itself or not (see `yields`), so the fewest are the least of each, and at least one of each, since the blueprint is of pairs. A pair that
-- gets less of the excess than it could eat is no harm, it runs slower. Nil when one belt of ore (`most` ore machines) feeds too few ore machines.
-- With `offered`, the rates of the machines a beacon reaches, each kind has beacons when that takes fewer of it, and `boosted` of the answer says
-- which kinds do.
---@param rate number
---@param ore bpgen.CentrifugeRates
---@param pair bpgen.PairRates
---@param most integer  ore machines one belt of ore feeds
---@param taken number  of the other item that a consumer takes for each one of the product (0 without a consumer)
---@param offered? bpgen.BoostedRates
---@return {machines: integer, pairs: integer, boosted: bpgen.BoostedRates?}|nil
function kovarex.fewest(rate, ore, pair, most, taken, offered)
  local per_ore_machine, per_pair = yields(ore, pair, taken)
  local machines = math.max(1, math.ceil(rate / per_ore_machine - EPSILON))
  if machines > most then
    return nil
  end
  local found = {machines = machines, pairs = math.max(1, math.ceil(rate / per_pair - EPSILON))}
  return offered and with_beacons(found, rate, {ore = ore, pair = pair, taken = taken}, offered) or found
end

return kovarex
