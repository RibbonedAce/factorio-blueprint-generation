# The spidertron: the plan

Status 2026-12-22: built (feature 5dj in `feature-log.md`), not seen in game. The design below was checked against the weave's real plans (the gap rows are free where the fourth belt crosses, for every pattern and 1 to 13 machines) and is drawn by `scripts/weave_gap.lua`.

## The brief (owner, 2026-12-22)

- The spidertron takes 8 ingredients, more than the 3 woven belts of a 3 x 3 machine carry (6, two to a belt, one on each lane).
- The owner suggested more inserters along the top of each machine, with a gap for each machine and no beacon support. The fourth belt below is that idea made concrete: the gap is three rows, shared by the two machines of a pair.
- A fourth belt is split off and sent underground across the other belts.
- The three-belt weave already needs the medium electric pole (a small pole cannot do it), and the fourth belt keeps that rule.
- The fourth belt must reach its machines with the default (basic) underground belt.
- Raw fish cannot be crafted, so it comes in from outside like an ore. A raw item rides belt a only (a belt of raw items fills both lanes, so it is side-loaded onto belt a), so the fish shares belt a with one made ingredient and belt d carries two made ingredients.

## Facts

- The recipe the owner gave, from the base game: 1 raw fish, 16 processing units, 150 low density structures, 2 efficiency module 3, 4 rocket launchers, 2 portable fission reactors (`fission-reactor-equipment`), 4 exoskeletons (`exoskeleton-equipment`) and 2 radars, made in an assembling machine. The data dump in `.agents/library/data-raw.txt` (Space Age 2.0.65) has a different recipe (5 ingredients, with a rocket turret and no processing units or low density structures), so the stand-in game of the specs takes the owner's list and the dump cannot check this recipe. The crafting time is 10 seconds in the dump; read the real one from the game.
- Every made ingredient already has a recipe in `config.recipes`; raw fish is not in the config and is a raw item that starts the blueprint, like an ore. Space Age has a recipe that makes raw fish (`fish-breeding`, category `organic-or-chemistry`), but the config maps no such category, so it is not a recipe this mod can build and the fish stays a raw item.
- The weave (`scripts/weave.lua`) takes the columns -4 (trunk of belt c) to 0 (the inner column) west of the inserters; the trunk of belt d goes in column -6 (with its splitter in columns -6 and -5), which no weave uses. The rows of a beacon gap (three rows, `pair_gap`) between the two machines of a pair have no inserter beside them and, in every one of them, nothing in the columns -6 to -4 (checked for the patterns abc, aba and bba, for 2 to 13 machines: 126 gaps).
- A basic underground belt spans at most 5 tiles (`weave.REACH`). From the entrance in column -4 to the exit in column 1 it is 5: the tap passes under belt c, belt b, the free tile of the taps column and belt a. Undergrounds that cross at right angles do not meet.
- The rate: an assembling machine 3 makes 7.5 spidertrons a minute at 10 seconds, far more than its ingredients allow. The 150 low density structures of each fill a lane (450 a minute on basic belts, 900 on fast, 1,350 on express, so 3, 6 or 9 a minute at the most), but the processing units bind much sooner: a spidertron takes 16 and the two portable fission reactors 400 more, each from 20 circuits and 2 advanced circuits (and the reactors take 8 uranium fuel cells besides). On the stand-in game with the real recipes of the dump for the ingredients, the most is 0.07 a minute on basic belts, 0.15 on fast and 0.23 on express (21,000 to 33,000 entities). The heavy ingredient on both lanes (`planner/double_lanes.lua`) cannot be used: eight items need all four belts.

## The design

- A column of machines of 3 x 3 that takes 7 or 8 ingredients, with no fluid, weaves three belts as now and takes belt d, the fourth, from the three rows between the two machines of each pair.
- Gap rows, from the machine above to the one below: a row of inserters that face the machine above, a row of belt d running east under their tiles (columns 2 to 4), and a row of inserters that face the machine below. One belt serves both machines of a pair. The inserters take from both lanes of the belt.
- Belt d has its own trunk in column -6, drawn like the trunks of b and c. In the last row of each gap a splitter in columns -6 and -5 peels it off, the tap turns east in column -5 in the middle row, goes under columns -3 to 0 from an entrance in column -4 to an exit in column 1, and runs east in columns 2 to 4, where the beacon would stand.
- Which ingredients ride belt d is decided by the planner like the other belts (`belt_splits.four_belt_splits`: two on each belt, all four used, a raw item on belt a only), by how fast a machine runs; the belt d has one inserter, in the gap, and takes no slot of the three woven belts (`inserter_flow.allotted_counts`).
- The column has no beacons (its gaps are the belt's): `fits_beacons` is false for it, and the planner counts its machines at their own speed.
- Poles: the medium pole, as for three belts. The gap inserter in column 3 is powered by the pole in column 5 of the middle row (the beacon's pole today).
- The last machine of an odd number has no partner: it gets a gap of its own on the side of the source (the top, in the final layout, which mirrors the plan), with the belt and one row of inserters (`MachineColumn.lone_gap`).

## Where it changes things

- `weave.lua`: a pattern kind with a belt d (the tiles of the trunk, the splitter and the tap in the gap rows, the inserter rows of the gap), `weave.WIDTH` for four belts (6), and the poles of the gap rows (`weave_poles.lua`).
- `layout/limits.lua`, `generator/stage_checks.lua`: `most_woven_belts` and `most_input_belts` say 4 where the force has the medium pole and the underground belt; `belts_problem` counts 8 ingredients for 4 belts; the planner's belt assignment (`planner/belt_lanes.lua`) and the inserter counts follow.
- The rows layer (`layout/rows/column_tree.lua`, the arcs that bring the belts to the trunks): `belts_used` of 4, the width of the column, and the starts of the belts (`plan.starts.d`).
- The builder (`layout/builder*.lua`): draws the gap rows and mirrors them as it does the others.
- The raw fish: a raw belt like the wood of the specs, in `recipe_tree` and the generator's raw items.
- `config.recipes` gets the spidertron; its machine is the assembling machine.

## Build order

1. The weave with a fourth belt, pure: the plan and its pictures in `spec/weave_spec.lua` (abc, aba and bba, an even and an odd number of machines).
2. The builder: the entities of the plan, the validator, and the belt tracer taught a fourth belt (every inserter's items, no lane with two items).
3. The rows layer: the arcs and the width, with the validator and the tracer on a final column of 7 or 8 ingredients.
4. The planner and the generator: the belts, the rate, the raw fish, the message for a force without the medium pole or the underground belt (the refusal of a step that needs more belts than it can draw).
5. The recipe in the config, and a build on the stand-in game with the owner's 8 ingredients.
6. The checks: the full suite, `verify/`, the hash of every older blueprint against the commit before (a force that cannot weave four belts keeps its design), and a probe on the real recipes of the ingredients.

## Open

- Whether the inserters of the gap rows need the fast inserter for the lightest ingredient at the most rate (the planner counts belt d's inserter as one plain inserter).
- Not seen in the game: the underground tap and the splitter beside the trunk of c, the inserters that face the machines from the gap, and the size of the whole blueprint (3,000 copper plates for the low density structures of one spidertron).
