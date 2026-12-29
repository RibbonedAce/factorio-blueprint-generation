-- scripts/generator/parts.lua
-- The parts a blueprint is built of, found in the game's prototypes and not named in the config: the tiers of belts, the poles, the chests, the
-- modules, the entities that stand alone (a beacon, a lamp, a display panel, the pipes and the pump), and whether a force can build one. Each list
-- goes from the weakest part, the one every blueprint can count on, to the best, ranked by the criteria of "Rankings" in
-- .agents/factorio-test-plan.md: the criteria of the part, then its health, then its name (the first name in alphabetical order is the better).
-- The inserters are in scripts/generator/parts/inserters.lua and the machines in scripts/generator/parts/machines.lua.
-- Part of the generator (scripts/generator.lua). Every part a blueprint is built of is chosen from these lists and those of the other part modules
-- (scripts/generator/game/game_data.lua, scripts/generator/recipes/tree.lua, scripts/generator/game/steam_data.lua and scripts/generator/game/module_data.lua). How the parts are ranked, and which of those a force can build is
-- used, is for the policy of each part (scripts/generator/parts/policies.lua), the best by default.

local policies = require("scripts.generator.parts.policies")
local production = require("scripts.generator.game.production")

local parts = {}

-- What the game says of its parts is the same for the whole game, and a generation asks for the lists again and again, so each is read once for the
-- `prototypes` it was read from (a spec gives the global another table, which starts the memory over). A list depends on the policies in effect (what
-- ranks the parts, which recipe makes a thing), so the memory is kept for each set of them (see `policies.signature`). Nothing is kept for a force:
-- whether it can build a part is asked each time.
---@type {owner: any, by_signature: table<string, table<string, any>>}
local memory = {owner = false, by_signature = {}}

-- The value `build` makes for a key, made once for the game's prototypes and the policies in effect. The value is shared: a caller does not change it.
---@generic T
---@param key string
---@param build fun(): T
---@return T
function parts.memo(key, build)
  if memory.owner ~= prototypes then
    memory = {owner = prototypes, by_signature = {}}
  end
  local signature = policies.signature()
  local values = memory.by_signature[signature]
  if not values then
    values = {}
    memory.by_signature[signature] = values
  end
  local value = values[key]
  if value == nil then
    value = build()
    values[key] = value
  end
  return value
end

-- The recipes of the game that make an item, by name.
---@param item_name string
---@return table<string, LuaRecipePrototype>
local function recipes_making(item_name)
  return parts.memo("recipes making " .. item_name, function()
    return prototypes.get_recipe_filtered{{filter = "has-product-item", elem_filters = {{filter = "name", name = item_name}}}}
  end)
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

-- The kind of energy source an entity runs on: "electric", "burner" or "heat", and "none" for anything else (a fluid burner).
---@param prototype LuaEntityPrototype
---@return string
function parts.energy_source_kind(prototype)
  if prototype.electric_energy_source_prototype then
    return "electric"
  end
  if prototype.burner_prototype then
    return "burner"
  end
  return prototype.heat_energy_source_prototype and "heat" or "none"
end

-- How the layouts rank an energy source: electric before burner before heat. Anything else (a fluid burner) is 0, which no layout draws. This is what
-- decides what is drawn, and it does not change with the policy of the energy source, which only orders what is drawn (see `parts.energy_source_kind`).
---@param prototype LuaEntityPrototype
---@return integer
function parts.energy_source_rank(prototype)
  return policies.drawn_rank(parts.energy_source_kind(prototype))
end

-- The `keys` of the policy of an area that ranks parts (they are optional on `bpgen.Policy`, which every area shares), for `parts.ranked`.
---@param area bpgen.PolicyArea
---@return fun(entry: table, context?: table): number[]
local function keys_of_area(area)
  return (assert(policies.of(area).keys, "generator: the policy of " .. area .. " has no keys to rank by"))
end

-- Sorts entries (each with a `name` and a `health`) from the weakest to the best by the numbers `keys_of` gives for each (the `keys` of the policy of
-- their area), the first number first (a higher number is better), then by health, then by name, where the first name in alphabetical order is the better.
---@generic T: {name: string, health: number}
---@param entries T[]
---@param keys_of fun(entry: T, context?: table): number[]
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

-- Whether the force can make the item: some recipe that makes it is enabled, or, with the unlock policy of `policies.unlock_when_made`, the force has crafted one.
---@param force LuaForce
---@param item_name string
---@return boolean
function parts.item_unlocked(force, item_name)
  if policies.of("unlock").made then
    return production.crafted(force, item_name)
  end
  return unlocked_recipe_makes(force, item_name)
end

-- Whether some item that places the entity is unlocked for the force (see `parts.item_unlocked`).
---@param force LuaForce
---@param prototype LuaEntityPrototype
---@return boolean
local function placed_by_unlocked_item(force, prototype)
  for _, stack in ipairs(prototype.items_to_place_this or {}) do
    if parts.item_unlocked(force, stack.name) then
      return true
    end
  end
  return false
end

-- Whether the force can build an entity: some item places it, and some recipe that makes that item is enabled. The names of the entity, the item
-- and the recipe need not be alike. With the unlock policy of `policies.unlock_when_made` it is whether the force has crafted such an item or built the entity.
-- Without a force (nothing is known to be researched) or without a name, nothing can be built.
---@param force LuaForce|nil
---@param entity_name string|nil
---@return boolean
function parts.can_build(force, entity_name)
  local prototype = force and entity_name and prototypes.entity[entity_name]
  if not prototype then
    return false
  end
  local built = policies.of("unlock").made and production.built(force --[[@as LuaForce]], entity_name --[[@as string]]) -- both are there, or `prototype` is nil
  return built or placed_by_unlocked_item(force --[[@as LuaForce]], prototype)
end

-- The part of a ranked list (weakest first) that the policy of the area chooses among those the force can build, by name, or nil when it can build none
-- (nothing is known without a force). The best, unless a policy of the area says otherwise (see scripts/generator/parts/policies.lua). `context` is what the caller
-- knows of the place the part is for, which the policy may use.
---@param area bpgen.PolicyArea
---@param force LuaForce|nil
---@param ranked {name: string}[]
---@param context? table
---@return string|nil
function parts.chosen(area, force, ranked, context)
  local buildable = {}
  for _, entry in ipairs(ranked) do
    if parts.can_build(force, entry.name) then
      buildable[#buildable + 1] = entry
    end
  end
  local choose = assert(policies.of(area).choose, "generator: the policy of " .. area .. " has no choice to make")
  local chosen = #buildable > 0 and choose(buildable, context) or nil
  return chosen and chosen.name or nil
end

-- The part the policy chooses among those the force can build, else the weakest: the part every blueprint can count on (the small pole, the pipe),
-- which the force is not held to have unlocked. Nil only when the game has no such part.
---@param area bpgen.PolicyArea
---@param force LuaForce|nil
---@param ranked {name: string}[]
---@param context? table
---@return string|nil
function parts.chosen_or_weakest(area, force, ranked, context)
  return parts.chosen(area, force, ranked, context) or (ranked[1] and ranked[1].name)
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
      local candidate = parts.base_of(prototype) --[[@as {name: string, health: number, reach: number}]]
      candidate.reach = prototype.max_underground_distance or 0
      roles[entry.role][#roles[entry.role] + 1] = candidate
    end
  end
  return by_speed
end

-- The belt of a role at one speed that the policy of the belts prefers: by default the underground belt that reaches farthest, then by health and name.
---@param candidates table[]
---@return string
local function best_belt(candidates)
  parts.ranked(candidates, keys_of_area("belt"))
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
      local pole = parts.base_of(prototype) --[[@as bpgen.PoleData]]
      pole.supply_distance = assert(prototype.get_supply_area_distance(), "generator: the game does not give the supply area distance of " .. prototype.name)
      pole.wire_distance = assert(prototype.get_max_wire_distance(), "generator: the game does not give the wire distance of " .. prototype.name)
      poles[#poles + 1] = pole
    end
  end
  return parts.ranked(poles, keys_of_area("pole"))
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
      local chest = parts.base_of(prototype) --[[@as bpgen.ChestData]]
      chest.class, chest.slots = class, prototype.get_inventory_size(defines.inventory.chest)
      chests[#chests + 1] = chest
    end
  end
  return parts.ranked(chests, keys_of_area("chest"))
end

---@class bpgen.BeaconPart
---@field name string
---@field health number
---@field effectivity number
---@field slots integer
---@field supply_distance number
---@field source integer
---@field source_kind string
---@field usage number

-- The beacons, weakest first: by the share of a module's effect they pass on, then the module slots, then how far they reach, then the energy.
---@return bpgen.BeaconPart[]
function parts.beacons()
  local beacons = {}
  for _, prototype in ipairs(parts.entities_of("beacon")) do
    local beacon = parts.base_of(prototype) --[[@as bpgen.BeaconPart]]
    beacon.effectivity, beacon.slots = prototype.distribution_effectivity, prototype.module_inventory_size
    beacon.supply_distance, beacon.source, beacon.usage = prototype.get_supply_area_distance(), parts.energy_source_rank(prototype), prototype.get_max_energy_usage()
    beacon.source_kind = parts.energy_source_kind(prototype)
    beacons[#beacons + 1] = beacon
  end
  return parts.ranked(beacons, keys_of_area("beacon"))
end

---@class bpgen.LampData
---@field name string
---@field health number
---@field source integer
---@field source_kind string
---@field usage number

-- The lamps, weakest first: by the energy source and then the lower energy use (the glow size is not readable at runtime).
---@return bpgen.LampData[]
function parts.lamps()
  local lamps = {}
  for _, prototype in ipairs(parts.entities_of("lamp")) do
    local lamp = parts.base_of(prototype) --[[@as bpgen.LampData]]
    lamp.source, lamp.usage = parts.energy_source_rank(prototype), prototype.get_max_energy_usage()
    lamp.source_kind = parts.energy_source_kind(prototype)
    lamps[#lamps + 1] = lamp
  end
  return parts.ranked(lamps, keys_of_area("lamp"))
end

---@class bpgen.PanelData
---@field name string
---@field health number
---@field area integer  the tiles it takes

-- The display panels, weakest first: the smaller the better.
---@return bpgen.PanelData[]
function parts.panels()
  local panels = {}
  for _, prototype in ipairs(parts.entities_of("display-panel")) do
    local panel = parts.base_of(prototype) --[[@as bpgen.PanelData]]
    panel.area = prototype.tile_width * prototype.tile_height
    panels[#panels + 1] = panel
  end
  return parts.ranked(panels, keys_of_area("panel"))
end

---@class bpgen.PipeData
---@field name string
---@field health number
---@field capacity number  the fluid it holds
---@field reach number  of an underground pipe, how far it reaches (0 for a pipe)

-- The pipes of the game, or the underground pipes, weakest first: by how much fluid they hold, and for the underground pipe how far it reaches.
---@param entity_type string  "pipe" or "pipe-to-ground"
---@return bpgen.PipeData[]
function parts.pipes(entity_type)
  local pipes = {}
  for _, prototype in ipairs(parts.entities_of(entity_type)) do
    local pipe = parts.base_of(prototype) --[[@as bpgen.PipeData]]
    pipe.capacity, pipe.reach = prototype.fluid_capacity, prototype.max_underground_distance or 0
    pipes[#pipes + 1] = pipe
  end
  return parts.ranked(pipes, keys_of_area(entity_type == "pipe" and "pipe" or "pipe_to_ground"))
end

---@class bpgen.PumpData
---@field name string
---@field health number
---@field speed number  how fast it pumps
---@field capacity number  the fluid it holds
---@field source integer  the rank of its energy source
---@field source_kind string
---@field usage number

-- The pumps, weakest first: by how fast they pump, how much they hold, then the energy source and the lower energy use.
---@return bpgen.PumpData[]
function parts.pumps()
  local pumps = {}
  for _, prototype in ipairs(parts.entities_of("pump")) do
    local pump = parts.base_of(prototype) --[[@as bpgen.PumpData]]
    pump.speed, pump.capacity = prototype.get_pumping_speed(), prototype.fluid_capacity
    pump.source, pump.usage = parts.energy_source_rank(prototype), prototype.get_max_energy_usage()
    pump.source_kind = parts.energy_source_kind(prototype)
    pumps[#pumps + 1] = pump
  end
  return parts.ranked(pumps, keys_of_area("pump"))
end

-- The lists of parts are read once for the game (see `parts.memo`): each function above is wrapped, so it builds its list the first time it is asked.
for _, name in ipairs({"belt_tiers", "poles", "chests", "beacons", "lamps", "panels", "pumps"}) do
  local build = parts[name]
  parts[name] = function() return parts.memo(name, build) end
end
local build_pipes = parts.pipes
parts.pipes = function(entity_type) return parts.memo("pipes " .. entity_type, function() return build_pipes(entity_type) end) end

return parts
