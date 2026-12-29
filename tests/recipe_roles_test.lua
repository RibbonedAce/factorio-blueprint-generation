-- tests/recipe_roles_test.lua
-- What the generator derives of the recipes (scripts/generator/recipes/roles.lua) against what the base game has (tests/support/expected_recipes.lua): for
-- each recipe that makes several things, the converters, the recipe that turns what is left into one item and the product the picker starts with. The
-- recipes are the base game's, which this test names (the generator names none).
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local expected_recipes = require("tests.support.expected_recipes")
local recipe_roles = require("scripts.generator.recipes.roles")

local OIL_RECIPES = {"advanced-oil-processing", "coal-liquefaction"}
local OIL_PRODUCTS = {"petroleum-gas", "light-oil", "heavy-oil"}

---@param list string[]
---@return string
local function text(list)
  return "[" .. table.concat(list, ", ") .. "]"
end

describe("the roles of the recipes", function()
  test("derive for each product of an oil recipe the crackings and the leftover that the base game has", function()
    for _, recipe_name in ipairs(OIL_RECIPES) do
      for _, product in ipairs(OIL_PRODUCTS) do
        local expected = expected_recipes.cracking[recipe_name][product]
        local found = assert(recipe_roles.handling(recipe_name, product), recipe_name .. " has no handling of " .. product)
        local where = recipe_name .. " for " .. product
        assert(text(found.converters) == text(expected.crack), where .. ": the converters are " .. text(found.converters) .. ", not " .. text(expected.crack))
        assert(found.leftover == expected.leftover, where .. ": the leftover is " .. tostring(found.leftover) .. ", not " .. tostring(expected.leftover))
        assert(#found.unsunk == 0, where .. ": leaves " .. text(found.unsunk) .. " that no recipe turns into an item")
      end
    end
  end)

  test("derive the Kovarex process for the uranium-235 of uranium processing, and nothing for the uranium-238", function()
    local to_235 = assert(recipe_roles.handling("uranium-processing", "uranium-235"))
    assert(text(to_235.converters) == text({expected_recipes.enrichment["uranium-processing"]["uranium-235"]}), "the converters of the uranium-235 are " .. text(to_235.converters))
    assert(to_235.leftover == nil and #to_235.unsunk == 0, "the uranium-235 leaves something")
    local to_238 = assert(recipe_roles.handling("uranium-processing", "uranium-238"))
    assert(#to_238.converters == 0 and to_238.leftover == nil, "the uranium-238 takes a converter or a leftover recipe")
    assert(text(to_238.unsunk) == "[uranium-235]", "the uranium-235 left by a rate of the uranium-238 is " .. text(to_238.unsunk) .. ", which a belt carries off")
  end)

  test("derive the product the picker starts with", function()
    for recipe_name, product in pairs(expected_recipes.default_products) do
      local found = recipe_roles.default_product(recipe_name)
      assert(found == product, recipe_name .. " starts with " .. tostring(found) .. ", not " .. product)
    end
  end)

  test("find no handling for a recipe that makes one thing, or one that does not exist, and the product of a recipe that makes one", function()
    assert(recipe_roles.handling("iron-gear-wheel", "iron-gear-wheel") == nil, "a recipe of one product has a handling")
    assert(recipe_roles.handling("not-a-recipe", "iron-plate") == nil, "a recipe the game does not have has a handling")
    assert(recipe_roles.handling("advanced-oil-processing", "iron-plate") == nil, "a product the recipe does not make has a handling")
    assert(recipe_roles.default_product("iron-gear-wheel") == "iron-gear-wheel", "the product of a recipe of one is not the one it makes")
    assert(recipe_roles.default_product("not-a-recipe") == nil, "a recipe the game does not have has a default product")
  end)

  test("turn what is left of an oil recipe into the item with the fewest stacks, without a raw item from outside when two tie", function()
    local light = assert(recipe_roles.handling("advanced-oil-processing", "light-oil"))
    assert(light.leftover == "solid-fuel-from-petroleum-gas", "the leftover of the light oil is turned into " .. tostring(light.leftover))
    for _, found in ipairs({"plastic-bar", "sulfur", "rocket-fuel", "solid-fuel-from-light-oil", "solid-fuel-from-heavy-oil"}) do
      assert(light.leftover ~= found, "the leftover is turned into " .. found)
    end
  end)
end)
