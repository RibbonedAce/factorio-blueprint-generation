-- spec/planner/fluids/item_fluid_blocks_modules_spec.lua
-- The speed modules and the inserters of the plants of two items (scripts/planner/fluids/item_fluid_blocks.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

describe("planner", function()
  describe("plants of two items that take speed modules", function()
    -- 1 sulfur, 1 coal and 10 water make 2 explosives in 4 s: 15 crafts a minute at speed 1. A plain inserter brings the two
    -- items of a craft, or takes its two explosives, 25.2 times a minute; a fast one 72 times.
    local explosives = {
      energy = 4, ingredients = {builders.amount_of(1, "sulfur"), builders.amount_of(1, "coal")}, fluids = {{name = "water", amount = 10}},
      products = {builders.amount_of(2, "explosives")},
    }
    local function plan_of(rate, changes)
      return planner.plan_item_fluid_plants(builders.merged({
        product = "explosives", recipe = explosives, machine_speed = 1.2, slower_speeds = {1}, rate_per_minute = rate,
        inserter_rotation_speed = 0.014, inserter_stack_size = 1, belt_speed = 0.03125, plants_that_fit = 106,
        lane_items_per_minute = 450, output_inserters_max = 2,
      }, changes))
    end

    it("gives a lone plant as few speed modules as meet the rate", function()
      assert.are.same({0, 30}, {plan_of(30).speed_modules, plan_of(30).per_plant})
    end)

    it("gives a lone plant its speed modules when it needs them", function()
      assert.is_nil(plan_of(33).speed_modules)
    end)

    it("takes faster inserters for a plant that outpaces a plain one", function()
      local plan = plan_of(100, {machine_speed = 4, slower_speeds = false, faster_inserters = {{tier = "fast", rotation_speed = 0.04, stack_size = 1}}})

      assert.are.same({"fast", "fast", 1, 60}, {plan.input_tier, plan.output_tier, plan.output_inserters, plan.crafts_each})
    end)

    it("counts the swings that take a product away by what one craft makes before productivity", function()
      -- productivity makes 2 explosives into 2.24 on average: the inserter moves them as 1.12 crafts' worth of two
      local boosted = builders.merged(explosives, {products = {{name = "explosives", amount = 2.24, batch = 2}}})
      local plan = plan_of(1, {recipe = boosted, machine_speed = 10, slower_speeds = false, output_inserters_max = 1})

      assert.near(25.2 / 1.12, plan.crafts_each, 1e-9)
    end)
  end)
end)
