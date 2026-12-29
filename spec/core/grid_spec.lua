-- spec/core/grid_spec.lua
-- A tile is the top-left tile an entity covers; a position is its centre.
-- The expected numbers are written out by hand, so a mistake in grid.lua cannot
-- hide behind the same mistake elsewhere.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local grid = require("scripts.core.grid")

describe("grid", function()
  describe("position", function()
    it("centres a small entity half a tile in from its tile's edges", function()
      local position = grid.position(0, 0)

      assert.are.same({x = 0.5, y = 0.5}, position)
    end)

    it("keeps the half-tile offset when the tile is further along", function()
      local position = grid.position(4, 7)

      assert.are.same({x = 4.5, y = 7.5}, position)
    end)

    it("centres an entity on the corner its tiles share when it is two tiles wide", function()
      local position = grid.position(2, 0, 2, 2)

      assert.are.same({x = 3, y = 1}, position)
    end)

    it("centres an entity on its middle tile when it is three tiles wide", function()
      local position = grid.position(10, 20, 3, 3)

      assert.are.same({x = 11.5, y = 21.5}, position)
    end)

    it("centres an entity half a tile across and a tile down when it is one wide and two tall", function()
      local position = grid.position(1, 1, 1, 2)

      assert.are.same({x = 1.5, y = 2}, position)
    end)

    it("works the same way when the tiles are negative", function()
      local position = grid.position(-3, -1)

      assert.are.same({x = -2.5, y = -0.5}, position)
    end)
  end)

  describe("top_left_tile", function()
    it("finds the tile of a one-tile entity from its centre", function()
      local tile = grid.top_left_tile({x = 0.5, y = 0.5})

      assert.are.same({x = 0, y = 0}, tile)
    end)

    it("finds the top-left tile of a two-tile entity from its centre", function()
      local tile = grid.top_left_tile({x = 3, y = 1}, 2, 2)

      assert.are.same({x = 2, y = 0}, tile)
    end)

    it("gives a tile with a fraction when the entity is centred off the grid", function()
      local tile = grid.top_left_tile({x = 1.25, y = 0.5})

      assert.are.same({x = 0.75, y = 0}, tile)
    end)

    it("gives back the same tile after converting to a position and back, for any size", function()
      local position = grid.position(6, 9, 3, 2)

      local tile = grid.top_left_tile(position, 3, 2)

      assert.are.same({x = 6, y = 9}, tile)
    end)
  end)

  describe("key", function()
    it("is the same number for a tile written as 3 and as 3.0", function()
      assert.are.equal(grid.key(3, -2), grid.key(3.0, -2.0))
    end)

    it("names different tiles by different numbers, for the whole and half numbers of a blueprint, below and above zero", function()
      local seen, count = {}, 0
      for x = -300, 300, 0.5 do
        for y = -300, 300, 0.5 do
          seen[grid.key(x, y)] = true
          count = count + 1
        end
      end

      local distinct = 0
      for _ in pairs(seen) do
        distinct = distinct + 1
      end

      assert.are.equal(count, distinct)
    end)
  end)

  describe("taken_tiles", function()
    it("marks every tile an entity covers, from its top-left tile", function()
      local furnace = {name = "furnace", position = grid.position(2, 3, 2, 2)}

      local taken = grid.taken_tiles({furnace}, function() return 2, 2 end)

      assert.are.same({[grid.key(2, 3)] = true, [grid.key(3, 3)] = true, [grid.key(2, 4)] = true, [grid.key(3, 4)] = true}, taken)
    end)

    it("asks for the size of each entity separately", function()
      local belt = {name = "belt", position = grid.position(0, 0)}
      local splitter = {name = "splitter", position = grid.position(5, 5, 2, 1)}
      local function size_of(entity)
        if entity.name == "splitter" then
          return 2, 1
        end
        return 1, 1
      end

      local taken = grid.taken_tiles({belt, splitter}, size_of)

      assert.are.same({[grid.key(0, 0)] = true, [grid.key(5, 5)] = true, [grid.key(6, 5)] = true}, taken)
    end)

    it("covers the tiles of a 3x3 machine and of one whose centre is below zero", function()
      local machine = {name = "machine", position = grid.position(-4, -3, 3, 3)}

      local taken = grid.taken_tiles({machine}, function() return 3, 3 end)

      local expected = {}
      for x = -4, -2 do
        for y = -3, -1 do
          expected[grid.key(x, y)] = true
        end
      end
      assert.are.same(expected, taken)
    end)
  end)

  describe("add_taken_tiles", function()
    it("adds the tiles of the entities from a place on, to the set it is given, and gives the set", function()
      local first = {name = "belt", position = grid.position(0, 0)}
      local second = {name = "belt", position = grid.position(1, 0)}
      local taken = {[grid.key(9, 9)] = true}

      local given = grid.add_taken_tiles(taken, {first, second}, 2, function() return 1, 1 end)

      assert.are.equal(taken, given)
      assert.are.same({[grid.key(9, 9)] = true, [grid.key(1, 0)] = true}, taken)
    end)
  end)
end)
