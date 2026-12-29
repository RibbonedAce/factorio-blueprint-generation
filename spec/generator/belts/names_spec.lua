-- spec/generator/belts/names_spec.lua
-- Which names are belts, underground belts and splitters of a blueprint, for one tier and for several (scripts/generator/belts/names.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local belt_names = require("scripts.generator.belts.names")

describe("belt names", function()
  describe("of a blueprint drawn with one tier", function()
    local names = {belt = "belt", underground = "underground", splitter = "splitter"}

    it("recognises the belt, the underground belt and the splitter of the shared names, and nothing else", function()
      assert.is_true(belt_names.is_belt(names, "belt"))
      assert.is_true(belt_names.is_underground(names, "underground"))
      assert.is_true(belt_names.is_splitter(names, "splitter"))
      assert.is_false(belt_names.is_belt(names, "underground"))
      assert.is_false(belt_names.is_underground(names, "belt"))
      assert.is_false(belt_names.is_splitter(names, "belt"))
      assert.is_false(belt_names.is_belt(names, "fast-belt"))
    end)

    it("recognises no underground belt or splitter when the names have none, and never matches a missing name", function()
      local without = {belt = "belt"}

      assert.is_false(belt_names.is_underground(without, "underground"))
      assert.is_false(belt_names.is_splitter(without, "splitter"))
      assert.is_true(belt_names.is_belt(without, "belt"))
    end)
  end)

  describe("of a blueprint drawn with several", function()
    local names = {
      belt = "belt", underground = "underground", splitter = "splitter",
      tiers = {
        {belt = "belt", underground = "underground", splitter = "splitter"},
        {belt = "fast-belt", underground = "fast-underground", splitter = "fast-splitter"},
      },
    }

    it("recognises the belts, the undergrounds and the splitters of every tier", function()
      assert.is_true(belt_names.is_belt(names, "belt"))
      assert.is_true(belt_names.is_belt(names, "fast-belt"))
      assert.is_true(belt_names.is_underground(names, "fast-underground"))
      assert.is_true(belt_names.is_splitter(names, "fast-splitter"))
    end)

    it("keeps the kinds apart across the tiers", function()
      assert.is_false(belt_names.is_belt(names, "fast-underground"))
      assert.is_false(belt_names.is_underground(names, "fast-splitter"))
      assert.is_false(belt_names.is_splitter(names, "fast-belt"))
      assert.is_false(belt_names.is_belt(names, "express-belt"))
    end)
  end)
end)
