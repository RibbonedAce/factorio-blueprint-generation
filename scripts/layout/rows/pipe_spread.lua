-- scripts/layout/rows/pipe_spread.lua
-- How far across and down the pipes joined to a pipe reach: pipes side by side join, an end of an underground pipe only on the side it
-- opens to and with its other end. The entries of the fluids use it to tell which runs would be longer than a pipeline may be (see
-- scripts/layout/inputs/corner_entries.lua), and so does the trunk of pipes beside a column (see scripts/layout/rows/trunk_pumps.lua). Pure.

local constants = require("scripts.core.constants")
local grid = require("scripts.core.grid")

local pipe_spread = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west
local STEPS = {[north] = {x = 0, y = -1}, [east] = {x = 1, y = 0}, [south] = {x = 0, y = 1}, [west] = {x = -1, y = 0}}
local OPPOSITE = {[north] = south, [east] = west, [south] = north, [west] = east}

---@class bpgen.PipeTile  one pipe or end of an underground pipe
---@field x integer
---@field y integer
---@field open? defines.direction  the one side an end of an underground pipe opens to; a pipe opens to every side

-- The pipes among the entities, by the tile they are on.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@return table<number, bpgen.PipeTile>
local function pipes_by_tile(entities, names)
  local found = {}
  for _, entity in ipairs(entities) do
    local under = entity.name == names.pipe_to_ground
    if under or entity.name == names.pipe then
      local tile = grid.top_left_tile(entity.position)
      found[grid.key(tile.x, tile.y)] = {x = tile.x, y = tile.y, open = under and entity.direction or nil}
    end
  end
  return found
end

-- The pipe `distance` tiles from `piece` toward `side`.
---@param pipes table<number, bpgen.PipeTile>
---@param piece bpgen.PipeTile
---@param side defines.direction
---@param distance integer
---@return bpgen.PipeTile|nil
local function at(pipes, piece, side, distance)
  local step = STEPS[side]
  return pipes[grid.key(piece.x + step.x * distance, piece.y + step.y * distance)]
end

-- The other end of the underground pipe that `piece` is an end of: the first end in line behind it that faces the other way, unless one
-- that faces the same way comes before it.
---@param pipes table<number, bpgen.PipeTile>
---@param piece bpgen.PipeTile  with `open`
---@return bpgen.PipeTile|nil
local function other_end(pipes, piece)
  local behind = OPPOSITE[piece.open]
  for distance = 1, constants.PIPE_REACH do
    local found = at(pipes, piece, behind, distance)
    if found and (found.open == behind or found.open == piece.open) then
      return found.open == behind and found or nil
    end
  end
end

-- The pipes that `piece` joins.
---@param pipes table<number, bpgen.PipeTile>
---@param piece bpgen.PipeTile
---@return bpgen.PipeTile[]
local function joined(pipes, piece)
  local found = {}
  for side in pairs(STEPS) do
    local beside = (not piece.open or piece.open == side) and at(pipes, piece, side, 1)
    if beside and (not beside.open or beside.open == OPPOSITE[side]) then
      found[#found + 1] = beside
    end
  end
  if piece.open then
    found[#found + 1] = other_end(pipes, piece)
  end
  return found
end

-- The first and the last tile column, and the top and the bottom tile row, of the run of pipes that `start` is in.
---@param pipes table<number, bpgen.PipeTile>
---@param start bpgen.PipeTile
---@return {first: integer, last: integer, top: integer, bottom: integer}
local function extent_of_run(pipes, start)
  local extent = {first = start.x, last = start.x, top = start.y, bottom = start.y}
  local seen, waiting = {[start] = true}, {start}
  while #waiting > 0 do
    local piece = table.remove(waiting)
    extent.first, extent.last = math.min(extent.first, piece.x), math.max(extent.last, piece.x)
    extent.top, extent.bottom = math.min(extent.top, piece.y), math.max(extent.bottom, piece.y)
    for _, other in ipairs(joined(pipes, piece)) do
      if not seen[other] then
        seen[other] = true
        waiting[#waiting + 1] = other
      end
    end
  end
  return extent
end

-- Tells each start of a pipe how far across the pipes joined to it reach (its `spread`). The pipes are among `entities` already, at
-- the tile of the start and on from there.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param starts bpgen.EntryStart[]
function pipe_spread.note(entities, names, starts)
  local pipes = pipes_by_tile(entities, names)
  for _, start in ipairs(starts) do
    local pipe = assert(pipes[grid.key(start.x, start.y)], "pipe_spread: no pipe where an entry starts")
    local extent = extent_of_run(pipes, pipe)
    start.spread = {first = extent.first, last = extent.last}
  end
end

-- The first and the last tile row of the run of pipes that the pipe at the tile (x, y) is in, with the pipes that are among `entities` now.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param x integer
---@param y integer
---@return integer top
---@return integer bottom
function pipe_spread.rows_of(entities, names, x, y)
  local pipes = pipes_by_tile(entities, names)
  local extent = extent_of_run(pipes, assert(pipes[grid.key(x, y)], "pipe_spread: no pipe at the tile asked about"))
  return extent.top, extent.bottom
end

return pipe_spread
