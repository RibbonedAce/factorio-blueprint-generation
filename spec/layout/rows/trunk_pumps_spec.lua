-- spec/layout/rows/trunk_pumps_spec.lua
-- Where pumps break a trunk of pipes that runs further than a pipeline may (scripts/layout/rows/trunk_pumps.lua): the rows are plain numbers,
-- and a place is a pair of rows in the column of the trunk (the top-left tile of an entity, y growing down; see scripts/core/grid.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local grid = require("scripts.core.grid")
local trunk_pumps = require("scripts.layout.rows.trunk_pumps")

local NAMES = builders.NAMES
local east, west = defines.direction.east, defines.direction.west

describe("trunk_pumps", function()
  describe("rows, where a pump breaks the trunk", function()
    local function anywhere() return true end

    it("puts none in a trunk whose run spans no more than a pipeline may", function()
      assert.are.same({}, trunk_pumps.rows(0, 4, 319, 320, anywhere))
    end)

    it("puts one as far down as the run before it allows: that run spans the rows from the top to the row before the pump", function()
      -- Rows 0 to 319 are 320 tiles; the pump takes rows 320 and 321; the run under it goes from row 322 to 400.
      assert.are.same({320}, trunk_pumps.rows(0, 4, 400, 320, anywhere))
    end)

    it("puts one in a trunk that is one row too long, with a plain pipe left under it", function()
      -- Rows 0 to 320 are 321 tiles. The pump takes rows 318 and 319, and the pipe at row 320 is what it feeds.
      assert.are.same({318}, trunk_pumps.rows(0, 4, 320, 320, anywhere))
    end)

    it("keeps a plain pipe under the last pump, so the pump has the pipe it feeds", function()
      assert.are.same({320}, trunk_pumps.rows(0, 4, 322, 320, anywhere))
    end)

    it("puts a pump for every run that comes out too long, each as far down as the one before it allows", function()
      assert.are.same({320, 642, 964}, trunk_pumps.rows(0, 4, 1000, 320, anywhere))
    end)

    it("takes the farthest row that the check allows", function()
      local function only_the_second_of_three(at) return at % 3 == 1 end

      assert.are.same({319}, trunk_pumps.rows(0, 4, 400, 320, only_the_second_of_three))
    end)

    it("starts the first run at the top it is given, which may be above the pipe of the block", function()
      assert.are.same({310}, trunk_pumps.rows(-10, 4, 400, 320, anywhere))
    end)

    it("takes no row that has a pipe in it already: the trunk goes on down from `first`", function()
      local function only_above_first(at) return at < 310 end

      assert.has_error(function() trunk_pumps.rows(0, 310, 400, 320, only_above_first) end, "trunk_pumps: no place for a pump in a trunk of pipes too long to carry its fluid")
    end)

    it("stops when the pipe of the block is itself longer than a pipeline may be, since no pump goes in it", function()
      assert.has_error(function() trunk_pumps.rows(0, 325, 400, 320, anywhere) end, "trunk_pumps: no place for a pump in a trunk of pipes too long to carry its fluid")
    end)

    it("stops when no place can take a pump", function()
      local function nowhere() return false end

      assert.has_error(function() trunk_pumps.rows(0, 4, 400, 320, nowhere) end, "trunk_pumps: no place for a pump in a trunk of pipes too long to carry its fluid")
    end)
  end)

  describe("place_check, whether a pump may take two rows", function()
    local X, REACH = 10, 3

    local function pole_at(x, y) return {name = NAMES.pole, position = grid.position(x, y)} end
    local function pipe_at(x, y) return {name = NAMES.pipe, position = grid.position(x, y)} end
    local function tap_at(x, y) return {name = NAMES.pipe_to_ground, position = grid.position(x, y), direction = west} end

    local function check_of(...)
      return trunk_pumps.place_check({...}, NAMES, X, REACH)
    end

    it("says yes for two rows with no pipe beside them and a pole beside the trunk", function()
      local check = check_of(pole_at(X + 1, 10))

      assert.is_true(check(9))
    end)

    it("says no when an end of an underground pipe stands east of either row, for the pump would cut it off the trunk", function()
      local check = check_of(pole_at(X + 1, 10), tap_at(X + 1, 9))

      assert.are.same({false, false, true}, {check(8), check(9), check(10)})
    end)

    it("says no when a pipe stands west of either row", function()
      local check = check_of(pole_at(X + 1, 10), pipe_at(X - 1, 11))

      assert.are.same({false, false, true}, {check(10), check(11), check(12)})
    end)

    it("takes a pole the supply area of which covers part of the pump: `reach` rows from the nearer of its two rows", function()
      local check = check_of(pole_at(X + 1, 13))

      assert.are.same({true, false}, {check(9), check(8)}) -- row 13 is 3 rows under row 10, the lower row of the pump on rows 9 and 10, and 4 under row 9, that of the pump on 8 and 9
    end)

    it("takes a pole above the pump as well", function()
      local check = check_of(pole_at(X + 1, 5))

      assert.are.same({true, false}, {check(8), check(9)}) -- row 5 is 3 rows above row 8, 4 above row 9
    end)

    it("says no when no pole is in reach, however many stand further away", function()
      local check = check_of(pole_at(X + 1, 20), pole_at(X + 1, 0))

      assert.is_false(check(9))
    end)

    it("says no for a pole more tile columns away than its supply area reaches", function()
      local check = check_of(pole_at(X + 1 + REACH, 10))

      assert.is_false(check(9))
    end)

    it("takes a pole `reach` tile columns away", function()
      local check = check_of(pole_at(X + REACH, 10))

      assert.is_true(check(9))
    end)

    it("ignores the pumps and the pipes that stand elsewhere", function()
      local check = check_of(pole_at(X + 1, 10), pipe_at(X + 8, 9), {name = NAMES.pump, position = grid.position(X + 3, 9, 2, 1), direction = east})

      assert.is_true(check(9))
    end)
  end)
end)
