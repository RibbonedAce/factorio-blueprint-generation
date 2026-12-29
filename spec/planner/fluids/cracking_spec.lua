-- spec/planner/fluids/cracking_spec.lua
-- The machines of a source of fluids and of the crackings that turn them into one (scripts/planner/fluids/cracking.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local fluid = builders.fluid_of

describe("planner of cracking", function()
  -- The numbers of the base game. At speed 1 the source takes 1200 crude and 600 water a minute and makes 300 heavy oil, 540 light oil and
  -- 660 gas. A cracking plant of speed 1 makes 30 crafts a minute: the heavy cracking takes 300 heavy oil in 7.5 crafts and makes 225 light
  -- oil, and the light cracking takes the 765 light oil in 25.5 crafts and makes 510 gas. So a source's worth is 1170 gas, from 1590 water
  -- and 1200 crude, a quarter of a heavy plant and 0.85 of a light plant.
  local advanced = {
    energy = 5, ingredients = {}, fluids = {fluid(50, "water"), fluid(100, "crude")},
    products = {fluid(25, "heavy"), fluid(45, "light"), fluid(55, "gas")},
  }
  local heavy_cracking = {energy = 2, ingredients = {}, fluids = {fluid(30, "water"), fluid(40, "heavy")}, products = {fluid(30, "light")}}
  local light_cracking = {energy = 2, ingredients = {}, fluids = {fluid(30, "water"), fluid(30, "light")}, products = {fluid(20, "gas")}}

  local function step(recipe, speed, fits, changes)
    return builders.merged({recipe = recipe, machine_speed = speed, machines_that_fit = fits}, changes)
  end

  local function request(rate, changes)
    return builders.merged({
      product = "gas", rate_per_minute = rate, source = step(advanced, 1, 62),
      steps = {step(heavy_cracking, 1, 104), step(light_cracking, 1, 104)},
    }, changes)
  end

  -- The plan's machines (the source's, then each cracking's) and what it makes.
  local function counts(plan)
    return {plan.source.machines, plan.steps[1].machines, plan.steps[2].machines}
  end

  describe("the machines for a rate", function()
    it("is one of each column for a rate that one source makes", function()
      local plan = planner.plan_cracking(request(1000))

      assert.are.same({{1, 1, 1}, 1170}, {counts(plan), plan.output_per_minute})
    end)

    it("gives each column the machines its share of the rate takes", function()
      local plan = planner.plan_cracking(request(2340))

      assert.are.same({{2, 1, 2}, 2340}, {counts(plan), plan.output_per_minute})
    end)

    it("makes what the tightest column lets through", function()
      local plan = planner.plan_cracking(request(1200)) -- two sources make 2340, but one light plant lets 2340 * 30 / 51 through

      assert.are.same({2, 1, 1}, counts(plan))
      assert.is_true(math.abs(plan.output_per_minute - 2340 * 30 / 51) < 1e-6)
    end)

    it("takes the fluids brought in at what it makes", function()
      local plan = planner.plan_cracking(request(2340))

      assert.are.same({{name = "water", amount = 3180}, {name = "crude", amount = 2400}}, plan.taken)
    end)

    it("brings in only what the tightest column lets through", function()
      -- With a source of speed 2, one light plant lets through 30 / 51 of a source's work: 2340 / 1.7 of gas.
      local plan = planner.plan_cracking(request(100, {source = step(advanced, 2, 62)}))

      assert.is_true(math.abs(plan.output_per_minute - 2340 * 30 / 51) < 1e-6)
      assert.is_true(math.abs(plan.taken[2].amount - 2400 * 30 / 51) < 1e-6)
    end)
  end)

  describe("a lone machine", function()
    -- With the speeds of two slots, none filled to one, a lone machine takes the fewest speed modules that meet the rate.
    local function with_speeds(recipe, fits)
      return step(recipe, 1.4, fits, {slower_speeds = {1, 1.2}})
    end

    it("takes no speed module when it meets the rate without", function()
      local plan = planner.plan_cracking(request(500, {source = with_speeds(advanced, 62)}))

      assert.are.equal(0, plan.source.speed_modules)
    end)

    it("takes the fewest speed modules that meet the rate", function()
      local plan = planner.plan_cracking(request(1200, {source = with_speeds(advanced, 62), steps = {
        step(heavy_cracking, 2, 104), step(light_cracking, 2, 104),
      }}))

      assert.are.same({1, 1}, {plan.source.machines, plan.source.speed_modules})
    end)

    it("is one of several once the rate takes more than it makes with every speed module", function()
      local plan = planner.plan_cracking(request(1700, {source = with_speeds(advanced, 62)})) -- one source makes 1638 at the most

      assert.are.same({2, nil}, {plan.source.machines, plan.source.speed_modules})
    end)
  end)

  describe("the most it makes", function()
    it("is what the column with the least room for the rate makes", function()
      assert.are.equal(62 * 1170, planner.max_cracking_rate(request(1)))
    end)

    it("counts the machines of a cracking that has less room than the source", function()
      local limited = request(1, {steps = {step(heavy_cracking, 1, 104), step(light_cracking, 1, 17)}})

      assert.is_true(math.abs(planner.max_cracking_rate(limited) - 17 / 0.85 * 1170) < 1e-6)
    end)

    it("is refused above it", function()
      local plan, reason, most = planner.plan_cracking(request(62 * 1170 + 1))

      assert.are.same({"rate-too-high", 62 * 1170}, {reason, most})
      assert.is_nil(plan)
    end)

    it("is the machines that fit when it is asked for", function()
      local plan = planner.plan_cracking(request(62 * 1170))

      assert.are.same({62, 16, 53}, counts(plan))
    end)
  end)

  describe("heavy oil, with what is left turned into solid fuel", function()
    -- At speed 1 a source's worth of crackings and solid fuel makes 300 heavy oil, 0.6 of a light plant's work and 51 solid fuel, from
    -- 1140 water and 1200 crude. A plant of solid fuel makes 60 a minute, which two inserters of 50.4 take on a winding belt of two
    -- lanes of 450.
    local fuel = {energy = 1, ingredients = {}, fluids = {fluid(20, "gas")}, products = {builders.amount_of(1, "fuel")}}

    local function leftover(changes)
      return step(fuel, 1, 104, builders.merged({
        product = "fuel", output_inserters_max = 2, inserter_items_per_minute = 50.4, lane_items_per_minute = 450, unload_items_per_minute = 144,
      }, changes))
    end

    local function heavy(rate, changes)
      return builders.merged(request(rate, {product = "heavy", steps = {step(light_cracking, 1, 104)}, leftover = leftover()}), changes)
    end

    it("gives each column the machines its share of the rate takes", function()
      local plan = planner.plan_cracking(heavy(3000))

      assert.are.same({10, 6, 9}, {plan.source.machines, plan.steps[1].machines, plan.leftover.machines})
      assert.is_true(math.abs(plan.output_per_minute - 3000) < 1e-6)
    end)

    it("counts the plants of the leftover among the columns that hold the output", function()
      local plan = planner.plan_cracking(heavy(350)) -- one plant of solid fuel lets through 60 / 51 of a source's worth

      assert.is_true(math.abs(plan.output_per_minute - 300 * 60 / 51) < 1e-6)
      assert.is_true(math.abs(plan.leftover.per_minute - 60) < 1e-6)
    end)

    it("brings in the fluids at what it makes", function()
      local plan = planner.plan_cracking(heavy(3000))

      assert.is_true(math.abs(plan.taken[1].amount - 11400) < 1e-6)
      assert.is_true(math.abs(plan.taken[2].amount - 12000) < 1e-6)
    end)

    it("gives the plants of the leftover as many output inserters as take what each makes, on a winding belt", function()
      local plan = planner.plan_cracking(heavy(3000))

      assert.are.same({2, "plain", true}, {plan.leftover.output_inserters, plan.leftover.output_tier, plan.leftover.output_winds})
    end)

    it("takes the item off the end of the belt with as many unloaders as it takes", function()
      assert.are.equal(4, planner.plan_cracking(heavy(3000)).leftover.unloaders) -- 510 a minute, 144 each
    end)

    it("takes none off the belt when nothing unloads it", function()
      local plan = planner.plan_cracking(heavy(3000, {leftover = leftover({unload_items_per_minute = false})}))

      assert.are.equal(0, plan.leftover.unloaders)
    end)

    it("gives a lone plant of the leftover the fewest speed modules its share takes", function()
      local plan = planner.plan_cracking(heavy(100, {leftover = leftover({machine_speed = 2, slower_speeds = {1, 1.5}})}))

      assert.are.same({1, 0}, {plan.leftover.machines, plan.leftover.speed_modules})
    end)

    it("makes no more of the item than the two lanes of its belt carry", function()
      assert.is_true(math.abs(planner.max_cracking_rate(heavy(1)) - 900 / 4.25 * 25) < 1e-6)
    end)

    it("has no more plants of the leftover than stand in the length of the pipes", function()
      local most = planner.max_cracking_rate(heavy(1, {leftover = leftover({machines_that_fit = 10})}))

      assert.is_true(math.abs(most - 600 / 4.25 * 25) < 1e-6)
    end)

    for _, case in ipairs({
      {what = "takes a second fluid", recipe = builders.merged(fuel, {fluids = {fluid(20, "gas"), fluid(1, "water")}})},
      {what = "takes a fluid that is not left", recipe = builders.merged(fuel, {fluids = {fluid(20, "light")}})},
      {what = "takes an item", recipe = builders.merged(fuel, {ingredients = {builders.amount_of(1, "coal")}})},
      {what = "makes something besides the item", recipe = builders.merged(fuel, {products = {builders.amount_of(1, "fuel"), builders.amount_of(1, "ash")}})},
    }) do
      it("refuses a leftover whose recipe " .. case.what, function()
        local refused = heavy(1, {leftover = leftover()})
        refused.leftover.recipe = case.recipe

        local plan, reason = planner.plan_cracking(refused)

        assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
      end)
    end
  end)

  describe("light oil, with the heavy oil cracked into it and the petroleum gas turned into solid fuel", function()
    -- At speed 1 a source's worth makes 765 light oil, a quarter of a heavy plant's work and 33 solid fuel, from 825 water and 1200 crude.
    local fuel = {energy = 1, ingredients = {}, fluids = {fluid(20, "gas")}, products = {builders.amount_of(1, "fuel")}}

    local function light(rate)
      local leftover = step(fuel, 1, 104, {
        product = "fuel", output_inserters_max = 2, inserter_items_per_minute = 50.4, lane_items_per_minute = 450,
      })
      return request(rate, {product = "light", steps = {step(heavy_cracking, 1, 104)}, leftover = leftover})
    end

    it("gives each column the machines its share of the rate takes", function()
      local plan = planner.plan_cracking(light(7650))

      assert.are.same({10, 3, 6}, {plan.source.machines, plan.steps[1].machines, plan.leftover.machines})
      assert.is_true(math.abs(plan.output_per_minute - 7650) < 1e-6)
      assert.is_true(math.abs(plan.leftover.per_minute - 330) < 1e-6)
    end)

    it("makes no more than the belt of the item takes the gas of", function()
      assert.is_true(math.abs(planner.max_cracking_rate(light(1)) - 900 / 2.75 * 63.75) < 1e-6)
    end)
  end)

  describe("a fluid made of the heavy oil, after the crackings", function()
    local fuel = {energy = 1, ingredients = {}, fluids = {fluid(20, "gas")}, products = {builders.amount_of(1, "fuel")}}
    local lube = {energy = 1, ingredients = {}, fluids = {fluid(10, "heavy")}, products = {fluid(12, "lube")}}

    it("is counted like a cracking, from what the source and the crackings leave of its fluid", function()
      local leftover = step(fuel, 1, 104, {product = "fuel", output_inserters_max = 2, inserter_items_per_minute = 50.4, lane_items_per_minute = 450})
      local plan = planner.plan_cracking(request(3600, {
        product = "lube", steps = {step(light_cracking, 1, 104)}, fluid_consumer = step(lube, 1, 104), leftover = leftover,
      }))

      -- 3600 lube take 3000 heavy oil: 10 sources, 5 plants of lube at 600 each
      assert.are.same({10, 6, 5}, {plan.source.machines, plan.steps[1].machines, plan.steps[2].machines})
    end)
  end)

  describe("a cracking of the fluid the layout makes, after the leftover", function()
    -- The layout of light oil: the heavy oil cracked into it, the gas of the refineries into solid fuel, and the light oil, which the crackings
    -- make 765 of for a source's worth, cracked into the same gas by the consumer (510 of it). The gas of the refineries is the leftover's, not
    -- the consumer's: the leftover takes it before the consumer makes any.
    local fuel = {energy = 1, ingredients = {}, fluids = {fluid(20, "gas")}, products = {builders.amount_of(1, "fuel")}}

    local function cracked(rate, changes)
      local leftover = step(fuel, 1, 104, {
        product = "fuel", output_inserters_max = 2, inserter_items_per_minute = 50.4, lane_items_per_minute = 450,
      })
      return request(rate, builders.merged({
        product = "gas", steps = {step(heavy_cracking, 1, 104)}, leftover = leftover, fluid_consumer = step(light_cracking, 1, 104),
      }, changes))
    end

    it("makes the gas of the light oil only, and turns that of the refineries into solid fuel", function()
      local plan = planner.plan_cracking(cracked(1530))

      assert.are.same({3, 1, 3}, {plan.source.machines, plan.steps[1].machines, plan.steps[2].machines})
      assert.is_true(math.abs(plan.output_per_minute - 1530) < 1e-6)
      assert.is_true(math.abs(plan.leftover.per_minute - 99) < 1e-6) -- 660 gas a minute of each source's worth, 33 solid fuel
    end)

    it("counts the consumer's column last among the steps", function()
      local plan = planner.plan_cracking(cracked(510))

      assert.are.equal(2, #plan.steps)
    end)

    it("takes the water of the consumer too", function()
      local plan = planner.plan_cracking(cracked(510))

      -- 540 light oil and 225 more cracked of the heavy: 765 / 30 crafts of 30 water, besides the 825 water of the source and its crackings
      assert.is_true(math.abs(plan.taken[1].amount - 1590) < 1e-6)
    end)

    it("refuses a consumer that takes no fluid of the pool", function()
      local plan, reason = planner.plan_cracking(cracked(510, {fluid_consumer = step({
        energy = 2, ingredients = {}, fluids = {fluid(30, "water"), fluid(30, "steam")}, products = {fluid(20, "gas")},
      }, 1, 104)}))

      assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
    end)
  end)

  describe("plants that make an item of the fluid the layout makes", function()
    -- The layout of heavy oil with plants of solid fuel from the heavy oil at the east end: 300 heavy oil a source's worth make 15 of it, with 51
    -- solid fuel of the gas for the chests.
    local fuel = {energy = 1, ingredients = {}, fluids = {fluid(20, "gas")}, products = {builders.amount_of(1, "fuel")}}
    local from_heavy = {energy = 1, ingredients = {}, fluids = {fluid(20, "heavy")}, products = {builders.amount_of(1, "fuel2")}}

    local function plants(recipe, product, changes)
      return step(recipe, 1, 104, builders.merged({
        product = product, output_inserters_max = 2, inserter_items_per_minute = 50.4, lane_items_per_minute = 450,
      }, changes))
    end

    local function made(rate, changes)
      return request(rate, builders.merged({
        product = "fuel2", steps = {step(light_cracking, 1, 104)}, leftover = plants(fuel, "fuel", {unload_items_per_minute = 144}),
        item_consumer = plants(from_heavy, "fuel2"),
      }, changes))
    end

    it("gives each column the machines its share of the rate takes", function()
      local plan = planner.plan_cracking(made(150))

      assert.are.same({10, 6, 9, 3}, {plan.source.machines, plan.steps[1].machines, plan.leftover.machines, plan.consumer.machines})
      assert.is_true(math.abs(plan.output_per_minute - 150) < 1e-6)
    end)

    it("says what the plants of the consumer and those of the leftover make a minute", function()
      local plan = planner.plan_cracking(made(150))

      assert.is_true(math.abs(plan.consumer.per_minute - 150) < 1e-6)
      assert.is_true(math.abs(plan.leftover.per_minute - 510) < 1e-6)
    end)

    it("puts no unloader on the belt of the consumer, which leaves the blueprint", function()
      local plan = planner.plan_cracking(made(150))

      assert.are.same({0, 4}, {plan.consumer.unloaders, plan.leftover.unloaders})
    end)

    it("gives the plants of the consumer as many output inserters as take what each makes, on a winding belt once one lane cannot carry it", function()
      local wide = {leftover = plants(fuel, "fuel", {lane_items_per_minute = 4500, unload_items_per_minute = 144})}

      local plan = planner.plan_cracking(made(600, wide))

      assert.are.same({2, "plain", true}, {plan.consumer.output_inserters, plan.consumer.output_tier, plan.consumer.output_winds})
    end)

    it("keeps a belt of one lane that one lane carries", function()
      local plan = planner.plan_cracking(made(150))

      assert.is_false(plan.consumer.output_winds)
    end)

    it("makes no more than the belt of the leftover takes the gas of, for the solid fuel of the oil", function()
      assert.is_true(math.abs(planner.max_cracking_rate(made(1)) - 900 / 51 * 15) < 1e-6)
    end)

    it("makes no more than the belt of the consumer carries when its own belt holds less", function()
      local most = planner.max_cracking_rate(made(1, {leftover = plants(fuel, "fuel", {machines_that_fit = 104, lane_items_per_minute = 4500})}))

      assert.is_true(math.abs(most - 900) < 1e-6) -- 15 plants of 60 on a belt of two lanes of 450
    end)

    it("refuses plants that take a fluid the layout does not make", function()
      local plan, reason = planner.plan_cracking(made(1, {item_consumer = plants({
        energy = 1, ingredients = {}, fluids = {fluid(20, "light")}, products = {builders.amount_of(1, "fuel2")},
      }, "fuel2")}))

      assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
    end)
  end)

  describe("a source that takes an item, steam and some of its own heavy oil (coal liquefaction)", function()
    -- At speed 1 a craft takes 10 coal, 25 heavy oil it makes itself and 50 steam, and makes 90 heavy oil, 20 light oil and 10 gas, in 12
    -- crafts a minute: 65 heavy oil, 20 light oil and 10 gas to deal with. The heavy cracking takes the 65 heavy oil in 1.625 crafts and makes
    -- 48.75 light oil, the light cracking takes the 68.75 light oil in 2.2917 crafts and makes 45.83 gas: 55.83 gas a craft, 670 a minute.
    -- A boiler makes 3600 steam a minute and burns 0.0075 coal for each, so a craft burns 0.375 coal on top of its 10.
    local liquefaction = {
      energy = 5, ingredients = {builders.amount_of(10, "coal")}, fluids = {fluid(25, "heavy"), fluid(50, "steam")},
      products = {fluid(90, "heavy"), fluid(20, "light"), fluid(10, "gas")},
    }
    local boilers = {fluid = "steam", water = "water", fuel = "coal", per_minute = 3600, fuel_per_unit = 0.0075}

    local function coal(rate, changes)
      return builders.merged(request(rate, {source = step(liquefaction, 1, 62), steam = boilers}), changes)
    end

    local function near(expected, actual)
      return math.abs(expected - actual) < 1e-6
    end

    it("makes the gas of the heavy oil it does not take back and of the other oils, cracked", function()
      local plan = planner.plan_cracking(coal(100))

      assert.are.same({1, 1, 1}, counts(plan))
      assert.is_true(near(670, plan.output_per_minute))
    end)

    it("has as many sources as the crafts of the rate take", function()
      local plan = planner.plan_cracking(coal(2000)) -- 35.8 crafts a minute, 12 for each source

      assert.are.same({3, 2, 3}, counts(plan))
    end)

    it("brings in the coal of the recipe and of the boilers, and the water of the steam and of the crackings", function()
      local taken = planner.plan_cracking(coal(100)).taken

      assert.are.same({"coal", "water"}, {taken[1].name, taken[2].name})
      assert.is_true(near(12 * 10.375, taken[1].amount))
      assert.is_true(near(12 * 167.5, taken[2].amount)) -- 50 of steam, 48.75 and 68.75 of the crackings for a craft
      assert.are.equal(2, #taken)
    end)

    it("makes the steam of the crafts in as many boilers as it takes", function()
      local one, many = planner.plan_cracking(coal(100)).boilers, planner.plan_cracking(coal(4200)).boilers

      assert.are.same({1, 600}, {one.machines, one.steam_per_minute})
      assert.are.equal(2, many.machines) -- 78 crafts a minute take 3900 steam, more than one boiler makes
    end)

    it("makes no more than the belt of the coal carries, with the boilers' fuel", function()
      local most = planner.max_cracking_rate(coal(1, {belt_items_per_minute = 900}))

      assert.is_true(near(900 / 10.375 * 55.8333333333, most))
    end)

    it("takes no more coal than its belt carries, whatever the machines of the rate could take", function()
      local plan = planner.plan_cracking(coal(4800, {belt_items_per_minute = 900})) -- 8 sources make 96 crafts a minute, the belt carries 86.7

      assert.is_true(near(900, plan.taken[1].amount))
    end)

    it("holds a source to the crafts its inserter feeds", function()
      local plan = planner.plan_cracking(coal(600, {source = step(liquefaction, 1, 62, {crafts_fed = 6})})) -- 10.7 crafts a minute, 6 for each source

      assert.are.equal(2, plan.source.machines)
    end)

    it("makes no more than the inserters of the sources that fit feed", function()
      local most = planner.max_cracking_rate(coal(1, {source = step(liquefaction, 1, 2, {crafts_fed = 6})}))

      assert.is_true(near(2 * 6 * 55.8333333333, most))
    end)

    it("stops for a recipe that makes no more of the fluid it takes back than it takes", function()
      local stopped = coal(1)
      stopped.source.recipe = builders.merged(liquefaction, {products = {fluid(25, "heavy"), fluid(20, "light"), fluid(10, "gas")}})

      assert.has_error(function() planner.plan_cracking(stopped) end)
    end)
  end)

  describe("recipes it cannot turn into one fluid", function()
    local function refused(changes)
      local plan, reason = planner.plan_cracking(request(100, changes))
      return plan == nil and reason
    end

    it("is a cracking that leaves a fluid of the source", function()
      assert.are.equal("unsupported-recipe", refused({steps = {step(light_cracking, 1, 104)}}))
    end)

    it("is a cracking that takes no fluid of the source", function()
      local steps = {step(heavy_cracking, 1, 104), step(heavy_cracking, 1, 104), step(light_cracking, 1, 104)}

      assert.are.equal("unsupported-recipe", refused({steps = steps}))
    end)

    it("is a cracking that takes two fluids of the source", function()
      local both = {energy = 2, ingredients = {}, fluids = {fluid(30, "heavy"), fluid(30, "light")}, products = {fluid(20, "gas")}}

      assert.are.equal("unsupported-recipe", refused({steps = {step(both, 1, 104)}}))
    end)

    it("is a cracking that takes an item", function()
      local with_item = builders.merged(light_cracking, {ingredients = {builders.amount_of(1, "coal")}})

      assert.are.equal("unsupported-recipe", refused({steps = {step(heavy_cracking, 1, 104), step(with_item, 1, 104)}}))
    end)

    it("is a product the source and crackings do not make", function()
      assert.are.equal("unsupported-recipe", refused({product = "lubricant"}))
    end)

    it("gives no most either", function()
      local most, reason = planner.max_cracking_rate(request(1, {product = "lubricant"}))

      assert.are.same({nil, "unsupported-recipe"}, {most, reason})
    end)
  end)
end)
