-- scripts/layout/builder/belts.lua
-- The belts of a column: the input belts, plain, woven or with a belt of fuel, and the output belt, plain or winding. Requiring this file adds
-- these methods to `bpgen.Builder` (scripts/layout/builder.lua). Part of the layout (scripts/layout.lua).

local belt_names = require("scripts.generator.belts.names")
local grid = require("scripts.core.grid")
local output_side = require("scripts.layout.output_side")
local split_belts = require("scripts.layout.split_belts")
---@class (partial) bpgen.Builder  the class of scripts/layout/builder.lua, declared again so that the methods defined here are members of it
local Builder = require("scripts.layout.builder")

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

---@alias bpgen.BeltWhich "out"|"a"|"b"|"c"|"d"|"fuel"  which belt of a column a tile belongs to: its output belt, one of its input belts (see `bpgen.Belts`), or its belt of fuel

-- The names a tile of a belt of this column is drawn with: those of the tier the column was given for that belt (`bpgen.SharedNames.tier_of`), else the names
-- every belt of the blueprint has. A belt a policy gives no tier of its own is drawn with the shared ones, and a belt has one tier from end to end: it changes
-- only where another belt joins it (the belts between two columns, and the band that brings in the raw items, are belts of their own).
---@param which? bpgen.BeltWhich  nil for a belt that has no tier of its own
---@return bpgen.BeltTierNames
function Builder:belt_names(which)
  local names = self.names
  return which and names.tier_of and names.tier_of[which] or names
end

---@param column integer  tile column
---@param row integer  tile row
---@param direction defines.direction  the way the belt runs
---@param which? bpgen.BeltWhich  the belt the tile belongs to
function Builder:add_belt(column, row, direction, which)
  self:add({name = self:belt_names(which).belt, position = grid.position(column, row), direction = direction})
end

-- A run of belt tiles down one column of the layout, all running the same way.
---@param column integer  tile column
---@param first_row integer  tile row of the first belt tile
---@param length integer  how many tiles
---@param direction defines.direction  the way the belt runs
---@param which? bpgen.BeltWhich  the belt the tiles belong to
function Builder:add_belt_column(column, first_row, length, direction, which)
  for row = first_row, first_row + length - 1 do
    self:add_belt(column, row, direction, which)
  end
end

-- One tile of the winding belt. The belt is worked out as if it ran south; a belt that runs north is that belt reflected
-- in the rows it takes (row r of the one that runs south is row `winding_mirror - r` of the one that runs north, and
-- every tile that faces south or north faces the other way), which gives the same inserters the same lanes: a lane is the
-- same side of the belt, east or west, whichever way the belt runs.
---@param column integer  tile column
---@param row integer  tile row, in the frame of the belt that runs south
---@param direction defines.direction  the way the tile faces, in that frame
function Builder:add_winding_tile(column, row, direction)
  local mirror = self.winding_mirror
  if mirror then
    row = mirror - row
    direction = (direction == south and north) or (direction == north and south) or direction
  end
  self:add_belt(column, row, direction, "out")
end

-- The winding output belt, so that the product rides both lanes of one belt: of the last column of a blueprint of 3x3
-- machines, and of columns of paired machines of any size, which may feed another column (see `winds_output` in builder.lua). The
-- tiles and the rules are those of scripts/layout/output_side.lua, which draws the belt of the plants that make an item too: the belt has a
-- seam for every two inserters in adjacent rows, and one for an inserter alone, from the top. A belt that runs north, to a next column
-- that needs the plates of the lowest machines, is the same belt reflected (see `add_winding_tile`), so it starts a tile past its last
-- row, in row `end` (`extent_end_row`).
function Builder:add_winding_output_belt()
  local geometry = self.geometry
  local first, end_row = self:machine_top(0), self:output_belt_end_row()
  local rows = output_side.inserter_rows(self:machine_column(), geometry.output_count)
  if self:output_runs_north() then
    self.winding_mirror = first + end_row - 1
    rows = output_side.reflected(rows, self.winding_mirror)
  end
  local tiles = output_side.winding_tiles({
    inserter_rows = rows, inner = geometry.output_inserter_column + 1, outer = geometry.output_belt_column, start_row = first - 1, end_row = end_row,
  })
  for _, tile in ipairs(tiles) do
    self:add_winding_tile(tile.column, tile.row, tile.direction)
  end
  self.winding_mirror = nil
  self:continue_belt_north()
end

-- The two belts of a split output (scripts/layout/split_belts.lua), in the two columns of the winding belt, running south.
function Builder:add_split_output_belts()
  local geometry = self.geometry
  local tiles = split_belts.tiles(self:machine_column(), geometry.output_count, geometry.output_inserter_column + 1, geometry.output_belt_column)
  for _, tile in ipairs(tiles) do
    if tile.kind then
      self:add_underground(tile.column, tile.row, tile.kind, nil, "out")
    else
      self:add_belt(tile.column, tile.row, tile.direction, "out")
    end
  end
end

-- A belt that runs north ends at the top, and a column that starts lower than the next column (the steel furnaces, one furnace
-- lower) leaves that column's first inserters above the belt: it goes on up to the first row of the chain, in the column the
-- belt leaves on (the outer one, for the winding belt, which ends there).
function Builder:continue_belt_north()
  local geometry = self.geometry
  if self:output_runs_north() then
    self:add_belt_column(geometry.output_belt_column, geometry.first_row, self:machine_top(0) - geometry.first_row, north, "out")
  end
end

-- The input belt runs south from the first machine's top row and stops at the last
-- input inserter: nothing below it would be picked up. (A column that eats what other
-- columns make gets the rest of its input belt, below it, from whoever uses it, and turns
-- the belt to run north: the products reach it from below.)
function Builder:add_input_belt()
  local geometry = self.geometry
  local first_row = geometry.first_row
  self:add_belt_column(geometry.input_belt_column, first_row, self:last_input_row() - first_row + 1, south, "a")
end

---@param column integer  tile column
---@param row integer  tile row
---@param kind "input"|"output"  the entrance or the exit
---@param direction? defines.direction  the way the belt runs: south when nil
---@param which? bpgen.BeltWhich  the belt the tile belongs to
function Builder:add_underground(column, row, kind, direction, which)
  local name = assert(self:belt_names(which).underground, "layout: the names give no underground belt for the belts that pass under others")
  self:add({name = name, position = grid.position(column, row), direction = direction or south, type = kind})
end

-- The two belts of the split output of this column, taken on into the column after it, which takes its ingredient from both
-- (`consumer`, whose belts they become): two nested turns under the braid. They run down to the row where the outer one turns
-- east and then north, up the column east of this one's belts; the inner one turns a row lower and goes round it, up the next.
---@param consumer bpgen.Builder
function Builder:add_transfer(consumer)
  local geometry = self.geometry
  local inner, outer = geometry.output_inserter_column + 1, geometry.output_belt_column
  local turn, start = assert(consumer.feed_row), split_belts.end_row(self:machine_column())
  self:add_belt_column(inner, start, turn - start + 1, south, "out")
  self:add_belt_column(outer, start, turn - start, south, "out")
  self:add_belt(outer, turn, east, "out")
  self:add_belt_column(outer + 1, turn, 1, north, "out")
  for column = inner, outer + 1 do
    self:add_belt(column, turn + 1, east, "out")
  end
  self:add_belt_column(outer + 2, turn, 2, north, "out")
end

-- The weave of the two belts that come from below, by the step of a row: what the belt beside the inserters has there (an exit, an
-- entrance, or a belt that points a way) and the way the other belt, west of it, points. It comes into the column of the first in
-- step 2 and goes back in step 1.
local FROM_BELOW_INNER = {[0] = "output", [1] = west, [2] = north, [3] = "input", [4] = north}
local FROM_BELOW_OUTER = {[0] = north, [1] = north, [2] = east, [3] = north, [4] = north}
local UNDERGROUND_KINDS = {input = true, output = true}

-- One row of that weave.
---@param inner integer  tile column beside the inserters
---@param row integer  tile row
function Builder:add_row_from_below(inner, row)
  local step = self:weave_step(row)
  local tile = FROM_BELOW_INNER[step]
  if UNDERGROUND_KINDS[tile] then
    self:add_underground(inner, row, tile --[[@as "input"|"output"]], north, "a")
  else
    self:add_belt(inner, row, tile --[[@as defines.direction]], "a")
  end
  self:add_belt(inner - 1, row, FROM_BELOW_OUTER[step] --[[@as defines.direction]], "b")
end

-- The two belts that come from the column before (see `Builder:add_transfer`), running north from the row where they turn:
-- woven as the two belts of a column built wide are (`add_woven_input_belts`), mirrored from top to bottom.
function Builder:add_belts_from_below()
  local inner = self.geometry.input_belt_column
  local woven_end = self:from_below_end_row()
  for row = self.geometry.first_row, woven_end - 1 do
    self:add_row_from_below(inner, row)
  end
  local turn = assert(self.feed_row, "layout: two belts from below need the row where they turn")
  self:add_belt_column(inner, woven_end, turn - woven_end, north, "a")
  self:add_belt_column(inner - 1, woven_end, turn - woven_end, north, "b")
end

-- What the inner column of the weave has in each step (see `Builder:weave_step`): an entrance in step 0, the detour of the other belt in steps 1
-- and 2 (it comes in, east to west, in a tile that runs south and one that runs west), an exit in step 3, and the next entrance right under it,
-- and the plain belt of the step that stands between two patterns.
local WEAVE_INNER = {[0] = "input", [1] = south, [2] = west, [3] = "output", [4] = south}

-- The inner column of the weave of two input belts, the one beside the inserters, which holds the belt that goes under (see `WEAVE_INNER`).
-- An odd number of machines ends in step 1, where an entrance would have no exit: an exit follows two rows under the last inserter.
---@param inner integer  tile column
---@param which bpgen.BeltWhich  the belt that goes under: "a", or "fuel" for the belt of fuel of a column that burns it
function Builder:add_weave_hop(inner, which)
  local first_row = self.geometry.first_row
  for row = first_row, self:last_input_row() do
    local tile = WEAVE_INNER[self:weave_step(row)]
    if UNDERGROUND_KINDS[tile] then
      self:add_underground(inner, row, tile --[[@as "input"|"output"]], nil, which)
    else
      self:add_belt(inner, row, tile --[[@as defines.direction]], which)
    end
  end
  if self:last_input_belt_row() > self:last_input_row() then
    self:add_underground(inner, self:last_input_belt_row(), "output", nil, which)
  end
end

-- The input belts of a column built wide (see `Shape.second_input_belt`), which both come down from the band, woven so
-- that the two input inserters of every furnace reach both. In the inner column, beside the inserters, belt a goes
-- under for two rows (see `add_weave_hop`), and in those two rows belt b comes into the inner column from the outer one
-- and goes back (only curves, so that its lanes stay as they are): the outer column turns east in step 1. The inserters
-- take from the tiles of the entrances and exits (belt a) and from the tiles of the detour (belt b). The pattern is
-- `WEAVE_ROWS` (builder.lua) rows long, whatever the size of the furnaces.
function Builder:add_woven_input_belts()
  local geometry = self.geometry
  self:add_weave_hop(geometry.input_belt_column, "a")
  for row = geometry.first_row, self:last_input_row() do
    self:add_belt(geometry.input_belt_column - 1, row, self:weave_step(row) == 1 and east or south, "b")
  end
end

-- Turns the tile of the belt that the column before shares with this one (a belt that runs south) to run east, for the
-- detour of the weave: the plates of that belt go into the column of the fuel and come back (see `add_fuel_weave`).
---@param row integer  tile row
function Builder:turn_shared_belt(row)
  local column = self.geometry.input_belt_column
  for _, entity in ipairs(self.entities) do
    local tile = grid.top_left_tile(entity.position)
    if belt_names.is_belt(self.names, entity.name) and tile.x == column and tile.y == row then
      assert(entity.direction == south, "layout: the belt before a stage with a belt of fuel does not run south there")
      entity.direction = east
      return
    end
  end
  error("layout: no belt before a stage with a belt of fuel in its row " .. row)
end

-- The belt of fuel of a column built wide that burns fuel (see `Shape.fuel_belt`), woven with the belt before it, the
-- belt of plates of the column before, which winds and puts them on both lanes. The fuel goes under in the column beside
-- the inserters (see `add_weave_hop`), and the plates, in the column before it, turn into that column in step 1 and
-- come back in step 2: each machine takes the fuel with one inserter and the plates with the other.
function Builder:add_fuel_weave()
  local geometry = self.geometry
  self:add_weave_hop(geometry.input_belt_column + 1, "fuel")
  for row = geometry.first_row, self:last_input_row() do
    if self:weave_step(row) == 1 then
      self:turn_shared_belt(row)
    end
  end
end

-- The tiles of the woven input belts, drawn the way the belts run: north, with the tiles that point into the inserter
-- column pointing east. The belts that bring them come up to the first tile of each (`Builder:trunk_rows`).
function Builder:add_input_weave()
  local names, geometry = self.names, self.geometry
  assert(names.splitter, "layout: the names give no splitter for the woven input belts")
  assert(names.underground, "layout: the names give no underground belt for the woven input belts")
  for _, entry in ipairs(self:woven().tiles) do
    local column, row = geometry.input_belt_column + entry.column, self:weave_row(entry.row)
    local way = ({east = east, west = west})[entry.way] or north
    -- every tile of a belt, its splitters and its undergrounds too, has the tier of that belt
    local tier = self:belt_names(entry.belt)
    if entry.kind == "belt" then
      self:add_belt(column, row, way, entry.belt)
    elseif entry.kind == "splitter" then
      self:add({name = assert(tier.splitter, "layout: the tier of a woven belt has no splitter"), position = grid.position(column, row, 2, 1), direction = way})
    else
      self:add({name = assert(tier.underground, "layout: the tier of a woven belt has no underground belt"), position = grid.position(column, row), direction = way, type = entry.kind == "entrance" and "input" or "output"})
    end
  end
end

-- The tile row of the first tile of each woven belt, where the belt that brings it must end, by belt ("a", "b" and "c").
---@return table<string, integer>
function Builder:trunk_rows()
  local rows = {}
  for belt, row in pairs(self:woven().starts) do
    rows[belt] = self:weave_row(row)
  end
  return rows
end

-- The output belt starts at the first machine's top row and runs south (down the
-- page), unless the next column shares it and needs it to run north. It keeps the full
-- height of the column, so the products have somewhere to go (and winds, for two output
-- inserters on a 3x3 machine). In a chain the next column's input belt is this output
-- belt, so that one is drawn here, as far as either column needs it.
function Builder:add_output_belt()
  local geometry = self.geometry
  if geometry.output_split then
    self:add_split_output_belts()
    return
  end
  if geometry.output_winds then
    self:add_winding_output_belt()
    return
  end
  local shared = self.shared_belt
  local direction = shared and shared.direction or south
  self:add_belt_column(geometry.output_belt_column, geometry.first_row, self:output_belt_end_row() - geometry.first_row, direction, "out")
end

-- The belts this column is responsible for: it draws no input belt when the previous
-- column's output belt is its input belt, and no output belt when whoever uses the block
-- draws the product belt.
function Builder:add_belts()
  if self.geometry.from_below then
    self:add_belts_from_below()
  elseif self.geometry.weave then
    self:add_input_weave()
  elseif self.geometry.fuel_weave then
    self:add_fuel_weave()
  elseif self.draws_input_belt and self.geometry.second_belt then
    self:add_woven_input_belts()
  elseif self.draws_input_belt then
    self:add_input_belt()
  end
  if self.draws_output_belt then
    self:add_output_belt()
  end
end

return Builder
