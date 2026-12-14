# More lanes per blueprint: the owner's rule and prototypes

Status 2026-12-14: step 1 of the build order is built (5ck, `scripts/split_belts.lua`), not yet run in game. It applies to any last column of 3 x 3 machines whose belt winds, not only furnaces.

## The rule (owner, 2026-12-13)

"In my head, items in recipes are given lanes based on amount for the recipe, and as the rates increase, add a new lane for the first item that reaches capacity, and keep doing it until the max of six input lanes is reached (two item input lanes for chemical plant, four item input lanes for assembling machine recipes with a fluid), and stop once either four output item lanes are capped, or the input lanes are capped out."

- Four output lanes means two full output belts.
- At the most: two full belts of iron ore into two full belts of iron plates into steel plates.
- One tall column is preferred for now, not two columns side by side.
- The goal is compactness: stacked copies of a whole blueprint were offered and turned down.

## The owner's prototypes (`prototypes/`, blueprint strings)

| File | Machines | What it shows |
|---|---|---|
| `lanes-3x3-6in-2out.txt` | 8 electric furnaces | Three woven input belts, one inserter each: the weave `scripts/weave.lua` already draws for three belts. One winding output belt |
| `lanes-3x3-6in-4out.txt` | 8 electric furnaces | The same input. Two output inserters a machine and **two output belts braided in the two columns of one winding belt**: each collects from a pair of machines while the other passes under it |
| `lanes-2x2-4in-4out.txt` | 8 stone furnaces | Two input belts in turns, every furnace takes from both. Two output belts braided in three columns. Poles stand in the free tiles of the outer output column |

Not powered as drawn: the input inserters of `lanes-2x2-4in-4out.txt` are six tiles from its poles, so it needs a pole column west of its input belts.

## Lane rules the prototypes rely on

Read from the game's API and confirmed by tracing the prototypes; none seen in game by us.

- **A mirrored inserter** (`mirror = true` on the blueprint entity) drops on the other lane of a belt that runs in line with it. Unmirrored it takes the right-hand lane (`spec/support/belt_tracer.lua`), mirrored the left. `LuaEntity.get_item_insert_specification` says mirroring decides only when the drop point is exactly between the two lanes, so on a belt across the inserter's line, or on a curve, it changes nothing.
- **Side-loading into an underground belt** lets one lane of the side belt through: the upstream lane into an entrance, the downstream lane into an exit (the hood covers the other half). It lands on the near lane of the target.
- So a stub that runs east into an entrance of a southbound belt needs a mirrored inserter, and one into an exit a plain one.
- `spec/support/belt_tracer.lua` knows neither rule yet (it reports a belt feeding the side of an underground belt as a problem).

Traced (eight machines each), every one of the four output lanes of `lanes-3x3-6in-4out.txt` and `lanes-2x2-4in-4out.txt` takes four inserters. Each output belt gets every other pair of machines, so the lanes are even when the machines come in fours.

## Limits to keep in mind

- A 2 x 2 machine has two inserter tiles a side, so two input belts, four lanes. A furnace that burns coal then spends one lane on coal: at most three lanes of ore, so three lanes of plates.
- A machine that takes a fluid has room for two input belts (the pipe takes the middle row).

## Build order

1. Built: two output belts for the last column (`lanes-3x3-6in-4out.txt`, with as many input belts as the ore needs). No mirrored inserter or side-loading into an underground belt is used.
2. Two belts from one column into the next, and the planner handing out lanes by the owner's rule. The prototypes do not show how belts get between columns.
3. 2 x 2 machines (`lanes-2x2-4in-4out.txt`).
4. Both lanes from plants; a second belt of raw stone, coal or wood into assemblers.
