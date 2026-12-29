-- spec/generator/beacons_spec.lua
-- The beacons a blueprint has once the force has researched them: between the two machines of each pair of a column of more than three machines,
-- with the best speed module in both slots (scripts/generator.lua, scripts/generator/game/module_data.lua and scripts/planner/beacons.lua).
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

  describe("beacons that are for the energy, when the player ranks energy before speed", function()
    -- An assembling machine 2 (speed 0.75, two slots) makes 90 pipes a minute. With the efficiency modules of tier 1 in both slots (-30 % each) it uses 0.4 of
    -- its energy. A beacon of two of them, with the effectivity 1.5, takes 90 % more from each machine of a pair, which the game does not let go under 0.2:
    -- 0.2 of its energy. The beacon itself uses 8,000 (joules a tick). So a pair of machines that use `energy_usage` each saves 2 x 0.2 x `energy_usage`.
    local recipes = {
      ["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}},
      ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"},
    }
    local energy_first = require("scripts.generator.parts.policies").module_ranking({"energy", "speed", "productivity", "pollution"})

    local function game(energy_usage)
      _G.prototypes = builders.fake_prototypes{
        module_tiers = 1, beacon = true,
        machines = {
          ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
          ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, module_slots = 2, energy_usage = energy_usage},
        },
        recipes = recipes,
      }
    end

    local function generate(rate, policy)
      local result, message = generator.generate("pipe", rate, fake_force{}, nil, policy and {policies = {module = policy}} or nil)
      assert.is_nil(message)
      return result
    end

    -- 700 pipes a minute take 8 machines of 90 a minute, which efficiency modules do not speed up.
    it("builds beacons of efficiency modules, and the machines it needs without them, when the pair saves more energy than the beacon uses", function()
      game(30000) -- 0.4 x 30,000 = 12,000 saved by a pair, against 8,000 used by the beacon

      local result = generate(700, energy_first)

      assert.are.same({8, 4}, {count_named(result.entities, "assembling-machine-2"), count_named(result.entities, "beacon")})
    end)

    it("fills the beacons and the machines with the efficiency module", function()
      game(30000)

      local result = generate(700, energy_first)

      local beacon, machine = entities_named(result.entities, "beacon")[1], entities_named(result.entities, "assembling-machine-2")[1]
      assert.are.same({{id = {name = "efficiency-module"}, items = {in_inventory = {
        {inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1},
      }}}}, beacon.items)
      assert.are.same({{id = {name = "efficiency-module"}, items = {in_inventory = {
        {inventory = "crafter_modules", stack = 0}, {inventory = "crafter_modules", stack = 1},
      }}}}, machine.items)
    end)

    it("builds no beacons when the pair saves less energy than the beacon uses", function()
      game(10000) -- 0.4 x 10,000 = 4,000 saved by a pair, against 8,000

      local result = generate(700, energy_first)

      assert.are.same({8, 0}, {count_named(result.entities, "assembling-machine-2"), count_named(result.entities, "beacon")})
    end)

    it("builds no beacons for a column of three machines or fewer, which have none whatever they save", function()
      game(30000)

      local result = generate(250, energy_first) -- 3 machines

      assert.are.same({3, 0}, {count_named(result.entities, "assembling-machine-2"), count_named(result.entities, "beacon")})
    end)

    -- A machine with productivity modules of tier 1 (+40 % energy each) uses 1.8 of its energy; the beacon takes 90 % of it away, to 0.9, which a pair saves
    -- 2 x 0.9 x `energy_usage` by.
    local productivity_then_energy = require("scripts.generator.parts.policies").module_ranking({"productivity", "energy", "speed", "pollution"})

    local function gear_wheels(energy_usage)
      recipes["iron-gear-wheel"] = a_recipe{
        energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}, productivity = true,
      }
      game(energy_usage)
      local result, message = generator.generate("iron-gear-wheel", 700, fake_force{}, nil, {policies = {module = productivity_then_energy}})
      assert.is_nil(message)
      return result
    end

    it("builds beacons of efficiency modules for machines that hold productivity modules, which use more energy for them to take away", function()
      local result = gear_wheels(6000) -- 1.8 x 6,000 = 10,800 saved by a pair, against 8,000

      local machines = entities_named(result.entities, "assembling-machine-2")
      assert.is_true(#machines > 3)
      assert.are.equal(math.floor(#machines / 2), count_named(result.entities, "beacon"))
      assert.are.equal("productivity-module", machines[1].items[1].id.name)
      assert.are.equal("efficiency-module", entities_named(result.entities, "beacon")[1].items[1].id.name)
    end)

    it("builds none for them when the pair saves less than the beacon uses", function()
      local result = gear_wheels(4000) -- 1.8 x 4,000 = 7,200 saved by a pair, against 8,000

      assert.are.equal(0, count_named(result.entities, "beacon"))
    end)

    it("builds the beacons of speed modules, which take fewer machines, by default", function()
      game(30000)

      local result = generate(700)

      assert.are.equal("speed-module", entities_named(result.entities, "beacon")[1].items[1].id.name)
    end)

    it("builds a blueprint with beacons of efficiency modules that passes the validator", function()
      game(30000)
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-2"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generate(700, energy_first)

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)
  end)
end)
