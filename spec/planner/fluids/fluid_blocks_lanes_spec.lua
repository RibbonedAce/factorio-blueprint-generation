-- spec/planner/fluids/fluid_blocks_lanes_spec.lua
-- The plants whose product rides a paired winding belt: each lane gets as many of them as fill it
-- (scripts/planner/fluids/fluid_blocks.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

describe("planner", function()
  -- Plants that make 120 a minute each, one inserter taking it away, beside a lane of 450 a minute: a lane takes 3.75
  -- plants' worth, and one inserter each pairs the plants on the winding belt.
  describe("plants of one fluid on the paired winding belt", function()
    local gas_maker = {energy = 5, ingredients = {}, fluids = {{name = "crude", amount = 100}}, products = {builders.fluid_of(45, "gas")}}
    local fuel = {energy = 2, ingredients = {}, fluids = {{name = "gas", amount = 20}}, products = {builders.amount_of(1, "fuel")}}

    local function request(rate)
      return {
        product = "fuel", recipe = fuel, machine_speed = 4, maker_recipe = gas_maker, maker_speed = 1, rate_per_minute = rate,
        makers_that_fit = 64, plants_that_fit = 106, lane_items_per_minute = 450, inserter_items_per_minute = 144,
        output_inserters_max = 2,
      }
    end

    it("makes two full lanes at the most", function()
      assert.near(900, planner.max_fluid_plant_rate(request(1)), 1e-9)
    end)

    it("builds the fewest plants when their lanes carry what is asked", function()
      assert.are.equal(7, planner.plan_fluid_plant(request(810)).plants)
    end)

    it("builds one plant more when a lane cannot take what the odd one makes", function()
      assert.are.equal(8, planner.plan_fluid_plant(request(840)).plants)
    end)

    it("makes what the lanes of its plants carry, when the machines that make the fluid supply it", function()
      -- 7 plants carry 810 a minute, which takes 30 machines of 27 fuel's worth of gas each
      assert.near(810, planner.plan_fluid_plant(request(810)).output_per_minute, 1e-9)
    end)

    it("refuses a rate above two full lanes", function()
      local plan, reason, most = planner.plan_fluid_plant(request(901))

      assert.are.same({nil, "rate-too-high", 900}, {plan, reason, most})
    end)
  end)
end)
