-- tests/big_assembler_test.lua
-- A game with an assembling machine of 5 x 5 tiles (the fixture tests/fixtures/bpgen-fixture-big-assembler): the discovery finds it as the best machine of
-- the crafting category, the generator builds the recipes of that category with it, and the blueprints are sound in the real game and make their product.
-- The recipes that take a fluid are in a category the new machine does not craft, so they keep the machines they had. control.lua lists this file only
-- when the fixture is enabled.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local parts = require("scripts.generator.parts")
local part_machines = require("scripts.generator.parts.machines")
local placed = require("tests.support.placed")
local unlock = require("tests.support.unlock")

local MACHINE = "bpgen-assembler-5x5"

describe("a game with an assembling machine of 5 x 5 tiles", function()
  test("the discovery finds it as the best machine of the crafting category, with the size the prototype says", function()
    local machines = part_machines.of_category("crafting")
    local best = machines[#machines]
    assert(best.name == MACHINE, "the best assembling machine is " .. best.name)
    assert(best.tile_width == 5 and best.tile_height == 5, "the machine covers " .. best.tile_width .. " x " .. best.tile_height)
    assert(parts.can_build(game.forces.player, MACHINE), "the force cannot build the machine")
    local fluid_machines = part_machines.of_category("crafting-with-fluid")
    assert(fluid_machines[#fluid_machines].name ~= MACHINE, "the machine crafts a category that takes a fluid")
  end)

  test("recipes that are crafted are built with the machine of 5 x 5, and the blueprints are sound in the game", function()
    async(1200)
    game.forces.player.research_all_technologies()
    local result, message = generator.generate("iron-gear-wheel", 30, game.forces.player)
    assert(result, "refused: " .. serpent.line(message, {comment = false}))
    assert(placed.count(result, MACHINE) > 0, "the blueprint has no machine of 5 x 5")
    local several = assert(generator.generate("iron-gear-wheel", 400, game.forces.player))
    assert(placed.count(several, MACHINE) > 1, "the column has one machine")
    placed.assert_sound(result, function()
      placed.assert_sound(several)
    end)
  end)

  test("with only the small pole a column of the machines is sound too", function()
    async(600)
    unlock.apply(game.forces.player, unlock.STATES.a)
    local result, message = generator.generate("iron-gear-wheel", 200, game.forces.player)
    assert(result, "refused: " .. serpent.line(message, {comment = false}))
    assert(placed.count(result, MACHINE) > 0, "the blueprint has no machine of 5 x 5")
    assert(placed.count(result, "small-electric-pole") > 0, "the blueprint has no small pole")
    placed.assert_sound(result)
  end)

  test("a recipe of two ingredients and one of three are built with it too, and a recipe that takes a fluid keeps its machines", function()
    game.forces.player.research_all_technologies()
    for recipe, expected in pairs({["electronic-circuit"] = true, ["engine-unit"] = true, concrete = false}) do
      local result, message = generator.generate(recipe, 10, game.forces.player)
      assert(result, recipe .. " refused: " .. serpent.line(message, {comment = false}))
      assert((placed.count(result, MACHINE) > 0) == expected, recipe .. (expected and " has no machine of 5 x 5" or " has the machine of 5 x 5"))
    end
  end)

  test("the machines of 5 x 5 make gear wheels from plates on belts", function()
    async(3600 * 35)
    game.forces.player.research_all_technologies()
    local result = assert(generator.generate("iron-gear-wheel", 30, game.forces.player))
    placed.assert_makes(result, "iron-gear-wheel", 30)
  end)
end)
