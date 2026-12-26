-- tests/belt_tiers_test.lua
-- The belts of each place (scripts/generator/belt_tiers.lua, .agents/belt-tiers-plan.md) on the game's own prototypes: a sample of the cover (every
-- fifth built case of tests/cases.lua, from every state of research and every layout it has: woven belts, a split output, a belt of fuel, belts built
-- wide) is generated with a policy that gives each belt the slowest tier that carries what it carries, placed in the real game, and asked what is wrong
-- with it (tests/support/oracle.lua). A tier that did not carry its flow would not show here (that is the flow tests' and the planner's), but a belt, an
-- underground belt or a splitter of the wrong name, left unjoined where two tiers meet, or an inserter that does not reach a belt, would.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local placed = require("tests.support.placed")
local unlock = require("tests.support.unlock")

local cases = require("tests.cases")

-- Every how many built cases one is taken.
local EVERY = 5

-- The best belts for the blueprint, and the slowest tier that carries what a place has to carry for the belts of each place.
---@param candidates bpgen.BeltTier[]
---@param context table
---@return bpgen.BeltTier
local function slowest_that_carries(candidates, context)
  return context.place and candidates[1] or candidates[#candidates]
end

local POLICY = {policies = {belt = {id = "slowest-that-carries", choose = slowest_that_carries}}}

-- The built cases that are placed in the cover, one in every EVERY.
---@return table[]
local function sample()
  local picked, count = {}, 0
  for _, case in ipairs(cases) do
    if case.built and not case.unplaced then
      count = count + 1
      if (count - 1) % EVERY == 0 then
        picked[#picked + 1] = case
      end
    end
  end
  return picked
end

-- The force is put in a state when the state changes.
local current_state

-- How many of the blueprints of the sample have belts of more than one tier, and how many were made.
local mixed, made = 0, 0

-- Whether a blueprint has belts of more than one tier.
---@param result bpgen.Generated
---@return boolean
local function has_two_tiers(result)
  local tiers = {}
  for _, entity in ipairs(result.entities) do
    if entity.name:find("transport-belt", 1, true) then
      tiers[entity.name] = true
    end
  end
  return next(tiers, next(tiers)) ~= nil
end

describe("the belts of each place", function()
  for _, case in ipairs(sample()) do
    test(string.format("%s: %s at %s, with the slowest belts that carry it, is sound", case.state, case.recipe, case.rate), function()
      async(600)
      local force = game.forces.player
      if current_state ~= case.state then
        unlock.apply(force, unlock.STATES[case.state])
        current_state = case.state
      end

      local result, problem = generator.generate(case.recipe, case.rate, force, nil, POLICY)

      assert(result, "refused with the slowest belts, and built with the best: " .. serpent.line(problem, {comment = false}))
      made = made + 1
      mixed = mixed + (has_two_tiers(result) and 1 or 0)
      placed.assert_sound(result)
    end)
  end

  -- A blueprint whose belts all carry little has the basic belt only, and one whose belts all carry a lot has the best only; with every built case of the cover
  -- (EVERY = 1) 70 of 142 have more than one tier.
  test("gave a third of the sample or more belts of more than one tier, so that the checks above are of blueprints with belts of two tiers", function()
    assert(made > 0, "no blueprint of the sample was made")
    assert(mixed * 3 >= made, string.format("only %d of %d blueprints have belts of more than one tier", mixed, made))
  end)
end)
