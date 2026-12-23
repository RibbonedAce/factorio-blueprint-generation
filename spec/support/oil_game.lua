-- spec/support/oil_game.lua
-- The stand-in game of the specs of recipes that take what plants or refineries make: a refinery of 5 x 5 and a chemical plant of 3 x 3, the recipes of
-- petroleum gas, plastic bar, sulfur, explosives, sulfuric acid and battery, and the recipes that take them on belts (advanced circuit, rocket, accumulator,
-- the barrels of petroleum gas and sulfuric acid). The validator's catalog for what the blueprints of these recipes are made of, and what the
-- message of a generated blueprint says. Test tooling only: the game never loads this folder.
--
-- Loading it puts the recipes in the config's list of recipes, as the specs of the chains do for theirs: the mod's own list does not have them yet.
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local config = require("scripts.config")

local a_machine, a_recipe, amount_of, fluid_of = builders.a_machine, builders.a_recipe, builders.amount_of, builders.fluid_of
local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

local oil_game = {}

oil_game.REFINERY_BOXES = {
  {production_type = "input", position = {x = -1, y = 2}, direction = south}, {production_type = "input", position = {x = 1, y = 2}, direction = south},
  {production_type = "output", position = {x = -2, y = -2}, direction = north}, {production_type = "output", position = {x = 0, y = -2}, direction = north},
  {production_type = "output", position = {x = 2, y = -2}, direction = north},
}
oil_game.PLANT_BOXES = {
  {production_type = "input", position = {x = -1, y = -1}, direction = north}, {production_type = "input", position = {x = 1, y = -1}, direction = north},
  {production_type = "output", position = {x = -1, y = 1}, direction = south}, {production_type = "output", position = {x = 1, y = 1}, direction = south},
}
-- The boiler, 3 x 2 facing north, as the game's data has it: a box for the water, which has two connections, in and out at both ends of the
-- bottom row, and a box for the steam, which has one out at the middle of the top row.
oil_game.BOILER_BOXES = {
  {
    production_type = "input", filter = "water",
    connections = {{position = {x = -1, y = 0.5}, direction = west}, {position = {x = 1, y = 0.5}, direction = east}},
  },
  {production_type = "output", filter = "steam", position = {x = 0, y = -0.5}, direction = north},
}
-- What the game says of the heat of the two fluids of a boiler: it heats water from 15 degrees to 165 into steam, 200 joules a unit and degree.
oil_game.FLUID_DATA = {
  water = {heat_capacity = 2000, default_temperature = 15}, steam = {heat_capacity = 200, default_temperature = 15},
}

local function item(name, count) return amount_of(count, name) end
local function fluid(name, count) return fluid_of(count, name) end

oil_game.RECIPES = {
  ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {item("iron-ore", 1)}, products = {item("iron-plate", 1)}, category = "smelting"},
  ["copper-plate"] = a_recipe{energy = 3.2, ingredients = {item("copper-ore", 1)}, products = {item("copper-plate", 1)}, category = "smelting"},
  ["steel-plate"] = a_recipe{energy = 16, ingredients = {item("iron-plate", 5)}, products = {item("steel-plate", 1)}, category = "smelting"},
  ["copper-cable"] = a_recipe{energy = 0.5, ingredients = {item("copper-plate", 1)}, products = {item("copper-cable", 2)}},
  ["electronic-circuit"] = a_recipe{energy = 0.5, ingredients = {item("iron-plate", 1), item("copper-cable", 3)}, products = {item("electronic-circuit", 1)}},
  ["basic-oil-processing"] = a_recipe{energy = 5, ingredients = {fluid("crude-oil", 100)}, products = {fluid("petroleum-gas", 45)}, category = "oil-processing"},
  ["plastic-bar"] = a_recipe{energy = 1, ingredients = {item("coal", 1), fluid("petroleum-gas", 20)}, products = {item("plastic-bar", 2)}, category = "chemistry"},
  ["advanced-circuit"] = a_recipe{
    energy = 6, ingredients = {item("electronic-circuit", 2), item("plastic-bar", 2), item("copper-cable", 4)}, products = {item("advanced-circuit", 1)},
  },
  ["sulfur"] = a_recipe{energy = 1, ingredients = {fluid("water", 30), fluid("petroleum-gas", 30)}, products = {item("sulfur", 2)}, category = "chemistry"},
  ["explosives"] = a_recipe{
    energy = 4, ingredients = {item("sulfur", 1), item("coal", 1), fluid("water", 10)}, products = {item("explosives", 2)}, category = "chemistry",
  },
  ["rocket"] = a_recipe{energy = 4, ingredients = {item("explosives", 1), item("iron-plate", 2)}, products = {item("rocket", 1)}},
  ["sulfuric-acid"] = a_recipe{
    energy = 1, ingredients = {item("sulfur", 5), item("iron-plate", 1), fluid("water", 100)}, products = {fluid("sulfuric-acid", 50)}, category = "chemistry",
  },
  ["battery"] = a_recipe{
    energy = 4, ingredients = {item("iron-plate", 1), item("copper-plate", 1), fluid("sulfuric-acid", 20)}, products = {item("battery", 1)}, category = "chemistry",
  },
  ["accumulator"] = a_recipe{energy = 10, ingredients = {item("iron-plate", 2), item("battery", 5)}, products = {item("accumulator", 1)}},
  ["iron-gear-wheel"] = a_recipe{energy = 0.5, ingredients = {item("iron-plate", 2)}, products = {item("iron-gear-wheel", 1)}},
  ["pipe"] = a_recipe{energy = 0.5, ingredients = {item("iron-plate", 1)}, products = {item("pipe", 1)}},
  ["engine-unit"] = a_recipe{
    energy = 10, ingredients = {item("steel-plate", 1), item("iron-gear-wheel", 1), item("pipe", 2)}, products = {item("engine-unit", 1)},
    category = "advanced-crafting",
  },
  -- Two items made in plants in one blueprint: the plastic bar, for the advanced circuits, and the sulfur.
  ["chemical-science-pack"] = a_recipe{
    energy = 24, ingredients = {item("engine-unit", 2), item("advanced-circuit", 3), item("sulfur", 1)}, products = {item("chemical-science-pack", 2)},
  },
  ["barrel"] = a_recipe{energy = 1, ingredients = {item("steel-plate", 1)}, products = {item("barrel", 1)}},
  ["water-barrel"] = a_recipe{
    energy = 0.2, ingredients = {fluid("water", 50), item("barrel", 1)}, products = {item("water-barrel", 1)}, category = "crafting-with-fluid",
  },
  ["crude-oil-barrel"] = a_recipe{
    energy = 0.2, ingredients = {fluid("crude-oil", 50), item("barrel", 1)}, products = {item("crude-oil-barrel", 1)}, category = "crafting-with-fluid",
  },
  ["empty-crude-oil-barrel"] = a_recipe{
    energy = 0.2, ingredients = {item("crude-oil-barrel", 1)}, products = {item("barrel", 1), fluid("crude-oil", 50)}, category = "crafting-with-fluid",
  },
  -- The recipes that empty a barrel give it back with the fluid, so they make the barrel too: the game finds them when it looks for what makes a barrel.
  ["empty-water-barrel"] = a_recipe{
    energy = 0.2, ingredients = {item("water-barrel", 1)}, products = {item("barrel", 1), fluid("water", 50)}, category = "crafting-with-fluid",
  },
  ["empty-petroleum-gas-barrel"] = a_recipe{
    energy = 0.2, ingredients = {item("petroleum-gas-barrel", 1)}, products = {item("barrel", 1), fluid("petroleum-gas", 50)}, category = "crafting-with-fluid",
  },
  ["petroleum-gas-barrel"] = a_recipe{
    energy = 0.2, ingredients = {fluid("petroleum-gas", 50), item("barrel", 1)}, products = {item("petroleum-gas-barrel", 1)}, category = "crafting-with-fluid",
  },
  ["sulfuric-acid-barrel"] = a_recipe{
    energy = 0.2, ingredients = {fluid("sulfuric-acid", 50), item("barrel", 1)}, products = {item("sulfuric-acid-barrel", 1)}, category = "crafting-with-fluid",
  },
  ["empty-sulfuric-acid-barrel"] = a_recipe{
    energy = 0.2, ingredients = {item("sulfuric-acid-barrel", 1)}, products = {item("barrel", 1), fluid("sulfuric-acid", 50)}, category = "crafting-with-fluid",
  },
  -- A flask is filled like a barrel and made of iron plates alone, which the original design of the belts can build: a barrel is made of steel, whose furnace
  -- takes its fuel from a belt that design has no room for.
  ["gas-flask"] = a_recipe{
    energy = 0.2, ingredients = {fluid("petroleum-gas", 50), item("iron-plate", 2)}, products = {item("gas-flask", 1)}, category = "crafting-with-fluid",
  },
  ["acid-flask"] = a_recipe{
    energy = 0.2, ingredients = {fluid("sulfuric-acid", 50), item("iron-plate", 2)}, products = {item("acid-flask", 1)}, category = "crafting-with-fluid",
  },
  -- A box of circuits takes advanced circuits (made on belts, from plastic bar made in plants), so the plants are two steps below the last one.
  ["circuit-box"] = a_recipe{energy = 2, ingredients = {item("advanced-circuit", 2), item("iron-plate", 1)}, products = {item("circuit-box", 1)}},
  -- A pack of sulfur takes the sulfur that plants make from two fluids (water and petroleum gas).
  ["sulfur-pack"] = a_recipe{energy = 2, ingredients = {item("sulfur", 2), item("iron-plate", 1)}, products = {item("sulfur-pack", 1)}},
  -- Two flasks a craft, so that what a flask takes of the fluid is not the fluid of a craft.
  ["twin-flask"] = a_recipe{
    energy = 0.2, ingredients = {fluid("petroleum-gas", 50), item("iron-plate", 2)}, products = {item("twin-flask", 2)}, category = "crafting-with-fluid",
  },
  -- A gadget takes the gas, plastic bars (made in plants) and iron plates: a blueprint with a block that makes an item and a block that makes a fluid.
  ["gas-gadget"] = a_recipe{
    energy = 2, ingredients = {fluid("petroleum-gas", 50), item("plastic-bar", 2), item("iron-plate", 1)}, products = {item("gas-gadget", 1)}, category = "crafting-with-fluid",
  },
  -- A crate of flasks: the step that makes the flasks is not the last one, so the gas it takes cannot come from a part of the blueprint.
  ["gas-crate"] = a_recipe{energy = 1, ingredients = {item("gas-flask", 3), item("iron-plate", 1)}, products = {item("gas-crate", 1)}},
  -- A stack of crates: the flasks, which take the gas, are two steps below the last one.
  ["crate-stack"] = a_recipe{energy = 1, ingredients = {item("gas-crate", 2), item("iron-plate", 1)}, products = {item("crate-stack", 1)}},
  -- A pair of flasks, one of each fluid: two steps below the last one take fluids that machines make, each its own.
  ["flask-pair"] = a_recipe{energy = 1, ingredients = {item("gas-flask", 1), item("acid-flask", 1)}, products = {item("flask-pair", 1)}},
}
for name in pairs(oil_game.RECIPES) do
  config.recipes[name] = true
end

oil_game.ITEMS = {
  "iron-ore", "iron-plate", "copper-ore", "copper-plate", "steel-plate", "copper-cable", "electronic-circuit", "coal", "plastic-bar", "advanced-circuit", "sulfur",
  "explosives", "rocket", "battery", "accumulator", "barrel", "water-barrel", "crude-oil-barrel", "petroleum-gas-barrel", "sulfuric-acid-barrel", "gas-flask", "acid-flask", "gas-crate", "gas-gadget", "twin-flask", "circuit-box", "sulfur-pack",
  "iron-gear-wheel", "pipe", "engine-unit", "chemical-science-pack", "crate-stack", "flask-pair",
  "heavy-oil-barrel", "light-oil-barrel", "lubricant-barrel", "solid-fuel", "rocket-fuel", "electric-engine-unit", "flying-robot-frame",
  "processing-unit", "logistic-robot", "construction-robot", "exoskeleton-equipment", "power-armor",
}

-- The machines of the game: the assembling machines, the refinery (with the fluid boxes given) and the chemical plant.
-- The boiler of the base game: 1.8 megawatts (30000 joules a tick), burning coal, heating water to 165 degrees.
oil_game.BOILER = a_machine{
  type = "boiler", crafting_speed = false, size = 3, height = 2, burns = {"chemical"}, energy_usage = 30000, target_temperature = 165,
  pipe_boxes = oil_game.BOILER_BOXES,
}

---@param refinery_boxes table[]
---@return table
local function machines(refinery_boxes)
  return {
    ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
    ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, fluid_input = true},
    ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = refinery_boxes},
    ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = oil_game.PLANT_BOXES},
    boiler = oil_game.BOILER,
  }
end

-- The assembling machine 3 of the base game: the second's body and fluid boxes, a crafting speed of 1.25 and four module slots. The machines of
-- the game leave it out (a game without it); `oil_game.machines_with_assembler_3` has it.
oil_game.ASSEMBLER_3 = a_machine{crafting_speed = 1.25, size = 3, fluid_input = true, module_slots = 4}

-- The machines of the game, with the assembling machine 3 too: `the_game{machines = oil_game.machines_with_assembler_3()}`.
---@return table
function oil_game.machines_with_assembler_3()
  local list = machines(oil_game.REFINERY_BOXES)
  list["assembling-machine-3"] = oil_game.ASSEMBLER_3
  return list
end

-- The fake game: what `builders.fake_prototypes` takes, with `changes` merged in.
---@param changes? table
---@return table
function oil_game.the_game(changes)
  return builders.fake_prototypes(builders.merged(
    {furnace_speed = 1, items = oil_game.ITEMS, recipes = oil_game.RECIPES, machines = machines(oil_game.REFINERY_BOXES), fluid_data = oil_game.FLUID_DATA},
    changes))
end

-- The same game with the fluid boxes of the refinery that `boxes` says.
---@param boxes table[]
---@return table
function oil_game.the_game_with_refinery(boxes)
  return builders.fake_prototypes{
    furnace_speed = 1, items = oil_game.ITEMS, recipes = oil_game.RECIPES, machines = machines(boxes), fluid_data = oil_game.FLUID_DATA,
  }
end

-- The same game with the recipe of `name` missing.
---@param name string
---@return table
function oil_game.the_game_without_recipe(name)
  local recipes = {}
  for key, recipe in pairs(oil_game.RECIPES) do
    recipes[key] = key ~= name and recipe or nil
  end
  return builders.fake_prototypes{
    furnace_speed = 1, items = oil_game.ITEMS, recipes = recipes, machines = machines(oil_game.REFINERY_BOXES), fluid_data = oil_game.FLUID_DATA,
  }
end

-- Advanced oil processing, the crackings that turn its heavy and light oil into petroleum gas and the recipe that turns that into solid
-- fuel (see `config.cracking`), the lubricant made of its heavy oil, the barrels of the three, rocket fuel with the other recipes of
-- solid fuel, electric engine units, flying robot frames, processing units and what is made of them, as the base game has them: what `oil_game.the_cracking_game` adds to
-- the recipes. The crackings are not recipes a player picks.
oil_game.CRACKING_RECIPES = {
  ["solid-fuel-from-petroleum-gas"] = a_recipe{
    energy = 1, ingredients = {fluid("petroleum-gas", 20)}, products = {item("solid-fuel", 1)}, category = "chemistry", productivity = true,
  },
  ["lubricant"] = a_recipe{
    energy = 1, ingredients = {fluid("heavy-oil", 10)}, products = {fluid("lubricant", 10)}, category = "chemistry", productivity = true,
  },
  ["heavy-oil-barrel"] = a_recipe{
    energy = 0.2, ingredients = {fluid("heavy-oil", 50), item("barrel", 1)}, products = {item("heavy-oil-barrel", 1)}, category = "crafting-with-fluid",
  },
  ["light-oil-barrel"] = a_recipe{
    energy = 0.2, ingredients = {fluid("light-oil", 50), item("barrel", 1)}, products = {item("light-oil-barrel", 1)}, category = "crafting-with-fluid",
  },
  ["lubricant-barrel"] = a_recipe{
    energy = 0.2, ingredients = {fluid("lubricant", 50), item("barrel", 1)}, products = {item("lubricant-barrel", 1)}, category = "crafting-with-fluid",
  },
  ["empty-heavy-oil-barrel"] = a_recipe{
    energy = 0.2, ingredients = {item("heavy-oil-barrel", 1)}, products = {item("barrel", 1), fluid("heavy-oil", 50)}, category = "crafting-with-fluid",
  },
  ["empty-light-oil-barrel"] = a_recipe{
    energy = 0.2, ingredients = {item("light-oil-barrel", 1)}, products = {item("barrel", 1), fluid("light-oil", 50)}, category = "crafting-with-fluid",
  },
  ["empty-lubricant-barrel"] = a_recipe{
    energy = 0.2, ingredients = {item("lubricant-barrel", 1)}, products = {item("barrel", 1), fluid("lubricant", 50)}, category = "crafting-with-fluid",
  },
  -- Rocket fuel, and the other recipes of solid fuel that the base game has besides the one from petroleum gas.
  ["rocket-fuel"] = a_recipe{
    energy = 15, ingredients = {item("solid-fuel", 10), fluid("light-oil", 10)}, products = {item("rocket-fuel", 1)}, category = "crafting-with-fluid",
    productivity = true,
  },
  ["solid-fuel-from-light-oil"] = a_recipe{
    energy = 1, ingredients = {fluid("light-oil", 10)}, products = {item("solid-fuel", 1)}, category = "chemistry", productivity = true,
  },
  ["solid-fuel-from-heavy-oil"] = a_recipe{
    energy = 1, ingredients = {fluid("heavy-oil", 20)}, products = {item("solid-fuel", 1)}, category = "chemistry", productivity = true,
  },
  -- Electric engine units, which take lubricant, and the flying robot frames made of them with batteries, steel and circuits.
  ["electric-engine-unit"] = a_recipe{
    energy = 10, ingredients = {item("engine-unit", 1), item("electronic-circuit", 2), fluid("lubricant", 15)},
    products = {item("electric-engine-unit", 1)}, category = "crafting-with-fluid", productivity = true,
  },
  ["flying-robot-frame"] = a_recipe{
    energy = 20, ingredients = {item("electric-engine-unit", 1), item("battery", 2), item("steel-plate", 1), item("electronic-circuit", 3)},
    products = {item("flying-robot-frame", 1)}, productivity = true,
  },
  -- The robots, and the equipment made of electric engine units and processing units (which take sulfuric acid).
  ["processing-unit"] = a_recipe{
    energy = 10, ingredients = {item("electronic-circuit", 20), item("advanced-circuit", 2), fluid("sulfuric-acid", 5)},
    products = {item("processing-unit", 1)}, category = "crafting-with-fluid", productivity = true,
  },
  ["logistic-robot"] = a_recipe{energy = 0.5, ingredients = {item("flying-robot-frame", 1), item("advanced-circuit", 2)}, products = {item("logistic-robot", 1)}},
  ["construction-robot"] = a_recipe{energy = 0.5, ingredients = {item("flying-robot-frame", 1), item("electronic-circuit", 2)}, products = {item("construction-robot", 1)}},
  ["exoskeleton-equipment"] = a_recipe{
    energy = 10, ingredients = {item("processing-unit", 10), item("electric-engine-unit", 30), item("steel-plate", 20)}, products = {item("exoskeleton-equipment", 1)},
  },
  ["power-armor"] = a_recipe{
    energy = 20, ingredients = {item("processing-unit", 40), item("electric-engine-unit", 20), item("steel-plate", 40)}, products = {item("power-armor", 1)},
  },
  ["advanced-oil-processing"] = a_recipe{
    energy = 5, ingredients = {fluid("water", 50), fluid("crude-oil", 100)},
    products = {fluid("heavy-oil", 25), fluid("light-oil", 45), fluid("petroleum-gas", 55)}, category = "oil-processing", productivity = true,
  },
  -- Coal liquefaction takes coal, heavy oil and steam and makes more heavy oil than it takes (25 of the 90 are the oil it took, which
  -- productivity leaves out), with light oil and petroleum gas.
  ["coal-liquefaction"] = a_recipe{
    energy = 5, ingredients = {item("coal", 10), fluid("heavy-oil", 25), fluid("steam", 50)},
    products = {
      {name = "heavy-oil", amount = 90, type = "fluid", ignored_by_productivity = 25}, fluid("light-oil", 20), fluid("petroleum-gas", 10),
    },
    category = "oil-processing", productivity = true,
  },
  ["heavy-oil-cracking"] = a_recipe{
    energy = 2, ingredients = {fluid("water", 30), fluid("heavy-oil", 40)}, products = {fluid("light-oil", 30)}, category = "chemistry",
    productivity = true,
  },
  ["light-oil-cracking"] = a_recipe{
    energy = 2, ingredients = {fluid("water", 30), fluid("light-oil", 30)}, products = {fluid("petroleum-gas", 20)}, category = "chemistry",
    productivity = true,
  },
}

-- The stand-in game with advanced oil processing and its crackings, with `changes` merged in.
---@param changes? table
---@return table
function oil_game.the_cracking_game(changes)
  return oil_game.the_game(builders.merged({recipes = builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES)}, changes))
end

-- The rocket silo of the base game: 9 x 9 tiles, four module slots, one recipe fixed (the game gives it as a recipe prototype), no fluid boxes. It is
-- the machine of the recipes of the category "rocket-building" (see `config.machines`), which only the rocket part is.
oil_game.ROCKET_SILO = a_machine{type = "rocket-silo", crafting_speed = 1, size = 9, module_slots = 4, fixed_recipe = "rocket-part"}

-- The rocket part, which the silo makes of processing units, low density structures (copper plates, steel plates and plastic bar) and rocket fuel, as
-- the base game has them.
oil_game.ROCKET_RECIPES = {
  ["low-density-structure"] = a_recipe{
    energy = 15, ingredients = {item("copper-plate", 20), item("steel-plate", 2), item("plastic-bar", 5)}, products = {item("low-density-structure", 1)},
    productivity = true,
  },
  ["rocket-part"] = a_recipe{
    energy = 3, ingredients = {item("processing-unit", 1), item("low-density-structure", 1), item("rocket-fuel", 1)}, products = {item("rocket-part", 1)},
    category = "rocket-building", productivity = true,
  },
}

-- The stand-in game with the cracking recipes, the rocket part and the rocket silo, with `changes` merged in.
---@param changes? table
---@return table
function oil_game.the_rocket_game(changes)
  local list = machines(oil_game.REFINERY_BOXES)
  list["rocket-silo"] = oil_game.ROCKET_SILO
  return oil_game.the_cracking_game(builders.merged({
    machines = list, recipes = builders.merged(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES), oil_game.ROCKET_RECIPES),
  }, changes))
end

-- The names the machines of a blueprint are told apart by, for the validator: the chemical plants by the recipe they make, and the assembling machines
-- that fill a barrel with a fluid that machines of the blueprint make by the fluid (the one that fills a barrel with water takes it from a pump).
local PLANT_NAMES = {
  ["plastic-bar"] = "plastic-plant", sulfur = "sulfur-plant", explosives = "explosives-plant", ["sulfuric-acid"] = "acid-plant", battery = "battery-plant",
  ["heavy-oil-cracking"] = "heavy-plant", ["light-oil-cracking"] = "light-plant", ["solid-fuel-from-petroleum-gas"] = "fuel-plant",
  lubricant = "lubricant-plant", ["solid-fuel-from-light-oil"] = "light-fuel-plant", ["solid-fuel-from-heavy-oil"] = "heavy-fuel-plant",
}
-- The plants of a cracking at the east end of the blueprint, whose product goes out by a pipe of its own: a network apart from the one the
-- refineries' oil is in, though it is the same fluid.
local CONSUMER_NAMES = {["heavy-oil-cracking"] = "heavy-consumer", ["light-oil-cracking"] = "light-consumer"}
local FILLER_NAMES = {
  ["petroleum-gas-barrel"] = "gas-barrel-filler", ["sulfuric-acid-barrel"] = "acid-barrel-filler", ["gas-flask"] = "gas-barrel-filler", ["acid-flask"] = "acid-barrel-filler",
  ["twin-flask"] = "gas-barrel-filler",
  ["heavy-oil-barrel"] = "heavy-barrel-filler", ["light-oil-barrel"] = "light-barrel-filler", ["lubricant-barrel"] = "lubricant-barrel-filler",
  ["rocket-fuel"] = "rocket-assembler", ["electric-engine-unit"] = "engine-assembler",
}

-- The entities with the machines told apart by name, as the catalog has them: the plants by the recipe they make, the refineries of coal
-- liquefaction (which take heavy oil and steam) from those of the other recipes, and the first boiler of a column, which takes the water.
---@param entities table[]
---@return table[]
function oil_game.named(entities)
  local copies, first_boiler = {}, nil
  for index, entity in ipairs(entities) do
    copies[index] = {}
    for key, value in pairs(entity) do
      copies[index][key] = value
    end
    if entity.name == "chemical-plant" then
      copies[index].name = PLANT_NAMES[entity.recipe]
    elseif entity.name == "assembling-machine-2" and FILLER_NAMES[entity.recipe] then
      copies[index].name = FILLER_NAMES[entity.recipe]
    elseif entity.name == "oil-refinery" and entity.recipe == "coal-liquefaction" then
      copies[index].name = "coal-refinery"
    elseif entity.name == "boiler" and (not first_boiler or entity.position.y < first_boiler.position.y) then
      first_boiler = copies[index]
    end
  end
  if first_boiler then
    first_boiler.name = "first-boiler"
  end
  return copies
end

-- `named`, for a blueprint of a recipe that cracks an oil (heavy-oil-cracking or light-oil-cracking as the recipe picked): the plants of that
-- recipe are the consumer at the east end, named apart ("heavy-consumer", "light-consumer"). Any other recipe is named as `named` does.
---@param entities table[]
---@param recipe string  the recipe picked
---@return table[]
function oil_game.named_consumer(entities, recipe)
  local copies = oil_game.named(entities)
  for _, entity in ipairs(copies) do
    if entity.recipe == recipe and CONSUMER_NAMES[recipe] then
      entity.name = CONSUMER_NAMES[recipe]
    end
  end
  return copies
end

-- The oils of a blueprint that each part with machines that make or take them has pipes of its own for: the petroleum gas, the heavy oil and the
-- light oil. A blueprint has as many such systems as it has parts with refineries (each plastic, sulfur or solid fuel part makes its own
-- petroleum gas, as the oil blueprint of the lubricant makes its own heavy oil), at most (the spidertron, whose ingredients take processing units, the
-- electric engine units of the exoskeletons and the plastic of the low density structures, has the most):
local SYSTEMS = 40
local OIL_NETWORKS = {gas = true, heavy = true, light = true}
local REFINERY_RECIPES = {["basic-oil-processing"] = true, ["advanced-oil-processing"] = true}

-- Whether a catalog entry has a connection of a network of the oils.
local function takes_oil(entry)
  for flow in pairs(entry.fluid_connections or {}) do
    if OIL_NETWORKS[(entry.networks or {})[flow] or flow] then
      return true
    end
  end
  return false
end

-- `named`, for a blueprint with several parts that make or take the oils, each a system of pipes of its own (the plastic of the advanced circuits, the
-- sulfur of the batteries, the oil blueprint of the lubricant): each machine that has a connection of the gas, the heavy oil or the light oil is
-- named after its system, "name@1", "name@2", ... (see `oil_game.systems_catalog`). The parts are placed one after the other, each with its
-- refineries first (the refineries stand before the plants that crack, and the plants that take what they make come last), so a refinery after the
-- machines of a system starts the next one.
---@param entities table[]
---@return table[]
function oil_game.named_by_system(entities)
  local copies, catalog = oil_game.named(entities), oil_game.systems_catalog()
  local ordered = {}
  for _, entity in ipairs(copies) do
    ordered[#ordered + 1] = entity
  end
  table.sort(ordered, function(first, second) return first.entity_number < second.entity_number end)
  local system, has_machines = 1, false
  for _, entity in ipairs(ordered) do
    if entity.recipe == "basic-oil-processing" then
      entity.name = "basic-refinery"
    end
    if catalog[entity.name] and takes_oil(catalog[entity.name]) then
      if REFINERY_RECIPES[entity.recipe] and has_machines then
        system, has_machines = system + 1, false
      end
      has_machines = has_machines or not REFINERY_RECIPES[entity.recipe]
      assert(system <= SYSTEMS, "oil_game: more systems of the oils than the catalog has")
      entity.name = entity.name .. "@" .. system
    end
  end
  return copies
end

-- The catalog of the validator: what the machines of the stand-in game take and give through their pipes. The plants of the plastic take the gas at
-- one of their two connections and the plants that take two fluids name them (the sulfur, the acid), each fluid a network of its own. The machine that
-- fills a barrel with water takes it in the middle of its input side (`fluid_input`); the ones that fill it with the gas or the acid that machines of the
-- blueprint make are told apart by `named`, with that fluid's network at the same place.
---@return table
function oil_game.catalog()
  local entries = builders.a_catalog{}
  local plant = {kind = "machine", width = 3, height = 3, needs_power = true}
  local function plant_with(connections)
    local entry = {}
    for key, value in pairs(plant) do
      entry[key] = value
    end
    entry.fluid_connections = connections
    return entry
  end
  entries["assembling-machine-1"] = plant
  for _, name in ipairs({"assembling-machine-2", "assembling-machine-3"}) do -- the machine that fills a barrel with water takes it in the middle of its input side
    entries[name] = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_input = {["water-barrel"] = true, ["crude-oil-barrel"] = true}}
  end
  entries["gas-barrel-filler"] = plant_with({gas = {{x = 1, y = -1}}})
  entries["acid-barrel-filler"] = plant_with({acid = {{x = 1, y = -1}}})
  entries["oil-refinery"] = {
    kind = "machine", width = 5, height = 5, needs_power = true, networks = {input = "crude", output = "gas"},
    fluid_connections = {input = {{x = 1, y = 5}, {x = 3, y = 5}}, output = {{x = 0, y = -1}, {x = 2, y = -1}, {x = 4, y = -1}}},
  }
  entries["plastic-plant"] = {
    kind = "machine", width = 3, height = 3, needs_power = true, networks = {input = "gas"}, fluid_connections = {input = {{x = 0, y = -1}, {x = 2, y = -1}}},
  }
  entries["sulfur-plant"] = plant_with({water = {{x = 0, y = -1}}, gas = {{x = 2, y = -1}}})
  entries["explosives-plant"] = plant_with({water = {{x = 0, y = -1}, {x = 2, y = -1}}})
  entries["acid-plant"] = plant_with({water = {{x = 0, y = -1}, {x = 2, y = -1}}, acid = {{x = 0, y = 3}, {x = 2, y = 3}}})
  entries["battery-plant"] = plant_with({acid = {{x = 0, y = -1}, {x = 2, y = -1}}})
  entries["rocket-silo"] = {kind = "machine", width = 9, height = 9, needs_power = true}
  return entries
end

-- The catalog of a blueprint of cracked oil, for both poles: the refinery, the plants of each cracking and those of the solid fuel (told
-- apart by `named`) with a network of pipes for each fluid, underground pipes whose ends may close a run of pipes (see
-- scripts/cracking.lua), and the chests.
---@return table
function oil_game.cracking_catalog()
  local entries = oil_game.with_medium_pole(oil_game.catalog())
  local function machine(size, connections)
    return {kind = "machine", width = size, height = size, needs_power = true, fluid_connections = connections}
  end
  entries["oil-refinery"] = machine(5, {
    water = {{x = 1, y = 5}}, crude = {{x = 3, y = 5}}, heavy = {{x = 0, y = -1}}, light = {{x = 2, y = -1}}, gas = {{x = 4, y = -1}},
  })
  entries["heavy-plant"] = machine(3, {water = {{x = 0, y = -1}}, heavy = {{x = 2, y = -1}}, light = {{x = 0, y = 3}, {x = 2, y = 3}}})
  entries["light-plant"] = machine(3, {water = {{x = 0, y = -1}}, light = {{x = 2, y = -1}}, gas = {{x = 0, y = 3}, {x = 2, y = 3}}})
  entries["fuel-plant"] = machine(3, {gas = {{x = 0, y = -1}, {x = 2, y = -1}}})
  entries["lubricant-plant"] = machine(3, {heavy = {{x = 0, y = -1}, {x = 2, y = -1}}, lubricant = {{x = 0, y = 3}, {x = 2, y = 3}}})
  -- The recipes that take an oil and make solid fuel (items), and the crackings of the consumer, whose product goes out by a pipe of its own.
  entries["light-fuel-plant"] = machine(3, {light = {{x = 0, y = -1}, {x = 2, y = -1}}})
  entries["heavy-fuel-plant"] = machine(3, {heavy = {{x = 0, y = -1}, {x = 2, y = -1}}})
  entries["heavy-consumer"] = machine(3, {water = {{x = 0, y = -1}}, heavy = {{x = 2, y = -1}}, made = {{x = 0, y = 3}, {x = 2, y = 3}}})
  entries["light-consumer"] = machine(3, {water = {{x = 0, y = -1}}, light = {{x = 2, y = -1}}, made = {{x = 0, y = 3}, {x = 2, y = 3}}})
  -- Coal liquefaction: its refinery takes the heavy oil it makes (its first box and its first output are one network) and steam, and its
  -- boilers, which stand facing east, take the water at one end of the first one and give the steam at the middle of their east side.
  entries["coal-refinery"] = machine(5, {
    heavy = {{x = 1, y = 5}, {x = 0, y = -1}}, steam = {{x = 3, y = 5}}, light = {{x = 2, y = -1}}, gas = {{x = 4, y = -1}},
  })
  entries.boiler = {kind = "machine", width = 3, height = 2, turns = true, fluid_connections = {steam = {{x = 1, y = -1}}}}
  entries["first-boiler"] = {
    kind = "machine", width = 3, height = 2, turns = true, fluid_connections = {water = {{x = -1, y = 1}}, steam = {{x = 1, y = -1}}},
  }
  for _, chest in ipairs({"wooden-chest", "iron-chest", "steel-chest", "storage-chest"}) do
    entries[chest] = {kind = "chest", width = 1, height = 1}
  end
  for _, fluid in ipairs({"heavy", "light", "lubricant"}) do
    entries[fluid .. "-barrel-filler"] = machine(3, {[fluid] = {{x = 1, y = -1}}})
  end
  entries["rocket-assembler"] = machine(3, {light = {{x = 1, y = -1}}})
  entries["engine-assembler"] = machine(3, {lubricant = {{x = 1, y = -1}}})
  entries[builders.NAMES.pipe_to_ground].caps = true
  return entries
end

-- `named_by_system` for a blueprint of a recipe that empties a barrel: the assembling machines that empty one are "barrel-emptier", and the one that fills a
-- barrel with water takes it by a connection like the ones that fill a barrel with the fluids of machines ("water-barrel-filler", network "water").
---@param entities table[]
---@return table[]
function oil_game.named_emptying(entities)
  local copies = oil_game.named_by_system(entities)
  for _, entity in ipairs(copies) do
    if entity.recipe and entity.recipe:match("^empty%-.+%-barrel$") then
      entity.name = "barrel-emptier"
    elseif entity.recipe == "water-barrel" or entity.recipe == "crude-oil-barrel" then
      entity.name = "water-barrel-filler"
    end
  end
  return copies
end

-- The catalog for `named_emptying`: the machine that empties a barrel gives its fluid in the middle of the side opposite to the one it faces (the south
-- side, as it faces north), into a network of its own, which is the pipe east of its belt.
---@return table
function oil_game.emptying_catalog()
  local entries = oil_game.systems_catalog()
  entries["barrel-emptier"] = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_connections = {emptied = {{x = 1, y = 3}}}}
  entries["water-barrel-filler"] = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_connections = {water = {{x = 1, y = -1}}}}
  return entries
end

-- The catalog of a blueprint with several systems of the oils (see `named_by_system`): the machines with a connection of the gas, the heavy oil or the
-- light oil once for each system, with the networks "gas#1", "heavy#1", "light#1", "gas#2", ..., and the refinery of basic oil processing.
---@return table
function oil_game.systems_catalog()
  local entries = oil_game.cracking_catalog()
  entries["basic-refinery"] = {
    kind = "machine", width = 5, height = 5, needs_power = true,
    fluid_connections = {crude = {{x = 1, y = 5}, {x = 3, y = 5}}, gas = {{x = 0, y = -1}, {x = 2, y = -1}, {x = 4, y = -1}}},
  }
  local found = {}
  for name, entry in pairs(entries) do
    found[name] = entry
    if takes_oil(entry) then
      for system = 1, SYSTEMS do
        local copy = {}
        for key, value in pairs(entry) do
          copy[key] = value
        end
        copy.networks = {}
        for flow in pairs(entry.fluid_connections) do
          local network = (entry.networks or {})[flow] or flow
          copy.networks[flow] = OIL_NETWORKS[network] and network .. "#" .. system or network
        end
        found[name .. "@" .. system] = copy
      end
    end
  end
  return found
end

-- The catalog entry of a machine of the sulfuric acid of one system: the chemical plants of the acid and the battery, and the assembling machine of the
-- processing units, which takes it in the middle of the side it faces.
---@param catalog table
---@param name string
---@param system integer
---@return table
local function acid_entry(catalog, name, system)
  local entry = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_connections = {acid = {{x = 1, y = -1}}}}
  for key, value in pairs(catalog[name] and catalog[name].fluid_connections and catalog[name] or {}) do
    entry[key] = value
  end
  entry.networks = {acid = "acid#" .. system}
  return entry
end

-- The systems of the sulfuric acid told apart, as `oil_game.named_by_system` tells those of the oils: the processing units have a chain of their own and
-- so do the batteries, and a plant of the acid after a machine that takes it starts the next one (the validator would report a system named wrong).
---@param named table[]  the entities, with the machines named (see `named_by_system`)
---@param catalog table  the catalog of the systems (see `systems_catalog`), which gets the entries of the machines of each system of the acid
---@return table[] named
---@return table catalog
function oil_game.acid_apart(named, catalog)
  local ordered = {table.unpack(named)}
  table.sort(ordered, function(first, second) return first.entity_number < second.entity_number end)
  local system, taken = 1, false
  for _, entity in ipairs(ordered) do
    local takes = entity.recipe == "processing-unit" or entity.name == "battery-plant"
    if entity.name == "acid-plant" and taken then
      system, taken = system + 1, false
    end
    if takes or entity.name == "acid-plant" then
      local name = entity.name .. "~" .. system
      catalog[name] = catalog[name] or acid_entry(catalog, entity.name, system)
      entity.name, taken = name, taken or takes
    end
  end
  return named, catalog
end

-- The catalog with the medium electric pole, which the design with one belt of each material uses.
---@param entries table
---@return table
function oil_game.with_medium_pole(entries)
  entries[builders.POLES.medium.name] = {
    kind = "pole", width = 1, height = 1, supply_radius = builders.POLES.medium.supply_distance, wire_reach = builders.POLES.medium.wire_distance,
  }
  return entries
end

-- What the message says the blueprint takes a minute, by the name of the item or the fluid, as the message words the amount.
---@param result {message: table}
---@return table<string, string>
function oil_game.taken(result)
  local amounts = {}
  for _, part in ipairs(result.message[4]) do
    if type(part) == "table" and part[1] == "blueprint-generation.raw-amount" then
      local name = part[3][1]:gsub("^%a+%-name%.", "")
      amounts[name] = part[2]
    end
  end
  return amounts
end

-- The names of what the message says the blueprint takes, in the order it lists them (the raw items, then the fuel, then the fluids).
---@param result {message: table}
---@return string[]
function oil_game.taken_in_order(result)
  local names = {}
  for _, part in ipairs(result.message[4]) do
    if type(part) == "table" and part[1] == "blueprint-generation.raw-amount" then
      local name = part[3][1]:gsub("^%a+%-name%.", "")
      names[#names + 1] = name
    end
  end
  return names
end

-- The names of the items shown on the display panels of the blueprint, sorted.
---@param entities bpgen.Entity[]
---@return string[]
function oil_game.panels_of(entities)
  local icons = {}
  for _, entity in ipairs(entities) do
    if entity.name == "display-panel" then
      icons[#icons + 1] = entity.icon.name
    end
  end
  table.sort(icons)
  return icons
end

return oil_game
