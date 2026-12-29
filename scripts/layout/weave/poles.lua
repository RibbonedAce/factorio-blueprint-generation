-- scripts/layout/weave/poles.lua
-- Where the poles of a column of woven input belts stand (scripts/layout/weave.lua): in the tiles beside the belts that the pattern leaves free, each
-- reaching the inserters it powers and within a wire of the pole before it. Pure, like scripts/layout/weave.lua, whose `weave.pole_rows` this is.

local weave_poles = {}

-- The last of the free tiles that reaches `row` (a pole powers the rows `reach` away from it either way) and lies no further
-- down than `lowest`, or nil.
---@param free_taps integer[]  ascending
---@param row integer
---@param reach integer
---@param lowest number
---@return integer|nil
local function last_free_tile(free_taps, row, reach, lowest)
  local best
  for _, free in ipairs(free_taps) do
    if free >= row - reach and free <= math.min(row + reach, lowest) then
      best = free
    end
  end
  return best
end

---@param row integer
---@param reach integer
---@param longest_wire number|nil
---@return string
local function unreached_message(row, reach, longest_wire)
  local near = longest_wire and (" within " .. longest_wire .. " tiles of the pole before it") or ""
  return "weave: no free tile beside the belts reaches the inserter in row " .. row .. near .. ": the pole reaches " .. reach .. " rows"
end

-- The last of the free tiles after `from` and no further down than `upto`, or nil.
---@param free_taps integer[]  ascending
---@param from number
---@param upto number
---@return integer|nil
local function bridge_tile(free_taps, from, upto)
  local best
  for _, free in ipairs(free_taps) do
    if free > from and free <= upto then
      best = free
    end
  end
  return best
end

-- The row of the pole after the one in the row `before` (nil for the first), for the inserter in `row`: the last free tile that reaches
-- it within the wire of that pole. With `bridges`, when there is none, the last free tile within the wire that is not past the inserter
-- (none that reaches it is within the wire, so those are further up): a pole that only bridges the wire, and leaves the inserter to the pole
-- after it. A tile past the inserter is not one: it would count as powering an inserter it does not reach.
---@param plan {free_taps: integer[]}
---@param row integer
---@param reach integer
---@param before integer|nil
---@param longest_wire number|nil
---@param bridges boolean|nil
---@return integer
local function next_pole(plan, row, reach, before, longest_wire, bridges)
  local lowest = (before and longest_wire) and before + longest_wire or math.huge
  local best = last_free_tile(plan.free_taps, row, reach, lowest)
  if not best and bridges and before then
    best = bridge_tile(plan.free_taps, before, math.min(lowest, row))
  end
  assert(best, unreached_message(row, reach, longest_wire))
  return best
end

-- The rows of the poles that power every inserter, in the free tiles of the column of the poles: from the first row that no
-- pole powers, the last free tile that reaches it, so as few as will do. A pole powers the rows `reach` away from it either way
-- (the inserters are at most two tiles from that column, which both poles reach). When the inserters stand far apart, the
-- last free tile may be further from the pole before it than a wire reaches, so `longest_wire` keeps it nearer (the poles stand
-- in one column: the rows between two are the tiles). When no tile that reaches an inserter is within the wire of the pole before it,
-- the plan is refused, unless `bridges` lets poles stand between that only bridge the wire (see `next_pole`).
---@param plan {inserters: {row: integer}[], free_taps: integer[]}  a `bpgen.WeavePlan`, or any plan that says these two
---@param reach integer  how many rows each way a pole powers (see `layout.pole_reach`)
---@param longest_wire? number  the longest wire a pole holds, in tiles; no limit when nil (see `bpgen.SharedNames.pole_wire_distance`)
---@param bridges? boolean
---@return integer[] rows  ascending
function weave_poles.pole_rows(plan, reach, longest_wire, bridges)
  local rows, powered_to = {}, -math.huge
  for _, inserter in ipairs(plan.inserters) do
    while inserter.row > powered_to do
      rows[#rows + 1] = next_pole(plan, inserter.row, reach, rows[#rows], longest_wire, bridges)
      powered_to = rows[#rows] + reach
    end
  end
  return rows
end

-- The poles of a column of machines bigger than the pattern (the rocket silo's 9 rows), which has no output side to power its machines from: they stand
-- in the column of the inserters (`column`), in the tiles no inserter takes, where they reach the inserters, the machines beside them, the beacons and
-- the top row of the column, so that the poles of the column before it are within a wire of one. The plan then says what the poles must reach
-- (`powered`, from the top) and where they may stand (`free_taps`), which `weave_poles.pole_rows` takes, with bridges, for the rows of the poles.
---@param plan bpgen.WeavePlan  with its `inserters` and `row_count`
---@param gaps integer[]  the first row of each gap, where a beacon stands
---@param gap integer|nil  the rows of a gap; nil when the column has no gaps
---@param column integer  the tile column of the inserters, from the inner column
function weave_poles.beside_machines(plan, gaps, gap, column)
  local taken, powered = {}, {}
  for _, inserter in ipairs(plan.inserters) do
    taken[inserter.row] = true
    powered[#powered + 1] = inserter
  end
  for _, first in ipairs(gaps) do
    powered[#powered + 1] = {row = first + math.floor(assert(gap, "weave: a gap that has a beacon has rows") / 2), belt = "a"}
  end
  powered[#powered + 1] = {row = plan.row_count - 1, belt = "a"}
  table.sort(powered, function(first, second) return first.row < second.row end)
  local free = {}
  for row = 0, plan.row_count - 1 do
    if not taken[row] then
      free[#free + 1] = row
    end
  end
  plan.pole_column, plan.free_taps, plan.powered = column, free, powered
end

return weave_poles
