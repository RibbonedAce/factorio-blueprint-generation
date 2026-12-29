-- spec/generator/recipes/roles_spec.lua
-- The rules for the other products of a recipe (scripts/generator/recipes/roles.lua) on small hand-made games: the converters and their order, the
-- recipe that turns what is left into one item (the fewest stacks, then the fewest raw items from outside), and what no rule allows. The base game's
-- own recipes are checked in the game (tests/recipe_roles_test.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local recipe_roles = require("scripts.generator.recipes.roles")
local policies = require("scripts.generator.parts.policies")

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

-- The stand-in for the game: the recipes, a tile that gives water, and an item prototype for every item a recipe mentions (a stack of 50, or of the
-- size `stacks` gives).
---@param recipes table[]
---@param stacks? table<string, integer>
local function game_with(recipes, stacks)
  local by_name, items = {}, {}
  for _, prototype in ipairs(recipes) do
    by_name[prototype.name] = prototype
    for _, flow in ipairs({table.unpack(prototype.ingredients), table.unpack(prototype.products)}) do
      if flow.type == "item" then
        items[flow.name] = {stack_size = (stacks or {})[flow.name] or 50}
      end
    end
  end
  local resources = {}
  for _, raw in ipairs({{"item", "coal"}, {"item", "stone"}, {"item", "ore"}, {"fluid", "crude"}}) do
    resources[raw[2]] = {mineable_properties = {minable = true, products = {{type = raw[1], name = raw[2]}}}}
  end
  _G.prototypes = {recipe = by_name, item = items, tile = {water = {fluid = {name = "water"}}}, get_entity_filtered = function() return resources end}
end

-- Oil as the base game has it: a refinery makes three fluids from crude oil and water, two crackings turn heavy oil into light oil and light oil
-- into gas, and gas makes solid fuel, or plastic with a coal. Crude oil and coal are raw; water is free.
local function oil_recipes()
  return {
    recipe("refine", {fluid_of(100, "crude"), fluid_of(50, "water")}, {fluid_of(25, "heavy"), fluid_of(45, "light"), fluid_of(55, "gas")}),
    recipe("crack-heavy", {fluid_of(40, "heavy"), fluid_of(30, "water")}, {fluid_of(30, "light")}),
    recipe("crack-light", {fluid_of(30, "light"), fluid_of(30, "water")}, {fluid_of(20, "gas")}),
    recipe("fuel-from-gas", {fluid_of(20, "gas")}, {amount_of(1, "fuel")}),
    recipe("plastic", {fluid_of(20, "gas"), amount_of(1, "coal")}, {amount_of(2, "plastic")}),
  }
end

---@param recipes table[]
---@param extra table[]
---@return table[]
local function with(recipes, extra)
  for _, added in ipairs(extra) do
    recipes[#recipes + 1] = added
  end
  return recipes
end

describe("the roles of the recipes", function()
  describe("the converters", function()
    it("turn the other products towards the one asked for, in the order the fluids pass them", function()
      game_with(oil_recipes())

      local handling = recipe_roles.handling("refine", "gas")

      assert.are.same({"crack-heavy", "crack-light"}, handling.converters)
      assert.is_nil(handling.leftover)
      assert.are.same({}, handling.unsunk)
    end)

    it("keep that order when the names say the reverse", function()
      local recipes = oil_recipes()
      recipes[2] = recipe("z-heavy", {fluid_of(40, "heavy"), fluid_of(30, "water")}, {fluid_of(30, "light")})
      recipes[3] = recipe("a-light", {fluid_of(30, "light"), fluid_of(30, "water")}, {fluid_of(20, "gas")})
      game_with(recipes)

      assert.are.same({"z-heavy", "a-light"}, recipe_roles.handling("refine", "gas").converters)
    end)

    it("take no recipe that makes something of its own on the way: tipping the balance makes no side product", function()
      game_with(with(oil_recipes(), {recipe("a-dirty", {fluid_of(30, "light"), fluid_of(30, "water")}, {fluid_of(25, "gas"), fluid_of(5, "sludge")})}))

      assert.are.same({"crack-heavy", "crack-light"}, recipe_roles.handling("refine", "gas").converters)
    end)

    it("take one raw item from outside, and no recipe that takes two", function()
      local recipes = oil_recipes()
      recipes[3] = recipe("crack-light", {fluid_of(30, "light"), amount_of(1, "coal")}, {fluid_of(20, "gas")})
      game_with(recipes)
      assert.are.same({"crack-heavy", "crack-light"}, recipe_roles.handling("refine", "gas").converters)

      recipes[3] = recipe("crack-light", {fluid_of(30, "light"), amount_of(1, "coal"), amount_of(1, "stone")}, {fluid_of(20, "gas")})
      game_with(recipes)
      local handling = recipe_roles.handling("refine", "gas")
      assert.are.same({}, handling.converters, "no converter leads to the gas, so none is used")
      assert.are.same({"heavy", "light"}, handling.unsunk)
    end)

    it("take no recipe that needs a fluid that runs out", function()
      local recipes = oil_recipes()
      recipes[3] = recipe("crack-light", {fluid_of(30, "light"), fluid_of(30, "steam")}, {fluid_of(20, "gas")})
      game_with(recipes)

      local handling = recipe_roles.handling("refine", "gas")

      assert.are.same({}, handling.converters)
      assert.are.same({"heavy", "light"}, handling.unsunk)
    end)
  end)

  describe("the recipe that turns what is left into one item", function()
    it("takes the leftover gas of a rate of light oil, and the converters on the way to the one asked for", function()
      game_with(oil_recipes())

      local handling = recipe_roles.handling("refine", "light")

      assert.are.same({"crack-heavy"}, handling.converters)
      assert.are.equal("fuel-from-gas", handling.leftover)
    end)

    it("cracks the light oil into gas first when the rate is of heavy oil, which is fewer stacks than turning it into an item as it is", function()
      game_with(with(oil_recipes(), {recipe("fuel-from-light", {fluid_of(10, "light")}, {amount_of(1, "fuel")})}))

      local handling = recipe_roles.handling("refine", "heavy")

      assert.are.same({"crack-light"}, handling.converters)
      assert.are.equal("fuel-from-gas", handling.leftover)
    end)

    it("takes the recipe with no raw item from outside when two make as many stacks", function()
      game_with(oil_recipes(), {fuel = 50, plastic = 100})

      assert.are.equal("fuel-from-gas", recipe_roles.handling("refine", "light").leftover)
    end)

    it("tells the policy of the leftovers which recipe's leftovers it is choosing a sink for, and the product asked for", function()
      game_with(oil_recipes(), {fuel = 50, plastic = 100})
      local told
      local asks = {id = "asks", better = function(first, second, context)
        told = context
        return first.recipe < second.recipe
      end}

      policies.run({leftover = asks}, function() recipe_roles.handling("refine", "light") end)

      assert.are.same({recipe_name = "refine", product_name = "light"}, told)
    end)

    it("takes the recipe with fewer stacks, though it takes a raw item", function()
      game_with(oil_recipes(), {fuel = 50, plastic = 200})

      assert.are.equal("plastic", recipe_roles.handling("refine", "light").leftover)
    end)

    it("takes no recipe that needs two raw items from outside", function()
      game_with(with(oil_recipes(), {recipe("alloy", {fluid_of(20, "gas"), amount_of(1, "coal"), amount_of(1, "stone")}, {amount_of(100, "alloy")})}))

      assert.are.equal("fuel-from-gas", recipe_roles.handling("refine", "light").leftover)
    end)

    it("takes no recipe that also takes another thing of the chain, whatever the rates (rocket fuel takes solid fuel and light oil)", function()
      game_with(with(oil_recipes(), {recipe("rocket", {amount_of(10, "fuel"), fluid_of(10, "light")}, {amount_of(1, "rocket")})}), {rocket = 1000})

      assert.are.equal("fuel-from-gas", recipe_roles.handling("refine", "heavy").leftover)
    end)

    it("takes no recipe that makes a fluid or two things", function()
      game_with(with(oil_recipes(), {
        recipe("lube", {fluid_of(20, "gas")}, {fluid_of(20, "lubricant")}),
        recipe("pair", {fluid_of(20, "gas")}, {amount_of(1, "left"), amount_of(1, "right")}),
      }))

      assert.are.equal("fuel-from-gas", recipe_roles.handling("refine", "light").leftover)
    end)

    it("leaves a fluid that no recipe turns into an item as unsunk, for the generator to refuse", function()
      local recipes = oil_recipes()
      game_with({recipes[1], recipes[2], recipes[3]})

      local handling = recipe_roles.handling("refine", "light")

      assert.is_nil(handling.leftover)
      assert.are.same({"gas"}, handling.unsunk)
    end)

    it("leaves an item that no recipe turns into another as unsunk too, which a belt carries off", function()
      game_with({recipe("split", {amount_of(10, "ore")}, {amount_of(1, "a"), amount_of(1, "b")})})

      local handling = recipe_roles.handling("split", "a")

      assert.are.same({}, handling.converters)
      assert.is_nil(handling.leftover)
      assert.are.same({"b"}, handling.unsunk)
    end)
  end)

  describe("which recipes have a handling", function()
    it("gives none for a recipe of one product, a product it does not make or a recipe the game does not have", function()
      game_with(oil_recipes())

      assert.is_nil(recipe_roles.handling("crack-light", "gas"))
      assert.is_nil(recipe_roles.handling("refine", "sludge"))
      assert.is_nil(recipe_roles.handling("nothing", "gas"))
    end)

    it("gives none for a recipe that takes apart another, though it makes two things (emptying a barrel)", function()
      game_with({
        recipe("fill", {amount_of(1, "barrel"), fluid_of(50, "crude")}, {amount_of(1, "full")}),
        recipe("empty", {amount_of(1, "full")}, {amount_of(1, "barrel"), fluid_of(50, "crude")}),
      })

      assert.is_nil(recipe_roles.handling("empty", "crude"))
      assert.is_false(recipe_roles.makes_several("empty"))
    end)

    it("counts only what a craft makes more of than it takes, so a recipe that gives back what it takes is a recipe of one", function()
      game_with({recipe("liquefy", {amount_of(10, "coal"), fluid_of(25, "heavy"), fluid_of(50, "steam")}, {fluid_of(90, "heavy"), fluid_of(20, "light")})})

      assert.is_not_nil(recipe_roles.handling("liquefy", "heavy"))
      assert.are.equal("heavy", recipe_roles.handling("liquefy", "heavy") and "heavy")
    end)
  end)

  describe("the product the picker starts with", function()
    it("is the one the converters turn every other product into", function()
      game_with(oil_recipes())

      assert.are.equal("gas", recipe_roles.default_product("refine"))
    end)

    it("is the first product the recipe lists when no converter joins them", function()
      game_with({recipe("split", {amount_of(10, "ore")}, {amount_of(1, "b"), amount_of(1, "a")})})

      assert.are.equal("b", recipe_roles.default_product("split"))
    end)

    it("is the product of a recipe of one, and nothing for a recipe the game does not have", function()
      game_with(oil_recipes())

      assert.are.equal("gas", recipe_roles.default_product("crack-light"))
      assert.is_nil(recipe_roles.default_product("nothing"))
    end)
  end)
end)
