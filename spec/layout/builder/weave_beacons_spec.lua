-- spec/layout/builder/weave_beacons_spec.lua
-- A column of machines that take from woven belts (scripts/layout/weave.lua) with a beacon between the two machines of each pair (scripts/layout/builder.lua):
-- the pattern of the belts with the rows of the beacons in it, the poles, and what each inserter takes. Positions are tiles, as in
-- spec/layout/builder/belts_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local picture = require("spec.support.picture")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.layout_helpers")

local NAMES = builders.NAMES
local entities_named = builders.entities_named
local with_supplies = helpers.with_supplies

describe("layout", function()
  describe("woven input belts with beacons between the machines", function()
    -- The columns of the pictures are -5 to 5, as in spec/layout/builder/belts_spec.lua: -4 the trunk of belt c, -3 where it goes under, -2 the trunk
    -- of belt b, -1 the taps and the poles, 0 the inner column, 1 the input inserters, 2 to 4 the machine and the beacon (B), 5 the output
    -- inserters. The belts run north.
    local names = builders.medium_pole_names()
    local MACHINE = NAMES.machine
    local ABC, ABA, BBA = {a = 1, b = 1, c = 1}, {a = 2, b = 1}, {a = 1, b = 2}
    local MODULES = {{id = {name = "speed-module-3"}, items = {in_inventory = {{inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1}}}}}
    local glyphs = {[MACHINE] = {size = 3, glyph = "M"}, beacon = {size = 3, glyph = "B"}}
    local KINDS = {{"three belts", ABC}, {"two belts, two inserters on belt a", ABA}, {"two belts, two inserters on belt b", BBA}}

    local function shape_of(counts)
      local total = 0
      for _, count in pairs(counts) do
        total = total + count
      end
      return {machine_size = 3, input_inserters = total, input_belts = counts, output_inserters = 2, beacon = {name = "beacon", modules = MODULES}}
    end

    local function block_of(count, counts, pole_names)
      return layout.chain_block({{machine_count = count, machine = MACHINE, shape = shape_of(counts), suppliers = {}}}, pole_names or names, {product_belt = true})
    end

    -- A belt a turns up out of its hop in the first row of the rows of the beacon, and runs through them as plain belt.
    it("draws three belts for two machines: belt a runs through the rows of the beacon, and belt c comes up out of its hop in them", function()
      local block = block_of(2, ABC)

      assert.are.same({
        ".>(.)>}MMM}",
        ".^..>>}MMM}",
        ".SSSS>}MMM+",
        "..U^+^.BBB.",
        "...^.^.BBB+",
        "...^+U.BBB.",
        ".>(^)>}MMM+",
        ".^N^>>}MMM}",
        ".SSSSN}MMM}",
      }, picture.draw(block.entities, glyphs, -5, 0, 5, 8))
    end)

    for _, case in ipairs(KINDS) do
      for _, count in ipairs({2, 3, 4, 5, 6, 7, 8, 9, 12, 13}) do
        it("powers every machine, inserter and beacon of " .. count .. " machines with " .. case[1] .. ", the poles in one network", function()
          local catalog = builders.a_catalog{}
          catalog[MACHINE] = {kind = "machine", width = 3, height = 3, needs_power = true}

          assert.are.same({}, validator.validate(block_of(count, case[2]).entities, catalog))
        end)
      end
    end

    describe("checked by the belt tracer: what each inserter takes from, and that no lane carries two items", function()
      local COLUMNS, EATS = {a = 0, b = -2, c = -4}, {"item-a", "item-b", "item-c"}

      for _, case in ipairs(KINDS) do
        for _, count in ipairs({2, 3, 4, 5, 6, 7, 8, 9, 12, 13}) do
          it("finds nothing wrong with " .. count .. " machines with " .. case[1], function()
            local entities, options = with_supplies(block_of(count, case[2]), COLUMNS, EATS)

            assert.are.same({}, tracer.problems(entities, options))
          end)
        end
      end
    end)

    it("has one beacon for each pair of machines", function()
      assert.are.equal(3, #entities_named(block_of(7, ABC).entities, "beacon"))
    end)

    describe("with a pipe in the middle row of the input side of the machines: two belts, one inserter on each", function()
      local TWO = {a = 1, b = 1}
      local COUNTS = {2, 3, 4, 5, 6, 7, 8, 9, 12, 13}

      local function piped_shape()
        return {
          machine_size = 3, input_inserters = 2, input_belts = TWO, output_inserters = 2, fluid_input = true,
          beacon = {name = "beacon", modules = MODULES},
        }
      end

      local function piped_block(count, pole_names)
        return layout.chain_block({{machine_count = count, machine = MACHINE, shape = piped_shape(), suppliers = {}}}, pole_names or names, {product_belt = true})
      end

      -- Columns -3 to 5: -3 the trunk of the pipes (=), -2 and 1 the ends of the underground pipes (w e), -1 the trunk of belt b, 0 the inner column,
      -- with the poles in its free tiles. The single row of belt b of the machine at the bottom takes on into the first row of the rows of the beacon,
      -- where it turns back, and belt a comes up out of its hop in the row after it.
      it("draws two machines: belt a runs through the rows of the beacon, and belt b turns back in the first of them", function()
        local block = piped_block(2)

        assert.are.same({
          "..^<.....",
          "=.>^}MMM}",
          "=w^+eMMM}",
          "=.^>}MMM+",
          "=.^^.BBB.",
          "=.^U.BBB+",
          "=.^<.BBB.",
          "=.>^}MMM+",
          "=w.+eMMM}",
          "...N}MMM}",
        }, picture.draw(block.entities, glyphs, -3, 0, 5, 9))
      end)

      for _, poles in ipairs({{"small", NAMES}, {"medium", names}}) do
        for _, count in ipairs(COUNTS) do
          it("powers every machine, inserter and beacon of " .. count .. " machines and joins the pipes to them, with the " .. poles[1] .. " pole", function()
            local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}
            catalog[MACHINE].fluid_input = true

            assert.are.same({}, validator.validate(piped_block(count, poles[2]).entities, catalog))
          end)
        end
      end

      for _, count in ipairs(COUNTS) do
        it("finds nothing wrong with the belts of " .. count .. " machines", function()
          local entities, options = with_supplies(piped_block(count), {a = 0, b = -1}, {"item-a", "item-b"})

          assert.are.same({}, tracer.problems(entities, options))
        end)
      end
    end)
  end)
end)
