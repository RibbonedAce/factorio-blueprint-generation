-- scripts/generator/part_inserters.lua
-- The inserters of the game, sorted by what they do and not by name: the long-handed one reaches two tiles, the bulk one moves a stack, and of the
-- others that run on electricity the slowest is the plain inserter and the fastest the fast one. An inserter that burns fuel is left out (the
-- blueprints are powered by poles). Part of the generator (scripts/generator.lua); see scripts/generator/parts.lua.

local parts = require("scripts.generator.parts")
local policies = require("scripts.generator.policies")

local part_inserters = {}

-- An inserter whose drop position is this many tiles or more from it reaches over a belt to the next one (the long-handed inserter's is 2.2, the
-- plain one's 1.2).
local LONG_REACH = 2

---@class bpgen.InserterPart
---@field name string
---@field health number
---@field rotation_speed number  in turns a tick
---@field energy_per_rotation number
---@field reach number  how far from it, in tiles, it drops
---@field bulk boolean

---@class bpgen.InserterParts  the inserter of each role, or nil when the game has none
---@field plain? bpgen.InserterPart  the slowest electric inserter of the short reach that moves one item
---@field long? bpgen.InserterPart  the fastest that reaches two tiles
---@field fast? bpgen.InserterPart  the fastest of the short ones that move one item, when there is a faster one than the plain
---@field bulk? bpgen.InserterPart  the fastest that moves a stack

-- What the game says of an inserter that its role depends on, or nil for one that runs on fuel.
---@param prototype LuaEntityPrototype
---@return bpgen.InserterPart|nil
local function describe(prototype)
  local rotation_speed = prototype.get_inserter_rotation_speed()
  if not (rotation_speed and prototype.electric_energy_source_prototype) then
    return nil
  end
  local drop = assert(prototype.inserter_drop_position, "generator: the game does not give the drop position of " .. prototype.name)
  local along = assert(drop[2], "generator: the game gives the drop position of " .. prototype.name .. " as something other than a vector of two numbers")
  local inserter = parts.base_of(prototype)
  inserter.rotation_speed, inserter.reach, inserter.bulk = rotation_speed, math.abs(along), prototype.bulk == true
  inserter.energy_per_rotation = assert(prototype.energy_per_rotation, "generator: the game does not give the energy per rotation of " .. prototype.name)
  return inserter
end

-- The electric inserters of the game, weakest first: by default a bulk inserter before the others of its reach, then the faster swing, then the lower
-- energy for a swing (the criteria of "Rankings" in .agents/factorio-test-plan.md, in the policy of the inserters).
---@return bpgen.InserterPart[]
local function electric_inserters()
  local found = {}
  for _, prototype in ipairs(parts.entities_of("inserter")) do
    found[#found + 1] = describe(prototype)
  end
  return parts.ranked(found, policies.of("inserter").keys)
end

-- The inserter of a role that the policy of the inserters chooses among those of its kind, nil when there are none.
---@param list bpgen.InserterPart[]  from the weakest to the best
---@param role "plain"|"fast"|"long"|"bulk"
---@return bpgen.InserterPart|nil
local function choice_of(list, role)
  return #list > 0 and policies.of("inserter").choose(list, {role = role}) or nil
end

-- The inserters of each role. The fast one is nil when the short inserters that move one item are all one speed.
---@return bpgen.InserterParts
function part_inserters.read()
  return parts.memo("inserters", function()
    local short, long, bulk = {}, {}, {}
    for _, inserter in ipairs(electric_inserters()) do
      local list = inserter.bulk and bulk or (inserter.reach >= LONG_REACH and long or short)
      list[#list + 1] = inserter
    end
    local plain, top = choice_of(short, "plain"), choice_of(short, "fast")
    return {plain = plain, fast = top ~= plain and top or nil, long = choice_of(long, "long"), bulk = choice_of(bulk, "bulk")}
  end)
end

return part_inserters
