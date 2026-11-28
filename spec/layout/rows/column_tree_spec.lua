-- spec/layout/rows/column_tree_spec.lua
-- Where the columns of a row stand (scripts/layout/rows/column_tree.lua). The trees are in spec/support/rows_helpers.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local rows = require("scripts.layout.rows")
local helpers = require("spec.support.rows_helpers")

local NAMES = builders.NAMES
local north, east, south = defines.direction.north, defines.direction.east, defines.direction.south
local entities_named = builders.entities_named
-- The rows of the belts in one tile column, in order.
local belt_rows = builders.belt_rows
local furnaces = helpers.furnaces
local crowded_furnaces = helpers.crowded_furnaces
local assemblers = helpers.assemblers
local named_entity_at = helpers.named_entity_at
local belts_in = helpers.belts_in

describe("rows", function()
  describe("a chain whose first column has a row of poles above its furnaces", function()
    -- The iron chain's belt of raw items comes in along row 1; the chain starts in row 2 with the row of poles, and its
    -- own belt starts in row 3, so the belt of raw items needs a tile in row 2 to reach it (columns -1 to 5):
    --
    --      10123456
    --   1 |>v.....v
    --   2 |.v+..+..
    --   3 |.v}II.v.
    --   4 |.v}II}v>
    it("runs the belt of raw items down through the row of poles into the belt of the chain", function()
      local root = assemblers("circuit-assembler", 1, 2, 1, {crowded_furnaces("iron-furnace", 1), furnaces("copper-furnace", 1)})

      local entities = rows.build(root, NAMES)

      assert.are.same({0, 1, 2, 3, 4}, belt_rows(entities, 0)) -- row 0 is the belt of the copper furnace, passing over
      assert.are.equal(south, named_entity_at(entities, NAMES.belt, 0, 2, 1).direction) -- the tile in the row of poles
    end)
  end)

  describe("two chains of which the first is much taller", function()
    -- Four furnaces and a cable assembler make the cables, which are first in the recipe, so the gadget is theirs
    -- and they stand west of the iron furnace. The arc of the cables runs deeper than the arc of the iron plates, which
    -- they would cross otherwise: the iron plates turn into belt a in row 3, the cables in row 4 (rows 4 and 5).
    --
    --      10123456789012345678901234
    --   0 |>>>>>>>>>>>>>v.....^}AAA}v|
    --   1 |>v...........v}II}v^}AAA+v|
    --   2 |.v}KK}^}CCC}v.+II+v^+AAA.v|
    --   3 |.v+KK+^+CCC}v.....>^......|
    --   4 |.v.KK.^.CCC+v>>>>>>^......|
    --   5 |.v}KK}^.....>>^...........|
    --   (the furnaces of the cables go down to row 9)
    local cables = assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 4)})
    local root = assemblers("circuit-assembler", 1, 2, 1, {cables, furnaces("iron-furnace", 1)})
    local entities = rows.build(root, NAMES)

    it("runs the arc of the first product, which has the gadget, deeper than the arc of the second", function()
      assert.are.equal(south, named_entity_at(entities, NAMES.belt, 17, 3, 1).direction) -- the cables, down into the arc of the iron plates
      assert.are.same({"12,4 east", "13,4 east"}, belts_in(entities, 12, 4, 13, 4)) -- the stub and the tile the cables side-load
      assert.are.equal(north, named_entity_at(entities, NAMES.belt, 13, 5, 1).direction)
    end)

    it("starts the final column in row 0, where no belt of raw items passes over it", function()
      assert.is_not_nil(named_entity_at(entities, "circuit-assembler", 20, 0, 3))
    end)
  end)

  describe("a column that eats what other columns make, inside another", function()
    -- A circuit (columns 12 to 18) is one of the two ingredients of an outer assembler, with a brick furnace beside
    -- it. The belt of raw items of the bricks comes down in column 19 and passes over the circuit's column in row 0,
    -- so the circuit's assembler starts in row 2, one row lower than that: belt a ends in row 2, and row 1 is free,
    -- so its end does not point into the belt of raw items. (B the brick furnace, O the outer assembler.)
    --
    --      101234567890123456789012345678901
    --   0 |>>>>>>>>>>>>>>>>>>>>v.....^}OOO}v|
    --   1 |>>>>>>>v............v}BB}v^}OOO+v|
    --   2 |>v.....v}CC}v^}AAA}v.+BB+v^+OOO.v|
    --   3 |.v}II}v.+CC+v^}AAA+v.....>^......|
    --   4 |..+II+v.....v^+AAA.v>>>>>>^......|
    --   5 |......v.....>^.....>>^...........|
    --   6 |......v>>>>>>^...................|
    --   7 |......>>^........................|
    local inner = assemblers("circuit-assembler", 1, 2, 1, {furnaces("iron-furnace", 1), furnaces("copper-furnace", 1)})
    local root = assemblers("outer-assembler", 1, 2, 1, {inner, furnaces("brick-furnace", 1)})
    local entities = rows.build(root, NAMES)

    it("starts it under the belts of raw items that pass over it, and one row lower", function()
      assert.is_not_nil(named_entity_at(entities, "circuit-assembler", 14, 2, 3))
    end)

    it("does not let belt a end with its tail pointing into the side of a belt of raw items", function()
      assert.are.equal(north, named_entity_at(entities, NAMES.belt, 12, 2, 1).direction)
      assert.is_nil(named_entity_at(entities, NAMES.belt, 12, 1, 1))
    end)

    it("starts a chain right under its own belt of raw items, whatever passes over the columns beside it", function()
      assert.is_not_nil(named_entity_at(entities, "copper-furnace", 8, 2, 2)) -- its belt comes in along row 1
    end)

    it("runs the arc of a column deeper than the arcs of the columns east of it", function()
      assert.are.equal(south, named_entity_at(entities, NAMES.belt, 24, 3, 1).direction) -- the bricks, down into the arc of the circuit
      assert.are.equal(east, named_entity_at(entities, NAMES.belt, 24, 4, 1).direction) -- the circuit, under them
    end)
  end)

  describe("the recipe of the machines", function()
    it("sets the recipe of the machines of every column, and none on the furnaces", function()
      local cables = assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)})
      cables.recipe = "copper-cable"
      local root = assemblers("circuit-assembler", 1, 2, 1, {furnaces("iron-furnace", 1), cables})
      root.recipe = "electronic-circuit"

      local entities = rows.build(root, NAMES)

      local recipes = {}
      for _, entity in ipairs(entities) do
        if entity.recipe then
          recipes[#recipes + 1] = entity.name .. " " .. entity.recipe
        end
      end
      table.sort(recipes)
      assert.are.same({"cable-assembler copper-cable", "circuit-assembler electronic-circuit"}, recipes)
    end)
  end)

  describe("a stage with no more than one made ingredient at each step", function()
    it("builds the same entities as a chain of columns", function()
      local furnace_column = furnaces("stone-furnace", 7)
      local assembler_column = assemblers("assembling-machine-1", 2, 2, 2, {furnace_column})

      local entities, raw_stages = rows.build(assembler_column, NAMES)

      local expected = layout.build_chain({furnace_column, assembler_column}, NAMES)
      assert.are.same(expected, entities)
      assert.are.same({furnace_column}, raw_stages)
    end)

    it("builds a stage fed raw items on its own", function()
      local column = furnaces("stone-furnace", 3)

      local entities, raw_stages = rows.build(column, NAMES)

      assert.are.same(layout.build_chain({column}, NAMES), entities)
      assert.are.same({column}, raw_stages)
    end)

    it("builds a chain that starts from a stage with two made ingredients: its column stands beside the column that takes them", function()
      local fork = assemblers("circuit-assembler", 1, 2, 1, {furnaces("iron-furnace", 1), furnaces("copper-furnace", 1)})
      local above_the_fork = assemblers("box-assembler", 1, 1, 1, {fork})

      local entities = rows.build(above_the_fork, NAMES)

      assert.are.equal(1, #entities_named(entities, "box-assembler"))
    end)
  end)

  describe("the width of the blueprint", function()
    -- The point of the layout: the recipe fixes the width, and the rate only makes the columns taller.
    local function columns_spanned(entities)
      local first, last = math.huge, -math.huge
      for _, entity in ipairs(entities) do
        first, last = math.min(first, entity.position.x), math.max(last, entity.position.x)
      end
      return first, last
    end

    local function circuits(iron_count, copper_count, cable_count, circuit_count)
      local cables = assemblers("cable-assembler", cable_count, 1, 2, {furnaces("copper-furnace", copper_count)})
      return assemblers("circuit-assembler", circuit_count, 2, 1, {furnaces("iron-furnace", iron_count), cables})
    end

    it("stays the same when the rate asks for more machines in every column", function()
      local small = rows.build(circuits(1, 1, 1, 1), NAMES)
      local large = rows.build(circuits(6, 8, 3, 4), NAMES)

      local small_first, small_last = columns_spanned(small)
      local large_first, large_last = columns_spanned(large)
      assert.are.same({small_first, small_last}, {large_first, large_last})
    end)

    it("gets taller when the rate asks for more machines", function()
      local small = rows.build(circuits(1, 1, 1, 1), NAMES)
      local large = rows.build(circuits(6, 8, 3, 4), NAMES)

      local function lowest(entities)
        local row = -math.huge
        for _, entity in ipairs(entities) do
          row = math.max(row, entity.position.y)
        end
        return row
      end
      assert.is_true(lowest(large) > lowest(small))
    end)
  end)
end)
