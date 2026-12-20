-- verify/harness.lua
-- Generates a blueprint with the repo's own modules from the game's recipes (verify/recipes.lua) and checks it with the validator and
-- the belt tracer of spec/support/. Fifteen environments: `a` has the basic belts, the stone furnace and the assembling machine 1;
-- `b` has the fast belts, the steel furnace, the assembling machine 2 and the bulk inserter too; `c` is `b` with the first tier of
-- the modules; `d` is `b` with the electric furnace too, `e` is `d` with the first tier of the modules, and `f` is `e` without the
-- productivity module (the furnaces then take speed modules). `g` is `b` and `h` is `c` with the Kovarex process (the game has the recipe,
-- which no other environment has, so that the blueprints of the others do not change). `i` is `b`, `j` is `c` and `k` is `e` with the
-- assembling machine 3 too (every environment has the machine in its game, and a force that has not researched it, as in the other eight,
-- builds as before). `l`, `m`, `n` and `o` have the beacon and all three tiers of the modules: `l` has the assembling machine 2, `m` the
-- assembling machine 3 too, `n` the electric furnace as well, and `o` is `l` with the Kovarex process (every environment has the beacon in
-- its game, and a force that has not researched it builds as before). Two designs: `new` is a force that has researched everything the
-- environment has (the design with one belt of each material), `old` is no force at all (the original design).

-- The game's constants, which the modules read when they load (spec/helper.lua does the same for busted).
rawset(_G, "defines", {
  direction = {north = "north", east = "east", south = "south", west = "west"},
  wire_connector_id = {pole_copper = "pole_copper", circuit_green = "circuit_green", circuit_red = "circuit_red"},
  inventory = {crafter_modules = "crafter_modules", beacon_modules = "beacon_modules"},
})

local builders = require("spec.support.builders")
local validator = require("spec.support.blueprint_validator")
local tracer = require("spec.support.belt_tracer")
local recipe_data = require("verify.recipes")

local harness = {}

local ENVIRONMENTS = {
  a = {fast = false, steel = false, assembler2 = false},
  b = {fast = true, steel = true, assembler2 = true, bulk = true},
  c = {fast = true, steel = true, assembler2 = true, bulk = true, module_tiers = 1},
  d = {fast = true, steel = true, electric = true, assembler2 = true, bulk = true},
  e = {fast = true, steel = true, electric = true, assembler2 = true, bulk = true, module_tiers = 1},
  f = {fast = true, steel = true, electric = true, assembler2 = true, bulk = true, module_tiers = 1, no_productivity = true},
  g = {fast = true, steel = true, assembler2 = true, bulk = true, kovarex = true},
  h = {fast = true, steel = true, assembler2 = true, bulk = true, module_tiers = 1, kovarex = true},
  i = {fast = true, steel = true, assembler2 = true, assembler3 = true, bulk = true},
  j = {fast = true, steel = true, assembler2 = true, assembler3 = true, bulk = true, module_tiers = 1},
  k = {fast = true, steel = true, electric = true, assembler2 = true, assembler3 = true, bulk = true, module_tiers = 1},
  l = {fast = true, steel = true, assembler2 = true, bulk = true, module_tiers = 3, beacon = true},
  m = {fast = true, steel = true, assembler2 = true, assembler3 = true, bulk = true, module_tiers = 3, beacon = true},
  n = {fast = true, steel = true, electric = true, assembler2 = true, assembler3 = true, bulk = true, module_tiers = 3, beacon = true},
  o = {fast = true, steel = true, assembler2 = true, bulk = true, module_tiers = 3, kovarex = true, beacon = true},
}

-- The recipes that only the environments that have researched them know.
local RESEARCHED = {["kovarex-enrichment-process"] = "kovarex"}

-- What the bulk inserter capacity bonus of the environments with the bulk inserter is: a hand of five items.
local BULK_BONUS = 4

-- The recipes of verify/recipes.lua that the game lets productivity modules go in (their `allow_productivity`).
local ALLOWS_PRODUCTIVITY = {
  ["advanced-circuit"] = true, ["automation-science-pack"] = true, ["barrel"] = true, ["copper-cable"] = true,
  ["copper-plate"] = true, ["electronic-circuit"] = true, ["engine-unit"] = true, ["iron-gear-wheel"] = true,
  ["iron-plate"] = true, ["iron-stick"] = true, ["logistic-science-pack"] = true, ["military-science-pack"] = true,
  ["steel-plate"] = true, ["stone-brick"] = true, ["uranium-fuel-cell"] = true, ["uranium-processing"] = true,
  ["kovarex-enrichment-process"] = true,
}

-- The chests that a column of centrifuges puts its excess into, which the validator has to know.
local CHESTS = {"wooden-chest", "iron-chest", "steel-chest", "storage-chest"}

-- A product of a recipe of verify/recipes.lua: by chance when it has a probability, with the amount that productivity leaves out when it has one.
---@param result table
---@return table
local function product_of(result)
  local product = result[3] and builders.chance_of(result[3], result[1], result[2]) or builders.amount_of(result[2], result[1])
  product.ignored_by_productivity = result.ignored
  return product
end

-- The fake game's recipes, items and machines for an environment.
---@param environment table
---@return table prototypes
local function fake_game(environment)
  local recipes, items = {}, {}
  for name, recipe in pairs(require("verify.recipes")) do
    local ingredients, products = {}, {}
    for _, ingredient in ipairs(recipe.ingredients) do
      if ingredient[3] == "fluid" then
        ingredients[#ingredients + 1] = builders.fluid_of(ingredient[2], ingredient[1])
      else
        ingredients[#ingredients + 1] = builders.amount_of(ingredient[2], ingredient[1])
        items[#items + 1] = ingredient[1]
      end
    end
    for _, result in ipairs(recipe.results) do
      products[#products + 1] = product_of(result)
      items[#items + 1] = result[1]
    end
    if not RESEARCHED[name] or environment[RESEARCHED[name]] then
      recipes[name] = builders.a_recipe{
        energy = recipe.energy, ingredients = ingredients, products = products, categories = recipe.categories, productivity = ALLOWS_PRODUCTIVITY[name],
      }
    end
  end
  return builders.fake_prototypes{
    items = items, recipes = recipes, fast_belts = environment.fast, bulk_inserter = environment.bulk, module_tiers = environment.module_tiers,
    beacon = true,
    machines = {
      ["assembling-machine-1"] = {crafting_speed = 0.5, width = 3, height = 3},
      ["assembling-machine-2"] = {crafting_speed = 0.75, width = 3, height = 3, fluid_input = true, module_slots = 2},
      ["assembling-machine-3"] = {crafting_speed = 1.25, width = 3, height = 3, fluid_input = true, module_slots = 4},
      ["centrifuge"] = {crafting_speed = 1, width = 3, height = 3, module_slots = 2},
      ["steel-furnace"] = environment.steel and {type = "furnace", crafting_speed = 2, width = 2, height = 2, burns = {"chemical"}, energy_usage = 1500} or nil,
      ["electric-furnace"] = environment.electric and {type = "furnace", crafting_speed = 2, width = 3, height = 3, module_slots = 2, energy_usage = 3000} or nil,
    },
  }
end

-- Remembers what each machine of a blueprint eats and makes, under a name of its own, which the tracer needs.
---@param inst table
---@param root table  the first stage of the layout
---@param request table  the planner's request for it
local function note_machines(inst, root, request)
  local function walk(stage_layout, node)
    local id = stage_layout.machine .. "|" .. node.stage.product .. (stage_layout.shape.second_input_belt and "|wide" or "")
    stage_layout.machine = id
    local eats = {}
    for _, input in ipairs(node.stage.recipe.ingredients or {}) do eats[#eats + 1] = input.name end
    if node.stage.fuel and #stage_layout.suppliers > 0 then eats[#eats + 1] = node.stage.fuel end -- a furnace in a chain takes its fuel from the belt of its plates
    inst.info[id] = {
      size = stage_layout.shape.machine_size, product = node.stage.product, burns = node.stage.fuel,
      eats = eats, raw = #stage_layout.suppliers == 0, wide = stage_layout.shape.second_input_belt == true, fluid = stage_layout.shape.fluid_input == true,
    }
    local made = 0
    for _, supplier in ipairs(stage_layout.suppliers) do
      if not supplier.raw_item then
        made = made + 1
        if not supplier.plants then -- a block made apart noted its machines when it was built (see `note_column`)
          walk(supplier, node.suppliers[made])
        end
      end
    end
  end
  walk(root, request)
end

-- Remembers what the machines of a column of centrifuges eat and make, which the tracer needs. The column's one supply is its belt of ore,
-- which starts at the top of the second column.
---@param inst table
---@param build table  what `centrifuges.build` is given
local function note_column(inst, build)
  local ore = recipe_data[build.recipe].ingredients[1][1]
  inst.info[build.machine] = {size = 3, product = build.product, others = {build.other}, eats = {ore}, raw = true, circuit = true}
  inst.inputs = {{x = 1, y = 1, item = ore}}
  if build.enrichment then
    local id = build.machine .. "|pair" -- the machines of the pairs take the product and the other item, and the others take the ore
    inst.pair = {id = id, recipe = build.enrichment.recipe}
    inst.info[id] = {size = 3, product = build.product, others = {build.other}, eats = {build.product, build.other}, circuit = true}
  end
end

-- Gives the machines of the pairs of a column the name of their own that `note_column` noted, once the blueprint is made (the lamps are placed
-- by the names the generator knows).
---@param inst table
---@param entities table[]  the entities of the blueprint
local function name_pairs(inst, entities)
  for _, entity in ipairs(inst.pair and entities or {}) do
    if entity.recipe == inst.pair.recipe then
      entity.name = inst.pair.id
    end
  end
end

-- The belts of raw items that no furnace smelts (wood) start at the west end of their row.
---@param grid table
---@param entities table[]
---@param raw_stages table[]
---@param belt string
---@return table[] supplies
local function raw_supplies(grid, entities, raw_stages, belt)
  local supplies = {}
  for index, stage in ipairs(raw_stages) do
    if stage.raw_item then
      local west
      for _, entity in ipairs(entities) do
        local tile = grid.top_left_tile(entity.position, 1, 1)
        if entity.name == belt and tile.y == index - 1 then
          west = math.min(west or tile.x, tile.x)
        end
      end
      supplies[#supplies + 1] = {x = west, y = index - 1, item = stage.raw_item}
    end
  end
  return supplies
end

-- The recipes that the force of an environment has not researched: the game of every environment has the assembling machines 2 and 3 and the
-- beacon, and an environment without the research of one builds as it did before the machine was there (and one that leaves out the
-- productivity module locks that).
---@param environment table
---@return string[]
function harness.locked_recipes(environment)
  local locked = {}
  if not environment.assembler2 then
    locked[#locked + 1] = "assembling-machine-2"
  end
  if not environment.assembler3 then
    locked[#locked + 1] = "assembling-machine-3"
  end
  if not environment.beacon then
    locked[#locked + 1] = "beacon"
  end
  if environment.no_productivity then
    locked[#locked + 1] = "productivity-module"
  end
  return locked
end

-- A fresh set of the repo's modules, watched so that every blueprint says what its machines eat and make.
---@param environment table
---@param design "new"|"old"
---@return table inst  with `generate(recipe, rate)` and `check(result)`
local function instance(environment, design)
  for name in pairs(package.loaded) do
    if name:match("^scripts%.") then package.loaded[name] = nil end
  end
  local generator, planner, rows, grid = require("scripts.generator"), require("scripts.planner"), require("scripts.layout.rows"), require("scripts.grid")
  local inst = {info = {}, inputs = {}}
  local request
  local plan_tree, build, build_pure = planner.plan_tree, rows.build, rows.build_pure
  planner.plan_tree = function(tree_request) request = tree_request.root; return plan_tree(tree_request) end
  rows.build = function(root, names)
    note_machines(inst, root, request)
    local entities, raw_stages, entries = build(root, names)
    inst.inputs = raw_supplies(grid, entities, raw_stages, names.belt)
    return entities, raw_stages, entries
  end
  rows.build_pure = function(root, names, options)
    note_machines(inst, root, request)
    local entities, supplies = build_pure(root, names, options)
    inst.inputs = supplies
    return entities, supplies
  end
  local centrifuges = require("scripts.centrifuges")
  local build_block = centrifuges.build_block
  centrifuges.build_block = function(build) -- the column on its own is built through it too, and so is the one a fuel cell takes both items from
    note_column(inst, build)
    return build_block(build)
  end
  local force = builders.fake_force{locked = harness.locked_recipes(environment), bulk_inserter_capacity_bonus = BULK_BONUS}
  function inst.generate(recipe, rate)
    inst.info, inst.inputs, inst.pair = {}, {}, nil
    local result = generator.generate(recipe, rate, design == "new" and force or nil)
    if result then
      name_pairs(inst, result.entities)
    end
    return result and {entities = result.entities, info = inst.info, inputs = inst.inputs, product = recipe_data[recipe].results[1][1]}
  end
  function inst.check(result)
    return harness.problems(result, environment, design)
  end
  return inst
end

-- What the validator and the belt tracer find wrong with a blueprint (an empty list when it is sound).
---@param result table
---@param environment table
---@param design "new"|"old"
---@return string[]
function harness.problems(result, environment, design)
  local catalog = builders.a_catalog{pole_supply_radius = 2.5, pole_wire_reach = 7.5}
  local machines, raw, raw_lanes, raw_second_lanes, other_products = {}, {}, {}, {}, {}
  for id, info in pairs(result.info) do
    catalog[id] = {kind = "machine", width = info.size, height = info.size, needs_power = info.burns == nil, fluid_input = info.fluid or nil, circuit = info.circuit}
    machines[id] = {size = info.size, eats = info.eats, makes = info.product}
    for _, other in ipairs(info.others or {}) do
      other_products[#other_products + 1] = other
    end
    if info.raw then
      raw[id] = true
      raw_lanes[id] = info.burns and {info.eats[1], info.burns} or info.eats
      if info.wide then raw_second_lanes[id] = {info.eats[1]} end
    end
  end
  for _, chest in ipairs(CHESTS) do
    catalog[chest] = {kind = "chest", width = 1, height = 1}
  end
  local problems = validator.validate(result.entities, catalog)
  local options = {machines = machines, raw = raw, product = result.product, other_products = other_products, supplies = result.inputs}
  if design == "new" then
    options.raw_lanes, options.raw_second_lanes, options.underground_reach = raw_lanes, raw_second_lanes, environment.fast and 7 or 5
    if environment.fast then
      options.belt, options.splitter, options.underground = "fast-transport-belt", "fast-splitter", "fast-underground-belt"
    end
  end
  for _, problem in ipairs(tracer.problems(result.entities, options)) do
    problems[#problems + 1] = problem
  end
  return problems
end

-- The generators of an environment, one for each design: sets the fake game too.
---@param letter "a"|"b"|"c"|"d"|"e"|"f"|"g"|"h"|"i"|"j"|"k"|"l"|"m"|"n"|"o"
---@return table  {new = inst, old = inst}
function harness.environment(letter)
  local environment = assert(ENVIRONMENTS[letter], "verify: no environment " .. tostring(letter))
  _G.prototypes = fake_game(environment)
  return {new = instance(environment, "new"), old = instance(environment, "old")}
end

-- A force that has researched what the environment has, as the design `new` of `harness.environment` builds with: for the most a recipe makes in it.
---@param letter "a"|"b"|"c"|"d"|"e"|"f"|"g"|"h"|"i"|"j"|"k"|"l"|"m"|"n"|"o"
---@return table
function harness.force_of(letter)
  local environment = assert(ENVIRONMENTS[letter], "verify: no environment " .. tostring(letter))
  return builders.fake_force{locked = harness.locked_recipes(environment), bulk_inserter_capacity_bonus = BULK_BONUS}
end

return harness
