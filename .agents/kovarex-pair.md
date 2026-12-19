# Kovarex pair: the design and the model that checked it

Status 2026-12-19: built (`scripts/kovarex.lua`, feature 5cw, and 5cx for the fuel cell) in the design of the owner's hand-built pair (feature 5cz), and checked with a tick model of the pair (`spec/support/kovarex_pair_model.lua`, rules at the end), which reads the pair from the entities the generator builds. The owner's pair ran for over 20 minutes at 64 times the game's speed, seeded with 40 uranium-235 in each machine, without trouble: at times only one of its two machines runs, which never slows the pair down since it resolves itself before the uranium-238 backs up. Earlier, on 2026-12-17 and 2026-12-18, the owner measured the limits of a machine (below) and saw the first design of the pair work seeded with 40 and with 160. Not seen yet: the exports for a long run, productivity modules, a full belt of the product, and a starved pair (one that the belt brings less uranium-238 than it eats; feature 5da, below). The same pairs are in the column of the uranium fuel cell, where the belt of the product carries the uranium-238 on its other lane and the cell takes from it. The plan around it (scope, rates, commits, checks) is in [kovarex-plan.md](kovarex-plan.md).

## Why a pair

A Kovarex machine must find 40 uranium-235 in its input the moment a craft ends, and it gives back 41 (more with productivity) and 2 uranium-238. A machine cannot feed itself with an inserter, so two machines hand each other everything they make: A's output goes into B's input and B's into A's, both items. The only circuit that decides what leaves is the export: items leave the pair only while it holds more than the stock it needs to run, so the catalyst never leaves and exactly the surplus (1, plus the productivity extra) does.

## Entities of a pair

Seven rows: machine A (3), a gap row, machine B (3), facing north like every column of machines. Machines 3 x 3.

| What | Where | Settings |
|---|---|---|
| Machine A and B | columns 3 to 5 | recipe `kovarex-enrichment-process`, the planned modules, `read_contents = true`, `include_in_crafting = true` |
| Link A to B, link B to A | gap row, the two outer tiles (the middle tile holds a pole) | set to no item, no circuit, no wire; the left one takes from A (direction north) and puts into B, the right one the reverse (direction south) |
| Feed, one per machine | west side, column 2, picks up from the belt in column 1, in the middle row of the machine | no filter (the belt carries uranium-238 only), `circuit_enabled`, condition `uranium-238 < 10`, a green wire to its own machine and to nothing else |
| Export, one per machine | east side, column 6, in the row next to the gap, drops on the product belt in column 7 | set to uranium-235, a hand of one item (`override_stack_size = 1`), `circuit_enabled`, condition `uranium-235 > 160` |
| Wires (red) | A to B, A to its export, B to its export | the two machines' signals add on one network: the stock of the pair |
| Pole | the middle tile of the gap row, one for each pair | wired to the pole of the pair before it (a wire of 7 tiles) |

The belt of the excess comes down column 1 and ends at the feed of the last machine (row 5 of the last pair): there are no chests and nothing is put back on the belt. The links are the best tier of inserter the force has (bulk inserters): they move what a machine makes of both items, 43 a craft each way, the most any inserter of a pair moves. The feeds and the exports are the slowest tier that can be set to an item and moves what they do (about 3 uranium-238 a craft for a feed, 1 uranium-235 for an export). The feed and the export of a machine stand in the two rows of it nearest the gap or the middle row, so the one pole in the middle of the gap row (a small pole reaches two tiles each way) powers all of them and the links.

## The rule

- Links run free. They only move items; they cannot change what the pair holds. An inserter set to no item takes the uranium-238 out of an output before any uranium-235, and only an item that the other machine wants then.
- A feed works while the uranium-238 its machine holds, counting the craft that is running (`include_in_crafting`: the 5 it eats), is below 10, which is two crafts' worth. While a craft runs that leaves room for 5 more in the input; with no craft running the input takes 10. The feed reads its own machine alone: on one network for the whole pair each machine would be held back by the other's uranium-238.
- An export works while the pair's uranium-235 reading (input + output + the 40 in crafting, of both machines) is above 160, and takes one item a swing: its hand is one, so that it takes the one that is gained and not more. An item in an inserter's hand is not read, so the reading is a little under the truth, which only delays an export.
- The stock is 160 = 4 batches of 40 uranium-235: two crafts running (80) and two batches waiting in the input buffers or on their way, so a machine finds its next 40 when it ends a craft. Below the stock the pair runs slower (see the results); above it, the extra is exported at once. 160 is the one rule for every pair.
- Each craft adds 1 (and 1 on the craft that fills the productivity bar) to the stock, which the exports take away: measured at exactly 1.000 exports a craft, 1.19 to 1.21 with a productivity bonus of 0.2.
- The machines are not told to wait: while the product belt is full, the exports stop, the stock grows a craft at a time, and when the belt clears the backlog leaves.

## The limits of a machine (measured by the owner, 2026-12-18)

- A hand puts at most 148 of an item into the input of a machine (the same for both items).
- Inserters stop putting an item into an input once it holds the ingredients of two crafts: 80 uranium-235 and 10 uranium-238. An inserter that holds several goes over it by what it holds: a stack inserter with a hand of 12 puts all 12 in at 79, which makes 91 (the same for the uranium-238).
- The output holds at most about twice what a craft makes of each: 82 uranium-235 and 4 uranium-238. A craft that does not fit waits.
- A machine whose output is at its most takes nothing from an inserter, even with an empty input, and takes again once one item is gone: it refuses at 82 uranium-235 and takes at 81.

## Can the pair stop for good?

No, with those limits. Two machines can wait for each other: each one's output is full, each link needs the other machine to take, and the exports open only while the pair holds more than the stock. A full output does not clear by itself, so the exports are the only way out, and they can open it when the two outputs together hold more than the stock. Two full outputs hold 164 against a stock of 160, so a pair whose machines both stand at the most is above the stock and its exports take from them: the margin is 4 items. `spec/kovarex_pair_model_spec.lua` checks that the stock is below what two full outputs hold, and that the model's pair never stops for good with the measured limits: bulk and fast links, two sets of productivity modules, four seeds, a full belt of the product for none or 30 minutes (32 runs), and with the drop rule read both ways (below).

The margin depends on the level at which a machine refuses, which the owner measured at the most (82). If a machine refused with less in its output, the model finds pairs that stop for good: at 41 even plain machines stop within the first two minutes, at 42 productivity modules stop a pair once the belt of the product has been full. The way out for a lower level would be a chest in each link (machine, inserter, chest, inserter, machine, the chest read by the circuit with the machines), so that an output always drains and no two machines wait for each other: the pair would be 9 rows tall instead of 7. Not built, since it is not needed.

There is a second way to stop, with plain links. A link that holds a uranium-238 for a machine whose input has come to the limit of 10 cannot drop it if the limit is also a limit on dropping (the owner has measured the limit for taking up an item; whether it stops a drop is not known, the model runs both). With a plain link the model finds a pair that stops that way: seeded with 100 in one machine and 0 in the other, it stops after 21 minutes with that link holding the uranium-238 and the other machine's output full of the uranium-235 the first one lacks. Bulk and fast links never do, in any run, and nothing stops if the drop ignores the limit. That is why the links are the best tier the force has.

## The uranium-238

Each craft eats 5 and gives 2, so a machine takes 3 a craft from the belt. The two it gives go with the uranium-235 by the link to the other machine, which crafts from them, so the byproduct never goes back on the belt and the belt is only ever taken from. A feed tops a machine up to the limit of 10 (counting the craft that is running) from the belt: about 5 are in an input while a craft runs. What the pairs and the step that takes the uranium-238 (the cell) do not take stays on the belt of the excess, which fills, and the ore machines slow down until it moves: no chest takes it.

A pair need not get the 6 a minute it eats at speed 1 (feature 5da): the ore machines and the cell may leave it less, and the planner builds pairs for that (`.agents/kovarex-plan.md`). The feeds then wait for the belt, and the pair crafts a third of the uranium-238 it is brought (a craft eats 3 net) and lets out what it gains. The model, with a belt that brings a number of uranium-238 a minute (`supply`), gives 2 crafts and 2 exports a minute at 6, 1.65 at 4.965 (what a lone ore machine makes), 1.0 at 3 and 0.2 at 0.6, never stops for good while the belt brings any, and holds up to 10 uranium-238 in an input (the feed tops up an idle machine to the limit, against 5 with a full belt). The pairs along the belt take in turn: the first are fed first and the last get what is left, which the model, of one pair, does not play.

## The seed

The player puts uranium-235 into the inputs of the machines of each pair by hand. A hand puts at most 148 into one input (the model refuses a seed above it), so the 160 that start a pair at full speed do not fit into one machine: they are split between its two machines (80 and 80, say; inserters then keep the inputs at 80 or a little more). The least that starts both machines of a pair at once is 40 in each, which is how the owner's pair ran; 40 in one machine only also works, but one machine runs alone while the stock grows.

| Seed (upper machine + lower machine) | Full speed from, first export at (minutes): bulk links; plain links |
|---|---|
| 40 + 0 | 82 and 104; 124 and 136 |
| 40 + 40 | 1 and 43; 51 and 59 |
| 60 + 0 | 42 and 73; 84 and 96 |
| 80 + 0 | 1 and 43; 54 and 59 |
| 100 + 0 | 1 and 32; stops after 21 minutes (see above) |
| 120 + 0 | 1 and 21; 10 and 24 |
| 60 + 60 | 1 and 22; 18 and 26 |
| 100 + 20 | 1 and 22; 19 and 26 |
| 148 + 0 | 1 and 7; 1 and 8 |
| 80 + 80, 100 + 60 or 148 + 12 (160) | full speed at once, the first export within the first minute |
| 100 + 100 | the same; what is above 160 is exported at once |
| 39 or less | nothing happens: a craft takes 40 |

With two productivity-3 modules the times are a few minutes later (40 + 40: bulk links first export at 51, plain links at 65). From 40 in each machine the first 30 minutes run at 1.87 crafts a minute with bulk links and 1.2 with plain ones, where one machine works while the other waits for its batch to arrive: the owner saw that, and it is why the links are bulk inserters.

The times of the table are for a pair that gets all the uranium-238 it eats. A starved pair gains a third of what it gets a minute, so the 80 it has to gain from 40 in each machine take longer: the first export comes after 52 minutes on 4.965 a minute, 85 on 3 and 432 on 0.5864 (bulk links); seeded with 160 it exports as soon as it gains one.

The message of a blueprint says the numbers: at least 40 into each machine of each pair, and 160 into each pair, split between its two machines, to start it at full speed. The stock stays in the machines for good.

## What the model says (plain inserter: swing 71 ticks, hand 1; fast: 25 ticks, hand 1; bulk: 25 ticks, hand 5)

| Case | Result |
|---|---|
| Stock 100 / 120 / 140 / 160, bulk links, seeded with half of it in each machine | 95 % / 95 % / 97.5 % / 100 % of full speed: a machine waits a few seconds for its partner's batch every cycle |
| The same with plain links | 60 % / 70 % / 80 % / 100 %: a plain link needs 51 seconds of the 60 for the 43 items of a craft |
| Stock 160, any tier, seeded with the 160 | 99 to 100 % at once; the links' time hides behind the batch that waits in each input |
| Machines at speed 0.7 with two productivity-3 modules, stock 160 | 1.4 crafts a minute and 1.19 to 1.21 exported for each |
| Exports with a hand of 3 and no override | the exports take more than is gained: the pair holds 158 and runs at 99 %; with a hand of 1 it holds its 160 |
| Green wires cut | the feeds read nothing, so they work always: an input takes up to 10 uranium-238 instead of 5; the speed does not change |
| Feeds and exports on one network | each feed reads both machines' uranium-238 and holds back too much: 97.5 % of full speed |
| Belt brings 6 / 4.965 / 3 / 0.5864 uranium-238 a minute, seeded with 160 | 2.0 / 1.65 / 1.0 / 0.2 crafts a minute, one export for each craft; a third of what the belt brings |
| Red wires cut | nothing is exported and the stock grows without end |
| Product belt full for 60 minutes, then clear | crafts keep full speed while it is full, and the backlog (120 items) is exported within the hour after |
| Product belt full for 300 minutes, then clear | back to 100 % and 2.0 exports a minute at the end of the run, no deadlock |
| Nothing leaves for 300 minutes | each output ends at 82 uranium-235, the machines stop with 40 uranium-235 in each input, and the pair holds 324, so the exports open it when the belt takes the product again |

## What the model does not know (check in game first)

Known from the owner (2026-12-18, 2026-12-19): the limits of a machine (above); an inserter takes all the uranium-238 out of an output before any uranium-235; circuits read exactly and at once; filters always survive copy and paste, and wires do when both ends are copied together (a pair's wires join entities of one pair, so they are); a pair of this design, built by hand, seeded with 40 in each machine, ran for over 20 minutes at 64 times the speed. The model uses the limits above, and its ramps are the same as before with them.

- Whether the limit of 10 uranium-238 in an input also stops an inserter that has the item in its hand from dropping it (the model runs both readings; neither stops a pair with bulk links).
- The level at which a machine refuses for the uranium-238 (4 is the output's most, taken from the same rule; the 82 and 81 were measured for the uranium-235).
- What happens when two exports start in the same tick (both can take an item, which lowers the stock by one for a craft).
- The inserter swing time for hands of more than one item (the model swings a bulk inserter in the 25 ticks of its rotation speed, with a hand of 5).

A long run of the built pair with productivity modules and a belt of the product that fills up and clears is the check that is left.

## The model (`spec/support/kovarex_pair_model.lua`, specified in `spec/kovarex_pair_model_spec.lua`)

The module reads a pair off its entities (`model.read_pair`): where each inserter picks up and drops (the tile each way; a tile no machine covers is the belt of the excess to the west or the belt of the product to the east), its filter, its hand (the override a blueprint gives it, else what its tier moves), its condition (the uranium-235 above a number, or the uranium-238 below one) and which machines report to the wire networks it is on (the wires of one colour that meet are one network; an entity on a wire of each colour is on both), so the blueprint and the model cannot drift apart. It plays out every tick in which something changes and jumps over the ticks in between (`every_tick = true` plays them all; the spec checks that the two give the same). The rules:

- Ticks. A machine has input and output of each item, a crafting flag, ticks left and a productivity bar. It starts when its input holds 40 uranium-235 and 5 uranium-238 (takes them at once), and 60 s / speed later puts 41 (+1 when the bar reaches 1: the bar gains the bonus a craft) uranium-235 and 2 uranium-238 in its output. A craft cannot end while an output would pass twice what a craft makes (82 and 4).
- An inserter drops into an input only while it holds less than the ingredients of two crafts (80 and 10), all that it carries at once (so a hand of 12 can make 91), and nothing into a machine whose output holds the most of an item (82 and 4, or the level a run gives, `refuse_output_at`). With `drop_ignores_limit` an inserter that already holds the item drops it though the input has come to the limit. A hand seeds up to 148.
- An inserter is idle, going, dropping or coming back. Idle: if its condition holds, and there is an item it may take (its filter, else uranium-238 then uranium-235) in the source and room for it in the target, it takes up to a hand of them. Going takes half a swing (`1 / rotation_speed` ticks), then it drops what fits, waits holding the rest, and comes back in the other half.
- The condition is checked only when idle. The reading is the sum, over the machines on the networks of the inserter that report their contents, of the item in input, in output and, for a machine that is crafting and counts it, the ingredients of the craft (40 uranium-235, 5 uranium-238).
- Feed: an endless belt of uranium-238, or with `supply` a belt that brings that many a minute (whole items, which wait on the belt until a feed takes them). Export: an endless sink (it can be closed for a time, for the full belt).
- Measure the last 60 minutes of a run: crafts, exports, lowest and highest reading, the first minute with an export, and the first minute from which 10 minutes of crafts reach 95 % of the ideal.
