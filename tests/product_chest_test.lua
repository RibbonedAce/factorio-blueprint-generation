-- tests/product_chest_test.lua
-- The chest the player picks for the product of a blueprint (scripts/generator/output/product_chest.lua) on the game's own prototypes: the filter of the button that
-- picks it, the chest where the one inserter of one machine drops, the ring of inserters at the end of the belt of several, the chest of every kind of blueprint
-- that makes an item, what the product does when it runs, and the blueprints that have none to give it to.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local messages_outputs = require("scripts.messages.outputs")
local options = require("scripts.core.options")
local policies = require("scripts.generator.parts.policies")
local placed = require("tests.support.placed")
local unlock = require("tests.support.unlock")

-- The chest of the tests is a wooden one: not the one the policy of the chests chooses for the chests of what a blueprint leaves over, which are other chests.
local CHEST = "wooden-chest"

-- The force with everything researched.
---@return LuaForce
local function everything()
  local force = game.forces.player
  unlock.apply(force, unlock.STATES.everything)
  return force
end

-- What a call of the generator is given to put the product into a chest of the item.
---@param item? string
---@return bpgen.GenerateOptions
local function with(item)
  return {policies = {product_chest = policies.product_chest(item or CHEST)}}
end

-- How many entities of the name the blueprint has.
---@param result bpgen.Generated
---@param name string
---@return integer
local function count(result, name)
  return placed.count(result, name)
end

-- How many inserters of the blueprint stand beside the entity, one tile away along a row or a column.
---@param result bpgen.Generated
---@param chest bpgen.Entity
---@return integer
local function inserters_beside(result, chest)
  local found = 0
  for _, entity in ipairs(result.entities) do
    if entity.name:find("inserter", 1, true) then
      found = found + (math.abs(entity.position.x - chest.position.x) + math.abs(entity.position.y - chest.position.y) == 1 and 1 or 0)
    end
  end
  return found
end

-- The first entity of the blueprint of that name.
---@param result bpgen.Generated
---@param name string
---@return bpgen.Entity
local function first_named(result, name)
  for _, entity in ipairs(result.entities) do
    if entity.name == name then
      return entity
    end
  end
  error("the blueprint has no " .. name)
end

describe("the chest of the product", function()
  test("the button that picks it offers the chests of the game, whichever kind", function()
    local chest_option
    for _, option in ipairs(options.list) do
      if option.id == "product-chest" then
        chest_option = option
      end
    end
    local items = prototypes.get_item_filtered(assert(chest_option, "no option product-chest").elem_filters)

    for _, name in ipairs({"wooden-chest", "iron-chest", "steel-chest", "passive-provider-chest", "storage-chest"}) do
      assert(items[name], name .. " is not offered")
    end
    assert(not items["transport-belt"], "an item that places a belt is offered")
  end)

  test("is where the one inserter of one machine drops, with the belt of product gone", function()
    local force = everything()

    local open = assert(generator.generate("iron-gear-wheel", 30, force))
    local result = assert(generator.generate("iron-gear-wheel", 30, force, nil, with()))

    assert(count(result, CHEST) == 1, "the blueprint has " .. count(result, CHEST) .. " chests")
    assert(inserters_beside(result, first_named(result, CHEST)) == 1, "the chest is not at the one inserter")
    assert(#result.entities == #open.entities - 3 + 1, string.format("the blueprint has %d entities, and %d without the chest", #result.entities, #open.entities))
  end)

  test("has a ring of inserters at the end of the belt that several machines put the product on", function()
    local force = everything()

    local result = assert(generator.generate("iron-gear-wheel", 600, force, nil, with()))

    local chest = first_named(result, CHEST)
    local around = inserters_beside(result, chest)
    assert(count(result, CHEST) == 1 and around >= 1 and around <= 4, string.format("%d chests, with %d inserters beside the first", count(result, CHEST), around))
  end)

  test("is sound in the real game when it is where the one inserter drops: every inserter has what it takes from and drops on", function()
    local force = everything()
    async(600)

    local result = assert(generator.generate("iron-gear-wheel", 30, force, nil, with()))

    placed.assert_sound(result)
  end)

  test("is sound in the real game at the end of the belt of several machines", function()
    local force = everything()
    async(600)

    local result = assert(generator.generate("iron-gear-wheel", 600, force, nil, with()))

    placed.assert_sound(result)
  end)

  test("gets the product when it runs, where the one inserter drops", function()
    local force = everything()
    async(3600 * 20)

    local result = assert(generator.generate("iron-gear-wheel", 30, force, nil, with()))

    placed.assert_fills_chest(result, CHEST, "iron-gear-wheel", 20)
  end)

  test("gets the product when it runs, through the ring at the end of the belt of several machines", function()
    local force = everything()
    async(3600 * 20)

    local result = assert(generator.generate("iron-gear-wheel", 600, force, nil, with()))

    placed.assert_fills_chest(result, CHEST, "iron-gear-wheel", 20)
  end)

  -- One blueprint of each kind that makes an item, at a rate that needs several machines (or plants): each is generated with the chest and has to have it, once,
  -- beside inserters, and be sound.
  for _, case in ipairs({
    {recipe = "electronic-circuit", rate = 300, kind = "belts, with the steps below it"},
    {recipe = "plastic-bar", rate = 120, kind = "plants that make an item"},
    {recipe = "uranium-processing", rate = 5, kind = "a column of centrifuges"},
    {recipe = "solid-fuel-from-light-oil", rate = 60, kind = "the oil blueprint, which makes an item"},
    {recipe = "explosives", rate = 60, kind = "a chain of plants and belts"},
    {recipe = "battery", rate = 60, kind = "a nested chain"},
    {recipe = "uranium-fuel-cell", rate = 1, kind = "belts with a part of centrifuges and pairs that make more"},
  }) do
    test(string.format("%s (%s) goes into the chest, which stands once, beside the inserters that take it there, and is sound", case.recipe, case.kind), function()
      local force = everything()
      async(600)

      local result, problem = generator.generate(case.recipe, case.rate, force, nil, with())

      assert(result, "refused: " .. serpent.line(problem, {comment = false}))
      assert(count(result, CHEST) == 1, "the blueprint has " .. count(result, CHEST) .. " chests")
      assert(inserters_beside(result, first_named(result, CHEST)) >= 1, "no inserter stands beside the chest")
      placed.assert_sound(result)
    end)
  end

  test("is not built for a recipe that makes a fluid, whose product no inserter takes", function()
    local force = everything()

    local open = assert(generator.generate("basic-oil-processing", 10, force))
    local result = assert(generator.generate("basic-oil-processing", 10, force, nil, with()))

    assert(count(result, CHEST) == 0, "the blueprint of a fluid has a chest")
    assert(#result.entities == #open.entities, "the blueprint of a fluid changed with the chest")
  end)

  test("is not built for a recipe whose machine keeps what it makes, the rocket silo", function()
    local force = everything()

    local open = assert(generator.generate("rocket-part", 1, force))
    local result = assert(generator.generate("rocket-part", 1, force, nil, with()))

    assert(count(result, CHEST) == 0, "the blueprint of the silo has a chest")
    assert(#result.entities == #open.entities, "the blueprint of the silo changed with the chest")
  end)

  test("is refused with the reason when the force has not unlocked it, as the most the blueprint makes says too", function()
    local force = everything()
    force.recipes["steel-chest"].enabled = false

    local result, problem = generator.generate("iron-gear-wheel", 30, force, nil, with("steel-chest"))
    local line = generator.max_rate_message("iron-gear-wheel", force, nil, with("steel-chest"))
    force.recipes["steel-chest"].enabled = true

    assert(result == nil, "the blueprint was made")
    assert(serpent.line(problem) == serpent.line(messages_outputs.product_chest_locked("steel-chest")), "the reason is " .. serpent.line(problem, {comment = false}))
    assert(serpent.line(line) == serpent.line(problem), "the line under the rate field is " .. serpent.line(line, {comment = false}))
  end)
end)
