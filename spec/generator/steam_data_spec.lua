-- spec/generator/steam_data_spec.lua
-- The boiler that makes the steam of coal liquefaction, as the game says (scripts/generator/steam_data.lua): how much steam it makes a minute, what
-- that takes of its fuel, the water it takes in, and whether it is the size and has the pipes that scripts/liquefaction.lua draws.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local oil_game = require("spec.support.oil_game")
local steam_data = require("scripts.generator.steam_data")

local a_machine, fake_force = builders.a_machine, builders.fake_force

-- A boiler of the base game's shape (3 x 2, burning coal) with the fields of `changes` instead.
local function boiler_with(changes)
  return a_machine(builders.merged({
    type = "boiler", crafting_speed = false, size = 3, height = 2, burns = {"chemical"}, energy_usage = 30000, target_temperature = 165,
    pipe_boxes = oil_game.BOILER_BOXES,
  }, changes))
end

-- The stand-in game with `boiler` as the game's boiler and `changes` merged in.
local function game_with(boiler, changes)
  _G.prototypes = oil_game.the_cracking_game(builders.merged({machines = {boiler = boiler}}, changes))
end

describe("steam data", function()
  it("reads the base game's boiler: 60 units of steam a second, 3600 a minute, for 27 coal a minute, 0.0075 for each", function()
    _G.prototypes = oil_game.the_cracking_game()

    local boiler = steam_data.read("steam", fake_force{})

    assert.are.same({machine = "boiler", fluid = "steam", water = "water", fuel = "coal", per_minute = 3600, fuel_per_unit = 0.0075, fits = true}, boiler)
  end)

  it("makes twice the steam for twice the energy, with the same fuel for each unit", function()
    game_with(boiler_with{energy_usage = 60000})

    local boiler = steam_data.read("steam", fake_force{})

    assert.are.same({7200, 0.0075}, {boiler.per_minute, boiler.fuel_per_unit})
  end)

  it("makes more steam from a hotter or colder target: the degrees it heats the water by count", function()
    game_with(boiler_with{target_temperature = 115}) -- 100 degrees, not 150

    local boiler = steam_data.read("steam", fake_force{})

    assert.are.same({5400, 0.005}, {boiler.per_minute, boiler.fuel_per_unit})
  end)

  it("takes the heat capacity of the steam, which a unit of it needs for each degree", function()
    game_with(boiler_with{}, {fluid_data = builders.merged(oil_game.FLUID_DATA, {steam = {heat_capacity = 400, default_temperature = 15}})})

    local boiler = steam_data.read("steam", fake_force{})

    assert.are.equal(1800, boiler.per_minute)
  end)

  it("says it does not fit when it is another size: a boiler of five tiles across, with its pipes at its own ends", function()
    local boxes = {
      {
        production_type = "input", filter = "water",
        connections = {{position = {x = -2, y = 0.5}, direction = defines.direction.west}, {position = {x = 2, y = 0.5}, direction = defines.direction.east}},
      },
      oil_game.BOILER_BOXES[2],
    }
    game_with(boiler_with{size = 5, pipe_boxes = boxes})

    assert.is_false(steam_data.read("steam", fake_force{}).fits)
  end)

  it("says it does not fit when its water goes in at one end only", function()
    local boxes = {
      {production_type = "input", filter = "water", position = {x = -1, y = 0.5}, direction = defines.direction.west},
      oil_game.BOILER_BOXES[2],
    }
    game_with(boiler_with{pipe_boxes = boxes})

    assert.is_false(steam_data.read("steam", fake_force{}).fits)
  end)

  it("says it does not fit when its second box is for another fluid than the steam", function()
    local boxes = {oil_game.BOILER_BOXES[1], {production_type = "output", filter = "water", position = {x = 0, y = -0.5}, direction = defines.direction.north}}
    game_with(boiler_with{pipe_boxes = boxes})

    assert.is_false(steam_data.read("steam", fake_force{}).fits)
  end)

  it("gives nothing but the message that something is missing when the game has no boiler", function()
    _G.prototypes = oil_game.the_cracking_game{missing_entities = {"boiler"}}

    local boiler, message = steam_data.read("steam", fake_force{})

    assert.are.same({nil, {"blueprint-generation.error-missing-prototype"}}, {boiler, message})
  end)

  it("gives the message that the fuel does not match when the boiler cannot burn what the config says", function()
    game_with(boiler_with{burns = {"nuclear"}})

    local boiler, message = steam_data.read("steam", fake_force{})

    assert.are.same({nil, {"blueprint-generation.error-fuel-mismatch", {"entity-name.boiler"}}}, {boiler, message})
  end)

  it("stops with a message when the game does not say what its first fluid box takes", function()
    local boxes = {
      {production_type = "input", position = {x = -1, y = 0.5}, direction = defines.direction.west}, oil_game.BOILER_BOXES[2],
    }
    game_with(boiler_with{pipe_boxes = boxes})

    assert.has_error(function() steam_data.read("steam", fake_force{}) end,
      "generator: the game does not give the fluid that the first fluid box of boiler takes")
  end)
end)
