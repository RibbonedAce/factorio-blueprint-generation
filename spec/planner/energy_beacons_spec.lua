-- spec/planner/energy_beacons_spec.lua
-- Beacons that are for the energy (`bpgen.StageRequest.energy_beacon`): they hold efficiency modules, which give no speed, so a column that has them keeps the
-- machines it needs without them. They are built under the rules of the beacons for speed otherwise: not for a column of three machines or fewer, not
-- where the machines do not fit with them in the length of the pipes, and with a beacon between one pair of the Kovarex process and the next only
-- (scripts/planner/beacons.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner, with beacons that are for the energy", function()
  describe("a column of machines on belts", function()
    -- An assembler crafts 2 plates into 1 gear in 0.5 s: 60 gears a minute at speed 0.5, with a beacon of efficiency modules as without.
    local gear_recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

    local function planned(rate, changes)
      local stage = builders.merged({product = "iron-gear-wheel", recipe = gear_recipe, machine_speed = 0.5, boosted_speed = 0.5, energy_beacon = true}, changes)
      return planner.plan_tree({rate_per_minute = rate, lane_items_per_minute = 1000, root = {stage = stage, suppliers = {}}}).plan
    end

    it("builds a column that needs more than three machines with beacons and the machines it needs without them", function()
      local plan = planned(200)

      assert.are.same({4, true}, {plan.machines, plan.beaconed})
    end)

    it("makes what the machines make without beacons: a beacon of efficiency modules adds no speed", function()
      local plan = planned(200)

      assert.near(4 * 60, plan.output_per_minute, 1e-9)
    end)

    it("leaves a column that needs three machines or fewer without beacons", function()
      local plan = planned(180)

      assert.are.same({3, nil}, {plan.machines, plan.beaconed})
    end)

    it("builds no beacons when they are not for the energy, since they would take no fewer machines", function()
      local plan = planned(200, {energy_beacon = false})

      assert.are.same({4, nil}, {plan.machines, plan.beaconed})
    end)
  end)

  describe("a row of machines that make a fluid", function()
    -- A machine of speed 1 makes 540 of the gas a minute.
    local recipe = {energy = 5, ingredients = {}, fluids = {{name = "crude", amount = 100}}, products = {builders.fluid_of(45, "gas")}}

    local function request(changes)
      return builders.merged({
        product = "gas", recipe = recipe, machine_speed = 1, rate_per_minute = 5000, machines_that_fit = 64, boosted_speed = 1, beaconed_that_fit = 49,
        energy_beacon = true,
      }, changes)
    end

    it("keeps the 10 machines 5,000 a minute take, with beacons", function()
      local plan = planner.plan_fluid_row(request{})

      assert.are.same({10, 5400, true}, {plan.machines, plan.output_per_minute, plan.beaconed})
    end)

    it("builds no beacons for a column of three machines or fewer", function()
      local plan = planner.plan_fluid_row(request{rate_per_minute = 1500})

      assert.are.same({3, nil}, {plan.machines, plan.beaconed})
    end)

    it("builds no beacons when the machines do not stand in the length of the pipes with them", function()
      local plan = planner.plan_fluid_row(request{beaconed_that_fit = 9})

      assert.are.same({10, nil}, {plan.machines, plan.beaconed})
    end)

    it("builds beacons when the machines just stand in the length with them", function()
      local plan = planner.plan_fluid_row(request{beaconed_that_fit = 10})

      assert.are.same({10, true}, {plan.machines, plan.beaconed})
    end)
  end)

  describe("plants of an item from a fluid that a row makes", function()
    -- 20 gas make 1 solid fuel in 2 s: a machine of speed 1 makes 30 a minute. The gas comes from machines that make 540 a minute, 27 fuel a minute from each.
    local fuel = {energy = 2, ingredients = {}, fluids = {{name = "gas", amount = 20}}, products = {amount_of(1, "fuel")}}
    local gas_maker = {energy = 5, ingredients = {}, fluids = {{name = "crude", amount = 100}}, products = {builders.fluid_of(45, "gas")}}

    local function request(changes)
      return builders.merged({
        product = "fuel", recipe = fuel, machine_speed = 1, maker_recipe = gas_maker, maker_speed = 1, rate_per_minute = 300,
        makers_that_fit = 64, plants_that_fit = 106, lane_items_per_minute = 450, inserter_items_per_minute = 90,
        boosted_speed = 1, beaconed_that_fit = 49, maker_boosted_speed = 1, makers_beaconed_that_fit = 49, energy_beacon = true, maker_energy_beacon = true,
      }, changes)
    end

    it("keeps the 10 plants and 12 makers 300 a minute take, both with beacons", function()
      local plan = planner.plan_fluid_plant(request{})

      assert.are.same({10, 12, true, true}, {plan.plants, plan.makers, plan.plants_beaconed, plan.makers_beaconed})
    end)

    it("builds beacons for the makers only when only they are for the energy", function()
      local plan = planner.plan_fluid_plant(request{energy_beacon = false})

      assert.are.same({10, 12, nil, true}, {plan.plants, plan.makers, plan.plants_beaconed, plan.makers_beaconed})
    end)

    it("builds beacons for the plants only when only they are for the energy", function()
      local plan = planner.plan_fluid_plant(request{maker_energy_beacon = false})

      assert.are.same({10, 12, true, nil}, {plan.plants, plan.makers, plan.plants_beaconed, plan.makers_beaconed})
    end)
  end)

  describe("a column of centrifuges", function()
    -- Uranium processing: a machine at speed 1 makes 0.035 of uranium-235 a minute and 4.965 of uranium-238, and takes 50 ore.
    local function uranium()
      return {
        name = "uranium-processing", energy = 12, ingredients = {{name = "uranium-ore", amount = 10}}, fluids = {},
        products = {{name = "uranium-235", amount = 0.007, type = "item"}, {name = "uranium-238", amount = 0.993, type = "item"}},
      }
    end
    local function kovarex_recipe()
      return {
        name = "kovarex-enrichment-process", energy = 60, fluids = {},
        ingredients = {{name = "uranium-235", amount = 40}, {name = "uranium-238", amount = 5}},
        products = {{name = "uranium-235", amount = 41, type = "item"}, {name = "uranium-238", amount = 2, type = "item"}},
      }
    end

    local function request(changes)
      return builders.merged({
        recipe = uranium(), product = "uranium-235", machine_speed = 1, boosted_speed = 1, rate_per_minute = 0.21, lane_items_per_minute = 450,
        inserters = {plain = 50.4, fast = 138, bulk = 288}, filtering = {plain = 50.4, fast = 138, bulk = 288}, unload_items_per_minute = 50,
        energy_beacon = true,
      }, changes)
    end

    -- With pairs that make more of the uranium-235 from the uranium-238, as the specs of the beacons for speed have them.
    local function with_pairs(changes, enrichment)
      return request(builders.merged({
        rate_per_minute = 10,
        enrichment = builders.merged({recipe = kovarex_recipe(), machine_speed = 1, boosted_speed = 1, energy_beacon = true}, enrichment),
      }, changes))
    end

    it("keeps the ore machines 0.21 a minute takes, 6, with beacons", function()
      local plan = planner.plan_centrifuges(request{})

      assert.are.same({6, true}, {plan.machines, plan.beaconed})
    end)

    it("builds no beacons for the ore machines when they are not for the energy", function()
      local plan = planner.plan_centrifuges(request{energy_beacon = false})

      assert.are.same({6, nil}, {plan.machines, plan.beaconed})
    end)

    it("keeps the ore machines and the pairs, with beacons between the pairs, when both are for the energy", function()
      local plan = planner.plan_centrifuges(with_pairs())

      assert.are.same({6, 5, true, true}, {plan.machines, plan.pairs, plan.beaconed, plan.pairs_beaconed})
    end)

    it("builds beacons for the pairs only when only the pairs are for the energy", function()
      local plan = planner.plan_centrifuges(with_pairs({energy_beacon = false}))

      assert.are.same({6, 5, nil, true}, {plan.machines, plan.pairs, plan.beaconed, plan.pairs_beaconed})
    end)

    it("builds no beacons between pairs when there are two, which have none that both beacons reach", function()
      local plan = planner.plan_centrifuges(with_pairs({rate_per_minute = 4}))

      assert.are.same({3, 2, nil, nil}, {plan.machines, plan.pairs, plan.beaconed, plan.pairs_beaconed})
    end)
  end)
end)
