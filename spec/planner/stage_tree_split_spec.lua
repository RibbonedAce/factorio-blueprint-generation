-- spec/planner/stage_tree_split_spec.lua
-- The root stage puts its product on two belts when the rate asks more than one belt takes and its limits allow it
-- (scripts/planner/stage_tree.lua, scripts/split_belts.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  describe("a root stage whose product may leave on two belts", function()
    -- Cables from a belt of copper plates. An assembler (speed 0.5, 0.5 s) makes 120 cables a minute from 60 plates, and one inserter
    -- moves 70 items, so each machine has two output inserters and its belt winds: 3.75 machines fill a lane of 450, the two lanes of
    -- one belt take 900 cables, and two belts 1800 from 900 plates.
    local recipe = {energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}

    local function cables(rate, split)
      local limits = {items_per_minute = 70, max_input = 2, max_output = 2, machine_size = 3, split_output = split}
      local root = {stage = {product = "copper-cable", recipe = recipe, machine_speed = 0.5, inserters = limits}, suppliers = {}}
      return {rate_per_minute = rate, lane_items_per_minute = 450, root = root}
    end

    it("makes two lanes' worth at the most without that", function()
      assert.near(900, planner.max_tree_rate(cables(1)), 1e-6)
    end)

    it("makes four lanes' worth with it", function()
      assert.near(1800, planner.max_tree_rate(cables(1, true)), 1e-6)
    end)

    it("plans a rate that one belt takes as it was", function()
      local plain, allowed = planner.plan_tree(cables(900)).plan, planner.plan_tree(cables(900, true)).plan

      assert.is_nil(allowed.split)
      assert.are.same(plain, allowed)
    end)

    it("splits the product above that, with as many machines as four lanes take it from", function()
      local plan = planner.plan_tree(cables(901, true)).plan

      assert.are.same({true, 8}, {plan.split, plan.machines})
    end)
  end)
end)
