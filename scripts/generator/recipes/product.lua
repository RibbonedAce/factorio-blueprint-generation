-- scripts/generator/recipes/product.lua
-- Which product of a recipe a blueprint is asked for, when the recipe makes several, and the item that rides the belt of a recipe that makes a fluid. Part of
-- the generator (scripts/generator.lua); `recipe_tree.read_root` is what asks.

local recipes = require("scripts.generator.recipes.unlocked")

local recipe_product = {}

-- Whether a product of the recipe comes only some of the time: its chance is below one.
---@param prototype LuaRecipePrototype
---@return boolean
local function has_chance_product(prototype)
  for _, product in ipairs(prototype.products) do
    ---@diagnostic disable-next-line: undefined-field -- the game gives `probability`; an older declaration of the API in the editor lacks it
    if product.probability and product.probability < 1 then
      return true
    end
  end
  return false
end

-- The product of a recipe that makes several, which a rate is of when nothing says which: its first (for the recipe that empties a barrel, its fluid,
-- which the game may list after the barrel), but for a recipe whose products come by
-- chance the one it makes least of in a craft (the first of equals), so that the rate is of the scarce one. For uranium processing that is the
-- uranium-235, and the common uranium-238 is what the machines have in excess. Nil for a recipe that makes nothing.
---@param prototype LuaRecipePrototype
---@return Product|nil
local function default_product(prototype)
  local emptied = recipes.emptied_fluid(prototype)
  if emptied then
    return emptied
  end
  if not has_chance_product(prototype) then
    return prototype.products[1]
  end
  local least, least_amount
  for index, product in ipairs(prototype.products) do
    local amount = prototype.get_product_amount(index)
    if not least or amount < least_amount then
      least, least_amount = product, amount
    end
  end
  return least
end

-- The product of a recipe that is asked for: the one named, which the recipe has to make, or else the one picked at the start for a
-- recipe whose product the player picks (see `recipes.product_choice`), or else the one that `default_product` gives (the only one of most
-- recipes). Nil for a recipe that makes nothing.
---@param prototype LuaRecipePrototype
---@param product_name string|nil
---@return Product|nil
function recipe_product.of(prototype, product_name)
  local choice = recipes.product_choice(prototype.name)
  local wanted = product_name or (choice and choice.default)
  if not wanted then
    return default_product(prototype)
  end
  for _, product in ipairs(prototype.products) do
    if product.name == wanted then
      return product
    end
  end
  error("generator: the recipe " .. prototype.name .. " does not make " .. wanted)
end

-- The item a recipe makes besides its product when the product is a fluid and the recipe takes items and no fluid (the recipe that empties a barrel
-- makes the barrel back), which rides the output belt of its machines. Nil for any other recipe.
---@param prototype LuaRecipePrototype
---@param product Product  the product asked for
---@return string|nil
function recipe_product.output_item(prototype, product)
  if product.type ~= "fluid" or #prototype.ingredients == 0 then
    return nil
  end
  for _, ingredient in ipairs(prototype.ingredients) do
    if ingredient.type == "fluid" then
      return nil
    end
  end
  for _, made in ipairs(prototype.products) do
    if made.type == "item" then
      return made.name
    end
  end
  return nil
end

return recipe_product
