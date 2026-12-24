-- tests/generation_test.lua
-- The cover of the generator's blueprints (tests/cases.lua, found by tests/cover_sweep_test.lua): each case is an unlock state, a recipe and a rate
-- that the generator builds or refuses, and a blueprint that is built is placed in the real game, powered, and asked what is wrong with it
-- (tests/support/oracle.lua), and for a blueprint with no fluid, checked by the validator of the specs against a catalog read from the game's
-- prototypes. Every recipe is in some case's chain, but the cover is of the generator's features and not of the recipes: see all_recipes_test.lua.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")
local catalog = require("tests.support.catalog")
local oracle = require("tests.support.oracle")
local unlock = require("tests.support.unlock")
local world = require("tests.support.world")

local cases = require("tests.cases")

-- The force is put in a state when the state changes, which the order of the cases keeps to a few times.
local current_state

describe("the generator's cover", function()
  for _, case in ipairs(cases) do
    test(string.format("%s: %s at %s is %s", case.state, case.recipe, case.rate, case.built and "built" or "refused"), function()
      local force, surface = game.forces.player, game.surfaces[1]
      if current_state ~= case.state then
        unlock.apply(force, unlock.STATES[case.state])
        current_state = case.state
      end
      local result, problem = generator.generate(case.recipe, case.rate, force)
      if not case.built then
        assert(not result, "built, and the case says it is refused")
        assert(problem, "refused with no message")
        return
      end
      assert(result, "refused, and the case says it is built: " .. serpent.line(problem, {comment = false}))

      async(600)
      local built = world.build(result, surface, force)
      after_ticks(2, function() -- the game works out what an inserter takes from and drops on at its first updates
        local problems = oracle.problems(built)
        if not catalog.has_fluid(result.entities) then
          for _, found in ipairs(validator.validate(result.entities, catalog.of(result.entities))) do
            problems[#problems + 1] = "validator: " .. found
          end
        end
        world.clear(built)
        assert(#problems == 0, string.format("%d problems, the first: %s", #problems, tostring(problems[1])))
        done()
      end)
    end)
  end
end)
