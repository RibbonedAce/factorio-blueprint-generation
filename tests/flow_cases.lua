-- tests/flow_cases.lua
-- The blueprints that tests/flow_test.lua runs with ticks, until the first product is made: a few of each family, not the cover (a run takes game
-- minutes: the belts are long and a chain of stages is deep). Each is an unlock state (tests/support/unlock.lua), a recipe and a rate, and the item or
-- fluid it makes when that is not the recipe's name, and the game minutes it is given (30 by default). Only states that have the splitter and the
-- underground belt can be run: the original design does not say what comes in.
return {
  -- Furnaces: the stone furnace with coal, the electric furnace with none, steel in two stages.
  {state = "a", recipe = "iron-plate", rate = 30},
  {state = "e", recipe = "iron-plate", rate = 60},
  {state = "b", recipe = "steel-plate", rate = 5},
  -- Assemblers: modules in a woven column, beacons, a step with several machines on several belts, a recipe of a fluid made in the column.
  {state = "c", recipe = "electronic-circuit", rate = 30},
  {state = "m", recipe = "copper-cable", rate = 300},
  {state = "everything", recipe = "engine-unit", rate = 2, minutes = 60},
  {state = "everything", recipe = "concrete", rate = 20},
  -- Oil: plants that take a fluid (mirrored, in pairs), the cracking blocks and their consumers, a chain of acid.
  {state = "everything", recipe = "plastic-bar", rate = 20, minutes = 60},
  {state = "everything", recipe = "sulfur", rate = 20, minutes = 60},
  {state = "everything", recipe = "solid-fuel-from-light-oil", rate = 30, minutes = 60, product = "solid-fuel"},
  {state = "everything", recipe = "battery", rate = 3, minutes = 90},
  -- The biggest blueprint: the spidertron at the rate that gave the first one after 71 game minutes. It takes the uranium-235 of its fission reactors
  -- from the centrifuge column with pairs of the Kovarex process (the uranium fuel cell, which was a case of its own and took about a minute of real time),
  -- so the one run is also a run of that column.
  {state = "everything", recipe = "spidertron", rate = 0.092, minutes = 180},
}
