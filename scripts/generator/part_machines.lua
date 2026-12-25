-- scripts/generator/part_machines.lua
-- The machines of a crafting category, found in the game and described as plain data: the tiles they cover, their speed, the module slots they
-- hold, what they run on and where their pipes connect. The list of a category goes from the weakest machine to the best. Part of the generator
-- (scripts/generator.lua); see scripts/generator/parts.lua and .agents/machine-model-plan.md.

local game_data = require("scripts.generator.game_data")
local parts = require("scripts.generator.parts")

local part_machines = {}

-- The types of entity that craft recipes in a category.
local MACHINE_TYPES = {"assembling-machine", "furnace", "rocket-silo"}

-- A pipe connection as the game gives it, without being read: where it is (as the machine faces north), which way it points and what kind it is.
---@class bpgen.RawConnection
---@field position? {x: number, y: number}
---@field direction defines.direction
---@field connection_type string

---@class bpgen.RawFluidBox
---@field production_type string  "input", "output" or "input-output"
---@field connections bpgen.RawConnection[]

---@class bpgen.MachineDescriptor
---@field name string
---@field type string  of the entity
---@field tile_width integer
---@field tile_height integer
---@field crafting_speed number
---@field module_slots integer  none for a machine that holds no modules
---@field energy_source bpgen.EnergySource|nil  nil for a source the mod does not handle (heat, fluid)
---@field fluid_boxes bpgen.RawFluidBox[]

-- The fluid boxes of a machine with their connections as the game gives them (see scripts/generator/fluid_boxes.lua for what the layouts make of them).
---@param prototype LuaEntityPrototype
---@return bpgen.RawFluidBox[]
local function raw_fluid_boxes(prototype)
  local boxes = {}
  for _, box in ipairs(prototype.fluidbox_prototypes) do
    local connections = {}
    for _, connection in ipairs(box.pipe_connections) do
      connections[#connections + 1] = {
        position = connection.positions and connection.positions[1], direction = connection.direction, connection_type = connection.connection_type,
      }
    end
    boxes[#boxes + 1] = {production_type = box.production_type, connections = connections}
  end
  return boxes
end

-- The descriptor of a machine.
---@param prototype LuaEntityPrototype
---@return bpgen.MachineDescriptor
function part_machines.describe(prototype)
  return {
    name = prototype.name, type = prototype.type, tile_width = prototype.tile_width, tile_height = prototype.tile_height,
    crafting_speed = assert(prototype.get_crafting_speed(), "generator: the game does not give the crafting speed of " .. prototype.name),
    module_slots = prototype.module_inventory_size or 0, -- the game gives none for a machine that holds no modules
    energy_source = game_data.read_energy_source(prototype), fluid_boxes = raw_fluid_boxes(prototype),
  }
end

-- How a machine ranks: by its speed, then an electric one over one that burns, then the more module slots.
---@param machine bpgen.MachineDescriptor
---@return number[]
local function rank_of(machine)
  local electric = machine.energy_source and machine.energy_source.kind == "electric"
  return {machine.crafting_speed, electric and 1 or 0, machine.module_slots}
end

-- The machines that craft a category of recipes, weakest first.
---@param category string  a crafting category, such as "smelting" or "chemistry"
---@return bpgen.MachineDescriptor[]
function part_machines.of_category(category)
  local machines = {}
  for _, prototype in ipairs(parts.entities_of(MACHINE_TYPES)) do
    if prototype.crafting_categories and prototype.crafting_categories[category] then
      machines[#machines + 1] = part_machines.describe(prototype)
    end
  end
  return parts.ranked(machines, rank_of)
end

return part_machines
