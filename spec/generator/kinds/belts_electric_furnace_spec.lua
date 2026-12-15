-- spec/generator/kinds/belts_electric_furnace_spec.lua
-- The electric furnace in the blueprints of recipes on belts, once the force has unlocked it (scripts/generator/kinds/belts.lua): it burns no
-- fuel, is 3 x 3, holds two modules, and is built wide like the furnaces that burn fuel, with a second input belt only for bricks.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local grid = require("scripts.grid")
local validator = require("spec.support.blueprint_validator")
local tracer = require("spec.support.belt_tracer")
local helpers = require("spec.support.generator_helpers")

local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local amount_of = builders.amount_of
local fake_force = builders.fake_force
local count_named = builders.count_named
local entities_named = builders.entities_named

describe("generator", function()
  describe("the electric furnace, once the force has unlocked it", function()
    -- A stone furnace (speed 1) smelts 18.75 plates a minute from 3.2 s; the steel furnace and the electric furnace, at twice the speed, 37.5.
    local recipes = {
      ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting", productivity = true},
      ["steel-plate"] = a_recipe{energy = 16, ingredients = {amount_of(5, "iron-plate")}, products = {amount_of(1, "steel-plate")}, category = "smelting", productivity = true},
      ["stone-brick"] = a_recipe{energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}, category = "smelting", productivity = true},
      ["stone-wall"] = a_recipe{energy = 0.5, ingredients = {amount_of(5, "stone-brick")}, products = {amount_of(1, "stone-wall")}, category = "crafting"},
    }

    -- The game with the furnaces `which` says (the stone furnace is always there), an assembling machine, and the first tier of
    -- the modules.
    local function game(which, changes)
      local machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}}
      if which.steel then
        machines["steel-furnace"] = a_machine{type = "furnace", crafting_speed = 2, size = 2, burns = {"chemical"}}
      end
      if which.electric then
        machines["electric-furnace"] = a_machine{type = "furnace", crafting_speed = 2, size = 3, module_slots = 2}
      end
      _G.prototypes = builders.fake_prototypes(builders.merged({furnace_speed = 1, module_tiers = 1, machines = machines, recipes = recipes}, changes))
    end

    -- How many stone furnaces, steel furnaces and electric furnaces the blueprint has.
    local function furnaces(result)
      return {count_named(result.entities, "stone-furnace"), count_named(result.entities, "steel-furnace"), count_named(result.entities, "electric-furnace")}
    end

    local function no_modules() return fake_force{locked = {"speed-module", "efficiency-module", "productivity-module"}} end

    it("builds with it, and with as many furnaces as the steel furnace takes: half of what the stone furnace takes", function()
      game{steel = true, electric = true}

      local result = generator.generate("iron-plate", 75, no_modules())

      assert.are.same({0, 0, 2}, furnaces(result)) -- 75 / 37.5; the stone furnaces would be 4
    end)

    it("leaves the recipe to the furnace, which picks its own", function()
      game{electric = true}

      local result = generator.generate("iron-plate", 75, no_modules())

      local recipes_set = {}
      for _, entity in ipairs(entities_named(result.entities, "electric-furnace")) do
        recipes_set[#recipes_set + 1] = entity.recipe or "none"
      end
      assert.are.same({"none", "none"}, recipes_set)
    end)

    it("takes no fuel: the blueprint asks for the ore alone, on one belt", function()
      game{electric = true}

      local result = generator.generate("iron-plate", 75, no_modules())

      assert.are.same(helpers.ready_message_with_belts("iron-plate", "75", {{"iron-ore", "75"}}, {"iron-ore"}), result.message)
    end)

    it("builds with the steel furnace when the force has not unlocked it", function()
      game{steel = true, electric = true}

      local result = generator.generate("iron-plate", 75, fake_force{locked = {"electric-furnace", "speed-module", "efficiency-module", "productivity-module"}})

      assert.are.same({0, 2, 0}, furnaces(result))
    end)

    it("builds with the stone furnace when the force has unlocked neither", function()
      game{steel = true, electric = true}

      local result = generator.generate("iron-plate", 75, fake_force{locked = {"electric-furnace", "steel-furnace", "speed-module", "efficiency-module", "productivity-module"}})

      assert.are.same({4, 0, 0}, furnaces(result))
    end)

    it("builds with the stone furnace when no force is given", function()
      game{steel = true, electric = true}

      local result = generator.generate("iron-plate", 75)

      assert.are.same({4, 0, 0}, furnaces(result))
    end)

    it("builds with the steel furnace when the game has no electric furnace", function()
      game{steel = true}

      local result = generator.generate("iron-plate", 75, no_modules())

      assert.are.same({0, 2, 0}, furnaces(result))
    end)

    it("builds a blueprint that passes the validator, with every furnace fed, emptied and powered", function()
      game{electric = true}
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["electric-furnace"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("iron-plate", 150, no_modules())

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("builds steel plate without the design that brings in one belt of each material, which furnaces that burn fuel need", function()
      game{electric = true}

      local result = generator.generate("steel-plate", 7.5, fake_force{locked = {"splitter", "underground-belt", "speed-module", "efficiency-module", "productivity-module"}})

      assert.are.same({0, 0, 2}, furnaces(result)) -- 7.5 steel a minute take 37.5 plates: one furnace smelts them, and one smelts the steel
    end)

    describe("built wide: the output belt winds in twos so that both lanes carry plates", function()
      -- A lane carries 450 a minute, so 12 furnaces fill the lane of plates; wide, 24 do (900 a minute).
      local function layout_of(rate)
        return helpers.layout_given("iron-plate", rate, no_modules())
      end

      it("builds the furnaces plain while the rate fits what a plain column makes", function()
        game{electric = true}

        local given = layout_of(450)

        assert.are.same({12, false}, {given.machine_count, given.shape.output_paired == true})
      end)

      it("builds them wide above that, with the same belt and the same inserters, and the belt winding", function()
        game{electric = true}

        local given = layout_of(451)

        assert.are.same({13, true, nil, nil, 1}, {given.machine_count, given.shape.output_paired, given.shape.second_input_belt or nil, given.shape.fuel_belt or nil, given.shape.input_inserters})
      end)

      it("takes the ore on one belt, on both lanes, with no second feed", function()
        game{electric = true}

        local given = layout_of(900)

        assert.are.same({{{name = "iron-ore", amount = 900}}, nil}, {given.feed.items, given.second_feed})
      end)

      it("fills one belt, 900 plates a minute, with 24 furnaces", function()
        game{electric = true}

        local given = layout_of(900)

        assert.are.same({24, false}, {given.machine_count, given.shape.output_split == true})
      end)
    end)

    describe("the plates on two belts, past what one belt takes (the braid of the owner's blueprint, see scripts/split_belts.lua)", function()
      local function layout_of(rate)
        return helpers.layout_given("iron-plate", rate, no_modules())
      end

      local function most_of(force)
        return tostring(generator.max_rate_message("iron-plate", force)[2])
      end

      it("splits the output above 900 plates a minute, and takes the ore on two belts", function()
        game{electric = true}

        local given = layout_of(901)

        assert.are.same({25, true, true, 2}, {given.machine_count, given.shape.output_split, given.shape.second_input_belt, given.shape.input_inserters})
      end)

      it("makes 1800 plates a minute at the most, two full belts, with 48 furnaces, and refuses a rate above it", function()
        game{electric = true}

        local result, refusal = generator.generate("iron-plate", 1801, no_modules())

        assert.are.same({"1800", 48, nil, "blueprint-generation.error-rate-too-high"},
          {most_of(no_modules()), layout_of(1800).machine_count, result, refusal[1]})
      end)

      it("stays at the plain design's 450 for a force without the underground belt, which building wide and splitting both need", function()
        game{electric = true}

        assert.are.equal("450", most_of(fake_force{locked = {"underground-belt", "speed-module", "efficiency-module", "productivity-module"}}))
      end)

      it("asks for two belts of ore, and says the plates leave on two", function()
        game{electric = true}

        local result = generator.generate("iron-plate", 1800, no_modules())

        local ready = helpers.ready_message_with_belts("iron-plate", "1800", {{"iron-ore", "1800"}}, {"iron-ore", "iron-ore"})
        assert.are.same({"", ready, "\n", {"blueprint-generation.product-on-two-belts"}}, result.message)
      end)

      -- The tiles of a column that hold a belt or a piece of an underground belt, from the top down.
      local function rows_of_belts(entities, column)
        local rows = {}
        for _, entity in ipairs(entities) do
          local tile = grid.top_left_tile(entity.position)
          if (entity.name == "transport-belt" or entity.name == "underground-belt") and tile.x == column then
            rows[#rows + 1] = tile.y
          end
        end
        table.sort(rows)
        return rows
      end

      -- The two easternmost columns that hold belts: those of the two belts of plates.
      local function product_columns(entities)
        local last = 0
        for _, belt in ipairs(entities_named(entities, "transport-belt")) do
          last = math.max(last, grid.top_left_tile(belt.position).x)
        end
        return last - 1, last
      end

      it("leaves a blueprint at the most that passes the validator, with plates on both lanes of both belts at their ends", function()
        game{electric = true}
        local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
        catalog["electric-furnace"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        local entities = generator.generate("iron-plate", 1800, no_modules()).entities

        local starts = rows_of_belts(entities, 0) -- where the two belts of ore come in, at the west edge
        local options = {
          machines = {["electric-furnace"] = {size = 3, eats = {"iron-ore"}, makes = "iron-plate"}}, raw = {["electric-furnace"] = true},
          product = "iron-plate", supplies = {{x = 0, y = starts[1], item = "iron-ore"}, {x = 0, y = starts[2], item = "iron-ore"}},
        }
        local lanes = {}
        for _, column in ipairs({product_columns(entities)}) do
          local rows = rows_of_belts(entities, column)
          local at_end = tracer.lanes_at(entities, options, column, rows[#rows])
          lanes[#lanes + 1] = {at_end.left, at_end.right}
        end
        local plates = {["iron-plate"] = true}
        assert.are.same({{{plates, plates}, {plates, plates}}, {}, {}},
          {lanes, tracer.problems(entities, options), validator.validate(entities, catalog)})
      end)
    end)

    describe("steel, whose furnaces take the plates on two belts once one is not enough (see `Builder:add_transfer`)", function()
      it("makes 360 steel plates a minute at the most, twice what one belt of plates feeds", function()
        game{electric = true}

        assert.are.equal("360", tostring(generator.max_rate_message("steel-plate", no_modules())[2]))
      end)

      -- The blueprint with the steel furnaces, east of the plate furnaces, renamed, so that the tracer can tell what each eats and makes.
      local function told_apart(entities)
        local first = math.huge
        for _, furnace in ipairs(entities_named(entities, "electric-furnace")) do
          first = math.min(first, furnace.position.x)
        end
        local renamed = {}
        for _, entity in ipairs(entities) do
          local copy = builders.merged(entity)
          if copy.name == "electric-furnace" and copy.position.x > first then
            copy.name = "steel-making"
          end
          renamed[#renamed + 1] = copy
        end
        return renamed
      end

      it("leaves a blueprint at the most that passes the validator, with 48 furnaces for each step, every steel furnace fed", function()
        game{electric = true}
        local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
        catalog["electric-furnace"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        local result = generator.generate("steel-plate", 360, no_modules())

        local starts = {}
        for _, belt in ipairs(entities_named(result.entities, "transport-belt")) do
          local tile = grid.top_left_tile(belt.position)
          if tile.x == 0 then
            starts[#starts + 1] = tile.y
          end
        end
        table.sort(starts) -- where the two belts of ore come in
        local renamed = told_apart(result.entities)
        local options = {
          machines = {["electric-furnace"] = {size = 3, eats = {"iron-ore"}, makes = "iron-plate"}, ["steel-making"] = {size = 3, eats = {"iron-plate"}, makes = "steel-plate"}},
          raw = {["electric-furnace"] = true}, product = "steel-plate",
          supplies = {{x = 0, y = starts[1], item = "iron-ore"}, {x = 0, y = starts[2], item = "iron-ore"}},
        }
        assert.are.same({48, 48, {}, {}}, {#entities_named(renamed, "electric-furnace"), #entities_named(renamed, "steel-making"),
          tracer.problems(renamed, options), validator.validate(result.entities, catalog)})
      end)
    end)

    describe("bricks, two stone each, which take a second belt of stone when one is not enough", function()
      -- An electric furnace makes 37.5 bricks a minute from 75 stone. A belt brings 900 stone (450 bricks, 12 furnaces); two bring
      -- the 1800 of the 900 bricks that the two lanes of the winding belt take (24 furnaces).
      local function layout_of(rate)
        return helpers.layout_given("stone-brick", rate, no_modules())
      end

      local function most_of(product, force)
        local message = generator.max_rate_message(product, force or no_modules())
        return tostring(message[2])
      end

      it("builds a plain column with one belt of stone while that brings enough", function()
        game{electric = true}

        local given = layout_of(450)

        assert.are.same({12, false, false}, {given.machine_count, given.shape.output_paired == true, given.shape.second_input_belt == true})
      end)

      it("takes a second belt of stone above that, with an input inserter on each belt and the output belt winding", function()
        game{electric = true}

        local given = layout_of(451)

        assert.are.same({13, true, true, false, 2}, {given.machine_count, given.shape.output_paired, given.shape.second_input_belt, given.shape.fuel_belt, given.shape.input_inserters})
      end)

      it("brings half of the stone on each belt", function()
        game{electric = true}

        local given = layout_of(600)

        assert.are.same({{{name = "stone", amount = 600}}, {{name = "stone", amount = 600}}}, {given.feed.items, given.second_feed.items})
      end)

      it("makes 900 bricks a minute at the most, and 180 walls, twice what one belt of stone gives", function()
        game{electric = true}

        assert.are.same({"900", "180"}, {most_of("stone-brick"), most_of("stone-wall")})
      end)

      it("keeps one belt, and so 450 bricks at the most, for a force without the underground belt the weave needs", function()
        game{electric = true}

        assert.are.equal("450", most_of("stone-brick", fake_force{locked = {"underground-belt", "speed-module", "efficiency-module", "productivity-module"}}))
      end)

      it("asks for two belts of stone", function()
        game{electric = true}

        local result = generator.generate("stone-brick", 900, no_modules())

        assert.are.same(helpers.ready_message_with_belts("stone-brick", "900", {{"stone", "1800"}}, {"stone", "stone"}), result.message)
      end)

      it("builds walls at the most that pass the validator", function()
        game{electric = true}
        local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
        catalog["electric-furnace"] = {kind = "machine", width = 3, height = 3, needs_power = true}
        catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        local result = generator.generate("stone-wall", 180, no_modules())

        assert.are.same({}, validator.validate(result.entities, catalog))
      end)
    end)

    describe("with modules, which its two slots hold", function()
      local productive, speed, efficiency = "productivity-module", "speed-module", "efficiency-module"

      -- The modules each furnace asks for, each list once.
      local function requests_of(result)
        local seen, found = {}, {}
        for _, entity in ipairs(entities_named(result.entities, "electric-furnace")) do
          local names = {}
          for _, request in ipairs(entity.items or {}) do
            for _ in ipairs(request.items.in_inventory) do
              names[#names + 1] = request.id.name
            end
          end
          local key = table.concat(names, " ")
          if not seen[key] then
            seen[key] = true
            found[#found + 1] = names
          end
        end
        return found
      end

      it("fills the slots with productivity modules, which smelt more plates from the same ore", function()
        game{electric = true}

        local result = generator.generate("iron-plate", 100, fake_force{})

        -- each furnace runs at 90 % of its speed and makes 8 % more: 36.45 plates a minute from 33.75 ore; three of them
        assert.are.same({{{productive, productive}}, helpers.ready_message_with_belts("iron-plate", "109.35", {{"iron-ore", "101.25"}}, {"iron-ore"})},
          {requests_of(result), result.message})
      end)

      it("fills the slots with speed modules when productivity is not researched, which takes fewer furnaces", function()
        game{electric = true}

        local result = generator.generate("iron-plate", 100, fake_force{locked = {productive}})

        assert.are.same({{{speed, speed}}, 2}, {requests_of(result), count_named(result.entities, "electric-furnace")}) -- 52.5 a minute each, 3 without modules
      end)

      it("gives the furnaces faster inserters when they smelt more than a plain inserter moves", function()
        game{electric = true}

        local result = generator.generate("iron-plate", 100, fake_force{locked = {productive}})

        assert.is_true(count_named(result.entities, "fast-inserter") > 0)
      end)

      it("gives a lone furnace efficiency modules when it needs no speed", function()
        game{electric = true}

        local result = generator.generate("iron-plate", 30, fake_force{locked = {productive}})

        assert.are.same({{efficiency, efficiency}}, requests_of(result))
      end)

      it("asks for none before any module is researched", function()
        game{electric = true}

        local result = generator.generate("iron-plate", 100, no_modules())

        assert.are.same({{}}, requests_of(result))
      end)
    end)
  end)
end)
