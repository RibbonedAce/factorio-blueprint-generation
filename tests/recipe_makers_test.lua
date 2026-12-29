-- tests/recipe_makers_test.lua
-- Which recipe the generator derives to make a thing (scripts/generator/recipes/makers.lua) against what the base game has (tests/support/expected_recipes.lua):
-- the recipe that makes each item several recipes make, the tiers of the makers of a fluid and the recipe of a chain. The recipes are the base game's,
-- which this test names (the generator names none).
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local expected = require("tests.support.expected_recipes")
local recipe_graph = require("scripts.generator.recipes.graph")
local recipe_makers = require("scripts.generator.recipes.makers")
local recipe_roles = require("scripts.generator.recipes.roles")

describe("the makers of the recipes", function()
  test("derive the recipe that makes each item that several recipes make", function()
    for item, recipe in pairs(expected.item_makers) do
      local found = recipe_makers.maker_of("item", item)
      assert(found == recipe, item .. " is made by " .. tostring(found) .. ", not " .. recipe)
    end
  end)

  test("derive the tiers of the makers of a fluid, from the one every blueprint can count on to the best", function()
    for fluid, tiers in pairs(expected.fluid_makers) do
      local found = recipe_makers.ranked("fluid", fluid)
      assert(table.concat(found, ",") == table.concat(tiers, ","), fluid .. " has the makers " .. table.concat(found, ",") .. ", not " .. table.concat(tiers, ","))
    end
  end)

  test("derive the recipe of the chain that makes a fluid", function()
    for fluid, recipe in pairs(expected.fluid_chains) do
      local found = recipe_makers.maker_of("fluid", fluid)
      assert(found == recipe, fluid .. " is made by " .. tostring(found) .. ", not " .. recipe)
    end
  end)

  test("take solid fuel from petroleum gas, the fluid that the oils are cracked into, though light oil is cheaper in crude oil", function()
    local ranked = recipe_makers.ranked("item", "solid-fuel")
    assert(#ranked == 3, "solid fuel has " .. #ranked .. " makers, not 3")
    assert(ranked[3] == "solid-fuel-from-petroleum-gas", "the best maker of solid fuel is " .. ranked[3])
    assert(ranked[2] == "solid-fuel-from-light-oil", "the second maker of solid fuel is " .. ranked[2])
  end)

  test("take the ore for the only maker of the uranium-238 the map gives, not the reprocessing of a depleted fuel cell", function()
    assert(table.concat(recipe_makers.ranked("item", "uranium-238"), ",") == "uranium-processing", "the makers of the uranium-238 are not just uranium processing")
    assert(table.concat(recipe_makers.ranked("item", "uranium-235"), ",") == "uranium-processing", "the makers of the uranium-235 are not just uranium processing")
  end)

  test("leave the barrels, the crackings and the Kovarex process out of the makers, and count the crackings and the Kovarex process for converters", function()
    for _, name in ipairs({"barrel", "petroleum-gas", "light-oil", "uranium-235"}) do
      for _, maker in ipairs(recipe_makers.ranked(name == "barrel" and "item" or (name == "uranium-235" and "item" or "fluid"), name)) do
        assert(not maker:find("barrel", 1, true) or maker == "barrel", name .. " has the maker " .. maker)
        assert(maker ~= "light-oil-cracking" and maker ~= "heavy-oil-cracking" and maker ~= "kovarex-enrichment-process", name .. " has the maker " .. maker)
      end
    end
    local converters = recipe_roles.converter_recipes()
    for _, name in ipairs({"heavy-oil-cracking", "light-oil-cracking", "kovarex-enrichment-process"}) do
      assert(converters[name], name .. " is not a converter")
    end
    assert(not converters["advanced-oil-processing"] and not converters["uranium-processing"], "a recipe that makes several things is a converter")
  end)

  test("take the ores, the oil in the ground, water, wood and fish for what the map gives, and the depleted fuel cell and boiler steam for what it does not", function()
    for _, name in ipairs({"iron-ore", "coal", "stone", "uranium-ore", "wood", "raw-fish"}) do
      assert(recipe_graph.is_obtainable("item", name), name .. " is not obtainable")
    end
    for _, name in ipairs({"crude-oil", "water"}) do
      assert(recipe_graph.is_obtainable("fluid", name), name .. " is not obtainable")
    end
    assert(not recipe_graph.is_obtainable("item", "depleted-uranium-fuel-cell"), "the depleted fuel cell is obtainable")
    assert(not recipe_graph.is_obtainable("fluid", "steam"), "steam is obtainable")
    assert(not recipe_graph.is_obtainable("item", "iron-plate"), "a made thing is obtainable")
  end)
end)
