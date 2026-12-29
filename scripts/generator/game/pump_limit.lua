-- scripts/generator/game/pump_limit.lua
-- The most a blueprint makes with the fluids that its pumps bring in: each fluid the player brings comes in through one pump, so a
-- blueprint takes no more of it a minute than a pump moves. One rule for every kind of job: it is planned at a rate, and what it
-- then takes of each fluid is held against the pump. A fluid that machines of the blueprint make passes through no such pump, and is
-- not among what the blueprint takes. Part of the generator (scripts/generator.lua).

local constants = require("scripts.core.constants")
local dispatch = require("scripts.generator.dispatch")
local job_reader = require("scripts.generator.job_reader")

local pump_limit = {}

local TICKS_PER_MINUTE = 60 * 60

-- A rate is searched for in steps of this part of one, which is what a most is shown to (see `messages.max_rate`).
local STEPS_PER_UNIT = 100

-- What the pump of the blueprint moves a minute.
---@param job bpgen.Job
---@return number
local function pump_flow(job)
  local pump = prototypes.entity[job.names.pump]
  local speed = pump and pump.get_pumping_speed()
  return assert(speed, "generator: the game does not give the pumping speed of " .. job.names.pump) * TICKS_PER_MINUTE
end

-- Whether the blueprint of the job takes more of some fluid at the rate than its pump moves.
---@param job bpgen.Job
---@param rate_per_minute number
---@return boolean
local function takes_too_much(job, rate_per_minute)
  for _, raw in ipairs(dispatch.raws_of(job_reader.part_of(job, {rate_per_minute = rate_per_minute}))) do
    if prototypes.fluid[raw.name] and raw.amount > pump_flow(job) + constants.EPSILON then
      return true
    end
  end
  return false
end

-- The most a blueprint of the job makes a minute when a pump holds it below the most it makes otherwise; nil when no pump does, and
-- when the job has no most at all.
---@param job bpgen.Job
---@return number|nil
function pump_limit.below_most(job)
  local most = dispatch.max_rate_of(job)
  if not most or not takes_too_much(job, most) then
    return nil
  end
  local fits, over = 0, math.ceil(most * STEPS_PER_UNIT) -- in steps: no rate takes nothing, and the most is too much
  while over - fits > 1 do
    local middle = math.floor((fits + over) / 2)
    if takes_too_much(job, middle / STEPS_PER_UNIT) then
      over = middle
    else
      fits = middle
    end
  end
  return fits / STEPS_PER_UNIT
end

return pump_limit
