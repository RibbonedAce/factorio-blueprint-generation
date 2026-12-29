-- spec/layout/limits_spec.lua
-- What fits beside a machine, and how far a pole powers (scripts/layout/limits.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local constants = require("scripts.core.constants")
local layout = require("scripts.layout")

local NAMES = builders.NAMES

describe("layout", function()
  describe("max_input_inserters", function()
    it("leaves a tile beside the machine free for a pole when counting input inserters", function()
      assert.are.equal(1, layout.max_input_inserters(2))
      assert.are.equal(2, layout.max_input_inserters(3))
      assert.are.equal(3, layout.max_input_inserters(4))
    end)
  end)

  describe("max_fluid_inserters", function()
    it("leaves the middle row of the input side of a 3 x 3 machine to the pipe, so the top and the bottom row get inserters", function()
      assert.are.equal(2, layout.max_fluid_inserters(3, {1}))
    end)

    it("gives a machine of another size none, since the pipes are drawn for 3 x 3 machines", function()
      assert.is_nil(layout.max_fluid_inserters(2, {1}))
    end)
  end)

  describe("max_output_inserters", function()
    it("leaves a tile free and never exceed what the winding belt serves when counting output inserters", function()
      assert.are.equal(1, layout.max_output_inserters(2))
      assert.are.equal(2, layout.max_output_inserters(3))
      assert.are.equal(2, layout.max_output_inserters(4))
      assert.are.equal(2, layout.max_output_inserters(5))
    end)

    it("gives a 3 x 3 machine the output inserters the planner counts on for the winding belt", function()
      local inserters = layout.max_output_inserters(constants.WINDING_MACHINE_SIZE)

      assert.are.equal(constants.WINDING_OUTPUT_INSERTERS, inserters)
    end)
  end)

  describe("PIPE_COLUMNS", function()
    it("gives a column that takes a fluid two tile columns for its pipes: the trunk and the column of the underground pipes", function()
      assert.are.equal(2, layout.PIPE_COLUMNS)
    end)
  end)

  describe("supports_machine_size", function()
    it("supports the machine sizes of the base game: 2 x 2, 3 x 3 and the 9 x 9 of the rocket silo", function()
      assert.is_true(layout.supports_machine_size(2))
      assert.is_true(layout.supports_machine_size(3))
      assert.is_true(layout.supports_machine_size(9))
    end)

    it("supports a square machine of any larger size, as a mod can add one", function()
      assert.is_true(layout.supports_machine_size(4))
      assert.is_true(layout.supports_machine_size(8))
      assert.is_true(layout.supports_machine_size(12))
    end)

    it("does not support a machine of one tile, which has no room for an inserter and a pole, or one with no size", function()
      assert.is_false(layout.supports_machine_size(1))
      assert.is_false(layout.supports_machine_size(0))
      assert.is_false(layout.supports_machine_size(nil))
    end)
  end)

  describe("how far a pole powers", function()
    it("is two tiles for the 2.5 of a small pole", function()
      assert.are.equal(2, layout.pole_reach(2.5))
    end)

    it("is three tiles for the 3.5 of a medium pole", function()
      assert.are.equal(3, layout.pole_reach(3.5))
    end)

    it("counts the tile that the supply area covers only a part of", function()
      assert.are.equal(3, layout.pole_reach(2.6)) -- the tile three away spans 2.5 to 3.5
    end)

    it("is as many tiles as a supply distance that is a whole number, not one more", function()
      assert.are.equal(3, layout.pole_reach(3)) -- the tile four away starts at 3.5
    end)

    it("is asked for by the layout: names without a supply distance for the pole are refused", function()
      local names = {machine = NAMES.machine, belt = NAMES.belt, inserter = NAMES.inserter, pole = NAMES.pole}

      assert.has_error(function()
        layout.build(1, names, {machine_size = 2, input_inserters = 1, output_inserters = 1})
      end, "layout: the names give no supply distance for the pole")
    end)
  end)
end)
