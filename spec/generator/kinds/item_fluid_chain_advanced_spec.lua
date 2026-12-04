-- spec/generator/kinds/item_fluid_chain_advanced_spec.lua
-- The chains whose sulfur is made in plants (sulfuric acid, explosives, and the battery, which takes the acid), when advanced oil processing makes
-- the petroleum gas of the sulfur: the water that comes in is one entry, for the oil blueprint, the plants of the sulfur and the final plants, and
-- the crude oil one. The stand-ins of the game are those of spec/support/oil_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local oil_game = require("spec.support.oil_game")
local validator = require("spec.support.blueprint_validator")

local count_named, fake_force = builders.count_named, builders.fake_force

local ADVANCED = "advanced-oil-processing"

local function built(recipe, rate, force)
  _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}
  local result = generator.generate(recipe, rate, force or fake_force{})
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

local function set_of(...)
  local set = {}
  for _, list in ipairs({...}) do
    for _, name in ipairs(list) do
      set[name] = true
    end
  end
  return set
end

-- How many display panels show a thing.
local function panels_with(result, name)
  local found = 0
  for _, icon in ipairs(oil_game.panels_of(result.entities)) do
    found = found + (icon == name and 1 or 0)
  end
  return found
end

local CRACKED = {ADVANCED, "heavy-oil-cracking", "light-oil-cracking", "sulfur"}

local CASES = {
  {recipe = "sulfuric-acid", recipes = set_of(CRACKED, {"sulfuric-acid"}), rates = {1, 100, 1000}, most = 4500},
  {recipe = "explosives", recipes = set_of(CRACKED, {"explosives"}), rates = {1, 100, 500}, most = 900},
  {recipe = "battery", recipes = set_of(CRACKED, {"sulfuric-acid", "battery"}), rates = {1, 20, 100}, most = 225},
}

describe("a chain whose sulfur is made from the petroleum gas of advanced oil processing", function()
  for _, case in ipairs(CASES) do
    describe("for " .. case.recipe, function()
      it("holds the oil blueprint that makes the gas, the plants of the sulfur and the final plants", function()
        assert.are.same(case.recipes, recipes_in(built(case.recipe, 20)))
      end)

      for _, rate in ipairs(case.rates) do
        it("builds a blueprint that passes the validator and the belt tracer, with the rate " .. rate, function()
          local result = built(case.recipe, rate)

          assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
        end)
      end

      it("builds one that passes the validator at the most it makes, " .. case.most, function()
        _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}
        local force = fake_force{}

        local result = generator.generate(case.recipe, case.most, force)

        assert.are.same({"blueprint-generation.max-rate", tostring(case.most)}, generator.max_rate_message(case.recipe, force))
        assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
      end)

      it("builds one that passes it in the original design of the belts, for a force without the splitter and the underground belt", function()
        local result = built(case.recipe, 20, fake_force{locked = {"splitter", "underground-belt"}})

        assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
      end)

      it("brings the water in once and the crude oil once, each by one pump, whatever takes them", function()
        local result = built(case.recipe, 20)

        assert.are.equal(2, count_named(result.entities, "pump"))
        assert.are.same({1, 1}, {panels_with(result, "water"), panels_with(result, "crude-oil")})
      end)

      it("builds the chain with basic oil processing for a force that has not unlocked advanced oil processing", function()
        _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}

        local result = generator.generate(case.recipe, 20, fake_force{locked = {ADVANCED}})

        assert.is_nil(recipes_in(result)[ADVANCED])
        assert.is_true(recipes_in(result)["basic-oil-processing"])
      end)
    end)
  end

  describe("what each makes and takes", function()
    it("takes the water of the crackings, of the sulfur and of the acid, and the crude oil of one refinery for 780 acid", function()
      local result = built("sulfuric-acid", 100)

      -- one acid plant could make more, but 10 sulfur take one refinery, whose gas makes 78 sulfur (2 for 30 gas), enough for 780 acid: its crackings take
      -- 1,590 water, the sulfur 1,170 and the acid 1,560
      assert.are.same({"blueprint-generation.generated-with-belts", "780"}, {result.message[1], result.message[2]})
      assert.are.same({["iron-ore"] = "18.75", coal = "1.35", water = "4320", ["crude-oil"] = "1200"}, oil_game.taken(result))
      assert.are.equal("sulfuric-acid: 780 per minute from 1 x oil-refinery, 4 x chemical-plant, 1 x stone-furnace", result.description)
    end)

    it("takes the coal of the explosives beside the water and the crude oil", function()
      local result = built("explosives", 100)

      assert.are.same({coal = "60", water = "3360", ["crude-oil"] = "1200"}, oil_game.taken(result))
      assert.are.equal("explosives: 120 per minute from 1 x oil-refinery, 7 x chemical-plant", result.description)
    end)

    it("takes the crude oil and the water of the chain of the acid for batteries, and no acid", function()
      local result = built("battery", 100)

      assert.are.same({"blueprint-generation.generated-with-belts", "105"}, {result.message[1], result.message[2]})
      assert.are.same({"3600", "12960"}, {oil_game.taken(result)["crude-oil"], oil_game.taken(result).water})
      assert.is_nil(oil_game.taken(result)["sulfuric-acid"])
    end)

    it("counts the machines of the oil blueprint and of the plants it feeds with those of the same kind, in the description", function()
      local result = built("battery", 100)

      assert.are.equal("battery: 105 per minute from 15 x stone-furnace, 3 x oil-refinery, 15 x chemical-plant", result.description)
    end)
  end)
end)
