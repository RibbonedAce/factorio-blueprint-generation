# Verification

How a change to the generator is checked: the specs of busted, and a suite of tests that runs in the game itself. The cases of the second were found by a cover of the blueprints the generator makes, over the states of research a force can be in.

## The suites

- `busted` runs the specs in `spec/`: the logic of the planner, the layouts, the weave, the chain, the validator and the belt tracer on plain tables, and the generator on stand-in games (`spec/support/`). It takes about a minute.
- Factorio Test runs the tests in `tests/` inside a real game with the base game's own prototypes (see "Tests in the game" in [DEVELOPMENT.md](../DEVELOPMENT.md)): `npx --no-install factorio-test run -p .` from the repository root.
  - `tests/generation_test.lua`: the cover (below). Each case is an unlock state, a recipe and a rate that the generator builds or refuses. What it generates is checked against the golden file (below), and a built blueprint is placed on flat ground, powered by an electric energy interface, left two ticks (the game works out what an inserter takes from and drops on at its first updates), and asked what is wrong with it by `tests/support/oracle.lua`.
  - `tests/oracle_test.lua`: that the oracle can fail. A placed blueprint has belts, poles, pipes or the other end of an underground belt taken away, and the oracle has to name what that breaks, and to find nothing in the whole one.
  - `tests/flow_test.lua`: the blueprints of `tests/flow_cases.lua` (12, a few of each family and the spidertron, whose run is also one of the uranium column and its Kovarex pairs) placed, powered and run with ticks, until the first product is made: every belt of what comes in is kept full of both its items and every pipe is fed by an infinity pipe (`tests/support/world.lua`), and the product is taken off the ends of the belts, nothing else. When the game minutes run out, the test fails with what each recipe made and what its machines were doing (`tests/support/flow.lua`). It needs the blueprint to say what comes in (`bpgen.Generated.inputs`: the belts, the pipes of blocks made apart and the water inlet), which the original design (a force with no splitter or underground belt) does not, so it is not run.
  - `tests/parts_test.lua`: the parts found in the game's prototypes (belts, poles, chests, modules, inserters, machines) are those the base game has (the names are written in the test), in order, and the force can build a part by the new rule exactly when it could by the old one, in every state of the cover.
  - `tests/recipe_graph_test.lua`: the graph of the base game's recipes (who makes and takes what, the seven recipes that empty a barrel take apart those that fill it, the raw things are the ores, coal, wood, raw fish, crude oil, water and steam, and water is the only free raw). The rules alone, on hand-made games, are in `spec/generator/recipe_graph_spec.lua`.
  - `tests/recipe_roles_test.lua`: what the generator derives of the recipes that make several things (the converters, the recipe for the leftovers, the starting product) is what the base game has, written out in `tests/support/expected_recipes.lua` (the generator reads no table of it). The rules alone are in `spec/generator/recipe_roles_spec.lua`.
  - `tests/recipe_makers_test.lua`: the recipe that makes each thing several recipes make, the tiers of the makers of a fluid and the recipe of a chain are those of `tests/support/expected_recipes.lua`, solid fuel is made from petroleum gas by the funnel rule, the uranium items from uranium processing, and the map gives what the tests expect (the ores, the oil, water, wood and fish, not the depleted fuel cell or boiler steam). The rules alone are in `spec/generator/recipe_makers_spec.lua`.
  - `tests/picker_test.lua`: which recipes the window offers (`recipes.unlocked`: unlocked, not hidden, and making something, which leaves out the placeholders of blueprint parameters) and which the picker shows for its filters, as the game works them out (`prototypes.get_recipe_filtered`): every recipe on offer is shown, the recipes that empty a barrel of water or crude oil too, and the Kovarex process is not; and the choices of products (`recipes.product_choice`).
  - `tests/policies_test.lua`: a policy given to the generator (a belt, a machine, a module, a recipe maker) changes what is built on the game's own prototypes, and the call after it, with none, builds what it did before; the default policies are what every case of the golden file checks. The rules and the same swaps on a stand-in game are in `spec/generator/policies_spec.lua`.
  - `tests/smoke_test.lua`: the mod loads in a real game and the generator reads its prototypes.

## What the oracle asks the game

- Every inserter has something to take from and somewhere to drop (`pickup_target` and `drop_target`).
- Every entity that needs power is on the electric network the interface was on when the blueprint was built, which the poles join.
- Every fluid box of a machine that has a fluid in its recipe is joined to a pipe.
- Every underground belt has its other end.
- A blueprint with no fluid also goes through the validator of the specs (`spec/support/blueprint_validator.lua`) against a catalog read from the game's prototypes (`tests/support/catalog.lua`): no two entities on a tile, every inserter between a belt, a machine or a chest, poles in reach of each other, no run of pipes too long. The validator takes only what a catalog says, so the sizes and reaches in it are the game's.

It does not follow the items on the belts: that is what the belt tracer does, on the specs of the layouts, and what a run with ticks shows for a blueprint (below).

## The unlock states

`tests/support/unlock.lua` puts the force in a state by researching everything and then switching off the tier recipes the state lacks (the generator reads `force.recipes[name].enabled` and the capacity bonuses of the force's inserters, so that is all that makes one state differ from another). A state is the level of each dimension: belts (none, basic, fast, express), furnaces (stone, steel, electric), assemblers (1, 2, 3), inserters (plain, fast, bulk), poles, lamp, display panel, modules (none, and three tiers), the beacon, the chests, the Kovarex process, advanced oil processing and coal liquefaction. The tiers are read from the config. A state that leaves a dimension out has it at its best.

- `start`: no splitter and no underground belt, so the original design.
- `a`: the basic belts, the stone furnace and the assembling machine 1; `b`: the fast belts, the steel furnace, the assembling machine 2, the bulk inserter with a hand of five; `c`: `b` with the first tier of the modules; `d`: `b` with the electric furnace; `e`: `d` with the first tier of the modules; `f`: `e` without the productivity module; `g` and `h`: `b` and `c` with the Kovarex process; `i`, `j` and `k`: `b`, `c` and `e` with the assembling machine 3; `l`: `b` with the beacon and all three tiers of the modules; `m`: `l` with the assembling machine 3; `n`: `m` with the electric furnace; `o`: `l` with the Kovarex process.
- `everything`: the best of every dimension.

## The cover

`tests/cases.lua` was found by `tests/cover_sweep_test.lua`, which builds a candidate for every unlocked recipe at the rate 1, at 3 %, 15 % and 40 % of its most, at its most and just above it (refused), in every state: 10,297 different blueprints. It notes for each what it shows (what its entities are, how many machines each stage has by the classes 1 to 6 as they are and the bigger ones by parity, which modules are in which machine, what comes in and the message), pairs each of those with each unlock level of its state, and picks cases greedily, the one that shows the most pairs not yet shown first. 163 cases showed all 5,741 features and pairs; four were cases of `parameter-0`, the placeholder recipe of blueprint parameters (it makes nothing, so `recipes.unlocked` no longer offers it), so the cover found is 159 cases. The sweep takes about 8 minutes. Cases are added by hand where a removed spec checked something the sweep did not pick (the cases under the comment "Added by hand" in `tests/cases.lua`: the other barrels that are emptied and filled, the recipes of lubricant, the utility science pack), 172 cases in all.

The cover has a second layer, of the recipes, in `tests/recipe_cases.lua` (604 cases, made by `tests/recipe_sweep_test.lua`): every recipe the window offers to a force that has researched everything, at about 15 % of the most the generator says it makes (built, placed and checked by the oracle like the others), at that most (built, not placed: the blueprint can have 60,000 entities), and just above it (refused, and the message holds the most, so the golden file pins that number for every recipe). A recipe with no most is asked for at the rate 1, once. The cover of the features and the cover of the recipes are 776 cases together; the specs of the generator's kinds (`spec/generator/kinds/`) that were removed are replaced by these and the golden file.

A case's answer (built or refused) is what the generator said when the cover was found, so the cases detect a change of that answer and not whether a boundary is right.

The blueprint is placed with its own wires, as a paste makes them (`tests/support/world.lua`): the game's own connecting of poles leaves a group apart that the blueprint wires to the rest.

To make the cover again (a new recipe family, a new dimension of unlock, a new kind of blueprint): add the dimension and the states to `tests/support/unlock.lua` if there is one, set the list in `control.lua` to `tests.cover_sweep_test`, run it, and copy `cover-cases.lua` from the `script-output` folder of the Factorio Test data folder over `tests/cases.lua`, and put the cases added by hand (under their comment in the file) back. Look at the cases that changed before trusting them: a blueprint of each new case in a picture (`spec/support/picture.lua`) or placed in the game.

## The golden file

Each case of `tests/generation_test.lua` hashes what it generates, in two parts (`tests/support/hashes.lua`): the blueprint as a set of entities (so a change of their order or their numbers alone does not show) and its text, which is the description, the message to the player and what comes in, or for a refusal the message that says why. The hashes are compared with `tests/golden.lua` in the test of the case, so a change to a blueprint, to a number in its description or to any word the player reads fails the tests of the cases it changes, each by its own name.

A change that should leave blueprints as they were (a refactor, a new feature that a force without it must not feel) passes with no change to the golden file: that is the proof. A change that is meant to alter some blueprints fails; make the golden file again with a run of the whole list: it writes `cover-golden.lua` to the `script-output` folder of the Factorio Test data folder (`factorio-test-data-dir/script-output/`), copy it over `tests/golden.lua`, and read the difference in git: it lists exactly the cases the change made different, and each should be one you expect. The file is whole only when every case ran: a run of some cases (a filter) leaves it without its last line, which Lua refuses to load.

The golden file stands in for the specs of the generator's kinds that were removed: they checked counts and messages of blueprints, which the golden file holds for the 776 cases as hashes (it says that something changed, not why: look at the blueprint to see). What it does not hold: the lanes of the belts of every machine (the belt tracer does that on the specs of the layouts), and a recipe at a state of research that no case has.

## The policy

| Change | Run |
|---|---|
| Any change | `busted` |
| Comments, documents | Compare the code with the commit before; run nothing else |
| Logic in `scripts/` | `busted`, then the suite in the game |
| A feature that makes a new regime (a new design, a new building that changes the layout, a new kind of step) | Add cases for it (or make the cover again), then the suite in the game, and the golden file again with its difference read |
| A change that should leave blueprints as they were | The suite in the game: the golden check passes with no change to the golden file |

## What the cover does not cover

- **The rates.** A blueprint is not run to see that it makes the rate it says. A first test with ticks (the spidertron at its most, belts and pipes fed, run until the first is made) found the chain works end to end; the rate it makes was 0.143 a minute from the first to the tenth against the 0.23 the blueprint says, and which stage falls short is not known. Checking that is a later task (see [factorio-test-plan.md](factorio-test-plan.md)).
- **What every machine takes.** A run that ends at the first product shows one path through the chain; a machine off that path (the sixth of a column of six) whose inserter takes from the wrong lane would not be seen by it. The belt tracer shows it on the specs of the layouts.
- **Games with other prototypes.** The cover runs on the base game. A game that other mods change (a furnace of 4 x 4, a belt of another speed, a removed recipe) is the work of a companion mod of fixtures, which is planned (see the plan).
- **Space Age.** Not supported (see the assumptions in the README).
