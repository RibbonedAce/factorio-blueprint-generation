-- spec/generator/game_data_inserters_spec.lua
-- The inserters the force has researched, and its capacity bonus (scripts/generator/game_data.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local fake_force = builders.fake_force
local amount_of = builders.amount_of
local count_named = builders.count_named

describe("generator", function()
  describe("fast inserters, used for a side that one plain inserter cannot serve once the force has researched them", function()
    -- An assembler (speed 0.5, 3x3) makes 60 gears a minute and eats 120 plates: two plain inserters (100.8) would hold it
    -- back to about 50 gears, one fast inserter (144) does not. A furnace eats 18.75 ore a minute and keeps plain inserters.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

    local function gear_game(options)
      return fake_prototypes(builders.merged({
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }, options))
    end

    it("puts a fast inserter on each side of an assembler that moves more than a plain inserter does", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 60, fake_force{})

      assert.are.equal(2, count_named(result.entities, "fast-inserter")) -- one on each side of the one assembler
    end)

    it("keeps plain inserters for the furnaces, whose flow one plain inserter moves", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 60, fake_force{})

      assert.are.equal(14, count_named(result.entities, "inserter")) -- 7 furnaces, an inserter on each side
    end)

    it("gives a side at most two inserters, even when a machine eats more than two fast inserters move", function()
      local heavy_gear = a_recipe{energy = 0.5, ingredients = {amount_of(5, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}} -- 300 plates a minute
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = heavy_gear},
      }

      local result = generator.generate("iron-gear-wheel", 57, fake_force{}) -- one assembler at nearly full speed: 57.6 gears a minute

      -- two fast inserters on the input side (288 of the 300 a minute) and one on the output side
      assert.are.same({1, 3}, {count_named(result.entities, "assembling-machine-1"), count_named(result.entities, "fast-inserter")})
    end)

    it("needs fewer assemblers, since each runs at full speed", function()
      _G.prototypes = gear_game()

      local fast = generator.generate("iron-gear-wheel", 60, fake_force{})
      local plain = generator.generate("iron-gear-wheel", 60)

      assert.are.same({1, 2}, {count_named(fast.entities, "assembling-machine-1"), count_named(plain.entities, "assembling-machine-1")})
    end)

    it("builds a blueprint that passes the validator, with every machine fed, emptied and powered", function()
      _G.prototypes = gear_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("iron-gear-wheel", 60, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    local plain_only = {
      {label = "no force is given, so nothing is known to be researched", force = nil},
      {label = "the force has not researched the fast inserter", force = fake_force{locked = {"fast-inserter"}}},
      {label = "the force does not know the recipe of the fast inserter", force = fake_force{absent = {"fast-inserter"}}},
      {label = "the game has no fast inserter", force = fake_force{}, game = {missing_entities = {"fast-inserter"}}},
      {label = "the game does not say how fast the fast inserter swings", force = fake_force{}, game = {fast_inserter_rotation_speed = false}},
    }

    for _, case in ipairs(plain_only) do
      it("uses plain inserters only when " .. case.label, function()
        _G.prototypes = gear_game(case.game)

        local result = generator.generate("iron-gear-wheel", 60, case.force)

        assert.are.equal(0, count_named(result.entities, "fast-inserter"))
      end)
    end

    describe("copper cables, which an assembler makes at 120 a minute from 60 plates", function()
      -- One fast inserter moves the 120 cables of a machine. The last column's belt winds so that machines side by side fill a
      -- lane each, and each lane gets as many of them as fill it (3.75 machines' worth), so the product keeps both lanes; past
      -- what one belt takes (900 a minute), the column's product leaves on two belts.
      local copper_plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}, category = "smelting"}
      local cable = a_recipe{energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}

      local function cable_game()
        return fake_prototypes{
          furnace_speed = 1,
          machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
          recipes = {["copper-plate"] = copper_plate, ["copper-cable"] = cable},
        }
      end

      it("allows two full belts with fast inserters, which pair the machines on each", function()
        _G.prototypes = cable_game()

        assert.are.same({"blueprint-generation.max-rate", "1800"}, generator.max_rate_message("copper-cable", fake_force{}))
      end)

      it("builds one assembler more than the work takes when a lane cannot take what the odd one makes", function()
        _G.prototypes = cable_game()

        local result = generator.generate("copper-cable", 840, fake_force{}) -- 7 assemblers' worth, 3.5 a lane against 3.75

        assert.are.equal(8, count_named(result.entities, "assembling-machine-1"))
      end)

      it("allows two full lanes with plain inserters, which wind the belt with two inserters on a machine", function()
        _G.prototypes = cable_game()

        assert.are.same({"blueprint-generation.max-rate", "900"}, generator.max_rate_message("copper-cable"))
      end)

      it("builds a blueprint that passes the validator, with every machine fed, emptied and powered", function()
        _G.prototypes = cable_game()
        local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
        catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        local result = generator.generate("copper-cable", 500, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog))
      end)

      it("gives every assembler one fast inserter on each side", function()
        _G.prototypes = cable_game()

        local result = generator.generate("copper-cable", 500, fake_force{})

        assert.are.equal(2 * count_named(result.entities, "assembling-machine-1"), count_named(result.entities, "fast-inserter"))
      end)
    end)

    it("shows the maximum the same way when the fast inserter is not researched", function()
      _G.prototypes = gear_game()

      -- (the medium pole is locked as well: with it a step is built wide when the rate asks for more, which the
      -- message for no force, the original design, does not show)
      assert.are.same(generator.max_rate_message("iron-gear-wheel"), generator.max_rate_message("iron-gear-wheel", fake_force{locked = {"fast-inserter", "medium-electric-pole"}}))
    end)
  end)

  describe("bulk inserters, used for a side that one fast inserter cannot serve once the force has researched them", function()
    -- An assembler (speed 0.5, 3x3) makes 60 gears a minute from 300 plates: two fast inserters (288), or one bulk inserter
    -- whose hand holds 5 items (the item built in none, the bulk research 4: 315.8 a minute on basic belts).
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(5, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

    local function gear_game(options)
      return fake_prototypes(builders.merged({
        furnace_speed = 1, bulk_inserter = true,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }, options))
    end

    local function inserters_of(force, rate)
      local result = generator.generate("iron-gear-wheel", rate or 60, force)
      return {count_named(result.entities, "bulk-inserter"), count_named(result.entities, "fast-inserter")}
    end

    it("puts one bulk inserter where two fast ones would stand", function()
      _G.prototypes = gear_game()

      assert.are.same({1, 1}, inserters_of(fake_force{bulk_inserter_capacity_bonus = 4})) -- the gears, 60 a minute, keep a fast one
    end)

    it("uses two bulk inserters when the hand is too small for one", function()
      _G.prototypes = gear_game()

      assert.are.same({2, 1}, inserters_of(fake_force{bulk_inserter_capacity_bonus = 1})) -- 218.2 a minute each
    end)

    it("keeps fast inserters while the bulk inserter is locked", function()
      _G.prototypes = gear_game()

      local locked = fake_force{locked = {"bulk-inserter"}, bulk_inserter_capacity_bonus = 4}

      assert.are.same({0, 3}, inserters_of(locked, 57)) -- one assembler: two fast inserters move 288 of its 300 a minute
    end)

    it("does not count the other inserter capacity bonus for a bulk inserter", function()
      _G.prototypes = gear_game()

      local counts = inserters_of(fake_force{inserter_stack_size_bonus = 4, bulk_inserter_capacity_bonus = 0})

      assert.are.equal(0, counts[1]) -- a hand of one moves 144 a minute, less than the fast inserter's hand of five
    end)

    it("stops with a message when the force does not give its bulk inserter capacity bonus", function()
      _G.prototypes = gear_game()

      assert.has_error(function() inserters_of(fake_force{bulk_inserter_capacity_bonus = false}) end,
        "generator: the game does not give the bulk inserter capacity bonus of the force")
    end)

    it("stops with a message when the game does not say whether an inserter is a bulk one", function()
      _G.prototypes = gear_game{inserter_stacks = {["bulk-inserter"] = {bulk = "unsaid"}}}

      assert.has_error(function() inserters_of(fake_force{}) end,
        "generator: the game does not say whether bulk-inserter is a bulk inserter")
    end)
  end)

  describe("the inserter capacity bonus, once the force has researched it: an inserter then moves more than one item in a swing", function()
    -- A plain inserter swings in 1 / 0.014 = 71.4 ticks. With a hand of two items it also holds still for the second one: at a
    -- basic belt an item takes 8 ticks to come along (or to be carried clear), so it moves 2 items in 79.4 ticks, 90.6 a minute
    -- where a hand of one moves 50.4. An assembler (speed 0.5, 3x3) makes 60 gears a minute and eats 120 plates: two plain
    -- inserters (100.8) hold it back to 50.4 gears, two with the bonus (181.3) do not. `plain` has no fast inserter.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

    local function gear_game(options)
      return fake_prototypes(builders.merged({
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }, options))
    end

    local function plain(bonus)
      return fake_force{absent = {"fast-inserter"}, inserter_stack_size_bonus = bonus}
    end

    it("needs fewer assemblers, since plain inserters then run each machine at full speed", function()
      _G.prototypes = gear_game()

      local researched = generator.generate("iron-gear-wheel", 60, plain(1))
      local not_yet = generator.generate("iron-gear-wheel", 60, plain(0))

      -- one assembler at full speed: 2 x 90.6 plates moved of the 120 it eats; otherwise two that make 50.4 each
      assert.are.same({1, 2}, {count_named(researched.entities, "assembling-machine-1"), count_named(not_yet.entities, "assembling-machine-1")})
    end)

    it("counts whole items only: a bonus of less than one item changes nothing", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 60, plain(0.9))

      assert.are.equal(2, count_named(result.entities, "assembling-machine-1")) -- as without the research: 50.4 gears each
    end)

    it("counts the bonus built into the inserter even when no force is given", function()
      _G.prototypes = gear_game{inserter_stacks = {["inserter"] = {built_in = 1}}}

      local result = generator.generate("iron-gear-wheel", 60)

      assert.are.equal(1, count_named(result.entities, "assembling-machine-1")) -- the hand holds 2 items with nothing researched
    end)

    it("leaves the research out for an inserter whose prototype does not take it", function()
      _G.prototypes = gear_game{inserter_stacks = {["inserter"] = {takes_research = false}}}

      local result = generator.generate("iron-gear-wheel", 60, plain(1))

      assert.are.equal(2, count_named(result.entities, "assembling-machine-1")) -- 50.4 gears each, as if nothing were researched
    end)

    it("counts it for the belt's speed: a faster belt makes an inserter wait less, so it moves more", function()
      -- 186 plates make 1 gear a minute: a machine eats 186 plates, which two plain inserters move at 181.3 on a basic belt
      -- (a machine at 97.5%) and at 190.9 on a belt of twice the speed (4 ticks of waiting), which feeds it fully.
      local heavy = a_recipe{energy = 30, ingredients = {amount_of(186, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
      local function assemblers_at(belt_speed)
        _G.prototypes = gear_game{recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = heavy}, belt_speed = belt_speed}
        return count_named(generator.generate("iron-gear-wheel", 2, plain(1)).entities, "assembling-machine-1")
      end

      local assemblers = {basic = assemblers_at(0.03125), twice_as_fast = assemblers_at(0.0625)}

      assert.are.same({basic = 3, twice_as_fast = 2}, assemblers) -- 2 / 0.975 = 2.05 machines; 2 / 1
    end)

    describe("with the fast inserter researched too", function()
      it("puts a plain inserter on a side that one plain inserter then moves", function()
        _G.prototypes = gear_game()

        local result = generator.generate("iron-gear-wheel", 60, fake_force{inserter_stack_size_bonus = 1})

        -- the input side takes 120 plates, more than a plain inserter moves (90.6): one fast inserter (218.2); the output side's 60 gears
        -- need no fast one. Without the bonus both sides have one (50.4 is less than either).
        assert.are.equal(1, count_named(result.entities, "fast-inserter"))
      end)

      it("needs fewer fast inserters, since one moves what two did", function()
        local heavy_gear = a_recipe{energy = 0.5, ingredients = {amount_of(3, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}} -- 180 plates a minute
        _G.prototypes = gear_game{recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = heavy_gear}}

        local researched = generator.generate("iron-gear-wheel", 60, fake_force{inserter_stack_size_bonus = 1})
        local not_yet = generator.generate("iron-gear-wheel", 60, fake_force{})

        -- With the bonus one fast inserter (218.2) moves the 180 plates and a plain one (90.6) the 60 gears; without it two fast
        -- ones (144 each) move the plates and a fast one the gears, which a plain one (50.4) would not
        assert.are.same({1, 3}, {count_named(researched.entities, "fast-inserter"), count_named(not_yet.entities, "fast-inserter")})
      end)

      it("takes the stack size of the fast inserter from the game: one then moves what two did", function()
        local heavy_gear = a_recipe{energy = 0.5, ingredients = {amount_of(3, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
        _G.prototypes = gear_game{recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = heavy_gear}, inserter_stacks = {["fast-inserter"] = {built_in = 1}}}

        local result = generator.generate("iron-gear-wheel", 60, fake_force{})

        -- the plates, 180 a minute, take one fast inserter (218.2); the gears, 60, one too, since the plain inserter, with a hand of one, moves 50.4
        assert.are.equal(2, count_named(result.entities, "fast-inserter"))
      end)
    end)

    it("stops with a message when the game does not say the stack size bonus of an inserter", function()
      _G.prototypes = gear_game{inserter_stacks = {["inserter"] = {built_in = false}}}

      assert.has_error(function() generator.generate("iron-gear-wheel", 60, plain(1)) end,
        "generator: the game does not give the stack size bonus of inserter")
    end)

    it("stops with a message when the game does not say whether an inserter takes the research", function()
      _G.prototypes = gear_game{inserter_stacks = {["inserter"] = {takes_research = "unsaid"}}}

      assert.has_error(function() generator.generate("iron-gear-wheel", 60, plain(1)) end,
        "generator: the game does not say whether inserter takes the inserter capacity bonus")
    end)

    it("stops with a message when the force does not give its inserter capacity bonus", function()
      _G.prototypes = gear_game()

      assert.has_error(function() generator.generate("iron-gear-wheel", 60, plain(false)) end,
        "generator: the game does not give the inserter capacity bonus of the force")
    end)
  end)
end)
