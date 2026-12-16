-- spec/generator/kinds/belts_spec.lua
-- Recipes on belts with one or two raw ingredients (scripts/generator/kinds/belts.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")
local grid = require("scripts.grid")
local helpers = require("spec.support.generator_helpers")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local amount_of = builders.amount_of
local count_named = builders.count_named
local ready_message = helpers.ready_message
local distinct_names_of = helpers.distinct_names_of

describe("generator", function()
  describe("a recipe of one ingredient to one product", function()
    it("rounds the machine count up when the rate is not a multiple of one machine's output", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result = generator.generate("iron-plate", 50)

      assert.are.equal(3, count_named(result.entities, "stone-furnace")) -- 50 / 18.75 = 2.67, rounded up
    end)

    it("adds a pole pair for every second machine when the machines need power", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result = generator.generate("iron-plate", 50)

      assert.are.equal(4, count_named(result.entities, "small-electric-pole"))
    end)

    it("builds only with the buildings the game provides when generating a blueprint", function()
      _G.prototypes = fake_prototypes{
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result = generator.generate("iron-plate", 50)

      assert.are.same(
        {"inserter", "small-electric-pole", "stone-furnace", "transport-belt"},
        distinct_names_of(result.entities))
    end)

    it("tells the player how much it makes a minute, as much as its machines really make, and what it uses", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result = generator.generate("iron-plate", 50)

      -- 3 furnaces x 18.75 = 56.25 plates (50 were asked for) eat 56.25 ore, and burn coal while they craft:
      -- 56.25 crafts of 3.2 s are 3 furnaces working all the time, and a furnace (90 kW) burns 1.35 coal of 4 MJ a minute.
      assert.are.same(ready_message("iron-plate", "56.25", {{"iron-ore", "56.25"}, {"coal", "4.05"}}), result.message)
    end)

    it("burns the coal the game's numbers say: more for a machine that uses more energy, a weaker burner, or a fuel with less in it", function()
      local recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}}

      -- 56.25 plates are 3 furnaces' worth of crafting; 3 x 1.35 = 4.05 coal with the defaults
      local function coal_for(options)
        options.furnace_speed = options.furnace_speed or 1
        options.recipes = recipes
        _G.prototypes = fake_prototypes(options)
        return generator.generate("iron-plate", 50).message[4][4][2]
      end

      assert.are.equal("4.05", coal_for({}))
      assert.are.equal("8.1", coal_for({furnace_energy_usage = 3000}))   -- twice the energy
      assert.are.equal("8.1", coal_for({furnace_effectivity = 0.5}))     -- half of it is lost
      assert.are.equal("8.1", coal_for({coal_fuel_value = 2000000}))     -- half the energy in a coal
      -- a furnace twice as fast crafts the 75 plates that 2 furnaces make in 3.2 / 2 s each: 2 furnaces' worth, 2 x 1.35
      assert.are.equal("2.7", coal_for({furnace_speed = 2}))
    end)

    it("leaves the fuel out of the message when the game does not say how much energy the machine uses", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        furnace_energy_usage = false,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result = generator.generate("iron-plate", 50)

      assert.are.same(ready_message("iron-plate", "56.25", {{"iron-ore", "56.25"}}), result.message)
    end)

    it("prints whole numbers without decimals when the number is whole", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result = generator.generate("iron-plate", 60)

      -- 4 furnaces x 18.75 = 75, not "75.00"; 75 crafts of 3.2 s are 4 furnaces working all the time: 4 x 1.35 coal, not "5.40"
      assert.are.same(ready_message("iron-plate", "75", {{"iron-ore", "75"}, {"coal", "5.4"}}), result.message)
    end)

    it("describes the blueprint with the rate achieved and the machines used when generating", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result = generator.generate("iron-plate", 50)

      assert.are.equal("iron-plate: 56.25 per minute from 3 x stone-furnace", result.description)
    end)

    it("refuses the rate when it is more than one belt lane carries, naming the most", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.03125,
        furnace_speed = 1,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result, error_message = generator.generate("iron-plate", 1000)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "450"}, error_message)
    end)
  end)

  describe("a recipe of two of one ingredient to one product", function()
    it("allows the rate when the ingredient lane is exactly full", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.03125,
        furnace_speed = 1,
        recipes = {["stone-brick"] = a_recipe{energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}, category = "smelting"}},
      }

      local result = generator.generate("stone-brick", 225)

      assert.are.equal(12, count_named(result.entities, "stone-furnace")) -- 12 x 37.5 ingredients = 450, one lane
    end)

    it("refuses the rate when the ingredient lane fills before the product lane", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.03125,
        furnace_speed = 1,
        recipes = {["stone-brick"] = a_recipe{energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}, category = "smelting"}},
      }

      local result, error_message = generator.generate("stone-brick", 300)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "225"}, error_message) -- 12 furnaces x 18.75
    end)
  end)

  describe("a recipe of one ingredient to two products", function()
    it("reads how many items a craft makes from the recipe when it makes several", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(2, "iron-plate")}, category = "smelting"}},
      }

      local result = generator.generate("iron-plate", 75)

      assert.are.equal(2, count_named(result.entities, "stone-furnace")) -- 75 / (18.75 crafts x 2 items)
    end)
  end)

  describe("the belt's speed sets the limit, not a constant", function()
    it("allows a higher rate when the belt is faster", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.0625, -- a lane holds 900 a minute
        furnace_speed = 1,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result = generator.generate("iron-plate", 800)

      assert.are.equal(43, count_named(result.entities, "stone-furnace")) -- 800 / 18.75 = 42.7, rounded up
    end)

    it("refuses the rate, naming a higher most, when the belt is faster but still too slow", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.0625,
        furnace_speed = 1,
        recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}},
      }

      local result, error_message = generator.generate("iron-plate", 1000)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "900"}, error_message) -- 48 furnaces x 18.75
    end)
  end)

  describe("a recipe made in an electric machine, with its one ingredient on both input lanes", function()
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
    local assembler = a_machine{crafting_speed = 0.5, size = 3}

    it("needs more machines when the inserters cannot feed a machine at full speed", function()
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = 0.014, -- 50.4 items a minute
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result = generator.generate("iron-gear-wheel", 100)

      assert.are.equal(2, count_named(result.entities, "assembling-machine-1")) -- a machine makes 60 x 100.8 / 120 = 50.4 gears; 100 / 50.4 = 1.98
    end)

    it("places as many inserters on each side as the machine's flow needs when generating", function()
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = 0.014,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result = generator.generate("iron-gear-wheel", 100)

      local input_column, output_column = 0, 0
      for _, entity in ipairs(result.entities) do
        local column = grid.top_left_tile(entity.position).x
        if entity.name == "inserter" and column == 1 then
          input_column = input_column + 1
        elseif entity.name == "inserter" and column == 5 then
          output_column = output_column + 1
        end
      end
      assert.are.equal(4, input_column)  -- 2 machines x 2 (100.8 plates a minute / 50.4), in tile column 1
      assert.are.equal(2, output_column) -- 2 machines x 1 (50.4 gears a minute / 50.4), in tile column 5, after the 3 tile wide machine
    end)

    it("packs the machines with no gap when each side leaves a tile free for a pole", function()
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = 0.014,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result = generator.generate("iron-gear-wheel", 100)

      local tiles = {}
      for _, entity in ipairs(result.entities) do
        if entity.name == "assembling-machine-1" then
          tiles[#tiles + 1] = grid.top_left_tile(entity.position, 3, 3)
        end
      end
      assert.are.same({{x = 2, y = 0}, {x = 2, y = 3}}, tiles) -- 3 wide from column 2; rows 0 to 2, then 3 to 5
    end)

    it("needs fewer machines when the inserters are fast enough to run each machine at full speed", function()
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = 0.04, -- 144 items a minute, so two of them move more than the 120 a machine eats
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result = generator.generate("iron-gear-wheel", 120)

      assert.are.equal(2, count_named(result.entities, "assembling-machine-1")) -- 120 / 60 gears a minute each
    end)

    it("names the one ingredient a machine that burns nothing eats, and no fuel", function()
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = 0.014,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result = generator.generate("iron-gear-wheel", 100)

      -- 2 assemblers make 2 x 50.4 = 100.8 gears from 2 plates each
      assert.are.same(ready_message("iron-gear-wheel", "100.8", {{"iron-plate", "201.6"}}), result.message)
    end)

    it("allows the rate when both input lanes are exactly full", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.03125,
        inserter_rotation_speed = 0.014,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result = generator.generate("iron-gear-wheel", 400)

      assert.are.equal(8, count_named(result.entities, "assembling-machine-1")) -- 400 / 50.4 = 7.94; 8 x 100.8 plates is under the 900 of two lanes
    end)

    it("refuses the rate when the input lanes cannot carry what the machines would eat", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.03125,
        inserter_rotation_speed = 0.014,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 500)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "450"}, error_message) -- 900 / 100.8 = 8.93 machines' worth x 50.4
    end)

    it("refuses the machine when its size is one the layout cannot handle", function()
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 4}},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 60)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-unsupported-machine"}, error_message)
    end)

    it("refuses the machine when it is not square", function()
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3, height = 2}},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 60)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-unsupported-machine"}, error_message)
    end)
  end)

  describe("a recipe that makes more per craft than one output inserter moves, in an electric machine", function()
    -- One plate makes two items in 0.5 s: at speed 0.5 a machine could make 120 a minute and eat 60.
    local doubling = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(2, "iron-gear-wheel")}}
    local assembler = a_machine{crafting_speed = 0.5, size = 3}

    it("gives each machine two output inserters when it makes more than one inserter moves", function()
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = 0.014, -- 50.4 items a minute
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = doubling},
      }

      local result = generator.generate("iron-gear-wheel", 200)

      assert.are.equal(2, count_named(result.entities, "assembling-machine-1")) -- each makes 2 x 50.4 = 100.8; 200 / 100.8 = 1.98
      assert.are.equal(6, count_named(result.entities, "inserter")) -- 2 machines x (1 in: 50.4, 2 out: 100.8 / 50.4)
    end)

    -- The columns that hold a belt: two, the input and the output, or three when the output belt winds.
    local function belt_columns(rate)
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = 0.014,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = doubling},
      }
      local columns, count = {}, 0
      for _, belt in ipairs(builders.entities_named(generator.generate("iron-gear-wheel", rate).entities, "transport-belt")) do
        if not columns[belt.position.x] then
          columns[belt.position.x], count = true, count + 1
        end
      end
      return count
    end

    it("winds the output belt when each machine has two output inserters and the rate is more than one lane carries", function()
      assert.are.equal(3, belt_columns(500))
    end)

    it("keeps a plain belt for two output inserters when one lane carries the rate", function()
      assert.are.equal(2, belt_columns(200))
    end)

    it("gives a small machine only one output inserter when the layout has room for no more", function()
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = 0.014, -- 50.4 items a minute
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 2}},
        recipes = {["iron-gear-wheel"] = doubling},
      }

      local result = generator.generate("iron-gear-wheel", 100)

      assert.are.equal(2, count_named(result.entities, "assembling-machine-1")) -- one output inserter moves 50.4, so 100 / 50.4 = 1.98
      assert.are.equal(4, count_named(result.entities, "inserter")) -- 2 machines x (1 in + 1 out)
    end)

    it("allows the rate when it is within the limits of two output lanes", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.03125,
        inserter_rotation_speed = 0.014,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = doubling},
      }

      local result = generator.generate("iron-gear-wheel", 800)

      assert.are.equal(8, count_named(result.entities, "assembling-machine-1")) -- 800 / 100.8 = 7.94
    end)

    it("refuses the rate when the two output lanes cannot carry it", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.03125,
        inserter_rotation_speed = 0.014,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = doubling},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 901)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "900"}, error_message) -- 450 / 50.4 = 8.93 machines' worth x 100.8: both lanes full
    end)
  end)

  describe("a recipe made in an electric machine, with two ingredients on one lane each", function()
    local two_ingredients = a_recipe{
      energy = 0.5,
      ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
      products = {amount_of(1, "iron-gear-wheel")},
    }
    local assembler = a_machine{crafting_speed = 0.5, size = 3}

    it("names each ingredient of a recipe with two, whatever the lane it rides", function()
      _G.prototypes = fake_prototypes{
        inserter_rotation_speed = 0.014, -- 50.4 items a minute
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = two_ingredients},
      }

      local result = generator.generate("iron-gear-wheel", 50)

      -- 2 x 25.2 = 50.4 achieved: 240 items a minute at full speed, but two inserters move 100.8, so 60 x 100.8 / 240.
      -- 1 plate and 3 cables for each.
      assert.are.same(ready_message("iron-gear-wheel", "50.4", {{"iron-plate", "50.4"}, {"copper-cable", "151.2"}}), result.message)
    end)

    it("refuses the rate when one ingredient's lane fills before the other's", function()
      _G.prototypes = fake_prototypes{
        belt_speed = 0.03125,
        inserter_rotation_speed = 0.014,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["iron-gear-wheel"] = two_ingredients},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 151)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "150"}, error_message) -- a machine eats 75.6 cables a minute: 450 / 75.6 = 5.95 machines' worth x 25.2
    end)
  end)

  describe("a chain whose last step makes more than it eats, so its output belt winds", function()
    -- An assembler (speed 0.5, 3x3) crafts in 0.5 s from 1 plate to 2 cables, so at full speed it eats 60 plates and
    -- makes 120 cables a minute. Its one input inserter moves 50.4 plates, so it really makes 100.8 cables, which
    -- takes two output inserters (50.4 each). A furnace makes 18.75 plates a minute.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}, category = "smelting"}
    local cable = a_recipe{energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}
    local assembler = a_machine{crafting_speed = 0.5, size = 3}

    local function cable_game()
      return fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = assembler},
        recipes = {["copper-plate"] = plate, ["copper-cable"] = cable},
      }
    end

    it("builds the machines of both steps, with enough furnaces for the plates the assemblers take", function()
      _G.prototypes = cable_game()

      local result = generator.generate("copper-cable", 100)

      assert.are.equal(1, count_named(result.entities, "assembling-machine-1")) -- 100 / 100.8
      assert.are.equal(3, count_named(result.entities, "stone-furnace")) -- 50.4 plates / 18.75 = 2.69
    end)

    it("gives each assembler two output inserters and one input inserter", function()
      _G.prototypes = cable_game()

      local result = generator.generate("copper-cable", 100)

      -- 3 furnaces with an input and an output inserter each, and the assembler's one input and two output inserters
      assert.are.equal(9, count_named(result.entities, "inserter"))
    end)

    it("gives a single assembler one output inserter when its share of the work needs no more, so the belt does not wind", function()
      _G.prototypes = cable_game()

      local result = generator.generate("copper-cable", 1)

      -- a furnace's input and output inserter, the assembler's one input and one output inserter
      assert.are.equal(4, count_named(result.entities, "inserter"))
    end)

    it("builds a blueprint that passes the validator, with every machine fed, emptied and powered", function()
      _G.prototypes = cable_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("copper-cable", 300)

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("allows the rate when the plate lane and the two cable lanes are exactly full", function()
      _G.prototypes = cable_game()

      local result = generator.generate("copper-cable", 900)

      assert.are.equal(24, count_named(result.entities, "stone-furnace")) -- 450 plates / 18.75
      assert.are.equal(9, count_named(result.entities, "assembling-machine-1")) -- 450 / 50.4 = 8.93 assemblers' worth
    end)

    it("refuses the rate when both lanes are full, naming the most", function()
      _G.prototypes = cable_game()

      local result, error_message = generator.generate("copper-cable", 901)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "900"}, error_message)
    end)
  end)

  describe("the belt between two steps, whatever the rate", function()
    -- The furnaces' column is much longer than the assemblers' for the plates it makes (a furnace column takes
    -- 2 rows for 18.75 plates a minute, an assembler 3 rows for 50 to 100), so the belt of plates runs north
    -- whether 1 or 900 are asked. The direction comes from the work each column does, not from how many
    -- machines the rate happens to round up to.
    local function plate_belt_directions(entities)
      return builders.belt_directions(entities, 5)
    end

    local function game_of(ore, plate, product, plates_in, products_out, energy)
      return fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {
          [plate] = a_recipe{energy = 3.2, ingredients = {amount_of(1, ore)}, products = {amount_of(1, plate)}, category = "smelting"},
          [product] = a_recipe{energy = energy, ingredients = {amount_of(plates_in, plate)}, products = {amount_of(products_out, product)}},
        },
      }
    end

    for _, rate in ipairs({1, 10, 100, 225}) do
      it("runs the plates north for gear wheels when " .. rate .. " are asked", function()
        _G.prototypes = game_of("iron-ore", "iron-plate", "iron-gear-wheel", 2, 1, 0.5)

        local result = generator.generate("iron-gear-wheel", rate)

        assert.are.same({defines.direction.north}, plate_belt_directions(result.entities))
      end)
    end

    for _, rate in ipairs({1, 10, 100, 900}) do
      it("runs the plates north for copper cables when " .. rate .. " are asked", function()
        _G.prototypes = game_of("copper-ore", "copper-plate", "copper-cable", 1, 2, 0.5)

        local result = generator.generate("copper-cable", rate)

        assert.are.same({defines.direction.north}, plate_belt_directions(result.entities))
      end)
    end

    for _, rate in ipairs({1, 10, 100}) do
      it("runs the plates south when the assemblers take more rows than the furnaces for the same plates and " .. rate .. " are asked", function()
        _G.prototypes = game_of("iron-ore", "iron-plate", "iron-gear-wheel", 1, 1, 5) -- an assembler eats only 6 plates a minute

        local result = generator.generate("iron-gear-wheel", rate)

        assert.are.same({defines.direction.south}, plate_belt_directions(result.entities))
      end)
    end
  end)
end)
