-- spec/planner/belts/belt_splits_spec.lua
-- Which input belt each ingredient of a stage rides (scripts/planner/belts/belt_splits.lua), in particular that the items one supplier makes together
-- (the two uranium items of a column of centrifuges) stay on one belt. A stage is given with no limits on its inserters, so every way of
-- splitting the ingredients runs its machine equally fast and the rules that decide between them are the ones under test.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the belts are nil

local belt_splits = require("scripts.planner.belts.belt_splits")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

-- A stage that takes one of each of the items, in an order, with no limit on its inserters.
---@param names string[]
---@return bpgen.StageRequest
local function stage_taking(names)
  local ingredients = {}
  for index, name in ipairs(names) do
    ingredients[index] = amount_of(1, name)
  end
  return {product = "thing", recipe = {energy = 1, ingredients = ingredients, products = {amount_of(1, "thing")}}, machine_speed = 1}
end

-- The belts for the items in the order the recipe lists them, with the items made together in groups and the raw items.
---@param names string[]
---@param together string[][]
---@param raw? string[]
---@return bpgen.Belts|nil
local function belts_for(names, together, raw)
  local unmade = {}
  for _, name in ipairs(raw or {}) do
    unmade[name] = true
  end
  return belt_splits.choose_belts(stage_taking(names), names, unmade, together)
end

describe("belt_splits", function()
  describe("choose_belts", function()
    it("splits the ingredients so that the later one is on belt b, where nothing is made together", function()
      local belts = belts_for({"plate", "rare", "common"}, {})

      assert.are.same({{"plate", "rare"}, {"common"}}, {belts.a, belts.b})
    end)

    it("keeps the items one supplier makes together on one belt, belt a, and puts the other on belt b", function()
      local belts = belts_for({"plate", "rare", "common"}, {{"rare", "common"}})

      assert.are.same({{"rare", "common"}, {"plate"}}, {belts.a, belts.b})
    end)

    it("keeps them together whatever place the recipe lists them in", function()
      local belts = belts_for({"rare", "plate", "common"}, {{"rare", "common"}})

      assert.are.same({{"rare", "common"}, {"plate"}}, {belts.a, belts.b})
    end)

    it("puts two groups of two on a belt each, the first group on belt a", function()
      local belts = belts_for({"one", "two", "three", "four"}, {{"one", "three"}, {"two", "four"}})

      assert.are.same({{"one", "three"}, {"two", "four"}}, {belts.a, belts.b})
    end)

    it("puts a group on belt b when the items of belt a are raw: a raw item rides belt a only", function()
      local belts = belts_for({"plate", "rare", "common", "glue"}, {{"rare", "common"}}, {"glue"})

      assert.are.same({{"plate", "glue"}, {"rare", "common"}}, {belts.a, belts.b})
    end)

    describe("with a fourth belt, for more items than three belts carry", function()
      local SEVEN = {"one", "two", "three", "four", "five", "six", "seven"}

      -- The belts for the items with `most` belts allowed.
      local function with_belts(names, most, raw)
        local stage = stage_taking(names)
        stage.inserters = {items_per_minute = 1000, max_input = 3, max_woven_input = 3, most_belts = most, max_output = 3}
        local unmade = {}
        for _, name in ipairs(raw or {}) do
          unmade[name] = true
        end
        return belt_splits.choose_belts(stage, names, unmade, {})
      end

      it("gives nothing for seven items when only three belts are allowed", function()
        assert.is_nil(with_belts(SEVEN, 3))
      end)

      it("puts seven items on four belts, two on each belt but the last", function()
        local belts = with_belts(SEVEN, 4)

        assert.is_not_nil(belts)
        local counts = {}
        for _, letter in ipairs({"a", "b", "c", "d"}) do
          counts[#counts + 1] = #belts[letter]
        end
        table.sort(counts)
        assert.are.same({1, 2, 2, 2}, counts)
      end)

      it("puts eight items two to a belt on all four belts", function()
        local belts = with_belts({"one", "two", "three", "four", "five", "six", "seven", "eight"}, 4)

        assert.are.same({2, 2, 2, 2}, {#belts.a, #belts.b, #belts.c, #belts.d})
      end)

      it("keeps a raw item on belt a, where it is side-loaded", function()
        local belts = with_belts({"fish", "one", "two", "three", "four", "five", "six", "seven"}, 4, {"fish"})

        assert.is_not_nil(belts)
        assert.is_true(belts.a[1] == "fish" or belts.a[2] == "fish")
      end)
    end)

    it("gives nothing when a group has more items than a belt has lanes", function()
      assert.is_nil(belts_for({"one", "two", "three", "four"}, {{"one", "two", "three"}}))
    end)

    it("gives nothing when the groups overlap so that three items would have to share a belt", function()
      assert.is_nil(belts_for({"one", "two", "three", "four"}, {{"one", "two"}, {"two", "three"}}))
    end)

    it("leaves belt a to a raw item and puts the group on belt b, the group's belt being full", function()
      local belts = belts_for({"rare", "common", "glue"}, {{"rare", "common"}}, {"glue"})

      assert.are.same({{"glue"}, {"rare", "common"}}, {belts.a, belts.b})
    end)

    it("gives nothing when three raw items and a group do not fit on the belts, a raw item riding belt a only", function()
      assert.is_nil(belts_for({"rare", "common", "glue", "tape", "wire"}, {{"rare", "common"}}, {"glue", "tape", "wire"}))
    end)
  end)
end)
