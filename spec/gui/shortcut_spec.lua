-- spec/gui/shortcut_spec.lua
-- Whether the shortcut that opens the window is available to a player (scripts/gui/shortcut.lua): it is once the player's force can build the weakest part of
-- each kind that every blueprint is built of, by the rule of the player's mod settings, and asked again every second, when a player comes in and when they change
-- the setting. On the stand-in game, with a stand-in for a player that keeps whether the shortcut is available.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local options = require("scripts.core.options")
local shortcut = require("scripts.gui.shortcut")

local a_recipe, a_machine, amount_of, fake_force = builders.a_recipe, builders.a_machine, builders.amount_of, builders.fake_force

-- A player of a force, with the shortcut available to start with, as the game gives it, and the value of the setting that asks for what is made.
local function player_of(force, unlock_by_making)
  local player = {index = 1, force = force, available = true, sets = 0, unlock_by_making = unlock_by_making == true}
  function player.is_shortcut_available() return player.available end
  function player.set_shortcut_available(_, available)
    player.available, player.sets = available, player.sets + 1
  end
  return player
end

describe("the shortcut", function()
  local players

  before_each(function()
    _G.prototypes = builders.fake_prototypes{
      machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
      recipes = {["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}},
    }
    players = {}
    _G.game = {
      surfaces = {nauvis = {}}, connected_players = players,
      get_player = function(index) return players[index] end,
    }
    _G.settings = {get_player_settings = function(player)
      return {[options.UNLOCK_SETTING] = {value = player.unlock_by_making}}
    end}
  end)

  after_each(function()
    _G.game = nil
    _G.settings = nil
  end)

  it("is available to a player whose force can build the basic parts", function()
    local player = player_of(fake_force{})

    shortcut.refresh(player)

    assert.is_true(player.available)
  end)

  it("is made unavailable while a basic part is not researched, and available again once it is", function()
    local player = player_of(fake_force{locked = {"inserter"}})
    shortcut.refresh(player)
    assert.is_false(player.available)

    player.force = fake_force{}
    shortcut.refresh(player)

    assert.is_true(player.available)
  end)

  it("names what is missing, by the player's setting: what has not been made, with the setting on", function()
    local by_research = player_of(fake_force{made = {}}, false)
    local by_making = player_of(fake_force{made = {items = {"transport-belt"}}}, true)

    assert.are.same({}, shortcut.missing_for(by_research))
    assert.are.same({"inserter", "small-electric-pole"}, shortcut.missing_for(by_making))
  end)

  it("is set only when it changes, which the game would otherwise be told every second", function()
    local player = player_of(fake_force{})

    shortcut.refresh(player)
    shortcut.refresh(player)

    assert.are.equal(0, player.sets)
  end)

  it("is looked at every second for each player in the game", function()
    players[1] = player_of(fake_force{})
    players[2] = player_of(fake_force{locked = {"small-electric-pole"}})

    shortcut.on_second()

    assert.are.same({true, false}, {players[1].available, players[2].available})
  end)

  it("is looked at for a player who comes in, and for one who changes the setting, and not for another setting", function()
    players[1] = player_of(fake_force{made = {}}, false)
    shortcut.on_player({player_index = 1})
    assert.is_true(players[1].available)

    players[1].unlock_by_making = true
    shortcut.on_setting_changed({setting = "some-other-setting", player_index = 1})
    assert.is_true(players[1].available)
    shortcut.on_setting_changed({setting = options.UNLOCK_SETTING, player_index = 1})
    assert.is_false(players[1].available)
  end)

  it("is left as it is for a setting of the whole game, which names no player", function()
    players[1] = player_of(fake_force{made = {}}, true)

    assert.has_no.errors(function() shortcut.on_setting_changed({setting = options.UNLOCK_SETTING}) end)
    assert.is_true(players[1].available)
  end)
end)
