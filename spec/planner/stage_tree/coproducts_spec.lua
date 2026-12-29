-- spec/planner/stage_tree/coproducts_spec.lua
-- `planner.plan_tree` and `planner.max_tree_rate` for a stage that takes two of its ingredients from one block made apart (a column of centrifuges makes
-- the uranium-235 and the uranium-238 of a fuel cell): the block is asked for the one item, as much as makes enough of the other as well, and both
-- ride one belt, one on each lane (scripts/planner/stage_tree.lua, scripts/planner/belts/belt_lanes.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  describe("plan_tree, for a stage that takes two of its ingredients from one block", function()
    -- A cell takes 10 plates, 1 of a rare item and 19 of a common one for 10 cells in 10 seconds: a machine of speed 0.75 crafts 4.5 times a minute, so
    -- it eats 45 plates, 4.5 of the rare item and 85.5 of the common one, and makes 45 cells.
    local cell_recipe = {
      energy = 10, ingredients = {amount_of(10, "iron-plate"), amount_of(1, "rare"), amount_of(19, "common")}, products = {amount_of(10, "cell")},
    }
    local plate_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
    local split_recipe = {energy = 12, ingredients = {amount_of(10, "ore")}, products = {amount_of(0.007, "rare"), amount_of(0.993, "common")}}

    local function plates()
      return {stage = {product = "iron-plate", recipe = plate_recipe, machine_speed = 1, fuel = "coal"}, suppliers = {}}
    end

    -- The block makes `most` of the rare item a minute at the most, and `per_product` of the item it names for each.
    local function block(most, per_product, also)
      return {
        stage = {
          product = "rare", recipe = split_recipe, machine_speed = 1,
          block = {max_output = most, also = also or {{name = "common", per_product = per_product}}},
        },
        suppliers = {},
      }
    end

    local function cells(rate, suppliers)
      return {
        rate_per_minute = rate, lane_items_per_minute = 450,
        root = {stage = {product = "cell", recipe = cell_recipe, machine_speed = 0.75}, suppliers = suppliers},
      }
    end

    -- What the centrifuges make: 142 of the common item for each of the rare one.
    local REAL_RATIO = 0.993 / 0.007

    it("puts the two items of the block on belt a, one on each lane, and the other ingredient on belt b", function()
      local plans = planner.plan_tree(cells(10, {plates(), block(2, REAL_RATIO)}))

      assert.are.same({a = {"rare", "common"}, b = {"iron-plate"}}, plans.plan.belts)
      assert.are.same({"iron-plate", "rare", "common"}, plans.plan.lanes)
    end)

    it("asks the block for the item the stage eats: 1 a minute of the rare item for 10 cells, which is a quarter of a block that makes 2", function()
      local plans = planner.plan_tree(cells(10, {plates(), block(2, REAL_RATIO)}))

      assert.near(0.5, plans.suppliers[2].plan.load, 1e-9)
    end)

    it("asks the block for more when the stage eats more of the other item than the block makes for the item it is asked for", function()
      -- 19 of the common item for each of the rare one, and the block makes 10 of it for each: it must make 1.9 of the rare item for the common one
      local plans = planner.plan_tree(cells(5, {plates(), block(1, 10)}))

      assert.near(0.95, plans.suppliers[2].plan.load, 1e-9) -- 5 cells are half a craft of 10: 0.5 of the rare item, 0.95 for the common one
    end)

    it("makes no more than the block makes of the other item allows, and names the same most when it refuses", function()
      local _, reason, max_rate = planner.plan_tree(cells(6, {plates(), block(1, 10)}))

      assert.are.equal("rate-too-high", reason)
      assert.near(5.263157894, max_rate, 1e-6) -- 1 / 1.9 crafts of 10 cells
      assert.near(max_rate, planner.max_tree_rate(cells(1, {plates(), block(1, 10)})), 1e-9)
    end)

    it("makes what the item it is asked for allows when the block makes much more of the other: 1 a minute of the rare item is a craft, 10 cells", function()
      local most = planner.max_tree_rate(cells(1, {plates(), block(1, REAL_RATIO)}))

      assert.near(10, most, 1e-6) -- the craft takes 19 of the common item, of the 141.9 that the block makes with the rare one
    end)

    it("takes both items as made, not as raw items: neither is taken from the belts that come in", function()
      local plans = planner.plan_tree(cells(10, {plates(), block(2, REAL_RATIO)}))

      assert.are.equal(2, #plans.suppliers)
      assert.are.same({}, plans.suppliers[2].suppliers)
    end)

    it("refuses a block whose other item the stage does not eat", function()
      local plans, reason = planner.plan_tree(cells(10, {plates(), block(2, REAL_RATIO, {{name = "salt", per_product = 5}})}))

      assert.is_nil(plans)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("refuses two blocks that make the same item", function()
      local plans, reason = planner.plan_tree(cells(10, {plates(), block(2, REAL_RATIO), block(2, REAL_RATIO)}))

      assert.is_nil(plans)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("plans as it did a block that makes only its item, for a block with no other item", function()
      local alone = {stage = {product = "rare", recipe = split_recipe, machine_speed = 1, block = {max_output = 2}}, suppliers = {}}
      local common = {stage = {product = "common", recipe = split_recipe, machine_speed = 1, block = {max_output = 300}}, suppliers = {}}

      local plans = planner.plan_tree(cells(10, {plates(), alone, common}))

      assert.are.same({a = {"iron-plate", "rare"}, b = {"common"}}, plans.plan.belts)
    end)
  end)
end)
