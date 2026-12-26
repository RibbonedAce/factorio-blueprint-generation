# Plan: tests in the game with a companion mod

Goal (owner, 2026-12-23): replace the mocks of the game in the specs with a companion mod that adds and changes prototypes in a real game, run by Factorio Test, so the generator is checked against real data and against games that other mods have changed. The base setup exists (`factorio-test.json`, the hook at the end of `control.lua`, `tests/smoke_test.lua`, and "Tests in the game" in DEVELOPMENT.md).

## Layers

- **Pure unit specs stay in busted** (the planner, layout, weave, chain, validator, belt tracer, pictures, messages, config): they take plain tables and test our own code, and need no game.
- **The generator layer moves into the game**: `spec/generator/`, `spec/generator_spec.lua`, `spec/recipes_spec.lua`, `spec/gui_spec.lua` and the stand-in games of `spec/support/` (`builders.fake_prototypes`, `oil_game`, `uranium_game`) are about 52 files and 1,480 uses of a mock. A spec of this layer becomes a test of Factorio Test that reads the real `prototypes` and a real force.
- **Data the game never gives is not guarded and not tested.** A spec that feeds the generator what no game gives (a prototype with no wire distance, an inserter that does not say how fast it swings) is dropped. The `assert` of the code that reads such data stays as the check that stops a bug, without a message for the player and without a spec.

## Real prototypes first

Decision (owner, 2026-12-23): the numbers of the busted specs had to be made up anyway, so that effort is sunk; making up numbers again as new prototypes is extra work with no gain. Tests in the game use the real prototypes wherever that is sensible, and a fixture adds or changes a prototype only for a case the base game cannot show (a machine of a size it does not have, a removed prototype, another reach). The invented recipes of the stand-in games (`widget`, `gas-flask`) are not carried over: the real recipe that has the same shape stands in for them.

## What has moved so far

- `tests/support/catalog.lua` reads the validator's catalog from the game's prototypes (kind by prototype type, size from the tile size, power from the energy source, an inserter's reach from its pick-up and drop positions, a pole's supply area and wire reach, the reach of an underground pipe, and the circuit wire distance).
- `tests/blueprints_test.lua` generates every recipe of `recipes.unlocked` at 0.01, 1 and 30 a minute and runs the validator of the specs on each blueprint without fluid piping: 271 pass, 293 carry a fluid and are not checked yet, 72 are refused (the Kovarex process, the parameters, and recipes the layouts cannot hold at 30 a minute). The validator now walks the four sides, not every entry of `defines.direction`, which in the game has sixteen.
- Open for fluids: the pipe connections of a chemical plant or a refinery depend on the recipe (which box takes which fluid), so a catalog by entity name cannot say them, and reading them from the prototypes the way the generator does would make the check agree with the generator by construction. The check needs the connections described independently of the generator (the prototypes' own fluid boxes and the game's rule for assigning a recipe's fluids to boxes).
- Not moved yet: the belt tracer, which needs what each machine eats and makes (the verify harness learns it by wrapping the generator), and the flow test with ticks.

## The companion mod

Small mods that add or change prototypes in the data stage, each doing one thing, enabled together by a run (`--mods a,b` or `"mods"` in a config file of the CLI), since one run is one game. They live in the repository (`tests/fixtures/<name>/`) and a script copies them into `factorio-test-data-dir/mods/` before a run (the folder is ignored by git). Planned:

- **Added recipes and items**: none by default (see "Real prototypes first"); only a recipe shape that no real recipe has.
- **Changed numbers**: belt speed, inserter rotation speed and stack bonus, underground belt and pipe reach, pump speed, pole supply area and wire distance, crafting speeds.
- **New machines**: a machine of another size in an existing category, such as a furnace of 4 x 4 in `smelting` and an assembling machine of 4 x 4 in `crafting`, with their fluid boxes where such a mod would put them; also a machine with other module slots and one with another energy source.
- **Removed prototypes**: for each prototype the config and the code name (recipes, items, entities, fluids, modules), a fixture that removes it with everything that depends on it (the recipes that take it, the technologies that unlock it, the entities that place it), as a mod that overhauls the game does. Factorio refuses to start when a reference is left, so the removal is a helper that follows references in `data.raw`; it is written once and each fixture names what to remove.

A test names the fixtures it needs with a tag, and the run script passes the tag to the CLI (`--tag-whitelist`), once for each set of fixtures. Research and recipe unlocks need no fixture: `force.recipes[name].enabled` and the force's bonuses are set at runtime.

## Support for games that other mods change

The generator should read the game and work with whatever it finds, or refuse with a message; it should never stop with an error.

- **Removal audit** (done for the recipes the config names, in four games: oil, uranium, barrels, and the long-handed inserter; `tests/fixture_sweep_test.lua`): run the sweep of every recipe in a game that lacks the prototype. Every recipe must generate or be refused with a message, and none may stop. What stops is a bug to fix in the code, not a case to leave out of the test. No recipe stopped in any of the games. Still open: a game that lacks each other part the generator finds (the medium pole, the chests, the beacon, the lamp, the display panel, the fast and bulk inserters, the belt tiers), and a game that lacks the fluids and items the code names (water, steam, coal, the barrel).
- **Machines of other sizes**: a machine of a size the layouts do not know is left out of the machine choice, and the step is refused with `error-unsupported-machine` when no machine of the category is drawable. The fixtures with a 4 x 4 furnace and assembling machine check that, and are what any later support for such sizes is built against.
- **Machines from other mods**: the generator finds the machines of a recipe's category in the game (see "No part chosen by name"; the config no longer names any), so a machine from another mod is used when the force can build it and the layouts can draw it. The fixtures with new machines are what that is checked against.

## No part chosen by name

Decision (owner, 2026-12-23): as part of hardening, the generator finds the machines, belts, inserters and the other parts in the game and uses the best the force has unlocked; no entity is named in the code or the config. Done (steps 2 and 3): no entity is named in the config or the code, and a rule of `spec/conventions_spec.lua` keeps it so. No item or fluid is named in the code outside the config's tables of recipes (`item_makers`, `fluid_makers`, `fluid_chains`, `oil_fluids`, `cracked_fluids`, `cracking`, `enrichment`, `default_products`), which name recipes, not entities, and are a later question.

How each part is found, by what the prototype says (to be checked against the game's documentation of prototypes while it is built):

- **Machines**: the entities that make a recipe category (`crafting_categories`), whose energy source, size and fluid boxes the layouts can handle, ranked by crafting speed with a tie-break for equal speed (electric before burner, more module slots); a machine the force can build is one whose item has an enabled recipe (today the recipe is found by the name of the entity). The fuel of a burner machine comes from its fuel categories.
- **Belts, splitters and underground belts**: grouped by belt speed, a tier being a belt, a splitter and an underground belt of the same speed; the reach of the underground belt is read.
- **Inserters**: classified by what they do (the drop position tells a long-handed inserter from a plain one, the stack bonus a bulk one, the swing speed a fast one), not by name; the filter count is read.
- **Poles, beacons, lamps, display panels, pumps, pipes, underground pipes**: by prototype type, ranked by supply area and wire distance for poles; the reach of an underground pipe is read, which is a constant in the config today (10).
- **Chests**: containers by inventory size, and the logistic container whose mode is active provider.
- **Modules**: items of type module, by category and effect.

Decisions (owner, 2026-12-25), for this work:

- **Ties** in a ranking are broken by the name of the prototype, a placeholder to be improved when a real case needs it.
- **Fuel of a burner machine** is a raw item (one that no recipe the generator can build makes, as it already counts a raw item for the belts), never one that is made (solid fuel, rocket fuel): the fuel rides on the belt of the raw items. Of the raw items of the machine's fuel categories the one with the most fuel value is taken (coal in the base game). A made fuel may come later (a 0.2.x feature).
- **A tier of belts** is a belt, a splitter and an underground belt that are researched together, as in the base game; a game that unlocks them apart is not supported (a slower underground belt or splitter in the line of a faster belt would carry less than the planner counts on). A tier lacking one of the three is left out whole.
- **Machine sizes**: a machine of any fixed size should not be refused in the end. Whether that is its own set of changes is the open question below.

Rankings (owner, 2026-12-25), best first, each list from the first criterion to the last. They are the default policies of `scripts/generator/policies.lua` (owner, 2026-12-26: the generator asks a policy wherever it chooses, so that the window of 0.3 can give another). For every part: the energy source ranks electric over burner over heat (a heat machine is skipped, the layouts do not draw one) and is compared before any energy use, so that a figure is only compared between parts that run on the same source; the last two criteria are the highest `get_max_health()` and then the name, the first name in alphabetical order winning. The names are those of the game's runtime API (probed on Factorio 2.1.28), which differ from the data stage's.

- **Chests**: a `container`, or a `logistic-container` whose `logistic_mode` is `active-provider` or `storage` (the others request, buffer or only offer what they hold); of these the active provider chest comes before the storage chest, which comes before the plain container; then the most slots (`get_inventory_size`).
- **Poles**: the highest `get_supply_area_distance()`, then the highest `get_max_wire_distance()`; one tile.
- **Modules**: the effects in `module_effects` (`productivity`, `speed`, `consumption`, `pollution`) of a module the machine may take (`allowed_effects` of the machine): the highest productivity, the highest speed, the lowest consumption, the lowest pollution. For a machine that makes only a leftover (the runoff machines, which take speed and efficiency so that the leftover caps the main product less) the productivity criterion is reversed, the lowest first, and nothing else changes (no module of the base game has a negative productivity).
- **Beacons**: the highest `distribution_effectivity`, then the most module slots, then the highest `get_supply_area_distance()` (as the game gives it, even when it reaches farther than 3 tiles), then the energy source, then the lowest `get_max_energy_usage()`.
- **Lamps**: the lowest `get_max_energy_usage()` (the glow size is not readable at runtime: see Open).
- **Display panels**: the smallest area, `tile_width * tile_height` (1 today).
- **Pipes and underground pipes**: the highest `fluid_capacity` (the game has no `volume` on a fluid box prototype), then for the underground pipe the highest `max_underground_distance` (the entity has it, 10, and so has its connection of type `underground`; the connection is the second in the base game, but the order is not a promise).
- **Pumps**: the highest `get_pumping_speed()`, then the highest `fluid_capacity`, then the lowest `get_max_energy_usage()` (joules a tick, like every runtime energy figure; the data stage calls it `energy_usage` and `energy_usage_per_tick` in different prototypes).
- **Belts**: the highest `belt_speed`, then for the underground belt the highest `max_underground_distance`.
- **Inserters**, within a reach (the long-handed inserter drops two tiles away or more): bulk first, then the highest `get_inserter_rotation_speed()`, then the lowest `energy_per_rotation`.
- **Machines of a category**: `productivity` among the `allowed_effects`, then the most module slots, then the highest `get_crafting_speed()`, then the energy source, then the lowest `get_max_energy_usage()`.
- **Fuel**: the highest `stack_size * fuel_value`, then the highest `fuel_value`.
- **Boilers** (the machines that make a fluid a recipe takes as an ingredient): the lowest `target_temperature` the recipe allows, then the energy source, then the lowest `get_max_energy_usage()`.
- **A machine that keeps its product** (the rocket silo) is one whose `fixed_recipe` is not nil, and not by its type.

A part the layouts cannot handle (a size they do not know, a pickup position they do not draw) is skipped for a lower tier, and refused with a message when nothing is left; it is never used wrongly. The check that the discovery is right is a test in the game: on the base game the parts found are exactly the parts the config names today, so the change cannot alter a blueprint (the hash comparison of the busted cases and of `verify/` stays), and on a game with the fixtures the new parts are found.

## Order of work

1. A script that copies the fixtures and runs the CLI once for each set of fixtures; the tags.
2. The all-recipes sweep, the placement of a blueprint and the flow test as tests with the real game (the three untracked files of `tests/` are first versions), the flow test with the generator reporting its input belts, fluid inlets and output end.
3. A pilot: one spec file of the generator layer moved, chosen where the mock hid a mismatch with the real game (the barrel recipes, the picker).
4. The removal fixtures and the audit; fixes found by it.
5. The rest of the generator layer, a file at a time, deleting the mock it no longer needs; at the end `spec/support/` has no stand-in game.

## Flow tests end at the first product

Decision (owner, 2026-12-23): every test of the suite that runs a blueprint with ticks (fed belts and pipes, placed and powered) ends as soon as the first product is made, with a limit of game time after which it fails with a report of what each machine was doing. They check that a blueprint works, not the rate it says (see the next section).

## Later: the rate of a blueprint

Deferred by the owner (2026-12-23): checking that a blueprint makes the rate it says, stage by stage. A first flow test (the spidertron at its most, run until 10 are made) measured 0.143 a minute against the 0.23 the blueprint says, but it was made before the test applied the filters and the circuit settings of the blueprint (see `tests/support/world.lua`), so the inserters and the pairs of the Kovarex process did not work as the blueprint says, and those figures, and the finding about the seed of the pairs, are void. The measurement has to be made again on the corrected test; the first spidertron then comes out after 58.3 game minutes. The way to find a stage that falls short is each recipe's crafts a minute over a late window against what the stated rate needs of it, which needs the generator to report the planned rate of each stage. What stays true: the test must pass `mirror` to `create_entity` (the argument is `mirror`, not `mirroring`, and a wrong name is ignored without a message).

## Open

- A better tie-break than the name of the prototype (equal speed, a burner machine and an electric one, a larger and a smaller machine).
- The glow size of a lamp is not in the runtime API (`LuaEntityPrototype` has no light fields). A prototype of type `mod-data`, written in the data stage from the lamps' `light` and read at runtime through `prototypes.mod_data`, would carry it; until then lamps rank by their energy use alone.
- The boiler rule needs the recipe's limits on the temperature of the steam it takes; the recipe of coal liquefaction gives none (`minimum_temperature` and `maximum_temperature` are nil), so every boiler of a game meets it and the lowest `target_temperature` wins.
- Machines of any fixed size (see "No part chosen by name"): its own feature after the discovery of parts, or part of it.
- How the force "can build" a part when the entity, the item that places it and the recipe that makes the item are not named alike (the entity's name is what the code uses today).
- Whether the special recipes of the config (the oils, uranium, barrels, the Kovarex process) stay named, which is outside the decision above, or are found by the shape of their ingredients and products.
- Where the run script lives and how CI gets Factorio and the `factorio-test` mod (the portal login, or the zip kept by the owner).
- Whether the lock file of the CLI (`factorio-test.lock.json`, written when fixtures are enabled) is tracked.
