-- tests/made_unlock_test.lua
-- What counts as unlocked with the mod setting of the player that asks for what the force has made (scripts/generator/game/production.lua, `policies.unlock_when_made`),
-- on the game's own prototypes and statistics: the setting exists and is off to start with, a force that has made nothing is refused a recipe whose machine it has
-- made none of, what it has crafted or built is used, and a force that has made every item gets the blueprint the researched force gets.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local messages = require("scripts.messages")
local options = require("scripts.core.options")
local policies = require("scripts.generator.parts.policies")
local placed = require("tests.support.placed")
local unlock = require("tests.support.unlock")

local WHEN_MADE = {policies = {unlock = policies.unlock_when_made(true)}}

-- The force with everything researched that has made nothing: its own force, whose statistics the other tests do not touch (the force of the player has
-- every blueprint they place built), with the statistics cleared on every surface.
---@return LuaForce
local function a_force_that_has_made_nothing()
  local force = game.forces["bpgen-made-test"] or game.create_force("bpgen-made-test")
  unlock.apply(force, unlock.STATES.everything)
  for _, surface in pairs(game.surfaces) do
    force.get_item_production_statistics(surface).clear()
    force.get_entity_build_count_statistics(surface).clear()
  end
  return force
end

-- Makes the force craft one of each of the items, on the first surface.
---@param force LuaForce
---@param names string[]
local function crafts(force, names)
  local statistics = force.get_item_production_statistics(game.surfaces[1])
  for _, name in ipairs(names) do
    statistics.set_input_count(name, 1)
  end
end

-- How many entities of the name the blueprint has.
---@param result bpgen.Generated
---@param name string
---@return integer
local function count(result, name)
  return placed.count(result, name)
end

describe("what counts as unlocked, when the force has to have made it", function()
  test("the setting of the player that asks for it exists, off to start with", function()
    local setting = settings.player_default[options.UNLOCK_SETTING]

    assert(setting ~= nil, "the game has no setting " .. options.UNLOCK_SETTING)
    assert(setting.value == false, "the setting is on to start with")
  end)

  test("a force that has made nothing is refused a recipe, naming the weakest machine it is made in, where the researched one gets the best", function()
    local force = a_force_that_has_made_nothing()

    local by_research = assert(generator.generate("electronic-circuit", 60, force))
    local by_making, message = generator.generate("electronic-circuit", 60, force, nil, WHEN_MADE)

    assert(count(by_research, "assembling-machine-3") > 0, "the force that has researched everything has no assembling machine 3")
    assert(by_making == nil, "a force that has made nothing is given a blueprint")
    assert(serpent.line(message) == serpent.line(messages.machine_locked("assembling-machine-1")), "the reason is " .. serpent.line(message, {comment = false}))
  end)

  test("a force that has made only the weakest machines gets them, where the researched one gets the best", function()
    local force = a_force_that_has_made_nothing()
    crafts(force, {"assembling-machine-1", "stone-furnace"})

    local result = assert(generator.generate("electronic-circuit", 60, force, nil, WHEN_MADE))

    assert(count(result, "assembling-machine-1") > 0, "no assembling machine 1")
    assert(count(result, "assembling-machine-3") == 0, "an assembling machine 3")
  end)

  test("what the force has crafted is used, and not the better machines it has only researched", function()
    local force = a_force_that_has_made_nothing()
    crafts(force, {"assembling-machine-2", "stone-furnace"})

    local result = assert(generator.generate("electronic-circuit", 60, force, nil, WHEN_MADE))

    assert(count(result, "assembling-machine-2") > 0, "no assembling machine 2")
    assert(count(result, "assembling-machine-3") == 0, "an assembling machine 3")
    assert(count(result, "assembling-machine-1") == 0, "an assembling machine 1, the weakest, though the force has made a better one")
  end)

  test("what the force has built is used as well, though it has not crafted the item", function()
    local force = a_force_that_has_made_nothing()
    crafts(force, {"stone-furnace"})
    force.get_entity_build_count_statistics(game.surfaces[1]).set_input_count("assembling-machine-3", 1)

    local result = assert(generator.generate("electronic-circuit", 60, force, nil, WHEN_MADE))

    assert(count(result, "assembling-machine-3") > 0, "no assembling machine 3, which the force has built")
  end)

  test("a force that has made every item gets the blueprint that the force that has researched everything gets", function()
    local force = a_force_that_has_made_nothing()
    local names = {}
    for name in pairs(prototypes.item) do
      names[#names + 1] = name
    end
    crafts(force, names)

    local by_research = assert(generator.generate("electronic-circuit", 60, force))
    local by_making = assert(generator.generate("electronic-circuit", 60, force, nil, WHEN_MADE))

    assert(serpent.block(by_research.entities) == serpent.block(by_making.entities), "the blueprint made of what has been made is another")
  end)

  test("the blueprint of a force that has made only the weakest machines is sound", function()
    local force = a_force_that_has_made_nothing()
    crafts(force, {"assembling-machine-1", "stone-furnace"})
    async(3600)

    local result = assert(generator.generate("electronic-circuit", 60, force, nil, WHEN_MADE))

    placed.assert_sound(result)
  end)
end)
