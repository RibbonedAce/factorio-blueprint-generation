-- tests/belt_tiers_test.lua
-- The belts of each place (scripts/generator/belt_tiers.lua, .agents/belt-tiers-plan.md) on the game's own prototypes: a sample of the cover (every
-- fifth built case of tests/cases.lua, from every state of research and every layout it has: woven belts, a split output, a belt of fuel, belts built
-- wide) is generated with a policy that gives each belt the slowest tier that carries what it carries, placed in the real game, and asked what is wrong
-- with it (tests/support/oracle.lua). A tier that did not carry its flow would not show here (that is the flow tests' and the planner's), but a belt, an
-- underground belt or a splitter of the wrong name, left unjoined where two tiers meet, or an inserter that does not reach a belt, would.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local belt_stretches = require("scripts.generator.belt_stretches")
local belt_tiers = require("scripts.generator.belt_tiers")
local policies = require("scripts.generator.policies")
local placed = require("tests.support.placed")
local unlock = require("tests.support.unlock")

local cases = require("tests.cases")

-- Every how many built cases one is taken.
local EVERY = 5

-- The best belts for the blueprint, and the slowest tier that carries what a place has to carry for the belts of each place: the policy the generator ships.
local slowest_that_carries = policies.shipped.belt.slowest.choose

local POLICY = {policies = {belt = policies.shipped.belt.slowest}}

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

  -- The head of the output belt of a step carries what its first machines make (see `choose_stretches` in scripts/generator/belt_tiers.lua), so a policy is asked
  -- for it with that flow, for as many machines as it gives a slower tier than the rest of the belt: a recipe with many machines makes it ask for a great many.
  test("asks the policy, for the output belt of a step, also for what its first machines put on it, and builds the blueprint with the stretches it gives", function()
    async(600)
    local force = game.forces.player
    unlock.apply(force, unlock.STATES.everything)
    current_state = "everything"
    local asked = {}
    local recording = {policies = {belt = {id = "recording", choose = function(candidates, context)
      if context.place == "output" then
        asked[context.item_name] = asked[context.item_name] or {}
        asked[context.item_name][context.expected_rate] = true
      end
      return slowest_that_carries(candidates, context)
    end}}}

    local chooser, seen = belt_stretches.choose, {}
    belt_stretches.choose = function(job, planned, request)
      local found = chooser(job, planned, request)
      for belt, list in pairs(found or {}) do
        seen[belt] = (seen[belt] or 0) + #list
      end
      return found
    end
    local ok, result, problem = pcall(generator.generate, "advanced-circuit", 600, force, nil, recording)
    belt_stretches.choose = chooser

    assert(ok, tostring(result))
    assert(result, "refused: " .. serpent.line(problem, {comment = false}))
    -- the head and the tail of the output belts, the tail of the first input belt of the steps fed raw items, and the tail of a woven belt
    assert(seen.out and seen.a and seen.b, "stretches were chosen for " .. serpent.line(seen, {comment = false}))
    local most = 0
    for _, rates in pairs(asked) do
      local count = 0
      for _ in pairs(rates) do
        count = count + 1
      end
      most = math.max(most, count)
    end
    assert(most > 3, string.format("the policy was asked for at most %d different flows of the output belt of one step", most))
    placed.assert_sound(result)
  end)

  -- The steps on belts of a chain, which plants make an item of with a fluid, and of a nested chain are the belts of a part of the blueprint: each is refined like
  -- the steps of a recipe on belts, and the blocks they make are found by the belts of any tier the blueprint has (`belts_blocks`).
  -- A blueprint of `recipe_name` made with the slowest belts that carry, and how many times the steps on belts of its parts were refined.
  ---@param recipe_name string
  ---@param rate number
  ---@return bpgen.Generated result
  ---@return integer refined
  local function generated_counting_refinements(recipe_name, rate)
    local force = game.forces.player
    unlock.apply(force, unlock.STATES.everything)
    current_state = "everything"
    local refine, refined = belt_tiers.refine, 0
    belt_tiers.refine = function(job, planned, replan)
      refined = refined + 1
      return refine(job, planned, replan)
    end
    local ok, result = pcall(generator.generate, recipe_name, rate, force, nil, POLICY)
    belt_tiers.refine = refine
    assert(ok and result, recipe_name .. " could not be generated: " .. tostring(result))
    return result, refined
  end

  test("refines the steps on belts of the part of a chain that has them, and builds it soundly", function()
    async(600)

    local result, refined = generated_counting_refinements("sulfuric-acid", 100)

    assert(refined >= 1, "the steps on belts of the chain were not refined")
    placed.assert_sound(result)
  end)

  -- The parts made in plants that have one tier for all their belts (`belt_tiers.tiered_part`): the plants of a step of a recipe on belts (the plastic bar of advanced
  -- circuits), and the blueprints of plants that make an item, of a column of centrifuges and of the oil blueprint. Each is generated with the slowest belts that
  -- carry, and has to have been given a tier of its own and be sound.
  ---@param recipe_name string
  ---@param rate number
  ---@return bpgen.Generated result
  ---@return string[] kinds  of the jobs that were given a tier
  local function generated_counting_tiered_parts(recipe_name, rate)
    local force = game.forces.player
    unlock.apply(force, unlock.STATES.everything)
    current_state = "everything"
    local tiered_part, kinds = belt_tiers.tiered_part, {}
    belt_tiers.tiered_part = function(job, tier)
      kinds[#kinds + 1] = job.kind
      return tiered_part(job, tier)
    end
    local ok, result = pcall(generator.generate, recipe_name, rate, force, nil, POLICY)
    belt_tiers.tiered_part = tiered_part
    assert(ok and result, recipe_name .. " could not be generated: " .. tostring(result))
    return result, kinds
  end

  for _, case in ipairs({
    {recipe = "advanced-circuit", rate = 60, kind = "fluid_plant", what = "the plants of a step of a recipe on belts"},
    {recipe = "plastic-bar", rate = 120, kind = "fluid_plant", what = "plants that make an item"},
    {recipe = "uranium-processing", rate = 5, kind = "centrifuges", what = "a column of centrifuges"},
    {recipe = "solid-fuel-from-light-oil", rate = 60, kind = "cracking", what = "the oil blueprint"},
    {recipe = "sulfuric-acid", rate = 100, kind = "item_fluid_chain", what = "the final plants of a chain"},
    {recipe = "battery", rate = 60, kind = "nested_chain", what = "the final plants of a nested chain"},
  }) do
    test("gives " .. case.what .. " belts of a tier of their own (" .. case.recipe .. "), and builds it soundly", function()
      async(600)

      local result, kinds = generated_counting_tiered_parts(case.recipe, case.rate)

      local found = false
      for _, kind in ipairs(kinds) do
        found = found or kind == case.kind
      end
      assert(found, "no part of the kind " .. case.kind .. " was given belts of a tier of its own")
      placed.assert_sound(result)
    end)
  end

  test("refines the steps on belts of each part of a nested chain, and builds it soundly", function()
    async(600)

    local result, refined = generated_counting_refinements("battery", 60)

    assert(refined >= 2, "the parts of the nested chain were not refined")
    placed.assert_sound(result)
  end)

  -- A blueprint whose belts all carry little has the basic belt only, and one whose belts all carry a lot has the best only; with every built case of the cover
  -- (EVERY = 1) 70 of 142 have more than one tier.
  test("gave a third of the sample or more belts of more than one tier, so that the checks above are of blueprints with belts of two tiers", function()
    assert(made > 0, "no blueprint of the sample was made")
    assert(mixed * 3 >= made, string.format("only %d of %d blueprints have belts of more than one tier", mixed, made))
  end)
end)
