-- scripts/config.lua
-- Everything the generator hardcodes for now, kept in one place: the recipes of the special cases (the oils, the barrels, uranium) and a few
-- numbers. No part is named here: the machines, belts, inserters and the rest are found in the game (scripts/generator/parts.lua). Later
-- iterations will replace these constants with choices made from the player's research and settings.
--
-- A file that ends with `return <value>` is a "module": `require` runs the file
-- once and hands that value to whoever asked for it.

---@class bpgen.CrackingRecipes  how one product of a recipe that makes several is made, with the recipe's other products turned into it or into an item
---@field crack string[]  the recipes that crack the other products, in the order the fluids pass them
---@field leftover? string  the recipe that turns the fluid left after them into an item, which the blueprint stores or sends out on a belt

---@class bpgen.Config
---@field fluid_chains table<string, string>  the recipe of the chain that makes a fluid that another recipe takes besides items, by the name of the fluid, built as a block beside the plants of that recipe, or beside the column of a step of a recipe on belts that takes the fluid (a barrel of it)
---@field fluid_makers table<string, string[]>  the recipes that make a fluid that another recipe takes, by the name of the fluid, from the one every blueprint can count on to the best: the blueprint is built with the last that the force has unlocked, as a row of machines ahead of the recipe, or as the blueprint of an oil recipe (see `cracking`), or beside the column of a step of a recipe on belts that takes the fluid (a barrel of it)
---@field item_makers table<string, string>  by an item that several recipes make, the one that makes it
---@field oil_fluids table<string, string>  by fluid that a step of a recipe on belts takes, the recipe whose oil blueprint makes it, built beside the column of the step
---@field cracked_fluids table<string, string>  by fluid, the oil recipe whose blueprint for that fluid makes it for a recipe that takes it
---@field fluid_pipeline_tiles integer  how many tiles a run of pipes may span along a side, the machines that are fed from it with it
---@field default_recipe string  the recipe the window starts with, when the force has unlocked it
---@field default_products table<string, string>  the recipes that make several things, of which the player picks one in the window, each with the product picked at the start
---@field cracking table<string, table<string, bpgen.CrackingRecipes>>  by recipe and product asked for, how the recipe's other products are dealt with
---@field enrichment table<string, table<string, string>>  by recipe and the item its rate is of, the recipe that makes more of that item from the excess of the other (the Kovarex process), once the force has unlocked it

---@type bpgen.Config
local config = {
  -- The recipe of the chain that makes a fluid that a recipe takes besides items (battery takes sulfuric acid): the blueprint of that chain
  -- stands beside the plants of the recipe, with its pipe running into their trunk. A fluid that a row of machines makes is in `fluid_makers`.
  fluid_chains = {
    ["sulfuric-acid"] = "sulfuric-acid",
  },

  -- The recipes that make a fluid that a recipe takes, for a recipe that takes one fluid and nothing else (or a second one that comes
  -- in, or an item), by the fluid, from the one every blueprint can count on to the best: the blueprint makes the fluid with the last
  -- of them that the force has unlocked, together with the recipes `cracking` names for it, and with the first when it has no force.
  -- Basic oil processing makes petroleum gas from crude oil in a row of refineries. Advanced oil processing makes it with the other
  -- two oils cracked into it, which takes more machines and water and makes more of it from the same crude oil (see `cracking`).
  -- A fluid that is not named has no recipe the mod builds (water and crude oil are raw: they come in by a pipe). Coal liquefaction
  -- makes petroleum gas too, and has a blueprint of its own (see `cracking`), but is not named: the recipes that take petroleum gas get it
  -- from the oil that comes in by a pipe, not from coal, which needs a belt.
  fluid_makers = {
    ["petroleum-gas"] = {"basic-oil-processing", "advanced-oil-processing"},
  },

  -- The recipe that makes an item which several recipes make, by the item: solid fuel is made from petroleum gas, not from light or
  -- heavy oil.
  item_makers = {
    ["solid-fuel"] = "solid-fuel-from-petroleum-gas",
    -- The centrifuge makes both uranium items from the ore; the Kovarex process and the reprocessing of spent fuel cells make them too.
    ["uranium-235"] = "uranium-processing",
    ["uranium-238"] = "uranium-processing",
    -- A filled barrel is made by the recipe of its name. The recipe that empties it takes it and makes the barrel too, which looks like a loop to
    -- the search for what makes the filled barrel (see `takes_back` in scripts/generator/recipe_tree.lua), so a recipe that empties a barrel
    -- asks for it by name.
    ["water-barrel"] = "water-barrel",
    ["crude-oil-barrel"] = "crude-oil-barrel",
    ["petroleum-gas-barrel"] = "petroleum-gas-barrel",
    ["sulfuric-acid-barrel"] = "sulfuric-acid-barrel",
    ["heavy-oil-barrel"] = "heavy-oil-barrel",
    ["light-oil-barrel"] = "light-oil-barrel",
    ["lubricant-barrel"] = "lubricant-barrel",
  },

  -- The fluids that a recipe which takes one of them (and nothing else but the water of a cracking) gets from the blueprint of an oil recipe
  -- for that fluid (see `cracking`), by the fluid, with the oil recipe: lubricant is made of the heavy oil of advanced oil processing, the light
  -- oil cracks into petroleum gas and solid fuel is made of it, and the heavy oil cracks into light oil and makes solid fuel too. The plants of
  -- the recipe stand at the east end of that blueprint, as its consumer.
  cracked_fluids = {
    ["heavy-oil"] = "advanced-oil-processing",
    ["light-oil"] = "advanced-oil-processing",
  },

  -- The fluids that a step of a recipe on belts takes (a barrel of one) from an oil blueprint (see `cracking`), by the fluid: the
  -- recipe whose blueprint for that fluid stands beside the column of the step.
  oil_fluids = {
    ["heavy-oil"] = "advanced-oil-processing",
    ["light-oil"] = "advanced-oil-processing",
    ["lubricant"] = "lubricant",
  },

  -- How far a run of pipes without a pump may spread: the wiki (Fluid system) says a pipeline "has no limit on its flow" and carries
  -- fluid instantly "as long as the pipeline is not too long", which it takes as outside an area of 320 x 320 tiles. A row of machines
  -- has no more of them than stand in that many tiles one under the other.
  fluid_pipeline_tiles = 320,

  -- The recipe already picked when the window opens.
  default_recipe = "iron-plate",

  -- The recipes that make several things, of which the player picks one, each with the one already picked once the recipe is. Uranium
  -- processing starts with the uranium-235, the one it makes less of, which a rate with no pick is of too (see `recipe_tree.read_root`).
  default_products = {
    ["advanced-oil-processing"] = "petroleum-gas",
    ["coal-liquefaction"] = "petroleum-gas",
    ["uranium-processing"] = "uranium-235",
  },

  -- How a product of a recipe that makes several is made, by the recipe and the product (see scripts/cracking.lua). For petroleum gas the
  -- heavy oil of advanced oil processing is cracked into light oil, and all the light oil into petroleum gas. For light oil the heavy oil
  -- is cracked into it, and the petroleum gas turned into solid fuel. For heavy oil the light oil is cracked into petroleum gas, and all
  -- the petroleum gas is turned into solid fuel. Coal liquefaction makes the same three, and is dealt with the same way: the heavy oil
  -- that is the product, or that is cracked, is what it makes beyond the heavy oil it takes (see scripts/planner/cracking.lua).
  cracking = {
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
  },

  -- The recipe that turns what a recipe of two items from one makes too much of into more of the item its rate is of, by the recipe and that
  -- item, once the force has unlocked it (see `recipe_tree.read_enrichment` and .agents/kovarex-plan.md): the Kovarex process takes 40
  -- uranium-235 and 5 uranium-238 and gives 41 and 2, so the uranium-238 of uranium processing makes more uranium-235. It is not a recipe a
  -- player picks (the picker of the window leaves out the recipes that take the item and make it too, see
  -- `recipes.picker_filters`). Uranium-238 as the item of the rate has no entry: its blueprint stays as it is. The column of centrifuges
  -- that a recipe on belts takes its uranium-235 from (the fuel cell) is read through the same entry.
  enrichment = {
    ["uranium-processing"] = {["uranium-235"] = "kovarex-enrichment-process"},
  },
}

return config
