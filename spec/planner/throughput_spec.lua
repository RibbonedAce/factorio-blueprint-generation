-- spec/planner/throughput_spec.lua
-- How much belts and inserters move (scripts/planner/throughput.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")

describe("planner", function()
  describe("what a recipe takes for what it makes", function()
    -- 5 sulfur and 1 iron plate and 100 water make 50 sulfuric acid.
    local acid = {
      energy = 1, ingredients = {{name = "sulfur", amount = 5}, {name = "iron-plate", amount = 1}}, fluids = {{name = "water", amount = 100}},
      products = {{name = "sulfuric-acid", amount = 50}},
    }

    it("gives how much of an item or a fluid goes into one of the product", function()
      assert.are.same({0.1, 2}, {planner.taken_per_product(acid, "sulfuric-acid", "sulfur"), planner.taken_per_product(acid, "sulfuric-acid", "water")})
    end)

    it("gives the most the recipe makes from what comes in of the ingredient that is shortest", function()
      -- 63 sulfur make 630 acid, 2,000 water 1,000
      assert.near(630, planner.most_from(acid, "sulfuric-acid", {sulfur = 63, water = 2000}), 1e-9)
    end)

    it("gives no limit when nothing is said to come in", function()
      assert.are.equal(math.huge, planner.most_from(acid, "sulfuric-acid", {}))
    end)
  end)

  describe("item_interval_ticks", function()
    it("gives the ticks a full lane takes to carry one more item past a point", function()
      local standard_belt_speed = 0.03125

      local ticks = planner.item_interval_ticks(standard_belt_speed)

      assert.near(8, ticks, 1e-9) -- 1 / (4 items a tile x 0.03125 tiles a tick)
    end)

    it("gives fewer ticks on a faster belt", function()
      local fast_belt_speed = 0.0625

      local ticks = planner.item_interval_ticks(fast_belt_speed)

      assert.near(4, ticks, 1e-9) -- 1 / (4 x 0.0625)
    end)
  end)

  describe("inserter_items_per_minute", function()
    local basic_rotation_speed, standard_belt_speed = 0.014, 0.03125

    it("turns an inserter's rotation speed into items per minute when a swing moves one item", function()
      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 1, standard_belt_speed)

      assert.near(50.4, per_minute, 1e-6) -- 0.014 swings a tick x 60 ticks x 60 seconds, one item a swing
    end)

    it("does not wait for the belt when a swing moves one item", function()
      local slow_belt_speed = 0.001

      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 1, slow_belt_speed)

      assert.near(50.4, per_minute, 1e-6) -- no second item to wait for
    end)

    it("waits at the belt for the second item when a swing moves two", function()
      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 2, standard_belt_speed)

      assert.near(90.647, per_minute, 1e-3) -- a swing is 1 / 0.014 = 71.43 ticks and the wait 8: 2 items in 79.43 ticks, 2 x 3600 / 79.43
    end)

    it("waits less on a faster belt", function()
      local fast_belt_speed = 0.0625

      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 2, fast_belt_speed)

      assert.near(95.455, per_minute, 1e-3) -- the wait is 4 ticks: 2 items in 75.43 ticks, 2 x 3600 / 75.43
    end)

    it("waits for each item after the first when a swing moves three", function()
      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 3, standard_belt_speed)

      assert.near(123.529, per_minute, 1e-3) -- 3 items in 71.43 + 2 x 8 = 87.43 ticks, 3 x 3600 / 87.43
    end)

    it("refuses a swing that moves no item", function()
      local no_item = function() planner.inserter_items_per_minute(basic_rotation_speed, 0, standard_belt_speed) end

      assert.has_error(no_item, "planner: an inserter moves at least one item in a swing")
    end)
  end)

  describe("lane_items_per_minute", function()
    it("turns a belt's speed into items per minute for one lane", function()
      local standard_belt_speed = 0.03125

      local per_minute = planner.lane_items_per_minute(standard_belt_speed)

      assert.near(450, per_minute, 1e-6) -- 0.03125 x 4 items x 60 ticks x 60 seconds
    end)

    it("carries more per lane when the belt is faster", function()
      local double_belt_speed = 0.0625

      local per_minute = planner.lane_items_per_minute(double_belt_speed)

      assert.near(900, per_minute, 1e-6)
    end)
  end)

  describe("inserter_ticks_for", function()
    -- an inserter of 0.014 turns a tick takes 71.43 ticks for a turn there and back; the basic belt's items are 8 ticks apart
    it("takes a turn for each item when the hand holds one", function()
      assert.near(6 / 0.014, planner.inserter_ticks_for(0.014, 1, 0.03125, {5, 1}), 1e-6)
    end)

    it("takes a turn and a wait for each item after the first in a hand of two, and a turn for the item that is left", function()
      -- 5 items: two swings of two (71.43 + 8 each) and one of one (71.43); 1 item: one swing of one (71.43)
      local expected = 2 * (1 / 0.014 + 8) + 1 / 0.014 + 1 / 0.014

      assert.near(expected, planner.inserter_ticks_for(0.014, 2, 0.03125, {5, 1}), 1e-6)
    end)

    it("takes the swings of one item with a hand that holds more of it than there is as one swing of what there is", function()
      assert.near(1 / 0.014 + 2 * 8, planner.inserter_ticks_for(0.014, 5, 0.03125, {3}), 1e-6)
    end)

    it("takes full swings only for an amount that the hand divides exactly: 4 items in hands of two", function()
      assert.near(2 * (1 / 0.014 + 8), planner.inserter_ticks_for(0.014, 2, 0.03125, {4}), 1e-6)
    end)

    it("takes nothing for nothing", function()
      assert.are.equal(0, planner.inserter_ticks_for(0.014, 2, 0.03125, {}))
    end)
  end)
end)
