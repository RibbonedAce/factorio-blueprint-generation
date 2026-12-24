-- tests/support/unlock.lua
-- What a force has unlocked, as a state a test asks for by name: the game's real research and recipes with the tier recipes of a state's
-- dimensions switched off (the generator reads a force's recipes, `force.recipes[name].enabled`, and the research bonuses of its inserters, so that
-- is all that makes one state differ from another). A state is the level of each dimension (belts, furnaces, assemblers, inserters, modules, ...);
-- a dimension left out of a state is at its best, so a test names only what it turns down. The tiers come from the config, which names them.

local config = require("scripts.config")

local unlock = {}

-- The recipes each level of a dimension adds to the ones below it (level 0, no entry, adds none).
---@type table<string, string[][]>
local LEVELS = {}

-- The belts: 0 has no splitter and no underground belt (the original design), 1 the basic ones, then each tier of belt.
LEVELS.belts = {{config.entities.belts[1].splitter, config.entities.belts[1].underground}}
for index = 2, #config.entities.belts do
  local tier = config.entities.belts[index]
  LEVELS.belts[index] = {tier.belt, tier.splitter, tier.underground}
end

-- The machines of a category: 0 is the first tier, every blueprint can count on it; each level adds the next tier.
---@param category string
---@return string[][]
local function machine_levels(category)
  local levels, tiers = {}, config.machines[category].tiers
  for index = 2, #tiers do
    levels[index - 1] = {tiers[index]}
  end
  return levels
end

LEVELS.furnaces = machine_levels("smelting")
LEVELS.assemblers = machine_levels("crafting")
LEVELS.inserters = {{config.entities.fast_inserter}, {config.entities.bulk_inserter}}
LEVELS.poles = {{config.entities.poles[2]}}
LEVELS.lamp = {{config.entities.lamp}}
LEVELS.panel = {{config.entities.panel}}
LEVELS.beacon = {{config.entities.beacon}}
LEVELS.chests = {}
for index, chest in ipairs(config.entities.chests) do
  LEVELS.chests[index] = {chest}
end
LEVELS.modules = {{}, {}, {}} -- the tier of each kind, filled below
for _, kind in ipairs({"speed", "efficiency", "productivity"}) do
  for tier, name in ipairs(config.modules[kind]) do
    table.insert(LEVELS.modules[tier], name)
  end
end

-- The recipes the generator treats on their own (the owner has a plan for them apart from the tiers): each is on or off.
LEVELS.kovarex = {{"kovarex-enrichment-process"}}
LEVELS.advanced_oil = {{"advanced-oil-processing"}}
LEVELS.liquefaction = {{"coal-liquefaction"}}

-- The most each dimension reaches, which a state that leaves it out gets.
---@type table<string, integer>
local TOP = {}
for dimension, levels in pairs(LEVELS) do
  TOP[dimension] = #levels
end

-- A state by name: the level of each dimension that it turns down, and the research bonus of the inserters when it sets one (a number each for
-- the plain and the bulk inserters; the best research when it leaves it out). `no_productivity` leaves the productivity modules out.
---@class bpgen.TestUnlock
---@field levels table<string, integer>
---@field bonus? {plain: integer, bulk: integer}
---@field no_productivity? boolean

-- The states a force can be in that the cover tries (see .agents/verification.md): `a` to `o` are combinations of the tiers of belts, furnaces,
-- assemblers, inserters, modules and the beacon, `start` is the early game with the original design, and `everything` has all of it.
---@type table<string, bpgen.TestUnlock>
unlock.STATES = {
  -- The original design: no splitter, so the player brings a belt for each chain.
  start = {levels = {belts = 0, furnaces = 0, assemblers = 0, inserters = 0, poles = 0, lamp = 0, panel = 0, modules = 0, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 0}},
  -- `a`: the basic belts, the stone furnace, the assembling machine 1.
  a = {levels = {belts = 1, furnaces = 0, assemblers = 0, inserters = 0, poles = 0, lamp = 0, panel = 0, modules = 0, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 0}},
  -- `b`: the fast belts, the steel furnace, the assembling machine 2, the bulk inserter.
  b = {levels = {belts = 2, furnaces = 1, assemblers = 1, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 0, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  c = {levels = {belts = 2, furnaces = 1, assemblers = 1, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 1, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  -- `d`: `b` with the electric furnace; `e` adds the modules; `f` leaves out the productivity module.
  d = {levels = {belts = 2, furnaces = 2, assemblers = 1, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 0, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  e = {levels = {belts = 2, furnaces = 2, assemblers = 1, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 1, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  f = {levels = {belts = 2, furnaces = 2, assemblers = 1, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 1, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}, no_productivity = true},
  -- `g` and `h`: `b` and `c` with the Kovarex process.
  g = {levels = {belts = 2, furnaces = 1, assemblers = 1, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 0, beacon = 0, chests = 0, kovarex = 1,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  h = {levels = {belts = 2, furnaces = 1, assemblers = 1, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 1, beacon = 0, chests = 0, kovarex = 1,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  -- `i`, `j`, `k`: `b`, `c` and `e` with the assembling machine 3.
  i = {levels = {belts = 2, furnaces = 1, assemblers = 2, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 0, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  j = {levels = {belts = 2, furnaces = 1, assemblers = 2, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 1, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  k = {levels = {belts = 2, furnaces = 2, assemblers = 2, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 1, beacon = 0, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  -- `l` to `o`: the beacon and the three tiers of the modules, with the assembling machine 2 (`l`), 3 (`m`), 3 and the electric furnace (`n`) and
  -- `l` with the Kovarex process (`o`).
  l = {levels = {belts = 2, furnaces = 1, assemblers = 1, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 3, beacon = 1, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  m = {levels = {belts = 2, furnaces = 1, assemblers = 2, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 3, beacon = 1, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  n = {levels = {belts = 2, furnaces = 2, assemblers = 2, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 3, beacon = 1, chests = 0, kovarex = 0,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  o = {levels = {belts = 2, furnaces = 1, assemblers = 1, inserters = 2, poles = 0, lamp = 0, panel = 0, modules = 3, beacon = 1, chests = 0, kovarex = 1,
    advanced_oil = 0, liquefaction = 0}, bonus = {plain = 0, bulk = 4}},
  -- Everything researched: the best of every dimension.
  everything = {levels = {}},
}

-- The level of every dimension in a state, a dimension the state leaves out being at its best, as words for a case ("belts 2").
---@param state bpgen.TestUnlock
---@return string[]
function unlock.describe(state)
  local words = {}
  for dimension in pairs(LEVELS) do
    words[#words + 1] = string.format("%s %d", dimension, state.levels[dimension] or TOP[dimension])
  end
  if state.no_productivity then
    words[#words + 1] = "no productivity"
  end
  if state.bonus then
    words[#words + 1] = string.format("bonus %d %d", state.bonus.plain, state.bonus.bulk)
  end
  table.sort(words)
  return words
end

-- Puts a force in a state: everything researched, then the recipes of the tier above each level of the state switched off, and the bonuses set.
---@param force LuaForce
---@param state bpgen.TestUnlock
function unlock.apply(force, state)
  force.reset()
  force.research_all_technologies()
  for dimension, levels in pairs(LEVELS) do
    local level = state.levels[dimension] or TOP[dimension]
    for above = level + 1, #levels do
      for _, name in ipairs(levels[above]) do
        force.recipes[name].enabled = false
      end
    end
  end
  if state.no_productivity then
    for _, name in ipairs(config.modules.productivity) do
      force.recipes[name].enabled = false
    end
  end
  if state.bonus then
    force.inserter_stack_size_bonus = state.bonus.plain
    force.bulk_inserter_capacity_bonus = state.bonus.bulk
  end
end

return unlock
