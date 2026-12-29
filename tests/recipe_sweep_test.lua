-- tests/recipe_sweep_test.lua
-- A dev tool, not a check (it is not in the list of control.lua): makes the cases of tests/recipe_cases.lua, the second layer of the cover: every
-- recipe the window offers to a force that has researched everything, at about 15 % of the most the generator says it makes, at that most, and a little
-- above it (refused, which puts the most into the golden file as the message says it). A recipe the generator says no most of is asked for at the
-- rate 1, once. The cover of tests/cases.lua is of the generator's features across the states of research; this one is of the recipes, so that no recipe
-- is left to the specs of its kind alone. It writes `recipe-cases.lua` into the `script-output` folder of the Factorio Test data folder.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local recipes = require("scripts.generator.recipes.unlocked")
local unlock = require("tests.support.unlock")

-- A number as the cases write it: three significant digits.
local function rounded(value)
  return tonumber(string.format("%.3g", value))
end

describe("the cases of every recipe", function()
  test("are written", function()
    local force = game.forces.player
    unlock.apply(force, unlock.STATES["everything"])
    local lines = {"-- tests/recipe_cases.lua\n-- Made by tests/recipe_sweep_test.lua: every recipe on offer to a force that has researched everything (see that file).\nreturn {\n"}
    for _, recipe in ipairs(recipes.unlocked(force)) do
      local message = generator.max_rate_message(recipe, force)
      local most = type(message) == "table" and message[1] == "blueprint-generation.max-rate" and tonumber(message[2])
      local entries = {}
      if most then
        entries[#entries + 1] = {rate = rounded(most * 0.15), built = true}
        entries[#entries + 1] = {rate = most, built = true, unplaced = true}
        entries[#entries + 1] = {rate = rounded(most * 1.05), built = false}
      else
        entries[1] = {rate = 1, built = false}
      end
      for _, entry in ipairs(entries) do
        lines[#lines + 1] = string.format("  {state = \"everything\", recipe = %q, rate = %s, built = %s%s},\n", recipe, tostring(entry.rate), tostring(entry.built),
          entry.unplaced and ", unplaced = true" or "")
      end
    end
    lines[#lines + 1] = "}\n"
    helpers.write_file("recipe-cases.lua", table.concat(lines))
  end)
end)
