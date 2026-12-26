-- scripts/generator/parts.lua
-- The parts a blueprint is built of, found in the game's prototypes and not named in the config: the tiers of belts, the poles, the chests, the
-- modules, the entities that stand alone (a beacon, a lamp, a display panel, the pipes and the pump), and whether a force can build one. Each list
-- goes from the weakest part, the one every blueprint can count on, to the best, ranked by the criteria of "Rankings" in
-- .agents/factorio-test-plan.md: the criteria of the part, then its health, then its name (the first name in alphabetical order is the better).
-- The inserters are in scripts/generator/part_inserters.lua and the machines in scripts/generator/part_machines.lua.
-- Part of the generator (scripts/generator.lua). Every part a blueprint is built of is chosen from these lists and those of the other part modules
-- (scripts/generator/game_data.lua, recipe_tree.lua, steam_data.lua and module_data.lua). The config still names the same parts, which a test in the
-- game keeps in step with what is found (tests/parts_test.lua) until the names are taken out of it.

local parts = {}

-- What the game says of its parts is the same for the whole game, and a generation asks for the lists again and again, so each is read once for the
-- `prototypes` it was read from (a spec gives the global another table, which starts the memory over). Nothing is kept for a force: whether it can
-- build a part is asked each time.
local memory = {owner = false, values = {}}

-- The value `build` makes for a key, made once for the game's prototypes. The value is shared: a caller does not change it.
---@generic T
---@param key string
---@param build fun(): T
---@return T
function parts.memo(key, build)
  if memory.owner ~= prototypes then
    memory = {owner = prototypes, values = {}}
  end
  local value = memory.values[key]
  if value == nil then
    value = build()
    memory.values[key] = value
  end
  return value
end

-- The recipes of the game that make an item, by name.
---@param item_name string
---@return table<string, LuaRecipePrototype>
local function recipes_making(item_name)
  return prototypes.get_recipe_filtered{{filter = "has-product-item", elem_filters = {{filter = "name", name = item_name}}}}
end

-- Whether some recipe makes the item. An item that none makes is a raw item (coal, wood), or one made only for the editor.
---@param item_name string
---@return boolean
function parts.is_made(item_name)
  return parts.memo("made " .. item_name, function()
    for _ in pairs(recipes_making(item_name)) do -- a table of the game's own kind, which `next` does not take
      return true
    end
    return false
  end)
end

-- Whether a player can build an entity: an item places it and some recipe makes that item. Hidden and internal entities have no item, and one made only
-- for the editor (the bottomless chest, the infinity pipe) has an item that no recipe makes.
---@param prototype LuaEntityPrototype
---@return boolean
local function placeable(prototype)
  for _, stack in ipairs(prototype.items_to_place_this or {}) do
    if parts.is_made(stack.name) then
      return true
    end
  end
  return false
end

-- The entities of a type or of several (as `prototypes.get_entity_filtered` takes them) that a player can build, by name.
---@param entity_type string|string[]
---@return LuaEntityPrototype[]
function parts.entities_of(entity_type)
  local key = "entities " .. (type(entity_type) == "table" and table.concat(entity_type, ",") or entity_type)
  return parts.memo(key, function()
    local found = {}
    for _, prototype in pairs(prototypes.get_entity_filtered{{filter = "type", type = entity_type}}) do
      if placeable(prototype) then
        found[#found + 1] = prototype
      end
    end
    table.sort(found, function(first, second) return first.name < second.name end)
    return found
  end)
end

-- What every ranked part has: its name and its health, the last two criteria of every ranking.
---@param prototype LuaEntityPrototype
---@return {name: string, health: number}
function parts.base_of(prototype)
  return {name = prototype.name, health = prototype.get_max_health()}
end

-- How an energy source ranks: electric before burner before heat. Anything else (a fluid burner) is 0, which no layout draws.
---@param prototype LuaEntityPrototype
---@return integer
function parts.energy_source_rank(prototype)
  if prototype.electric_energy_source_prototype then
    return 3
  end
  if prototype.burner_prototype then
    return 2
  end
  return prototype.heat_energy_source_prototype and 1 or 0
end

-- The two criteria for energy: the source, then the lower use (energy use is only compared between parts of one source).
---@param entry {source: integer, usage: number}
---@return number[]
function parts.energy_keys(entry)
  return {entry.source, -entry.usage}
end

-- Appends a list of criteria to another.
---@param target number[]
---@param extra number[]
---@return number[]
function parts.joined(target, extra)
  for _, key in ipairs(extra) do
    target[#target + 1] = key
  end
  return target
end

-- Sorts entries (each with a `name` and a `health`) from the weakest to the best by the numbers `keys_of` gives for each, the first number first
-- (a higher number is better), then by health, then by name, where the first name in alphabetical order is the better.
---@generic T: {name: string, health: number}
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
    if first.health ~= second.health then
      return first.health < second.health
    end
    return first.name > second.name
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

parts.item_unlocked = unlocked_recipe_makes -- whether the force can make the item: some recipe that makes it is enabled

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

-- The best part of a ranked list (weakest first) that the force can build, by name, or nil when it can build none (nothing is known without a force).
---@param force LuaForce|nil
---@param ranked {name: string}[]
---@return string|nil
function parts.best_unlocked(force, ranked)
  for index = #ranked, 1, -1 do
    if parts.can_build(force, ranked[index].name) then
      return ranked[index].name
    end
  end
  return nil
end

-- The best part of a ranked list that the force can build, else the weakest: the part every blueprint can count on (the small pole, the pipe), which
-- the force is not held to have unlocked. Nil only when the game has no such part.
---@param force LuaForce|nil
---@param ranked {name: string}[]
---@return string|nil
function parts.best_or_weakest(force, ranked)
  return parts.best_unlocked(force, ranked) or (ranked[1] and ranked[1].name)
end

-- The names of a ranked list.
---@param list {name: string}[]
---@return string[]
function parts.names_of(list)
  local names = {}
  for index, entry in ipairs(list) do
    names[index] = entry.name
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

-- The belts, splitters and underground belts of the game grouped by speed and role, each as a candidate with how far an underground belt reaches.
---@return table<number, table<string, table[]>>
local function belt_candidates()
  local by_speed = {}
  for _, entry in ipairs(BELT_ROLES) do
    for _, prototype in ipairs(parts.entities_of(entry.type)) do
      local roles = by_speed[prototype.belt_speed] or {}
      by_speed[prototype.belt_speed] = roles
      roles[entry.role] = roles[entry.role] or {}
      local candidate = parts.base_of(prototype)
      candidate.reach = prototype.max_underground_distance or 0
      roles[entry.role][#roles[entry.role] + 1] = candidate
    end
  end
  return by_speed
end

-- The best belt of a role at one speed: the underground belt that reaches farthest, then by health and name.
---@param candidates table[]
---@return string
local function best_belt(candidates)
  parts.ranked(candidates, function(candidate) return {candidate.reach} end)
  return candidates[#candidates].name
end

-- The tiers of belts, slowest first: the belts, splitters and underground belts of each speed, left out when one of the three is missing (the
-- parts of a tier are researched together, which the blueprints assume).
---@return bpgen.BeltTier[]
function parts.belt_tiers()
  local tiers = {}
  for speed, roles in pairs(belt_candidates()) do
    if roles.belt and roles.splitter and roles.underground then
      tiers[#tiers + 1] = {speed = speed, belt = best_belt(roles.belt), splitter = best_belt(roles.splitter), underground = best_belt(roles.underground)}
    end
  end
  table.sort(tiers, function(first, second) return first.speed < second.speed end)
  return tiers
end

---@class bpgen.PoleData
---@field name string
---@field health number
---@field supply_distance number  how far from its centre it powers
---@field wire_distance number  how long a wire it holds

-- The poles of one tile, weakest first: by how far they power, then by the wire they hold. A bigger pole is not drawn by the layouts.
---@return bpgen.PoleData[]
function parts.poles()
  local poles = {}
  for _, prototype in ipairs(parts.entities_of("electric-pole")) do
    if prototype.tile_width == 1 and prototype.tile_height == 1 then
      local pole = parts.base_of(prototype)
      pole.supply_distance = assert(prototype.get_supply_area_distance(), "generator: the game does not give the supply area distance of " .. prototype.name)
      pole.wire_distance = assert(prototype.get_max_wire_distance(), "generator: the game does not give the wire distance of " .. prototype.name)
      poles[#poles + 1] = pole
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
---@field health number
---@field class integer  0 a container, 1 a storage chest, 2 an active provider chest
---@field slots integer

-- The chests excess goes into, from the smallest container to the active provider chest: by class, then by slots.
---@return bpgen.ChestData[]
function parts.chests()
  local chests = {}
  for _, prototype in ipairs(parts.entities_of({"container", "logistic-container"})) do
    local class = chest_class(prototype)
    if class then
      local chest = parts.base_of(prototype)
      chest.class, chest.slots = class, prototype.get_inventory_size(defines.inventory.chest)
      chests[#chests + 1] = chest
    end
  end
  return parts.ranked(chests, function(chest) return {chest.class, chest.slots} end)
end

---@class bpgen.BeaconPart
---@field name string
---@field health number
---@field effectivity number
---@field slots integer
---@field supply_distance number
---@field source integer
---@field usage number

-- The beacons, weakest first: by the share of a module's effect they pass on, then the module slots, then how far they reach, then the energy.
---@return bpgen.BeaconPart[]
function parts.beacons()
  local beacons = {}
  for _, prototype in ipairs(parts.entities_of("beacon")) do
    local beacon = parts.base_of(prototype)
    beacon.effectivity, beacon.slots = prototype.distribution_effectivity, prototype.module_inventory_size
    beacon.supply_distance, beacon.source, beacon.usage = prototype.get_supply_area_distance(), parts.energy_source_rank(prototype), prototype.get_max_energy_usage()
    beacons[#beacons + 1] = beacon
  end
  return parts.ranked(beacons, function(beacon)
    return parts.joined({beacon.effectivity, beacon.slots, beacon.supply_distance}, parts.energy_keys(beacon))
  end)
end

---@class bpgen.LampData
---@field name string
---@field health number
---@field source integer
---@field usage number

-- The lamps, weakest first: by the energy source and then the lower energy use (the glow size is not readable at runtime).
---@return bpgen.LampData[]
function parts.lamps()
  local lamps = {}
  for _, prototype in ipairs(parts.entities_of("lamp")) do
    local lamp = parts.base_of(prototype)
    lamp.source, lamp.usage = parts.energy_source_rank(prototype), prototype.get_max_energy_usage()
    lamps[#lamps + 1] = lamp
  end
  return parts.ranked(lamps, parts.energy_keys)
end

-- The display panels, weakest first: the smaller the better.
---@return {name: string, health: number, area: integer}[]
function parts.panels()
  local panels = {}
  for _, prototype in ipairs(parts.entities_of("display-panel")) do
    local panel = parts.base_of(prototype)
    panel.area = prototype.tile_width * prototype.tile_height
    panels[#panels + 1] = panel
  end
  return parts.ranked(panels, function(panel) return {-panel.area} end)
end

-- The pipes of the game, or the underground pipes, weakest first: by how much fluid they hold, and for the underground pipe how far it reaches.
---@param entity_type string  "pipe" or "pipe-to-ground"
---@return {name: string, health: number, capacity: number, reach: number}[]
function parts.pipes(entity_type)
  local pipes = {}
  for _, prototype in ipairs(parts.entities_of(entity_type)) do
    local pipe = parts.base_of(prototype)
    pipe.capacity, pipe.reach = prototype.fluid_capacity, prototype.max_underground_distance or 0
    pipes[#pipes + 1] = pipe
  end
  return parts.ranked(pipes, function(pipe) return {pipe.capacity, pipe.reach} end)
end

-- The pumps, weakest first: by how fast they pump, how much they hold, then the energy source and the lower energy use.
---@return {name: string, health: number, speed: number, capacity: number, source: integer, usage: number}[]
function parts.pumps()
  local pumps = {}
  for _, prototype in ipairs(parts.entities_of("pump")) do
    local pump = parts.base_of(prototype)
    pump.speed, pump.capacity = prototype.get_pumping_speed(), prototype.fluid_capacity
    pump.source, pump.usage = parts.energy_source_rank(prototype), prototype.get_max_energy_usage()
    pumps[#pumps + 1] = pump
  end
  return parts.ranked(pumps, function(pump) return parts.joined({pump.speed, pump.capacity}, parts.energy_keys(pump)) end)
end

-- The modules of an effect (their category: "speed", "efficiency", "productivity"), from the first tier to the best, as names.
---@param category string
---@return string[]
function parts.modules(category)
  local modules = {}
  for name, item in pairs(prototypes.get_item_filtered{{filter = "type", type = "module"}}) do
    if item.category == category then
      modules[#modules + 1] = {name = name, health = 0, tier = item.tier}
    end
  end
  return parts.names_of(parts.ranked(modules, function(module) return {module.tier} end))
end

-- The lists of parts are read once for the game (see `parts.memo`): each function above is wrapped, so it builds its list the first time it is asked.
for _, name in ipairs({"belt_tiers", "poles", "chests", "beacons", "lamps", "panels", "pumps"}) do
  local build = parts[name]
  parts[name] = function() return parts.memo(name, build) end
end
local build_pipes = parts.pipes
parts.pipes = function(entity_type) return parts.memo("pipes " .. entity_type, function() return build_pipes(entity_type) end) end

return parts
