-- scripts/generator/parts/fuels.lua
-- The fuels a burner machine can take, found by the fuel categories of its energy source and ranked: an item that no recipe makes (coal, wood) before
-- one that is made (solid fuel, rocket fuel), because the fuel of a blueprint rides on the belt of the raw items; then the energy of a stack
-- (the stack size times the fuel value), then the fuel value. A tie goes to the first name in alphabetical order. Part of the generator
-- (scripts/generator.lua); see scripts/generator/parts.lua and "Rankings" in .agents/factorio-test-plan.md.

local parts = require("scripts.generator.parts")
local policies = require("scripts.generator.parts.policies")

local part_fuels = {}

---@class bpgen.FuelData
---@field name string
---@field health number  always 0: an item has none, the field is for the ranking
---@field raw boolean  no recipe makes it
---@field stack_energy number  the joules of a stack of it
---@field fuel_value number  the joules of one of it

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
  local categories = {}
  for index, category in ipairs(fuel_categories) do
    categories[index] = category
  end
  table.sort(categories)
  return parts.memo("fuels " .. table.concat(categories, ","), function()
    local fuels = {}
    for name, item in pairs(burning_in(categories)) do
      if item.fuel_value > 0 then
        fuels[#fuels + 1] = {name = name, health = 0, raw = not parts.is_made(name), stack_energy = item.stack_size * item.fuel_value, fuel_value = item.fuel_value}
      end
    end
    local keys = assert(policies.of("fuel").keys, "generator: the policy of the fuels has no ranking")
    return parts.ranked(fuels, function(fuel) return keys(fuel) end)
  end)
end

-- The fuel a blueprint feeds a burner machine: the one the policy of the fuels chooses (the best, by default) among the fuels of its categories that are
-- raw ones, since the fuel rides on the belt of the raw items. Nil when the machine burns no raw item.
---@param fuel_categories string[]
---@return string|nil
function part_fuels.best_raw(fuel_categories)
  local raw = {}
  for _, fuel in ipairs(part_fuels.of(fuel_categories)) do
    if fuel.raw then
      raw[#raw + 1] = fuel
    end
  end
  local choose = assert(policies.of("fuel").choose, "generator: the policy of the fuels has no choice to make")
  local chosen = #raw > 0 and choose(raw, {fuel_categories = fuel_categories}) or nil
  return chosen and chosen.name or nil
end

return part_fuels
