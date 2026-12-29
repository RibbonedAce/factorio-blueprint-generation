-- spec/planner/fluids/fluid_blocks_modules_spec.lua
-- The speed modules and the inserters of the rows and plants of the recipes with fluids (scripts/planner/fluids/fluid_blocks.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

describe("planner", function()
  -- 100 crude make 45 gas in 5 s (540 a minute at speed 1); 20 gas make 1 fuel in 2 s (30 a minute at speed 1). With one
  -- slot and a speed module that adds a fifth, a machine of speed 1 has the speeds 1 (without) and 1.2 (with).
  local gas_maker = {energy = 5, ingredients = {}, fluids = {{name = "crude", amount = 100}}, products = {builders.fluid_of(45, "gas")}}
  local fuel = {energy = 2, ingredients = {}, fluids = {{name = "gas", amount = 20}}, products = {builders.amount_of(1, "fuel")}}

  describe("a row of machines that take speed modules", function()
    local function chosen(rate)
      local plan = planner.plan_fluid_row({
        product = "gas", recipe = gas_maker, machine_speed = 1.2, slower_speeds = {1}, rate_per_minute = rate, machines_that_fit = 64,
      })
      return {plan.machines, plan.speed_modules, plan.output_per_minute}
    end

    it("gives a lone machine no speed module when it needs none", function()
      assert.are.same({1, 0, 540}, chosen(500))
    end)

    it("gives a lone machine its speed modules when it needs them", function()
      local machines, speed_modules = table.unpack(chosen(600))

      assert.are.same({1}, {machines, speed_modules})
    end)

    it("gives several machines every speed module", function()
      local machines, speed_modules = table.unpack(chosen(700))

      assert.are.same({2}, {machines, speed_modules})
    end)
  end)

  describe("plants that take speed modules, with the machines that make their fluid", function()
    local function plant_plan(rate, changes)
      return planner.plan_fluid_plant(builders.merged({
        product = "fuel", recipe = fuel, machine_speed = 1.2, slower_speeds = {1}, maker_recipe = gas_maker, maker_speed = 1.2,
        maker_slower_speeds = {1}, rate_per_minute = rate, makers_that_fit = 64, plants_that_fit = 106,
        lane_items_per_minute = 450, inserter_items_per_minute = 90,
      }, changes))
    end

    it("gives a lone plant as few speed modules as meet the rate", function()
      assert.are.same({0, 30}, {plant_plan(25).speed_modules, plant_plan(25).per_plant})
    end)

    it("gives a lone plant its speed modules when it needs them", function()
      assert.is_nil(plant_plan(33).speed_modules)
    end)

    it("gives a lone maker as few speed modules as feed the rate", function()
      assert.are.equal(0, plant_plan(25).maker_speed_modules)
    end)

    it("gives a lone maker its speed modules when it needs them", function()
      local plan = plant_plan(30) -- 600 gas a minute, more than a maker without speed modules makes

      assert.are.same({1}, {plan.makers, plan.maker_speed_modules})
    end)

    it("keeps plain inserters when no faster ones are given", function()
      local plan = plant_plan(80, {machine_speed = 3, slower_speeds = false, inserter_items_per_minute = 50, output_inserters_max = 2})

      assert.are.same({2, "plain"}, {plan.output_inserters, plan.output_tier})
    end)

    it("takes a faster inserter for a plant that outpaces a plain one", function()
      local plan = plant_plan(80, {
        machine_speed = 3, slower_speeds = false, inserter_items_per_minute = 50, output_inserters_max = 2,
        faster_inserters = {fast = 144},
      })

      assert.are.same({1, "fast"}, {plan.output_inserters, plan.output_tier})
    end)

    it("takes a faster inserter for the item a plant takes", function()
      -- 1 coal and 20 gas make 2 plastic in 1 s: at speed 3 a plant eats 180 coal a minute
      local plastic = {energy = 1, ingredients = {builders.amount_of(1, "coal")}, fluids = {{name = "gas", amount = 20}}, products = {builders.amount_of(2, "plastic")}}
      local plan = plant_plan(200, {
        product = "plastic", recipe = plastic, machine_speed = 3, slower_speeds = false, inserter_items_per_minute = 50,
        input_inserter_items_per_minute = 50, item_belt_items_per_minute = 900, output_inserters_max = 2,
        faster_inserters = {fast = 144},
      })

      assert.are.same({"fast", 288}, {plan.input_tier, plan.per_plant})
    end)
  end)
end)
