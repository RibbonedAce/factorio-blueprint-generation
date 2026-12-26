-- tests/big_assembler_test.lua
-- A game with an assembling machine of 4 x 4 tiles (the fixture tests/fixtures/bpgen-fixture-big-assembler): the discovery finds it as the best machine of the
-- crafting category, and the generator builds the recipes of that category with the assembling machines the layouts can draw. The recipes that take a fluid are
-- in a category the new machine does not craft, so they keep the machines they had. control.lua lists this file only when the fixture is enabled.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local parts = require("scripts.generator.parts")
local part_machines = require("scripts.generator.part_machines")

local MACHINE = "bpgen-assembler-4x4"

-- Whether a blueprint has an entity of the name.
---@param result bpgen.Generated
---@param name string
---@return boolean
local function has(result, name)
  for _, entity in ipairs(result.entities) do
    if entity.name == name then
      return true
    end
  end
  return false
end

describe("a game with an assembling machine of 4 x 4 tiles", function()
  test("the discovery finds it as the best machine of the crafting category, with the size the prototype says", function()
    local machines = part_machines.of_category("crafting")
    local best = machines[#machines]
    assert(best.name == MACHINE, "the best assembling machine is " .. best.name)
    assert(best.tile_width == 4 and best.tile_height == 4, "the machine covers " .. best.tile_width .. " x " .. best.tile_height)
    assert(parts.can_build(game.forces.player, MACHINE), "the force cannot build the machine")
    local fluid_machines = part_machines.of_category("crafting-with-fluid")
    assert(fluid_machines[#fluid_machines].name ~= MACHINE, "the machine crafts a category that takes a fluid")
  end)

  test("a recipe that is crafted is built with the assembling machines the layouts can draw, and one that takes a fluid as before", function()
    game.forces.player.research_all_technologies()
    for _, recipe in ipairs({"iron-gear-wheel", "electronic-circuit", "concrete"}) do
      local result, message = generator.generate(recipe, 10, game.forces.player)
      assert(result, recipe .. " refused: " .. serpent.line(message, {comment = false}))
      assert(not has(result, MACHINE), "the blueprint of " .. recipe .. " has the machine of 4 x 4")
    end
  end)
end)
