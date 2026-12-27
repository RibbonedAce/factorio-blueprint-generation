-- scripts/weave_belt_a.lua
-- The tiles of belt a in the pattern of the woven input belts: the inner column, the one beside the inserters, where belt a goes under the rows of the
-- others in hops (an underground belt that comes up at its rows) and runs plain through the rows of the beacons and of the gap belt. Part of the
-- weave (scripts/weave.lua).

local weave_belt_a = {}

---@param tiles bpgen.WeaveTile[]
---@param column integer
---@param row integer
---@param kind "belt"|"entrance"|"exit"|"splitter"
---@param way "flow"|"east"
---@param pair_row? integer  of an exit: the row of its entrance
local function tile(tiles, column, row, kind, way, pair_row)
  tiles[#tiles + 1] = {column = column, row = row, kind = kind, way = way, belt = "a", pair_row = pair_row}
end

-- The hops of belt a under the rows of the others: from the entrance to the exit, with a leading one from row -1 when the
-- first row is not a row of belt a (the belt that brings it ends in an entrance there).
---@param rows table<integer, string>
---@param row_count integer
---@param reach integer  the most tiles from an entrance to its exit
---@return {from: integer, to: integer}[] hops
---@return integer[] shown  the rows that show belt a
local function hops_of(rows, row_count, reach)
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
    assert(hop.to - hop.from <= reach, "weave: a hop of belt a is longer than an underground belt spans")
  end
  return hops, shown
end

-- What belt a has in a row that shows it: the exit of a hop, the entrance of one, or plain belt.
---@param entrances table<integer, true>  the rows where a hop starts
---@param exits table<integer, integer>  the rows where a hop ends, with the row where it starts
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
---@param inner integer  the tile column
---@param row integer
---@param kind "exit"|"entrance"|"belt"
---@param is_last boolean  the last row that shows belt a, where it turns east
---@param entrance_row? integer  for an exit, the row of the entrance of its hop
local function add_tile_of_belt_a(tiles, rows, row_count, inner, row, kind, is_last, entrance_row)
  if kind == "exit" then
    assert(row == row_count - 1 or rows[row + 1] == "a", "weave: an exit of belt a would feed a tile of another belt")
    tile(tiles, inner, row, "exit", "flow", entrance_row)
  elseif kind == "entrance" then
    tile(tiles, inner, row, "entrance", "flow")
  else
    assert(is_last or rows[row + 1] == "a", "weave: a plain tile of belt a would feed a tile of another belt")
    tile(tiles, inner, row, "belt", is_last and "east" or "flow")
  end
end

-- The tiles of belt a in the inner column `inner`: the entrances and exits of its hops, and plain belt for rows that are neither,
-- the last of which turns east so that it feeds no tile of another belt below it.
---@param tiles bpgen.WeaveTile[]
---@param rows table<integer, string>
---@param row_count integer
---@param inner integer  the tile column of belt a
---@param reach integer  the most tiles from an entrance of a hop to its exit
function weave_belt_a.add(tiles, rows, row_count, inner, reach)
  local hops, shown = hops_of(rows, row_count, reach)
  local entrances, exits = {}, {}
  for _, hop in ipairs(hops) do
    entrances[hop.from], exits[hop.to] = true, hop.from
  end
  if hops[1] and hops[1].from < 0 then
    tile(tiles, inner, -1, "entrance", "flow")
  end
  for index, row in ipairs(shown) do
    add_tile_of_belt_a(tiles, rows, row_count, inner, row, kind_of_tile(entrances, exits, row), index == #shown, exits[row])
  end
end

return weave_belt_a
