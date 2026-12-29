-- tests/big_furnace_test.lua
-- A game with a furnace of 4 x 4 tiles (the fixture tests/fixtures/bpgen-fixture-big-furnace, a mod that adds a larger tier of furnace): the discovery
-- finds it as the best furnace, the generator builds the recipes that are smelted with it, and the blueprint is sound in the real game (placed, powered,
-- the inserters reaching the furnaces and the belts) and makes plates. control.lua lists this file only when the fixture is enabled (see "Games that
-- other mods change" in DEVELOPMENT.md), so the run of every other test does not see it.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local parts = require("scripts.generator.parts")
local part_machines = require("scripts.generator.parts.machines")
local placed = require("tests.support.placed")
local unlock = require("tests.support.unlock")

local FURNACE = "bpgen-furnace-4x4"

describe("a game with a furnace of 4 x 4 tiles", function()
  test("the discovery finds the furnace, as the best of the smelting category, with the size the prototype says", function()
    local smelters = part_machines.of_category("smelting")
    local best = smelters[#smelters]
    assert(best.name == FURNACE, "the best furnace is " .. best.name)
    assert(best.tile_width == best.tile_height and best.tile_width >= 4, "the furnace covers " .. best.tile_width .. " x " .. best.tile_height)
    log("the furnace of the fixture covers " .. best.tile_width .. " x " .. best.tile_height)
    assert(parts.can_build(game.forces.player, FURNACE), "the force cannot build the furnace")
  end)

  test("a recipe that is smelted is built with the furnace of 4 x 4, and the blueprint is sound in the game", function()
    async(600)
    game.forces.player.research_all_technologies()
    local result, message = generator.generate("iron-plate", 30, game.forces.player)
    assert(result, "refused: " .. serpent.line(message, {comment = false}))
    assert(placed.count(result, FURNACE) > 0, "the blueprint has no furnace of 4 x 4")
    placed.assert_sound(result)
  end)

  test("the blueprint is sound with only the small pole, whose wire reaches less than the width of the furnace and its inserters", function()
    async(600)
    unlock.apply(game.forces.player, unlock.STATES.a)
    local result, message = generator.generate("iron-plate", 30, game.forces.player)
    assert(result, "refused: " .. serpent.line(message, {comment = false}))
    assert(placed.count(result, FURNACE) > 0, "the blueprint has no furnace of 4 x 4")
    assert(placed.count(result, "small-electric-pole") > 0, "the blueprint has no small pole")
    placed.assert_sound(result)
  end)

  test("a column of several furnaces is sound, with the small pole and with everything researched (beacons between the pairs)", function()
    async(1200)
    unlock.apply(game.forces.player, unlock.STATES.a)
    local small, small_message = generator.generate("iron-plate", 300, game.forces.player)
    assert(small, "refused at 300: " .. serpent.line(small_message, {comment = false}))
    assert(placed.count(small, FURNACE) >= 4, "the column has " .. placed.count(small, FURNACE) .. " furnaces")
    unlock.apply(game.forces.player, unlock.STATES.everything)
    local beacons, beacons_message = generator.generate("iron-plate", 700, game.forces.player)
    assert(beacons, "refused at 700: " .. serpent.line(beacons_message, {comment = false}))
    assert(placed.count(beacons, FURNACE) > 3, "the column has " .. placed.count(beacons, FURNACE) .. " furnaces")
    assert(placed.count(beacons, "beacon") > 0, "the column has no beacon")
    placed.assert_sound(small, function()
      placed.assert_sound(beacons)
    end)
  end)

  test("the furnaces of 4 x 4 make plates from ore on belts", function()
    async(3600 * 35)
    game.forces.player.research_all_technologies()
    local result = assert(generator.generate("iron-plate", 30, game.forces.player))
    placed.assert_makes(result, "iron-plate", 30)
  end)
end)
