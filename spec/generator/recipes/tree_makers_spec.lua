-- spec/generator/recipes/tree_makers_spec.lua
-- The recipe that makes a fluid for a force (scripts/generator/recipes/tree.lua, `recipe_choices.fluid_supply`): the best of the recipes derived for it that the
-- force has unlocked, with the recipes that crack what else it makes. The stand-ins of the game are those of spec/support/oil_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local oil_game = require("spec.support.oil_game")
local recipe_tree = require("scripts.generator.recipes.tree")

local fake_force = builders.fake_force

describe("the recipe that makes a fluid for a force", function()
  before_each(function()
    _G.prototypes = oil_game.the_cracking_game()
  end)

  it("is the first of the config's recipes without a force, which has researched nothing", function()
    assert.are.equal("basic-oil-processing", recipe_tree.fluid_maker("petroleum-gas", nil))
  end)

  it("is the last of them once the force has unlocked it and the recipes that crack what else it makes", function()
    assert.are.equal("advanced-oil-processing", recipe_tree.fluid_maker("petroleum-gas", fake_force{}))
  end)

  it("is the first of them while the force has not unlocked the last", function()
    local force = fake_force{locked = {"advanced-oil-processing"}}

    assert.are.equal("basic-oil-processing", recipe_tree.fluid_maker("petroleum-gas", force))
  end)

  it("is the first of them while the force lacks a recipe that cracks, though it has unlocked the last", function()
    for _, cracking in ipairs({"heavy-oil-cracking", "light-oil-cracking"}) do
      local force = fake_force{locked = {cracking}}

      assert.are.equal("basic-oil-processing", recipe_tree.fluid_maker("petroleum-gas", force), cracking)
    end
  end)

  it("is the first of them when the force does not know the last at all", function()
    local force = fake_force{absent = {"advanced-oil-processing"}}

    assert.are.equal("basic-oil-processing", recipe_tree.fluid_maker("petroleum-gas", force))
  end)

  it("is the first of them when the game has not the last, whatever the force says", function()
    _G.prototypes = oil_game.the_game()

    assert.are.equal("basic-oil-processing", recipe_tree.fluid_maker("petroleum-gas", fake_force{}))
  end)

  it("is the first of them when the game has not a recipe that cracks", function()
    local recipes = {}
    for name, recipe in pairs(oil_game.RECIPES) do
      recipes[name] = recipe
    end
    for name, recipe in pairs(oil_game.CRACKING_RECIPES) do
      recipes[name] = name ~= "light-oil-cracking" and recipe or nil
    end
    _G.prototypes = oil_game.the_game{recipes = recipes}

    assert.are.equal("basic-oil-processing", recipe_tree.fluid_maker("petroleum-gas", fake_force{}))
  end)

  it("is nothing for a fluid the config names no recipe for", function()
    assert.is_nil(recipe_tree.fluid_maker("water", fake_force{}))
  end)

  describe("read_maker", function()
    it("reads the step of basic oil processing for the petroleum gas it makes, for a force that has not unlocked the better recipe", function()
      local step = recipe_tree.read_maker("petroleum-gas", fake_force{locked = {"advanced-oil-processing"}})

      assert.are.same({"basic-oil-processing", "petroleum-gas"}, {step.recipe.name, step.item})
    end)

    it("reads the step of advanced oil processing for the petroleum gas, which is the one of its three products asked for", function()
      local step = recipe_tree.read_maker("petroleum-gas", fake_force{})

      assert.are.same({"advanced-oil-processing", "petroleum-gas"}, {step.recipe.name, step.item})
    end)

    it("says that no recipe makes a fluid the config names none for", function()
      local step, message = recipe_tree.read_maker("water", fake_force{})

      assert.are.same({nil, {"blueprint-generation.error-no-recipe", {"fluid-name.water"}}}, {step, message})
    end)
  end)

  describe("has_supplier", function()
    it("is true for the fluids a recipe on belts takes from a part of the blueprint: a row, a chain, an oil blueprint", function()
      for _, fluid in ipairs({"petroleum-gas", "sulfuric-acid", "heavy-oil", "light-oil", "lubricant"}) do
        assert.is_true(recipe_tree.has_supplier(fluid), fluid)
      end
    end)

    it("is false for a fluid that comes in by a pipe", function()
      assert.is_false(recipe_tree.has_supplier("water"))
    end)
  end)
end)
