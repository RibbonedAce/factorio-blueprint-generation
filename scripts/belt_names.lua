-- scripts/belt_names.lua
-- Which entity names are belts, underground belts and splitters of a blueprint. A blueprint is drawn with the belts of one tier (the shared names' `belt`,
-- `underground` and `splitter`), and, when a policy of the belts gives some belts another tier (see .agents/belt-tiers-plan.md), also with those of the
-- others, which `names.tiers` lists. Code that finds a belt of the blueprint by its name asks here, so that it finds the belts of every tier in use. Pure.

local belt_names = {}

---@alias bpgen.BeltTierNames {belt: string, underground?: string, splitter?: string}

-- A stretch of one belt that has a tier apart from the rest of it. The machines are counted along the flow of the belt, 1 for the first (the top one for a
-- belt that runs south, the bottom one for one that runs north); the stretch covers machines `first` to `last` of them, and, when `first` is 1, the tiles
-- before the first machine (at the head) or after the last (at the tail) too. It never covers all the machines.
--   * At the head (`tail` nil), of the machines of the column whose output belt it is: the belt carries what those machines and the ones before them have put on
--     it, which the tier has to carry.
--   * At the tail (`tail` true), counted from the end of the flow, of the machines of the column that takes from the belt (its input belt, or the output belt
--     of the column before it): the belt carries what those machines and the ones after them will take.
---@class bpgen.BeltStretch
---@field first integer
---@field last integer
---@field tail? boolean
---@field tier bpgen.BeltTierNames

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

-- The list of the tiers a blueprint is drawn with, which `names.tiers` holds: started with the blueprint's own tier when no place has been given another yet.
---@param names bpgen.SharedNames
---@return bpgen.BeltTierNames[]
function belt_names.ensure_tiers(names)
  names.tiers = names.tiers or {{belt = names.belt, underground = names.underground, splitter = names.splitter}}
  return names.tiers
end

-- The entry of the list of tiers for `tier`, added when it is not there yet: the names the layout draws and looks a belt of that tier up by.
---@param names bpgen.SharedNames
---@param tier bpgen.BeltTier
---@return bpgen.BeltTierNames
function belt_names.entry_of(names, tier)
  local tiers = belt_names.ensure_tiers(names)
  for _, entry in ipairs(tiers) do
    if entry.belt == tier.belt then
      return entry
    end
  end
  local entry = {belt = tier.belt, underground = tier.underground, splitter = tier.splitter}
  tiers[#tiers + 1] = entry
  return entry
end

-- The names of a part drawn with the belts of `tier` for all its belts: these names, but for the belt, the underground belt and the splitter, which are the
-- tier's. The tier is added to the list the layout looks belts up by (which is the blueprint's, read through these names).
---@param names bpgen.SharedNames  not names that have been through this already
---@param tier bpgen.BeltTier
---@return bpgen.SharedNames
function belt_names.drawn_with(names, tier)
  local entry = belt_names.entry_of(names, tier)
  return setmetatable({belt = entry.belt, underground = entry.underground, splitter = entry.splitter}, {__index = names}) --[[@as bpgen.SharedNames]]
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
