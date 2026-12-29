-- tests/smoke_test.lua
-- The test of the setup of Factorio Test (see "Tests in the game" in DEVELOPMENT.md): the mod loads in a real game and the generator reads that
-- game's prototypes, and the mod setting that asks for the log of a blueprint exists there. It shows that the command, the mod and the game work together; the
-- checks of the generator are the specs run by busted.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local options = require("scripts.core.options")

describe("the mod in a real game", function()
  test("has the mod setting of the player that asks for the log after a blueprint is made, on to start with", function()
    local setting = settings.player_default[options.LOG_SETTING]

    assert(setting ~= nil, "the game has no setting " .. options.LOG_SETTING)
    assert(setting.value == true, "the setting is off to start with")
  end)

  test("generates a blueprint from the game's own prototypes", function()
    local result, message = generator.generate("iron-plate", 30, game.forces.player)

    assert(result, "no blueprint: " .. serpent.line(message))
    assert(#result.entities > 0, "the blueprint has no entities")
  end)
end)
