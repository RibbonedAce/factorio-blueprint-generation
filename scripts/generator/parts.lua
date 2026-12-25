-- scripts/generator/parts.lua
-- The parts a blueprint is built of, found in the game's prototypes and not named in the config: the tiers of belts, the poles, the chests, the
-- modules, the entities that stand alone (a beacon, a lamp, a pump), and whether a force can build one. Each list goes from the part every
-- blueprint can count on to the best, and a tie is broken by the name of the prototype (a placeholder: see "No part chosen by name" in
-- .agents/factorio-test-plan.md). The inserters are in scripts/generator/part_inserters.lua and the machines in scripts/generator/part_machines.lua.
-- Part of the generator (scripts/generator.lua). Nothing reads these yet: the config still names the parts, and a test in the game checks that the
-- two agree (tests/parts_test.lua).

local parts = {}

-- The recipes of the game that make an item, by name.
---@param item_name string
---@return table<string, LuaRecipePrototype>
local function recipes_making(item_name)
  return prototypes.get_recipe_filtered{{filter = "has-product-item", elem_filters = {{filter = "name", name = item_name}}}}
end

-- Whether a player can build an entity: an item places it and some recipe makes that item. Hidden and internal entities have no item, and one made only
-- for the editor (the bottomless chest, the infinity pipe) has an item that no recipe makes.
---@param prototype LuaEntityPrototype
---@return boolean
local function placeable(prototype)
  for _, stack in ipairs(prototype.items_to_place_this or {}) do
    for _ in pairs(recipes_making(stack.name)) do -- a table of the game's own kind, which `next` does not take
      return true
    end
  end
  return false
end

-- The entities of a type or of several (as `prototypes.get_entity_filtered` takes them) that a player can build, by name.
---@param entity_type string|string[]
---@return LuaEntityPrototype[]
function parts.entities_of(entity_type)
  local found = {}
  for _, prototype in pairs(prototypes.get_entity_filtered{{filter = "type", type = entity_type}}) do
    if placeable(prototype) then
      found[#found + 1] = prototype
    end
  end
  table.sort(found, function(first, second) return first.name < second.name end)
  return found
end

-- Sorts entries (each with a `name`) by the numbers `keys_of` gives for each, the first number first, and by name when all are equal.
---@generic T: {name: string}
---@param entries T[]
---@param keys_of fun(entry: T): number[]
---@return T[]
function parts.ranked(entries, keys_of)
  table.sort(entries, function(first, second)
    local first_keys, second_keys = keys_of(first), keys_of(second)
    for index = 1, #first_keys do
      if first_keys[index] ~= second_keys[index] then
        return first_keys[index] < second_keys[index]
      end
    end
    return first.name < second.name
  end)
  return entries
end

-- Whether some recipe that makes the item is enabled for the force.
---@param force LuaForce
---@param item_name string
---@return boolean
local function unlocked_recipe_makes(force, item_name)
  for recipe_name in pairs(recipes_making(item_name)) do
    local recipe = force.recipes[recipe_name]
    if recipe and recipe.enabled then
      return true
    end
  end
  return false
end

-- Whether the force can build an entity: some item places it, and some recipe that makes that item is enabled. The names of the entity, the item
-- and the recipe need not be alike. Without a force (nothing is known to be researched) or without a name, nothing can be built.
---@param force LuaForce|nil
---@param entity_name string|nil
---@return boolean
function parts.can_build(force, entity_name)
  local prototype = force and entity_name and prototypes.entity[entity_name]
  if not prototype then
    return false
  end
  for _, stack in ipairs(prototype.items_to_place_this or {}) do
    if unlocked_recipe_makes(force --[[@as LuaForce]], stack.name) then
      return true
    end
  end
  return false
end

-- The names of the entities of a type that a player can build, by name: for a part that stands alone (the beacon, the lamp, the display panel, the
-- pipe, the underground pipe and the pump), of which a game has one.
---@param entity_type string
---@return string[]
function parts.names_of_type(entity_type)
  local names = {}
  for _, prototype in ipairs(parts.entities_of(entity_type)) do
    names[#names + 1] = prototype.name
  end
  return names
end

-- A tier of belts: a belt, a splitter and an underground belt of one speed.
---@class bpgen.BeltTier
---@field speed number
---@field belt string
---@field splitter string
---@field underground string

local BELT_ROLES = {{role = "belt", type = "transport-belt"}, {role = "splitter", type = "splitter"}, {role = "underground", type = "underground-belt"}}

-- The belts, splitters and underground belts of the game grouped by speed, each group with the first of each by name.
---@return table<number, table>
local function belts_by_speed()
  local by_speed = {}
  for _, entry in ipairs(BELT_ROLES) do
    for _, prototype in ipairs(parts.entities_of(entry.type)) do
      local tier = by_speed[prototype.belt_speed] or {speed = prototype.belt_speed}
      by_speed[prototype.belt_speed] = tier
      tier[entry.role] = tier[entry.role] or prototype.name
    end
  end
  return by_speed
end

-- The tiers of belts, slowest first: the belts, splitters and underground belts of each speed, left out when one of the three is missing (the
-- parts of a tier are researched together, which the blueprints assume).
---@return bpgen.BeltTier[]
function parts.belt_tiers()
  local tiers = {}
  for _, tier in pairs(belts_by_speed()) do
    if tier.belt and tier.splitter and tier.underground then
      tiers[#tiers + 1] = tier
    end
  end
  table.sort(tiers, function(first, second) return first.speed < second.speed end)
  return tiers
end

---@class bpgen.PoleData
---@field name string
---@field supply_distance number  how far from its centre it powers
---@field wire_distance number  how long a wire it holds

-- The poles of one tile, weakest first: by how far they power, then by the wire they hold. A bigger pole is not drawn by the layouts.
---@return bpgen.PoleData[]
function parts.poles()
  local poles = {}
  for _, prototype in ipairs(parts.entities_of("electric-pole")) do
    if prototype.tile_width == 1 and prototype.tile_height == 1 then
      poles[#poles + 1] = {
        name = prototype.name,
        supply_distance = assert(prototype.get_supply_area_distance(), "generator: the game does not give the supply area distance of " .. prototype.name),
        wire_distance = assert(prototype.get_max_wire_distance(), "generator: the game does not give the wire distance of " .. prototype.name),
      }
    end
  end
  return parts.ranked(poles, function(pole) return {pole.supply_distance, pole.wire_distance} end)
end

-- The class of a chest that takes what is put in it: 0 for a plain container, 1 for a logistic chest that stores (storage), 2 for one that offers
-- what it holds to the robots (active provider), nil for the other logistic chests (they request, buffer or offer without being asked).
---@param prototype LuaEntityPrototype
---@return integer|nil
local function chest_class(prototype)
  if prototype.type == "container" then
    return 0
  end
  return ({storage = 1, ["active-provider"] = 2})[prototype.logistic_mode]
end

---@class bpgen.ChestData
---@field name string
---@field class integer  0 a container, 1 a storage chest, 2 an active provider chest
---@field slots integer

-- The chests excess goes into, from the smallest container to the active provider chest: by class, then by slots.
---@return bpgen.ChestData[]
function parts.chests()
  local chests = {}
  for _, prototype in ipairs(parts.entities_of({"container", "logistic-container"})) do
    local class = chest_class(prototype)
    if class then
      chests[#chests + 1] = {name = prototype.name, class = class, slots = prototype.get_inventory_size(defines.inventory.chest)}
    end
  end
  return parts.ranked(chests, function(chest) return {chest.class, chest.slots} end)
end

-- The modules of an effect (their category: "speed", "efficiency", "productivity"), from the first tier to the best, as names.
---@param category string
---@return string[]
function parts.modules(category)
  local modules = {}
  for name, item in pairs(prototypes.get_item_filtered{{filter = "type", type = "module"}}) do
    if item.category == category then
      modules[#modules + 1] = {name = name, tier = item.tier}
    end
  end
  parts.ranked(modules, function(module) return {module.tier} end)
  local names = {}
  for index, module in ipairs(modules) do
    names[index] = module.name
  end
  return names
end

return parts
