# Kovarex enrichment process: the plan

Status 2026-12-19: planned with the owner (decisions of 2026-12-17). Commit 1 (the standalone uranium processing, feature 5cw) is built and checked by the specs, the model and `verify/`, and the owner has placed it in the game (seeded with 40 and with 160 it works); commit 2 (the uranium fuel cell, feature 5cx) is built and checked by the specs and `verify/`. The owner then built a pair by hand with three changes (feature 5cz): no chest and no uranium-238 put back on the belt, the circuits of the feeds and the exports apart, and bulk inserters for the links; it ran for over 20 minutes at 64 times the speed, and the generator draws that pair now. The owner then allowed starved pairs (feature 5da): the planner no longer asks that the uranium-238 of the ore machines feeds every pair in full. The design of one pair of machines, with the model that checked it, is in [kovarex-pair.md](kovarex-pair.md).

## The brief (owner, 2026-12-17)

The Kovarex enrichment process buffs the whole uranium-235 and uranium-238 process: all the side product uranium-238 goes into it. The hard part is the 40 uranium-235 the recipe starts from: it takes 40 in and gives 41 out, and only that one extra uranium-235 may leave the system; the rest of the uranium-235 and the uranium-238 go back into the cycle. With a productivity module the only effect, when the bar fills, is one more uranium-235.

## Decisions (owner, 2026-12-17)

1. Mechanism: pairs of centrifuges that pass their output to each other, with circuits.
2. The seed is put in by hand for now (a seed chest would have to be taken away by hand anyway).
3. Productivity modules stay the policy for the Kovarex machines: the point is to need less raw material.
4. Two commits: the standalone uranium-processing blueprint first, then all the remaining recipes. Uranium-238 (the product pick) and the recipes that depend on it are left alone.
5. Used always once the recipe is unlocked, like every other feature for now (no toggle).

## Facts

**The recipe (Verified: `.agents/library/data-raw.txt`, Space Age 2.0.65).** `kovarex-enrichment-process`, category `centrifuging` (the machine of uranium processing), 60 s, productivity allowed. In: 40 uranium-235 and 5 uranium-238. Out: 41 uranium-235 and 2 uranium-238. `ignored_by_productivity` is 40 on the first and 2 on the second, so a bonus p adds p uranium-235 a craft and nothing else. Per craft: +1 (+ p) uranium-235 and -3 uranium-238; a machine at speed s makes s crafts a minute. Unlocked by the technology of the same name. `module_data.boosted_product` already counts the ignored amounts.

**The circuit readings of a centrifuge (Verified by the owner, 2026-12-17).**
- Read contents: the input and the output inventories, not the ingredients of a craft that is running.
- Include in crafting: adds back the recipe's ingredients while the machine is crafting.
- Read ingredients: adds the recipe's ingredients at all times, whatever the machine holds or does (not used).
So read contents with include in crafting is the whole stock of a machine, and it has no gap when a craft ends. The ore column reads without include in crafting on purpose (the ore being crafted must not count).

## Rates (arithmetic, 2026-12-18)

An ore machine (speed s_O, productivity p_O) makes 4.965 s_O (1 + p_O) uranium-238 and 0.035 s_O (1 + p_O) uranium-235 a minute. A Kovarex machine (s_K, p_K) eats 3 s_K uranium-238 and makes s_K (1 + p_K) uranium-235 a minute. One belt of ore feeds both its lanes: 2 x lane / (50 s_O) ore machines.

The plan for a rate is the fewest machines n + 2P (ore machines and pairs), n at most what one belt feeds, P at least 1. Pairs are whole (a lone machine cannot feed itself) but need not be fed in full (feature 5da; before it the plan asked that the uranium-238 of the ore machines fed every pair at the 6 a minute it eats at speed 1, which made two ore machines the least): a pair that gets less runs slower. The uranium-238 has nowhere to go but the pairs and a consumer (the fuel cell, which takes `taken` of it for each uranium-235, before the pairs do), so whichever kind of machine there is less of sets the product, and each has its limit, with w = other x gain + ore x eaten (what an ore machine makes of each item, times what a machine of a pair gains and eats):

- n ore machines give `n x w / (eaten + taken x gain)`: the ore machines at full speed, the pairs slowed to what is left, all of it eaten. Without modules 1.69 for an ore machine standalone, 0.2305 with the cell.
- P pairs give `2P x w / (other - taken x ore)`: the pairs at full speed, the ore machines slowed to what is eaten. Without modules 2.04 for a pair standalone, 2.358 with the cell.

The product of a blueprint is the lesser of the two (`kovarex.made_by`), the fewest machines are the least n and P that each give the rate (`kovarex.fewest`), and the most is n at what one belt feeds with the pairs that eat all that is left (`kovarex.most_made`).

The most one belt of ore gives (stock locked in the machines is 160 for each pair, the seed at least 40). The numbers are those the generator gives (the stand-in game of the specs; the most it shows is rounded down to hundredths, so that the rate it shows is accepted):

| Belt | No modules: ore machines + pairs, uranium-235 a minute | Two productivity-3 modules on every machine (speed 0.7, +20 %) | Ore column alone today (no modules / modules) |
|---|---|---|---|
| basic | 18 + 15, 30.42 (stock 2,400) | 25 + 25, 42.44 (stock 4,000) | 0.63 / 0.73 |
| fast | 36 + 30, 60.84 (stock 4,800) | 51 + 51, 86.57 (stock 8,160) | 1.26 / 1.49 |
| express | 54 + 45, 91.26 (stock 7,200) | 77 + 77, 130.71 (stock 12,320) | 1.89 / 2.26 |

Machines for a rate on a basic belt (no modules | modules): 1 a minute: 1 ore + 1 pair (makes 1.69) | the same (1.70); 5: 3 + 3 pairs | 3 + 3; 10: 6 + 5 | 6 + 6; 20: 12 + 10 | 12 + 12; 30: 18 + 15 | 18 + 18. The ore column alone needs 29, 143 and 286 machines for 1, 5 and 10 a minute without modules, and makes at most 0.63. The tallest blueprints, measured: 162 rows on basic belts (623 entities), 321 on fast belts, 480 on express belts, and 773 rows (2,951 entities) on express belts with the modules.

## Scope

- Commit 1, standalone uranium processing with uranium-235 as the product (the default pick): when the force has the recipe enabled the machines are the ore column plus pairs. With no force, or without the recipe, the old design is built, unchanged (hash-checked, as the other early-game fallbacks).
- Commit 2, the remaining recipes: the uranium fuel cell, the one other recipe that takes uranium-235 from the centrifuge block and has uranium-238 in excess. The cell takes its 19 uranium-238 a craft first and the pairs get what is left. Built (5cx): the part's job is told what the cell takes (`other_taken_per_product`, 19), the planner takes it off the excess before it counts the pairs (the consumer figure, `taken`), the column keeps both items on its winding belt with its green-wired excess inserters, and the belt of the product goes on in the inner column along the pairs, where the exports drop on the lane of the uranium-235 (an odd number of ore machines adds one curve tile under the last machine). Most a minute of cells with the process: 41.48 on basic belts, 82.96 on fast, 59.22 and 120.8 with productivity modules 3 (6.3 and 12.6 without the process); 1 cell a minute is an ore machine and a pair, which make 2.3 cells.
- Left alone: uranium-238 as the product, and the uranium ammunition, which takes uranium-238 alone.
- `kovarex-enrichment-process` is not a recipe a player picks: it stays out of `config.recipes` (`spec/config_spec.lua` asserts it) and a new table in `config` (like `fluid_makers`) names it as the enrichment of `uranium-processing`.
- Whether it is unlocked follows `unlocked_for` of `recipe_tree.lua`: a force that has the recipe enabled and the game has the prototype; nothing without a force.

## Where it sits in the blueprint (draft; the tile geometry is fixed when it is drawn)

- The ore column is drawn as today in its one-product mode (`product_only`): one output inserter a machine set to uranium-235 on a plain product belt, and the excess inserter (uranium-238, no wire) always works, so all the uranium-238 rides the collector belt. Nothing in the ore column changes except that the standalone kind sets the mode.
- Under the last ore machine the collector belt steps from column 0 to column 1 (the ore belt's column, free there) and runs down the west side of the pairs as their feed belt; the tile of column 1 under the end of the ore belt is left empty, since the underground exit of the ore belt would put ore on it. The belt ends at the feed of the last machine. There are no chests (the owner's pair has none): what the pairs and a consumer do not take stays on the belt, which backs up, and the ore machines slow down until it moves; while no pair is seeded the belt backs up at once, which does no harm.
- The product belt runs on south along the east side of the pairs, where the exports drop on it.
- A pair is 7 rows, drawn by a new pure module `scripts/kovarex.lua` that `scripts/centrifuges.lua` calls when the build asks for pairs; the solver and the link tier are a planner module `scripts/planner/kovarex.lua`; the kind chooses between the two designs. The planner takes the uranium-238 a consumer needs a minute (0 standalone) so that commit 2 is wiring. The links are the best tier of inserter the force has, which has to move `43 x crafts a minute` (the 41 uranium-235 and the 2 uranium-238 of a craft); with none the request is refused with a message, not built slow (no silent fallback). The feeds and the exports are the slowest tier that can be set to an item and moves what they do.
- The messages say what the blueprint makes, the ore it takes, how many pairs there are and the seed (at least 40 uranium-235 into each machine of each pair; 160 into each pair, split between its two machines, to start it at full speed at once: a hand puts 148 at most into the input of a machine). New locale keys need a full Factorio restart.
- Limits of the repo: functions of about 25 lines and complexity 8, modules up to about 600 lines (`spec/conventions_spec.lua`).

## Build order

Commit 1: config table and the unlocked check; planner solver (specs by hand-computed counts, productivity on the extra only, whole pairs, the maximum, the refusal); the layout of the pairs and the join with the column; the kind and the messages; the stand-in game (recipe with ignored amounts, the technology, the machines); the checks below; README, DEVELOPMENT.md, TYPES.md, feature-log, unverified.md. Commit 2: the cell takes its uranium-238 first (the excess inserter keeps its wire), the pairs' exports go onto the uranium-235 lane of the winding belt, the planner's consumer figure is used. The lane the exporters drop on has to be the uranium-235 lane: checked when it is built.

## Verification

- Planner and layout specs, as for the other kinds; `verify/run.lua` cases for the standalone at about five rates (no sweep of all rates) and `verify/hash.lua` to prove the old blueprints are identical. Done: environments `g` and `h` (the fast belts without and with modules of the first tier, with the recipe in the game) have 23 cases; all 2,137 pass, and the 2,114 older cases are identical to the commit before by hash.
- The validator checks that every entity with a circuit condition is on a wire network, of one colour (red or green), that a machine reporting its contents (`read_contents`) is on. That the machines of a pair are wired together, that the filters are set and that the condition names the item are held by the layout spec of the pair and the model (with the red wires cut, nothing is exported).
- The belt tracer follows a link (an inserter from a machine into another): the item it hands over has to be one the second machine eats, and it counts as seen by that machine's input inserters.
- A model spec (`spec/support/kovarex_pair_model.lua`, rules in kovarex-pair.md): conservation of the stock, one export a craft (1 + p with productivity), full speed at stock 160, the ramp from a seed, a full product belt that clears, the outputs filling up when nothing leaves, the limit of the feeds and the hand of the exports, and whether the pair can stop for good. The model reads the threshold, the limit, the links, the hands and the tiers from the generated entities, so the blueprint and the model cannot drift apart. It proves the logic of the circuits and the loop, not that Factorio accepts the blueprint.
- In game (listed in `unverified.md`): the owner has seen the first generated blueprint work seeded with 40 and with 160 (2026-12-18), and a pair of the redesign built by hand run for over 20 minutes at 64 times the speed, seeded with 40 in each machine (2026-12-19). Left: the reading holds at about 160, one export a craft, productivity modules, a full product belt stalls and recovers, and a long run.

## Risks

- The model uses what the owner reported on 2026-12-17 and 2026-12-18 (a hand puts 148 into an input and inserters stop at 80, a stack inserter going over by what it holds; an output holds twice what a craft makes, and a machine with a full output takes nothing from an inserter until it holds one less; uranium-238 taken before uranium-235; no circuit delay); the long run of the whole loop has not been seen in game.
- The stock is locked in the machines: 160 for each pair. A pair seeded with 40 in one machine lets out its first uranium-235 after about 104 minutes and is at full speed from about 82 (with bulk links; 43 minutes with 40 in each machine, at full speed at once). A starved pair gains a third of the uranium-238 it gets a minute, so from 40 in each machine it lets out its first uranium-235 after 52 minutes on 4.965 a minute (a lone ore machine and its pair) and after 432 on 0.5864 (the pair of a fuel cell of 1 a minute, the least); seeded with the 160 (80 and 80) it exports as soon as it gains one.
- The ore machines slow down when the pairs (and the consumer) eat less of the uranium-238 than they make, since there are no chests. The plan counts it, as the lesser of the two limits, but the ore it names is that of ore machines at full speed, a little more than they take then, and nothing of the uranium-238 is made for the player. The pairs along the belt take in turn, so the first ones run at full speed and the last ones get what is left; a pair that gets none idles, holding its seed.
- The seed is put in by hand and a hand puts 148 at most into an input, so the 160 that start a pair at full speed have to be split between its two machines; the model refuses a seed above 148 in one.
- A pair cannot stop for good with the limits the owner measured: a machine refuses an inserter at 82 uranium-235 in its output and takes again at 81, so two machines that wait for each other hold 164 between their outputs, above the stock of 160, and the exports open it. The margin is 4 items, held by a spec (the stock must stay below two full outputs: a larger stock, or a machine that refuses with less in its output, would need a chest in each link, 9 rows a pair). See kovarex-pair.md.
- Height: 162 rows at the most of a basic belt, up to 773 rows with express belts and modules (see the table of rates).
- A rate is built with whole machines, so a blueprint can make more than asked (1.69 for 1 a minute from an ore machine and a pair, 2.3 cells for 1 cell a minute); the ore column alone would need many more machines than one belt feeds.
