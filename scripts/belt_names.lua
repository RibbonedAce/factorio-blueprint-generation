-- scripts/belt_names.lua
-- Which entity names are belts, underground belts and splitters of a blueprint. A blueprint is drawn with the belts of one tier (the shared names' `belt`,
-- `underground` and `splitter`), and, when a policy of the belts gives some belts another tier (see .agents/belt-tiers-plan.md), also with those of the
-- others, which `names.tiers` lists. Code that finds a belt of the blueprint by its name asks here, so that it finds the belts of every tier in use. Pure.

local belt_names = {}

---@alias bpgen.BeltTierNames {belt: string, underground?: string, splitter?: string}

-- The tiers a blueprint is drawn with: those `names.tiers` lists, else the shared names' own.
---@param names bpgen.SharedNames
---@return bpgen.BeltTierNames[]
local function tiers_of(names)
  return names.tiers or {names}
end

-- Whether `name` is the `field` (belt, underground or splitter) of any of the tiers.
---@param names bpgen.SharedNames
---@param field "belt"|"underground"|"splitter"
---@param name string
---@return boolean
local function is_named(names, field, name)
  for _, tier in ipairs(tiers_of(names)) do
    if tier[field] ~= nil and tier[field] == name then
      return true
    end
  end
  return false
end

-- Whether the name is that of a transport belt of any tier of the blueprint.
---@param names bpgen.SharedNames
---@param name string
---@return boolean
function belt_names.is_belt(names, name)
  return is_named(names, "belt", name)
end

-- Whether the name is that of an underground belt of any tier of the blueprint.
---@param names bpgen.SharedNames
---@param name string
---@return boolean
function belt_names.is_underground(names, name)
  return is_named(names, "underground", name)
end

-- The names of the belts and of the underground belts of every tier of the blueprint, which are what carries items along a line (the splitters, which
-- divide a belt, are not among them).
---@param names bpgen.SharedNames
---@return string[]
function belt_names.belts_and_undergrounds(names)
  local found = {}
  for _, tier in ipairs(tiers_of(names)) do
    found[#found + 1] = tier.belt
    if tier.underground then
      found[#found + 1] = tier.underground
    end
  end
  return found
end

-- Whether the name is that of a splitter of any tier of the blueprint.
---@param names bpgen.SharedNames
---@param name string
---@return boolean
function belt_names.is_splitter(names, name)
  return is_named(names, "splitter", name)
end

return belt_names
