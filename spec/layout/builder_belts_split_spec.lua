-- spec/layout/builder_belts_split_spec.lua
-- A column of 3 x 3 machines whose product leaves on two belts (`bpgen.Shape.output_split`, scripts/layout/split_belts.lua): the braid of the
-- owner's blueprint .agents/prototypes/lanes-3x3-6in-4out.txt. Positions are tiles, as in spec/layout_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.core.grid")
local picture = require("spec.support.picture")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES

describe("layout", function()
  describe("machines of 3 x 3 whose product leaves on two belts", function()
    local MEDIUM = builders.medium_pole_names()
    local machines = {[NAMES.machine] = {size = 3, glyph = "F"}}
    local wide = {machine_size = 3, input_inserters = 2, output_inserters = 2, output_split = true, output_paired = true, second_input_belt = true}
    local narrow = {machine_size = 3, input_inserters = 1, output_inserters = 2, output_split = true}

    it("braids the two belts past each pair of machines, as the owner's blueprint does, with a pole in the free tile of each pair", function()
      local entities = layout.build(8, MEDIUM, wide)

      assert.are.same({
        "vn}FFF+v.",
        ">v}FFF}v.",
        "v<+FFF}>v",
        "vu.FFF}>v",
        "vn}FFF}>v",
        ">v}FFF.v<",
        "v<}FFF+n.",
        "vu}FFF}v<",
        "vn+FFF}>v",
        ">v.FFF}>v",
        "v<}FFF}>v",
        "vu}FFF.uv",
        "vn}FFF+vv",
        ">v}FFF}vn",
        "v<+FFF}>v",
        "vu.FFF}>v",
        "vn}FFF}>v",
        ">v}FFF.v<",
        "v<}FFF+nu",
        "vu}FFF}v<",
        "vn+FFF}>v",
        ">v.FFF}>v",
        "v<}FFF}>v",
        "vu}FFF+uv",
      }, picture.draw(entities, machines, -1, 0, 7, 23))
    end)

    it("drops from one output inserter on the curve for the first machine of a pair and on a stub for the second", function()
      local entities = layout.build(4, MEDIUM, {machine_size = 3, input_inserters = 1, output_inserters = 1, output_split = true})

      assert.are.same({"+v.", ".v.", "}>v", "}>v", "..v", ".v<"}, picture.draw(entities, machines, 5, 0, 7, 5))
    end)

    it("brings the second belt up one row below the last pair, when the first belt takes that pair", function()
      local entities = layout.build(5, MEDIUM, narrow)

      assert.are.same({"+vv", "}vn", "}>v", "..v", "..v", ".v<", ".vu"}, picture.draw(entities, machines, 5, 12, 7, 18))
    end)

    it("says the column is as tall as the belts, which run to the end of the pairs", function()
      local block = layout.chain_block({{machine_count = 5, load = 5, machine = NAMES.machine, shape = narrow}}, MEDIUM, {product_belt = true})

      assert.are.same({19, 7}, {block.height, block.product_column})
    end)

    -- The lowest tile of `column` that holds a belt or a piece of an underground belt.
    local function end_of(entities, column)
      local last
      for _, entity in ipairs(entities) do
        local tile = grid.top_left_tile(entity.position)
        if (entity.name == NAMES.belt or entity.name == NAMES.underground) and tile.x == column then
          last = math.max(last or tile.y, tile.y)
        end
      end
      return last
    end

    it("puts the product on both lanes of both belts, with no problem of power or of flow, for any number of machines from four", function()
      local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}
      local options = {machines = {[NAMES.machine] = {size = 3, eats = {"ore"}, makes = "plate"}}, raw = {[NAMES.machine] = true},
        product = "plate", supplies = {{x = 0, y = 0, item = "ore"}, {x = -1, y = 0, item = "ore"}}}
      local found, expected = {}, {}
      for count = 4, 10 do
        for output_inserters = 1, 2 do
          local shape = {machine_size = 3, input_inserters = 2, output_inserters = output_inserters, output_split = true,
            output_paired = true, second_input_belt = true}
          local entities = layout.build(count, MEDIUM, shape)
          local lanes = {}
          for column = 6, 7 do
            local at_end = tracer.lanes_at(entities, options, column, end_of(entities, column))
            lanes[#lanes + 1] = {at_end.left.plate == true, at_end.right.plate == true}
          end
          found[#found + 1] = {count, output_inserters, lanes, validator.validate(entities, catalog), tracer.problems(entities, options)}
          expected[#expected + 1] = {count, output_inserters, {{true, true}, {true, true}}, {}, {}}
        end
      end
      assert.are.same(expected, found)
    end)
  end)

  describe("two belts from a column into the next (see `Builder:add_transfer` and the owner's blueprint lanes-transfer-2belts.txt)", function()
    local MEDIUM = builders.medium_pole_names()
    local NEXT = "assembling-machine-1"
    local machines = {[NAMES.machine] = {size = 3, glyph = "F"}, [NEXT] = {size = 3, glyph = "A"}}

    local function two_columns(supplying, taking)
      local supplier = {machine_size = 3, input_inserters = 2, output_inserters = 1, output_split = true, output_paired = true, second_input_belt = true}
      local consumer = {machine_size = 3, input_inserters = 2, output_inserters = 1, input_from_below = true}
      return layout.chain_block({{machine_count = supplying, machine = NAMES.machine, shape = supplier},
        {machine_count = taking, machine = NEXT, shape = consumer}}, MEDIUM, {product_belt = true})
    end

    it("turns the outer belt north first and takes the inner one round it, then weaves them, mirrored from the input weave", function()
      local block = two_columns(4, 4)

      assert.are.same({
        "}>v^U+A",
        "}>v^<.A",
        "..v>^}A",
        ".uv^N}A",
        ".v>^^..",
        ".>>>^..",
      }, picture.draw(block.entities, machines, 5, 8, 11, 13))
    end)

    it("turns the belts under whichever is longer, the braid or the next column's weave", function()
      assert.are.same({14, 21, 26}, {two_columns(4, 4).height, two_columns(6, 3).height, two_columns(6, 8).height})
    end)

    it("gives the next column both belts with both lanes full, with no problem of power or of flow", function()
      local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}
      catalog[NEXT] = {kind = "machine", width = 3, height = 3, needs_power = true}
      local options = {machines = {[NAMES.machine] = {size = 3, eats = {"ore"}, makes = "plate"}, [NEXT] = {size = 3, eats = {"plate"}, makes = "gear"}},
        raw = {[NAMES.machine] = true}, product = "gear", supplies = {{x = 0, y = 0, item = "ore"}, {x = -1, y = 0, item = "ore"}}}
      local found, expected = {}, {}
      for _, counts in ipairs({{4, 4}, {8, 8}, {10, 5}, {6, 8}, {7, 3}}) do
        local block = two_columns(counts[1], counts[2])
        local lanes = {}
        for _, tile in ipairs({{8, block.height - 2}, {9, block.height - 1}}) do
          local belt = tracer.lanes_at(block.entities, options, tile[1], tile[2])
          lanes[#lanes + 1] = {belt.left.plate == true, belt.right.plate == true}
        end
        found[#found + 1] = {counts, lanes, validator.validate(block.entities, catalog), tracer.problems(block.entities, options)}
        expected[#expected + 1] = {counts, {{true, true}, {true, true}}, {}, {}}
      end
      assert.are.same(expected, found)
    end)

    it("does the same again after a column that takes two belts and splits its own product, as steel between plates and chests", function()
      local supplier = {machine_size = 3, input_inserters = 2, output_inserters = 1, output_split = true, output_paired = true, second_input_belt = true}
      local middle = {machine_size = 3, input_inserters = 2, output_inserters = 1, output_split = true, output_paired = true, input_from_below = true}
      local last = {machine_size = 3, input_inserters = 2, output_inserters = 1, input_from_below = true}
      local block = layout.chain_block({{machine_count = 8, machine = NAMES.machine, shape = supplier},
        {machine_count = 8, machine = "electric-furnace", shape = middle}, {machine_count = 4, machine = NEXT, shape = last}}, MEDIUM, {product_belt = true})
      local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}
      catalog["electric-furnace"] = {kind = "machine", width = 3, height = 3, needs_power = true}
      catalog[NEXT] = {kind = "machine", width = 3, height = 3, needs_power = true}
      local options = {
        machines = {[NAMES.machine] = {size = 3, eats = {"ore"}, makes = "plate"}, ["electric-furnace"] = {size = 3, eats = {"plate"}, makes = "steel"},
          [NEXT] = {size = 3, eats = {"steel"}, makes = "chest"}},
        raw = {[NAMES.machine] = true}, product = "chest", supplies = {{x = 0, y = 0, item = "ore"}, {x = -1, y = 0, item = "ore"}},
      }

      assert.are.same({{}, {}}, {validator.validate(block.entities, catalog), tracer.problems(block.entities, options)})
    end)
  end)
end)
