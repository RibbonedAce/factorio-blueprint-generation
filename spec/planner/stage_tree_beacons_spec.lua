-- spec/planner/stage_tree_beacons_spec.lua
-- The stages of a tree on belts whose machines a beacon may reach: a column of more than three machines is built with a beacon between the two machines
-- of each pair when that takes fewer, and the last machine of an odd number, which has no beacon, is counted at its plain speed
-- (scripts/planner/beacons.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  describe("plan_tree, for stages whose machines a beacon may reach", function()
    -- An assembler crafts 2 plates into 1 gear in 0.5 s: 120 gears a minute at speed 1. These machines run at speed 0.5, 60 gears a minute, and
    -- at speed 1, 120 a minute, when a beacon reaches them. A lane carries 1000 items a minute, more than any rate of the specs asks.
    local gear_recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

    local function gears(rate, changes)
      local stage = builders.merged({product = "iron-gear-wheel", recipe = gear_recipe, machine_speed = 0.5, boosted_speed = 1}, changes)
      return {rate_per_minute = rate, lane_items_per_minute = 1000, root = {stage = stage, suppliers = {}}}
    end

    local function planned(rate, changes)
      return planner.plan_tree(gears(rate, changes)).plan
    end

    it("builds a column that needs more than three machines with beacons when they take fewer machines", function()
      local plan = planned(200) -- four machines without beacons

      assert.are.same({2, true}, {plan.machines, plan.beaconed})
    end)

    it("counts the work of a column with beacons in machines at their boosted speed", function()
      local plan = planned(200)

      assert.near(200 / 120, plan.load, 1e-9) -- 120 gears a minute from a machine a beacon reaches
    end)

    it("shows what the machines of a column with beacons make", function()
      local plan = planned(200)

      assert.near(240, plan.output_per_minute, 1e-9) -- two machines at 120 a minute
    end)

    it("leaves a column that needs three machines or fewer as it is", function()
      local plan = planned(180) -- three machines at 60 a minute

      assert.are.same({3, nil}, {plan.machines, plan.beaconed})
    end)

    it("leaves the machines of a stage with no boosted speed as they are", function()
      local plan = planned(200, {boosted_speed = false})

      assert.are.same({4, nil}, {plan.machines, plan.beaconed})
    end)

    it("builds no beacons that take no fewer machines", function()
      local plan = planned(200, {boosted_speed = 0.55}) -- 66 a minute: 3.03 machines' worth, so four machines all the same

      assert.are.same({4, nil}, {plan.machines, plan.beaconed})
    end)

    it("counts the last machine of an odd number at its plain speed, which a beacon does not reach", function()
      local plan = planned(300) -- 2.5 machines' worth at the boosted speed: two of them, and a third that makes half as much

      assert.are.same({3, true}, {plan.machines, plan.beaconed})
    end)

    it("shows what the last machine of an odd number, at its plain speed, makes", function()
      local plan = planned(300)

      assert.near(300, plan.output_per_minute, 1e-9) -- 2 x 120 and 60
    end)

    it("takes one more machine when the last of an odd number, at its plain speed, does not make enough", function()
      local plan = planned(310) -- 2.58 machines' worth: the third machine would make half

      assert.are.same({4, true}, {plan.machines, plan.beaconed})
    end)

    it("builds a column whose machines take a fluid with beacons too: the pipes run past the rows of a beacon", function()
      local plan = planned(200, {fluid = true})

      assert.are.same({2, true}, {plan.machines, plan.beaconed})
    end)

    it("gives the most a blueprint makes whether the machines can have beacons or not", function()
      local with = planner.max_tree_rate(gears(1))
      local without = planner.max_tree_rate(gears(1, {boosted_speed = false}))

      assert.are.equal(without, with)
    end)

    it("asks the stages that feed it for what the rate takes, beacons or not", function()
      local plate_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
      local plates = {stage = {product = "iron-plate", recipe = plate_recipe, machine_speed = 1, fuel = "coal"}, suppliers = {}}
      local request = gears(200)
      request.root.suppliers = {plates}
      local without = gears(200, {boosted_speed = false})
      without.root.suppliers = {plates}

      local with_beacons = planner.plan_tree(request).suppliers[1].plan.machines
      local without_beacons = planner.plan_tree(without).suppliers[1].plan.machines

      assert.are.equal(without_beacons, with_beacons) -- 400 plates a minute, 18.75 from a furnace
    end)
  end)
end)
