-- tests/product_tank_test.lua
-- The storage tank the player picks for a fluid a blueprint makes (scripts/generator/output/product_tank.lua) on the game's own prototypes: the filter of the button that
-- picks it, the tank at the end of the pipe of the product of every kind of blueprint that makes a fluid, the fluid reaching it when it runs, and the blueprints
-- that have no pipe of product to give it to.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local messages_outputs = require("scripts.messages.outputs")
local options = require("scripts.core.options")
local policies = require("scripts.generator.parts.policies")
local placed = require("tests.support.placed")
local unlock = require("tests.support.unlock")

local TANK = "storage-tank"

-- The force with everything researched.
---@return LuaForce
local function everything()
  local force = game.forces.player
  unlock.apply(force, unlock.STATES.everything)
  return force
end

-- What a call of the generator is given to put the fluid of the product into the tank.
---@return bpgen.GenerateOptions
local function with()
  return {policies = {product_tank = policies.product_tank(TANK)}}
end

-- The recipes that make a fluid, one for each kind of blueprint that has a pipe of product: the row of refineries, the crackings, the plants of the acid and the
-- recipe that empties a barrel. Each with a rate small enough for any force, and the fluid.
local KINDS = {
  {recipe = "basic-oil-processing", rate = 10, fluid = "petroleum-gas"},
  {recipe = "light-oil-cracking", rate = 100, fluid = "petroleum-gas"},
  {recipe = "heavy-oil-cracking", rate = 100, fluid = "light-oil"},
  {recipe = "sulfuric-acid", rate = 100, fluid = "sulfuric-acid"},
  {recipe = "empty-water-barrel", rate = 600, fluid = "water"},
  {recipe = "empty-sulfuric-acid-barrel", rate = 200, fluid = "sulfuric-acid"},
  {recipe = "lubricant", rate = 100, fluid = "lubricant"},
}

describe("the tank of the product", function()
  test("the button that picks it offers the storage tank of the game", function()
    local tank_option
    for _, option in ipairs(options.list) do
      if option.id == "product-tank" then
        tank_option = option
      end
    end
    local items = prototypes.get_item_filtered(assert(tank_option, "no option product-tank").elem_filters)

    assert(items[TANK], TANK .. " is not offered")
    assert(not items["wooden-chest"], "a chest is offered for a tank")
  end)

  for _, kind in ipairs(KINDS) do
    test("is at the end of the pipe of " .. kind.recipe .. ", whose fluid it takes, and the blueprint is sound", function()
      local force = everything()
      async(3600)

      local open = assert(generator.generate(kind.recipe, kind.rate, force))
      local result = assert(generator.generate(kind.recipe, kind.rate, force, nil, with()))

      local tanks, pipes = placed.count(result, TANK), placed.count(result, "pipe") - placed.count(open, "pipe")
      assert(tanks == 1, string.format("%d tanks, not one", tanks))
      assert(pipes >= 0, "the pipes of the blueprint are fewer with the tank")
      assert(placed.count(open, TANK) == 0, "the blueprint had a tank without it being asked for")
      placed.assert_sound(result)
    end)
  end

  test("gets the fluid when the row of refineries runs", function()
    local force = everything()
    async(3600 * 20)

    local result = assert(generator.generate("basic-oil-processing", 10, force, nil, with()))

    placed.assert_fills_tank(result, TANK, "petroleum-gas", 20)
  end)

  test("gets the fluid when the recipe that empties a barrel runs", function()
    local force = everything()
    async(3600 * 20)

    local result = assert(generator.generate("empty-water-barrel", 600, force, nil, with()))

    placed.assert_fills_tank(result, TANK, "water", 20)
  end)

  test("is not built for a recipe that makes an item, whose product leaves on a belt", function()
    local force = everything()

    local open = assert(generator.generate("electronic-circuit", 30, force))
    local result = assert(generator.generate("electronic-circuit", 30, force, nil, with()))

    assert(placed.count(result, TANK) == 0, "the blueprint of an item has a tank")
    assert(#result.entities == #open.entities, "the blueprint of an item changed with the tank")
  end)

  test("is refused with the reason when the force has not unlocked it, as the most the blueprint makes says too", function()
    local force = everything()
    force.recipes[TANK].enabled = false

    local result, problem = generator.generate("basic-oil-processing", 10, force, nil, with())
    local line = generator.max_rate_message("basic-oil-processing", force, nil, with())
    force.recipes[TANK].enabled = true

    assert(result == nil, "the blueprint was made")
    assert(serpent.line(problem) == serpent.line(messages_outputs.product_tank_locked(TANK)), "the reason is " .. serpent.line(problem, {comment = false}))
    assert(serpent.line(line) == serpent.line(problem), "the line under the rate field is " .. serpent.line(line, {comment = false}))
  end)
end)
