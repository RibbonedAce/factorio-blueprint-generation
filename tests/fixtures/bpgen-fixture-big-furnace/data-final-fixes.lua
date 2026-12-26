-- tests/fixtures/bpgen-fixture-big-furnace/data-final-fixes.lua
-- A furnace of 4 x 4 tiles (the size is in size.lua) in the smelting category, as a mod with a new tier of furnace would add: a copy of the electric
-- furnace that is larger, four times as fast and holds four modules, with an item that places it and a recipe that is enabled from the start (so every
-- force can build it).

local SIZE = require("size")
local NAME = "bpgen-furnace-4x4"
local EDGE = SIZE / 2

local furnace = table.deepcopy(data.raw["furnace"]["electric-furnace"])
furnace.name = NAME
furnace.minable.result = NAME
furnace.collision_box = {{-EDGE + 0.1, -EDGE + 0.1}, {EDGE - 0.1, EDGE - 0.1}}
furnace.selection_box = {{-EDGE, -EDGE}, {EDGE, EDGE}}
furnace.crafting_speed = 4
furnace.module_slots = 4
furnace.energy_usage = "540kW"

local item = table.deepcopy(data.raw["item"]["electric-furnace"])
item.name = NAME
item.place_result = NAME

local recipe = table.deepcopy(data.raw["recipe"]["electric-furnace"])
recipe.name = NAME
recipe.enabled = true
recipe.results = {{type = "item", name = NAME, amount = 1}}

data:extend({furnace, item, recipe})
