-- scripts/generator/game/production.lua
-- What a force has made, from the game's statistics (the same numbers as the production and build screens): how many of an item it has crafted, by hand or in
-- machines, and how many of an entity it has built, on any surface. The statistics are the force's, not a player's: everyone on a force shares them, so the
-- rule "made at least one" (`policies.unlock_when_made`) holds for them all alike. Part of the generator (scripts/generator.lua); the only reader of
-- `LuaFlowStatistics` here.

local production = {}

-- The total, over every surface the game has, of what one of the force's statistics counted in for a name (what was produced, or built).
---@param statistics_of fun(surface: LuaSurface): LuaFlowStatistics  the statistics of the force on a surface
---@param name string
---@return number
local function counted_in(statistics_of, name)
  ---@type number
  local total = 0
  for _, surface in pairs(game.surfaces) do
    total = total + statistics_of(surface).get_input_count(name)
  end
  return total
end

-- Whether the force has crafted at least one of the item, by hand or in a machine, on any surface.
---@param force LuaForce
---@param item_name string
---@return boolean
function production.crafted(force, item_name)
  return counted_in(function(surface) return force.get_item_production_statistics(surface) end, item_name) > 0
end

-- Whether the force has built at least one of the entity, by a player or by robots, on any surface.
---@param force LuaForce
---@param entity_name string
---@return boolean
function production.built(force, entity_name)
  return counted_in(function(surface) return force.get_entity_build_count_statistics(surface) end, entity_name) > 0
end

return production
