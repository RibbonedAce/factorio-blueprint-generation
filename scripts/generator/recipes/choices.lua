-- scripts/generator/recipes/choices.lua
-- What the generator asks of the recipes of the game for the special cases (the oils, the barrels, uranium), in the shapes the generator reads them: which recipe makes an item that
-- several recipes make, how a fluid that a recipe takes is supplied (a row of machines, a chain, or an oil blueprint) and by which recipe, how the other
-- products of a recipe that makes several things are dealt with, which recipe makes more of an item from the excess of the others, and which product
-- the picker starts with. All of it is derived from the graph of the recipes by the rules of .agents/special-recipes-plan.md (see
-- scripts/generator/recipes/makers.lua and scripts/generator/recipes/roles.lua). Part of the generator (scripts/generator.lua). Nothing here names a recipe, an item or a fluid.

local parts = require("scripts.generator.parts")
local recipe_graph = require("scripts.generator.recipes.graph")
local recipe_makers = require("scripts.generator.recipes.makers")
local recipe_roles = require("scripts.generator.recipes.roles")

local recipe_choices = {}

---@class bpgen.CrackingRecipes  how one product of a recipe that makes several is made, with the recipe's other products turned into it or into an item
---@field crack string[]  the recipes that crack the other products, in the order the fluids pass them
---@field leftover? string  the recipe that turns the fluid left after them into an item, which the blueprint stores or sends out on a belt

---@class bpgen.FluidSupply  how a fluid that a recipe takes is made for it
---@field kind "row"|"chain"|"oil"  a row of machines that makes it from raws, a chain of recipes with items on the way, or an oil blueprint
---@field recipe string  the recipe that makes it (the best, for a row)
---@field tiers string[]|nil  for a row, the recipes that make it from the one every blueprint can count on to the best
---@field cracked boolean  for an oil blueprint, the fluid is a product of the oil recipe itself and not of a recipe that takes one of them

-- The recipe that makes an item when several recipes make it, or nil when none makes it from the map.
---@param item_name string
---@return string|nil
function recipe_choices.item_maker(item_name)
  return recipe_makers.maker_of("item", item_name)
end

-- Whether a recipe takes a made fluid that a recipe making several things makes, but is not the fluid those turn everything into (heavy oil
-- for lubricant).
---@param recipe bpgen.GraphRecipe
---@return boolean
local function takes_oil(recipe)
  for _, ingredient in ipairs(recipe.ingredients) do
    for _, source in ipairs(ingredient.kind == "fluid" and recipe_graph.makers_of("fluid", ingredient.name) or {}) do
      if recipe_roles.makes_several(source.name) and recipe_roles.default_product(source.name) ~= ingredient.name then
        return true
      end
    end
  end
  return false
end

-- Whether a recipe takes an item that a recipe makes, so that a chain of recipes stands behind it (sulfuric acid takes iron plate and sulfur).
---@param recipe bpgen.GraphRecipe
---@return boolean
local function takes_made_item(recipe)
  for _, ingredient in ipairs(recipe.ingredients) do
    if ingredient.kind == "item" and not recipe_graph.is_raw("item", ingredient.name) then
      return true
    end
  end
  return false
end

-- How the best maker of a fluid supplies it: as a product of a recipe that makes several things and is not the one those turn everything into, from
-- an oil blueprint (light oil, heavy oil); from a chain when it takes an item that is made (sulfuric acid); from an oil blueprint again when it takes
-- one of those fluids (lubricant takes heavy oil); else from a row of machines (petroleum gas from crude oil and water).
---@param maker string
---@param fluid_name string
---@return "row"|"chain"|"oil"
---@return boolean cracked
local function supply_kind(maker, fluid_name)
  local recipe = recipe_graph.graph().by_name[maker]
  if recipe_roles.makes_several(maker) and recipe_roles.default_product(maker) ~= fluid_name then
    return "oil", true
  end
  if recipe_roles.makes_several(maker) then
    return "row", false
  end
  if takes_made_item(recipe) then
    return "chain", false
  end
  return takes_oil(recipe) and "oil" or "row", false
end

-- The makers of a fluid that a row of machines can make, from the weakest to the best.
---@param ranked string[]  the makers of the fluid, weakest first
---@param fluid_name string
---@return string[]
local function row_makers(ranked, fluid_name)
  local tiers = {}
  for _, maker in ipairs(ranked) do
    if supply_kind(maker, fluid_name) == "row" then
      tiers[#tiers + 1] = maker
    end
  end
  return tiers
end

-- How a fluid that a recipe takes is made for it, or nil when no recipe makes it from the map (water and crude oil come in by a pipe). A fluid
-- that a row of machines can make is made by one (a refinery with no cracking for its light oil is not one, so the basic recipe is the row), else
-- it is supplied as its best maker does.
---@param fluid_name string
---@return bpgen.FluidSupply|nil
function recipe_choices.fluid_supply(fluid_name)
  return parts.memo("fluid supply " .. fluid_name, function()
    local ranked = recipe_makers.ranked("fluid", fluid_name)
    local tiers = row_makers(ranked, fluid_name)
    if #tiers > 0 then
      return {kind = "row", recipe = tiers[#tiers], tiers = tiers, cracked = false}
    end
    local best = ranked[#ranked]
    if not best then
      return false
    end
    local kind, cracked = supply_kind(best, fluid_name)
    return {kind = kind, recipe = best, cracked = cracked}
  end) or nil
end

-- The name of the first fluid in the list that nothing can supply: no recipe makes it from the map, and the map does not give it either (the
-- petroleum gas of a game with no oil recipes), so it cannot come in by a pipe. Nil when every one is made or comes from the map (water, crude oil).
---@param fluids {name: string}[]  the fluids a recipe takes
---@return string|nil
function recipe_choices.unobtainable_fluid(fluids)
  for _, fluid in ipairs(fluids) do
    if not recipe_choices.fluid_supply(fluid.name) and not recipe_graph.is_obtainable("fluid", fluid.name) then
      return fluid.name
    end
  end
  return nil
end

-- The supply of a fluid when it is of that kind, else nil.
---@param fluid_name string
---@param kind "row"|"chain"|"oil"
---@return bpgen.FluidSupply|nil
function recipe_choices.supply_of_kind(fluid_name, kind)
  local supply = recipe_choices.fluid_supply(fluid_name)
  return supply and supply.kind == kind and supply or nil
end

-- Whether a recipe makes a fluid of that name.
---@param recipe bpgen.GraphRecipe
---@param name string
---@return boolean
local function makes_fluid(recipe, name)
  for _, product in ipairs(recipe.products) do
    if product.name == name then
      return product.kind == "fluid"
    end
  end
  return false
end

-- The supply of a fluid that is a product of the oil recipe that makes it, and not of a recipe that takes one (light oil, heavy oil), or nil.
---@param fluid_name string
---@return bpgen.FluidSupply|nil
function recipe_choices.cracked_supply(fluid_name)
  local supply = recipe_choices.supply_of_kind(fluid_name, "oil")
  return supply and supply.cracked and supply or nil
end

-- How the other products of a recipe that makes several fluids are dealt with when the product asked for is `product_name`: the recipes that turn
-- them into it, in the order the fluids pass them, and the recipe that turns what is left into an item. Nil for a recipe of one product, an item
-- product (see `enrichment`), a recipe the game does not have, or when nothing is to be done.
---@param recipe_name string
---@param product_name string
---@return bpgen.CrackingRecipes|nil
function recipe_choices.cracking(recipe_name, product_name)
  local recipe = recipe_graph.graph().by_name[recipe_name]
  local handling = recipe and makes_fluid(recipe, product_name) and recipe_roles.handling(recipe_name, product_name)
  if not handling or (#handling.converters == 0 and not handling.leftover) then
    return nil
  end
  return {crack = handling.converters, leftover = handling.leftover}
end

-- The converter that makes more of each item of a recipe that makes several items, from the excess of the others, by item; nil when there is none.
---@param recipe bpgen.GraphRecipe
---@return table<string, string>|nil
local function converters_by_item(recipe)
  local found
  for _, product in ipairs(recipe.products) do
    local handling = product.kind == "item" and recipe_roles.handling(recipe.name, product.name)
    if handling and #handling.converters == 1 then
      found = found or {}
      found[product.name] = handling.converters[1]
    end
  end
  return found
end

-- The recipes that make more of an item from the excess of the others (the Kovarex process), by recipe and item: the recipe that makes several
-- items, and for each, the one converter that turns the others into it.
---@return table<string, table<string, string>>
function recipe_choices.enrichments()
  return parts.memo("enrichments", function()
    local found = {}
    for _, recipe in ipairs(recipe_graph.graph().recipes) do
      found[recipe.name] = recipe_roles.makes_several(recipe.name) and converters_by_item(recipe) or nil
    end
    return found
  end)
end

-- The recipe that makes more of an item from the excess of the other items a recipe makes, or nil.
---@param recipe_name string
---@param item_name string
---@return string|nil
function recipe_choices.enrichment(recipe_name, item_name)
  return (recipe_choices.enrichments()[recipe_name] or {})[item_name]
end

-- Whether a recipe is one that makes more of an item from its own excess, which a player does not pick.
---@param recipe_name string
---@return boolean
function recipe_choices.is_enrichment(recipe_name)
  for _, by_item in pairs(recipe_choices.enrichments()) do
    for _, converter in pairs(by_item) do
      if converter == recipe_name then
        return true
      end
    end
  end
  return false
end

-- Whether every product of a recipe is of one kind, all items or all fluids, which one picker can show.
---@param recipe_name string
---@return boolean
local function products_of_one_kind(recipe_name)
  local recipe = recipe_graph.graph().by_name[recipe_name]
  for _, product in ipairs(recipe and recipe.products or {}) do
    if product.kind ~= assert(recipe.products[1], "generator: a recipe makes nothing").kind then
      return false
    end
  end
  return true
end

-- The product the picker starts with for a recipe that makes several things of one kind, or nil for any other recipe (one that makes an item and a
-- fluid, such as emptying a barrel that nothing fills, makes its first product, as a recipe with no choice does).
---@param recipe_name string
---@return string|nil
function recipe_choices.default_product(recipe_name)
  return recipe_roles.makes_several(recipe_name) and products_of_one_kind(recipe_name) and recipe_roles.default_product(recipe_name) or nil
end

return recipe_choices
