-- scripts/layout/split_belts.lua
-- The output side of a column of machines whose product leaves on two belts (`bpgen.Shape.output_split`), after the owner's hand-built
-- blueprint (.agents/prototypes/lanes-3x3-6in-4out.txt): the rows of its output inserters and poles, and the tiles of its two belts, which
-- take the two columns of one winding belt. Pure, like scripts/layout/output_side.lua.
--
-- The machines go in pairs from the top, and the pairs go to the two belts in turn. The inserters of a pair stand together in its middle,
-- those of the first machine in its bottom rows and those of the second in its top rows, so that the top row of each pair is free for a
-- pole. The belt that takes a pair comes down the inner column (beside the inserters), where the first machine drops on it, straight or
-- on its curve east (one lane), and goes on in the outer column, which the stubs of the second machine side-load (the other lane). The
-- other belt passes under it: the belts swap between one pair and the next by underground belts, one down the inner column while the
-- other comes up in the outer one. Four machines of two inserters each (`}`), with their poles (`+`), the two columns of the belts, and
-- `n` and `u` the entrance and the exit of an underground belt that goes south:
--
--   + v .     row 0: the pole of the first pair
--   } v .     row 1: the first machine's first inserter drops on the far lane
--   } > v     row 2: its second on the curve; the belt goes on in the outer column
--   } > v     row 3: the second machine's inserters drop on stubs, which side-load it
--   } > v     row 4
--   . v <     row 5: the first belt is back in the inner column
--   + n .     row 6: it goes under ...
--   } v <     row 7: ... the second belt, which starts here and turns into the inner column
--   } > v     row 8
--   } > v     row 9
--   } > v     row 10
--   + u v     row 11: the first belt comes up, and both go on down
--
-- From the third pair on, the second belt passes under a pair of the first in the same way, its entrance in row 1 of the pair and its
-- exit in row 0 of the next.
--
-- A column with beacons has one between one pair and the next (`bpgen.MachineColumn.between_pairs`), where the two belts run straight down, the
-- exit of the second belt in the first row of the beacon, and the pairs are drawn as they are. A beacon so reaches the second machine of a pair
-- and the first of the next.

local constants = require("scripts.core.constants")
local output_side = require("scripts.layout.output_side")

local split_belts = {}

local east, south, west = defines.direction.east, defines.direction.south, defines.direction.west

-- The rows of a pair of machines: the belts and the inserters are drawn for machines of 3 x 3.
local PAIR_ROWS = 2 * constants.WINDING_MACHINE_SIZE

split_belts.UNDERGROUND_REACH = 5 -- an entrance and its exit stand this many rows apart
split_belts.POLE_REACH = 3 -- the rows above and below itself that a pole has to power

-- The tile row of the first of `count` output inserters of machine `index` (from 0): in the bottom rows of the first machine of a pair,
-- in the top rows of the second.
---@param column bpgen.MachineColumn
---@param index integer
---@param count integer
---@return integer
function split_belts.inserter_top(column, index, count)
  local top = output_side.machine_top(column, index)
  if index % 2 == 0 then
    return top + column.size - count
  end
  return top
end

-- The rows of the poles beside the output inserters, by the number of the machine that gets one (see `output_side.pole_plan`): one
-- in the free row at the top of each pair. A pole that reaches three rows powers the pair from there, but for the second inserter of its
-- second machine, which the pole of the next pair reaches; the last pair has a second pole in its bottom row for that one.
---@param column bpgen.MachineColumn
---@param count integer  output inserters on each machine
---@return table<integer, integer>
function split_belts.pole_plan(column, count)
  local plan = {}
  for index = 0, column.count - 1, 2 do
    plan[index] = output_side.machine_top(column, index)
  end
  if count == 2 and column.count % 2 == 0 then
    plan[column.count - 1] = output_side.machine_top(column, column.count - 1) + column.size - 1
  end
  return plan
end

-- One pair of machines while its tiles are drawn.
---@class bpgen.SplitPair
---@field tiles bpgen.BeltTile[]  of all the pairs
---@field inner integer  the tile column beside the inserters
---@field outer integer  the tile column beside that
---@field number integer  of the pair, from 0
---@field top integer  the tile row of its top
---@field gap? integer  the rows of a beacon between one pair and the next, when the column has beacons
---@field drops table<integer, boolean>  the tile rows of the output inserters

-- The tile row of the top of pair number `number` (from 0).
---@param column bpgen.MachineColumn
---@param number integer
---@return integer
local function pair_top(column, number)
  return output_side.machine_top(column, 2 * number)
end

-- Adds a tile, `row` rows from the top of the pair.
---@param pair bpgen.SplitPair
---@param column integer
---@param row integer
---@param direction defines.direction
---@param kind? "input"|"output"
local function add(pair, column, row, direction, kind)
  pair.tiles[#pair.tiles + 1] = {column = column, row = pair.top + row, direction = direction, kind = kind}
end

-- The rows 2 to 4 of a pair: the belt that takes it turns out of the inner column and goes down the outer one, past the stubs that the
-- inserters of the second machine drop on.
---@param pair bpgen.SplitPair
local function add_outer_run(pair)
  add(pair, pair.inner, 2, east)
  add(pair, pair.outer, 2, south)
  for row = 3, 4 do
    if pair.drops[pair.top + row] then
      add(pair, pair.inner, row, east)
    end
    add(pair, pair.outer, row, south)
  end
end

-- A pair that the first belt takes: it comes down the inner column and turns back into it in row 5. The second belt, once it has
-- started, goes under in the outer column.
---@param pair bpgen.SplitPair
local function add_first_belt_pair(pair)
  add(pair, pair.inner, 0, south)
  add(pair, pair.inner, 1, south)
  if pair.number > 0 then
    add(pair, pair.outer, 0, south)
    add(pair, pair.outer, 1, south, "input")
  end
  add_outer_run(pair)
  add(pair, pair.inner, 5, south)
  add(pair, pair.outer, 5, west)
end

-- A pair that the second belt takes: the first goes under in the inner column, from row 0 to row 5, and the second comes up in the outer
-- column (but in the second pair, where it starts), turns into the inner one, and stays in the outer column after its run. Under a beacon
-- before the pair it came up already, in the first row of the beacon (see `add_beacon_rows`).
---@param pair bpgen.SplitPair
local function add_second_belt_pair(pair)
  add(pair, pair.inner, 0, south, "input")
  if pair.number > 1 then
    add(pair, pair.outer, 0, south, not pair.gap and "output" or nil)
  end
  add(pair, pair.inner, 1, south)
  add(pair, pair.outer, 1, west)
  add_outer_run(pair)
  add(pair, pair.inner, 5, south, "output")
  add(pair, pair.outer, 5, south)
end

-- The rows of a beacon between a pair and the next: the belts run straight down, the first in the inner column and the second, once it has
-- started, in the outer one, where it comes up out of its underground belt in the first row when the pair before went over it.
---@param pair bpgen.SplitPair
local function add_beacon_rows(pair)
  local first_belt = pair.number % 2 == 0
  local gap = assert(pair.gap, "split_belts: a pair with a beacon after it has the rows of the beacon")
  for row = PAIR_ROWS, PAIR_ROWS + gap - 1 do
    add(pair, pair.inner, row, south)
    if pair.number > 0 then
      add(pair, pair.outer, row, south, (first_belt and row == PAIR_ROWS) and "output" or nil)
    end
  end
end

-- The number of the last pair.
---@param column bpgen.MachineColumn
---@return integer
local function last_pair(column)
  return math.ceil(column.count / 2) - 1
end

-- Whether the second belt still has to come up a row below the last pair: it went under a last pair that the first belt takes.
---@param column bpgen.MachineColumn
---@return boolean
local function ends_a_row_down(column)
  local last = last_pair(column)
  return last % 2 == 0 and last > 0
end

-- One past the last row of the belts, which reach past the machines: the rows of the last pair are drawn whole, and the second belt
-- may come up one further down.
---@param column bpgen.MachineColumn
---@return integer
function split_belts.end_row(column)
  return pair_top(column, last_pair(column)) + PAIR_ROWS + (ends_a_row_down(column) and 1 or 0)
end

-- The tile rows that have an output inserter.
---@param column bpgen.MachineColumn
---@param count integer
---@return table<integer, boolean>
local function drop_rows(column, count)
  local drops = {}
  for index = 0, column.count - 1 do
    local first = split_belts.inserter_top(column, index, count)
    for row = first, first + count - 1 do
      drops[row] = true
    end
  end
  return drops
end

-- The tiles of the two belts of a column of machines with `count` output inserters each, in the inner column (beside the inserters) and
-- the outer one, as belts that run south. Both leave at the bottom of the column, side by side.
---@param column bpgen.MachineColumn
---@param count integer
---@param inner integer  tile column
---@param outer integer  tile column
---@return bpgen.BeltTile[]
function split_belts.tiles(column, count, inner, outer)
  local tiles, drops, last = {}, drop_rows(column, count), last_pair(column)
  for number = 0, last do
    local draw = number % 2 == 0 and add_first_belt_pair or add_second_belt_pair
    local pair = {tiles = tiles, inner = inner, outer = outer, number = number, top = pair_top(column, number), gap = column.pair_gap, drops = drops}
    draw(pair)
    if pair.gap and number < last then
      add_beacon_rows(pair)
    end
  end
  if ends_a_row_down(column) then
    local below = {tiles = tiles, inner = inner, outer = outer, number = last + 1, top = pair_top(column, last) + PAIR_ROWS, drops = drops}
    add(below, inner, 0, south)
    add(below, outer, 0, south, "output")
  end
  return tiles
end

return split_belts
