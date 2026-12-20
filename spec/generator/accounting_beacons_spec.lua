-- spec/generator/accounting_beacons_spec.lua
-- The beacons a step lists among its machines for the blueprint's description (scripts/generator/accounting.lua): one for each pair of machines, or,
-- when the product of the step leaves on two belts, one between one pair of machines and the next.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local accounting = require("scripts.generator.accounting")

describe("generator", function()
  describe("the beacons of a step in the description", function()
    local function summary_of(machines, split)
      local planned = {stage = {machine = "assembling-machine-3", beacon = {name = "beacon"}}, plan = {machines = machines, beaconed = true, split = split}, suppliers = {}}
      return accounting.stage_summaries(planned)
    end

    it("lists one beacon for each pair of machines", function()
      assert.are.same({{machines = 7, machine = "assembling-machine-3"}, {machines = 3, machine = "beacon"}}, summary_of(7))
    end)

    it("lists none for a step that has no beacons", function()
      local planned = {stage = {machine = "assembling-machine-3"}, plan = {machines = 7}, suppliers = {}}

      assert.are.same({{machines = 7, machine = "assembling-machine-3"}}, accounting.stage_summaries(planned))
    end)

    it("lists one between one pair of machines and the next for a step whose product leaves on two belts", function()
      assert.are.same({{machines = 8, machine = "assembling-machine-3"}, {machines = 3, machine = "beacon"}}, summary_of(8, true))
      assert.are.same({{machines = 7, machine = "assembling-machine-3"}, {machines = 3, machine = "beacon"}}, summary_of(7, true))
    end)
  end)
end)
