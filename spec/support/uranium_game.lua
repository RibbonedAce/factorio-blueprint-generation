-- spec/support/uranium_game.lua
-- A stand-in for the game with uranium processing in it, for the specs of the generator: the recipe as the game's data has it (10 ore in 12
-- seconds make 0.007 of uranium-235 and 0.993 of uranium-238, which the game's average amounts give as those numbers), the centrifuge (3 x 3, two
-- module slots), the fuel cell that takes both items with iron plates (10 plates, 1 and 19 for 10 cells in 10 seconds) with the assembling machines 1
-- and 2 that make it, and the catalog the validator checks its blueprints with.

local builders = require("spec.support.builders")

local uranium_game = {}

local a_recipe, amount_of, chance_of, a_machine = builders.a_recipe, builders.amount_of, builders.chance_of, builders.a_machine

-- The chests of the game, from the first the force has to the best.
uranium_game.CHESTS = {"wooden-chest", "iron-chest", "steel-chest", "storage-chest"}

-- The recipes of the stand-in game.
---@return table<string, table>
function uranium_game.recipes()
  return {
    ["uranium-processing"] = a_recipe{
      energy = 12, category = "centrifuging", productivity = true, ingredients = {amount_of(10, "uranium-ore")},
      products = {chance_of(0.007, "uranium-235"), chance_of(0.993, "uranium-238")},
    },
    ["iron-plate"] = a_recipe{
      energy = 3.2, category = "smelting", productivity = true, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")},
    },
    ["uranium-fuel-cell"] = a_recipe{
      energy = 10, productivity = true, ingredients = {amount_of(10, "iron-plate"), amount_of(1, "uranium-235"), amount_of(19, "uranium-238")},
      products = {amount_of(10, "uranium-fuel-cell")},
    },
  }
end

-- The Kovarex process as the game's data has it: 40 uranium-235 and 5 uranium-238 in 60 seconds make 41 and 2, and productivity leaves out 40 of
-- the first and both of the second, so that it adds to the one gained only.
---@return table
function uranium_game.kovarex_recipe()
  local gained, kept = builders.amount_of(41, "uranium-235"), builders.amount_of(2, "uranium-238")
  gained.ignored_by_productivity, kept.ignored_by_productivity = 40, 2
  return a_recipe{
    energy = 60, category = "centrifuging", productivity = true, ingredients = {amount_of(40, "uranium-235"), amount_of(5, "uranium-238")},
    products = {gained, kept},
  }
end

-- The game: what `builders.fake_prototypes` takes, with `changes` put over the recipes and the centrifuge. With `kovarex = true` in `changes` the game
-- has the Kovarex process too, which the stand-in force has unlocked unless a test locks it; without it the game is the one without the recipe.
---@param changes? table
---@return table  a stand-in for the game's `prototypes`
function uranium_game.prototypes(changes)
  local options = builders.merged({
    recipes = uranium_game.recipes(), machines = {
      centrifuge = a_machine{crafting_speed = 1, size = 3, module_slots = 2},
      ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
      ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, module_slots = 2},
    },
  }, changes)
  if options.kovarex then
    options.recipes["kovarex-enrichment-process"] = uranium_game.kovarex_recipe()
  end
  options.kovarex = nil
  return builders.fake_prototypes(options)
end

-- The catalog of the validator: the buildings of the builders, the centrifuge, which has a circuit connection, the assembling machine and the chests.
---@return table
function uranium_game.catalog()
  local entries = builders.a_catalog{}
  entries["centrifuge"] = {kind = "machine", width = 3, height = 3, needs_power = true, circuit = true}
  entries["assembling-machine-2"] = {kind = "machine", width = 3, height = 3, needs_power = true}
  for _, chest in ipairs(uranium_game.CHESTS) do
    entries[chest] = {kind = "chest", width = 1, height = 1}
  end
  return entries
end

return uranium_game
