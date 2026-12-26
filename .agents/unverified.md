# Not yet seen in game

What the specs cannot show: each section lists what a feature assumes about the game, to check on the first in-game run, one section for each feature, oldest first. The specs check the logic and the rules the blueprints follow; only the game confirms that it accepts the result.

On 2026-11-29 the owner reported that the blueprints work correctly in game with every feature up to the bulk inserters (5bg).

## Unverified in iteration 2 (check on the first in-game run)

1. **Inserter orientation.** `layout.lua` sets `direction = west` on both inserters, assuming an inserter's direction is the side it PICKS UP from (so they move items east). If the inserters point the wrong way in game, swap to `east` in `layout.lua` (the layout test then needs the same change). Source: memory, not the JSON.
2. **Wire format.** Each wire is stored once, on the entity it starts from, as a four-entry list (this entity's number, connector, other entity's number, connector), using `defines.wire_connector_id.pole_copper`. The JSON describes a `BlueprintWire` as "a single wire" with a source and a target, which fits one entry per wire, but the docs do not say whether `wires` should list a wire on both ends. If the poles come out unconnected in game, try listing each wire on both poles.
3. **Entity names** `stone-furnace`, `transport-belt`, `inserter`, `small-electric-pole`, `coal`: standard base names from memory. The generator checks the entities exist and reports a message if not.
4. **Small pole range.** Spacing assumes a supply area reaching 2.5 tiles and wire reach of at least 4 tiles (the farthest wire is 4 tiles). The runtime can report real values (`get_supply_area_distance`, `get_max_wire_distance` on the entity prototype); the layout does not read them yet.
5. **Runtime `belt_speed`.** The generator treats `prototypes.entity["transport-belt"].belt_speed` as the same raw value the prototype docs call `speed` (0.03125 for the standard belt). The runtime docs say only "the speed of this transport belt". To check in game: ask for a rate above the limit (for example 1000 per minute); the message must say the maximum is 450 per minute. A different number means the unit differs.
6. **Dotted `require`** (`require("scripts.generator")`) is used for the first time. It follows the 2.0 wiki tutorial and passed under busted. It was confirmed in game on 2026-11-27, with modules in nested folders (`scripts.generator.kinds.belts`).
7. **Recipe picker** (owner 2026-11-20): one `choose-elem-button` of `elem_type` "recipe", so that the icons are those of the crafting menu, with `elem_filters` that ask for the recipes that make what the recipes on offer make: `has-product-item` by name (the items), `has-product-fluid` with `invert` and `mode` "and" (no fluid product), and `has-product-fluid` by name with `mode` "or" (the fluids, left out when there are none). A filter of recipes has no `name` filter, so it cannot ask for a recipe by name, and other recipes of the same products show in the picker too. The earlier pickers (an item picker filtered by name, then a "signal" picker, which the documentation says cannot be filtered) were never tested in game either. Untested: that the filters mean what the documentation says (a filter with `mode` "and" binds tighter than "or", `invert` on `has-product-fluid` without `elem_filters` means no fluid product, a nested name filter takes a list of names), that the game accepts them for the picker as it does for `get_recipe_filtered`, that `elem_value` is the name of the recipe as a string and `elem_value = name` is accepted, and that `on_gui_elem_changed` is raised when the player picks. Once uranium processing is on offer the filters are two groups that leave out the Kovarex process (5cy).
8. **Temporary cursor blueprint** (owner request 2026-10-29: the blueprint must not take an inventory slot). `control.lua` sets `player.cursor_stack_temporary = true` after `set_stack("blueprint")`. The attribute exists (read/write boolean, see `research/api-reference-2.1.23.md`), but WHEN to set it (before or after `set_stack`), and whether pasting works with it, are untested in 2.1: a 1.1.74 forum report says paste wrongly reported a pasted blueprint as not temporary (fixed by staff the next release). If the blueprint still lands in the inventory, try setting the flag before `set_stack`, or ask the owner to attach `runtime-api.json` so the docs text for the attribute can be read.
9. Whether `set_blueprint_entities` repositions entities (the `fix_positions` default is not documented); the layout keeps entities on valid tile positions either way.

## Unverified in the iron gear iteration

1. **Inserter rotation speed units.** `get_inserter_rotation_speed` exists (verified in `runtime-api.json`) but the JSON does not say the unit. The code reads it as turns per tick (0.014 x 3600 = 50.4 items a minute, which matches the basic inserter's known 0.83 swings a second, from memory). The owner's run of the 3-in, 2-out gear version on 2026-11-01 looked right, which supports it, but nobody has compared the numbers. Check by generating 100 gears a minute: the message should say 2 machines and 100.8 gears a minute, each machine with 2 input inserters and 1 output inserter.
2. **Assembling machine 1 values** (3x3, crafting speed 0.5, no fuel) and the gear recipe (2 plates, 0.5 s) are from memory; the generator reads size, speed and recipe at runtime.
3. **Pole rows layout** is unreachable from the generator since 2026-11-01; only the layout specs exercise it. It was confirmed in game with the first gear version.
4. **Two inserters in one column beside a 3x3 machine** (tile rows 0 and 1, with the pole in row 2) are assumed to work like the three the owner ran.
5. **Plates on both input lanes.** The generator relies on inserters taking from either lane of a belt (the gear wheel puts the same item on both). Not verified; the owner was offered the chance to paste the wiki text about which lane an inserter picks up from.
6. **One lane for the product.** An inserter drops on the far lane of a belt (right-hand lane when the belt points at it). Secondary source only: forum posts quoting the wiki.
7. **Two-ingredient recipes.** The planner and generator support them (one lane per ingredient, the flows added up for the inserters), but no product in `config.products` uses one, so only unit specs cover them (made-up recipes under the `iron-gear-wheel` label). Never run in game.
8. **Fluids** are handled for a step with two or more inputs (see 5ag, 5ah); `read_recipe` keeps them apart from the items, and a step that takes one anywhere else is refused.

## Unverified in the energy source iteration

1. **What `get_item_filtered` returns.** The code reads the NAMES of the returned items as the table's keys (`for name in pairs(...)`), assuming the usual `dict[string -> LuaItemPrototype]` of the `*_filtered` functions. The owner has not confirmed the return type. If it were a plain list, the keys would be numbers, the configured fuel would never be found, and every furnace would be refused with `error-fuel-mismatch` (a visible failure, not a wrong blueprint).
2. **An empty list of filters.** Not known what the game returns, so the code never calls it with no categories (a fake that returns every item stands in for the worst case).
3. **Heat and fluid machines** are refused, not handled. Other energy sources (`heat_energy_source_prototype`, `fluid_energy_source_prototype`, void) are only assumed to be absent when the two handled ones are absent.
4. **Not run in game.** Run it by generating 50 iron plates a minute: it should build as before. A furnace is refused only when its `burner_prototype` cannot burn the configured coal.

## Unverified in the chain iteration

1. **The numbers in game.** Generating 100 iron gear wheels a minute should say 11 x stone furnace making 206.25 iron plates a minute, which feed 2 x assembling machine 1 making 100.8 iron gear wheels a minute; 225 should give 24 furnaces and 5 assemblers (NOT yet seen in game: whether all 5 assemblers and the bottom furnaces get their plates), 226 should be refused with a maximum of 225. The recipe numbers (plate 3.2 s, gear 2 plates in 0.5 s) and speeds are read at runtime, the ones here are from memory of the base game.
2. **Inserters pick from either lane.** The assemblers' input inserters take plates from the lane the furnaces' output inserters fill (the far lane) and the other lane stays empty. Already listed as unverified for the gear wheel (iteration 3); now it also matters for the middle belt.
3. **The plate belt runs north (up the page) when the furnaces reach further down.** CONFIRMED BY THE OWNER IN GAME 2026-11-06 (22:27): the belts feed the inserters correctly between chain steps. Not yet checked at the largest sizes. At 100 gears a minute all 11 furnaces should feed the 2 assemblers: the lower assembler has the first pick, the upper one gets the rest and the plates of the two top furnaces. The belt model in "Belt flow" says 100%, but it does not model the timing of an inserter picking from a moving belt, nor whether the lowest furnaces stay blocked while the higher ones can keep the belt full. Check that both assemblers run at full speed after a few minutes, and that the furnaces at the bottom are working (not stuck with full output).
4. **The wire between columns.** One wire joins the first output pole of a column to the first input pole of the next (two columns apart, at most two rows apart, so under 3 tiles). The validator accepts it at its made-up reach of 7.5; the layout does not read the pole's real reach from the game (see item 4 of iteration 2).
5. **`get_recipe_filtered` at runtime.** Verified in the 2.1.24 type library (not in game): it returns a `LuaCustomTable<string, LuaRecipePrototype>` indexed by recipe name; `RecipePrototypeFilter` `has-product-item` takes `elem_filters`, a list of item filters (here `{filter = "name", name = item}`); `LuaRecipePrototype.categories` is a list of strings; an ingredient's `type` is `"item"` or `"fluid"`. Not verified: that the filter also finds recipes whose product is a random or ranged amount, and which recipes other mods (Space Age) add in a category the config names; a second recipe for the same item in `smelting` or `crafting` is refused as ambiguous, with a message that names the item.
6. **Raw means "no recipe the mod can build".** An ingredient made only in a category the config does not name (a chemical plant, say) is treated as a raw item the player supplies, with no warning, so a recipe could ask for plastic bars on the raw belt. That is intended for now (the table of products is small), but it is a place a wrong blueprint could come from once more items are added.
7. **Message format.** `generated` now takes a nested LocalisedString as its first parameter (`{"", step, step}`); Factorio's `__1__` substitution of a nested table is standard but not run in game.
8. **Copper cable (added 2026-11-06 22:27, owner request; not run in game).** One entry in `config.products`; nothing else changed. A chain whose last step makes more than it eats: 1 plate to 2 cables in 0.5 s, so an assembler (speed 0.5) is held by its output inserters to 100.8 cables a minute from 50.4 plates (1 input inserter, 2 output inserters), and the last column's output belt winds. 100 a minute should say 3 x stone furnace and 1 x assembling machine 1; 900 (24 furnaces, 9 assemblers) is allowed, 901 refused with 900. First time the winding output belt is used inside a chain, so the winding belt's own unverified items (the two-lane rule that the first inserter takes all it can, and that the second inserter's side belt side-loads the inner lane) matter here, and 900 depends on them.
9. **Maximum rate line in the window (added 2026-11-06 22:39, owner request; not run in game).** `control.lua` adds a label (`blueprint-generation-max-rate`) right under the "Rate (items per minute)" label, and fills it when the window opens and on `on_gui_elem_changed` of the item button. The text comes from `generator.max_rate_message(item)`: the number `plan_chain` names for "rate-too-high" (`planner.max_rate`), or the refusal message when the item cannot be made, or `max-rate-no-item` when the picker is cleared. `control.lua` has no specs (nothing in it can run outside the game), so the event handler and the label placement are untested. Check: opening the window shows "Max: 450" for iron plate (shortened from "Most one blueprint can make: 450 per minute" at the owner's request, 22:44: the label above already says per minute); picking iron gear wheel changes it to 225; clearing the picker shows the hint.
10. **Demand-sized earlier steps (2026-11-06 22:49, owner request; not run in game).** 1 iron gear wheel a minute should say 1 x stone furnace and 1 x assembling machine 1, the furnace making 18.75 plates and the assembler 9.375 gears (it can only get 18.75 plates). Nothing else about the layout changed. Note that the message now shows the last step making LESS than one machine can when the stage before is small; a rate that is not a multiple of a furnace's plates is rounded up in furnaces, so the real output is at least the rate asked.
11. **Inserters follow the share of work (2026-11-06 23:09, owner idea; not run in game).** A stage with ONE machine used for less than all of its speed (`load` under 1) gets only the inserters its share needs (`rates_for` in the planner: input and output separately, `ceil(load x full flow / inserter speed)`, never more than the usual count); with two or more machines the first ones run flat out and keep every inserter (the owner's picture: all machines but the last at 100%, the last partly; the belt does this by itself, since an inserter takes what reaches it first, so nothing in the planner assigns work to machines). The last machine of a larger column keeps the full inserter count too, since the columns are laid out with identical machines. The plan shows what the trimmed machine really makes. 1 cable a minute should give 1 furnace and 1 assembler with one input and one output inserter and a PLAIN output belt (no winding); 100 gears a minute is unchanged. Check in game that the single assembler at low rates works with one inserter each side.

## Unverified in the recipe tree iteration

1. **The join.** The product belt of the lower block turns east into the side of the upper block's product belt (a curve), which has a belt behind it and so stays straight and side-loads onto its near lane. The rear-plus-side case is the one the winding output belt already relies on (the owner's report of Factorio's belt rules, 2026-11-06). The wiki pages I could read (Belt_transport_system, Transport_belts, 2026-11-07) do not cover side-loading or curves, so nothing here is checked against a source. The curve keeping each lane's identity is an assumption of the tracer and not needed by the layout.
2. **The final column's inserters take both items from one belt.** Wiki (Secondary, https://wiki.factorio.com/Inserters, read 2026-11-07): from a belt perpendicular to it an inserter takes from the nearest lane first and from the far lane when the nearest is empty. The inserters are east of the belt, so cables on the east lane are the near ones.
3. **The lanes themselves.** Same page: "Inserters place the item on the furthest lane." The owner verified in game (2026-11-07) the three rules for where an inserter puts an item: far lane across a belt, inside lane on a curve, and on a belt in line with the inserter (running toward or away from it) the belt's right-hand lane. The tracer models them; an inserter dropping onto a curve is no longer reported as a problem. The in-line rule is not used by any layout yet; it will matter with underground belts and splitters.
4. **Raw belts fed from the west.** The first tile of a belt of raw items has nothing behind it; a belt that the player brings from the west turns it into a curve, which keeps the ore and the fuel on the lanes the player chose. Not run.
5. **The maximum.** 150 circuits a minute needs 6 circuit assemblers, 5 cable assemblers and 20 furnaces; whether every circuit assembler gets its share when the cable lane is full (the first inserters have the first pick) is not known.
6. **The line of poles** beside each block and the wires between blocks: the validator accepts them (reach 7.5, supply 2.5, the numbers are not read from the game).
7. **Two furnace columns for the same ore** (an offshore pump's pipes and gears) each take a belt of their own. Not built as a product yet.

## Unverified in the woven-belts iteration (check on the first in-game run, with the inserter first)

- That a splitter in the trunk of belt b (or c) sends half of the belt into a tap that ends in a one-tile stub pointing east into the inner column, that an inserter takes from that stub, and that both lanes keep what they carry (the tracer's rules for a splitter and a curve, which only the game can confirm).
- That the rest of the belt goes on when a stub is full, so the machines further down still get their share (the splitter sends everything one way when the other is blocked): the supply is divided down the column by the splitters, the first machines getting the first pick.
- That an underground belt goes under a piece of another underground belt that crosses it at a right angle (the tap of belt c under belt b, the trunk of belt c under its own tap), and under the stubs and taps of the other belts; the tracer assumes it does.
- That an inserter takes from the tile of an underground belt's entrance or exit (the rows of belt a), and that belt a comes up in an exit right before the entrance of the next hop, in two tiles that follow each other, and passes the items on.
- That the poles in the taps column power every inserter, machine and wire of the column, with the medium pole for three belts (the validator checks the numbers it is given, which the game has not confirmed for the medium pole's 3.5 supply area and 9 wire).
- That the full input side (three inserters on a 3 x 3 machine) feeds the machine at the rate the planner counts, in the order of the pattern, with two machines showing the same belt where they meet.
- That a blueprint with undergrounds and splitters can be placed before the research is done (ghosts are).
- That a force that cannot weave yet (no splitter or underground belt) gets the long-handed blueprints of 5f, which are the same blueprints byte for byte as before the woven belts and as unseen in game as they were, and that a step of five or six ingredients (the oil refinery, 5am) is refused for it with a message that names what to research.

## Unverified in the row layout iteration (check on the first in-game run)

- **The lane gadget.** A belt comes up into the side of a straight east-flowing belt from the south (the stub behind it keeps it straight), which puts everything on the south lane; the turn east to north into belt a keeps it as the east lane. The tracer models it with the rules the owner verified for the west side-load; nobody has seen the south version run. If it fails, the head of a belt that has two products would share lanes: items could block each other.
- **Belt a and belt b run north**, with the products arriving at their south ends and the final column's inserters picking as they pass, and the end of belt a under a free row (not pointing into a belt of raw items).
- **A raw item that goes with a made one** (wood): its belt comes down a column of its own and goes through the gadget like any head.
- **The width grows by one column** when the root's output belt starts to wind (the transport belt and the small electric pole from 60 a minute).
- That a small pole joins each column to the nearest one in reach: the validator accepts the wires (reach 7.5, supply 2.5, the numbers are not read from the game).

## Unverified in the one-belt-per-material iteration (check on the first in-game run)

- The two lanes of the output belt count together (see 5y): that an inserter whose lane is full waits and the machine's other inserter, on the other lane, takes the rest, so that two output inserters on every machine of a winding belt carry two lanes (the earlier rule counted one lane, `lane / first inserter's speed`).
- Poles of a 2 x 2 column on the output side alone (see 5ac): that a medium pole in the free tile beside the output inserters powers the input inserters three tiles away, the furnace and the output inserters, in every row of a column of furnaces with one input and one output inserter each (the validator's supply area of 3.5).
- Steel furnace (see 5aa): that its recipe is named like it, that the game gives its crafting speed (2), its 90 kW energy use and its burner (the coal for the fuel belts), and that it is 2 x 2 with a furnace's input and output sides, so that every furnace layout (the wide columns, the weave of the steel furnaces' fuel) fits it as it fits the stone furnace.
- Assembling machine 2 (see 5z): that its recipe is named like it, that the game gives its crafting speed (0.75) through `get_crafting_speed()`, and that it is the same 3 x 3 size with the same sides for inserters.
- Fast belts (see 5x): that the fast transport belt's `belt_speed` gives the lane of 900 a minute (twice the basic belt's), that the three recipes are unlocked together and named like their buildings, and that the fast underground belt's `max_underground_distance` is 7.
- A splitter keeps the lanes of its inputs and balances each lane on its own (a full coal lane must not stop the ore).
- A belt fed from both sides with nothing behind it puts one item on each lane (the mixer).
- A belt tile fed from the side by a splitter output bends and keeps both lanes (the taps and peels).
- An underground belt keeps both lanes: an entrance right after a plain belt, an exit right before the next entrance, and a hop under a splitter output all work.
- `max_underground_distance` is the distance from entrance to exit (5 for the basic belt), so a hop under a bus needs 3.
- Bridge poles use the wire distance the game gives for the pole less half a tile (7 for the small pole, 8.5 for the medium one); the numbers of the validator in the specs (2.5 and 7.5, 3.5 and 9) are the base game's, not read from it.
- The medium electric pole (see 5t): that `get_max_wire_distance()` and `get_supply_area_distance()` give 9 and 3.5 for it, that it powers the tiles up to 3 away (a tile is powered when the 7 x 7 area covers part of it), and that its recipe is named like it (as for the lamp and the fast inserter).
- The lane gadget of the row layout is still unseen in game.
- The paired winding belt: an inserter dropping on a curve tile fills the inside lane, a stub that side-loads fills the near lane, and the belt weaves between two columns with curves that keep its lanes, so the machines alternate lanes (the tracer's rules, which only the game can confirm).
- Steel: coal side-loaded onto the near lane of the belt of plates from a tile with a stub behind it, the plates on the far lane (dropped by the iron furnaces' inserters), the steel furnaces' inserters taking both items, and the belt running south so that the plates of the lowest iron furnaces still reach the steel furnaces of their own rows.
- Furnaces built wide (see 5u): that an inserter takes from the tile of an underground entrance or exit, and that an entrance right under an exit passes items on and does not feed the tile after it (the weave of the input belts); that the ore on both lanes of belt b and the ore and coal of belt a reach every furnace; that the winding belt with one output inserter per furnace puts the plates on both lanes, also when it runs north (the south belt reflected); that the next column takes the plates from the outer column of that belt, a gear assembler with its one ingredient on both lanes; that a medium pole in the free tile of the output side powers the input inserters three tiles away (the validator's supply area of 3.5). Steel furnaces built wide (see 5v): that the winding belt's outer column, turned east into the column of the fuel for one row and back, carries on with both lanes of plates, and that a steel furnace takes the coal and the plates from the two tiles in front of its inserters. The steel furnaces start one furnace lower than the iron furnaces (owner, 2026-11-13, after seeing that the lowest iron furnace's plates passed every steel inserter): with the plates dropped in the last row only the tiles under it can take them.

## Unverified in the fluid iteration (check on the first in-game run, with concrete)

- That an assembling machine 2 facing west has its input fluid connection in the middle of its west side (the generator reads only that the machine has a fluid box that takes a fluid in; the owner's blueprint has the machines so), and that its output fluid box, on the east side then, does no harm where an output inserter stands.
- That `direction` of an underground pipe in a blueprint is the side of its opening above ground (east beside the machine, west next to the trunk of pipes), as in the owner's blueprint, and that the two ends, 2 or 3 tiles apart (the game allows up to 10), join under the belts and the underground belts of the weave.
- That an underground pipe goes up under belts of raw items and trunks, out in the row above the blueprint, opening north there, as the underground pipe beside a machine does (its `direction` is the side of its opening above ground; see the first item), and that its two ends, up to 9 tiles apart, join.
- That a display panel placed from `set_blueprint_entities` shows the item icon (`icon` and `always_show`) of the belt it stands beside, and needs no power (the prototype has no energy source).
- That the column of hazard concrete machines takes the concrete from the belt between it and the column of the concrete (the lanes of a belt that the inserters of a column that takes a fluid drop onto, and that the next column's inserters take both lanes from), as a column after another in a chain does (the tracer's rules, as for the chains of 5b).
- That the pump takes water from the player's pipe at its west end and moves it east through the pipes (a pump faces the way it moves fluid), that 320 tiles of pipe are what one pump serves, and that the pole beside it powers it. That the trunk of pipes joins only the underground pipes and the pipe to the pump: the belt of the column before it runs beside it, and the poles of the tunnel column are next to it.
- That an inserter takes from the tile of an underground belt (the entrance and the exit of belt a stand beside the inserters of the pipe weave, as in 5u) and from the plain tile, turned east, where belt a ends.
- That belt b's detour in the inner column (a tile that turns east in the trunk, one in the inner column that runs on, one that turns west) keeps both lanes: the tracer's rule for curves, which only the game confirms.
- That the pipe carries what the machines take (450 concrete a minute is 4,500 water a minute) and that nothing checks how much water arrives.
- The recipe of concrete (5 bricks, 1 iron ore, 100 water, 10 s, 10 concrete) and the category `crafting-with-fluid` are what the sweeps read from the game's data, not read in game.

## Unverified in the inserter capacity bonus iteration (check on the first in-game run, with a force that has researched it)

- That the runtime prototypes of the plain, the long-handed and the fast inserter give `inserter_stack_size_bonus` and `uses_inserter_stack_size_bonus` (the names are those of the 2.1.24 documentation), and the force `inserter_stack_size_bonus`: the generator stops with a message that names the inserter, or the force, when one is missing.
- That the hand of an inserter holds 1 + the bonus of the prototype + the bonus of the force, in whole items (a hand of two for a force that has researched the first level), for every one of the three inserters.
- That an inserter with a hand of two moves what the planner counts: it holds still for one item after the first, as long as a full lane takes to carry an item past a point (8 ticks on a basic belt, 4 on a fast one), at the belt it takes from and at the belt it drops onto, so a plain inserter moves 90.6 items a minute on basic belts (95.5 on fast ones), a long-handed one 124.1 (133.3) and a fast one 218.2 (248.3). The machines may run slower than planned where a lane is less than full or where other inserters' items hold an inserter up (both left out of the count).
- That a machine fed by the fewer inserters still runs at full speed, and that a blueprint with one plain inserter on a side where it had two (or a fast one) is powered and moves what the planner says.

## Unverified in the fluid product iteration (check on the first in-game run, with petroleum gas)

- That the game gives the oil refinery's fluid boxes as `fluidbox_prototypes` with `pipe_connections`, each an ordinary connection (`connection_type` "normal") with a `direction` and `positions`, of which `positions[1]` is, for the machine facing north, the position from the centre of the tile OF THE MACHINE the connection is on, at its edge (floor(2.5 + x) across and floor(2.5 + y) down for a machine of 5 x 5), and that the pipe goes on the tile beyond it in the `direction`. The 2.1.24 documentation gives this for the data stage (the example of the assembling machine 2: `position = {0, -1}`, `direction = north`) and says "the 4 cardinal direction connection points" of `positions` at runtime, and that a built connection's `position` is "within the entity"; that the runtime `positions` are those same tiles, the one for north first, is assumed. The first in-game run (owner, 2026-11-20) refused petroleum gas because the position had been taken as the tile of the pipe outside the machine; the generator now stops with an error that names the tiles when a connection is not from a tile at the edge of the machine to one outside it.
- That an oil refinery in a blueprint with no `direction` faces north, with the connections of what it takes under it and those of what it gives above it (the generator refuses a machine whose connections are not in two such rows, but not one that faces the other way: it follows what the game says for north).
- That a row of pipes past every connection of every refinery works whichever connections basic oil processing uses, which is what the layout assumes: that the game connects a pipe only to the connections the recipe uses (it shows only those), so that the crude oil pipe does not reach into an unused input and the petroleum gas pipe does not join an unused output.
- That the refinery, set to the recipe by the `recipe` of its blueprint entity, is powered by the pole two tiles from its edge (beyond the crude oil pipe), and that one pole under the middle column of each refinery, wired to the next, is enough.
- That a run of pipes carries all the fluid the machines on it need, and breaks only when it spreads outside 320 x 320 tiles (`config.fluid_pipeline_tiles`), as the wiki (Fluid system) says; a row has no more machines than stand in 320 tiles. The wiki is the only source: the game's own documentation is not in the repo. (An earlier version assumed a flow of 600 units a second for a run of pipes; the wiki has no such limit.)
- The recipe `basic-oil-processing` (category `oil-processing`) and its numbers are not read from the game data by the specs, which use made-up numbers; the recipe in the game is what the first run shows. That its product is a fluid (`type` "fluid" of the first of `products`) is what makes the generator lay it out as a row of machines. The picker of recipes is item 7 of the list at the top.
- That a refinery facing east (`direction` east, as the row is turned) has its crude oil connections on its west side and its other connections on its east side, as turning the north-facing ones a quarter clockwise gives, and that a display panel takes `icon = {type = "fluid", name = ...}`.

## Unverified in the solid fuel iteration (check on the first in-game run, with solid fuel)

- That the chemical plant's fluid boxes are, as it faces north, two that take a fluid at its top edge (in the columns 0 and 2 of a machine of 3 x 3) and two that give one at its bottom edge, which is what the specs' stand-in has (recalled, not read: the repo's documentation has no example of a chemical plant). The generator reads the real ones and refuses a machine whose connections are not in two rows on opposite sides (`error-fluid-row-pipes`), so another arrangement shows as that message.
- The recipe `solid-fuel-from-petroleum-gas` (20 petroleum gas, 2 s, 1 solid fuel, category `chemistry`) is made up in the specs as well. A `fluidbox_index` on its ingredient is not looked at: the pipe runs past both the connections that take a fluid.
- That a chemical plant with `direction` west has the connections that take a fluid on its west side, as turning the north-facing ones a quarter counterclockwise gives (the same assumption as for the refinery facing east, item 1 above), that the connections it does not use (its second input and its two outputs) connect to nothing (the wiki's history of the pipe says "unused pipe connections are passive and do not connect to pipes", since 0.10.0, which agrees; it is not in the current text), and that the pole and the inserter beside the unused ones are not in the way of anything.
- That an inserter with `direction` west beside a plant facing west picks up from the plant and drops on the belt east of it, as in the columns of the other recipes, and that the belt running south from the first plant takes the fuel from the inserters.
- That the pipe that takes the gas out of the refineries is the pipe that brings it to the plants, and that nothing about it limits the number of plants other than the refineries' gas and the 320 tiles.

## Unverified in the sulfur iteration (check on the first in-game run, with sulfur)

- That a chemical plant takes its two fluids in its two input boxes in the order of the recipe's fluids, unless the recipe gives `fluidbox_index` (1-based, among the input boxes: the prototype documentation says so for `fluidbox_index`; what the game does without it is not in the repo), and that a recipe listing water first has water in the first box. A wrong guess puts the water in the gas box, which the game shows as plants that do not work: the blueprint is mirrored the wrong way round.
- That `mirror = true` on a blueprint entity flips a chemical plant across the way it faces, so that a plant facing west has its two input connections swapped (top and bottom). The layout of the owner's hand-built blueprint for four plants (a string with plants of `mirror` alternating, every other plant, and two columns of pipes beside them) is what this rests on: the specs compare the pipes beside the plants and the mirrors, plant for plant, with it, and the validator's reading of `mirror` is the same one.
- That an underground pipe whose `direction` is north has its open end on the north side and goes under the tiles to the south (and the reverse for south), as the hand-built blueprint has it. The validator reads it this way too.
- That the display panel for the water, in the column between the water's entry pipe (the top pipe of the column beside the plants) and the pipe of the refineries, does not connect to or block a pipe, and that the player can bring the water to the open north side of that top pipe.
- That the connections of the chemical plant are the two at the top row and the bottom row of its west side as it faces west (the stand-in of the specs has it so; the real data is not in the repo), and that the recipe of sulfur is 30 water and 30 petroleum gas for 2 sulfur in 1 second (recalled, not read), category `chemistry`.

## Unverified in the entries iteration (5au)

- That a pipe whose end is open to the west at the west edge, in a row above the blueprint, is where a player joins a pipe, as the open end of the water inlet of the concrete columns is, and that the pipes up and along join no other pipe: the rows are three apart, so none touches another, and the validator checks that the two networks stay apart.
- That the display panel above each entry (the labels of the belts that come in) is where a player looks for it, and does not touch a pipe.

## Unverified in the plastic bar iteration (5av)

- The recipe `plastic-bar` (1 coal and 20 petroleum gas for 2 plastic bars in 1 s, category `chemistry`): recalled, not read from the game; the specs make it up. It takes its one fluid in the plant's input box that the recipe gives (the pipe runs past both boxes, so which does not matter).
- That an underground pipe whose end opens east at the tile beside a plant's pipe connection, and whose other end opens west two tiles away beside the gas pipe, joins the plant's connection to that pipe under the belt of coal and the inserter column, as the concrete columns' underground pipes do (the pair is checked by the validator, not by the game), and that the inserter between the two ends at the row without a connection takes the coal from the belt into the plant.
- That the plant's input inserter keeps up with what the plant takes: its swings are counted as `planner.inserter_items_per_minute` for the plain inserter (a plastic bar needs half a coal), which holds the plant down when it moves less than the plant would take.
- That coal on the belt that comes in rides both lanes and the inserters take it from either (the belt of the item carries twice a lane), as the belts of raw items do.

## Unverified in the sulfuric acid iteration (5ax)

- The recipe `sulfuric-acid` (5 sulfur, 1 iron plate and 100 water for 50 acid in 1 s, category `chemistry`, a fluid product): recalled, not read from the game; the specs make it up. The recipes it is made of are those of the sulfur (above) and of the iron plate (the in-game tests read the real ones).
- That a chemical plant that faces west (`direction` west, as the plants of the sulfur and of the plastic face, whose west side the owner's hand-built sulfur confirms) has the connections that give a fluid on its east side, as turning the north-facing ones gives, and that the one input box the recipe uses is one of the two (the pipes, with an underground pipe at each, run past both, and the one pipe of the acid runs past both of the boxes that give), so that the box the water goes in and the one the acid comes out of do not matter.
- That an underground pipe whose end opens east beside the plant, and whose other end opens west two tiles away (the trunk of the water beside it), under the belt b, joins the plant to the trunk (the same as under the belt of coal of the plastic plants). The validator checks the pairs, not the game.
- That the two belts of the join put the two items on the two lanes of the belt b as the rules of the belt tracer (checked in game by the owner on 2026-11-07, see its head) have it: the belt of the plates goes through the lane gadget of `rows.lua` (not yet seen running in game either, see the README) and rides the south lane of the arc, the belt of the sulfur ends pointing into the side of the arc from above, with the plates' belt behind that tile, and rides the north lane, and the arc turning north into the belt b makes them the east lane and the west lane. The belt tracer finds nothing wrong with the lanes of the blueprint (one item on each lane, every inserter of the plants sees both) for both designs of the belts at rates up to the most.
- That one plain inserter at the row of a plant without a connection brings the 6 items of a craft at what `planner.inserter_ticks_for` counts (a turn for each hand of items of one kind, the wait for each item after the first of a hand), which holds the plant at 8.4 crafts a minute (420 acid) with a hand of one item. A fast inserter would bring more and is not used.
- That the poles east of the pipe of the acid power the plants two tiles away and those in the column of the tunnels the inserters two tiles away (the same assumption as for plastic bar and the concrete columns).
- That the block of furnaces, made apart by the layout of the belts, can be put at the west edge of the blueprint with its belts of raw items brought round (down their own columns before the block, then east into it when they come in from the west, as in the design with one belt of each material, or down to the top of the block, in the original design), and that the tile where the original design's belt of raw items starts and the end of the belt of plates, which the generator finds from the entities of the block (`product_end`, `raw_start`), are the ones the layout means.
- That the pipe of the acid, open at the south end on the east side of the blueprint, is where the player takes the acid, and that its other end, open to the north above the first plant, harms nothing.
- That the one pipe of the water that goes to both kinds of plants (along the top row, down to the pipe of the plants of the sulfur and to the trunk of the plants of the acid) is one run of pipes that the game serves from one source: the layout joins the pipes as the game joins them (the validator finds the one network), but the pipes of the whole blueprint are not counted against the 320 tiles a run of pipes may have (the planner counts only the machines, as for the other recipes with a pipe of water).

## Unverified in the explosives iteration (5ay)

- The recipe `explosives` (1 sulfur, 1 coal and 10 water for 2 explosives in 4 s, category `chemistry`, an item product): recalled, not read from the game; the specs make it up.
- That the raw coal belt, whose lanes both carry coal, goes through the lane gadget of `rows.lua` and side-loads one lane of the belt b (so a blueprint takes at most the 450 a minute of one lane), the sulfur riding the other, as the belt tracer's rules have it. The gadget has not been seen running in game.
- That a chemical plant that makes an item has its two output fluid boxes unused, with no pipe at them (the specs' validator catalog lists none), and that one plain inserter at the middle row of its east side takes the explosives out onto the belt beside it, as for solid fuel and plastic bar.
- That the plant is held down by the output inserter as `planner.inserter_ticks_for` counts it (2 swings for the 2 explosives of a craft), and that the blueprint's limit is the 450 a minute of the output lane.

## Unverified in the winding output belt of plants (5az)

- That the output side of the assembling machines works for the chemical plants that make an item: the inserters of the first plant of a pair in its top rows and of the second in its bottom rows, the poles beside them (a pole reaching the inserters two tiles away), and the belt winding in the two columns east of them, starting in a tile above the first plant's first row. It is drawn by `scripts/output_side.lua`, the code the assembling machines use, and is only checked by the specs, the validator and the belt tracer.
- That the plants with one inserter each, in twos (an even plant's inserter in its first row, an odd plant's in its last, the pole at the other end), fill the lanes in turn on the winding belt, as the paired machines of the copper cable column do (only the specs and the belt tracer say so).
- That a chemical plant of crafting speed 1 gets two inserters of its own for the 120 sulfur or plastic bars a minute it makes, which is more than two plain inserters move (100.8).

## Unverified in the input side of machines that take a fluid (5ba)

- That the west side of the chemical plants that take an item, drawn by `scripts/input_side.lua` since 5ba, works in game: with the small pole it is the blueprint of before (a differential run of the builders), which the game has not seen either; with the medium pole the poles beside the belt are fewer (one pole powers the inserters of two plants, as for the assembling machine that takes concrete's water), which the validator checks and the game has not shown.
- That the fluid connection of the assembling machine 2 is in the middle of the side it faces, as the layout assumes. The row is data of `input_side`, so reading it from the machine's fluid boxes is the next step.
- That poles that only bridge the wire (for a plant wider than 3 x 3, of which the game has none) stand in free tiles that the wire reaches, which only the validator has seen.

## Unverified in the battery iteration (5bb)

- The recipe `battery` (1 iron plate, 1 copper plate and 20 sulfuric acid for 1 battery in 4 s, category `chemistry`): recalled, not read from the game; the specs make it up.
- That the two plate belts on the belt b of the plants of the battery (the iron plates on the lane of the arc, the copper plates side-loaded onto the other) do not starve a lane when the plates come at the rates the plan counts: the belt tracer follows the lanes in the specs, not in game.
- That the pipe of the acid, which runs along the first row into the trunk of the plants of the battery between two poles, has the pressure it needs over its length (the planner caps the plants by the length a run of pipes may have, as for the other chains).
- That the 6 belts of the design with one belt of each material (the ore and the fuel of three columns of furnaces) are the right number for the player: two columns of iron furnaces are drawn, the battery's and the acid's, by the owner's choice.

## Unverified in the shared band of the chains (5bc)

- That the band's belts keep their lanes over the longer runs the chains have (a trunk of ore and coal that passes over two or three furnace blocks before its last leaf): the tracer follows lanes, splitters and undergrounds in the specs, not in game (the same as the band of any recipe, see "Unverified in game" in inputs-plan.md).
- That a pipe that goes down through the band under belts with underground pipes comes out where the specs draw it: no recipe has one yet (the pipes of the chains start east of the last furnace block, so no trunk reaches over them), `spec/corner_entries_spec.lua` draws them.
- That the blocks put 3 rows or more lower than before, to hang under the band, still reach everything by the belts: the poles of the blocks are wired by the same `poles.join`, with bridge poles where a wire does not reach, as before.

## Unverified in the plants columns and the made fluids of the last step (5bd)

- The recipes themselves: the specs make up advanced circuit, rocket, accumulator, the flasks and the barrels (the real fill recipes, read from a dump of the data of Factorio 2.0.65 that is kept on the owner's machine and not in the repo, are 50 units of the fluid and a barrel in 0.2 s, category `crafting-with-fluid`, which the stand-ins have).- That the belt of product of a block made apart, a winding belt of plastic bar, explosives or battery that runs down to the arc and into the belt of the column that eats it, loads the lanes the planner counts: the specs check the validator on every blueprint at 1, a middle rate and the most, and the belt tracer on the stand-in block of `spec/layout/rows_plants_spec.lua`, not on the real blocks.
- That two pipes side by side that join (the pipe of a block that makes a fluid and the trunk of the column that takes it) do not also join a pipe they should not: the validator checks that the networks are the ones the machines name (`spec/support/oil_game.lua`), not what the game does when a link pipe stands beside a pole.
- That the underground pipes of the entries of a block made apart (crude oil, water) come out where the specs draw them, under belts of raw items and trunks, which no recipe had before the plants columns.
- That a block that makes more than the recipe takes (a whole block of plastic for a few advanced circuits) is what the player wants: the raw items the message lists are those of the whole block, as for the recipes made on their own, and the machines wait when their product has nowhere to go.
- That the fluid pipes of the refineries and plants, which a block made apart carries in a column among the others, do not exceed the length a pipeline may have when the blueprint has several of them: the planner counts the length of each block's run, not the pipes of the whole blueprint.

## Unverified in the pumps at the pipe entries (5be)

- That the pole above each pump of an entry is powered by the network the wires and bridge poles make, and that the pump, which stands west of the blueprint, takes the pipe the player brings to its free west side.
- That a pump at the entry of a fluid that comes in by a pipe the player already pumps is not in the way.

## Unverified in sizing every part for the rate asked (5bf)

- That a blueprint with only as many refineries and plants as the rate takes keeps its machines fed in game, now that the groups before a step have less to spare: the planner counts whole machines at full speed and the inserters as before.
- That the rate the message and the description name is reached: it is what the group with the least to spare allows.

## Unverified in the bulk inserters (5bg)

- That a bulk inserter's hand holds one item, the bonus built into its prototype and `LuaForce.bulk_inserter_capacity_bonus`, and not the inserter capacity bonus of the other inserters.
- That a bulk inserter moves what the formula of the capacity bonus gives for its hand (a hand of twelve: 382.3 a minute on basic belts). The formula waits for each item after the first, and a big hand is where an error in it would show; a lane that is not full makes the wait longer, which is not counted.
- That a machine with one bulk output inserter winding the belt in pairs fills both lanes as one with a fast inserter does.

## Unverified in the modules (5bh)

- That the game takes the module requests of a blueprint entity as written (`items`: one entry a module name with `in_inventory` positions in `defines.inventory.crafter_modules`, the `stack` counted from 0): robots put them in the machines, and a blueprint built by hand takes them from the player's inventory.
- That `allowed_effects` of a machine and of a recipe lists the effects it takes (read as: none without the list; the speed module's loss of quality does not need quality allowed) and that `allowed_module_categories` leaves every category in without the list.
- That `LuaItemPrototype.module_effects` gives the effects of a normal module as plain numbers, and `module_inventory_size` the slots of a normal machine.
- That a machine with productivity modules makes its recipe's amount times one plus the bonus on average, at its speed times one plus the speed effects (never below a fifth), and that the steps before it need as much less.
- That a lone machine with fewer speed modules than slots keeps up with the rate, and that the inserters chosen for a machine's speed with modules keep up with it (productivity gives its extra products in bursts).

## Unverified in the full lanes of the paired winding belt (5bi)

- That a machine whose lane of the winding belt is full only waits, without holding up the machines of the other lane, so that a belt with as many machines on each lane as fill it carries two full lanes.
- That the machines behind a waiting one on the input belt get what it does not take.

## Unverified in the chemical science pack (5bj)

- The blueprint in game: two blocks made in plants among the columns, two networks of petroleum gas fed by one pipe of crude oil, and the belts of coal of both.
- That the underground pipe that takes the crude oil under the row of the water carries it, with the two fluids apart.
- That the game's recipe takes what the data dump says (2 engine units, 3 advanced circuits and 1 sulfur for 2 packs, 24 s); the mod reads the game's recipe, so a difference changes the amounts and the most, not the layout checked.

## Unverified in made fluids below the last step (5bk)

- The blueprint in game of a recipe whose ingredient takes sulfuric acid (a speed module 2): the acid's machines beside the column of the processing units, in the middle of the blueprint, and several such blocks in one blueprint, each fluid brought in once.
- That the processing unit's recipe is of a category the mod has a machine for (`crafting-with-fluid` in the base game; the data dump is Space Age's, which names it otherwise).
- The original design with free rows after every 8 belts of raw items, and a water pipe that goes under several runs of belts in turn.

## Unverified in the twenty-five recipes (5bm)

- Every one of them in game.
- That the game's recipes take what the data dump says (Space Age 2.0.65, whose categories the checks named as the base game's): a recipe with other amounts changes the most and the amounts, one with another category the machine, or a refusal for want of one.

## Unverified in the picker of the product (5bn)

- That the second picker appears under the recipe for advanced oil processing, offers its three fluids only, starts on petroleum gas and goes away for another recipe; that the line under the rate field follows it. The stand-ins of the window follow the runtime API's notes (`add`, `clear`, `elem_filters`, `elem_value`, `visible`).

## Unverified in the limit of the pumps (5bo)

- That `LuaEntityPrototype.get_pumping_speed()` gives the pump's flow a tick (the data's `pumping_speed` of 20, 1,200 a second).
- That a pump of normal quality feeding a row of 60 refineries keeps them all working.

## Unverified in the petroleum gas of advanced oil processing (5bp)

- That the five fluids stay apart and every machine gets what it takes. The specs check the layout against the owner's blueprint and the rules of underground pipes as understood: an end joins only the tile it opens to and its partner along its own line (ends crossing the line between them do not break the pair), and an end with no partner joins nothing else.
- That the oil refinery and the chemical plant take and give each fluid at the connections the layout uses, in the order of the recipes' fluids (the data gives no `fluidbox_index` for them), mirrored machines included.
- That the base game's `heavy-oil-cracking` and `light-oil-cracking` are in the category `chemistry` the mod makes in the chemical plant (the data dump at hand is of the expansion, which puts them in another).
- That a network of pipes some 315 tiles long, of 62 refineries with the pipes above and below them, works as one (the game's limit is 320 x 320 tiles).

## Unverified in the heavy oil of advanced oil processing (5bq)

- That the five fluids stay apart, the heavy oil going out below the two rows at the bottom, and every machine gets what it takes.
- That the plants of solid fuel take the petroleum gas from the pipe along their side (the layout feeds both their connections).
- That an inserter taking from the end of the belt, or beside it, into a storage chest moves what the planner counts for it (its rate between belts, as for the other inserters): an unloader that moves less lets the belt back up, and the blueprint then makes a little less than the message says.
- That the belt below the plants reaches every unloader with both its lanes after a winding belt, and that the storage chest is gated by the recipe of its own name (construction robotics).

## Unverified in the light oil of advanced oil processing (5br)

- That the five fluids stay apart, the light oil going out under the row of the petroleum gas by an underground pipe, and every machine gets what it takes.
- That a network of pipes some 300 tiles long, of the most refineries with productivity modules on fast belts, works as one.

## Unverified in lubricant (5bs)

- That the heavy oil reaches the plants of lubricant along the row below the rows at the bottom, passing under the solid fuel's output side and chests, without joining anything else, and that the plants take it from their west side and give the lubricant on their east side (the recipe's one fluid each way, in the first box).
- That the game's `lubricant` is in the category `chemistry` the mod makes in the chemical plant.

## Unverified in the robots and the equipment (5bz)

- That the blueprints of up to some 260 tiles across, with three or four parts that have petroleum gas of their own, paste and build, and that every fluid reaches its machines.
- That the game's recipes of the robots, the exoskeleton and power armor are in the categories the mod makes in an assembling machine.

## Unverified in drawing from the pipe beside (5by)

- That the underground pipes of a column take the fluid straight from the pipe of the block west of them (the barrels, rocket fuel, electric engine units and frames), where the column has no trunk of its own.

## Unverified in electric engine units and flying robot frames (5bx)

- That the lubricant blueprint beside the column of electric engine units feeds it, the arcs of the other parts passing under it, and the two petroleum gas systems of the frames stay separate.
- That the game's `electric-engine-unit` is in the category `crafting-with-fluid` and `flying-robot-frame` in `crafting`.
- That the large blueprints of the frames (about 230 by 240 tiles) paste and build as one.

## Unverified in rocket fuel (5bw)

- That the two parts work side by side: each petroleum gas on its own pipes, water and crude oil from the entries above reaching both, the solid fuel arriving by its arc under the light oil blueprint, and the light oil reaching the assemblers.
- That the game's `rocket-fuel` is in the category `crafting-with-fluid`, which the mod makes in an assembling machine 2.
- How the chest of the light oil part fills: the blueprint is expected to stop once it is full.

## Unverified in the chests (5bv)

- That the wooden, iron and steel chests take the solid fuel as the storage chest does, and that their recipes are named as the chests are in the game.

## Unverified in the barrels of the oils (5bu)

- That the oil blueprint beside the column of the barrels works as one: its fluid reaching the machines that fill them, nothing else joining that pipe, the water and crude oil coming in from the entries above, and the solid fuel reaching its chests.

## Unverified in the runoff modules (5bt)

- That the plants of solid fuel with speed modules put out their fuel as planned, on fast inserters on the basic belt and bulk inserters on the fast one, and the two lanes of the belt carry all of it at the most.
- That the network of pipes of light oil with modules on fast belts, 317 tiles long at the most, works as one. The pipe taking the light oil away needs a pump where it leaves, or the network is longer than the game allows.

## Unverified in the petroleum gas of advanced oil processing for the other recipes (5ca)

- That the plants of solid fuel, sulfur and plastic bar work standing east of the pipe the last cracking makes the petroleum gas into: the gas reaching every plant, the two columns of pipes of the sulfur and the underground pipes under the belt of the plastic's coal joining only what they should, as the layout draws them beside that pipe.
- That the pipe along the water row of the oil blueprint, which goes on east to the pipes of the water of the sulfur plants, brings them water as the oil blueprint's own crackings get it, and that the one entry of the water feeds the refineries, the crackings, the sulfur and the final plants of a chain together (the longer the blueprint, the longer that pipe).
- That the water and the crude oil of blueprints with several oil blueprints (the chemical science pack, the robots, the equipment) come in through one pump each for all of them: the water of four or five of them can pass what one pump moves, which holds the most the blueprint makes.
- That the final plants of a chain get their water by the pipe that goes up under the row of the entry of the crude oil to the row of the water.
- That the barrel of petroleum gas filled beside the oil blueprint draws from its east pipe as those of the oils do.

## Unverified in the electric furnace (5cb)

- That an electric furnace picks its recipe from what it is given, as the stone and the steel furnace do, so a blueprint entity of it with no `recipe` smelts ore, bricks and steel from what the inserters bring (the steel from iron plates on a belt that carries only plates), and that the prototype type of the electric furnace is `furnace`, which the generator reads to leave the recipe out and to build the column wide.
- That the electric furnace holds modules in `defines.inventory.crafter_modules`, as the assembling machine does (the game's API has no inventory of its own for furnaces), and that a request for productivity modules in both slots of every furnace is taken as the assemblers' are.
- That the electric furnace has no fluid box and its collision box is 3 x 3 (the layout reads `tile_width` and `fluidbox_prototypes`, and draws no pipes for it).
- That the output belt that winds in twos works for machines of 3 x 3 with one inserter each, as it was drawn for 2 x 2 ones: the first furnace's inserter in its top rows, the second's in its bottom rows, the second's and the third's side by side at a seam, the stub side-loading the outer lane and the belt hopping back to the outer column between seams, both south and north (the belt to the next column), the next column's inserters taking from the outer lane.
- That a plain inserter keeps up with a furnace eating 37.5 ore a minute from a belt with ore on both lanes (and a fast one with the 52.5 or the 75 of speed modules), and that the plates dropped on the lanes of the winding belt reach the next column in the order the planner assumes (a lane takes no more than it carries).
- That the productivity of the furnaces (extra plates in bursts) does not stop an output inserter or the belt.
- That the electric furnaces' power (180 kW each, as the game says: 24 of them 4.3 MW) is what the player's network provides: the blueprint's poles carry no more than the connection.

## Unverified in the second belt of stone for electric furnaces (5cc)

- That the weave of the two belts of stone works beside 3 x 3 furnaces: belt a going under for two rows of four, belt b coming into its column and back, and each furnace's two inserters (in its top two rows or its bottom two) taking one from the underground belt's entrance or exit and one from belt b's detour. It had only been drawn beside 2 x 2 furnaces before.
- That two plain inserters, one on each belt, keep a furnace eating 75 stone a minute busy (and two fast ones with modules), and that the furnaces draw about half from each belt, so that neither of the two belts of stone the player brings runs short first.
- That 48 electric furnaces make 1,800 bricks a minute on fast belts (900 on basic ones) onto the two lanes of the winding belt, and that the walls' assemblers take them from both lanes (360 walls a minute).

## Unverified in the inserters of the plants (5cd)

- That one fast inserter takes the 120 plastic bars or sulfur a minute of a plant, and the solid fuel's 60, without stalling the plant, and that a fast input inserter keeps a plastic plant supplied with coal.
- That a fast input inserter brings an acid plant its sulfur and iron plates fast enough for what the planner counts (24 crafts a minute, 1,200 acid with a hand of one), and the batteries' and explosives' plants likewise.
- That the chains at their new most (4,500 acid a minute on basic belts) run as counted with the last plant working part of the time, the others not starved by it.

## Unverified in the heavier ingredient on both lanes (5ce)

- That the output belt that winds in twos, drawn for a column whose product an arc takes on (the cable assemblers, with one output inserter each), puts the cables on both lanes of the belt, and that the arc from its end into belt a of the circuit column keeps both lanes through its curves: the head of a belt alone has no lane gadget, so the belt tracer says the cables ride both lanes at the inserters of the circuits, but no game has run it.
- That two plain inserters on belt a and one on belt b of the woven belts (`a b a | a b a`) keep a circuit assembler at 33.6 circuits a minute, taking the cables from both lanes of the belt at the tiles of belt a and the plates from the tap of belt b, and that the plates on one lane of belt b are enough (they are 33.6 a minute for a machine).
- That the column of cable assemblers keeps up with what is counted: 900 cables a minute from 18 assemblers with a plain output inserter each, 9 on each lane (453.6 a minute for a lane that carries 450), so the last ones wait a little for room on the belt.
- That the blueprints the design makes above the old most, which are larger (43 tiles wide for the circuit instead of 35, the frames 270 by 360 tiles), place and are powered as the validator says, with the poles of the new columns reaching their inserters.

## Unverified in uranium processing in centrifuges (5cf)

- That `LuaRecipePrototype.get_product_amount` gives a product made by chance as its average, 0.007 and 0.993 for the two of uranium processing, and not the amount of a craft that makes it (1 and 1). The generator asserts it, so a game where it fails stops with an error, but no game has run it. The recipe as the data dump has it (`.agents/library/data-raw.txt`, Space Age 2.0.65): the category `centrifuging`, 12 s, 10 uranium ore, productivity modules allowed; and the machine `centrifuge`, 3 x 3, speed 1, two module slots.
- The names of the fields the layout writes for what the owner's prototype shows: an inserter set to an item (`use_filters`, `filters = {{index, name, quality, comparator}}`), its circuit condition (`control_behavior = {circuit_enabled, circuit_condition = {first_signal = {name}, constant, comparator}}`), the machine that reports what it holds (`control_behavior = {read_contents, include_in_crafting}`), and the circuit wire (`{from, circuit_green, to, circuit_green}`, stored on the entity it starts from, with the connector number 2 of `defines.wire_connector_id.circuit_green`). They follow the blueprint format of Factorio 2.0 and the prototype; no blueprint of the mod has been placed in game with them.
- That a force that has not researched the circuit network can place the wired blueprint, or that the blueprint says nothing of the wires then: the generator does not check the research.
- That the plain inserter can be set to an item in game, as the data dump has it (`filter_count` 5 for every inserter, the plain one too: Space Age 2.0.65, not a game of 2.1): the blueprints set plain inserters to the items wherever one moves what a side takes, and only the unloaders of the chests are fast.
- That an inserter set to an item that takes from a machine takes only that item, and that the output inserters put the uranium-235 on one lane of the winding belt and the uranium-238 on the other all the way down: the belt tracer says so for 1 to 8 machines with the rules the owner checked in game for plain winding belts (a drop on a curve to the inside lane, a side-loaded belt to the near lane), but the lanes of the filtered pair of every machine, and the alternating seams, have only been drawn.
- That the ore belt hop works: an underground belt that enters in the first row of a machine and comes out in its last, the stub belt of the excess between them side-loading the collector belt, and the input inserter taking the ore from whichever of the entrance and the exit is in its row.
- That the inserter of the excess works as in the prototype: it takes the uranium-238 out only while the machine holds more than one (the contents the wire reads leave out what is being crafted, so the ore the machine takes in does not count), so a full lane stops no machine, and the machine keeps a craft's worth of output in it.
- That the collector belt carries the excess to the chests and the unloaders keep up with it (89 uranium-238 a minute at the most on basic belts, 179 on fast belts, one and two unloaders), and how long the chests take to fill: nothing empties them, and a full chest stops the column.
- That 18 centrifuges (900 ore a minute on both lanes of a basic belt) take their ore with one inserter each: a plain inserter moves 50.4 a minute, the machine takes 50; and with productivity modules of the third tier (speed 0.7) 25 machines take 35 ore a minute each.

## Unverified in the uranium fuel cell (5cg)

- That the belt of the column of centrifuges keeps the uranium-235 on one lane and the uranium-238 on the other through the arc from the column into belt a of the assembling machines' column, and that the machines' inserters take each from its own lane. The belt tracer says so with the rules the owner checked in game, on the lanes that the filtered pair of every centrifuge of 5cf drops to.
- That the belt, which ends at the assembling machines here, backs up on the uranium-238 lane (a cell takes 19 of it for each uranium-235, the centrifuges make 142) while the uranium-235 lane keeps moving, so that the excess inserters of the centrifuges keep them all working and the cells get their uranium-235 (6.3 a minute at the most on basic belts).
- That the chests fill with what the cells do not take, most of what the centrifuges make (about 77 uranium-238 a minute at the most on basic belts, 155 on fast ones), and that a full chest stops the column: nothing empties them.
- That the message after a blueprint is made shows its second line, what the centrifuges make of uranium-238 (a list of the two parts with a line break, `messages.with_excess`).

## Unverified in the buildings of nuclear power and the centrifuge (5ch)

- That the water of the concrete column, whose pipe goes up to the entry that the cracking's water comes in by, reaches both, through one pump, in a reactor and a centrifuge blueprint with advanced oil processing unlocked.
- That the last assembling machine of the reactor and of the centrifuge keeps up at the most: it is one machine, fed by inserters on two woven belts, which at 0.36 reactors a minute move 720 items a minute through two bulk inserters (500 of each of four items a reactor), and at 2.25 centrifuges about 790 through three.
- That the five buildings are made at the rates the message says, the most above all: 0.36 reactors and 2.25 centrifuges a minute on fast belts.

## Unverified in the utility science pack (5ci)

- That a pipeline stops flowing only when it spans more than 320 tiles, and that a pump ends it, so that the runs on either side are counted apart: a run of exactly 320 tiles has to flow (the longest the pumps leave).
- That the pumps along the water and crude oil rows, one after another with the pump the fluid comes in by, move all the blueprint takes (at the most on fast belts, 14,830 water and 7,412 crude oil a minute without modules), and that the pole above each powers it.
- That utility science packs are made at the rates the message says (45 a minute on fast belts), from a blueprint about 500 tiles across with two chains of sulfuric acid, one for the processing units and one for the batteries.
- That the solid fuel left of the lubricant (about 38 a minute at 45 packs a minute) fills the chests, and the blueprint then stops until something takes it.

## Unverified in the heaviest of three ingredients on both lanes (5cj)

- That a column with three woven inserters, two on belt a (the heaviest ingredient on both lanes) and one on belt b (the two others, a lane each), takes both of the others: the one inserter has to pick up whichever the machine is short of.
- That the columns that make the heaviest ingredient, their output belts winding in twos, fill both lanes, so that the new maximums hold: advanced circuit 300 a minute on fast belts (225 before), low density structure 90 with electric furnaces (45), small lamp 600 (300).

## Unverified in the product on two belts (5ck)

- That the braid runs as traced, above all that a belt with an underground entrance behind it and one belt feeding its side is a curve that keeps both lanes (the belt tile under each entrance in the inner column, where the second belt turns in), and not a side-load that merges them. The owner's blueprint of the braid has the same tiles; whether it has been run with items is not known.
- That both belts get both lanes and the new maximums hold: 1,800 iron plates a minute from 48 electric furnaces on basic belts (3,600 on fast ones), from two belts of ore.
- That the hops of five tiles work with the basic underground belt, which is its longest.

## Unverified in two belts from a column into the next (5cl)

- That the two belts run as traced round the two turns and up the north weave of the next column. The owner's blueprint has the same tiles.
- That the inserters of the next column draw from the two belts alike. The planner counts on it: it sizes the column before so that each belt carries half of what the next one takes.
- That the new maximums hold, for one 360 steel plates a minute from 48 electric furnaces on each step on basic belts (720 on fast ones).

## Unverified in the heaviest ingredient on two belts, the others on a third (5cm)

- That the two belts of the heaviest ingredient reach belts a and b of the column that eats it by two arcs, the outer belt into belt b one row above the inner belt into belt a, and that each keeps both lanes round its curve and its riser. The spec traces both lanes of every belt; the turn under the braid is the one of 5ck and the arcs are the ones single belts take, so nothing here is new except that the two sit side by side.
- That the inserters on belts a and b draw from them alike, so that each belt carries half of what a machine eats of the heavy ingredient. The planner counts on it (`inserter_flow.flows_of` divides an item's flow by the belts that carry it) and builds the column that makes it for two belts of half each.
- That one inserter on belt c takes both of the other ingredients of a column of three (the plates and a third item, a lane each) as it did on belt b before.
- That the new maximums hold: electronic circuit 450 a minute on basic belts (900 on fast ones), advanced circuit 225, processing unit 22.5 and the others the comparison found (370 raised in seven setups). For the circuit it is the one lane of plates on belt c that holds it.
- That the electric engine units above the rates where their lubricant trunk is over 320 tiles (404 a minute with electric furnaces and modules of the third tier on fast belts, 468 with those of the first tier; the new most is 540 and 486) keep the flow at the far end of the column: pumps break the trunk there (see 5cn).

## Unverified in the pumps of the lubricant trunk (5cn)

- That a pump facing south, in two tiles of the trunk under a pipe and over another, moves the lubricant down: a pump faces the way it moves fluid, as the east-facing pumps of the entries do. Its blueprint position is the centre of the tiles it covers (a pump facing north or south is one tile wide and two long).
- That the underground pipes of the machines beside the pipes above and under the pump keep their joins to the trunk, and that what stands beside the pump (a pole of the column, a tile of the belt's column) joins nothing: the validator joins a pump to the pipes at its two ends only, and the layout puts no underground pipe beside it.
- That a pole whose supply area covers only the nearer tile of the pump powers it. The game powers what the area overlaps, as the validator does.
- That the lubricant goes on past the pump to the last machines at the rate the column takes. The planner caps the plants by the length a run of pipes may have, and a pump ends a run, so each run is within 320 tiles.

## Unverified in the only other ingredient on both lanes (5co)

- That electric furnaces in twos, or coal furnaces built wide, put their plates on both lanes of the belt that goes to belt b or c, and that the one inserter of each machine on that belt draws from the two lanes so that both keep up: the planner counts 900 a minute from that belt on basic belts.
- That the new maximums hold: electronic circuit 600 a minute on basic belts and 1,200 on fast ones, flamethrower twice, and the others the comparison found raised.

## Unverified in the fifteen more products (5cq)

- None of them has been built in game.
- Uranium ammunition: that the column puts uranium-238 alone on its belt, that the uranium-235 (rare: one in about 140) is taken into the chests by the filtered inserter as soon as a machine has one, and that no machine stops meanwhile.

## Unverified in the pairs of Kovarex centrifuges (5cw)

- That a pair comes out of the blueprint as drawn: the filters, the directions, the hands and the circuit conditions of the inserters, the wires (red: machine to machine and each export to its machine; green: each feed to its own machine) and the machines' settings to read what they hold and to count the craft they are making (`read_contents`, `include_in_crafting`). The owner said filters always survive placing and wires do when both ends are placed together; the syntax of the conditions (`uranium-235 > 160`, `uranium-238 < 10`) is the one the validator and the specs check, not the game.
- Seen by the owner (2026-12-18): a pair of the first design seeded by hand with 40 uranium-235 and with 160 works. Seen on 2026-12-19: a pair of the design the generator draws now (5cz), built by hand, ran for over 20 minutes at 64 times the speed seeded with 40 in each machine. Not said: that nothing leaves until the pair holds more than 160, how long the one with 40 takes to the first export, and what the exports do over a long run.
- The limits of a machine, measured by the owner (2026-12-18): a hand puts 148 of an item into an input; inserters stop at 80 uranium-235 (a stack inserter with a hand of 12 puts all 12 in at 79, which makes 91); an output holds about twice what a craft makes (82 uranium-235, 4 uranium-238); a machine with a full output takes nothing from an inserter even when its input is empty, and takes again at 81. From these the model shows that a pair cannot stop for good (kovarex-pair.md), by 4 items. Inserters stop at 10 uranium-238 in an input too (the same overfill with a big hand). Not measured: a machine refusing at 4 uranium-238 in its output. The message tells the player to split the 160 between the two machines of a pair (160 does not fit into one).
- That the exports let out one uranium-235 for every craft (1.2 with productivity modules 3) with the machines at full speed, and that the pair settles at its stock: the model says 104 minutes to the first export from a seed of 40 in one machine (43 minutes with 40 in each, with bulk links) and one minute from a seed of 160 split between the two.
- That the uranium-238 goes round as drawn: the feeds take it from the belt of the excess while their machine holds less than 10, and the links, set to no item, carry the uranium-238 a craft gives back with the uranium-235 to the other machine. Whether a link that holds a uranium-238 can drop it in a machine that has come to 10 since it picked it up (the model runs both ways; see 5cz).
- That a full belt of the product stops the pair and loses nothing, and that it starts again when the belt moves (the model says so).
- That the belt of the excess carries uranium-238 alone: the ore belt ends in an underground exit above the empty tile that was left under it, and the collector belt steps east to the column of the feed belt, which ends at the feed of the last machine (5cz: no chests).
- That the model's other rules hold in game (the owner read them from single machines, not from a pair): the uranium-238 taken out of a machine before the uranium-235, and the circuit reading with no delay.
- That a pair with productivity modules never stops for good, in particular after a full belt of the product: the model says it does not (the two full outputs hold 164, the stock is 160), but the margin is 4 items and the model has not been checked against a long run.
- That the larger blueprints open and place: 162 rows tall on basic belts, 321 on fast ones, up to 773 rows (2,951 entities) with express belts and productivity modules 3.
- That the message names what to put in each pair (the least, 40 into each machine, and the full speed one, 160 into the pair) and that the pairs of a force with a slow inserter or a short pole wire are refused with their own messages (`error-pair-inserters`, `error-centrifuge-poles`). The locale changes need a full restart of the game.

## Unverified in the Kovarex process left out of the picker of recipes (5cy)

- That the picker of recipes no longer lists the Kovarex enrichment process for a force that has unlocked it (it listed it by the uranium-235 it makes, and a pick of it was answered with "That recipe is not supported yet"), and still lists uranium processing, the uranium fuel cell and every recipe it listed before. Nobody has seen the picker with the new filters.
- That the game reads the filters as the documentation says, which the specs' stand-in does: `invert` on `has-ingredient-item` and on `has-product-item`, each with a name filter given as a plain string, means "no ingredient (or product) of that name"; a filter with `mode` "and" binds tighter than one with `mode` "or" (once uranium processing is on offer the filters are two groups of the filters of the picker, each with one more filter, joined with "or", and the group of the fluids after them).
- That the list of filters is not too long for the game: once uranium processing is on offer it has the names of all the items twice.

## Unverified in the pairs in the uranium fuel cell (5cx)

- That the cell takes its uranium-238 before the pairs do: the inserters that take the excess out of the ore machines work only while the machine holds more than one uranium-238 (its lane of the belt is full), so nothing reaches the collector belt and the pairs while the cell's lane still takes it. Whether, with the cell at its most, the lane stays full enough that the pairs get what the plan leaves them (the plan counts the 19 uranium-238 a craft first and gives the pairs the rest), and that the blueprint settles at the cells a minute it says (2.3 for the 1 asked, the output the excess leaves room for, from an ore machine and a pair that eats about a tenth of what it could) and not lower.
- That the exports of the pairs drop their uranium-235 on the lane of the winding belt that carries the uranium-235: the belt goes on in the inner column along the pairs, the exports stand west of it and drop on the far lane, and a winding belt that ends in the outer column (an odd number of ore machines) turns west into the inner column with one tile under the last machine. The belt tracer says the lanes are kept with the rules the owner checked in game (a curve keeps the lanes, an inserter across a belt drops on the far lane); nobody has seen it.
- That a lane of uranium-235 that is full (the cell takes less than the ore machines and the pairs make: a pair alone makes 2 a minute, a cell a minute takes 0.1) stops the exports and the ore machines' output without harm, and the cell is still served when it takes more. The stock and the "cannot stop for good" margin of 4 (`.agents/kovarex-pair.md`) are those of a pair on a full belt; here the belt is full most of the time at small rates.
- That the pairs are started by hand as the message says, and that the cell's blueprint places: the message has a new line (the locale key `pairs-to-seed`, which needs a full restart of the game), and the column is 7 rows taller for each pair and 1 more (the row between the last ore machine and the first pair; with 5cz the chests and the free row under them are gone) than the same ore machines were: 15 rows more at the most on basic belts, with 2 pairs.
- That a force with the process and no inserter that moves a batch is told so in the window (`error-pair-inserters`) when it picks the fuel cell, and that its blueprint is as it was before while the force has not unlocked the process.

## Unverified in the pair of the owner's hand-built design (5cz)

- That the generated pair is the owner's: bulk inserters for the links, set to no item, with no circuit and no wire; a feed in the middle row of each machine with the condition `uranium-238 < 10` on a green wire to its own machine and no other; an export set to the uranium-235 with a hand of one item (`override_stack_size`), the condition `uranium-235 > 160` and a red wire to its machine; and a red wire between the two machines. The owner's test blueprint also had a second pole and a lamp, which are not drawn.
- That a pair of the generator runs as the owner's did (over 20 minutes at 64 times the speed with 40 in each machine), and how long it takes to the first export. The model says 43 minutes with bulk links, and full speed within the first minutes.
- That one machine of a pair runs alone at times without slowing it, which the owner saw. The model shows it only with plain links, at the start (1.2 crafts a minute in the first half hour, against 1.87 with bulk links).
- Whether a link that holds a uranium-238 can drop it into a machine that has come to 10 of it since it picked it up. The model runs both readings: no pair with bulk or fast links stops in either, and with plain links a pair seeded with 100 in one machine stops if the limit stops the drop. Plain links are drawn only for a force that has no better inserter.
- That the belt of the excess, which ends at the feed of the last machine with no chest, backs up when nothing takes the excess, and the ore machines slow down with no other harm (the collector belt and the excess inserters of the ore machines just wait). The plan counts that slowdown (the product is the lesser of what the ore machines and the pairs give), and none of the uranium-238 is made for the player.
- That the links are the bulk inserters when the force has them, and fast ones when it has no bulk inserter that moves more (a plain one when the force has no better and it moves the 43 items of a craft).
- That the message names what to put in: the least, 40 into each machine of each pair, and 160 into each pair. The locale keys `generated-enriched` and `pairs-to-seed` changed: a full restart of the game.

## Unverified in starved pairs (5da)

- That a pair that gets less uranium-238 than it eats (6 a minute at speed 1) crafts a third of what it gets and lets out what it gains, as the model says (the belt as a count of whole items, the feeds taking one when their machine holds less than 10, the links carrying the uranium-238 to whichever machine can take it), and that it never stops for good while the belt brings any. Nobody has seen a starved pair in game; the owner's pair ran with the belt of the test, whose supply is not known.
- That the pairs along the belt take in turn, so that the plan, which counts the pairs together, holds when the first pairs run at full speed and the last ones are starved or idle. A pair that gets nothing holds its seed for good.
- That a starved pair takes as long as the model says to its first export from 40 in each machine: 52 minutes with 4.965 uranium-238 a minute (a lone ore machine and its pair), 432 with 0.5864 (the pair of a fuel cell of 1 cell a minute), and that one seeded with 160 exports as soon as it gains one.
- That the blueprint makes the uranium-235 the plan says with fewer ore machines than before: a lone ore machine and a pair, 1.69 a minute (the ore machine at full speed and the pair eating all it makes of the uranium-238), and, when the pairs set the product, ore machines slowed by a full belt of the excess with the ore the message names a little more than they take.

## Unverified in the atomic bomb and nuclear fuel (5db)

- That both recipes appear in the window's picker and are built with the game's real recipes (amounts checked by the owner in 2.1: the bomb takes 10 processing units, 10 explosives and 30 uranium-235; nuclear fuel a rocket fuel and a uranium-235; the rest as the 2.0.65 dump has it).
- That the bomb's blueprint, with the column of centrifuges for its uranium-235, the plants of the processing units (sulfuric acid, advanced circuits) and of the explosives (sulfur, coal, water) next to each other, places and runs: the specs check it with the stand-in oil game, by systems of the oils, not the real combination.
- That the rates the window shows are usable: 0.021 bombs a minute at the most without the Kovarex process (one bomb in 48 minutes), 1.014 with it.
- That a centrifuge set to nuclear fuel takes its rocket fuel and uranium-235 from the belts as drawn, and makes it in 90 seconds (the machine of the final recipe is a centrifuge, which has two module slots and no fluids).

## Unverified in the twelve recipes of the config batch (5dc)

- That each of the twelve is in the picker and builds in the game with its real 2.1 recipe: the probe used the data dump's recipes (Space Age) with the base game's for the modules of the third tier and the satellite, which the dump lacks or changes. A recipe that takes an item the config does not offer is refused with a message, which is the thing to look for first.
- That the late blueprints are usable at their size: the rocket silo (1000 steel plates, 1000 concrete, 100 pipes, 200 processing units, 200 electric engine units) is 3,680 entities at 0.001 a minute and the satellite 5,173 at 0.01, and the most of the silo is 0.09 a minute on basic belts.
- That nuclear fuel reprocessing takes its spent fuel cells from the belt that comes in (like a raw item) and gives uranium-238, and that nothing is wrong in how it is offered when the force has no spent cells (it is a recipe to take them from a chest or a reactor's output by hand).
- The acid networks: blueprints with several systems of sulfuric acid (the modules of the third tier, the satellite, utility science) show a pipe problem on the validator only in the probe's catalog, which has one network of acid; nobody has looked at one in game.

## Unverified in coal liquefaction (5dd)

The owner placed a blueprint of coal liquefaction in game and reported on 2026-12-19 that it works perfectly. That settles what the specs assumed about the game: the recipe in the picker with its three products, the heavy oil going round with the start brought in by the pump of the third entry, the steam the planner counts from the boiler, the shape of the boiler and the water passing through a column of them, the plain inserter at each boiler, the splitter between the boilers' belt and the refineries', the inserters taking coal at the entrance and the exit of an underground belt, and the poles. What the owner ran (the product, the rate, the inserter tier, modules) was not said, so these stay to see:

- That heavy oil as the product stops the refineries when a consumer takes all of it (the pipe it goes out by is the one they take it from).
- That the refinery's output holds what a craft with productivity modules makes of heavy oil (90 plus what the modules add to the other 65, over the 100 a box holds).
- That a force without the splitter or the underground belt, and no force at all, is refused with the message that names the belt it lacks. The locale keys `error-liquefaction-belts` and `oil-seed` are new: a full restart of the game.

## Unverified in the assembling machine 3 (5de)

- That the game's assembling machine 3 is what the generator reads from it: a crafting speed of 1.25, four slots for modules, a 3 x 3 body, electric, and the fluid input in the middle of the side it faces, as the second's (the data dump has the same fluid boxes for both). A blueprint with it sets the recipe on each machine and asks for its modules in the slots 0 to 3 of its module inventory (`defines.inventory.crafter_modules`), four for a recipe that takes productivity.
- That the recipes of the categories `crafting`, `advanced-crafting` and `crafting-with-fluid` are the assembling machine 3's to make in game (the dump lists their categories among the machine's).
- That the inserters keep up with the faster machine: the planner counts what the inserters on a machine's sides move against what it eats and makes, and runs it slower when they cannot, so a step may make less than 1.25 / 0.75 times what the second does for each machine.
- That four productivity modules in one machine give the bonus and the speed the planner counts (the game's effect of each, four times, the bonus held to the most the recipe allows) and that the machines of a step then make what the blueprint's rate needs.
- That the machine's power draw (375 kilowatts, the second's 150) is covered by the poles as drawn, which are those of the 3 x 3 machines of the second; power is not counted.

## Unverified in the arcs clear of belt ends (5df)

- That cliff explosives built with electric furnaces and modules, at the rates that had a lane of two items (the whole rates 9, 10, 27 to 31, 45 to 52, 62 to 70, 80 to 88 and 98 to 100 in the setup of express belts, electric furnaces and modules of the third tier, with the assembling machine 3), carries only barrels and grenades on the arc under the furnaces: the arc runs one row lower, with an empty row under the end of the belt of iron plates, and no plate reaches its lane. The belt tracer reports no lane of two items; the flaw was never seen in game, and the electric furnace layout of cliff explosives is not seen in game either (see "Unverified in the electric furnace (5cb)").
- That a belt that ends in the last row of a column, pointing south into the empty row between the block and the arc, holds its items at its end, as the dead-end belts of the input belts of every column do.

## Unverified in the beacons (5dg)

- That a beacon in a blueprint is placed with its two speed modules: the entity asks for them in the slots 0 and 1 of its module inventory (`defines.inventory.beacon_modules`), as the machines ask for theirs in `defines.inventory.crafter_modules`.
- That one beacon between the two machines of a pair reaches both of them and no other machine (its area is 9 x 9, three tiles past its body, which the game's `supply_area_distance` says; the specs count the machines it reaches from that number), and that a machine in reach of one beacon gets all of its effect (the first number of the game's `profile` is 1).
- That the machines run at the speed the planner counts: the speed effects of their own modules and of the beacon add up (+150 % for two speed modules 3 from a beacon, less 30 % for two productivity modules 3 on a centrifuge) and the machine count of a column that has beacons makes the rate asked for, the last machine of an odd number at its plain speed.
- That the poles beside the beacons power them (480 kilowatts each) and keep the poles of each side of a column wired in one network.
- That the faster machines keep up with their inserters: the planner takes the tier of inserter each side needs for the boosted speed, and a machine that the inserters cannot keep up with runs slower than counted.
- That the belt of ore of the column of ore machines, which goes straight through the three rows of each beacon where it goes under the stubs of the machines elsewhere, still reaches every machine's input inserter on both lanes.
- That a pair of the Kovarex process with one machine that a beacon reaches and one it does not runs at the speed of the slower (the pair model says so: 2 crafts a minute for 2.2 and 1, and 4.4 for 2.2 and 2.2), that the pairs between the first and the last, which have a beacon beside each machine, run at the boosted speed, and that the bulk links keep up with 95 items a minute a machine at 2.2 times the speed.
- That the blueprint counts for the fuel cell and the atomic bomb, whose column of centrifuges has beacons, are what the game makes (the machines of a column of ore machines that are slowed when nothing takes their excess are counted at full speed for the ore).
- That the refineries and chemical plants of the oil blueprints and the fluid-input column of concrete, built with beacons, work as the validator says: the beacon at the east edge of the refineries of advanced oil processing and of coal liquefaction (reaching both refineries of a pair and no other machine, its own pole beside it), the beacons in the column of the plants of the crackings, the lubricant, the solid fuel, the plastic, the sulfur, the acid and the explosives, the pipes that stretch over the rows of a beacon, the extra underground pipe that comes up where a run of heavy oil would span ten tiles or more, and the plain south belts that fill the rows of a beacon in the coal belt of liquefaction.
- That a plant of two fluids (sulfur) with a beacon between two plants keeps both its fluids on their pipes, and that the plants of the chains whose items come on a belt past the rows of a beacon keep the inserters and poles of the input side at the rows they were.
- That the woven input belts keep every inserter on its belt through the rows of a beacon: belt a is a plain tile in the three rows of each gap and goes under the stubs of belts b and c in hops of at most five tiles, the rest of belt c goes under the gap, and for the machines with a pipe the pipe and the detour of belt b run through the gap. The tracer follows every item to the inserter that takes it, for 2 to 13 machines of each of the three patterns, with a pipe too; that a belt of the weave in the rows of a gap is not a curve that spills a lane is assumed, as it is for the weave without beacons.
- That the machines of a second input belt and of two belts from the column before take belt a with one inserter and belt b with the other through the rows of a beacon: the weave of four rows goes by the pair of machines (a cycle from the top of the first, a plain row in the first row of the beacon, a cycle that ends in the last row of the second). The tracer cannot tell a machine that takes both inserters from one belt, so the specs check the two belts of every machine, for 2 to 13 machines; that the plain row between two cycles passes both belts on as they were is assumed.
- That the two belts of a product that leaves on two belts run straight down through the rows of a beacon between one pair of machines and the next, the belt that went under the pair above coming up out of its underground belt in the first row of the beacon, with both lanes of both belts filled as the specs trace them, and that the beacon reaches the second machine of a pair and the first of the next and no other (the first machine and the last of an even number have none). The pole at the middle row of the beacon powers the second inserter of the pair above.
- That the furnaces built wide, the paired output belt and the plates on two belts (the electric furnace blueprints at high rates: bricks, steel, gear wheels, plates) have the machine count the planner works out with beacons: the second inserter on each belt of a four-lane stage stays in its boosted speed, and the paired output belt carries what the machines make at the boosted speed on its two lanes.
- Not built with beacons, so nothing to see: the boilers of coal liquefaction (no module slots), and a column that has both woven input belts and two belts of output (no recipe is built that way).

## Unverified in the rocket part (5dh)

- That the window's picker lists the rocket part once the force has researched the rocket silo: its recipe has `hide_from_player_crafting` and is not `hidden`, and its item is hidden; the picker's filters leave out only `hidden` recipes and recipes with no item product of the config's items, so it should be there, but the game's own picker may leave out a recipe of a hidden item.
- That a rocket silo in a blueprint, with no recipe set, is placed and makes the rocket part: the game fixes the silo's recipe (`fixed_recipe`), so the entity carries none, and the modules ask for slots 0 to 3 of its module inventory (`defines.inventory.crafter_modules`), four productivity modules in each silo.
- That `LuaEntityPrototype.fixed_recipe` is a recipe prototype in the game's runtime API (the docs for 2.1 say it changed after 2.0.77) and that the silo's is the rocket part: the generator reads its `name` and stops with a message naming the machine when it is another recipe, so a game that gives a string would stop the blueprint and not draw a wrong one.
- That the plain inserters that take the three ingredients from the two woven belts (5di) reach into a machine of 9 x 9 from the column beside its west edge as they reach one of 3 x 3, and that two inserters, one on each woven belt, feed a silo as the planner counts (3 items a craft; with beacons, the fast or bulk inserters its speed asks for, or a silo that runs slower than counted).
- That the poles that stand in the column of the inserters, in the rows no inserter takes (with bridge poles where two are further than a wire apart, and a pole at the top and the last row of the column), keep the column in one network and power the silos, the beacons between them and every inserter, a silo having no output side to power it from; power is not counted (a silo draws 250 kilowatts, and 3,990 more while it crafts).
- That the belt a that runs plain through the six rows of a silo beyond its three rows of the pattern (and under them, in its hops) delivers both of the items on its lanes to the silo's first inserter, and that belt b's stub and the underground belts of the weave stand as the pictures of the specs show next to a 9 x 9 machine: the validator and the belt tracer find nothing wrong.
- That a beacon between the two silos of a pair, standing at the west edge of the column, reaches both of them (its area is 9 x 9, three tiles past its body, and the silo's edge is a tile from the beacon's), and that the silos run at the speed the planner counts with it (the speed of the silo's four productivity modules and of the beacon add up, less 60 % for the modules).
- That the blueprint is accepted whole: about 300 tiles across and 2,700 entities for one silo on basic belts, 5,100 for two, and up to 10,000 on express belts at the most, with its chains of plastic, sulfuric acid and rocket fuel, and that nothing leaves the silos: no belt, and the parts are only for the rocket (50 of them make one, and a silo with a whole rocket waits for the launch).
- That the recipes the rocket part takes have categories the config maps: the processing unit and the rocket fuel have others in a Space Age game (as for the utility science pack), where the blueprint is refused with a message, and the rocket part's own category, `rocket-building`, is the same in both.

## Unverified in the machines of any size (5dw)

- That a mod's furnace or assembling machine of 4 x 4 or larger, in a real modded game, is drawn as the fixtures show: the fixtures copy the electric furnace and the assembling machine 3 with another collision box, with no graphics of the new size, and the tests place the blueprints and run them, but no blueprint of them has been seen in play (the pole bridges, the beacon between two large machines, the plain output belt with two inserters).
- Whether the output belt of a large machine carries what the planner counts for it: the belt winds for 3 x 3 machines only, so the output inserters of a larger machine drop on a plain belt, on its far lane; the flow test ran to the first product only, and the rate was not checked.

## Unverified in the special recipes derived from the game (5ea)

- That a real overhaul mod, with its own oil or uranium recipes, is dealt with as the rules say: only the base game's recipes and the seven fixtures (games without the oil, the barrels, the uranium, and with other sizes and belts) were run, and the fixtures are small changes of the base game.
- That the sink rule's choice, solid fuel from petroleum gas for the oils, is the one a player wants in a game where another recipe ties on the stacks of its item: the tie goes to the recipe that takes no raw item from outside, then to the first name.
- That a recipe whose products are an item and a fluid and that is not an inverse pair (emptying a barrel in a game where nothing fills it) is wanted as a recipe that makes its first product: it has no picker, and the side product has no handling.
- The cost of the derivation on a large mod: the graph and the rankings are read once per game and kept (`parts.memo`), but the dependencies of every recipe are walked once, and no game with thousands of recipes has been tried.
- That the non-obtainable test is enough in a game with a deeper chain of things the map does not give: it looks at the direct ingredients of a recipe, not deeper.

## Unverified in the picker without a list of recipes (5dm)

- That the picker of the window, whose filters now ask for what every unlocked recipe of the game makes (about as many names as the game has items, which no list kept short before), opens at the usual speed and offers what it should: the items and fluids that the recipes of the base game make, none of the recycling recipes, and not the Kovarex process (whose uranium-235 and uranium-238 are made by uranium processing anyway).
- That a recipe the mod cannot build (a recipe of a category the config has no machine for, or a recipe of another mod) is offered and answered with a message under the rate field, not a stop.

## Unverified in the recipes that empty a barrel (5dl)

- That an assembling machine 2 or 3 facing west gives its fluid at the middle of its east side: the stand-in's machine has the game's connection (south of the machine as it faces north), which the layout turns, but the fluid box of the real machine was only read from the docs. If the real connection is elsewhere the blueprint is refused with `error-fluid-output-unsupported`, which no game was tried with.
- That the underground pipe that starts beside the machine under its belt comes out east of the belt and joins the trunk of pipes, and that the fluid leaves at the south end of the trunk (an open end for the player to join), with the pole one row further from the inserter powering it.
- That the inserters at the end of the belt take the barrels at the rate the planner counts and the chests fill up as the message says (the blueprint stops when they are full). The belt and the chests follow the leftover of the oil blueprints.
- That the crude oil barrel works as the water one does (the stand-in game has no recipe for it), and that the barrels of fluids that machines make (petroleum gas, sulfuric acid, the oils) are made by the same blueprints as the filled barrels, with the pipe of the emptied fluid apart from the one that fills them.
- That the name of the fluid in the window's picker for these recipes shows the empty barrel recipes of a Space Age game too (fluoroketone barrels are not in the config).

## Unverified in the recipes that take an oil of advanced oil processing (5dk)

- That the plants of the crackings east of the leftover work as drawn: the heavy oil or the light oil goes along a row to a pipe beside them as lubricant's does, the water row on the top row reaches them, and the fluid they make goes out below them by the pipe, joined to nothing, for the player to connect. Only the validator (the water network, pipes, power, collisions) has seen them.
- That the plants of solid fuel from light or heavy oil put their fuel on a belt that ends open at the south edge of the blueprint, with no chest, and that the player is expected to take it off (the blueprint says so only in the message's rate). A belt that ends open stops when it is full, and with it the plants and the oil.
- That a cracking consumer whose fluid the layout also leaves to the leftover (the light oil cracking makes the gas that solid fuel takes) runs at the rate the planner counts: the gas of the refineries goes to the leftover, and the gas of the consumer leaves the blueprint, with the pipes of both sharing nothing.
- That the real recipes of the base game and of Space Age have the shapes the layout draws (two fluids for a cracking, water in the first box, the oil in the second, one product; one fluid and one item for the solid fuels): the stand-in's recipes were built from the dump's numbers, but the real boxes (`fluidbox_index`) were not read in game.

## Unverified in the spidertron and its fourth belt (5dj)

- That the tap of belt d works as drawn: a splitter in the first row of each gap beside the trunk of belt d, a belt that turns east and an underground belt from the column four tiles west of the inserters to the column of the inserters, under the trunks of belts c and b, the taps column and belt a, with both lanes of belt d arriving at the two belt tiles east of it. The validator and the belt tracer find nothing wrong; a crossing at right angles with the other undergrounds is taken from how undergrounds of different directions do not meet.
- That the inserter on each side of the belt in the gap, one facing the machine above and one the machine under it, takes both items from the belt's two lanes and hands them to a 3 x 3 machine, and that one plain inserter feeds a machine its two items of the fourth belt at the rates the planner counts (it counts one plain inserter; the fast one at the most rate is not considered).
- That the poles stand where the gap inserters are powered: the pole at the middle row of the gap beside the machines (where a beacon's pole stands in other columns) reaches the gap inserter, and with the medium pole the whole column stays one network.
- That the raw fish, which the stand-in game has no recipe for, is a raw item in the real game too: Space Age has a recipe that makes it (`fish-breeding`, with an organic category), which the config does not map. The blueprint's raw belt starts it, so it has to be brought by hand or by a belt from outside, and the blueprint says nothing of how.
- That the real recipe of the base game (eight ingredients, 10 seconds) is what the game has: the data dump has a different, five-ingredient recipe, so the recipe was only built on stand-in games and on the dump's recipes of what it takes. The portable fission reactor takes 4 uranium fuel cells, 8 for a spidertron, which the blueprint makes in the uranium column; the probe on the real recipes built it with them, none wrong on the validator, and the uranium columns' own checks are those of the fuel cell (5cx).
- That a blueprint of 21,000 to 33,000 entities is accepted by the game and placed in a reasonable time.
- That the machines of the column, with no beacons and an odd number, put the gap of their own before the first (top) machine, with the belt and one row of inserters.

## Unverified in the product of uranium processing picked in the window (5cv)

- That the picker of the product shows under the recipe of uranium processing, with the uranium-235 picked, and that picking the uranium-238 changes the most the window shows to 89.37 a minute (basic belts).
- That a column built for a rate of uranium-238 works in game: the 238 rides the outer lane of its belt and the rare 235 the inner one, and the inserter set to the 235 takes it out when a machine holds more than one. The belt tracer was not run for it, only the validator.

## Unverified in the express belts (5cu)

- That the express transport belt, splitter and underground belt are laid out as the fast ones are: nothing was built with them in game. The planner counts 1,350 items a minute for a lane and an underground belt that spans 9 tiles.
- That inserters keep up with a lane of 1,350 a minute: a machine of the columns takes from the belt at the rate the inserter model says, and the model counts the faster belt as a shorter wait.
- That a run of 320 tiles of pipe, the plants of a chain 103 one under the other, carries enough water for all of them.

## Unverified in the furnace columns that one lane serves (5ct)

- That a plain furnace column (one input inserter on each furnace, a plain output belt) feeds the stage after it correctly in a blueprint whose other columns are built wide, as in the production science pack at a rate the plain design cannot make.

## Unverified in the active provider chest for the excess (5cs)

- That the inserters that put the excess into it work as for the other chests, and that robots take the items from it once the blueprint is built inside a logistic network.

## Unverified in the production science pack (5cr)

- That it has not been built in game: it takes rails (steel), an electric furnace and a productivity module, so its blueprint holds plastic plants and the chain of the sulfuric acid.

## Unverified in a plain belt when one lane is enough (5cp)

- That two output inserters of one machine, in adjacent rows, both drop on the far lane of a plain belt and move what the machine makes, at rates up to what that lane carries.
