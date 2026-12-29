-- scripts/planner/fluids/fluid_shared.lua
-- What the machines of the recipes with fluids share: the speed modules of machines that one of them is enough for, and the output
-- inserters of plants with what their belt takes from them. Part of the planner (scripts/planner.lua).

local throughput = require("scripts.planner.throughput")
local modules = require("scripts.planner.modules")

local fluid_shared = {}

-- Gives machines that one with fewer speed modules than it has slots is enough for (see `modules.fewest_for_one`) that one's
-- speed: the request at it and how many speed modules it takes, or the request as it is and nil for every slot.
---@generic T: table
---@param request T
---@param speed_field string  the field of the request with the speed of these machines
---@param slower_speeds number[]|nil  their speeds with fewer speed modules
---@param makes fun(request: T): number  what one of them makes a minute, in a request
---@param wanted number  a minute
---@return T
---@return integer|nil speed_modules
function fluid_shared.slow_lone_machine(request, speed_field, slower_speeds, makes, wanted)
  local count, speed = modules.fewest_for_one(slower_speeds, function(speed) return makes(modules.at_speed(request, speed_field, speed)) end, wanted)
  if not count then
    return request, nil
  end
  return modules.at_speed(request, speed_field, speed --[[@as number]]), count
end

-- How many output inserters a machine of a plant gets: as many as it takes to move what it makes at full speed, at most the
-- `output_inserters_max` the request allows (the two that a winding output belt serves, for a 3 x 3 machine; one when the request says
-- nothing). Two of them fill a lane each, so the belt carries two lanes of the product.
---@param machine_items_per_minute number  what the machine makes at full speed
---@param inserter_items_per_minute number
---@param most integer|nil
---@return integer
function fluid_shared.output_inserter_count(machine_items_per_minute, inserter_items_per_minute, most)
  return math.min(most or 1, throughput.inserters_needed(machine_items_per_minute, inserter_items_per_minute))
end

-- Whether the output belt of plants winds: with two inserters for each, or with one when the request allows winding and the plants go in
-- twos, which needs two of them (see `throughput.winding_kind`).
---@param inserters integer  for each plant
---@param most integer|nil  `output_inserters_max` of the request
---@param plants integer
---@return boolean
function fluid_shared.output_winds(inserters, most, plants)
  local kind = throughput.winding_kind(inserters, most == 2)
  return kind == "double" or (kind == "paired" and plants >= 2)
end

-- How many plants' worth of product `plants` plants put on their belt, when one lane takes `one_lane` plants' worth: all that they make,
-- but on the paired winding belt, whose lanes each take no more than they carry (see `throughput.belt_carried`).
---@param plants integer
---@param one_lane number
---@param winding "double"|"paired"|nil
---@return number
function fluid_shared.plants_carried(plants, one_lane, winding)
  if winding == "paired" then
    return throughput.belt_carried(plants, one_lane, winding)
  end
  return plants
end

-- The fewest plants for `load` plants' worth of work: whole plants, and one more where the paired winding belt needs it to take the
-- work from them (see `throughput.machines_for`).
---@param load number
---@param one_lane number
---@param winding "double"|"paired"|nil
---@return integer
function fluid_shared.plants_needed(load, one_lane, winding)
  if winding == "paired" then
    return throughput.machines_for(load, one_lane, winding)
  end
  return throughput.whole_machines(load)
end

-- How many plants' worth of work `count` plants do when a beacon stands between the two plants of each pair: all of them but the last of an odd number,
-- which has no beacon and does `plain_share` of what the others do.
---@param count integer
---@param plain_share number
---@return number
function fluid_shared.plants_able(count, plain_share)
  return count % 2 == 1 and count - (1 - plain_share) or count
end

return fluid_shared
