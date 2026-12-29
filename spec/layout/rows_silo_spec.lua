-- spec/layout/rows_silo_spec.lua
-- A final column of machines of 9 x 9 that keep what they make, the rocket silo, built as a row of columns (scripts/layout/rows.lua): it takes three
-- ingredients on two belts, the third by long-handed inserters or, for a blueprint that can weave its belts, from woven belts by plain inserters in the
-- three rows of the pattern, and has no product belt. Every tree is checked by the generic validator and the belt tracer, as those of
-- spec/layout/rows_spec.lua are.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local grid = require("scripts.core.grid")
local rows = require("scripts.layout.rows")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.rows_helpers")

local NAMES = builders.NAMES
local build_pure = helpers.build_pure
local furnaces = helpers.furnaces
local assemblers = helpers.assemblers
local silo = helpers.silo
local on_belt = helpers.on_belt

describe("rows", function()
  describe("a final column of machines that keep what they make", function()
    local machines = {
      ["iron-furnace"] = {size = 2, eats = {"iron-ore"}, makes = "iron-plate"},
      ["copper-furnace"] = {size = 2, eats = {"copper-ore"}, makes = "copper-plate"},
      ["brick-furnace"] = {size = 2, eats = {"stone"}, makes = "stone-brick"},
      ["cable-assembler"] = {size = 3, eats = {"copper-plate"}, makes = "copper-cable"},
      silo = {size = 9, eats = {"iron-plate", "copper-cable", "stone-brick"}, makes = "rocket-part"},
    }
    local raw = {["iron-furnace"] = true, ["copper-furnace"] = true, ["brick-furnace"] = true}
    local raw_lanes = {["iron-furnace"] = {"iron-ore", "coal"}, ["copper-furnace"] = {"copper-ore", "coal"}, ["brick-furnace"] = {"stone", "coal"}}

    local function catalog()
      local entries = builders.a_catalog{pole_supply_radius = 2.5, pole_wire_reach = 7.5}
      for name, machine in pairs(machines) do
        entries[name] = {kind = "machine", width = machine.size, height = machine.size, needs_power = machine.size > 2}
      end
      return entries
    end

    -- The two ways to bring in the raw items: a belt for every chain, and one belt of each material.
    local designs = {
      {suffix = "", build = function(root) return rows.build(root, NAMES) end, lanes = function() return {} end},
      {
        suffix = ", with one belt of each material", build = build_pure,
        lanes = function(_, supplies) return {supplies = supplies, raw_lanes = raw_lanes, underground_reach = helpers.UNDERGROUND_REACH} end,
      },
    }

    -- Iron plates and stone bricks, and cables from copper plates: the three ingredients, the last two on belt b.
    local function silos(iron_count, brick_count, silo_count, forward, make)
      local suppliers = {
        on_belt(furnaces("brick-furnace", brick_count), "b"),
        furnaces("iron-furnace", iron_count),
        on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 2)}), "b"),
      }
      if forward then
        suppliers = {suppliers[2], suppliers[3], suppliers[1]}
      end
      return make(silo_count, suppliers)
    end

    -- The silos take their second belt by a long-handed inserter, or, where the blueprint can weave, from woven belts with plain inserters only.
    local kinds = {{suffix = " with long-handed inserters", make = silo}, {suffix = " with woven belts", make = helpers.woven_silo}}

    for _, iron_count in ipairs({1, 4}) do
      for _, brick_count in ipairs({1, 3}) do
        for _, silo_count in ipairs({1, 2, 5}) do
          for _, forward in ipairs({true, false}) do
            local label = string.format("%d iron and %d brick furnaces and %d silos, %s", iron_count, brick_count, silo_count, forward and "listed in order" or "listed backwards")

            for _, kind in ipairs(kinds) do
              for _, design in ipairs(designs) do
                it("passes the validator when building " .. label .. kind.suffix .. design.suffix, function()
                  local entities = design.build(silos(iron_count, brick_count, silo_count, forward, kind.make))

                  assert.are.same({}, validator.validate(entities, catalog()))
                end)

                it("puts every item on a lane of its own where it is eaten when building " .. label .. kind.suffix .. design.suffix, function()
                  local entities, second = design.build(silos(iron_count, brick_count, silo_count, forward, kind.make))

                  local options = {machines = machines, raw = raw, product = "rocket-part"}
                  for key, value in pairs(design.lanes(entities, second)) do
                    options[key] = value
                  end
                  assert.are.same({}, tracer.problems(entities, options))
                end)
              end
            end
          end
        end
      end
    end

    for _, kind in ipairs(kinds) do
      it("has nothing east of the silos: no inserter, belt or pole" .. kind.suffix, function()
        local entities = rows.build(silos(2, 1, 3, true, kind.make), NAMES)

        local east = -math.huge
        for _, entity in ipairs(entities) do
          if entity.name == "silo" then
            east = math.max(east, grid.top_left_tile(entity.position, 9, 9).x + 8)
          end
        end
        for _, entity in ipairs(entities) do
          assert.is_true(grid.top_left_tile(entity.position).x <= east, entity.name .. " at " .. entity.position.x)
        end
      end)
    end
  end)
end)
