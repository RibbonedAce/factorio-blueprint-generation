-- scripts/layout/rows/trunk_pumps.lua
-- Where pumps break the trunk of pipes that runs down beside the underground pipes of a column that draws from the pipe of a block (the
-- lubricant of the electric engine units), when the run of pipes would span further than a pipeline may: the game stops the flow of a longer
-- one, and a pump ends a run (the rows of the entries have pumps along them for the same reason, see scripts/layout/inputs/corner_entries.lua). A pump
-- takes two tiles of the trunk, facing down, the way the fluid goes from the block, between two of the underground pipes of the machines, at a
-- place that a pole of the blueprint powers already. Part of the rows (scripts/layout/rows.lua). Pure.

local grid = require("scripts.core.grid")

local trunk_pumps = {}

-- The first row of the pump that ends the run which starts at the row `from`, as far down as the run before it allows (the run spans
-- from `from` to the row before the pump), with a plain pipe on each side of it.
---@param from integer
---@param first integer  the first row of the trunk that has no pipe yet: a pump takes rows from here on
---@param last integer  the last row of the trunk
---@param longest integer
---@param can_pump fun(row: integer): boolean
---@return integer
local function place_of_pump(from, first, last, longest, can_pump)
  for at = math.min(from + longest, last - 2), math.max(from + 1, first), -1 do
    if can_pump(at) then
      return at
    end
  end
  error("trunk_pumps: no place for a pump in a trunk of pipes too long to carry its fluid")
end

-- The first row of each pump of a trunk that runs from the row `top` of its run to the row `last`, so that no run of its pipes spans more than
-- `longest` tiles: none when the whole trunk fits.
---@param top integer  the first row of the run of pipes the trunk is in, which the pipe of the block starts
---@param first integer  the first row of the trunk that has no pipe yet: the pipe of the block is above it
---@param last integer  the last row of the trunk
---@param longest integer  how many tiles a run of pipes may span
---@param can_pump fun(row: integer): boolean  whether a pump may take the row and the one under it
---@return integer[] rows  from the top
function trunk_pumps.rows(top, first, last, longest, can_pump)
  local rows, from = {}, top
  while last - from + 1 > longest do
    local at = place_of_pump(from, first, last, longest, can_pump)
    rows[#rows + 1] = at
    from = at + 2
  end
  return rows
end

-- The tiles that hold a pipe or an end of an underground pipe, as a set of `grid.key`s, and the rows of the poles within `reach` tile columns
-- of the column `x`.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames  with the `pipe`, the `pipe_to_ground` and the `pole`
---@param x integer
---@param reach integer
---@return table<string, true> pipes
---@return integer[] pole_rows
local function pipes_and_poles_near(entities, names, x, reach)
  local pipes, pole_rows = {}, {}
  for _, entity in ipairs(entities) do
    local tile = grid.top_left_tile(entity.position)
    if entity.name == names.pipe or entity.name == names.pipe_to_ground then
      pipes[grid.key(tile.x, tile.y)] = true
    elseif entity.name == names.pole and math.abs(tile.x - x) <= reach then
      pole_rows[#pole_rows + 1] = tile.y
    end
  end
  return pipes, pole_rows
end

-- Whether a pipe or an end of an underground pipe stands beside either of the tiles of a pump at the rows `at` and `at + 1`: the pump joins
-- the pipes at its two ends only, so it would cut that one off.
---@param pipes table<string, true>
---@param x integer
---@param at integer
---@return boolean
local function has_pipe_beside(pipes, x, at)
  for row = at, at + 1 do
    if pipes[grid.key(x - 1, row)] or pipes[grid.key(x + 1, row)] then
      return true
    end
  end
  return false
end

-- Whether a pole powers a pump on the rows `at` and `at + 1`: the supply area covers part of the pump, so a pole `reach` rows away does.
---@param pole_rows integer[]
---@param reach integer
---@param at integer
---@return boolean
local function is_powered(pole_rows, reach, at)
  for _, row in ipairs(pole_rows) do
    if row - reach <= at + 1 and row + reach >= at then
      return true
    end
  end
  return false
end

-- What says whether a pump may take the row `at` and the one under it in the column `x`: no pipe beside them, and a pole of the blueprint
-- that powers the pump. The tiles of the trunk there are free (the caller draws the trunk only after the pumps are placed).
---@param entities bpgen.Entity[]  the blueprint so far, with the poles and the pipes of the columns
---@param names bpgen.SharedNames  with the `pipe`, the `pipe_to_ground` and the `pole`
---@param x integer  the tile column of the trunk
---@param reach integer  how many tiles away from its own a pole powers (see `layout.pole_reach`)
---@return fun(row: integer): boolean
function trunk_pumps.place_check(entities, names, x, reach)
  local pipes, pole_rows = pipes_and_poles_near(entities, names, x, reach)
  return function(at)
    return not has_pipe_beside(pipes, x, at) and is_powered(pole_rows, reach, at)
  end
end

return trunk_pumps
