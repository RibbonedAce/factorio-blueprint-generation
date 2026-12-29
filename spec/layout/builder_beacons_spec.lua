-- spec/layout/builder_beacons_spec.lua
-- A column of machines with a beacon between the two machines of each pair (scripts/layout/builder.lua and scripts/layout/builder/machines.lua): where the
-- beacons stand, how they are powered, and which machines they reach. Positions are tiles, as in spec/layout_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.core.grid")
local picture = require("spec.support.picture")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES
local entities_named = builders.entities_named

describe("layout", function()
  describe("a column of machines with beacons", function()
    local MODULES = {{id = {name = "speed-module-3"}, items = {in_inventory = {{inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1}}}}}
    local beacon = {name = "beacon", modules = MODULES}
    local shape = {machine_size = 3, input_inserters = 1, output_inserters = 1, beacon = beacon}
    local machines = {[NAMES.machine] = {size = 3, glyph = "F"}, beacon = {size = 3, glyph = "B"}}

    -- Four machines on their own, from column 0: the belt of ore, the inserters (the machines go in twos: the first has its inserters in its top
    -- row and the second in its bottom row, so that the second and the third, which have no beacon between them, have theirs together), the
    -- machines, the beacons (right under the first machine of each pair, which the rows of the second take on), and the belt of the product.
    -- The poles stand in the free tile of each side, and a pole of its own on each side beside each beacon: those of the machines reach no
    -- further, and a wire from one to the next would be longer than a small pole holds.
    it("draws a beacon between the two machines of each pair, with a pole beside it on each side", function()
      local entities = layout.build(4, NAMES, shape)

      assert.are.same({
        "v}FFF}v",
        "v+FFF+v",
        "v.FFF.v",
        "v.BBB.v",
        "v+BBB+v",
        "v.BBB.v",
        "v.FFF.v",
        "v+FFF+v",
        "v}FFF}v",
        "v}FFF}v",
        "v.FFF.v",
        "v.FFF.v",
        "v.BBB.v",
        "v+BBB+v",
        "v.BBB.v",
        "v.FFF.v",
        "v+FFF+v",
        "v}FFF}v",
      }, picture.draw(entities, machines, 0, 0, 6, 17))
    end)

    -- The belt of ore ends at the last inserter that takes from it, in row 18, the top row of the fifth machine.
    it("draws the last machine of an odd number without a beacon, since it has no partner", function()
      local entities = layout.build(5, NAMES, shape)

      assert.are.same({
        "v.FFF.v",
        "v+FFF+v",
        "v}FFF}v",
        "v}FFF}v",
        "..FFF.v",
        "..FFF.v",
        ".......",
      }, picture.draw(entities, machines, 0, 15, 6, 21))
    end)

    it("has as many beacons as pairs", function()
      local entities = layout.build(7, NAMES, shape)

      assert.are.equal(3, #entities_named(entities, "beacon"))
    end)

    it("draws no beacon for a machine alone", function()
      local entities = layout.build(1, NAMES, shape)

      assert.are.equal(0, #entities_named(entities, "beacon"))
    end)

    it("asks for the modules of the beacon in the beacon", function()
      local entities = layout.build(2, NAMES, shape)

      assert.are.same(MODULES, entities_named(entities, "beacon")[1].items)
    end)

    it("draws a column without beacons as it was when the shape has none", function()
      local without = {machine_size = 3, input_inserters = 1, output_inserters = 1}

      local entities = layout.build(4, NAMES, without)

      assert.are.equal(0, #entities_named(entities, "beacon"))
    end)

    it("makes a column longer by the three rows of each beacon", function()
      local with = layout.build(6, NAMES, shape)
      local without = layout.build(6, NAMES, {machine_size = 3, input_inserters = 1, output_inserters = 1})

      local function last_row(entities)
        local last = 0
        for _, machine in ipairs(entities_named(entities, NAMES.machine)) do
          last = math.max(last, grid.top_left_tile(machine.position, 3, 3).y + 2)
        end
        return last
      end

      assert.are.equal(last_row(without) + 3 * 3, last_row(with))
    end)

    for _, machine_count in ipairs({2, 3, 4, 5, 6, 7, 12, 13, 25, 26}) do
      it("powers every machine, inserter and beacon of " .. machine_count .. " machines, the poles in one network", function()
        local catalog = builders.a_catalog{}
        catalog[NAMES.machine] = {kind = "machine", width = 3, height = 3, needs_power = true}

        assert.are.same({}, validator.validate(layout.build(machine_count, NAMES, shape), catalog))
      end)

      it("powers every machine, inserter and beacon of " .. machine_count .. " machines with the medium pole too", function()
        local catalog = builders.a_catalog{}
        catalog[NAMES.machine] = {kind = "machine", width = 3, height = 3, needs_power = true}

        assert.are.same({}, validator.validate(layout.build(machine_count, builders.medium_pole_names(), shape), catalog))
      end)
    end

    local function twos(count)
      local list = {}
      for index = 1, count do
        list[index] = 2
      end
      return list
    end

    for _, machine_count in ipairs({2, 3, 4, 5, 8, 9}) do
      it("reaches only the two machines of its pair, in a column of " .. machine_count .. " machines", function()
        local entities = layout.build(machine_count, NAMES, shape)

        local reached = {}
        for _, beacon_entity in ipairs(entities_named(entities, "beacon")) do
          reached[#reached + 1] = #builders.machines_reached(entities, beacon_entity, NAMES.machine)
        end

        assert.are.same(twos(math.floor(machine_count / 2)), reached)
      end)
    end

    describe("with rows of poles between the machines (an input side full of inserters)", function()
      local full = {machine_size = 3, input_inserters = 3, output_inserters = 1, beacon = beacon}

      -- The poles stand in the rows above each machine and below the last. The beacon takes the place of the row between the two machines of
      -- its pair, so there is a row of poles under the first, which reaches its last inserters, and the one above the second, under the beacon.
      it("draws the beacon under the first machine of its pair, with a row of poles at each end of it", function()
        local entities = layout.build(2, NAMES, full)

        assert.are.same({
          "v}FFF}v", -- row 1: the first machine
          "v}FFF.v",
          "v}FFF.v",
          "v+BBB+v", -- rows 4 to 6: the beacon, with poles beside the row under the first machine
          "v.BBB.v",
          "v.BBB.v",
          "v+...+v", -- row 7: the poles above the second machine
        }, picture.draw(entities, machines, 0, 1, 6, 7))
      end)

      for _, machine_count in ipairs({2, 3, 4, 5, 6}) do
        it("powers every machine, inserter and beacon of " .. machine_count .. " machines", function()
          local catalog = builders.a_catalog{}
          catalog[NAMES.machine] = {kind = "machine", width = 3, height = 3, needs_power = true}

          assert.are.same({}, validator.validate(layout.build(machine_count, NAMES, full), catalog))
        end)
      end
    end)
  end)
end)
