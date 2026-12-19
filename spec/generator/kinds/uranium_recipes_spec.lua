-- spec/generator/kinds/uranium_recipes_spec.lua
-- The atomic bomb, which takes uranium-235 alone, and nuclear fuel, which a centrifuge makes of uranium-235 and rocket fuel, in the stand-in game of
-- spec/support/uranium_game.lua. Their other ingredients (processing units, explosives, rocket fuel) are made in plants, which have their own
-- specs, so the stand-in recipes take iron plates for them: what is checked here is the column of centrifuges that makes the uranium-235 for
-- them, with and without the Kovarex process, and a final recipe made in a centrifuge.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local oil_game = require("spec.support.oil_game")
local uranium_game = require("spec.support.uranium_game")
local validator = require("spec.support.blueprint_validator")

local fake_force, count_named, amount_of = builders.fake_force, builders.count_named, builders.amount_of

local BOMB, FUEL, KOVAREX = "atomic-bomb", "nuclear-fuel", "kovarex-enrichment-process"

-- The stand-in game with the two recipes: 10 plates and 30 uranium-235 make a bomb in 50 seconds, an assembling machine's work; a plate and 1
-- uranium-235 make a unit of fuel in 90 seconds, in a centrifuge.
---@param changes? table
local function game(changes)
  local recipes = uranium_game.recipes()
  recipes[BOMB] = builders.a_recipe{energy = 50, ingredients = {amount_of(10, "iron-plate"), amount_of(30, "uranium-235")}, products = {amount_of(1, BOMB)}}
  recipes[FUEL] = builders.a_recipe{
    energy = 90, category = "centrifuging", ingredients = {amount_of(1, "iron-plate"), amount_of(1, "uranium-235")}, products = {amount_of(1, FUEL)},
  }
  _G.prototypes = uranium_game.prototypes(builders.merged({recipes = recipes}, changes))
end

---@param recipe string
---@param rate number
---@param changes? table
---@return table
local function built(recipe, rate, changes)
  game(changes)
  local result, message = generator.generate(recipe, rate, fake_force{})
  assert.is_not_nil(result, message and message[1])
  return result
end

---@param entities table[]
---@param recipe string
---@return integer
local function machines_of(entities, recipe)
  local count = 0
  for _, entity in ipairs(entities) do
    count = count + (entity.recipe == recipe and 1 or 0)
  end
  return count
end

-- The game with the oil recipes (processing units with sulfuric acid, explosives, rocket fuel with solid fuel and light oil) and the uranium recipes
-- as the base game has them: the bomb takes 10 processing units, 10 explosives and 30 uranium-235 in 50 seconds, nuclear fuel a rocket fuel and a
-- uranium-235 in 90 seconds in a centrifuge.
---@param changes? table
local function real_game(changes)
  local recipes = builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES)
  for name, recipe in pairs(uranium_game.recipes()) do
    recipes[name] = recipes[name] or recipe
  end
  recipes[BOMB] = builders.a_recipe{
    energy = 50, ingredients = {amount_of(10, "processing-unit"), amount_of(10, "explosives"), amount_of(30, "uranium-235")}, products = {amount_of(1, BOMB)},
  }
  recipes[FUEL] = builders.a_recipe{
    energy = 90, category = "centrifuging", ingredients = {amount_of(1, "rocket-fuel"), amount_of(1, "uranium-235")}, products = {amount_of(1, FUEL)},
  }
  if changes and changes.kovarex then
    recipes[KOVAREX] = uranium_game.kovarex_recipe()
  end
  _G.prototypes = oil_game.the_game({recipes = recipes})
  _G.prototypes.entity["centrifuge"] = uranium_game.prototypes().entity["centrifuge"]
end

local function real_catalog()
  local entries = oil_game.systems_catalog()
  for name, entry in pairs(uranium_game.catalog()) do
    entries[name] = entries[name] or entry
  end
  return entries
end

describe("generator", function()
  describe("with the real ingredients, made in plants", function()
    it("builds the atomic bomb: processing units, explosives and the column of centrifuges for the uranium-235", function()
      real_game({kovarex = true})
      local result, message = generator.generate(BOMB, 0.05, fake_force{})

      assert.is_not_nil(result, message and (message[1] .. " " .. tostring(message[2])))
      assert.are.equal(1, machines_of(result.entities, BOMB))
      assert.is_true(machines_of(result.entities, "processing-unit") >= 1)
      assert.is_true(machines_of(result.entities, "explosives") >= 1)
      assert.is_true(machines_of(result.entities, "uranium-processing") >= 1 and machines_of(result.entities, KOVAREX) >= 2)
      assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), real_catalog()))
    end)

    it("builds nuclear fuel: rocket fuel from light oil and solid fuel, and the uranium-235", function()
      real_game({kovarex = true})
      local result, message = generator.generate(FUEL, 0.1, fake_force{})

      assert.is_not_nil(result, message and message[1])
      assert.is_true(machines_of(result.entities, FUEL) >= 1)
      assert.is_true(machines_of(result.entities, "rocket-fuel") >= 1)
      assert.is_true(machines_of(result.entities, "uranium-processing") >= 1)
      assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), real_catalog()))
    end)
  end)

  describe("the atomic bomb, which takes uranium-235 alone", function()
    it("is built from a column of centrifuges, an assembling machine set to the recipe and a chest for the uranium-238", function()
      local result = built(BOMB, 0.005) -- 30 uranium-235 a bomb: one belt of ore gives 0.63 a minute without the process, 0.021 bombs

      assert.is_true(machines_of(result.entities, "uranium-processing") > 0)
      assert.are.equal(1, machines_of(result.entities, BOMB))
      assert.is_true(count_named(result.entities, "storage-chest") >= 1)
    end)

    it("passes the validator", function()
      for _, rate in ipairs({0.0005, 0.01, 0.02}) do
        assert.are.same({}, validator.validate(built(BOMB, rate).entities, uranium_game.catalog()), "at " .. rate)
      end
    end)

    it("is refused above what one belt of ore gives, and says the most", function()
      game()

      local result, message = generator.generate(BOMB, 0.1, fake_force{})

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "0.02"}, message)
    end)

    it("has pairs of Kovarex machines once the force has the process, and the uranium-238 goes to them, not into chests", function()
      local result = built(BOMB, 0.1, {kovarex = true})

      assert.is_true(machines_of(result.entities, KOVAREX) >= 2)
      assert.are.equal(0, count_named(result.entities, "storage-chest"))
      assert.are.same({}, validator.validate(result.entities, uranium_game.catalog()))
    end)

    it("makes more with the process than without it: the most is higher", function()
      game()
      local plain = generator.max_rate_message(BOMB, fake_force{})
      game({kovarex = true})
      local enriched = generator.max_rate_message(BOMB, fake_force{})

      assert.is_true(tonumber(enriched[2]) > tonumber(plain[2]))
    end)
  end)

  describe("the reprocessing of spent fuel cells, which a centrifuge does", function()
    local REPROCESSING = "nuclear-fuel-reprocessing"

    -- 5 spent cells (which nothing in a blueprint makes: they come in like a raw item) make 3 uranium-238 in 60 seconds.
    local function with_reprocessing()
      local recipes = uranium_game.recipes()
      recipes[REPROCESSING] = builders.a_recipe{
        energy = 60, category = "centrifuging", ingredients = {amount_of(5, "depleted-uranium-fuel-cell")}, products = {amount_of(3, "uranium-238")},
      }
      _G.prototypes = uranium_game.prototypes({recipes = recipes})
    end

    it("is built with centrifuges set to the recipe, the spent cells coming in on a belt", function()
      with_reprocessing()
      local result, message = generator.generate(REPROCESSING, 4, fake_force{})

      assert.is_not_nil(result, message and message[1])
      assert.are.equal(2, machines_of(result.entities, REPROCESSING)) -- a machine makes 3 uranium-238 a minute at speed 1, so 4 take two
      assert.are.same({}, validator.validate(result.entities, uranium_game.catalog()))
    end)
  end)

  describe("nuclear fuel, which a centrifuge makes", function()
    it("is built with centrifuges set to the recipe and a column of centrifuges that makes the uranium-235", function()
      local result = built(FUEL, 0.1)

      assert.is_true(machines_of(result.entities, FUEL) >= 1)
      assert.is_true(machines_of(result.entities, "uranium-processing") >= 1)
    end)

    it("passes the validator, with and without the Kovarex process", function()
      for _, changes in ipairs({{}, {kovarex = true}}) do
        assert.are.same({}, validator.validate(built(FUEL, 0.2, changes).entities, uranium_game.catalog()))
      end
    end)
  end)
end)
