-- scripts/generator/parts/modules.lua
-- The modules a machine may take, read from the effects of each module (`module_effects`) and not from a list of names, and ranked by the policy of the
-- modules (scripts/generator/parts/policies.lua): by default the highest productivity, then the highest speed, then the lowest energy consumption, then the
-- lowest pollution. A machine that makes only a leftover takes the productivity criterion reversed (the lowest first), so that a module of no
-- productivity comes before a productivity module and the speed and efficiency modules are the ones taken. Which of them the force has researched is for the caller (`parts.item_unlocked`). Part of the generator
-- (scripts/generator.lua); see scripts/generator/parts.lua and "Rankings" in .agents/factorio-test-plan.md.

local parts = require("scripts.generator.parts")
local policies = require("scripts.generator.parts.policies")

local part_modules = {}

-- Which way an effect helps: productivity and speed when they rise, consumption and pollution when they fall. The game's other effects (quality)
-- are never a reason to take a module, and a machine that does not take one still takes a module that has it as a side effect.
local BENEFIT = {productivity = 1, speed = 1, consumption = -1, pollution = -1}

---@class bpgen.ModulePart
---@field name string
---@field health number  always 0: an item has none, the field is for the ranking
---@field tier integer  of the module inside its category, as the game says (1, 2 and 3 in the base game), which `module_tiers` limits by the row's place in the tree
---@field productivity number
---@field speed number
---@field consumption number
---@field pollution number

-- Whether a machine or a recipe takes a module: it allows the module's category (all without a list of categories), and every effect that helps is one it
-- allows (the effects of a module that only hurt need no permission).
---@param holder LuaEntityPrototype|LuaRecipePrototype
---@param module LuaItemPrototype
---@return boolean
function part_modules.takes(holder, module)
  local categories, effects = holder.allowed_module_categories, holder.allowed_effects
  if categories and not categories[module.category] then
    return false
  end
  local helps = false
  local module_effects = assert(module.module_effects, "generator: the game does not give the effects of the module " .. tostring(module.name))
  for effect, sign in pairs(BENEFIT) do
    local value = module_effects[effect] or 0
    if value * sign > 0 then
      helps = true
      if not (effects and effects[effect] == true) then
        return false
      end
    end
  end
  return helps
end

-- What a module does, as numbers (an effect it does not have is 0).
---@param name string
---@param item LuaItemPrototype
---@return bpgen.ModulePart
local function describe(name, item)
  local effects = assert(item.module_effects, "generator: the game does not give the effects of the module " .. name)
  return {
    name = name, health = 0, tier = assert(item.tier, "generator: the game does not give the tier of " .. name),
    productivity = effects.productivity or 0, speed = effects.speed or 0,
    consumption = effects.consumption or 0, pollution = effects.pollution or 0,
  }
end

-- The modules a machine takes, from the weakest to the best.
---@param machine LuaEntityPrototype
---@param reverse_productivity? boolean  for a machine that makes only a leftover
---@return bpgen.ModulePart[]
function part_modules.for_machine(machine, reverse_productivity)
  local modules = {}
  for name, item in pairs(prototypes.get_item_filtered{{filter = "type", type = "module"}}) do
    if part_modules.takes(machine, item) then
      modules[#modules + 1] = describe(name, item)
    end
  end
  local keys, context = assert(policies.of("module").keys, "generator: the policy of the modules has no ranking"), {leftover = reverse_productivity}
  return parts.ranked(modules, function(module) return keys(module, context) end)
end

-- What a module is for, by the effect that helps: productivity, else speed, else a lower energy consumption (an efficiency module). Nil for a module
-- that helps by none of these (a module of quality only).
---@param module bpgen.ModulePart
---@return "productivity"|"speed"|"efficiency"|nil
local function kind_of(module)
  if module.productivity > 0 then
    return "productivity"
  end
  if module.speed > 0 then
    return "speed"
  end
  return module.consumption < 0 and "efficiency" or nil
end

-- Every module of the game by what it is for, each list from the weakest to the best: the highest productivity, then the highest speed, then the
-- lowest consumption, then the lowest pollution. The planner takes productivity modules for a machine that may, else speed modules and the
-- efficiency modules of what slots are left, so it asks for the best of each kind that the force has researched.
---@return table<"productivity"|"speed"|"efficiency", bpgen.ModulePart[]>
function part_modules.kinds()
  return parts.memo("module kinds", function()
    ---@type table<"productivity"|"speed"|"efficiency", bpgen.ModulePart[]>
    local kinds = {productivity = {}, speed = {}, efficiency = {}}
    for name, item in pairs(prototypes.get_item_filtered{{filter = "type", type = "module"}}) do
      local module = describe(name, item)
      local kind = kind_of(module)
      if kind then
        kinds[kind][#kinds[kind] + 1] = module
      end
    end
    local keys = assert(policies.of("module").keys, "generator: the policy of the modules has no ranking")
    for _, list in pairs(kinds) do
      parts.ranked(list, function(module) return keys(module) end)
    end
    return kinds
  end)
end

-- The tiers of module, as the game says (the `tier` of the item), of which the force has unlocked a module the generator can use (see `part_modules.kinds`),
-- as a set: empty while it has unlocked none. What unlocked means is the unlock policy in effect (`parts.item_unlocked`): researched, or made.
---@param force LuaForce
---@return table<integer, true>
function part_modules.unlocked_tiers(force)
  local tiers = {}
  for _, modules in pairs(part_modules.kinds()) do
    for _, module in ipairs(modules) do
      if parts.item_unlocked(force, module.name) then
        tiers[module.tier] = true
      end
    end
  end
  return tiers
end

return part_modules
