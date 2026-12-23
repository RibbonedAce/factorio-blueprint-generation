-- spec/generator/kinds/cracking_consumers_spec.lua
-- The recipes that take an oil of advanced oil processing, with the oil made from scratch (scripts/generator/kinds/cracking.lua): the cracking of the
-- heavy oil into light oil and of the light oil into petroleum gas, which make a fluid, and solid fuel from the light oil and from the heavy oil, which
-- make an item. Each is the blueprint of that oil with the plants of the recipe as its consumer at the east end (`config.cracked_fluids`), the other
-- fluids of the refineries dealt with as for the oil itself (`config.cracking`). The stand-in game is that of spec/support/oil_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local oil_game = require("spec.support.oil_game")
local validator = require("spec.support.blueprint_validator")

local a_machine, count_named, entities_named, fake_force = builders.a_machine, builders.count_named, builders.entities_named, builders.fake_force

local ADVANCED = "advanced-oil-processing"

-- What the recipes are, the most each makes a minute on basic belts, and the rates the specs build.
local CASES = {
  {recipe = "heavy-oil-cracking", most = "3970.58", rates = {1, 100, 1000}},
  {recipe = "light-oil-cracking", most = "13909.09", rates = {1, 100, 1000}},
  {recipe = "solid-fuel-from-light-oil", most = "900", rates = {1, 100, 400}},
  {recipe = "solid-fuel-from-heavy-oil", most = "264.7", rates = {1, 100, 250}},
}

local function built(recipe, rate, force, changes)
  _G.prototypes = oil_game.the_cracking_game(changes)
  local result, message = generator.generate(recipe, rate, force)
  assert.is_not_nil(result, recipe .. " at " .. rate .. " is refused: " .. tostring(message and message[1]))
  return result
end

-- How many machines of each recipe a blueprint has.
local function counts_of(result)
  local found = {}
  for _, entity in ipairs(result.entities) do
    if entity.recipe then
      found[entity.recipe] = (found[entity.recipe] or 0) + 1
    end
  end
  return found
end

-- What the validator finds wrong with the blueprint, with the plants told apart as the stand-in's catalog has them.
local function problems_of(result, recipe)
  return validator.validate(oil_game.named_consumer(result.entities, recipe), oil_game.cracking_catalog())
end

-- The west and the east tile column of the machines set to a recipe.
local function columns_of(result, recipe)
  local west, east = math.huge, -math.huge
  for _, entity in ipairs(entities_named(result.entities, "chemical-plant")) do
    if entity.recipe == recipe then
      west, east = math.min(west, entity.position.x - 1.5), math.max(east, entity.position.x + 1.5)
    end
  end
  return west, east
end

-- What each machine set to a recipe asks for, by the recipe: the names of the modules, one for each slot.
local function requests_by_recipe(result)
  local found = {}
  for _, entity in ipairs(result.entities) do
    if entity.recipe then
      local names = {}
      for _, request in ipairs(entity.items or {}) do
        for _ in ipairs(request.items.in_inventory) do
          names[#names + 1] = request.id.name
        end
      end
      found[entity.recipe] = names
    end
  end
  return found
end

describe("the recipes that take an oil of advanced oil processing", function()
  for _, case in ipairs(CASES) do
    describe(case.recipe, function()
      for _, rate in ipairs(case.rates) do
        it("builds a blueprint that passes the validator, with the rate " .. rate, function()
          local result = built(case.recipe, rate)

          assert.are.same({}, problems_of(result, case.recipe))
        end)

        it("builds a blueprint with chests and the medium pole that passes the validator, with the rate " .. rate, function()
          local result = built(case.recipe, rate, fake_force{})

          assert.are.same({}, problems_of(result, case.recipe))
        end)
      end

      it("names the most it makes", function()
        _G.prototypes = oil_game.the_cracking_game()

        assert.are.same({"blueprint-generation.max-rate", case.most}, generator.max_rate_message(case.recipe))
      end)

      it("refuses a rate above that", function()
        _G.prototypes = oil_game.the_cracking_game()

        local result = generator.generate(case.recipe, tonumber(case.most) + 1)

        assert.is_nil(result)
      end)

      it("refuses the recipe until the force has researched it", function()
        _G.prototypes = oil_game.the_cracking_game()

        local result, message = generator.generate(case.recipe, 100, fake_force{locked = {case.recipe}})

        assert.is_nil(result)
        assert.are.equal("blueprint-generation.error-locked", message[1])
      end)

      it("says something is missing when the game lacks advanced oil processing", function()
        local recipes = builders.merged(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES))
        recipes[ADVANCED] = nil
        _G.prototypes = oil_game.the_game({recipes = recipes})

        local result, message = generator.generate(case.recipe, 100)

        assert.is_nil(result)
        assert.are.same({"blueprint-generation.error-missing-prototype"}, message)
      end)
    end)
  end

  describe("the cracking of the heavy oil", function()
    it("builds the refineries, the plants that crack light oil, the plants of its own and those of the solid fuel the rate needs", function()
      local result = built("heavy-oil-cracking", 300)

      assert.are.same({[ADVANCED] = 2, ["heavy-oil-cracking"] = 1, ["light-oil-cracking"] = 1, ["solid-fuel-from-petroleum-gas"] = 2}, counts_of(result))
    end)

    it("says what it makes of light oil and of the solid fuel left over and what it takes a minute", function()
      local result = built("heavy-oil-cracking", 300)

      assert.are.same({"blueprint-generation.generated-with-leftover", "375", {"fluid-name.light-oil"}, "85", {"item-name.solid-fuel"}, {"",
        {"blueprint-generation.raw-amount", "2275", {"fluid-name.water"}}, ", ",
        {"blueprint-generation.raw-amount", "2000", {"fluid-name.crude-oil"}}}}, result.message)
    end)

    it("stands its plants east of the plants of the solid fuel, with the heavy oil taken on to them", function()
      local result = built("heavy-oil-cracking", 300)

      local _, fuel_east = columns_of(result, "solid-fuel-from-petroleum-gas")
      local consumer_west = columns_of(result, "heavy-oil-cracking")
      assert.is_true(consumer_west > fuel_east)
    end)

    it("keeps productivity modules in its plants and out of the runoff, which takes speed modules", function()
      local machines = {
        ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = oil_game.REFINERY_BOXES, module_slots = 3},
        ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = oil_game.PLANT_BOXES, module_slots = 3},
      }

      local result = built("heavy-oil-cracking", 300, fake_force{}, {module_tiers = 1, machines = machines})

      local found = requests_by_recipe(result)
      local productive = {"productivity-module", "productivity-module", "productivity-module"}
      assert.are.same(productive, found["heavy-oil-cracking"])
      for _, runoff in ipairs({"light-oil-cracking", "solid-fuel-from-petroleum-gas"}) do
        for _, name in ipairs(found[runoff]) do
          assert.are_not.equal("productivity-module", name, runoff .. " takes a productivity module")
        end
      end
    end)
  end)

  describe("the cracking of the light oil", function()
    it("builds the refineries, the plants that crack heavy oil, the plants of its own and those of the solid fuel the rate needs", function()
      local result = built("light-oil-cracking", 3000)

      assert.are.same({[ADVANCED] = 6, ["heavy-oil-cracking"] = 2, ["light-oil-cracking"] = 5, ["solid-fuel-from-petroleum-gas"] = 4}, counts_of(result))
    end)

    it("turns the petroleum gas of the refineries into solid fuel and makes petroleum gas of the light oil only", function()
      local result = built("light-oil-cracking", 300)

      assert.are.same({"blueprint-generation.generated-with-leftover", "510", {"fluid-name.petroleum-gas"}, "33", {"item-name.solid-fuel"}, {"",
        {"blueprint-generation.raw-amount", "1590", {"fluid-name.water"}}, ", ",
        {"blueprint-generation.raw-amount", "1200", {"fluid-name.crude-oil"}}}}, result.message)
    end)

    it("stands its plants east of the plants of the solid fuel", function()
      local result = built("light-oil-cracking", 300)

      local _, fuel_east = columns_of(result, "solid-fuel-from-petroleum-gas")
      local consumer_west = columns_of(result, "light-oil-cracking")
      assert.is_true(consumer_west > fuel_east)
    end)
  end)

  describe("solid fuel from light oil", function()
    it("builds the refineries, the plants that crack heavy oil, those of the solid fuel from the light oil and those of the gas the rate needs", function()
      local result = built("solid-fuel-from-light-oil", 300)

      assert.are.same({
        [ADVANCED] = 4, ["heavy-oil-cracking"] = 1, ["solid-fuel-from-light-oil"] = 5, ["solid-fuel-from-petroleum-gas"] = 3,
      }, counts_of(result))
    end)

    it("says what it makes of solid fuel from the oil and from the gas left over, and what it takes a minute", function()
      local result = built("solid-fuel-from-light-oil", 30)

      assert.are.same({"blueprint-generation.generated-with-leftover", "60", {"item-name.solid-fuel"}, "25.88", {"item-name.solid-fuel"}, {"",
        {"blueprint-generation.raw-amount", "647.06", {"fluid-name.water"}}, ", ",
        {"blueprint-generation.raw-amount", "941.18", {"fluid-name.crude-oil"}}}}, result.message)
    end)

    it("puts no chest by its belt, which leaves the blueprint open: the chests are the leftover's, west of its plants", function()
      local result = built("solid-fuel-from-light-oil", 400, fake_force{})

      local consumer_west = columns_of(result, "solid-fuel-from-light-oil")
      assert.is_true(count_named(result.entities, "storage-chest") > 0)
      for _, chest in ipairs(entities_named(result.entities, "storage-chest")) do
        assert.is_true(chest.position.x < consumer_west, "a chest east of the plants of the consumer")
      end
    end)
  end)

  describe("solid fuel from heavy oil", function()
    it("builds the refineries, the plants that crack light oil, those of the solid fuel from the heavy oil and those of the gas the rate needs", function()
      local result = built("solid-fuel-from-heavy-oil", 150)

      assert.are.same({
        [ADVANCED] = 10, ["light-oil-cracking"] = 6, ["solid-fuel-from-heavy-oil"] = 3, ["solid-fuel-from-petroleum-gas"] = 9,
      }, counts_of(result))
    end)

    it("makes all the petroleum gas into solid fuel for the chests, as for the heavy oil itself", function()
      local result = built("solid-fuel-from-heavy-oil", 30)

      assert.are.same({"blueprint-generation.generated-with-leftover", "30", {"item-name.solid-fuel"}, "102", {"item-name.solid-fuel"}, {"",
        {"blueprint-generation.raw-amount", "2280", {"fluid-name.water"}}, ", ",
        {"blueprint-generation.raw-amount", "2400", {"fluid-name.crude-oil"}}}}, result.message)
    end)
  end)
end)
