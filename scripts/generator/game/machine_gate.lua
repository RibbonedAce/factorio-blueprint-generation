-- scripts/generator/game/machine_gate.lua
-- Whether a force can build the machines a recipe is made in: its own and those of every step of its tree (`recipe_tree.machine_lists`). A recipe whose machine the
-- force cannot build is not offered in the picker of the window and is refused by the generator with the machine's name, so a blueprint never stands on a
-- machine the force cannot build. What "can build" means is the unlock policy in effect (`parts.can_build`): researched, or made. Part of the generator
-- (scripts/generator.lua).

local parts = require("scripts.generator.parts")
local recipe_tree = require("scripts.generator.recipes.tree")

local machine_gate = {}

-- The machines of each step of a recipe, found once for each recipe for the game's prototypes (see `recipe_tree.machine_lists`).
---@param recipe_name string
---@return string[][]
local function lists_of(recipe_name)
  return parts.memo("machine lists of " .. recipe_name, function()
    local prototype = prototypes.recipe[recipe_name]
    return prototype and recipe_tree.machine_lists(prototype) or {}
  end)
end

-- Whether the force can build any of the machines of a step.
---@param names string[]
---@param force LuaForce
---@return boolean
local function can_build_one_of(names, force)
  for _, name in ipairs(names) do
    if parts.can_build(force, name) then
      return true
    end
  end
  return false
end

-- The machine a recipe is made in that the force cannot build: the weakest of the first step of its tree that has none the force can build. Nil when it can
-- build a machine for every step.
---@param recipe_name string
---@param force LuaForce
---@return string|nil
function machine_gate.locked_machine(recipe_name, force)
  for _, names in ipairs(lists_of(recipe_name)) do
    if not can_build_one_of(names, force) then
      return names[1]
    end
  end
  return nil
end

return machine_gate
