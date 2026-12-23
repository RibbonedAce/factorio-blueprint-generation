-- spec/generator/stage_checks_spec.lua
-- The refusals: why a blueprint cannot be built (scripts/generator/stage_checks.lua and the reading of the job).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")
local stage_checks = require("scripts.generator.stage_checks")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local fake_force = builders.fake_force
local amount_of = builders.amount_of
local fluid_of = builders.fluid_of
local count_named = builders.count_named

describe("generator", function()
  describe("how many output inserters the machines of a step get, at most", function()
    it("is what the layout leaves room for: one fewer than the machine is tall, and two at the most", function()
      assert.are.same({1, 2, 2}, {
        stage_checks.max_output_inserters({machine_type = "assembling-machine"}, 2),
        stage_checks.max_output_inserters({machine_type = "assembling-machine"}, 3),
        stage_checks.max_output_inserters({machine_type = "furnace"}, 5),
      })
    end)

    it("is none for the rocket silo, which keeps the rocket parts it makes", function()
      assert.are.equal(0, stage_checks.max_output_inserters({machine_type = "rocket-silo"}, 9))
    end)
  end)

  describe("whether the product of a step may leave on two belts (see scripts/split_belts.lua)", function()
    local function may_split(job, size)
      return stage_checks.can_split_output(job, size or 3)
    end

    local function a_job(changes)
      return builders.merged({input_options = {underground_reach = 5}, names = {pole_supply_distance = 3.5}}, changes or {})
    end

    it("may, for machines of 3 x 3 with the underground belt and a medium pole", function()
      assert.is_true(may_split(a_job()))
    end)

    it("may not for a part whose item goes on to another part of the blueprint", function()
      assert.is_false(may_split(a_job{one_product_belt = true}))
    end)

    it("may not without the design that brings in one belt of each material, whose underground belt the two need", function()
      assert.is_false(may_split{names = {pole_supply_distance = 3.5}})
    end)

    it("may not with an underground belt that cannot reach five tiles, or a small pole, or for other machines", function()
      assert.are.same({false, false, false},
        {may_split(a_job{input_options = {underground_reach = 4}}), may_split(a_job{names = {pole_supply_distance = 2.5}}), may_split(a_job(), 2)})
    end)
  end)

  describe("refusals", function()
    it("refuses the request when the game has no such recipe", function()
      _G.prototypes = fake_prototypes{}

      local result, error_message = generator.generate("recipe-not-listed", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-no-recipe", "recipe-not-listed"}, error_message)
    end)

    it("refuses the request when a building prototype is missing", function()
      _G.prototypes = fake_prototypes{
        missing_entities = {"inserter"},
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result, error_message = generator.generate("iron-plate", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
    end)

    it("refuses the request when no recipe makes the item, naming the item", function()
      _G.prototypes = fake_prototypes{items = {"iron-plate"}, recipes = {}}

      local result, error_message = generator.generate("iron-plate", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-no-recipe", {"item-name.iron-plate"}}, error_message)
    end)

    it("names the item by its plain name when the game has no such item", function()
      _G.prototypes = fake_prototypes{recipes = {}}

      local _, error_message = generator.generate("iron-plate", 10)

      assert.are.same({"blueprint-generation.error-no-recipe", "iron-plate"}, error_message)
    end)

    it("refuses the recipe when two ingredients and a fuel need three lanes", function()
      _G.prototypes = fake_prototypes{
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore"), amount_of(1, "coal")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result, error_message = generator.generate("iron-plate", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-unsupported-recipe"}, error_message)
    end)

    it("refuses the request when the machine cannot craft", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = false,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result, error_message = generator.generate("iron-plate", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
    end)

    it("refuses the request when the inserter has no rotation speed", function()
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = false,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result, error_message = generator.generate("iron-plate", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
    end)

    describe("a furnace that eats what another step makes and burns fuel", function()
      local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
      local gear_in_a_furnace = a_recipe{energy = 3.2, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}, category = "smelting"}

      it("refuses the request without the design that brings in one belt of each material, naming the item", function()
        _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear_in_a_furnace}}

        local result, error_message = generator.generate("iron-gear-wheel", 10)

        assert.is_nil(result)
        assert.are.same({"blueprint-generation.error-fuel-needs-inputs", {"item-name.iron-gear-wheel"}}, error_message)
      end)

      it("is built with it, the fuel brought to the furnace on the lane the plates leave free", function()
        _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear_in_a_furnace}}

        local result = generator.generate("iron-gear-wheel", 10, fake_force{})

        assert.are.equal("blueprint-generation.generated-with-belts", result.message[1])
        assert.are.same({"", {"item-name.coal"}, ", ", {"item-name.iron-ore"}}, result.message[5]) -- one coal belt feeds both furnaces
      end)
    end)

    it("refuses the request when two recipes make an item on the way, naming the item", function()
      local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
      local other_plate = a_recipe{energy = 1, ingredients = {amount_of(1, "scrap")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
      local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-plate-from-scrap"] = other_plate, ["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-ambiguous-recipe", {"item-name.iron-plate"}}, error_message)
    end)

    describe("a step that eats many made ingredients", function()
      local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
      local copper = a_recipe{energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}, category = "smelting"}
      local brick = a_recipe{energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}, category = "smelting"}
      local cable = a_recipe{energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}
      local pipe = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}
      local rod = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(2, "iron-stick")}}
      local wire = a_recipe{energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(1, "wire")}}
      local nail = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(2, "nail")}}
      local bolt = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(2, "bolt")}}

      -- A stand-in "gear" that eats `ingredients`, each made by a recipe above.
      local function game_with(ingredients)
        local gear = a_recipe{energy = 0.5, ingredients = ingredients, products = {amount_of(1, "iron-gear-wheel")}}
        return fake_prototypes{
          furnace_speed = 1,
          machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
          recipes = {
            ["iron-plate"] = plate, ["copper-plate"] = copper, ["stone-brick"] = brick, ["copper-cable"] = cable, ["pipe"] = pipe,
            ["iron-stick"] = rod, ["wire"] = wire, ["nail"] = nail, ["bolt"] = bolt, ["iron-gear-wheel"] = gear,
          },
        }
      end

      local five = {amount_of(2, "iron-plate"), amount_of(1, "copper-plate"), amount_of(1, "stone-brick"), amount_of(1, "copper-cable"), amount_of(1, "pipe")}
      local seven = {
        amount_of(2, "iron-plate"), amount_of(1, "copper-plate"), amount_of(1, "stone-brick"), amount_of(1, "copper-cable"),
        amount_of(1, "pipe"), amount_of(1, "iron-stick"), amount_of(1, "wire"),
      }

      it("refuses the request when a step needs nine made ingredients, naming the item", function()
        local nine = {table.unpack(seven)}
        nine[#nine + 1], nine[#nine + 2] = amount_of(1, "nail"), amount_of(1, "bolt")
        _G.prototypes = game_with(nine)

        local result, error_message = generator.generate("iron-gear-wheel", 10, fake_force{})

        assert.is_nil(result)
        assert.are.same({"blueprint-generation.error-chain-too-complex", {"item-name.iron-gear-wheel"}}, error_message)
      end)

      it("builds a step that needs seven made ingredients, on four belts, the fourth taken between its machines, with the medium pole", function()
        _G.prototypes = game_with(seven)
        local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
        catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        local result = generator.generate("iron-gear-wheel", 10, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog))
      end)

      it("builds a step that needs five made ingredients, on three woven belts, with the medium pole", function()
        _G.prototypes = game_with(five)
        local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
        catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        local result = generator.generate("iron-gear-wheel", 10, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog))
      end)

      -- Three woven belts need the splitter, the underground belt and the medium pole: without one of them the step is refused,
      -- and the message says what to research.
      local refusal = {"blueprint-generation.error-belts-need-weave", {"item-name.iron-gear-wheel"}}

      it("refuses it when the force has only the small pole, whose poles do not reach the inserters beside three belts", function()
        _G.prototypes = game_with(five)

        local result, error_message = generator.generate("iron-gear-wheel", 10, fake_force{locked = {"medium-electric-pole"}})

        assert.are.same({nil, refusal}, {result, error_message})
      end)

      it("refuses seven made ingredients when the force has only the small pole: the fourth belt needs the pole of the third", function()
        _G.prototypes = game_with(seven)

        local result, error_message = generator.generate("iron-gear-wheel", 10, fake_force{locked = {"medium-electric-pole"}})

        assert.are.same({nil, refusal}, {result, error_message})
      end)

      it("refuses it when no force is given: long-handed inserters reach a second belt only", function()
        _G.prototypes = game_with(five)

        local result, error_message = generator.generate("iron-gear-wheel", 10)

        assert.are.same({nil, refusal}, {result, error_message})
      end)

      it("refuses it when the force has not researched the splitter", function()
        _G.prototypes = game_with(five)

        local result, error_message = generator.generate("iron-gear-wheel", 10, fake_force{locked = {"splitter"}})

        assert.are.same({nil, refusal}, {result, error_message})
      end)

      it("refuses it when the force has not researched the underground belt", function()
        _G.prototypes = game_with(five)

        local result, error_message = generator.generate("iron-gear-wheel", 10, fake_force{locked = {"underground-belt"}})

        assert.are.same({nil, refusal}, {result, error_message})
      end)

      it("shows the same refusal under the rate field", function()
        _G.prototypes = game_with(five)

        assert.are.same(refusal, generator.max_rate_message("iron-gear-wheel"))
      end)

      it("builds a step that needs four made ingredients with the small pole: two woven belts need poles that reach two rows", function()
        _G.prototypes = game_with({amount_of(2, "iron-plate"), amount_of(1, "copper-plate"), amount_of(1, "stone-brick"), amount_of(1, "copper-cable")})

        local result = generator.generate("iron-gear-wheel", 10, fake_force{locked = {"medium-electric-pole"}})

        assert.is_not_nil(result)
      end)

      it("builds a step that needs four made ingredients with long-handed inserters when no force is given: two belts carry them", function()
        _G.prototypes = game_with({amount_of(2, "iron-plate"), amount_of(1, "copper-plate"), amount_of(1, "stone-brick"), amount_of(1, "copper-cable")})

        local result = generator.generate("iron-gear-wheel", 10)

        assert.are.equal(1, count_named(result.entities, "long-handed-inserter"))
      end)
    end)

    it("refuses the request when a later step mixes the made ingredient with two raw ones, naming the item", function()
      local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
      local gear = a_recipe{
        energy = 0.5, ingredients = {amount_of(2, "iron-plate"), amount_of(1, "stone"), amount_of(1, "flint")},
        products = {amount_of(1, "iron-gear-wheel")},
      }
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-chain-too-complex", {"item-name.iron-gear-wheel"}}, error_message)
    end)

    it("refuses the request when only a machine the config does not name makes the item", function()
      local plate_in_a_crusher = a_recipe{energy = 1, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "crushing"}
      _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = plate_in_a_crusher}}

      local result, error_message = generator.generate("iron-plate", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-no-recipe", {"item-name.iron-plate"}}, error_message)
    end)

    it("refuses the request when a step that takes a fluid is fed raw items only, naming the item", function()
      local wet_gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate"), fluid_of(10, "water")}, products = {amount_of(1, "iron-gear-wheel")}}
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-gear-wheel"] = wet_gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-fluid-single-input", {"item-name.iron-gear-wheel"}}, error_message)
    end)

    it("refuses the request when the machine of a later step has a size the layout cannot build", function()
      local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
      local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 4}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-unsupported-machine"}, error_message)
    end)

    it("refuses the request when the machine of an earlier step cannot craft", function()
      local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
      local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
      _G.prototypes = fake_prototypes{
        furnace_speed = false,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
    end)

    it("refuses the request when the machine of an earlier step has a size the layout cannot build", function()
      -- the iron plate is smelted from iron ore that an assembler of size 4 makes from scrap
      local ore = a_recipe{energy = 1, ingredients = {amount_of(1, "scrap")}, products = {amount_of(1, "iron-ore")}}
      local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 4}},
        recipes = {["iron-ore"] = ore, ["iron-plate"] = plate},
      }

      local result, error_message = generator.generate("iron-plate", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-unsupported-machine"}, error_message)
    end)

    it("refuses the request when the machine of a later step is missing", function()
      local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
      local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
      _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear}}

      local result, error_message = generator.generate("iron-gear-wheel", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
    end)

    it("refuses the request when the belt has no belt speed", function()
      _G.prototypes = fake_prototypes{
        belt_speed = false,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result, error_message = generator.generate("iron-plate", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
    end)
  end)
end)
