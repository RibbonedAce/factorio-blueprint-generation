-- spec/generator/kinds/belts_advanced_gas_spec.lua
-- Recipes on belts that take petroleum gas, or something made of it in plants, when advanced oil processing makes the gas (`config.fluid_makers`): the
-- plastic bar of the advanced circuits, the sulfur and the plastic of the chemical science pack, and the barrel of the gas, whose oil blueprint stands
-- beside the column that fills it. The stand-ins of the game are those of spec/support/oil_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local oil_game = require("spec.support.oil_game")
local validator = require("spec.support.blueprint_validator")

local count_named, fake_force = builders.count_named, builders.fake_force

local ADVANCED = "advanced-oil-processing"

local function built(recipe, rate, force)
  _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}
  local result = generator.generate(recipe, rate, force or fake_force{})
  assert.is_not_nil(result)
  return result
end

local function recipes_in(result)
  local found = {}
  for _, entity in ipairs(result.entities) do
    if entity.recipe then
      found[entity.recipe] = true
    end
  end
  return found
end

local function passes(result)
  return validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog())
end

-- How many machines are set to a recipe.
local function machines_of(result, recipe)
  local found = 0
  for _, entity in ipairs(result.entities) do
    found = found + (entity.recipe == recipe and 1 or 0)
  end
  return found
end

describe("a recipe on belts whose petroleum gas advanced oil processing makes", function()
  describe("with a step made in plants (the plastic bar of the advanced circuit)", function()
    for _, rate in ipairs({1, 20, 75}) do
      it("builds an advanced-circuit blueprint that passes the validator, with the rate " .. rate, function()
        assert.are.same({}, passes(built("advanced-circuit", rate)))
      end)
    end

    it("holds the oil blueprint and the plants of the plastic as a column among the columns of the recipe", function()
      local found = recipes_in(built("advanced-circuit", 20))

      for _, name in ipairs({ADVANCED, "heavy-oil-cracking", "light-oil-cracking", "plastic-bar", "advanced-circuit", "copper-cable", "electronic-circuit"}) do
        assert.is_true(found[name], name)
      end
      assert.is_nil(found["basic-oil-processing"])
    end)

    it("brings the crude oil and the water in once each, by a pump each", function()
      local result = built("advanced-circuit", 20)

      local amounts = oil_game.taken(result)
      assert.are.equal(2, count_named(result.entities, "pump"))
      assert.are.same({"1200", "1590"}, {amounts["crude-oil"], amounts.water})
    end)

    it("takes its gas from basic oil processing for a force that has not unlocked advanced oil processing", function()
      _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}

      local result = generator.generate("advanced-circuit", 20, fake_force{locked = {ADVANCED}})

      assert.are.same({true, nil}, {recipes_in(result)["basic-oil-processing"], recipes_in(result)[ADVANCED]})
    end)
  end)

  describe("with two parts that make petroleum gas, the plastic bar and the sulfur of the chemical science pack", function()
    for _, rate in ipairs({1, 20, 50}) do
      it("builds a chemical-science-pack blueprint that passes the validator, with each part's gas apart, with the rate " .. rate, function()
        assert.are.same({}, passes(built("chemical-science-pack", rate)))
      end)
    end

    it("builds an oil blueprint for each part, which take the water and the crude oil that come in once each", function()
      local result = built("chemical-science-pack", 20)

      assert.are.same({2, 2}, {machines_of(result, ADVANCED) > 0 and 2 or 0, count_named(result.entities, "pump")})
      assert.are.same({true, true}, {recipes_in(result)["plastic-bar"], recipes_in(result)["sulfur"]})
    end)
  end)

  describe("with a step that takes the gas itself (the barrel of it)", function()
    for _, rate in ipairs({1, 20, 225}) do
      it("builds a gas-flask blueprint that passes the validator, with the rate " .. rate, function()
        assert.are.same({}, passes(built("gas-flask", rate)))
      end)
    end

    it("holds the oil blueprint of the petroleum gas beside the column that fills the flasks", function()
      local found = recipes_in(built("gas-flask", 20))

      assert.is_true(found[ADVANCED] and found["heavy-oil-cracking"] and found["light-oil-cracking"] and found["gas-flask"])
      assert.is_nil(found["basic-oil-processing"])
    end)

    it("needs no chest, as the oils of the other barrels do: nothing is left over of the gas", function()
      local chests = {"wooden-chest", "iron-chest", "steel-chest", "storage-chest"}

      local gas = built("gas-flask", 20, fake_force{locked = chests})

      assert.are.same({}, passes(gas))
      assert.are.equal(0, count_named(gas.entities, "storage-chest"))
    end)

    it("brings the crude oil and the water in by a pump each, which no pump brings the gas through", function()
      local result = built("gas-flask", 20)

      assert.are.equal(2, count_named(result.entities, "pump"))
      assert.is_nil(oil_game.taken(result)["petroleum-gas"])
    end)

    it("takes its gas from basic oil processing for a force that has not unlocked advanced oil processing", function()
      _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}

      local result = generator.generate("gas-flask", 20, fake_force{locked = {ADVANCED}})

      assert.are.same({true, nil}, {recipes_in(result)["basic-oil-processing"], recipes_in(result)[ADVANCED]})
    end)
  end)

  describe("with the gas taken by several steps (a pair of flasks, an accumulator's batteries)", function()
    it("builds a flask-pair blueprint that passes the validator, with each part's petroleum gas apart", function()
      assert.are.same({}, passes(built("flask-pair", 20)))
    end)

    it("builds an accumulator blueprint that passes the validator, with the batteries' sulfur from the oil blueprint", function()
      assert.are.same({}, passes(built("accumulator", 20)))
    end)

    it("builds a gas-gadget blueprint, which takes the gas itself and plastic made in plants, with a part of each", function()
      local result = built("gas-gadget", 20)

      assert.are.same({}, passes(result))
      assert.are.equal(2, machines_of(result, ADVANCED) > 0 and 2 or 0)
    end)
  end)

  -- Concrete takes water from a pump, and so does the cracking of the plastic's gas: the player brings the water once.
  describe("with a step that takes water on its own besides the plants that take it (concrete and plastic)", function()
    local a_recipe, amount_of, fluid_of = builders.a_recipe, builders.amount_of, builders.fluid_of
    local wet = {
      ["stone-brick"] = a_recipe{energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}, category = "smelting"},
      ["concrete"] = a_recipe{
        energy = 10, ingredients = {amount_of(5, "stone-brick"), amount_of(1, "iron-ore"), fluid_of(100, "water")}, products = {amount_of(10, "concrete")},
        category = "crafting-with-fluid",
      },
      ["wet-gadget"] = a_recipe{energy = 2, ingredients = {amount_of(5, "concrete"), amount_of(2, "plastic-bar")}, products = {amount_of(1, "wet-gadget")}},
    }
    require("scripts.config").recipes["wet-gadget"] = true

    local function built_wet(rate)
      local items = {table.unpack(oil_game.ITEMS)}
      for _, name in ipairs({"stone", "stone-brick", "concrete", "wet-gadget"}) do
        items[#items + 1] = name
      end
      local recipes = builders.merged(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES), wet)
      _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100, items = items, recipes = recipes}
      local result = generator.generate("wet-gadget", rate, fake_force{})
      assert.is_not_nil(result)
      return result
    end

    -- The concrete assemblers take their water at the middle of the side they face.
    local function passes_wet(result)
      local entities, catalog = oil_game.named_by_system(result.entities), oil_game.systems_catalog()
      for _, entity in ipairs(entities) do
        if entity.recipe == "concrete" then
          entity.name = "concrete-assembler"
        end
      end
      catalog["concrete-assembler"] = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_connections = {water = {{x = 1, y = -1}}}}
      return validator.validate(entities, catalog)
    end

    for _, rate in ipairs({1, 20, 60}) do
      it("brings the water in once, by one pump with a panel of its own, at the rate " .. rate, function()
        local result = built_wet(rate)

        local water_panels = 0
        for _, panel in ipairs(oil_game.panels_of(result.entities)) do
          water_panels = water_panels + (panel == "water" and 1 or 0)
        end
        assert.are.same({}, passes_wet(result))
        assert.are.same({2, 1}, {count_named(result.entities, "pump"), water_panels})
      end)
    end
  end)
end)
