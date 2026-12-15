-- spec/generator/kinds/belts_plants_supplier_spec.lua
-- A recipe on belts that takes an item made in plants: advanced circuit takes plastic bar (petroleum gas from refineries and coal, in plants), rocket
-- takes explosives (the chain of its sulfur plants and coal) and accumulator takes battery (furnaces of iron and copper plates and the chain of the
-- sulfuric acid). The part made in plants is a block that stands as a column among the columns of machines (see scripts/plants_block.lua and
-- scripts/layout/rows.lua), planned for the share of the rate the recipe asks of it. The stand-ins of the game are those of the other chain specs: a
-- refinery of 5 x 5 and a chemical plant of 3 x 3, a furnace and an inserter that move 50.4 items a minute.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local generator = require("scripts.generator")
local oil_game = require("spec.support.oil_game")
local validator = require("spec.support.blueprint_validator")
local builders = require("spec.support.builders")

local the_game, named, catalog, with_medium_pole = oil_game.the_game, oil_game.named, oil_game.catalog, oil_game.with_medium_pole
local taken, panels_of = oil_game.taken, oil_game.panels_of
local fake_force = builders.fake_force

-- The recipes, the part of each that is made in plants, and the most each makes a minute: where the steps of belts or the part in plants cannot go on.
local CASES = {
  {
    recipe = "advanced-circuit", what = "plastic bar", alone = "plastic-bar", needs = 2, rates = {1, 20, 75}, most = "75", panels = {"coal", "copper-ore", "crude-oil", "iron-ore"},
    -- 75 advanced circuits a minute take 450 cables a minute for each of their two circuits: a lane of the belt (the plastic would go to 806). The design
    -- with one belt of each material takes the cables of the circuits and of the advanced circuits on both lanes, so that the 2 circuits of each advanced
    -- circuit are the most: the 900 cables a minute of their two lanes make 300, which is 150. With the cables of the circuits on two belts it is the
    -- lane of the circuits, 450 a minute with two for each advanced circuit, that holds it, at 225
    most_with_weaving = "225", rates_with_weaving = {1, 20, 150, 225},
    described_at = 30, described = "advanced-circuit: 30 per minute from 4 x stone-furnace, 5 x stone-furnace, 2 x assembling-machine-1, 3 x assembling-machine-1, "
      .. "2 x oil-refinery, 1 x chemical-plant, 4 x stone-furnace, 2 x assembling-machine-1, 6 x assembling-machine-1",
  },
  {
    recipe = "rocket", what = "explosives", alone = "explosives", needs = 1, rates = {1, 30, 225}, most = "225", panels = {"coal", "crude-oil", "iron-ore", "water"},
    -- two iron plates for each rocket, on a lane of 450 a minute (the explosives would go to 900)
    described_at = 30, described = "rocket: 30 per minute from 1 x oil-refinery, 2 x chemical-plant, 4 x stone-furnace, 4 x assembling-machine-1",
  },
  {
    recipe = "accumulator", what = "battery", alone = "battery", needs = 5, rates = {1, 4, 45}, most = "45", panels = {"coal", "copper-ore", "crude-oil", "iron-ore", "water"},
    -- five batteries for each accumulator, and the part makes 225 a minute at the most
    described_at = 4, described = "accumulator: 4.2 per minute from 1 x stone-furnace, 5 x stone-furnace, 2 x oil-refinery, 4 x chemical-plant, 2 x assembling-machine-1",
  },
}

local DESIGNS = {{name = "the original design of the belts", new = false}, {name = "the design with one belt of each material", new = true}}

describe("a recipe on belts that takes an item made in plants", function()
  for _, case in ipairs(CASES) do
    for _, design in ipairs(DESIGNS) do
      local force = design.new and fake_force{} or nil

      local most = design.new and case.most_with_weaving or case.most
      local rates = design.new and case.rates_with_weaving or case.rates

      it("builds " .. case.recipe .. ", with the " .. case.what .. " made in plants, in " .. design.name .. "", function()
        _G.prototypes = the_game()

        for _, rate in ipairs(rates) do
          local result, error_message = generator.generate(case.recipe, rate, force)

          assert.is_not_nil(result, error_message and error_message[1])
          local entries = design.new and with_medium_pole(catalog()) or catalog()
          assert.are.same({}, validator.validate(named(result.entities), entries))
          assert.has_consecutive_numbers(result.entities)
        end
      end)

      it("refuses " .. case.recipe .. " above the most it makes in " .. design.name, function()
        _G.prototypes = the_game()

        local result, error_message = generator.generate(case.recipe, tonumber(most) + 1, force)

        assert.is_nil(result)
        assert.are.same({"blueprint-generation.error-rate-too-high", most}, error_message)
      end)
    end

    it("lists the machines of the " .. case.what .. " in the description of " .. case.recipe .. ", where its step stands among the steps", function()
      _G.prototypes = the_game()

      local result = generator.generate(case.recipe, case.described_at)

      assert.are.equal(case.described, result.description)
    end)

    it("says the fluids of the " .. case.what .. " that the player brings, as the part takes them on its own, with the iron ore and the copper ore the belts take", function()
      _G.prototypes = the_game()
      local rate = case.rates[2]

      local together = taken(generator.generate(case.recipe, rate))
      local alone = taken(generator.generate(case.alone, case.needs * rate))

      assert.are.equal(alone["crude-oil"], together["crude-oil"])
      assert.are.equal(alone.water, together.water)
      assert.is_not_nil(together["iron-ore"])
    end)

    it("puts a panel on each of the fluids that come in by pipe, with those of the belts that come in", function()
      _G.prototypes = the_game()

      local result = generator.generate(case.recipe, case.rates[2], fake_force{})

      assert.are.same(case.panels, panels_of(result.entities))
    end)
  end

  describe("what it says it makes", function()
    it("is no more than the part made in plants supplies, which is built for the rate asked", function()
      _G.prototypes = the_game()

      local result = generator.generate("rocket", 60, fake_force{})

      -- the assembling machines could make 65.63 rockets a minute, the 2 plants of the explosives 60
      assert.are.equal("rocket: 60 per minute", result.description:match("^[^:]+: %S+ per minute"))
    end)

    it("is no more than the machines that make its fluid supply, which are built for the rate asked", function()
      _G.prototypes = the_game()

      local result = generator.generate("gas-flask", 60)

      -- the assembling machine could make 65.63 flasks a minute, the 6 refineries 3,240 gas, which is 64.8
      assert.are.equal("gas-flask: 64.8 per minute", result.description:match("^[^:]+: %S+ per minute"))
    end)
  end)

  describe("a part made in plants lower in the tree, or that takes two fluids", function()
    -- A box of circuits takes advanced circuits, which take the plastic bar: the plants are a grandchild of the last step, with a step on belts between. A pack
    -- of sulfur takes the sulfur, whose plants take water as well as the gas the refineries make: the second fluid comes in by a pipe of its own.
    local LOWER = {
      {recipe = "circuit-box", fluids = {"crude-oil"}, panels = {"coal", "copper-ore", "crude-oil", "iron-ore"}, machines = "1 x oil-refinery, 1 x chemical-plant"},
      {recipe = "sulfur-pack", fluids = {"crude-oil", "water"}, panels = {"coal", "crude-oil", "iron-ore", "water"}, machines = "oil-refinery"},
    }

    for _, case in ipairs(LOWER) do
      for _, design in ipairs(DESIGNS) do
        it("builds " .. case.recipe .. " in " .. design.name .. "", function()
          _G.prototypes = the_game()

          for _, rate in ipairs({1, 10}) do
            local result, error_message = generator.generate(case.recipe, rate, design.new and fake_force{} or nil)

            assert.is_not_nil(result, error_message and error_message[1])
            local entries = design.new and with_medium_pole(catalog()) or catalog()
            assert.are.same({}, validator.validate(named(result.entities), entries))
            assert.is_truthy(result.description:find(case.machines, 1, true))
          end
        end)
      end

      it("takes the fluids of the part of " .. case.recipe .. " as the part takes them, and puts a panel on each that comes in by a pipe", function()
        _G.prototypes = the_game()

        local result = generator.generate(case.recipe, 10, fake_force{})

        local amounts = taken(result)
        for _, fluid in ipairs(case.fluids) do
          assert.is_not_nil(amounts[fluid], fluid)
        end
        assert.are.same(case.panels, panels_of(result.entities))
      end)
    end

    it("lists the fluids of the part after the raw items and the fuel", function()
      _G.prototypes = the_game()

      local result = generator.generate("sulfur-pack", 10)

      assert.are.same({"iron-ore", "coal", "crude-oil", "water"}, oil_game.taken_in_order(result))
    end)
  end)

  describe("two items made in plants, one of them for a step below the last", function()
    -- The chemical science pack takes the sulfur and, in its advanced circuits, the plastic bar: two sets of refineries, each with its own network of
    -- gas, which the validator tells apart here by name: the sulfur's refineries are the column of refineries next west of its plants.
    local function named_apart(entities)
      local copies, sulfur_x, refinery_x = named(entities), math.huge, -math.huge
      for _, entity in ipairs(copies) do
        sulfur_x = entity.name == "sulfur-plant" and math.min(sulfur_x, entity.position.x) or sulfur_x
      end
      for _, entity in ipairs(copies) do
        if entity.name == "oil-refinery" and entity.position.x < sulfur_x then
          refinery_x = math.max(refinery_x, entity.position.x)
        end
      end
      for _, entity in ipairs(copies) do
        if entity.name == "sulfur-plant" or (entity.name == "oil-refinery" and entity.position.x == refinery_x) then
          entity.name = "second-" .. entity.name
        end
      end
      return copies
    end

    local function catalog_apart()
      local entries = with_medium_pole(catalog())
      local refinery = entries["oil-refinery"]
      entries["second-oil-refinery"] = {
        kind = "machine", width = refinery.width, height = refinery.height, needs_power = true, networks = {input = "crude", output = "second-gas"},
        fluid_connections = refinery.fluid_connections,
      }
      entries["second-sulfur-plant"] = {
        kind = "machine", width = 3, height = 3, needs_power = true,
        fluid_connections = {water = {{x = 0, y = -1}}, ["second-gas"] = {{x = 2, y = -1}}},
      }
      return entries
    end

    it("builds the chemical science pack up to the most its advanced circuits allow", function()
      _G.prototypes = the_game()

      for _, rate in ipairs({1, 20, 90}) do
        local result, error_message = generator.generate("chemical-science-pack", rate, fake_force{})

        assert.is_not_nil(result, error_message and error_message[1])
        assert.are.same({}, validator.validate(named_apart(result.entities), catalog_apart()))
        assert.has_consecutive_numbers(result.entities)
      end
    end)

    -- The game's recipes with the ingredients of the chemical science pack listed in another order, which may put the part of the sulfur, and its
    -- water, between the two parts that take crude oil.
    local function game_listing(order)
      local recipes = builders.merged(oil_game.RECIPES)
      local pack = builders.merged(recipes["chemical-science-pack"])
      local listed = pack.ingredients
      pack.ingredients = {listed[order[1]], listed[order[2]], listed[order[3]]}
      recipes["chemical-science-pack"] = pack
      return the_game{recipes = recipes}
    end

    it("builds the chemical science pack whatever the order its recipe lists the ingredients in", function()
      for _, order in ipairs({{1, 3, 2}, {2, 1, 3}, {2, 3, 1}, {3, 1, 2}, {3, 2, 1}}) do
        _G.prototypes = game_listing(order)

        for _, rate in ipairs({1, 20, 50}) do
          local result, error_message = generator.generate("chemical-science-pack", rate, fake_force{})

          assert.is_not_nil(result, error_message and error_message[1])
          assert.are.same({}, validator.validate(named_apart(result.entities), catalog_apart()))
          assert.has_consecutive_numbers(result.entities)
        end
      end
    end)

    it("refuses the chemical science pack above the most it makes", function()
      _G.prototypes = the_game()

      local result, error_message = generator.generate("chemical-science-pack", 91, fake_force{})

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "90"}, error_message)
    end)

    it("brings each fluid of the chemical science pack in once, with a panel on everything that comes in", function()
      _G.prototypes = the_game()

      local result = generator.generate("chemical-science-pack", 20, fake_force{})

      assert.are.same({"coal", "copper-ore", "crude-oil", "iron-ore", "water"}, panels_of(result.entities))
    end)

    it("refuses the chemical science pack in the original design of the belts, which has no belt for the fuel of its steel furnaces", function()
      _G.prototypes = the_game()

      local result, error_message = generator.generate("chemical-science-pack", 10)

      assert.is_nil(result)
      assert.are.equal("blueprint-generation.error-fuel-needs-inputs", error_message[1])
    end)
  end)

  it("takes the coal of the plastic plants and of the furnaces together", function()
    _G.prototypes = the_game()

    local amounts = taken(generator.generate("advanced-circuit", 30))

    -- 50.4 for the plants (a block makes 100.8 plastic bar a minute) and 15.12 for the 13 furnaces' worth of 4.32 + 6.48 + 4.32
    assert.are.same({["iron-ore"] = "60", ["copper-ore"] = "150", coal = "65.52", ["crude-oil"] = "2240"}, amounts)
  end)

  it("refuses when the game has no oil refinery or no chemical plant for the plants of the part", function()
    for _, missing in ipairs({"oil-refinery", "chemical-plant"}) do
      _G.prototypes = the_game{missing_entities = {missing}}

      local result, error_message = generator.generate("advanced-circuit", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-missing-prototype"}, error_message)
    end
  end)

  it("refuses when the game has no recipe that makes the fluid the plants take, and says which fluid", function()
    _G.prototypes = oil_game.the_game_without_recipe("basic-oil-processing")

    local result, error_message = generator.generate("advanced-circuit", 10)

    assert.is_nil(result)
    assert.are.same({"blueprint-generation.error-no-recipe", {"fluid-name.petroleum-gas"}}, error_message)
  end)
end)
