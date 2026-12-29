-- spec/generator/recipes/tree_chance_spec.lua
-- A recipe whose products come by chance (the uranium-235 and the uranium-238 of uranium processing): which product the rate is of, and what the
-- generator does when the game's average amount of a product leaves the chance out (scripts/generator/recipes/tree.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local uranium_game = require("spec.support.uranium_game")

local a_recipe, amount_of, chance_of, fake_force = builders.a_recipe, builders.amount_of, builders.chance_of, builders.fake_force

-- A force that has not unlocked the Kovarex process: the game has it (which makes the uranium-235 the product to start with), but these specs are of
-- the chance of a product, not of the enrichment.
---@return table
local function without_kovarex()
  return fake_force{locked = {"kovarex-enrichment-process"}}
end

-- Uranium processing with its products in the order given, in the stand-in game.
local function game_with_products(products)
  local recipes = uranium_game.recipes()
  recipes["uranium-processing"] = a_recipe{
    energy = 12, category = "centrifuging", productivity = true, ingredients = {amount_of(10, "uranium-ore")}, products = products,
  }
  _G.prototypes = uranium_game.prototypes({recipes = recipes, kovarex = true}) -- the Kovarex process is what makes the uranium-235 the product to start with
end

describe("generator", function()
  describe("a recipe whose products come by chance", function()
    it("is made for a rate of the product it makes least of, whichever the game lists first", function()
      game_with_products({chance_of(0.993, "uranium-238"), chance_of(0.007, "uranium-235")})

      local result = generator.generate("uranium-processing", 0.07, without_kovarex())

      assert.are.equal("uranium-235: 0.07 per minute from 2 x centrifuge", result.description)
    end)

    it("is made for a rate of its first product when that is the one it makes least of", function()
      game_with_products({chance_of(0.007, "uranium-235"), chance_of(0.993, "uranium-238")})

      local result = generator.generate("uranium-processing", 0.07, without_kovarex())

      assert.are.equal("uranium-235: 0.07 per minute from 2 x centrifuge", result.description)
    end)

    it("takes the amount a craft makes of a product as the game's average, the chance counted", function()
      game_with_products({chance_of(0.007, "uranium-235"), chance_of(0.993, "uranium-238")})

      local result = generator.generate("uranium-processing", 0.07, without_kovarex())

      assert.are.same({"blueprint-generation.generated-with-excess", "0.07", {"item-name.uranium-235"}, "9.93", {"item-name.uranium-238"}, {"",
        {"blueprint-generation.raw-amount", "100", {"item-name.uranium-ore"}}}}, result.message)
    end)

    it("is one step for both items of a recipe that takes them, headed by the one it makes least of, whichever the game lists first", function()
      game_with_products({chance_of(0.993, "uranium-238"), chance_of(0.007, "uranium-235")})

      local result = generator.generate("uranium-fuel-cell", 1, without_kovarex())

      -- A fuel cell takes one uranium-235, which comes in 7 crafts of a thousand: the centrifuges are those that make it with a chance of 95 %
      -- (427 crafts, not the 143 the average says), so 9 and not the 3 the average needs (see scripts/planner/uranium/chance.lua).
      assert.are.equal("uranium-fuel-cell: 1.05 per minute from 1 x stone-furnace, 9 x centrifuge, 1 x assembling-machine-2", result.description)
    end)

    it("stops when the game's average amount of a product leaves its chance out, which would plan 140 times too few machines", function()
      game_with_products({chance_of(0.007, "uranium-235"), chance_of(0.993, "uranium-238")})
      local recipe = _G.prototypes.recipe["uranium-processing"]
      recipe.get_product_amount = function(index) return recipe.products[index].amount end -- the amount of a craft that makes it

      assert.has_error(function()
        generator.generate("uranium-processing", 0.07, without_kovarex())
      end, "generator: the average amount of uranium-235 in uranium-processing does not count its chance of 0.007")
    end)
  end)
end)
