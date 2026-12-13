-- spec/support/uranium_game.lua
-- A stand-in for the game with uranium processing in it, for the specs of the generator: the recipe as the game's data has it (10 ore in 12
-- seconds make 0.007 of uranium-235 and 0.993 of uranium-238, which the game's average amounts give as those numbers), the centrifuge (3 x 3, two
-- module slots) and the catalog the validator checks its blueprints with.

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
  }
end

-- The game: what `builders.fake_prototypes` takes, with `changes` put over the recipes and the centrifuge.
---@param changes? table
---@return table  a stand-in for the game's `prototypes`
function uranium_game.prototypes(changes)
  return builders.fake_prototypes(builders.merged({
    recipes = uranium_game.recipes(), machines = {centrifuge = a_machine{crafting_speed = 1, size = 3, module_slots = 2}},
  }, changes))
end

-- The catalog of the validator: the buildings of the builders, the centrifuge, which has a circuit connection, and the chests.
---@return table
function uranium_game.catalog()
  local entries = builders.a_catalog{}
  entries["centrifuge"] = {kind = "machine", width = 3, height = 3, needs_power = true, circuit = true}
  for _, chest in ipairs(uranium_game.CHESTS) do
    entries[chest] = {kind = "chest", width = 1, height = 1}
  end
  return entries
end

return uranium_game
