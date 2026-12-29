-- scripts/generator/parts/policies.lua
-- How the generator prefers one candidate to another, one policy for each area where it chooses: the belts, the poles, the chests, the beacon, the lamp,
-- the display panel, the pipes and the pump, the inserters, the machines of a crafting category, the fuels, the boilers, the modules, and, among the
-- recipes, the one that makes a thing when several do and the one that turns what is left into an item. What the generator did before this module is the
-- default policy of each area (the criteria of "Rankings" in .agents/factorio-test-plan.md), and another policy can take its place for one generation
-- (`policies.run`): the window of 0.3 will let the player pick, for example, efficiency modules where productivity modules would go, or the slowest belt
-- that carries what a belt has to carry, where the best one the force has unlocked is used today.
--
-- A policy is a table with an `id` (which names it: the lists the game gives are remembered for each set of policies, see `parts.memo`) and the
-- functions its area asks for, which a policy of that area may replace one by one:
--   * `keys(entry, context)`: how the candidates are ranked, as numbers, the first number first, a higher number being better; a tie is for the health
--     and then the name, which no policy changes. Ranking puts the weakest first, so the first of a list is what every blueprint can count on.
--   * `choose(candidates, context)`: which of the candidates the force can build is used, the list going from the weakest to the best. The best, the
--     last, by default. What the caller knows of the place it is for (the recipe, the rate, the role of an inserter) is in `context`.
--   * `better(first, second, context)`: for the recipes, whether the first is better than the second (dominance of the raws does not order every two);
--     `context` says what they make (the thing, or the recipe and product whose leftovers they take).
--   * `offered(available, context)`: for the modules, which of the kinds the force has researched are used.
--   * `rank(kind)` and `lead(entry)`: for the energy source, how a kind ranks and what a machine or a boiler is compared by first.
-- A policy never changes what is possible: a candidate that cannot be built, or that the layouts do not draw, is not offered to it.
--
-- The set in effect belongs to a call of the generator (`generator.generate` and `generator.max_rate_message` run theirs with `options.policies`), and
-- code below it asks `policies.of`, so that the many functions that read the game take no policy of their own. Pure: no game access.

local policies = {}

local TOLERANCE = 1e-9

---@class bpgen.Policy
---@field id string
---@field keys? fun(entry: table, context?: table): number[]
---@field choose? fun(candidates: table[], context?: table): table|nil
---@field better? fun(first: table, second: table, context?: table): boolean
---@field offered? fun(available: table<string, table>, context?: table): table<string, table>
---@field kind_order? string[]  of the module policy: the kinds of module ("productivity", "speed", "efficiency") from the one a machine takes first to the last
---@field tier_for? fun(tier: integer): integer  of the module tier policy: the highest tier of module a row may take, for the tier its place in the tree gives it (0: none)
---@field rank? fun(kind: string): number  of the energy source policy: how a kind of energy source ranks ("electric", "burner", "heat" or "none")
---@field lead? fun(entry: table): number[]  of the energy source policy: criteria compared before every other one of a machine or a boiler
---@field item? string|false  of the product chest and product tank policies: the item of the chest or the tank the product goes into; false for none, which leaves the belt or the pipe of product open
---@field made? boolean  of the unlock policy: whether a part counts as unlocked once the force has made one (crafted or built it) and not once it has researched it

---@alias bpgen.PolicyArea "belt"|"pole"|"chest"|"beacon"|"lamp"|"panel"|"pipe"|"pipe_to_ground"|"pump"|"inserter"|"machine"|"fuel"|"boiler"|"module"|"module_tier"|"maker"|"leftover"|"energy_source"|"product_chest"|"product_tank"|"unlock"

-- How the layouts rank the kinds of energy source: electric before burner before heat, and anything else (a fluid burner) at 0, which no layout draws.
local SOURCE_RANKS = {electric = 3, burner = 2, heat = 1, none = 0}

-- The rank of a kind of energy source, or a stop that names the kind when it is none of those.
---@param kind string
---@return integer
local function rank_of(kind)
  return (assert(SOURCE_RANKS[kind], "policies: there is no rank for the energy source " .. tostring(kind)))
end

-- The best of the candidates, which come from the weakest to the best.
---@param candidates table[]
---@return table|nil
local function best(candidates)
  return candidates[#candidates]
end

-- How an energy source ranks, as two criteria: the source (by the policy of the energy source: electric before burner before heat), then the lower
-- energy use (energy use is only compared between parts of one source).
---@param entry {source_kind: string, usage: number}
---@return number[]
local function energy_keys(entry)
  local rank = policies.of("energy_source").rank
  if not rank then -- not an `assert`: the checker takes the result of one on a function for its message
    error("policies: the policy of the energy source has no rank")
  end
  return {rank(entry.source_kind), -entry.usage}
end

-- The criteria the policy of the energy source puts before every other one of a machine or a boiler (none by default, where the speed of a machine
-- comes first and the energy source only breaks a tie).
---@param entry table
---@return number[]
local function energy_lead(entry)
  local lead = policies.of("energy_source").lead
  if not lead then
    error("policies: the policy of the energy source has no criteria to put first")
  end
  return lead(entry)
end

-- A list of criteria with another appended.
---@param target number[]
---@param extra number[]
---@return number[]
local function joined(target, extra)
  for _, key in ipairs(extra) do
    target[#target + 1] = key
  end
  return target
end

-- The keys of the pipe and of the underground pipe: how much fluid they hold, and how far an underground pipe reaches.
---@param pipe {capacity: number, reach: number}
---@return number[]
local function pipe_keys(pipe)
  return {pipe.capacity, pipe.reach}
end

-- Whether the first needs no more of any raw than the second and less of at least one (see `bpgen.RawCost`).
---@param first table<string, number>
---@param second table<string, number>
---@return boolean
local function dominates(first, second)
  local less = false
  for raw, amount in pairs(first) do
    local other = second[raw] or 0
    if amount > other * (1 + TOLERANCE) then
      return false
    end
    less = less or amount < other * (1 - TOLERANCE)
  end
  for raw in pairs(second) do
    less = less or first[raw] == nil
  end
  return less
end

-- Whether the first of two makers of a thing is better: the funnel rank (a maker whose ingredients are what the recipes that make several things turn
-- everything into), then dominance on the scarce raws, then the first name in alphabetical order.
---@param first bpgen.MakerEntry
---@param second bpgen.MakerEntry
---@param _context? {kind: string, name: string}  the thing the makers make
---@return boolean
local function better_maker(first, second, _context)
  if first.rank ~= second.rank then
    return first.rank > second.rank
  end
  if first.cost and second.cost and dominates(first.cost, second.cost) then
    return true
  end
  if first.cost and second.cost and dominates(second.cost, first.cost) then
    return false
  end
  return first.recipe.name < second.recipe.name
end

-- Whether the first of two recipes that turn what is left into one item is better: fewer stacks of the item, then fewer raw items from outside, then the
-- first name.
---@param first bpgen.SinkOption
---@param second bpgen.SinkOption
---@param _context? {recipe_name: string, product_name: string}  the recipe whose leftovers go into the sink, and the product asked for
---@return boolean
local function better_leftover(first, second, _context)
  if math.abs(first.stacks - second.stacks) > TOLERANCE * math.max(first.stacks, second.stacks) then
    return first.stacks < second.stacks
  end
  if first.raw_items ~= second.raw_items then
    return first.raw_items < second.raw_items
  end
  return first.recipe < second.recipe
end

-- The effects a module is ranked by, from the most preferred to the least in the default policy of the modules: the highest productivity, then the highest
-- speed, then the lowest energy consumption, then the lowest pollution. The policy of a player is these in another order (`policies.module_ranking`).
local MODULE_EFFECTS = {"productivity", "speed", "energy", "pollution"}

-- The criterion of each effect, higher being better; `sign` reverses productivity for a machine that makes only a leftover (`context.leftover`), so that a
-- module with none comes before a productivity module.
---@type table<string, fun(module: {productivity: number, speed: number, consumption: number, pollution: number}, sign: number): number>
local MODULE_KEY = {
  productivity = function(module, sign) return sign * module.productivity end,
  speed = function(module) return module.speed end,
  energy = function(module) return -module.consumption end,
  pollution = function(module) return -module.pollution end,
}

-- The kind of module (see `part_modules.kinds`) that each effect is the reason for: a module that lowers consumption or pollution is an efficiency module.
local KIND_OF_EFFECT = {productivity = "productivity", speed = "speed", energy = "efficiency", pollution = "efficiency"}

-- The criteria of a module, compared in the order of `effects`.
---@param effects string[]
---@return fun(module: table, context?: {leftover?: boolean}): number[]
local function module_keys_in(effects)
  return function(module, context)
    local sign = context and context.leftover and -1 or 1
    local keys = {}
    for index, effect in ipairs(effects) do
      keys[index] = MODULE_KEY[effect](module, sign)
    end
    return keys
  end
end

-- The kinds of module from the one a machine takes first to the one it takes last: each kind where the first effect that is the reason for it comes.
---@param effects string[]
---@return string[]
local function kinds_in(effects)
  local kinds, seen = {}, {}
  for _, effect in ipairs(effects) do
    local kind = KIND_OF_EFFECT[effect]
    if not seen[kind] then
      seen[kind] = true
      kinds[#kinds + 1] = kind
    end
  end
  return kinds
end

-- The modules a force has researched that are used: all the kinds, but the productivity module for a machine that makes only a leftover.
---@param available table<string, table>
---@param context? {leftover?: boolean}
---@return table<string, table>
local function offered_modules(available, context)
  if not (context and context.leftover) then
    return available
  end
  local kept = {}
  for kind, module in pairs(available) do
    kept[kind] = kind ~= "productivity" and module or nil
  end
  return kept
end

-- The inserter of a role: the plain one is the weakest, every other role takes the fastest of its kind.
---@param candidates table[]
---@param context? {role?: string}
---@return table|nil
local function choose_inserter(candidates, context)
  if context and context.role == "plain" then
    return candidates[1]
  end
  return best(candidates)
end

---@type table<bpgen.PolicyArea, bpgen.Policy>  the policy each area has when the player picks none
policies.defaults = {
  -- Belts: the underground belt that reaches farthest of those at one speed; the tier used is the best the force has unlocked (the first tier counts as
  -- unlocked, so that every blueprint has belts). `context.rate_per_minute` is the rate asked for. For each place of a recipe on belts (`context.place`:
  -- the output belt of a step, an input belt, a belt of the band) the candidates are the tiers whose lane carries `context.expected_rate`,
  -- the busiest lane's flow a minute there, so that a policy that takes the weakest of them (`policies.shipped.belt.slowest`) draws the belt with the slowest
  -- tier that carries it; the default takes the best, so that every place has the blueprint's tier.
  belt = {id = "best", keys = function(candidate) return {candidate.reach} end, choose = best},
  pole = {id = "best", keys = function(pole) return {pole.supply_distance, pole.wire_distance} end, choose = best},
  chest = {id = "best", keys = function(chest) return {chest.class, chest.slots} end, choose = best},
  beacon = {
    id = "best",
    keys = function(beacon) return joined({beacon.effectivity, beacon.slots, beacon.supply_distance}, energy_keys(beacon)) end,
    choose = best,
  },
  lamp = {id = "best", keys = energy_keys, choose = best},
  panel = {id = "best", keys = function(panel) return {-panel.area} end, choose = best},
  pipe = {id = "best", keys = pipe_keys, choose = best},
  pipe_to_ground = {id = "best", keys = pipe_keys, choose = best},
  pump = {
    id = "best",
    keys = function(pump) return joined({pump.speed, pump.capacity}, energy_keys(pump)) end,
    choose = best,
  },
  inserter = {
    id = "best",
    keys = function(inserter) return {inserter.bulk and 1 or 0, inserter.rotation_speed, -inserter.energy_per_rotation} end,
    choose = choose_inserter,
  },
  machine = {
    id = "best",
    keys = function(machine)
      local own = {machine.productivity_allowed and 1 or 0, machine.module_slots, machine.crafting_speed}
      return joined(joined(energy_lead(machine), own), energy_keys(machine))
    end,
    choose = best,
  },
  fuel = {id = "best", keys = function(fuel) return {fuel.raw and 1 or 0, fuel.stack_energy, fuel.fuel_value} end, choose = best},
  boiler = {id = "best", keys = function(boiler) return joined(joined(energy_lead(boiler), {-boiler.target}), energy_keys(boiler)) end, choose = best},
  module = {id = "best", keys = module_keys_in(MODULE_EFFECTS), choose = best, offered = offered_modules, kind_order = kinds_in(MODULE_EFFECTS)},
  -- The tiers of module a row may take: the tier its depth in the tree gives it (the best tier for the final step, the one below it for the steps that make its
  -- ingredients, the first below those: `scripts/generator/game/module_tiers.lua`) is used as it is.
  module_tier = {id = "best", tier_for = function(tier) return tier end},
  maker = {id = "best", better = better_maker},
  leftover = {id = "best", better = better_leftover},
  -- The energy source of the machines and boilers, for the whole blueprint: how a kind ranks (electric, burner, heat, none) where it breaks a tie, and
  -- the criteria `lead` puts before the others (a policy that prefers burner machines puts that first, ahead of speed). It never makes a source the
  -- layouts do not draw appear: what is drawn is decided by `parts.energy_source_rank`, which does not depend on the policy.
  energy_source = {id = "best", rank = rank_of, lead = function() return {} end},
  -- Where the product of the blueprint goes: nowhere (the belt of product ends open, for the player to go on with) unless the player picked a chest, whose item
  -- the policy holds (`policies.product_chest`).
  product_chest = {id = "none", item = false},
  -- The same for a fluid: nowhere (the pipe of the product ends open) unless the player picked a storage tank, whose item the policy holds (`policies.product_tank`).
  product_tank = {id = "none", item = false},
  -- What makes a part unlocked, which the blueprint is built from (the machines, belts, inserters, poles, pipes, chests, lamps, panels, modules and beacons): that the
  -- force has researched it, or, with the policy of `policies.unlock_when_made`, that it has crafted or built at least one. Never the recipe picked or the recipes it
  -- needs, which the blueprint makes.
  unlock = {id = "researched", made = false},
}

-- The policies the generator ships besides the defaults, by area and name, which the window of 0.3 will offer. A call of the generator takes one in its
-- `options.policies` as it takes any other.
---@type table<bpgen.PolicyArea, table<string, bpgen.Policy>>
policies.shipped = {
  -- The slowest belts that carry what each belt carries: for each place of a recipe on belts (`context.place`) the weakest of the tiers whose lane carries
  -- the flow there, and for the rest of the blueprint (no place) the best, as the default does.
  belt = {
    slowest = {
      id = "slowest-that-carries",
      choose = function(candidates, context)
        return context and context.place and candidates[1] or candidates[#candidates]
      end,
    },
  },
}

-- How a kind of energy source ranks for the layouts, which draw a burner and an electric machine and no other: what the default policy of the energy
-- source says, whatever policy is in effect.
---@param kind string
---@return integer
function policies.drawn_rank(kind)
  return rank_of(kind)
end

-- The effects a module is ranked by, in the order of the default policy of the modules: the player's order is one of these in another order.
policies.MODULE_EFFECTS = MODULE_EFFECTS

-- The policy of the modules that ranks them by the effects in `order` (every one of `policies.MODULE_EFFECTS` once, the most preferred first): the module
-- with the most of the first effect, then of the second, and so on, and each machine takes the kind of module of the first effect it can take (productivity or
-- speed modules, or efficiency modules for the effects of energy and pollution). Nil for the order of the default policy, which is already in effect then.
---@param order string[]
---@return bpgen.Policy|nil
function policies.module_ranking(order)
  local seen = {}
  for _, effect in ipairs(order) do
    assert(MODULE_KEY[effect] and not seen[effect], "policies: " .. tostring(effect) .. " is not an effect a module is ranked by, or is twice in the order")
    seen[effect] = true
  end
  assert(#order == #MODULE_EFFECTS, "policies: the order of the effects of a module has to have every effect once")
  if table.concat(order, ",") == table.concat(MODULE_EFFECTS, ",") then
    return nil
  end
  return {id = "ranked:" .. table.concat(order, ","), keys = module_keys_in(order), kind_order = kinds_in(order)}
end

-- The tiers of module the player can allow one by one (the tiers of the base game): the policy of the tiers is made of the ones that are allowed.
policies.MODULE_TIERS = {1, 2, 3}

-- The tier among the allowed ones (from the lowest) that a row of `tier` takes: that tier if it is allowed, else the next lowest that is, and when none is lower,
-- the next highest. 0 when none is allowed.
---@param allowed integer[]  the tiers, lowest first
---@param tier integer
---@return integer
local function nearest_allowed(allowed, tier)
  local lower, higher
  for _, candidate in ipairs(allowed) do
    if candidate <= tier then
      lower = candidate
    elseif not higher then
      higher = candidate
    end
  end
  return lower or higher or 0
end

-- The policy of the module tiers that allows the tiers in `checked` (each of `policies.MODULE_TIERS` at most once) and no others: a row takes the tier its place
-- in the tree gives it when that is allowed, else the next lowest allowed tier, and when none is lower the next highest, and none at all (no modules, and so
-- no beacons) when no tier is allowed. Nil when every tier is allowed, which is the default policy.
---@param checked integer[]
---@return bpgen.Policy|nil
function policies.module_tiers(checked)
  local known, seen, allowed = {}, {}, {}
  for _, tier in ipairs(policies.MODULE_TIERS) do
    known[tier] = true
  end
  for _, tier in ipairs(checked) do
    assert(known[tier] and not seen[tier], "policies: " .. tostring(tier) .. " is not a tier of module that can be allowed, or is allowed twice")
    seen[tier] = true
    allowed[#allowed + 1] = tier
  end
  if #allowed == #policies.MODULE_TIERS then
    return nil
  end
  table.sort(allowed)
  return {id = "tiers:" .. table.concat(allowed, ","), tier_for = function(tier) return nearest_allowed(allowed, tier) end}
end

-- The policy that puts the product of a blueprint into a chest of the item `item` (see scripts/generator/output/product_chest.lua). Nil for no item, which is the
-- default policy: the belt of product ends open.
---@param item string|nil
---@return bpgen.Policy|nil
function policies.product_chest(item)
  if not item then
    return nil
  end
  return {id = "chest:" .. item, item = item}
end

-- The policy that puts the fluid a blueprint makes into a storage tank of the item `item` (see scripts/generator/output/product_tank.lua). Nil for no item, which is the
-- default policy: the pipe of the product ends open.
---@param item string|nil
---@return bpgen.Policy|nil
function policies.product_tank(item)
  if not item then
    return nil
  end
  return {id = "tank:" .. item, item = item}
end

-- The policy that counts a part as unlocked once the force has made one (see scripts/generator/game/production.lua). Nil when `made` is not true, which is the default
-- policy: a part is unlocked when the force has researched it.
---@param made boolean|nil
---@return bpgen.Policy|nil
function policies.unlock_when_made(made)
  if made ~= true then
    return nil
  end
  return {id = "made", made = true}
end

local active = {} ---@type table<bpgen.PolicyArea, bpgen.Policy>  the policies of the call that is running, over the defaults; empty when none is
local signature = "default"

-- The policy of an area that is in effect: the one the call of the generator was given, else the default.
---@param area bpgen.PolicyArea
---@return bpgen.Policy
function policies.of(area)
  return active[area] or assert(policies.defaults[area], "policies: there is no area " .. tostring(area))
end

-- Names the set of policies in effect: "default" for none, else the areas that are not default with the id of each, in order. The lists the game gives
-- are remembered for each signature (see `parts.memo`).
---@return string
function policies.signature()
  return signature
end

-- A policy of an area with what it leaves out taken from the default of the area. A policy has an id of its own, which no other policy of the area has
-- (it names what the lists ranked by it are remembered by), and only functions its area has.
---@param area bpgen.PolicyArea
---@param policy bpgen.Policy
---@return bpgen.Policy
local function completed(area, policy)
  local default = assert(policies.defaults[area], "policies: there is no area " .. tostring(area))
  assert(type(policy.id) == "string" and policy.id ~= default.id, "policies: a policy of " .. area .. " has an id of its own, not " .. default.id)
  ---@type table<string, any>
  local whole = {}
  for key, value in pairs(default) do
    whole[key] = value
  end
  for key, value in pairs(policy) do
    assert(default[key] ~= nil, "policies: a policy of " .. area .. " has no use for " .. tostring(key))
    whole[key] = value
  end
  return whole --[[@as bpgen.Policy]]
end

-- Runs `call` with the policies in `set` in effect over the defaults (a table of policies by area; none for the defaults), and gives what it gives. The
-- set in effect before is back when it returns, and when it stops with an error, which is then raised again as it was.
---@generic T, U
---@param set table<bpgen.PolicyArea, bpgen.Policy>|nil
---@param call fun(): T, U?  the callers give it at most two values (a result and a message)
---@return T
---@return U?
function policies.run(set, call)
  if not (set and next(set)) then
    return call()
  end
  local before, before_signature = active, signature
  local next_active, names = {}, {}
  for area, policy in pairs(before) do
    next_active[area] = policy
  end
  for area, policy in pairs(set) do
    next_active[area] = completed(area, policy)
  end
  for area, policy in pairs(next_active) do
    names[#names + 1] = area .. "=" .. policy.id
  end
  table.sort(names)
  active, signature = next_active, table.concat(names, ";")
  local results = table.pack(pcall(call))
  active, signature = before, before_signature
  if not results[1] then
    error(results[2], 0)
  end
  ---@diagnostic disable-next-line: redundant-return-value  -- as many values as `call` gave, which `table.pack` counted
  return table.unpack(results, 2, results.n)
end

return policies
