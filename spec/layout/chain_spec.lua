-- spec/layout/chain_spec.lua
-- A chain of columns (scripts/layout/chain.lua). Positions are tiles, as in spec/layout_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.core.grid")
local picture = require("spec.support.picture")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES
local entities_named = builders.entities_named
local count_named = builders.count_named

describe("layout", function()
  describe("a chain of furnaces whose plates feed gear assemblers", function()
    -- Furnaces (2x2) at x = 2..3 with plain belts at x = 0 (ore) and x = 5 (plates);
    -- the assemblers (3x3) follow at x = 7..9, fed from the plate belt at x = 5.
    local ASSEMBLER = "assembling-machine-1"
    local furnace_shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
    local assembler_shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

    local function gear_chain(furnace_count, assembler_count)
      return layout.build_chain({
        {machine_count = furnace_count, machine = NAMES.machine, shape = furnace_shape},
        {machine_count = assembler_count, machine = ASSEMBLER, shape = assembler_shape},
      }, NAMES)
    end

    local function belts_in_column(entities, x)
      local rows = {}
      for _, entity in ipairs(entities_named(entities, NAMES.belt)) do
        if grid.top_left_tile(entity.position).x == x then
          rows[#rows + 1] = grid.top_left_tile(entity.position).y
        end
      end
      table.sort(rows)
      return rows
    end

    -- The directions the belts of one tile column run in, without repeats.
    local function belt_directions_in_column(entities, x)
      local directions, seen = {}, {}
      for _, entity in ipairs(entities_named(entities, NAMES.belt)) do
        if grid.top_left_tile(entity.position).x == x and not seen[entity.direction] then
          seen[entity.direction] = true
          directions[#directions + 1] = entity.direction
        end
      end
      return directions
    end

    -- The rows of the inserters in one tile column.
    local function inserter_rows(entities, x)
      local rows = {}
      for _, entity in ipairs(entities_named(entities, NAMES.inserter)) do
        local tile = grid.top_left_tile(entity.position)
        if tile.x == x then
          rows[#rows + 1] = tile.y
        end
      end
      return rows
    end

    -- Whether an item put on a belt running `direction` in `from_row` passes `row` (the same row counts).
    local function belt_passes(direction, from_row, row)
      if direction == defines.direction.north then
        return row <= from_row
      end
      return row >= from_row
    end

    -- The inserters of a two-column chain (belt in tile column `belt_x`) that waste their plates or
    -- never get any, as text: an output inserter drops plates that no input inserter is ahead of, or
    -- an input inserter has no output inserter before it.
    local function plate_flow_problems(entities, belt_x)
      local direction = belt_directions_in_column(entities, belt_x)[1]
      local drops, pickups = inserter_rows(entities, belt_x - 1), inserter_rows(entities, belt_x + 1)
      local problems = {}
      for _, drop in ipairs(drops) do
        local reached = false
        for _, pickup in ipairs(pickups) do
          reached = reached or belt_passes(direction, drop, pickup)
        end
        if not reached then
          problems[#problems + 1] = "the plates dropped in row " .. drop .. " pass no input inserter"
        end
      end
      for _, pickup in ipairs(pickups) do
        local supplied = false
        for _, drop in ipairs(drops) do
          supplied = supplied or belt_passes(direction, drop, pickup)
        end
        if not supplied then
          problems[#problems + 1] = "the input inserter in row " .. pickup .. " gets no plates"
        end
      end
      return problems
    end

    it("builds each column's machines with that stage's machine name", function()
      local entities = gear_chain(7, 2)

      assert.are.equal(7, count_named(entities, NAMES.machine))
      assert.are.equal(2, count_named(entities, ASSEMBLER))
    end)

    it("places the assemblers right after the plate belt", function()
      local entities = gear_chain(7, 2)

      local first_assembler = assert(entities_named(entities, ASSEMBLER)[1])
      assert.are.same({x = 7, y = 0}, grid.top_left_tile(first_assembler.position, 3, 3))
    end)

    it("runs the plate belt between the columns without a gap, from the top to the last row either column needs", function()
      local entities = gear_chain(7, 2) -- furnaces cover rows 0 to 13 and their last inserter is in row 12 (the seventh is the first of a pair); the assemblers' inserters end at row 5

      local rows = belts_in_column(entities, 5)

      assert.are.same({0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12}, rows) -- nothing in row 13, below the last furnace's inserter
    end)

    it("draws a single plate belt tile when the one furnace and the one assembler use the same row", function()
      local entities = layout.build_chain({
        {machine_count = 1, machine = NAMES.machine, shape = furnace_shape},
        {machine_count = 1, machine = ASSEMBLER, shape = {machine_size = 3, input_inserters = 1, output_inserters = 1}},
      }, NAMES) -- both inserters are in row 0; the furnace covers rows 0 and 1

      assert.are.same({0}, belts_in_column(entities, 5))
    end)

    it("runs the plate belt down to the last assembler's inserters when the assemblers reach further than the furnaces", function()
      local entities = gear_chain(1, 4) -- one furnace covers rows 0 and 1; four assemblers take rows 0 to 11

      local rows = belts_in_column(entities, 5)

      assert.are.equal(0, rows[1])
      assert.are.equal(11, rows[#rows]) -- the last assembler's last input inserter is in row 11, the bottom of its rows
    end)

    it("runs the plate belt north, so every furnace's plates pass the assemblers, when the furnaces reach further down", function()
      local entities = gear_chain(11, 2) -- the last furnace drops in row 20; the last assembler inserter is in row 4

      assert.are.same({defines.direction.north}, belt_directions_in_column(entities, 5))
    end)

    it("draws only the belts the three belt columns need, so the assemblers get no input belt of their own", function()
      local entities = gear_chain(7, 2)

      -- ore: down to the last furnace's inserter, in row 12 = 13; plates: the same 13; gears: the start, the two seams of
      -- two inserters at four tiles each (rows 0-1 and 4-5) and the two rows between them = 11
      assert.are.equal(13 + 13 + 11, count_named(entities, NAMES.belt))
    end)

    it("puts a pole beside the shared plate belt for the first furnace of a pair, which reaches the inserter of the second", function()
      local entities = gear_chain(3, 2)

      local poles = {}
      for _, pole in ipairs(entities_named(entities, NAMES.pole)) do
        local tile = grid.top_left_tile(pole.position)
        if tile.x == 4 then
          poles[#poles + 1] = tile
        end
      end

      assert.are.same({{x = 4, y = 1}, {x = 4, y = 5}}, poles) -- under the inserters in rows 0 and 4; the second furnace's, in row 3, is reached
    end)

    it("winds only the last column's output belt", function()
      local entities = gear_chain(7, 2)

      assert.are.equal(1 + 2 * 4 + 2, #belts_in_column(entities, 11) + #belts_in_column(entities, 12))
      assert.are.equal(13, #belts_in_column(entities, 5)) -- straight, down to the last furnace's inserter
    end)

    it("numbers every entity once across the columns", function()
      local entities = gear_chain(7, 2)

      assert.has_consecutive_numbers(entities)
    end)

    it("joins the poles of the two columns by a wire", function()
      local entities = gear_chain(3, 2)

      local catalog = builders.a_catalog{pole_supply_radius = 2.5, pole_wire_reach = 7.5}
      catalog[ASSEMBLER] = {kind = "machine", width = 3, height = 3, needs_power = true}
      local problems = validator.validate(entities, catalog)

      assert.are.same({}, problems)
    end)

    it("starts the assemblers on the furnaces' row, below the pole row, when only the furnaces are separated by pole rows", function()
      -- furnaces with two input inserters have a pole row above the first one, so their first machine row is 1
      local entities = layout.build_chain({
        {machine_count = 3, machine = NAMES.machine, shape = {machine_size = 2, input_inserters = 2, output_inserters = 1}},
        {machine_count = 2, machine = ASSEMBLER, shape = assembler_shape},
      }, NAMES)

      local first_assembler = assert(entities_named(entities, ASSEMBLER)[1])
      assert.are.same({x = 7, y = 1}, grid.top_left_tile(first_assembler.position, 3, 3))
    end)

    it("starts the furnaces on the assemblers' row, below the pole row, when only the assemblers are separated by pole rows", function()
      local entities = layout.build_chain({
        {machine_count = 3, machine = NAMES.machine, shape = furnace_shape},
        {machine_count = 2, machine = ASSEMBLER, shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}},
      }, NAMES)

      local first_furnace = assert(entities_named(entities, NAMES.machine)[1])
      assert.are.same({x = 2, y = 1}, grid.top_left_tile(first_furnace.position, 2, 2))
    end)

    it("keeps the belt between two columns straight when the first column's machines would wind their output belt", function()
      -- 3x3 machines with two output inserters wind a belt of their own when they are the last column
      local entities = layout.build_chain({
        {machine_count = 2, machine = ASSEMBLER, shape = assembler_shape},
        {machine_count = 1, machine = NAMES.machine, shape = furnace_shape},
      }, NAMES)

      -- the machines cover columns 2 to 4 and their output inserters are in 5, so the belt is in 6; their last output inserter is in row 5
      assert.are.same({0, 1, 2, 3, 4, 5}, belts_in_column(entities, 6))
      assert.are.same({}, belts_in_column(entities, 7))
    end)

    it("joins the top output pole of a column to the top output pole of the next with one wire, when the next has no input pole", function()
      local entities = gear_chain(3, 2)

      -- furnaces: the output pole is in column 4, beside the first furnace's inserter (row 1);
      -- assemblers: they have no input pole, the furnaces' poles reach their input inserters across the belt; the top output pole is in column 10, below the two output inserters (row 2)
      local function pole_on(x, y)
        for _, entity in ipairs(entities_named(entities, NAMES.pole)) do
          local tile = grid.top_left_tile(entity.position)
          if tile.x == x and tile.y == y then
            return entity
          end
        end
      end
      local furnace_output_pole, assembler_output_pole = pole_on(4, 1), pole_on(10, 2)

      local wires_between = 0
      for _, wire in ipairs(furnace_output_pole.wires or {}) do
        if wire[3] == assembler_output_pole.entity_number then
          wires_between = wires_between + 1
        end
      end
      assert.are.equal(1, wires_between)
    end)

    describe("poles on one side of the belt between two columns, when they reach the inserters on the other side", function()
      -- The poles of the column before stand beside its output inserters; the inserters of the next column are one belt further
      -- east: two tiles for a plain belt, which a small pole reaches, three for the winding belt of furnaces built wide, which
      -- a medium pole does (the pictures of those chains show it). A belt between two columns is plain unless the furnaces are wide.
      local MEDIUM_NAMES = builders.medium_pole_names()

      local function poles_in_column(entities, column)
        local count = 0
        for _, entity in ipairs(entities_named(entities, MEDIUM_NAMES.pole)) do
          count = count + (grid.top_left_tile(entity.position).x == column and 1 or 0)
        end
        for _, entity in ipairs(entities_named(entities, NAMES.pole)) do
          count = count + (grid.top_left_tile(entity.position).x == column and 1 or 0)
        end
        return count
      end

      it("leaves out the input poles of the next column across a plain belt, for a small pole", function()
        local entities = gear_chain(3, 2) -- furnace output poles in column 4, the assemblers' input inserters in 6

        assert.are.same({true, 0}, {poles_in_column(entities, 4) > 0, poles_in_column(entities, 6)})
      end)

      it("keeps the input poles of the next column when it is longer, so some of its inserters are out of reach", function()
        local entities = gear_chain(2, 6)

        assert.is_true(poles_in_column(entities, 6) > 0)
      end)
    end)

    -- The same chain for every pairing of column shapes, with a few machine counts each.
    local column_shapes = {
      {label = "2x2 machines fed and emptied by one inserter", machine = NAMES.machine, shape = furnace_shape},
      {label = "2x2 machines separated by pole rows", machine = NAMES.machine, shape = {machine_size = 2, input_inserters = 2, output_inserters = 1}},
      {label = "3x3 machines fed and emptied by two inserters", machine = ASSEMBLER, shape = assembler_shape},
      {label = "3x3 machines fed by one inserter and emptied by one", machine = ASSEMBLER, shape = {machine_size = 3, input_inserters = 1, output_inserters = 1}},
      {label = "3x3 machines separated by pole rows", machine = ASSEMBLER, shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}},
    }
    for _, first in ipairs(column_shapes) do
      for _, second in ipairs(column_shapes) do
        for _, counts in ipairs({{1, 1}, {3, 1}, {1, 4}, {7, 3}}) do
          it("passes the validator when " .. first.label .. " feed " .. second.label .. ", " .. counts[1] .. " and " .. counts[2] .. " machines", function()
            local catalog = builders.a_catalog{pole_supply_radius = 2.5, pole_wire_reach = 7.5}
            catalog[NAMES.machine] = {kind = "machine", width = 2, height = 2, needs_power = true}
            catalog[ASSEMBLER] = {kind = "machine", width = 3, height = 3, needs_power = true}

            local entities = layout.build_chain({
              {machine_count = counts[1], machine = first.machine, shape = first.shape},
              {machine_count = counts[2], machine = second.machine, shape = second.shape},
            }, NAMES)

            assert.are.same({}, validator.validate(entities, catalog))
          end)
        end
      end
    end

    -- The same pairings again, for the flow of the items on the belt between the columns. The work is
    -- the same in both columns (`rate` items a minute), so each column gets `rate / flow` machines' worth
    -- of it, with `flow` what one of its machines handles: that is how the planner sizes a chain, and
    -- the belt runs the way the columns' lengths for that work say.
    local flows = {18.75, 18.75, 100.8, 50.4, 100.8} -- items a minute one machine of each of column_shapes handles

    -- The belt has to run the same way at every rate, since the shapes decide it: the owner's rule
    -- (2026-11-06 22:59), after 1 copper cable a minute ran south and 900 ran north.
    local function belt_direction_at(second, flow, rate)
      local first_load, second_load = rate / flows[1], rate / flow
      local entities = layout.build_chain({
        {machine_count = math.ceil(first_load), load = first_load, machine = NAMES.machine, shape = furnace_shape},
        {machine_count = math.ceil(second_load), load = second_load, machine = ASSEMBLER, shape = second},
      }, NAMES)
      local directions = belt_directions_in_column(entities, 5)
      assert.are.equal(1, #directions)
      return directions[1]
    end

    it("runs the plate belt north when the two columns are equally long for the work they do", function()
      local entities = layout.build_chain({
        {machine_count = 6, load = 6, machine = NAMES.machine, shape = furnace_shape}, -- 6 x 2 rows
        {machine_count = 4, load = 4, machine = ASSEMBLER, shape = assembler_shape}, -- 4 x 3 rows
      }, NAMES)

      assert.are.same({defines.direction.north}, belt_directions_in_column(entities, 5))
    end)

    it("runs the plate belt south when the columns are equally long but the last furnace drops above the last inserter", function()
      local entities = layout.build_chain({
        {machine_count = 3, load = 3, machine = NAMES.machine, shape = furnace_shape}, -- 3 x 2 rows, the last drop in row 4
        {machine_count = 2, load = 2, machine = ASSEMBLER, shape = assembler_shape}, -- 2 x 3 rows, the last inserter in row 5
      }, NAMES) -- on a northbound belt the plates of row 4 would never reach the inserter in row 5

      assert.are.same({defines.direction.south}, belt_directions_in_column(entities, 5))
    end)

    it("runs the plate belt by the work the columns do, not by the machines they have", function()
      local entities = layout.build_chain({
        {machine_count = 3, load = 0.3, machine = NAMES.machine, shape = furnace_shape}, -- 0.6 rows of work
        {machine_count = 1, load = 1, machine = ASSEMBLER, shape = assembler_shape}, -- 3 rows
      }, NAMES) -- by machines, the furnaces' last inserter (row 4) is below the assembler's last (row 1): north

      assert.are.same({defines.direction.south}, belt_directions_in_column(entities, 5))
    end)

    local north, south = defines.direction.north, defines.direction.south
    for _, case in ipairs({
      -- (from 20 a minute: below that one furnace feeds one assembler with two input inserters, which the planner does
      -- not build for so small a rate, and the second inserter, a row lower, is out of the reach of a northbound belt)
      {label = "gears (2 plates in, 1 gear out)", shape = assembler_shape, flow = 100.8, direction = north, rates = {20, 100, 225}},
      {label = "cables (1 plate in, 2 cables out)", shape = {machine_size = 3, input_inserters = 1, output_inserters = 2}, flow = 50.4, direction = north},
      {label = "a slow recipe that eats 6 plates a minute a machine", shape = {machine_size = 3, input_inserters = 1, output_inserters = 1}, flow = 6, direction = south},
    }) do
      for _, rate in ipairs(case.rates or {0.5, 1, 5, 20, 100, 225}) do
        it("runs the plate belt the same way for " .. case.label .. " at " .. rate .. " items a minute as at any other rate", function()
          assert.are.equal(case.direction, belt_direction_at(case.shape, case.flow, rate))
        end)
      end
    end
    -- Only a furnace column comes first, as in the chains the generator makes. A column of assemblers
    -- feeding another one of the same kind is not covered: with columns of nearly the same length for
    -- the work, the rows of the two columns do not always overlap, and the belt direction cannot help.
    local first_index, first = 1, column_shapes[1]
    do
      for second_index, second in ipairs(column_shapes) do
        for _, rate in ipairs({20, 50, 100, 300}) do
          local first_load, second_load = rate / flows[first_index], rate / flows[second_index]
          it("lets every plate reach an input inserter and every input inserter get plates when " .. first.label .. " feed " .. second.label .. ", " .. rate .. " items a minute", function()
            local entities = layout.build_chain({
              {machine_count = math.ceil(first_load), load = first_load, machine = first.machine, shape = first.shape},
              {machine_count = math.ceil(second_load), load = second_load, machine = second.machine, shape = second.shape},
            }, NAMES)

            local plate_belt_column = 3 + first.shape.machine_size -- the machines start in column 2, then come their width and a column of output inserters
            assert.are.same({}, plate_flow_problems(entities, plate_belt_column))
          end)
        end
      end
    end
  end)

  describe("a stage that burns fuel which rides the free lane of the belt before it", function()
    -- Seven furnaces and seven more that eat their plates (a furnace eats the plates one furnace makes, so the two columns
    -- are as long as each other). The belt between them is in column 5: without fuel it runs north, as for any two columns
    -- of equal length; with fuel it runs south, so that its head, where the fuel is side-loaded, is at the top.
    local furnace_shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}

    local function two_columns(fuel_feed)
      local first = {machine_count = 7, machine = NAMES.machine, shape = furnace_shape}
      local second = {machine_count = 7, machine = NAMES.machine, shape = furnace_shape, fuel_feed = fuel_feed}
      return layout.chain_block({first, second}, NAMES, {product_belt = false}), second
    end

    local coal = {items = {{name = "coal", amount = 10}}}

    it("runs the belt between two columns of equal length north when no fuel rides it", function()
      local block = two_columns(nil)

      assert.are.same({defines.direction.north}, builders.belt_directions(block.entities, 5))
    end)

    it("runs the belt between the two columns south when fuel rides it", function()
      local block = two_columns(coal)

      assert.are.same({defines.direction.south}, builders.belt_directions(block.entities, 5))
    end)

    it("says where the fuel has to arrive: the column of the belt between the columns and its first row", function()
      local block, second = two_columns(coal)

      assert.are.equal(second, block.fuel_feeds[1].stage)
      assert.are.same({5, 0}, {block.fuel_feeds[1].belt_column, block.fuel_feeds[1].row})
    end)

    it("says nothing of fuel for a chain whose stages burn none from the belt", function()
      local block = two_columns(nil)

      assert.are.same({}, block.fuel_feeds)
    end)

    it("refuses fuel for the first column of a chain, which has no belt before it", function()
      local only = {machine_count = 1, machine = NAMES.machine, shape = furnace_shape, fuel_feed = coal}

      assert.has_error(function() layout.chain_block({only}, NAMES, {product_belt = false}) end)
    end)

    it("refuses fuel for a column after one that needs a row of poles, whose column the fuel comes down", function()
      local crowded = {machine_size = 2, input_inserters = 2, output_inserters = 1}
      local first = {machine_count = 2, machine = NAMES.machine, shape = crowded}
      local second = {machine_count = 2, machine = NAMES.machine, shape = furnace_shape, fuel_feed = coal}

      assert.has_error(function() layout.chain_block({first, second}, NAMES, {product_belt = false}) end)
    end)
  end)

  describe("chain_block, a chain of columns as a block", function()
    local furnace_shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
    local assembler_shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}
    local ASSEMBLER = "assembling-machine-1"

    -- 7 furnaces (14 rows) feeding 2 assemblers (6 rows): the furnaces cover columns 2-3, the assemblers 7-9.
    local function furnaces_and_assemblers(options)
      local stages = {
        {machine_count = 7, machine = NAMES.machine, shape = furnace_shape},
        {machine_count = 2, machine = ASSEMBLER, shape = assembler_shape},
      }
      return layout.chain_block(stages, NAMES, options)
    end

    it("gives every pole of the block", function()
      local block = furnaces_and_assemblers{product_belt = false}

      assert.are.equal(count_named(block.entities, NAMES.pole), #block.poles)
    end)

    it("gives the column of the product belt, which is the output belt of the last column", function()
      local block = furnaces_and_assemblers{product_belt = false}

      assert.are.equal(11, block.product_column) -- the assemblers' output inserters are in column 10
    end)

    it("gives the rows of the tallest column as its height", function()
      local block = furnaces_and_assemblers{product_belt = false}

      assert.are.equal(14, block.height) -- seven furnaces of two rows; the input belt reaches row 12, so row 13 is free under it
    end)

    it("does not draw the product belt when whoever uses the block draws it", function()
      local block = furnaces_and_assemblers{product_belt = false}

      assert.are.same({}, builders.belt_rows(block.entities, 11))
      assert.are.same({}, builders.belt_rows(block.entities, 12))
    end)

    it("draws the product belt, wound for two output inserters, when it is the last block", function()
      local block = furnaces_and_assemblers{product_belt = true}

      assert.are.equal(1 + 2 * 4 + 2, #builders.belt_rows(block.entities, 11) + #builders.belt_rows(block.entities, 12)) -- the start, two seams of four tiles, the two rows between them
    end)

    it("gives the rows where the output inserters of the last column drop on the product belt", function()
      local block = furnaces_and_assemblers{product_belt = false}

      assert.are.same({first = 0, last = 5}, block.output_rows) -- the assemblers' two output inserters, in rows 0 and 1 and 4 and 5
    end)

    describe("a last column of machines in twos, whose belt winds, when whoever uses the block takes the product on from the end of the belt", function()
      local MEDIUM = builders.medium_pole_names()
      local paired = {machine_size = 3, input_inserters = 1, output_inserters = 1, output_paired = true}
      local machines = {[ASSEMBLER] = {size = 3, glyph = "A"}}

      local function four_machines(options)
        return layout.chain_block({{machine_count = 4, load = 4, machine = ASSEMBLER, shape = paired}}, MEDIUM, options)
      end

      -- The column of the output inserters and the two of the belt, from the row above the first machine to the row under the last: the belt starts
      -- in the inner column, winds between the machines that stand together (the second and the third, in rows 5 and 6) and leaves by the outer column.
      it("draws the winding belt itself, since nobody else can: the belt of the last column is a belt of its own", function()
        local block = four_machines{product_belt = false}

        assert.are.same({
          ".v.", "}>v", "+.v", "..v", "..v", "+.v", "}>v", "}v<", ".>v", "..v", "..v", "+.v", "}>v", "...",
        }, picture.draw(block.entities, machines, 5, -1, 7, 12))
      end)

      it("draws the same belt as when the block is the last one, which draws its own product belt", function()
        local own, other = four_machines{product_belt = false}, four_machines{product_belt = true}

        assert.are.same(picture.draw(other.entities, machines, 5, -1, 7, 12), picture.draw(own.entities, machines, 5, -1, 7, 12))
      end)

      it("gives the rows after the belt as those of the output rows, so that what takes the product on starts from the end of the belt", function()
        local block = four_machines{product_belt = false}

        assert.are.same({first = 12, last = 11}, block.output_rows) -- the belt covers rows 0 to 11 and leaves by the outer column: no row of inserters, and row 12 is the first after it
      end)

      it("gives the rows of the output inserters when the block draws the product belt itself", function()
        local block = four_machines{product_belt = true}

        assert.are.same({first = 0, last = 11}, block.output_rows)
      end)
    end)

    describe("a last column of machines that keep what they make, 9 x 9 tiles like the rocket silo", function()
      local silo = {machine_size = 9, input_inserters = 1, long_inserters = 1, output_inserters = 0}

      local function two_silos(options)
        return layout.chain_block({{machine_count = 2, machine = ASSEMBLER, shape = silo}}, NAMES, options)
      end

      it("gives no row of output inserters, the rows after the machines as the output rows, whether or not the block draws the product belt", function()
        for _, product_belt in ipairs({false, true}) do
          local block = two_silos{product_belt = product_belt}

          assert.are.same({first = 18, last = 17}, block.output_rows) -- two machines of nine rows: the first row after them is row 18
        end
      end)

      it("draws nothing east of the machines, whether or not the block draws the product belt", function()
        for _, product_belt in ipairs({false, true}) do
          for _, entity in ipairs(two_silos{product_belt = product_belt}.entities) do
            local size = entity.name == ASSEMBLER and 9 or 1
            local tile = grid.top_left_tile(entity.position, size, size)

            assert.is_true(tile.x + size - 1 <= 10, entity.name .. " at " .. tile.x .. "," .. tile.y) -- the belt in column 0, the inserters in column 1, the machines in columns 2 to 10
          end
        end
      end)
    end)

    it("gives the rows of the first and the last long-handed inserter of the first column", function()
      local stage = {machine_count = 2, machine = ASSEMBLER, shape = {machine_size = 3, input_inserters = 1, long_inserters = 1, output_inserters = 1}}

      local block = layout.chain_block({stage}, NAMES, {product_belt = false})

      assert.are.same({first = 1, last = 4}, block.long_rows) -- the long-handed inserters are in rows 1 and 4: under the plain one (row 0) in the first machine, above it (row 5) in the second
    end)

    it("gives no row of a long-handed inserter when the column has none", function()
      local block = furnaces_and_assemblers{product_belt = false}

      assert.is_nil(block.long_rows)
    end)

    it("gives no rows for woven belts when the column takes from one belt", function()
      local block = furnaces_and_assemblers{product_belt = false}

      assert.is_nil(block.trunk_rows)
    end)

    it("gives no rows for woven belts when the column takes its second belt with long-handed inserters", function()
      local stage = {machine_count = 2, machine = ASSEMBLER, shape = {machine_size = 3, input_inserters = 1, long_inserters = 1, output_inserters = 1}}

      local block = layout.chain_block({stage}, NAMES, {product_belt = false})

      assert.is_nil(block.trunk_rows)
    end)

    it("lists the belt of the first column in the first row of its machines, one down when poles take the row above", function()
      local stage = {machine_count = 1, machine = ASSEMBLER, shape = {machine_size = 3, input_inserters = 3, output_inserters = 1}}

      local block = layout.chain_block({stage}, NAMES, {product_belt = false})

      assert.are.equal(1, block.raw_belts[1].row) -- three input inserters fill the side of the machine, so a row of poles comes first
    end)

    it("lists the first tile of the belt of the first column, with its stage", function()
      local block = furnaces_and_assemblers{product_belt = false}

      assert.are.equal(1, #block.raw_belts)
      assert.are.equal(0, block.raw_belts[1].column)
      assert.are.equal(0, block.raw_belts[1].row) -- where its belt starts, the first row
      assert.are.equal(NAMES.machine, block.raw_belts[1].stage.machine)
    end)
  end)
end)
