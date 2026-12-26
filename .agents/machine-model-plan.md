# Plan: the model of a machine

Research for two ideas of the owner (2026-12-25): that a machine of any fixed size is not refused (a 4 x 4 furnace from another mod, say), and that the code might stop separating machines that take a fluid from those that do not. Nothing in the code changes by this file. It lists what the generator reads of a machine today, what it assumes of one and where, and a path in stages that is not decided. The discovery of parts (`.agents/factorio-test-plan.md`, "No part chosen by name") comes first and gives every machine one descriptor, which serves either decision.

## What the generator reads of a machine today

| Property | Where it is read | Notes |
|---|---|---|
| Name of the machine of a recipe category | `config.machines` (`scripts/config.lua:137`), `recipe_tree.lua` (`machine_choice`) | The only property that comes from the config and not from the game |
| Size | `game_data.square_size` (`scripts/generator/game_data.lua:128`) | `tile_width` when it equals `tile_height`, else nil, which is refused as an unsupported machine |
| Takes a fluid | `game_data.takes_fluid` (`game_data.lua:139`) | One of its fluid boxes is an input or input-output |
| Energy source | `game_data.read_energy_source` (`game_data.lua:157`) | Electric, or burner with its fuel categories; any other source is nil and refused |
| Speed, fuels | `recipe_tree.lua:249` to `254` | `machine_speed`, `fuels` from the burner's categories |
| Pipe connections | `fluid_boxes.read` (`scripts/generator/fluid_boxes.lua:67`), through `game_data.fluid_boxes_of` (`game_data.lua:429`) | The tile of each connection, for the machine facing north, for a square or a non-square machine (the boilers); a connection that is not an ordinary one is refused by an assert |

Not checked yet, for the descriptor of step 1: the module slots and the effects they allow, which `scripts/generator/module_data.lua` reads, and the base crafting speed.

## What is fixed, by cause

**Sizes.**
- `SUPPORTED_MACHINE_SIZES = {2, 3, 9}` (`scripts/layout/limits.lua:18`, used by `stage_checks.stage_problem`, `stage_checks.lua:275`). The 9 is the rocket silo. The oil refinery (5) and the chemical plant (3) do not pass this test: the fluid kinds check the shape of their pipe connections instead.
- Formulas in the size, which are general already: the input inserters of a side, `size - 1` (`limits.lua:41`); the output inserters, `min(2, size - 1)` (`limits.lua:50`).
- Patterns that exist for 3 (and 9) only: the woven belts (`limits.max_woven_inserters`, `limits.lua:66`, built on `weave.MACHINE_SIZE`); the fluid slots of a woven column (`limits.lua:79`); the winding output belt, `constants.WINDING_MACHINE_SIZE = 3` with 2 output inserters (`scripts/constants.lua:17`), read in `output_side.lua:237`, `stage_checks.lua:76` and `238`, `kinds/fluid_plant.lua:152`, `kinds/centrifuges.lua:54`, `98` and `234`, `scripts/centrifuges.lua:74` and `planner/belt_lanes.lua:16`.
- The pair of the Kovarex process is `2 * 3 + 1 = 7` rows (`scripts/kovarex.lua:52`).
- The beacon is 3 x 3 and reaches exactly the two machines of a pair: `constants.BEACON_SIZE` and `BEACON_REACH` (`constants.lua:26`), used in about 25 places in the layouts and kinds, and checked against the game's beacon in `module_data.lua:127`.

**Shape of the pipe connections.** `fluid_boxes.read` gives the tiles for any size. What takes them is a set of functions that each accept one arrangement: `input_side.connection_rows` for a column with a fluid (`stage_checks.lua:115`), `fluid_row.rows_of` for a row of machines that make a fluid (`kinds/fluid_row.lua:29`), `fluid_plant.two_input_rows` for a plant of two fluids (`kinds/fluid_plant.lua:73`), `item_fluid_plants.fits` for the plants of a chain (`kinds/item_fluid_chain.lua:60`), `cracking.fits("source"|"plant", size, boxes)` for the oil refinery and chemical plant shapes (`generator/cracking_fit.lua:211`), `stage_checks.fluid_output_rows_of` for a fluid that is given beside an item (`stage_checks.lua:213`, 3 x 3 and the east side only), and `liquefaction.fits` for the boilers (`generator/steam_data.lua:59`, the one non-square machine).

**Energy.** The fluid rows, the plants of a chain and the centrifuges need an electric machine (`kinds/fluid_row.lua:50`, `kinds/centrifuges.lua:101`; the cracking kinds say so in `kinds/cracking.lua:55`). A burner machine is possible only in a column of belts with a raw fuel on its belt (`stage_checks.lua:286`, `fuel_problem`).

**Names.** `config.machines` (tiers by category and their fuels), `config.keeps_product` (the rocket silo, read in `stage_checks.lua:254`), `config.steam_makers`.

## The kinds, and why each exists

| Kind | Why it exists (the recipe) | What it assumes of its machine |
|---|---|---|
| `belts` | Items in, an item out, with at most one fluid: columns of machines fed by belts | Square 2, 3 or 9; electric or burner with a raw fuel; a fluid input with connections in rows on its input side |
| `fluid_row` | A fluid from fluids | Square, electric, connections in the rows `fluid_row.rows_of` accepts, a pole that reaches over the pipes and a wire as long as the machine is wide |
| `fluid_plant` | An item from one or two fluids | The same, with output inserters by size (the winding belt for 3, one inserter otherwise) and, for two fluids, the connections at the top and bottom rows |
| `item_fluid_chain` | A fluid from items and a fluid, the plants and the belts together | The machine of `fluid_row`, with rows with one free row for the input inserter |
| `nested_chain` | An item from items and a fluid that a chain of its own makes | What its chains assume; the sizes by name in `kinds/nested_chain.lua:205` |
| `cracking` | A recipe that makes several fluids, cracked into the one asked for | The source has the oil refinery's size and connections, the other machines the chemical plant's, the boilers the game says fit; all electric |
| `centrifuges` | One item split in two by chance | 3 x 3, electric, no fluid; the winding belt, the collector belt and the pairs of the Kovarex process of fixed rows |

## Geometry and recipe

Three kinds of assumption are mixed in the table, and only one can come from the prototype.
- **Read from the prototype, or readable:** the size, the connection tiles, the energy source, the module slots, the speed. The size whitelist and the shape tests of the connections are checks on these.
- **From the shape of the recipe:** which kind a recipe gets (`generator/arrangements.lua`), the flows between machines, the counts by throughput, the chance of a product, the order of crackings. A machine descriptor changes none of it.
- **Fixed designs, neither of the two:** the winding belt for 3 x 3, the three rows of the weave, the seven rows of the pair, the 3 x 3 beacon. Each is a layout, drawn for one size.

## A path in stages (not decided)

1. **The descriptor** (step 1 of the discovery of parts): the footprint, the module slots, the energy source and the list of connections with position and direction, for every machine of a category. No kind changes.
2. **Square machines of any size with no fluid, in the belt columns** (done 2026-12-25, see feature log 5dw: `layout.supports_machine_size` takes any square size from 2, the inserters of a side are capped by what the poles can wire, and poles bridge a wire that does not reach, between the two sides of a machine and between columns; the golden file is unchanged; a furnace of 4, 5, 7, 8 and 12 and an assembling machine of 5 pass the oracle, the validator and a flow run to the first product). The formulas for the inserters of a side are general; what is not is the whitelist, the woven belts and the winding belt. A machine of another size gets the plain output belt and the non-woven input designs until the weave is made general (the silo's three of nine rows show that it can be drawn for a size other than 3). To be checked while it is built: where the poles stand, whether the beacon between two larger machines still reaches both and no other, and the plain output belt with more than one inserter.
3. **Machines with fluid boxes of any size.** The connection tiles are read already; the work is to make `rows_of`, `two_input_rows` and the others accept the arrangements that a size gives, and for the oil refinery and chemical plant shapes of `cracking` to be a description and not a name.
4. **Machines that are not square.** Two numbers for the size in all the places that hold one (136 mentions in 27 files at the time of writing); the boilers are the case that exists.
5. **The fixed designs** (the centrifuge column, the pair of the Kovarex process) stay for their size until a reason comes; a machine of another size for those recipes is refused with a message, as now.

Each stage is checked the same way: the golden file of the cover does not change for the sizes that exist, and the fixtures of the companion mod (a furnace and an assembling machine of 4 x 4, one of 3 x 4, one with other module slots) are built, placed and run by the tests in the game.

## Open

- Whether a plain output belt with two inserters on a machine larger than 3 fills both lanes (the winding belt exists to do that for 3 x 3).
- Where the poles go for a machine larger than 3 with the input belts woven.
- Whether the fluid kinds are one kind with a descriptor, or stay separate because each encodes a layout that was built and tested by hand (the oil chains, the pair of the Kovarex process), many of which have not been seen in game.
- What is checked of the kinds not read for this file: the machine checks of `fluid_plant_problem` (energy), and `nested_chain`.
