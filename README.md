# Blueprint Generation

A Factorio 2.1 mod that builds blueprints for you. Pick an item and how many you want per minute, and the mod puts a ready-to-place blueprint on your cursor. The blueprint carries raw materials from a belt into machines, through every intermediate product on the way, and the finished product onto an output belt: ores in, final product out.

Status: early development.

## How to use it

1. Click the "Generate blueprint" button in the shortcut bar.
2. Choose a recipe in the game's own picker, which offers the recipes you have unlocked, and enter a rate: items per minute, or units of the fluid per minute. For a recipe that makes several things (advanced oil processing), a second picker under it chooses which one you want, and the rate is of that one.
3. Click Generate. The blueprint appears on your cursor. It is temporary, like a blueprint taken from the library: it takes no inventory space, and it disappears if you put it away without placing it. Place it, put the raw items on the input belts (and connect the pipes for any fluid), and connect its poles to your power network.

The message tells you what the blueprint makes a minute and how much of each raw item it uses. With the splitter and the underground belt researched, it also names the belts to bring in, from the top of the blueprint down.

## Recipes

Every recipe of the base game that you have unlocked, which the picker offers (the recycling recipes and the Kovarex process are not offered: the process only adds pairs of centrifuges to the blueprints of uranium). Space Age recipes are not supported.

## Current limitations

- A belt lane carries 450 items a minute, so the rate of a blueprint is capped. Ask for more and the message tells you the most it makes.
- The rate is rounded up to whole machines, so a blueprint can make a little more than you asked for.
- You supply the inputs (raw items on belts, crude oil and water by pipe) and the power: the blueprint contains no mining and no power plant, and its poles are not connected to your network.
- Machines are square, 2 x 2 or larger (the base game has 2 x 2, 3 x 3 and the 9 x 9 rocket silo; a mod's furnace or assembling machine of 4 x 4, 5 x 5 or more is drawn too), and run on electricity or burn fuel. A machine that runs on heat or a fluid is refused. The woven belts and the winding output belt are drawn for 3 x 3 machines only, so a larger machine takes up to two input belts.
- The furnaces are the best you have unlocked: the stone furnace, the steel furnace (twice as fast) or the electric furnace (as fast as the steel one, 3 x 3, with two slots for modules). The electric furnace burns no coal, so the blueprint asks for none for plates, bricks and steel, and steel needs no splitter or underground belt. Plates and steel reach as much as with steel furnaces, and bricks, walls and what takes steel with other items more. At high rates, bricks take two belts of stone.
- The assembling machines are the best you have unlocked too: the assembling machine 1, the assembling machine 2 (a third fewer machines for a step) or the assembling machine 3 (crafting speed 1.25 and four slots for modules, which the blueprint fills as it fills the others': a step that the speed of its machines limits needs 60 % as many machines as with the assembling machine 2).
- Beacons: once you have unlocked the beacon and a speed module, a column of more than three machines (counted without beacons) is built with a beacon in the three rows between the two machines of each pair, each with the best speed module you have in both slots, and with the fewer machines the faster ones need (two speed modules 3 add 150 % to each machine a beacon reaches, less what the productivity modules of the machine take). The last machine of an odd number has no beacon. The pairs of the Kovarex process have one between a pair and the next and none at the ends, and a pair runs at the speed of its slower machine, so the first and the last pair run as before and beacons are built only from three pairs, when they take fewer pairs. The blueprint lists the beacons, and the modules go in with them like those of the machines. The most a blueprint makes does not change. The refineries and chemical plants of the oil blueprints (basic and advanced oil, cracking, solid fuel, lubricant, plastic, sulfur, sulfuric acid, explosives, the battery and coal liquefaction) and the columns of machines that take a fluid (concrete) get them by the same rule. So do the columns that take woven belts, a second input belt or two belts from the column before, and the columns that put their product on two belts, which have a beacon between one pair of machines and the next (the first machine, and the last of an even number, have none). The boilers of coal liquefaction hold no modules.
- Only the recipes you have unlocked.
- Advanced oil processing makes one of its three fluids at a time. For petroleum gas the other two are cracked into it. For light and heavy oil the petroleum gas that is left becomes solid fuel (for light oil the heavy oil is cracked into it first, for heavy oil the light oil is cracked into the gas), which goes into chests of the best kind researched (active provider, which robots empty, else storage, steel, iron or wooden): when they fill up, the blueprint stops until something takes the fuel. The uranium that a blueprint makes in excess goes into the same chests. Lubricant is made of the heavy oil of that blueprint, with the same solid fuel.
- Coal liquefaction makes the same three fluids, picked and cracked the same way, from coal that comes in on a belt, steam from boilers that the blueprint has (they burn coal from the same belt, which a splitter divides between them and the refineries) and heavy oil, which goes round: the refineries make more of it than they take and take it from the pipe they give it to. You bring a little heavy oil to start them (the message says how much, to the top pipe at the left, once). It needs the splitter and the underground belt, and an inserter at each refinery puts the coal in (the best one you have: with plain inserters the blueprint has more refineries). At most it makes what two lanes of coal feed: 4,843 petroleum gas a minute on basic belts. With heavy oil as the product, a consumer that takes all of it stops the refineries, since they need heavy oil to make any. Other recipes take their petroleum gas from oil, not from coal.
- The petroleum gas of plastic bar, sulfur, solid fuel and of what is made of them (the sulfuric acid, explosives and battery, and the recipes that take those), and of the barrels of the gas, is made by advanced oil processing once you have unlocked it and the recipes that crack its oils: water and crude oil then come in by a pipe each. Until then it is made by basic oil processing, from crude oil alone, as before.
- Rocket fuel takes its solid fuel from petroleum gas and its light oil from the light oil blueprint, each made for the rate on its own. The solid fuel the light oil part leaves over goes into its chest, and when that fills up, rocket fuel stops until something takes it. It takes its solid fuel from petroleum gas, as no recipe of solid fuel from light or heavy oil is used for it.
- Heavy oil cracking, light oil cracking, and solid fuel from light oil and from heavy oil make the oil they take from scratch with advanced oil processing, like lubricant: the blueprint of the heavy oil (for heavy oil cracking and solid fuel from heavy oil) or of the light oil (for light oil cracking and solid fuel from light oil), with the plants of the recipe east of it. The crackings take water too, and make light oil or petroleum gas, which goes out of the blueprint by pipe; the solid fuel goes out on a belt that ends open, with no chest. What the blueprint leaves over is handled as for that oil: solid fuel from the gas into chests. They need advanced oil processing and the recipes that crack its oils, and are refused without them. At the most they make 3,970 light oil (heavy oil cracking), 13,909 petroleum gas (light oil cracking), 900 solid fuel (from light oil) and 264.7 solid fuel (from heavy oil) a minute on basic belts without modules.
- The recipes that empty a barrel (the barrels of water, crude oil, petroleum gas, sulfuric acid, heavy oil, light oil and lubricant) take the fluid in as the barrels of that fluid are filled (steel for the barrels, the fluid by a pipe or from the machines that make it, as for the filled barrels), and a last column of machines empties them: the fluid goes out by a pipe east of the belt, at the south end of the blueprint, for you to join, and the empty barrels go into chests (the best kind researched), one barrel for each 50 units. The rate is in units of the fluid a minute: at most 9,000 of water, petroleum gas or light oil, 4,500 of sulfuric acid and 5,294 of heavy oil or lubricant on basic belts. When the chests fill up, the blueprint stops until something takes the barrels. It needs the splitter and the underground belt, a chest and the underground pipe, as the filled barrels do.
- Electric engine units, flying robot frames and what is made of them (the robots, the exoskeleton, power armor, utility science) take their lubricant from the lubricant blueprint, whose leftover solid fuel goes into its chests too. When those fill up, they stop until something takes the fuel: at the most they make on basic belts, after about 10 minutes with wooden chests and half an hour with steel or storage chests (a little longer for frames).
- Uranium processing for the uranium-235, once you have unlocked the Kovarex enrichment process, has pairs of centrifuges under the column that turn the uranium-238 it leaves into more uranium-235: a craft of a pair gains one uranium-235 and eats three uranium-238, and each pair keeps 160 uranium-235 to work with and lets the rest out. You put uranium-235 into each pair by hand before it starts (the message says how much: at least 40, into each of its two machines, or 160, split between the two, to start at full speed), and a pair started with 40 in each machine takes about three quarters of an hour to build up its stock and let its first uranium-235 out. The links between the two machines of a pair are the best inserters you have (bulk inserters), and nothing goes into chests: the uranium-238 the pairs do not eat stays on the belt and the ore machines slow down. A pair does not have to get all the uranium-238 it could eat (6 a minute): with less it runs slower, so the blueprint has as few machines as the rate needs, from one ore machine and a pair, and a pair that runs slower takes longer to build up its stock (start it with 160, 80 in each machine, and it lets its uranium-235 out as soon as it gains one). On basic belts it makes at most 30.42 a minute, where the column alone makes 0.63. The uranium-238 you pick is made as before. The Kovarex process is not a recipe you pick: the picker does not list it, as it only adds these pairs to the blueprints of uranium. The uranium fuel cell has the same pairs in its column of centrifuges: the cell takes the uranium-238 it needs first, and the pairs turn what is left into more uranium-235, so 1 cell a minute takes a centrifuge and a pair (2.3 cells, where 3 centrifuges made 1.05) and a blueprint makes at most 41.48 cells a minute on basic belts instead of 6.3. You start the pairs by hand the same way, and the message says how.
- The atomic bomb (10 processing units, 10 explosives and 30 uranium-235) takes the uranium-235 from a column of centrifuges that puts the uranium-238 into chests, or into pairs of Kovarex machines once you have the process. It takes so much uranium-235 that one belt of ore gives 0.021 bombs a minute at the most (1.014 with the Kovarex process). Nuclear fuel is made in a centrifuge from a rocket fuel and a uranium-235, with the rocket fuel made in plants and the uranium-235 from the same kind of column.
- The express belts (belt, underground belt, splitter), assembling machine 3, the beacon, the modules of the third tier, the rocket silo, the cargo landing pad and the satellite are made from recipes above, the express belts with lubricant from the lubricant blueprint. Nuclear fuel reprocessing turns spent fuel cells, which come in on a belt like a raw item, into uranium-238.
- The rocket part is made in the rocket silo, a column of silos (9 x 9, four slots for modules, which the blueprint fills with productivity modules like the other machines'; with beacons for a column of more than three silos). Its three ingredients, the processing units, the low density structures and the rocket fuel, ride two woven belts, a plain inserter for each belt and no long-handed inserter, and no belt takes the rocket parts out: the silos keep them, and they go into the rocket (50 of them make one). The rate is the one the silos work at while a rocket is being built: once it is complete a silo waits until you launch it. A silo makes 20 parts a minute (11.2 with four productivity modules 3). A blueprint makes at most 22.5 a minute on basic belts without modules (a lane of circuits for the processing units, and one of copper plates for the low density structures, 20 each), and more with faster belts and modules. It is the biggest blueprint there is: about 300 tiles across and 2,700 to 5,000 entities on basic belts, and taller the more silos it has.
- The spidertron takes eight ingredients, more than three woven belts carry (six): a raw fish, processing units, low density structures, efficiency modules 3, rocket launchers, portable fission reactors, exoskeletons and radars. Its machines take the seventh and the eighth from a fourth belt that runs between the two machines of each pair, where a beacon would stand, so a spidertron blueprint has no beacons. The fish comes in on a belt with one of the made ingredients, as the raw items of other recipes do. Like the rocket part it needs the splitter, the underground belt and the medium electric pole, and a force without them is told what to research. A spidertron takes about 400 processing units in all (16, and 200 in each of the two portable fission reactors), 300 low density structures and 8 uranium fuel cells, so a blueprint makes only a small share of a spidertron a minute: on the stand-in game with the real recipes, 0.07 a minute on basic belts, 0.15 with fast belts and 0.23 with express belts (the window shows the most). It is the biggest blueprint there is, 21,000 to 33,000 entities at those rates.
- Machines are chosen for each recipe category, not for each item.
- The tests place the blueprints in a real game and check them (power, inserter reach, belts, pipes), and run a sample of them until the first product comes out. The rates are not checked, and many layouts have not been seen in play.

## Assumptions

What has to hold true in the game for the mod to work properly. Only the base game is supported, not Space Age (so no quality, no other surfaces or planets, and none of the Space Age recipe categories). Numbers marked "read" come from the game's prototypes when a blueprint is made, so a mod that changes them changes the blueprint; the others are fixed in the layouts and the config (`scripts/config.lua`), and a game that differs from them gets a refusal with a message or, for a few, a wrong blueprint. No building is named in the code or the config: the belts, inserters, machines, poles, chests, modules and the other parts are found in the game's prototypes, each ranked by what its prototype says, and the best one the force has unlocked is used (a tie goes to the first name in alphabetical order). Without a force (nothing is known to be researched) every building is its first tier.

### Recipes

- A recipe is unlocked when the force's recipe of that name is enabled. A building has been researched when an item places it and an enabled recipe makes that item, which is how the mod knows a belt, an inserter, a pole, a chest, a module or a machine tier is available.
- The recipes exist with the base game's ingredients, amounts and times, and the mod reads those from the game. The ingredients are items or fluids, and the products may come by chance (uranium processing) or give a fluid with an item (the oils, the barrels).
- The recipe that makes an item is the only one the mod can build, except for the items the config names a recipe for (`item_makers`: solid fuel, the uranium items, the filled barrels). An item that no recipe the mod can build makes is a raw item, which you bring in on a belt.
- The machines of a recipe are those of the game that craft the first of its categories that has any, whatever the category (smelting, crafting, oil processing, chemistry, centrifuging, rocket building or one a mod adds). A recipe with no machine in any category is refused, naming its item.
- A recipe's productivity limit (`maximum_productivity`) and whether it allows a module effect are read; a recipe that takes no productivity modules is built without them.
- The shapes of the oil recipes are the base game's: advanced oil processing takes water and crude oil and makes heavy oil, light oil and petroleum gas; the cracking recipes take water and one oil; coal liquefaction takes coal, steam and heavy oil; solid fuel, lubricant, sulfur, sulfuric acid, plastic, explosives and the battery take the fluids they do in the base game. The Kovarex process takes 40 uranium-235 and 5 uranium-238 and gives 41 and 2.
- A filled barrel is made by the recipe of its name from 50 units of its fluid and an empty barrel, and the recipe that empties it gives back the fluid and the barrel. The rocket part is made in the rocket silo, and nothing takes it out.
- A step takes at most eight ingredients, each on a lane of its own; a step with a fluid takes at most four items and one fluid.

### Machines

- A machine is square (2 x 2 or larger) or the 3 x 2 boiler, which the layouts of coal liquefaction know. In a column of machines fed by belts a square machine of any size is drawn: `size - 1` inserters to a side, fewer where the poles cannot wire more (see Poles), the plain output belt, and beacons between pairs. The layouts that take or give a fluid, the oil refinery and the chemical plant, the centrifuge column and the Kovarex pairs, the woven belts and the winding belt are drawn for the sizes of the base game's machines, and a machine of another size in them, or one that is not square, is left out of the choice; when it is all a category has, the recipe is refused with a message.
- A machine runs on electricity or burns fuel (read). A machine on heat or a fluid is refused. The fuel the mod puts on the belt is the best raw item of the machine's fuel categories (the item of the most energy in a stack that no recipe makes: coal, for the stone and steel furnaces and the boilers, never solid fuel or rocket fuel), and an electric machine has none set.
- The crafting speed, the module slots, the fuel use and the energy use are read. The machines of a category are ranked by whether they take productivity modules, then their module slots, crafting speed, energy source (electric, then burner) and energy use, and the best one the force has unlocked is used; the layouts read the size and the fluid connections of whichever machine that is, and the assembling machine 3 has the body and the fluid boxes of the second.
- The assembling machines that take a fluid have the connection in the middle of the side they face and the one that gives a fluid in the middle of the opposite side, which the layouts turn west; the chemical plant has its connections in a row along one side and the other row along the opposite side; the refinery and the boiler have the base game's. The positions are read, and a machine whose connections are elsewhere is refused with a message.
- A machine that makes one fixed recipe (the rocket silo) keeps what it makes. Only the last step of a blueprint can be made in it.

### Belts

- A belt has two lanes, and one item rides each lane. A lane holds four items to a tile and carries `belt_speed` (read) times 4 items a tick: 450 a minute on the basic belt, 900 on the fast belt, 1,350 on the express belt. A blueprint is capped by the lane of the item that limits it.
- A belt tier is a belt, a splitter and an underground belt, unlocked together and ranked by belt speed, then the reach of the underground belt; a tier that lacks one of the three is left out whole. The splitter and the underground belt are needed for the designs that bring in one belt of each material, the woven belts and the steel, and are researched when the force has them; the minimum reach of an underground belt is assumed to be 5, as the game counts it (read from the game): 4 empty tiles between the entrance and the exit.
- An inserter drops on the far lane of a belt that runs across its line, which is why the output belt winds for two inserters, and on the lane to its right when the belt runs in line with it.
- The belts are brought in by you from the left edge, one row each at the top, in the order the message names.

### Inserters

- The plain inserter, the long-handed inserter (reach of two tiles), the fast inserter and the bulk inserter are told apart by what they do (the drop position, the stack bonus, the swing speed), not by name, and an inserter stands facing the machine or the belt it serves. Of inserters of one kind the bulk one comes first, then the faster swing and the lower energy per swing. A game without a long-handed inserter gets the plain one for it; the fast and the bulk one are used when the force has them.
- The rotation speed, the stack size bonus built into an inserter and the force's capacity bonus (the bulk inserter has its own) are read. An inserter moves a hand of items each swing; the model has no per-tick movement, no sparse lanes and no clogging, and counts one swing as one full turn there and back, plus a wait for each further item of a hand.
- An inserter takes from both lanes of a belt, and a belt in front of it that holds the item it needs is enough: the mod does not count how the items on a lane are spaced.
- An inserter can be set to take a single item (a filter, read as `filter_count`), which the centrifuges that put two items on one belt rely on; a game whose inserters have no filter is refused with a message.

### Poles

- A pole's supply area and wire distance are read (a small pole 2.5 and 7.5, a medium pole 3.5 and 9). The poles stand in the free tile beside a machine, and every inserter, machine, beacon and lamp has to be inside a pole's supply area; the blueprint checks that its poles are wired to each other within the wire distance.
- The weaves (three or four belts) need the medium pole, and a column of machines that take a fluid, or the centrifuges, need a pole that powers two tiles and a wire as long as a machine is wide; a game whose poles fall short is refused with a message.
- The poles of a column of large machines stand beside the inserters, a free tile to a machine, alternately at its top and at its bottom, so two neighbours' poles can be up to twice the size of a machine apart. Where the wire is shorter than that (a small pole, whose wire reaches 7.5 tiles, with machines of 5 x 5 or more) a side gets fewer inserters; where a wire does not reach the other side of a machine (a machine as wide as the wire is long), or the next column, poles are placed on the free tiles between.
- The poles are connected to each other, not to your network. You supply the power.

### Modules

- The modules are found by their effects (read): the best one the force has researched of those that raise productivity, those that raise speed and those that lower consumption goes in every slot of a machine, ranked by productivity, then speed, then the lowest consumption and pollution. A machine takes a module when it allows every effect of it that helps, and a recipe takes the productivity it allows (a recipe that allows none is built without).
- Productivity modules go in the machines of a step whose recipe allows them; a machine that only makes a byproduct (the runoff of an oil blueprint) gets speed and efficiency instead.
- The beacon is 3 x 3 with a supply area that reaches three tiles, a distribution effectivity and a number of slots that are read, and the first number of its profile is 1 (one beacon gives a machine its whole effect). It holds the best speed module in every slot. The beacon is placed between two machines of a pair, which it reaches and no others. A game whose beacon differs is stopped with a message.

### Storage

- A chest is the best container or logistic container the force has unlocked, an active provider chest before a storage chest before a plain container, then the most slots (the wooden, iron and steel chests, the storage chest and the active provider chest in the base game), and nothing is put in a chest until a force has one. An active provider chest is emptied by your logistic robots, the others fill and then the blueprint stops until something takes the items.
- An inserter that takes items off the end of a belt into a chest is the best inserter the force has.
- What a blueprint leaves over goes into chests (the solid fuel of an oil blueprint, the excess uranium, the empty barrels of the recipes that empty a barrel). The exception is the solid fuel of the oil crackings, whose belt ends open.
- The Kovarex pairs are started by hand and keep their uranium-235 in the machines; the blueprint holds no chest for that.

### Items

- An item is raw when no recipe the mod can build makes it, and then it is brought in on a belt: ores, stone, coal, wood, the raw fish and the spent fuel cells of the reprocessing.
- A lane carries one item and a belt of raw items fills both lanes, so a step with several raw items takes one belt for each.
- The fuel of a furnace or a boiler is an item of a fuel category the machine burns (read), and it rides the free lane of the belt that carries the raw items.
- The picker shows an item's recipe only when the force has unlocked it, and hidden recipes and the recipe that makes more of an item from its own excess (the Kovarex process) are left out.

### Fluids

- Water and crude oil are raw: they come in by a pipe at the top left of the blueprint, through one pump each (1,200 units a second, 72,000 a minute, read), and no blueprint takes more of a fluid than a pump moves. A fluid that machines of the blueprint make goes through no pump.
- Pipes carry a fluid instantly, with no limit on its flow, as long as the run is under 320 x 320 tiles; the blueprint has no pump along a run. The minimum reach of an underground pipe is assumed to be 5, counted the same way.
- Barrels hold 50 units of a fluid. The seven fluids that have barrel recipes in the config are water, crude oil, petroleum gas, sulfuric acid, heavy oil, light oil and lubricant.
- The fluids the config has a recipe for are petroleum gas (basic and advanced oil processing), sulfuric acid, and the oils and lubricant (the oil blueprints); steam comes from the boilers of coal liquefaction. A boiler is found by the fluid it makes at a temperature the recipe allows (the lowest target temperature first, a heat exchanger left out), and the steam the refineries take is counted from the energy it makes.
- A fluid has no temperature that matters but the steam's, a fluid box takes one fluid at a time, and a pipe connection is on the side of a machine the game says, in a row.

## More

How the blueprints are laid out and what limits each recipe: [DEVELOPMENT.md](DEVELOPMENT.md). What has been built and what is still open: [.agents/project-status.md](.agents/project-status.md) and [.agents/feature-log.md](.agents/feature-log.md).

## Road to 1.0

### 0.1: Core
- [X] All base game recipes have generated blueprints
- [X] Basic shortcut button and GUI with barebones features

### 0.2: Hardening
- [ ] Reduce number of assumptions; move special cases to core code
- [ ] Address performance issues with larger blueprints
- [ ] Prepare code for conditional switches based on user preference in 0.3
- [X] Make tests work with [Factorio Test](https://github.com/GlassBricks/FactorioTest/blob/main/docs/README.md)

### 0.3: GUI and Options
- [ ] Add specific options tied to belt, inserter, machine, modules, etc. used in blueprint
- [ ] Liven up shortcut button and GUI layout
- [ ] Add visual preview of blueprint in GUI

### 0.4: Space Age
- [ ] Add check for Space Age vs. base game
- [ ] Implement Space Age mechanics
- [ ] Add Space Age recipes

### 1.0: Release
- [ ] Fix known remaining issues
- [ ] Productionize (TBD what that exactly means)

### 1.x: Extra Support
- (Ongoing) Address post-release issues
- (Ongoing) Support more mods