-- scripts/planner/uranium/centrifuges.lua
-- The machines that split one raw item into two items by chance (the centrifuges of uranium processing: ore in, uranium-235 and uranium-238
-- out), planned for a rate of the item the recipe makes less of. What a craft makes of each item is its expected value, as the game's average
-- amount gives it, so a long run of crafts makes the amounts the plan counts. The other item is what the machines have in excess: it leaves on
-- the other lane of the product belt and, when that lane is full, by the inserters that put it into chests. With an `enrichment` in the request
-- (the Kovarex process, for the uranium-235) the excess feeds pairs of machines that make more of the item (scripts/planner/uranium/kovarex.lua), and
-- the plan is of the ore machines and the pairs that make the rate with the fewest machines, with the tiers of inserter the pairs need and no
-- chests (the ore machines slow down when nothing takes the excess); a step that takes some of the excess before the pairs do (the fuel cell
-- takes uranium-238) says how much for each one of the item. With beacons (a `boosted_speed` in the request) the ore machines are as many as they
-- are with a beacon between the two machines of each pair, when that is fewer and they are more than three without, and the pairs have one between
-- one pair and the next when that takes fewer of them (see scripts/planner/beacons.lua). Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local throughput = require("scripts.planner.throughput")
local beacons = require("scripts.planner.beacons")
local kovarex = require("scripts.planner.uranium.kovarex")
local chance = require("scripts.planner.uranium.chance")

local centrifuges = {}

local EPSILON = constants.EPSILON

-- The tiers of inserter, slowest first.
local TIERS = {"plain", "fast", "bulk"}

-- Whether the recipe takes one item, and no fluid, and takes time.
---@param recipe bpgen.Recipe
---@return boolean
local function takes_one_item(recipe)
  return #recipe.ingredients == 1 and #recipe.fluids == 0 and recipe.energy > 0
end

-- Whether the recipe makes two different items, some of each in a craft.
---@param recipe bpgen.Recipe
---@return boolean
local function makes_two_items(recipe)
  if #recipe.products ~= 2 or recipe.products[1].name == recipe.products[2].name then
    return false
  end
  for _, item in ipairs(recipe.products) do
    if item.type == "fluid" or item.amount <= 0 then
      return false
    end
  end
  return true
end

-- Whether the recipe is one of these machines: it takes one item and makes two other items, each some of the time (and no fluid).
-- With a `product`, whether that is one of the two.
---@param recipe bpgen.Recipe
---@param product? string
---@return boolean
function centrifuges.is_centrifuge_recipe(recipe, product)
  if not (takes_one_item(recipe) and makes_two_items(recipe)) then
    return false
  end
  local first, second = recipe.products[1], recipe.products[2]
  return product == nil or (first and first.name == product) or (second and second.name == product) or false
end

-- The tier of inserter a side takes for `flow` items a minute among the tiers `rates` gives: the slowest of which one moves it, else the
-- best (see `inserter_flow.tier_for`, which does the same for the assembling machines; a tier that moves no more than the one before it
-- is left out).
---@param rates bpgen.InserterRates
---@param flow number
---@return bpgen.InserterTier tier
---@return number rate  what one inserter of it moves a minute
local function tier_of(rates, flow)
  ---@type bpgen.InserterTier|nil
  local chosen = nil
  ---@type number
  local chosen_rate = 0
  for _, tier in ipairs(TIERS) do
    local rate = rates[tier]
    if rate and rate > chosen_rate then
      chosen, chosen_rate = tier, rate
      if flow <= rate + EPSILON then
        break
      end
    end
  end
  return assert(chosen, "planner: there is no inserter to move the items of a side"), chosen_rate
end

-- The two items of the recipe: the one the rate is of, and the other.
---@param recipe bpgen.Recipe
---@param product string
---@return bpgen.RecipeItem product
---@return bpgen.RecipeItem other
local function items_of(recipe, product)
  local first = assert(recipe.products[1], "planner: a recipe of centrifuges makes two items")
  local second = assert(recipe.products[2], "planner: a recipe of centrifuges makes two items")
  if first.name == product then
    return first, second
  end
  return second, first
end

-- What ONE machine does each minute when it is held to what its input inserter moves (the ore is all it takes in by that one inserter).
---@class bpgen.CentrifugeRates
---@field ore number  what it takes
---@field product number  what it makes of the item the rate is of
---@field other number  what it makes of the other item
---@field input_tier bpgen.InserterTier  of the inserter that takes the ore in
---@field filter_tier bpgen.InserterTier  of the inserters that are set to an item: the two that take the items out and the one that takes the excess out

-- How many times fewer of the product the plan counts on than the machines make on average, when the step above needs a product that comes by chance
-- (`bpgen.RecipeItem.chance`): the product of one unit of what the blueprint makes is a few crafts' worth, and the crafts that make it come by chance, so
-- the machines are as many as make what is needed with a chance of 95 %, and not only on average (see scripts/planner/uranium/chance.lua). One for a
-- request with no step above (`product_per_final` is nil), and for a product that is made every craft.
---@param request bpgen.CentrifugeRequest
---@param product bpgen.RecipeItem
---@return number
local function derating(request, product)
  if not (request.product_per_final and product.chance) then
    return 1
  end
  return chance.derating(request.product_per_final, product.amount / product.chance, product.chance)
end

-- What one machine does a minute: at full speed the crafts of its speed, held down by the input inserter if that moves less of the ore than
-- the machine takes. The inserters that are set to an item are of the slowest tier that can be set to one and moves what one machine makes
-- of the item it makes the most of. The product is what the plan counts on (see `derating`), which is less than the machine makes on average
-- where the step above needs it by chance; the lanes and the inserters are of what it makes on average.
---@param request bpgen.CentrifugeRequest
---@return bpgen.CentrifugeRates
local function machine_rates(request)
  local recipe = request.recipe
  local product, other = items_of(recipe, request.product)
  local crafts = 60 * request.machine_speed / recipe.energy
  local full_ore = crafts * assert(recipe.ingredients[1], "planner: a recipe of centrifuges takes no ore").amount
  local input_tier, input_rate = tier_of(request.inserters, full_ore)
  local share = math.min(1, input_rate / full_ore)
  local filter_tier = tier_of(request.filtering, crafts * share * math.max(product.amount, other.amount))
  return {
    ore = full_ore * share, product = crafts * share * product.amount / derating(request, product), other = crafts * share * other.amount,
    input_tier = input_tier, filter_tier = filter_tier,
  }
end

-- What one machine that a beacon reaches does a minute, or nil for a request whose machines may have no beacon.
---@param request bpgen.CentrifugeRequest
---@return bpgen.CentrifugeRates|nil
local function boosted_rates(request)
  if not request.boosted_speed then
    return nil
  end
  ---@type table<string, any>
  local faster = {}
  for key, value in pairs(request) do
    faster[key] = value
  end
  faster.machine_speed = request.boosted_speed
  return machine_rates(faster --[[@as bpgen.CentrifugeRequest]])
end

-- How many machines one belt of ore feeds (both lanes carry the ore), one lane takes the excess of the other item from (the stubs of
-- the machines side-load the belt that takes it to the chests, which fills one lane), and one lane carries the product of.
---@param request bpgen.CentrifugeRequest
---@param rates bpgen.CentrifugeRates
---@return integer
local function most_machines(request, rates)
  local lane = request.lane_items_per_minute
  return math.min(
    math.floor(constants.LANES_PER_BELT * lane / rates.ore + EPSILON),
    math.floor(lane / rates.other + EPSILON),
    math.floor(lane / rates.product + EPSILON)
  )
end

-- Whether the request is for a recipe and a product these machines make.
---@param request bpgen.CentrifugeRequest
---@return boolean
local function is_supported(request)
  return centrifuges.is_centrifuge_recipe(request.recipe, request.product)
end

-- The best tier of inserter among the tiers `rates` gives, and what one of it moves a minute.
---@param rates bpgen.InserterRates
---@return bpgen.InserterTier tier
---@return number rate
local function best_tier(rates)
  ---@type bpgen.InserterTier|nil
  local chosen = nil
  ---@type number
  local chosen_rate = 0
  for _, tier in ipairs(TIERS) do
    if rates[tier] and rates[tier] > chosen_rate then
      chosen, chosen_rate = tier, rates[tier]
    end
  end
  return assert(chosen, "planner: there is no inserter to move the items of a side"), chosen_rate
end

-- What one machine of a pair that enriches the excess does a minute (see scripts/planner/uranium/kovarex.lua), with the tiers of inserter of the pairs. The
-- links between the two machines of a pair carry what a machine makes of both items in a minute (the most any inserter of a pair moves), so
-- they are the best tier the force has, any of them (they are set to no item): nil when even that does not move it. The feeds and the exports,
-- which move a few items a craft, are the slowest of those that can be set to an item (the exports are) that moves them. At the speed of the
-- machines of the pairs, or at `speed`, which a beacon gives them.
---@param request bpgen.CentrifugeRequest  with an `enrichment`
---@param speed? number
---@return bpgen.PairRates|nil
local function enriched_pair(request, speed)
  local pair = kovarex.rates_of(request, speed)
  local link_tier, moved = best_tier(request.inserters)
  if moved + EPSILON < pair.batch then
    return nil
  end
  pair.link_tier, pair.tier = link_tier, tier_of(request.filtering, math.max(pair.gain, pair.eaten))
  return pair
end

-- What one machine that a beacon reaches does, for each kind of machine of a column with pairs that may have beacons: the pairs only when the links
-- of a pair can move what the faster machines hand each other (a force whose best inserter cannot has pairs without beacons).
---@param request bpgen.CentrifugeRequest  with an `enrichment`
---@return bpgen.BoostedRates
local function offered_rates(request)
  local enrichment = assert(request.enrichment, "planner: a request with pairs has the step that enriches the excess")
  local speed = enrichment.boosted_speed
  return {
    ore = boosted_rates(request), pair = speed and enriched_pair(request, speed) or nil,
    ore_energy = request.energy_beacon, pair_energy = enrichment.energy_beacon,
  }
end

-- How much of the other item the step that takes the product takes for each one of it (the 19 uranium-238 of a fuel cell for its uranium-235),
-- which it takes before the pairs of machines do: none for a blueprint that has no such step.
---@param request bpgen.CentrifugeRequest
---@return number
local function taken_of(request)
  return request.other_taken_per_product or 0
end

-- The most of the item the rate is of that a blueprint of these machines makes a minute: as many machines as one belt of ore feeds, with, when
-- the request has an enrichment, pairs enough to eat all of their excess (what a step that takes the other item takes of it left out).
---@param request bpgen.CentrifugeRequest
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function centrifuges.max_centrifuge_rate(request)
  if not is_supported(request) then
    return nil, "unsupported-recipe"
  end
  local rates = machine_rates(request)
  if not request.enrichment then
    return most_machines(request, rates) * rates.product, nil
  end
  local pair = enriched_pair(request)
  if not pair then
    return nil, "pair-inserters"
  end
  return kovarex.most_made(rates, pair, most_machines(request, rates), taken_of(request)), nil
end

-- How many machines the rates asked for need: whole machines, at least one, for the item the rate is of and for the other item when the
-- request asks a rate of that too.
---@param request bpgen.CentrifugeRequest
---@param rates bpgen.CentrifugeRates
---@return integer
local function machines_for(request, rates)
  local wanted = math.ceil(request.rate_per_minute / rates.product - EPSILON)
  if request.other_rate_per_minute then
    wanted = math.max(wanted, math.ceil(request.other_rate_per_minute / rates.other - EPSILON))
  end
  return math.max(1, wanted)
end

-- What `machines` ore machines do a minute in all (`field` of their rates): with `boosted`, the rates of a machine a beacon reaches, there is a
-- beacon between the two machines of each pair of them, and all but the last of an odd number make the boosted amount.
---@param field "ore"|"product"|"other"
---@param rates bpgen.CentrifugeRates
---@param machines integer
---@param boosted? bpgen.CentrifugeRates
---@return number
local function total(field, rates, machines, boosted)
  if not boosted then
    return machines * rates[field]
  end
  return beacons.capacity(machines, beacons.in_pairs, rates[field], boosted[field])
end

-- Whether `count` ore machines with beacons make what the request asks of the item the rate is of, and of the other item when it asks that too.
---@param request bpgen.CentrifugeRequest
---@param rates bpgen.CentrifugeRates
---@param boosted bpgen.CentrifugeRates
---@param count integer
---@return boolean
local function make_enough(request, rates, boosted, count)
  local other = request.other_rate_per_minute
  return total("product", rates, count, boosted) >= request.rate_per_minute - EPSILON
    and (not other or total("other", rates, count, boosted) >= other - EPSILON)
end

-- The rates of the ore machines a beacon reaches when the column has beacons: when it is more than three machines without them and fewer with them.
-- Nil for a column that is built without.
---@param request bpgen.CentrifugeRequest
---@param rates bpgen.CentrifugeRates
---@param machines integer  without beacons
---@return bpgen.CentrifugeRates|nil boosted
---@return integer|nil machines  with beacons
local function beaconed(request, rates, machines)
  local boosted = boosted_rates(request)
  if not boosted or machines <= beacons.MOST_WITHOUT then
    return nil, nil
  end
  local fewer = beacons.fewest(machines, function(count) return make_enough(request, rates, boosted, count) end, request.energy_beacon)
  return fewer and boosted or nil, fewer
end

-- What the blueprint is planned as (see `bpgen.CentrifugePlan`): the machines, what they make and take, the inserters, and the inserters
-- that empty the belt of the excess into chests (as many as it takes to move all of what the machines make of the other item, which is all
-- of it when nothing takes it off the product belt). With `boosted` the column has beacons (see `total`), and the inserters are of the tier its
-- machines need.
---@param request bpgen.CentrifugeRequest
---@param rates bpgen.CentrifugeRates
---@param machines integer
---@param boosted? bpgen.CentrifugeRates
---@return bpgen.CentrifugePlan
local function plan_of(request, rates, machines, boosted)
  local unload = assert(request.unload_items_per_minute, "planner: the excess of the machines has no inserter to put it into chests")
  local used, other = boosted or rates, total("other", rates, machines, boosted)
  return {
    machines = machines, output_per_minute = total("product", rates, machines, boosted), other_per_minute = other,
    ore_per_minute = total("ore", rates, machines, boosted), input_tier = used.input_tier, filter_tier = used.filter_tier,
    unloaders = throughput.inserters_needed(other, unload), beaconed = boosted ~= nil or nil,
  }
end

-- The plan of the ore machines and the pairs: what the ore machines take and make as `plan_of` says, and what the pairs add to the product. The
-- excess has no chests to go into: what neither the pairs nor a step that takes the other item take stays on the belt of the excess and the ore
-- machines slow down, so there are no inserters to put it into chests and nothing of the other item is made for the player. The product is the
-- lesser of what the ore machines give and what the pairs give, either of which slows the other (see `kovarex.made_by`).
---@param request bpgen.CentrifugeRequest
---@param rates bpgen.CentrifugeRates
---@param pair bpgen.PairRates
---@param split {machines: integer, pairs: integer, boosted: bpgen.BoostedRates}
---@return bpgen.CentrifugePlan
local function enriched_of(request, rates, pair, split)
  local boosted = split.boosted
  local plan = plan_of(request, rates, split.machines, boosted.ore)
  plan.output_per_minute = kovarex.made_by(split.machines, split.pairs, rates, pair, taken_of(request), boosted)
  plan.other_per_minute, plan.unloaders = 0, 0
  local used = boosted.pair or pair
  plan.pairs, plan.pairs_beaconed, plan.pair_tier, plan.link_tier = split.pairs, boosted.pair ~= nil or nil, used.tier, used.link_tier
  plan.stock, plan.seed, plan.limit = pair.stock, pair.seed, pair.limit
  return plan
end

-- The plan for a rate of a column with pairs of machines that enrich the excess, or nil and why not ("rate-too-high" with the most that can be
-- made, "pair-inserters" when no inserter moves what the machines of a pair hand each other).
---@param request bpgen.CentrifugeRequest  with an `enrichment`
---@param rates bpgen.CentrifugeRates
---@return bpgen.CentrifugePlan|nil
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
local function enriched_plan(request, rates)
  local pair = enriched_pair(request)
  if not pair then
    return nil, "pair-inserters", nil
  end
  local most, taken = most_machines(request, rates), taken_of(request)
  local top = kovarex.most_made(rates, pair, most, taken)
  local split = request.rate_per_minute <= top + EPSILON and kovarex.fewest(request.rate_per_minute, rates, pair, most, taken, offered_rates(request))
  if not split then
    return nil, "rate-too-high", top
  end
  return enriched_of(request, rates, pair, split --[[@as {machines: integer, pairs: integer, boosted: bpgen.BoostedRates}]]), nil, nil -- `fewest` gives the counts and `boosted`
end

-- The plan for the rate asked for, or nil and why not ("rate-too-high" with the most that can be made).
---@param request bpgen.CentrifugeRequest
---@return bpgen.CentrifugePlan|nil
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
function centrifuges.plan_centrifuges(request)
  if not is_supported(request) then
    return nil, "unsupported-recipe", nil
  end
  local rates = machine_rates(request)
  if request.enrichment then
    return enriched_plan(request, rates)
  end
  local machines, most = machines_for(request, rates), most_machines(request, rates)
  if machines > most then
    return nil, "rate-too-high", most * rates.product
  end
  local boosted, fewer = beaconed(request, rates, machines)
  return plan_of(request, rates, fewer or machines, boosted), nil, nil
end

return centrifuges
