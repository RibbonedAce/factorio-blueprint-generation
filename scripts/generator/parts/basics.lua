-- scripts/generator/parts/basics.lua
-- The weakest part of each kind that every blueprint is built of whatever it makes: the belt, the electric inserter and the pole. A blueprint falls back on
-- them when a force has unlocked no better part (see `parts.chosen_or_weakest`), whether or not the force can build them itself, so this says which of them it
-- cannot yet: the window is not offered until it can build all three (see scripts/gui/shortcut.lua). What "can build" means is the unlock policy in effect
-- (`parts.can_build`): researched, or made. The machines are not here: which a recipe needs is its own business (scripts/generator/game/machine_gate.lua), so a
-- recipe is left out of the picker until its machines can be built and the window opens for the recipes that need none yet. Nothing here names a part: each is
-- found in the game. Part of the generator (scripts/generator.lua).

local parts = require("scripts.generator.parts")
local part_inserters = require("scripts.generator.parts.inserters")

local basics = {}

---@class bpgen.BasicPart
---@field what "belt"|"inserter"|"pole"  the kind of part
---@field name string  the entity

-- The weakest of each kind the game has, in the order a blueprint is built: the belt, the inserter, the pole. A kind the game has no part of is not in it: a
-- force cannot lack what does not exist.
---@return bpgen.BasicPart[]
function basics.parts()
  return parts.memo("basics", function()
    local belt = parts.belt_tiers()[1]
    local pole = parts.poles()[1]
    local found = {}
    for _, entry in ipairs({
      {what = "belt", part = belt and {name = belt.belt}}, {what = "inserter", part = part_inserters.read().plain}, {what = "pole", part = pole},
    }) do
      found[#found + 1] = entry.part and {what = entry.what, name = entry.part.name} or nil
    end
    return found
  end)
end

-- The basic parts the force cannot build, in the same order: the ones it has not researched, or, with the unlock policy of `policies.unlock_when_made`, has not
-- made. Empty when it can build them all.
---@param force LuaForce
---@return bpgen.BasicPart[]
function basics.missing(force)
  local missing = {}
  for _, part in ipairs(basics.parts()) do
    if not parts.can_build(force, part.name) then
      missing[#missing + 1] = part
    end
  end
  return missing
end

return basics
