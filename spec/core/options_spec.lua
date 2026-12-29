-- spec/core/options_spec.lua
-- The options the window offers (scripts/core/options.lua) and the policies each choice, or each order of a list, stands for.

local options = require("scripts.core.options")
local policies = require("scripts.generator.parts.policies")

-- The options of one kind: those that are a drop-down, those that are a list put in order, or those that are a row of checkboxes.
---@param kind "choices"|"ranking"|"checks"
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

  it("is each a drop-down, a list, a row of checkboxes or a button that picks an item, only one of them", function()
    for _, option in ipairs(options.list) do
      assert.are.equal(1, (option.choices and 1 or 0) + (option.ranking and 1 or 0) + (option.checks and 1 or 0) + (option.elem and 1 or 0), option.id)
    end
  end)

  it("gives the generator no policies when every option has its default", function()
    assert.is_nil(options.policies_of(nil))
    assert.is_nil(options.policies_of({}))
    assert.is_nil(options.policies_of({
      belts = "best", modules = {"productivity", "speed", "energy", "pollution"}, ["module-tiers"] = {"1", "2", "3"},
    }))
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

  describe("a row of checkboxes", function()
    local tiers = option_named("module-tiers")

    it("has every thing once, all of them checked by default, and a policy of the area of its option for anything else", function()
      for _, option in ipairs(of_kind("checks")) do
        local seen = {}
        for _, thing in ipairs(option.checks) do
          assert.is_nil(seen[thing])
          seen[thing] = true
        end
        assert.are.same(option.checks, options.checked_of(option, nil))
        assert.is_nil(option.checks_policy(option.checks), option.id .. " has a policy for all of its things checked")
      end
    end)

    it("has the tiers of module for its things, the tiers the policy of the module tiers can allow", function()
      assert.are.same({"1", "2", "3"}, tiers.checks)
      assert.are.equal("module_tier", tiers.area)
    end)

    it("gives the policy of the tiers that are checked, by the area of the option", function()
      local set = options.policies_of({["module-tiers"] = {"1", "3"}})

      assert.is_not_nil(set)
      assert.are.same({3, 1, 1}, {set.module_tier.tier_for(3), set.module_tier.tier_for(2), set.module_tier.tier_for(1)})
    end)

    it("gives a policy of no tier at all when none is checked, which is a choice and not a default", function()
      local set = options.policies_of({["module-tiers"] = {}})

      assert.is_not_nil(set)
      assert.are.equal(0, set.module_tier.tier_for(3))
    end)

    it("gives no policy for what is checked in the option and nothing for the other options", function()
      local set = options.policies_of({["module-tiers"] = {"2"}})

      assert.is_nil(set.module)
      assert.is_nil(set.belt)
    end)

    it("keeps the things saved that the option has, in the order of the option, and takes out the rest", function()
      assert.are.same({"1", "3"}, options.checked_of(tiers, {"3", "gone", "1", "3"}))
      assert.are.same({}, options.checked_of(tiers, {}))
      assert.are.same({}, options.checked_of(tiers, {"gone"}))
    end)

    it("does not change the list it is given", function()
      local saved = {"3", "1"}

      options.checked_of(tiers, saved)
      options.checked_of(tiers, nil)

      assert.are.same({"3", "1"}, saved)
      assert.are.same({"1", "2", "3"}, tiers.checks)
    end)

    it("is an option beside the list of module effects: both give a policy, of two different areas", function()
      local set = options.policies_of({modules = {"speed", "productivity", "energy", "pollution"}, ["module-tiers"] = {"1"}})

      assert.is_not_nil(set.module)
      assert.is_not_nil(set.module_tier)
    end)
  end)

  describe("a button that picks an item", function()
    local chest = option_named("product-chest")

    it("picks an item, and offers the items that place a chest of any kind", function()
      assert.are.equal("item", chest.elem)
      assert.are.equal("product_chest", chest.area)
      assert.are.same({{filter = "place-result", elem_filters = {{filter = "type", type = {"container", "logistic-container"}}}}}, chest.elem_filters)
    end)

    it("gives no policy for nothing picked, which is its default", function()
      assert.is_nil(chest.elem_policy(nil))
      assert.is_nil(options.policies_of({}))
      assert.is_nil(options.policies_of({["product-chest"] = nil}))
    end)

    it("gives the policy of the item picked, by the area of the option", function()
      local set = options.policies_of({["product-chest"] = "steel-chest"})

      assert.is_not_nil(set)
      assert.are.equal("steel-chest", set.product_chest.item)
      assert.is_nil(set.belt)
    end)
  end)

  describe("the mod settings of the player", function()
    -- The value of a setting, from a table by name.
    local function values(by_name)
      return function(name) return by_name[name] end
    end

    it("give no policy while the setting that asks for what is made is off, which is its default", function()
      assert.is_nil(options.setting_policies(values({[options.UNLOCK_SETTING] = false})))
      assert.is_nil(options.all_policies(nil, values({[options.UNLOCK_SETTING] = false})))
    end)

    it("give the policy of what is made while it is on, by the area of what is unlocked", function()
      local set = options.setting_policies(values({[options.UNLOCK_SETTING] = true}))

      assert.is_not_nil(set)
      assert.is_true(set.unlock.made)
      assert.is_nil(set.belt)
    end)

    it("are put together with the choices of the window, each by its own area", function()
      local set = options.all_policies({["product-chest"] = "steel-chest"}, values({[options.UNLOCK_SETTING] = true}))

      assert.are.equal("steel-chest", set.product_chest.item)
      assert.is_true(set.unlock.made)
    end)

    it("leave the choices of the window as they were when the setting is off", function()
      local chosen = {["product-chest"] = "steel-chest"}

      assert.are.same(options.policies_of(chosen), options.all_policies(chosen, values({[options.UNLOCK_SETTING] = false})))
    end)
  end)

  describe("what the force has unlocked decides what is shown", function()
    it("shows the checkbox of a tier of module when the force has unlocked a module of that tier, and no other", function()
      local shown = option_named("module-tiers").check_shown
      local unlocked = {module_tiers = {[1] = true, [3] = true}}

      assert.are.same({true, false, true}, {shown("1", unlocked), shown("2", unlocked), shown("3", unlocked)})
    end)

    it("shows the section of the modules once the force has unlocked a module of some tier, and not before", function()
      assert.is_false(options.section_shown("modules", {module_tiers = {}}))
      assert.is_true(options.section_shown("modules", {module_tiers = {[2] = true}}))
    end)

    it("always shows a section that is not held back by what the force has unlocked", function()
      assert.is_true(options.section_shown("some-other-section", {module_tiers = {}}))
    end)

    it("has a rule for the checkboxes of every row of checkboxes in a section that can be held back", function()
      for _, option in ipairs(of_kind("checks")) do
        if option.section and not options.section_shown(option.section, {module_tiers = {}}) then
          assert.is_function(option.check_shown, option.id)
        end
      end
    end)
  end)
end)
