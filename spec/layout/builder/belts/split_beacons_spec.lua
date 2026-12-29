-- spec/layout/builder/belts/split_beacons_spec.lua
-- A column of 3 x 3 machines whose product leaves on two belts (see spec/layout/builder/belts/split_spec.lua) with a beacon between one pair of
-- machines and the next (`bpgen.MachineColumn.between_pairs`): the belts run straight down past it, the second one coming up out of its underground
-- belt in the first row of the beacon. Positions are tiles, as in spec/layout_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.core.grid")
local picture = require("spec.support.picture")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES
local entities_named = builders.entities_named

describe("layout", function()
  describe("machines of 3 x 3 whose product leaves on two belts, with beacons between the pairs", function()
    local MEDIUM = builders.medium_pole_names()
    local MODULES = {{id = {name = "speed-module-3"}, items = {in_inventory = {{inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1}}}}}
    local beacon = {name = "beacon", modules = MODULES}
    local machines = {[NAMES.machine] = {size = 3, glyph = "F"}, beacon = {size = 3, glyph = "B"}}
    local narrow = {machine_size = 3, input_inserters = 1, output_inserters = 2, output_split = true, beacon = beacon}

    local function wide(output_inserters)
      return {
        machine_size = 3, input_inserters = 2, output_inserters = output_inserters, output_split = true, output_paired = true, second_input_belt = true,
        beacon = beacon,
      }
    end

    -- Six machines, the input belt of ore, the input inserters, the machines (F) and the beacons (B) between the three pairs, the output inserters
    -- and the poles, and the two belts in the columns 6 and 7 (n and u the entrance and the exit of an underground belt that goes south). A pair is as
    -- it is without beacons; between them the belts run straight down, and the second belt, which went under the first pair that the first belt
    -- takes, comes up in the first row of the beacon after it.
    it("draws the belts straight down past the beacons, with a pole beside each beacon on both sides", function()
      local entities = layout.build(6, MEDIUM, narrow)

      assert.are.same({
        "v}FFF+v.",
        "v+FFF}v.",
        "v.FFF}>v",
        "v.FFF}>v",
        "v+FFF}>v",
        "v}FFF.v<",
        "v.BBB.v.",
        "v+BBB+v.",
        "v.BBB.v.",
        "v}FFF+n.",
        "v+FFF}v<",
        "v.FFF}>v",
        "v.FFF}>v",
        "v+FFF}>v",
        "v}FFF.uv",
        "v.BBB.vv",
        "v+BBB+vv",
        "v.BBB.vv",
        "v}FFF+vv",
        "v+FFF}vn",
        "v.FFF}>v",
        "v.FFF}>v",
        "v+FFF}>v",
        "v}FFF+v<",
        "......vu",
      }, picture.draw(entities, machines, 0, 0, 7, 24))
    end)

    it("has a beacon between each pair of pairs: none for two machines or fewer, one for three or four, two for five or six", function()
      local counts = {}
      for count = 1, 8 do
        counts[count] = #entities_named(layout.build(count, MEDIUM, narrow), "beacon")
      end

      assert.are.same({0, 0, 1, 1, 2, 2, 3, 3}, counts)
    end)

    -- Belt a carries "a" and belt b carries "b": what the tiles in front of each machine's input inserters hold.
    local function belts_taken_by_each_machine(machine_count)
      local entities = layout.build(machine_count, MEDIUM, wide(1))
      local options = {machines = {}, raw = {}, product = "x", supplies = {{x = 0, y = 0, item = "a"}, {x = -1, y = 0, item = "b"}}}
      local tops = {}
      for _, machine in ipairs(entities_named(entities, NAMES.machine)) do
        tops[#tops + 1] = grid.top_left_tile(machine.position, 3, 3).y
      end
      table.sort(tops)
      local taken = {}
      for index, top in ipairs(tops) do
        local items = {}
        for _, inserter in ipairs(entities_named(entities, NAMES.inserter)) do
          local tile = grid.top_left_tile(inserter.position)
          if tile.x == 1 and tile.y >= top and tile.y < top + 3 then
            for item in pairs(tracer.lanes_at(entities, options, 0, tile.y).left) do
              items[#items + 1] = item
            end
          end
        end
        table.sort(items)
        taken[index] = table.concat(items, ",")
      end
      return taken
    end

    for _, machine_count in ipairs({3, 4, 5, 6, 7, 8, 9, 12, 13}) do
      it("lets each of " .. machine_count .. " machines that take two belts take belt a with one inserter and belt b with the other", function()
        local expected = {}
        for machine = 1, machine_count do
          expected[machine] = "a,b"
        end

        assert.are.same(expected, belts_taken_by_each_machine(machine_count))
      end)
    end

    -- Two columns that take two belts and split their product, and one that takes the last two belts (steel between plates and chests, with beacons).
    it("hands two belts from a column to the next through the rows of the beacons, for any numbers of machines in a chain of three", function()
      local NEXT = "assembling-machine-1"
      local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}
      catalog["electric-furnace"] = {kind = "machine", width = 3, height = 3, needs_power = true}
      catalog[NEXT] = {kind = "machine", width = 3, height = 3, needs_power = true}
      local options = {
        machines = {[NAMES.machine] = {size = 3, eats = {"ore"}, makes = "plate"}, ["electric-furnace"] = {size = 3, eats = {"plate"}, makes = "steel"},
          [NEXT] = {size = 3, eats = {"steel"}, makes = "chest"}},
        raw = {[NAMES.machine] = true}, product = "chest", supplies = {{x = 0, y = 0, item = "ore"}, {x = -1, y = 0, item = "ore"}},
      }
      local found, expected = {}, {}
      for _, counts in ipairs({{8, 8, 4}, {6, 5, 7}, {9, 4, 12}, {5, 10, 3}}) do
        local supplier = wide(1)
        local middle = {machine_size = 3, input_inserters = 2, output_inserters = 1, output_split = true, output_paired = true, input_from_below = true, beacon = beacon}
        local last = {machine_size = 3, input_inserters = 2, output_inserters = 1, input_from_below = true, beacon = beacon}
        local block = layout.chain_block({{machine_count = counts[1], machine = NAMES.machine, shape = supplier},
          {machine_count = counts[2], machine = "electric-furnace", shape = middle}, {machine_count = counts[3], machine = NEXT, shape = last}}, MEDIUM, {product_belt = true})
        found[#found + 1] = {counts, validator.validate(block.entities, catalog), tracer.problems(block.entities, options)}
        expected[#expected + 1] = {counts, {}, {}}
      end

      assert.are.same(expected, found)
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

    for _, poles in ipairs({{"medium", MEDIUM}}) do
      for count = 4, 13 do
        for output_inserters = 1, 2 do
          it("puts the product on both lanes of both belts, with no problem of power or of flow, for " .. count .. " machines of " .. output_inserters
            .. " output inserters, with the " .. poles[1] .. " pole", function()
            local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}
            local options = {machines = {[NAMES.machine] = {size = 3, eats = {"ore"}, makes = "plate"}}, raw = {[NAMES.machine] = true},
              product = "plate", supplies = {{x = 0, y = 0, item = "ore"}, {x = -1, y = 0, item = "ore"}}}
            local entities = layout.build(count, poles[2], wide(output_inserters))
            local lanes = {}
            for column = 6, 7 do
              local at_end = tracer.lanes_at(entities, options, column, end_of(entities, column))
              lanes[#lanes + 1] = {at_end.left.plate == true, at_end.right.plate == true}
            end

            assert.are.same({{true, true}, {true, true}}, lanes)
            assert.are.same({}, validator.validate(entities, catalog))
            assert.are.same({}, tracer.problems(entities, options))
          end)
        end
      end
    end
  end)
end)
