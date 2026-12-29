-- spec/layout/builder/machines_fluid_spec.lua
-- The pipe of the machines that take a fluid (scripts/layout/builder/machines.lua). Positions are tiles, as in spec/layout_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.core.grid")
local picture = require("spec.support.picture")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.layout_helpers")

local NAMES = builders.NAMES
local entities_named = builders.entities_named
local with_supplies = helpers.with_supplies
local items_by_row = helpers.items_by_row
local tiles_of = helpers.tiles_of
local directions_of = helpers.directions_of
local wires_of = helpers.wires_of

describe("layout", function()
  describe("machines that take a fluid: an underground pipe in the middle row of the input side", function()
    -- The machines face west, since the fluid connection of a machine is in the middle of the side it faces. An underground
    -- pipe goes from the tile beside each machine (its end that opens east, `e`) under the belts to the end that opens west
    -- (`w`), which a trunk of pipes (`=`) joins, so the middle row of the input side is the pipe's, and the inserters stand in the
    -- top and the bottom row. The pictures show the columns -3 to 5: -3 and -2 the trunk of the pipes (and the trunk of belt b,
    -- below), -1 the ends that open west and the poles, 0 the input belt, 1 the input inserters and the ends that open east,
    -- 2 to 4 the machine and 5 the output inserters. The pictures of two belts are drawn the way those belts run, north.
    local names = builders.medium_pole_names()
    local MACHINE = NAMES.machine
    local west = defines.direction.west
    local TWO = {a = 1, b = 1}

    local function shape_of(inserters, belts)
      return {machine_size = 3, input_inserters = inserters, input_belts = belts, output_inserters = 2, fluid_input = true}
    end

    local function block_of(count, shape, pole_names)
      return layout.chain_block({{machine_count = count, machine = MACHINE, shape = shape, suppliers = {}}}, pole_names or names, {product_belt = true})
    end

    local function drawn(block, last_row)
      return picture.draw(block.entities, {[MACHINE] = {size = 3, glyph = "M"}}, -3, 0, 5, last_row)
    end

    describe("one input belt, with one or two inserters for every machine", function()
      it("draws three machines with one inserter each: the second machine's in its bottom row, the third's in its top row", function()
        local block = block_of(3, shape_of(1))

        assert.are.same({
          ".=.v}MMM}",
          ".=wveMMM}",
          ".=.v.MMM+",
          ".=+v.MMM.",
          ".=wveMMM}",
          ".=.v}MMM}",
          ".=.v}MMM}",
          ".=w.eMMM}",
          ".....MMM+",
        }, drawn(block, 8))
      end)

      it("draws three machines with two inserters each: one in the top and one in the bottom row", function()
        local block = block_of(3, shape_of(2))

        assert.are.same({
          ".=.v}MMM}",
          ".=wveMMM}",
          ".=.v}MMM+",
          ".=+v}MMM.",
          ".=wveMMM}",
          ".=.v}MMM}",
          ".=.v}MMM}",
          ".=wveMMM}",
          "..+v}MMM+",
        }, drawn(block, 8))
      end)

      it("draws the poles beside the belt for a small pole, which reaches two rows, nearer each other", function()
        local block = block_of(3, shape_of(2), NAMES)

        assert.are.same({
          ".=.v}MMM}",
          ".=wveMMM}",
          ".=+v}MMM+",
          ".=.v}MMM+",
          ".=wveMMM}",
          ".=.v}MMM}",
          ".=+v}MMM}",
          ".=wveMMM}",
          "...v}MMM+",
        }, drawn(block, 8))
      end)

      it("draws one machine: the belt ends in its top row, the pipe in its middle row, a pole in its bottom row", function()
        local block = block_of(1, shape_of(1))

        assert.are.same({
          ".=.v}MMM}",
          ".=w.eMMM}",
          "..+..MMM+",
        }, drawn(block, 2))
      end)

      it("keeps the poles beside the belt within a wire of each other when the inserters stand far apart: nine rows for a medium pole", function()
        local block = block_of(5, shape_of(1))

        assert.are.same({
          ".=.v}MMM}",
          ".=wveMMM}",
          ".=.v.MMM+",
          ".=+v.MMM.",
          ".=wveMMM}",
          ".=.v}MMM}",
          ".=.v}MMM}",
          ".=wveMMM}",
          ".=.v.MMM+",
          ".=.v.MMM.",
          ".=wveMMM}",
          ".=.v}MMM}",
          ".=+v}MMM}",
          ".=w.eMMM}",
          ".....MMM+",
        }, drawn(block, 14))
      end)

      it("faces the machines west", function()
        local block = block_of(2, shape_of(1))

        assert.are.same({west, west}, directions_of(entities_named(block.entities, MACHINE)))
      end)

      it("stands the end of an underground pipe that opens east in the tile beside the middle of every machine", function()
        local block = block_of(2, shape_of(1))

        local ends = {}
        for _, piece in ipairs(entities_named(block.entities, NAMES.pipe_to_ground)) do
          if piece.direction == defines.direction.east then
            ends[#ends + 1] = grid.top_left_tile(piece.position)
          end
        end

        assert.are.same({{x = 1, y = 1}, {x = 1, y = 4}}, ends)
      end)

      it("stands the end that opens west in the column of the poles, the other side of the belt", function()
        local block = block_of(2, shape_of(1))

        local ends = {}
        for _, piece in ipairs(entities_named(block.entities, NAMES.pipe_to_ground)) do
          if piece.direction == west then
            ends[#ends + 1] = grid.top_left_tile(piece.position)
          end
        end

        assert.are.same({{x = -1, y = 1}, {x = -1, y = 4}}, ends)
      end)

      it("runs the trunk of pipes from the first row to the middle row of the last machine", function()
        local block = block_of(2, shape_of(1))

        assert.are.same({{x = -2, y = 0}, {x = -2, y = 1}, {x = -2, y = 2}, {x = -2, y = 3}, {x = -2, y = 4}}, tiles_of(entities_named(block.entities, NAMES.pipe)))
      end)

      it("is as tall as its machines", function()
        local block = block_of(3, shape_of(2))

        assert.are.equal(9, block.height)
      end)

      it("says where the trunk of pipes starts: two columns west of the belt, in the first row", function()
        local block = block_of(3, shape_of(2))

        assert.are.same({column = -2, row = 0}, block.pipe_trunk)
      end)

      it("says no trunk of pipes for a column that takes no fluid", function()
        local shape = shape_of(2)
        shape.fluid_input = nil

        local block = block_of(3, shape)

        assert.is_nil(block.pipe_trunk)
      end)

      it("says no rows for belts to end on, since no belt is woven", function()
        local block = block_of(3, shape_of(2))

        assert.is_nil(block.trunk_rows)
      end)

      it("refuses a column with a long-handed inserter, which would stand in the row of the pipe", function()
        local stage = {machine_count = 2, machine = MACHINE, shape = {machine_size = 3, input_inserters = 1, long_inserters = 1, output_inserters = 2, fluid_input = true}, suppliers = {}}

        assert.has_error(function() layout.chain_block({stage}, names, {product_belt = true}) end, "layout: machines that take a fluid have no long-handed inserters")
      end)

      it("refuses a column whose poles stand beside the output side alone", function()
        local shape = shape_of(1)
        shape.powered_from_output = true
        local stage = {machine_count = 2, machine = MACHINE, shape = shape, suppliers = {}}

        assert.has_error(function() layout.chain_block({stage}, builders.merged(names, {pole_supply_distance = 4.5}), {product_belt = true}) end, "layout: a fluid does not go with another weave")
      end)

      it("refuses a column built wide, whose second input belt is woven already", function()
        local shape = shape_of(1)
        shape.second_input_belt = true
        local stage = {machine_count = 2, machine = MACHINE, shape = shape, suppliers = {}}

        assert.has_error(function() layout.chain_block({stage}, names, {product_belt = true}) end, "layout: a fluid does not go with another weave")
      end)

      it("refuses a column with a belt of fuel, which is woven with the belt before it", function()
        local shape = shape_of(1)
        shape.fuel_belt = true
        local stage = {machine_count = 2, machine = MACHINE, shape = shape, suppliers = {}}

        assert.has_error(function() layout.chain_block({stage}, names, {product_belt = true}) end, "layout: a fluid does not go with another weave")
      end)

      it("refuses poles that reach one row, which is too short to reach the inserters from the column of the pipes", function()
        local stage = {machine_count = 2, machine = MACHINE, shape = shape_of(1), suppliers = {}}

        assert.has_error(function() layout.chain_block({stage}, builders.merged(names, {pole_supply_distance = 1.5}), {product_belt = true}) end,
          "input_side: a pole in the tunnel column has to reach the inserters, 2 columns away")
      end)

      it("refuses a machine that is not 3 x 3, which has no fluid connection in the middle row of a 2-row side", function()
        local stage = {machine_count = 2, machine = MACHINE, shape = {machine_size = 2, input_inserters = 1, output_inserters = 1, fluid_input = true}, suppliers = {}}

        assert.has_error(function() layout.chain_block({stage}, names, {product_belt = true}) end, "layout: a fluid is taken in by 3 x 3 machines")
      end)

      it("refuses a column after another, whose input belt is the output belt of the one before it", function()
        local first = {machine_count = 2, machine = MACHINE, shape = {machine_size = 3, input_inserters = 1, output_inserters = 2}, suppliers = {}}
        local second = {machine_count = 2, machine = MACHINE, shape = shape_of(1), suppliers = {}}

        assert.has_error(function() layout.chain_block({first, second}, names, {product_belt = true}) end,
          "layout: the pipes of a fluid come from outside the column, not from the column before it")
      end)

      it("joins the poles beside the belt to the first pole beside the output side, and the poles of each side to each other", function()
        local block = block_of(3, shape_of(1))

        assert.are.same({"(-1,3)--(5,2)", "(5,2)--(5,8)"}, wires_of(block))
      end)
    end)

    describe("two input belts, one inserter on each: belt b goes in and out of the column beside belt a", function()
      it("draws two machines: belt a under belt b, which turns in and out of the column of the inserters' belt", function()
        local block = block_of(2, shape_of(2, TWO))

        assert.are.same({
          "...+.....",
          "=..U}MMM}",
          "=w..eMMM}",
          "=.^<}MMM+",
          "=.>^}MMM.",
          "=w.+eMMM}",
          "...N}MMM}",
        }, drawn(block, 6))
      end)

      it("draws three machines for a small pole: belt a hops five rows and ends in a plain tile, belt b makes a detour for each pair of rows and one for the top row", function()
        local block = block_of(3, shape_of(2, TWO), NAMES)

        assert.are.same({
          "..^<.....",
          "=.>^}MMM}",
          "=w^+eMMM}",
          "=.^>}MMM+",
          "=.^U}MMM+",
          "=w^.eMMM}",
          "=.^<}MMM}",
          "=.>^}MMM}",
          "=w.+eMMM}",
          "...N}MMM+",
        }, drawn(block, 9))
      end)

      it("starts the machines one row down, where the first pole stands", function()
        local block = block_of(2, shape_of(2, TWO))

        local rows = {}
        for _, machine in ipairs(entities_named(block.entities, MACHINE)) do
          rows[#rows + 1] = machine.position.y
        end
        assert.are.same({2.5, 5.5}, rows)
      end)

      it("says where the trunk of pipes starts: three columns west of the inner column, in the first row of the machines", function()
        local block = block_of(2, shape_of(2, TWO))

        assert.are.same({column = -3, row = 1}, block.pipe_trunk)
      end)

      it("is a row taller than its machines", function()
        local block = block_of(2, shape_of(2, TWO))

        assert.are.equal(7, block.height)
      end)

      it("says where the belt that brings each belt must end: the row of its first tile, by belt", function()
        local block = block_of(2, shape_of(2, TWO))

        assert.are.same({a = 6, b = 4}, block.trunk_rows)
      end)

      it("says the rows for three machines, where belt a starts in the bottom row of the last machine and belt b in its top row", function()
        local block = block_of(3, shape_of(2, TWO))

        assert.are.same({a = 9, b = 7}, block.trunk_rows)
      end)

      it("refuses another number of belts or inserters, which the pattern has no room for beside the pipe", function()
        local stage = {machine_count = 2, machine = MACHINE, shape = shape_of(3, {a = 2, b = 1}), suppliers = {}}

        assert.has_error(function() layout.chain_block({stage}, names, {product_belt = true}) end,
          "layout: machines with a pipe take one inserter from each of two woven belts")
      end)

      it("joins the poles beside the belts to the first pole beside the output side where the two stand closest: (0, 5) and (5, 3)", function()
        local block = block_of(4, shape_of(2, TWO))

        assert.are.same({"(0,0)--(0,5)", "(0,5)--(0,11)", "(0,5)--(5,3)", "(5,3)--(5,9)"}, wires_of(block))
      end)

      describe("checked by the belt tracer: what each inserter takes from, and that no lane carries two items", function()
        local COLUMNS, EATS = {a = 0, b = -1}, {"item-a", "item-b"}

        it("shows belt a in the top row and belt b in the bottom row of the first machine, and the other way round in the second's", function()
          local block = block_of(2, shape_of(2, TWO))

          assert.are.same({"item-a", "item-b", "item-b", "item-a"}, items_by_row(block, COLUMNS, EATS, {1, 3, 4, 6}))
        end)

        it("shows belt b, a, a, b, b, a in the rows of the inserters of three machines", function()
          local block = block_of(3, shape_of(2, TWO))

          assert.are.same({"item-b", "item-a", "item-a", "item-b", "item-b", "item-a"}, items_by_row(block, COLUMNS, EATS, {1, 3, 4, 6, 7, 9}))
        end)

        for count = 1, 6 do
          it("finds nothing wrong with " .. count .. " machines", function()
            local entities, options = with_supplies(block_of(count, shape_of(2, TWO)), COLUMNS, EATS)

            assert.are.same({}, tracer.problems(entities, options))
          end)
        end
      end)
    end)

    describe("checked by the generic validator: every inserter and machine powered, the poles one network, the pipes joined to the machines", function()
      local function catalog()
        local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}
        catalog[MACHINE].fluid_input = true
        return catalog
      end

      for _, case in ipairs({{"one belt, one inserter", shape_of(1)}, {"one belt, two inserters", shape_of(2)}, {"two belts", shape_of(2, TWO)}}) do
        for count = 1, 9 do
          for _, poles in ipairs({{"small", NAMES}, {"medium", names}}) do
            it("passes for " .. count .. " machines with " .. case[1] .. " and the " .. poles[1] .. " pole", function()
              local block = block_of(count, case[2], poles[2])

              assert.are.same({}, validator.validate(block.entities, catalog()))
            end)
          end
        end
      end
    end)
  end)
end)
