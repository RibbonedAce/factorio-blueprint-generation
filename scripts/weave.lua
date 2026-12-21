-- scripts/weave.lua
-- The pattern of the woven input belts of a column of 3 x 3 machines (or of rocket silos, whose six other rows show belt a) that eat from two or three
-- belts, in place of long-handed inserters (which a blueprint keeps until its force has what the weave is made of: `stage_checks.can_weave` in
-- scripts/generator/): every inserter is a plain (or fast) one that takes from the tile beside it, and the belts take turns in the column of
-- those tiles. Pure, like scripts/layout.lua, which turns the pattern into entities.
--
-- The pattern is worked out for belts that run SOUTH, from row 0 (the row of the first inserter, the machine nearest the
-- source of the belts) down, and the layout draws it the way the belts really run (north, for the columns that eat what
-- other columns make). The tile columns are counted from the inner column, the one next to the inserters; west is
-- negative:
--
--   0  inner column  belt a goes under it, and the stubs of belt b and belt c end in it, where the inserters take from them
--  -1  taps          where a tap of belt b or belt c reaches the inner column; poles in the tiles that stay free
--  -2  trunk of b    belt b runs down it, and a splitter at the head of every tap
--  -3  c underground belt c goes under, and the entrance of the tap that crosses belt b
--  -4  trunk of c    belt c comes down it to a splitter that peels the tap off
--
-- Every row of a machine shows one belt in the inner column. The machines take turns, a pair for every six rows, so that
-- the second machine of a pair and the first of the next show the same belt where they meet:
--
--   three belts, one inserter on each           two belts, two inserters on a      two belts, two inserters on b
--   (the pattern of the owner's blueprint)      (and one on b)                     (and one on a)
--       a b c | c b a                               a b a | a b a                      b b a | a b b
--
-- The belts reach their rows in three ways:
--   * Belt a goes under the rows of the others: an underground belt that comes up at its rows. A row of a that has other
--     rows before it is the exit of a hop, one that has other rows after it the entrance of the next; an exit is never
--     followed by anything but belt a, which it would feed.
--   * Belt b runs down the trunk, and a splitter in the trunk and the taps column peels a share off into a tile that points
--     east into the inner column: a stub, for one row of b, or, for several rows in a row, a tile that turns south and goes
--     on until the last, which turns east. Both lanes stay as they are, since the stubs are curves (nothing runs behind
--     them) and the splitter keeps the lanes of its belt.
--   * Belt c comes down its own trunk, a splitter peels a tap off, and the tap goes east under belt b, comes up in the taps
--     column and feeds the inner column the same way. The rest of belt c goes under the tap, to the next splitter.
--
-- Three belts, two machines (the belts run down, ( ) are the entrance and the exit of an underground belt that goes east,
-- n u of one that goes down, S the two halves of a splitter, } an inserter, > v belts and + a pole). The letter after a row is
-- the belt it shows in the inner column:
--
--   -4-3-2-1 0 1      the tile columns
--    ...+..           row -1: a free tile, where the pole that reaches the rows 0 to 2 stands
--    SSSSn}  a        row 0: the splitters of b and of c; belt a goes under from here
--    vnv>>}  b        row 1: the stub of b; belt c goes under in its column, from the entrance in column -3
--    >(v)v}  c        row 2: the tap of c goes east under b, and comes up in the taps column (the exit)
--    ..SS>}  c        row 3: the tap of c turns east, the splitter of b; belt a goes on under
--    ..v>>}  b        row 4: the stub of b
--    .uv+u}  a        row 5: belt a comes up, and belt c; a pole in the tile that stays free
--
-- The tile columns are fixed, and so are the rows each belt shows, for a given number of inserters on each belt: the patterns
-- are drawn in `spec/weave_spec.lua`. The pattern asks for belt a to go under up to five tiles, and for poles that reach three
-- rows when the three belts have one inserter each (the tiles that stay free are few).
--
-- A machine that takes a fluid has a pipe in the middle row of its input side (an underground pipe that comes in under the
-- belts), so its two inserters stand in the top and the bottom row: the second pattern, `weave.plan_with_pipes`, for two belts,
-- one inserter on each. Belt b has no splitter and no taps there: all of it goes through the inner column for the rows its
-- inserters take from, in a detour made of curves (the trunk tile turns east, the inner column goes on for a tile, turns west
-- and goes back into the trunk), which keeps the lanes. The poles stand in the free tiles of the inner column. The pattern is the
-- one of the owner's blueprint; two machines of it, with the belts running down (it repeats for the next two):
--
--   -1 0 1       the tile columns, the trunk of b, the inner column, the inserters
--    .  n }  a   row 0: belt a comes down into an entrance, the inserter takes from it
--    .  . .      row 1: the middle row of the machine, where its pipe is; a pole may stand in the inner column
--    >  v }  b   row 2: belt b turns east into the inner column
--    v  < }  b   row 3: and back west into the trunk; the second inserter takes from it
--    v  . .      row 4: (the trunk of b goes on)
--    .  u }  a   row 5: belt a comes up out of its hop of five tiles, under belt b
--
-- A column with beacons has the three rows of a beacon between the two machines of each pair (`bpgen.MachineColumn.pair_gap`), counted from the
-- far end of the column: every pattern takes the rows of the gap as an argument. No inserter stands beside those rows, and they show belt a
-- (a plain tile of it), so that no hop of belt a grows past what an underground belt spans; but in the machines with a pipe the first row of a
-- gap shows belt b where the detour of b of the machine above it ends there. A machine that a gap follows ends in belt a and the one after it
-- starts with it, whatever pattern they alternate by, but for the machine at the source of the belts, which always starts with belt a (where belt
-- a starts) whether a gap follows it or not. The rest of belt c goes under the gap in hops of at most five. (A column that takes a second input
-- belt, or two belts from the column before it, has a pattern of four rows instead, which goes by the pair of machines: scripts/layout/builder.lua.)

local weave_poles = require("scripts.weave_poles")

local weave = {}

-- The tile columns, from the inner column (0), the one beside the inserters.
weave.INNER = 0
weave.TAPS = -1
weave.TRUNK_B = -2
weave.UNDER_C = -3
weave.TRUNK_C = -4

-- The column of the inserters, beside the inner column.
weave.INSERTERS = 1

-- The trunk of belt b in the pattern for machines with a pipe, which has no taps column: next to the inner column.
weave.NEAR_TRUNK_B = -1

-- How many tile columns west of the inner column the weave takes, by the number of belts woven: belt b's trunk and the taps
-- column for two, and the two columns of belt c besides for three. The pattern for machines with a pipe takes belt b's trunk alone.
weave.WIDTH = {[2] = -weave.TRUNK_B, [3] = -weave.TRUNK_C}
weave.PIPED_WIDTH = -weave.NEAR_TRUNK_B

-- The most tiles from an entrance of belt a to its exit: what a basic underground belt spans.
weave.REACH = 5

-- The size of the machines the pattern is for, and so the rows of each.
weave.MACHINE_SIZE = 3

-- The belt each row of a machine shows, from the first row the belts reach to the last, for the two kinds of machine of each pattern: the one
-- that has belt a in its first row (`top`) and the one that has it in its last (`bottom`).
local TYPES = {
  abc = {top = {"a", "b", "c"}, bottom = {"c", "b", "a"}},
  aba = {top = {"a", "b", "a"}, bottom = {"a", "b", "a"}},
  bba = {top = {"a", "b", "b"}, bottom = {"b", "b", "a"}},
}

-- The kind of the machines that go first, third, ... from the source when they stand side by side, and so of the other kind the second, fourth, ...: they
-- take turns, so that the second machine of a pair and the first of the next show the same belt where they meet. (The machines with a pipe have
-- belt a in their top row and belt b in their bottom row, or the other way round: see `weave.plan_with_pipes`.)
local FIRST_TYPE = {abc = "top", aba = "top", bba = "bottom", pipes = "top"}
local OTHER_TYPE = {top = "bottom", bottom = "top"}

-- How many inserters each machine has on belt a, b and c: 0 for a belt that carries nothing.
---@param counts table<string, integer>  by belt, "a", "b" and "c" (nil or 0 for a belt that carries nothing)
---@return integer a
---@return integer b
---@return integer c
local function inserters_by_belt(counts)
  return counts.a or 0, counts.b or 0, counts.c or 0
end

-- The pattern for the inserters each machine has on each belt.
---@param counts table<string, integer>  by belt, "a", "b" and "c" (nil or 0 for a belt that carries nothing)
---@return "abc"|"aba"|"bba"
local function kind_of(counts)
  local a, b, c = inserters_by_belt(counts)
  if c > 0 then
    assert(a == 1 and b == 1 and c == 1, "weave: three belts get one inserter each")
    return "abc"
  end
  assert(b > 0 and a > 0 and a + b <= weave.MACHINE_SIZE, "weave: two belts need an inserter each and at most three in all")
  return b > a and "bba" or "aba"
end

-- Whether the rows of a beacon follow machine number `index` (from 0, counted from the source of the belts) of `machine_count`. The
-- beacons stand between the two machines of each pair, counted from the far end of the column (scripts/output_side.lua), which is the
-- last machine of the pattern: the machine nearest the source, which has no partner when the number is odd, is the one with no beacon.
---@param index integer
---@param machine_count integer
---@return boolean
local function gap_follows(index, machine_count)
  return index < machine_count - 1 and index % 2 == (machine_count % 2 == 0 and 0 or 1)
end

-- The kind of machine number `index`. Side by side they take turns. Where beacons stand between them, belt a runs through the rows of the beacon
-- (see `rows_of`), so that its hops stay short: a machine that a beacon follows has belt a in its last row, the one after it in its first. The
-- first machine, at the source of the belts, has belt a in its first row whether or not a beacon follows it, where belt a starts.
---@param kind "abc"|"aba"|"bba"|"pipes"
---@param index integer
---@param machine_count integer
---@param gap integer|nil  the rows of a beacon, nil for a column without
---@return "top"|"bottom"
local function type_of(kind, index, machine_count, gap)
  if not gap then
    return index % 2 == 0 and FIRST_TYPE[kind] or OTHER_TYPE[FIRST_TYPE[kind]]
  end
  return (index > 0 and gap_follows(index, machine_count)) and "bottom" or "top"
end

-- The rows of a beacon, which there is no inserter beside, from row `row`: belt a runs through them, but for the first when `first` names another.
---@param rows table<integer, string>
---@param row integer
---@param gap integer
---@param first? string
---@return integer row  the row after them
local function add_beacon_rows(rows, row, gap, first)
  for between = row, row + gap - 1 do
    rows[between] = between == row and first or "a"
  end
  return row + gap
end

-- Draws one machine of `size` rows from row `row`: belt a in every row, then its `pattern` of belts. A machine of more than three rows has the same
-- pattern whatever its number, from its second row on: the free tiles of the inserters' column around its three inserters are where its poles stand.
---@param rows table<integer, string>
---@param row integer
---@param size integer
---@param pattern string[]
---@return integer first  the first row of the pattern
local function add_machine_rows(rows, row, size, pattern)
  for plain = row, row + size - 1 do
    rows[plain] = "a" -- the rows a machine has beyond the pattern, which no inserter stands beside
  end
  local first = row + (size > weave.MACHINE_SIZE and 1 or 0)
  for step, belt in ipairs(pattern) do
    rows[first + step - 1] = belt
  end
  return first
end

-- The belt each row shows, for `machine_count` machines, the row each machine starts in and how many rows they take. With `gap` rows of a
-- beacon between the two machines of each pair, the rows between show belt a, which there is no inserter beside.
---@param kind "abc"|"aba"|"bba"
---@param machine_count integer
---@param gap integer|nil
---@param size integer  the rows of a machine: more than the three of the pattern for the rocket silo, whose other rows show belt a
---@return table<integer, string> rows
---@return integer[] tops  the first row of each machine, from machine 0
---@return integer row_count
---@return integer[] patterns  the first row of the pattern of each machine, from machine 0: its first row, or its second for a machine of more than three rows
---@return integer[] beacons  the middle row of each beacon
local function rows_of(kind, machine_count, gap, size)
  local rows, tops, patterns, beacons, row = {}, {}, {}, {}, 0
  for machine = 0, machine_count - 1 do
    tops[machine] = row
    local which = size > weave.MACHINE_SIZE and "top" or type_of(kind, machine, machine_count, gap)
    patterns[machine] = add_machine_rows(rows, row, size, TYPES[kind][which])
    row = row + size
    if gap and gap_follows(machine, machine_count) then
      beacons[#beacons + 1] = row + math.floor(gap / 2)
      row = add_beacon_rows(rows, row, gap)
    end
  end
  return rows, tops, row, patterns, beacons
end

---@param tiles bpgen.WeaveTile[]
---@param column integer
---@param row integer
---@param kind "belt"|"entrance"|"exit"|"splitter"
---@param way "flow"|"east"
local function tile(tiles, column, row, kind, way)
  tiles[#tiles + 1] = {column = column, row = row, kind = kind, way = way}
end

-- The rows that show `belt` and are not preceded by one that does: the rows where a run of rows of it starts, with how
-- long the run is.
---@param rows table<integer, string>
---@param row_count integer
---@param belt string
---@return {first: integer, length: integer}[]
local function runs_of(rows, row_count, belt)
  local runs = {}
  local row = 0
  while row < row_count do
    if rows[row] == belt then
      local first = row
      while rows[row + 1] == belt do
        row = row + 1
      end
      runs[#runs + 1] = {first = first, length = row - first + 1}
    end
    row = row + 1
  end
  return runs
end

-- The hops of belt a under the rows of the others: from the entrance to the exit, with a leading one from row -1 when the
-- first row is not a row of belt a (the belt that brings it ends in an entrance there).
---@param rows table<integer, string>
---@param row_count integer
---@return {from: integer, to: integer}[] hops
---@return integer[] shown  the rows that show belt a
local function hops_of(rows, row_count)
  local shown = {}
  for row = 0, row_count - 1 do
    if rows[row] == "a" then
      shown[#shown + 1] = row
    end
  end
  assert(#shown > 0, "weave: no row shows belt a")
  local hops = {}
  if shown[1] > 0 then
    hops[1] = {from = -1, to = shown[1]}
  end
  for index = 1, #shown - 1 do
    if shown[index + 1] > shown[index] + 1 then
      hops[#hops + 1] = {from = shown[index], to = shown[index + 1]}
    end
  end
  for _, hop in ipairs(hops) do
    assert(hop.to - hop.from <= weave.REACH, "weave: a hop of belt a is longer than an underground belt spans")
  end
  return hops, shown
end

-- What belt a has in a row that shows it: the exit of a hop, the entrance of one, or plain belt.
---@param entrances table<integer, true>  the rows where a hop starts
---@param exits table<integer, true>  the rows where a hop ends
---@param row integer
---@return "exit"|"entrance"|"belt"
local function kind_of_tile(entrances, exits, row)
  assert(not (entrances[row] and exits[row]), "weave: a row of belt a would be the exit of one hop and the entrance of the next")
  if exits[row] then
    return "exit"
  end
  return entrances[row] and "entrance" or "belt"
end

-- The tile of belt a in `row` of the inner column, which must not feed a tile of another belt below it.
---@param tiles bpgen.WeaveTile[]
---@param rows table<integer, string>
---@param row_count integer
---@param row integer
---@param kind "exit"|"entrance"|"belt"
---@param is_last boolean  the last row that shows belt a, where it turns east
local function add_tile_of_belt_a(tiles, rows, row_count, row, kind, is_last)
  if kind == "exit" then
    assert(row == row_count - 1 or rows[row + 1] == "a", "weave: an exit of belt a would feed a tile of another belt")
    tile(tiles, weave.INNER, row, "exit", "flow")
  elseif kind == "entrance" then
    tile(tiles, weave.INNER, row, "entrance", "flow")
  else
    assert(is_last or rows[row + 1] == "a", "weave: a plain tile of belt a would feed a tile of another belt")
    tile(tiles, weave.INNER, row, "belt", is_last and "east" or "flow")
  end
end

-- The tiles of belt a in the inner column: the entrances and exits of its hops, and plain belt for rows that are neither,
-- the last of which turns east so that it feeds no tile of another belt below it.
---@param tiles bpgen.WeaveTile[]
---@param rows table<integer, string>
---@param row_count integer
local function add_belt_a(tiles, rows, row_count)
  local hops, shown = hops_of(rows, row_count)
  local entrances, exits = {}, {}
  for _, hop in ipairs(hops) do
    entrances[hop.from], exits[hop.to] = true, true
  end
  if hops[1] and hops[1].from < 0 then
    tile(tiles, weave.INNER, -1, "entrance", "flow")
  end
  for index, row in ipairs(shown) do
    add_tile_of_belt_a(tiles, rows, row_count, row, kind_of_tile(entrances, exits, row), index == #shown)
  end
end

-- The tiles of a run of rows of belt b or c in the inner column: tiles that run on, and the last turns east (the only one for
-- a row alone), so that nothing runs behind the first and the tile after the last is not fed.
---@param tiles bpgen.WeaveTile[]
---@param run {first: integer, length: integer}
local function add_run(tiles, run)
  for row = run.first, run.first + run.length - 2 do
    tile(tiles, weave.INNER, row, "belt", "flow")
  end
  tile(tiles, weave.INNER, run.first + run.length - 1, "belt", "east")
end

-- The trunk of belt b and the taps: a splitter in the trunk and the taps column in the row before every run, and a tile
-- under it in the taps column, that points east. Between two splitters the trunk is plain belt.
---@param plan bpgen.WeavePlan
---@param runs {first: integer, length: integer}[]
local function add_taps_of_b(plan, runs)
  local tiles = plan.tiles
  for index, run in ipairs(runs) do
    local splitter = run.first - 1
    tile(tiles, weave.TRUNK_B, splitter, "splitter", "flow")
    tile(tiles, weave.TAPS, run.first, "belt", "east")
    local next_run = runs[index + 1]
    for row = splitter + 1, (next_run and next_run.first - 2 or splitter) do
      tile(tiles, weave.TRUNK_B, row, "belt", "flow")
    end
  end
  plan.starts.b = runs[1].first - 1
end

-- The rest of belt c, which goes on from the splitter of the run that starts in row `first` to the splitter of the next, in the row before the
-- second row before the next run: under the tap, in an underground belt that goes as far as it spans, and in plain belt for the rest (the
-- runs stand further apart than that where a beacon is between the machines).
---@param tiles bpgen.WeaveTile[]
---@param first integer  the first row of the run
---@param next_first integer  the first row of the next run
local function add_rest_of_c(tiles, first, next_first)
  local exit = math.min(next_first - 3, first - 1 + weave.REACH)
  assert(exit > first, "weave: belt c does not reach the splitter of its next run under the tap")
  tile(tiles, weave.UNDER_C, first - 1, "entrance", "flow")
  tile(tiles, weave.UNDER_C, exit, "exit", "flow")
  for row = exit + 1, next_first - 3 do
    tile(tiles, weave.UNDER_C, row, "belt", "flow")
  end
end

-- The trunk of belt c and the taps: in the second row before a run a splitter in the trunk and the underground column
-- peels a tap off, which runs down and turns east in the trunk column, goes under belt b and comes up in the taps column
-- in the first row of the run. The rest of belt c goes under the tap, to the splitter of the next run.
---@param plan bpgen.WeavePlan
---@param runs {first: integer, length: integer}[]
local function add_taps_of_c(plan, runs)
  local tiles = plan.tiles
  for index, run in ipairs(runs) do
    local first = run.first
    assert(first >= 2, "weave: a tap of belt c needs two rows above its run")
    tile(tiles, weave.TRUNK_C, first - 2, "splitter", "flow")
    tile(tiles, weave.TRUNK_C, first - 1, "belt", "flow")
    tile(tiles, weave.TRUNK_C, first, "belt", "east")
    tile(tiles, weave.UNDER_C, first, "entrance", "east")
    tile(tiles, weave.TAPS, first, "exit", "east")
    if runs[index + 1] then
      add_rest_of_c(tiles, first, runs[index + 1].first)
    end
  end
  plan.starts.c = runs[1].first - 2
end

-- The inserters: on every machine, for every belt, the first rows that show it, as many as it has inserters.
---@param rows table<integer, string>
---@param patterns integer[]  the first row of the pattern of each machine, from machine 0
---@param counts table<string, integer>
---@return {row: integer, belt: string}[]
local function inserters_of(rows, patterns, counts)
  local inserters = {}
  for machine = 0, #patterns do
    local placed = {}
    for step = 0, weave.MACHINE_SIZE - 1 do
      local row = patterns[machine] + step
      local belt = rows[row]
      placed[belt] = (placed[belt] or 0) + 1
      if placed[belt] <= (counts[belt] or 0) then
        inserters[#inserters + 1] = {row = row, belt = belt}
      end
    end
  end
  return inserters
end

-- The rows from `first` to `last` that `taken` does not have.
---@param taken table<integer, true>
---@param first integer
---@param last integer
---@return integer[]
local function rows_not_in(taken, first, last)
  local free = {}
  for row = first, last do
    if not taken[row] then
      free[#free + 1] = row
    end
  end
  return free
end

-- The rows where the taps column holds nothing, from row -1 to the last row of the machines.
---@param tiles bpgen.WeaveTile[]
---@param row_count integer
---@return integer[]
local function free_taps_of(tiles, row_count)
  local taken = {}
  for _, entry in ipairs(tiles) do
    local west = entry.column
    local east = entry.kind == "splitter" and west + 1 or west
    if west <= weave.TAPS and weave.TAPS <= east then
      taken[entry.row] = true
    end
  end
  return rows_not_in(taken, -1, row_count - 1)
end

-- The tiles of the belts of a plan whose rows are known, and the first row of any tile.
---@param plan bpgen.WeavePlan  with its `rows`, `row_count` and `kind`
local function add_tiles_of(plan)
  local rows, row_count = plan.rows, plan.row_count
  add_belt_a(plan.tiles, rows, row_count)
  for _, belt in ipairs({"b", "c"}) do
    for _, run in ipairs(runs_of(rows, row_count, belt)) do
      add_run(plan.tiles, run)
    end
  end
  add_taps_of_b(plan, runs_of(rows, row_count, "b"))
  if plan.kind == "abc" then
    add_taps_of_c(plan, runs_of(rows, row_count, "c"))
  end
  for _, entry in ipairs(plan.tiles) do
    plan.first_row = math.min(plan.first_row, entry.row)
  end
end

-- The pattern for `machine_count` machines that have `counts` inserters on each belt.
-- Two belts with one inserter on each, or two on belt a, are the pattern `aba`; one on belt a and two on belt b `bba`;
-- three belts with one on each `abc`. With `gap`, the rows of a beacon stand between the two machines of each pair (the first and
-- the second from the far end, see `rows_of`), and belt a runs through them.
---@param counts table<string, integer>  by belt, "a", "b" and "c"
---@param machine_count integer  at least 1
---@param gap? integer  the rows of a beacon between the machines of a pair; none when nil
---@param size? integer  the rows of a machine, 3 unless it is the rocket silo's 9 (see `bpgen.WeavePlan.powered`)
---@return bpgen.WeavePlan
function weave.plan(counts, machine_count, gap, size)
  local kind = kind_of(counts)
  size = size or weave.MACHINE_SIZE
  local rows, _, row_count, patterns, beacons = rows_of(kind, machine_count, gap, size)
  ---@type bpgen.WeavePlan
  local plan = {kind = kind, pole_column = weave.TAPS, rows = rows, row_count = row_count, tiles = {}, inserters = {}, free_taps = {}, first_row = 0, starts = {}}
  add_tiles_of(plan)
  plan.starts.a = rows[0] == "a" and 0 or -1
  plan.inserters = inserters_of(rows, patterns, counts)
  plan.free_taps = free_taps_of(plan.tiles, row_count)
  if size > weave.MACHINE_SIZE then
    weave_poles.beside_machines(plan, beacons, weave.INSERTERS)
  end
  return plan
end

-- The pattern for machines with a pipe in the middle row of their input side (see the diagram above), two belts, one inserter
-- each. Which belt a row shows: the first machine has belt a in its top row, where belt a starts (the tile of a belt that comes
-- up from the arcs), and belt b in its bottom row, the next machine the other way round, and so on, so that two machines side
-- by side show the same belt where they meet. The middle row of the first machine is free, for a pole that reaches its inserters. With
-- `gap` rows of a beacon between the two machines of each pair, belt a runs through them (see `type_of`), as in `rows_of`, but for the first row
-- after the first machine, whose single row of belt b the detour of belt b takes on into.
---@param machine_count integer
---@param gap integer|nil
---@return table<integer, "a"|"b">
---@return integer[] tops  the first row of each machine, from machine 0
---@return integer row_count
local function rows_with_pipes(machine_count, gap)
  local rows, tops, row = {}, {}, 0
  for machine = 0, machine_count - 1 do
    tops[machine] = row
    local top, bottom = "a", "b"
    if type_of("pipes", machine, machine_count, gap) == "bottom" then
      top, bottom = "b", "a"
    end
    rows[row], rows[row + 2] = top, bottom
    row = row + weave.MACHINE_SIZE
    if gap and gap_follows(machine, machine_count) then
      row = add_beacon_rows(rows, row, gap, bottom == "b" and "b" or nil)
    end
  end
  return rows, tops, row
end

-- The tiles of belt b: for every run of rows that show it, which are two (the bottom row of a machine and the top row of the
-- next) or one (the last machine of an odd number), a detour of two rows, since the belt goes in and comes back out: in the
-- inner column a tile that runs on and, in the second row, one that turns west (a run of one row goes on into the middle row of
-- its machine, or a row past the last); in the trunk (column -1) a tile that turns east in the first row and plain belt down to
-- the first row of the next run.
---@param plan bpgen.WeavePlan
---@param rows table<integer, string>
---@param runs {first: integer, length: integer}[]
local function add_detours_of_b(plan, rows, runs)
  local tiles = plan.tiles
  for index, run in ipairs(runs) do
    local second = run.first + 1
    assert(rows[second] == nil or rows[second] == "b", "weave: the detour of belt b would run into a row of belt a")
    tile(tiles, weave.INNER, run.first, "belt", "flow")
    tile(tiles, weave.INNER, second, "belt", "west")
    tile(tiles, weave.NEAR_TRUNK_B, run.first, "belt", "east")
    local next_run = runs[index + 1]
    for row = second, next_run and next_run.first - 1 or second do
      tile(tiles, weave.NEAR_TRUNK_B, row, "belt", "flow")
    end
  end
  plan.starts.b = runs[1].first
end

-- The rows where the inner column holds nothing, from the first tile of belt a (the belt that brings it comes up through the
-- rows before) to the row after the last of the machines.
---@param tiles bpgen.WeaveTile[]
---@param first_row integer  the row of the first tile of belt a
---@param row_count integer
---@return integer[]
local function free_inner_rows(tiles, first_row, row_count)
  local taken = {}
  for _, entry in ipairs(tiles) do
    if entry.column == weave.INNER then
      taken[entry.row] = true
    end
  end
  return rows_not_in(taken, first_row, row_count)
end

---@param rows table<integer, "a"|"b">
---@param tops integer[]  the first row of each machine, from machine 0
---@return {row: integer, belt: "a"|"b"}[]
local function inserters_with_pipes(rows, tops)
  local inserters = {}
  for machine = 0, #tops do
    for _, step in ipairs({0, 2}) do
      local row = tops[machine] + step
      inserters[#inserters + 1] = {row = row, belt = rows[row]}
    end
  end
  return inserters
end

-- The pattern for `machine_count` machines with a pipe in the middle of their input side: two belts, one inserter on each.
-- Belt b takes the trunk in column -1, with no splitters; the poles stand in the free tiles of the inner column, from the first
-- tile of belt a to one row past the machines. Belt a starts in row 0, and nothing stands before it. With `gap`, the rows of a beacon stand between
-- the machines of each pair, and belt a runs through them (see `rows_with_pipes`).
---@param machine_count integer  at least 1
---@param gap? integer  the rows of a beacon between the machines of a pair; none when nil
---@return bpgen.WeavePlan
function weave.plan_with_pipes(machine_count, gap)
  local rows, tops, row_count = rows_with_pipes(machine_count, gap)
  ---@type bpgen.WeavePlan
  local plan = {kind = "pipes", pole_column = weave.INNER, rows = rows, row_count = row_count, tiles = {}, inserters = {}, free_taps = {}, first_row = 0, starts = {}}
  add_belt_a(plan.tiles, rows, row_count)
  add_detours_of_b(plan, rows, runs_of(rows, row_count, "b"))
  plan.starts.a = 0
  plan.inserters = inserters_with_pipes(rows, tops)
  plan.free_taps = free_inner_rows(plan.tiles, plan.starts.a, row_count)
  return plan
end

-- The rows of the poles that power every inserter, in the free tiles of the column of the poles (scripts/weave_poles.lua).
weave.pole_rows = weave_poles.pole_rows

return weave
