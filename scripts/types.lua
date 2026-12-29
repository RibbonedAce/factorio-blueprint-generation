---@meta _
-- scripts/types.lua
-- Type declarations only, for the editor (EmmyLua). Nothing requires this file
-- and the game never runs anything in it: `---@meta` tells the editor it only
-- describes types. The `---@` comments are ordinary Lua comments to Factorio.
--
-- The `bpgen.` prefix keeps our names apart from Factorio's own types (for
-- example its `BlueprintEntity`), which the Factorio Modding Toolkit supplies.

---@class bpgen.SharedNames  prototype names every column of the layout builds with, the numbers of its pole and the length a pipeline may have
---@field belt string
---@field inserter string
---@field pole string  the pole of the blueprint: the best pole found in the game that the force has unlocked (the medium electric pole, else the small one)
---@field pole_supply_distance number  how far from its centre that pole powers, in tiles, as the game says (2.5 for a small pole, 3.5 for a medium one)
---@field pole_wire_distance number  the longest wire that pole holds, in tiles, as the game says (7.5 for a small pole, 9 for a medium one)
---@field tiers? bpgen.BeltTierNames[]  the belts, undergrounds and splitters of every tier a blueprint is drawn with, when it is drawn with more than one (see scripts/generator/belts/names.lua); nil when it is drawn with the one in `belt`, `underground` and `splitter`
---@field tier_of? table<bpgen.BeltWhich, bpgen.BeltTierNames>  of the names of one column: the tier of each belt it draws that has one of its own (see `Builder:belt_names`); a belt not listed is drawn with `belt`, `underground` and `splitter`
---@field long_inserter? string  the long-handed inserter, for a machine that takes from a second input belt that is not woven with the first
---@field fast_inserter? string  the fast inserter, for a machine whose side needs more than one plain inserter moves
---@field bulk_inserter? string  the bulk inserter, for a machine whose side needs more than one fast inserter moves
---@field splitter? string  the splitter, for the input design that brings in one belt of each material
---@field underground? string  the underground belt, for the same design
---@field lamp? string  the small lamp, for the lights of the blueprint (see scripts/layout/finishing/lights.lua)
---@field pipe? string  the pipe, for the trunk of pipes of a step that takes a fluid
---@field pipe_to_ground? string  the underground pipe, which brings the fluid under the belts to the machines of such a step
---@field pipe_to_ground_reach? integer  the most tiles an underground pipe spans, from one end to the other, as the game says (10 for the base game's)
---@field pump? string  the pump at the water inlet, which moves the fluid through the pipes
---@field pipeline_tiles? integer  how many tiles a run of pipes may span along a side (`config.fluid_pipeline_tiles`)
---@field panel? string  the display panel that labels a belt the player brings in (see scripts/layout/finishing/labels.lua)

-- What `lights.taken_tiles` needs to know of the game: the tiles that hold something and the tiles that stay free.
---@class bpgen.TakenOptions
---@field size_of fun(entity: bpgen.Entity): integer, integer  how many tiles across and along the map an entity covers
---@field belts? string[]  prototype names of belts, whose tile ahead of them stays free for the belt to go on
---@field inlets? string[]  prototype names of things whose input is the tile behind them (a pump, facing east, where the fluid comes in), which stays free
---@field free_tiles? {x: integer, y: integer}[]  tiles that stay free, such as the tile west of the open end of a pipe the player joins

-- What `lights.add` needs to know of the game.
---@class bpgen.LightOptions : bpgen.TakenOptions
---@field lamp string  prototype name of the lamp
---@field pole string  prototype name of the pole that powers it
---@field supply_distance number  how far from its centre a pole powers, in tiles (2.5 for a small pole)

-- What `labels.add` needs to know of the game.
---@class bpgen.LabelOptions
---@field panel string  prototype name of the display panel
---@field size_of fun(entity: bpgen.Entity): integer, integer  how many tiles across and along the map an entity covers
---@field belts? string[]  prototype names of belts, whose tile ahead of them stays free for the belt to go on
---@field inlets? string[]  prototype names of things whose input is the tile behind them, which stays free

---@class bpgen.Names : bpgen.SharedNames  prototype names one column of the layout builds with
---@field machine string
---@field recipe? string  the recipe to set on the machines: an assembling machine has to be told, a furnace picks its own

---@class bpgen.ProductChoice  the products of a recipe that the player picks one of (see scripts/generator/recipes/unlocked.lua)
---@field type "item"|"fluid"  what the products all are, which says the kind of picker
---@field names string[]  the products, in the recipe's order
---@field default string  the one picked at the start

---@class bpgen.Production  one way to make an item: its recipe and the machine found in the game for it
---@field recipe bpgen.Recipe
---@field machine string  machine prototype name
---@field fuel? string  item the machine burns

-- Why a chain could not be made:
--   "no-recipe"          the item itself is not made by anything we can build
--   "ambiguous"          more than one recipe makes an item on the way
--   "unsupported"        the recipe of an item on the way cannot be built
--   "no-maker"           the recipe derived for an item (`recipe_choices.item_maker`) cannot be built
--   "several-crafted"    a step has more than two ingredients that are made from others
--   "extra-ingredient"   a step with made ingredients has more than two ingredients in all
--   "fork-in-chain"      a step with one made ingredient and a raw one is fed by a step with two inputs (two made ingredients, or one made and one raw)
--   "cycle"              an item is, in the end, made from itself
---@alias bpgen.ChainReason "no-recipe"|"ambiguous"|"unsupported"|"no-maker"|"several-crafted"|"extra-ingredient"|"fork-in-chain"|"cycle"

-- How an item is made, as far as the chain is concerned: `lookup(item)` returns
--   a `bpgen.Production`  when exactly one recipe makes it, in a machine we have,
--   nil, "no-recipe"      when nothing makes it (it is mined, or too basic to craft),
--   nil, "ambiguous"      when several recipes make it, and we cannot choose,
--   nil, "unsupported"    when its recipe cannot be built (a fluid, say),
--   nil, "no-maker"       when the recipe derived for it cannot be built.
-- An ingredient with no recipe is a raw item; the item asked for with no recipe is a failure.
---@alias bpgen.RecipeLookup fun(item: string): bpgen.Production|nil, bpgen.ChainReason|nil

---@class bpgen.ChainStage : bpgen.Production  one step on the way from raw items to the product
---@field item string  the item this step makes
---@field suppliers bpgen.ChainStage[]  the steps that make its made ingredients, in the recipe's order: none for a step fed raw items, one in a chain, two for a recipe with two made ingredients
---@field raw_item? string  the one raw ingredient of a step that has one made ingredient and one raw one: it rides the other lane of the input belt
---@field coproducts? string[]  the other ingredients of the step above that this step's recipe makes too, when two or more made ingredients have one maker (the uranium-238 beside the uranium-235 of uranium processing): the step is the one that makes them all, with `item` the one its recipe makes least of

---@class bpgen.RecipeItem
---@field name string
---@field amount number
---@field type? "item"|"fluid"  of a product, as the game gives it (the ingredients are in two lists by type)
---@field fluidbox_index? integer  of a fluid ingredient or product, the fluid box it goes in or comes out of when the recipe says (1-based among the input boxes, or the output boxes)
---@field minimum_temperature? number  of a fluid ingredient: the coolest the recipe takes it (nil for no limit)
---@field maximum_temperature? number  of a fluid ingredient: the hottest the recipe takes it (nil for no limit)
---@field chance? number  of a product that a craft makes only some of the time (the uranium-235 of uranium processing: 0.007): that chance, below one; its `amount` is the average, so the amount of a craft that makes it is `amount / chance`. Nil for a product made every craft
---@field batch? number  of a product that productivity adds to: what a craft makes of it before productivity, which the inserters of a plant take away at once (nil: its `amount`)

---@class bpgen.Recipe  the numbers the planner needs, copied from a recipe prototype
---@field name? string  the name of the recipe prototype, which a blueprint uses to set the recipe of an assembling machine
---@field energy number  seconds per craft at crafting speed 1
---@field ingredients bpgen.RecipeItem[]  the items it takes, which belts carry
---@field fluids bpgen.RecipeItem[]  the fluids it takes, which pipes carry (what the game says; the planner ignores them)
---@field products bpgen.RecipeItem[]

---@alias bpgen.InserterTier "plain"|"fast"|"bulk"  a kind of inserter that takes from the tile beside it (a long-handed one is counted apart)

---@class bpgen.InserterLimits  what limits feeding and emptying a machine
---@field items_per_minute number  what one inserter moves: its swings a minute, the items in each and the time it holds still at the belt for the items after the first (see `planner.inserter_items_per_minute`)
---@field long_items_per_minute? number  what one long-handed inserter moves, for a machine whose second belt is not woven (`max_woven_input` is nil); a plain inserter's figure when nil
---@field fast_items_per_minute? number  what one fast inserter moves, when the game has them researched. A side takes the slowest tier (plain, fast, bulk) of which one inserter moves its flow, else as many of the best as it takes. Nil: no fast inserters
---@field bulk_items_per_minute? number  what one bulk inserter moves, when the game has them researched. Nil: no bulk inserters
---@field max_input integer  how many inserters the input side of a machine gets when it takes from one belt, and from two when the second is reached by long-handed inserters (plain and long-handed together)
---@field max_woven_input? integer  how many inserters the input side gets when it takes from woven belts (see scripts/layout/weave.lua), at least one on each; nil when the belts are not woven: a machine then takes from belt a with plain inserters and from belt b, one column further out, with long-handed ones
---@field most_belts? integer  how many belts a machine may take from: three by default, two when the belts are woven and the poles of the blueprint reach two rows only (three woven belts need poles that reach three), and two for the long-handed inserters, which reach one belt over belt a
---@field max_output integer  how many inserters the output side of a machine gets; 0 for a machine that keeps what it makes (the rocket silo, whose rocket parts no inserter can take): it has no output side and no output belt, and runs as fast as its input side feeds it
---@field machine_size? integer  the machine's size in tiles, which decides whether its sides are full (a row of poles) and so whether its output belt can wind; nil when not said
---@field split_output? boolean  the layout can draw the output of these machines on two belts (scripts/layout/split_belts.lua): machines of 3 x 3, the underground belt, poles that reach three rows, and a product that leaves the blueprint; the planner does it for the root stage, and for the stage that makes what a stage takes on two belts (`bpgen.DoubledLanes.two_belts`)

-- What the planner is told of a stage that is a block made apart.
---@class bpgen.BlockRequest
---@field max_output number  the most of the stage's product it makes a minute
---@field also? bpgen.BlockCoproduct[]  the other items of the stage above that it makes with its product, which ride the other lane of the belt that takes the product (the uranium-238 beside the uranium-235 of a column of centrifuges)

---@class bpgen.BlockCoproduct
---@field name string
---@field per_product number  how many of it the block makes for one of its product

---@class bpgen.StageRequest  one stage of a chain: a recipe made by one column of machines
---@field product string  item name this stage makes
---@field recipe bpgen.Recipe
---@field machine_speed number  the machine's crafting speed, with its modules (a speed module in every slot, when it takes them)
---@field slower_speeds? number[]  of machines that take speed modules: their speeds with fewer of them than they have slots, from none up, which a machine that stands alone may do with (see scripts/planner/modules.lua)
---@field boosted_speed? number  of machines a beacon may reach: their crafting speed when one does, with their own modules and the beacon's added up. The planner builds the column with beacons (between the two machines of each pair) when it needs more than three machines without them and fewer with them (see scripts/planner/beacons.lua); nil for machines that cannot, or a force without the beacon
---@field energy_beacon? boolean  whether those beacons hold efficiency modules and are for the energy: `boosted_speed` is then the speed the machines have without them, and the planner builds them in a column of more than three machines whatever the number of machines (see `bpgen.StageData.energy_beacon`)
---@field fuel? string  item the machine burns; it takes one of the two input lanes (a stage fed raw items, or one that eats one made ingredient)
---@field inserters? bpgen.InserterLimits  nil means no limit: one inserter a side, full speed
---@field block? bpgen.BlockRequest  the stage is a block made apart (see `bpgen.PlantsBlock`), not a column of machines: it makes at most `max_output` of its product a minute, as many as are asked for up to that, and what it takes it brings in itself, so it has no suppliers in the tree and takes no inserters or belts of it
---@field fluid? boolean  the machines of the stage take a fluid, which the column that takes it has pipes for: it is a column of its own, which an arc brings the product of the stage before it to, so that stage is not built wide (an arc carries one lane, and has no winding belt)
---@field wide? boolean  the stage may be built wide, which the planner does only when the rate asks more than the plain design makes: a stage fed raw items that burns fuel and eats one ingredient gets a second input belt (the ingredient on both its lanes), woven with the first (the ingredient on one lane, the fuel on the other) so that two plain inserters on every machine reach both, so three lanes of the ingredient, and an output belt that winds (two lanes of product), also when it feeds another column. A stage fed raw items that burns no fuel keeps its one belt, which has the ingredient on both lanes, and gets only the output belt that winds; when its machines eat more than they make (two stone for a brick) and the rate asks more than that, it gets a second belt of the ingredient too, woven the same way, so four lanes (3 x 3 machines with at most two input inserters). The stage that eats its product takes it on both lanes, if it eats nothing else and burns no fuel, and the stage must be the root or such a stage's supplier. Needs `inserters.machine_size`, one plain inserter on each side of a machine, and, for a stage that burns fuel, poles that reach the input side from the output side (the generator checks the last)

---@alias bpgen.PlanReason "unsupported-recipe"|"rate-too-high"|"pair-inserters"  why the planner gave no plan ("pair-inserters": no inserter of the force moves a batch between the two machines of a pair as fast as they make it)

---@class bpgen.ChainRequest  what the planner is asked for a chain of stages
---@field rate_per_minute number  of the last stage's product
---@field lane_items_per_minute number  what one belt lane carries
---@field stages bpgen.StageRequest[]  from the stage fed raw items to the one that makes what the player wants

---@class bpgen.StageTree  a stage with the stages that make its ingredients
---@field stage bpgen.StageRequest
---@field suppliers bpgen.StageTree[]  none for a stage fed raw items; otherwise one for each ingredient, in the recipe's order (one in a chain, two when the recipe has two made ingredients)

---@class bpgen.TreeRequest  what the planner is asked for a tree of stages
---@field rate_per_minute number  of the root stage's product
---@field lane_items_per_minute number  what one belt lane carries
---@field root bpgen.StageTree  the stage that makes what the player wants
---@field most_per_minute? number  a limit from outside the planner on what the root can make a minute: the fluid it takes comes from a block that makes only so much
---@field second_belts? boolean  set by the planner alone, on its own copy: the stages that burn no fuel take a second ingredient belt where they gain from it (see `bpgen.StageRequest.wide`)
---@field double_lanes? integer  set by the planner alone, on its own copy: the stages that eat from two made items up to this many take the heaviest on both lanes of belt a and the others on belt b, and the stage that makes the heaviest puts it on both lanes of its output belt (see scripts/planner/belts/double_lanes.lua)
---@field split_output? boolean  set by the planner alone, on its own copy: the root stage puts its product on two belts, where its limits allow that (see `bpgen.InserterLimits.split_output`)
---@field transfer? boolean  set by the planner alone, on its own copy: a stage that feeds one that can take its product on two belts (see `belt_lanes.can_take_two`) puts it on two, where its limits allow that; with `double_lanes`, a stage that eats several made items takes the heaviest on two belts, a and b, and the others on c (see `bpgen.DoubledLanes.two_belts`)
---@field one_lane? boolean  set by the planner alone, on its own copy (the fluid plants' requests too): one lane carries the rate asked for, so no output belt winds to carry more (see `throughput.for_rate`)
---@field other_too? boolean  set by the planner alone, on its own copy, with `double_lanes`: a single other ingredient takes both lanes of its belt as well, its maker putting it on both lanes of its output belt (see `bpgen.DoubledLanes.other`)
---@field plain? table<bpgen.StageTree, true>  set by the planner alone, on its own copy: the stages of the tree that are not built wide though the design is, because one lane of their output belt carries all they make (see scripts/planner/plain_stages.lua)

---@class bpgen.PlanTree  the plans for a tree of stages
---@field plan bpgen.Plan  the plan of the stage
---@field suppliers bpgen.PlanTree[]  the plans of the stages that feed it, in the order of the request's

---@class bpgen.PlanRequest : bpgen.StageRequest  what the planner is asked for one stage on its own
---@field rate_per_minute number  of the product
---@field lane_items_per_minute number  what one belt lane carries

-- Which ingredients ride which of the input belts of a stage. Where the layout can weave them (the limits give slots for
-- woven belts, see scripts/layout/weave.lua) the plain or fast inserters of a machine take from all of them: belt `a` is the one that
-- goes under the others, `b` and `c` are tapped from their trunks. Where it cannot, belt `a` is next to the machines and plain
-- inserters take from it, and belt `b` is one column further out and long-handed inserters take from it, over belt `a` (there
-- is no belt `c`). Each belt has two lanes, one ingredient on each (a belt of raw items fills both lanes of its own). A stage
-- with up to two ingredients has them all on belt a; `c` is only there for a stage that takes from three woven belts. The heaviest ingredient
-- of a stage that takes it from two belts (`bpgen.DoubledLanes.two_belts`) is listed on both, a and b, and the others on c.
---@class bpgen.Belts
---@field a string[]
---@field b string[]
---@field c? string[]

---@class bpgen.PlanInput  how much of an ingredient is eaten each minute (by one machine or by all of them)
---@field name string  item name
---@field per_minute number

---@class bpgen.Plan  what the planner decided to build
---@field machines integer
---@field load number  how many machines' worth of work the rate asks of the stage: less than `machines` when the last machine is only partly used
---@field output_per_minute number
---@field inputs bpgen.PlanInput[]  per ingredient, in the recipe's order
---@field lanes string[]  the item on each lane of the input belt: two for a stage fed raw items, one for each ingredient of any other, but for a stage that takes its heavier ingredient on both lanes of belt a (three: that one twice, then the other)
---@field belts bpgen.Belts  which ingredients ride which input belt: all on belt a, except for a stage with more than two ingredients, which takes from woven belts or from belt b, reached by long-handed inserters
---@field input_inserters integer  inserters per machine on its input side that take from the column in front of them: all of them, on every belt, for a stage that takes from one belt or from woven belts, and the ones that are not long-handed, for belt a, for a stage whose belt b is reached by long-handed inserters
---@field input_tier bpgen.InserterTier  the tier of those
---@field long_inserters integer  long-handed inserters per machine, for belt b, which they reach over belt a (0 when belt b carries nothing, and for woven belts)
---@field belt_inserters? table<string, integer>  of a stage that takes from woven belts: how many of its input inserters take from each belt (by letter "a", "b" and "c"); nil for one belt and for belt b reached by long-handed inserters
---@field output_inserters integer  per machine
---@field output_tier bpgen.InserterTier  the tier of those
---@field wide boolean  whether the stage is built wide (see `bpgen.StageRequest.wide`): with two input belts `lanes` has their four lanes and each machine has two input inserters, one for each belt; a stage that burns no fuel and has one belt keeps its two lanes and its inserters
---@field paired? boolean  whether the stage puts its product on both lanes of its output belt, because the stage that eats it takes it on both (see `bpgen.TreeRequest.double_lanes`): one output inserter on each machine, and the machines in twos fill a lane each
---@field split? boolean  whether the stage puts its product on two belts (see `bpgen.TreeRequest.split_output`)
---@field two_in? boolean  whether the stage takes its ingredient from two belts, which the column before splits its product onto (see `bpgen.TreeRequest.transfer`)
---@field output_plain? boolean  of the root stage: one lane carries what is asked for, so its output belt does not wind (see `throughput.for_rate`)
---@field speed_modules? integer  of a stage whose lone machine does with fewer speed modules than it has slots: how many it takes; nil for a speed module in every slot (and for machines that take none)
---@field beaconed? boolean  whether the machines stand in pairs with a beacon between the two of each, so that `machines` and `load` count machines at their boosted speed (see `bpgen.StageRequest.boosted_speed`); the last machine of an odd number has no beacon and makes less

---@class bpgen.Position  the centre of an entity, in tiles
---@field x number
---@field y number

---@class bpgen.Tile  the top-left tile an entity covers (whole numbers unless misaligned)
---@field x number
---@field y number

---@alias bpgen.Wire [integer, defines.wire_connector_id, integer, defines.wire_connector_id]  {from entity number, connector, to entity number, connector}

-- The beacons of a column of machines.
---@class bpgen.BeaconShape
---@field name string  the prototype name
---@field modules bpgen.InsertPlan[]  what each asks for: its speed modules

-- What the layout needs to know about the machine.
-- The fluid a column of machines gives besides the item on its belt, and what takes the item off the belt.
---@class bpgen.FluidOutput
---@field rows integer[]  the rows from the top of a machine of the pipe connections of what it gives, as it faces west (the middle row, {1}, of an assembling machine)
---@field unloaders integer  how many inserters take the item off the end of the belt into chests, at least one
---@field unloader string  prototype name of those inserters
---@field chest string  prototype name of the chests

---@class bpgen.Shape
---@field machine_size integer  tiles wide and tall; see `supports_machine_size`
---@field input_inserters integer  inserters per machine that take from the column in front of them: for the input belt next to the machine, or all of them, on every belt, for woven belts (`input_belts`)
---@field input_tier? bpgen.InserterTier  the tier of those (plain when nil)
---@field long_inserters? integer  long-handed inserters per machine, in the rows under the plain ones, for a second belt one column further out (0 when nil); the two kinds together are at most `machine_size`
---@field input_belts? table<string, integer>  of a 3x3 machine, or of a rocket silo (9x9, with no pipe), that takes from two or three woven belts, which the column draws itself (see scripts/layout/weave.lua): how many of its inserters take from each belt, by letter "a", "b" and "c"; at most 3 in all (the rows of the pattern). The poles stand beside the belts, so the input side may be full without rows of poles between the machines
---@field output_inserters integer  per machine, at most `machine_size`; a 3x3 machine with two (and no pole rows) gets a winding output belt
---@field output_tier? bpgen.InserterTier  the tier of those (plain when nil)
---@field output_paired? boolean  the machines go in twos and the output belt winds, whatever the size of the machine and the inserter (plain, for a furnace), so that machines side by side fill a lane each and the product rides both lanes, also when the belt feeds another column; needs one output inserter and at least two machines
---@field output_plain? boolean  the output belt does not wind, since one lane carries what is asked for: the product stays on one lane (not for a column of paired machines or a split output)
---@field output_split? boolean  the product leaves on two belts, braided in the two columns of one winding belt (see scripts/layout/split_belts.lua): 3 x 3 machines with one or two output inserters each, whose pairs go to the two belts in turn, in a column whose poles reach three rows
---@field input_from_below? boolean  the ingredient comes on two belts from the column before, which run north up the west side of the column, woven (see `Builder:add_transfer`); `input_inserters` is 2, one for each belt
---@field powered_from_output? boolean  the inserters of the input side stand within reach of the poles beside the output side (a medium pole reaches the input inserters of a 2x2 machine from there), so the input side needs no poles of its own and may be full without rows of poles between the machines; the output side keeps a free tile for each machine. The generator sets it for every stage whose pole reaches (the medium pole, for a 2x2 machine)
---@field fuel_belt? boolean  the stage burns fuel and eats what the stage before it makes, which that stage puts on both lanes of the belt between them (it is built wide too): the fuel has a belt of its own, in a column beside the inserters (one column further east than usual) that goes under for two rows while the belt between the two stages detours through that column, so that two plain input inserters on every machine reach both (see `Builder:add_fuel_weave`); needs `output_paired` and `powered_from_output`
---@field fluid_input? boolean  the machines take a fluid in, through the side they face: the column faces them west, has a pipe in the row of each connection of its input side (an underground pipe from a trunk of pipes under the belts), and so its inserters stand in the rows that have none (see scripts/layout.lua); for a 3x3 machine, and the first column of a chain; `input_belts` is nil or two belts with one inserter each
---@field fluid_connections? integer[]  of a machine that takes a fluid: the rows from the top of a machine of the connections of what it takes, as it faces west (see `input_side.connection_rows`); the middle row, {1}, of an assembling machine when nil. A machine with a connection in its top and its bottom row (the chemical plant) has one row left for its inserter, so one input belt
---@field fluid_output? bpgen.FluidOutput  the machines give a fluid besides the item on their output belt (the barrel of a recipe that empties one): the column faces them west, has an underground pipe at each connection of its output side and a trunk of pipes east of the belt, and puts the item into chests at the end of the belt (see scripts/layout/builder/fluid_output.lua); for a 3 x 3 machine with one output inserter
---@field modules? bpgen.InsertPlan[]  the modules each machine asks for (nil: none)
---@field beacon? bpgen.BeaconShape  a beacon between the two machines of each pair of the column (see `bpgen.MachineColumn.pair_gap`); the last machine of an odd number has none
---@field second_input_belt? boolean  the column draws its two input belts itself, woven (belt a goes under for two rows in the column beside the inserters while belt b, one column west, comes into it and goes back; `input_inserters` is 2), since they come down from the band: for a stage fed raw items that takes its second belt from there; the first column of a chain only

-- One column of machines in a chain.
---@class bpgen.StageLayout
---@field machine_count integer  at least 1
---@field load? number  how many machines' worth of work the rate asks of the column: less than `machine_count` when the last machine is only partly used, `machine_count` when left out. It decides which way the belt to the next column runs, so that the direction does not change with the rate
---@field machine string  prototype name of the machine
---@field belt_tiers? table<bpgen.BeltWhich, bpgen.BeltTier>  the tier of each belt this column draws that a policy gave one of its own (its output belt, "out", and its input belts "a", "b" and "c"); a belt not listed has the blueprint's
---@field inserter_names? {inserter: string, long_inserter: string, fast_inserter: string|nil, bulk_inserter: string|nil}  the inserters of this column, which the policy of the inserters chose for its row; the shared names' when nil
---@field shape bpgen.Shape  the machine size must be one `supports_machine_size` accepts
---@field belt? "a"|"b"|"c"  for a stage that is a supplier: which input belt of the stage that eats it the product rides ("a" when nil): belt a is next to the machines' inserters (the inner column of the weave, for woven belts), belt b one column further out for the long-handed inserters, or two columns further out for woven belts, and belt c four columns further out (see scripts/layout/weave.lua)
---@field second_belt? "b"|"c"  for a supplier whose product leaves on two belts (`Shape.output_split`) that the stage that eats it takes on two of its input belts: the second of them, the first being `belt` (see `bpgen.DoubledLanes.two_belts`)
---@field recipe? string  the recipe to set on the machines; nil for a machine that picks its own recipe (a furnace)
---@field suppliers? (bpgen.StageLayout|bpgen.RawSupplier)[]  what it eats: the stages whose products it eats, in the order of the recipe's ingredients, then the raw item that goes with them, if any; none or one in a chain, two when a recipe has two made ingredients or one made ingredient and a raw one (`rows.build` uses it; `layout.build_chain` ignores it)
---@field feed? bpgen.Feed  of a stage that eats only raw items: what it takes from the belts that come in a minute (`rows.build_pure` uses it; the original `rows.build` ignores it)
---@field second_feed? bpgen.Feed  of a stage built wide (its shape has `second_input_belt`): what it takes from its second input belt, one item on both lanes; `feed` is then what it takes from the first belt, the ingredient on one lane and the fuel on the other, or, for a stage that burns none, the ingredient on both
---@field fluid_supplier? bpgen.PlantsBlock  of a step that takes a fluid that machines make (petroleum gas from refineries): the block that makes it, which stands right west of the column of the step, whose pipes draw from the pipe of the block or are joined to it (see scripts/layout/rows.lua)
---@field inlet_fluid? string  of a step that takes a fluid that no machines of the blueprint make (water for concrete): the fluid, which comes in from outside
---@field plants? bpgen.PlantsBlock  a step that is not made of machines in a column but by a block made apart (plastic bar, in plants fed by refineries): the column of the step is that block (see scripts/layout/rows.lua); the other fields are of a step of machines and are not set
---@field fuel_feed? bpgen.Feed  of a stage that burns fuel and eats what the stage before it in its chain makes (steel plate from iron plates): the fuel it takes a minute. It rides the free lane of the belt between the two stages, which therefore runs south, and is side-loaded at the head of that belt (`rows.build_pure` only; the original `rows.build` cannot do it)

-- A raw item that a stage eats next to a made one: no machines, only a belt that brings the
-- item to the column that eats it (see scripts/layout/rows.lua).
---@class bpgen.RawSupplier
---@field raw_item string  the item
---@field feed? bpgen.Feed  what the stage takes of it, a minute

-- What a stage fed raw items, or the column of a raw item, takes from the belts that come in, a minute.
---@class bpgen.Feed
---@field items bpgen.FeedItem[]  one item rides both lanes of its belt (wood for a chest); two ride one lane each, the second being the fuel

---@class bpgen.FeedItem
---@field name string
---@field amount number  a minute

-- What a block is told about the product belt of its chain.
---@class bpgen.BlockOptions
---@field product_belt boolean  whether the chain draws its product belt, and may wind it (the last block of a blueprint), or whoever uses the block draws it; a last column whose belt winds in twos (`bpgen.Shape.output_paired`) draws it either way
---@field beside_pipe? boolean  of a column that takes a fluid: the pipe of the block that makes it stands right west of the column's underground pipes, which draw from it, so the column draws no trunk of pipes of its own

-- A part of a blueprint that makes one item: the columns of a chain (or one column, which
-- eats what other columns make). A block stands in a frame whose x = 0 is its
-- left edge and y = 0 its top; whoever uses it moves it.
---@class bpgen.Block
---@field entities bpgen.Entity[]  numbered from 1
---@field poles? bpgen.Entity[]  every pole of the block, for wiring it to its neighbours; nil for a block made apart, which has its poles in `pole_groups`
---@field product_column integer  tile column of the product belt, the rightmost column. The block does not draw it unless it is the last block of the blueprint
---@field height integer  rows
---@field width? integer  of a block made apart: its tile columns (see `bpgen.PlantsBlock.width`), which can be more than the product column and one; for the other blocks the product belt is the rightmost column
---@field output_rows {first: integer, last: integer}  the rows where the output inserters of the last column drop onto the product belt; for a last column that draws a winding belt of its own, the rows after it (`last` one row before `first`), where whoever takes the product on starts
---@field long_rows? {first: integer, last: integer}  the rows of the first and the last long-handed input inserter of the first column, nil when it has none
---@field trunk_rows? table<string, integer>  of a column that takes from woven belts: the tile row, in the frame of the block, of the first tile of each belt (by letter "a", "b" and "c"), which the belt that brings it must end under (see `Builder:trunk_rows`); nil for a column that takes from one belt
---@field pole_groups? bpgen.Entity[][]  of a block made apart: its poles in the groups that are each wired inside, which the poles of the blueprint are wired to by their nearest pairs (the block has no `poles` list then)
---@field pipe_trunk? {column: integer, row: integer}  of a column that takes a fluid: the tile column and the tile row, in the frame of the block, of the top of its trunk of pipes, which the pipe to the pump has to join; nil for a column that takes none, or draws from the pipe beside it
---@field pipe_taps? integer  of a column that takes its fluid from the pipe of the block right west of it (`BlockOptions.beside_pipe`): the tile column, in the frame of the block, where its underground pipes start, which that pipe stands beside
---@field raw_belts bpgen.RawBelt[]  where the belts of raw items start, from the top of the block down
---@field fuel_feeds bpgen.FuelFeed[]  the stages of the block that take fuel from the belt before them, left to right

-- Where fuel has to arrive for a stage that burns it and eats what the stage before it makes: the belt between the two
-- stages runs south from `row`, and the fuel is side-loaded onto its free lane from the tile above it. A stage built wide
-- has a belt of fuel of its own instead (`woven`): the fuel comes straight down into its first tile, in the column beside
-- the stage's inserters, from `row`.
---@class bpgen.FuelFeed
---@field stage bpgen.StageLayout
---@field belt_column integer  tile column of the belt between the two stages, in the frame of the block (of the belt of fuel, when `woven`)
---@field row integer  tile row of the first tile of that belt, in the frame of the block
---@field woven boolean  the fuel has a belt of its own, woven with the belt between the two stages (see `bpgen.Shape.fuel_belt`)

-- The first tile of a belt of raw items, which runs south from there.
---@class bpgen.RawBelt
---@field stage bpgen.StageLayout|bpgen.RawSupplier  the stage fed raw items by the belt
---@field column integer  tile column
---@field row integer  tile row

---@class bpgen.NewEntity  an entity as the layout describes it, before it gets its number
---@field name string
---@field position bpgen.Position
---@field direction? defines.direction
---@field recipe? string  the recipe of an assembling machine
---@field type? "input"|"output"  of an underground belt: the entrance or the exit
---@field mirror? boolean  the machine is flipped across the way it faces (the fluid connections of a chemical plant swap sides)
---@field items? bpgen.InsertPlan[]  the items a machine asks for when it is built: its modules
---@field filters? {index: integer, name: string, quality: string, comparator: string}[]  of an inserter: the items it is set to take, as the game's blueprint says them
---@field use_filters? boolean  of an inserter: it takes only what `filters` names
---@field control_behavior? table  of an entity on a circuit network: what it reads and does with the signals, as the game's blueprint says it (the centrifuges read their contents, the inserters that empty their excess have a condition on it; see scripts/layout/uranium/centrifuges.lua)

---@class bpgen.InsertPlan  one item a blueprint entity asks for and the slots it goes in, as the game's `BlueprintInsertPlan`
---@field id {name: string}
---@field items {in_inventory: {inventory: defines.inventory, stack: integer}[]}  `stack` counts from 0

---@class bpgen.Entity : bpgen.NewEntity  one entity of a blueprint, as Factorio's set_blueprint_entities wants it
---@field entity_number integer
---@field override_stack_size? integer  of an inserter: how many items a swing moves, which the blueprint sets when it is made to move fewer than it can
---@field wires? bpgen.Wire[]  stored on the entity (a pole, or an inserter or a machine on a circuit network) the wire starts from

-- The input design that brings in one belt of each material (see .agents/inputs-plan.md) is asked for
-- by passing these to `rows.build_pure`; the original design is `rows.build` without them.
---@class bpgen.InputOptions
---@field lane_items_per_minute number  what one lane of a belt carries
---@field underground_reach integer  the most tiles an underground belt spans, from its entrance to its exit
---@field tier_for? fun(per_lane: number, item: string): bpgen.BeltTierNames|nil  the tier of the belts of the band that carry that much of `item` on their busiest lane, which the policy of the belts chooses (nil: the blueprint's, as when no policy gives another)

-- A belt of one material that the player brings in: the tile where it starts, at the west edge. The item rides both lanes.
---@class bpgen.Supply  a belt the player brings in, or a pipe
---@field x integer  tile column
---@field y integer  tile row
---@field item string  the item, or the fluid when `type` says so
---@field type? "item"|"fluid"  what `item` names, an item by default
---@field unlabelled? boolean  of the water inlet: it is listed so that a test can feed it, and has no display panel or lamp tile of a supply

-- What `scripts/layout/finishing/poles.lua` needs to put poles between two that are further apart than a wire reaches: the blueprint's
-- entities to add them to, which tiles are taken, and the pole's name and wire.
---@class bpgen.PoleBridge
---@field entities bpgen.Entity[]  the poles are added after the ones there, numbered
---@field taken table<number, true>  the tiles that hold something, by `grid.key` (see `grid.taken_tiles`)
---@field pole string  prototype name of the pole
---@field wire_distance number  the longest wire the pole holds, in tiles (see `bpgen.SharedNames.pole_wire_distance`)

-- Where the product of a block leaves it: the belt of an item, or the pipe of a fluid.
---@class bpgen.BlockProduct
---@field column integer  the tile column of the belt or the pipe, the easternmost column of a block that makes a fluid
---@field last_row integer  the row of its last tile
---@field fluid? boolean  the product is a fluid: the pipe runs down to `last_row` and there is no belt
---@field first_row? integer  of a pipe that plants of another part stand beside: the row where they start, which the pipe spans from there down
---@field water? {x: integer, y: integer}  of a block that takes water: the end of the pipe that crosses to its plants along the top row, from which a pipe may go on east

-- A chain or the column of a raw item, as `scripts/layout/inputs/feeds.lua` sees it.
-- A part of a blueprint made apart from the columns of machines of a recipe, which stands among them as a column of its own: plants that make an
-- item from fluids and raw items, with the machines that make the fluids (see scripts/layout/plants/plants_block.lua). It is drawn in a frame whose column 0
-- is its west edge and whose row 0 is its first row, and moved to its place whole.
---@class bpgen.PlantsBlock
---@field entities bpgen.Entity[]  numbered from 1, with the wires of its poles
---@field pole_groups bpgen.Entity[][]  its poles, in groups that are each wired inside
---@field product bpgen.BlockProduct  the tile column of the belt its product leaves on, which runs south, and the row of its last tile: the block draws the belt down to it and the blueprint goes on. A block that makes a fluid (`fluid`) has no belt: the column is the one of the pipe the fluid leaves by, which runs down to that row from the row under it
---@field width integer  tile columns from its west edge to its east edge: more than `product.column + 1` when the belt of the product winds, which has a column east of the one it leaves on
---@field height integer  rows
---@field starts bpgen.EntryStart[]  where what comes in starts: belts of raw items (running south, with their `feed` in the design with one belt of each material) and pipes (each with the `fluid` it brings)
---@field sizes table<string, integer>  the tiles on a side of each of its machines, by name

---@class bpgen.FeedLeaf
---@field index number  place among the columns, from the west (a fraction for the fuel of a stage in the middle of a chain, just after its chain, and for the second input belt of a chain built wide, just before it)
---@field feed bpgen.Feed
---@field drop_x? integer  the tile column its belt comes down, once the columns are placed
---@field second_of? bpgen.Column  for the second input belt of a chain built wide: the chain
---@field plants? bpgen.Column  for a belt of raw items of a block made apart: its column
---@field start? bpgen.EntryStart  for a belt of raw items of a block made apart: where the belt starts in the block
---@field owner? bpgen.Column  for a fuel feed: the chain column whose stage burns the fuel
---@field fuel? bpgen.FuelFeed  for a fuel feed: where the fuel has to arrive in the block of `owner`

-- A belt along the top of the blueprint that feeds some leaves with what they take.
---@class bpgen.Trunk
---@field items string[]  one name (both lanes) or two (the ore on one lane, the fuel on the other)
---@field mixed boolean  whether it carries two items
---@field leaves bpgen.FeedLeaf[]  from the west
---@field demand table<string, number>  of each item, a minute
---@field first number  the place of its first leaf (a fraction, as `bpgen.FeedLeaf.index` is)
---@field last number  the place of its last leaf
---@field number integer  from the top
---@field row? integer  its row, once laid out
---@field east? integer  the column of its last leaf, once the columns are placed

-- What one trunk needs of one item.
---@class bpgen.Feeder
---@field trunk bpgen.Trunk
---@field role "a"|"b"|"pure"  the ore of a mixed trunk, its fuel, or the whole of a trunk that carries one item
---@field flow number  a minute
---@field row? integer  the row of the belt that brings it, once laid out

-- A belt of one item that comes in, and what it feeds. With two feeders or more it is a bus.
---@class bpgen.PureBelt
---@field item string
---@field feeders bpgen.Feeder[]  in the order of the trunks
---@field bus? integer  of a belt with two feeders or more: its place among the buses, 0 for the one furthest east
---@field column? integer  of a bus, the tile column it comes down
---@field entry? integer  of a bus, the row it comes in
---@field last? integer  of a bus, the row of its last feeder

---@class bpgen.FeedPlan
---@field trunks bpgen.Trunk[]  the one whose last leaf is furthest east first
---@field belts bpgen.PureBelt[]
---@field buses bpgen.PureBelt[]  the belts with two feeders or more, the one with the most feeders first

-- The woven input belts (see scripts/layout/weave.lua) ------------------------------------

-- What a tile is.
---@class bpgen.WeaveTile
---@field column integer  from the inner column, west negative (the west tile of a splitter, which is two tiles wide)
---@field row integer  from 0, the row of the first inserter, in the way the belts run
---@field kind "belt"|"entrance"|"exit"|"splitter"
---@field way "flow"|"east"|"west"  the way it faces: the way the belts run, east, into the inserter column, or west, out of it
---@field belt "a"|"b"|"c"|"d"  the belt it is a tile of: every tile, and every entrance and exit of an underground belt and splitter, belongs to one, which is how the layout draws it with that belt's tier

-- What the pattern is for one column.
---@class bpgen.WeavePlan
---@field kind "abc"|"aba"|"bba"|"pipes"
---@field pole_column integer  the tile column of the free tiles the poles may take, from the inner column: the taps column, the inner column for `plan_with_pipes`, or the column of the inserters for machines bigger than the pattern
---@field rows table<integer, "a"|"b"|"c">  the belt each row of the machines shows, from row 0 (the rows of a beacon between the two machines of a pair included, which show belt a: `gap` of `weave.plan`)
---@field row_count integer  how many rows the machines take, with the rows of the beacons
---@field tiles bpgen.WeaveTile[]
---@field inserters {row: integer, belt: "a"|"b"|"c"}[]  where the inserters are, with the belt each takes from
---@field free_taps integer[]  the rows where the column of the poles holds nothing, which poles may take, from the first row up
---@field powered? {row: integer, belt: string}[]  of a column of machines bigger than the pattern (the rocket silo), whose poles stand beside the machines in the column of the inserters: the rows the poles must reach, the inserters and the middle row of each beacon, from the top; nil when the poles need reach only the inserters (`inserters`)
---@field gap_inserters? {row: integer, column: integer, pick: "north"|"south"}[]  of a plan with a fourth belt (belt d, see scripts/layout/weave/gap.lua): the inserters in the rows between the machines, by tile column from the inner column, with the side of the inserter the belt is on, as the layout draws it (the belts run north)
---@field first_row integer  the first row of any tile, which is -1 when belt a or a tap has to start before row 0
---@field starts table<"a"|"b"|"c"|"d", integer>  the row of the first tile of each belt, where the belt that brings it ends

-- The output side of a column of machines (scripts/layout/output_side.lua) -------------------

-- Where the machines of a column stand, from the top.
---@class bpgen.MachineColumn
---@field first_row integer  the tile row of the top of the first machine
---@field spacing integer  the rows from the top of one machine to the top of the next
---@field size integer  tiles a side of a machine
---@field count integer  how many machines
---@field pair_gap? integer  the rows added between the two machines of each pair (the first and the second, the third and the fourth, ...) for a beacon, `constants.BEACON_SIZE`; none when nil, and none after the last machine of an odd number, which has no partner
---@field between_pairs? boolean  with `pair_gap`: the rows are added between one pair and the next instead (above the third machine, the fifth, ...), where the two machines of a pair stand side by side (the column of a split output, scripts/layout/split_belts.lua)
---@field lone_gap? boolean  with `pair_gap`, for a column of an odd number of machines whose rows hold the fourth belt (scripts/layout/weave/gap.lua): the first machine has no partner and the rows are above it, then between the second and the third machine, and so on, in place of after the last machine of the pair before

-- A tile of the winding belt, or of the two belts of a split output.
---@class bpgen.BeltTile
---@field column integer
---@field row integer
---@field direction defines.direction
---@field kind? "input"|"output"  of an underground belt, its entrance or its exit; nil for a belt

-- What the winding belt is drawn from.
---@class bpgen.WindingRequest
---@field inserter_rows integer[]  the tile rows of the output inserters, top to bottom
---@field inner integer  the tile column beside the inserters
---@field outer integer  the tile column beside that
---@field start_row integer  the row of the first tile, above the first curve
---@field end_row integer  one past the last row the belt takes

-- What `output_side.add` is asked for: a column of machines and what stands beside it.
---@class bpgen.OutputSideRequest
---@field column bpgen.MachineColumn
---@field inserters integer  each machine has, 1 or 2
---@field winds boolean  whether the belt winds (see `output_side.winds`)
---@field inserter string  prototype name
---@field belt string  prototype name
---@field pole string  prototype name
---@field pole_reach integer  how many tiles each way a pole powers (see `layout.pole_reach`)
---@field pole_wire_distance number  how far a wire between two poles reaches
---@field inserter_column integer  the tile column of the inserters; the belt is in the next one, or in the next two when it winds
---@field filter_of? fun(index: integer, number: integer): string|nil  the item the inserter number `number` (from 1, top to bottom) of machine number `index` (from 0) is set to take, when it is set to one; nil for no filter on any (see `output_side.lane_of` for the lane each fills)

-- The input side of a column of machines that take a fluid (scripts/layout/input_side.lua) ----

-- What `input_side` is asked for: a column of machines that face west and take a fluid by the pipe connections of the side they face, and
-- items from a belt beside the inserters.
---@class bpgen.InputSideRequest
---@field column bpgen.MachineColumn
---@field connections integer[]  the rows from the top of a machine where the pipe connections of what it takes are, ascending: the same for every machine
---@field inserters integer  how many input inserters each machine has: at most as many as it has rows without a connection
---@field inserter string  prototype name
---@field pipe_to_ground string  prototype name of the underground pipe
---@field pole string  prototype name
---@field pole_reach integer  how many tiles each way a pole powers (see `layout.pole_reach`)
---@field pole_wire_distance? number  how far a wire between two poles reaches; no limit when nil
---@field inserter_column integer  the tile column beside the machines: the inserters, and the ends of the underground pipes that open east
---@field tunnel_column integer  the tile column on the other side of the belt (or belts): the ends that open west, and the poles

-- A row of machines that make a fluid from a fluid (scripts/layout/plants/fluid_row.lua) --------------

-- One fluid box of a machine, as plain data: where its pipes connect, for the machine facing north.
-- The storage tank a fluid product goes into: the entity, the tiles on a side it covers and the tiles of its pipe connections as it faces north (from its top-left
-- tile, outside its body, as `bpgen.FluidBox` has them).
---@class bpgen.OutputTank
---@field name string
---@field size integer
---@field connections {x: integer, y: integer}[]

---@class bpgen.FluidBox
---@field production_type "input"|"output"|"input-output"
---@field tiles {x: integer, y: integer}[]  the tiles of its pipe connections, from the top-left tile of the machine (a tile outside the machine has x or y below 0 or from its size on)

-- The tile rows, outside the machines of a row, that the pipes of the fluids they take and the fluids they give run along.
---@class bpgen.FluidRows
---@field inputs integer  -1 above the machines, their size under them
---@field outputs integer  the other of the two

-- What `planner.plan_fluid_row` is asked for.
---@class bpgen.FluidRowRequest
---@field product string  the fluid
---@field recipe bpgen.Recipe
---@field machine_speed number
---@field rate_per_minute number  units of the fluid a minute
---@field machines_that_fit integer  how many machines stand one under the other in the length a run of pipes may have
---@field slower_speeds? number[]  see `bpgen.StageRequest.slower_speeds`
---@field boosted_speed? number  the speed of a machine that a beacon reaches (see `bpgen.StageRequest.boosted_speed`); nil when no beacon may be built
---@field energy_beacon? boolean  see `bpgen.StageRequest.energy_beacon`
---@field beaconed_that_fit? integer  how many machines stand one under the other in the length a run of pipes may have, with a beacon between the two of each pair; given with `boosted_speed`

-- What `planner.plan_fluid_plant` is asked for: machines that make an item from one fluid, and the row of machines that make that fluid.
---@class bpgen.FluidPlantRequest
---@field product string  the item
---@field recipe bpgen.Recipe  takes one fluid and nothing else, and makes the product
---@field machine_speed number
---@field maker_recipe bpgen.Recipe  makes the fluid the recipe takes, from one fluid
---@field maker_speed number  the crafting speed of the machines that make it
---@field maker_fluid? string  the fluid the makers make, when `maker_recipe` makes several (the oil blueprint of advanced oil processing); else the product of `maker_recipe`
---@field maker_most? number  of a maker that is a block of several columns of machines: the most of the fluid it makes a minute; `makers_that_fit`, `maker_speed` and `maker_slower_speeds` are then not used
---@field maker_supply? fun(fluid_per_minute: number): bpgen.MakerSupply  of such a maker: what it makes of the fluid when asked for that much a minute
---@field rate_per_minute number  of the item
---@field makers_that_fit integer  how many machines that make the fluid stand one under the other in the length a run of pipes may have
---@field plants_that_fit integer  the same for the plants
---@field lane_items_per_minute number  what one lane of the output belt carries
---@field inserter_items_per_minute number  what the output inserter of a machine moves
---@field input_inserter_items_per_minute? number  what the input inserter of a machine moves, for a recipe that takes an item
---@field item_belt_items_per_minute? number  what the belt that brings the item in carries (both lanes), for a recipe that takes an item
---@field output_inserters_max? integer  how many output inserters a machine may get: 2 for the machines of 3 x 3 that the winding output belt serves (see scripts/layout/output_side.lua), 1 (or nil) for the others
---@field slower_speeds? number[]  of the plants: see `bpgen.StageRequest.slower_speeds`
---@field maker_slower_speeds? number[]  the same for the machines that make the fluid
---@field boosted_speed? number  of the plants: the speed of a plant that a beacon reaches (see `bpgen.StageRequest.boosted_speed`); nil when no beacon may be built
---@field energy_beacon? boolean  see `bpgen.StageRequest.energy_beacon`
---@field beaconed_that_fit? integer  how many plants stand one under the other in the length a run of pipes may have, with a beacon between the two of each pair; given with `boosted_speed`
---@field maker_boosted_speed? number  the same for the machines that make the fluid
---@field maker_energy_beacon? boolean  the same for the machines that make the fluid
---@field one_lane? boolean  set by the planner alone, on its own copy: see `bpgen.TreeRequest.one_lane`
---@field makers_beaconed_that_fit? integer  how many of those stand in that length with beacons; given with `maker_boosted_speed`
---@field faster_inserters? {fast?: number, bulk?: number}  what a fast and a bulk inserter move a minute, of those the force has researched; the plants choose their inserters as the assembling machines do

-- What a maker that is a block of several columns of machines makes when asked for some of its fluid: the plan of that block.
---@class bpgen.MakerSupply
---@field output number  of the fluid a minute, at least what was asked for
---@field block bpgen.PlannedBlock  the block planned for that, which draws it

---@class bpgen.FluidPlantPlan
---@field plants integer  machines that make the item
---@field makers? integer  machines that make the fluid they take: as many as the rate asked takes; nil for a maker that is a block (`maker_block`)
---@field maker_block? bpgen.PlannedBlock  of a maker that is a block of several columns of machines: planned for the fluid the rate asked takes
---@field output_per_minute number  what the blueprint makes: what all the plants make, or what the fluid of the makers allows, if less
---@field per_plant number  what one plant can make
---@field fluid_per_minute number  what all the plants take, making `output_per_minute`
---@field source_per_minute number  what the machines that make the fluid take for that, of the fluid they take
---@field supplied bpgen.RawAmount[]  the other fluids the plants take, which come in by a pipe: what all of them take a minute
---@field output_inserters integer  how many output inserters each plant has
---@field output_winds boolean  the output belt winds, so that both lanes carry the item
---@field output_tier bpgen.InserterTier  the tier of the output inserters
---@field input_tier bpgen.InserterTier  of the inserter that takes the item in (plain without one)
---@field speed_modules? integer  of a lone plant: see `bpgen.Plan.speed_modules`
---@field maker_speed_modules? integer  the same for a lone machine that makes the fluid
---@field plants_beaconed? boolean  a beacon stands between the two plants of each pair
---@field makers_beaconed? boolean  the same for the machines that make the fluid
---@field items bpgen.RawAmount[]  the item the plants take, which comes in by a belt, if they take one: what all of them take a minute

-- What `planner.plan_item_fluid_plants` is asked: plants that make a fluid from two items and a fluid, each fed by one inserter from a belt that
-- carries both items.
---@class bpgen.ItemFluidPlantsRequest
---@field product string  the fluid
---@field recipe bpgen.Recipe  two items, one fluid and one product, which is the fluid
---@field machine_speed number
---@field rate_per_minute number  of the fluid
---@field inserter_rotation_speed number  of the inserter that brings the items, in turns a tick
---@field inserter_stack_size integer  the items it moves in a swing
---@field belt_speed number  of the belt it takes from
---@field plants_that_fit integer  how many machines stand one under the other in the length a run of pipes may have
---@field lane_items_per_minute? number  of a recipe that makes an item: what a lane of the belt it leaves on carries, which limits the plants (two lanes with two output inserters)
---@field output_inserters_max? integer  how many output inserters a plant that makes an item may get: 2 for plants of 3 x 3, which the winding output belt serves
---@field slower_speeds? number[]  see `bpgen.StageRequest.slower_speeds`
---@field faster_inserters? bpgen.HandInserter[]  the faster inserters the force has researched, slowest first, which the plants may take
---@field boosted_speed? number  the speed of the plants with a beacon reaching them, when the force has one (see `bpgen.FluidRowRequest.boosted_speed`)
---@field energy_beacon? boolean  see `bpgen.StageRequest.energy_beacon`
---@field beaconed_that_fit? integer  how many machines stand one under the other in that length with a beacon between each pair; given with `boosted_speed`
---@field one_lane? boolean  set by the planner alone, on its own copy: see `bpgen.TreeRequest.one_lane`

---@class bpgen.HandInserter : bpgen.InserterData  an inserter of a tier
---@field tier bpgen.InserterTier

---@class bpgen.ItemFluidPlantsPlan
---@field plants integer
---@field crafts_each number  what one plant crafts a minute, held down to what its inserter brings
---@field per_plant number  what one plant can make a minute
---@field output_per_minute number  what all the plants make, or less once held to what feeds them supplies (`planner.held_to`)
---@field items bpgen.RawAmount[]  what all the plants take of the items of the recipe, in its order, making `output_per_minute`
---@field fluids bpgen.RawAmount[]  what all the plants take of the fluids of the recipe, making `output_per_minute`
---@field output_inserters integer  how many output inserters each plant has (1 for a recipe that makes a fluid)
---@field output_winds boolean  the output belt winds, so that both lanes carry the item (never for a fluid)
---@field output_tier bpgen.InserterTier  the tier of the output inserters (plain for a fluid)
---@field plants_beaconed? boolean  a beacon stands between the two plants of each pair
---@field input_tier bpgen.InserterTier  of the inserter that takes the two items in
---@field speed_modules? integer  of a lone plant: see `bpgen.Plan.speed_modules`

---@class bpgen.FluidRowPlan
---@field machines integer
---@field output_per_minute number  what all the machines make
---@field per_machine number  what one machine makes (without a beacon)
---@field speed_modules? integer  of a lone machine: see `bpgen.Plan.speed_modules`
---@field beaconed? boolean  whether a beacon stands between the two machines of each pair, which makes `output_per_minute` more than the machines would without

-- Machines that split one raw item into two by chance (scripts/planner/uranium/centrifuges.lua) --------------------

---@class bpgen.InserterRates  what one inserter of each tier moves a minute, of the tiers there are
---@field plain? number
---@field fast? number
---@field bulk? number

-- What `planner.plan_centrifuges` is asked for: a column of machines that take one item and make two others, a belt of the item that comes in,
-- and what takes the excess of the second item to chests.
---@class bpgen.CentrifugeRequest
---@field recipe bpgen.Recipe  one item in, two items out (see `planner.is_centrifuge_recipe`), with the amounts the modules of the machines make of them
---@field product string  the item the rate is of: the one the recipe makes less of
---@field machine_speed number  with the modules of the machines
---@field boosted_speed? number  of a machine that a beacon reaches, when the column may have beacons (see `bpgen.StageRequest.boosted_speed`)
---@field energy_beacon? boolean  see `bpgen.StageRequest.energy_beacon`
---@field rate_per_minute number  of the product
---@field other_rate_per_minute? number  of the other item, when the blueprint is asked for some of it too (the machines are then as many as the larger rate needs)
---@field other_taken_per_product? number  how many of the other item the step that takes the product takes for each one of it (the 19 uranium-238 of a fuel cell for its uranium-235), which it takes before the pairs of machines do; nil: no such step
---@field product_per_final? number  how much of the product one unit of what the whole blueprint makes takes (0.8 uranium-235 for a spidertron), when the machines are a part of a larger blueprint: the plan is then of as many crafts as make that with a chance of 95 %, for a product that comes by chance (see scripts/planner/uranium/chance.lua); nil: the machines are the blueprint, planned for the average
---@field lane_items_per_minute number  what one lane of a belt carries
---@field inserters bpgen.InserterRates  every tier the force has, which the inserter that takes the item in chooses from
---@field filtering bpgen.InserterRates  those of them that can be set to an item (every inserter of the game's data can), which the inserters that take the items out choose from
---@field unload_items_per_minute number  what one inserter moves from the end of a belt into a chest
---@field enrichment? bpgen.EnrichmentRequest  the recipe that makes more of the product from the excess, when the column has pairs of machines for it (scripts/planner/uranium/kovarex.lua)

---@class bpgen.EnrichmentRequest  the recipe of the pairs of machines that turn the excess into more of the product (the Kovarex process)
---@field recipe bpgen.Recipe  two items in and the same two out, one of them in a larger amount (the product), with the amounts the modules of the machines make of them
---@field machine_speed number  of the machines of the pairs, with their modules
---@field boosted_speed? number  of a machine of a pair that a beacon reaches, when the pairs may have beacons
---@field energy_beacon? boolean  see `bpgen.StageRequest.energy_beacon`

-- What one machine does a minute when a beacon reaches it, for each kind of machine of a column with pairs that enrich the excess, of the kinds that have beacons.
---@class bpgen.BoostedRates
---@field ore? bpgen.CentrifugeRates  of an ore machine
---@field pair? bpgen.PairRates  of a machine of a pair
---@field ore_energy? boolean  whether the beacons of the ore machines are for the energy (see `bpgen.StageRequest.energy_beacon`): they have them though they take no fewer machines
---@field pair_energy? boolean  the same for the machines of the pairs

---@class bpgen.PairRates  what ONE machine of a pair does a minute, and what a pair keeps
---@field gain number  of the product: what it makes more than it takes, which leaves the pair
---@field eaten number  of the other item: what it takes less what it gives back
---@field batch number  of both items: what it makes, all of which goes by the links to the other machine of the pair
---@field stock number  of the product: what a pair keeps in its machines; the export works while it holds more. Put in by hand it starts a pair at full speed, split between its two machines (a hand puts 148 at most into the input of a machine)
---@field seed number  of the product: the least that starts a machine of a pair, put in by hand into each of its two machines so that both begin at once
---@field limit number  of the other item: what the feed of a machine lets it hold, two crafts' worth (the craft that is running counts)
---@field tier? bpgen.InserterTier  of the feeds and the exports of the pairs: the slowest that can be set to an item and moves what they do (set by `planner.plan_centrifuges`)
---@field link_tier? bpgen.InserterTier  of the links between the two machines of a pair: the best the force has, which has to move a batch (set by `planner.plan_centrifuges`)

---@class bpgen.CentrifugePlan
---@field machines integer  the ore machines
---@field output_per_minute number  of the item the rate is of: what all the machines make (with pairs and a step that takes the other item: no more than the excess that step leaves them allows)
---@field other_per_minute number  of the other item: what all the machines make (with pairs: none, since nothing is put aside: the ore machines slow down)
---@field ore_per_minute number  what all the machines take
---@field input_tier bpgen.InserterTier  of the inserter that takes the item in, one for each machine
---@field filter_tier bpgen.InserterTier  of the inserters that are set to an item: for each machine the two that take the items out and the one that takes the excess of the other item out
---@field unloaders integer  the inserters that put what the belt of the excess carries into chests at its end (with pairs: none)
---@field beaconed? boolean  whether the ore machines have a beacon between the two machines of each pair of them (all but the last of an odd number are reached)
---@field pairs? integer  of a column with pairs of machines that enrich the excess: how many pairs (two machines each)
---@field pairs_beaconed? boolean  whether the pairs have a beacon between one pair and the next (the first and the last pair are not reached)
---@field pair_tier? bpgen.InserterTier  of the feeds and the exports of the pairs
---@field link_tier? bpgen.InserterTier  of the links of the pairs, between their two machines
---@field stock? number  of the product: what each pair keeps, and what starts it at full speed when it is put in by hand, split between its two machines
---@field seed? number  of the product: the least each machine of a pair is started with by hand, into each of its two machines
---@field limit? number  of the other item: what the feed of a machine of a pair lets it hold

---@class bpgen.CrackingStep  one column of machines of `planner.plan_cracking`: the source, or a cracking
---@field recipe bpgen.Recipe
---@field machine_speed number
---@field slower_speeds? number[]  see `bpgen.StageRequest.slower_speeds`
---@field machines_that_fit integer  how many of its machines stand one under the other in the length a run of pipes may have
---@field crafts_fed? number  of the source that takes an item: the most crafts a minute the inserter that brings the item to a machine lets it make; nil for a column with no such inserter
---@field boosted_speed? number  the speed of a machine that a beacon reaches, for a column that may have beacons (see `bpgen.StageRequest.boosted_speed`)
---@field energy_beacon? boolean  see `bpgen.StageRequest.energy_beacon`
---@field beaconed_that_fit? integer  how many of its machines stand one under the other in that length with a beacon between the two of each pair; given with `boosted_speed`

-- The boilers that make a fluid the source takes (the steam of coal liquefaction), as the planner counts them.
---@class bpgen.SteamRequest
---@field fluid string  the fluid they make
---@field water string  the fluid they take: a unit of it for each unit they make
---@field fuel string  the item they burn, which rides the belt of the item the source takes
---@field per_minute number  the units of the fluid one boiler makes a minute at full load
---@field fuel_per_unit number  how many of the fuel one boiler burns for each unit of the fluid it makes

-- What `planner.plan_cracking` is asked for: a source whose recipe makes several fluids, and the crackings that turn them into one, or into
-- one and, with the plants of `leftover`, what is left into an item. A source that takes a fluid it makes too (coal liquefaction: heavy oil)
-- takes it back from what it makes; one that takes a fluid that boilers make says so in `steam`.
---@class bpgen.CrackingRequest
---@field product string  the fluid asked for
---@field source bpgen.CrackingStep
---@field steps bpgen.CrackingStep[]  the crackings of the layout, in the order the fluids pass them: each takes one fluid of the source or of one before it
---@field leftover? bpgen.LeftoverRequest
---@field fluid_consumer? bpgen.CrackingStep  a last step that makes another fluid of the one the layout makes (lubricant, or a cracking of it), planned like a cracking, after the leftover has taken what the source made of the fluid it makes: `product` is that fluid
---@field item_consumer? bpgen.LeftoverRequest  the plants that turn the fluid the layout makes into the item asked for (solid fuel from light oil or heavy oil): then `product` is that item, and nothing is asked of a fluid
---@field steam? bpgen.SteamRequest  of a source that takes a fluid that boilers make
---@field belt_items_per_minute? number  of a source that takes an item: what the belt that brings it in carries, with the boilers' fuel
---@field rate_per_minute number  units of the fluid a minute

---@class bpgen.LeftoverRequest: bpgen.CrackingStep  the plants that make an item of the one fluid left after the crackings, and what takes it away
---@field product string  the item
---@field output_inserters_max integer  see `bpgen.FluidPlantRequest.output_inserters_max`
---@field inserter_items_per_minute number  what one plain inserter moves beside a plant
---@field faster_inserters? {fast?: number, bulk?: number}  what each faster one moves, of those the force has researched
---@field lane_items_per_minute number
---@field unload_items_per_minute? number  what one inserter takes off the end of the belt into a chest; nil when the belt ends open

---@class bpgen.CrackingColumn  the machines of a column
---@field machines integer
---@field speed_modules? integer  of a lone machine: see `bpgen.Plan.speed_modules`
---@field beaconed? boolean  whether a beacon stands between the two machines of each pair

---@class bpgen.LeftoverPlan: bpgen.CrackingColumn  the plants of what is left, their output side and the inserters at the end of its belt
---@field output_inserters integer  each plant has
---@field output_tier bpgen.InserterTier
---@field output_winds boolean
---@field per_minute number  the items they make a minute at the blueprint's output
---@field unloaders integer  the inserters that take the items into chests at the end of the belt; none when it ends open

---@class bpgen.BoilersPlan  the boilers that make the steam of a source
---@field machines integer
---@field steam_per_minute number  what the source takes a minute at the output of the plan

---@class bpgen.CrackingPlan
---@field output_per_minute number  what the tightest column lets through, at least the rate asked
---@field source bpgen.CrackingColumn
---@field steps bpgen.CrackingColumn[]  in the order of the request's, the fluid consumer's last
---@field leftover? bpgen.LeftoverPlan
---@field consumer? bpgen.LeftoverPlan  the plants of an item consumer (of `item_consumer`); its belt ends open (no unloaders)
---@field boilers? bpgen.BoilersPlan  of a source that takes steam
---@field taken bpgen.RawAmount[]  what is brought in a minute at that output: the items and the fluids (the boilers' water and fuel among them)

---@class bpgen.CrackingMachines  one column of machines of `cracking.build`
---@field machine string  prototype name of the machines
---@field recipe string  the recipe they are set to
---@field count integer
---@field modules? bpgen.InsertPlan[]  what each machine asks for
---@field beacon? {name: string, modules: bpgen.InsertPlan[]}  a beacon between the two machines of each pair, in the rows that gap takes (see `bpgen.StageData.beacon`); nil without beacons

---@class bpgen.LeftoverBuild: bpgen.CrackingMachines  the plants of what is left, 3 x 3 as the chemical plant, their output side and the chests
---@field belt string
---@field inserter string  of the output side
---@field inserters integer  each plant has
---@field winds boolean  whether the belt winds (see `output_side.winds`)
---@field pole_reach integer  how many tiles each way a pole powers (see `layout.pole_reach`)
---@field unloaders integer  the inserters at the end of the belt, each with a chest; none when the belt ends open
---@field unloader? string  prototype name of those inserters
---@field chest? string

-- What `liquefaction` draws besides the source and the crackings (see scripts/layout/oil/liquefaction.lua): the boilers that make the steam of the
-- source, and the belts, the splitter and the inserters that bring the coal.
---@class bpgen.LiquefactionBuild
---@field boilers {machine: string, count: integer}  3 x 2, as the boiler: they stand facing east, one under the other
---@field fuel_inserter string  prototype name of the inserters that take the boilers' fuel from the belt
---@field coal_inserter string  prototype name of the inserter at each refinery that takes the coal from the belt
---@field belt string
---@field splitter string
---@field underground string  the underground belt

-- What `cracking.build` is asked for.
---@class bpgen.CrackingBuild
---@field product_box integer  the box of the source's fluid that the blueprint makes, which picks the layout (see `cracking.LAYOUTS`)
---@field liquefaction? bpgen.LiquefactionBuild  of coal liquefaction: what comes west of the refineries (the boilers and the belts of coal) instead of the water and the crude oil
---@field source bpgen.CrackingMachines  5 x 5, as the oil refinery
---@field steps bpgen.CrackingMachines[]  columns of 3 x 3, as the chemical plant, one for each cracking of the layout
---@field leftover? bpgen.LeftoverBuild  the plants that take the source's third fluid, of the layouts that have them
---@field consumer? bpgen.CrackingMachines|bpgen.LeftoverBuild  3 x 3, the plants at the east end that take what the layout makes, of a layout with a place for them: a fluid made of it (lubricant), a cracking of it (with water too), or an item with an output side of its own and a belt that leaves (see `consumer_kind`)
---@field consumer_kind? "plain"|"cracking"|"item"  of a consumer: the plants take the fluid alone and make a fluid, take it with water and make a fluid, or take it and make an item
---@field outlet? boolean  whether it is a block of another blueprint, which takes what it makes from the pipe at its east end
---@field beside_rows? integer  how many rows the plants of another part take, which stand beside that pipe from `first_row` of the product down: the pipe spans them
---@field pipe string
---@field pipe_to_ground string
---@field pole string
---@field pole_wire_distance number

-- What `fluid_row.build` is asked for.
---@class bpgen.FluidRowBuild
---@field machine string  prototype name of the machines
---@field recipe string  the recipe they are set to
---@field size integer  tiles across and along the map
---@field count integer  how many machines
---@field boxes bpgen.FluidBox[]
---@field rows bpgen.FluidRows
---@field pipe string
---@field pole string
---@field pole_supply_distance number
---@field pole_wire_distance number
---@field modules? bpgen.InsertPlan[]  the modules each machine asks for
---@field beacon? {name: string, modules: bpgen.InsertPlan[]}  a beacon in the three columns between the two machines of each pair (see `bpgen.StageData.beacon`); nil without beacons

-- What `fluid_plant.build` is asked for: the machines that make a fluid, and the machines that make an item from it.
---@class bpgen.FluidPlantBuild
---@field makers bpgen.FluidRowBuild  the machines that make the fluid, which stand turned (see `fluid_row.turn`); with `maker_block` only the names of the pipe and the pole and the numbers of the pole are used
---@field maker_block? bpgen.PlantsBlock  a block of several columns of machines that makes the fluid, instead of a row (the oil blueprint of advanced oil processing, with `outlet`): the plants stand beside its pipe, from `product.first_row`, and the pipe is made to span them (see `bpgen.CrackingBuild.beside_rows`)
---@field pump? string  prototype name of the pump each pipe entry starts with (none without it)
---@field plants {machine: string, recipe: string, size: integer, count: integer, boxes: bpgen.FluidBox[], rows: bpgen.FluidRows, fluid_boxes?: {source: integer, supplied: integer}, modules?: bpgen.InsertPlan[], beacon?: {name: string, modules: bpgen.InsertPlan[]}}  the machines that make the item from it, with the pipe connections they have as they face north; `fluid_boxes` for a recipe that takes a second fluid too: the input boxes (1-based among the input ones) that take the fluid the machines make and the one that comes in; `modules` what each asks for
---@field output_inserter? string  prototype name of the output inserters, when not `inserter`
---@field item_inserter? string  prototype name of the inserter that takes the item in, when not `inserter`
---@field output_inserters? integer  how many output inserters each plant has, 1 or 2
---@field output_winds? boolean  the belt the inserters drop on winds (scripts/layout/output_side.lua): two inserters for each plant, or one for each, the plants in twos; else a plain belt
---@field item_input? boolean  the plants take an item too, which comes in by a belt on their west side, with the pipes going under it (needs `pipe_to_ground`)
---@field pipe_to_ground? string  prototype name of the underground pipe, for plants that take two fluids or an item
---@field underground_reach? integer  the most tiles an underground pipe spans, from one end to the other, for plants that take two fluids
---@field inserter string  prototype name of the inserter beside each plant
---@field belt string  prototype name of the belt the inserters drop on

-- What `item_fluid_plants.build` is asked for: plants that make a fluid from two items and a fluid, with the belt, the pipes and the poles
-- beside them (see scripts/layout/plants/item_fluid_plants.lua).
---@class bpgen.PlantsOfBuild
---@field machine string
---@field recipe string
---@field size integer
---@field count integer
---@field boxes bpgen.FluidBox[]
---@field rows bpgen.FluidRows
---@field item_output? boolean
---@field output_inserters? integer
---@field output_winds? boolean
---@field modules? bpgen.InsertPlan[]
---@field beacon? {name: string, modules: bpgen.InsertPlan[]}

---@class bpgen.ItemFluidPlantsBuild
---@field plants bpgen.PlantsOfBuild  the plants, with the pipe connections they have as they face north, and the beacon between the two plants of each pair when they have them; `item_output` when they make an item, which leaves each by an inserter onto a belt on their east side instead of by a pipe, and `output_winds` when that belt winds (scripts/layout/output_side.lua), with `output_inserters` for each plant; `modules` what each asks for
---@field inserter string  prototype name of the inserter that takes the items from the belt into each plant (and the made item out)
---@field output_inserter? string  prototype name of the output inserters, when not `inserter`
---@field item_inserter? string  prototype name of the inserter that takes the items in, when not `inserter`
---@field belt string  prototype name of the belt of the two items
---@field pipe string
---@field pipe_to_ground string
---@field pole string
---@field pole_supply_distance number
---@field pole_wire_distance number
---@field underground_reach integer  the most tiles an underground pipe spans, from one end to the other

-- What `item_fluid_plants.build` gives: the entities and where the parts are, in a frame whose row 0 is the first row of the first plant and
-- whose column 0 is the column of the trunk of the fluid the plants take.
---@class bpgen.ItemFluidPlantsBlock
---@field entities bpgen.Entity[]
---@field columns {trunk: integer, tunnel: integer, belt: integer, inserter: integer, plant: integer, output: integer, pole: integer, width: integer}
---@field groups bpgen.Entity[][]  the poles of the plants and the poles of the inserters, each group wired inside
---@field last_row integer  the last row of the last plant, where the belt b ends in this block (the belts of the two items reach its south end further down)
---@field output_exit_row integer|nil  the last row of the pipe that takes the made fluid away, whose end opens south; nil for plants that make an item
---@field output_belt integer|nil  for plants that make an item, the tile column the belt of the product ends in, which runs south (the belt starts a row above the first plant and winds when the plan says so); nil for a fluid

-- The block of the belts part of `item_fluid_chain.build`: the steps that make an item on belts from raw items (furnaces, assemblers, whatever
-- the belts layout builds), made apart from it by the generator from the game's recipes, in a frame whose (0, 0) is its top-left tile.
---@class bpgen.BeltsBlock
---@field entities bpgen.Entity[]  numbered from 1, with the wires of its poles
---@field poles bpgen.Entity[]  its poles (of `entities`), wired together
---@field product {column: integer, last_row: integer}  the tile column of its belt of product, which runs south, and the row of its last tile
---@field raw {key: string, x: integer, y: integer, feed?: bpgen.Feed}[]  where the belts of raw items start, running south: the tile, and what the belt takes a minute when the band brings it (see `bpgen.BandRequest`)

-- What `item_fluid_chain.build` is asked for: the three blocks.
-- What the band that brings in one belt of each material (scripts/layout/inputs/shared_band.lua) is built with.
---@class bpgen.BandRequest
---@field names bpgen.SharedNames  with the splitter, the underground belt and the underground pipe
---@field options bpgen.InputOptions

---@class bpgen.ItemFluidChainBuild
---@field plants_part bpgen.FluidPlantBuild  the plants that make one of the items from fluids, with the machines that make the fluid they take
---@field belts_part bpgen.BeltsBlock  the block that makes the other item on belts
---@field final_plants bpgen.ItemFluidPlantsBuild  the plants that take both items and a fluid
---@field pump? string  prototype name of the pump each pipe entry starts with (none without it)
---@field shared_fluid boolean  whether the fluid that comes in beside the plants part is the one the final plants take: one entry brings it to both
---@field band? bpgen.BandRequest  the design that brings in one belt of each material; nil for the original design, a belt of raw items for each block
---@field size_of fun(entity: bpgen.Entity): integer, integer  how many tiles across and along the map an entity covers

-- Where the blocks of `item_fluid_chain.build` are, from the west.
---@class bpgen.ItemFluidChainPlaces
---@field belts_x integer  the tile column of the left edge of the belts part
---@field belts_product integer  the tile column of the belt of the belts part (the head of the join)
---@field plants_x integer  the tile column of the left edge of the plants part (the machines that make its fluid and its plants)
---@field plants_product integer  the tile column of the belt of the plants part
---@field final_x integer  the tile column of the first column of the final plants (their trunk)
---@field trunk integer  the tile column of the trunk of the fluid the final plants take
---@field belt_b integer  the tile column of the belt that takes both items to the final plants
---@field arc_row integer  the row of the belt that takes the product of the belts part east to the belt b, under all the blocks

-- What `item_fluid_chain.build` gives.
---@class bpgen.ItemFluidChainBlock  a chain without its entries and the joining of its poles (see `item_fluid_chain.build_block`)
---@field entities bpgen.Entity[]
---@field starts bpgen.EntryStart[]  where what comes in starts, in the frame of the block
---@field groups bpgen.Entity[][]  the poles of each part, each group wired inside
---@field places bpgen.ItemFluidChainPlaces
---@field final bpgen.ItemFluidPlantsBlock

-- What `item_fluid_chain.build_nested` is asked for: the two parts that make the items on belts, the chain that makes the fluid, and the final plants.
---@class bpgen.NestedChainBuild
---@field first_part bpgen.BeltsBlock  the block that makes the first item, whose belt is the head of the belt b
---@field second_part bpgen.BeltsBlock  the block that makes the second item
---@field fluid_chain bpgen.ItemFluidChainBlock  the chain that makes the fluid the final plants take, made apart (`item_fluid_chain.build_block`)
---@field final_plants bpgen.ItemFluidPlantsBuild
---@field pump? string  prototype name of the pump each pipe entry starts with: none for a nested chain, whose chain part has its own
---@field band? bpgen.BandRequest  the design that brings in one belt of each material; nil for the original design
---@field size_of fun(entity: bpgen.Entity): integer, integer  how many tiles across and along the entity covers

-- Where the parts of a nested chain stand: the columns of each part, of the belts that go to the final plants, and the row of the arc.
---@class bpgen.NestedChainPlaces
---@field first_x integer
---@field second_x integer
---@field chain_x integer
---@field final_x integer
---@field belts_product integer  the column of the belt of the first part, the head
---@field plants_product integer  the column of the belt of the second part
---@field trunk integer  the column of the trunk of the fluid of the final plants
---@field belt_b integer
---@field arc_row integer

---@class bpgen.NestedChainBlock  a nested chain without its entries and the joining of its poles (see `item_fluid_chain.build_nested_block`)
---@field entities bpgen.Entity[]
---@field starts bpgen.EntryStart[]  where what comes in starts, in the frame of the block, with the name of its part before the key
---@field groups bpgen.Entity[][]  the poles of each part, each group wired inside
---@field places bpgen.NestedChainPlaces
---@field final bpgen.ItemFluidPlantsBlock

---@class bpgen.NestedChain
---@field entities bpgen.Entity[]
---@field inlets {key: string, x: integer, y: integer}[]  the entries of what comes in, at the west edge; the keys have the part before them
---@field places bpgen.NestedChainPlaces
---@field final bpgen.ItemFluidPlantsBlock

---@class bpgen.ItemFluidChain
---@field entities bpgen.Entity[]
---@field inlets {key: string, x: integer, y: integer}[]  the entries of what comes in, at the west edge
---@field places bpgen.ItemFluidChainPlaces
---@field final bpgen.ItemFluidPlantsBlock  the block of the final plants

-- What the message and the description of a blueprint are made from --------------

---@class bpgen.RawAmount  how much of one raw item (or of the fuel) the blueprint uses
---@field name string
---@field amount number  a minute

---@class bpgen.StageSummary  the machines of one stage
---@field machines integer
---@field machine string  prototype name

---@class bpgen.Generated  a finished blueprint
---@field entities bpgen.Entity[]
---@field description string  text for the blueprint's description field
---@field message LocalisedString  shown to the player
---@field inputs? bpgen.Supply[]  the belts the player brings in (each with its item on both lanes) and the pipes of the blocks made apart, where the design says them: the design that takes one belt of each material does, the others do not yet. The tests in the game feed a blueprint through them.
