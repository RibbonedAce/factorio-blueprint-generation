-- spec/planner/stage_tree/no_output_spec.lua
-- A stage whose machines hand nothing out (`bpgen.InserterLimits.max_output` of 0: the rocket silo, which keeps the rocket parts it makes and no
-- inserter can take them) has no output inserters, runs as fast as its input side feeds it and has no output belt whose lane could limit it
-- (scripts/planner/belts/inserter_flow.lua and scripts/planner/belts/belt_lanes.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  describe("a stage whose machines hand nothing out", function()
    -- A machine at speed 1 crafts in 3 s from a plate and a gear (20 crafts a minute, 20 of each), and each craft makes two widgets: 40 a minute.
    -- A lane carries 450 a minute: 22.5 machines' worth of what they take, 11.25 of what they make.
    local recipe = {energy = 3, ingredients = {amount_of(1, "iron-plate"), amount_of(1, "iron-gear-wheel")}, products = {amount_of(2, "widget")}}

    local function request(rate, limits)
      local stage = {product = "widget", recipe = recipe, machine_speed = 1, inserters = builders.merged({items_per_minute = 50, max_input = 3, max_output = 2}, limits)}
      return {rate_per_minute = rate, lane_items_per_minute = 450, root = {stage = stage, suppliers = {}}}
    end

    it("has no output inserters, however much the machines make", function()
      local plan = planner.plan_tree(request(100, {max_output = 0})).plan

      assert.are.same({3, 0}, {plan.machines, plan.output_inserters})
    end)

    it("has the output inserters it needs when it has an output side", function()
      local plan = planner.plan_tree(request(100, {max_output = 2})).plan

      assert.are.same({3, 1}, {plan.machines, plan.output_inserters})
    end)

    it("runs its machines at full speed, which an output side too slow for what they make would not allow", function()
      local slow_output = {items_per_minute = 20, max_output = 1}
      local with_output = planner.plan_tree(request(40, slow_output)).plan
      local without = planner.plan_tree(request(40, {items_per_minute = 20, max_output = 0})).plan

      assert.are.same({2, 1}, {with_output.machines, without.machines}) -- 20 widgets a minute from one inserter, against 40 from the machine
    end)

    it("is not limited by the lane of an output belt: the lanes that carry what it takes set the most", function()
      local with_output = planner.max_tree_rate(request(1, {max_output = 2}))
      local without = planner.max_tree_rate(request(1, {max_output = 0}))

      assert.are.same({450, 900}, {with_output, without}) -- 11.25 machines of 40, and 22.5 machines of 40
    end)
  end)
end)
