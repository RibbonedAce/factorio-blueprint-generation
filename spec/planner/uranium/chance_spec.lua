-- spec/planner/uranium/chance_spec.lua
-- How many crafts it takes to be 95 % sure of a product that a craft makes only some of the time (the uranium-235 of uranium processing), and how
-- many times more that is than the average says (scripts/planner/uranium/chance.lua), and what it does to the machines of uranium processing that are a
-- part of a larger blueprint (scripts/planner/uranium/centrifuges.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local chance = require("scripts.planner.uranium.chance")
local planner = require("scripts.planner")

describe("chance", function()
  describe("the crafts that make a product with a chance of 95 %", function()
    it("for one success is the first power of the chance of a miss that is no more than a twentieth", function()
      -- 0.993^427 is under 0.05 and 0.993^426 is not.
      assert.are.equal(427, chance.crafts_for(1, 0.007))
    end)

    it("is five crafts for one success of a craft that makes it half of the time", function()
      -- 0.5^4 = 0.0625 misses, 0.5^5 = 0.03125.
      assert.are.equal(5, chance.crafts_for(1, 0.5))
    end)

    it("is eight crafts for two successes of a craft that makes it half of the time", function()
      -- Of 7 crafts at least 2 make it with a chance of 1 - 8/128 = 0.9375, of 8 with 1 - 9/256 = 0.965.
      assert.are.equal(8, chance.crafts_for(2, 0.5))
    end)

    it("is as many crafts as successes for a craft that always makes it", function()
      assert.are.equal(6, chance.crafts_for(6, 1))
    end)

    it("is more crafts for more successes", function()
      assert.is_true(chance.crafts_for(2, 0.007) > chance.crafts_for(1, 0.007))
      assert.is_true(chance.crafts_for(30, 0.007) > chance.crafts_for(29, 0.007))
    end)

    it("goes on smoothly where the closed form takes over from the sum, at 51 successes", function()
      local summed, closed = chance.crafts_for(50, 0.007), chance.crafts_for(51, 0.007)

      -- One more success is about 143 crafts more, 2 % of the whole.
      assert.is_true(closed > summed and closed < summed * 1.04)
    end)

    it("is for a thousand successes about the mean and a spread and a half above it", function()
      local mean = 1000 / 0.007
      local spread = math.sqrt(1000 * 0.993) / 0.007

      local crafts = chance.crafts_for(1000, 0.007)

      assert.is_true(crafts > mean + 1.4 * spread and crafts < mean + 1.8 * spread)
    end)

    it("refuses nothing to make, and a craft that never makes it", function()
      assert.has_error(function() chance.crafts_for(0, 0.5) end)
      assert.has_error(function() chance.crafts_for(1, 0) end)
    end)
  end)

  describe("the derating", function()
    it("is the crafts of 95 % over the average crafts", function()
      -- One success, expected after 1 / 0.007 = 142.86 crafts, in 427 to be sure.
      assert.is_true(math.abs(chance.derating(1, 1, 0.007) - 427 / (1 / 0.007)) < 1e-9)
    end)

    it("takes a part of a success as a whole one", function()
      assert.are.equal(chance.derating(1, 1, 0.007), chance.derating(0.8, 1, 0.007))
      assert.are.equal(chance.derating(1, 1, 0.007), chance.derating(0.1, 1, 0.007))
    end)

    it("is smaller for more successes, which average out", function()
      assert.is_true(chance.derating(30, 1, 0.007) < chance.derating(1, 1, 0.007))
      assert.is_true(chance.derating(30, 1, 0.007) > 1)
    end)

    it("counts the successes by what a craft that makes the product makes of it", function()
      -- 4 needed of a craft that makes 2 when it makes it: two successes.
      assert.are.equal(chance.derating(2, 1, 0.1), chance.derating(4, 2, 0.1))
    end)

    it("is one for a craft that always makes it", function()
      assert.are.equal(1, chance.derating(5, 1, 1))
    end)

    it("is never below one: a product that comes nearly every craft is planned for the average", function()
      -- The uranium-238 comes in 993 crafts of a thousand: one craft is enough with a chance of 99.3 %, fewer than the 1.007 the average says.
      assert.are.equal(1, chance.derating(1, 1, 0.993))
      assert.is_true(chance.derating(30, 1, 0.993) >= 1)
    end)
  end)

  describe("uranium processing as a part of a larger blueprint", function()
    -- 10 ore in 12 seconds make 0.007 of uranium-235 and 0.993 of uranium-238, the uranium-235 in 7 crafts of a thousand.
    local function request(fields)
      local made = {
        recipe = {
          energy = 12, ingredients = {{name = "uranium-ore", amount = 10}}, fluids = {},
          products = {{name = "uranium-235", amount = 0.007, type = "item", chance = 0.007}, {name = "uranium-238", amount = 0.993, type = "item"}},
        },
        product = "uranium-235", machine_speed = 1, rate_per_minute = 0.035, lane_items_per_minute = 450,
        inserters = {plain = 50.4, fast = 138, bulk = 288}, filtering = {plain = 50.4, fast = 138, bulk = 288}, unload_items_per_minute = 50,
      }
      for key, value in pairs(fields or {}) do
        made[key] = value
      end
      return made
    end

    it("plans for the average when it is the blueprint", function()
      local plan = planner.plan_centrifuges(request())

      assert.are.equal(1, plan.machines) -- one machine makes 5 crafts a minute, 0.035 uranium-235
    end)

    it("plans as many machines as make what a final product takes with a chance of 95 %", function()
      -- 1 uranium-235 for each final product: the machines are three times as many as the average says, 0.035 a minute of it at one machine.
      local average = planner.plan_centrifuges(request({rate_per_minute = 0.14}))
      local sure = planner.plan_centrifuges(request({rate_per_minute = 0.14, product_per_final = 1}))

      assert.are.equal(4, average.machines)
      assert.are.equal(12, sure.machines) -- 427 crafts instead of 143 (x 2.99): 4 x 2.99 = 11.96
    end)

    it("says it makes more than asked, not less", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 0.14, product_per_final = 1}))

      assert.is_true(plan.output_per_minute >= 0.14 - 1e-9)
    end)

    it("refuses what one belt of ore cannot feed once the machines are as many as the sure plan needs", function()
      -- 18 machines are what a belt feeds: 0.63 a minute on average, 0.21 with the rule, and 0.7 is more than either.
      local _, reason, most = planner.plan_centrifuges(request({rate_per_minute = 0.3, product_per_final = 1}))

      assert.are.equal("rate-too-high", reason)
      assert.is_true(math.abs(most - 0.63 / (427 * 0.007)) < 1e-6)
    end)

    it("makes the most of the product a belt feeds less than it does for the average", function()
      local average = planner.max_centrifuge_rate(request())
      local sure = planner.max_centrifuge_rate(request({product_per_final = 1}))

      assert.is_true(sure < average)
      assert.is_true(math.abs(sure * 427 * 0.007 - average) < 1e-6 * average) -- the machines are as many, and each counts for a third of what it makes
    end)

    it("leaves a product that is made every craft as it is", function()
      local recipe = request().recipe
      recipe.products[1].chance = nil
      recipe.products[1].amount = 0.5

      local average = planner.max_centrifuge_rate(request({recipe = recipe}))
      local with = planner.max_centrifuge_rate(request({recipe = recipe, product_per_final = 1}))

      assert.are.equal(average, with)
    end)
  end)
end)
