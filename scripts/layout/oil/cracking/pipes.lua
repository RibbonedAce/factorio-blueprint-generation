-- scripts/layout/oil/cracking/pipes.lua
-- The runs of pipes that scripts/layout/oil/cracking.lua draws its networks of pipes with: a pipe on one tile, the end of an underground pipe, a run down a
-- column or east along a row, and the runs of one fluid down a column that passes the pipes of others. Pure, like scripts/layout.lua.

local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")

local cracking_pipes = {}

local north, south = defines.direction.north, defines.direction.south

---@class bpgen.CrackingDraw  what the parts of the layout draw with
---@field entities bpgen.Entity[]
---@field poles bpgen.Entity[]
---@field build bpgen.CrackingBuild
---@field shape bpgen.CrackingShape  the layout of the product asked for, its columns where this blueprint has them
---@field cols {source: integer, source_out: integer, light: integer, heavy_out: integer}  the columns of the refineries and of the pipes east of them, where this blueprint has them

-- A pipe on one tile.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param y integer
function cracking_pipes.pipe(draw, x, y)
  entity_list.append(draw.entities, {name = draw.build.pipe, position = grid.position(x, y)})
end

-- One end of an underground pipe, open on the side given.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param y integer
---@param direction defines.direction
function cracking_pipes.underground(draw, x, y, direction)
  entity_list.append(draw.entities, {name = draw.build.pipe_to_ground, position = grid.position(x, y), direction = direction})
end

-- A run of pipes down a column, from row `first` to row `last`.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param first integer
---@param last integer
function cracking_pipes.down(draw, x, first, last)
  for y = first, last do
    cracking_pipes.pipe(draw, x, y)
  end
end

-- A run of pipes east along a row, from column `first` to column `last`.
---@param draw bpgen.CrackingDraw
---@param y integer
---@param first integer
---@param last integer
function cracking_pipes.across(draw, y, first, last)
  for x = first, last do
    cracking_pipes.pipe(draw, x, y)
  end
end

-- Stops unless an underground pipe spans from its end at the row `entrance` to its other end at the row `exit` below.
---@param entrance integer
---@param exit integer
function cracking_pipes.assert_spans(entrance, exit)
  local gap = exit - entrance
  assert(gap >= 1 and gap < constants.PIPE_REACH, "cracking: no underground pipe spans from one of these ends to the other")
end

-- Where the end of an underground pipe at the row `after` is too far from the one at the row `entrance` below for one pipe to span, the pipe comes up
-- on the way, as often as it takes, on none of the rows `avoid`. Gives the row of the last end drawn, or `after` when it needed none.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param after integer
---@param entrance integer
---@param avoid table<integer, true>
---@return integer
function cracking_pipes.come_up(draw, x, after, entrance, avoid)
  while entrance - after >= constants.PIPE_REACH do
    local row = after + constants.PIPE_REACH - 1
    while avoid[row] do
      row = row - 1
    end
    assert(row - 1 > after, "cracking: no row for a pipe to come up on between two ends of an underground pipe")
    after = assert(cracking_pipes.dips(draw, x, {{from = row, to = row}}, after, avoid), "cracking: a run of one row has an end drawn")
  end
  return after
end

-- Pipes of one fluid down a column that passes the pipes of others: each run comes up between an end of an underground pipe above it
-- and one below it, which joins it to the next run under whatever lies between. The first run is joined to the end of an underground
-- pipe on the row `after`, when there is one above it (where it comes down from). Gives the row of the last end drawn, or `after`
-- when there is no run.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param runs {from: integer, to: integer}[]  from the top
---@param after integer|nil
---@param avoid? table<integer, true>  the rows a pipe may not come up on where the span from one run to the next is too long for one underground pipe
---@return integer|nil
function cracking_pipes.dips(draw, x, runs, after, avoid)
  for _, run in ipairs(runs) do
    if after then
      after = cracking_pipes.come_up(draw, x, after, run.from - 1, avoid or {})
      cracking_pipes.assert_spans(after, run.from - 1)
    end
    cracking_pipes.underground(draw, x, run.from - 1, south)
    cracking_pipes.down(draw, x, run.from, run.to)
    after = run.to + 1
    cracking_pipes.underground(draw, x, after, north)
  end
  return after
end

-- Pipes as `dips` draws them, and on down to the row `bottom`. Where one underground pipe cannot span so far (a column of plants much
-- taller than the refineries), they come up on the way, on none of the rows `avoid`, where another pipe comes up beside them. Gives
-- the rows they come up on. With no run and no row `after`, there is nothing to draw them from.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param runs {from: integer, to: integer}[]
---@param bottom integer
---@param avoid table<integer, true>
---@param after integer|nil
---@return table<integer, true>
function cracking_pipes.dips_to(draw, x, runs, bottom, avoid, after)
  after = assert(cracking_pipes.dips(draw, x, runs, after, avoid), "cracking: no pipe to take down to the bottom row")
  local up = {}
  while bottom - 1 - after >= constants.PIPE_REACH do
    local row = math.min(after + constants.PIPE_REACH - 1, bottom - 3)
    while avoid[row] do
      row = row - 1
    end
    cracking_pipes.dips(draw, x, {{from = row, to = row}}, after)
    after, up[row] = row + 1, true
  end
  cracking_pipes.assert_spans(after, bottom - 1)
  cracking_pipes.underground(draw, x, bottom - 1, south)
  return up
end

-- The rows of a list put together into runs: the first `lead` rows alone, then two to a run (rows of a pair of machines that come
-- next to each other).
---@param rows integer[]  from the top
---@param lead integer  0 or 1
---@return {from: integer, to: integer}[]
function cracking_pipes.runs_of(rows, lead)
  local runs = {}
  for index, row in ipairs(rows) do
    if index > lead and (index - lead) % 2 == 0 then
      runs[#runs].to = row
    else
      runs[#runs + 1] = {from = row, to = row}
    end
  end
  return runs
end

return cracking_pipes
