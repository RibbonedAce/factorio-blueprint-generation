-- tests/support/catalog.lua
-- The validator's catalog (see spec/support/blueprint_validator.lua), read from the real game's prototypes instead of written by hand: for each
-- entity name of a blueprint, what kind of thing it is, its size, whether it needs power, how far an inserter reaches and a pole's supply area
-- and wire. Test tooling only; it needs the game, so it runs under Factorio Test and not under busted.

local catalog = {}

-- The kind of a prototype type, in the validator's words. A type not listed here is a machine when it crafts, and an error otherwise.
local KINDS = {
  ["transport-belt"] = "belt", ["underground-belt"] = "belt", ["splitter"] = "belt",
  ["inserter"] = "inserter", ["electric-pole"] = "pole", ["lamp"] = "lamp", ["display-panel"] = "panel",
  ["pipe"] = "pipe", ["pipe-to-ground"] = "pipe_to_ground", ["pump"] = "pump",
  ["container"] = "chest", ["logistic-container"] = "chest",
}

-- The prototype types that are machines for the validator without crafting recipes.
local MACHINE_TYPES = {["beacon"] = true, ["boiler"] = true}

-- The recipes that take a fluid as an ingredient, as the table the validator takes for a machine that takes a fluid for some recipes only.
---@return table<string, true>
local function recipes_with_fluid_ingredient()
  local recipes = {}
  for name, recipe in pairs(prototypes.recipe) do
    for _, ingredient in ipairs(recipe.ingredients) do
      if ingredient.type == "fluid" then
        recipes[name] = true
      end
    end
  end
  return recipes
end

-- The description of one entity.
---@param name string
---@param fluid_recipes table<string, true>
---@return table
local function describe(name, fluid_recipes)
  local prototype = assert(prototypes.entity[name], "the game has no entity " .. name)
  local kind = KINDS[prototype.type] or (prototype.crafting_categories and "machine") or (MACHINE_TYPES[prototype.type] and "machine")
  assert(kind, "the catalog does not know the prototype type " .. prototype.type .. " of " .. name)
  local description = {
    kind = kind, width = prototype.tile_width, height = prototype.tile_height,
    needs_power = prototype.electric_energy_source_prototype ~= nil,
  }
  if prototype.type == "splitter" or prototype.type == "pump" then
    description.turns = true
  end
  local circuit_reach = prototype.get_max_circuit_wire_distance()
  if circuit_reach > 0 then
    description.circuit = true
    description.circuit_reach = circuit_reach
  end
  if kind == "inserter" then
    -- The tiles from the inserter to where it picks up and where it drops: -1 and 1.2 for a plain inserter, -2 and 2.2 for a long-handed one.
    description.reach = math.floor(math.max(math.abs(prototype.inserter_pickup_position[2]), math.abs(prototype.inserter_drop_position[2])))
    assert(description.reach >= 1, name .. " has no reach")
    description.filters = prototype.filter_count > 0
  elseif kind == "pole" then
    description.supply_radius = prototype.get_supply_area_distance()
    description.wire_reach = prototype.get_max_wire_distance()
  elseif kind == "pipe_to_ground" then
    description.reach = prototype.fluidbox_prototypes[1].pipe_connections[1].max_underground_distance
  elseif kind == "machine" and #prototype.fluidbox_prototypes > 0 then
    description.fluid_input = fluid_recipes
  end
  return description
end

-- Whether a blueprint carries a fluid: it has pipes, a pump or a boiler. The catalog cannot describe those yet, since the pipe connections of a
-- chemical plant or a refinery depend on the recipe (which boxes take which fluid), which is the generator's own work to read.
---@param entities table[]
---@return boolean
function catalog.has_fluid(entities)
  for _, entity in ipairs(entities) do
    local type = prototypes.entity[entity.name].type
    if type == "pipe" or type == "pipe-to-ground" or type == "pump" or type == "boiler" then
      return true
    end
  end
  return false
end

-- The catalog for the entities of a blueprint.
---@param entities table[]
---@return table<string, table>
function catalog.of(entities)
  local fluid_recipes = recipes_with_fluid_ingredient()
  local result = {}
  for _, entity in ipairs(entities) do
    if not result[entity.name] then
      result[entity.name] = describe(entity.name, fluid_recipes)
    end
  end
  return result
end

return catalog
