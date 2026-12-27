-- spec/options_spec.lua
-- The options the window offers (scripts/options.lua) and the policies each choice, or each order of a list, stands for.

local options = require("scripts.options")
local policies = require("scripts.generator.policies")

-- The options of one kind: those that are a drop-down, or those that are a list put in order.
---@param kind "choices"|"ranking"
---@return bpgen.Option[]
local function of_kind(kind)
  local found = {}
  for _, option in ipairs(options.list) do
    if option[kind] then
      found[#found + 1] = option
    end
  end
  return found
end

-- The option with that id.
---@param id string
---@return bpgen.Option
local function option_named(id)
  for _, option in ipairs(options.list) do
    if option.id == id then
      return option
    end
  end
  error("no option " .. id)
end

describe("the options of the window", function()
  local belts = option_named("belts")
  local modules = option_named("modules")

  it("has ids that are unique among the options", function()
    local seen = {}
    for _, option in ipairs(options.list) do
      assert.is_nil(seen[option.id])
      seen[option.id] = true
    end
  end)

  it("is each a drop-down or a list, not both", function()
    for _, option in ipairs(options.list) do
      assert.are.equal(1, (option.choices and 1 or 0) + (option.ranking and 1 or 0), option.id)
    end
  end)

  it("gives the generator no policies when every option has its default", function()
    assert.is_nil(options.policies_of(nil))
    assert.is_nil(options.policies_of({}))
    assert.is_nil(options.policies_of({belts = "best", modules = {"productivity", "speed", "energy", "pollution"}}))
  end)

  describe("a drop-down", function()
    it("has a default that is its first choice and gives the generator no policy of its own", function()
      for _, option in ipairs(of_kind("choices")) do
        assert.is_nil(option.choices[1].policy, option.id .. " has a default that is not the generator's own")
      end
    end)

    it("has ids that are unique among its choices", function()
      for _, option in ipairs(of_kind("choices")) do
        local seen = {}
        for _, choice in ipairs(option.choices) do
          assert.is_nil(seen[choice.id])
          seen[choice.id] = true
        end
      end
    end)

    it("gives only policies that are not the default of the area of its option", function()
      for _, option in ipairs(of_kind("choices")) do
        for _, choice in ipairs(option.choices) do
          assert.is_true(choice.policy == nil or choice.policy ~= policies.defaults[option.area])
        end
      end
    end)

    it("gives the policy of the choice that is made, by the area of the option", function()
      local set = options.policies_of({belts = "slowest"})
      assert.is_not_nil(set)
      assert.are.equal(policies.shipped.belt.slowest, set.belt)
    end)

    it("takes the default for a choice that is not one of the option's (a saved one that a later version took away)", function()
      assert.is_nil(options.policies_of({belts = "gone"}))
      local choice, index = options.choice_of(belts, "gone")
      assert.are.equal(belts.choices[1], choice)
      assert.are.equal(1, index)
    end)

    it("says which place a choice has among the option's, for the drop-down", function()
      local _, index = options.choice_of(belts, "slowest")
      assert.are.equal(2, index)
    end)
  end)

  describe("a list put in order", function()
    it("has every thing once, and a policy of the area of its option for any order but the default", function()
      for _, option in ipairs(of_kind("ranking")) do
        local seen = {}
        for _, thing in ipairs(option.ranking) do
          assert.is_nil(seen[thing])
          seen[thing] = true
        end
        assert.is_nil(option.ranking_policy(option.ranking), option.id .. " has a policy for its default order")
      end
    end)

    it("gives the policy of the order that is chosen, by the area of the option", function()
      local set = options.policies_of({modules = {"speed", "productivity", "energy", "pollution"}})

      assert.is_not_nil(set)
      assert.are.same({"speed", "productivity", "efficiency"}, set.module.kind_order)
    end)

    it("keeps the order saved, takes out what the option no longer has and the repeats, and puts what is missing last in the default order", function()
      assert.are.same({"pollution", "speed", "productivity", "energy"}, options.order_of(modules, {"pollution", "gone", "speed", "pollution"}))
      assert.are.same({"productivity", "speed", "energy", "pollution"}, options.order_of(modules, nil))
      assert.are.same({"productivity", "speed", "energy", "pollution"}, options.order_of(modules, {}))
    end)

    it("moves a thing one place up or down, and leaves the order as it was past either end", function()
      local order = {"productivity", "speed", "energy", "pollution"}

      assert.are.same({"speed", "productivity", "energy", "pollution"}, options.moved(order, 2, -1))
      assert.are.same({"productivity", "energy", "speed", "pollution"}, options.moved(order, 2, 1))
      assert.are.same(order, options.moved(order, 1, -1))
      assert.are.same(order, options.moved(order, 4, 1))
      assert.are.same({"productivity", "speed", "energy", "pollution"}, order) -- the order given is not changed
    end)

    it("is a whole order for any saved one, so the generator is given a policy for it", function()
      assert.is_nil(options.policies_of({modules = {"gone"}}))
      assert.is_nil(options.policies_of({modules = {}}))
      assert.is_not_nil(options.policies_of({modules = {"pollution"}}))
    end)
  end)
end)
