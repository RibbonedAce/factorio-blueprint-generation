-- spec/layout/rows/mixed_belts_spec.lua
-- The design with a belt of raw items for each chain (scripts/layout/rows/mixed_belts.lua). The trees are in
-- spec/support/rows_helpers.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local rows = require("scripts.layout.rows")
local helpers = require("spec.support.rows_helpers")

local NAMES = builders.NAMES
local north, east, south = defines.direction.north, defines.direction.east, defines.direction.south
-- The rows of the belts in one tile column, in order.
local belt_rows = builders.belt_rows
local belt_directions = builders.belt_directions
local furnaces = helpers.furnaces
local assemblers = helpers.assemblers
local named_entity_at = helpers.named_entity_at
local belts_in = helpers.belts_in

describe("rows", function()
  describe("two chains of one furnace each and an assembler that eats what they make", function()
    -- The columns, from the west: the iron furnace (columns 0 to 5: raw belt, inserters, furnace, inserters, product
    -- belt), the copper furnace (6 to 11) and the assembler (belt a in 12, inserters 13, machine 14-16, output
    -- inserters 17, product belt 18). The copper furnace has the top row of raw items, row 0, because its belt comes
    -- down further east; each furnace starts right under its own belt. Belt a runs north. The copper plates join it
    -- from the west in row 3, under the assembler; the iron plates run along row 4 and join it through the gadget
    -- (rows 4 and 5). (I the iron furnace, K the copper furnace, A the assembler, } an inserter, + a pole.)
    --
    --      10123456789012345678
    --   0 |>>>>>>>v.....^}AAA}v|
    --   1 |>v.....v}KK}v^}AAA+v|
    --   2 |.v}II}v.+KK+v^+AAA.v|
    --   3 |..+II+v.....>^......|
    --   4 |......v>>>>>>^......|
    --   5 |......>>^...........|
    local iron, copper = furnaces("iron-furnace", 1), furnaces("copper-furnace", 1)
    local root = assemblers("circuit-assembler", 1, 2, 1, {iron, copper})
    local entities, raw_stages = rows.build(root, NAMES)

    it("stands the columns side by side, the ones that make the ingredients before the one that eats them", function()
      assert.is_not_nil(named_entity_at(entities, "iron-furnace", 2, 2, 2))
      assert.is_not_nil(named_entity_at(entities, "copper-furnace", 8, 1, 2))
      assert.is_not_nil(named_entity_at(entities, "circuit-assembler", 14, 0, 3))
    end)

    it("starts every chain right under its own belt of raw items, so the columns do not start in one row", function()
      assert.are.equal(1, named_entity_at(entities, "copper-furnace", 8, 1, 2).position.y - 1) -- row 0 is its belt of raw items
      assert.are.equal(2, named_entity_at(entities, "iron-furnace", 2, 2, 2).position.y - 1) -- row 1 is its belt
    end)

    it("brings the belts of raw items in from the west edge, each along a row of its own", function()
      assert.are.same({"-1,0 east", "0,0 east", "1,0 east", "2,0 east", "3,0 east", "4,0 east", "5,0 east", "6,0 south"}, belts_in(entities, -1, 0, 6, 0))
      assert.are.same({"-1,1 east", "0,1 south"}, belts_in(entities, -1, 1, 0, 1))
    end)

    it("lists the stages fed raw items from the top row down, the one whose belt comes down furthest east first", function()
      assert.are.equal(copper, raw_stages[1])
      assert.are.equal(iron, raw_stages[2])
    end)

    it("runs belt a north along the final column, from the arc of the first product to the top row", function()
      assert.are.same({0, 1, 2, 3, 4}, belt_rows(entities, 12))
      assert.are.same({north}, belt_directions(entities, 12))
    end)

    it("brings the second product down into the side of the arc of the first, which carries on to belt a", function()
      assert.are.equal(south, named_entity_at(entities, NAMES.belt, 11, 3, 1).direction)
    end)

    it("sends the first product through the lane gadget, a stub behind the tile its belt side-loads", function()
      local gadget = belts_in(entities, 5, 4, 7, 5)

      assert.are.same({"5,4 south", "6,4 east", "7,4 east", "5,5 east", "6,5 east", "7,5 north"}, gadget)
    end)

    it("runs the first product along the row under the final column and into belt a from the west", function()
      assert.are.same({"6,4 east", "7,4 east", "8,4 east", "9,4 east", "10,4 east", "11,4 east"}, belts_in(entities, 6, 4, 11, 4))
      assert.are.equal(north, named_entity_at(entities, NAMES.belt, 12, 4, 1).direction)
    end)

    it("draws the product belt of the root along the final column", function()
      assert.are.same({0, 1, 2}, belt_rows(entities, 18))
    end)

    it("numbers every entity once", function()
      assert.has_consecutive_numbers(entities)
    end)
  end)

  describe("a raw item that goes with a made one", function()
    -- Wood is first in the recipe, so its column is the first, two wide: the belt in column 1 and a spare column 0
    -- for the gadget. (The copper furnace's column starts in column 2.) Its belt comes in along row 1, under the
    -- belt of the copper furnace, and is its own arc: down column 1, through the gadget (rows 4 and 5) and along
    -- row 4 into belt a. The cables join belt a from the west in row 3. (P the pole assembler, C the cable assembler.)
    --
    --      012345678901234567890
    --   0 |>>v...........^}PPP}v|
    --   1 |>vv}KK}v}CCC}v^}PPP+v|
    --   2 |.v.+KK+.+CCC}v^+PPP.v|
    --   3 |.v.......CCC+>^......|
    --   4 |.v>>>>>>>>>>>>^......|
    --   5 |.>>^.................|
    local wood = {raw_item = "wood"}
    local copper = furnaces("copper-furnace", 1)
    local cables = assemblers("cable-assembler", 1, 1, 2, {copper})
    local root = assemblers("pole-assembler", 1, 2, 1, {wood, cables})
    local entities, raw_stages = rows.build(root, NAMES)

    it("brings the belt of the raw item in along its own row, below the belt of the copper furnace", function()
      assert.are.same({"0,1 east", "1,1 south"}, belts_in(entities, 0, 1, 1, 1))
      assert.are.equal(copper, raw_stages[1])
      assert.are.equal(wood, raw_stages[2])
    end)

    it("runs the raw item down its column and through the gadget into belt a", function()
      assert.are.same({0, 1, 2, 3, 4, 5}, belt_rows(entities, 1)) -- row 0 is the belt of the copper furnace, passing over
      assert.are.same({"1,5 east", "2,5 east", "3,5 north"}, belts_in(entities, 1, 5, 3, 5))
      assert.are.equal(north, named_entity_at(entities, NAMES.belt, 14, 4, 1).direction)
    end)

    it("builds no machine for the raw item", function()
      local machines = 0
      for _, entity in ipairs(entities) do
        machines = machines + ((entity.name == "copper-furnace" or entity.name == "cable-assembler" or entity.name == "pole-assembler") and 1 or 0)
      end
      assert.are.equal(3, machines)
    end)

    it("starts the next column after the two columns of the raw item", function()
      assert.is_not_nil(named_entity_at(entities, "copper-furnace", 4, 1, 2))
    end)
  end)
end)
