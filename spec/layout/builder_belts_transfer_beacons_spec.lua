-- spec/layout/builder_belts_transfer_beacons_spec.lua
-- A column of 3 x 3 machines that takes its one ingredient from two belts that come up from the column before (`Builder:add_transfer`), with a beacon
-- between the two machines of each pair: the weave of the two belts goes by the pair (`Builder:weave_step`), so that every machine takes one
-- inserter from each belt. Positions are tiles, as in spec/layout_spec.lua.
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

describe("layout", function()
  describe("two belts from a column into the next, which has beacons between its machines", function()
    local MEDIUM = builders.medium_pole_names()
    local NEXT = "assembling-machine-1"
    local MODULES = {{id = {name = "speed-module-3"}, items = {in_inventory = {{inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1}}}}}
    local machines = {[NAMES.machine] = {size = 3, glyph = "F"}, [NEXT] = {size = 3, glyph = "A"}, beacon = {size = 3, glyph = "B"}}

    -- `splitting` makes the next column put its own product on two belts, which has its beacons between one pair of machines and the next.
    local function two_columns(supplying, taking, splitting)
      local supplier = {machine_size = 3, input_inserters = 2, output_inserters = 1, output_split = true, output_paired = true, second_input_belt = true}
      local consumer = {
        machine_size = 3, input_inserters = 2, output_inserters = 1, input_from_below = true, beacon = {name = "beacon", modules = MODULES},
        output_split = splitting, output_paired = splitting,
      }
      return layout.chain_block({{machine_count = supplying, machine = NAMES.machine, shape = supplier},
        {machine_count = taking, machine = NEXT, shape = consumer}}, MEDIUM, {product_belt = true})
    end

    -- The two belts weave in the columns 8 (belt b) and 9 (belt a), the input inserters of the next column stand in column 10, its machines from column 11.
    -- The belts run north: the pattern of four rows (N the entrance of belt a, U its exit, < and ^ the detour of belt b) starts in the last row of the
    -- second machine and ends in the top row of the first, and belt a runs on as plain belt through the row between them.
    it("weaves them by the pair of machines: a pattern of four rows for each machine, and a plain row of belt a between", function()
      local block = two_columns(4, 2)

      assert.are.same({
        "+v.^U}A",
        ".v.^<}A",
        "}>v>^+A",
        "}>v^N.B",
        "..v^^+B",
        ".v<^U.B",
        "+n.^<+A",
        ".v<>^}A",
        "}>v^N}A",
      }, picture.draw(block.entities, machines, 5, 0, 11, 8))
    end)

    -- The belt each input inserter of each machine of the next column takes from: an underground belt in the column beside the inserters is belt a, a
    -- belt is the detour of belt b.
    local function belts_taken_by_each_machine(count, splitting)
      local block = two_columns(4, count, splitting)
      local tops = {}
      for _, machine in ipairs(entities_named(block.entities, NEXT)) do
        tops[#tops + 1] = grid.top_left_tile(machine.position, 3, 3).y
      end
      table.sort(tops)
      local taken = {}
      for index, top in ipairs(tops) do
        local letters = {}
        for _, inserter in ipairs(entities_named(block.entities, NAMES.inserter)) do
          local tile = grid.top_left_tile(inserter.position)
          if tile.x == 10 and tile.y >= top and tile.y < top + 3 then
            letters[#letters + 1] = helpers.name_at(block.entities, 9, tile.y) == NAMES.underground and "a" or "b"
          end
        end
        table.sort(letters)
        taken[index] = table.concat(letters, ",")
      end
      return taken
    end

    for _, count in ipairs({2, 3, 4, 5, 6, 7, 8, 9, 12}) do
      it("lets each of " .. count .. " machines take belt a with one inserter and belt b with the other", function()
        local expected = {}
        for machine = 1, count do
          expected[machine] = "a,b"
        end

        assert.are.same(expected, belts_taken_by_each_machine(count))
      end)
    end

    for _, count in ipairs({3, 4, 5, 6, 7, 8, 9, 12, 13}) do
      it("lets each of " .. count .. " machines that put their product on two belts take belt a with one inserter and belt b with the other", function()
        local expected = {}
        for machine = 1, count do
          expected[machine] = "a,b"
        end

        assert.are.same(expected, belts_taken_by_each_machine(count, true))
      end)
    end

    it("gives the next column both belts with both lanes full, with no problem of power or of flow", function()
      local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}
      catalog[NEXT] = {kind = "machine", width = 3, height = 3, needs_power = true}
      local options = {machines = {[NAMES.machine] = {size = 3, eats = {"ore"}, makes = "plate"}, [NEXT] = {size = 3, eats = {"plate"}, makes = "gear"}},
        raw = {[NAMES.machine] = true}, product = "gear", supplies = {{x = 0, y = 0, item = "ore"}, {x = -1, y = 0, item = "ore"}}}
      local found, expected = {}, {}
      for _, counts in ipairs({{4, 4}, {8, 8}, {10, 5}, {6, 8}, {7, 3}, {4, 12}, {8, 13}}) do
        local block = two_columns(counts[1], counts[2])
        found[#found + 1] = {counts, validator.validate(block.entities, catalog), tracer.problems(block.entities, options)}
        expected[#expected + 1] = {counts, {}, {}}
      end
      assert.are.same(expected, found)
    end)
  end)
end)
