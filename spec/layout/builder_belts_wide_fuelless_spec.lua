-- spec/layout/builder_belts_wide_fuelless_spec.lua
-- Machines of 3 x 3 that burn no fuel built wide with a second belt of their ingredient, like the electric furnaces that smelt bricks:
-- two woven input belts, one input inserter on each, and the output belt that winds in twos (scripts/layout/builder/belts.lua).
-- Positions are tiles, as in spec/layout_spec.lua.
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
  describe("machines of 3 x 3 built wide with two woven input belts: the weave of four rows beside machines of three", function()
    -- Four machines (F), from column -1: belt b, belt a, the input inserters (two in every machine: in its top two rows for
    -- the first of a pair, its bottom two for the second), the machines, the output inserters and the winding belt. Belt a goes
    -- under the column beside the inserters for two rows out of four (n the entrance, u the exit) and belt b comes into that
    -- column for them (> v and v <), so every pair of rows an inserter takes from has a tile of each belt. The poles stand
    -- in the free tiles of both sides.
    local MEDIUM = builders.medium_pole_names()
    local wide = {machine_size = 3, input_inserters = 2, output_inserters = 1, output_paired = true, second_input_belt = true}
    local machines = {[NAMES.machine] = {size = 3, glyph = "F"}}

    it("draws four machines with each taking one inserter from each belt", function()
      local entities = layout.build(4, MEDIUM, wide)

      assert.are.same({
        ".......v.",
        "vn}FFF}>v",
        ">v}FFF+.v",
        "v<+FFF..v",
        "vu.FFF..v",
        "vn}FFF+.v",
        ">v}FFF}>v",
        "v<}FFF}v<",
        "vu}FFF.>v",
        "vn+FFF..v",
        ">v.FFF..v",
        "v<}FFF+.v",
        "vu}FFF}>v",
      }, picture.draw(entities, machines, -1, -1, 7, 11))
    end)

    it("ends belt a in an exit two rows under the last inserter when the fifth machine stops half way through the weave", function()
      local entities = layout.build(5, MEDIUM, wide)

      assert.are.same({"vn}FFF}v<", ">v}FFF.>v", "..+FFF..v", ".u......."}, picture.draw(entities, machines, -1, 12, 7, 15))
    end)

    it("lists the second input belt after the first among the belts of raw items, at column -1", function()
      local block = layout.chain_block({{machine_count = 4, load = 4, machine = NAMES.machine, shape = wide}}, MEDIUM, {product_belt = true})

      assert.are.same({{0, 0}, {-1, 0}}, {{block.raw_belts[1].column, block.raw_belts[1].row}, {block.raw_belts[2].column, block.raw_belts[2].row}})
    end)

    -- Belt a carries "a" and belt b carries "b": what the tiles in front of each machine's two input inserters hold.
    local function belts_taken_by_each_machine(machine_count)
      local entities = layout.build(machine_count, MEDIUM, wide)
      local options = {machines = {}, raw = {}, product = "x", supplies = {{x = 0, y = 0, item = "a"}, {x = -1, y = 0, item = "b"}}}
      local rows_of = {}
      for _, inserter in ipairs(entities_named(entities, NAMES.inserter)) do
        local tile = grid.top_left_tile(inserter.position)
        if tile.x == 1 then
          local machine = math.floor(tile.y / 3) + 1
          rows_of[machine] = rows_of[machine] or {}
          rows_of[machine][#rows_of[machine] + 1] = tile.y
        end
      end
      local taken = {}
      for machine = 1, machine_count do
        local items = {}
        for _, row in ipairs(rows_of[machine]) do
          for item in pairs(tracer.lanes_at(entities, options, 0, row).left) do
            items[#items + 1] = item
          end
        end
        table.sort(items)
        taken[machine] = table.concat(items, ",")
      end
      return taken
    end

    for _, machine_count in ipairs({1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 13}) do
      it("lets each of " .. machine_count .. " machines take belt a with one inserter and belt b with the other", function()
        local expected = {}
        for machine = 1, machine_count do
          expected[machine] = "a,b"
        end

        assert.are.same(expected, belts_taken_by_each_machine(machine_count))
      end)
    end

    for _, names in ipairs({MEDIUM, NAMES}) do
      for _, machine_count in ipairs({1, 2, 3, 4, 5, 8, 11, 24, 47, 48}) do
        it("powers every machine and inserter of " .. machine_count .. " machines with the " .. names.pole .. ", the poles in one network", function()
          local catalog = builders.a_catalog{}
          catalog[names.machine] = {kind = "machine", width = 3, height = 3, needs_power = true}

          assert.are.same({}, validator.validate(layout.build(machine_count, names, wide), catalog))
        end)
      end
    end
  end)
end)
