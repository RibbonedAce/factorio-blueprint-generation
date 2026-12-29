-- tests/fixtures/bpgen-fixture-no-oil/data-final-fixes.lua
-- The recipes of `scripts/core/config.lua` that have to do with oil are not in the game: the fluids and items stay, the recipes that make them do not.

local remove = require("__bpgen-fixture-lib__.remove")

for _, name in ipairs({
  "basic-oil-processing", "advanced-oil-processing", "coal-liquefaction", "heavy-oil-cracking", "light-oil-cracking", "solid-fuel-from-petroleum-gas",
  "solid-fuel-from-light-oil", "solid-fuel-from-heavy-oil", "lubricant", "sulfuric-acid",
}) do
  remove.recipe(name)
end
