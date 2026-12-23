-- spec/generator/kinds/fluid_plant_spec.lua
-- An item made from a fluid in plants (scripts/generator/kinds/fluid_plant.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local config = require("scripts.config")
local validator = require("spec.support.blueprint_validator")
local grid = require("scripts.grid")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local fake_force = builders.fake_force
local amount_of = builders.amount_of
local fluid_of = builders.fluid_of
local count_named = builders.count_named

describe("generator", function()
  describe("an item made from a fluid, in chemical plants fed by the refineries that make the fluid", function()
    -- A stand-in half as fast as the game's recipe (1 s), so that one plain inserter takes what a plant makes: 20 petroleum gas make 1
    -- solid fuel in 2 s, a plant of speed 1 makes 30 a minute and takes 600 gas; a refinery makes 540 gas a
    -- minute from 1,200 crude oil. The plant is 3 x 3 and takes its fluid at its two connections above it as it faces north (the
    -- tiles of the machine at its edge and the way they point, as the game gives them); the refinery is as in spec/generator/kinds/fluid_row_spec.lua.
    local north, south = defines.direction.north, defines.direction.south
    local gas = a_recipe{energy = 5, ingredients = {fluid_of(100, "crude-oil")}, products = {fluid_of(45, "petroleum-gas")}, category = "oil-processing"}
    local fuel = a_recipe{energy = 2, ingredients = {fluid_of(20, "petroleum-gas")}, products = {amount_of(1, "solid-fuel")}, category = "chemistry"}
    local REFINERY_BOXES = {
      {production_type = "input", position = {x = -1, y = 2}, direction = south}, {production_type = "input", position = {x = 1, y = 2}, direction = south},
      {production_type = "output", position = {x = -2, y = -2}, direction = north}, {production_type = "output", position = {x = 0, y = -2}, direction = north},
      {production_type = "output", position = {x = 2, y = -2}, direction = north},
    }
    local PLANT_BOXES = {
      {production_type = "input", position = {x = -1, y = -1}, direction = north}, {production_type = "input", position = {x = 1, y = -1}, direction = north},
      {production_type = "output", position = {x = -1, y = 1}, direction = south}, {production_type = "output", position = {x = 1, y = 1}, direction = south},
    }

    local function fuel_game(changes)
      return fake_prototypes(builders.merged({
        machines = {
          ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = REFINERY_BOXES},
          ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = PLANT_BOXES},
        },
        recipes = {["basic-oil-processing"] = gas, ["solid-fuel-from-petroleum-gas"] = fuel},
      }, changes))
    end

    local function catalog()
      local entries = builders.a_catalog{}
      entries["oil-refinery"] = {
        kind = "machine", width = 5, height = 5, needs_power = true, networks = {input = "crude", output = "gas"},
        fluid_connections = {input = {{x = 1, y = 5}, {x = 3, y = 5}}, output = {{x = 0, y = -1}, {x = 2, y = -1}, {x = 4, y = -1}}},
      }
      entries["chemical-plant"] = {
        kind = "machine", width = 3, height = 3, needs_power = true, networks = {input = "gas"},
        fluid_connections = {input = {{x = 0, y = -1}, {x = 2, y = -1}}},
      }
      return entries
    end

    it("builds as many plants as the rate needs and as many refineries as they take gas from", function()
      _G.prototypes = fuel_game()

      local result = generator.generate("solid-fuel-from-petroleum-gas", 100)

      -- 100 / 30 = 3.3, 4 plants; the 100 asked take 2,000 gas: 3.7 refineries, 4
      assert.are.same({4, 4}, {count_named(result.entities, "oil-refinery"), count_named(result.entities, "chemical-plant")})
    end)

    it("sets the recipe of the plants and turns them to face west, the refineries east", function()
      _G.prototypes = fuel_game()

      local result = generator.generate("solid-fuel-from-petroleum-gas", 100)

      local plant = builders.entities_named(result.entities, "chemical-plant")[1]
      local refinery = builders.entities_named(result.entities, "oil-refinery")[1]
      assert.are.same({"solid-fuel-from-petroleum-gas", defines.direction.west, "basic-oil-processing", defines.direction.east},
        {plant.recipe, plant.direction, refinery.recipe, refinery.direction})
    end)

    it("says what the blueprint makes and the crude oil it takes in a minute, and describes it with its machines", function()
      _G.prototypes = fuel_game()

      local result = generator.generate("solid-fuel-from-petroleum-gas", 100)

      -- 4 plants could make 120; the 2,160 gas of the 4 refineries, from 4,800 crude oil, makes 108
      assert.are.same({"blueprint-generation.generated", "108", {"item-name.solid-fuel"}}, {result.message[1], result.message[2], result.message[3]})
      assert.are.same({"fluid-name.crude-oil"}, result.message[4][2][3])
      assert.are.equal("solid-fuel: 108 per minute from 4 x oil-refinery, 4 x chemical-plant", result.description)
    end)

    it("builds a blueprint that passes the validator: powered, wired, an inserter and a belt for each plant, two networks of pipes", function()
      _G.prototypes = fuel_game()

      local result = generator.generate("solid-fuel-from-petroleum-gas", 100)

      assert.are.same({}, validator.validate(result.entities, catalog()))
    end)

    it("builds one that passes it with everything researched: the medium pole, the lamps and the panel", function()
      _G.prototypes = fuel_game()

      local result = generator.generate("solid-fuel-from-petroleum-gas", 100, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog()))
      assert.are.same({2, true}, {count_named(result.entities, "display-panel") + 1, count_named(result.entities, "small-lamp") > 0})
    end)

    it("puts a display panel with the crude oil beside the start of the pipe, once the force has unlocked it, and none for the item", function()
      _G.prototypes = fuel_game()

      local result = generator.generate("solid-fuel-from-petroleum-gas", 100, fake_force{})

      local panels = builders.entities_named(result.entities, "display-panel")
      assert.are.same({1, "fluid", "crude-oil"}, {#panels, panels[1].icon.type, panels[1].icon.name})
    end)

    it("names the most one blueprint makes: what the two lanes of the belt carry, which the plants fill in turn", function()
      _G.prototypes = fuel_game()

      assert.are.same({"blueprint-generation.max-rate", "900"}, generator.max_rate_message("solid-fuel-from-petroleum-gas")) -- 30 plants of 30
    end)

    it("names the most with fast belts: two lanes of 900, which the refineries of the test game make gas for 57 plants of", function()
      _G.prototypes = fuel_game{fast_belts = true, pumping_speed = 100} -- a pump that brings the crude oil of all of them

      assert.are.same({"blueprint-generation.max-rate", "1710"}, generator.max_rate_message("solid-fuel-from-petroleum-gas", fake_force{}))
    end)

    it("names fewer when the refineries are so large that the gas of those that fit feeds fewer plants than a lane carries", function()
      -- 15 refineries of 21 tiles in 320 make 8,100 gas, which 13 plants take (390 a minute), where a lane would carry 15 plants
      local big = {
        {production_type = "input", position = {x = -1, y = 10}, direction = south}, {production_type = "input", position = {x = 1, y = 10}, direction = south},
        {production_type = "output", position = {x = -2, y = -10}, direction = north}, {production_type = "output", position = {x = 0, y = -10}, direction = north},
        {production_type = "output", position = {x = 2, y = -10}, direction = north},
      }
      _G.prototypes = fuel_game{small_pole_wire_distance = 21, machines = {
        ["oil-refinery"] = a_machine{crafting_speed = 1, size = 21, pipe_boxes = big},
        ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = PLANT_BOXES},
      }}

      assert.are.same({"blueprint-generation.max-rate", "390"}, generator.max_rate_message("solid-fuel-from-petroleum-gas"))
    end)

    it("names fewer when the plants are so large that fewer of them stand in 320 tiles than a lane carries", function()
      -- plants of 23 tiles: 13 in 320, where a lane would carry 15 (a pole reaches 11 tiles and a wire the 46 rows between two poles)
      local wide = {
        {production_type = "input", position = {x = -1, y = -11}, direction = north}, {production_type = "input", position = {x = 1, y = -11}, direction = north},
        {production_type = "output", position = {x = -1, y = 11}, direction = south}, {production_type = "output", position = {x = 1, y = 11}, direction = south},
      }
      _G.prototypes = fuel_game{small_pole_wire_distance = 47, small_pole_supply_distance = 11.5, machines = {
        ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = REFINERY_BOXES},
        ["chemical-plant"] = a_machine{crafting_speed = 1, size = 23, pipe_boxes = wide},
      }}

      assert.are.same({"blueprint-generation.max-rate", "390"}, generator.max_rate_message("solid-fuel-from-petroleum-gas"))
    end)

    describe("plastic bar, which takes coal, an item that comes in by a belt like an ore", function()
      -- 1 coal and 20 petroleum gas make 2 plastic bars in 1 s.
      local plastic = a_recipe{
        energy = 1, ingredients = {amount_of(1, "coal"), fluid_of(20, "petroleum-gas")}, products = {amount_of(2, "plastic-bar")}, category = "chemistry",
      }

      local function plastic_game(changes)
        return fuel_game(builders.merged({recipes = {["basic-oil-processing"] = gas, ["plastic-bar"] = plastic}}, changes))
      end

      local function plastic_catalog()
        return catalog()
      end

      it("builds the refineries and the plants, with an inserter on each side of each plant", function()
        _G.prototypes = plastic_game()

        local result = generator.generate("plastic-bar", 100)

        -- 100.8 a minute from each plant (the machine makes 120, which one inserter moves 50.4 of: two output inserters wind the belt): 1 plant,
        -- from 1,008 gas, which takes 2 refineries
        local plants = builders.entities_named(result.entities, "chemical-plant")
        assert.are.same({"plastic-bar", 1, 2}, {plants[1].recipe, #plants, count_named(result.entities, "oil-refinery")})
        assert.are.same({3, 0}, {count_named(result.entities, "inserter"), count_named(result.entities, "long-handed-inserter")}) -- the coal in and the plastic out, two of them
        assert.are.equal(4, count_named(result.entities, "pipe-to-ground")) -- two ends at each of two connections of the plant
      end)

      it("builds a blueprint that passes the validator: the inserters between the belts and the plants, powered", function()
        _G.prototypes = plastic_game()

        local result = generator.generate("plastic-bar", 300)

        assert.are.same({}, validator.validate(result.entities, plastic_catalog()))
      end)

      it("says what it makes, the crude oil and the coal it takes in a minute, and names the belt of coal that comes in", function()
        _G.prototypes = plastic_game()

        local result = generator.generate("plastic-bar", 100)

        -- 2 plants make 100.8 a minute, from 50.4 coal and 1,008 gas, which takes 2,240 crude oil
        assert.are.same({"blueprint-generation.generated-with-belts", "100.8", {"item-name.plastic-bar"}}, {result.message[1], result.message[2], result.message[3]})
        assert.are.same({"blueprint-generation.raw-amount", "2240", {"fluid-name.crude-oil"}}, result.message[4][2])
        assert.are.same({"blueprint-generation.raw-amount", "50.4", {"item-name.coal"}}, result.message[4][4])
        assert.are.same({"", {"item-name.coal"}}, result.message[5])
      end)

      it("puts a display panel with the crude oil and one with the coal at the top left corner, once the force has unlocked the panel", function()
        _G.prototypes = plastic_game()

        local result = generator.generate("plastic-bar", 100, fake_force{})

        local icons = {}
        for _, panel in ipairs(builders.entities_named(result.entities, "display-panel")) do
          icons[#icons + 1] = panel.icon.type .. " " .. panel.icon.name
        end
        table.sort(icons)
        assert.are.same({"fluid crude-oil", "item coal"}, icons)
      end)

      it("keeps the tile west of the entry of each free of lamps, the belt of coal on the top row", function()
        _G.prototypes = plastic_game()
        local lights = require("scripts.lights")
        local add, told = lights.add, nil
        lights.add = function(entities, options) told = options return add(entities, options) end

        generator.generate("plastic-bar", 100, fake_force{})
        lights.add = add

        assert.are.same({{x = -3, y = -1}, {x = -1, y = -4}}, told.free_tiles)
      end)

      describe("with plants of 3 x 3 or 7 x 7 and the poles of the game", function()
        -- plants of 7 x 7 take their fluid at the columns 1 and 5 above them, from the tiles of the machine at its top edge
        local seven = {
          {production_type = "input", position = {x = -2, y = -3}, direction = north}, {production_type = "input", position = {x = 2, y = -3}, direction = north},
          {production_type = "output", position = {x = -2, y = 3}, direction = south}, {production_type = "output", position = {x = 2, y = 3}, direction = south},
        }

        local function with_poles(size, supply, wire)
          return plastic_game{
            small_pole_supply_distance = supply, small_pole_wire_distance = wire,
            machines = {
              ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = REFINERY_BOXES},
              ["chemical-plant"] = a_machine{crafting_speed = 1, size = size, pipe_boxes = size == 7 and seven or PLANT_BOXES},
            },
          }
        end

        local function outcome(size, supply, wire)
          _G.prototypes = with_poles(size, supply, wire)
          local result, error_message = generator.generate("plastic-bar", 100)
          return result and "built" or error_message[1]
        end

        it("builds plants of 3 x 3 with the small pole", function()
          assert.are.equal("built", outcome(3, 2.5, 7.5))
        end)

        it("refuses plants of 3 x 3 whose pole reaches less than the two tiles a row of machines needs", function()
          assert.are.equal("blueprint-generation.error-fluid-row-poles", outcome(3, 0.5, 7.5))
        end)

        it("refuses plants of 3 x 3 when the wire is shorter than a plant is wide", function()
          assert.are.equal("blueprint-generation.error-fluid-row-poles", outcome(3, 2.5, 2.5))
        end)

        it("builds plants of 7 x 7 whose pole reaches 3 tiles and whose wire reaches the 14 rows between the poles beside the inserters (the poles of the second and of the fourth plant)", function()
          assert.are.equal("built", outcome(7, 3.5, 14))
        end)

        it("refuses plants of 7 x 7 whose wire is a row short of that", function()
          assert.are.equal("blueprint-generation.error-fluid-row-poles", outcome(7, 3.5, 13))
        end)

        it("gives plants of 7 x 7 one output inserter each and a plain belt, which the winding belt is not drawn for", function()
          _G.prototypes = with_poles(7, 3.5, 14)

          local result = generator.generate("plastic-bar", 100)

          -- a plant makes 50.4 a minute from its one inserter (two would make 100.8): 2 plants for 100, each with an inserter that brings the coal
          -- and one that takes the plastic away
          assert.are.same({2, 4}, {count_named(result.entities, "chemical-plant"), count_named(result.entities, "inserter")})
        end)

        it("builds plants of 7 x 7 that take no item with a wire of 14 and a pole that reaches 3 tiles or 2, which stand beside the inserters, and refuses a shorter wire", function()
          local function fuel_outcome(supply, wire)
            _G.prototypes = fuel_game{
              small_pole_supply_distance = supply, small_pole_wire_distance = wire,
              machines = {
                ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = REFINERY_BOXES},
                ["chemical-plant"] = a_machine{crafting_speed = 1, size = 7, pipe_boxes = seven},
              },
            }
            local result, error_message = generator.generate("solid-fuel-from-petroleum-gas", 100)
            return result and "built" or error_message[1]
          end

          assert.are.same({"built", "built", "blueprint-generation.error-fluid-row-poles"}, {fuel_outcome(3.5, 14), fuel_outcome(2.5, 14), fuel_outcome(2.5, 13)})
        end)
      end)

      it("limits the plants by the coal the belt carries, both lanes of it, when each takes a lot", function()
        -- 40 coal and 2 plastic a craft: the input inserter that moves X coal a minute makes X / 20 plastic, so the belt of 900 coal a minute
        -- feeds 900 / X plants and the lane of the output belt a great many
        local hungry = a_recipe{
          energy = 1, ingredients = {amount_of(40, "coal"), fluid_of(20, "petroleum-gas")}, products = {amount_of(2, "plastic-bar")}, category = "chemistry",
        }
        _G.prototypes = plastic_game{recipes = {["basic-oil-processing"] = gas, ["plastic-bar"] = hungry}}

        local result = generator.generate("plastic-bar", 1)
        local per_plant_coal = tonumber(result.message[4][4][2])
        local max = generator.max_rate_message("plastic-bar")

        -- plants of the same coal each: 900 / coal, whole, and what they make
        local plants = math.floor(900 / per_plant_coal + 1e-9)
        assert.are.same("blueprint-generation.max-rate", max[1])
        assert.are.equal(tostring(plants * per_plant_coal / 20), max[2])
      end)

      it("names the most one blueprint makes", function()
        _G.prototypes = plastic_game()

        local max = generator.max_rate_message("plastic-bar")

        -- two inserters of the test game move 100.8 a minute and wind the belt, whose two lanes carry 900: 8 plants, whose coal the belt carries easily
        assert.are.same({"blueprint-generation.max-rate", "806.4"}, max)
      end)

      it("stops with a message when the game has no pipe to ground, which takes the gas under the belt of coal", function()
        _G.prototypes = plastic_game{missing_entities = {"pipe-to-ground"}}

        local result, error_message = generator.generate("plastic-bar", 100)

        assert.are.same({nil, {"blueprint-generation.error-missing-prototype"}}, {result, error_message})
      end)

      it("does not need the long-handed inserter", function()
        _G.prototypes = plastic_game{missing_entities = {"long-handed-inserter"}}

        local result = generator.generate("plastic-bar", 100)

        assert.is_not_nil(result)
      end)

      it("is made in plants too when the item it takes is made and not raw: the iron plate comes from furnaces on a belt", function()
        local made = a_recipe{energy = 1, ingredients = {amount_of(1, "iron-plate"), fluid_of(20, "petroleum-gas")}, products = {amount_of(1, "widget")}, category = "chemistry"}
        _G.prototypes = plastic_game{recipes = {["basic-oil-processing"] = gas, ["widget"] = made, ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}}}

        local result = generator.generate("widget", 10)

        assert.is_not_nil(result)
        local made_in = {}
        for _, entity in ipairs(result.entities) do
          made_in[entity.name] = true
        end
        assert.are.same({true, true, true}, {made_in["stone-furnace"], made_in["oil-refinery"], made_in["chemical-plant"]})
      end)
    end)

    describe("sulfur, which takes a second fluid that nothing makes: water, which comes in by a pipe", function()
      -- 30 water and 30 petroleum gas make 2 sulfur in 1 s, listed water first. The boxes of the plant are as above: the first takes
      -- the first fluid of the recipe (the second when `fluidbox_index` says so).
      local function sulfur(changes)
        return a_recipe(builders.merged({
          energy = 1, ingredients = {fluid_of(30, "water"), fluid_of(30, "petroleum-gas")}, products = {amount_of(2, "sulfur")}, category = "chemistry",
        }, changes))
      end

      -- The game with the recipe of sulfur given (the one above by default) and the other changes.
      local function sulfur_game(recipe, changes)
        return fuel_game(builders.merged({recipes = {["basic-oil-processing"] = gas, ["sulfur"] = recipe or sulfur{}}}, changes))
      end

      local function chemical_plants(result)
        return builders.entities_named(result.entities, "chemical-plant")
      end

      local function sulfur_catalog()
        local entries = catalog()
        entries["chemical-plant"] = {
          kind = "machine", width = 3, height = 3, needs_power = true,
          fluid_connections = {water = {{x = 0, y = -1}}, gas = {{x = 2, y = -1}}},
        }
        return entries
      end

      it("builds the refineries and the plants with the recipe set, and the pipes of both fluids", function()
        _G.prototypes = sulfur_game()

        local result = generator.generate("sulfur", 200)

        -- 100.8 a minute from each plant (two output inserters, which wind the belt): 2 plants for 200, from 3,024 gas, which takes 6 refineries
        assert.are.same({2, 6, "sulfur"}, {#chemical_plants(result), count_named(result.entities, "oil-refinery"), chemical_plants(result)[1].recipe})
        assert.are.equal(2, count_named(result.entities, "pipe-to-ground")) -- under the pipes of the gas between the first plant and the second
      end)

      it("mirrors the first plant, whose box that takes the gas is the second, which is at the top row of a plant facing west", function()
        _G.prototypes = sulfur_game()

        local plants = chemical_plants(generator.generate("sulfur", 200))

        assert.are.same({true, nil}, {plants[1].mirror, plants[2].mirror})
      end)

      it("mirrors the other when the recipe puts the gas in the first box (a fluidbox_index)", function()
        local swapped = sulfur{ingredients = {fluid_of(30, "water"), fluid_of(30, "petroleum-gas")}}
        swapped.ingredients[1].fluidbox_index, swapped.ingredients[2].fluidbox_index = 2, 1
        _G.prototypes = sulfur_game(swapped)

        local plants = chemical_plants(generator.generate("sulfur", 200))

        assert.are.same({nil, true}, {plants[1].mirror, plants[2].mirror})
      end)

      it("builds a blueprint that passes the validator: the water and the gas are two networks of pipes", function()
        _G.prototypes = sulfur_game()

        local result = generator.generate("sulfur", 300)

        assert.are.same({}, validator.validate(result.entities, sulfur_catalog()))
      end)

      it("says what it makes and the crude oil and the water it takes in a minute", function()
        _G.prototypes = sulfur_game()

        local result = generator.generate("sulfur", 100)

        assert.are.same({"blueprint-generation.generated", "100.8", {"item-name.sulfur"}}, {result.message[1], result.message[2], result.message[3]})
        assert.are.same({"fluid-name.crude-oil"}, result.message[4][2][3])
        assert.are.same({"fluid-name.water"}, result.message[4][4][3])
      end)

      it("takes both pipes that come in to the top left corner, the water on the top row, and leaves the tile west of each free of lamps", function()
        _G.prototypes = sulfur_game()

        local result = generator.generate("sulfur", 100, fake_force{})

        local ends, west_lamps = {}, 0
        for _, pipe in ipairs(builders.entities_named(result.entities, "pipe")) do
          local tile = grid.top_left_tile(pipe.position)
          if tile.x == 0 and tile.y < 0 then
            ends[#ends + 1] = tile.y
          end
        end
        for _, lamp in ipairs(builders.entities_named(result.entities, "small-lamp")) do
          local tile = grid.top_left_tile(lamp.position)
          west_lamps = west_lamps + ((tile.x == -1 and (tile.y == -1 or tile.y == -4)) and 1 or 0)
        end
        table.sort(ends)
        assert.are.same({{-4, -1}, 0}, {ends, west_lamps})
      end)

      it("keeps the tile west of each entry free of lamps, where the player joins the pipe", function()
        _G.prototypes = sulfur_game()
        local lights = require("scripts.lights")
        local add, told = lights.add, nil
        lights.add = function(entities, options) told = options return add(entities, options) end

        generator.generate("sulfur", 100, fake_force{})
        lights.add = add

        assert.are.same({{x = -3, y = -1}, {x = -3, y = -4}}, told.free_tiles)
      end)

      it("puts a display panel with each fluid that comes in at the north end, once the force has unlocked the panel", function()
        _G.prototypes = sulfur_game()

        local result = generator.generate("sulfur", 100, fake_force{})

        local icons = {}
        for _, panel in ipairs(builders.entities_named(result.entities, "display-panel")) do
          icons[#icons + 1] = panel.icon.type .. " " .. panel.icon.name
        end
        table.sort(icons)
        assert.are.same({"fluid crude-oil", "fluid water"}, icons)
      end)

      it("names the most one blueprint makes: as many plants as the two lanes of the belt carry, 8 of 100.8", function()
        _G.prototypes = sulfur_game()

        assert.are.same({"blueprint-generation.max-rate", "806.4"}, generator.max_rate_message("sulfur"))
      end)

      it("refuses a plant whose connections that take a fluid are not at its top and bottom rows", function()
        local middle = {
          {production_type = "input", position = {x = -1, y = -1}, direction = north}, {production_type = "input", position = {x = 0, y = -1}, direction = north},
          {production_type = "output", position = {x = -1, y = 1}, direction = south}, {production_type = "output", position = {x = 1, y = 1}, direction = south},
        }
        _G.prototypes = sulfur_game(nil, {machines = {
          ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = REFINERY_BOXES},
          ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = middle},
        }})

        local result, error_message = generator.generate("sulfur", 100)

        assert.are.same({nil, {"blueprint-generation.error-fluid-row-pipes", {"item-name.sulfur"}}}, {result, error_message})
      end)

      it("refuses a recipe that puts both fluids in the same box", function()
        local clash = sulfur{ingredients = {fluid_of(30, "water"), fluid_of(30, "petroleum-gas")}}
        clash.ingredients[1].fluidbox_index, clash.ingredients[2].fluidbox_index = 1, 1
        _G.prototypes = sulfur_game(clash)

        local result, error_message = generator.generate("sulfur", 100)

        assert.are.same({nil, {"blueprint-generation.error-fluid-row-pipes", {"item-name.sulfur"}}}, {result, error_message})
      end)

      it("stops with a message when the game has no pipe to ground", function()
        _G.prototypes = sulfur_game(nil, {missing_entities = {"pipe-to-ground"}})

        local result, error_message = generator.generate("sulfur", 100)

        assert.are.same({nil, {"blueprint-generation.error-missing-prototype"}}, {result, error_message})
      end)

      it("refuses a recipe whose two fluids the config has a recipe for each, which the layout does not take", function()
        _G.prototypes = sulfur_game()
        config.fluid_makers["water"] = {"basic-oil-processing"}

        local result, error_message = generator.generate("sulfur", 100)
        config.fluid_makers["water"] = nil

        assert.are.same({nil, {"blueprint-generation.error-fluid-row-recipe", {"item-name.sulfur"}}}, {result, error_message})
      end)

      it("names the first fluid when no recipe makes either, which have to come from somewhere", function()
        local raw = sulfur{ingredients = {fluid_of(30, "water"), fluid_of(30, "crude-oil")}}
        _G.prototypes = sulfur_game(raw)

        local result, error_message = generator.generate("sulfur", 100)

        assert.are.same({nil, {"blueprint-generation.error-no-recipe", {"fluid-name.water"}}}, {result, error_message})
      end)

      it("refuses a plant that burns fuel, whose poles beside the inserters do not reach it", function()
        _G.prototypes = sulfur_game(nil, {machines = {
          ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = REFINERY_BOXES},
          ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = PLANT_BOXES, burns = {"chemical"}},
        }})

        local result, error_message = generator.generate("sulfur", 100)

        assert.are.same({nil, {"blueprint-generation.error-unsupported-energy"}}, {result, error_message})
      end)

      it("does not take a recipe with no ingredients at all for a plant", function()
        local free = sulfur{ingredients = {}}
        _G.prototypes = sulfur_game(free)

        local ok = pcall(generator.generate, "sulfur", 100)

        assert.is_true(ok)
      end)

      it("refuses a recipe that takes three fluids", function()
        local three = sulfur{ingredients = {fluid_of(30, "water"), fluid_of(30, "petroleum-gas"), fluid_of(1, "crude-oil")}}
        _G.prototypes = sulfur_game(three)

        local result, error_message = generator.generate("sulfur", 100)

        assert.are.same({nil, {"blueprint-generation.error-fluid-single-input", {"item-name.sulfur"}}}, {result, error_message})
      end)
    end)

    it("stops with a message when the game gives a connection of the plant that is not at the edge of the machine", function()
      local wrong = {{production_type = "input", position = {x = 0, y = 0}, direction = north}}
      _G.prototypes = fuel_game{machines = {
        ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = REFINERY_BOXES},
        ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = wrong},
      }}

      local generate = function() generator.generate("solid-fuel-from-petroleum-gas", 100) end

      assert.has_error(generate)
    end)
  end)
end)
