-- scripts/layout/weave/gap.lua
-- The fourth belt of the woven input belts, belt d: for a step that takes more items than three woven belts carry (the spidertron's eight), the machines
-- take it from the three rows between the two machines of each pair, in the place of a beacon, which such a column has none of. A belt there is
-- served from both sides: a row of inserters faces the machine above it, a row of belt d runs east between them, and a row of inserters faces the machine
-- under it. Part of the weave (scripts/layout/weave.lua).
--
-- Belt d has a trunk of its own, west of the trunk of belt c, in the tile column `TRUNK`. In the last row of every gap (the row nearest the source of
-- the belts, which the plan numbers first) a splitter peels a tap off; the tap turns east in the column beside it, and in the middle row of the gap
-- goes under the trunk of c, the trunk of b, the taps column and belt a in one underground belt, from the entrance in the tile column `ENTRANCE` to
-- the exit in the column of the inserters, which is as far as a basic underground belt spans. Then two tiles of belt run east, where the beacon would
-- stand, and one inserter on each side of the belt takes from both of its lanes:
--
--   column   -6 -5 -4 -3 -2 -1  0  1  2  3      (the belts run north, the first row of the gap is the top one)
--   row 2     ^  .  .  .  .  .  ^  .  .  s      an inserter that faces the machine above it, picking up from the south
--   row 1     ^  >  (  =  =  =  ^  )  >  >      the tap, under belts c, b and a, and the belt d under the inserters
--   row 0     S  S  .  .  .  .  ^  .  .  n      the splitter, and an inserter that faces the machine under it
--
-- Every column of a gap is free in the patterns of the weave: the tiles of the trunks of b and c and of belt a stand in other rows or other columns, which
-- `spec/layout/weave/gap_spec.lua` checks for every pattern and every number of machines.

local weave_gap = {}

-- The tile columns, from the inner column of the weave (column 0): the trunk of belt d, the column where its tap turns east, and the entrance of the
-- underground belt of the tap.
weave_gap.TRUNK = -6
weave_gap.TAP = -5
weave_gap.ENTRANCE = -4

-- The rows of a gap, as the weave counts them (see `weave.plan`).
weave_gap.ROWS = 3

---@param tiles bpgen.WeaveTile[]
---@param column integer
---@param row integer
---@param kind "belt"|"entrance"|"exit"|"splitter"
---@param way "flow"|"east"
local function tile(tiles, column, row, kind, way)
  tiles[#tiles + 1] = {column = column, row = row, kind = kind, way = way, belt = "d"}
end

-- The tiles of belt d for the gap whose first row is `first`: the splitter in the trunk, the tap and the belt east of belt a. The trunk goes on to the
-- splitter of the next gap, in `next_first`, and ends in this one when there is none.
---@param tiles bpgen.WeaveTile[]
---@param first integer
---@param next_first integer|nil
---@param inserters integer  the tile column of the inserters, where the underground belt of the tap comes out
local function add_tiles(tiles, first, next_first, inserters)
  local middle = first + 1
  tile(tiles, weave_gap.TRUNK, first, "splitter", "flow")
  tile(tiles, weave_gap.TAP, middle, "belt", "east")
  tile(tiles, weave_gap.ENTRANCE, middle, "entrance", "east")
  tile(tiles, inserters, middle, "exit", "east")
  tile(tiles, inserters + 1, middle, "belt", "east")
  tile(tiles, inserters + 2, middle, "belt", "east")
  for row = first + 1, (next_first and next_first - 1 or first) do
    tile(tiles, weave_gap.TRUNK, row, "belt", "flow")
  end
end

-- Adds belt d to `plan` for the gaps that start in the rows `gaps`, from the source of the belts: its tiles, where it starts, and the inserters that take
-- from it (`plan.gap_inserters`): one for the machine that the gap follows, and, when a machine follows the gap, one for it. An inserter stands in the
-- column `inserters + 2`, on the end of the belt, and `pick` says on which side of it the belt is, as the layout draws it (the belts run north).
---@param plan bpgen.WeavePlan  with its `tiles`, `starts` and `row_count`
---@param gaps integer[]  the first row of each gap
---@param inserters integer  the tile column of the inserters of the machines
---@param reach integer  the most tiles from an entrance to its exit
function weave_gap.add(plan, gaps, inserters, reach)
  assert(#gaps > 0, "weave: the fourth belt needs a gap between the machines")
  assert(inserters - weave_gap.ENTRANCE <= reach, "weave: the tap of the fourth belt is longer than an underground belt spans")
  plan.gap_inserters = {}
  for index, first in ipairs(gaps) do
    add_tiles(plan.tiles, first, gaps[index + 1], inserters)
    plan.gap_inserters[#plan.gap_inserters + 1] = {row = first, column = inserters + 2, pick = "north"}
    if first + weave_gap.ROWS < plan.row_count then
      plan.gap_inserters[#plan.gap_inserters + 1] = {row = first + 2, column = inserters + 2, pick = "south"}
    end
  end
  plan.starts.d = gaps[1]
end

return weave_gap
