-- tests/generation_test.lua
-- The cover of the generator's blueprints (tests/cases.lua, found by tests/cover_sweep_test.lua): each case is an unlock state, a recipe and a rate
-- that the generator builds or refuses, and a blueprint that is built is placed in the real game, powered, and asked what is wrong with it
-- (tests/support/oracle.lua), and for a blueprint with no fluid, checked by the validator of the specs against a catalog read from the game's
-- prototypes. The cover is of the generator's features across the states of research; the cases of every recipe (tests/recipe_cases.lua, found by
-- tests/recipe_sweep_test.lua) are of the recipes, each at about 15 % of its most, built and placed, at its most, built and not placed (its blueprint
-- can have 60,000 entities), and above it, refused.
--
-- The golden check is in the same test: what a case generates is hashed (tests/support/hashes.lua: the blueprint as a set of entities, and its text,
-- which is the description, the message to the player and what comes in, or for a refusal the message that says why) and compared with
-- tests/golden.lua, so a change to a blueprint, to a number in its description or to any word the player reads fails the test of the case. When a
-- change is meant, make the golden file again: a run of the whole list also writes `cover-golden.lua` into the `script-output` folder of the Factorio
-- Test data folder (factorio-test-data-dir/script-output/); copy it over tests/golden.lua, and read the difference in git: that is the list of
-- blueprints the change made different (see .agents/verification.md). The file is complete only when every case ran, and a run of some of the cases
-- leaves it without its last line, which Lua refuses to load, so that a part of it is never taken for the whole.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")
local catalog = require("tests.support.catalog")
local hashes = require("tests.support.hashes")
local oracle = require("tests.support.oracle")
local unlock = require("tests.support.unlock")
local world = require("tests.support.world")

local cases = require("tests.cases")
local golden = require("tests.golden")
local recipe_cases = require("tests.recipe_cases")

local GOLDEN_FILE = "cover-golden.lua"

-- The force is put in a state when the state changes, which the order of the cases keeps to a few times.
local current_state

local all_cases = {}
for _, list in ipairs({cases, recipe_cases}) do
  for _, case in ipairs(list) do
    all_cases[#all_cases + 1] = case
  end
end

-- How many different cases there are (a case of a recipe may be in the cover too), and which of them are written to the new golden file.
local distinct, written = 0, {}
do
  local seen = {}
  for _, case in ipairs(all_cases) do
    local key = hashes.key_of(case)
    if not seen[key] then
      seen[key] = true
      distinct = distinct + 1
    end
  end
end

-- Writes the case to the new golden file, once, and says whether it is what the golden file has.
---@param case table
---@param result bpgen.Generated|nil
---@param problem LocalisedString|nil
local function check_against_golden(case, result, problem)
  local key, value = hashes.key_of(case), hashes.of(result, problem)
  if not written[key] then
    written[key] = true
    helpers.write_file(GOLDEN_FILE, string.format("  [%q] = %q,\n", key, value), true)
  end
  assert(golden[key], "the golden file has no entry for this case: " .. key)
  assert(golden[key] == value, "the blueprint or its text is not as the golden file has it (" .. key .. "): " .. value .. " is not " .. golden[key])
end

describe("the generator's cover", function()
  test("starts the new golden file", function()
    helpers.write_file(GOLDEN_FILE, "return {\n", false)
  end)

  for _, case in ipairs(all_cases) do
    test(string.format("%s: %s at %s is %s", case.state, case.recipe, case.rate, case.built and "built" or "refused"), function()
      local force, surface = game.forces.player, game.surfaces[1]
      if current_state ~= case.state then
        unlock.apply(force, unlock.STATES[case.state])
        current_state = case.state
      end
      local result, problem = generator.generate(case.recipe, case.rate, force)
      check_against_golden(case, result, problem)
      if not case.built then
        assert(not result, "built, and the case says it is refused")
        assert(problem, "refused with no message")
        return
      end
      assert(result, "refused, and the case says it is built: " .. serpent.line(problem, {comment = false}))
      if case.unplaced then
        return
      end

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

  test("ends the new golden file when every case ran", function()
    local count = 0
    for _ in pairs(written) do
      count = count + 1
    end
    assert(count == distinct, string.format("%d of %d cases ran, so the new golden file is not whole and is left without its last line", count, distinct))
    helpers.write_file(GOLDEN_FILE, "}\n", true)
  end)
end)
