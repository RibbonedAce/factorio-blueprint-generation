-- scripts/generator/parts/boilers.lua
-- The boilers that make a fluid a recipe takes as an ingredient (steam, for coal liquefaction), found by what their second fluid box makes and ranked: the
-- lowest target temperature the recipe allows, then the energy source (electric, burner, heat), then the lower energy use. A machine that runs on
-- heat is left out (the layouts draw no heat pipes), which leaves out the heat exchanger. Part of the generator (scripts/generator.lua); see
-- scripts/generator/parts.lua and "Rankings" in .agents/factorio-test-plan.md.

local parts = require("scripts.generator.parts")
local policies = require("scripts.generator.parts.policies")

local part_boilers = {}

-- The lowest energy source rank (see `parts.energy_source_rank`) that a layout draws: a burner. Heat is 1.
local LOWEST_DRAWN_SOURCE = 2

---@class bpgen.BoilerPart
---@field name string
---@field health number
---@field target number  the temperature of the fluid it makes
---@field source integer
---@field source_kind string
---@field usage number

---@class bpgen.TemperatureLimits  what the recipe allows of the fluid it takes
---@field minimum? number
---@field maximum? number

-- Whether the boiler makes the fluid: its second fluid box is the one the fluid leaves by.
---@param prototype LuaEntityPrototype
---@param fluid_name string
---@return boolean
local function makes(prototype, fluid_name)
  local box = prototype.fluidbox_prototypes[2]
  return box ~= nil and box.filter ~= nil and box.filter.name == fluid_name
end

-- Whether a temperature is one the recipe allows.
---@param target number
---@param limits bpgen.TemperatureLimits
---@return boolean
local function allowed(target, limits)
  return (limits.minimum == nil or target >= limits.minimum) and (limits.maximum == nil or target <= limits.maximum)
end

-- The boilers that make a fluid at a temperature the recipe allows, from the weakest to the best.
---@param fluid_name string  such as "steam"
---@param limits bpgen.TemperatureLimits  the minimum and maximum temperature of the recipe's ingredient, nil for no limit
---@return bpgen.BoilerPart[]
function part_boilers.making(fluid_name, limits)
  local key = string.format("boilers %s %s %s", fluid_name, tostring(limits.minimum), tostring(limits.maximum))
  return parts.memo(key, function()
    ---@type bpgen.BoilerPart[]
    local boilers = {}
    for _, prototype in ipairs(parts.entities_of("boiler")) do
      local boiler = parts.base_of(prototype) --[[@as bpgen.BoilerPart]]
      boiler.target = assert(prototype.target_temperature, "generator: the game does not give the target temperature of " .. prototype.name)
      boiler.source, boiler.usage = parts.energy_source_rank(prototype), prototype.get_max_energy_usage()
      boiler.source_kind = parts.energy_source_kind(prototype)
      if makes(prototype, fluid_name) and allowed(boiler.target, limits) and boiler.source >= LOWEST_DRAWN_SOURCE then
        boilers[#boilers + 1] = boiler
      end
    end
    local keys = assert(policies.of("boiler").keys, "generator: the policy of the boilers has no ranking")
    return parts.ranked(boilers, function(boiler) return keys(boiler) end)
  end)
end

return part_boilers
