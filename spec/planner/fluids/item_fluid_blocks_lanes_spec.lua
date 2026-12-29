-- spec/planner/fluids/item_fluid_blocks_lanes_spec.lua
-- The plants of two items whose product rides a paired winding belt: each lane gets as many of them as fill it
-- (scripts/planner/fluids/item_fluid_blocks.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

describe("planner", function()
  describe("plants of two items on the paired winding belt", function()
    -- 1 sulfur, 1 coal and 10 water make 2 explosives in 4 s: at speed 4, 60 crafts and 120 explosives a minute. An
    -- inserter that turns 0.1 times a tick brings the items and takes the explosives away fast enough. A lane of 450 a
    -- minute takes 3.75 plants' worth.
    local explosives = {
      energy = 4, ingredients = {builders.amount_of(1, "sulfur"), builders.amount_of(1, "coal")}, fluids = {{name = "water", amount = 10}},
      products = {builders.amount_of(2, "explosives")},
    }
    local function request(rate)
      return {
        product = "explosives", recipe = explosives, machine_speed = 4, rate_per_minute = rate, inserter_rotation_speed = 0.1,
        inserter_stack_size = 1, belt_speed = 0.03125, plants_that_fit = 106, lane_items_per_minute = 450, output_inserters_max = 2,
      }
    end

    it("makes two full lanes at the most", function()
      assert.near(900, planner.max_item_fluid_plants_rate(request(1)), 1e-9)
    end)

    it("builds one plant more when a lane cannot take what the odd one makes", function()
      assert.are.same({7, 8}, {planner.plan_item_fluid_plants(request(810)).plants, planner.plan_item_fluid_plants(request(840)).plants})
    end)

    it("makes and takes what the lanes carry", function()
      local plan = planner.plan_item_fluid_plants(request(840))

      assert.near(900, plan.output_per_minute, 1e-9)
      assert.near(450, plan.items[1].amount, 1e-9) -- a sulfur a craft, of 7.5 plants' worth
    end)
  end)
end)
