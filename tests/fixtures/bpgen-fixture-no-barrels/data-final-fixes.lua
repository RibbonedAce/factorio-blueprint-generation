-- tests/fixtures/bpgen-fixture-no-barrels/data-final-fixes.lua
-- The recipes that fill a barrel are not in the game: the filled barrels and the recipes that empty them stay, as in a game where barrels are found and not made.

local remove = require("__bpgen-fixture-lib__.remove")

for _, fluid in ipairs({"water", "crude-oil", "petroleum-gas", "sulfuric-acid", "heavy-oil", "light-oil", "lubricant"}) do
  remove.recipe(fluid .. "-barrel")
end
