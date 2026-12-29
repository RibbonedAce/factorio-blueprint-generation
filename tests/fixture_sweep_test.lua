-- tests/fixture_sweep_test.lua
-- The audit of a game that other mods have changed (the fixtures of tests/fixtures/, see "Games that other mods change" in DEVELOPMENT.md): every recipe the
-- picker offers is generated for a force that has researched everything, at 0.01 a minute and at the most the generator says the recipe can make, and each
-- either gives a blueprint or is refused with a message. None may stop the generator: a recipe that does is a bug in the code that reads the game, not a
-- case to leave out. control.lua lists this file only when a fixture is active.
---@diagnostic disable: undefined-global  -- describe, test, before_each ... are the globals of Factorio Test

local generator = require("scripts.generator")
local recipes = require("scripts.generator.recipes.unlocked")
local unlock = require("tests.support.unlock")

-- Generates the recipe, as a line that says how it stopped, or nil when it was built or refused.
---@param name string
---@param rate number
---@param force LuaForce
---@return string|nil
local function stopped_at(name, rate, force)
  local ok, result, message = pcall(generator.generate, name, rate, force)
  if not ok then
    return name .. " at " .. rate .. ": " .. tostring(result)
  end
  if not result and not message then
    return name .. " at " .. rate .. ": neither a blueprint nor a message"
  end
  return nil
end

-- What a fixture does to one recipe, so a fixture that changed nothing cannot pass the sweep: the recipe is built (`built`) or refused with a message that
-- starts with `refused`, and the blueprint has no entity named `without`.
---@type table<string, {recipe: string, rate: number, built?: boolean, refused?: string, without?: string}[]>
local OUTCOMES = {
  ["bpgen-fixture-no-oil"] = {
    {recipe = "plastic-bar", rate = 1, refused = "blueprint-generation.error-"},
    {recipe = "iron-gear-wheel", rate = 1, built = true},
  },
  ["bpgen-fixture-no-uranium"] = {
    {recipe = "uranium-fuel-cell", rate = 1, refused = "blueprint-generation.error-"},
    {recipe = "iron-gear-wheel", rate = 1, built = true},
  },
  ["bpgen-fixture-no-barrels"] = {
    {recipe = "water-barrel", rate = 1, refused = "blueprint-generation.error-"},
    {recipe = "empty-water-barrel", rate = 1, refused = "blueprint-generation.error-"},
  },
  ["bpgen-fixture-no-long-inserter"] = {
    {recipe = "engine-unit", rate = 1, built = true, without = "long-handed-inserter"},
  },
  ["bpgen-fixture-short-underground"] = {
    {recipe = "spidertron", rate = 0.01, refused = "blueprint-generation.error-"},
    {recipe = "iron-gear-wheel", rate = 1, built = true},
  },
}

for fixture, outcomes in pairs(OUTCOMES) do
  if script.active_mods[fixture] then
    describe("the game of " .. fixture, function()
      for _, outcome in ipairs(outcomes) do
        test(outcome.recipe .. " at " .. outcome.rate .. " is " .. (outcome.built and "built" or "refused with a message"), function()
          local force = game.forces.player
          force.research_all_technologies()
          local result, message = generator.generate(outcome.recipe, outcome.rate, force)
          if outcome.built then
            assert(result, "refused: " .. serpent.line(message, {comment = false}))
            for _, entity in ipairs(result.entities) do
              assert(entity.name ~= outcome.without, "the blueprint has a " .. tostring(outcome.without))
            end
          else
            assert(not result, "built, and the game cannot make it")
            local key = type(message) == "table" and message[1] or tostring(message)
            assert(key:sub(1, #outcome.refused) == outcome.refused, "refused with " .. serpent.line(message, {comment = false}))
          end
        end)
      end
    end)
  end
end

-- The states the sweep is run in: everything researched, and the first belts and the small pole only (whose wire reaches least, so the poles of big machines
-- need the most bridges).
local STATES = {"everything", "a"}

for _, state in ipairs(STATES) do
  describe("every recipe of a game that other mods have changed (state " .. state .. ")", function()
    test("is generated, or refused with a message, at 0.01 a minute", function()
      local force = game.forces.player
      unlock.apply(force, unlock.STATES[state])
      local stopped = {}
      for _, name in ipairs(recipes.unlocked(force)) do
        stopped[#stopped + 1] = stopped_at(name, 0.01, force)
      end
      for _, line in ipairs(stopped) do
        log("STOPPED " .. line)
      end
      assert(#stopped == 0, #stopped .. " recipes stopped the generator; the first: " .. tostring(stopped[1]))
    end)

    test("is generated, or refused with a message, at the most it makes", function()
      local force = game.forces.player
      unlock.apply(force, unlock.STATES[state])
      local stopped = {}
      for _, name in ipairs(recipes.unlocked(force)) do
        local ok, message = pcall(generator.max_rate_message, name, force)
        if not ok then
          stopped[#stopped + 1] = name .. " (the most it makes): " .. tostring(message)
        elseif type(message) == "table" and message[1] == "blueprint-generation.max-rate" then
          stopped[#stopped + 1] = stopped_at(name, tonumber(message[2]) --[[@as number]], force)
        end
      end
      for _, line in ipairs(stopped) do
        log("STOPPED " .. line)
      end
      assert(#stopped == 0, #stopped .. " recipes stopped the generator; the first: " .. tostring(stopped[1]))
    end)
  end)
end
