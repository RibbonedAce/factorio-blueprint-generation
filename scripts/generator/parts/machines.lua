-- scripts/generator/parts/machines.lua
-- The machines of a crafting category, found in the game and described as plain data: the tiles they cover, their speed, the module slots they
-- hold, what they run on and where their pipes connect. The list of a category goes from the weakest machine to the best. Part of the generator
-- (scripts/generator.lua); see scripts/generator/parts.lua and .agents/machine-model-plan.md.

local game_data = require("scripts.generator.game.game_data")
local parts = require("scripts.generator.parts")
local policies = require("scripts.generator.parts.policies")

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
---@field health number
---@field type string  of the entity
---@field productivity_allowed boolean  whether a productivity module may go in it
---@field source integer  how its energy source ranks for the layouts (see `parts.energy_source_rank`)
---@field source_kind string  the kind of its energy source (see `parts.energy_source_kind`)
---@field usage number  its energy use in joules a tick
---@field tile_width integer
---@field tile_height integer
---@field crafting_speed number
---@field module_slots integer  none for a machine that holds no modules
---@field energy_source bpgen.EnergySource|nil  nil for a source the mod does not handle (heat, fluid)
---@field fluid_boxes bpgen.RawFluidBox[]

-- The fluid boxes of a machine with their connections as the game gives them (see scripts/generator/game/fluid_boxes.lua for what the layouts make of them).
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
  local machine = parts.base_of(prototype) --[[@as bpgen.MachineDescriptor]]
  machine.type, machine.tile_width, machine.tile_height = prototype.type, prototype.tile_width, prototype.tile_height
  machine.crafting_speed = assert(prototype.get_crafting_speed(), "generator: the game does not give the crafting speed of " .. prototype.name)
  machine.module_slots = prototype.module_inventory_size or 0 -- the game gives none for a machine that holds no modules
  machine.productivity_allowed = prototype.allowed_effects ~= nil and prototype.allowed_effects.productivity == true
  machine.source, machine.usage = parts.energy_source_rank(prototype), prototype.get_max_energy_usage()
  machine.source_kind = parts.energy_source_kind(prototype)
  machine.energy_source, machine.fluid_boxes = game_data.read_energy_source(prototype), raw_fluid_boxes(prototype)
  return machine
end

-- The machines that craft a category of recipes, weakest first: by default a productivity module may go in it, the more module slots, the faster it
-- crafts, then its energy source and the lower energy use (the policy of the machines). A machine whose energy the layouts do not draw (heat, a fluid
-- burner) is left out.
---@param category string  a crafting category, such as "smelting" or "chemistry"
---@return bpgen.MachineDescriptor[]
function part_machines.of_category(category)
  return parts.memo("machines " .. category, function()
    ---@type bpgen.MachineDescriptor[]
    local machines = {}
    for _, prototype in ipairs(parts.entities_of(MACHINE_TYPES)) do
      if prototype.crafting_categories and prototype.crafting_categories[category] then
        local machine = part_machines.describe(prototype)
        if machine.energy_source then
          machines[#machines + 1] = machine
        end
      end
    end
    local keys = assert(policies.of("machine").keys, "generator: the policy of the machines has no ranking")
    return parts.ranked(machines, function(machine) return keys(machine) end)
  end)
end

return part_machines
