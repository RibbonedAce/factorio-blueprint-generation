-- spec/generator/recipe_tree_spec.lua
-- The tree of recipes behind a product, and the recipe the player picks (scripts/generator/recipe_tree.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local config = require("scripts.config")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.generator_helpers")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local fake_force = builders.fake_force
local amount_of = builders.amount_of
local count_named = builders.count_named
local ready_message = helpers.ready_message
local distinct_names_of = helpers.distinct_names_of

describe("generator", function()
  describe("a recipe made from an item that is itself made, so the chain starts at the raw items", function()
    -- An assembler (speed 0.5, 3x3) crafts a gear in 0.5 s from 2 plates, so at full speed it makes
    -- 60 gears a minute and eats 120 plates. Its two input inserters move 100.8 plates a minute (50.4 each),
    -- so it really makes 50.4 gears from 100.8 plates. A furnace makes 18.75 plates a minute from 3.2 s.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
    local assembler = a_machine{crafting_speed = 0.5, size = 3}

    local function gear_game(overrides)
      return fake_prototypes(builders.merged({
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }, overrides))
    end

    it("builds the machines of every step, enough furnaces to feed the assemblers", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 50)

      assert.are.equal(1, count_named(result.entities, "assembling-machine-1")) -- 50 / 50.4
      assert.are.equal(6, count_named(result.entities, "stone-furnace")) -- 100.8 plates / 18.75 = 5.4
    end)

    it("sets the recipe of the assembling machines in a chain", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 50)

      local assembler
      for _, entity in ipairs(result.entities) do
        if entity.name == "assembling-machine-1" then
          assembler = entity
        end
      end
      assert.are.equal("iron-gear-wheel", assembler.recipe)
    end)

    describe("a recipe the config lists whose name is not the name of what it makes", function()
      before_each(function()
        config.recipes["pipe-from-plates"] = true
      end)

      after_each(function()
        config.recipes["pipe-from-plates"] = nil
      end)

      it("is set by its own name as the recipe of the machines", function()
        local pipe_recipe = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}
        _G.prototypes = gear_game{recipes = {["iron-plate"] = plate, ["pipe-from-plates"] = pipe_recipe}}

        local result = generator.generate("pipe-from-plates", 10)

        local assembler
        for _, entity in ipairs(result.entities) do
          if entity.name == "assembling-machine-1" then
            assembler = entity
          end
        end
        assert.are.equal("pipe-from-plates", assembler.recipe)
      end)
    end)

    it("builds one furnace for one gear a minute, since two plates are all it takes", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 1)

      assert.are.equal(1, count_named(result.entities, "stone-furnace"))
      assert.are.equal(1, count_named(result.entities, "assembling-machine-1"))
    end)

    it("puts the furnaces on the left of the assemblers", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 100)

      local last_furnace_x, first_assembler_x = -math.huge, math.huge
      for _, entity in ipairs(result.entities) do
        if entity.name == "stone-furnace" then
          last_furnace_x = math.max(last_furnace_x, entity.position.x)
        elseif entity.name == "assembling-machine-1" then
          first_assembler_x = math.min(first_assembler_x, entity.position.x)
        end
      end
      assert.is_true(last_furnace_x < first_assembler_x)
    end)

    it("builds with the buildings of both machines and the shared ones", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 50)

      assert.are.same(
        {"assembling-machine-1", "inserter", "small-electric-pole", "stone-furnace", "transport-belt"},
        distinct_names_of(result.entities))
    end)

    it("builds a blueprint that passes the validator, with every machine fed, emptied and powered", function()
      _G.prototypes = gear_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("iron-gear-wheel", 100)

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("describes the blueprint with the machines of each step, from the raw items to the product", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 100)

      assert.are.equal("iron-gear-wheel: 100.8 per minute from 11 x stone-furnace, 2 x assembling-machine-1", result.description)
    end)

    it("counts what the gears need of the ore and not what the furnaces could use", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 100)

      -- 100.8 gears need 201.6 plates and so 201.6 ore, although the 11 furnaces could make 206.25 plates. They work
      -- 201.6 x 3.2 / 60 = 10.752 furnaces' worth of the time, burning 1.35 coal a minute each: 14.5152.
      assert.are.same(ready_message("iron-gear-wheel", "100.8", {{"iron-ore", "201.6"}, {"coal", "14.52"}}), result.message)
    end)

    it("limits the rate by the one lane that carries the plates to the assemblers", function()
      _G.prototypes = gear_game()

      local result, error_message = generator.generate("iron-gear-wheel", 250)

      assert.is_nil(result)
      -- a lane carries 450 plates a minute, enough for 4.46 assemblers' worth of 100.8, which make 4.46 x 50.4 gears
      assert.are.same({"blueprint-generation.error-rate-too-high", "225"}, error_message)
    end)

    it("builds an assembler for the part of an assembler that the plate lane can still feed", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 225)

      assert.are.equal(5, count_named(result.entities, "assembling-machine-1")) -- the lane holds 4.46 assemblers' worth of plates
      assert.are.equal(24, count_named(result.entities, "stone-furnace")) -- 450 plates / 18.75; five assemblers at full speed would eat 504
    end)

    it("limits the rate by the belt speed of the plate lane when the belt is slower", function()
      _G.prototypes = gear_game{belt_speed = 0.015625} -- half the speed: a lane carries 225 plates a minute

      local result, error_message = generator.generate("iron-gear-wheel", 120)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "112.5"}, error_message) -- 225 plates / 100.8 = 2.23 assemblers' worth x 50.4
    end)

    it("makes a recipe in the machine of a later category when the config names no machine for its first", function()
      local plate_in_two_categories = a_recipe{
        energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")},
        categories = {"crushing", "smelting"},
      }
      _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = plate_in_two_categories}}

      local result = generator.generate("iron-plate", 50)

      assert.are.equal(3, count_named(result.entities, "stone-furnace")) -- 50 / 18.75 = 2.67, rounded up
    end)

    it("treats an ingredient as raw when only machines the config does not name make it", function()
      local crushing = a_recipe{energy = 1, ingredients = {amount_of(1, "asteroid-chunk")}, products = {amount_of(1, "iron-ore")}, category = "crushing"}
      _G.prototypes = gear_game{recipes = {["iron-plate"] = plate, ["ore-from-asteroids"] = crushing}}

      local result = generator.generate("iron-plate", 50)

      assert.are.equal(3, count_named(result.entities, "stone-furnace"))
    end)
  end)

  describe("a recipe with two made ingredients, so the blueprint is a tree of blocks", function()
    -- A furnace makes 18.75 plates a minute (speed 1, 3.2 s). An assembler (speed 0.5, 3x3) crafts every 1 s:
    -- cables, 1 plate to 2 cables, with one input and two output inserters, make 100.8 cables a minute from
    -- 50.4 plates; circuits, 1 plate and 3 cables to 1 circuit, with two input inserters moving 100.8 items,
    -- make 25.2 circuits a minute. A lane carries 450 cables, so at most 150 circuits a minute.
    local iron_plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local copper_plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}, category = "smelting"}
    local cable = a_recipe{energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}
    local circuit = a_recipe{
      energy = 0.5, ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
      products = {amount_of(1, "electronic-circuit")},
    }

    local function circuit_game(recipes)
      return fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = recipes or {
          ["iron-plate"] = iron_plate, ["copper-plate"] = copper_plate,
          ["copper-cable"] = cable, ["electronic-circuit"] = circuit,
        },
      }
    end

    it("builds the machines of every step, furnaces for both plates and assemblers for the cables and the circuits", function()
      _G.prototypes = circuit_game()

      local result = generator.generate("electronic-circuit", 50)

      assert.are.equal(7, count_named(result.entities, "stone-furnace")) -- 50 plates / 18.75 = 2.67, and 75 plates for the cables / 18.75 = 4
      assert.are.equal(4, count_named(result.entities, "assembling-machine-1")) -- 150 cables / 100.8 = 1.49, and 50 circuits / 25.2 = 1.98
    end)

    it("describes the blueprint with the machines of every step, each after the steps that feed it", function()
      _G.prototypes = circuit_game()

      local result = generator.generate("electronic-circuit", 50)

      assert.are.equal(
        "electronic-circuit: 50 per minute from 3 x stone-furnace, 4 x stone-furnace, 2 x assembling-machine-1, 2 x assembling-machine-1",
        result.description)
    end)

    it("adds up what each branch needs, the ores in the order of the recipe and the fuel after them", function()
      _G.prototypes = circuit_game()

      local result = generator.generate("electronic-circuit", 50)

      -- 50 circuits: 50 plates (50 iron ore, 2.667 furnaces' worth of crafting: 3.6 coal), and 150 cables from 75 copper
      -- plates (75 copper ore, 4 furnaces' worth: 5.4 coal)
      assert.are.same(ready_message("electronic-circuit", "50", {{"iron-ore", "50"}, {"copper-ore", "75"}, {"coal", "9"}}), result.message)
    end)

    it("builds a blueprint that passes the validator, with every machine fed, emptied and powered", function()
      _G.prototypes = circuit_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("electronic-circuit", 100)

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("sets the recipe of every assembling machine and leaves the furnaces to pick their own", function()
      _G.prototypes = circuit_game()

      local result = generator.generate("electronic-circuit", 50)

      local recipes = {}
      for _, entity in ipairs(result.entities) do
        recipes[entity.name] = recipes[entity.name] or {}
        recipes[entity.name][#recipes[entity.name] + 1] = entity.recipe or "none"
      end
      table.sort(recipes["assembling-machine-1"])
      assert.are.same({"none", "none", "none", "none", "none", "none", "none"}, recipes["stone-furnace"]) -- 3 + 4 furnaces
      assert.are.same({"copper-cable", "copper-cable", "electronic-circuit", "electronic-circuit"}, recipes["assembling-machine-1"])
    end)

    it("allows the rate when the lane of cables is exactly full", function()
      _G.prototypes = circuit_game()

      local result = generator.generate("electronic-circuit", 150)

      assert.are.equal(20, count_named(result.entities, "stone-furnace")) -- 150 plates / 18.75 = 8, and 225 plates for the cables / 18.75 = 12
      assert.are.equal(11, count_named(result.entities, "assembling-machine-1")) -- 450 cables / 100.8 = 4.46, and 150 circuits / 25.2 = 5.95
    end)

    it("refuses the rate when the lane of cables cannot carry it, naming the most", function()
      _G.prototypes = circuit_game()

      local result, error_message = generator.generate("electronic-circuit", 151)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "150"}, error_message)
    end)

    it("names the most under the rate field", function()
      _G.prototypes = circuit_game()

      assert.are.same({"blueprint-generation.max-rate", "150"}, generator.max_rate_message("electronic-circuit"))
    end)

    it("refuses the request when a step with made ingredients burns fuel, naming the item", function()
      local circuit_in_a_furnace = a_recipe{
        energy = 0.5, ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
        products = {amount_of(1, "electronic-circuit")}, category = "smelting",
      }
      _G.prototypes = circuit_game{
        ["iron-plate"] = iron_plate, ["copper-plate"] = copper_plate,
        ["copper-cable"] = cable, ["electronic-circuit"] = circuit_in_a_furnace,
      }

      local result, error_message = generator.generate("electronic-circuit", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-chain-fuel", {"item-name.electronic-circuit"}}, error_message)
    end)

    local function gear_recipe()
      return a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
    end

    it("builds a step with one made ingredient that is itself made from two, its column beside the column of the two", function()
      local gear_of_a_circuit = a_recipe{energy = 0.5, ingredients = {amount_of(1, "electronic-circuit")}, products = {amount_of(1, "iron-gear-wheel")}}
      _G.prototypes = circuit_game{
        ["iron-plate"] = iron_plate, ["copper-plate"] = copper_plate, ["copper-cable"] = cable,
        ["electronic-circuit"] = circuit, ["iron-gear-wheel"] = gear_of_a_circuit,
      }
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("iron-gear-wheel", 10)

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("refuses the request when a step has one made ingredient and a raw one and the made one is itself made from two, naming the item", function()
      local gear_of_a_circuit = a_recipe{energy = 0.5, ingredients = {amount_of(1, "electronic-circuit"), amount_of(1, "stone")}, products = {amount_of(1, "iron-gear-wheel")}}
      _G.prototypes = circuit_game{
        ["iron-plate"] = iron_plate, ["copper-plate"] = copper_plate, ["copper-cable"] = cable,
        ["electronic-circuit"] = circuit, ["iron-gear-wheel"] = gear_of_a_circuit,
      }

      local result, error_message = generator.generate("iron-gear-wheel", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-chain-too-complex", {"item-name.iron-gear-wheel"}}, error_message)
    end)

    it("still builds a furnace that burns fuel on top of a step with one input, which is a chain", function()
      local brick_of_a_gear = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-gear-wheel")}, products = {amount_of(1, "stone-brick")}, category = "smelting"}
      _G.prototypes = circuit_game{
        ["iron-plate"] = iron_plate, ["iron-gear-wheel"] = gear_recipe(), ["stone-brick"] = brick_of_a_gear,
      }
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("stone-brick", 10, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("refuses a furnace that burns fuel on top of a step with several inputs: its fuel would have no belt of its own to ride", function()
      local brick_of_a_circuit = a_recipe{energy = 3.2, ingredients = {amount_of(1, "electronic-circuit")}, products = {amount_of(1, "stone-brick")}, category = "smelting"}
      _G.prototypes = circuit_game{
        ["iron-plate"] = iron_plate, ["copper-plate"] = copper_plate, ["copper-cable"] = cable,
        ["electronic-circuit"] = circuit, ["stone-brick"] = brick_of_a_circuit,
      }

      local result, error_message = generator.generate("stone-brick", 10, fake_force{})

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-chain-fuel", {"item-name.stone-brick"}}, error_message)
    end)
  end)

  describe("a recipe with one made ingredient and a raw one, so the raw item rides a belt of its own", function()
    -- A furnace makes 18.75 plates a minute (speed 1, 3.2 s). An assembler (speed 0.5, 3x3) crafts every 0.5 s:
    -- cables, 1 plate to 2 cables, make 100.8 cables a minute with two output inserters; poles, 1 wood and
    -- 2 cables to 2 poles, would eat 60 wood and 120 cables a minute, but two input inserters move only
    -- 100.8 items, so they make 67.2 poles a minute. A lane carries 450 cables, so at most 450 poles a minute.
    local copper_plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}, category = "smelting"}
    local cable = a_recipe{energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}
    local pole = a_recipe{
      energy = 0.5, ingredients = {amount_of(1, "wood"), amount_of(2, "copper-cable")},
      products = {amount_of(2, "small-electric-pole")},
    }

    local function pole_game()
      return fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["copper-plate"] = copper_plate, ["copper-cable"] = cable, ["small-electric-pole"] = pole},
      }
    end

    it("builds the machines of the made ingredient and of the final step, and none for the raw item", function()
      _G.prototypes = pole_game()

      local result = generator.generate("small-electric-pole", 100)

      assert.are.equal(3, count_named(result.entities, "stone-furnace")) -- 50 plates for 100 cables / 18.75 = 2.67
      assert.are.equal(3, count_named(result.entities, "assembling-machine-1")) -- 100 cables / 100.8 = 1 cable assembler, 100 poles / 67.2 = 1.49 pole assemblers
    end)

    it("describes the blueprint with the machines of every step and says nothing of the raw item", function()
      _G.prototypes = pole_game()

      local result = generator.generate("small-electric-pole", 100)

      assert.are.equal(
        "small-electric-pole: 100.8 per minute from 3 x stone-furnace, 1 x assembling-machine-1, 2 x assembling-machine-1",
        result.description)
    end)

    it("counts a raw item that goes with a made one like any other raw item", function()
      _G.prototypes = pole_game()

      local result = generator.generate("small-electric-pole", 60)

      -- 67.2 poles come from 33.6 crafts of 1 wood and 2 cables: 33.6 wood, 67.2 cables from 33.6 copper plates, so 33.6
      -- ore, and 33.6 x 3.2 / 60 = 1.792 furnaces' worth of crafting: 2.4192 coal
      assert.are.same(ready_message("small-electric-pole", "67.2", {{"copper-ore", "33.6"}, {"wood", "33.6"}, {"coal", "2.42"}}), result.message)
    end)

    it("sets the recipe of every assembling machine and leaves the furnaces to pick their own", function()
      _G.prototypes = pole_game()

      local result = generator.generate("small-electric-pole", 100)

      local recipes = {}
      for _, entity in ipairs(result.entities) do
        recipes[entity.name] = recipes[entity.name] or {}
        recipes[entity.name][#recipes[entity.name] + 1] = entity.recipe or "none"
      end
      table.sort(recipes["assembling-machine-1"])
      assert.are.same({"none", "none", "none"}, recipes["stone-furnace"])
      assert.are.same({"copper-cable", "small-electric-pole", "small-electric-pole"}, recipes["assembling-machine-1"])
    end)

    it("builds a blueprint that passes the validator, with every machine fed, emptied and powered", function()
      _G.prototypes = pole_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("small-electric-pole", 100)

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("allows the rate when the lane of cables is exactly full", function()
      _G.prototypes = pole_game()

      local result = generator.generate("small-electric-pole", 450)

      assert.is_not_nil(result)
    end)

    it("refuses the rate when the lane of cables is over full, naming the most", function()
      _G.prototypes = pole_game()

      local result, error_message = generator.generate("small-electric-pole", 451)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "450"}, error_message)
    end)

    it("refuses the recipe when the step with the raw item burns fuel", function()
      local pole_in_a_furnace = a_recipe{
        energy = 0.5, ingredients = {amount_of(1, "wood"), amount_of(2, "copper-cable")},
        products = {amount_of(2, "small-electric-pole")}, category = "smelting",
      }
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["copper-plate"] = copper_plate, ["copper-cable"] = cable, ["small-electric-pole"] = pole_in_a_furnace},
      }

      local result, error_message = generator.generate("small-electric-pole", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-chain-fuel", {"item-name.small-electric-pole"}}, error_message)
    end)
  end)

  describe("the recipe the player picks", function()
    -- Two recipes make the same iron plates: from an ore in 3.2 s, and from two scraps in 6.4 s, which makes half as many plates in a
    -- furnace (18.75 a minute and 9.375). The config lists the second for these tests.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local from_scrap = a_recipe{energy = 6.4, ingredients = {amount_of(2, "scrap")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}

    before_each(function()
      config.recipes["iron-plate-from-scrap"] = true
    end)

    after_each(function()
      config.recipes["iron-plate-from-scrap"] = nil
    end)

    local function plate_game()
      return fake_prototypes{recipes = {["iron-plate"] = plate, ["iron-plate-from-scrap"] = from_scrap}}
    end

    it("builds with the recipe picked, though another recipe makes the same product", function()
      _G.prototypes = plate_game()

      local by_ore = generator.generate("iron-plate", 75)
      local by_scrap = generator.generate("iron-plate-from-scrap", 75)

      -- 75 plates a minute: 4 furnaces at 18.75 a minute from ore, 8 at 9.375 from scrap
      assert.are.same({4, 8}, {count_named(by_ore.entities, "stone-furnace"), count_named(by_scrap.entities, "stone-furnace")})
    end)

    it("takes the raw items of the recipe picked", function()
      _G.prototypes = plate_game()

      local by_scrap = generator.generate("iron-plate-from-scrap", 75)

      assert.are.same({"item-name.scrap"}, by_scrap.message[4][2][3]) -- the first raw item in the message
    end)

    it("names the product, not the recipe, in the message and the description", function()
      _G.prototypes = plate_game()

      local by_scrap = generator.generate("iron-plate-from-scrap", 75)

      assert.are.same({{"item-name.iron-plate"}, "iron-plate: 75 per minute from 8 x stone-furnace"}, {by_scrap.message[3], by_scrap.description})
    end)

    it("shows the maximum of the recipe picked under the rate field", function()
      _G.prototypes = plate_game()

      -- one lane of the input belt carries 450 a minute: 450 ore make 450 plates, and 450 scraps make 225
      assert.are.same({"blueprint-generation.max-rate", "450"}, generator.max_rate_message("iron-plate"))
      assert.are.same({"blueprint-generation.max-rate", "225"}, generator.max_rate_message("iron-plate-from-scrap"))
    end)

    it("refuses a recipe the config does not list", function()
      _G.prototypes = plate_game()
      config.recipes["iron-plate-from-scrap"] = nil

      local result, error_message = generator.generate("iron-plate-from-scrap", 75)

      assert.are.same({nil, {"blueprint-generation.error-unsupported-pick"}}, {result, error_message})
    end)

    it("refuses a recipe the game does not have, naming it", function()
      _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = plate}}

      local result, error_message = generator.generate("iron-plate-from-scrap", 75)

      assert.are.same({nil, {"blueprint-generation.error-no-recipe", "iron-plate-from-scrap"}}, {result, error_message})
    end)

    it("refuses a recipe of a category that no machine of the config makes, naming its product", function()
      local melting = a_recipe{energy = 1, ingredients = {amount_of(1, "scrap")}, products = {amount_of(1, "iron-plate")}, category = "metallurgy"}
      _G.prototypes = fake_prototypes{recipes = {["iron-plate-from-scrap"] = melting}}

      local result, error_message = generator.generate("iron-plate-from-scrap", 75)

      assert.are.same({nil, {"blueprint-generation.error-no-recipe", {"item-name.iron-plate"}}}, {result, error_message})
    end)

    it("refuses a recipe that makes nothing", function()
      local nothing = a_recipe{energy = 1, ingredients = {amount_of(1, "scrap")}, products = {}, category = "smelting"}
      _G.prototypes = fake_prototypes{recipes = {["iron-plate-from-scrap"] = nothing}}

      local result, error_message = generator.generate("iron-plate-from-scrap", 75)

      assert.are.same({nil, {"blueprint-generation.error-unsupported-recipe"}}, {result, error_message})
    end)

    it("refuses the recipe picked when its ingredient is made by two recipes, which the player did not pick", function()
      local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-plate-from-scrap"] = from_scrap, ["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 10)

      assert.are.same({nil, {"blueprint-generation.error-ambiguous-recipe", {"item-name.iron-plate"}}}, {result, error_message})
    end)

    it("checks that the force has unlocked the recipe picked, not the recipes of the other products", function()
      _G.prototypes = plate_game()

      local locked = generator.generate("iron-plate-from-scrap", 75, fake_force{locked = {"iron-plate-from-scrap"}})
      local other = generator.generate("iron-plate-from-scrap", 75, fake_force{locked = {"iron-plate"}})

      assert.is_nil(locked)
      assert.is_not_nil(other)
    end)

    it("says which product the force has not unlocked the recipe of", function()
      _G.prototypes = plate_game()

      local _, error_message = generator.generate("iron-plate-from-scrap", 75, fake_force{locked = {"iron-plate-from-scrap"}})

      assert.are.same({"blueprint-generation.error-locked", {"item-name.iron-plate"}}, error_message)
    end)
  end)
end)
