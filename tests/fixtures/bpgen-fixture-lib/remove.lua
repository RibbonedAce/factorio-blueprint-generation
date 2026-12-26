-- tests/fixtures/bpgen-fixture-lib/remove.lua
-- Removing a prototype the way a mod that overhauls the game does, with what refers to it: Factorio refuses to start when a technology unlocks a recipe
-- that is not there, so each removal follows the references. Used in the data stage by the fixtures that remove something:
-- `local remove = require("__bpgen-fixture-lib__.remove")`.

local remove = {}

-- Whether a table has the recipe in a field `recipe`, at any depth (the trigger of a tip says which recipe it waits for).
---@param value any
---@param name string
---@return boolean
local function refers_to_recipe(value, name)
  if type(value) ~= "table" then
    return false
  end
  if value.recipe == name then
    return true
  end
  for _, inner in pairs(value) do
    if refers_to_recipe(inner, name) then
      return true
    end
  end
  return false
end

-- Removes a recipe, the effects of the technologies that unlock it and the triggers of the tips that wait for it (a tip with no trigger is shown from
-- the start, which is what a mod that removes the recipe leaves).
---@param name string
function remove.recipe(name)
  assert(data.raw.recipe[name], "the fixture removes a recipe that is not there: " .. name)
  data.raw.recipe[name] = nil
  for _, technology in pairs(data.raw.technology) do
    local effects = technology.effects
    for index = #(effects or {}), 1, -1 do
      if effects[index].type == "unlock-recipe" and effects[index].recipe == name then
        table.remove(effects, index)
      end
    end
  end
  for _, tip in pairs(data.raw["tips-and-tricks-item"] or {}) do
    if refers_to_recipe(tip.trigger, name) then
      tip.trigger = nil
    end
  end
end

-- Whether a recipe takes or makes an item.
---@param recipe table
---@param item_name string
---@return boolean
local function involves(recipe, item_name)
  for _, list in ipairs({recipe.ingredients or {}, recipe.results or {}}) do
    for _, entry in ipairs(list) do
      if entry.name == item_name then
        return true
      end
    end
  end
  return false
end

-- Removes an item, the entity of the type that it places, and every recipe that takes or makes it.
---@param name string  the item, which is also the name of its entity
---@param entity_type string  the type of the entity, such as "inserter"
function remove.item(name, entity_type)
  assert(data.raw.item[name] and data.raw[entity_type][name], "the fixture removes an item or an entity that is not there: " .. name)
  local recipes = {}
  for recipe_name, recipe in pairs(data.raw.recipe) do
    if involves(recipe, name) then
      recipes[#recipes + 1] = recipe_name
    end
  end
  for _, recipe_name in ipairs(recipes) do
    remove.recipe(recipe_name)
  end
  data.raw.item[name] = nil
  data.raw[entity_type][name] = nil
  remove.tips_naming(name)
end

-- Whether a value is the string, or a table with it at any depth.
---@param value any
---@param name string
---@return boolean
local function contains(value, name)
  if value == name then
    return true
  end
  if type(value) ~= "table" then
    return false
  end
  for _, inner in pairs(value) do
    if contains(inner, name) then
      return true
    end
  end
  return false
end

-- Removes the tips that name something that is gone (the tip of the long-handed inserter), and the dependencies on them in the other tips.
---@param name string
function remove.tips_naming(name)
  local tips = data.raw["tips-and-tricks-item"] or {}
  local gone = {}
  for tip_name, tip in pairs(tips) do
    if contains(tip, name) then
      gone[#gone + 1] = tip_name
    end
  end
  for _, tip_name in ipairs(gone) do
    tips[tip_name] = nil
  end
  for _, tip in pairs(tips) do
    for index = #(tip.dependencies or {}), 1, -1 do
      if tips[tip.dependencies[index]] == nil then
        table.remove(tip.dependencies, index)
      end
    end
  end
end

return remove
