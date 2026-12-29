-- tests/module_tiers_shown_test.lua
-- The tiers of module a force has unlocked (`generator.unlocked_module_tiers`, which the window shows the options of the modules by) on the game's own prototypes and
-- research: none at the start of a game, the first tier once the modules are researched, all three with the research of the best modules, and, with the policy of what
-- is made, only the tiers of which the force has made a module. The tier of a module is the `tier` of its item, as the game says.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local policies = require("scripts.generator.parts.policies")
local unlock = require("tests.support.unlock")

local WHEN_MADE = {policies = {unlock = policies.unlock_when_made(true)}}

-- A force of its own in the state `state` of the cover (see tests/support/unlock.lua), with nothing made.
---@param state bpgen.TestUnlock
---@return LuaForce
local function a_force_in(state)
  local force = game.forces["bpgen-module-tiers-test"] or game.create_force("bpgen-module-tiers-test")
  force.reset()
  for _, surface in pairs(game.surfaces) do
    force.get_item_production_statistics(surface).clear()
    force.get_entity_build_count_statistics(surface).clear()
  end
  unlock.apply(force, state)
  return force
end

-- The tiers of a force, as a string such as "1,2,3" (empty for none).
---@param force LuaForce
---@param options? table
---@return string
local function tiers_of(force, options)
  local list = {}
  for tier in pairs(generator.unlocked_module_tiers(force, options)) do
    list[#list + 1] = tier
  end
  table.sort(list)
  return table.concat(list, ",")
end

describe("the tiers of module a force has unlocked", function()
  test("are none for a force that has not researched the modules", function()
    local tiers = tiers_of(a_force_in(unlock.STATES.a))

    assert(tiers == "", "tiers: " .. tiers)
  end)

  test("are the first for a force that has researched the first modules", function()
    local tiers = tiers_of(a_force_in(unlock.STATES.c))

    assert(tiers == "1", "tiers: " .. tiers)
  end)

  test("are all three for a force that has researched the best modules", function()
    local tiers = tiers_of(a_force_in(unlock.STATES.l))

    assert(tiers == "1,2,3", "tiers: " .. tiers)
  end)

  test("with the policy of what is made are only those of the modules the force has made, researched or not", function()
    local force = a_force_in(unlock.STATES.l)
    assert(tiers_of(force, WHEN_MADE) == "", "tiers before making any: " .. tiers_of(force, WHEN_MADE))

    force.get_item_production_statistics(game.surfaces[1]).set_input_count("speed-module-2", 1)

    assert(tiers_of(force, WHEN_MADE) == "2", "tiers: " .. tiers_of(force, WHEN_MADE))
    assert(tiers_of(force) == "1,2,3", "tiers by research: " .. tiers_of(force))
  end)
end)
