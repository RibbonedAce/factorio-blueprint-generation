-- scripts/planner/modules.lua
-- The modules of the machines of a step: how few speed modules a machine that stands alone can do with, and what every
-- machine of the step asks for. Part of the planner (scripts/planner.lua).
--
-- The rules are the owner's (2026-11-29). A step that takes productivity modules gets them in every slot. Any other takes
-- speed modules in every slot, except when one machine is enough: that machine takes as few speed modules as meet the
-- rate, and efficiency modules in the slots left. A step whose policy of the modules ranks energy or pollution before speed (the player's choice, see
-- scripts/core/options.lua) takes efficiency modules in every slot.

local constants = require("scripts.core.constants")

local modules = {}

local EPSILON = constants.EPSILON

---@class bpgen.StepModules  the modules the machines of a step may take: `productivity` when they take it (and then no others), else what they may take of speed and efficiency
---@field slots integer  how many modules a machine holds
---@field productivity? string  the name of the module
---@field speed? string
---@field efficiency? string
---@field efficiency_only? boolean  the machines take efficiency modules in every slot and no other (a policy of the modules that ranks energy or pollution before speed)

---@class bpgen.FilledModules  so many modules of one name in a machine
---@field name string
---@field count integer

-- The fewest speed modules with which a lone machine makes `wanted` a minute, and its speed with them. `slower_speeds` are
-- its speeds with fewer speed modules than it has slots, from none up, and `makes` says what it makes a minute at a speed.
-- Nil when only a full set is enough (also for a rate that takes several machines), and for a step without speed modules.
---@param slower_speeds number[]|nil
---@param makes fun(speed: number): number
---@param wanted number
---@return integer|nil count
---@return number|nil speed
function modules.fewest_for_one(slower_speeds, makes, wanted)
  for index, speed in ipairs(slower_speeds or {}) do
    if makes(speed) >= wanted - EPSILON then
      return index - 1, speed
    end
  end
  return nil
end

-- A copy of a request of the planner with the speed in its field `speed_field` changed to `speed`.
---@generic T: table
---@param request T
---@param speed_field string
---@param speed number|nil  nil for a request that has none of that speed (no beacon)
---@return T
function modules.at_speed(request, speed_field, speed)
  local copy = {}
  for key, value in pairs(request) do
    copy[key] = value
  end
  copy[speed_field] = speed
  return copy
end

-- Adds `count` modules of `name` to a list, none when there is no name or the count is none.
---@param filled bpgen.FilledModules[]
---@param name string|false|nil
---@param count integer
local function add(filled, name, count)
  if name and count > 0 then
    filled[#filled + 1] = {name = name, count = count}
  end
end

-- The speed modules each machine of a step takes that takes no productivity modules.
---@param step bpgen.StepModules
---@param machines integer
---@param speed_modules integer|nil  of a lone machine (see `fewest_for_one`), nil for as many as it holds
---@return integer
local function speed_count(step, machines, speed_modules)
  if not step.speed then
    return 0
  end
  return machines == 1 and speed_modules or step.slots
end

-- What every machine of a step asks for, nil when nothing. `speed_modules` is how many speed modules a lone machine takes
-- (see `fewest_for_one`), nil for as many as it holds; the machines of a step with several always take as many as they hold.
---@param step bpgen.StepModules|nil
---@param machines integer
---@param speed_modules integer|nil
---@return bpgen.FilledModules[]|nil
function modules.fill(step, machines, speed_modules)
  if not step then
    return nil
  end
  if step.productivity or step.efficiency_only then
    return {{name = assert(step.productivity or step.efficiency, "planner: a step of one kind of module has the module"), count = step.slots}}
  end
  local filled = {}
  local speed = speed_count(step, machines, speed_modules)
  add(filled, step.speed, speed)
  add(filled, machines == 1 and step.efficiency, step.slots - speed) -- only a lone machine takes efficiency modules
  return filled[1] and filled or nil
end

return modules
