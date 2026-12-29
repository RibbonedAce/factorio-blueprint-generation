-- tests/basics_test.lua
-- The weakest part of each kind that every blueprint is built of (scripts/generator/parts/basics.lua) on the game's own prototypes and research: which they are, that a force
-- that has researched nothing cannot build the inserter and the pole, and that with the policy of what is made a force has to have made each (scripts/gui/shortcut.lua opens
-- the window only when none is missing). The machines are not among them: a recipe is held to its own (tests/picker_test.lua).
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local basics = require("scripts.generator.parts.basics")
local policies = require("scripts.generator.parts.policies")
local unlock = require("tests.support.unlock")

local WHEN_MADE = {policies = {unlock = policies.unlock_when_made(true)}}

-- The names of the parts, in a list of them.
---@param list bpgen.BasicPart[]
---@return string[]
local function names_of(list)
  local names = {}
  for index, part in ipairs(list) do
    names[index] = part.name
  end
  return names
end

-- A force of its own that has researched nothing and made nothing: the start of a game.
---@return LuaForce
local function a_force_at_the_start()
  local force = game.forces["bpgen-start-test"] or game.create_force("bpgen-start-test")
  force.reset()
  for _, surface in pairs(game.surfaces) do
    force.get_item_production_statistics(surface).clear()
    force.get_entity_build_count_statistics(surface).clear()
  end
  return force
end

describe("the basic parts", function()
  test("are the belt, the electric inserter and the pole, the weakest of each, and the burner inserter is not among them", function()
    assert(table.concat(names_of(basics.parts()), ",") == "transport-belt,inserter,small-electric-pole",
      "the basic parts are " .. table.concat(names_of(basics.parts()), ","))
  end)

  test("a force at the start of a game, which has researched nothing, can build the belt and not the inserter or the pole", function()
    local force = a_force_at_the_start()

    local missing = names_of(generator.missing_basics(force))

    assert(table.concat(missing, ",") == "inserter,small-electric-pole", "missing: " .. table.concat(missing, ","))
  end)

  test("a force that has researched everything lacks none", function()
    local force = a_force_at_the_start()
    unlock.apply(force, unlock.STATES.everything)

    assert(#generator.missing_basics(force) == 0, "something is missing")
  end)

  test("with the policy of what is made, a force that has researched everything and made nothing lacks all three, and each it makes is no longer missing", function()
    local force = a_force_at_the_start()
    unlock.apply(force, unlock.STATES.everything)
    assert(#generator.missing_basics(force, WHEN_MADE) == 3, "not all three are missing")

    local statistics = force.get_item_production_statistics(game.surfaces[1])
    statistics.set_input_count("inserter", 1)
    statistics.set_input_count("small-electric-pole", 1)
    local missing = names_of(generator.missing_basics(force, WHEN_MADE))
    assert(table.concat(missing, ",") == "transport-belt", "missing: " .. table.concat(missing, ","))

    force.get_entity_build_count_statistics(game.surfaces[1]).set_input_count("transport-belt", 1)
    assert(#generator.missing_basics(force, WHEN_MADE) == 0, "something is still missing")
  end)
end)
