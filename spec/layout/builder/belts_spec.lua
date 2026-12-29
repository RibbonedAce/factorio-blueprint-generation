-- spec/layout/builder/belts_spec.lua
-- The output belt that winds and the woven input belts (scripts/layout/builder/belts.lua). Positions are tiles, as in spec/layout_spec.lua.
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
local count_named = builders.count_named
local with_supplies = helpers.with_supplies
local items_by_row = helpers.items_by_row
local name_at = helpers.name_at
local direction_at = helpers.direction_at
local wires_of = helpers.wires_of

-- Which way the entity on each tile of a column faces, from `first_row` down to
-- `last_row`; a gap in the column shows as `false`.
local function directions_down(entities, column, first_row, last_row)
  local directions = {}
  for row = first_row, last_row do
    directions[#directions + 1] = direction_at(entities, column, row) or false
  end
  return directions
end

describe("layout", function()
  describe("a 3x3 machine with two output inserters winds the output belt, so one inserter fills each lane", function()
    -- Columns: 5 output inserters, 6 inner belt (right beside them), 7 outer belt.
    -- Machine 1 covers rows 0 to 2 and machine 2 rows 3 to 5; the inserters of the first stand in its top rows (0 and 1)
    -- and those of the second in its bottom rows (4 and 5). Each machine's two inserters are one seam of the belt.
    local east, south, west = defines.direction.east, defines.direction.south, defines.direction.west

    it("draws the seams of two machines with two inserters each, the belt starting a row above the first", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}
      local machines = {[NAMES.machine] = {size = 3, glyph = "M"}}

      local entities = layout.build(2, NAMES, shape)

      -- columns 5 (the inserters and their poles), 6 (the inner belt) and 7 (the outer belt), rows -1 to 5
      assert.are.same({".v.", "}>v", "}>v", "+.v", "+.v", "}>v", "}v<"}, picture.draw(entities, machines, 5, -1, 7, 5))
    end)

    it("runs the outer belt south, dipping west in the row of the last inserter, when the output belt winds", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

      local entities = layout.build(2, NAMES, shape)

      assert.are.same({south, south, south, south, south, west}, directions_down(entities, 7, 0, 5))
    end)

    it("runs the inner belt as stubs beside the first machine's and the second machine's first inserter, and a southbound belt beside its last", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

      local entities = layout.build(2, NAMES, shape)

      assert.are.same({east, east, false, false, east, south}, directions_down(entities, 6, 0, 5))
    end)

    it("places the two output inserters of a machine beside the curve and the stub of the inner column", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

      local entities = layout.build(1, NAMES, shape)

      assert.are.equal(NAMES.inserter, name_at(entities, 5, 0)) -- drops on the curve, which turns east to the outer belt
      assert.are.equal(NAMES.inserter, name_at(entities, 5, 1)) -- drops on the east stub, which joins the outer belt from the side
      assert.are.equal(NAMES.belt, name_at(entities, 6, 0))
      assert.are.equal(NAMES.belt, name_at(entities, 6, 1))
    end)

    it("ends the belt in the machine's last row, where the player continues it", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

      local entities = layout.build(2, NAMES, shape)

      assert.are.equal(NAMES.belt, name_at(entities, 6, 5))
      assert.is_nil(name_at(entities, 6, 6))
      assert.is_nil(name_at(entities, 7, 6))
    end)

    it("starts the belt in the inner column with a tile behind the first curve, so that the first lane is a curve", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

      local entities = layout.build(2, NAMES, shape)

      assert.are.equal(defines.direction.south, direction_at(entities, 6, -1)) -- behind the curve: the inner belt carries nothing here
      assert.are.equal(defines.direction.east, direction_at(entities, 6, 0)) -- the first inserter drops on this curve
      assert.is_nil(name_at(entities, 7, -1))
      assert.is_nil(name_at(entities, 6, -2))
    end)

    it("builds a start, four tiles for each machine's two inserters and the belt between them", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

      local entities = layout.build(3, NAMES, shape)

      local output_belts = {}
      for _, belt in ipairs(entities_named(entities, NAMES.belt)) do
        if grid.top_left_tile(belt.position).x >= 6 then
          output_belts[#output_belts + 1] = belt
        end
      end
      assert.are.equal(16, #output_belts) -- the start in row -1, the three seams (rows 0-1, 4-5, 6-7) at 4 each, rows 2 and 3 and row 8 between and after them
    end)

    it("keeps a plain output belt when a machine has one output inserter", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 1}

      local entities = layout.build(2, NAMES, shape)

      assert.are.same({south, south, south, south, south, south}, directions_down(entities, 6, 0, 5))
      assert.are.same({false, false, false, false, false, false}, directions_down(entities, 7, 0, 5))
    end)
  end)

  describe("woven input belts: 3 x 3 machines that take from two or three belts, with poles beside the belts", function()
    -- The pattern is in scripts/layout/weave.lua and drawn in spec/layout/weave_spec.lua; here it stands in a column, drawn the way the belts
    -- run (north, up from the arcs of the columns that make what the machines eat) with the machines and the output side.
    -- The columns of the pictures are -5 to 5: -4 the trunk of belt c, -3 where it goes under, -2 the trunk of belt b, -1 the taps and the
    -- poles, 0 the inner column, 1 the input inserters, 2 to 4 the machine, 5 the output inserters. ^ > are belts, ( ) the entrance and
    -- the exit of an underground belt that goes east, N U of one that goes north.
    local names = builders.medium_pole_names()
    local MACHINE = NAMES.machine
    local ABC, ABA, BBA = {a = 1, b = 1, c = 1}, {a = 2, b = 1}, {a = 1, b = 2}

    local function shape_of(counts, fast)
      local total = 0
      for _, count in pairs(counts) do
        total = total + count
      end
      return {machine_size = 3, input_inserters = total, input_belts = counts, input_tier = fast and "fast" or "plain", output_inserters = 2}
    end

    -- A column of `count` machines that eats what other columns make (it has suppliers).
    local function block_of(count, counts, fast)
      return layout.chain_block({{machine_count = count, machine = MACHINE, shape = shape_of(counts, fast), suppliers = {}}}, names, {product_belt = true})
    end

    local function drawn(block, last_row)
      return picture.draw(block.entities, {[MACHINE] = {size = 3, glyph = "M"}}, -5, 0, 5, last_row)
    end

    it("draws three belts with one inserter each for two machines: a b c on the rows of the first, c b a on those of the second", function()
      local block = block_of(2, ABC)

      assert.are.same({
        "....+U}MMM}",
        "....>>}MMM}",
        "...SS>}MMM+",
        ".>(^)^}MMM.",
        ".^.^>>}MMM}",
        ".SSSSN}MMM}",
        "....+......",
      }, drawn(block, 6))
    end)

    it("draws two belts with two inserters on belt a for two machines", function()
      local block = block_of(2, ABA)

      assert.are.same({
        ".....U}MMM}",
        "....>>}MMM}",
        "...SSN}MMM+",
        "...^+U}MMM.",
        "...^>>}MMM}",
        "...SSN}MMM}",
        "...........",
      }, drawn(block, 6))
    end)

    it("draws two belts with two inserters on belt b for two machines", function()
      local block = block_of(2, BBA)

      assert.are.same({
        ".....>}MMM}",
        "....>^}MMM}",
        "...SS>}MMM+",
        "...^+U}MMM.",
        "...^.>}MMM}",
        "...^>^}MMM}",
        "...SSN.....",
      }, drawn(block, 6))
    end)

    it("leaves out the inserters a machine does not need: one on each of two belts is the pattern with two on belt a, less one", function()
      local block = block_of(2, {a = 1, b = 1})

      assert.are.same({
        ".....U.MMM}",
        "....>>}MMM}",
        "...SSN}MMM+",
        "...^+U.MMM.",
        "...^>>}MMM}",
        "...SSN}MMM}",
        "...........",
      }, drawn(block, 6))
    end)

    it("packs the machines, which stand in the rows 0 to 2 and 3 to 5 with no row of poles between them", function()
      local block = block_of(2, ABC)

      local rows = {}
      for _, machine in ipairs(entities_named(block.entities, MACHINE)) do
        rows[#rows + 1] = machine.position.y
      end
      assert.are.same({1.5, 4.5}, rows)
    end)

    it("is one row taller than its machines for three belts, since a pole stands in the row below them", function()
      local block = block_of(2, ABC)

      assert.are.equal(7, block.height)
    end)

    it("is as tall as its machines for two belts with two inserters on belt a", function()
      local block = block_of(2, ABA)

      assert.are.equal(6, block.height)
    end)

    it("says where the belt that brings each belt must end: the row of its first tile, by belt", function()
      local block = block_of(2, ABC)

      assert.are.same({a = 5, b = 5, c = 5}, block.trunk_rows)
    end)

    it("says that belt a and belt b start one row lower where belt a comes up from a hop before the first row", function()
      local block = block_of(2, BBA)

      assert.are.same({a = 6, b = 6}, block.trunk_rows)
    end)

    it("has fast inserters on the input side when they are asked for", function()
      local block = block_of(2, ABC, true)

      assert.are.equal(6, count_named(block.entities, NAMES.fast_inserter))
    end)

    it("refuses the small pole with three belts, whose poles do not reach the inserters in every row", function()
      local stage = {machine_count = 2, machine = MACHINE, shape = shape_of(ABC), suppliers = {}}

      assert.has_error(function() layout.chain_block({stage}, NAMES, {product_belt = true}) end)
    end)

    it("is drawn for the small pole with two belts: its poles are in the free tiles beside the belts, every third row", function()
      local stage = {machine_count = 3, machine = MACHINE, shape = shape_of(ABA), suppliers = {}}

      local block = layout.chain_block({stage}, NAMES, {product_belt = true})

      assert.are.same({
        "....+U}",
        "....>>}",
        "...SSN}",
        "...^+U}",
      }, picture.draw(block.entities, {[MACHINE] = {size = 3, glyph = "M"}}, -5, 0, 1, 3))
    end)

    describe("how many inserters and belts the pattern allows", function()
      it("gives a 3 x 3 machine an inserter for every row of its input side", function()
        assert.are.equal(3, layout.max_woven_inserters(3))
      end)

      it("gives a machine of another size none, since the pattern is drawn for 3 x 3 machines", function()
        assert.is_nil(layout.max_woven_inserters(2))
      end)

      it("allows three belts when the poles reach three rows", function()
        assert.are.equal(3, layout.most_woven_belts(3))
      end)

      it("allows no more than three belts when the poles reach further", function()
        assert.are.equal(3, layout.most_woven_belts(4))
      end)

      it("allows two belts when the poles reach two rows", function()
        assert.are.equal(2, layout.most_woven_belts(2))
      end)

      it("allows one belt, which is no weave, when the poles reach one row", function()
        assert.are.equal(1, layout.most_woven_belts(1))
      end)

      it("allows a fourth belt, taken between the machines, when the poles reach three rows", function()
        assert.are.equal(4, layout.most_input_belts(3))
      end)

      it("allows no fourth belt when the poles reach two rows or less, which have no woven three", function()
        assert.are.same({2, 1}, {layout.most_input_belts(2), layout.most_input_belts(1)})
      end)
    end)

    describe("refused with a weave of another kind", function()
      local function stage_with(change)
        local shape = shape_of(ABC)
        for key, value in pairs(change) do
          shape[key] = value
        end
        return {machine_count = 2, machine = MACHINE, shape = shape, suppliers = {}}
      end

      local REFUSAL = "layout: woven input belts do not go with another weave"

      it("refuses a column built wide, whose second input belt is woven already", function()
        local stage = stage_with{second_input_belt = true}

        assert.has_error(function() layout.chain_block({stage}, names, {product_belt = true}) end, REFUSAL)
      end)

      it("refuses a column with a belt of fuel, which is woven with the belt before it", function()
        local stage = stage_with{fuel_belt = true}

        assert.has_error(function() layout.chain_block({stage}, names, {product_belt = true}) end, REFUSAL)
      end)

      it("refuses a column whose poles stand beside the output side alone, which only a pole that reaches further allows", function()
        local stage = stage_with{powered_from_output = true}

        assert.has_error(function() layout.chain_block({stage}, builders.merged(names, {pole_supply_distance = 4.5}), {product_belt = true}) end, REFUSAL)
      end)

      it("refuses a column that has long-handed inserters too, which take from a belt of their own", function()
        local stage = stage_with{long_inserters = 1}

        assert.has_error(function() layout.chain_block({stage}, names, {product_belt = true}) end, "layout: woven input belts take no long-handed inserters")
      end)
    end)

    describe("the wires between the poles: down each side, and from one side to the other where the poles stand closest", function()
      it("joins the poles beside the belts at (-1, 3) to the first pole beside the output side, (5, 2), where several are as near", function()
        local block = block_of(5, ABC)

        assert.are.same({"(-1,3)--(-1,9)", "(-1,3)--(5,2)", "(-1,9)--(-1,15)", "(5,2)--(5,8)", "(5,8)--(5,14)"}, wires_of(block))
      end)

      it("joins the sides at the last pole beside the belts when that one is the nearest to a pole beside the output side", function()
        local stage = {machine_count = 4, machine = MACHINE, shape = shape_of(BBA), suppliers = {}}

        local block = layout.chain_block({stage}, NAMES, {product_belt = true})

        assert.are.same({"(-1,0)--(-1,4)", "(-1,4)--(-1,9)", "(-1,9)--(5,9)", "(5,2)--(5,3)", "(5,3)--(5,8)", "(5,8)--(5,9)"}, wires_of(block))
      end)

      it("builds it when the wire reaches exactly as far as the nearest poles of the two sides are apart: six tiles across and one down", function()
        local stage = {machine_count = 5, machine = MACHINE, shape = shape_of(ABC), suppliers = {}}

        local block = layout.chain_block({stage}, builders.merged(names, {pole_wire_distance = math.sqrt(37)}), {product_belt = true})

        assert.are.equal(5, #entities_named(block.entities, MACHINE))
      end)

      it("refuses it when the wire is shorter than that", function()
        local stage = {machine_count = 5, machine = MACHINE, shape = shape_of(ABC), suppliers = {}}

        assert.has_error(function() layout.chain_block({stage}, builders.merged(names, {pole_wire_distance = 6}), {product_belt = true}) end,
          "layout: the poles beside the belts are further from the poles beside the output side than a wire reaches")
      end)
    end)

    describe("checked by the generic validator: every inserter and machine powered, the poles one network", function()
      for _, case in ipairs({{"three belts", ABC}, {"two belts, two inserters on belt a", ABA}, {"two belts, two inserters on belt b", BBA}}) do
        for count = 1, 5 do
          it("passes for " .. count .. " machines with " .. case[1], function()
            local block = block_of(count, case[2])
            local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

            assert.are.same({}, validator.validate(block.entities, catalog))
          end)
        end
      end
    end)

    describe("checked by the belt tracer: what each inserter takes from, and that no lane carries two items", function()
      local COLUMNS, EATS = {a = 0, b = -2, c = -4}, {"item-a", "item-b", "item-c"}

      it("shows belt a b c in the rows of the first machine and c b a in the second's, for three belts", function()
        local block = block_of(2, ABC)

        assert.are.same({"item-a", "item-b", "item-c", "item-c", "item-b", "item-a"}, items_by_row(block, COLUMNS, EATS, {0, 1, 2, 3, 4, 5}))
      end)

      it("shows belt a, b, a in the rows of every machine, for two belts with two inserters on belt a", function()
        local block = block_of(2, ABA)

        assert.are.same({"item-a", "item-b", "item-a", "item-a", "item-b", "item-a"}, items_by_row(block, COLUMNS, EATS, {0, 1, 2, 3, 4, 5}))
      end)

      it("shows belt b, b, a in the rows of the first machine and a, b, b in the second's, for two belts with two inserters on belt b", function()
        local block = block_of(2, BBA)

        assert.are.same({"item-b", "item-b", "item-a", "item-a", "item-b", "item-b"}, items_by_row(block, COLUMNS, EATS, {0, 1, 2, 3, 4, 5}))
      end)

      for _, case in ipairs({{"three belts", ABC}, {"two belts, two inserters on belt a", ABA}, {"two belts, two inserters on belt b", BBA}}) do
        for count = 1, 5 do
          it("finds nothing wrong with " .. count .. " machines with " .. case[1], function()
            local entities, options = with_supplies(block_of(count, case[2]), COLUMNS, EATS)

            assert.are.same({}, tracer.problems(entities, options))
          end)
        end
      end
    end)
  end)
end)
