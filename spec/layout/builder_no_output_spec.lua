-- spec/layout/builder_no_output_spec.lua
-- A column of machines that keep what they make, 9 x 9 tiles like the rocket silo, which no inserter takes anything out of: no output inserters, no
-- output belt, and poles on the input side alone (scripts/layout/builder.lua and scripts/layout/builder/machines.lua). Positions are tiles, as in spec/layout_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.core.grid")
local picture = require("spec.support.picture")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES
local entities_named = builders.entities_named

describe("layout", function()
  describe("a column of machines that keep what they make", function()
    -- A plain inserter takes from belt a, next to the inserters, and a long-handed one from belt b, one column further west: three ingredients on
    -- two belts, as the rocket silo takes processing units, low density structures and rocket fuel.
    local shape = {machine_size = 9, input_inserters = 1, long_inserters = 1, output_inserters = 0}
    local machines = {[NAMES.machine] = {size = 9, glyph = "S"}}

    -- Two machines on their own, from column 0: the belt, the inserters (the first machine has its in its top rows and the second in its bottom rows, as
    -- the machines go in twos) and the machines, with nothing east of them. A pole stands under the inserters of the first and above those of the
    -- second, 13 rows apart, which a wire of a small pole does not reach: another stands between them, 6 and 7 rows from the two.
    it("draws the machines with their input inserters and belt, and nothing on the other side", function()
      local entities = layout.build(2, NAMES, shape)

      assert.are.same({
        "v}SSSSSSSSS",
        "v}SSSSSSSSS",
        "v+SSSSSSSSS",
        "v.SSSSSSSSS",
        "v.SSSSSSSSS",
        "v.SSSSSSSSS",
        "v.SSSSSSSSS",
        "v.SSSSSSSSS",
        "v+SSSSSSSSS",
        "v.SSSSSSSSS",
        "v.SSSSSSSSS",
        "v.SSSSSSSSS",
        "v.SSSSSSSSS",
        "v.SSSSSSSSS",
        "v.SSSSSSSSS",
        "v+SSSSSSSSS",
        "v}SSSSSSSSS",
        "v}SSSSSSSSS",
      }, picture.draw(entities, machines, 0, 0, 10, 17))
    end)

    it("has no entity east of the machines", function()
      local entities = layout.build(3, NAMES, shape)

      for _, entity in ipairs(entities) do
        local tile = grid.top_left_tile(entity.position, entity.name == NAMES.machine and 9 or 1, entity.name == NAMES.machine and 9 or 1)
        assert.is_true(tile.x + (entity.name == NAMES.machine and 8 or 0) <= 10, entity.name .. " at " .. tile.x .. "," .. tile.y)
      end
    end)

    -- The length of the longest wire of the entities, in tiles.
    local function longest_wire(entities)
      local by_number, longest = {}, 0
      for _, entity in ipairs(entities) do
        by_number[entity.entity_number] = entity
      end
      for _, entity in ipairs(entities) do
        for _, wire in ipairs(entity.wires or {}) do
          local to = by_number[wire[3]]
          longest = math.max(longest, math.sqrt((entity.position.x - to.position.x) ^ 2 + (entity.position.y - to.position.y) ^ 2))
        end
      end
      return longest
    end

    it("wires poles no further apart than a small pole holds, 7.5 tiles, nor a medium pole, 9", function()
      for _, machine_count in ipairs({2, 3, 4, 7}) do
        assert.is_true(longest_wire(layout.build(machine_count, NAMES, shape)) <= 7.5, machine_count .. " machines, small pole")
        assert.is_true(longest_wire(layout.build(machine_count, builders.medium_pole_names(), shape)) <= 9, machine_count .. " machines, medium pole")
      end
    end)

    it("has the poles of the input side alone", function()
      local entities = layout.build(2, NAMES, shape)

      local columns = {}
      for _, pole in ipairs(entities_named(entities, NAMES.pole)) do
        columns[grid.top_left_tile(pole.position).x] = true
      end
      assert.are.same({[1] = true}, columns)
    end)

    -- The column with belt b, which the rows draw in the column west of belt a (it stops at the last long-handed inserter): the validator wants
    -- something for every inserter to take from.
    local function with_belt_b(entities, machine_count)
      local last_row = 9 * machine_count - 1
      for row = 0, last_row do
        entities[#entities + 1] = {name = NAMES.belt, position = grid.position(-1, row), direction = defines.direction.south, entity_number = #entities + 1}
      end
      return entities
    end

    describe("with a beacon between the two machines of each pair", function()
      local MODULES = {{id = {name = "speed-module-3"}, items = {in_inventory = {{inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1}}}}}
      local with_beacon = {machine_size = 9, input_inserters = 1, long_inserters = 1, output_inserters = 0, beacon = {name = "beacon", modules = MODULES}}
      local beacon_machines = {[NAMES.machine] = {size = 9, glyph = "S"}, beacon = {size = 3, glyph = "B"}}

      -- The beacons stand right under the first machine of each pair, at the west edge of the machines, and reach both machines beside them. A pole
      -- stands beside each beacon, and in the rows between that and the poles of the machines, which are further apart than a wire of a small pole reaches.
      it("draws four machines with the beacons right under the first machine of each pair, and the poles on the input side", function()
        local entities = layout.build(4, NAMES, with_beacon)

        assert.are.same({
          "v}SSSSSSSSS",
          "v}SSSSSSSSS",
          "v+SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v+SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.BBB......",
          "v+BBB......",
          "v.BBB......",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v+SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v+SSSSSSSSS",
          "v}SSSSSSSSS",
          "v}SSSSSSSSS",
          "v}SSSSSSSSS",
          "v}SSSSSSSSS",
          "v+SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v+SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.BBB......",
          "v+BBB......",
          "v.BBB......",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v+SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v.SSSSSSSSS",
          "v+SSSSSSSSS",
          "v}SSSSSSSSS",
          "v}SSSSSSSSS",
        }, picture.draw(entities, beacon_machines, 0, 0, 10, 41))
      end)

      for _, machine_count in ipairs({2, 3, 4, 5, 6, 7, 8}) do
        it("powers every machine, inserter and beacon of " .. machine_count .. " machines, the poles in one network", function()
          local catalog = builders.a_catalog{}
          catalog[NAMES.machine] = {kind = "machine", width = 9, height = 9, needs_power = true}

          local entities = layout.build(machine_count, NAMES, with_beacon)
          for row = 0, 12 * machine_count do
            entities[#entities + 1] = {name = NAMES.belt, position = grid.position(-1, row), direction = defines.direction.south, entity_number = #entities + 1}
          end

          assert.are.same({}, validator.validate(entities, catalog))
        end)
      end
    end)

    for _, machine_count in ipairs({1, 2, 3, 4, 5, 6, 7}) do
      it("powers every machine and inserter of " .. machine_count .. " machines, the poles in one network", function()
        local catalog = builders.a_catalog{}
        catalog[NAMES.machine] = {kind = "machine", width = 9, height = 9, needs_power = true}

        assert.are.same({}, validator.validate(with_belt_b(layout.build(machine_count, NAMES, shape), machine_count), catalog))
      end)

      it("powers every machine and inserter of " .. machine_count .. " machines with the medium pole too", function()
        local catalog = builders.a_catalog{}
        catalog[NAMES.machine] = {kind = "machine", width = 9, height = 9, needs_power = true}

        local entities = layout.build(machine_count, builders.medium_pole_names(), shape)

        assert.are.same({}, validator.validate(with_belt_b(entities, machine_count), catalog))
      end)
    end
  end)
end)
