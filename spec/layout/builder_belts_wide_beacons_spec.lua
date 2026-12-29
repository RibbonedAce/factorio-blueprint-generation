-- spec/layout/builder_belts_wide_beacons_spec.lua
-- Machines of 3 x 3 that burn no fuel built wide with a second belt of their ingredient (see spec/layout/builder_belts_wide_fuelless_spec.lua), with a
-- beacon between the two machines of each pair: the weave of the two belts goes by the pair, so that every machine takes one inserter from each
-- belt. Positions are tiles, as in spec/layout_spec.lua.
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
  describe("machines of 3 x 3 built wide with two woven input belts and beacons between them", function()
    local MEDIUM = builders.medium_pole_names()
    local MODULES = {{id = {name = "speed-module-3"}, items = {in_inventory = {{inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1}}}}}
    local wide = {
      machine_size = 3, input_inserters = 2, output_inserters = 1, output_paired = true, second_input_belt = true,
      beacon = {name = "beacon", modules = MODULES},
    }
    local machines = {[NAMES.machine] = {size = 3, glyph = "F"}, beacon = {size = 3, glyph = "B"}}

    -- Two machines (F) with the beacon (B) between them, from column -1: belt b, belt a, the input inserters (in the top two rows of the first machine
    -- and the bottom two of the second), the machines, the output inserters and the winding belt. The pattern of four rows (n the entrance of belt a, u its
    -- exit, > v and v < the detour of belt b) starts at the top of the first machine and ends in the last row of the second; belt a runs on as plain
    -- belt through the row between them.
    it("draws two machines with each taking one inserter from each belt: a pattern of four rows for each, and a plain row of belt a between", function()
      local entities = layout.build(2, MEDIUM, wide)

      assert.are.same({
        ".......v.",
        "vn}FFF}>v",
        ">v}FFF+.v",
        "v<+FFF..v",
        "vu.BBB..v",
        "vv+BBB+.v",
        "vn.BBB..v",
        ">v+FFF..v",
        "v<}FFF+.v",
        "vu}FFF}>v",
      }, picture.draw(entities, machines, -1, -1, 7, 8))
    end)

    it("ends belt a in an exit two rows under the last inserter after an odd number of machines, as it does without beacons", function()
      local entities = layout.build(3, MEDIUM, wide)

      assert.are.same({"vu}FFF}>v", "vn}FFF}v<", ">v}FFF.>v", "..+FFF..v", ".u......."}, picture.draw(entities, machines, -1, 8, 7, 12))
    end)

    -- Belt a carries "a" and belt b carries "b": what the tiles in front of each machine's input inserters hold.
    local function belts_taken_by_each_machine(machine_count)
      local entities = layout.build(machine_count, MEDIUM, wide)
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

    for _, machine_count in ipairs({2, 3, 4, 5, 6, 7, 8, 9, 12, 13}) do
      it("lets each of " .. machine_count .. " machines take belt a with one inserter and belt b with the other", function()
        local expected = {}
        for machine = 1, machine_count do
          expected[machine] = "a,b"
        end

        assert.are.same(expected, belts_taken_by_each_machine(machine_count))
      end)
    end

    for _, names in ipairs({MEDIUM, NAMES}) do
      for _, machine_count in ipairs({2, 3, 4, 5, 8, 11, 24, 47, 48}) do
        it("powers every machine, inserter and beacon of " .. machine_count .. " machines with the " .. names.pole .. ", the poles in one network", function()
          local catalog = builders.a_catalog{}
          catalog[names.machine] = {kind = "machine", width = 3, height = 3, needs_power = true}

          assert.are.same({}, validator.validate(layout.build(machine_count, names, wide), catalog))
        end)
      end
    end
  end)
end)
