-- tests/support/placed.lua
-- What the tests of the fixtures (tests/fixtures/) ask of a blueprint that uses a machine the base game does not have: it is placed in the real game and
-- powered, and checked as the cover checks one (tests/support/oracle.lua, and the validator of the specs for a blueprint with no fluid), and then run with
-- ticks, belts fed, until its product has been made once (tests/support/flow.lua).
---@diagnostic disable: undefined-global  -- after_ticks, done ... are the globals of Factorio Test

local validator = require("spec.support.blueprint_validator")
local catalog = require("tests.support.catalog")
local flow = require("tests.support.flow")
local oracle = require("tests.support.oracle")
local world = require("tests.support.world")

local placed = {}

-- How many entities of a name a blueprint has.
---@param result bpgen.Generated
---@param name string
---@return integer
function placed.count(result, name)
  local count = 0
  for _, entity in ipairs(result.entities) do
    if entity.name == name then
      count = count + 1
    end
  end
  return count
end

-- Places the blueprint, waits for the game to work out what the inserters take from and drop on, asserts that nothing is wrong with it, and removes it.
-- Call it inside a test with `async` set; it calls `then_do` when the check has passed (to check another blueprint), or `done` when there is none.
---@param result bpgen.Generated
---@param then_do? fun()
function placed.assert_sound(result, then_do)
  local built = world.build(result, game.surfaces[1], game.forces.player)
  after_ticks(2, function()
    local problems = oracle.problems(built)
    if not catalog.has_fluid(result.entities) then
      for _, found in ipairs(validator.validate(result.entities, catalog.of(result.entities))) do
        problems[#problems + 1] = "validator: " .. found
      end
    end
    world.clear(built)
    assert(#problems == 0, string.format("%d problems, the first: %s", #problems, tostring(problems[1])))
    if then_do then
      then_do()
    else
      done()
    end
  end)
end

-- Places the blueprint and runs it, with what it takes fed, until the product has been made once or `minutes` of game time have passed (a test that
-- calls this sets `async` to cover them).
---@param result bpgen.Generated
---@param product string
---@param minutes number
function placed.assert_makes(result, product, minutes)
  assert(result.inputs, "the blueprint does not say what comes in")
  local built = world.build(result, game.surfaces[1], game.forces.player)
  flow.until_product(built, product, false, minutes)
end

return placed
