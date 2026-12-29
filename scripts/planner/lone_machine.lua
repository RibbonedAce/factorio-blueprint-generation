-- scripts/planner/lone_machine.lua
-- A stage that one machine is enough for, which may need fewer speed modules than it has slots: the machine is worked out again at the slower
-- speed. The same work gives the stage at any other speed (`lone_machine.context_at`). Part of the planner (scripts/planner.lua).

local inserter_flow = require("scripts.planner.belts.inserter_flow")
local belt_lanes = require("scripts.planner.belts.belt_lanes")
local modules = require("scripts.planner.modules")

local lone_machine = {}

-- The context of a stage with its machines at `speed`, worked out on the belts chosen for the full speed: a slower speed for a lone machine
-- with fewer speed modules, a faster one for the machines a beacon reaches (scripts/planner/beacons.lua).
---@param stage bpgen.StageContext
---@param speed number
---@return bpgen.StageContext
function lone_machine.context_at(stage, speed)
  ---@type table<string, any>
  local changed = {}
  for key, value in pairs(stage) do
    changed[key] = value
  end
  changed.request = modules.at_speed(stage.request, "machine_speed", speed)
  changed.per_machine = assert(inserter_flow.rates_per_machine(changed.request, stage.belts), "planner: a machine of another speed has too few slots for the belts the first one takes from")
  changed.machines_worth = belt_lanes.machines_per_belt(changed --[[@as bpgen.StageContext]])
  return changed --[[@as bpgen.StageContext]]
end

-- Gives a stage that one machine with fewer speed modules than it has slots is enough for (see `modules.fewest_for_one`)
-- that machine: the context is worked out again at its speed. Gives how many speed modules it takes, nil when as many as it
-- has slots.
---@param stage bpgen.StageContext
---@param wanted number  of its product, a minute
---@return integer|nil
function lone_machine.slow(stage, wanted)
  local function made_alone(speed)
    local slower = lone_machine.context_at(stage, speed)
    return belt_lanes.working(slower, 1) * slower.per_machine.output
  end
  local count, speed = modules.fewest_for_one(stage.request.slower_speeds, made_alone, wanted)
  if count then
    local slower = lone_machine.context_at(stage, speed --[[@as number]])
    stage.request, stage.per_machine, stage.machines_worth = slower.request, slower.per_machine, slower.machines_worth
  end
  return count
end

return lone_machine
