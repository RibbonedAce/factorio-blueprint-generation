-- tests/big_furnace_test.lua
-- A game with a furnace of 4 x 4 tiles (the fixture tests/fixtures/bpgen-fixture-big-furnace, a mod that adds a larger tier of furnace): the generator
-- never stops, and a recipe that is smelted is built with the furnaces the layouts can draw. control.lua lists this file only when the fixture is
-- enabled (see "Games that other mods change" in DEVELOPMENT.md), so the run of every other test does not see it.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local parts = require("scripts.generator.parts")
local part_machines = require("scripts.generator.part_machines")

local FURNACE = "bpgen-furnace-4x4"

describe("a game with a furnace of 4 x 4 tiles", function()
  test("the discovery finds the furnace, as the best of the smelting category, with the size the prototype says", function()
    local smelters = part_machines.of_category("smelting")
    local best = smelters[#smelters]
    assert(best.name == FURNACE, "the best furnace is " .. best.name)
    assert(best.tile_width == 4 and best.tile_height == 4, "the furnace covers " .. best.tile_width .. " x " .. best.tile_height)
    assert(parts.can_build(game.forces.player, FURNACE), "the force cannot build the furnace")
  end)

  test("a recipe that is smelted is built with the furnaces the layouts can draw, and not with the one they cannot", function()
    game.forces.player.research_all_technologies()
    local result, message = generator.generate("iron-plate", 30, game.forces.player)
    assert(result, "refused: " .. serpent.line(message, {comment = false}))
    for _, entity in ipairs(result.entities) do
      assert(entity.name ~= FURNACE, "the blueprint has the furnace of 4 x 4")
    end
  end)
end)
