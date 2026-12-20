-- spec/generator/kinds/centrifuges_beacons_spec.lua
-- Uranium processing once the force has the beacon and a speed module (scripts/generator/kinds/centrifuges.lua), in the stand-in game of
-- spec/support/uranium_game.lua: the ore machines have a beacon between the two machines of each pair of them, when they are more than three without
-- beacons and fewer with them, and the pairs of the Kovarex process have one between a pair and the next.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local uranium_game = require("spec.support.uranium_game")
local validator = require("spec.support.blueprint_validator")

local fake_force, count_named = builders.fake_force, builders.count_named

local PROCESSING, KOVAREX = "uranium-processing", "kovarex-enrichment-process"

-- How many machines are set to the recipe.
local function set_to(result, recipe)
  local count = 0
  for _, entity in ipairs(result.entities) do
    count = count + (entity.name == "centrifuge" and entity.recipe == recipe and 1 or 0)
  end
  return count
end

-- The catalog of the validator with the beacon.
local function catalog()
  local entries = uranium_game.catalog()
  entries["beacon"] = {kind = "machine", width = 3, height = 3, needs_power = true}
  return entries
end

describe("generator", function()
  -- The tier 3 modules: two productivity modules make a centrifuge 0.7 of the speed (+20 % of what a craft makes), and a beacon of two speed modules adds
  -- 150 % of the speed without modules: 2.2 with the beacon, a machine making 0.0924 uranium-235 a minute against 0.0294.
  local function game(changes)
    _G.prototypes = uranium_game.prototypes(builders.merged({module_tiers = 3, beacon = true}, changes))
  end

  local without_beacons = {locked = {"beacon"}}

  describe("uranium processing with beacons", function()
    local function built(rate, changes, researched)
      game(changes)
      local result = generator.generate(PROCESSING, rate, fake_force(researched))
      assert.is_not_nil(result)
      return result
    end

    it("builds 2 machines with a beacon between them for the 0.17 a minute that 6 make without one", function()
      local with, without = built(0.17), built(0.17, nil, without_beacons)

      assert.are.same({2, 1}, {set_to(with, PROCESSING), count_named(with.entities, "beacon")})
      assert.are.same({6, 0}, {set_to(without, PROCESSING), count_named(without.entities, "beacon")})
    end)

    it("fills the two slots of the beacon with the speed module", function()
      local beacon = builders.entities_named(built(0.17).entities, "beacon")[1]

      assert.are.same({{id = {name = "speed-module-3"}, items = {in_inventory = {
        {inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1},
      }}}}, beacon.items)
    end)

    it("builds no beacon for three machines or fewer without them: 3 for 0.08", function()
      local result = built(0.08)

      assert.are.same({3, 0}, {set_to(result, PROCESSING), count_named(result.entities, "beacon")})
    end)

    it("builds none when the force has not researched the beacon", function()
      assert.are.equal(0, count_named(built(0.17, nil, without_beacons).entities, "beacon"))
    end)

    it("builds none in a game that has no beacon: the same blueprint as with one the force has not researched", function()
      local locked = built(0.17, nil, without_beacons)
      game({beacon = false})
      local absent = generator.generate(PROCESSING, 0.17, fake_force{})

      assert.are.same(locked.entities, absent.entities)
    end)

    it("lists the beacons in the description, after the machines", function()
      assert.are.equal("uranium-235: 0.18 per minute from 2 x centrifuge, 1 x beacon", built(0.17).description)
    end)

    it("takes no more than the belts give at most, with or without beacons: 25 machines of 35 ore a minute, 0.73", function()
      game()

      assert.are.same({"blueprint-generation.max-rate", "0.73"}, generator.max_rate_message(PROCESSING, fake_force{}))
    end)

    it("makes the same blueprint it did without beacons for a rate that needs three machines", function()
      local with, without = built(0.08), built(0.08, nil, without_beacons)

      assert.are.same(without.entities, with.entities)
    end)

    for _, rate in ipairs({0.1, 0.17, 0.3, 0.5, 0.7}) do
      it("passes the validator at " .. rate .. ": every beacon, machine and inserter is powered, and no lamp or label stands on a beacon", function()
        assert.are.same({}, validator.validate(built(rate).entities, catalog()))
      end)
    end
  end)

  describe("uranium processing with beacons and the Kovarex process", function()
    local function built(rate, changes, researched)
      game(builders.merged({kovarex = true}, changes))
      local result = generator.generate(PROCESSING, rate, fake_force(researched))
      assert.is_not_nil(result)
      return result
    end

    -- 20 a minute take 12 ore machines and 12 pairs without beacons (24 machines of the Kovarex process, each of a pair 1.7096 a minute a pair), and with
    -- them 4 ore machines (two beacons) and 6 pairs (the 4 between them boosted, and the first and the last plain: 5 beacons).
    it("builds fewer ore machines and fewer pairs with beacons: 4 and 6 pairs for 20 a minute, against 12 and 12", function()
      local with, without = built(20), built(20, nil, without_beacons)

      assert.are.same({4, 12, 7}, {set_to(with, PROCESSING), set_to(with, KOVAREX), count_named(with.entities, "beacon")})
      assert.are.same({12, 24, 0}, {set_to(without, PROCESSING), set_to(without, KOVAREX), count_named(without.entities, "beacon")})
    end)

    it("makes what it says: 21.34 a minute, the ore machines giving 2 x 5.335 + 2 x 5.335", function()
      assert.are.equal("uranium-235: 21.34 per minute from 4 x centrifuge, 12 x centrifuge (kovarex-enrichment-process), 7 x beacon", built(20).description)
    end)

    it("builds no beacon for the pairs when they would not take fewer, nor for ore machines that are three or fewer: 5 a minute", function()
      local result = built(5)

      assert.are.same({3, 6, 0}, {set_to(result, PROCESSING), set_to(result, KOVAREX), count_named(result.entities, "beacon")})
    end)

    it("builds beacons for the ore machines alone when the pairs would not take fewer: 12 a minute, 3 ore machines and 4 pairs", function()
      local result = built(12)

      -- the 3 ore machines (a beacon between two of them) and 4 pairs (3 beacons: the middle two pairs run at the boosted speed)
      assert.are.same({3, 8, 4}, {set_to(result, PROCESSING), set_to(result, KOVAREX), count_named(result.entities, "beacon")})
    end)

    it("builds the blueprint it did without the beacon research for a force that has not researched it", function()
      local locked = built(20, nil, without_beacons)
      game({kovarex = true, beacon = false})
      local absent = generator.generate(PROCESSING, 20, fake_force{})

      assert.are.same(locked.entities, absent.entities)
    end)

    for _, rate in ipairs({1, 5, 10, 12, 20, 30, 40}) do
      it("passes the validator at " .. rate .. ": every beacon, machine and inserter is powered, the wires reach, and no lamp or label stands on a beacon", function()
        assert.are.same({}, validator.validate(built(rate).entities, catalog()))
      end)
    end
  end)
end)
