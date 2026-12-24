-- tests/oracle_test.lua
-- That the oracle of tests/support/oracle.lua can fail: a blueprint is placed, one kind of thing is taken away from it, and the oracle has to name
-- what that breaks. A check that never fails would let the cover of tests/generation_test.lua pass whatever the generator built.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local oracle = require("tests.support.oracle")
local unlock = require("tests.support.unlock")
local world = require("tests.support.world")

-- Places a blueprint, takes away the entities `remove` picks, and gives the oracle's problems two ticks later to `check`, with the blueprint gone.
---@param recipe string
---@param rate number
---@param remove? fun(entity: LuaEntity): boolean  nothing is taken away without it
---@param check fun(problems: string[])
local function broken(recipe, rate, remove, check)
  async(600)
  local force, surface = game.forces.player, game.surfaces[1]
  unlock.apply(force, unlock.STATES.everything)
  local result = assert(generator.generate(recipe, rate, force))
  local built = world.build(result, surface, force)
  if remove then
    local taken = 0
    for number, entity in pairs(built.placed) do
      if remove(entity) then
        entity.destroy()
        built.placed[number] = nil
        taken = taken + 1
      end
    end
    assert(taken > 0, "the blueprint of " .. recipe .. " has nothing of the kind to take away")
  end
  after_ticks(2, function()
    local problems = oracle.problems(built)
    world.clear(built)
    check(problems)
    done()
  end)
end

-- Whether any problem has this text in it.
---@param problems string[]
---@param text string
local function names(problems, text)
  for _, problem in ipairs(problems) do
    if problem:find(text, 1, true) then
      return true
    end
  end
  return false
end

describe("the oracle", function()
  test("is clean on a blueprint that is whole", function()
    broken("iron-plate", 30, nil, function(problems)
      assert(#problems == 0, "problems: " .. serpent.line(problems, {comment = false}))
    end)
  end)

  test("names an inserter with nothing to take from", function()
    broken("iron-plate", 30, function(entity) return entity.type == "transport-belt" end, function(problems)
      assert(names(problems, "has nothing to take from"), "problems: " .. serpent.line(problems, {comment = false}))
    end)
  end)

  test("names what is off the powered network", function()
    broken("iron-plate", 30, function(entity) return entity.type == "electric-pole" end, function(problems)
      assert(names(problems, "is not on the powered network"), "problems: " .. serpent.line(problems, {comment = false}))
    end)
  end)

  test("names a machine whose fluid box has no pipe", function()
    broken("plastic-bar", 30, function(entity) return entity.type == "pipe" or entity.type == "pipe-to-ground" end, function(problems)
      assert(names(problems, "is joined to no pipe"), "problems: " .. serpent.line(problems, {comment = false}))
    end)
  end)

  test("names an underground belt that has lost its other end", function()
    local recipe, rate -- the first of these whose blueprint has an underground belt
    local force = game.forces.player
    unlock.apply(force, unlock.STATES.everything)
    for _, candidate in ipairs({{"copper-cable", 2160}, {"logistic-science-pack", 26.5}, {"production-science-pack", 272}, {"electronic-circuit", 600}}) do
      local result = generator.generate(candidate[1], candidate[2], force)
      for _, entity in ipairs(result and result.entities or {}) do
        if entity.name:find("underground-belt", 1, true) then
          recipe, rate = candidate[1], candidate[2]
          break
        end
      end
      if recipe then
        break
      end
    end
    assert(recipe, "none of the candidate blueprints has an underground belt")
    broken(recipe, rate, function(entity)
      return entity.type == "underground-belt" and entity.belt_to_ground_type == "output"
    end, function(problems)
      assert(names(problems, "has no other end"), "problems: " .. serpent.line(problems, {comment = false}))
    end)
  end)
end)
