# Kovarex enrichment process: the plan

Status 2026-12-18: planned with the owner (decisions of 2026-12-17). Commit 1 (the standalone uranium processing, feature 5cw) is built and checked by the specs, the model and `verify/`, and the owner has placed it in the game (seeded with 40 and with 160 it works); commit 2 (the uranium fuel cell) is not started. The design of one pair of machines, with the model that checked it, is in [kovarex-pair.md](kovarex-pair.md).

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

The plan for a rate is the fewest machines n + 2P (ore machines and pairs) with n x ore uranium-235 + 2P x Kovarex uranium-235 at least the rate, 2P x uranium-238 eaten at most n x uranium-238 made, n at most what one belt feeds, P at least 1. Pairs are whole: a lone machine cannot feed itself.

The most one belt of ore gives (whole pairs; stock locked in the machines is 160 for each pair, the seed at least 40). The numbers are those the generator gives (the stand-in game of the specs):

| Belt | No modules: ore machines + pairs, uranium-235 a minute | Two productivity-3 modules on every machine (speed 0.7, +20 %) | Ore column alone today (no modules / modules) |
|---|---|---|---|
| basic | 18 + 14, 28.63 (stock 2,240) | 25 + 24, 41.05 (stock 3,840) | 0.63 / 0.73 |
| fast | 36 + 29, 59.26 (stock 4,640) | 51 + 50, 85.49 (stock 8,000) | 1.26 / 1.49 |
| express | 54 + 44, 89.89 (stock 7,040) | 77 + 76, 129.94 (stock 12,160) | 1.89 / 2.26 |

Machines for a rate on a basic belt (no modules | modules): 1 a minute: 2 ore + 1 pair (makes 2.07) | the same (1.74); 5: 4 + 3 pairs | 4 + 3; 10: 7 + 5 | 7 + 6; 20: 13 + 10 | 13 + 12; 30: over the most (28.63) | 19 + 18 (30.80). The ore column alone needs 29, 143 and 286 machines for 1, 5 and 10 a minute without modules, and makes at most 0.63. The tallest blueprints, measured: 156 rows on basic belts (633 entities), 317 on fast belts, 474 on express belts, and 768 rows (3,085 entities) on express belts with the modules.

## Scope

- Commit 1, standalone uranium processing with uranium-235 as the product (the default pick): when the force has the recipe enabled the machines are the ore column plus pairs. With no force, or without the recipe, the old design is built, unchanged (hash-checked, as the other early-game fallbacks).
- Commit 2, the remaining recipes: the uranium fuel cell, the one other recipe that takes uranium-235 from the centrifuge block and has uranium-238 in excess. The cell takes its 19 uranium-238 a craft first and the pairs get what is left.
- Left alone: uranium-238 as the product, and the uranium ammunition, which takes uranium-238 alone.
- `kovarex-enrichment-process` is not a recipe a player picks: it stays out of `config.recipes` (`spec/config_spec.lua` asserts it) and a new table in `config` (like `fluid_makers`) names it as the enrichment of `uranium-processing`.
- Whether it is unlocked follows `unlocked_for` of `recipe_tree.lua`: a force that has the recipe enabled and the game has the prototype; nothing without a force.

## Where it sits in the blueprint (draft; the tile geometry is fixed when it is drawn)

- The ore column is drawn as today in its one-product mode (`product_only`): one output inserter a machine set to uranium-235 on a plain product belt, and the excess inserter (uranium-238, no wire) always works, so all the uranium-238 rides the collector belt. Nothing in the ore column changes except that the standalone kind sets the mode.
- Under the last ore machine the collector belt steps from column 0 to column 1 (the ore belt's column, free there) and runs down the west side of the pairs as their feed belt; the tile of column 1 under the end of the ore belt is left empty, since the underground exit of the ore belt would put ore on it. The unloader inserters and chests move to its end under the last pair and take only the overflow: what the pairs do not eat, and all of it while no pair is seeded (the belt then backs up and the ore machines stop, which does no harm).
- The product belt runs on south along the east side of the pairs, where the exports drop on it.
- A pair is 7 rows, drawn by a new pure module `scripts/kovarex.lua` that `scripts/centrifuges.lua` calls when the build asks for pairs; the solver and the link tier are a planner module `scripts/planner/kovarex.lua`; the kind chooses between the two designs. The planner takes the uranium-238 a consumer needs a minute (0 standalone) so that commit 2 is wiring. The link tier is the slowest tier that can be set to an item and moves `41 x crafts a minute`; with none the request is refused with a message, not built slow (no silent fallback).
- The messages say what the blueprint makes, the ore it takes, how many pairs there are and the seed (at least 40 uranium-235 into one machine of each pair; 160 into each pair, split between its two machines, to start it at full speed at once: a hand puts 148 at most into the input of a machine). New locale keys need a full Factorio restart.
- Limits of the repo: functions of about 25 lines and complexity 8, modules up to about 600 lines (`spec/conventions_spec.lua`).

## Build order

Commit 1: config table and the unlocked check; planner solver (specs by hand-computed counts, productivity on the extra only, whole pairs, the maximum, the refusal); the layout of the pairs and the join with the column; the kind and the messages; the stand-in game (recipe with ignored amounts, the technology, the machines); the checks below; README, DEVELOPMENT.md, TYPES.md, feature-log, unverified.md. Commit 2: the cell takes its uranium-238 first (the excess inserter keeps its wire), the pairs' exports go onto the uranium-235 lane of the winding belt, the planner's consumer figure is used. The lane the exporters drop on has to be the uranium-235 lane: checked when it is built.

## Verification

- Planner and layout specs, as for the other kinds; `verify/run.lua` cases for the standalone at about five rates (no sweep of all rates) and `verify/hash.lua` to prove the old blueprints are identical. Done: environments `g` and `h` (the fast belts without and with modules of the first tier, with the recipe in the game) have 23 cases; all 2,137 pass, and the 2,114 older cases are identical to the commit before by hash.
- The validator checks that every entity with a circuit condition is on a wire network that a machine reporting its contents (`read_contents`) is on. That the machines of a pair are wired together, that the filters are set and that the condition names the item are held by the layout spec of the pair and the model (with the wires cut, nothing is exported).
- The belt tracer follows a link (an inserter from a machine into another): the item it hands over has to be one the second machine eats, and it counts as seen by that machine's input inserters.
- A model spec (`spec/support/kovarex_pair_model.lua`, rules in kovarex-pair.md): conservation of the stock, one export a craft (1 + p with productivity), full speed at stock 160, the ramp from a seed, a full product belt that clears, the outputs filling up when nothing leaves, and whether the pair can stop for good. The model reads the threshold, the links and the tiers from the generated entities, so the blueprint and the model cannot drift apart. It proves the logic of the circuits and the loop, not that Factorio accepts the blueprint.
- In game (listed in `unverified.md`): the owner has seen the first generated blueprint work seeded with 40 and with 160 (2026-12-18). Left: the reading holds at about 160, one export a craft, the uranium-238 comes back to the belt, productivity modules, a full product belt stalls and recovers, and a long run.

## Risks

- The model uses what the owner reported on 2026-12-17 and 2026-12-18 (a hand puts 148 into an input and inserters stop at 80, a stack inserter going over by what it holds; an output holds twice what a craft makes, and a machine with a full output takes nothing from an inserter until it holds one less; uranium-238 taken before uranium-235; no circuit delay); the long run of the whole loop has not been seen in game.
- The stock is locked in the machines: 160 for each pair. A pair seeded with 40 in one machine lets out its first uranium-235 after about 135 minutes and is at full speed from about 122 (57 minutes with 40 in each machine).
- The seed is put in by hand and a hand puts 148 at most into an input, so the 160 that start a pair at full speed have to be split between its two machines; the model refuses a seed above 148 in one.
- A pair cannot stop for good with the limits the owner measured: a machine refuses an inserter at 82 uranium-235 in its output and takes again at 81, so two machines that wait for each other hold 164 between their outputs, above the stock of 160, and the exports open it. The margin is 4 items, held by a spec (the stock must stay below two full outputs: a larger stock, or a machine that refuses with less in its output, would need a chest in each link, 9 rows a pair). See kovarex-pair.md.
- Height: 156 rows at the most of a basic belt, up to 768 rows with express belts and modules (see the table of rates).
- A rate is built with whole pairs, so a blueprint can make a little more than asked (2.07 for 1 a minute); the ore column alone would need many more machines than one belt feeds.
