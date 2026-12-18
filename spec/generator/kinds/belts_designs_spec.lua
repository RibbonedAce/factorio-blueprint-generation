-- spec/generator/kinds/belts_designs_spec.lua
-- The design with one belt of each material, and the furnaces built wide (scripts/generator/kinds/belts.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.generator_helpers")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local fake_force = builders.fake_force
local amount_of = builders.amount_of
local count_named = builders.count_named
local ready_message = helpers.ready_message
local ready_message_with_belts = helpers.ready_message_with_belts
local layout_given = helpers.layout_given

describe("generator", function()
  describe("the design that brings in one belt of each material", function()
    -- Iron plates and copper cables to circuits: two ores and the coal for the furnaces, so three belts come in
    -- and the blueprint has one splitter (the coal feeds both trunks) and four underground belts (the two ore feeders
    -- go under the coal). The design needs a force that has researched the splitter and the underground belt, and an
    -- underground belt that spans at least 3 tiles; without them the blueprint takes the original design.
    local iron_plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local copper_plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}, category = "smelting"}
    local cable = a_recipe{energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}
    local circuit = a_recipe{
      energy = 0.5, ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
      products = {amount_of(1, "electronic-circuit")},
    }

    local function circuit_game(options)
      return fake_prototypes(builders.merged({
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {
          ["iron-plate"] = iron_plate, ["copper-plate"] = copper_plate,
          ["copper-cable"] = cable, ["electronic-circuit"] = circuit,
        },
      }, options))
    end

    describe("with the fast belts, once the force has unlocked the fast belt, the fast splitter and the fast underground belt", function()
      local FAST = {"fast-transport-belt", "fast-splitter", "fast-underground-belt"}
      local BASIC = {"transport-belt", "splitter", "underground-belt"}

      -- How many of each of the belts, the splitters and the underground belts of the blueprint, by name.
      local function belts_by_name(result)
        local counts = {}
        for _, name in ipairs({"transport-belt", "splitter", "underground-belt", "fast-transport-belt", "fast-splitter", "fast-underground-belt"}) do
          counts[name] = count_named(result.entities, name)
        end
        return counts
      end

      it("builds it with the fast belt, splitter and underground belt, and none of the basic ones", function()
        _G.prototypes = circuit_game{fast_belts = true}

        local counts = belts_by_name(generator.generate("electronic-circuit", 50, fake_force{}))

        assert.are.same({0, 0, 0, true, 1, 4}, {counts["transport-belt"], counts["splitter"], counts["underground-belt"],
          counts["fast-transport-belt"] > 0, counts["fast-splitter"], counts["fast-underground-belt"]})
      end)

      for _, locked in ipairs({{"fast-transport-belt"}, {"fast-splitter"}, {"fast-underground-belt"}}) do
        it("builds it with the basic ones when the force has not unlocked the " .. locked[1], function()
          _G.prototypes = circuit_game{fast_belts = true}

          local counts = belts_by_name(generator.generate("electronic-circuit", 50, fake_force{locked = locked}))

          assert.are.same({0, 0, 0}, {counts["fast-transport-belt"], counts["fast-splitter"], counts["fast-underground-belt"]})
        end)

        it("builds it with the basic ones when the game has no " .. locked[1], function()
          _G.prototypes = circuit_game{fast_belts = true, missing_entities = locked}

          local counts = belts_by_name(generator.generate("electronic-circuit", 50, fake_force{}))

          assert.are.same({0, 0, 0}, {counts["fast-transport-belt"], counts["fast-splitter"], counts["fast-underground-belt"]})
        end)
      end

      it("builds it with the basic ones when no force is given", function()
        _G.prototypes = circuit_game{fast_belts = true}

        local counts = belts_by_name(generator.generate("electronic-circuit", 50))

        assert.are.same({0, 0, 0}, {counts["fast-transport-belt"], counts["fast-splitter"], counts["fast-underground-belt"]})
      end)

      it("makes up to twice as many: the lanes of the fast belt carry twice what the basic belt's carry", function()
        _G.prototypes = circuit_game{fast_belts = true}

        assert.are.same({{"blueprint-generation.max-rate", "1200"}, {"blueprint-generation.max-rate", "600"}},
          {generator.max_rate_message("electronic-circuit", fake_force{}), generator.max_rate_message("electronic-circuit", fake_force{locked = {"fast-splitter"}})})
      end)

      it("builds a blueprint that passes the validator at the rate only the fast belts make", function()
        _G.prototypes = circuit_game{fast_belts = true}
        local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
        catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        local result = generator.generate("electronic-circuit", 600, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog))
      end)

      it("refuses a rate above that, naming the most", function()
        _G.prototypes = circuit_game{fast_belts = true}

        local result, message = generator.generate("electronic-circuit", 1201, fake_force{})

        assert.are.same({nil, {"blueprint-generation.error-rate-too-high", "1200"}}, {result, message})
      end)

      it("builds it when the fast underground belt spans exactly the fewest tiles the hops need", function()
        _G.prototypes = circuit_game{fast_belts = true, fast_underground_distance = 3}

        local counts = belts_by_name(generator.generate("electronic-circuit", 50, fake_force{}))

        assert.are.equal(4, counts["fast-underground-belt"])
      end)
    end)

    describe("with the express belts, once the force has unlocked the express belt, the express splitter and the express underground belt", function()
      local EXPRESS = {"express-transport-belt", "express-splitter", "express-underground-belt"}

      local function express_game(options)
        options = options or {}
        options.fast_belts, options.express_belts = true, true
        return circuit_game(options)
      end

      local function counts_of(result, names)
        local counts = {}
        for index, name in ipairs(names) do
          counts[index] = count_named(result.entities, name)
        end
        return counts
      end

      it("builds it with the express belt, splitter and underground belt, and none of the fast ones", function()
        _G.prototypes = express_game()

        local result = generator.generate("electronic-circuit", 50, fake_force{})

        assert.are.same({true, 1, 4, 0, 0, 0}, {counts_of(result, EXPRESS)[1] > 0, counts_of(result, EXPRESS)[2], counts_of(result, EXPRESS)[3],
          table.unpack(counts_of(result, {"fast-transport-belt", "fast-splitter", "fast-underground-belt"}))})
      end)

      for _, locked in ipairs({{"express-transport-belt"}, {"express-splitter"}, {"express-underground-belt"}}) do
        it("builds it with the fast ones when the force has not unlocked the " .. locked[1], function()
          _G.prototypes = express_game()

          local result = generator.generate("electronic-circuit", 50, fake_force{locked = locked})

          assert.are.same({0, 0, 0}, counts_of(result, EXPRESS))
          assert.is_true(counts_of(result, {"fast-transport-belt"})[1] > 0)
        end)
      end

      it("makes up to three times what the basic belts make: a lane of the express belt carries three times a lane of the basic belt", function()
        _G.prototypes = express_game()

        assert.are.same({"blueprint-generation.max-rate", "1800"}, generator.max_rate_message("electronic-circuit", fake_force{}))
      end)

      it("builds a blueprint that passes the validator at the rate only the express belts make", function()
        _G.prototypes = express_game()
        local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
        catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        local result = generator.generate("electronic-circuit", 1500, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog))
      end)
    end)

    it("builds it for a force that has researched the splitter and the underground belt", function()
      _G.prototypes = circuit_game()

      local result = generator.generate("electronic-circuit", 50, fake_force{})

      assert.are.equal(1, count_named(result.entities, "splitter"))
      assert.are.equal(4, count_named(result.entities, "underground-belt"))
    end)

    describe("display panels, put beside the belts that come in once the force has unlocked the display panel", function()
      -- The items the display panels show, from the top of the blueprint down.
      local function icons_of(entities)
        local icons = {}
        for _, entity in ipairs(entities) do
          if entity.name == "display-panel" then
            icons[#icons + 1] = entity.icon.name
          end
        end
        return icons
      end

      it("puts a panel with the item of each belt that comes in, from the top down", function()
        _G.prototypes = circuit_game()

        local result = generator.generate("electronic-circuit", 50, fake_force{})

        assert.are.same({"coal", "copper-ore", "iron-ore"}, icons_of(result.entities))
      end)

      it("builds a blueprint with the panels that passes the validator", function()
        _G.prototypes = circuit_game()
        local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
        catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        local result = generator.generate("electronic-circuit", 100, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog))
      end)

      local without_panels = {
        {label = "the force has not unlocked the display panel", force = fake_force{locked = {"display-panel"}}},
        {label = "the force does not know the recipe of the display panel", force = fake_force{absent = {"display-panel"}}},
        {label = "the game has no display panel", force = fake_force{}, game = {missing_entities = {"display-panel"}}},
        {label = "the blueprint takes the original design, which has no entries to label", force = fake_force{locked = {"splitter"}}},
        {label = "no force is given, so nothing is known to be researched", force = nil},
      }

      for _, case in ipairs(without_panels) do
        it("puts no panel on the blueprint when " .. case.label, function()
          _G.prototypes = circuit_game(case.game)

          local result = generator.generate("electronic-circuit", 50, case.force)

          assert.are.same({}, icons_of(result.entities))
        end)
      end
    end)

    it("tells the player the items of the belts that come in, from the top of the blueprint down", function()
      _G.prototypes = circuit_game()

      local result = generator.generate("electronic-circuit", 50, fake_force{})

      assert.are.same(
        ready_message_with_belts("electronic-circuit", "50", {{"iron-ore", "50"}, {"copper-ore", "75"}, {"coal", "9"}}, {"coal", "copper-ore", "iron-ore"}),
        result.message)
    end)

    it("builds a blueprint that passes the validator, with every machine fed, emptied and powered", function()
      _G.prototypes = circuit_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("electronic-circuit", 100, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("builds circuits at twice what one lane of cables feeds, with the cables on both lanes, and the blueprint passes the validator", function()
      _G.prototypes = circuit_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      for _, rate in ipairs({151, 200, 300}) do
        local result = generator.generate("electronic-circuit", rate, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog))
      end
    end)

    it("builds circuits at three times what one lane of cables feeds, with the cables on two belts, and the blueprint passes the validator", function()
      _G.prototypes = circuit_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      for _, rate in ipairs({301, 380, 450}) do
        local result = generator.generate("electronic-circuit", rate, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog))
      end
    end)

    it("builds circuits at four times that, with the plates on both lanes too from furnaces built wide, and the blueprint passes the validator", function()
      _G.prototypes = circuit_game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      for _, rate in ipairs({451, 525, 600}) do
        local result = generator.generate("electronic-circuit", rate, fake_force{})

        assert.are.same({}, validator.validate(result.entities, catalog))
      end
    end)

    it("refuses a rate above that, naming the most", function()
      _G.prototypes = circuit_game()

      local result, message = generator.generate("electronic-circuit", 601, fake_force{})

      assert.are.same({nil, {"blueprint-generation.error-rate-too-high", "600"}}, {result, message})
    end)

    it("builds it when the underground belt spans exactly the fewest tiles the hops need", function()
      _G.prototypes = circuit_game{underground_distance = 3}

      local result = generator.generate("electronic-circuit", 50, fake_force{})

      assert.are.equal("blueprint-generation.generated-with-belts", result.message[1])
    end)

    local original_design = {
      {label = "the force has not researched the splitter", force = fake_force{locked = {"splitter"}}},
      {label = "the force has not researched the underground belt", force = fake_force{locked = {"underground-belt"}}},
      {label = "the force does not know the recipe of the splitter", force = fake_force{absent = {"splitter"}}},
      {label = "the force does not know the recipe of the underground belt", force = fake_force{absent = {"underground-belt"}}},
      {label = "no force is given, so nothing is known to be researched", force = nil},
      {label = "the game has no splitter", force = fake_force{}, game = {missing_entities = {"splitter"}}},
      {label = "the game has no underground belt", force = fake_force{}, game = {missing_entities = {"underground-belt"}}},
      {label = "the underground belt spans fewer than 3 tiles", force = fake_force{}, game = {underground_distance = 2}},
      {label = "the game does not say how far the underground belt spans", force = fake_force{}, game = {underground_distance = false}},
    }

    for _, case in ipairs(original_design) do
      it("takes the original design, with a belt of raw items for every chain, when " .. case.label, function()
        _G.prototypes = circuit_game(case.game)

        local result = generator.generate("electronic-circuit", 50, case.force)

        assert.are.same(ready_message("electronic-circuit", "50", {{"iron-ore", "50"}, {"copper-ore", "75"}, {"coal", "9"}}), result.message)
        assert.are.equal(0, count_named(result.entities, "splitter") + count_named(result.entities, "underground-belt"))
      end)
    end

    for _, case in ipairs(original_design) do
      it("names the most of the original design under the rate field too, when " .. case.label, function()
        _G.prototypes = circuit_game(case.game)

        assert.are.same({"blueprint-generation.max-rate", "150"}, generator.max_rate_message("electronic-circuit", case.force))
      end)

      it("refuses a rate that only the cables on both lanes make, when " .. case.label, function()
        _G.prototypes = circuit_game(case.game)

        local result, message = generator.generate("electronic-circuit", 151, case.force)

        assert.are.same({nil, {"blueprint-generation.error-rate-too-high", "150"}}, {result, message})
      end)
    end

    it("names the most of the design with one belt of each material under the rate field, which takes the cables on two belts and the plates on both lanes", function()
      _G.prototypes = circuit_game()

      assert.are.same({"blueprint-generation.max-rate", "600"}, generator.max_rate_message("electronic-circuit", fake_force{}))
    end)

    it("brings in one belt for a machine that eats only one raw item, which rides both lanes", function()
      local chest = a_recipe{energy = 0.5, ingredients = {amount_of(2, "wood")}, products = {amount_of(1, "wooden-chest")}}
      _G.prototypes = fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["wooden-chest"] = chest},
      }

      local result = generator.generate("wooden-chest", 30, fake_force{})

      assert.are.same({"blueprint-generation.generated-with-belts", {"", {"item-name.wood"}}}, {result.message[1], result.message[5]})
    end)

    it("brings in a raw item that goes with made ones on a belt of its own", function()
      local pole = a_recipe{energy = 0.5, ingredients = {amount_of(1, "wood"), amount_of(2, "copper-cable")}, products = {amount_of(2, "small-electric-pole")}}
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["copper-plate"] = copper_plate, ["copper-cable"] = cable, ["small-electric-pole"] = pole},
      }

      local result = generator.generate("small-electric-pole", 20, fake_force{})

      assert.are.same({
        "blueprint-generation.generated-with-belts",
        {"", {"item-name.wood"}, ", ", {"item-name.copper-ore"}, ", ", {"item-name.coal"}},
      }, {result.message[1], result.message[5]})
    end)
  end)

  describe("furnaces built wide, when the force has what they need and the rate asks for more than the plain design makes", function()
    -- A furnace makes 18.75 plates a minute and a lane carries 450, so 24 furnaces make the most a plain column does. Built
    -- wide (a second input belt woven with the first, poles beside the output side, the output belt winding in twos)
    -- 48 furnaces make 900. 500 plates a minute are 26.67 furnaces: 27.
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
    local steel = a_recipe{energy = 16, ingredients = {amount_of(5, "iron-plate")}, products = {amount_of(1, "steel-plate")}, category = "smelting"}

    local function game(options)
      return fake_prototypes(builders.merged({
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear, ["steel-plate"] = steel},
      }, options))
    end

    -- A furnace built wide has two input inserters and an output inserter; a plain one has an input and an output inserter.
    local function inserters_per_furnace(result)
      return count_named(result.entities, "inserter") / count_named(result.entities, "stone-furnace")
    end

    it("builds the furnaces plain at a rate the plain design makes", function()
      _G.prototypes = game()

      local result = generator.generate("iron-plate", 450, fake_force{})

      assert.are.equal(2, inserters_per_furnace(result))
    end)

    it("builds the furnaces wide above that, two input inserters and an output inserter on each", function()
      _G.prototypes = game()

      local result = generator.generate("iron-plate", 500, fake_force{})

      assert.are.same({27, 3}, {count_named(result.entities, "stone-furnace"), inserters_per_furnace(result)})
    end)

    it("builds a blueprint that passes the validator, the second belt and the poles beside the output side included", function()
      _G.prototypes = game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}

      local result = generator.generate("iron-plate", 900, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    it("builds the furnaces of a chain wide too, and the assemblers that eat their plates", function()
      _G.prototypes = game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generator.generate("iron-gear-wheel", 300, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
      assert.is_true(count_named(result.entities, "stone-furnace") > 24) -- 300 gears need 600 plates: 32 furnaces, more than a plain column makes
    end)

    it("allows two full lanes of plates, which furnaces built wide make", function()
      _G.prototypes = game()

      assert.are.same({"blueprint-generation.max-rate", "900"}, generator.max_rate_message("iron-plate", fake_force{}))
    end)

    it("refuses a rate above that", function()
      _G.prototypes = game()

      local result, message = generator.generate("iron-plate", 901, fake_force{})

      assert.are.same({nil, {"blueprint-generation.error-rate-too-high", "900"}}, {result, message})
    end)

    -- The items of a feed with their amounts to two decimals: "iron-ore 450.00".
    local function amounts(feed)
      local list = {}
      for _, item in ipairs(feed.items) do
        list[#list + 1] = string.format("%s %.2f", item.name, item.amount)
      end
      return list
    end

    it("takes a lane of ore and the fuel from the first belt of furnaces built wide", function()
      _G.prototypes = game()

      local root = layout_given("iron-plate", 600, fake_force{}) -- 32 furnaces: 600 ore a minute, and 32 x 1.35 coal

      assert.are.same({"iron-ore 450.00", "coal 43.20"}, amounts(root.feed))
    end)

    it("takes the rest of the ore from the second belt of furnaces built wide, and no fuel", function()
      _G.prototypes = game()

      local root = layout_given("iron-plate", 600, fake_force{})

      assert.are.same({"iron-ore 150.00"}, amounts(root.second_feed))
    end)

    it("allows twice the steel plates of the plain design, with the furnaces built wide", function()
      _G.prototypes = game()

      assert.are.same({{"blueprint-generation.max-rate", "180"}, {"blueprint-generation.max-rate", "90"}},
        {generator.max_rate_message("steel-plate", fake_force{}), generator.max_rate_message("steel-plate", fake_force{locked = {"medium-electric-pole"}})})
    end)

    it("tells the layout that the iron furnaces draw a second belt and the steel furnaces a belt of fuel", function()
      _G.prototypes = game()

      local steel_stage = layout_given("steel-plate", 100, fake_force{})
      local iron_stage = steel_stage.suppliers[1]

      assert.are.same({{false, true}, {true, false}}, {
        {iron_stage.shape.fuel_belt, iron_stage.shape.second_input_belt},
        {steel_stage.shape.fuel_belt, steel_stage.shape.second_input_belt},
      }) -- (each is {the belt of fuel, the second belt}: the iron furnaces draw the second, the steel furnaces the belt of fuel)
    end)

    it("builds the iron furnaces and the steel furnaces wide, three inserters on each, and a blueprint that passes the validator", function()
      _G.prototypes = game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = true}

      local result = generator.generate("steel-plate", 100, fake_force{}) -- 27 steel furnaces, and 27 iron furnaces for their plates

      assert.are.same({54, 3, {}}, {count_named(result.entities, "stone-furnace"), inserters_per_furnace(result), validator.validate(result.entities, catalog)})
    end)

    local plain = {
      {label = "no force is given, which is the original design", force = nil},
      {label = "the force has not unlocked the splitter, which is the original design too", force = fake_force{locked = {"splitter"}}},
      {label = "the force has not unlocked the underground belt, which is the original design too", force = fake_force{locked = {"underground-belt"}}},
      {label = "the force has not unlocked the medium pole, whose small pole does not reach the input inserters from the output side", force = fake_force{locked = {"medium-electric-pole"}}},
      {label = "the medium pole of the game powers no more than 2.5 tiles", force = fake_force{}, game = {medium_pole_supply_distance = 2.5}},
    }

    for _, case in ipairs(plain) do
      it("allows 450 plates a minute, as the plain design does, when " .. case.label, function()
        _G.prototypes = game(case.game)

        assert.are.same({"blueprint-generation.max-rate", "450"}, generator.max_rate_message("iron-plate", case.force))
      end)
    end
  end)
end)
