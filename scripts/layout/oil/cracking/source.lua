-- scripts/layout/oil/cracking/source.lua
-- Where the refineries of the oil layouts of scripts/layout/oil/cracking.lua stand, and their beacons: the refineries (5 x 5, facing east) stand one under the other
-- from the first row, in pairs, and when they have beacons the rows after each pair hold one (a beacon between the two refineries of a pair reaches
-- both of them and no other, as in every column of machines). The rows of their pipe connections follow from where they stand, so the pipes that
-- run along them stretch over the rows of a beacon and are otherwise as they are without. Pure, like scripts/layout.lua.

local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")

local cracking_source = {}

-- The size of a refinery and the first row of the first one.
cracking_source.SIZE, cracking_source.TOP = 5, 3
local SIZE, TOP = cracking_source.SIZE, cracking_source.TOP

-- The rows between the two refineries of each pair: a beacon's, when the refineries have beacons.
---@param build bpgen.CrackingBuild
---@return integer
function cracking_source.gap(build)
  return build.source.beacon and constants.BEACON_SIZE or 0
end

-- The first row of the refinery `index`, with `gap` rows after each pair of them.
---@param index integer  from 0
---@param gap integer
---@return integer
function cracking_source.top(index, gap)
  return TOP + index * SIZE + math.floor((index + 1) / 2) * gap
end

-- The rows of a refinery's connections, from the top of the blueprint: refineries are mirrored in turn from the second.
---@param index integer  from 0
---@param gap integer
---@return {water: integer, crude: integer, heavy: integer, light: integer, gas: integer}
local function rows_of(index, gap)
  local top, mirrored = cracking_source.top(index, gap), index % 2 == 1
  local function at(plain, flipped)
    return top + (mirrored and flipped or plain)
  end
  return {water = at(1, 3), crude = at(3, 1), heavy = at(0, 4), light = at(2, 2), gas = at(4, 0)}
end

-- Each kind of connection of the refineries, by its name, as a list of rows from the top.
---@param count integer
---@param gap integer
---@return table<string, integer[]>
function cracking_source.connections(count, gap)
  ---@type table<string, integer[]>
  local found = {water = {}, crude = {}, heavy = {}, light = {}, gas = {}}
  for index = 0, count - 1 do
    for name, row in pairs(rows_of(index, gap)) do
      found[name][index + 1] = row
    end
  end
  return found
end

-- The last row of the refineries.
---@param build bpgen.CrackingBuild
---@return integer
function cracking_source.last_row(build)
  return cracking_source.top(build.source.count - 1, cracking_source.gap(build)) + SIZE - 1
end

-- A beacon in the rows after each pair of refineries, at the east side of their columns, and a pole in the column before it that powers it (the
-- poles beside the refineries do not reach so far) and is wired to the poles of the pair. The poles are added to the ones to wire.
---@param draw bpgen.CrackingDraw
function cracking_source.add_beacons(draw)
  local beacon, size = draw.build.source.beacon, constants.BEACON_SIZE
  if not beacon then
    return
  end
  for pair = 0, math.floor(draw.build.source.count / 2) - 1 do
    local first = cracking_source.top(2 * pair, size) + SIZE
    entity_list.append(draw.entities, {
      name = beacon.name, items = beacon.modules, position = grid.position(draw.cols.source + SIZE - size, first, size, size),
    })
    draw.poles[#draw.poles + 1] = entity_list.append(draw.entities, {
      name = draw.build.pole, position = grid.position(draw.cols.source + SIZE - size - 1, first + 1),
    })
  end
end

return cracking_source
