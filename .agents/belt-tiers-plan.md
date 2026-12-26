# Belt tiers for each place

Decision (owner, 2026-12-26): the belt, splitter and underground belt of a blueprint should not be one tier for the whole blueprint. A belt that carries little (the output of an intermediate product on one lane, or a belt after a splitter in the input band) may be a slower tier than the best the force has, so that the best belts are used only where the flow needs them. The choice is a policy (`belt`, see "Policies: how the generator chooses" in DEVELOPMENT.md); the default stays the best tier everywhere, so no blueprint changes until a policy says otherwise.

## The rule

A tile of belt must carry at least the flow expected at that tile: its tier's lane capacity (`throughput.lane_items_per_minute(belt_speed)`) is at least the flow on its busiest lane. Tiers do not have to go in one direction along a belt: a slower tier after a faster one is correct when the flow after it is lower, as it is after a splitter that sends part of a belt out. What a policy cannot do is choose a tier whose lane carries less than the flow. The generator enforces that by offering the policy only the tiers that carry the flow of the place (a policy never changes what is possible), so no policy can produce a belt that throttles the blueprint.

A tier is a belt, a splitter and an underground belt researched together (README assumption), so a segment that changes tier changes all three names, and an underground belt entrance and exit of a pair are always the same tier (undergrounds of different tiers do not connect).

## How belts are chosen today

- One tier for the whole job: `game_data.chosen_belt_tier` gives `names.belt`, `names.splitter`, `names.underground` and the speed (`job.belt_speed`), with the recipe and the rate asked for as context.
- The planner's lane capacity comes from that one speed (`lane_items_per_minute` in every stage request), and so do the inserter rates (an inserter that drops several items waits for the belt to move: `throughput.inserter_ticks_for` and `inserter_items_per_minute` take the belt speed).
- The input band packs the leaves onto trunks by what a lane carries (`feeds.plan(leaves, lane_items_per_minute)`, `fits`), and its undergrounds are limited by the reach of the one underground belt (`input_options.underground_reach`, `inputs.MIN_REACH`).
- The layout names belts from the shared names: each column of a chain gets its own names table (`chain.columns_of`), and the belt between two columns is drawn once, shared (`share_belt`), but all of those tables hold the same belt names. The input band (`scripts/inputs.lua`) draws belts, splitters and undergrounds from the names it is given.

## Where a belt can have a tier of its own, and the flow there

1. **The belt between two columns of a chain** (a supplier's output belt, the next column's input belt a, b or c, a woven belt, the two belts of a split output). The flow is what the supplier's plan makes: `output_per_minute`, on one lane or two. One tier for the whole belt: the flow of its busiest tile, the end of the column. (A winding output belt fills as it passes the machines, so its first tiles carry less. A tier for each stretch of a belt is a later step; it is not planned here.)
2. **The product belt of the last column.** The same, for the rate asked for.
3. **The input band**, which is where the splitters are. A bus has a splitter above every feeder but the last; a trunk has a splitter at each leaf but the last. After a splitter the belt carries the demand of the leaves beyond it (`trunk.demand` summed over the leaves that remain): not half, since a leaf's belt takes only what its leaf eats, and the rest goes on. The flow of each tile of a trunk and of each bus is therefore known from the leaves' feeds, which the planner already computes. The pure belts the player brings in are theirs: the first tile at the edge of the blueprint takes the tier of its flow.

Belts that carry a fluid or no flow (pipes, a belt that ends in chests) are not part of this.

## Found before starting phase 1

- **The layout finds belts by name.** `arcs.lua` (where a block puts its items out, where a final column's input belt ends), `column_tree.lua` (turning a final column's input belt north), `builder_belts.lua` (turning the shared belt for a fuel weave) and `inputs.footprint` (a splitter covers two tiles) compare an entity's name with the one shared `names.belt`, `names.underground` or `names.splitter`. A belt drawn with another tier's name would be missed by every one of them, silently. So the layout first asks `belt_names.is_belt`, `is_underground` and `is_splitter` (scripts/belt_names.lua), which know every tier in use (`names.tiers`); with one tier they answer as the comparisons did. This is done, with the golden file unchanged.
- **A column draws more than one belt.** The builder of a column draws its output belt, but also, for the first column of a chain, its input belt (the leaf's belt from the band), and for a column with woven or split belts the belts of its input side, which carry other flows. So the builder's belt name cannot simply be replaced by a tier for the output belt: the output belt, the input belt and the woven belts each need a name of their own.
- **The planner can stay at the best tier.** The planner takes one lane capacity for the tree and copies it to every stage. If each belt's tier is chosen so that its flow fits, the design the planner chose at the best tier stands, and only the inserter rates, which `kinds/belts.lua` already builds for each stage, need the real belt speeds (the speed of the slowest belt a stage takes from or drops on). The flow of a belt is what its stage makes for the rate asked (`output_per_minute`), which does not depend on the inserters, so the loop of this section is a check that the final plan's flows still fit, rarely a second planning.
- **Adaptive tiers leave the most unchanged.** The tier is chosen for the rate asked, so the most a blueprint can make is that of the best tier: a policy that asks for slower belts never lowers what a recipe can make.

## Phase 1: the belts between the columns

The inserter rates depend on the belt speed, and the belt tier depends on the flow, which depends on how many machines the plan uses, which depends on the inserter rates. The way through that circle:

1. Plan as today, with every belt at the best tier.
2. For each belt of a chain, ask the policy for a tier among those whose lane carries the flow of the plan.
3. Plan again with each stage's inserter rates counted with the speeds of the belt it takes from and the belt it drops on (today one `belt_speed` serves both), and check that every belt's flow is still within its tier. A belt that no longer is gets the next tier up and the plan is made again. Tiers only go up in this loop, so it ends after at most (tiers x belts) passes; in practice one.

The planner's requests carry the speed (and lane capacity) of the stage's input and output belts instead of one job-wide number. The layout takes, for each column, the names of its input belt and of its output belt (as `StageLayout.inserter_names` carries the inserters of a column), and the belt between two columns is drawn with one tier, that of the belt.

Open: how the tiles where the tier of an incoming belt differs from that of the next one are drawn. A belt tile of one tier that feeds a tile of another is a plain belt-to-belt join and needs no entity, as long as the flow fits the slower; an underground belt cannot be the join between two tiers, so a pair of undergrounds stays inside one belt's tier (the weave of the input belts a, b and c under a column passes each belt under the others, so each pair has the tier of its own belt, and the reach of that tier, which the weave's rules assume to be at least `layout.WEAVE_REACH`: to be checked for the slowest tier of the game).

## Phase 2: the input band, after each splitter (stretch)

For each trunk and each bus, the segments between splitters get the tier the policy chooses among those that carry the demand of the leaves beyond that segment. A splitter takes the tier of the belt that enters it (its two outputs carry no more than its input). The packing of leaves onto trunks (`feeds.plan`) is done by the best tier's lane, which is a capacity every segment is at least as slow as only where its flow is smaller, so downgrading the tail never overfills a segment. The undergrounds of the band take the tier of the belt they carry, and their reach must be at least `inputs.MIN_REACH` (3) for every tier the game has.

The mixers (two pure belts side-loading one lane each): each feeder's turn into the head of the trunk takes the feeder's tier, the head tile the tier of the first segment of the trunk.

## What is built

- **Phase 1, the belts of the columns.** Every belt a column draws is labelled (`out`, `a`, `b`, `fuel`, `Builder:belt_names`) and drawn with the tier its column was given for that label (`StageLayout.belt_tiers`). The policy gives a tier to: the output belt of each step made in a column (`StageData.belt_tier`; it is the input belt of the column after it); the input belts a and b of a step fed raw items (`StageData.input_tiers`, from what `stage_feeds` says each takes); and, when a step's output is split on two belts, the two belts the next column takes from below (the supplier's tier). A step whose product goes to a machine that burns fuel carries the fuel on the free lane, so the flow its belt must carry is the larger of the product and that fuel. The plan is made again with each step's inserters counted at the slowest belt it takes from or drops on (`StageData.belt_speed`), and a belt the new plan overfills goes back to the blueprint's tier (`belt_tiers.refine`, at most six passes).
- **Phase 2, the input band.** `scripts/band_flows.lua` says what each segment carries on its busiest lane (a belt of one item on both lanes carries half of it on each lane; a trunk with two items has one on each lane; after a splitter, what the leaves beyond it take), and `inputs.lua` draws each segment with the tier the policy gives that flow (`InputOptions.tier_for`, set by `belt_tiers.refine`): the belts the player brings in and the bus segments between its splitters, each feeder, the mixer, each segment of a trunk, and the belt that comes down to each leaf with its undergrounds under the trunks. A splitter has the tier of the belt that goes into it.
- **Names.** `names.tiers` is one list of every tier a blueprint uses (the blueprint's first), shared by every column, so `belt_names` finds a belt, an underground belt or a splitter of any tier.

- **The belts between two blocks.** The belt a block's last column does not draw (the arcs of `arcs.lua`, and the risers that take the products up to the machines of a final column) has the tier the policy gave that column's output (`bpgen.StageLayout.belt_tiers.out` of the last step of its column); the part of a belt that several products ride (the arc after the lane gadget, and the riser) has the fastest of their tiers, since it carries what each puts on its lane, and the blueprint's when one of them has none of its own. The belts that go on from a leaf's descent in the band down to its block (`add_chain_descents`, `fuel_tails`, `shared_band` descents) have the leaf's tier.
- **The belt of fuel of a step built wide** that eats what another step makes: `StageData.input_tiers.fuel`, from the step's fuel (all of it on one lane, which no belt carries more than).

- **The input weave** (`geometry.weave`, belts a, b, c and the fourth, d): every tile of the plan says which belt it is of (`bpgen.WeaveTile.belt`, set where the tile is made: `weave_belt_a.lua` makes belt a, `weave.lua` b and c, `weave_gap.lua` d), and `Builder:add_input_weave` draws it, with its splitters and undergrounds, with the tier of that belt. The flow of a belt is the largest of the items that ride it (`plan.belts`), each as much as the step that makes it makes, or the step takes of a raw item (`belt_tiers.woven_flows`); a belt with an item whose amount is not known keeps the blueprint's tier. One tier along the whole belt, from its head, which carries the most; a stretch after a tap carries less but is not slowed (a tier for each stretch is not planned). Entrances and exits pair up within one belt (`spec/weave_spec.lua`), so an underground pair is never of two tiers.

Not done, and why: a step made in plants and one that keeps its product in chests keep the blueprint's tier. The kinds that use a recipe on belts for a part of theirs (the chains, the oil blueprints) draw it with the blueprint's tier and find its belts by that name (`belts_blocks`, `raw_start`, `product_end`); giving them tiers is a change to each of those.

## The policy

The belt policy's `choose(candidates, context)` gets the tiers that carry the flow, weakest first, and the place in `context`: the recipe and the rate asked for (today), and from phase 1 the kind of place (`chain`, `product`, `band`), the item, and `expected_rate`, the busiest lane's flow a minute. The default takes the last (the best), as now. A policy shipped with the generator, "the slowest tier that carries the flow", takes the first.

The unit of the choice for the window of 0.3 is the whole of the blueprint: one switch, "use the slowest belts that carry what they carry". Per-place choices are not planned.

## Checks

- With the default policy the golden file is unchanged (phase 1 and 2 both: the best tier carries every flow).
- Specs of the planner: the flow of each belt of a chain and each segment of a trunk, against hand-worked numbers; the loop of "plan, lower, check, raise" on a case where lowering a tier makes the inserters slower and a machine is added.
- Specs of the layout: a blueprint with two tiers keeps every underground pair in one tier, every splitter at the tier of its input, and the belt tracer (`spec/support/belt_tracer.lua`) follows both lanes through the join of two tiers.
- In the game: the "slowest that carries" policy builds basic belts for the low flows and the best for the high ones, the oracle finds no belt without a connection or an underground without its other end, and a flow test runs a blueprint of it to its first product.
- The inserter rates a blueprint is planned with are those of the belts it is drawn with, in busted (the numbers of `throughput`) and in the game (a flow run of a blueprint with a lowered belt reaches its product).

## Not planned

- A tier for each stretch of one belt (a winding output belt's early tiles, the middle of a trunk between two leaves).
- Choosing the tier by anything but the flow (cost, appearance).
- Slower undergrounds or splitters with faster belts: a tier is the three together.
