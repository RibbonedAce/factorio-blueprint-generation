-- scripts/generator/recipes/graph.lua
-- The recipes of the game as a graph, for the rules of .agents/special-recipes-plan.md: what each takes and makes, which recipes make a thing and which
-- take it, which things are raw (no recipe makes them from anything else) and which raws are free (the game gives them without a limit). Nothing here
-- names a recipe, an item or a fluid. Part of the generator (scripts/generator.lua); read once for the game's prototypes (see `parts.memo`).

local parts = require("scripts.generator.parts")

local recipe_graph = {}

-- A thing a recipe takes or makes: an item or a fluid. Its key is the kind and the name, so an item and a fluid of one name stay apart.
---@alias bpgen.ThingKind "item"|"fluid"

---@class bpgen.GraphFlow  one ingredient or product of a recipe
---@field kind bpgen.ThingKind
---@field name string
---@field amount number  what a craft takes, or the average a craft makes (a product with a chance counts it)

---@class bpgen.GraphRecipe
---@field name string
---@field categories string[]
---@field ingredients bpgen.GraphFlow[]
---@field products bpgen.GraphFlow[]
---@field undoes string|nil  the recipe whose work this one takes apart (emptying a barrel undoes filling it), which makes nothing new

---@class bpgen.Graph
---@field recipes bpgen.GraphRecipe[]  by name
---@field by_name table<string, bpgen.GraphRecipe>
---@field makers table<string, bpgen.GraphRecipe[]>  by the key of a thing, the recipes that make it
---@field takers table<string, bpgen.GraphRecipe[]>  by the key of a thing, the recipes that take it

-- The key of a thing in the graph's tables.
---@param kind bpgen.ThingKind
---@param name string
---@return string
function recipe_graph.key(kind, name)
  return kind .. " " .. name
end

---@param prototype LuaRecipePrototype
---@return bpgen.GraphRecipe
local function read(prototype)
  local recipe = {name = prototype.name, categories = prototype.categories, ingredients = {}, products = {}}
  for _, ingredient in ipairs(prototype.ingredients) do
    assert(ingredient.type == "item" or ingredient.type == "fluid", "generator: the game gives an ingredient of the type " .. tostring(ingredient.type) .. " in the recipe " .. prototype.name)
    recipe.ingredients[#recipe.ingredients + 1] = {kind = ingredient.type, name = ingredient.name, amount = ingredient.amount}
  end
  for index, product in ipairs(prototype.products) do
    assert(product.type == "item" or product.type == "fluid", "generator: the game gives a product of the type " .. tostring(product.type) .. " in the recipe " .. prototype.name)
    recipe.products[#recipe.products + 1] = {kind = product.type, name = product.name, amount = prototype.get_product_amount(index)}
  end
  return recipe
end

-- The keys of the things in a list of flows, with how many there are.
---@param flows bpgen.GraphFlow[]
---@return table<string, true>
---@return integer
local function keys_of(flows)
  local set, count = {}, 0
  for _, flow in ipairs(flows) do
    local key = recipe_graph.key(flow.kind, flow.name)
    if not set[key] then
      set[key], count = true, count + 1
    end
  end
  return set, count
end

---@param first table<string, true>
---@param second table<string, true>
---@return boolean
local function same_keys(first, second)
  for key in pairs(first) do
    if not second[key] then
      return false
    end
  end
  for key in pairs(second) do
    if not first[key] then
      return false
    end
  end
  return true
end

-- Marks the recipes that take apart what another recipe puts together: one takes what the other makes and makes what the other takes (filling a barrel
-- takes the barrel and the fluid and makes the full barrel; emptying it takes the full barrel and makes the barrel and the fluid). Of such a pair
-- the one that makes more things takes apart. A pair that makes as many things as it takes apart has no direction, and neither is marked. A recipe
-- is never its own inverse (the Kovarex process takes and makes the same things).
---@param recipe bpgen.GraphRecipe
---@param candidate bpgen.GraphRecipe
---@return boolean
local function takes_apart(recipe, candidate)
  local takes, takes_count = keys_of(recipe.ingredients)
  local makes, makes_count = keys_of(recipe.products)
  local candidate_takes, candidate_takes_count = keys_of(candidate.ingredients)
  local candidate_makes, candidate_makes_count = keys_of(candidate.products)
  return makes_count > candidate_makes_count and takes_count == candidate_makes_count and makes_count == candidate_takes_count
    and same_keys(takes, candidate_makes) and same_keys(makes, candidate_takes)
end

---@param graph bpgen.Graph
local function mark_inverses(graph)
  for _, recipe in ipairs(graph.recipes) do
    local first = recipe.ingredients[1] -- a recipe that takes nothing takes nothing apart
    if first then
      for _, candidate in ipairs(graph.makers[recipe_graph.key(first.kind, first.name)] or {}) do
        if candidate ~= recipe and takes_apart(recipe, candidate) then
          recipe.undoes = candidate.name
        end
      end
    end
  end
end

-- Adds a recipe to the list that a table of lists keeps under a key.
---@param lists table<string, bpgen.GraphRecipe[]>
---@param key string
---@param recipe bpgen.GraphRecipe
local function add_to(lists, key, recipe)
  local list = lists[key] or {}
  lists[key] = list
  list[#list + 1] = recipe
end

-- Fills the tables of the graph that say which recipes make and take each thing.
---@param graph bpgen.Graph
local function index(graph)
  for _, recipe in ipairs(graph.recipes) do
    for _, product in ipairs(recipe.products) do
      add_to(graph.makers, recipe_graph.key(product.kind, product.name), recipe)
    end
    for _, ingredient in ipairs(recipe.ingredients) do
      add_to(graph.takers, recipe_graph.key(ingredient.kind, ingredient.name), recipe)
    end
  end
end

-- The graph of the recipes the game does not hide and that make something (the recycling of an item, and the placeholders of blueprint parameters,
-- are left out), the same for every force: whether a force has unlocked a recipe is asked of the force each time.
---@return bpgen.Graph
function recipe_graph.graph()
  return parts.memo("recipe graph", function()
    local graph = {recipes = {}, by_name = {}, makers = {}, takers = {}}
    for _, prototype in pairs(prototypes.recipe) do
      if not prototype.hidden and #prototype.products > 0 then
        local recipe = read(prototype)
        graph.recipes[#graph.recipes + 1] = recipe
        graph.by_name[recipe.name] = recipe
      end
    end
    table.sort(graph.recipes, function(first, second) return first.name < second.name end)
    index(graph)
    mark_inverses(graph)
    return graph
  end)
end

-- The recipes that make a thing, by name (none for a thing no recipe makes).
---@param kind bpgen.ThingKind
---@param name string
---@return bpgen.GraphRecipe[]
function recipe_graph.makers_of(kind, name)
  return recipe_graph.graph().makers[recipe_graph.key(kind, name)] or {}
end

-- The recipes that take a thing, by name.
---@param kind bpgen.ThingKind
---@param name string
---@return bpgen.GraphRecipe[]
function recipe_graph.takers_of(kind, name)
  return recipe_graph.graph().takers[recipe_graph.key(kind, name)] or {}
end

-- Everything a recipe depends on: what it takes, what the recipes that make each of those take, and so on (any recipe that makes a thing counts,
-- the one used or not, but one that takes apart what another puts together makes nothing new and does not). A recipe in a loop (the Kovarex process
-- takes what it makes) depends on what it makes.
---@param recipe bpgen.GraphRecipe
---@return table<string, true>  by the key of a thing
local function dependencies_of(recipe)
  return parts.memo("dependencies of " .. recipe.name, function()
    local found, pending = {}, {}
    local function add(ingredients)
      for _, ingredient in ipairs(ingredients) do
        local key = recipe_graph.key(ingredient.kind, ingredient.name)
        if not found[key] then
          found[key] = true
          pending[#pending + 1] = ingredient
        end
      end
    end
    add(recipe.ingredients)
    while #pending > 0 do
      local thing = table.remove(pending)
      for _, maker in ipairs(recipe_graph.makers_of(thing.kind, thing.name)) do
        if not maker.undoes then
          add(maker.ingredients)
        end
      end
    end
    return found
  end)
end

-- Whether a recipe depends on a thing (see `dependencies_of`): the Kovarex process depends on the uranium-235 it makes.
---@param recipe bpgen.GraphRecipe
---@param kind bpgen.ThingKind
---@param name string
---@return boolean
function recipe_graph.depends_on(recipe, kind, name)
  return dependencies_of(recipe)[recipe_graph.key(kind, name)] == true
end

-- The fluids the game gives without a limit: those that a tile gives (water, from every water tile). A resource entity is a patch that runs
-- out, even one the prototype calls infinite (crude oil has a minimum yield it never falls below, but it falls), so none of them is free.
---@return table<string, true>  by fluid name
function recipe_graph.free_fluids()
  return parts.memo("free fluids", function()
    local free = {}
    for _, tile in pairs(prototypes.tile) do
      local fluid = tile.fluid
      if fluid then
        free[fluid.name] = true
      end
    end
    return free
  end)
end

-- What the map gives, as the keys of things: what a resource, a tree, a fish or a rock yields when it is mined, and the fluids that a tile gives.
---@return table<string, true>
local function given_by_the_map()
  return parts.memo("given by the map", function()
    local given = {}
    for _, prototype in pairs(prototypes.get_entity_filtered{{filter = "type", type = {"resource", "tree", "fish", "simple-entity"}}}) do
      local mineable = prototype.mineable_properties
      for _, product in ipairs(mineable.minable and mineable.products or {}) do
        given[recipe_graph.key(product.type, product.name)] = true
      end
    end
    for name in pairs(recipe_graph.free_fluids()) do
      given[recipe_graph.key("fluid", name)] = true
    end
    return given
  end)
end

-- Whether a recipe can never run: it takes something that no recipe makes and the map does not give (the full barrel of a game where barrels are
-- found and not filled, the depleted fuel cell that only a reactor makes). It makes nothing, so it is no way to make a thing raw or not.
---@param recipe bpgen.GraphRecipe
---@return boolean
local function is_dead(recipe)
  for _, ingredient in ipairs(recipe.ingredients) do
    if #recipe_graph.makers_of(ingredient.kind, ingredient.name) == 0 and not given_by_the_map()[recipe_graph.key(ingredient.kind, ingredient.name)] then
      return true
    end
  end
  return false
end

-- Whether a thing is raw: no recipe that can run makes it from something that does not depend on it. A thing no recipe makes is raw (ore, coal, wood,
-- crude oil in the ground, steam from a boiler). So is one that only a recipe that takes apart gives back, such as the crude oil that emptying a barrel
-- makes (the barrel was filled with crude oil), one that only a recipe in a loop makes, and one that only a recipe that can never run makes (emptying a
-- barrel that nothing fills); but not the uranium-235 of uranium processing, whose ore depends on nothing.
---@param kind bpgen.ThingKind
---@param name string
---@return boolean
function recipe_graph.is_raw(kind, name)
  return parts.memo("raw " .. recipe_graph.key(kind, name), function()
    local key = recipe_graph.key(kind, name)
    for _, maker in ipairs(recipe_graph.makers_of(kind, name)) do
      if not maker.undoes and not is_dead(maker) and not dependencies_of(maker)[key] then
        return false
      end
    end
    return true
  end)
end

-- Whether a thing is a raw that the map gives: the ores, the oil in the ground, the water of a tile, the wood of a tree. A raw that nothing on the map
-- gives (the depleted fuel cell that a reactor makes, the steam that a boiler makes) is raw to the graph but cannot be fed to a blueprint as a
-- material of the map, so a recipe that takes one is not one that makes its product from the map.
---@param kind bpgen.ThingKind
---@param name string
---@return boolean
function recipe_graph.is_obtainable(kind, name)
  return recipe_graph.is_raw(kind, name) and given_by_the_map()[recipe_graph.key(kind, name)] == true
end

-- Whether a thing is a raw that the game gives without a limit (see `free_fluids`): only a fluid can be.
---@param kind bpgen.ThingKind
---@param name string
---@return boolean
function recipe_graph.is_free(kind, name)
  return kind == "fluid" and recipe_graph.free_fluids()[name] == true and recipe_graph.is_raw(kind, name)
end

return recipe_graph
