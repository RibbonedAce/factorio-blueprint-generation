-- scripts/generator/part_fuels.lua
-- The fuels a burner machine can take, found by the fuel categories of its energy source and ranked: an item that no recipe makes (coal, wood) before
-- one that is made (solid fuel, rocket fuel), because the fuel of a blueprint rides on the belt of the raw items; then the energy of a stack
-- (the stack size times the fuel value), then the fuel value. A tie goes to the first name in alphabetical order. Part of the generator
-- (scripts/generator.lua); see scripts/generator/parts.lua and "Rankings" in .agents/factorio-test-plan.md.

local parts = require("scripts.generator.parts")

local part_fuels = {}

---@class bpgen.FuelData
---@field name string
---@field health number  always 0: an item has none, the field is for the ranking
---@field raw boolean  no recipe makes it
---@field stack_energy number  in joules, a stack of it
---@field fuel_value number  in joules, one of it

-- The items of the game that burn in any of the fuel categories.
---@param fuel_categories string[]
---@return table<string, LuaItemPrototype>
local function burning_in(fuel_categories)
  local filters = {}
  for _, category in ipairs(fuel_categories) do
    filters[#filters + 1] = {filter = "fuel-category", ["fuel-category"] = category}
  end
  if #filters == 0 then
    return {} -- no categories means no fuel (a list of no filters would match every item)
  end
  return prototypes.get_item_filtered(filters)
end

-- The fuels of a machine, from the weakest to the best.
---@param fuel_categories string[]  as `bpgen.EnergySource` gives them
---@return bpgen.FuelData[]
function part_fuels.of(fuel_categories)
  local fuels = {}
  for name, item in pairs(burning_in(fuel_categories)) do
    if item.fuel_value > 0 then
      fuels[#fuels + 1] = {name = name, health = 0, raw = not parts.is_made(name), stack_energy = item.stack_size * item.fuel_value, fuel_value = item.fuel_value}
    end
  end
  return parts.ranked(fuels, function(fuel) return {fuel.raw and 1 or 0, fuel.stack_energy, fuel.fuel_value} end)
end

return part_fuels
