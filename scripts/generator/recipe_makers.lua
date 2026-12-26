-- scripts/generator/recipe_makers.lua
-- Which recipe makes a thing when several do, from the graph of the recipes (scripts/generator/recipe_graph.lua) and what the recipes are for
-- (scripts/generator/recipe_roles.lua), by rule 4 of .agents/special-recipes-plan.md and not named in the config. Part of the generator
-- (scripts/generator.lua). Nothing here names a recipe, an item or a fluid.
--
-- A maker is eligible when it makes the thing from the map: it is not a recipe that takes apart another (emptying a barrel), not a converter of
-- the products of another recipe (a cracking), does not depend on what it makes (the Kovarex process), leaves no fluid that nothing handles (a refinery
-- with no cracking for its light oil), and takes no raw that the map does not give (the depleted fuel cell, the steam of a boiler). The eligible makers are ranked, the best last: first by the funnel rule (a maker that takes a
-- fluid made by a recipe that makes several, but is not the fluid those turn everything into, ranks below one that does: solid fuel is made from
-- the petroleum gas that the oils are cracked into and not from light oil), then by what it needs of the raws the map gives (a maker that needs no
-- more of any scarce raw and less of one is better; free raws such as water do not count), then by name, the first in alphabetical order being the better.

local parts = require("scripts.generator.parts")
local recipe_graph = require("scripts.generator.recipe_graph")
local recipe_roles = require("scripts.generator.recipe_roles")

local recipe_makers = {}

local TOLERANCE = 1e-9

---@alias bpgen.RawCost table<string, number>  by raw (the key of a thing), how much a unit of a thing needs of it

-- Whether a recipe that makes several things can make this one: some of the others cannot be turned into an item or into the thing (a refinery
-- whose light oil nothing cracks), which leaves a fluid that nothing carries off or stores.
---@param recipe bpgen.GraphRecipe
---@param name string
---@return boolean
local function leaves_fluids(recipe, name)
  local handling = recipe_roles.makes_several(recipe.name) and recipe_roles.handling(recipe.name, name)
  return handling and handling.fluids_stuck or false
end

-- Whether a recipe makes the thing from the map, as a maker and not as a converter or an undoing.
---@param recipe bpgen.GraphRecipe
---@param kind bpgen.ThingKind
---@param name string
---@return boolean
local function eligible(recipe, kind, name)
  if recipe.undoes or recipe_roles.converter_recipes()[recipe.name] or recipe_graph.depends_on(recipe, kind, name) or leaves_fluids(recipe, name) then
    return false
  end
  for _, ingredient in ipairs(recipe.ingredients) do
    if recipe_graph.is_raw(ingredient.kind, ingredient.name) and not recipe_graph.is_obtainable(ingredient.kind, ingredient.name) then
      return false
    end
  end
  return true
end

-- 1 when everything the recipe takes that a recipe making several things makes is the one those turn everything into, else 0.
---@param recipe bpgen.GraphRecipe
---@return integer
local function funnel_rank(recipe)
  for _, ingredient in ipairs(recipe.ingredients) do
    for _, source in ipairs(recipe_graph.makers_of(ingredient.kind, ingredient.name)) do
      if recipe_roles.makes_several(source.name) and recipe_roles.default_product(source.name) ~= ingredient.name then
        return 0
      end
    end
  end
  return 1
end

-- Whether the first needs no more of any raw than the second and less of at least one.
---@param first bpgen.RawCost
---@param second bpgen.RawCost
---@return boolean
local function dominates(first, second)
  local less = false
  for raw, amount in pairs(first) do
    local other = second[raw] or 0
    if amount > other * (1 + TOLERANCE) then
      return false
    end
    less = less or amount < other * (1 - TOLERANCE)
  end
  for raw in pairs(second) do
    less = less or first[raw] == nil
  end
  return less
end

---@param into bpgen.RawCost
---@param cost bpgen.RawCost
---@param times number
local function add_cost(into, cost, times)
  for raw, amount in pairs(cost) do
    into[raw] = (into[raw] or 0) + amount * times
  end
end

local ranking = {} -- the things being ranked, so that a thing that needs itself on the way is not ranked again (the cost is then unknown)

local cost_of_maker

-- What a unit of a thing needs of the scarce raws, made by its best maker, or nil when no eligible recipe makes it.
---@param kind bpgen.ThingKind
---@param name string
---@return bpgen.RawCost|nil
local function unit_cost(kind, name)
  local maker = recipe_makers.maker_of(kind, name)
  return maker and cost_of_maker(recipe_graph.graph().by_name[maker], kind, name)
end

-- What an ingredient of a recipe needs of the scarce raws for each unit made: nothing for a free raw, itself for another raw, and for a made thing
-- what its best maker needs. Nil when the thing has no maker.
---@param ingredient bpgen.GraphFlow
---@param per_unit number  how much of it a unit of what the recipe makes takes
---@return bpgen.RawCost|nil
local function ingredient_cost(ingredient, per_unit)
  if recipe_graph.is_free(ingredient.kind, ingredient.name) then
    return {}
  end
  if recipe_graph.is_raw(ingredient.kind, ingredient.name) then
    return {[recipe_graph.key(ingredient.kind, ingredient.name)] = per_unit}
  end
  local inner = unit_cost(ingredient.kind, ingredient.name)
  local scaled = {}
  add_cost(scaled, inner or {}, per_unit)
  return inner and scaled or nil
end

-- What a unit of the thing needs of the scarce raws when the recipe makes it (its other products are left over and cost nothing), or nil when
-- something it needs has no maker.
---@param recipe bpgen.GraphRecipe
---@param kind bpgen.ThingKind
---@param name string
---@return bpgen.RawCost|nil
function cost_of_maker(recipe, kind, name)
  local made = recipe_roles.yield_of(recipe.name, name)
  local cost = {}
  for _, ingredient in ipairs(made and recipe.ingredients or {}) do
    local part = ingredient_cost(ingredient, ingredient.amount / made)
    if not part then
      return nil
    end
    add_cost(cost, part, 1)
  end
  return made and cost or nil
end

---@class bpgen.MakerEntry
---@field recipe bpgen.GraphRecipe
---@field rank integer
---@field cost bpgen.RawCost|nil

-- Whether the first maker is better than the second: the funnel rank, then dominance on the scarce raws, then the first name.
---@param first bpgen.MakerEntry
---@param second bpgen.MakerEntry
---@return boolean
local function better(first, second)
  if first.rank ~= second.rank then
    return first.rank > second.rank
  end
  if first.cost and second.cost and dominates(first.cost, second.cost) then
    return true
  end
  if first.cost and second.cost and dominates(second.cost, first.cost) then
    return false
  end
  return first.recipe.name < second.recipe.name
end

-- The entries from the best to the worst: the best of those left is taken each time, since dominance does not order every two makers.
---@param entries bpgen.MakerEntry[]
---@return bpgen.MakerEntry[]
local function best_first(entries)
  local ordered = {}
  while #entries > 0 do
    local best = 1
    for index = 2, #entries do
      best = better(entries[index], entries[best]) and index or best
    end
    ordered[#ordered + 1] = table.remove(entries, best)
  end
  return ordered
end

---@param kind bpgen.ThingKind
---@param name string
---@return bpgen.MakerEntry[]
local function entries_for(kind, name)
  local entries = {}
  for _, recipe in ipairs(recipe_graph.makers_of(kind, name)) do
    if eligible(recipe, kind, name) then
      entries[#entries + 1] = {recipe = recipe, rank = funnel_rank(recipe)}
    end
  end
  return entries
end

-- The eligible recipes that make a thing, from the weakest to the best (the one every blueprint can count on first): empty for a thing no recipe
-- makes from the map, and one for a thing that only one recipe makes.
---@param kind bpgen.ThingKind
---@param name string
---@return string[]
function recipe_makers.ranked(kind, name)
  local key = recipe_graph.key(kind, name)
  if ranking[key] then
    return {}
  end
  return parts.memo("makers of " .. key, function()
    ranking[key] = true
    local entries = entries_for(kind, name)
    for _, entry in ipairs(#entries > 1 and entries or {}) do
      entry.cost = cost_of_maker(entry.recipe, kind, name)
    end
    local names, ordered = {}, best_first(entries)
    ranking[key] = nil
    for index = #ordered, 1, -1 do
      names[#names + 1] = ordered[index].recipe.name
    end
    return names
  end)
end

-- The recipe that makes a thing when several do: the best of `ranked`, or nil when none makes it from the map.
---@param kind bpgen.ThingKind
---@param name string
---@return string|nil
function recipe_makers.maker_of(kind, name)
  local ranked = recipe_makers.ranked(kind, name)
  return ranked[#ranked]
end

return recipe_makers
