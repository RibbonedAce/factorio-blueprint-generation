-- spec/planner/kovarex_spec.lua
-- The pairs of machines that make more of the product from the excess of a column of centrifuges (the uranium-235 from the uranium-238, by the
-- Kovarex process): what one machine does, how many ore machines and pairs a rate needs, the most one belt of ore gives, and the inserters
-- (scripts/planner/kovarex.lua and scripts/planner/centrifuges.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local kovarex = require("scripts.planner.kovarex")

describe("planner", function()
  -- Uranium processing as the game's average amounts give it, times `scale` (a productivity bonus): 10 ore in 12 seconds make 0.007 of
  -- uranium-235 and 0.993 of uranium-238. A machine at speed 1 makes 5 crafts a minute: 0.035 and 4.965, and takes 50 ore.
  local function uranium(scale)
    scale = scale or 1
    return {
      name = "uranium-processing", energy = 12, ingredients = {{name = "uranium-ore", amount = 10}}, fluids = {},
      products = {{name = "uranium-235", amount = 0.007 * scale, type = "item"}, {name = "uranium-238", amount = 0.993 * scale, type = "item"}},
    }
  end

  -- The Kovarex process: 40 uranium-235 and 5 uranium-238 make 41 and 2 in 60 seconds. A productivity bonus adds only to the one gained.
  local function kovarex_recipe(bonus)
    return {
      name = "kovarex-enrichment-process", energy = 60, fluids = {},
      ingredients = {{name = "uranium-235", amount = 40}, {name = "uranium-238", amount = 5}},
      products = {{name = "uranium-235", amount = 41 + (bonus or 0), type = "item"}, {name = "uranium-238", amount = 2, type = "item"}},
    }
  end

  -- A plain inserter moves 50.4 items a minute, a fast one 138 and a bulk one 288, and each can be set to an item.
  local function request(fields)
    local made = {
      recipe = uranium(), product = "uranium-235", machine_speed = 1, rate_per_minute = 10, lane_items_per_minute = 450,
      inserters = {plain = 50.4, fast = 138, bulk = 288}, filtering = {plain = 50.4, fast = 138, bulk = 288}, unload_items_per_minute = 50,
      enrichment = {recipe = kovarex_recipe(), machine_speed = 1},
    }
    for key, value in pairs(fields or {}) do
      made[key] = value
    end
    return made
  end

  -- Two productivity modules 3 on every machine: 0.7 of the speed and +20 % of what a craft makes.
  local function with_modules(fields)
    local made = request({recipe = uranium(1.2), machine_speed = 0.7, enrichment = {recipe = kovarex_recipe(0.2), machine_speed = 0.7}})
    for key, value in pairs(fields or {}) do
      made[key] = value
    end
    return made
  end

  describe("what one machine of a pair does", function()
    it("gains one uranium-235 a craft and eats three uranium-238, a craft a minute at speed 1", function()
      local pair = kovarex.rates_of(request())

      assert.near(1, pair.gain, 1e-9)
      assert.near(3, pair.eaten, 1e-9)
      assert.near(41, pair.batch, 1e-9)
    end)

    it("gains only what the productivity bonus adds to the one item gained: 1.2 a craft, at 0.7 of the speed", function()
      local pair = kovarex.rates_of(with_modules())

      assert.near(0.84, pair.gain, 1e-9) -- 0.7 x 1.2
      assert.near(2.1, pair.eaten, 1e-9) -- 0.7 x 3: the bonus does not change what it eats
      assert.near(28.84, pair.batch, 1e-9) -- 0.7 x 41.2
    end)

    it("keeps four batches of what it takes in a pair, and is started by hand with what one craft takes", function()
      local pair = kovarex.rates_of(request())

      assert.are.same({160, 40}, {pair.stock, pair.seed})
    end)

    it("stops when the recipe does not make more of the product than it takes", function()
      local recipe = kovarex_recipe()
      recipe.products[1].amount = 40

      assert.has_error(function() kovarex.rates_of(request({enrichment = {recipe = recipe, machine_speed = 1}})) end,
        "planner: the enrichment recipe kovarex-enrichment-process does not make more of uranium-235 from uranium-238")
    end)

    it("stops when the recipe does not give back the other item of the column", function()
      local recipe = kovarex_recipe()
      recipe.ingredients[2].name, recipe.products[2].name = "stone", "stone"

      assert.has_error(function() kovarex.rates_of(request({enrichment = {recipe = recipe, machine_speed = 1}})) end,
        "planner: the enrichment recipe kovarex-enrichment-process does not take and give uranium-238")
    end)
  end)

  describe("the ore machines and pairs for a rate", function()
    it("is the fewest machines the rate needs: 7 ore machines and 5 pairs for 10 a minute", function()
      -- 7 ore machines make 34.755 uranium-238, which feeds 5 pairs (6 a minute each), and 0.245 + 10 = 10.245; 6 feed only 4, which make 8.21
      local plan = planner.plan_centrifuges(request())

      assert.are.same({7, 5}, {plan.machines, plan.pairs})
      assert.near(10.245, plan.output_per_minute, 1e-9)
    end)

    it("is two ore machines and a pair for the least: a pair eats 6 a minute and one ore machine makes 4.965", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 0.001}))

      assert.are.same({2, 1}, {plan.machines, plan.pairs})
    end)

    it("is whole pairs, so it can make more than is asked: 2.07 for 1 a minute", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 1}))

      assert.are.same({2, 1}, {plan.machines, plan.pairs})
      assert.near(2.07, plan.output_per_minute, 1e-9) -- 2 x 0.035 + 2 x 1
    end)

    it("counts the productivity bonus on the item gained only: 4 ore machines and 3 pairs for 5 a minute", function()
      local plan = planner.plan_centrifuges(with_modules({rate_per_minute = 5}))

      assert.are.same({4, 3}, {plan.machines, plan.pairs})
      assert.near(5.1576, plan.output_per_minute, 1e-9) -- 4 x 0.0294 + 6 x 0.84
    end)

    it("takes the ore of the ore machines alone: the pairs take none", function()
      local plan = planner.plan_centrifuges(request())

      assert.near(350, plan.ore_per_minute, 1e-9) -- 7 x 50
    end)

    it("leaves what the pairs do not eat of the uranium-238 for the chests: 34.755 less 30", function()
      local plan = planner.plan_centrifuges(request())

      assert.near(4.755, plan.other_per_minute, 1e-9)
    end)

    it("has inserters that put the leftover into chests, as many as it takes, one at the least", function()
      local few = planner.plan_centrifuges(request())
      local many = planner.plan_centrifuges(request({unload_items_per_minute = 2}))

      assert.are.same({1, 3}, {few.unloaders, many.unloaders}) -- 4.755 at 2 each
    end)

    it("says what each pair keeps and what it is started with", function()
      local plan = planner.plan_centrifuges(request())

      assert.are.same({160, 40}, {plan.stock, plan.seed})
    end)

    it("does not change a request that has no enrichment: no pairs", function()
      local plan = planner.plan_centrifuges(request({enrichment = false, rate_per_minute = 0.035}))

      assert.are.same({1, nil}, {plan.machines, plan.pairs})
    end)
  end)

  describe("the most one belt of ore gives", function()
    it("is 18 ore machines and the 14 pairs their uranium-238 feeds: 28.63 a minute, not 0.63", function()
      -- 18 x 4.965 = 89.37 feeds 14 pairs of 6 (84) and not 15 (90); 18 x 0.035 + 28 x 1
      assert.near(28.63, planner.max_centrifuge_rate(request()), 1e-9)
    end)

    it("is 25 ore machines and 24 pairs with two productivity modules 3: 41.055 a minute", function()
      -- 25 x 4.1706 = 104.265 feeds 24 pairs of 4.2 (100.8) and not 25 (105); 25 x 0.0294 + 48 x 0.84
      assert.near(41.055, planner.max_centrifuge_rate(with_modules()), 1e-9)
    end)

    it("refuses a rate above it and says the most", function()
      local plan, reason, most = planner.plan_centrifuges(request({rate_per_minute = 29}))

      assert.are.same({nil, "rate-too-high"}, {plan, reason})
      assert.near(28.63, most, 1e-9)
    end)

    it("makes the most for the rate that is the most", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 28.63}))

      assert.are.same({18, 14}, {plan.machines, plan.pairs})
    end)

    it("is nothing when the excess of the ore machines feeds no pair, since the blueprint is of pairs", function()
      -- a lane of 6 carries the ore of no machine of 50 a minute: the belt feeds none
      local plan, reason, most = planner.plan_centrifuges(request({lane_items_per_minute = 6}))

      assert.are.same({nil, "rate-too-high", 0}, {plan, reason, most})
    end)
  end)

  describe("the inserters of the pairs", function()
    it("are plain inserters when one moves a batch: 41 a minute for 50.4", function()
      assert.are.equal("plain", planner.plan_centrifuges(request()).pair_tier)
    end)

    it("are fast inserters when a plain one cannot: 30 a minute against 41", function()
      local plan = planner.plan_centrifuges(request({filtering = {plain = 30, fast = 138}}))

      assert.are.equal("fast", plan.pair_tier)
    end)

    it("are plain inserters with two productivity modules, which make 28.84 a minute", function()
      assert.are.equal("plain", planner.plan_centrifuges(with_modules()).pair_tier)
    end)

    it("are fast inserters for machines of speed 1.5, which make a batch of 61.5 a minute", function()
      local plan = planner.plan_centrifuges(request({enrichment = {recipe = kovarex_recipe(), machine_speed = 1.5}}))

      assert.are.equal("fast", plan.pair_tier)
    end)

    it("are refused when none moves a batch: no plan, and no most, for the reason", function()
      local fields = request({filtering = {plain = 30}})

      assert.are.same({nil, "pair-inserters", nil}, {planner.plan_centrifuges(fields)})
      assert.are.same({nil, "pair-inserters"}, {planner.max_centrifuge_rate(fields)})
    end)
  end)
end)
