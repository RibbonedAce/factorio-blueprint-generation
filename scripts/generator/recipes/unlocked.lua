-- scripts/generator/recipes/unlocked.lua
-- Which recipes the player can pick: the ones of the game that the force has unlocked, and the filters of the window's picker
-- of recipes that ask for them. The generator asks it whether a recipe is locked, and the window (scripts/gui.lua) what to offer.
-- Reads the game's `prototypes` and the force's recipes, like scripts/generator.lua.

local recipe_choices = require("scripts.generator.recipes.choices")

local recipes = {}

-- Whether the force has not unlocked a recipe yet (`LuaForce.recipes`). A recipe the force does not know at all is not held
-- against it: there is nothing to unlock.
---@param recipe_name string
---@param force LuaForce
---@return boolean
function recipes.is_locked(recipe_name, force)
  local recipe = force.recipes[recipe_name]
  return recipe ~= nil and not recipe.enabled
end

-- The recipes of the game that the force has unlocked, but the hidden ones (the recycling of an item, say) and the ones that make nothing (the
-- placeholders of blueprint parameters): the picker offers what they make, and the window starts with one. A recipe that cannot be made for
-- another reason stays in the list, so choosing it still shows the message that says why. With `can_make`, the recipes it says no to are left out too: the
-- generator says no to a recipe whose machines the force cannot build (see `generator.recipes_on_offer`).
---@param force LuaForce
---@param can_make? fun(recipe_name: string): boolean
---@return string[] names  sorted
function recipes.unlocked(force, can_make)
  local names = {}
  for name, prototype in pairs(prototypes.recipe) do
    if not prototype.hidden and #prototype.products > 0 and not recipes.is_locked(name, force) and (not can_make or can_make(name)) then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  return names
end

-- The products the player picks one of, for a recipe that makes several things, with the one to start with (`recipe_choices.default_product`:
-- petroleum gas for advanced oil processing); nil for any other recipe, which makes its first product, and for one that the game does
-- not have. One picker shows them, so they have to be all items or all fluids, and the product to start with has to be one of them.
---@param recipe_name string
---@return bpgen.ProductChoice|nil
function recipes.product_choice(recipe_name)
  local default = recipe_choices.default_product(recipe_name)
  local prototype = default and prototypes.recipe[recipe_name]
  if not default or not prototype or #prototype.products < 2 then
    return nil
  end
  local kind = prototype.products[1].type
  ---@type string[], table<string, true>
  local names, made = {}, {}
  for _, product in ipairs(prototype.products) do
    assert(product.type == kind, "recipes: one picker cannot show both the items and the fluids that this recipe makes: " .. recipe_name)
    names[#names + 1], made[product.name] = product.name, true
  end
  assert(made[default], "recipes: the recipe " .. recipe_name .. " does not make the product it starts with, " .. default)
  return {type = kind --[[@as "item"|"fluid"]], names = names, default = default} -- the game's product types are these two
end

-- The kind of product a recipe makes, as the generator takes it: "fluid" or "item". For a recipe that makes several things the kind of the ones the player picks
-- among (they are all of one kind), else that of the recipe's main product: the fluid of a recipe that empties a barrel, else its first. Nil for a recipe the game does
-- not have.
---@param recipe_name string
---@return "item"|"fluid"|nil
function recipes.product_kind(recipe_name)
  local prototype = prototypes.recipe[recipe_name]
  if not prototype then
    return nil
  end
  local choice = recipes.product_choice(recipe_name)
  if choice then
    return choice.type
  end
  local product = recipes.emptied_fluid(prototype) or prototype.products[1]
  return product and product.type or nil
end

-- The names in a set, sorted.
---@param set table<string, true>
---@return string[]
local function sorted_names(set)
  local names = {}
  for name in pairs(set) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

-- The items that another recipe makes more of (`recipe_choices.enrichments`: the uranium-235 of the Kovarex process) among the items that the
-- recipes on offer make, sorted.
---@param items table<string, true>  the items the recipes on offer make
---@return string[]
local function enriched_among(items)
  local found = {}
  for _, by_item in pairs(recipe_choices.enrichments()) do
    for item in pairs(by_item) do
      if items[item] then
        found[item] = true
      end
    end
  end
  return sorted_names(found)
end

-- A copy of a list of filters, with one more at the end.
---@param filters RecipePrototypeFilter[]
---@param last RecipePrototypeFilter
---@return RecipePrototypeFilter[]
local function with_last(filters, last)
  local copy = {}
  for index, filter in ipairs(filters) do
    copy[index] = filter
  end
  copy[#copy + 1] = last
  return copy
end

-- The filter that holds for a recipe that has no ingredient (`kind` "has-ingredient-item") or no product (`kind` "has-product-item")
-- that is the item.
---@param kind "has-ingredient-item"|"has-product-item"
---@param item string
---@return RecipePrototypeFilter
local function lacking(kind, item)
  return {filter = kind, elem_filters = {{filter = "name", name = item}}, invert = true, mode = "and"}
end

-- The recipe that makes more of an item takes it and gives it back (the Kovarex process: 40 uranium-235 and 5 uranium-238 make 41 and 2),
-- and it is not one a player picks. A filter cannot name it, but it can leave out the recipes that take the item and make it too: what
-- is kept lacks the item as an ingredient or lacks it as a product. The filters only say "and" within a group and "or" between groups, so
-- there is a group for each way of choosing one of the two for every item. Returns, for each way, the filters of the way (none, and one
-- way, when there are no items).
---@param enriched string[]  the items that another recipe makes more of
---@return RecipePrototypeFilter[][]
local function ways_to_lack(enriched)
  local ways = {{}}
  for _, item in ipairs(enriched) do
    local longer = {}
    for _, way in ipairs(ways) do
      longer[#longer + 1] = with_last(way, lacking("has-ingredient-item", item))
      longer[#longer + 1] = with_last(way, lacking("has-product-item", item))
    end
    ways = longer
  end
  return ways
end

-- Whether a recipe takes something, and every ingredient is an item.
---@param prototype LuaRecipePrototype
---@return boolean
local function takes_items_alone(prototype)
  for _, ingredient in ipairs(prototype.ingredients) do
    if ingredient.type == "fluid" then
      return false
    end
  end
  return #prototype.ingredients > 0
end

-- The product of a recipe that takes items alone and makes a fluid and an item (the recipe that empties a barrel: the fluid, and the barrel back), which
-- is the fluid, whichever of the two the game lists first. Nil for any other recipe.
---@param prototype LuaRecipePrototype
---@return Product|nil
function recipes.emptied_fluid(prototype)
  if not takes_items_alone(prototype) then
    return nil
  end
  local fluid, has_item
  for _, product in ipairs(prototype.products) do
    if product.type == "fluid" then
      fluid = fluid or product
    else
      has_item = true
    end
  end
  return has_item and fluid or nil
end

-- Whether a recipe is one that makes more of an item from its own excess (`recipe_choices.is_enrichment`), which a player does not pick.
---@param recipe_name string
---@return boolean
local function is_enrichment(recipe_name)
  return recipe_choices.is_enrichment(recipe_name)
end

-- The items and the fluids that the recipes on offer make (the main product of each: the first, or the fluid of a recipe that empties a barrel), as sets.
-- The recipe that makes more of an item from its own excess is not on offer, so what it makes does not count.
---@param force LuaForce
---@param can_make? fun(recipe_name: string): boolean
---@return table<string, true> items
---@return table<string, true> fluids
local function made_on_offer(force, can_make)
  ---@type table<string, true>, table<string, true>
  local items, fluids = {}, {}
  for _, name in ipairs(recipes.unlocked(force, can_make)) do
    local prototype = prototypes.recipe[name]
    local product = prototype and not is_enrichment(name) and (recipes.emptied_fluid(prototype) or prototype.products[1])
    if product then
      local made = product.type == "fluid" and fluids or items
      made[product.name] = true
    end
  end
  return items, fluids
end

-- The filters of one group, which hold together: the recipes that make one of the items `names`, make no fluid and are not hidden, and
-- meet the filters of `lacks`. The group is joined to the ones before it with `mode`.
---@param names string[]
---@param lacks RecipePrototypeFilter[]
---@param mode "or"|nil
---@return RecipePrototypeFilter[]
local function item_group(names, lacks, mode)
  local group = {
    {filter = "has-product-item", elem_filters = {{filter = "name", name = names}}, mode = mode},
    {filter = "has-product-fluid", invert = true, mode = "and"},
    {filter = "hidden", invert = true, mode = "and"},
  }
  for _, filter in ipairs(lacks) do
    group[#group + 1] = filter
  end
  return group
end

-- The filters of the picker of recipes in the window. A filter of recipes cannot ask for a recipe by its name (the game has no
-- such filter, and the unlocked recipes of a force are not a prototype property a filter can use), so these ask for what the
-- unlocked recipes make: the recipes that make one of their items and no fluid, or one of their fluids, and that are not hidden
-- (the game does not leave them out of a picker: the recycling of an item makes the items it is made of). A product that another
-- recipe makes too has that recipe in the picker as well; choosing it is answered with a message under the rate field, except for the
-- recipe that makes more of an item for the recipes that take it (the Kovarex process), which the filters leave out (see `ways_to_lack`).
---@param force LuaForce
---@param can_make? fun(recipe_name: string): boolean  the recipes it says no to are not offered (see `recipes.unlocked`)
---@return RecipePrototypeFilter[]
function recipes.picker_filters(force, can_make)
  local items, fluids = made_on_offer(force, can_make)
  local filters, item_names = {}, sorted_names(items)
  for index, lacks in ipairs(ways_to_lack(enriched_among(items))) do
    for _, filter in ipairs(item_group(item_names, lacks, index > 1 and "or" or nil)) do
      filters[#filters + 1] = filter
    end
  end
  if next(fluids) then
    filters[#filters + 1] = {filter = "has-product-fluid", elem_filters = {{filter = "name", name = sorted_names(fluids)}}, mode = "or"}
    filters[#filters + 1] = {filter = "hidden", invert = true, mode = "and"}
  end
  return filters
end

return recipes
