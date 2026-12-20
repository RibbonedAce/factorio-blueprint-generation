-- spec/generator/kinds/belts_fluid_spec.lua
-- Recipes on belts whose last step takes a fluid through a pipe (scripts/generator/kinds/belts.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")
local tracer = require("spec.support.belt_tracer")
local grid = require("scripts.grid")
local helpers = require("spec.support.generator_helpers")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local fake_force = builders.fake_force
local amount_of = builders.amount_of
local fluid_of = builders.fluid_of
local entities_named = builders.entities_named
local count_named = builders.count_named
local ready_message = helpers.ready_message
local ready_message_with_belts = helpers.ready_message_with_belts

describe("generator", function()
  describe("a recipe that takes a fluid, so the machines of the last step have a pipe in the middle row of their input side", function()
    -- Concrete: 1 iron stick, 5 stone bricks and 100 water make 10 concrete in 10 s. An assembling machine 2 (speed 0.75, 3x3)
    -- crafts every 13.33 s, so it makes 45 concrete a minute from 27 items, which one plain inserter (50.4 a minute) moves. A
    -- furnace makes 18.75 bricks a minute from 37.5 stone; an assembling machine 1 (speed 0.5) makes 2 sticks every second.
    -- 90 concrete a minute is 2 machines, 9 crafts: 9 sticks and 45 bricks, so 4.5 plates, 90 stone and 900 water a minute.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local brick = a_recipe{energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}, category = "smelting"}
    local stick = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(2, "iron-stick")}}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
    local copper_plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}, category = "smelting"}
    local cable = a_recipe{energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}

    -- A recipe for concrete, in the category of the machines that take a fluid.
    local function concrete_of(ingredients, energy)
      return a_recipe{energy = energy or 10, ingredients = ingredients, products = {amount_of(10, "concrete")}, category = "crafting-with-fluid"}
    end

    local concrete = concrete_of{amount_of(1, "iron-stick"), amount_of(5, "stone-brick"), fluid_of(100, "water")}
    local base_recipes = {["iron-plate"] = plate, ["stone-brick"] = brick, ["iron-stick"] = stick, ["concrete"] = concrete}

    -- The game with an assembling machine 1 and an assembling machine 2, which has a fluid input unless `options.fluid_input` is false
    -- (or the fluid boxes of `options.fluid_boxes`), and an assembling machine 3 (speed 1.25, a fluid input too) when `options.third` is true.
    local function concrete_game(options)
      options = options or {}
      local machines = {
        ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
        ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, fluid_input = options.fluid_input ~= false, fluid_boxes = options.fluid_boxes},
      }
      if options.third then
        machines["assembling-machine-3"] = a_machine{crafting_speed = 1.25, size = 3, fluid_input = true}
      end
      return fake_prototypes{
        furnace_speed = 1,
        machines = machines,
        recipes = options.recipes or base_recipes,
        missing_entities = options.missing_entities,
      }
    end

    local function catalog()
      local entries = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      entries["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}
      entries["assembling-machine-2"] = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_input = {concrete = true, ["refined-concrete"] = true}} -- it takes no fluid for the sticks
      entries["assembling-machine-3"] = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_input = {concrete = true, ["refined-concrete"] = true}}
      return entries
    end

    local function machines_taking_fluid(entities)
      local found = {}
      for _, entity in ipairs(entities) do
        if entity.recipe == "concrete" then
          found[#found + 1] = entity
        end
      end
      return found
    end

    it("builds an assembling machine 2 for each machine's worth of concrete, and the machines of the steps before it", function()
      _G.prototypes = concrete_game()

      local result = generator.generate("concrete", 90)

      assert.are.same({2, 1, 4}, {
        count_named(result.entities, "assembling-machine-2"), count_named(result.entities, "assembling-machine-1"), count_named(result.entities, "stone-furnace"),
      })
    end)

    it("describes the blueprint with the machines of every step, each after the steps that feed it", function()
      _G.prototypes = concrete_game()

      local result = generator.generate("concrete", 90)

      assert.are.equal("concrete: 90 per minute from 1 x stone-furnace, 1 x assembling-machine-1, 3 x stone-furnace, 2 x assembling-machine-2", result.description)
    end)

    it("takes a fluid box that is for input and output at once as a fluid input", function()
      _G.prototypes = concrete_game{fluid_boxes = {"input-output"}}

      local result = generator.generate("concrete", 90)

      assert.are.equal(2, #machines_taking_fluid(result.entities))
    end)

    it("faces the machines that take the fluid west, where their fluid connection is", function()
      _G.prototypes = concrete_game()

      local result = generator.generate("concrete", 90)

      local west = defines.direction.west
      assert.are.same({west, west}, {machines_taking_fluid(result.entities)[1].direction, machines_taking_fluid(result.entities)[2].direction})
    end)

    it("builds an underground pipe at each end of the pipe of every machine, and a trunk of pipes along the machines", function()
      _G.prototypes = concrete_game()

      local result = generator.generate("concrete", 90)

      assert.are.same({4, 23}, {count_named(result.entities, "pipe-to-ground"), count_named(result.entities, "pipe")}) -- 5 in the trunk, the rest up and west to the pump
    end)

    it("adds the fluid to what the blueprint takes a minute, after the raw items and the fuel", function()
      _G.prototypes = concrete_game()

      local result = generator.generate("concrete", 90)

      assert.are.same(ready_message("concrete", "90", {{"iron-ore", "4.5"}, {"stone", "90"}, {"coal", "3.56"}, {"water", "900", "fluid"}}), result.message)
    end)

    it("builds a blueprint that passes the validator, with the pipes joined to the machines", function()
      _G.prototypes = concrete_game()

      local result = generator.generate("concrete", 90)

      assert.are.same({}, validator.validate(result.entities, catalog()))
    end)

    -- The names of the machines that take the water, in the order of the blueprint.
    local function names_taking_fluid(result)
      local names = {}
      for _, machine in ipairs(machines_taking_fluid(result.entities)) do
        names[#names + 1] = machine.name
      end
      return names
    end

    it("builds the machines that take the fluid with the assembling machine 3 once the force has unlocked it, and the machine of the sticks with it too", function()
      _G.prototypes = concrete_game{third = true}

      local result = generator.generate("concrete", 90, fake_force{})

      -- 90 concrete a minute are two machines at 75 a minute (an assembling machine 2 makes 45); the 9 sticks a minute are one machine more
      assert.are.same({"assembling-machine-3", "assembling-machine-3"}, names_taking_fluid(result))
      assert.are.same({3, 0, 0}, {
        count_named(result.entities, "assembling-machine-3"), count_named(result.entities, "assembling-machine-2"), count_named(result.entities, "assembling-machine-1"),
      })
    end)

    it("builds the machines that take the fluid with the assembling machine 2 when the force has not unlocked the third", function()
      _G.prototypes = concrete_game{third = true}

      local result = generator.generate("concrete", 90, fake_force{locked = {"assembling-machine-3"}})

      assert.are.same({{"assembling-machine-2", "assembling-machine-2"}, 0}, {names_taking_fluid(result), count_named(result.entities, "assembling-machine-3")})
    end)

    it("builds the machines that take the fluid with the assembling machine 2 when the game has no third, and when no force is given", function()
      _G.prototypes = concrete_game()
      local without_third = names_taking_fluid(generator.generate("concrete", 90, fake_force{}))
      _G.prototypes = concrete_game{third = true}

      local without_force = names_taking_fluid(generator.generate("concrete", 90))

      assert.are.same({{"assembling-machine-2", "assembling-machine-2"}, {"assembling-machine-2", "assembling-machine-2"}}, {without_third, without_force})
    end)

    it("builds a blueprint with the assembling machine 3 that passes the validator, with the pipes joined to the machines", function()
      _G.prototypes = concrete_game{third = true}
      local entries = catalog()
      entries[builders.POLES.medium.name] = {kind = "pole", width = 1, height = 1, supply_radius = builders.POLES.medium.supply_distance, wire_reach = builders.POLES.medium.wire_distance}

      local result = generator.generate("concrete", 90, fake_force{})

      assert.are.same({}, validator.validate(result.entities, entries))
    end)

    for _, rate in ipairs({1, 10, 45, 46, 100, 225, 300}) do
      it("builds a blueprint that passes the validator for " .. rate .. " concrete a minute", function()
        _G.prototypes = concrete_game()

        local result = generator.generate("concrete", rate)

        assert.are.same({}, validator.validate(result.entities, catalog()))
      end)
    end

    it("takes the fluid by pipes in the design that brings in one belt of each material, and names the items of its belts without it", function()
      _G.prototypes = concrete_game()

      local result = generator.generate("concrete", 90, fake_force{})

      assert.are.same(
        ready_message_with_belts("concrete", "90", {{"iron-ore", "4.5"}, {"stone", "90"}, {"coal", "3.56"}, {"water", "900", "fluid"}}, {"coal", "stone", "iron-ore"}),
        result.message)
    end)

    it("builds a blueprint that passes the validator in the design that brings in one belt of each material", function()
      _G.prototypes = concrete_game()
      local entries = catalog()
      entries[builders.POLES.medium.name] = {kind = "pole", width = 1, height = 1, supply_radius = builders.POLES.medium.supply_distance, wire_reach = builders.POLES.medium.wire_distance}

      local result = generator.generate("concrete", 90, fake_force{})

      assert.are.same({}, validator.validate(result.entities, entries))
    end)

    it("puts one pump, with a pole, in the corner where the belts come in: the west end of the pipe along the top", function()
      _G.prototypes = concrete_game()

      local result = generator.generate("concrete", 90)

      local belt_left = math.huge
      for _, belt in ipairs(entities_named(result.entities, "transport-belt")) do
        belt_left = math.min(belt_left, grid.top_left_tile(belt.position).x)
      end
      local pump = entities_named(result.entities, "pump")[1]
      assert.are.same({1, 1, belt_left}, {count_named(result.entities, "pump"), count_named(result.entities, "small-electric-pole") > 0 and 1 or 0, grid.top_left_tile(pump.position, 2, 1).x})
    end)

    it("tells the lamps to keep the tile behind the pump free, which is where the water comes in", function()
      _G.prototypes = concrete_game()
      local lights = require("scripts.lights")
      local original, told = lights.add, nil
      local function spying(entities, options)
        told = options
        return original(entities, options)
      end

      builders.with_replaced(lights, "add", spying, function() generator.generate("concrete", 90, fake_force{}) end)

      assert.are.same({{"transport-belt", "underground-belt"}, {"pump"}}, {told.belts, told.inlets})
    end)

    describe("an iron ore next to the bricks, as the game's concrete takes them: the raw item rides the lane the bricks leave free", function()
      local ore_concrete = concrete_of{amount_of(1, "iron-ore"), amount_of(5, "stone-brick"), fluid_of(100, "water")}
      local ore_recipes = {["stone-brick"] = brick, ["concrete"] = ore_concrete}

      it("builds the machines of both steps: furnaces for the bricks, assembling machines 2 for the concrete", function()
        _G.prototypes = concrete_game{recipes = ore_recipes}

        local result = generator.generate("concrete", 90)

        assert.are.same({2, 0, 3}, {
          count_named(result.entities, "assembling-machine-2"), count_named(result.entities, "assembling-machine-1"), count_named(result.entities, "stone-furnace"),
        }) -- 9 crafts a minute of 45 bricks: 2.4 furnaces
      end)

      it("adds up the stone for the bricks, the ore of the recipe, the coal of the furnaces and the water", function()
        _G.prototypes = concrete_game{recipes = ore_recipes}

        local result = generator.generate("concrete", 90)

        assert.are.same(ready_message("concrete", "90", {{"stone", "90"}, {"iron-ore", "9"}, {"coal", "3.24"}, {"water", "900", "fluid"}}), result.message)
      end)

      it("builds a blueprint that passes the validator, with the pipes joined to the machines", function()
        _G.prototypes = concrete_game{recipes = ore_recipes}

        local result = generator.generate("concrete", 90)

        assert.are.same({}, validator.validate(result.entities, catalog()))
      end)

      it("builds a blueprint that passes the validator in the design that brings in one belt of each material, which names its belts", function()
        _G.prototypes = concrete_game{recipes = ore_recipes}
        local entries = catalog()
        entries[builders.POLES.medium.name] = {kind = "pole", width = 1, height = 1, supply_radius = builders.POLES.medium.supply_distance, wire_reach = builders.POLES.medium.wire_distance}

        local result = generator.generate("concrete", 90, fake_force{})

        assert.are.same({{}, ready_message_with_belts("concrete", "90", {{"stone", "90"}, {"iron-ore", "9"}, {"coal", "3.24"}, {"water", "900", "fluid"}}, {"iron-ore", "stone", "coal"})},
          {validator.validate(result.entities, entries), result.message})
      end)
    end)

    describe("a step that takes a fluid inside another that takes one: refined concrete, whose concrete is made in machines with a pipe too", function()
      -- 20 concrete and 8 iron sticks with 100 water make 10 refined concrete in 15 s. The one machine for 20 a minute takes 28 items
      -- for a craft through two inserters (100.8 a minute) and so makes 2.25 crafts, 22.5 a minute: 225 water, and 45 concrete,
      -- 4.5 crafts and 450 water, which is 675 in all.
      local refined = a_recipe{
        energy = 15, ingredients = {amount_of(20, "concrete"), amount_of(8, "iron-stick"), fluid_of(100, "water")},
        products = {amount_of(10, "refined-concrete")}, category = "crafting-with-fluid",
      }
      local refined_recipes = {["iron-plate"] = plate, ["stone-brick"] = brick, ["iron-stick"] = stick, ["concrete"] = concrete, ["refined-concrete"] = refined}

      it("builds the machines of both steps that take the fluid, one pump for the pipes of both, and a blueprint that passes the validator", function()
        _G.prototypes = concrete_game{recipes = refined_recipes}

        local result = generator.generate("refined-concrete", 20)

        assert.are.same({1, {}}, {count_named(result.entities, "pump"), validator.validate(result.entities, catalog())})
      end)

      it("builds the same in the design that brings in one belt of each material", function()
        _G.prototypes = concrete_game{recipes = refined_recipes}
        local entries = catalog()
        entries[builders.POLES.medium.name] = {kind = "pole", width = 1, height = 1, supply_radius = builders.POLES.medium.supply_distance, wire_reach = builders.POLES.medium.wire_distance}

        local result = generator.generate("refined-concrete", 20, fake_force{})

        assert.are.same({1, {}}, {count_named(result.entities, "pump"), validator.validate(result.entities, entries)})
      end)

      it("adds the water of both steps up, after the raw items and the fuel", function()
        _G.prototypes = concrete_game{recipes = refined_recipes}

        local result = generator.generate("refined-concrete", 20)

        local message = result.message
        local water = message[4][#message[4]]
        assert.are.same({"blueprint-generation.raw-amount", "675", {"fluid-name.water"}}, water)
      end)
    end)

    describe("hazard concrete: one ingredient, the concrete, made in a column beside the column of the concrete", function()
      -- 10 concrete a craft make 10 hazard concrete in 0.25 s: an assembling machine 1 (speed 0.5) crafts every 0.5 s, and its two
      -- plain input inserters (100.8 a minute) feed it about 10 crafts a minute, which is 100 hazard concrete from 100 concrete.
      local hazard = a_recipe{energy = 0.25, ingredients = {amount_of(10, "concrete")}, products = {amount_of(10, "hazard-concrete")}}
      local hazard_recipes = {["iron-plate"] = plate, ["stone-brick"] = brick, ["iron-stick"] = stick, ["concrete"] = concrete, ["hazard-concrete"] = hazard}

      it("builds the machines of the concrete and of the hazard concrete, with one pump for the pipes of the concrete", function()
        _G.prototypes = concrete_game{recipes = hazard_recipes}

        local result = generator.generate("hazard-concrete", 90)

        -- two assembling machines 2 for the concrete, one assembling machine 1 for the iron sticks and one for the hazard concrete
        assert.are.same({2, 2, 1}, {count_named(result.entities, "assembling-machine-2"), count_named(result.entities, "assembling-machine-1"), count_named(result.entities, "pump")})
      end)

      it("builds a blueprint that passes the validator", function()
        _G.prototypes = concrete_game{recipes = hazard_recipes}

        local result = generator.generate("hazard-concrete", 90)

        assert.are.same({}, validator.validate(result.entities, catalog()))
      end)

      it("builds a blueprint that passes the validator in the design that brings in one belt of each material", function()
        _G.prototypes = concrete_game{recipes = hazard_recipes}
        local entries = catalog()
        entries[builders.POLES.medium.name] = {kind = "pole", width = 1, height = 1, supply_radius = builders.POLES.medium.supply_distance, wire_reach = builders.POLES.medium.wire_distance}

        local result = generator.generate("hazard-concrete", 90, fake_force{})

        assert.are.same({}, validator.validate(result.entities, entries))
      end)

      it("adds up the water of the concrete, which is all the hazard concrete takes", function()
        _G.prototypes = concrete_game{recipes = hazard_recipes}

        local result = generator.generate("hazard-concrete", 90)

        assert.are.same({"blueprint-generation.raw-amount", "900", {"fluid-name.water"}}, result.message[4][#result.message[4]])
      end)

      it("builds refined hazard concrete the same way, on top of the refined concrete of two columns that take a fluid", function()
        local refined = a_recipe{
          energy = 15, ingredients = {amount_of(20, "concrete"), amount_of(8, "iron-stick"), fluid_of(100, "water")},
          products = {amount_of(10, "refined-concrete")}, category = "crafting-with-fluid",
        }
        local refined_hazard = a_recipe{energy = 0.25, ingredients = {amount_of(10, "refined-concrete")}, products = {amount_of(10, "refined-hazard-concrete")}}
        _G.prototypes = concrete_game{recipes = {
          ["iron-plate"] = plate, ["stone-brick"] = brick, ["iron-stick"] = stick, ["concrete"] = concrete, ["refined-concrete"] = refined,
          ["refined-hazard-concrete"] = refined_hazard,
        }}

        local result = generator.generate("refined-hazard-concrete", 20)

        assert.are.same({1, {}}, {count_named(result.entities, "pump"), validator.validate(result.entities, catalog())})
      end)
    end)

    describe("more than two items: two woven belts, one inserter on each", function()
      -- A heavy concrete that takes a gear too: the stick and the brick ride belt a, the gear belt b (three lanes in all).
      local heavy = concrete_of{amount_of(1, "iron-stick"), amount_of(5, "stone-brick"), amount_of(1, "iron-gear-wheel"), fluid_of(100, "water")}
      local heavy_recipes = {["iron-plate"] = plate, ["stone-brick"] = brick, ["iron-stick"] = stick, ["iron-gear-wheel"] = gear, ["concrete"] = heavy}

      it("builds it when the force has the splitter and the underground belt, a blueprint that passes the validator", function()
        _G.prototypes = concrete_game{recipes = heavy_recipes}

        local result = generator.generate("concrete", 90, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog()))
      end)

      it("builds it with a pipe at every machine", function()
        _G.prototypes = concrete_game{recipes = heavy_recipes}

        local result = generator.generate("concrete", 90, fake_force{})

        assert.are.equal(2 * #machines_taking_fluid(result.entities), count_named(result.entities, "pipe-to-ground"))
      end)

      it("refuses it when the blueprint cannot weave belts, naming the item", function()
        _G.prototypes = concrete_game{recipes = heavy_recipes}

        local result, error_message = generator.generate("concrete", 90)

        assert.is_nil(result)
        assert.are.same({"blueprint-generation.error-fluid-needs-weave", {"item-name.concrete"}}, error_message)
      end)

      it("builds it for four items, two on each belt, a blueprint that passes the validator", function()
        local four = concrete_of{amount_of(1, "iron-stick"), amount_of(5, "stone-brick"), amount_of(1, "iron-gear-wheel"), amount_of(1, "copper-cable"), fluid_of(100, "water")}
        _G.prototypes = concrete_game{recipes = {
          ["iron-plate"] = plate, ["copper-plate"] = copper_plate, ["stone-brick"] = brick, ["iron-stick"] = stick, ["iron-gear-wheel"] = gear,
          ["copper-cable"] = cable, ["concrete"] = four,
        }}

        local result = generator.generate("concrete", 90, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog()))
      end)

      it("builds it with one inserter on each belt, however much the machines could eat: they run slower instead", function()
        -- 1 s a craft: a machine would eat 270 items a minute from belt a, which one plain inserter (50.4) is far from, so the
        -- machines are slower and 400 concrete a minute takes two of them (a planner that gave belt a a second inserter would need one)
        local quick = concrete_of({amount_of(1, "iron-stick"), amount_of(5, "stone-brick"), amount_of(1, "iron-gear-wheel"), fluid_of(100, "water")}, 1)
        _G.prototypes = concrete_game{recipes = {["iron-plate"] = plate, ["stone-brick"] = brick, ["iron-stick"] = stick, ["iron-gear-wheel"] = gear, ["concrete"] = quick}}

        local result = generator.generate("concrete", 400, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog()))
      end)
    end)

    describe("one made ingredient and a fluid: the step takes a column of its own, with room for its pipes", function()
      -- 5 stone bricks and 100 water make 10 concrete in 10 s: one belt, with the bricks on it, goes to the machines that take the water.
      local bricks_only = concrete_of{amount_of(5, "stone-brick"), fluid_of(100, "water")}
      local bricks_recipes = {["stone-brick"] = brick, ["concrete"] = bricks_only}

      -- What the belt tracer finds wrong with the lanes of the concrete made from bricks and water: the furnaces make the bricks from stone, which the
      -- player supplies, and the machines that take the water eat them.
      local function lane_problems(entities, belts)
        local options = {
          machines = {["stone-furnace"] = {size = 2, eats = {"stone"}, makes = "stone-brick"}, ["assembling-machine-2"] = {size = 3, eats = {"stone-brick"}, makes = "concrete"}},
          raw = {["stone-furnace"] = true}, product = "concrete",
        }
        if belts then
          local rows = {}
          for _, belt in ipairs(builders.entities_named(entities, "transport-belt")) do
            local tile = grid.top_left_tile(belt.position)
            if tile.x == 0 then
              rows[#rows + 1] = tile.y
            end
          end
          table.sort(rows)
          options.underground_reach, options.raw_lanes, options.supplies = 5, {["stone-furnace"] = {"stone", "coal"}}, {}
          for index, item in ipairs(belts) do
            options.supplies[index] = {x = 0, y = rows[index], item = item}
          end
        end
        return tracer.problems(entities, options)
      end

      it("builds the machines of the concrete, one pump for their pipes, and a blueprint that passes the validator", function()
        _G.prototypes = concrete_game{recipes = bricks_recipes}

        local result = generator.generate("concrete", 90)

        assert.are.same({1, {}}, {count_named(result.entities, "pump"), validator.validate(result.entities, catalog())})
      end)

      it("builds the same in the design that brings in one belt of each material", function()
        _G.prototypes = concrete_game{recipes = bricks_recipes}
        local entries = catalog()
        entries[builders.POLES.medium.name] = {kind = "pole", width = 1, height = 1, supply_radius = builders.POLES.medium.supply_distance, wire_reach = builders.POLES.medium.wire_distance}

        local result = generator.generate("concrete", 90, fake_force{})

        assert.are.same({1, {}}, {count_named(result.entities, "pump"), validator.validate(result.entities, entries)})
      end)

      it("carries the bricks to the machines that take the water, in both designs of the belts: the belt tracer finds nothing wrong", function()
        _G.prototypes = concrete_game{recipes = bricks_recipes}

        local original = generator.generate("concrete", 90)
        local new = generator.generate("concrete", 90, fake_force{})

        assert.are.same({}, lane_problems(original.entities))
        assert.are.same({}, lane_problems(new.entities, builders.belts_named(new.message)))
      end)

      it("builds the step inside another step too, where it is a column that the column of that step eats from", function()
        local wrapped = a_recipe{energy = 0.5, ingredients = {amount_of(1, "concrete"), amount_of(1, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
        _G.prototypes = concrete_game{recipes = {["iron-plate"] = plate, ["stone-brick"] = brick, ["concrete"] = bricks_only, ["iron-gear-wheel"] = wrapped}}

        local result = generator.generate("iron-gear-wheel", 10)

        assert.are.same({1, {}}, {count_named(result.entities, "pump"), validator.validate(result.entities, catalog())})
      end)
    end)

    describe("refused", function()
      local function refusal_for(game_options, rate, force)
        _G.prototypes = concrete_game(game_options)
        local result, error_message = generator.generate("concrete", rate or 90, force)
        assert.is_nil(result)
        return error_message
      end

      it("refuses a recipe that takes two fluids", function()
        local two_fluids = concrete_of{amount_of(1, "iron-stick"), amount_of(5, "stone-brick"), fluid_of(100, "water"), fluid_of(10, "steam")}

        local error_message = refusal_for{recipes = {["iron-plate"] = plate, ["stone-brick"] = brick, ["iron-stick"] = stick, ["concrete"] = two_fluids}}

        assert.are.same({"blueprint-generation.error-fluid-unsupported", {"item-name.concrete"}}, error_message)
      end)

      it("refuses a machine that has no fluid input", function()
        local error_message = refusal_for{fluid_input = false}

        assert.are.same({"blueprint-generation.error-fluid-unsupported", {"item-name.concrete"}}, error_message)
      end)

      it("refuses a machine whose only fluid box is for output: it gives a fluid and takes none", function()
        local error_message = refusal_for{fluid_boxes = {"output"}}

        assert.are.same({"blueprint-generation.error-fluid-unsupported", {"item-name.concrete"}}, error_message)
      end)

      it("refuses a recipe with five items, which two belts do not carry", function()
        local five = concrete_of{
          amount_of(1, "iron-stick"), amount_of(5, "stone-brick"), amount_of(1, "iron-gear-wheel"), amount_of(1, "copper-cable"), amount_of(1, "iron-plate"),
          fluid_of(100, "water"),
        }
        local recipes = {
          ["iron-plate"] = plate, ["copper-plate"] = copper_plate, ["stone-brick"] = brick, ["iron-stick"] = stick, ["iron-gear-wheel"] = gear,
          ["copper-cable"] = cable, ["concrete"] = five,
        }

        local error_message = refusal_for({recipes = recipes}, 90, fake_force{})

        assert.are.same({"blueprint-generation.error-fluid-unsupported", {"item-name.concrete"}}, error_message)
      end)

      it("refuses a game that has no pipe", function()
        local error_message = refusal_for{missing_entities = {"pipe"}}

        assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
      end)

      it("refuses a game that has no underground pipe", function()
        local error_message = refusal_for{missing_entities = {"pipe-to-ground"}}

        assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
      end)

      it("refuses a game that has no pump", function()
        local error_message = refusal_for{missing_entities = {"pump"}}

        assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
      end)
    end)
  end)
end)
