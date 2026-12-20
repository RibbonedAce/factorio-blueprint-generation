-- spec/generator/kinds/oil_beacons_spec.lua
-- The oil blueprints with beacons: the refineries, the plants that crack the oils, the plants of solid fuel, plastic, sulfur and explosives, the machines that make
-- their fluid, and the plants of the chain that makes sulfuric acid, each with a beacon between the two machines of each pair when the force has the beacon and
-- the column needs more than three machines without. The stand-in game is spec/support/oil_game.lua's, with module slots in the refineries and the plants.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local oil_game = require("spec.support.oil_game")
local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")

local a_machine, fake_force = builders.a_machine, builders.fake_force

local function machines()
  return {
    ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3, module_slots = 2},
    ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, fluid_input = true, module_slots = 2},
    ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = oil_game.REFINERY_BOXES, module_slots = 3},
    ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = oil_game.PLANT_BOXES, module_slots = 3},
    boiler = oil_game.BOILER,
  }
end

-- The catalog of the validator, with the beacon for every system of the oils.
local function catalog()
  local entries = oil_game.systems_catalog()
  entries.beacon = {kind = "machine", width = 3, height = 3, needs_power = true}
  for system = 1, 8 do
    entries["beacon@" .. system] = entries.beacon
  end
  return entries
end

-- The blueprint of a recipe at a rate, in a game with the beacon or without it.
local function build(recipe, rate, with_beacon, product)
  _G.prototypes = oil_game.the_cracking_game{module_tiers = 3, beacon = with_beacon, machines = machines()}
  local result = generator.generate(recipe, rate, fake_force{}, product)
  assert.is_truthy(result, recipe .. " at " .. rate .. " is refused")
  return result
end

local function count(result, name)
  return builders.count_named(result.entities, name)
end

-- What the validator finds wrong with the blueprint: powered, wired and piped.
local function problems_of(result)
  return validator.validate(oil_game.named_by_system(result.entities), catalog())
end

describe("generator", function()
  describe("oil blueprints with beacons", function()
    it("takes fewer refineries for the gas of basic oil processing, with a beacon between the two machines of each pair", function()
      local with, without = build("basic-oil-processing", 6000, true), build("basic-oil-processing", 6000, false)

      assert.are.same({4, 2, 5, 0}, {count(with, "oil-refinery"), count(with, "beacon"), count(without, "oil-refinery"), count(without, "beacon")})
      assert.are.same({}, problems_of(with))
    end)

    it("takes fewer refineries and plants for solid fuel, with beacons beside the refineries, the plants that crack and the plants of the fuel", function()
      local with, without = build("solid-fuel-from-petroleum-gas", 400, true), build("solid-fuel-from-petroleum-gas", 400, false)

      assert.is_true(count(with, "oil-refinery") < count(without, "oil-refinery"))
      assert.is_true(count(with, "chemical-plant") < count(without, "chemical-plant"))
      assert.is_true(count(with, "beacon") >= 3)
      assert.are.same({}, problems_of(with))
    end)

    it("builds the plants of plastic, which take an item too, with beacons", function()
      local with, without = build("plastic-bar", 400, true), build("plastic-bar", 400, false)

      assert.is_true(count(with, "chemical-plant") < count(without, "chemical-plant"))
      assert.is_true(count(with, "beacon") >= 1)
      assert.are.same({}, problems_of(with))
    end)

    it("builds the plants of sulfur, which take two fluids, with beacons", function()
      local with, without = build("sulfur", 300, true), build("sulfur", 300, false)

      assert.is_true(count(with, "chemical-plant") < count(without, "chemical-plant"))
      assert.is_true(count(with, "beacon") >= 1)
      assert.are.same({}, problems_of(with))
    end)

    it("builds the final plants of explosives, which take two items and water, with beacons", function()
      local with, without = build("explosives", 400, true), build("explosives", 400, false)

      assert.is_true(count(with, "chemical-plant") <= count(without, "chemical-plant"))
      assert.is_true(count(with, "beacon") >= 1)
      assert.are.same({}, problems_of(with))
    end)

    it("builds the chain of the sulfuric acid, whose plants take two items and water, with beacons", function()
      local with = build("sulfuric-acid", 2000, true)

      assert.is_true(count(with, "beacon") >= 1)
      assert.are.same({}, problems_of(with))
    end)

    it("builds the battery, whose parts are chains of plants, with beacons", function()
      local with = build("battery", 150, true)

      assert.is_true(count(with, "beacon") >= 1)
      assert.are.same({}, problems_of(with))
    end)

    it("builds the same blueprint as before for a game that has no beacon", function()
      local result = build("solid-fuel-from-petroleum-gas", 400, false)

      assert.are.equal(0, count(result, "beacon"))
      assert.are.same({}, problems_of(result))
    end)

    it("names the beacons in the description of the blueprint", function()
      local with = build("solid-fuel-from-petroleum-gas", 400, true)

      assert.is_truthy(with.description:find("beacon", 1, true))
    end)
  end)
end)
