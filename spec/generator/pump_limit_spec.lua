-- spec/generator/pump_limit_spec.lua
-- The most a blueprint makes with the fluids its pumps bring in (scripts/generator/pump_limit.lua), in each kind of blueprint that
-- takes a fluid, with the stand-in game of spec/support/oil_game.lua and a pump that moves less than the blueprint could take.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local oil_game = require("spec.support.oil_game")

-- What the small pump moves a tick, and so a minute: more than the water that one refinery of advanced oil processing and the plants that crack
-- its oils take (a part of the blueprints below makes its petroleum gas that way), and less than the blueprints could take.
local SPEED, FLOW = 1.5, 5400

describe("the most a blueprint makes with the fluids its pumps bring in", function()
  local function game(speed)
    return oil_game.the_cracking_game{pumping_speed = speed}
  end

  -- The most the line under the rate field names, as a number.
  local function most_of(name, force)
    local message = generator.max_rate_message(name, force)
    assert.are.equal("blueprint-generation.max-rate", message[1])
    return tonumber(message[2])
  end

  -- One recipe for each kind of blueprint that takes a fluid.
  local CASES = {
    {kind = "a row of refineries", recipe = "basic-oil-processing"},
    {kind = "plants", recipe = "sulfur"},
    {kind = "a chain", recipe = "sulfuric-acid"},
    {kind = "a chain with a chain in it", recipe = "battery"},
    {kind = "belts with a part that makes a fluid", recipe = "gas-flask"},
    {kind = "belts that take water from a pump", recipe = "water-barrel"},
    {kind = "oil that is cracked", recipe = "advanced-oil-processing"},
  }

  for _, case in ipairs(CASES) do
    it("is held below what it makes otherwise, for " .. case.kind, function()
      local force = builders.fake_force{}
      _G.prototypes = game(100)
      local ample = most_of(case.recipe, force)
      _G.prototypes = game(SPEED)

      assert.is_true(most_of(case.recipe, force) < ample)
    end)

    it("is built taking no more of a fluid than the pump moves, for " .. case.kind, function()
      local force = builders.fake_force{}
      _G.prototypes = game(SPEED)

      local result = generator.generate(case.recipe, most_of(case.recipe, force), force)

      local taken, fluids = oil_game.taken(result), 0
      for _, name in ipairs({"crude-oil", "water"}) do
        if taken[name] then
          fluids = fluids + 1
          assert.is_true(tonumber(taken[name]) <= FLOW, name .. " " .. taken[name])
        end
      end
      assert.is_true(fluids > 0)
    end)

    it("refuses a rate above it, naming it, for " .. case.kind, function()
      local force = builders.fake_force{}
      _G.prototypes = game(SPEED)
      local most = generator.max_rate_message(case.recipe, force)

      local result, message = generator.generate(case.recipe, tonumber(most[2]) + 0.01, force)

      assert.are.same({nil, {"blueprint-generation.error-rate-over-pump", most[2]}}, {result, message})
    end)
  end

  it("is the rate at which the machines take just what the pump moves", function()
    _G.prototypes = game(2) -- 7,200 a minute: the crude oil of 6 refineries, which make 540 petroleum gas each

    assert.are.same({"blueprint-generation.max-rate", "3240"}, generator.max_rate_message("basic-oil-processing"))
  end)

  it("leaves alone the refusal of a rate above the most when no pump holds the blueprint below it", function()
    _G.prototypes = game(100)

    local _, message = generator.generate("basic-oil-processing", 100000)

    assert.are.equal("blueprint-generation.error-rate-too-high", message[1])
  end)

  it("stops when the game does not say what its pump moves", function()
    _G.prototypes = game(false)

    assert.has_error(function() generator.max_rate_message("basic-oil-processing") end)
  end)
end)
