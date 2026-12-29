-- scripts/core/config.lua
-- Everything the generator hardcodes for now, kept in one place: a few numbers and the recipe the window starts with. No part and no recipe is named
-- beyond that: the machines, belts, inserters and the rest are found in the game (scripts/generator/parts.lua), and the recipes of the special cases
-- (the oils, the barrels, uranium) are derived from the recipes of the game (scripts/generator/recipes/choices.lua). Later iterations will replace these
-- constants with choices made from the player's research and settings.
--
-- A file that ends with `return <value>` is a "module": `require` runs the file
-- once and hands that value to whoever asked for it.

---@class bpgen.Config
---@field fluid_pipeline_tiles integer  how many tiles a run of pipes may span along a side, the machines that are fed from it with it
---@field default_recipe string  the recipe the window starts with, when the force has unlocked it

---@type bpgen.Config
local config = {
  -- How far a run of pipes without a pump may spread: the wiki (Fluid system) says a pipeline "has no limit on its flow" and carries
  -- fluid instantly "as long as the pipeline is not too long", which it takes as outside an area of 320 x 320 tiles. A row of machines
  -- has no more of them than stand in that many tiles one under the other.
  fluid_pipeline_tiles = 320,

  -- The recipe already picked when the window opens.
  default_recipe = "iron-plate",
}

return config
