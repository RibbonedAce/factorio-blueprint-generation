-- spec/generator/unlocked_module_tiers_spec.lua
-- The tiers of module of which a force has unlocked a module (`generator.unlocked_module_tiers`, `part_modules.unlocked_tiers`), read from the `tier` of each module,
-- which the window shows the options of the modules by, researched by default and made by the unlock policy of `policies.unlock_when_made`, on the stand-in game.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local policies = require("scripts.generator.parts.policies")

local fake_force, module_name = builders.fake_force, builders.module_name

local WHEN_MADE = {policies = {unlock = policies.unlock_when_made(true)}}

-- The tiers of a set, in order.
---@param tiers table<integer, true>
---@return integer[]
local function listed(tiers)
  local list = {}
  for tier in pairs(tiers) do
    list[#list + 1] = tier
  end
  table.sort(list)
  return list
end

describe("the tiers of module a force has unlocked", function()
  before_each(function()
    _G.prototypes = builders.fake_prototypes{module_tiers = 3}
    _G.game = {surfaces = {nauvis = {}}}
  end)

  after_each(function()
    _G.game = nil
  end)

  it("are all the tiers the game has when the force has researched every module", function()
    assert.are.same({1, 2, 3}, listed(generator.unlocked_module_tiers(fake_force{})))
  end)

  it("are the tiers of the modules it has researched, the others left out", function()
    local locked = {module_name("speed", 3), module_name("efficiency", 3), module_name("productivity", 3)}

    assert.are.same({1, 2}, listed(generator.unlocked_module_tiers(fake_force{locked = locked})))
  end)

  it("count a tier once one module of it is unlocked, of any kind", function()
    local locked = {}
    for _, kind in ipairs({"speed", "efficiency", "productivity"}) do
      for tier = 1, 3 do
        locked[#locked + 1] = not (kind == "efficiency" and tier == 2) and module_name(kind, tier) or nil
      end
    end

    assert.are.same({2}, listed(generator.unlocked_module_tiers(fake_force{locked = locked})))
  end)

  it("are none while it has researched no module", function()
    local locked = {}
    for _, kind in ipairs({"speed", "efficiency", "productivity"}) do
      for tier = 1, 3 do
        locked[#locked + 1] = module_name(kind, tier)
      end
    end

    assert.are.same({}, listed(generator.unlocked_module_tiers(fake_force{locked = locked})))
  end)

  it("are none when the game has no module", function()
    _G.prototypes = builders.fake_prototypes{}

    assert.are.same({}, listed(generator.unlocked_module_tiers(fake_force{})))
  end)

  it("are the tiers of the modules it has made, with the unlock policy of what is made, and not those it has only researched", function()
    local force = fake_force{made = {items = {module_name("speed", 2)}}}

    assert.are.same({2}, listed(generator.unlocked_module_tiers(force, WHEN_MADE)))
    assert.are.same({1, 2, 3}, listed(generator.unlocked_module_tiers(force)))
  end)
end)
