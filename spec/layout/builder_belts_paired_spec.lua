-- spec/layout/builder_belts_paired_spec.lua
-- Machines of 3 x 3 that burn no fuel built wide, like the electric furnace: one input inserter and one output inserter each, and an
-- output belt that winds in twos, so that the product rides both lanes (scripts/layout/builder.lua and scripts/layout/builder/belts.lua). Positions are
-- tiles, as in spec/layout_spec.lua.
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
  describe("machines of 3 x 3 built wide: an output belt that winds in twos, and nothing else different", function()
    local MEDIUM = builders.medium_pole_names()
    local ASSEMBLER = "assembling-machine-1"
    local paired = {machine_size = 3, input_inserters = 1, output_inserters = 1, output_paired = true}
    local assembler_shape = {machine_size = 3, input_inserters = 2, output_inserters = 1}
    local machines = {[NAMES.machine] = {size = 3, glyph = "F"}, [ASSEMBLER] = {size = 3, glyph = "A"}}

    -- The machines (F), then the assemblers (when there are any) with a belt of plates between them.
    local function paired_chain(machine_count, assembler_count)
      return layout.build_chain({
        {machine_count = machine_count, load = machine_count, machine = NAMES.machine, shape = paired},
        {machine_count = assembler_count, load = assembler_count, machine = ASSEMBLER, shape = assembler_shape},
      }, MEDIUM)
    end

    -- Four machines on their own, from column 0: the belt of ore, the inserters (one in each machine: the machines go in twos, so the
    -- first machine's output inserter is in its top row and the second's in its bottom row, which puts the second's and the third's in
    -- adjacent rows), the inner column of the winding belt and the outer one. The belt winds as for the chemical plants and the
    -- assembling machines with a fast inserter: the first machine alone on a curve, the second and third at a seam, the fourth alone.
    -- The poles stand in the free tile of each side.
    it("draws four machines on their own with the belt winding between the output inserters that stand together", function()
      local entities = layout.build(4, MEDIUM, paired)

      assert.are.same({
        "......v...",
        "v}FFF}>v..",
        "v+FFF+.v..",
        "v.FFF..v..",
        "v.FFF..v..",
        "v+FFF+.v..",
        "v}FFF}>v..",
        "v}FFF}v<..",
        "v.FFF.>v..",
        "v.FFF..v..",
        "v.FFF..v..",
        "v+FFF+.v..",
        "v}FFF}>v..",
      }, picture.draw(entities, machines, 0, -1, 9, 11))
    end)

    it("draws an odd machine at the end like the first, alone on a curve", function()
      local entities = layout.build(5, MEDIUM, paired)

      assert.are.same({
        "v}FFF}v<..",
        "..FFF.>v..",
        "..FFF..v..",
      }, picture.draw(entities, machines, 0, 12, 9, 14))
    end)

    it("runs the belt north, reflected, to a column that needs the lowest machines' plates, and south otherwise", function()
      local north = paired_chain(4, 1)
      local south = paired_chain(4, 6)

      assert.are.same({
        {"v}FFF}>^}AAA}v.", "v+FFF+.^}AAA+v.", "v.FFF..^.AAA.v.", "v.FFF..^.......", "v+FFF+>^.......", "v}FFF}^<.......", "v}FFF}>^......."},
        {"v}FFF}>v}AAA}v.", "v+FFF+.v}AAA+v.", "v.FFF..v+AAA.v.", "v.FFF..v.AAA.v.", "v+FFF+.v}AAA+v.", "v}FFF}>v}AAA}v.", "v}FFF}v<}AAA}v."},
      }, {picture.draw(north, machines, 0, 0, 14, 6), picture.draw(south, machines, 0, 0, 14, 6)})
    end)

    -- Every machine makes an item of its own, so the tracer tells which machines' plates ride which lane of the belt between the columns,
    -- read at the end of the belt (the end it runs to).
    local function plates_per_lane(machine_count, assembler_count)
      local entities = paired_chain(machine_count, assembler_count)
      local made = entities_named(entities, NAMES.machine)
      table.sort(made, function(first, second) return first.position.y < second.position.y end)
      local options = {machines = {}, raw = {}, product = "gear", supplies = {{x = 0, y = 0, item = "ore"}}}
      local eaten = {}
      for index, machine in ipairs(made) do
        machine.name = "furnace-" .. index
        options.machines[machine.name] = {size = 3, eats = {"ore"}, makes = "plate-" .. index}
        options.raw[machine.name] = true
        eaten[index] = "plate-" .. index
      end
      options.machines[ASSEMBLER] = {size = 3, eats = eaten, makes = "gear"}
      local belt_rows = {}
      for _, belt in ipairs(entities_named(entities, NAMES.belt)) do
        local tile = grid.top_left_tile(belt.position)
        if tile.x == 7 then
          belt_rows[#belt_rows + 1] = {row = tile.y, direction = belt.direction}
        end
      end
      table.sort(belt_rows, function(first, second) return first.row < second.row end)
      local north = belt_rows[2].direction == defines.direction.north
      local lanes = tracer.lanes_at(entities, options, 7, north and belt_rows[1].row or belt_rows[#belt_rows].row)
      local function count(set)
        local total = 0
        for _ in pairs(set) do
          total = total + 1
        end
        return total
      end
      return {count(lanes.left), count(lanes.right)}
    end

    for machine_count = 2, 14 do
      it("puts the plates of " .. machine_count .. " machines on the two lanes of a belt that runs south, half on each", function()
        local lanes = plates_per_lane(machine_count, 40)

        assert.are.same({math.max(lanes[1], lanes[2]), math.min(lanes[1], lanes[2])}, {math.ceil(machine_count / 2), math.floor(machine_count / 2)})
      end)

      it("puts the plates of " .. machine_count .. " machines on the two lanes of a belt that runs north, half on each", function()
        local lanes = plates_per_lane(machine_count, 1)

        assert.are.same({math.max(lanes[1], lanes[2]), math.min(lanes[1], lanes[2])}, {math.ceil(machine_count / 2), math.floor(machine_count / 2)})
      end)
    end

    for _, machine_count in ipairs({1, 2, 3, 4, 5, 12, 25, 48}) do
      it("powers every machine and inserter of " .. machine_count .. " machines and the assemblers after them, the poles in one network", function()
        local catalog = builders.a_catalog{}
        catalog[NAMES.machine] = {kind = "machine", width = 3, height = 3, needs_power = true}
        catalog[ASSEMBLER] = {kind = "machine", width = 3, height = 3, needs_power = true}

        assert.are.same({}, validator.validate(paired_chain(machine_count, 3), catalog))
      end)
    end
  end)
end)
