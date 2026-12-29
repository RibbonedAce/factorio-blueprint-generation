-- spec/planner/stage_tree/beacons_layouts_spec.lua
-- The stages that take beacons whichever way the layout draws their belts: woven input belts, a second input belt (a stage built wide), two belts of input
-- from the column before, and two belts of output, whose beacons stand between one pair of machines and the next (scripts/planner/beacons.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local belt_lanes = require("scripts.planner.belts.belt_lanes")
local beacons = require("scripts.planner.beacons")
local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  describe("which machines a beacon reaches", function()
    it("leaves the last machine of an odd number out of a column with a beacon between the two machines of each pair", function()
      local unreached = {}
      for machines = 1, 6 do
        unreached[machines] = belt_lanes.unreached(machines, false)
      end

      assert.are.same({1, 0, 1, 0, 1, 0}, unreached)
    end)

    it("leaves the first machine and the last of an even number out of a column of two belts of output, whose beacons stand between the pairs", function()
      local unreached = {}
      for machines = 1, 8 do
        unreached[machines] = belt_lanes.unreached(machines, true)
      end

      assert.are.same({1, 2, 1, 2, 1, 2, 1, 2}, unreached)
    end)

    it("counts the beacons of such a column: one between each pair of pairs", function()
      local counts = {}
      for machines = 1, 8 do
        counts[machines] = beacons.count(machines, true)
      end

      assert.are.same({0, 0, 1, 1, 2, 2, 3, 3}, counts)
    end)

    it("counts the beacons of the other columns: one for each pair of machines", function()
      local counts = {}
      for machines = 1, 8 do
        counts[machines] = beacons.count(machines, false)
      end

      assert.are.same({0, 1, 1, 2, 2, 3, 3, 4}, counts)
    end)
  end)

  describe("plan_tree, for the stages whose belts are woven, or built wide, or take two belts, or put their product on two", function()
    -- Circuits from plates and cables (as in spec/planner/belts/double_lanes_spec.lua), slowly: an assembler (speed 0.5, 2 s) crafts 15 times a minute, and
    -- eats 15 plates and 45 cables a minute at full speed. A plain inserter moves 50.4 items a minute; a machine of 3 x 3 has 3 slots for the
    -- inserters of woven belts. A beacon makes its speed 1.25: 37.5 crafts a minute, 37.5 plates and 112.5 cables, which two inserters on the cables
    -- (100.8) and one on the plates serve to nine tenths.
    local iron_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
    local copper_recipe = {energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}}
    local cable_recipe = {energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}
    local circuit_recipe = {
      energy = 2, ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")}, products = {amount_of(1, "electronic-circuit")},
    }
    local WOVEN = {items_per_minute = 50.4, max_input = 2, max_woven_input = 3, most_belts = 2, max_output = 2, machine_size = 3}

    local function tree_of(product, recipe, machine_speed, suppliers, limits, fuel, boosted_speed)
      return {stage = {product = product, recipe = recipe, machine_speed = machine_speed, inserters = limits, fuel = fuel, boosted_speed = boosted_speed}, suppliers = suppliers}
    end

    -- A lane carries 120 items a minute, 2.7 machines' worth of cables: the cables need both lanes of belt a, with the plates on belt b.
    local function circuits(rate, boosted_speed)
      local copper = tree_of("copper-plate", copper_recipe, 1, {}, nil, "coal")
      local cables = tree_of("copper-cable", cable_recipe, 0.5, {copper}, WOVEN)
      local root = tree_of("electronic-circuit", circuit_recipe, 0.5, {tree_of("iron-plate", iron_recipe, 1, {}, nil, "coal"), cables}, WOVEN, nil, boosted_speed)
      return {rate_per_minute = rate, lane_items_per_minute = 120, root = root}
    end

    it("builds a stage whose belts are woven with beacons when they take fewer machines", function()
      local plain = planner.plan_tree(circuits(60)).plan
      local boosted = planner.plan_tree(circuits(60, 1.25)).plan

      assert.are.same({4, nil}, {plain.machines, plain.beaconed})
      assert.are.same({2, true}, {boosted.machines, boosted.beaconed})
    end)

    it("keeps the inserters on each of its woven belts", function()
      local boosted = planner.plan_tree(circuits(60, 1.25)).plan

      assert.are.same({a = 2, b = 1}, boosted.belt_inserters)
    end)

    -- Steel from plates that 3 x 3 furnaces (speed 2) smelt from ore, built wide (as in spec/planner/stage_tree/split_spec.lua), at 360 steel a
    -- minute, which asks for a second belt of ore, two belts of plates and two belts into the steel furnaces. A beacon makes their speed 4.6.
    local plate_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
    local steel_recipe = {energy = 16, ingredients = {amount_of(5, "iron-plate")}, products = {amount_of(1, "steel-plate")}}

    local function steel(rate, boosted_speed)
      local limits = {items_per_minute = 50.4, max_input = 2, max_output = 2, machine_size = 3, split_output = true}
      local plates = {stage = {product = "iron-plate", recipe = plate_recipe, machine_speed = 2, boosted_speed = boosted_speed, inserters = limits, wide = true}, suppliers = {}}
      local root = {stage = {product = "steel-plate", recipe = steel_recipe, machine_speed = 2, boosted_speed = boosted_speed, inserters = limits, wide = true}, suppliers = {plates}}
      return {rate_per_minute = rate, lane_items_per_minute = 450, root = root}
    end

    it("builds a column of plates that take two belts of ore and put the plates on two belts with beacons too, between the pairs of machines", function()
      local plain = planner.plan_tree(steel(360)).suppliers[1].plan
      local boosted = planner.plan_tree(steel(360, 4.6)).suppliers[1].plan

      assert.are.same({true, true, true}, {boosted.beaconed, boosted.split, boosted.machines < plain.machines})
    end)

    it("builds a column that takes the plates on two belts with beacons too", function()
      local plain = planner.plan_tree(steel(360)).plan
      local boosted = planner.plan_tree(steel(360, 4.6)).plan

      assert.are.same({true, true, true}, {boosted.beaconed, boosted.two_in, boosted.machines < plain.machines})
    end)

    it("makes what a blueprint makes whether the machines can have beacons or not", function()
      assert.are.equal(planner.max_tree_rate(steel(1)), planner.max_tree_rate(steel(1, 4.6)))
    end)
  end)
end)
