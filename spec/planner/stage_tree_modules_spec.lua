-- spec/planner/stage_tree_modules_spec.lua
-- The speed modules a stage of a tree on belts takes: a lone machine as few as it needs (scripts/planner/stage_tree.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  describe("plan_tree, for stages whose machines take speed modules", function()
    -- An assembler crafts 2 plates into 1 gear in 0.5 s: 120 gears a minute at speed 1. With two slots and speed modules
    -- that add a fifth each, its speeds are 0.5 (none), 0.6 (one) and 0.7 (both): 60, 72 and 84 gears a minute.
    local gear_recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
    local plate_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}

    local function gears(rate, changes)
      local stage = builders.merged({
        product = "iron-gear-wheel", recipe = gear_recipe, machine_speed = 0.7, slower_speeds = {0.5, 0.6},
      }, changes)
      local plates = {stage = {product = "iron-plate", recipe = plate_recipe, machine_speed = 1, fuel = "coal"}, suppliers = {}}
      return {rate_per_minute = rate, lane_items_per_minute = 450, root = {stage = stage, suppliers = {plates}}}
    end

    local function chosen(rate, changes)
      local plan = planner.plan_tree(gears(rate, changes)).plan
      return {plan.machines, plan.speed_modules}
    end

    it("gives a lone machine no speed module when it needs none", function()
      assert.are.same({1, 0}, chosen(60))
    end)

    it("gives a lone machine as few speed modules as meet the rate", function()
      assert.are.same({1, 1}, chosen(70))
    end)

    it("gives a lone machine every speed module when it needs them all", function()
      assert.are.same({1}, chosen(80))
    end)

    it("gives several machines every speed module", function()
      assert.are.same({2}, chosen(100))
    end)

    it("shows a lone machine making what it makes with the speed modules it has", function()
      assert.near(72, planner.plan_tree(gears(70)).plan.output_per_minute, 1e-9)
    end)

    it("asks the stages that feed it for what the rate takes", function()
      local plans = planner.plan_tree(gears(60))

      assert.are.equal(7, plans.suppliers[1].plan.machines) -- 120 plates a minute, 18.75 from a furnace
    end)

    it("counts what the inserters let a machine do", function()
      -- two plain inserters bring 100 of the 120 plates a machine without speed modules eats: it makes 50 gears
      local inserters = {items_per_minute = 50, max_input = 2, max_output = 2}

      assert.are.same({2}, chosen(55, {inserters = inserters}))
    end)

    it("gives the most a blueprint makes with every speed module", function()
      local full = gears(1, {slower_speeds = false})

      assert.are.equal(planner.max_tree_rate(full), planner.max_tree_rate(gears(1)))
    end)
  end)
end)
