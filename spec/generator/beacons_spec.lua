-- spec/generator/beacons_spec.lua
-- The beacons a blueprint has once the force has researched them: between the two machines of each pair of a column of more than three machines,
-- with the best speed module in both slots (scripts/generator.lua, scripts/generator/module_data.lua and scripts/planner/beacons.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")

local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local amount_of = builders.amount_of
local fake_force = builders.fake_force
local count_named = builders.count_named
local entities_named = builders.entities_named

describe("generator", function()
  describe("beacons, which the blueprint has once the force has researched them", function()
    -- An assembling machine 2 (speed 0.75, two slots) makes 90 pipes a minute without modules and 126 with two speed modules of +20 %. A beacon
    -- with two of them adds 1.5 x 0.4 = +60 % of the speed of the machine without modules to each machine of a pair: 180 a minute. The fast
    -- inserters (144 a minute) take a machine of 126 with one inserter on each side and one of 180 with two. A lane carries 450 a minute.
    local recipes = {
      ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting", productivity = true},
      ["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}},
    }
    local function game(changes)
      _G.prototypes = builders.fake_prototypes(builders.merged({
        module_tiers = 1, beacon = true,
        machines = {
          ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
          ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, module_slots = 2},
        },
        recipes = recipes,
      }, changes))
    end
    local without_beacons = {locked = {"beacon"}}

    local function generate(rate, researched)
      local result, message = generator.generate("pipe", rate, fake_force(researched))
      assert.is_nil(message)
      return result
    end

    local function assemblers(result)
      return count_named(result.entities, "assembling-machine-2")
    end

    -- 700 pipes a minute take 6 machines without beacons (5.56 machines' worth at 126 a minute) and 4 with them, in two pairs (3.89 at 180).
    it("builds fewer machines for a column of more than three, with the beacons between them", function()
      game()

      assert.are.same({6, 4}, {assemblers(generate(700, without_beacons)), assemblers(generate(700))})
    end)

    it("puts a beacon between the two machines of each pair", function()
      game()

      assert.are.equal(2, count_named(generate(700).entities, "beacon"))
    end)

    -- 450 pipes a minute take 4 machines without beacons (3.57) and 3 with them (2.5 machines' worth at 180 a minute, which two machines and a
    -- third at 126 a minute make: 486).
    it("puts no beacon after the last machine of an odd number", function()
      game()

      local result = generate(450)

      assert.are.same({3, 1}, {assemblers(result), count_named(result.entities, "beacon")})
    end)

    it("fills both slots of every beacon with the speed module", function()
      game()

      local beacon = entities_named(generate(700).entities, "beacon")[1]

      assert.are.same({{id = {name = "speed-module"}, items = {in_inventory = {
        {inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1},
      }}}}, beacon.items)
    end)

    it("builds no beacons for a column of three machines or fewer", function()
      game()

      local result = generate(300) -- three machines at 126 a minute

      assert.are.same({3, 0}, {assemblers(result), count_named(result.entities, "beacon")})
    end)

    it("builds no beacons when they would take no fewer machines", function()
      game()

      local result = generate(500) -- 4 machines at 126 a minute, and 4 at 180 (2.78 machines' worth, the third alone making 126)

      assert.are.same({4, 0}, {assemblers(result), count_named(result.entities, "beacon")})
    end)

    it("builds no beacons when the force has not researched them", function()
      game()

      assert.are.equal(0, count_named(generate(700, without_beacons).entities, "beacon"))
    end)

    it("builds no beacons without a force", function()
      game()

      local result = generator.generate("pipe", 100, nil)

      assert.are.equal(0, count_named(result.entities, "beacon"))
    end)

    it("builds the blueprint it did when the game has no beacon", function()
      game()
      local locked = generate(700, without_beacons)
      game{beacon = false}

      local absent = generate(700)

      assert.are.same(locked.entities, absent.entities)
    end)

    it("asks for the same modules in every machine, beacons or not", function()
      game()

      local machine = entities_named(generate(700).entities, "assembling-machine-2")[1]

      assert.are.same({{id = {name = "speed-module"}, items = {in_inventory = {
        {inventory = "crafter_modules", stack = 0}, {inventory = "crafter_modules", stack = 1},
      }}}}, machine.items)
    end)

    it("builds a blueprint with beacons that passes the validator", function()
      game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-2"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generate(700)

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)
  end)
end)
