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
---@field recipes table<string, true>  the recipes a player may ask for, by recipe name; the rate is of the product of the recipe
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
---@field default_recipe string  the recipe the window starts with; must be a key of `recipes`
---@field default_products table<string, string>  the recipes of `recipes` that make several things, of which the player picks one in the window, each with the product picked at the start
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

  -- The recipes a player can ask for, which the window offers (the rate is of the product of the recipe, or of the one the player picks
  -- of a recipe that makes several: see `default_products`). The recipe is built in the machine of its category (see `machines`), and how
  -- the items it takes are made comes from the game's recipes: the generator follows them back through the intermediate products until it
  -- reaches raw items (see scripts/chain.lua). Each is named for the item it makes but the two oil processing recipes, which make fluids.
  recipes = {
    ["iron-plate"] = true,
    ["copper-plate"] = true,
    ["stone-brick"] = true,
    ["iron-gear-wheel"] = true,
    ["copper-cable"] = true,
    ["wooden-chest"] = true,
    ["iron-chest"] = true,
    ["pipe"] = true,
    ["stone-furnace"] = true,
    ["firearm-magazine"] = true,
    ["light-armor"] = true,
    ["electronic-circuit"] = true,
    ["small-electric-pole"] = true,
    -- Three ingredients: a second input belt, woven with the first (see scripts/weave.lua), or reached by long-handed
    -- inserters while the force has not got what the weave is made of.
    ["inserter"] = true,
    ["long-handed-inserter"] = true,
    ["fast-inserter"] = true,
    ["assembling-machine-1"] = true,
    ["electric-mining-drill"] = true,
    ["burner-mining-drill"] = true,
    ["radar"] = true,
    ["rocket-launcher"] = true,
    ["gun-turret"] = true,
    ["submachine-gun"] = true,
    ["steam-engine"] = true,
    ["steam-turbine"] = true,
    ["lab"] = true,
    ["splitter"] = true,
    ["fast-splitter"] = true,
    ["small-lamp"] = true,
    ["power-switch"] = true,
    -- Four ingredients.
    ["programmable-speaker"] = true,
    ["shotgun"] = true,
    ["transport-belt"] = true,
    ["burner-inserter"] = true,
    ["pipe-to-ground"] = true,
    ["boiler"] = true,
    ["offshore-pump"] = true,
    ["automation-science-pack"] = true,
    ["logistic-science-pack"] = true, -- two made ingredients, an inserter and a transport belt
    ["underground-belt"] = true,
    ["repair-pack"] = true,
    ["shotgun-shell"] = true,
    -- Made through steel plate, a furnace that eats iron plates and burns fuel: only with one belt of each material (see scripts/inputs.lua).
    ["steel-plate"] = true,
    ["steel-chest"] = true,
    ["heavy-armor"] = true,
    -- More products with the game's own recipes, each checked at every rate: most are made through steel or engine units, so they need the
    -- design with one belt of each material (the table of DEVELOPMENT.md says which).
    ["stone-wall"] = true,
    ["gate"] = true,
    ["fluid-wagon"] = true,
    ["solar-panel"] = true,
    ["pumpjack"] = true,
    ["assembling-machine-2"] = true,
    ["iron-stick"] = true,
    ["barrel"] = true,
    ["engine-unit"] = true, -- the category `advanced-crafting`
    ["storage-tank"] = true,
    ["fast-transport-belt"] = true,
    ["fast-underground-belt"] = true,
    ["medium-electric-pole"] = true,
    ["big-electric-pole"] = true,
    ["pump"] = true,
    ["rail"] = true,
    ["train-stop"] = true,
    ["rail-signal"] = true,
    ["rail-chain-signal"] = true,
    ["locomotive"] = true,
    ["cargo-wagon"] = true,
    ["car"] = true,
    ["arithmetic-combinator"] = true,
    ["decider-combinator"] = true,
    ["constant-combinator"] = true,
    ["display-panel"] = true,
    ["landfill"] = true,
    ["steel-furnace"] = true,
    ["piercing-rounds-magazine"] = true,
    ["grenade"] = true,
    -- Takes a fluid (water): its machines have a pipe in the middle row of their input side (see scripts/layout.lua).
    ["concrete"] = true,
    ["refined-concrete"] = true, -- concrete (a column of its own that takes water) with steel plate and iron sticks, and water
    -- A step with one ingredient on top of a step with several inputs: the column of machines stands beside the column that takes them.
    ["hazard-concrete"] = true,
    ["refined-hazard-concrete"] = true,
    -- Three made ingredients (piercing rounds, a grenade and walls), one belt of each material only (steel, and coal for the grenade).
    ["military-science-pack"] = true,
    -- Made through steel plate (and engine units for the turret), so one belt of each material only.
    ["chemical-plant"] = true,
    ["flamethrower"] = true,
    ["defender-capsule"] = true, -- piercing rounds magazines, electronic circuits and gear wheels
    ["flamethrower-turret"] = true,
    -- Five made ingredients (steel plate, gear wheels, bricks, circuits and pipes): the first step with a third woven belt, which needs the
    -- medium electric pole as well (see scripts/weave.lua).
    ["oil-refinery"] = true,
    -- A recipe that takes a fluid and makes a fluid is built as a row of machines with a pipe along one side that brings the fluid
    -- in and a pipe along the other that takes the product away, and no belts (see scripts/fluid_row.lua); the rate is units of the
    -- fluid a minute. Advanced oil processing and coal liquefaction make petroleum gas too, with other inputs and other products,
    -- which that row does not take.
    ["basic-oil-processing"] = true,
    -- Makes three fluids, of which the player picks one in the window: petroleum gas is built with the other two cracked into it, light oil
    -- with the heavy oil cracked into it and the petroleum gas turned into solid fuel, and heavy oil with both the others turned into solid
    -- fuel (see `cracking`).
    ["advanced-oil-processing"] = true,
    -- Makes the same three fluids from coal, the heavy oil it makes itself and steam, so its refineries take the heavy oil back from their
    -- own output, and boilers make its steam: the layouts of advanced oil processing east of the refineries, with the boilers and the
    -- belts of coal west of them (see `cracking`, `steam_makers` and scripts/liquefaction.lua).
    ["coal-liquefaction"] = true,
    -- Takes one fluid of advanced oil processing and makes a fluid: the layout of that fluid, with the plants of the recipe east of it
    -- (see `cracked_fluids`).
    ["lubricant"] = true,
    -- A recipe that takes one fluid and nothing else and makes an item: chemical plants with the machines that make the fluid ahead
    -- of them (see `fluid_makers`), a pipe that is the one the fluid goes out of the one and comes in to the other, and the item on a
    -- belt (see scripts/fluid_plant.lua). The rate is of the item. The other recipes of solid fuel take light oil and heavy oil.
    ["solid-fuel-from-petroleum-gas"] = true,
    -- The same with a second fluid that nothing makes (water: raw, like an ore, it comes in by a pipe with a display panel): the plants
    -- are mirrored in turn, with two columns of pipes beside them (see scripts/fluid_plant.lua).
    ["sulfur"] = true,
    -- A recipe that takes one fluid and one raw item (coal): the item comes in by a belt at the top left corner, like an ore, to an
    -- inserter at each plant, which drops what it makes with a long-handed inserter over that belt.
    ["plastic-bar"] = true,
    -- A fluid made from two items and a fluid, in plants, from an item made in plants (sulfur, with the machines that make its fluid) and an
    -- item made on belts (iron plate): the blueprint is the chain of everything, from the raw ores and fluids (see scripts/item_fluid_chain.lua).
    ["sulfuric-acid"] = true,
    -- The same chain for an item: made from an item made in plants (sulfur) and a raw item (coal) that comes in by a belt, and a fluid.
    ["explosives"] = true,
    -- An item made in plants from two items that are made on belts (iron plate, copper plate) and a fluid that a chain of its own makes (the
    -- sulfuric acid, see `fluid_chains`): the blueprint is all of it, from the raw ores and fluids (see scripts/item_fluid_chain.lua).
    ["battery"] = true,
    -- Recipes that take an item made in plants (plastic bar, explosives, battery) or, in any step, a fluid that machines make (petroleum gas,
    -- sulfuric acid): the part that makes it stands beside the columns of the recipe (see scripts/plants_block.lua and scripts/layout/rows.lua). The barrels are
    -- made of steel, so only the design that brings in one belt of each material builds them.
    ["bulk-inserter"] = true,
    ["cliff-explosives"] = true,
    ["accumulator"] = true,
    ["speed-module"] = true,
    ["efficiency-module"] = true,
    ["productivity-module"] = true,
    ["advanced-circuit"] = true,
    ["chemical-science-pack"] = true, -- engine units, advanced circuits and sulfur: two parts made in plants, one blueprint
    ["rocket"] = true,
    ["flamethrower-ammo"] = true,
    ["modular-armor"] = true,
    ["solar-panel-equipment"] = true,
    ["battery-equipment"] = true,
    ["belt-immunity-equipment"] = true,
    ["night-vision-equipment"] = true,
    ["energy-shield-equipment"] = true,
    ["land-mine"] = true,
    ["water-barrel"] = true,
    ["crude-oil-barrel"] = true,
    ["petroleum-gas-barrel"] = true,
    ["sulfuric-acid-barrel"] = true,
    -- The oils of advanced oil processing and lubricant, in barrels: their blueprint stands beside the column that fills them (see `oil_fluids`).
    ["heavy-oil-barrel"] = true,
    ["light-oil-barrel"] = true,
    ["lubricant-barrel"] = true,
    -- Solid fuel, which plants make from petroleum gas (see `item_makers`), and light oil from the light oil blueprint (see
    -- `oil_fluids`): a part of each stands beside its assemblers, planned for the rate on its own. Matching their outputs to each other
    -- would take circuits that switch machines on and off.
    ["rocket-fuel"] = true,
    -- Take lubricant from the lubricant blueprint beside their column (see `oil_fluids`); the frames also take batteries, from plants.
    -- Made through steel plate, so one belt of each material only.
    ["electric-engine-unit"] = true,
    ["flying-robot-frame"] = true,
    -- Made of those: the robots, and the equipment that takes electric engine units and processing units (which take sulfuric acid).
    ["logistic-robot"] = true,
    ["construction-robot"] = true,
    ["exoskeleton-equipment"] = true,
    ["power-armor"] = true,
    -- Made through steel plate, so one belt of each material only.
    ["piercing-shotgun-shell"] = true,
    ["poison-capsule"] = true,
    ["slowdown-capsule"] = true,
    -- Take plastic bar, in their advanced circuits or as an ingredient of their own.
    ["substation"] = true,
    ["tank"] = true,
    ["low-density-structure"] = true,
    ["passive-provider-chest"] = true,
    ["storage-chest"] = true,
    ["roboport"] = true,
    ["selector-combinator"] = true,
    ["electric-furnace"] = true,
    ["distractor-capsule"] = true,
    -- Take explosives, or batteries.
    ["cannon-shell"] = true,
    ["explosive-cannon-shell"] = true,
    ["explosive-rocket"] = true, -- explosives twice, in the rocket and on their own: a block of them for each
    ["laser-turret"] = true,
    ["personal-roboport-equipment"] = true,
    -- Processing units, which take sulfuric acid, and what is made from them: the chain of the acid stands beside their column.
    ["processing-unit"] = true,
    ["speed-module-2"] = true,
    ["efficiency-module-2"] = true,
    ["productivity-module-2"] = true,
    ["battery-mk2-equipment"] = true,
    ["energy-shield-mk2-equipment"] = true,
    ["personal-laser-defense-equipment"] = true,
    ["discharge-defense-equipment"] = true,
    -- Uranium ore in centrifuges: a recipe that makes two items from one raw item, by chance. The rate is of the one it makes less of
    -- (uranium-235), the other (uranium-238) is what the machines have in excess: it rides the other lane of the product belt and what
    -- the lane cannot carry goes into chests (see scripts/centrifuges.lua).
    ["uranium-processing"] = true,
    -- The fuel cell takes both of them, with iron plates: one column of those centrifuges makes both items, one on each lane of the belt that
    -- takes them to the assembling machines, so it is planned for the uranium-235 the cells take and has the uranium-238 in excess, which is
    -- plenty (a cell takes 19 of it for 1 of the other, and the centrifuges make 142). Once the force has the Kovarex process (see
    -- `enrichment`) its column has pairs of machines too, which make more uranium-235 of the uranium-238 the cell does not take.
    ["uranium-fuel-cell"] = true,
    -- The atomic bomb takes uranium-235 alone (with processing units and explosives, made in plants), so its centrifuges put that on the belt and
    -- the uranium-238 into the chests, or into pairs of Kovarex machines once the force has that process. Nuclear fuel is made in a centrifuge
    -- itself, from uranium-235 and rocket fuel.
    ["atomic-bomb"] = true,
    ["nuclear-fuel"] = true,
    -- The spent fuel cells go back into uranium-238 in a centrifuge. Nothing makes a spent cell in a blueprint (a reactor does), so they come in
    -- like a raw item.
    ["nuclear-fuel-reprocessing"] = true,
    -- The express belts take the fast ones with gears and lubricant (the splitter advanced circuits too), the lubricant from the lubricant
    -- blueprint (see `oil_fluids`).
    ["express-transport-belt"] = true,
    ["express-underground-belt"] = true,
    ["express-splitter"] = true,
    -- Assembling machine 3 (two of the second and four speed modules), the beacon, the modules of the third tier (four of the second, advanced
    -- circuits and processing units), and what the late buildings take: the rocket silo, the cargo landing pad and the satellite.
    ["assembling-machine-3"] = true,
    ["beacon"] = true,
    ["speed-module-3"] = true,
    ["efficiency-module-3"] = true,
    ["productivity-module-3"] = true,
    ["rocket-silo"] = true,
    ["cargo-landing-pad"] = true,
    ["satellite"] = true,
    -- The buildings of nuclear power and the centrifuge (the steam turbine is above, among three ingredients). They are made through steel
    -- plate, so one belt of each material only; the reactor and the centrifuge also take concrete, whose column takes water, and advanced
    -- circuits, whose plastic is made in plants.
    ["heat-pipe"] = true,
    ["heat-exchanger"] = true,
    ["nuclear-reactor"] = true,
    ["centrifuge"] = true,
    -- Utility science: low density structures (plastic, from plants), processing units (sulfuric acid) and flying robot frames (batteries,
    -- and electric engine units, which take lubricant from the lubricant blueprint). Its crude oil and water are piped so far that pumps
    -- break the pipelines (see scripts/corner_entries.lua).
    ["utility-science-pack"] = true,
    -- Logistic chests, and weapons, ammunition and equipment made from recipes above. The uranium ammunition takes uranium-238 alone, so its
    -- centrifuges put that on their belt and the uranium-235 into the chests (see scripts/centrifuges.lua).
    ["active-provider-chest"] = true,
    ["buffer-chest"] = true,
    ["requester-chest"] = true,
    ["combat-shotgun"] = true,
    ["artillery-wagon"] = true,
    ["artillery-turret"] = true,
    ["artillery-shell"] = true,
    ["cluster-grenade"] = true,
    ["destroyer-capsule"] = true,
    ["power-armor-mk2"] = true,
    ["personal-roboport-mk2-equipment"] = true,
    ["fission-reactor-equipment"] = true,
    ["uranium-rounds-magazine"] = true,
    ["uranium-cannon-shell"] = true,
    ["explosive-uranium-cannon-shell"] = true,
    -- Rails, an electric furnace and a productivity module: everything is made from recipes above.
    ["production-science-pack"] = true,
    -- The rocket part, the last recipe: processing units, low density structures and rocket fuel, from recipes above, made in the rocket
    -- silo (see `machines` and `keeps_product`).
    ["rocket-part"] = true,
    -- The spidertron takes eight ingredients: the raw fish (a belt of its own, from outside), processing units, low density structures, efficiency
    -- modules 3, rocket launchers, fission reactors, exoskeletons and radars, all recipes above. Three woven belts carry six, so the seventh and the
    -- eighth ride a fourth belt that the rows between the machines take (see scripts/weave_gap.lua).
    ["spidertron"] = true,
    -- The recipes that take an oil of advanced oil processing, with the oil made from scratch: the blueprint of that oil (see `cracking`), with the
    -- plants of the recipe at its east end (see `cracked_fluids`). The crackings make a fluid, and the solid fuel an item that leaves on a belt.
    ["heavy-oil-cracking"] = true,
    ["light-oil-cracking"] = true,
    ["solid-fuel-from-light-oil"] = true,
    ["solid-fuel-from-heavy-oil"] = true,
    -- The recipes that empty a barrel: the filled barrel is made as its own recipe above says (the fluid of the blueprint goes into barrels), and an
    -- extra column of machines empties them, whose fluid leaves by a pipe and whose empty barrels go into chests (see `item_makers`).
    ["empty-water-barrel"] = true,
    ["empty-crude-oil-barrel"] = true,
    ["empty-petroleum-gas-barrel"] = true,
    ["empty-sulfuric-acid-barrel"] = true,
    ["empty-heavy-oil-barrel"] = true,
    ["empty-light-oil-barrel"] = true,
    ["empty-lubricant-barrel"] = true,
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
  -- player picks (it is not in `recipes`, and the picker of the window leaves out the recipes that take the item and make it too, see
  -- `recipes.picker_filters`). Uranium-238 as the item of the rate has no entry: its blueprint stays as it is. The column of centrifuges
  -- that a recipe on belts takes its uranium-235 from (the fuel cell) is read through the same entry.
  enrichment = {
    ["uranium-processing"] = {["uranium-235"] = "kovarex-enrichment-process"},
  },
}

return config
