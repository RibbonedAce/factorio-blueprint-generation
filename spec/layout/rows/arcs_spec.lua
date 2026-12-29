-- spec/layout/rows/arcs_spec.lua
-- The belts that take products into a column with several input belts (scripts/layout/rows/arcs.lua). The trees are in
-- spec/support/rows_helpers.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local rows = require("scripts.layout.rows")
local arcs = require("scripts.layout.rows.arcs")
local grid = require("scripts.core.grid")
local helpers = require("spec.support.rows_helpers")

local NAMES = builders.NAMES
local north, east, south = defines.direction.north, defines.direction.east, defines.direction.south
local count_named = builders.count_named
-- The rows of the belts in one tile column, in order.
local belt_rows = builders.belt_rows
local belt_directions = builders.belt_directions
local furnaces = helpers.furnaces
local assemblers = helpers.assemblers
local woven_assembler = helpers.woven_assembler
local gadget_assembler = helpers.gadget_assembler
local on_belt = helpers.on_belt
local tile_of = helpers.tile_of
local named_entity_at = helpers.named_entity_at
local belts_in = helpers.belts_in

describe("rows", function()
  describe("three ingredients, some of them on a second, woven input belt", function()
    -- Iron plates are alone on belt a, the inner column of the final column (G, in columns 28 to 30, its inserters in 27), which
    -- runs north under the other belts. The cables and the bricks share belt b, two columns west of it (column 24), with the
    -- taps and the poles in the column between (25): a splitter in the trunk peels off the stub of each run of rows of belt b,
    -- and the pole stands in a free tile. The belts of belt a's ingredients come first, then belt b's, whatever the recipe's
    -- order is. The cables are the head of belt b and go through the gadget (rows 8 and 9); the bricks join belt b from
    -- the west in row 7; the iron plates, alone on belt a, run under everything in row 10 without one. (B the brick furnace,
    -- A the cable assemblers, N the entrance of the underground belt of belt a, U its exit, S the splitter, x from -1.)
    --
    --      1012345678901234567890123456789012
    --   0 |>>>>>>>>>>>>>>>>>>>v......+>}GGG}v|
    --   1 |>>>>>>>v...........v}BB}v.>^}GGG+v|
    --   2 |>v.....v}CC}v}AAA}v.+BB+vSS>}GGG.v|
    --   3 |.v}II}v.+CC+.+AAA}v.....v^+U}GGG.v|
    --   4 |..+II+v.......AAA+v.....v^.>}GGG+v|
    --   5 |......v...........v.....v^>^}GGG}v|
    --   6 |......v...........v.....vSSN......|
    --   7 |......v...........v.....>^.^......|
    --   8 |......v...........v>>>>>>^.^......|
    --   9 |......v...........>>^......^......|
    --  10 |......>>>>>>>>>>>>>>>>>>>>>^......|
    local iron = furnaces("iron-furnace", 1)
    local cables = on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)}), "b")
    local bricks = on_belt(furnaces("brick-furnace", 1), "b")

    describe("one on belt a and two on belt b", function()
      local entities = rows.build(woven_assembler(2, {a = 1, b = 2}, {iron, cables, bricks}), NAMES)

      it("runs belt b north in its own column, two west of the inner column, from the arc of its head to its first splitter", function()
        assert.are.same({3, 4, 5, 7, 8, 10}, belt_rows(entities, 24)) -- the splitters stand in rows 2 and 6; row 10 is the arc of the iron plates, under belt b
      end)

      it("runs belt a north in the inner column, from the arc of the iron plates up to the entrance of its underground belt", function()
        assert.are.equal(north, named_entity_at(entities, NAMES.belt, 26, 10, 1).direction) -- the arc turns north into the head of belt a
        assert.are.equal(north, named_entity_at(entities, NAMES.belt, 26, 7, 1).direction)
        assert.are.equal("input", named_entity_at(entities, NAMES.underground, 26, 6, 1).type)
      end)

      it("turns the head of belt b through the gadget and brings the second product of belt b down into the side of its arc", function()
        assert.are.same({"17,9 east", "18,9 east", "19,9 north"}, belts_in(entities, 17, 9, 19, 9))
        assert.are.equal(east, named_entity_at(entities, NAMES.belt, 23, 8, 1).direction) -- the cables, into the head of belt b
        assert.are.equal(south, named_entity_at(entities, NAMES.belt, 23, 7, 1).direction) -- the bricks, down into the side of the arc of the cables
      end)

      it("gives a product that has its belt to itself no gadget, and runs it under the arcs of belt b", function()
        assert.are.equal(east, named_entity_at(entities, NAMES.belt, 5, 10, 1).direction)
        assert.is_nil(named_entity_at(entities, NAMES.belt, 5, 11, 1))
        assert.are.equal(east, named_entity_at(entities, NAMES.belt, 24, 10, 1).direction)
      end)

      it("stands the final column after the belts it takes from, with the inserters beside belt a", function()
        assert.is_not_nil(named_entity_at(entities, "gadget-assembler", 28, 0, 3))
      end)
    end)

    it("stands the columns of belt a before those of belt b whatever order the recipe lists them in", function()
      local first, second = furnaces("iron-furnace", 1), on_belt(furnaces("brick-furnace", 1), "b")

      local _, raw_stages = rows.build(woven_assembler(1, {a = 1, b = 2}, {second, first}), NAMES)

      assert.are.equal(second, raw_stages[1]) -- the column furthest east has the top row: belt b's, last in the row
      assert.are.equal(first, raw_stages[2])
    end)

    it("refuses a column of woven belts whose suppliers all ride belt a, which is no weave", function()
      local suppliers = {furnaces("iron-furnace", 1), furnaces("brick-furnace", 1)}

      assert.has_error(function() rows.build(woven_assembler(2, {a = 1, b = 1}, suppliers), NAMES) end,
        "rows: a column takes from woven belts only when it takes from more than one belt")
    end)
  end)

  describe("three ingredients on woven belts, one on each of three belts", function()
    -- The final column takes its belts from the woven pattern of scripts/layout/weave.lua: belt a in the inner column, next to its
    -- inserters, belt b two columns west of it (with the column of the taps between) and belt c four columns west. The
    -- belts come up from the arcs, as the long-handed belt b did, and end under the first tile of the pattern. Three belts
    -- need the medium pole.
    local medium = builders.medium_pole_names()
    local iron = furnaces("iron-furnace", 1)
    local cables = on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)}), "b")
    local bricks = on_belt(furnaces("brick-furnace", 1), "c")
    local entities = rows.build(woven_assembler(2, {a = 1, b = 1, c = 1}, {iron, cables, bricks}), medium)

    -- The tile column of the inner column of the final column: its machines start two columns east of it.
    local function inner_column()
      for _, entity in ipairs(entities) do
        if entity.name == "gadget-assembler" then
          return tile_of(entity, 3).x - 2
        end
      end
    end

    -- The row of the lowest entity of a kind in a tile column (the first of its belt, which the belts come up to): `kind` is
    -- "splitter", with its west tile in the column, or "underground".
    local function lowest(column, kind)
      local row = -math.huge
      for _, entity in ipairs(entities) do
        if kind == "splitter" and entity.name == NAMES.splitter and entity.position.x == column + 1 then
          row = math.max(row, math.floor(entity.position.y))
        elseif kind == "underground" and entity.name == NAMES.underground and tile_of(entity, 1).x == column then
          row = math.max(row, tile_of(entity, 1).y)
        end
      end
      return row
    end

    -- Whether a belt that runs north stands in the tile column in the row: the top of a riser.
    local function riser_at(column, row)
      local belt = named_entity_at(entities, NAMES.belt, column, row, 1)
      return belt ~= nil and belt.direction == north
    end

    it("ends the belt of the ingredients of belt b under a splitter two columns west of the inner column", function()
      local column = inner_column() - 2

      assert.is_true(riser_at(column, lowest(column, "splitter") + 1))
    end)

    it("ends the belt of the ingredients of belt c under a splitter four columns west of the inner column", function()
      local column = inner_column() - 4

      assert.is_true(riser_at(column, lowest(column, "splitter") + 1))
    end)

    it("ends the belt of the ingredients of belt a under the entrance of the underground belt that goes under the other belts", function()
      local column = inner_column()

      assert.is_true(riser_at(column, lowest(column, "underground") + 1))
    end)

    it("stands the final column east of the belts, with the six input inserters of its two machines beside belt a", function()
      local inserters = 0
      for _, entity in ipairs(entities) do
        if entity.name == NAMES.inserter and tile_of(entity, 1).x == inner_column() + 1 then
          inserters = inserters + 1
        end
      end

      assert.are.equal(6, inserters)
    end)

    it("refuses the small pole, whose poles do not reach the inserters of three belts in every row", function()
      local suppliers = {furnaces("iron-furnace", 1), on_belt(furnaces("brick-furnace", 1), "b"), on_belt(furnaces("copper-furnace", 1), "c")}

      assert.has_error(function() rows.build(woven_assembler(2, {a = 1, b = 1, c = 1}, suppliers), NAMES) end)
    end)
  end)

  describe("an arc under a chain whose belt ends in its last row", function()
    -- A gadget of iron plates, cables and slabs. The cables and the slabs ride belt b, the cables first: their arc passes under the chain of the slabs,
    -- which is bricks, then presses (the tallest step), then the slabs. The belt of bricks, which the presses take from, stops at the last input
    -- inserter, and that is in the last row of the chain when the presses are an even number: the second press of a pair has its inserter in its
    -- bottom row. An arc right under the chain would be fed by that belt, so it runs one row lower; when the presses are odd the belt stops two rows
    -- short and the arc stays right under the chain.
    local function gadget(presses)
      local iron = furnaces("iron-furnace", 1)
      local cables = on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)}), "b")
      local pressed = assemblers("press-assembler", presses, 1, 1, {furnaces("brick-furnace", 1)})
      local slabs = on_belt(assemblers("slab-assembler", 1, 1, 1, {pressed}), "b")
      return woven_assembler(1, {a = 1, b = 2}, {iron, cables, slabs})
    end

    describe("with two presses", function()
      -- The belt of bricks is column 23; the presses are in rows 1 to 6 and the slabs' belt, column 35, comes down into the side of the arc.
      local entities = rows.build(gadget(2), NAMES)

      it("ends the belt of bricks in the last row of the presses", function()
        assert.are.equal(south, named_entity_at(entities, NAMES.belt, 23, 6, 1).direction)
      end)

      it("leaves the row under the end of that belt empty", function()
        assert.is_nil(named_entity_at(entities, NAMES.belt, 23, 7, 1))
      end)

      it("runs the arc of the cables one row lower, under the empty row", function()
        assert.are.equal(east, named_entity_at(entities, NAMES.belt, 23, 8, 1).direction)
      end)

      it("brings the belt of the slabs down into the side of that arc", function()
        assert.are.equal(south, named_entity_at(entities, NAMES.belt, 35, 7, 1).direction)
        assert.are.equal(east, named_entity_at(entities, NAMES.belt, 35, 8, 1).direction)
      end)
    end)

    describe("with three presses", function()
      -- The presses are in rows 1 to 9, and the belt of bricks stops at their last inserter, in row 7.
      local entities = rows.build(gadget(3), NAMES)

      it("stops the belt of bricks two rows short of the last row of the presses", function()
        assert.are.equal(south, named_entity_at(entities, NAMES.belt, 23, 7, 1).direction)
        assert.is_nil(named_entity_at(entities, NAMES.belt, 23, 8, 1))
      end)

      it("runs the arc of the cables right under the presses", function()
        assert.is_nil(named_entity_at(entities, NAMES.belt, 23, 9, 1))
        assert.are.equal(east, named_entity_at(entities, NAMES.belt, 23, 10, 1).direction)
      end)
    end)
  end)

  describe("the first row an arc may take under a column", function()
    -- A column whose block has four rows, 0 to 3, so that its `bottom` is row 4.
    local function floor_of(entities)
      local columns = {{block = {height = 4, entities = entities}, bottom = 4}}
      arcs.mark_floors(columns, NAMES)
      return columns[1].arc_floor
    end

    local function belt(row, direction)
      return {name = NAMES.belt, position = grid.position(0, row), direction = direction}
    end

    local function underground(row, kind)
      return {name = NAMES.underground, type = kind, position = grid.position(0, row), direction = south}
    end

    it("is the row under the block when no belt of the block ends in its last row", function()
      assert.are.equal(4, floor_of({belt(1, south), belt(2, south)}))
    end)

    it("is one row lower when a belt that runs south stands in the last row of the block", function()
      assert.are.equal(5, floor_of({belt(2, south), belt(3, south)}))
    end)

    it("is the row under the block for a belt in the last row that runs along it or north, which puts nothing on the row under", function()
      assert.are.equal(4, floor_of({belt(3, east)}))
      assert.are.equal(4, floor_of({belt(3, north)}))
    end)

    it("is one row lower for the exit of an underground belt that runs south in the last row, and not for its entrance", function()
      assert.are.equal(5, floor_of({underground(3, "output")}))
      assert.are.equal(4, floor_of({underground(3, "input")}))
    end)

    it("is given to the columns that have a block only", function()
      local columns = {{kind = "raw", raw_row = 0}, {block = {height = 2, entities = {}}, bottom = 2}}
      arcs.mark_floors(columns, NAMES)
      assert.is_nil(columns[1].arc_floor)
      assert.are.equal(2, columns[2].arc_floor)
    end)
  end)

  describe("the numbers of the entities", function()
    -- A `pairs` that gives the keys in the order of their text, from the first or from the last. Plain Lua gives them in an order
    -- that changes from run to run.
    local function sorted_pairs(backward)
      local plain_pairs = pairs
      return function(list)
        local keys = {}
        for key in plain_pairs(list) do
          keys[#keys + 1] = key
        end
        table.sort(keys, function(first, second)
          if backward then
            first, second = second, first
          end
          return tostring(first) < tostring(second)
        end)
        local index = 0
        return function()
          index = index + 1
          local key = keys[index]
          if key ~= nil then
            return key, list[key]
          end
        end
      end
    end

    local function built_with(backward)
      local suppliers = {furnaces("iron-furnace", 1), on_belt(furnaces("brick-furnace", 1), "b"), on_belt(furnaces("copper-furnace", 1), "c")}
      local root = woven_assembler(2, {a = 1, b = 1, c = 1}, suppliers)
      return builders.with_replaced(_G, "pairs", sorted_pairs(backward), function()
        return (rows.build(root, builders.medium_pole_names()))
      end)
    end

    it("does not depend on the order pairs gives, for a column with three woven belts", function()
      assert.are.same(built_with(false), built_with(true))
    end)
  end)

  describe("three ingredients, some of them on a second input belt that long-handed inserters reach", function()
    -- For a blueprint that cannot weave its belts. Iron plates are alone on belt a. The cables and the bricks share belt b,
    -- one column west of belt a (column 24 and 25), which the long-handed inserters of the final column (G, in column 26)
    -- reach over belt a. The belts of belt a's ingredients come first, then belt b's, whatever the recipe's order is. The
    -- cables are the head of belt b and go through the gadget (rows 7 and 8); the bricks join belt b from the west in row 6;
    -- the iron plates, alone on belt a, run under everything in row 9 without one. (B the brick furnace, ] a long-handed
    -- inserter.)
    --
    --      101234567890123456789012345678901
    --   0 |>>>>>>>>>>>>>>>>>>>v......^}GGG}v|
    --   1 |>>>>>>>v...........v}BB}v^^]GGG+v|
    --   2 |>v.....v}CC}v}CCC}v.+BB+v^^+GGG.v|
    --   3 |.v}II}v.+CC+.+CCC}v.....v^^+GGG.v|
    --   4 |..+II+v.......CCC+v.....v^^]GGG+v|
    --   5 |......v...........v.....v^^}GGG}v|
    --   6 |......v...........v.....>^^......|
    --   7 |......v...........v>>>>>>^^......|
    --   8 |......v...........>>^.....^......|
    --   9 |......>>>>>>>>>>>>>>>>>>>>^......|
    local iron = furnaces("iron-furnace", 1)
    local cables = on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)}), "b")
    local bricks = on_belt(furnaces("brick-furnace", 1), "b")

    describe("one on belt a and two on belt b", function()
      local entities = rows.build(gadget_assembler(2, {iron, cables, bricks}), NAMES)

      it("runs belt a north from the arc of its head to the top row, and belt b north from there to the first long-handed inserter", function()
        assert.are.same({0, 1, 2, 3, 4, 5, 6, 7, 8, 9}, belt_rows(entities, 25))
        assert.are.same({1, 2, 3, 4, 5, 6, 7, 9}, belt_rows(entities, 24)) -- row 9 is the arc of the iron plates, under belt b
        assert.are.same({north}, belt_directions(entities, 25))
      end)

      it("lets the long-handed inserters of the final column reach belt b over belt a", function()
        assert.is_not_nil(named_entity_at(entities, NAMES.long_inserter, 26, 1, 1)) -- the first machine's plain inserter is in row 0, its long-handed one under it
        assert.is_not_nil(named_entity_at(entities, NAMES.long_inserter, 26, 4, 1)) -- the second machine's, in its bottom rows 4 and 5, are long then plain
      end)

      it("turns the head of belt b through the gadget and brings the second product of belt b down into the side of its arc", function()
        assert.are.same({"17,8 east", "18,8 east", "19,8 north"}, belts_in(entities, 17, 8, 19, 8))
        assert.are.equal(east, named_entity_at(entities, NAMES.belt, 23, 7, 1).direction) -- the cables, into the head of belt b
        assert.are.equal(south, named_entity_at(entities, NAMES.belt, 23, 6, 1).direction) -- the bricks, down into the side of the arc of the cables
      end)

      it("gives a product that has its belt to itself no gadget, and runs it under the arcs of belt b", function()
        assert.are.equal(east, named_entity_at(entities, NAMES.belt, 5, 9, 1).direction)
        assert.is_nil(named_entity_at(entities, NAMES.belt, 5, 10, 1))
        assert.are.equal(east, named_entity_at(entities, NAMES.belt, 24, 9, 1).direction)
      end)

      it("stands the final column after belt a, with belt b in the column west of it", function()
        assert.is_not_nil(named_entity_at(entities, "gadget-assembler", 27, 0, 3))
      end)

      it("draws no splitter, since nothing is woven", function()
        assert.are.equal(0, count_named(entities, NAMES.splitter))
      end)
    end)

    it("stands the columns of belt a before those of belt b whatever order the recipe lists them in", function()
      local first, second = furnaces("iron-furnace", 1), on_belt(furnaces("brick-furnace", 1), "b")

      local _, raw_stages = rows.build(gadget_assembler(1, {second, first}), NAMES)

      assert.are.equal(second, raw_stages[1]) -- the column furthest east has the top row: belt b's, last in the row
      assert.are.equal(first, raw_stages[2])
    end)

    it("refuses a column with a third belt, which long-handed inserters do not reach", function()
      local suppliers = {iron, cables, on_belt(furnaces("copper-furnace", 1), "c")}

      assert.has_error(function() rows.build(gadget_assembler(2, suppliers), NAMES) end, "rows: a column takes from three belts only when they are woven")
    end)
  end)
end)
