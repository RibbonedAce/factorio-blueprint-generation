-- scripts/generator/game/module_tiers.lua
-- Which tier of module the machines of a row of the tree take, by how far the row is from the final product: the best tier is expensive, so only the machines
-- that make what the player asked for take it (the step of the recipe picked, at depth 0), the steps that make what that recipe takes (depth 1) take the
-- tier below it, and every step below those (depth 2 and more) takes the first tier. In the base game that is tier 3, then 2, then 1. The tiers are the game's
-- (`bpgen.ModulePart.tier`), a game with more of them gives the best to the final step and the one below it to the steps that make its ingredients.
-- The policy of the module tiers (`policies.module_tiers`, the checkboxes of the window) then puts that tier on one the player allows: the same, the next lowest
-- allowed, the next highest when none is lower, and none at all when no tier is allowed. The policy of the modules still chooses among the modules that are
-- left, and the beacons of a row hold the modules of the row. Part of the generator (scripts/generator.lua).

local policies = require("scripts.generator.parts.policies")

local module_tiers = {}

-- The highest tier of module the machines of a row at `depth` take, of the modules of one kind (every one the game has, researched or not), by the place of the
-- row in the tree and the tiers the policy of the module tiers allows. 0 when it allows none.
---@param modules bpgen.ModulePart[]  every module of the kind
---@param depth integer  0 for the step of the recipe picked, 1 for the steps that make its ingredients, and so on down
---@return integer
function module_tiers.cap(modules, depth)
  assert(depth, "generator: a row of the tree has no depth, which decides the tier of its modules")
  local best = 0
  for _, module in ipairs(modules) do
    best = math.max(best, module.tier)
  end
  local tier = depth == 0 and best or depth == 1 and math.max(1, best - 1) or 1
  local tier_for = policies.of("module_tier").tier_for
  if not tier_for then
    error("generator: the policy of the module tiers has no tier for a row")
  end
  return tier_for(tier)
end

-- The modules a row at `depth` takes of those the force has researched: those of a tier up to the cap. None when the force has researched no module of a tier
-- that low (the row then takes none).
---@param researched bpgen.ModulePart[]  the modules of the kind the force has researched
---@param modules bpgen.ModulePart[]  every module of the kind
---@param depth integer
---@return bpgen.ModulePart[]
function module_tiers.allowed(researched, modules, depth)
  local cap, kept = module_tiers.cap(modules, depth), {}
  for _, module in ipairs(researched) do
    if module.tier <= cap then
      kept[#kept + 1] = module
    end
  end
  return kept
end

return module_tiers
