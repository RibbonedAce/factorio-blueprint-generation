-- spec/planner/uranium/kovarex_spec.lua
-- The pairs of machines that make more of the product from the excess of a column of centrifuges (the uranium-235 from the uranium-238, by the
-- Kovarex process): what one machine does, how many ore machines and pairs a rate needs, the most one belt of ore gives, and the two tiers of
-- inserter (the links between the machines of a pair, the feeds and the exports) (scripts/planner/uranium/kovarex.lua and scripts/planner/uranium/centrifuges.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local kovarex = require("scripts.planner.uranium.kovarex")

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
    it("gains one uranium-235 a craft and eats three uranium-238, a craft a minute at speed 1, and hands the other machine 43 items a craft", function()
      local pair = kovarex.rates_of(request())

      assert.near(1, pair.gain, 1e-9)
      assert.near(3, pair.eaten, 1e-9)
      assert.near(43, pair.batch, 1e-9) -- the 41 uranium-235 and the 2 uranium-238 a craft makes
    end)

    it("gains only what the productivity bonus adds to the one item gained: 1.2 a craft, at 0.7 of the speed", function()
      local pair = kovarex.rates_of(with_modules())

      assert.near(0.84, pair.gain, 1e-9) -- 0.7 x 1.2
      assert.near(2.1, pair.eaten, 1e-9) -- 0.7 x 3: the bonus does not change what it eats
      assert.near(30.24, pair.batch, 1e-9) -- 0.7 x (41.2 + 2)
    end)

    it("keeps four batches of what it takes in a pair, and is started by hand with what one craft takes", function()
      local pair = kovarex.rates_of(request())

      assert.are.same({160, 40}, {pair.stock, pair.seed})
    end)

    it("lets a feed hold two crafts' worth of the other item in a machine, the craft that is running counted: 10", function()
      assert.are.equal(10, kovarex.rates_of(request()).limit)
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
    it("is the fewest machines the rate needs: 6 ore machines and 5 pairs for 10 a minute", function()
      -- 6 ore machines make 29.79 uranium-238, which 5 pairs eat all of (they could eat 30 a minute, at 3 for each uranium-235 gained):
      -- 6 x 0.035 + 29.79 / 3 = 10.14; 5 ore machines make 8.45 at the most, however many pairs eat their excess
      local plan = planner.plan_centrifuges(request())

      assert.are.same({6, 5}, {plan.machines, plan.pairs})
      assert.near(10.14, plan.output_per_minute, 1e-9)
    end)

    it("is an ore machine and a pair for the least, though a pair could eat 6 a minute and one ore machine makes 4.965: the pair runs slower", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 0.001}))

      assert.are.same({1, 1}, {plan.machines, plan.pairs})
    end)

    it("can make more than is asked, since machines are whole: 1.69 for 1 a minute", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 1}))

      assert.are.same({1, 1}, {plan.machines, plan.pairs})
      assert.near(1.69, plan.output_per_minute, 1e-9) -- 0.035 + 4.965 / 3: the pair eats all the ore machine makes of the uranium-238
    end)

    it("counts the productivity bonus on the item gained only: 3 ore machines and 3 pairs for 5 a minute", function()
      local plan = planner.plan_centrifuges(with_modules({rate_per_minute = 5}))

      assert.are.same({3, 3}, {plan.machines, plan.pairs})
      assert.near(5.09292, plan.output_per_minute, 1e-9) -- 3 x (0.0294 + 4.1706 x 0.84 / 2.1)
    end)

    it("takes the ore of the ore machines alone: the pairs take none", function()
      local plan = planner.plan_centrifuges(request())

      assert.near(300, plan.ore_per_minute, 1e-9) -- 6 x 50
    end)

    it("puts none of the uranium-238 aside: no chests, and the pairs eat it all or the ore machines slow down", function()
      local plan = planner.plan_centrifuges(request())

      assert.are.same({0, 0}, {plan.other_per_minute, plan.unloaders})
    end)

    it("has no inserters that put the leftover into chests, however slow the inserter of the chests is", function()
      local plan = planner.plan_centrifuges(request({unload_items_per_minute = 2}))

      assert.are.equal(0, plan.unloaders)
    end)

    it("says what each pair keeps, what it is started with and what its feeds let a machine hold", function()
      local plan = planner.plan_centrifuges(request())

      assert.are.same({160, 40, 10}, {plan.stock, plan.seed, plan.limit})
    end)

    it("does not change a request that has no enrichment: no pairs", function()
      local plan = planner.plan_centrifuges(request({enrichment = false, rate_per_minute = 0.035}))

      assert.are.same({1, nil}, {plan.machines, plan.pairs})
    end)
  end)

  describe("what ore machines and pairs make together", function()
    local ore = {product = 0.035, other = 4.965}
    local pair = kovarex.rates_of(request())

    it("is what the excess gives when the pairs could eat more of it: the pairs slow down, 4 ore machines and 5 pairs make 6.76", function()
      -- the 4 ore machines make 19.86 uranium-238 and the pairs, which could eat 30, eat that: 4 x (0.035 + 4.965 / 3)
      assert.near(6.76, kovarex.made_by(4, 5, ore, pair, 0), 1e-9)
    end)

    it("is what the pairs give when they could eat less of it: the ore machines slow down, 4 ore machines and 2 pairs make 4.0846", function()
      -- 2 pairs eat 12 of the 19.86 and the ore machines slow to 0.604 of their speed: 4 x 5.07 / 4.965, where 5.07 is 4.965 x 1 + 0.035 x 3
      assert.near(20.28 / 4.965, kovarex.made_by(4, 2, ore, pair, 0), 1e-9)
    end)

    it("leaves a consumer that takes 19 for each one of the product what it asks for first: 2 ore machines and a pair make 0.4609", function()
      -- the pair is slowed to what the ore machines make of the uranium-238 less 19 for each uranium-235 that goes out: 2 x 5.07 / (3 + 19 x 1)
      assert.near(10.14 / 22, kovarex.made_by(2, 1, ore, pair, 19), 1e-9)
    end)

    it("is what the pairs give with a consumer too, when the ore machines are slowed: 18 ore machines and a pair make 2.3581", function()
      -- 2 x 5.07 / (4.965 - 19 x 0.035)
      assert.near(10.14 / 4.3, kovarex.made_by(18, 1, ore, pair, 19), 1e-9)
    end)

    it("is made by the fewest machines `fewest` finds, with and without a consumer: one ore machine or one pair fewer makes less than the rate", function()
      for _, taken in ipairs({0, 19}) do
        for _, rate in ipairs({0.1, 0.5, 1, 3, 7.5, 10, 20, 30}) do
          local plan = kovarex.fewest(rate, ore, pair, 1000, taken)
          local label = string.format("a rate of %s, with %s taken", rate, taken)

          assert.is_true(kovarex.made_by(plan.machines, plan.pairs, ore, pair, taken) >= rate - 1e-9, label)
          assert.is_true(plan.machines == 1 or kovarex.made_by(plan.machines - 1, plan.pairs, ore, pair, taken) < rate, label)
          assert.is_true(plan.pairs == 1 or kovarex.made_by(plan.machines, plan.pairs - 1, ore, pair, taken) < rate, label)
        end
      end
    end)

    it("is nothing for a rate that needs more ore machines than one belt of ore feeds", function()
      assert.is_nil(kovarex.fewest(31, ore, pair, 18, 0)) -- 18 ore machines make 30.42
      assert.are.same({machines = 18, pairs = 15}, kovarex.fewest(30.42, ore, pair, 18, 0))
    end)

    it("stops when a consumer takes more of the other item than the ore machines make, which leaves the pairs nothing at any speed", function()
      assert.has_error(function() kovarex.made_by(2, 1, ore, pair, 142) end, "planner: a consumer takes more of the other item than the ore machines make")
    end)
  end)

  describe("the most one belt of ore gives", function()
    it("is 18 ore machines and the 15 pairs that eat all their uranium-238: 30.42 a minute, not 0.63", function()
      -- 18 x (0.035 + 4.965 / 3); 18 x 4.965 = 89.37 is 14.9 pairs of 6, so the 15th is starved a little
      assert.near(30.42, planner.max_centrifuge_rate(request()), 1e-9)
    end)

    it("is 25 ore machines with two productivity modules 3: 42.441 a minute", function()
      -- 25 x (0.0294 + 4.1706 x 0.84 / 2.1)
      assert.near(42.441, planner.max_centrifuge_rate(with_modules()), 1e-9)
    end)

    it("refuses a rate above it and says the most", function()
      local plan, reason, most = planner.plan_centrifuges(request({rate_per_minute = 31}))

      assert.are.same({nil, "rate-too-high"}, {plan, reason})
      assert.near(30.42, most, 1e-9)
    end)

    it("makes the most for the rate that is the most: 18 ore machines and 15 pairs", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 30.42}))

      assert.are.same({18, 15}, {plan.machines, plan.pairs})
      assert.near(30.42, plan.output_per_minute, 1e-9)
    end)

    it("is nothing when one belt of ore feeds no ore machine, since the blueprint is of ore machines and pairs", function()
      -- a lane of 6 carries the ore of no machine of 50 a minute: the belt feeds none
      local plan, reason, most = planner.plan_centrifuges(request({lane_items_per_minute = 6}))

      assert.are.same({nil, "rate-too-high", 0}, {plan, reason, most})
    end)
  end)

  describe("the inserters of the pairs", function()
    it("are bulk inserters for the links, the best tier the force has: they move what a machine makes, 43 items a craft", function()
      assert.are.equal("bulk", planner.plan_centrifuges(request()).link_tier)
    end)

    it("are fast inserters for the links of a force that has no bulk inserter, and plain ones when a plain one moves a batch: 50.4 against 43", function()
      local fast = planner.plan_centrifuges(request({inserters = {plain = 50.4, fast = 138}}))
      local plain = planner.plan_centrifuges(request({inserters = {plain = 50.4}}))

      assert.are.same({"fast", "plain"}, {fast.link_tier, plain.link_tier})
    end)

    it("are bulk inserters for the links of machines of speed 1.5 as well: a batch of 64.5 a minute", function()
      local plan = planner.plan_centrifuges(request({enrichment = {recipe = kovarex_recipe(), machine_speed = 1.5}}))

      assert.are.equal("bulk", plan.link_tier)
    end)

    it("are plain inserters for the feeds and the exports, which move 3 items a minute at the most", function()
      assert.are.equal("plain", planner.plan_centrifuges(request()).pair_tier)
    end)

    it("are fast inserters for the feeds and the exports when a plain one that can be set to an item cannot: 2 a minute against 3", function()
      local plan = planner.plan_centrifuges(request({filtering = {plain = 2, fast = 138}}))

      assert.are.equal("fast", plan.pair_tier)
    end)

    it("are refused when the links cannot move a batch with the best inserter: no plan, and no most, for the reason", function()
      local fields = request({inserters = {plain = 30}, filtering = {plain = 30}})

      assert.are.same({nil, "pair-inserters", nil}, {planner.plan_centrifuges(fields)})
      assert.are.same({nil, "pair-inserters"}, {planner.max_centrifuge_rate(fields)})
    end)

    it("are refused with two productivity modules too when the best moves less than the batch: 30.24 a minute against 30", function()
      local fields = with_modules({inserters = {plain = 30}, filtering = {plain = 30}})

      assert.are.same({nil, "pair-inserters", nil}, {planner.plan_centrifuges(fields)})
    end)
  end)

  -- The fuel cell takes 19 uranium-238 for each uranium-235 and takes them before the pairs do: the request says it with `other_taken_per_product`.
  describe("with a step that takes some of the excess first, as the fuel cell does", function()
    local function for_cell(fields)
      local made = request({other_taken_per_product = 19})
      for key, value in pairs(fields or {}) do
        made[key] = value
      end
      return made
    end

    it("needs the ore machines whose excess the cell and the pairs eat: 14 ore machines and 2 pairs for 3 a minute, where the cell takes 57 of their 69.51 uranium-238", function()
      -- 14 x 5.07 / 22 = 3.226 is the least of the ore machines that gives 3; 3 x 4.3 / (2 x 5.07) = 1.27 pairs, so 2
      local plan = planner.plan_centrifuges(for_cell({rate_per_minute = 3}))

      assert.are.same({14, 2}, {plan.machines, plan.pairs})
    end)

    it("is an ore machine and a pair for the least, which make no more than the excess leaves the cell room for: 0.2305, from the 4.965 the ore machine makes", function()
      -- the pair is slowed to what the ore machine makes of the uranium-238 less 19 for each uranium-235: 5.07 / (3 + 19 x 1)
      local plan = planner.plan_centrifuges(for_cell({rate_per_minute = 0.1}))

      assert.are.same({1, 1}, {plan.machines, plan.pairs})
      assert.near(5.07 / 22, plan.output_per_minute, 1e-9)
    end)

    it("puts none of what is left of the uranium-238 aside: the machines slow down", function()
      local plan = planner.plan_centrifuges(for_cell({rate_per_minute = 0.1}))

      assert.are.same({0, 0}, {plan.other_per_minute, plan.unloaders})
    end)

    it("makes the most with the ore machines of one belt and the pairs that eat what the cell leaves: 4.148 a minute, from 18 ore machines and 2 pairs", function()
      -- 18 x 4.965 = 89.37 and the cell takes 19 for each uranium-235: 18 x 5.07 / 22 = 4.148, leaving 10.56 for 2 pairs, which could eat 12
      local most = planner.max_centrifuge_rate(for_cell())
      local plan = planner.plan_centrifuges(for_cell({rate_per_minute = most}))

      assert.near(91.26 / 22, most, 1e-9)
      assert.are.same({18, 2}, {plan.machines, plan.pairs})
    end)

    it("finds that most with productivity modules too: 4.935 a minute from 25 ore machines", function()
      -- 25 x 3.565044 / (2.1 + 19 x 0.84), where 3.565044 is 4.1706 x 0.84 + 0.0294 x 2.1
      assert.near(4.935, planner.max_centrifuge_rate(with_modules({other_taken_per_product = 19})), 1e-9)
    end)

    it("refuses a rate above it and says the most", function()
      local plan, reason, most = planner.plan_centrifuges(for_cell({rate_per_minute = 4.2}))

      assert.are.same({nil, "rate-too-high"}, {plan, reason})
      assert.near(91.26 / 22, most, 1e-9)
    end)

    it("is the plan of the pairs alone for a step that takes none of it", function()
      local plan = planner.plan_centrifuges(for_cell({other_taken_per_product = 0}))

      assert.are.same({6, 5}, {plan.machines, plan.pairs})
    end)

    it("is refused, with a message that says why, for a step that takes more of the other item than the ore machines make", function()
      assert.has_error(function() planner.plan_centrifuges(for_cell({other_taken_per_product = 142})) end,
        "planner: a consumer takes more of the other item than the ore machines make")
    end)
  end)
end)
