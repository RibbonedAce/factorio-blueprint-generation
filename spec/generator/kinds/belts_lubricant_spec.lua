-- spec/generator/kinds/belts_lubricant_spec.lua
-- Recipes on belts that take lubricant, from the lubricant blueprint beside the column that takes it (see `config.oil_fluids`):
-- electric engine units, and the flying robot frames made of them, which also take batteries that plants make with their sulfuric
-- acid. The stand-ins of the game are those of spec/support/oil_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local oil_game = require("spec.support.oil_game")
local validator = require("spec.support.blueprint_validator")

local count_named, fake_force = builders.count_named, builders.fake_force

local function built(recipe, rate)
  _G.prototypes = oil_game.the_cracking_game()
  local result = generator.generate(recipe, rate, fake_force{})
  assert.is_not_nil(result)
  return result
end

local function recipes_in(result)
  local found = {}
  for _, entity in ipairs(result.entities) do
    if entity.recipe then
      found[entity.recipe] = true
    end
  end
  return found
end

-- The recipes the machines of a blueprint of electric engine units are set to (furnaces are set to none): those of the belts, and
-- those of the lubricant blueprint.
local ENGINE_RECIPES = {
  "copper-cable", "electronic-circuit", "iron-gear-wheel", "pipe", "engine-unit", "electric-engine-unit",
  "advanced-oil-processing", "light-oil-cracking", "lubricant", "solid-fuel-from-petroleum-gas",
}
-- A frame adds the batteries, their sulfuric acid, its sulfur and the petroleum gas of that, which advanced oil processing makes with the heavy oil
-- cracked into light oil (the light oil is cracked into the gas in the lubricant blueprint as well).
local FRAME_RECIPES = {"flying-robot-frame", "battery", "sulfuric-acid", "sulfur", "heavy-oil-cracking"}

local function set_of(...)
  local set = {}
  for _, list in ipairs({...}) do
    for _, name in ipairs(list) do
      set[name] = true
    end
  end
  return set
end

describe("a recipe on belts that takes lubricant from the lubricant blueprint beside its column", function()
  for _, case in ipairs({
    -- the lane of iron plates of the steel: 450 a minute, 5 for each steel plate (the cables of the circuits are on both lanes, which makes 150)
    {recipe = "electric-engine-unit", rates = {1, 20, 90}, most = "90", recipes = set_of(ENGINE_RECIPES)},
    {recipe = "flying-robot-frame", rates = {1, 20, 90}, most = "90", recipes = set_of(ENGINE_RECIPES, FRAME_RECIPES)},
  }) do
    for _, rate in ipairs(case.rates) do
      it("builds a " .. case.recipe .. " blueprint that passes the validator, with the rate " .. rate, function()
        local result = built(case.recipe, rate)

        assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
      end)
    end

    it("names the most " .. case.recipe .. " it makes", function()
      _G.prototypes = oil_game.the_cracking_game()

      assert.are.same({"blueprint-generation.max-rate", case.most}, generator.max_rate_message(case.recipe, fake_force{}))
    end)

    it("holds every step of " .. case.recipe .. ", the lubricant blueprint among them", function()
      assert.are.same(case.recipes, recipes_in(built(case.recipe, 20)))
    end)

    it("takes ores and coal on belts and water and crude oil by a pump each for " .. case.recipe .. ", and no lubricant", function()
      local result = built(case.recipe, 20)

      local amounts = oil_game.taken(result)
      for _, name in ipairs({"iron-ore", "copper-ore", "coal", "water", "crude-oil"}) do
        assert.is_not_nil(amounts[name], name)
      end
      assert.is_nil(amounts.lubricant)
      assert.are.equal(2, count_named(result.entities, "pump"))
    end)
  end
end)

-- The same with the assembling machine 3 in the game: once the force has unlocked it, it makes the steps on belts in place of the second, and the
-- blueprint with its pipes, inserters and power is as sound as before.
describe("a recipe on belts that takes lubricant, in a game with the assembling machine 3", function()
  local function built_with_third(recipe, rate, force)
    _G.prototypes = oil_game.the_cracking_game{machines = oil_game.machines_with_assembler_3()}
    local result = generator.generate(recipe, rate, force or fake_force{})
    assert.is_not_nil(result)
    return result
  end

  for _, rate in ipairs({1, 20, 90}) do
    it("builds an electric engine unit blueprint with the assembling machine 3 that passes the validator, with the rate " .. rate, function()
      local result = built_with_third("electric-engine-unit", rate)

      assert.are.same({true, 0}, {count_named(result.entities, "assembling-machine-3") > 0, count_named(result.entities, "assembling-machine-2")})
      assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
    end)
  end

  it("builds a flying robot frame blueprint with the assembling machine 3 that passes the validator", function()
    local result = built_with_third("flying-robot-frame", 20)

    assert.is_true(count_named(result.entities, "assembling-machine-3") > 0)
    assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
  end)

  it("builds with the assembling machine 2 when the force has not unlocked the third", function()
    local result = built_with_third("electric-engine-unit", 20, fake_force{locked = {"assembling-machine-3"}})

    assert.are.same({0, true}, {count_named(result.entities, "assembling-machine-3"), count_named(result.entities, "assembling-machine-2") > 0})
  end)
end)

-- What is made of those: the robots take frames (with the advanced circuits of the logistic one, whose plastic has petroleum gas of its own), the
-- equipment takes electric engine units and processing units, whose acid chain has its own too. Every part with petroleum gas is a system of its
-- own (`oil_game.named_by_system`).
describe("a recipe made of electric engine units or flying robot frames", function()
  for _, case in ipairs({
    {recipe = "construction-robot", most = "90", rate = 20, extra = {"construction-robot"}},
    {recipe = "logistic-robot", most = "90", rate = 20,extra = {"logistic-robot", "advanced-circuit", "plastic-bar"}},
    {recipe = "exoskeleton-equipment", most = "2.25", rate = 0.5, extra = {"exoskeleton-equipment", "processing-unit", "advanced-circuit", "plastic-bar"}},
    {recipe = "power-armor", most = "0.56", rate = 0.1, extra = {"power-armor", "processing-unit", "advanced-circuit", "plastic-bar"}},
  }) do
    it("builds a " .. case.recipe .. " blueprint that passes the validator, with each part's petroleum gas apart", function()
      local result = built(case.recipe, case.rate)

      assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
    end)

    it("names the most " .. case.recipe .. " it makes", function()
      _G.prototypes = oil_game.the_cracking_game()

      assert.are.same({"blueprint-generation.max-rate", case.most}, generator.max_rate_message(case.recipe, fake_force{}))
    end)

    it("holds the lubricant blueprint and the parts " .. case.recipe .. " takes", function()
      local found = recipes_in(built(case.recipe, case.rate))

      for _, name in ipairs(case.extra) do
        assert.is_true(found[name], name)
      end
      assert.is_true(found["electric-engine-unit"] == true or found["flying-robot-frame"] == true)
      assert.is_true(found["lubricant"])
    end)
  end
end)

-- Utility science takes flying robot frames, processing units and low density structures (copper plates, steel plates and plastic bar): every
-- chain above and more, so wide that its water and crude oil come further east than a pipeline may span.
describe("the utility science pack", function()
  local amount_of = builders.amount_of

  local function utility_game()
    local items = {table.unpack(oil_game.ITEMS)}
    items[#items + 1], items[#items + 2] = "low-density-structure", "utility-science-pack"
    return oil_game.the_cracking_game{items = items, recipes = builders.merged(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES), {
      ["low-density-structure"] = builders.a_recipe{
        energy = 15, ingredients = {amount_of(20, "copper-plate"), amount_of(2, "steel-plate"), amount_of(5, "plastic-bar")},
        products = {amount_of(1, "low-density-structure")},
      },
      ["utility-science-pack"] = builders.a_recipe{
        energy = 21, ingredients = {amount_of(3, "low-density-structure"), amount_of(2, "processing-unit"), amount_of(1, "flying-robot-frame")},
        products = {amount_of(3, "utility-science-pack")},
      },
    })}
  end

  -- The catalog entry of a machine of the sulfuric acid of one system: the chemical plants of the acid and the battery, and the assembling
  -- machine of the processing units, which takes it in the middle of the side it faces.
  local function acid_entry(catalog, name, system)
    local entry = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_connections = {acid = {{x = 1, y = -1}}}}
    for key, value in pairs(catalog[name] and catalog[name].fluid_connections and catalog[name] or {}) do
      entry[key] = value
    end
    entry.networks = {acid = "acid#" .. system}
    return entry
  end

  -- The systems of the sulfuric acid told apart, as `oil_game.named_by_system` tells those of the oils: the processing units have a chain of
  -- their own and so do the batteries, and a plant of the acid after a machine that takes it starts the next one (the validator would report
  -- a system named wrong).
  local function acid_apart(named, catalog)
    local ordered = {table.unpack(named)}
    table.sort(ordered, function(first, second) return first.entity_number < second.entity_number end)
    local system, taken = 1, false
    for _, entity in ipairs(ordered) do
      local takes = entity.recipe == "processing-unit" or entity.name == "battery-plant"
      if entity.name == "acid-plant" and taken then
        system, taken = system + 1, false
      end
      if takes or entity.name == "acid-plant" then
        local name = entity.name .. "~" .. system
        catalog[name] = catalog[name] or acid_entry(catalog, entity.name, system)
        entity.name, taken = name, taken or takes
      end
    end
    return named, catalog
  end

  local function checked(rate)
    _G.prototypes = utility_game()
    local result = generator.generate("utility-science-pack", rate, fake_force{})
    assert.is_not_nil(result)
    return result, validator.validate(acid_apart(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
  end

  for _, rate in ipairs({1, 20}) do
    it("builds a blueprint that passes the validator, with each part's petroleum gas and acid apart, at " .. rate, function()
      local _, problems = checked(rate)

      assert.are.same({}, problems)
    end)
  end

  it("has a pump along the water and along the crude oil, besides the one each comes in by", function()
    local result = checked(1)

    assert.are.equal(4, count_named(result.entities, "pump"))
  end)

  it("takes ores and coal on belts and water and crude oil by a pump, and no other fluid", function()
    local result = checked(1)

    local amounts = oil_game.taken(result)
    for _, name in ipairs({"iron-ore", "copper-ore", "coal", "water", "crude-oil"}) do
      assert.is_not_nil(amounts[name], name)
    end
    assert.is_nil(amounts.lubricant)
    assert.is_nil(amounts["sulfuric-acid"])
  end)
end)
