-- spec/layout/builder_belt_tiers_spec.lua
-- A column of a chain drawn with another tier of belts for one of its belts (`bpgen.StageLayout.belt_tiers`, scripts/layout/builder_belts.lua): only the
-- belts of that kind change their name, nothing moves, and the belts that have no tier of their own keep the blueprint's.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.grid")

local NAMES = builders.NAMES

describe("layout", function()
  describe("a column drawn with another tier of belts for its output belt", function()
    local FAST = {belt = "fast-transport-belt", underground = "fast-underground-belt", splitter = "fast-splitter"}
    local BASE = {belt = NAMES.belt, underground = NAMES.underground, splitter = NAMES.splitter}
    local ASSEMBLER = "assembling-machine-1"
    local first_shape = {machine_size = 3, input_inserters = 1, output_inserters = 1}
    local second_shape = {machine_size = 3, input_inserters = 2, output_inserters = 1}

    -- Two columns, the first (furnaces) with the tiers given for its belts, and the names that list every tier in use.
    local function chain(belt_tiers)
      local names = builders.medium_pole_names()
      names.tiers = belt_tiers and {BASE, FAST} or nil
      return layout.build_chain({
        {machine_count = 3, load = 3, machine = NAMES.machine, shape = first_shape, belt_tiers = belt_tiers},
        {machine_count = 2, load = 2, machine = ASSEMBLER, shape = second_shape},
      }, names)
    end

    -- The tile columns the belts of one name are in, sorted.
    local function columns_of(entities, name)
      local seen, found = {}, {}
      for _, entity in ipairs(entities) do
        local column = grid.top_left_tile(entity.position).x
        if entity.name == name and not seen[column] then
          seen[column] = true
          found[#found + 1] = column
        end
      end
      table.sort(found)
      return found
    end

    local function positions_of(entities)
      local found = {}
      for _, entity in ipairs(entities) do
        found[#found + 1] = entity.position.x .. "," .. entity.position.y .. " " .. tostring(entity.direction)
      end
      table.sort(found)
      return found
    end

    it("draws every belt with the blueprint's belt when no column is given a tier", function()
      local entities = chain(nil)

      assert.are.same({}, columns_of(entities, FAST.belt))
      assert.is_true(#columns_of(entities, BASE.belt) >= 2)
    end)

    it("draws the output belt of the column with the tier it was given, and its input belt with the blueprint's", function()
      local entities = chain({out = FAST})

      local fast, base = columns_of(entities, FAST.belt), columns_of(entities, BASE.belt)

      assert.are.equal(1, #fast) -- the one belt between the two columns
      assert.is_true(#base >= 1) -- the input belt of the first column, and the output belt of the second
      for _, column in ipairs(base) do
        assert.are_not.equal(fast[1], column)
      end
    end)

    it("moves nothing: every entity stands where it stood, facing the same way, with only the belts of one column renamed", function()
      local plain, tiered = chain(nil), chain({out = FAST})

      assert.are.same(positions_of(plain), positions_of(tiered))
      assert.are.equal(#plain, #tiered)
    end)

    it("draws the input belt of the first column with the tier it was given for belt a", function()
      local entities = chain({a = FAST})

      local fast = columns_of(entities, FAST.belt)

      assert.are.equal(1, #fast) -- the input belt that the first column draws itself
      assert.is_true(fast[1] < columns_of(entities, BASE.belt)[#columns_of(entities, BASE.belt)])
    end)
  end)
end)
