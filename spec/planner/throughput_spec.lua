-- spec/planner/throughput_spec.lua
-- How much belts and inserters move (scripts/planner/throughput.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local throughput = require("scripts.planner.throughput")

describe("planner", function()
  describe("a recipe the planner can handle", function()
    local function recipe(products, energy)
      return {energy = energy or 1, ingredients = {}, fluids = {}, products = products}
    end
    local function item(name) return {type = "item", name = name, amount = 1} end
    local function fluid(name) return {type = "fluid", name = name, amount = 50} end

    it("makes the product alone", function()
      assert.is_true(throughput.is_supported(recipe({item("plate")}), "plate"))
    end)

    it("makes an item and a fluid, whose pipe takes the fluid away: the recipe that empties a barrel", function()
      assert.is_true(throughput.is_supported(recipe({fluid("water"), item("barrel")}), "barrel"))
    end)

    it("makes no other item besides the product, which would clog the output of the machine", function()
      assert.is_false(throughput.is_supported(recipe({item("plate"), item("slag")}), "plate"))
    end)

    it("makes no other fluid besides a fluid product, nor an item", function()
      assert.is_false(throughput.is_supported(recipe({fluid("water"), fluid("steam")}), "water"))
      assert.is_false(throughput.is_supported(recipe({fluid("water"), item("barrel")}), "water"))
    end)

    it("makes no product that it is not asked for, and takes time", function()
      assert.is_false(throughput.is_supported(recipe({item("plate")}), "barrel"))
      assert.is_false(throughput.is_supported(recipe({item("plate")}, 0), "plate"))
    end)
  end)

  describe("what an output belt takes from the machines beside it", function()
    local lane = 3.75 -- machines' worth of product one lane takes
    local carried, needed = throughput.belt_carried, throughput.machines_for

    it("takes two full lanes from the paired winding belt at the most", function()
      assert.are.equal(7.5, throughput.belt_machines_worth(lane, "paired"))
    end)

    it("takes from an odd number of machines on the paired belt only what each lane has room for", function()
      assert.are.equal(6.75, carried(7, lane, "paired")) -- 4 machines on a lane that takes 3.75, 3 on the other
    end)

    it("takes all that an even number of machines on the paired belt make until its lanes are full", function()
      assert.are.same({6, 7.5}, {carried(6, lane, "paired"), carried(8, lane, "paired")})
    end)

    it("takes what machines make from a plain or a double belt up to its most", function()
      assert.are.same({3, 3.75, 7, 7.5}, {carried(3, lane, nil), carried(7, lane, nil), carried(7, lane, "double"), carried(9, lane, "double")})
    end)

    it("needs the fewest machines whose lanes carry the work", function()
      assert.are.same({3, 7}, {needed(2.5, lane, "paired"), needed(6.75, lane, "paired")})
    end)

    it("needs one machine more on the paired belt when a lane cannot take what the odd one makes", function()
      assert.are.equal(8, needed(7, lane, "paired"))
    end)

    it("needs as many machines as the work takes on a belt without pairs", function()
      assert.are.same({7, 4}, {needed(7, lane, "double"), needed(3.5, lane, nil)})
    end)

    it("takes the most machines on the paired belt when each lane has enough to fill it", function()
      assert.are.same({8, 10, 7.5}, {
        throughput.belt_most_machines(lane, "paired"), throughput.belt_most_machines(5, "paired"), throughput.belt_most_machines(lane, "double"),
      })
    end)

    it("takes four full lanes on the two belts of a split output at the most", function()
      assert.are.same({15, 15}, {throughput.belt_machines_worth(lane, "split"), carried(math.huge, lane, "split")})
    end)

    it("gives the two belts of a split output the pairs of machines in turn, the first pair and an odd last machine to the first", function()
      local split = throughput.split_machines
      assert.are.same({{4, 4}, {5, 4}, {4, 3}, {2, 1}}, {{split(8)}, {split(9)}, {split(7)}, {split(3)}})
    end)

    it("takes from the machines on the belts of a split output what each lane has room for", function()
      assert.are.same({13.5, 14.25, 15}, {carried(14, lane, "split"), carried(15, lane, "split"), carried(16, lane, "split")})
    end)

    it("needs more machines on a split output, up to the next number its four lanes share, when a lane cannot take its share", function()
      assert.are.same({14, 15, 16}, {needed(13.5, lane, "split"), needed(14, lane, "split"), needed(15, lane, "split")})
    end)

    it("takes for a next column that draws from two belts alike only twice what the belt with less carries", function()
      assert.are.same({12, 13.5, 15, 15}, {carried(14, lane, "transfer"), carried(15, lane, "transfer"), carried(16, lane, "transfer"), carried(math.huge, lane, "transfer")})
    end)

    it("needs enough machines for each of the two belts to carry half of what the next column takes", function()
      assert.are.same({15, 16}, {needed(12.5, lane, "transfer"), needed(14, lane, "transfer")})
    end)
  end)

  describe("what a recipe takes for what it makes", function()
    -- 5 sulfur and 1 iron plate and 100 water make 50 sulfuric acid.
    local acid = {
      energy = 1, ingredients = {{name = "sulfur", amount = 5}, {name = "iron-plate", amount = 1}}, fluids = {{name = "water", amount = 100}},
      products = {{name = "sulfuric-acid", amount = 50}},
    }

    it("gives how much of an item or a fluid goes into one of the product", function()
      assert.are.same({0.1, 2}, {planner.taken_per_product(acid, "sulfuric-acid", "sulfur"), planner.taken_per_product(acid, "sulfuric-acid", "water")})
    end)

    it("gives the most the recipe makes from what comes in of the ingredient that is shortest", function()
      -- 63 sulfur make 630 acid, 2,000 water 1,000
      assert.near(630, planner.most_from(acid, "sulfuric-acid", {sulfur = 63, water = 2000}), 1e-9)
    end)

    it("gives no limit when nothing is said to come in", function()
      assert.are.equal(math.huge, planner.most_from(acid, "sulfuric-acid", {}))
    end)
  end)

  describe("item_interval_ticks", function()
    it("gives the ticks a full lane takes to carry one more item past a point", function()
      local standard_belt_speed = 0.03125

      local ticks = planner.item_interval_ticks(standard_belt_speed)

      assert.near(8, ticks, 1e-9) -- 1 / (4 items a tile x 0.03125 tiles a tick)
    end)

    it("gives fewer ticks on a faster belt", function()
      local fast_belt_speed = 0.0625

      local ticks = planner.item_interval_ticks(fast_belt_speed)

      assert.near(4, ticks, 1e-9) -- 1 / (4 x 0.0625)
    end)
  end)

  describe("inserter_items_per_minute", function()
    local basic_rotation_speed, standard_belt_speed = 0.014, 0.03125

    it("turns an inserter's rotation speed into items per minute when a swing moves one item", function()
      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 1, standard_belt_speed)

      assert.near(50.4, per_minute, 1e-6) -- 0.014 swings a tick x 60 ticks x 60 seconds, one item a swing
    end)

    it("does not wait for the belt when a swing moves one item", function()
      local slow_belt_speed = 0.001

      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 1, slow_belt_speed)

      assert.near(50.4, per_minute, 1e-6) -- no second item to wait for
    end)

    it("waits at the belt for the second item when a swing moves two", function()
      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 2, standard_belt_speed)

      assert.near(90.647, per_minute, 1e-3) -- a swing is 1 / 0.014 = 71.43 ticks and the wait 8: 2 items in 79.43 ticks, 2 x 3600 / 79.43
    end)

    it("waits less on a faster belt", function()
      local fast_belt_speed = 0.0625

      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 2, fast_belt_speed)

      assert.near(95.455, per_minute, 1e-3) -- the wait is 4 ticks: 2 items in 75.43 ticks, 2 x 3600 / 75.43
    end)

    it("waits for each item after the first when a swing moves three", function()
      local per_minute = planner.inserter_items_per_minute(basic_rotation_speed, 3, standard_belt_speed)

      assert.near(123.529, per_minute, 1e-3) -- 3 items in 71.43 + 2 x 8 = 87.43 ticks, 3 x 3600 / 87.43
    end)

    it("refuses a swing that moves no item", function()
      local no_item = function() planner.inserter_items_per_minute(basic_rotation_speed, 0, standard_belt_speed) end

      assert.has_error(no_item, "planner: an inserter moves at least one item in a swing")
    end)
  end)

  describe("lane_items_per_minute", function()
    it("turns a belt's speed into items per minute for one lane", function()
      local standard_belt_speed = 0.03125

      local per_minute = planner.lane_items_per_minute(standard_belt_speed)

      assert.near(450, per_minute, 1e-6) -- 0.03125 x 4 items x 60 ticks x 60 seconds
    end)

    it("carries more per lane when the belt is faster", function()
      local double_belt_speed = 0.0625

      local per_minute = planner.lane_items_per_minute(double_belt_speed)

      assert.near(900, per_minute, 1e-6)
    end)
  end)

  describe("inserter_ticks_for", function()
    -- an inserter of 0.014 turns a tick takes 71.43 ticks for a turn there and back; the basic belt's items are 8 ticks apart
    it("takes a turn for each item when the hand holds one", function()
      assert.near(6 / 0.014, planner.inserter_ticks_for(0.014, 1, 0.03125, {5, 1}), 1e-6)
    end)

    it("takes a turn and a wait for each item after the first in a hand of two, and a turn for the item that is left", function()
      -- 5 items: two swings of two (71.43 + 8 each) and one of one (71.43); 1 item: one swing of one (71.43)
      local expected = 2 * (1 / 0.014 + 8) + 1 / 0.014 + 1 / 0.014

      assert.near(expected, planner.inserter_ticks_for(0.014, 2, 0.03125, {5, 1}), 1e-6)
    end)

    it("takes the swings of one item with a hand that holds more of it than there is as one swing of what there is", function()
      assert.near(1 / 0.014 + 2 * 8, planner.inserter_ticks_for(0.014, 5, 0.03125, {3}), 1e-6)
    end)

    it("takes full swings only for an amount that the hand divides exactly: 4 items in hands of two", function()
      assert.near(2 * (1 / 0.014 + 8), planner.inserter_ticks_for(0.014, 2, 0.03125, {4}), 1e-6)
    end)

    it("takes nothing for nothing", function()
      assert.are.equal(0, planner.inserter_ticks_for(0.014, 2, 0.03125, {}))
    end)
  end)
end)
