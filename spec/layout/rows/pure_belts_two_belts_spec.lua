-- spec/layout/rows/pure_belts_two_belts_spec.lua
-- A column of machines whose product leaves on two belts (`bpgen.Shape.output_split`), which the column that eats it takes on two of its three
-- woven belts, a and b, with the other ingredient alone on belt c (scripts/layout/rows.lua, rows/column_tree.lua and rows/arcs.lua, with
-- scripts/planner/belts/double_lanes.lua): the cables of the circuits. The trees are in spec/support/rows_helpers.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local picture = require("spec.support.picture")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.rows_helpers")

local furnaces, woven_assembler, on_belt, build_pure, tile_of = helpers.furnaces, helpers.woven_assembler, helpers.on_belt, helpers.build_pure, helpers.tile_of

describe("rows", function()
  describe("cables on two belts, a and b, for circuit assemblers, whose iron plates ride belt c alone", function()
    local MEDIUM = builders.medium_pole_names()
    local CABLE_SHAPE = {machine_size = 3, input_inserters = 1, output_inserters = 1, output_paired = true, output_split = true}
    local MACHINES = {
      ["copper-furnace"] = {size = 2, eats = {"copper-ore"}, makes = "copper-plate"},
      ["cable-assembler"] = {size = 3, eats = {"copper-plate"}, makes = "copper-cable"},
      ["iron-furnace"] = {size = 2, eats = {"iron-ore"}, makes = "iron-plate"},
      ["circuit-assembler"] = {size = 3, eats = {"iron-plate", "copper-cable"}, makes = "circuit"},
    }
    local GLYPHS = {["cable-assembler"] = {size = 3, glyph = "C"}, ["circuit-assembler"] = {size = 3, glyph = "E"}}

    -- Copper furnaces feed assemblers that make cables, in twos with an output inserter each, whose product leaves on two belts, both lanes
    -- of each, which the circuit assemblers take with one inserter each on belts a and b; one more takes the plates of the iron furnaces from belt c.
    local function circuits(cable_count, circuit_count)
      local cables = {
        machine_count = cable_count, load = cable_count, machine = "cable-assembler", shape = CABLE_SHAPE, suppliers = {furnaces("copper-furnace", 2)},
        belt = "a", second_belt = "b",
      }
      return woven_assembler(circuit_count, {a = 1, b = 1, c = 1}, {cables, on_belt(furnaces("iron-furnace", 2), "c")}, "circuit-assembler")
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

    -- The topmost machine of a recipe, as the tile it starts in, and all of them.
    local function machines_named(entities, name)
      local found = {}
      for _, entity in ipairs(entities) do
        if entity.name == name then
          found[#found + 1] = tile_of(entity, 3)
        end
      end
      table.sort(found, function(first, second) return first.y < second.y end)
      return found
    end

    describe("a small blueprint, four cable assemblers and two circuit assemblers", function()
      -- Under the braid of the cable assemblers (the inner belt in the column right of their output inserters, and the outer belt beside it) the
      -- outer belt turns east first, in the row right under the braid, and goes into belt b; the inner belt goes one row lower, under the
      -- riser of belt b, into belt a, which is further east. Belt c, of the iron plates, comes up from its own arc (the column in the middle).
      --
      --      the columns 4 to 16 east of the cable assemblers, the rows 11 to 13 under their first:
      --   11 |uv........^.^   the inner belt comes up out of its hop, both go on down
      --   12 |v>>>>>>>>>^.^   the outer belt turns east into belt b (column 14)
      --   13 |>>>>>>>>>>>>^   the inner belt turns east a row lower into belt a (column 16)
      it("takes the outer belt into belt b and the inner one, a row lower, into belt a", function()
        local entities = build_pure(circuits(4, 2), MEDIUM)
        local cable = machines_named(entities, "cable-assembler")[1]

        local drawn = picture.draw(entities, GLYPHS, cable.x + 4, cable.y + 11, cable.x + 16, cable.y + 13)

        assert.are.same({
          "uv........^.^",
          "v>>>>>>>>>^.^",
          ">>>>>>>>>>>>^",
        }, drawn)
      end)
    end)

    for _, cable_count in ipairs({4, 5, 6, 8, 9, 12}) do
      for _, circuit_count in ipairs({1, 2, 4}) do
        local label = cable_count .. " cable assemblers and " .. circuit_count .. " circuit assemblers"

        it("shows every circuit assembler cables on both lanes at two of its inserters and plates at the third, for " .. label, function()
          local entities, inputs = build_pure(circuits(cable_count, circuit_count), MEDIUM)

          local seen = {}
          for _, machine in ipairs(machines_named(entities, "circuit-assembler")) do
            local cables, plates = 0, 0
            for row = machine.y, machine.y + 2 do
              local lanes = tracer.lanes_at(entities, options_of(inputs), machine.x - 2, row) -- belt a runs in the column two west of the machine
              if lanes.left["copper-cable"] and lanes.right["copper-cable"] then
                cables = cables + 1
              elseif lanes.left["iron-plate"] or lanes.right["iron-plate"] then
                plates = plates + 1
              end
            end
            seen[#seen + 1] = {cables, plates}
          end

          local expected = {}
          for index = 1, circuit_count do
            expected[index] = {2, 1}
          end
          assert.are.same(expected, seen)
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

    it("draws the braid of the cable assemblers once: they are one column, not two", function()
      local entities = build_pure(circuits(6, 2), MEDIUM)

      assert.are.equal(6, #machines_named(entities, "cable-assembler"))
    end)

    -- The plates from electric furnaces, 3 x 3 and burning no coal, in twos with an output inserter each: both lanes of belt c bring them.
    describe("with the plates on both lanes of belt c, from electric furnaces", function()
      local function electric_options(inputs)
        local options = options_of(inputs)
        options.machines = {["copper-furnace"] = MACHINES["copper-furnace"], ["cable-assembler"] = MACHINES["cable-assembler"],
          ["circuit-assembler"] = MACHINES["circuit-assembler"], ["electric-furnace"] = {size = 3, eats = {"iron-ore"}, makes = "iron-plate"}}
        options.raw = {["copper-furnace"] = true, ["electric-furnace"] = true}
        options.raw_lanes = {["copper-furnace"] = {"copper-ore", "coal"}, ["electric-furnace"] = {"iron-ore", "iron-ore"}}
        return options
      end

      local function electric_circuits(furnace_count, circuit_count)
        local root = circuits(8, circuit_count)
        root.suppliers[2] = {
          machine_count = furnace_count, load = furnace_count, machine = "electric-furnace", suppliers = {}, belt = "c",
          shape = {machine_size = 3, input_inserters = 1, output_inserters = 1, output_paired = true},
          feed = {items = {{name = "iron-ore", amount = 20 * furnace_count}}},
        }
        return root
      end

      for _, furnace_count in ipairs({2, 4, 5}) do
        for _, circuit_count in ipairs({1, 2, 4}) do
          local label = furnace_count .. " electric furnaces and " .. circuit_count .. " circuit assemblers"

          it("shows every circuit assembler plates on both lanes at its third inserter, for " .. label, function()
            local entities, inputs = build_pure(electric_circuits(furnace_count, circuit_count), MEDIUM)

            local seen, expected = {}, {}
            for index, machine in ipairs(machines_named(entities, "circuit-assembler")) do
              local plates = 0
              for row = machine.y, machine.y + 2 do
                local lanes = tracer.lanes_at(entities, electric_options(inputs), machine.x - 2, row)
                if lanes.left["iron-plate"] and lanes.right["iron-plate"] then
                  plates = plates + 1
                end
              end
              seen[index], expected[index] = plates, 1
            end

            assert.are.equal(circuit_count, #seen)
            assert.are.same(expected, seen)
          end)

          it("passes the validator and the belt tracer, for " .. label, function()
            local entities, inputs = build_pure(electric_circuits(furnace_count, circuit_count), MEDIUM)
            local entries = catalog()
            entries["electric-furnace"] = {kind = "machine", width = 3, height = 3, needs_power = true}

            local problems = validator.validate(entities, entries)
            for _, problem in ipairs(tracer.problems(entities, electric_options(inputs))) do
              problems[#problems + 1] = problem
            end

            assert.are.same({}, problems)
          end)
        end
      end
    end)
  end)
end)
