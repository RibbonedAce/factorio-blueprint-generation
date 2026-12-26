-- tests/fixtures/bpgen-fixture-no-uranium/data-final-fixes.lua
-- Uranium processing and the Kovarex process are not in the game: the uranium ore and the two uranium items stay, the recipes that make them do not.

local remove = require("__bpgen-fixture-lib__.remove")

remove.recipe("uranium-processing")
remove.recipe("kovarex-enrichment-process")
