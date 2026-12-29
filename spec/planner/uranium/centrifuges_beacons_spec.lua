-- spec/planner/uranium/centrifuges_beacons_spec.lua
-- The column of centrifuges with beacons: the ore machines with a beacon between the two machines of each pair, and the pairs of the Kovarex process
-- with one between a pair and the next only (scripts/planner/uranium/centrifuges.lua, scripts/planner/uranium/kovarex.lua and scripts/planner/beacons.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local beacons = require("scripts.planner.beacons")
local kovarex = require("scripts.planner.uranium.kovarex")

-- Uranium processing as the game's average amounts give it: 10 ore in 12 seconds make 0.007 of uranium-235 and 0.993 of uranium-238. A machine at
-- speed 1 makes 5 crafts a minute: 0.035 and 4.965, and takes 50 ore; at the speed 2.5 a beacon of two speed modules 3 gives it, 0.0875 and
-- 12.4125, and takes 125 ore.
local function uranium()
  return {
    name = "uranium-processing", energy = 12, ingredients = {{name = "uranium-ore", amount = 10}}, fluids = {},
    products = {{name = "uranium-235", amount = 0.007, type = "item"}, {name = "uranium-238", amount = 0.993, type = "item"}},
  }
end

-- The Kovarex process: 40 uranium-235 and 5 uranium-238 make 41 and 2 in 60 seconds.
local function kovarex_recipe()
  return {
    name = "kovarex-enrichment-process", energy = 60, fluids = {},
    ingredients = {{name = "uranium-235", amount = 40}, {name = "uranium-238", amount = 5}},
    products = {{name = "uranium-235", amount = 41, type = "item"}, {name = "uranium-238", amount = 2, type = "item"}},
  }
end

-- A plain inserter moves 50.4 items a minute, a fast one 138 and a bulk one 288, and each can be set to an item. A belt of ore feeds 18 machines.
local function request(fields)
  local made = {
    recipe = uranium(), product = "uranium-235", machine_speed = 1, boosted_speed = 2.5, rate_per_minute = 0.21, lane_items_per_minute = 450,
    inserters = {plain = 50.4, fast = 138, bulk = 288}, filtering = {plain = 50.4, fast = 138, bulk = 288}, unload_items_per_minute = 50,
  }
  for key, value in pairs(fields or {}) do
    made[key] = value
  end
  return made
end

-- The same with pairs of machines that make more of the uranium-235 from the uranium-238, which a beacon speeds up to 2.5 as well.
local function with_pairs(fields)
  local made = request({enrichment = {recipe = kovarex_recipe(), machine_speed = 1, boosted_speed = 2.5}, rate_per_minute = 10})
  for key, value in pairs(fields or {}) do
    made[key] = value
  end
  return made
end

describe("planner", function()
  describe("which machines a beacon reaches", function()
    it("is every machine of a column of an even number, with a beacon between the two machines of each pair", function()
      assert.are.same({6, 0}, {beacons.in_pairs(6)})
    end)

    it("is every machine but the last of an odd number, which has no partner", function()
      assert.are.same({6, 1}, {beacons.in_pairs(7)})
      assert.are.same({0, 1}, {beacons.in_pairs(1)})
    end)

    it("is every pair but the first and the last when the beacons are between one pair and the next only", function()
      assert.are.same({{0, 1}, {0, 2}, {1, 2}, {5, 2}}, {{beacons.between_pairs(1)}, {beacons.between_pairs(2)}, {beacons.between_pairs(3)}, {beacons.between_pairs(7)}})
    end)

    it("adds up what the machines make: the reached ones at the better amount, the others at the plain one", function()
      assert.near(2 * 10 + 5, beacons.capacity(3, beacons.in_pairs, 5, 10), 1e-9)
      assert.near(2 * 5 + 1 * 10, beacons.capacity(3, beacons.between_pairs, 5, 10), 1e-9)
    end)

    it("finds the fewest machines below the number there are without beacons that do what is asked", function()
      assert.are.equal(3, beacons.fewest(6, function(count) return count >= 3 end))
      assert.is_nil(beacons.fewest(6, function(count) return count >= 6 end))
    end)
  end)

  describe("a column of ore machines with beacons", function()
    it("is built without a boosted speed as it was: 6 machines for 0.21 a minute", function()
      local plan = planner.plan_centrifuges(request({boosted_speed = false}))

      assert.are.same({6, nil}, {plan.machines, plan.beaconed})
    end)

    it("takes fewer machines when it is more than three without: 3 for the 0.21 a minute that 6 make, two of them made 2.5 times as fast", function()
      local plan = planner.plan_centrifuges(request())

      assert.are.same({3, true}, {plan.machines, plan.beaconed})
      assert.near(0.21, plan.output_per_minute, 1e-9) -- 2 x 0.0875 + 0.035, the last machine having no partner
    end)

    it("takes the ore of the machines at the speed they run: the same as the 6 machines, 300 a minute", function()
      local plan = planner.plan_centrifuges(request())

      assert.near(300, plan.ore_per_minute, 1e-9) -- 2 x 125 + 50
      assert.near(29.79, plan.other_per_minute, 1e-9) -- 2 x 12.4125 + 4.965
    end)

    it("is built without beacons when it is three machines or fewer without them: 3 for 0.105 a minute", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 0.105}))

      assert.are.same({3, nil}, {plan.machines, plan.beaconed})
    end)

    it("is built without beacons when they would take no fewer: 4 for 0.175 a minute, which 2 boosted machines make", function()
      -- without beacons 0.175 / 0.035 is 5 machines; 2 boosted machines make 0.175
      local plan = planner.plan_centrifuges(request({rate_per_minute = 0.175}))

      assert.are.same({2, true}, {plan.machines, plan.beaconed})
    end)

    it("counts the last machine of an odd number at its plain speed: 0.22 a minute takes 4 machines, not 3", function()
      -- 3 machines make 2 x 0.0875 + 0.035 = 0.21
      local plan = planner.plan_centrifuges(request({rate_per_minute = 0.22}))

      assert.are.same({4, true}, {plan.machines, plan.beaconed})
    end)

    it("takes the machines the other item needs when it is asked for too: 3 make 29.79 of the uranium-238", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 0.035, other_rate_per_minute = 29.79}))

      assert.are.same({3, true}, {plan.machines, plan.beaconed})
    end)

    it("takes the tier of inserter its faster machines need: fast, where 125 ore a minute are more than a plain one moves", function()
      local plain = planner.plan_centrifuges(request({boosted_speed = false}))
      local beaconed = planner.plan_centrifuges(request())

      assert.are.same({"plain", "fast"}, {plain.input_tier, beaconed.input_tier})
    end)

    it("makes no more at most than it does without beacons: the belts set it", function()
      assert.near(planner.max_centrifuge_rate(request({boosted_speed = false})), planner.max_centrifuge_rate(request()), 1e-9)
    end)

    it("refuses a rate above that most whatever the beacons would make", function()
      local plan, reason = planner.plan_centrifuges(request({rate_per_minute = 0.64}))

      assert.are.same({nil, "rate-too-high"}, {plan, reason}) -- 18 machines make 0.63
    end)
  end)

  describe("pairs of machines with beacons", function()
    -- one ore machine of the speed 1 gives 1.69 of the uranium-235 a minute with the pairs that eat its uranium-238, and one pair 2.042; at 2.5, 4.225
    -- and 5.105 (the first and last pair of a column are not reached by a beacon: they run at the plain speed)
    it("is built as it was without a boosted speed: 6 ore machines and 5 pairs for 10 a minute", function()
      local plan = planner.plan_centrifuges(with_pairs({boosted_speed = false, enrichment = {recipe = kovarex_recipe(), machine_speed = 1}}))

      assert.are.same({6, 5, nil, nil}, {plan.machines, plan.pairs, plan.beaconed, plan.pairs_beaconed})
    end)

    it("takes fewer ore machines and fewer pairs with beacons: 3 and 4 for 10 a minute", function()
      local plan = planner.plan_centrifuges(with_pairs())

      assert.are.same({3, 4, true, true}, {plan.machines, plan.pairs, plan.beaconed, plan.pairs_beaconed})
      assert.near(10.14, plan.output_per_minute, 1e-9) -- the ore machines give 2 x 4.225 + 1.69; the 4 pairs, 2 x 2.042 + 2 x 5.105
    end)

    it("takes the pairs the first and last of which are plain: 3 pairs make 9.19 a minute, not 12.7", function()
      -- 9.19 is 2 x 2.0424 plus one boosted pair, 5.106; 3 boosted pairs would make 15.3
      local plan = planner.plan_centrifuges(with_pairs({rate_per_minute = 9}))

      assert.are.same({3, true}, {plan.pairs, plan.pairs_beaconed})
    end)

    it("takes 4 pairs for a rate that 3 make less than: 9.5 a minute", function()
      local plan = planner.plan_centrifuges(with_pairs({rate_per_minute = 9.5}))

      assert.are.same({4, true}, {plan.pairs, plan.pairs_beaconed})
    end)

    it("has no beacons between two pairs, since each has a machine that no beacon reaches and the two run at the plain speed", function()
      -- 2 pairs make 4.08 of the uranium-235 whatever the beacon between them does, and the beacons do not take fewer than 5 for 10 a minute
      local plan = planner.plan_centrifuges(with_pairs({rate_per_minute = 4}))

      assert.are.same({3, 2, nil, nil}, {plan.machines, plan.pairs, plan.beaconed, plan.pairs_beaconed})
    end)

    it("has no beacons between the pairs when they would take no fewer: 3 pairs for 5 a minute", function()
      local plan = planner.plan_centrifuges(with_pairs({rate_per_minute = 5}))

      assert.are.same({3, nil}, {plan.pairs, plan.pairs_beaconed})
    end)

    it("is built without beacons for the pairs when the best inserter cannot move what the faster machines hand each other: 107.5 a minute", function()
      local plan = planner.plan_centrifuges(with_pairs({inserters = {plain = 50.4, fast = 100}}))

      assert.are.same({5, nil, "fast"}, {plan.pairs, plan.pairs_beaconed, plan.link_tier})
      assert.is_true(plan.beaconed)
    end)

    it("takes the tier of inserter its faster pairs need for the feeds and the exports: fast, where a plain one moves 5 and a boosted machine eats 7.5", function()
      local plain = planner.plan_centrifuges(with_pairs({filtering = {plain = 5, fast = 138}, boosted_speed = false, enrichment = {recipe = kovarex_recipe(), machine_speed = 1}}))
      local beaconed = planner.plan_centrifuges(with_pairs({filtering = {plain = 5, fast = 138}}))

      assert.are.same({"plain", "fast", true}, {plain.pair_tier, beaconed.pair_tier, beaconed.pairs_beaconed}) -- 3 a minute against 7.5
    end)

    it("makes what a blueprint with beacons makes, by `made_by`", function()
      local fields = with_pairs()
      local plan = planner.plan_centrifuges(fields)

      local ore, pair = {product = 0.035, other = 4.965}, kovarex.rates_of(fields)
      local boosted = {ore = {product = 0.0875, other = 12.4125}, pair = kovarex.rates_of(fields, 2.5)}
      assert.near(plan.output_per_minute, kovarex.made_by(3, 4, ore, pair, 0, boosted), 1e-9)
    end)

    it("still makes the rate with a consumer of the other item, and with fewer ore machines than without beacons: a fuel cell takes 19 for each uranium-235", function()
      -- without beacons 14 ore machines make 3 a minute, the cell taking 57 of their 69.51 uranium-238
      local plan = planner.plan_centrifuges(with_pairs({other_taken_per_product = 19, rate_per_minute = 3}))

      assert.is_true(plan.output_per_minute >= 3 - 1e-9)
      assert.is_true(plan.machines < 14)
    end)

    it("makes no more at most than it does without beacons", function()
      local plain = planner.max_centrifuge_rate(with_pairs({boosted_speed = false, enrichment = {recipe = kovarex_recipe(), machine_speed = 1}}))

      assert.near(plain, planner.max_centrifuge_rate(with_pairs()), 1e-9)
    end)
  end)
end)
