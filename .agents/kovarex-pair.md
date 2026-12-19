# Kovarex pair: the design and the model that checked it

Status 2026-12-18: built (`scripts/kovarex.lua`, feature 5cw) as designed here, and checked with a tick model of the pair (`spec/support/kovarex_pair_model.lua`, rules at the end), which reads the pair from the entities the generator builds. The owner placed it in the game the same day: seeded with 40 and with 160 it works, and the owner measured the limits of a machine (below), from which the model shows that a pair cannot stop for good. Not seen yet: the exports for a long run, productivity modules, and a full belt of the product. The plan around it (scope, rates, commits, checks) is in [kovarex-plan.md](kovarex-plan.md).

## Why a pair

A Kovarex machine must find 40 uranium-235 in its input the moment a craft ends, and it gives back 41 (more with productivity). A machine cannot feed itself with an inserter, so two machines hand each other their output: A's output goes into B's input and B's into A's. The only circuit is the export: items leave the pair only while it holds more than the stock it needs to run, so the catalyst never leaves and exactly the surplus (1, plus the productivity extra) does.

## Entities of a pair

Seven rows: machine A (3), a gap row, machine B (3), facing north like every column of machines. Machines 3 x 3.

| What | Where | Settings |
|---|---|---|
| Machine A and B | columns 3 to 5 | recipe `kovarex-enrichment-process`, the planned modules, `read_contents = true`, `include_in_crafting = true` |
| Link A to B, link B to A | gap row, the two outer tiles (the middle tile holds a pole) | set to uranium-235, no circuit; the left one takes from A (direction north) and puts into B, the right one the reverse (direction south) |
| Feed, one per machine | west side, column 2, picks up from the belt in column 1, in the row of the machine second from the gap | no filter (the belt carries uranium-238 only), no circuit |
| Return, one per machine | west side, column 2, in the row next to the gap, drops on the same belt | set to uranium-238, takes the byproduct out of the machine's output onto the belt, no circuit |
| Export, one per machine | east side, column 6, in the row next to the gap, drops on the product belt in column 7 | set to uranium-235, `circuit_enabled`, condition `uranium-235 > 160` |
| Wires (green) | A to B, A to its export, B to its export | the two machines' signals add on one network: the stock of the pair |
| Pole | the middle tile of the gap row, one for each pair | wired to the pole of the pair before it (a wire of 7 tiles) |

All inserters are of the slowest tier that can be set to an item and moves the flow (`tier_of`): the feed and return move about 3 uranium-238 a craft, the export 1, a link one batch of 41 a craft. The feed, return and export inserters stand in the two rows of their machine nearest the gap, so the one pole in the middle of the gap row (a small pole reaches two tiles each way) powers all of them and the links.

## The rule

- Links, feed and return run free. They only move items; they cannot change what the pair holds.
- An export works while the pair's uranium-235 reading (input + output + the 40 in crafting, of both machines) is above 160. An item in an inserter's hand is not read, so the reading is a little under the truth, which only delays an export.
- The stock is 160 = 4 batches of 40 uranium-235: two crafts running (80) and two batches waiting in the input buffers or on their way, so a machine finds its next 40 when it ends a craft. The model needs 150 for the weakest link (a plain inserter, one each way) to keep full speed and 3 batches (120) is not enough; 160 is the one rule for every pair. Below the stock the pair runs slower (see the results); above it, the extra is exported at once.
- Each craft adds 1 (and 1 on the craft that fills the productivity bar) to the stock, which the exports take away: measured at exactly 1.000 exports a craft, 1.19 to 1.21 with a productivity bonus of 0.2.
- The machines are not told to wait: while the product belt is full, the exports stop, the stock grows a craft at a time, and when the belt clears the backlog leaves.

## The limits of a machine (measured by the owner, 2026-12-18)

- A hand puts at most 148 of an item into the input of a machine (the same for both items).
- Inserters stop putting an item into an input once it holds the ingredients of two crafts: 80 uranium-235 and 10 uranium-238. An inserter that holds several goes over it by what it holds: a stack inserter with a hand of 12 puts all 12 in at 79, which makes 91 (the same for the uranium-238).
- The output holds at most about twice what a craft makes of each: 82 uranium-235 and 4 uranium-238. A craft that does not fit waits.
- A machine whose output is at its most takes nothing from an inserter, even with an empty input, and takes again once one item is gone: it refuses at 82 uranium-235 and takes at 81.

## Can the pair stop for good?

No, with those limits. Two machines can wait for each other: each one's output is full, each link needs the other machine to take, and the exports open only while the pair holds more than the stock. A full output does not clear by itself, so the exports are the only way out, and they can open it when the two outputs together hold more than the stock. Two full outputs hold 164 against a stock of 160, so a pair whose machines both stand at the most is above the stock and its exports take from them: the margin is 4 items. `spec/kovarex_pair_model_spec.lua` checks that the stock is below what two full outputs hold, and that the model's pair never stops for good with the measured limits: with plain and fast inserters, two sets of productivity modules, six seeds, and a full belt of the product for none, 30 or 60 minutes (72 runs).

The margin depends on the level at which a machine refuses, which the owner measured at the most (82). If a machine refused with less in its output, the model finds pairs that stop for good: with the level at 52 or less some runs stop once the belt of the product has been full for an hour (the stock then sits in the outputs); at 42 more do, with productivity modules (a bonus puts one more in both outputs of two machines that end a craft together) and with the machines seeded alike; at 41 even plain machines stop from the first minute. From 54 to 82 none of the 72 runs stops. The way out for a lower level would be a chest in each link (machine, inserter, chest, inserter, machine, the chest read by the circuit with the machines), so that an output always drains and no two machines wait for each other: the pair would be 9 rows tall instead of 7. Not built, since it is not needed.

## The uranium-238

Each craft eats 5 and gives 2, so a machine takes 3 a craft from the belt. The two it gives must leave its output or it stops once the output is full. Links set to uranium-235 carry only the catalyst; the return inserter puts the byproduct on the belt where any machine downstream can feed from it. An unfiltered link with no return inserter deadlocked in the model, and the state at the end shows why: the link from A to B stood holding a uranium-238 that B had no room for (B's feed had filled its slot while the link swung), with 89 uranium-235 queued in A's output behind it and B short of the 40 it needs. Links with a filter remove that race.

## The seed

The player puts uranium-235 into the inputs of the machines of each pair by hand. A hand puts at most 148 into one input (the model refuses a seed above it), so the 160 that start a pair at full speed do not fit into one machine: they are split between its two machines (80 and 80, say; inserters then keep the inputs at 80 or a little more). The least that starts a pair, 40, goes into one machine. The owner has seen a pair work seeded with 40 and with 160.

| Seed (upper machine + lower machine) | What the model shows (plain inserters, stock 160): full speed from, first export at |
|---|---|
| 40 + 0 | one machine runs alone while the stock grows a craft at a time: 122 minutes and 135 minutes (126 and 149 with two productivity-3 modules) |
| 40 + 40 | 52 and 57 minutes |
| 60 + 0 | 83 and 96 minutes |
| 80 + 0 | 50 and 58 minutes |
| 100 + 0 | 28 and 40 minutes |
| 120 + 0 | 8 and 23 minutes |
| 60 + 60 | 22 and 25 minutes |
| 100 + 20 | 20 and 25 minutes |
| 148 + 0 | 1 and 8 minutes |
| 80 + 80, 100 + 60 or 148 + 12 (160) | full speed at once, the first export within the first minute |
| 100 + 100 | the same; what is above 160 is exported at once |
| 39 or less | nothing happens: a craft takes 40 |

The message of a blueprint says the numbers: at least 40 into one machine of each pair, and 160 into each pair, split between its two machines, to start it at full speed. The stock stays in the machines for good.

## What the model says (basic inserter: swing 71 ticks, hand 1; fast: 25 ticks)

| Case | Result |
|---|---|
| Stock 120 (3 batches), links 1 each way | 71 % of full speed with plain links, 87 % with fast; the pair falls out of step and a machine waits for its partner's batch every cycle. Two plain links each way: 83 %. |
| Stock 130 / 140 / 150, plain, 1 link each way | 78 % / 87 % / 100 %. Fast links reach 100 % from 130. With modules (speed 0.7) plain links reach 100 % from 140. |
| Stock 160, any tier (plain or fast, hand 1 to 3), seeded with the 160 or more | 99 to 100 %: enough for the weakest link, with a margin of 10 over the 150 it needs. The reading stays a few items under the threshold (items in the hands of the links). |
| Machine speed 1.2, plain links, stock 160 | 100 %. At speed 1.5 plain links cap the pair at 82 % whatever the stock (41 items a craft per direction need 48.8 s); fast links give 100 %. The link tier follows `41 x crafts a minute` against what one inserter moves. |
| One exporter on A only | 99 %: it works, but each machine gets its own, so the machines of a pair are alike |
| Product belt full for 60 minutes, then clear | crafts keep full speed while it is full, the backlog (120 items) is exported within the hour after |
| Product belt full for 300 minutes, then clear | back to 100 % and 2.0 exports a minute at the end of the run, no deadlock |
| Links unfiltered, no return inserter | deadlock: 0 crafts |
| Links unfiltered, with a return inserter | worked in one run, but has the same race as the line above |

## What the model does not know (check in game first)

Known from the owner (2026-12-18): the limits of a machine (above); an inserter takes all the uranium-238 out of an output before any uranium-235; circuits read exactly and at once; filters always survive copy and paste, and wires do when both ends are copied together (a pair's wires join entities of one pair, so they are); a pair built from the blueprint, seeded with 40 and with 160, works. The model uses the limits above, and its ramps are the same as before with them.

- The level at which a machine refuses for the uranium-238 (4 is the output's most, taken from the same rule; the 82 and 81 were measured for the uranium-235).
- Whether an inserter moves a uranium-238 to a machine that already has enough of it (the owner: only when the machine lacks it).
- What happens when two exports start in the same tick (both can take an item, which lowers the stock by one for a craft).
- The inserter swing time for hands of more than one item.

A long run of the built pair with productivity modules and a belt of the product that fills up and clears is the check that is left.

## The model (`spec/support/kovarex_pair_model.lua`, specified in `spec/kovarex_pair_model_spec.lua`)

The module reads a pair off its entities (`model.read_pair`): where each inserter picks up and drops (the tile each way; a tile no machine covers is the belt of the excess to the west or the belt of the product to the east), its filter, its condition and the stock in it, and which machines report to the wire network each condition is on, so the blueprint and the model cannot drift apart. It plays out every tick in which something changes and jumps over the ticks in between (`every_tick = true` plays them all; the spec checks that the two give the same). The rules:

- Ticks. A machine has input and output of each item, a crafting flag, ticks left and a productivity bar. It starts when its input holds 40 uranium-235 and 5 uranium-238 (takes them at once), and 60 s / speed later puts 41 (+1 when the bar reaches 1: the bar gains the bonus a craft) uranium-235 and 2 uranium-238 in its output. A craft cannot end while an output would pass twice what a craft makes (82 and 4).
- An inserter drops into an input only while it holds less than the ingredients of two crafts (80 and 10), all that it carries at once (so a hand of 12 can make 91), and nothing into a machine whose output holds the most of an item (82 and 4, or the level a run gives, `refuse_output_at`). A hand seeds up to 148.
- An inserter is idle, going, dropping or coming back. Idle: if its condition holds, and there is an item it may take (its filter, else uranium-238 then uranium-235) in the source and room for it in the target, it takes up to a hand of them. Going takes half a swing (`1 / rotation_speed` ticks), then it drops what fits, waits holding the rest, and comes back in the other half.
- The condition is checked only when idle. The reading is the sum over both machines of uranium-235 in input, in output and 40 for a machine that is crafting.
- Feed: an endless belt of uranium-238. Return and export: an endless sink (the export can be closed for a time, for the full belt).
- Measure the last 60 minutes of a run: crafts, exports, lowest and highest reading, the first minute with an export, and the first minute from which 10 minutes of crafts reach 95 % of the ideal.
