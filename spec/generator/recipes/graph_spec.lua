-- spec/generator/recipes/graph_spec.lua
-- The graph of the recipes (scripts/generator/recipes/graph.lua) on small hand-made games: who makes and takes what, the recipes that take apart what
-- another puts together, which things are raw, and which raws are free. The base game's own recipes are checked in the game (tests/recipe_graph_test.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_true`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local recipe_graph = require("scripts.generator.recipes.graph")

local a_recipe, amount_of, chance_of, fluid_of = builders.a_recipe, builders.amount_of, builders.chance_of, builders.fluid_of

-- A recipe prototype with its name.
---@param name string
---@param ingredients table[]
---@param products table[]
---@param hidden? boolean
---@return table
local function recipe(name, ingredients, products, hidden)
  local prototype = a_recipe{energy = 1, ingredients = ingredients, products = products}
  prototype.name, prototype.hidden = name, hidden or false
  return prototype
end

-- What the recipes take and no recipe makes, as a kind and a name each: with no list given, the map gives these (so a recipe that takes them can run).
---@param recipes table[]
---@return {[1]: string, [2]: string}[]
local function unmade_things(recipes)
  local made, things = {}, {}
  for _, prototype in ipairs(recipes) do
    for _, product in ipairs(prototype.products) do
      made[(product.type or "item") .. " " .. product.name] = true
    end
  end
  for _, prototype in ipairs(recipes) do
    for _, ingredient in ipairs(prototype.ingredients) do
      local key = (ingredient.type or "item") .. " " .. ingredient.name
      if not made[key] then
        made[key] = true
        things[#things + 1] = {ingredient.type or "item", ingredient.name}
      end
    end
  end
  return things
end

-- The stand-in for the game: these recipes, and tiles that give the fluids in `tile_fluids`. The map gives what `mined` says a resource gives, as a
-- kind and a name each; without a list, it gives everything that the recipes take and none makes.
---@param recipes table[]
---@param tile_fluids? string[]
---@param mined? {[1]: string, [2]: string}[]
local function game_with(recipes, tile_fluids, mined)
  local by_name, tiles, resources = {}, {}, {}
  for index, thing in ipairs(mined or unmade_things(recipes)) do
    resources["resource-" .. index] = {mineable_properties = {minable = true, products = {{type = thing[1], name = thing[2]}}}}
  end
  for _, prototype in ipairs(recipes) do
    by_name[prototype.name] = prototype
  end
  for index, fluid in ipairs(tile_fluids or {}) do
    tiles["tile-" .. index] = {fluid = {name = fluid}}
  end
  tiles["land"] = {}
  _G.prototypes = {recipe = by_name, tile = tiles, get_entity_filtered = function() return resources end}
end

-- A barrel game: a barrel from a plate, filled with a fluid and emptied again, and a fluid that only a pump gives (nothing makes it).
local function barrel_recipes()
  return {
    recipe("barrel", {amount_of(1, "plate")}, {amount_of(1, "barrel")}),
    recipe("fill", {amount_of(1, "barrel"), fluid_of(50, "oil")}, {amount_of(1, "oil-barrel")}),
    recipe("empty", {amount_of(1, "oil-barrel")}, {amount_of(1, "barrel"), fluid_of(50, "oil")}),
    recipe("plate", {amount_of(1, "ore")}, {amount_of(1, "plate")}),
  }
end

describe("the graph of the recipes", function()
  describe("what it holds", function()
    it("lists the recipes by name, with who makes and who takes each thing, and counts what a product with a chance averages", function()
      game_with({
        recipe("uranium-processing", {amount_of(10, "ore")}, {chance_of(0.007, "u235"), chance_of(0.993, "u238")}),
        recipe("cracking", {fluid_of(40, "heavy"), fluid_of(30, "water")}, {fluid_of(30, "light")}),
      })

      local graph = recipe_graph.graph()

      assert.are.equal("cracking", graph.recipes[1].name)
      assert.are.equal("uranium-processing", graph.recipes[2].name)
      assert.are.equal("light", recipe_graph.makers_of("fluid", "light")[1].products[1].name)
      assert.are.equal("cracking", recipe_graph.takers_of("fluid", "heavy")[1].name)
      assert.are.same({}, recipe_graph.makers_of("fluid", "heavy"))
      assert.are.equal(0.007, graph.by_name["uranium-processing"].products[1].amount)
      assert.are.equal("fluid", graph.by_name["cracking"].ingredients[1].kind)
    end)

    it("keeps an item and a fluid of one name apart", function()
      game_with({recipe("make-item", {amount_of(1, "ore")}, {amount_of(1, "x")}), recipe("make-fluid", {amount_of(1, "ore")}, {fluid_of(1, "x")})})

      assert.are.equal("make-item", recipe_graph.makers_of("item", "x")[1].name)
      assert.are.equal("make-fluid", recipe_graph.makers_of("fluid", "x")[1].name)
    end)

    it("leaves out a hidden recipe and a recipe that makes nothing", function()
      game_with({recipe("recycling", {amount_of(1, "plate")}, {amount_of(1, "ore")}, true), recipe("parameter", {}, {})})

      assert.are.same({}, recipe_graph.graph().recipes)
    end)

    it("stops when a recipe takes something that is neither an item nor a fluid", function()
      local prototype = recipe("odd", {amount_of(1, "ore")}, {amount_of(1, "plate")})
      prototype.ingredients[1].type = "research-progress"
      game_with({prototype})

      assert.has_error(function() recipe_graph.graph() end, "generator: the game gives an ingredient of the type research-progress in the recipe odd")
    end)
  end)

  describe("the recipes that take apart what another puts together", function()
    it("marks emptying a barrel, which makes two things from one, and not filling it", function()
      game_with(barrel_recipes())

      local graph = recipe_graph.graph()

      assert.are.equal("fill", graph.by_name["empty"].undoes)
      assert.is_nil(graph.by_name["fill"].undoes)
      assert.is_nil(graph.by_name["barrel"].undoes)
    end)

    it("marks neither of a pair that makes as many things as it takes apart", function()
      game_with({recipe("pack", {amount_of(1, "loose")}, {amount_of(1, "packed")}), recipe("unpack", {amount_of(1, "packed")}, {amount_of(1, "loose")})})

      local graph = recipe_graph.graph()

      assert.is_nil(graph.by_name["pack"].undoes)
      assert.is_nil(graph.by_name["unpack"].undoes)
    end)

    it("does not take a recipe that takes and makes the same things for its own inverse", function()
      game_with({recipe("kovarex", {amount_of(40, "u235"), amount_of(5, "u238")}, {amount_of(41, "u235"), amount_of(2, "u238")})})

      assert.is_nil(recipe_graph.graph().by_name["kovarex"].undoes)
    end)
  end)

  describe("which things are raw", function()
    it("takes a thing that no recipe makes for raw, and a thing that a recipe makes from a raw for made", function()
      game_with({recipe("plate", {amount_of(1, "ore")}, {amount_of(1, "plate")})})

      assert.is_true(recipe_graph.is_raw("item", "ore"))
      assert.is_false(recipe_graph.is_raw("item", "plate"))
    end)

    it("takes the fluid that emptying a barrel gives back for raw, and the barrel, which a plate makes, for made", function()
      game_with(barrel_recipes())

      assert.is_true(recipe_graph.is_raw("fluid", "oil"))
      assert.is_false(recipe_graph.is_raw("item", "barrel"))
      assert.is_false(recipe_graph.is_raw("item", "oil-barrel"))
    end)

    it("takes a thing for made through the barrel that holds it, which a fluid made by a recipe can be", function()
      local recipes = barrel_recipes()
      recipes[#recipes + 1] = recipe("refine", {fluid_of(100, "crude")}, {fluid_of(45, "gas")})
      recipes[#recipes + 1] = recipe("fill-gas", {amount_of(1, "barrel"), fluid_of(50, "gas")}, {amount_of(1, "gas-barrel")})
      recipes[#recipes + 1] = recipe("empty-gas", {amount_of(1, "gas-barrel")}, {amount_of(1, "barrel"), fluid_of(50, "gas")})
      game_with(recipes)

      assert.is_false(recipe_graph.is_raw("fluid", "gas"))
      assert.is_true(recipe_graph.is_raw("fluid", "crude"))
    end)

    it("takes the item that a recipe in a loop gives back for raw, and one that also has a recipe from a raw for made", function()
      game_with({
        recipe("loop", {amount_of(40, "a"), amount_of(5, "b")}, {amount_of(41, "a"), amount_of(2, "b")}),
        recipe("split", {amount_of(10, "ore")}, {amount_of(1, "a"), amount_of(1, "b")}),
      })

      assert.is_false(recipe_graph.is_raw("item", "a"))
      assert.is_true(recipe_graph.is_raw("item", "ore"))
    end)

    it("takes a thing for raw when only a recipe in a loop makes it", function()
      game_with({recipe("grow", {amount_of(1, "seed")}, {amount_of(2, "seed")})})

      assert.is_true(recipe_graph.is_raw("item", "seed"))
    end)
  end)

  describe("which raws the map gives", function()
    it("takes what a resource yields, and the fluid of a tile, for obtainable, and a raw nothing on the map gives for not", function()
      game_with({recipe("burn", {amount_of(1, "ore"), amount_of(1, "ash")}, {amount_of(1, "plate")})}, {"water"}, {{"item", "ore"}, {"fluid", "crude"}})

      assert.is_true(recipe_graph.is_obtainable("item", "ore"))
      assert.is_true(recipe_graph.is_obtainable("fluid", "crude"))
      assert.is_true(recipe_graph.is_obtainable("fluid", "water"))
      assert.is_false(recipe_graph.is_obtainable("item", "ash"), "no resource gives the ash, though no recipe makes it")
      assert.is_false(recipe_graph.is_obtainable("item", "plate"), "a made thing is not a raw")
    end)

    it("takes a resource that cannot be mined for nothing", function()
      game_with({}, nil, {})
      _G.prototypes.get_entity_filtered = function() return {rock = {mineable_properties = {minable = false}}} end

      assert.is_false(recipe_graph.is_obtainable("item", "stone"))
    end)

    it("says that a recipe depends on a thing it takes through the recipes that make it", function()
      game_with({recipe("plate", {amount_of(1, "ore")}, {amount_of(1, "plate")}), recipe("gear", {amount_of(2, "plate")}, {amount_of(1, "gear")})})

      assert.is_true(recipe_graph.depends_on(recipe_graph.graph().by_name["gear"], "item", "ore"))
      assert.is_false(recipe_graph.depends_on(recipe_graph.graph().by_name["plate"], "item", "gear"))
    end)
  end)

  describe("which raws are free", function()
    it("takes only a raw fluid that a tile gives for free", function()
      game_with({recipe("plate", {amount_of(1, "ore")}, {amount_of(1, "plate")}), recipe("refine", {fluid_of(100, "crude"), fluid_of(50, "water")}, {fluid_of(45, "gas")})}, {"water"})

      assert.is_true(recipe_graph.is_free("fluid", "water"))
      assert.is_false(recipe_graph.is_free("fluid", "crude"), "a fluid no tile gives is scarce")
      assert.is_false(recipe_graph.is_free("item", "ore"), "an ore is scarce")
      assert.is_false(recipe_graph.is_free("fluid", "gas"), "a fluid a recipe makes is not raw")
    end)

    it("takes a fluid that a tile gives but a recipe makes from an ore for made, not for free", function()
      game_with({recipe("press", {amount_of(1, "ore")}, {fluid_of(10, "water")})}, {"water"})

      assert.is_false(recipe_graph.is_free("fluid", "water"))
    end)

    it("takes a fluid that a tile gives and that only a loop makes for free, since the loop makes nothing new", function()
      game_with({recipe("condense", {fluid_of(10, "steam")}, {fluid_of(10, "water")}), recipe("boil", {fluid_of(10, "water")}, {fluid_of(10, "steam")})}, {"water"})

      assert.is_true(recipe_graph.is_free("fluid", "water"))
    end)

    it("reads the tiles once for the game", function()
      game_with({}, {"water"})
      local first = recipe_graph.free_fluids()

      assert.are.equal(first, recipe_graph.free_fluids())
      assert.is_true(first["water"])
    end)
  end)
end)
