-- scripts/layout/oil/cracking/plants.lua
-- Where the chemical plants of the oil layouts of scripts/layout/oil/cracking.lua stand (the crackings, and the consumer's plants), and their beacons: the plants
-- (3 x 3, facing west, every second one mirrored) stand one under the other from the first row, in pairs, and when they have beacons the rows after
-- each pair hold one, which reaches the two plants beside it and no other. The rows of their pipe connections follow from where they stand, so the pipes
-- that run along them stretch over the rows of a beacon and are otherwise as they are without. The pole in the column beside the plants, in the middle
-- of the rows of each pair, falls in the middle of the rows of the beacon, which it powers with the plants. Pure, like scripts/layout.lua.

local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")

local cracking_plants = {}

-- The size of a plant and the first row of the first one.
cracking_plants.SIZE, cracking_plants.TOP = 3, 2
local SIZE, TOP = cracking_plants.SIZE, cracking_plants.TOP

-- The rows between the two plants of each pair: a beacon's, when the plants have beacons.
---@param machines bpgen.CrackingMachines
---@return integer
function cracking_plants.gap(machines)
  return machines.beacon and constants.BEACON_SIZE or 0
end

-- The first row of the plant `index`, with `gap` rows after each pair of them.
---@param index integer  from 0
---@param gap integer
---@return integer
function cracking_plants.top(index, gap)
  return TOP + index * SIZE + math.floor((index + 1) / 2) * gap
end

-- The rows of a plant's connections of what it takes: the water and the fluid it cracks.
---@param index integer  from 0
---@param gap integer
---@return integer water
---@return integer oil
function cracking_plants.rows(index, gap)
  local top = cracking_plants.top(index, gap)
  if index % 2 == 1 then
    return top, top + SIZE - 1
  end
  return top + SIZE - 1, top
end

-- The last row of a column of plants.
---@param machines bpgen.CrackingMachines
---@return integer
function cracking_plants.last_row(machines)
  return cracking_plants.top(machines.count - 1, cracking_plants.gap(machines)) + SIZE - 1
end

-- A pole for each pair of plants of a column, in the column given, in the middle of their rows (the middle of the rows of a beacon between them, when they
-- have one), moved up to the last row of a plant that is alone at the end. The poles are added to the ones to wire.
---@param draw bpgen.CrackingDraw
---@param column integer
---@param machines bpgen.CrackingMachines
function cracking_plants.add_poles(draw, column, machines)
  local gap, last = cracking_plants.gap(machines), cracking_plants.last_row(machines)
  for index = 0, math.ceil(machines.count / 2) - 1 do
    local row = math.min(cracking_plants.top(2 * index, gap) + 4, last)
    draw.poles[#draw.poles + 1] = entity_list.append(draw.entities, {name = draw.build.pole, position = grid.position(column, row)})
  end
end

-- A beacon in the rows after each pair of plants, in the columns of the plants.
---@param draw bpgen.CrackingDraw
---@param machines bpgen.CrackingMachines
---@param column integer  the first column of the plants
function cracking_plants.add_beacons(draw, machines, column)
  local beacon, size = machines.beacon, constants.BEACON_SIZE
  if not beacon then
    return
  end
  for pair = 0, math.floor(machines.count / 2) - 1 do
    entity_list.append(draw.entities, {
      name = beacon.name, items = beacon.modules, position = grid.position(column, cracking_plants.top(2 * pair, size) + SIZE, size, size),
    })
  end
end

return cracking_plants
