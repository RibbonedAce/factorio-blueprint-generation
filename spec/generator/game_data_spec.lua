-- spec/generator/game_data_spec.lua
-- What the generator builds with, read from the game and the force (scripts/generator/game_data.lua): fuel, machine tiers, lamps, poles.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local config = require("scripts.config")
local validator = require("spec.support.blueprint_validator")
local grid = require("scripts.grid")
local helpers = require("spec.support.generator_helpers")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local fake_force = builders.fake_force
local amount_of = builders.amount_of
local count_named = builders.count_named
local layout_given = helpers.layout_given

describe("generator", function()
  describe("the machine's energy source", function()
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

    it("builds when a burner machine accepts the fuel's category after another category", function()
      _G.prototypes = fake_prototypes{
        machines = {["stone-furnace"] = a_machine{crafting_speed = 1, size = 2, burns = {"aaa-fuel", "chemical"}}},
        recipes = {["iron-plate"] = plate},
      }

      local result = generator.generate("iron-plate", 50)

      assert.are.equal(3, count_named(result.entities, "stone-furnace"))
    end)

    it("builds when a burner machine accepts the fuel's category before another category", function()
      _G.prototypes = fake_prototypes{
        machines = {["stone-furnace"] = a_machine{crafting_speed = 1, size = 2, burns = {"chemical", "zzz-fuel"}}},
        recipes = {["iron-plate"] = plate},
      }

      local result = generator.generate("iron-plate", 50)

      assert.are.equal(3, count_named(result.entities, "stone-furnace"))
    end)

    it("refuses the machine when it cannot burn the configured fuel", function()
      _G.prototypes = fake_prototypes{
        machines = {["stone-furnace"] = a_machine{crafting_speed = 1, size = 2, burns = {"nuclear"}}},
        recipes = {["iron-plate"] = plate},
      }

      local result, error_message = generator.generate("iron-plate", 50)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-fuel-mismatch", {"entity-name.stone-furnace"}}, error_message)
    end)

    it("refuses the machine when it accepts no fuel at all", function()
      _G.prototypes = fake_prototypes{
        machines = {["stone-furnace"] = a_machine{crafting_speed = 1, size = 2, burns = {}}},
        recipes = {["iron-plate"] = plate},
      }

      local result, error_message = generator.generate("iron-plate", 50)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-fuel-mismatch", {"entity-name.stone-furnace"}}, error_message)
    end)

    it("refuses the machine when it is electric but the config names a fuel", function()
      _G.prototypes = fake_prototypes{
        machines = {["stone-furnace"] = a_machine{crafting_speed = 1, size = 2}},
        recipes = {["iron-plate"] = plate},
      }

      local result, error_message = generator.generate("iron-plate", 50)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-fuel-mismatch", {"entity-name.stone-furnace"}}, error_message)
    end)

    it("refuses the machine when it burns fuel but the config names none", function()
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3, burns = {"chemical"}}},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 60)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-fuel-mismatch", {"entity-name.assembling-machine-1"}}, error_message)
    end)

    it("refuses the machine when its energy source is neither electric nor burner", function()
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3, heat = true}},
        recipes = {["iron-gear-wheel"] = gear},
      }

      local result, error_message = generator.generate("iron-gear-wheel", 60)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-unsupported-energy"}, error_message)
    end)
  end)

  describe("the assembling machine 2, once the force has unlocked it", function()
    -- A recipe that takes 3 s a craft, so the machine's speed decides how many there are: 10 a minute from an
    -- assembling machine 1 (speed 0.5), 15 from an assembling machine 2 (0.75). One plate in, one pipe out,
    -- which the inserters keep up with in either.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local slow_pipe = a_recipe{energy = 3, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}

    local function pipe_game(with_assembler_2)
      local machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}}
      if with_assembler_2 then
        machines["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3}
      end
      return fake_prototypes{furnace_speed = 1, machines = machines, recipes = {["iron-plate"] = plate, ["pipe"] = slow_pipe}}
    end

    -- How many assembling machines 1 and 2 the blueprint has.
    local function assemblers(result)
      return {count_named(result.entities, "assembling-machine-1"), count_named(result.entities, "assembling-machine-2")}
    end

    it("builds with it, and with fewer machines than the assembling machine 1 takes", function()
      _G.prototypes = pipe_game(true)

      local result = generator.generate("pipe", 30, fake_force{})

      assert.are.same({0, 2}, assemblers(result))
    end)

    it("sets the recipe on it", function()
      _G.prototypes = pipe_game(true)

      local result = generator.generate("pipe", 30, fake_force{})

      local recipes = {}
      for _, entity in ipairs(result.entities) do
        if entity.name == "assembling-machine-2" then
          recipes[#recipes + 1] = entity.recipe
        end
      end
      assert.are.same({"pipe", "pipe"}, recipes)
    end)

    it("builds with the assembling machine 1 when the force has not unlocked it", function()
      _G.prototypes = pipe_game(true)

      local result = generator.generate("pipe", 30, fake_force{locked = {"assembling-machine-2"}})

      assert.are.same({3, 0}, assemblers(result))
    end)

    it("builds with the assembling machine 1 when the game has no assembling machine 2", function()
      _G.prototypes = pipe_game(false)

      local result = generator.generate("pipe", 30, fake_force{})

      assert.are.same({3, 0}, assemblers(result))
    end)

    it("builds with the assembling machine 1 when no force is given", function()
      _G.prototypes = pipe_game(true)

      local result = generator.generate("pipe", 30)

      assert.are.same({3, 0}, assemblers(result))
    end)

    it("builds a blueprint that passes the validator, with every machine fed, emptied and powered", function()
      _G.prototypes = pipe_game(true)
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-2"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("pipe", 30, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("builds the machines of the other steps the same, so the furnaces of the plates do not change", function()
      _G.prototypes = pipe_game(true)

      local with, without = generator.generate("pipe", 30, fake_force{}), generator.generate("pipe", 30, fake_force{locked = {"assembling-machine-2"}})

      assert.are.equal(count_named(without.entities, "stone-furnace"), count_named(with.entities, "stone-furnace"))
    end)
  end)

  describe("the tiers of a building: the last that the force has unlocked builds", function()
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local slow_pipe = a_recipe{energy = 3, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}

    -- The game has the assembling machines 1, 2 and a 3, which the config gets as a third tier for the test.
    local function three_assemblers(size_of_3)
      local machines = {
        ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
        ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3},
        ["assembling-machine-3"] = a_machine{crafting_speed = 1.25, size = size_of_3 or 3},
      }
      return fake_prototypes{furnace_speed = 1, machines = machines, recipes = {["iron-plate"] = plate, ["pipe"] = slow_pipe}}
    end

    -- Which of the assembling machines the blueprint is built with.
    local function assemblers(result)
      return {count_named(result.entities, "assembling-machine-1") > 0, count_named(result.entities, "assembling-machine-2") > 0,
        count_named(result.entities, "assembling-machine-3") > 0}
    end

    before_each(function()
      table.insert(config.machines.crafting.tiers, "assembling-machine-3")
    end)

    after_each(function()
      table.remove(config.machines.crafting.tiers)
    end)

    it("builds with the third tier when the force has unlocked all of them", function()
      _G.prototypes = three_assemblers()

      local result = generator.generate("pipe", 30, fake_force{})

      assert.are.same({false, false, true}, assemblers(result))
    end)

    it("builds with the second tier when the third is locked", function()
      _G.prototypes = three_assemblers()

      local result = generator.generate("pipe", 30, fake_force{locked = {"assembling-machine-3"}})

      assert.are.same({false, true, false}, assemblers(result))
    end)

    it("builds with the first tier when the second and the third are locked", function()
      _G.prototypes = three_assemblers()

      local result = generator.generate("pipe", 30, fake_force{locked = {"assembling-machine-2", "assembling-machine-3"}})

      assert.are.same({true, false, false}, assemblers(result))
    end)

    it("builds with the third tier when only the second is locked: the best the force has unlocked", function()
      _G.prototypes = three_assemblers()

      local result = generator.generate("pipe", 30, fake_force{locked = {"assembling-machine-2"}})

      assert.are.same({false, false, true}, assemblers(result))
    end)

    it("builds with a machine tier of another size than the first: the size is the game's to say", function()
      _G.prototypes = three_assemblers(2)

      local result = generator.generate("pipe", 30, fake_force{})

      assert.are.same({false, false, true}, assemblers(result))
    end)

    it("builds with a pole tier of another size than the first", function()
      _G.prototypes = three_assemblers()
      _G.prototypes.entity["medium-electric-pole"].tile_width = 3

      local result = generator.generate("pipe", 30, fake_force{})

      assert.is_true(count_named(result.entities, "medium-electric-pole") > 0)
    end)

    it("builds with a belt tier whose pieces are of another size than the first's", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1, fast_belts = true, machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["pipe"] = slow_pipe},
      }
      _G.prototypes.entity["fast-splitter"].tile_width = 2

      local result = generator.generate("pipe", 30, fake_force{})

      assert.is_true(count_named(result.entities, "fast-transport-belt") > 0)
    end)
  end)

  describe("the steel furnace, once the force has unlocked it", function()
    -- A stone furnace makes 18.75 plates a minute from 3.2 s; the steel furnace, at twice the speed, 37.5.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}

    local function plate_game(steel_furnace)
      local machines = {}
      if steel_furnace then
        machines["steel-furnace"] = steel_furnace
      end
      return fake_prototypes{furnace_speed = 1, machines = machines, recipes = {["iron-plate"] = plate}}
    end

    local function a_steel_furnace()
      return a_machine{type = "furnace", crafting_speed = 2, size = 2, burns = {"chemical"}}
    end

    -- How many stone furnaces and steel furnaces the blueprint has.
    local function furnaces(result)
      return {count_named(result.entities, "stone-furnace"), count_named(result.entities, "steel-furnace")}
    end

    it("builds with it, and with half as many furnaces as the stone furnace takes", function()
      _G.prototypes = plate_game(a_steel_furnace())

      local result = generator.generate("iron-plate", 75, fake_force{})

      assert.are.same({0, 2}, furnaces(result)) -- 75 / 37.5; the stone furnaces would be 4
    end)

    it("leaves the recipe to the furnace, which picks its own", function()
      _G.prototypes = plate_game(a_steel_furnace())

      local result = generator.generate("iron-plate", 75, fake_force{})

      local recipes = {}
      for _, entity in ipairs(result.entities) do
        if entity.name == "steel-furnace" then
          recipes[#recipes + 1] = entity.recipe or "none"
        end
      end
      assert.are.same({"none", "none"}, recipes)
    end)

    it("builds with the stone furnace when the force has not unlocked it", function()
      _G.prototypes = plate_game(a_steel_furnace())

      local result = generator.generate("iron-plate", 75, fake_force{locked = {"steel-furnace"}})

      assert.are.same({4, 0}, furnaces(result))
    end)

    it("builds with the stone furnace when the game has no steel furnace", function()
      _G.prototypes = plate_game(nil)

      local result = generator.generate("iron-plate", 75, fake_force{})

      assert.are.same({4, 0}, furnaces(result))
    end)

    it("builds with the stone furnace when no force is given", function()
      _G.prototypes = plate_game(a_steel_furnace())

      local result = generator.generate("iron-plate", 75)

      assert.are.same({4, 0}, furnaces(result))
    end)

    it("builds a blueprint that passes the validator, with every furnace fed, emptied and powered", function()
      _G.prototypes = plate_game(a_steel_furnace())
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["steel-furnace"] = {kind = "machine", width = 2, height = 2, needs_power = false}

      local result = generator.generate("iron-plate", 75, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

  end)

  describe("lamps, put on the blueprint once the force has unlocked the small lamp", function()
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

    local function gear_game(options)
      return fake_prototypes(builders.merged({
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }, options))
    end

    -- The tiles of the lamps of a blueprint.
    local function lamps_of(entities)
      local lamps = {}
      for _, entity in ipairs(entities) do
        if entity.name == "small-lamp" then
          lamps[#lamps + 1] = grid.top_left_tile(entity.position)
        end
      end
      return lamps
    end

    it("puts lamps on a blueprint, more than one when it is long", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 200, fake_force{})

      assert.is_true(#lamps_of(result.entities) > 1)
    end)

    it("puts no two lamps closer than 10 tiles", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 200, fake_force{})

      assert.is_true(builders.closest_pair(lamps_of(result.entities)) >= 10)
    end)

    it("builds a blueprint that passes the validator, every lamp powered and on a tile of its own", function()
      _G.prototypes = gear_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("iron-gear-wheel", 200, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    local without_lamps = {
      {label = "no force is given, so nothing is known to be researched", force = nil},
      {label = "the force has not unlocked the small lamp", force = fake_force{locked = {"small-lamp"}}},
      {label = "the force does not know the recipe of the small lamp", force = fake_force{absent = {"small-lamp"}}},
      {label = "the game has no small lamp", force = fake_force{}, game = {missing_entities = {"small-lamp"}}},
    }

    for _, case in ipairs(without_lamps) do
      it("puts no lamp on the blueprint when " .. case.label, function()
        _G.prototypes = gear_game(case.game)

        local result = generator.generate("iron-gear-wheel", 200, case.force)

        assert.are.equal(0, count_named(result.entities, "small-lamp"))
      end)
    end
  end)

  describe("the medium electric pole, built with once the force has unlocked it", function()
    -- 60 gears a minute are 7 furnaces and an assembler: the poles beside them are what changes.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

    local function gear_game(options)
      return fake_prototypes(builders.merged({
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }, options))
    end

    it("has the poles of the furnaces beside their output side alone, where the pole reaches their input inserters", function()
      _G.prototypes = gear_game()

      local assembler = layout_given("iron-gear-wheel", 60, fake_force{})
      local furnaces = assembler.suppliers[1]

      assert.are.same({true, false}, {furnaces.shape.powered_from_output, assembler.shape.powered_from_output}) -- 3 tiles reach a 2 x 2 machine's input side, not a 3 x 3 one's
    end)

    it("has the poles of the furnaces beside both sides when the small pole is all there is", function()
      _G.prototypes = gear_game()

      local assembler = layout_given("iron-gear-wheel", 60, fake_force{locked = {"medium-electric-pole"}})

      assert.is_false(assembler.suppliers[1].shape.powered_from_output)
    end)

    it("has the poles of the furnaces beside both sides when the medium pole of the game powers only 2.5 tiles", function()
      _G.prototypes = gear_game({medium_pole_supply_distance = 2.5, medium_pole_wire_distance = 7.5})

      local assembler = layout_given("iron-gear-wheel", 60, fake_force{})

      assert.is_false(assembler.suppliers[1].shape.powered_from_output)
    end)

    it("has the poles of the furnaces beside their output side alone in the original design too, once the medium pole is unlocked", function()
      _G.prototypes = gear_game()

      local assembler = layout_given("iron-gear-wheel", 60, fake_force{locked = {"splitter"}})

      assert.is_true(assembler.suppliers[1].shape.powered_from_output)
    end)

    it("builds with fewer medium poles than small poles take, and no small pole", function()
      _G.prototypes = gear_game()

      local result = generator.generate("iron-gear-wheel", 60, fake_force{})

      -- 4 beside the output side of the 7 furnaces, which reach the input inserters too (3 tiles away), and 1 for the assembler: the
      -- pole of its input side is left out, since the furnaces' poles reach its input inserters across the belt (2 tiles away)
      assert.are.same({5, 0}, {count_named(result.entities, "medium-electric-pole"), count_named(result.entities, "small-electric-pole")})
    end)

    it("builds a blueprint that passes the validator, every inserter, machine and lamp powered and the poles wired", function()
      _G.prototypes = gear_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("iron-gear-wheel", 200, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("takes how far the pole powers from the game: a medium pole that powers no further than a small one takes as many poles", function()
      _G.prototypes = gear_game({medium_pole_supply_distance = 2.5, medium_pole_wire_distance = 7.5})

      local result = generator.generate("iron-gear-wheel", 60, fake_force{})

      assert.are.equal(9, count_named(result.entities, "medium-electric-pole"))
    end)

    it("puts the lamps by the supply distance the game gives for the medium pole: a game that gives a shorter distance gets other lamps", function()
      local function lamp_tiles(entities)
        local tiles = {}
        for _, entity in ipairs(entities) do
          if entity.name == "small-lamp" then
            local tile = grid.top_left_tile(entity.position)
            tiles[#tiles + 1] = tile.x .. "," .. tile.y
          end
        end
        return tiles
      end
      _G.prototypes = gear_game()
      local powering_3_5 = generator.generate("iron-gear-wheel", 200, fake_force{})
      _G.prototypes = gear_game({medium_pole_supply_distance = 2.5, medium_pole_wire_distance = 9})

      local powering_2_5 = generator.generate("iron-gear-wheel", 200, fake_force{})

      assert.are_not.same(lamp_tiles(powering_3_5.entities), lamp_tiles(powering_2_5.entities))
    end)

    -- The poles of the blueprint of 60 gears when the medium pole is not used: 9 with the force's design (the band of the
    -- one-belt design is what a force that has the splitter and the underground belt gets), 10 in the original design.
    local small_only = {
      {label = "no force is given, so nothing is known to be unlocked", force = nil, poles = 10},
      {label = "the force has not unlocked the medium pole", force = fake_force{locked = {"medium-electric-pole"}}, poles = 9},
      {label = "the force does not know the recipe of the medium pole", force = fake_force{absent = {"medium-electric-pole"}}, poles = 9},
      {label = "the game has no medium pole", force = fake_force{}, game = {missing_entities = {"medium-electric-pole"}}, poles = 9},
    }

    for _, case in ipairs(small_only) do
      it("builds with the small pole when " .. case.label, function()
        _G.prototypes = gear_game(case.game)

        local result = generator.generate("iron-gear-wheel", 60, case.force)

        assert.are.same({0, case.poles}, {count_named(result.entities, "medium-electric-pole"), count_named(result.entities, "small-electric-pole")})
      end)
    end

    it("stops with a message when the game does not say how far the medium pole powers", function()
      _G.prototypes = gear_game({medium_pole_supply_distance = false})

      assert.has_error(function() generator.generate("iron-gear-wheel", 60, fake_force{}) end,
        "generator: the game does not give the supply area distance of medium-electric-pole")
    end)

    it("stops with a message when the game gives the medium pole no wire", function()
      _G.prototypes = gear_game({medium_pole_wire_distance = false})

      assert.has_error(function() generator.generate("iron-gear-wheel", 60, fake_force{}) end,
        "generator: the game does not give the wire distance of medium-electric-pole")
    end)
  end)
end)
