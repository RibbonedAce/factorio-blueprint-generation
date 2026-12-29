-- scripts/planner/uranium/chance.lua
-- Products that come by chance (the uranium-235 of uranium processing comes in 7 crafts of a thousand): how many crafts it takes to be
-- sure of getting the amount a step above needs, and not only to get it on average. The number of crafts it takes to get `successes` crafts
-- that make the product follows the negative binomial distribution; the crafts the plan counts on are those that are enough with a chance of
-- 95 %, and `derating` says how many times more that is than the average (`successes / probability`). Pure, like the rest of the planner.

local constants = require("scripts.core.constants")

local chance = {}

local EPSILON = constants.EPSILON

-- How sure the plan is to get what it needs.
chance.CONFIDENCE = 0.95

-- The 95th percentile of the standard normal distribution, for the closed form below.
local Z = 1.6448536269514722

-- Up to this many successes the number of crafts is summed term by term; more are well within the closed form's reach.
local EXACT_UP_TO = 50

-- The most terms summed term by term (the crafts a product of a very small chance would take).
local MOST_TERMS = 2e6

local remembered = {}

-- The fewest crafts that make `successes` successes with a chance of `CONFIDENCE`, summing the probability of each number of crafts that do not
-- make the product before the last one that does (the negative binomial distribution), in logarithms so that a probability to the power of the
-- successes does not run out of numbers. Nil when it would take more than `MOST_TERMS` terms.
---@param successes integer
---@param probability number  below one
---@return integer|nil
local function crafts_exactly(successes, probability)
  local log_miss = math.log(1 - probability)
  local log_term, misses = successes * math.log(probability), 0
  ---@type number
  local cumulative = 0
  while misses <= MOST_TERMS do
    cumulative = cumulative + math.exp(log_term)
    if cumulative >= chance.CONFIDENCE then
      return successes + misses
    end
    log_term = log_term + math.log((successes + misses) / (misses + 1)) + log_miss
    misses = misses + 1
  end
  return nil
end

-- The same by the Cornish-Fisher expansion of the distribution's 95th percentile (its mean, its spread and its skew), which is within a craft or two
-- of the exact number once the successes are many.
---@param successes integer
---@param probability number  below one
---@return integer
local function crafts_closed_form(successes, probability)
  local spread_of_misses = math.sqrt(successes * (1 - probability))
  local mean = successes * (1 - probability) / probability
  local spread = spread_of_misses / probability
  local skew = (2 - probability) / spread_of_misses
  return successes + math.ceil(mean + spread * (Z + (Z * Z - 1) * skew / 6))
end

-- The fewest crafts that make `successes` crafts that make the product with a chance of 95 % (a craft makes it with the `probability`).
---@param successes integer  at least one
---@param probability number  above zero
---@return integer
function chance.crafts_for(successes, probability)
  assert(successes >= 1 and probability > 0, "chance: there is nothing to make, or no chance of making it")
  if probability >= 1 then
    return successes
  end
  remembered[successes] = remembered[successes] or {}
  local by_probability = remembered[successes]
  if not by_probability[probability] then
    local exact = successes <= EXACT_UP_TO and crafts_exactly(successes, probability) or nil
    by_probability[probability] = exact or crafts_closed_form(successes, probability)
  end
  return by_probability[probability]
end

-- How many times more crafts a plan holds to for `needed` of a product that a craft makes `per_success` of with the `probability`, so as to be
-- 95 % sure of making what is needed, than the average says (`needed / (per_success * probability)`). The successes are whole crafts, at least
-- one: the plan is for the successes `needed` takes, not for a part of one. Never below one: for a product that comes nearly every craft (the
-- uranium-238) the crafts that are enough with a chance of 95 % can be fewer than the average says, and the plan then keeps to the average.
---@param needed number  of the product
---@param per_success number  what a craft that makes it makes of it
---@param probability number  of a craft making it, above zero
---@return number  at least one
function chance.derating(needed, per_success, probability)
  local successes = math.max(1, math.ceil(needed / per_success - EPSILON))
  return math.max(1, chance.crafts_for(successes, probability) / (successes / probability))
end

return chance
