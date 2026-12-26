-- tests/fixtures/bpgen-fixture-big-assembler/data-final-fixes.lua
-- An assembling machine of 5 x 5 tiles (the size is in size.lua), as a mod with a larger tier of assembling machine would add: a copy of the assembling
-- machine 3 that is larger, three times as fast as it, holds four modules, has no fluid boxes (so it crafts none of the categories that take a fluid),
-- with an item that places it and a recipe that is enabled from the start.

local SIZE = require("size")
local NAME = "bpgen-assembler-5x5"
local EDGE = SIZE / 2

local machine = table.deepcopy(data.raw["assembling-machine"]["assembling-machine-3"])
machine.name = NAME
machine.minable.result = NAME
machine.collision_box = {{-EDGE + 0.1, -EDGE + 0.1}, {EDGE - 0.1, EDGE - 0.1}}
machine.selection_box = {{-EDGE, -EDGE}, {EDGE, EDGE}}
machine.crafting_speed = 3.75
machine.module_slots = 4
machine.fluid_boxes = nil
machine.fluid_boxes_off_when_no_fluid_recipe = nil
local categories = {}
for _, category in ipairs(machine.crafting_categories) do
  if not category:find("fluid", 1, true) then
    categories[#categories + 1] = category
  end
end
machine.crafting_categories = categories

local item = table.deepcopy(data.raw["item"]["assembling-machine-3"])
item.name = NAME
item.place_result = NAME

local recipe = table.deepcopy(data.raw["recipe"]["assembling-machine-3"])
recipe.name = NAME
recipe.enabled = true
recipe.results = {{type = "item", name = NAME, amount = 1}}

data:extend({machine, item, recipe})
