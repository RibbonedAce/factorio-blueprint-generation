-- spec/options_spec.lua
-- The options the window offers (scripts/options.lua) and the policies each choice stands for.

local options = require("scripts.options")
local policies = require("scripts.generator.policies")

describe("the options of the window", function()
  local belts = options.list[1]

  it("has a default for each option, which is the first choice and gives the generator no policy of its own", function()
    for _, option in ipairs(options.list) do
      assert.is_nil(option.choices[1].policy, option.id .. " has a default that is not the generator's own")
    end
  end)

  it("has ids that are unique among the options and among the choices of each", function()
    local seen = {}
    for _, option in ipairs(options.list) do
      assert.is_nil(seen[option.id])
      seen[option.id] = true
      local choices = {}
      for _, choice in ipairs(option.choices) do
        assert.is_nil(choices[choice.id])
        choices[choice.id] = true
      end
    end
  end)

  it("gives only policies of the area of its option", function()
    for _, option in ipairs(options.list) do
      for _, choice in ipairs(option.choices) do
        assert.is_true(choice.policy == nil or choice.policy ~= policies.defaults[option.area])
      end
    end
  end)

  it("gives the generator no policies when every option has its default", function()
    assert.is_nil(options.policies_of(nil))
    assert.is_nil(options.policies_of({}))
    assert.is_nil(options.policies_of({belts = "best"}))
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
