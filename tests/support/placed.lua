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

-- How many ticks a minute of game time is.
local TICKS_A_MINUTE = 3600

-- Places the blueprint and runs it, with what it takes fed, until a chest of it holds the product, or `minutes` of game time have passed (a test that calls this
-- sets `async` to cover them). The belts the product could back up on are not drained, as `placed.assert_makes` does: what is in the chest came in by the
-- inserters that were drawn for it.
---@param result bpgen.Generated
---@param chest string  the name of the chest entity the product goes into
---@param product string
---@param minutes number
function placed.assert_fills_chest(result, chest, product, minutes)
  assert(result.inputs, "the blueprint does not say what comes in")
  local built = world.build(result, game.surfaces[1], game.forces.player)
  local started = game.tick
  after_ticks(2, function()
    world.find_ends(built) -- now that the game knows what the inserters of the ring take from
    on_tick(function()
      world.keep_flowing(built, product)
      for _, entity in pairs(built.placed) do
        if entity.valid and entity.name == chest and entity.get_item_count(product) >= 1 then
          log(string.format("the first %s was in the %s after %.1f minutes of game time", product, chest, (game.tick - started) / TICKS_A_MINUTE))
          world.clear(built)
          done()
          return
        end
      end
      local elapsed = game.tick - started
      if elapsed > 0 and elapsed % (10 * TICKS_A_MINUTE) == 0 then -- Factorio Test stops a run that prints nothing for 300 seconds
        log(string.format("%s: %d minutes of game time, none in the %s yet", product, elapsed / TICKS_A_MINUTE, chest))
      end
      if elapsed >= TICKS_A_MINUTE * minutes then
        error(string.format("no %s was in the %s after %d minutes of game time (the blueprint stands from tile %d,%d)", product, chest, minutes, world.ORIGIN, world.ORIGIN))
      end
    end)
  end)
end

-- Places the blueprint and runs it, with what it takes fed, until a storage tank of it holds the fluid, or `minutes` of game time have passed (a test that calls
-- this sets `async` to cover them). The fluid of the product has no belt to drain: what is in the tank came in by the pipe drawn for it.
---@param result bpgen.Generated
---@param tank string  the name of the tank entity the fluid goes into
---@param fluid string
---@param minutes number
function placed.assert_fills_tank(result, tank, fluid, minutes)
  assert(result.inputs, "the blueprint does not say what comes in")
  local built = world.build(result, game.surfaces[1], game.forces.player)
  local started = game.tick
  after_ticks(2, function()
    world.find_ends(built)
    on_tick(function()
      world.keep_flowing(built, fluid)
      for _, entity in pairs(built.placed) do
        if entity.valid and entity.name == tank and entity.get_fluid_count(fluid) > 0 then
          log(string.format("the first %s was in the %s after %.1f minutes of game time", fluid, tank, (game.tick - started) / TICKS_A_MINUTE))
          world.clear(built)
          done()
          return
        end
      end
      local elapsed = game.tick - started
      if elapsed > 0 and elapsed % (10 * TICKS_A_MINUTE) == 0 then -- Factorio Test stops a run that prints nothing for 300 seconds
        log(string.format("%s: %d minutes of game time, none in the %s yet", fluid, elapsed / TICKS_A_MINUTE, tank))
      end
      if elapsed >= TICKS_A_MINUTE * minutes then
        error(string.format("no %s was in the %s after %d minutes of game time (the blueprint stands from tile %d,%d)", fluid, tank, minutes, world.ORIGIN, world.ORIGIN))
      end
    end)
  end)
end

return placed
