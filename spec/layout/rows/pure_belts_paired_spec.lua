-- spec/layout/rows/pure_belts_paired_spec.lua
-- A column of machines in twos, with one output inserter each, whose product another column takes on both lanes of its belt a, with
-- the other ingredient alone on belt b (scripts/layout/rows.lua and rows/arcs.lua, with scripts/planner/belts/double_lanes.lua): the cables of the
-- circuits. The trees are in spec/support/rows_helpers.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.rows_helpers")

local furnaces, woven_assembler, on_belt, build_pure, tile_of = helpers.furnaces, helpers.woven_assembler, helpers.on_belt, helpers.build_pure, helpers.tile_of

describe("rows", function()
  describe("cables on both lanes of belt a for circuit assemblers, whose iron plates ride belt b alone", function()
    local MEDIUM = builders.medium_pole_names()
    local CABLE_SHAPE = {machine_size = 3, input_inserters = 1, output_inserters = 1, output_paired = true}
    local MACHINES = {
      ["copper-furnace"] = {size = 2, eats = {"copper-ore"}, makes = "copper-plate"},
      ["cable-assembler"] = {size = 3, eats = {"copper-plate"}, makes = "copper-cable"},
      ["iron-furnace"] = {size = 2, eats = {"iron-ore"}, makes = "iron-plate"},
      ["circuit-assembler"] = {size = 3, eats = {"iron-plate", "copper-cable"}, makes = "circuit"},
    }

    -- Copper furnaces feed assemblers that make cables, in twos with an output inserter each, whose belt winds and takes both lanes of cables
    -- to the circuit assemblers: two inserters of each take them from belt a, and one takes the plates of the iron furnaces from belt b.
    local function circuits(cable_count, circuit_count)
      local cables = {machine_count = cable_count, load = cable_count, machine = "cable-assembler", shape = CABLE_SHAPE, suppliers = {furnaces("copper-furnace", 2)}}
      return woven_assembler(circuit_count, {a = 2, b = 1}, {cables, on_belt(furnaces("iron-furnace", 2), "b")}, "circuit-assembler")
    end

    local function options_of(inputs)
      return {
        machines = MACHINES, raw = {["copper-furnace"] = true, ["iron-furnace"] = true}, product = "circuit", supplies = inputs, underground_reach = 5,
        raw_lanes = {["copper-furnace"] = {"copper-ore", "coal"}, ["iron-furnace"] = {"iron-ore", "coal"}},
      }
    end

    local function catalog()
      local entries = builders.a_catalog{}
      for name, machine in pairs(MACHINES) do
        entries[name] = {kind = "machine", width = machine.size, height = machine.size, needs_power = true}
      end
      return entries
    end

    -- The first circuit assembler, from the top, as the tile it starts in.
    local function first_circuit_assembler(entities)
      local first
      for _, entity in ipairs(entities) do
        local tile = tile_of(entity, 3)
        if entity.name == "circuit-assembler" and (not first or tile.y < first.y) then
          first = tile
        end
      end
      return first
    end

    -- The items on the two lanes of belt a at the row of the machine's first, middle and last input inserter: belt a runs in the column two west of the
    -- machine, since the inserters stand in the column between.
    local function belt_a_lanes(entities, inputs)
      local machine = first_circuit_assembler(entities)
      local lanes = {}
      for row = machine.y, machine.y + 2 do
        lanes[#lanes + 1] = tracer.lanes_at(entities, options_of(inputs), machine.x - 2, row)
      end
      return lanes
    end

    for _, cable_count in ipairs({2, 3, 4, 5, 8, 9}) do
      for _, circuit_count in ipairs({1, 2, 4}) do
        local label = cable_count .. " cable assemblers and " .. circuit_count .. " circuit assemblers"

        it("puts the cables on both lanes of belt a at the inserters that take them, for " .. label, function()
          local entities, inputs = build_pure(circuits(cable_count, circuit_count), MEDIUM)

          local lanes = belt_a_lanes(entities, inputs)

          assert.are.same({left = {["copper-cable"] = true}, right = {["copper-cable"] = true}}, lanes[1]) -- the first inserter, on belt a
          assert.are.same({left = {["copper-cable"] = true}, right = {["copper-cable"] = true}}, lanes[3]) -- the last, on belt a too: two of the three take cables
          assert.are.same({["iron-plate"] = true}, lanes[2].left) -- the middle one takes the plates of belt b, which the tap puts on belt a's tile
          assert.are.same({}, lanes[2].right)
        end)

        it("passes the validator and the belt tracer, for " .. label, function()
          local entities, inputs = build_pure(circuits(cable_count, circuit_count), MEDIUM)

          local problems = validator.validate(entities, catalog())
          for _, problem in ipairs(tracer.problems(entities, options_of(inputs))) do
            problems[#problems + 1] = problem
          end

          assert.are.same({}, problems)
        end)
      end
    end

    it("gives every cable assembler one output inserter, which the machines in twos share between the two lanes", function()
      local entities = build_pure(circuits(6, 2), MEDIUM)

      local at_output_side = 0
      local cable_assembler
      for _, entity in ipairs(entities) do
        if entity.name == "cable-assembler" then
          cable_assembler = tile_of(entity, 3)
        end
      end
      for _, entity in ipairs(entities) do
        local tile = tile_of(entity, 1)
        if entity.name == builders.NAMES.inserter and tile.x == cable_assembler.x + 3 then -- the column right of the machines
          at_output_side = at_output_side + 1
        end
      end

      assert.are.equal(6, at_output_side)
    end)
  end)
end)
