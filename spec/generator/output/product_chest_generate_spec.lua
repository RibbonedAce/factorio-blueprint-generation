-- spec/generator/output/product_chest_generate_spec.lua
-- The blueprint of a recipe with the chest the player picked for its product (see scripts/generator/output/product_chest.lua), made by the generator on the
-- stand-in game: the chest where the one inserter drops, the ring of inserters for more, the warning when four of them move less than the blueprint makes, and
-- the chests that cannot be used.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local grid = require("scripts.core.grid")
local messages_outputs = require("scripts.messages.outputs")
local policies = require("scripts.generator.parts.policies")

local a_recipe, a_machine, amount_of, fake_force = builders.a_recipe, builders.a_machine, builders.amount_of, builders.fake_force
local count_named, entities_named = builders.count_named, builders.entities_named

-- The game: a recipe of pipes in assembling machines that make 60 a minute each, belts of the three tiers to carry what many make, and the chests.
local function game(changes)
  _G.prototypes = builders.fake_prototypes(builders.merged({
    machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}}, fast_belts = true, express_belts = true,
    recipes = {["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}},
  }, changes))
  for _, name in ipairs({"iron-chest", "steel-chest"}) do
    prototypes.item[name] = {name = name, fuel_categories = {}, place_result = prototypes.entity[name]}
  end
end

---@return bpgen.GenerateOptions
local function with_chest(item)
  return {policies = {product_chest = policies.product_chest(item or "iron-chest")}}
end

-- Whether a message has the key somewhere in it, in the messages inside it too.
local function mentions(message, key)
  if message == key then
    return true
  end
  if type(message) ~= "table" then
    return false
  end
  for _, part in ipairs(message) do
    if mentions(part, key) then
      return true
    end
  end
  return false
end

-- The tile of an entity.
local function tile_of(entity)
  return grid.top_left_tile(entity.position)
end

-- How many inserters stand beside the tile, one tile away along a row or a column.
local function inserters_beside(entities, tile)
  local found = 0
  for _, entity in ipairs(entities) do
    if entity.name:find("inserter", 1, true) then
      local at = tile_of(entity)
      found = found + (math.abs(at.x - tile.x) + math.abs(at.y - tile.y) == 1 and 1 or 0)
    end
  end
  return found
end

describe("the chest of the product", function()
  it("is not built when the player picks none, which leaves the belt of product open", function()
    game()

    local generated = generator.generate("pipe", 30, fake_force{})

    assert.are.equal(0, count_named(generated.entities, "iron-chest"))
  end)

  it("is where the one inserter of the one machine drops, with no belt of product", function()
    game()

    local open = generator.generate("pipe", 30, fake_force{})
    local generated = generator.generate("pipe", 30, fake_force{}, nil, with_chest())

    local chest = entities_named(generated.entities, "iron-chest")[1]
    assert.are.equal(1, count_named(generated.entities, "iron-chest"))
    assert.are.equal(1, inserters_beside(generated.entities, tile_of(chest)))
    assert.are.equal(count_named(open.entities, "express-transport-belt") - 3, count_named(generated.entities, "express-transport-belt")) -- the belt of the machine's three rows
  end)

  it("is the chest the player picked, whichever it is", function()
    game()

    local generated = generator.generate("pipe", 30, fake_force{}, nil, with_chest("steel-chest"))

    assert.are.equal(1, count_named(generated.entities, "steel-chest"))
    assert.are.equal(0, count_named(generated.entities, "iron-chest"))
  end)

  it("has a ring of inserters round it at the end of the belt when several machines put the product on it", function()
    game()

    local generated = generator.generate("pipe", 300, fake_force{}, nil, with_chest())

    local chest = entities_named(generated.entities, "iron-chest")[1]
    local around = inserters_beside(generated.entities, tile_of(chest))
    assert.are.equal(1, count_named(generated.entities, "iron-chest"))
    assert.is_true(around >= 2 and around <= 4)
  end)

  it("is put where the belt of product ends, one chest with the belt going on to it", function()
    game()

    local open = generator.generate("pipe", 300, fake_force{})
    local generated = generator.generate("pipe", 300, fake_force{}, nil, with_chest())

    assert.is_true(count_named(generated.entities, "express-transport-belt") > count_named(open.entities, "express-transport-belt"))
  end)

  it("does not warn when its inserters move what the blueprint makes", function()
    game()

    local generated = generator.generate("pipe", 300, fake_force{}, nil, with_chest())

    assert.is_false(mentions(generated.message, "blueprint-generation.chest-too-slow"))
  end)

  it("warns when four inserters move less than the blueprint makes, and still makes the blueprint", function()
    game()

    local generated = generator.generate("pipe", 900, fake_force{}, nil, with_chest())

    local chest = entities_named(generated.entities, "iron-chest")[1]
    assert.are.equal(4, inserters_beside(generated.entities, tile_of(chest)))
    assert.is_true(mentions(generated.message, "blueprint-generation.chest-too-slow"))
  end)

  it("takes the bulk inserter when the force has it, for no more inserters round the chest than without it", function()
    game()
    local without = generator.generate("pipe", 300, fake_force{}, nil, with_chest())
    local without_around = inserters_beside(without.entities, tile_of(entities_named(without.entities, "iron-chest")[1]))
    game({bulk_inserter = true, inserter_stacks = {["bulk-inserter"] = {built_in = 1}}})

    local open = generator.generate("pipe", 300, fake_force{})
    local generated = generator.generate("pipe", 300, fake_force{}, nil, with_chest())

    local around = inserters_beside(generated.entities, tile_of(entities_named(generated.entities, "iron-chest")[1]))
    assert.is_true(count_named(generated.entities, "bulk-inserter") > count_named(open.entities, "bulk-inserter"))
    assert.is_true(around <= without_around)
  end)

  it("is refused with the reason when it is more than a tile", function()
    game()
    prototypes.entity["iron-chest"].tile_width, prototypes.entity["iron-chest"].tile_height = 2, 2

    local generated, message = generator.generate("pipe", 30, fake_force{}, nil, with_chest())

    assert.is_nil(generated)
    assert.are.same(messages_outputs.product_chest_size("iron-chest"), message)
  end)

  it("is refused with the reason when the force has not unlocked it", function()
    game()

    local generated, message = generator.generate("pipe", 30, fake_force{locked = {"iron-chest"}}, nil, with_chest())

    assert.is_nil(generated)
    assert.are.same(messages_outputs.product_chest_locked("iron-chest"), message)
  end)

  it("shows the refusal as the most the blueprint makes does, under the rate field", function()
    game()

    local line = generator.max_rate_message("pipe", fake_force{locked = {"iron-chest"}}, nil, with_chest())

    assert.are.same(messages_outputs.product_chest_locked("iron-chest"), line)
  end)
end)
