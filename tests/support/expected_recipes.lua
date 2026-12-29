-- tests/support/expected_recipes.lua
-- What the generator is to derive from the base game's recipes for the special cases (the oils, uranium, the barrels), written out here so that the
-- tests of the derivation (tests/recipe_graph_test.lua and its siblings) check it against values of their own. The generator names none of these:
-- it reads the recipes of the game (scripts/generator/recipes/roles.lua, scripts/generator/recipes/makers.lua and scripts/generator/recipes/choices.lua).

local expected = {}

-- By fluid, the recipes that make it in a row of machines, from the one every blueprint can count on to the best.
expected.fluid_makers = {
  ["petroleum-gas"] = {"basic-oil-processing", "advanced-oil-processing"},
}

-- By fluid, the recipe of the chain that makes it beside the plants of a recipe that takes it with items.
expected.fluid_chains = {
  ["sulfuric-acid"] = "sulfuric-acid",
}

-- By item that several recipes make, the one that makes it.
expected.item_makers = {
  ["solid-fuel"] = "solid-fuel-from-petroleum-gas",
  ["uranium-235"] = "uranium-processing",
  ["uranium-238"] = "uranium-processing",
  ["water-barrel"] = "water-barrel",
  ["crude-oil-barrel"] = "crude-oil-barrel",
  ["petroleum-gas-barrel"] = "petroleum-gas-barrel",
  ["sulfuric-acid-barrel"] = "sulfuric-acid-barrel",
  ["heavy-oil-barrel"] = "heavy-oil-barrel",
  ["light-oil-barrel"] = "light-oil-barrel",
  ["lubricant-barrel"] = "lubricant-barrel",
}

-- By fluid, the oil recipe whose blueprint makes it beside the column of a step of a recipe on belts that takes it.
expected.oil_fluids = {
  ["heavy-oil"] = "advanced-oil-processing",
  ["light-oil"] = "advanced-oil-processing",
  ["lubricant"] = "lubricant",
}

-- By fluid, the oil recipe that makes it as one of its own products, for a recipe that takes it.
expected.cracked_fluids = {
  ["heavy-oil"] = "advanced-oil-processing",
  ["light-oil"] = "advanced-oil-processing",
}

-- The recipes that make several things of one kind, with the product the picker starts with.
expected.default_products = {
  ["advanced-oil-processing"] = "petroleum-gas",
  ["coal-liquefaction"] = "petroleum-gas",
  ["uranium-processing"] = "uranium-235",
}

-- By recipe and product asked for, the recipes that crack the other products, in the order the fluids pass them, and the recipe that turns what is left
-- into an item.
expected.cracking = {
  ["advanced-oil-processing"] = {
    ["petroleum-gas"] = {crack = {"heavy-oil-cracking", "light-oil-cracking"}},
    ["light-oil"] = {crack = {"heavy-oil-cracking"}, leftover = "solid-fuel-from-petroleum-gas"},
    ["heavy-oil"] = {crack = {"light-oil-cracking"}, leftover = "solid-fuel-from-petroleum-gas"},
  },
  ["coal-liquefaction"] = {
    ["petroleum-gas"] = {crack = {"heavy-oil-cracking", "light-oil-cracking"}},
    ["light-oil"] = {crack = {"heavy-oil-cracking"}, leftover = "solid-fuel-from-petroleum-gas"},
    ["heavy-oil"] = {crack = {"light-oil-cracking"}, leftover = "solid-fuel-from-petroleum-gas"},
  },
}

-- By recipe and the item its rate is of, the recipe that makes more of the item from the excess of the others.
expected.enrichment = {
  ["uranium-processing"] = {["uranium-235"] = "kovarex-enrichment-process"},
}

return expected
