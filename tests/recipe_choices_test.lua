-- tests/recipe_choices_test.lua
-- What the generator reads of the recipes (scripts/generator/recipes/choices.lua) against what the base game has (tests/support/expected_recipes.lua), over
-- every fluid and every recipe of the game and not only the ones that file lists: a thing the derivation finds that the file does not name fails too.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local expected = require("tests.support.expected_recipes")
local recipe_choices = require("scripts.generator.recipes.choices")
local recipe_graph = require("scripts.generator.recipes.graph")

-- The names of a table of tables, sorted, as one text.
---@param keyed table<string, any>
---@return string
local function names_of(keyed)
  local names = {}
  for name in pairs(keyed) do
    names[#names + 1] = name
  end
  table.sort(names)
  return table.concat(names, ",")
end

-- The fluids of the game that are supplied as `kind` (and, for an oil blueprint, whether the fluid is `cracked`), by name.
---@param kind string
---@param cracked boolean|nil  nil for any
---@return table<string, bpgen.FluidSupply>
local function fluids_supplied(kind, cracked)
  local found = {}
  for name in pairs(prototypes.fluid) do
    local supply = recipe_choices.supply_of_kind(name, kind)
    if supply and (cracked == nil or supply.cracked == cracked) then
      found[name] = supply
    end
  end
  return found
end

describe("the choices of the recipes", function()
  test("supply the fluids a row of machines makes with the tiers of the base game, and no other fluid", function()
    local rows = fluids_supplied("row")
    assert(names_of(rows) == names_of(expected.fluid_makers), "the fluids made by a row are " .. names_of(rows) .. ", not " .. names_of(expected.fluid_makers))
    for fluid, tiers in pairs(expected.fluid_makers) do
      assert(table.concat(rows[fluid].tiers, ",") == table.concat(tiers, ","), fluid .. " has the tiers " .. table.concat(rows[fluid].tiers, ","))
    end
  end)

  test("supply the fluids a chain makes with the recipe of the base game, and no other fluid", function()
    local chains = fluids_supplied("chain")
    assert(names_of(chains) == names_of(expected.fluid_chains), "the fluids made by a chain are " .. names_of(chains) .. ", not " .. names_of(expected.fluid_chains))
    for fluid, recipe in pairs(expected.fluid_chains) do
      assert(chains[fluid].recipe == recipe, fluid .. " is made by the chain of " .. chains[fluid].recipe)
    end
  end)

  test("supply the fluids an oil blueprint makes with the recipe of the base game, and those of the oil recipe itself as cracked", function()
    local oils = fluids_supplied("oil")
    assert(names_of(oils) == names_of(expected.oil_fluids), "the fluids made by an oil blueprint are " .. names_of(oils) .. ", not " .. names_of(expected.oil_fluids))
    for fluid, recipe in pairs(expected.oil_fluids) do
      assert(oils[fluid].recipe == recipe, fluid .. " is made by the oil blueprint of " .. oils[fluid].recipe)
    end
    local cracked = fluids_supplied("oil", true)
    assert(names_of(cracked) == names_of(expected.cracked_fluids), "the cracked fluids are " .. names_of(cracked) .. ", not " .. names_of(expected.cracked_fluids))
    for fluid, recipe in pairs(expected.cracked_fluids) do
      assert(cracked[fluid].recipe == recipe, fluid .. " is cracked by " .. cracked[fluid].recipe)
    end
  end)

  test("deal with the other fluids of every recipe as the base game has it, and with none that it does not name", function()
    local found = {}
    for _, recipe in ipairs(recipe_graph.graph().recipes) do
      for _, product in ipairs(recipe.products) do
        local cracking = recipe_choices.cracking(recipe.name, product.name)
        local wanted = (expected.cracking[recipe.name] or {})[product.name]
        found[#found + 1] = cracking and recipe.name .. "/" .. product.name or nil
        assert((cracking == nil) == (wanted == nil), recipe.name .. " for " .. product.name .. ": the base game " .. (wanted and "has" or "has no") .. " entry")
        if cracking then
          assert(table.concat(cracking.crack, ",") == table.concat(wanted.crack, ","), recipe.name .. " for " .. product.name .. ": the crackings are " .. table.concat(cracking.crack, ","))
          assert(cracking.leftover == wanted.leftover, recipe.name .. " for " .. product.name .. ": the leftover is " .. tostring(cracking.leftover))
        end
      end
    end
    assert(#found == 6, "the recipes with a cracking are " .. table.concat(found, ", "))
  end)

  test("find the recipes that make more of an item from the excess of the others as the base game has them", function()
    local found = recipe_choices.enrichments()
    assert(names_of(found) == names_of(expected.enrichment), "the recipes with an enrichment are " .. names_of(found) .. ", not " .. names_of(expected.enrichment))
    for recipe, by_item in pairs(expected.enrichment) do
      assert(names_of(found[recipe]) == names_of(by_item), recipe .. " enriches " .. names_of(found[recipe]))
      for item, converter in pairs(by_item) do
        assert(recipe_choices.enrichment(recipe, item) == converter, recipe .. " makes more " .. item .. " with " .. tostring(recipe_choices.enrichment(recipe, item)))
      end
    end
    assert(recipe_choices.is_enrichment("kovarex-enrichment-process"), "the Kovarex process is not an enrichment")
    assert(not recipe_choices.is_enrichment("light-oil-cracking"), "a cracking is an enrichment")
  end)

  test("start the picker with the product of the base game for every recipe that has one, and with none for another", function()
    for _, recipe in ipairs(recipe_graph.graph().recipes) do
      local found = recipe_choices.default_product(recipe.name)
      assert(found == expected.default_products[recipe.name], recipe.name .. " starts with " .. tostring(found) .. ", not " .. tostring(expected.default_products[recipe.name]))
    end
  end)

  test("make the items that several recipes make with the recipe of the base game", function()
    for item, recipe in pairs(expected.item_makers) do
      assert(recipe_choices.item_maker(item) == recipe, item .. " is made by " .. tostring(recipe_choices.item_maker(item)))
    end
  end)
end)
