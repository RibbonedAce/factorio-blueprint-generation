-- tests/flow_test.lua
-- A few blueprints of each family (tests/flow_cases.lua) placed in the real game, powered, with every belt of what comes in kept full and every pipe
-- fed by an infinity pipe, run with ticks until the product has been made once. That shows the chain works end to end (every ingredient reaches
-- the machines that need it); the rate is not checked (see .agents/factorio-test-plan.md). When the game minutes run out first, the test fails with
-- what each recipe made and what its machines were doing.
---@diagnostic disable: undefined-global  -- describe, test, async ... are the globals of Factorio Test

local generator = require("scripts.generator")
local flow = require("tests.support.flow")
local unlock = require("tests.support.unlock")
local world = require("tests.support.world")

local cases = require("tests.flow_cases")

local DEFAULT_MINUTES = 30
local TICKS_A_MINUTE = 3600

describe("a blueprint run until its first product", function()
  for _, case in ipairs(cases) do
    test(string.format("%s: %s at %s", case.state, case.recipe, case.rate), function()
      local minutes = case.minutes or DEFAULT_MINUTES
      async(TICKS_A_MINUTE * (minutes + 5))
      local force, surface = game.forces.player, game.surfaces[1]
      unlock.apply(force, unlock.STATES[case.state])
      local result = assert(generator.generate(case.recipe, case.rate, force))
      assert(result.inputs, "the blueprint does not say what comes in (the original design cannot be run)")
      local built = world.build(result, surface, force)
      flow.until_product(built, case.product or case.recipe, case.fluid == true, minutes)
    end)
  end
end)
