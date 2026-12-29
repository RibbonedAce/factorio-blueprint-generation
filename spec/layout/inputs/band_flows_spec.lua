-- spec/layout/inputs/band_flows_spec.lua
-- What each belt of the top band carries on its busiest lane (scripts/layout/inputs/band_flows.lua), against numbers worked by hand: the band's belts that the player
-- brings in carry one item on both lanes, a trunk with two items carries one on each lane, and after a splitter a belt carries what the leaves beyond it
-- take.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local band_flows = require("scripts.layout.inputs.band_flows")

-- A leaf that takes ore and fuel.
local function furnace_leaf(ore, ore_per_minute, coal_per_minute)
  return {feed = {items = {{name = ore, amount = ore_per_minute}, {name = "coal", amount = coal_per_minute}}}}
end

-- A leaf that takes one item on both lanes.
local function one_item_leaf(item, per_minute)
  return {feed = {items = {{name = item, amount = per_minute}}}}
end

describe("band_flows", function()
  describe("a belt with one item", function()
    it("carries half of it on each lane", function()
      assert.are.equal(450, band_flows.on_both_lanes(900))
    end)

    it("is a belt that takes one item on both lanes, whose busiest lane has half", function()
      assert.are.equal(54, band_flows.leaf(one_item_leaf("iron-ore", 108)))
    end)
  end)

  describe("a belt with two items", function()
    it("has one on each lane, so the busiest lane carries the larger of the two", function()
      assert.are.equal(108, band_flows.leaf(furnace_leaf("iron-ore", 108, 3.9)))
    end)
  end)

  describe("the segments of a bus", function()
    -- Three feeders of 100, 60 and 40 a minute, in the rows 3, 5 and 7 (given out of order, to show that the rows decide): the belt before the first
    -- splitter carries all 200 (100 on a lane), after it the two that are left (50), and the end of the bus only the last feeder (20).
    local bus = {feeders = {{row = 7, flow = 40}, {row = 3, flow = 100}, {row = 5, flow = 60}}}

    it("carries less after each splitter, by what the feeders that are left take", function()
      assert.are.same({100, 50, 20}, band_flows.bus(bus))
    end)

    it("gives a feeder one item on both lanes", function()
      assert.are.equal(50, band_flows.feeder({flow = 100}))
    end)
  end)

  describe("the segments of a trunk", function()
    it("carries what the leaf and those after it take, on the lane of the item that takes the most, when it has two items", function()
      local trunk = {items = {"iron-ore", "coal"}, leaves = {furnace_leaf("iron-ore", 100, 5), furnace_leaf("iron-ore", 80, 4), furnace_leaf("iron-ore", 50, 2.5)}}

      assert.are.same({230, 130, 50}, band_flows.trunk(trunk))
    end)

    it("carries half of what the leaf and those after it take, when it has one item on both lanes", function()
      local trunk = {items = {"iron-ore"}, leaves = {one_item_leaf("iron-ore", 100), one_item_leaf("iron-ore", 80)}}

      assert.are.same({90, 40}, band_flows.trunk(trunk))
    end)
  end)
end)
