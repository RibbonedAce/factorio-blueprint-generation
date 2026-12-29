-- spec/layout/rows/pipe_spread_spec.lua
-- How far across the pipes joined to the start of an entry reach (see scripts/layout/rows/pipe_spread.lua). Positions are TILES: the top-left tile an
-- entity covers, with y growing down (see scripts/core/grid.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, ...) the editor cannot see

local builders = require("spec.support.builders")
local grid = require("scripts.core.grid")
local pipe_spread = require("scripts.layout.rows.pipe_spread")

local NAMES = builders.NAMES
local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

local function pipe(x, y)
  return {name = NAMES.pipe, position = grid.position(x, y)}
end

local function under(x, y, open)
  return {name = NAMES.pipe_to_ground, position = grid.position(x, y), direction = open}
end

-- The spread of a pipe entry that starts at the tile (x, y) of the entities.
local function spread(entities, x, y)
  local starts = {{key = "water", x = x, y = y, name = NAMES.pipe}}
  pipe_spread.note(entities, NAMES, starts)
  return starts[1].spread
end

describe("pipe_spread", function()
  it("reaches as far as the pipes side by side, and no pipe that stands apart", function()
    local entities = {pipe(2, 0), pipe(2, 1), pipe(3, 1), pipe(4, 1), pipe(1, 1), pipe(7, 1)}

    assert.are.same({first = 1, last = 4}, spread(entities, 2, 0))
  end)

  it("goes on from an end of an underground pipe to its other end", function()
    local entities = {pipe(0, 0), under(1, 0, west), under(8, 0, east), pipe(9, 0)}

    assert.are.same({first = 0, last = 9}, spread(entities, 0, 0))
  end)

  it("joins an end of an underground pipe on the side it opens to only", function()
    local entities = {pipe(2, 0), under(3, 0, north), pipe(3, 1)}

    assert.are.same({first = 2, last = 2}, spread(entities, 2, 0))
  end)

  it("goes under a pipe that crosses, to the other end below", function()
    local entities = {pipe(2, 0), under(2, 1, north), pipe(1, 2), pipe(2, 2), pipe(3, 2), under(2, 3, south), pipe(2, 4), pipe(3, 4)}

    assert.are.same({first = 2, last = 3}, spread(entities, 2, 0))
  end)

  it("stops when no pipe stands where an entry starts", function()
    local note = function() spread({pipe(2, 0)}, 3, 0) end

    assert.has_error(note, "pipe_spread: no pipe where an entry starts")
  end)

  describe("rows_of, how far down the run of a pipe reaches", function()
    local function rows(entities, x, y)
      local top, bottom = pipe_spread.rows_of(entities, NAMES, x, y)
      return {top, bottom}
    end

    it("is the first and the last row of the pipes side by side, and none of a pipe that stands apart", function()
      local entities = {pipe(2, 3), pipe(2, 4), pipe(2, 5), pipe(3, 5), pipe(2, 7)}

      assert.are.same({3, 5}, rows(entities, 2, 4))
    end)

    it("goes on from an end of an underground pipe to its other end", function()
      local entities = {pipe(2, 0), under(2, 1, north), under(2, 8, south), pipe(2, 9)}

      assert.are.same({0, 9}, rows(entities, 2, 0))
    end)

    it("stops when no pipe stands at the tile", function()
      assert.has_error(function() rows({pipe(2, 0)}, 3, 0) end, "pipe_spread: no pipe at the tile asked about")
    end)
  end)
end)
