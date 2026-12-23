-- scripts/config.lua
-- Everything the generator hardcodes for now, kept in one place. Later
-- iterations will replace these constants with choices made from the
-- player's research and settings.
--
-- A file that ends with `return <value>` is a "module": `require` runs the file
-- once and hands that value to whoever asked for it.

---@class bpgen.CrackingRecipes  how one product of a recipe that makes several is made, with the recipe's other products turned into it or into an item
---@field crack string[]  the recipes that crack the other products, in the order the fluids pass them
---@field leftover? string  the recipe that turns the fluid left after them into an item, which the blueprint stores or sends out on a belt

---@class bpgen.Config
---@field entities {inserter: string, long_inserter: string, fast_inserter: string, bulk_inserter: string, beacon: string, lamp: string,panel: string, pipe: string, pipe_to_ground: string, pump: string, chests: string[], poles: string[], belts: bpgen.BeltTier[]}
---@field fluid_chains table<string, string>  the recipe of the chain that makes a fluid that another recipe takes besides items, by the name of the fluid, built as a block beside the plants of that recipe, or beside the column of a step of a recipe on belts that takes the fluid (a barrel of it)
---@field fluid_makers table<string, string[]>  the recipes that make a fluid that another recipe takes, by the name of the fluid, from the one every blueprint can count on to the best: the blueprint is built with the last that the force has unlocked, as a row of machines ahead of the recipe, or as the blueprint of an oil recipe (see `cracking`), or beside the column of a step of a recipe on belts that takes the fluid (a barrel of it)
---@field item_makers table<string, string>  by an item that several recipes make, the one that makes it
---@field oil_fluids table<string, string>  by fluid that a step of a recipe on belts takes, the recipe whose oil blueprint makes it, built beside the column of the step
---@field cracked_fluids table<string, string>  by fluid, the oil recipe whose blueprint for that fluid makes it for a recipe that takes it
---@field pipe_to_ground_reach integer  the most tiles an underground pipe spans, from one end to the other
---@field fluid_pipeline_tiles integer  how many tiles a run of pipes may span along a side, the machines that are fed from it with it
---@field machines table<string, bpgen.MachineChoice|nil>  the machine for each recipe category, nil for a category with none
---@field keeps_product table<string, true>  by type of machine prototype, the machines that keep what they make (the rocket silo): their step has no output side
---@field modules {speed: string[], efficiency: string[], productivity: string[]}  the tiers of each kind of module
---@field default_recipe string  the recipe the window starts with, when the force has unlocked it
---@field default_products table<string, string>  the recipes that make several things, of which the player picks one in the window, each with the product picked at the start
---@field cracking table<string, table<string, bpgen.CrackingRecipes>>  by recipe and product asked for, how the recipe's other products are dealt with
---@field steam_makers table<string, bpgen.MachineChoice>  by fluid that a recipe takes and boilers make (steam), the boilers that make it, from the one every blueprint can count on to the best, and the item each burns
---@field enrichment table<string, table<string, string>>  by recipe and the item its rate is of, the recipe that makes more of that item from the excess of the other (the Kovarex process), once the force has unlocked it

---@type bpgen.Config
local config = {
  -- The building blocks used in every blueprint.
  entities = {
    inserter = "inserter",
    long_inserter = "long-handed-inserter", -- for a second input belt (recipes with three or four ingredients) when the belts cannot be woven
    fast_inserter = "fast-inserter", -- for a machine whose side needs more than one plain inserter moves, once researched
    bulk_inserter = "bulk-inserter", -- for a side that needs more than one fast inserter moves, once researched
    beacon = "beacon", -- between the two machines of each pair of a column of more than three machines, with speed modules, once researched (see scripts/generator/module_data.lua)
    lamp = "small-lamp", -- the lights of the blueprint, once researched (see scripts/lights.lua)
    panel = "display-panel", -- beside each belt the player brings in, once researched, showing its item (see scripts/labels.lua)
    pipe = "pipe", -- the trunk of pipes of a step that takes a fluid (see scripts/layout.lua)
    pipe_to_ground = "pipe-to-ground", -- under the belts of that step, from the trunk to its machines
    pump = "pump", -- at the water inlet in the corner where the belts come in: one pump serves up to 320 tiles of pipe
    -- Where what the blueprint makes in excess goes (solid fuel left of an oil recipe, see `cracking`; uranium-235 or uranium-238, see
    -- `centrifuges`): the last of these that the force has researched. The active provider chest offers what is put in it to the robots of
    -- the logistic network, so once the force has it, the excess is taken away instead of filling a chest.
    chests = {"wooden-chest", "iron-chest", "steel-chest", "storage-chest", "active-provider-chest"},

    -- The tiers of a building, from the one every blueprint can count on to the best: the blueprint is built with the
    -- last tier the force has unlocked (and the game has; nothing is known without a force, which gets the first tier;
    -- see `game_data.best_tier` in scripts/generator/). A tier is not held to the size of the first.
    -- The poles: the medium pole powers a 7 x 7 area and reaches 9 tiles (see scripts/layout.lua).
    poles = {"small-electric-pole", "medium-electric-pole"},
    -- The belts: a tier is a belt, a splitter and an underground belt, all three or none (the game unlocks the fast
    -- ones together): a basic splitter or underground belt in the line of a fast belt would carry half of it, and the lanes
    -- the planner counts would not arrive. The splitter and the underground belt are for the input design that brings in one
    -- belt of each material, which divides and merges the belts itself (see scripts/inputs.lua). A lane of a fast belt carries
    -- twice what the basic one's does, and a lane of an express belt three times.
    belts = {
      {belt = "transport-belt", splitter = "splitter", underground = "underground-belt"},
      {belt = "fast-transport-belt", splitter = "fast-splitter", underground = "fast-underground-belt"},
      {belt = "express-transport-belt", splitter = "express-splitter", underground = "express-underground-belt"},
    },
  },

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

  -- How far apart the two ends of an underground pipe may be: the wiki (Pipe to ground) says "the maximum distance at which an
  -- underground pipe can connect is 10 tiles, resulting in a gap of 9 tiles in between".
  pipe_to_ground_reach = 10,

  -- How far a run of pipes without a pump may spread: the wiki (Fluid system) says a pipeline "has no limit on its flow" and carries
  -- fluid instantly "as long as the pipeline is not too long", which it takes as outside an area of 320 x 320 tiles. A row of machines
  -- has no more of them than stand in that many tiles one under the other.
  fluid_pipeline_tiles = 320,

  -- The machine that makes the recipes of each category, and the item each machine burns
  -- (`fuels`, by machine; leave an electric machine out of it). A recipe whose categories are not
  -- listed here cannot be made. Only a step fed raw items can burn fuel, since the fuel
  -- rides on the belt that carries the raw items. `tiers` are the machines from the one every
  -- blueprint can count on to the best, built with the last the force has unlocked (see the tiers of
  -- `entities`). A tier is not held to the size or the fuel of the first: what a better machine needs of the layout is for the
  -- planner and the layouts to read from the game.
  machines = {
    -- The steel furnace burns the same fuel, at twice the speed, in the same 2 x 2 tiles. The electric furnace is 3 x 3, burns none and holds
    -- two modules, so its plates and bricks can take them.
    smelting = {tiers = {"stone-furnace", "steel-furnace", "electric-furnace"}, fuels = {["stone-furnace"] = "coal", ["steel-furnace"] = "coal"}},
    -- The assembling machine 3 has the 3 x 3 body and the fluid boxes of the second, with a crafting speed of 1.25 and four module slots
    -- (the game says all of it), so a step needs fewer machines and its modules fill four slots.
    crafting = {tiers = {"assembling-machine-1", "assembling-machine-2", "assembling-machine-3"}}, -- electric: no fuel
    ["advanced-crafting"] = {tiers = {"assembling-machine-1", "assembling-machine-2", "assembling-machine-3"}}, -- engine units: the assembling machines make this category too
    ["crafting-with-fluid"] = {tiers = {"assembling-machine-2", "assembling-machine-3"}}, -- concrete: the first assembling machine with a fluid input, which has a 3 x 3 body
    ["oil-processing"] = {tiers = {"oil-refinery"}}, -- basic oil processing: a machine of 5 x 5 that takes and gives fluids only
    chemistry = {tiers = {"chemical-plant"}}, -- solid fuel: a machine of 3 x 3 with two connections to take a fluid and two to give one
    centrifuging = {tiers = {"centrifuge"}}, -- uranium processing: a machine of 3 x 3 with two module slots, no fluids
    ["rocket-building"] = {tiers = {"rocket-silo"}}, -- the rocket part: a machine of 9 x 9 with four module slots, no fluids, that keeps what it makes (see `keeps_product`)
  },

  -- The types of machine that keep what they make, so that no inserter takes it out: the rocket silo puts its rocket parts into the rocket. A
  -- step made in one has no output inserters and no output belt, and runs as fast as its input side feeds it (see `bpgen.InserterLimits.max_output`).
  -- Only the step that makes the final product of the blueprint can be made in one: no belt takes what it makes on to another step (a game
  -- with a recipe that takes what such a machine makes is a stop with a message, see `check_can_feed` in scripts/generator/recipe_tree.lua).
  keeps_product = {
    ["rocket-silo"] = true,
  },

  -- The modules of each kind, from the first tier to the best: the machines ask for the last one the force has researched,
  -- none without a force (see scripts/generator/module_data.lua).
  modules = {
    speed = {"speed-module", "speed-module-2", "speed-module-3"},
    efficiency = {"efficiency-module", "efficiency-module-2", "efficiency-module-3"},
    productivity = {"productivity-module", "productivity-module-2", "productivity-module-3"},
  },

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

  -- The boilers that make a fluid a recipe takes besides its items (coal liquefaction takes steam), by the fluid, and the item each
  -- burns (`tiers` and `fuels` as in `machines`): the blueprint has as many as the steam of the refineries takes, in a column beside the
  -- belt of coal that feeds them and the refineries (see scripts/liquefaction.lua). A boiler is 3 x 2 and takes its water in at one end.
  steam_makers = {
    steam = {tiers = {"boiler"}, fuels = {boiler = "coal"}},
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
