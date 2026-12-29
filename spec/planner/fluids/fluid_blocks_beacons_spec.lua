-- spec/planner/fluids/fluid_blocks_beacons_spec.lua
-- The rows of machines that make a fluid, the plants that make an item from a fluid, and the plants of two items and a fluid, with a beacon between the two
-- machines of each pair (scripts/planner/fluids/fluid_blocks.lua, scripts/planner/fluids/item_fluid_blocks.lua and scripts/planner/beacons.lua). A column of three
-- machines or fewer without beacons is built without them; a column that needs more is worked out again at the speed a beacon gives, and is built so when
-- that takes fewer machines. The last machine of an odd number has no beacon and is counted at its plain speed.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

describe("planner", function()
  describe("machines_that_fit_with_beacons", function()
    it("counts a beacon's width between the two machines of each pair: 13 tiles for two machines of 5 and a beacon", function()
      assert.are.equal(49, planner.machines_that_fit_with_beacons(320, 5)) -- 24 pairs of 13 tiles, and 8 tiles left, which one machine takes
    end)

    it("counts one machine more when a machine fits in the tiles left over, none when it does not", function()
      assert.are.equal(3, planner.machines_that_fit_with_beacons(15, 3)) -- one pair of 9 tiles and 6 tiles left
      assert.are.equal(2, planner.machines_that_fit_with_beacons(10, 3)) -- one pair of 9 tiles and 1 tile left
    end)
  end)

  describe("a row of machines that make a fluid, with beacons", function()
    -- A machine of speed 1 makes 540 of the gas a minute, and 1,350 at the speed 2.5 a beacon gives it.
    local recipe = {energy = 5, ingredients = {}, fluids = {{name = "crude", amount = 100}}, products = {builders.fluid_of(45, "gas")}}

    local function request(changes)
      return builders.merged({
        product = "gas", recipe = recipe, machine_speed = 1, rate_per_minute = 5000, machines_that_fit = 64, boosted_speed = 2.5, beaconed_that_fit = 49,
      }, changes)
    end

    it("takes the fewest machines that make the rate: 4 of 1,350 for 5,000, where 10 of 540 are needed without", function()
      local plan = planner.plan_fluid_row(request{})

      assert.are.same({4, 5400, true}, {plan.machines, plan.output_per_minute, plan.beaconed})
    end)

    it("counts the last machine of an odd number at its plain speed", function()
      local plan = planner.plan_fluid_row(request{rate_per_minute = 3000}) -- 3 machines: 2 x 1,350 + 540 = 3,240

      assert.are.same({3, 3240, true}, {plan.machines, plan.output_per_minute, plan.beaconed})
    end)

    it("builds a column that needs three machines or fewer without beacons as it was", function()
      local plan = planner.plan_fluid_row(request{rate_per_minute = 1500}) -- 3 machines of 540

      assert.are.same({3, nil}, {plan.machines, plan.beaconed})
    end)

    it("builds it without beacons when no number that stands in the length with them makes the rate", function()
      local plan = planner.plan_fluid_row(request{beaconed_that_fit = 3})

      assert.are.same({10, nil}, {plan.machines, plan.beaconed})
    end)

    it("builds it without beacons for a request that has no speed with them", function()
      local plan = planner.plan_fluid_row(request{boosted_speed = false})

      assert.are.same({10, nil}, {plan.machines, plan.beaconed})
    end)

    it("stops when a request with a speed with beacons says no number that stand in the length", function()
      local build = function() planner.plan_fluid_row(request{beaconed_that_fit = false}) end

      assert.has_error(build, "planner: a column that may have beacons says no number of machines that fit with them")
    end)

    it("does not change the most the row makes", function()
      assert.are.equal(34560, planner.max_fluid_row_rate(request{})) -- 64 machines of 540
    end)
  end)

  describe("plants of an item from a fluid that a row makes, with beacons", function()
    -- 20 gas make 1 solid fuel in 2 s: a machine of speed 1 makes 30 a minute, 75 at the speed 2.5. The gas comes from machines that make 540 a minute
    -- (1,350 at the speed 2.5), 27 fuel a minute from each (67.5).
    local fuel = {energy = 2, ingredients = {}, fluids = {{name = "gas", amount = 20}}, products = {builders.amount_of(1, "fuel")}}
    local gas_maker = {energy = 5, ingredients = {}, fluids = {{name = "crude", amount = 100}}, products = {builders.fluid_of(45, "gas")}}

    local function request(changes)
      return builders.merged({
        product = "fuel", recipe = fuel, machine_speed = 1, maker_recipe = gas_maker, maker_speed = 1, rate_per_minute = 300,
        makers_that_fit = 64, plants_that_fit = 106, lane_items_per_minute = 450, inserter_items_per_minute = 90,
        boosted_speed = 2.5, beaconed_that_fit = 49, maker_boosted_speed = 2.5, makers_beaconed_that_fit = 49,
      }, changes)
    end

    it("takes fewer plants and fewer machines for the gas: 4 plants and 6 makers for 300, where 10 and 12 are needed without", function()
      local plan = planner.plan_fluid_plant(request{})

      assert.are.same({4, 6, true, true, 300}, {plan.plants, plan.makers, plan.plants_beaconed, plan.makers_beaconed, plan.output_per_minute})
    end)

    it("builds the plants without beacons and the machines with them when the force reaches only the machines", function()
      local plan = planner.plan_fluid_plant(request{boosted_speed = false})

      assert.are.same({10, 6, nil, true}, {plan.plants, plan.makers, plan.plants_beaconed, plan.makers_beaconed})
    end)

    it("builds both as before for a request that has no speed with beacons", function()
      local plan = planner.plan_fluid_plant(request{boosted_speed = false, maker_boosted_speed = false})

      assert.are.same({10, 12, nil, nil}, {plan.plants, plan.makers, plan.plants_beaconed, plan.makers_beaconed})
    end)

    it("keeps the plants of a rate that needs three or fewer without beacons", function()
      local plan = planner.plan_fluid_plant(request{rate_per_minute = 80})

      assert.are.same({3, nil}, {plan.plants, plan.plants_beaconed})
    end)
  end)

  describe("plants of two items and a fluid, with beacons", function()
    -- 1 sulfur, 1 coal and 10 water make 2 explosives in 4 s: a machine of speed 1 crafts 15 times a minute (30 explosives), and the inserters bring and take
    -- away 25.2 crafts. At the speed 2.5 a beacon gives it, a machine would craft 37.5 times, which the inserters hold to 25.2: 50.4 a minute.
    local explosives = {
      energy = 4, ingredients = {builders.amount_of(1, "sulfur"), builders.amount_of(1, "coal")}, fluids = {{name = "water", amount = 10}},
      products = {builders.amount_of(2, "explosives")},
    }

    local function request(changes)
      return builders.merged({
        product = "explosives", recipe = explosives, machine_speed = 1, rate_per_minute = 200, inserter_rotation_speed = 0.014, inserter_stack_size = 1,
        belt_speed = 0.03125, plants_that_fit = 106, lane_items_per_minute = 450, boosted_speed = 2.5, beaconed_that_fit = 49,
      }, changes)
    end

    it("takes the fewest plants that make the rate: 4 of 50.4 for 200, where 7 of 30 are needed without", function()
      local plan = planner.plan_item_fluid_plants(request{})

      assert.are.same({4, true}, {plan.plants, plan.plants_beaconed})
      assert.near(201.6, plan.output_per_minute, 1e-9)
      assert.near(50.4, plan.per_plant, 1e-9)
    end)

    it("takes what the plants take for the rate, with the beacon's speed", function()
      local plan = planner.plan_item_fluid_plants(request{rate_per_minute = 100})

      assert.are.same({2, true}, {plan.plants, plan.plants_beaconed})
    end)

    it("builds a rate that needs three plants or fewer without beacons as it was", function()
      local plan = planner.plan_item_fluid_plants(request{rate_per_minute = 80}) -- 3 plants of 30

      assert.are.same({3, nil}, {plan.plants, plan.plants_beaconed})
    end)

    it("builds the plants without beacons for a request that has no speed with them", function()
      local plan = planner.plan_item_fluid_plants(request{boosted_speed = false})

      assert.are.same({7, nil}, {plan.plants, plan.plants_beaconed})
    end)

    it("does not change the most the plants make", function()
      local without = planner.max_item_fluid_plants_rate(request{boosted_speed = false})

      assert.are.equal(without, planner.max_item_fluid_plants_rate(request{}))
    end)
  end)
end)
