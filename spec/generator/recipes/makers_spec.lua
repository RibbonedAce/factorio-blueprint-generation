-- spec/generator/recipes/makers_spec.lua
-- Which recipe makes a thing when several do (scripts/generator/recipes/makers.lua) on small hand-made games: which makers are eligible, the funnel
-- rule, dominance on the scarce raws, and the tie by name. The base game's own recipes are checked in the game (tests/recipe_makers_test.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local recipe_makers = require("scripts.generator.recipes.makers")

local a_recipe, amount_of, fluid_of = builders.a_recipe, builders.amount_of, builders.fluid_of

---@param name string
---@param ingredients table[]
---@param products table[]
---@return table
local function recipe(name, ingredients, products)
  local prototype = a_recipe{energy = 1, ingredients = ingredients, products = products}
  prototype.name, prototype.hidden = name, false
  return prototype
end

-- The stand-in for the game: the recipes, a tile that gives water, resources that give the ore, the coal, the stone and the crude oil, and a stack
-- of 50 for every item (no ash: nothing on the map gives it).
---@param recipes table[]
local function game_with(recipes)
  local by_name, items, resources = {}, {}, {}
  for _, prototype in ipairs(recipes) do
    by_name[prototype.name] = prototype
    for _, flow in ipairs({table.unpack(prototype.ingredients), table.unpack(prototype.products)}) do
      items[flow.name] = flow.type == "item" and {stack_size = 50} or nil
    end
  end
  for _, raw in ipairs({{"item", "coal"}, {"item", "stone"}, {"item", "ore"}, {"fluid", "crude"}}) do
    resources[raw[2]] = {mineable_properties = {minable = true, products = {{type = raw[1], name = raw[2]}}}}
  end
  _G.prototypes = {recipe = by_name, item = items, tile = {water = {fluid = {name = "water"}}}, get_entity_filtered = function() return resources end}
end

-- Oil as the base game has it, with a basic recipe beside the refinery, and solid fuel from each of the three fluids.
local function oil_recipes()
  return {
    recipe("basic", {fluid_of(100, "crude")}, {fluid_of(45, "gas")}),
    recipe("refine", {fluid_of(100, "crude"), fluid_of(50, "water")}, {fluid_of(25, "heavy"), fluid_of(45, "light"), fluid_of(55, "gas")}),
    recipe("crack-heavy", {fluid_of(40, "heavy"), fluid_of(30, "water")}, {fluid_of(30, "light")}),
    recipe("crack-light", {fluid_of(30, "light"), fluid_of(30, "water")}, {fluid_of(20, "gas")}),
    recipe("fuel-from-gas", {fluid_of(20, "gas")}, {amount_of(1, "fuel")}),
    recipe("fuel-from-light", {fluid_of(10, "light")}, {amount_of(1, "fuel")}),
    recipe("fuel-from-heavy", {fluid_of(20, "heavy")}, {amount_of(1, "fuel")}),
  }
end

describe("the makers of the recipes", function()
  describe("the eligible makers", function()
    it("leave out a recipe that takes apart another, as emptying a barrel does", function()
      game_with({
        recipe("barrel", {amount_of(1, "ore")}, {amount_of(1, "barrel")}),
        recipe("fill", {amount_of(1, "barrel"), fluid_of(50, "crude")}, {amount_of(1, "full")}),
        recipe("empty", {amount_of(1, "full")}, {amount_of(1, "barrel"), fluid_of(50, "crude")}),
      })

      assert.are.same({"barrel"}, recipe_makers.ranked("item", "barrel"))
      assert.are.same({}, recipe_makers.ranked("fluid", "crude"))
    end)

    it("leave out a converter of the products of another recipe, though it makes one of them", function()
      game_with(oil_recipes())

      assert.are.same({"basic", "refine"}, recipe_makers.ranked("fluid", "gas"))
    end)

    it("leave out a recipe that depends on what it makes", function()
      game_with({
        recipe("split", {amount_of(10, "ore")}, {amount_of(1, "a"), amount_of(1, "b")}),
        recipe("grow", {amount_of(40, "a"), amount_of(5, "b")}, {amount_of(41, "a"), amount_of(2, "b")}),
      })

      assert.are.same({"split"}, recipe_makers.ranked("item", "a"))
    end)

    it("leave out a recipe that takes a raw nothing on the map gives (ash), when another makes the thing from the map", function()
      game_with({recipe("from-ash", {amount_of(1, "ash")}, {amount_of(1, "plate")}), recipe("from-ore", {amount_of(1, "ore")}, {amount_of(1, "plate")})})

      assert.are.same({"from-ore"}, recipe_makers.ranked("item", "plate"))
    end)

    it("leave out a recipe that needs a fluid that runs out and is not on the map (steam)", function()
      game_with({recipe("from-steam", {fluid_of(10, "steam"), amount_of(1, "ore")}, {amount_of(1, "plate")}), recipe("from-ore", {amount_of(1, "ore")}, {amount_of(1, "plate")})})

      assert.are.same({"from-ore"}, recipe_makers.ranked("item", "plate"))
    end)

    it("give none for a thing that no recipe makes from the map, and no maker", function()
      game_with({recipe("from-ash", {amount_of(1, "ash")}, {amount_of(1, "plate")})})

      assert.are.same({}, recipe_makers.ranked("item", "plate"))
      assert.is_nil(recipe_makers.maker_of("item", "plate"))
      assert.is_nil(recipe_makers.maker_of("item", "nothing"))
    end)
  end)

  describe("the order of the makers", function()
    it("puts the maker that needs less of every scarce raw after one that needs more, whatever the names", function()
      game_with({recipe("a-dear", {amount_of(1, "ore")}, {amount_of(1, "plate")}), recipe("b-cheap", {amount_of(1, "ore")}, {amount_of(2, "plate")})})

      assert.are.same({"a-dear", "b-cheap"}, recipe_makers.ranked("item", "plate"))
    end)

    it("does not count a free raw such as water, and counts what the converters make of the other products", function()
      game_with(oil_recipes())

      assert.are.same({"basic", "refine"}, recipe_makers.ranked("fluid", "gas"))
      assert.are.equal("refine", recipe_makers.maker_of("fluid", "gas"))
    end)

    it("takes the first name for the better when two need different raws", function()
      game_with({recipe("b-coal", {amount_of(1, "coal")}, {amount_of(1, "plate")}), recipe("a-ore", {amount_of(1, "ore")}, {amount_of(1, "plate")})})

      assert.are.same({"b-coal", "a-ore"}, recipe_makers.ranked("item", "plate"))
    end)

    it("counts the raws of what a maker takes, made by its best maker", function()
      game_with({
        recipe("plate", {amount_of(1, "ore")}, {amount_of(1, "plate")}),
        recipe("a-gear", {amount_of(4, "plate")}, {amount_of(1, "gear")}),
        recipe("b-gear", {amount_of(1, "plate")}, {amount_of(1, "gear")}),
      })

      assert.are.equal("b-gear", recipe_makers.maker_of("item", "gear"))
    end)
  end)

  describe("the funnel rule", function()
    it("takes solid fuel from the gas the oil is cracked into, though light oil makes it from less crude oil", function()
      game_with(oil_recipes())

      local ranked = recipe_makers.ranked("item", "fuel")

      assert.are.equal("fuel-from-gas", ranked[3])
      assert.are.equal("fuel-from-light", ranked[2], "light oil is cheaper in crude oil than heavy oil")
      assert.are.equal("fuel-from-heavy", ranked[1])
    end)

    it("does not apply to a maker whose fluid no recipe that makes several things makes", function()
      game_with({recipe("pump-fuel", {fluid_of(10, "crude")}, {amount_of(1, "fuel")}), recipe("ore-fuel", {amount_of(1, "ore")}, {amount_of(1, "fuel")})})

      assert.are.same({"pump-fuel", "ore-fuel"}, recipe_makers.ranked("item", "fuel"), "neither is held back, so the name decides: the first is the better, the last")
    end)
  end)
end)
