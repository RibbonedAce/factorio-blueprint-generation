# Blueprint Generation

A Factorio 2.1 mod that builds blueprints for you. Pick an item and how many you want per minute, and the mod puts a ready-to-place blueprint on your cursor. The blueprint carries raw materials from a belt into machines, through every intermediate product on the way, and the finished product onto an output belt: ores in, final product out.

Status: early development.

## How to use it

1. Click the "Generate blueprint" button in the shortcut bar.
2. Choose a recipe in the game's own picker, which offers the recipes you have unlocked that the mod builds, and enter a rate: items per minute, or units of the fluid per minute. For a recipe that makes several things (advanced oil processing), a second picker under it chooses which one you want, and the rate is of that one.
3. Click Generate. The blueprint appears on your cursor. It is temporary, like a blueprint taken from the library: it takes no inventory space, and it disappears if you put it away without placing it. Place it, put the raw items on the input belts (and connect the pipes for any fluid), and connect its poles to your power network.

The message tells you what the blueprint makes a minute and how much of each raw item it uses. With the splitter and the underground belt researched, it also names the belts to bring in, from the top of the blueprint down.

## Recipes

- Accumulator
- Active provider chest
- Advanced circuit
- Advanced oil processing
- Arithmetic combinator
- Artillery shell
- Artillery turret
- Artillery wagon
- Assembling machine 1
- Assembling machine 2
- Automation science pack
- Barrel
- Basic oil processing
- Battery
- Belt immunity equipment
- Big electric pole
- Boiler
- Buffer chest
- Bulk inserter
- Burner inserter
- Burner mining drill
- Cannon shell
- Car
- Cargo wagon
- Centrifuge
- Chemical plant
- Chemical science pack
- Cliff explosives
- Cluster grenade
- Coal liquefaction
- Combat shotgun
- Concrete
- Construction robot
- Constant combinator
- Copper cable
- Copper plate
- Crude oil barrel
- Decider combinator
- Defender capsule
- Destroyer capsule
- Discharge defense
- Display panel
- Distractor capsule
- Efficiency module
- Efficiency module 2
- Electric engine unit
- Electric furnace
- Electric mining drill
- Electronic circuit
- Energy shield
- Energy shield MK2
- Engine unit
- Exoskeleton
- Explosive cannon shell
- Explosive rocket
- Explosive uranium cannon shell
- Explosives
- Fast inserter
- Fast splitter
- Fast transport belt
- Fast underground belt
- Firearm magazine
- Flamethrower
- Flamethrower ammo
- Flamethrower turret
- Fluid wagon
- Flying robot frame
- Gate
- Grenade
- Gun turret
- Hazard concrete
- Heat exchanger
- Heat pipe
- Heavy armor
- Heavy oil barrel
- Inserter
- Iron chest
- Iron gear wheel
- Iron plate
- Iron stick
- Lab
- Land mine
- Landfill
- Laser turret
- Light armor
- Light oil barrel
- Locomotive
- Logistic robot
- Logistic science pack
- Long handed inserter
- Low density structure
- Lubricant
- Lubricant barrel
- Medium electric pole
- Military science pack
- Modular armor
- Nightvision
- Nuclear reactor
- Offshore pump
- Oil refinery
- Passive provider chest
- Personal battery
- Personal battery MK2
- Personal laser defense
- Personal roboport
- Personal roboport MK2
- Petroleum gas barrel
- Piercing rounds magazine
- Piercing shotgun shell
- Pipe
- Pipe to ground
- Plastic bar
- Poison capsule
- Portable fission reactor
- Portable solar panel
- Power armor
- Power armor MK2
- Power switch
- Processing unit
- Production science pack
- Productivity module
- Productivity module 2
- Programmable speaker
- Pump
- Pumpjack
- Radar
- Rail
- Rail chain signal
- Rail signal
- Refined concrete
- Refined hazard concrete
- Repair pack
- Requester chest
- Roboport
- Rocket
- Rocket fuel
- Rocket launcher
- Rocket part
- Selector combinator
- Shotgun
- Shotgun shell
- Slowdown capsule
- Small electric pole
- Small lamp
- Solar panel
- Solid fuel from petroleum gas
- Speed module
- Speed module 2
- Spidertron
- Splitter
- Steam engine
- Steam turbine
- Steel chest
- Steel furnace
- Steel plate
- Stone brick
- Stone furnace
- Stone wall
- Storage chest
- Storage tank
- Submachine gun
- Substation
- Sulfur
- Sulfuric acid
- Sulfuric acid barrel
- Tank
- Train stop
- Transport belt
- Underground belt
- Uranium cannon shell
- Uranium fuel cell
- Uranium processing
- Uranium rounds magazine
- Utility science pack
- Water barrel
- Wooden chest

## Current limitations

- A belt lane carries 450 items a minute, so the rate of a blueprint is capped. Ask for more and the message tells you the most it makes.
- The rate is rounded up to whole machines, so a blueprint can make a little more than you asked for.
- You supply the inputs (raw items on belts, crude oil and water by pipe) and the power: the blueprint contains no mining and no power plant, and its poles are not connected to your network.
- Machines are 2 x 2 or 3 x 3 (and the 9 x 9 rocket silo), and run on electricity or burn fuel. A machine that runs on heat or a fluid is refused.
- The furnaces are the best you have unlocked: the stone furnace, the steel furnace (twice as fast) or the electric furnace (as fast as the steel one, 3 x 3, with two slots for modules). The electric furnace burns no coal, so the blueprint asks for none for plates, bricks and steel, and steel needs no splitter or underground belt. Plates and steel reach as much as with steel furnaces, and bricks, walls and what takes steel with other items more. At high rates, bricks take two belts of stone.
- The assembling machines are the best you have unlocked too: the assembling machine 1, the assembling machine 2 (a third fewer machines for a step) or the assembling machine 3 (crafting speed 1.25 and four slots for modules, which the blueprint fills as it fills the others': a step that the speed of its machines limits needs 60 % as many machines as with the assembling machine 2).
- Beacons: once you have unlocked the beacon and a speed module, a column of more than three machines (counted without beacons) is built with a beacon in the three rows between the two machines of each pair, each with the best speed module you have in both slots, and with the fewer machines the faster ones need (two speed modules 3 add 150 % to each machine a beacon reaches, less what the productivity modules of the machine take). The last machine of an odd number has no beacon. The pairs of the Kovarex process have one between a pair and the next and none at the ends, and a pair runs at the speed of its slower machine, so the first and the last pair run as before and beacons are built only from three pairs, when they take fewer pairs. The blueprint lists the beacons, and the modules go in with them like those of the machines. The most a blueprint makes does not change. The refineries and chemical plants of the oil blueprints (basic and advanced oil, cracking, solid fuel, lubricant, plastic, sulfur, sulfuric acid, explosives, the battery and coal liquefaction) and the columns of machines that take a fluid (concrete) get them by the same rule. So do the columns that take woven belts, a second input belt or two belts from the column before, and the columns that put their product on two belts, which have a beacon between one pair of machines and the next (the first machine, and the last of an even number, have none). The boilers of coal liquefaction hold no modules.
- Only the recipes in the list above, and only those you have unlocked.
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
- Most layouts are checked by the tests, not yet in the game.

## More

How the blueprints are laid out and what limits each recipe: [DEVELOPMENT.md](DEVELOPMENT.md). What has been built and what is still open: [.agents/project-status.md](.agents/project-status.md) and [.agents/feature-log.md](.agents/feature-log.md).
