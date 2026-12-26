# Special recipes from the prototypes: plan

Status: built (2026-12-25), all five steps. No recipe is named in `scripts/config.lua` for the oil, uranium and barrel cases: the generator derives from the game's recipe prototypes which recipes deal with the side products of a recipe, which tip the balance of its products, and which of several recipes that make the same thing it takes. The owner's rules are in "Rules"; "What the config names today" is what the derivation was checked against, and that is now written out in `tests/support/expected_recipes.lua`.

## What the config names today

| Config table | What it says | Derived from |
|---|---|---|
| `cracking` | by recipe and product asked for: the recipes that crack the other products, and the leftover recipe | converters (rule 3) and the sink (rule 2) |
| `cracked_fluids`, `oil_fluids` | the fluids a recipe or a belt step takes from an oil blueprint | the graph: a fluid some multi-product recipe makes |
| `fluid_makers` | the recipes that make a fluid, from the one to count on to the best | alternatives (rule 4) |
| `item_makers` | by an item several recipes make, the one that makes it | alternatives (rule 4) |
| `enrichment` | the Kovarex process for uranium-235 | converters (rule 3) |
| `default_products` | the product the picker starts with for a recipe with several | the first product of the recipe |
| `fluid_chains` | sulfuric acid | the graph: the one recipe that makes it |

## What the game says (2.1.28, probed)

- Recipes with several products other than the barrel-emptying ones: advanced oil processing (heavy 25, light 45, petroleum gas 55 from 100 crude and 50 water), coal liquefaction (heavy 90, light 20, gas 10 from 10 coal, 25 heavy oil and 50 steam, so it takes heavy oil too) and uranium processing (one uranium-235 and one uranium-238 from 10 ore). The Kovarex process takes 40 uranium-235 and 5 uranium-238 and makes 41 and 2.
- Converters: heavy oil cracking (40 heavy + 30 water, 30 light), light oil cracking (30 light + 30 water, 20 gas), the Kovarex process.
- Recipes that take petroleum gas: solid fuel (20 gas, 1 item, stack 50), plastic bar (20 gas and 1 coal, 2 items, stack 100), sulfur (30 gas and 30 water, 2 items, stack 50), light oil cracking is not one (it takes light oil). Rocket fuel takes 10 solid fuel and 10 light oil (stack 20). Lubricant takes 10 heavy oil and makes a fluid.
- Basic oil processing: 100 crude, 45 gas.

## Free and scarce raws

A raw material is something no recipe makes from something that does not depend on it. The barrels need this wording: emptying a barrel makes the fluid and the barrel, and the barrel was filled with that fluid, so with any recipe counted as a maker every fluid of the oil depends on itself through the barrel (the first version of the graph called petroleum gas, the oils and sulfur raw). A recipe that takes apart what another puts together (it takes what the other makes and makes what the other takes, and makes more things) makes nothing new and is not counted; it is the `undoes` of the graph. A pair of such recipes that make as many things as they take apart has no direction, and neither is left out. A thing that only a loop makes (steam made from water made from steam) is raw too. A raw is free when the game supplies it without a limit: the fluids that tile prototypes give (`tile.fluid`: water, from every water tile). Every ore patch and every resource entity is scarce, including crude oil, whose resource prototype has `infinite = true` with a minimum yield of 60,000 (so the `infinite` flag cannot be the test). In the game only the six water tiles give a fluid. Steam is made by an entity, not a recipe; it is a scarce raw to this rule.

## Rules

1. **The graph.** Read once and memoised like the parts (`parts.memo`): every recipe that is not hidden, its ingredients and products, and for each item and fluid the recipes that make it and those that take it.
2. **The sink of a recipe's leftovers.** For the products of a recipe that are not the one asked for (the leftovers, net of what the recipe takes: coal liquefaction makes 65 more heavy oil than it takes), find a chain of recipes that turns all of them into exactly one item, which the blueprint stores or puts on a belt. The chain
   - may take outside ingredients: free raws and the other leftovers of the recipe, plus at most one raw item (such as coal);
   - leaves exactly one final product: every product of every recipe of the chain that no later recipe of the chain takes must come to one item;
   - has only recipes that take at most one input that comes from the leftovers, so that whatever the ratio of the leftovers, all of them are handled. Rocket fuel takes solid fuel (from the leftover gas) and light oil, two, so it is out. Lubricant to anything that takes more raw items is out for the same reason and for the cap on raw items;
   - is chosen first by the fewest stacks of the final item per craft of the recipe (stack sizes from the prototypes, compared as exact fractions, not floats), then by the fewest outside raw items, then by name.
3. **Converters that tip the balance.** A converter is a recipe whose products all lie in the set of the recipe's products (the set grows with the converters taken), and whose other ingredients are free raws, at most one raw item, or products of the set. Its net change is its products minus its ingredients from the set (heavy oil cracking: 40 heavy oil for 30 light oil; the Kovarex process: 41 - 40 = +1 uranium-235 and 2 - 5 = -3 uranium-238). To raise one product take the converters whose net change is positive for it or for a product that a converter takes on towards it, following the chain until nothing is left to convert. A converter that makes anything outside the set is not taken: tipping the balance makes no side product of its own. What the converters cannot take on is the leftover for rule 2.
4. **Alternatives.** Where the generator picks the recipe that makes an ingredient (petroleum gas, solid fuel, uranium), never for the recipe the player picked:
   - **Eligible:** a recipe whose other inputs can be made without it. Coal liquefaction needs heavy oil to start, so it is not eligible as a maker. A player who picks it still gets it built as now.
   - **Cost vector:** for each eligible recipe resolve the chain down to scarce raws per unit of the target (with the converters and the sink of rules 2 and 3), free raws left out.
   - **Dominance:** X beats Y when X needs no more of any scarce raw and less of at least one. If one recipe is left it is the maker; otherwise the survivors tie and the first name wins (a better tie-break is for later).
   - **Cycles:** eligibility removes the recipes that need their own product (the Kovarex process); costs are memoised.

## Worked on the base game (what the rules must give)

- **Petroleum gas from advanced oil processing:** converters heavy oil cracking then light oil cracking, no leftover, no sink. Leftover: none.
- **Light oil:** heavy oil cracking is the converter (heavy oil to light oil); the petroleum gas is the leftover, and the sink is solid fuel from it (20 gas for 1 item of stack 50 is 0.02 stacks; plastic is 2 items of stack 100 for 20 gas, 0.02 stacks too, so the stacks tie exactly and the one with no outside raw item wins; sulfur is 0.0267 stacks).
- **Heavy oil:** light oil cracking is the converter (light oil to gas), and the sink is again solid fuel from the gas. Cracking everything towards gas before the sink gives fewer stacks than the direct recipes: per 40 heavy oil, 2 solid fuel directly against 1 through light oil and gas; per 30 light oil, 3 against 1.
- **Solid fuel as an ingredient:** three recipes make it; the cost rule, with the leftovers of the oil recipe sunk, must come to the config's solid fuel from petroleum gas.
- **Petroleum gas as an ingredient:** basic oil processing about 2.22 crude per gas, advanced with full cracking about 1.03 (the water is free), so advanced dominates, as `fluid_makers` has it.
- **Uranium-235:** the Kovarex process is the converter of uranium processing's two products; no leftover.
- **Acceptance:** the derived recipes must equal today's config on the base game, so the golden file of 776 cases does not change.

## What stays

The layouts (the refinery rows, the cracking column, the oil chains, the centrifuge column, the Kovarex pair) and their planners stay; they take their recipes from the derivation as they take them from the config. A derived chain no layout draws (an outside raw item in the oil layouts, which have no belt for it) is refused with a message, never a stop.

## Checks

- The golden file, unchanged, on the base game: the proof that the derivation equals the config.
- Pure specs of the derivation on a hand-made recipe table (the rules alone, with the cases the base game does not have: two sinks that tie, a converter that makes a side product, a chain that needs two raw items, a loop).
- Fixtures: a recipe with another side product, one more converter, one more alternative maker, and the removal fixtures already there (a game with no oil or no uranium).
- The in-game sweep of every recipe in the fixture games: each recipe built or refused with a message, none stops the generator.

## Order of work

1. The graph and the free raws, with an in-game test that water is the only free raw of the base game. Done 2026-12-25 (`scripts/generator/recipe_graph.lua`, `tests/recipe_graph_test.lua`, `spec/generator/recipe_graph_spec.lua`): nothing consumes the graph yet.
2. The derived tables beside the config, with an in-game test that they equal the config's (as `tests/parts_test.lua` does for the parts). Half done 2026-12-25: `scripts/generator/recipe_roles.lua` derives the handling of the other products (converters in order, the leftover recipe, the leftovers no recipe turns into an item) and the default product, equal to `config.cracking`, `config.enrichment` and `config.default_products` for every entry on the base game (`tests/recipe_roles_test.lua`, `spec/generator/recipe_roles_spec.lua`). The alternatives are derived too (`scripts/generator/recipe_makers.lua`, `tests/recipe_makers_test.lua`, `spec/generator/recipe_makers_spec.lua`): every entry of `config.item_makers`, the tiers of `config.fluid_makers` and `config.fluid_chains` come out equal, with the funnel rule below. `config.oil_fluids` and `config.cracked_fluids` say which fluids a recipe takes from an oil blueprint and which recipe makes them; they are wiring of the consumers, and are derived in step 3 with the consumers that read them.
3. Move each consumer to the derived tables: the maker choices, cracking, enrichment, the picker. Done 2026-12-25: `scripts/generator/recipe_choices.lua` gives the shapes the consumers read (`item_maker`, `fluid_supply` with its kinds row, chain and oil, `cracking`, `cracked_supply`, `enrichments`, `default_product`), and `recipe_tree`, `arrangements`, `kinds/item_fluid_chain`, `recipes` and `stage_checks` use it. The golden file of 776 cases was unchanged.
4. Take the tables out of the config. Done 2026-12-25: `scripts/config.lua` holds the length of a run of pipes and the recipe the window starts with; the base game's expected values moved into `tests/support/expected_recipes.lua`, which the parity tests read.
5. Fixtures, specs, docs, README assumptions. Done 2026-12-25. The fixtures of games without the oil, the barrels and the uranium found three gaps of the rules, each now covered: a recipe that can never run is no maker (so water stays raw where barrels are found and not filled); a fluid that nothing makes and the map does not give is refused with a message; a recipe that makes an item and a fluid has no picker of its product.

## Found in step 2 (the alternatives, probed on 2.1.28)

The makers the config names, as the graph lists them (barrel-emptying recipes left out, since they undo another):

| Thing | Makers | Eligible (rule 4) | What the config has |
|---|---|---|---|
| uranium-235 | uranium-processing, Kovarex process | processing (Kovarex needs its own product) | uranium-processing |
| uranium-238 | uranium-processing, Kovarex process, nuclear-fuel-reprocessing | processing and reprocessing | uranium-processing |
| petroleum gas | basic oil processing, advanced oil processing, coal liquefaction, light oil cracking | basic, advanced (coal liquefaction needs steam, a scarce raw fluid, and heavy oil to start) | basic, then advanced when unlocked |
| solid fuel | from heavy oil, from light oil, from petroleum gas | all three | from petroleum gas |
| the filled barrels | one recipe each | the one | the one |

What the rules give, and where they fall short:
- **Petroleum gas:** dominance on scarce raws gives basic (about 2.22 crude per gas) then advanced (about 1.03, water free), the order the config has.
- **Uranium-238:** reprocessing takes the depleted uranium fuel cell, which no recipe makes and no resource gives (a reactor makes it), against ore for processing. The two cost vectors share no raw, so dominance does not settle it and the name tie-break would pick reprocessing, which breaks the fuel cell design (its centrifuges are those of uranium processing). The fix: a raw is only a raw the map gives (an item that a resource, tree, fish or rock yields, a fluid a resource or tile gives); a recipe that takes anything else (the depleted cell, steam from a boiler) is not eligible.
- **Solid fuel:** by crude oil per solid fuel with the leftovers sunk, the light oil recipe is the cheapest (about 11 crude, against about 20.5 for petroleum gas and more for heavy oil), so dominance alone picks light oil, not the config's petroleum gas. The rule is not wrong about efficiency; the config chooses petroleum gas for the simplicity of the blueprint.

Decided by the owner on 2026-12-25 (the funnel rule): among makers whose fluids come from a recipe that makes several things, the one that takes the fluid those recipes turn everything into (the default product: petroleum gas for the oils) ranks above the others, before the cost in raws. Solid fuel from petroleum gas has rank 1 and the recipes from light and heavy oil rank 0; the makers of petroleum gas itself have no such fluid, so dominance orders them (basic, then advanced).

What was built, in the order the rules apply: a maker is eligible when it is not a recipe that takes apart another, not a converter (the crackings and the Kovarex process: the recipes that `recipe_roles.converter_recipes` finds), does not depend on what it makes, and takes no raw that the map does not give (`recipe_graph.is_obtainable`: what a resource, tree, fish or rock yields, and the fluids of resources and tiles); then the funnel rank, then dominance on the scarce raws (the cost of a unit through the best maker of each thing it takes, with the yield of a recipe counting what its converters turn the other products into), then the first name.

## Open

- The cap of one raw item per chain holds for the converters of rule 3 as well as the sink (owner, 2026-12-25).
- The cost of an ingredient maker whose recipe makes several products (solid fuel from light oil) with the leftovers sunk: the rule is stated, the numbers are to be worked out against the config.
- The tie-break by name stays until a real tie shows up.
