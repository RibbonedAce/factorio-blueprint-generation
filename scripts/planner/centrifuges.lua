-- scripts/planner/centrifuges.lua
-- The machines that split one raw item into two items by chance (the centrifuges of uranium processing: ore in, uranium-235 and uranium-238
-- out), planned for a rate of the item the recipe makes less of. What a craft makes of each item is its expected value, as the game's average
-- amount gives it, so a long run of crafts makes the amounts the plan counts. The other item is what the machines have in excess: it leaves on
-- the other lane of the product belt and, when that lane is full, by the inserters that put it into chests. With an `enrichment` in the request
-- (the Kovarex process, for the uranium-235) the excess feeds pairs of machines that make more of the item (scripts/planner/kovarex.lua), and
-- the plan is of the ore machines and the pairs that make the rate with the fewest machines, with the tiers of inserter the pairs need and no
-- chests (the ore machines slow down when nothing takes the excess); a step that takes some of the excess before the pairs do (the fuel cell
-- takes uranium-238) says how much for each one of the item. Part of the planner (scripts/planner.lua).

local constants = require("scripts.constants")
local throughput = require("scripts.planner.throughput")
local kovarex = require("scripts.planner.kovarex")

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
  return product == nil or recipe.products[1].name == product or recipe.products[2].name == product
end

-- The tier of inserter a side takes for `flow` items a minute among the tiers `rates` gives: the slowest of which one moves it, else the
-- best (see `inserter_flow.tier_for`, which does the same for the assembling machines; a tier that moves no more than the one before it
-- is left out).
---@param rates bpgen.InserterRates
---@param flow number
---@return bpgen.InserterTier tier
---@return number rate  what one inserter of it moves a minute
local function tier_of(rates, flow)
  local chosen, chosen_rate = nil, 0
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
  local first, second = recipe.products[1], recipe.products[2]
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

-- What one machine does a minute: at full speed the crafts of its speed, held down by the input inserter if that moves less of the ore than
-- the machine takes. The inserters that are set to an item are of the slowest tier that can be set to one and moves what one machine makes
-- of the item it makes the most of.
---@param request bpgen.CentrifugeRequest
---@return bpgen.CentrifugeRates
local function machine_rates(request)
  local recipe = request.recipe
  local product, other = items_of(recipe, request.product)
  local crafts = 60 * request.machine_speed / recipe.energy
  local full_ore = crafts * recipe.ingredients[1].amount
  local input_tier, input_rate = tier_of(request.inserters, full_ore)
  local share = math.min(1, input_rate / full_ore)
  local filter_tier = tier_of(request.filtering, crafts * share * math.max(product.amount, other.amount))
  return {
    ore = full_ore * share, product = crafts * share * product.amount, other = crafts * share * other.amount,
    input_tier = input_tier, filter_tier = filter_tier,
  }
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
  local chosen, chosen_rate = nil, 0
  for _, tier in ipairs(TIERS) do
    if rates[tier] and rates[tier] > chosen_rate then
      chosen, chosen_rate = tier, rates[tier]
    end
  end
  return assert(chosen, "planner: there is no inserter to move the items of a side"), chosen_rate
end

-- What one machine of a pair that enriches the excess does a minute (see scripts/planner/kovarex.lua), with the tiers of inserter of the pairs. The
-- links between the two machines of a pair carry what a machine makes of both items in a minute (the most any inserter of a pair moves), so
-- they are the best tier the force has, any of them (they are set to no item): nil when even that does not move it. The feeds and the exports,
-- which move a few items a craft, are the slowest of those that can be set to an item (the exports are) that moves them.
---@param request bpgen.CentrifugeRequest  with an `enrichment`
---@return bpgen.PairRates|nil
local function enriched_pair(request)
  local pair = kovarex.rates_of(request)
  local link_tier, moved = best_tier(request.inserters)
  if moved + EPSILON < pair.batch then
    return nil
  end
  pair.link_tier, pair.tier = link_tier, tier_of(request.filtering, math.max(pair.gain, pair.eaten))
  return pair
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

-- What the blueprint is planned as (see `bpgen.CentrifugePlan`): the machines, what they make and take, the inserters, and the inserters
-- that empty the belt of the excess into chests (as many as it takes to move all of what the machines make of the other item, which is all
-- of it when nothing takes it off the product belt).
---@param request bpgen.CentrifugeRequest
---@param rates bpgen.CentrifugeRates
---@param machines integer
---@return bpgen.CentrifugePlan
local function plan_of(request, rates, machines)
  local unload = assert(request.unload_items_per_minute, "planner: the excess of the machines has no inserter to put it into chests")
  return {
    machines = machines, output_per_minute = machines * rates.product, other_per_minute = machines * rates.other,
    ore_per_minute = machines * rates.ore, input_tier = rates.input_tier, filter_tier = rates.filter_tier,
    unloaders = throughput.inserters_needed(machines * rates.other, unload),
  }
end

-- The plan of the ore machines and the pairs: what the ore machines take and make as `plan_of` says, and what the pairs add to the product. The
-- excess has no chests to go into: what neither the pairs nor a step that takes the other item take stays on the belt of the excess and the ore
-- machines slow down, so there are no inserters to put it into chests and nothing of the other item is made for the player. The product is the
-- lesser of what the ore machines give and what the pairs give, either of which slows the other (see `kovarex.made_by`).
---@param request bpgen.CentrifugeRequest
---@param rates bpgen.CentrifugeRates
---@param pair bpgen.PairRates
---@param split {machines: integer, pairs: integer}
---@return bpgen.CentrifugePlan
local function enriched_of(request, rates, pair, split)
  local plan = plan_of(request, rates, split.machines)
  plan.output_per_minute = kovarex.made_by(split.machines, split.pairs, rates, pair, taken_of(request))
  plan.other_per_minute, plan.unloaders = 0, 0
  plan.pairs, plan.pair_tier, plan.link_tier = split.pairs, pair.tier, pair.link_tier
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
  local split = request.rate_per_minute <= top + EPSILON and kovarex.fewest(request.rate_per_minute, rates, pair, most, taken)
  if not split then
    return nil, "rate-too-high", top
  end
  return enriched_of(request, rates, pair, split), nil, nil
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
  return plan_of(request, rates, machines), nil, nil
end

return centrifuges
