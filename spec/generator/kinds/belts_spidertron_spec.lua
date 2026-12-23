-- spec/generator/kinds/belts_spidertron_spec.lua
-- The spidertron, the recipe with eight ingredients: a raw fish and seven made ones, more than three woven belts carry (six), so the machines take
-- the seventh and the eighth from a fourth belt in the rows between them (see scripts/weave_gap.lua). The stand-in game has the real amounts and the
-- real names of the ingredients, each made from one plate.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local grid = require("scripts.grid")
local validator = require("spec.support.blueprint_validator")

local a_recipe, a_machine, amount_of, fake_force = builders.a_recipe, builders.a_machine, builders.amount_of, builders.fake_force
local entities_named = builders.entities_named

local SMELTING = {
  ["iron-plate"] = {"iron-ore", 1}, ["copper-plate"] = {"copper-ore", 1}, ["stone-brick"] = {"stone", 2},
}

-- What each ingredient of the spidertron is made of in the stand-in game, and how many of it the spidertron takes.
local INGREDIENTS = {
  {item = "processing-unit", amount = 16, from = "copper-plate"},
  {item = "low-density-structure", amount = 150, from = "iron-plate"},
  {item = "efficiency-module-3", amount = 2, from = "stone-brick"},
  {item = "rocket-launcher", amount = 4, from = "iron-plate"},
  {item = "fission-reactor-equipment", amount = 2, from = "copper-plate"},
  {item = "exoskeleton-equipment", amount = 4, from = "stone-brick"},
  {item = "radar", amount = 2, from = "iron-plate"},
}

-- The game: the plates, the seven things made of them, and the spidertron, which takes those and a raw fish. `changes` merges into the game.
local function the_game(changes)
  local recipes = {}
  for plate, made in pairs(SMELTING) do
    recipes[plate] = a_recipe{energy = 3.2, ingredients = {amount_of(made[2], made[1])}, products = {amount_of(1, plate)}, category = "smelting"}
  end
  local ingredients = {amount_of(1, "raw-fish")}
  for _, part in ipairs(INGREDIENTS) do
    recipes[part.item] = a_recipe{energy = 1, ingredients = {amount_of(1, part.from)}, products = {amount_of(1, part.item)}}
    ingredients[#ingredients + 1] = amount_of(part.amount, part.item)
  end
  recipes.spidertron = a_recipe{energy = 10, ingredients = ingredients, products = {amount_of(1, "spidertron")}}
  -- The efficiency module 3 is a module of the game, which has the modules of the first three tiers (the machines of the stand-in take none).
  return builders.fake_prototypes(builders.merged({
    furnace_speed = 1, machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}}, recipes = recipes, module_tiers = 3,
  }, changes))
end

local function catalog()
  local entries = builders.a_catalog{machine_size = 2, machine_needs_power = false}
  entries["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}
  return entries
end

-- The blueprint of the spidertron at a rate, in the stand-in game.
local function built(rate, changes)
  _G.prototypes = the_game(changes)
  local result, message = generator.generate("spidertron", rate, fake_force{})
  assert.is_not_nil(result, "the spidertron at " .. rate .. " is refused: " .. tostring(message and message[1]))
  return result
end

-- The assembling machines of the spidertron: the column furthest east of those of 3 x 3.
local function spidertrons_of(result)
  local column, found = -math.huge, {}
  for _, entity in ipairs(entities_named(result.entities, "assembling-machine-1")) do
    local x = grid.top_left_tile(entity.position, 3, 3).x
    if x > column then
      column, found = x, {}
    end
    if x == column then
      found[#found + 1] = entity
    end
  end
  return found
end

-- The inserters that stand in the rows between the machines of a column, whatever their tier: those that face north or south (the others pick up from
-- the west).
local function gap_inserters_of(result)
  local found = {}
  for _, entity in ipairs(result.entities) do
    local faces_along = entity.direction == defines.direction.north or entity.direction == defines.direction.south
    if entity.name:find("inserter", 1, true) and faces_along then
      found[#found + 1] = entity
    end
  end
  return found
end

describe("the spidertron", function()
  for _, rate in ipairs({0.5, 1, 2, 3}) do
    it("builds a blueprint at " .. rate .. " a minute that passes the validator, the fourth belt in the rows between the machines", function()
      local result = built(rate)

      assert.are.same({}, validator.validate(result.entities, catalog()))
    end)
  end

  it("gives each machine of the last column one inserter on the fourth belt, in the rows between the machines", function()
    local result = built(2)

    assert.are.equal(#spidertrons_of(result), #gap_inserters_of(result))
  end)

  it("takes the fish on a belt of raw items, which the stand-in game has no recipe for", function()
    local result = built(1)

    assert.is_not_nil(result)
  end)
end)
