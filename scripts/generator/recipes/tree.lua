-- scripts/generator/recipes/tree.lua
-- The recipes of the game as a tree of steps: the recipe and the machine (the best the force can build, found in the game) for the item a player picks
-- and for each item its recipe takes, down to the raw items, with what the game says of each machine. Part of the generator (scripts/generator.lua).

local chain = require("scripts.planner.chain")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game.game_data")
local layout = require("scripts.layout")
local module_data = require("scripts.generator.game.module_data")
local parts = require("scripts.generator.parts")
local part_fuels = require("scripts.generator.parts.fuels")
local part_machines = require("scripts.generator.parts.machines")
local recipe_choices = require("scripts.generator.recipes.choices")
local recipe_product = require("scripts.generator.recipes.product")

local recipe_tree = {}

-- The average amount of a product in a craft, as the game gives it, and the chance of a product that a craft makes only some of the time (nil
-- for one it makes every craft, and for one with an extra count, which is left to the game). The average has to count that chance (the
-- uranium-235 of uranium processing comes in 7 crafts of a thousand): a game whose average leaves it out would be planned 140 times too small,
-- so that is a stop with a message and not a number taken as it comes. The game's own products give no `probability` (the real game leaves the
-- field out, and gives `extra_count_fraction` as 0), only the amount a craft makes and the average, so the chance is the one over the other; a
-- game that does give the `probability` is held to it.
---@param prototype LuaRecipePrototype
---@param product ItemProduct|FluidProduct
---@param average number  as the game gives it
---@param made number  what a craft that makes the product makes of it
---@return number|nil chance
local function chance_of(prototype, product, average, made)
  ---@diagnostic disable-next-line: undefined-field -- the game gives `probability`; an older declaration of the API in the editor lacks it
  local chance = product.probability
  if chance and chance < 1 then
    assert(math.abs(average - made * chance) <= 1e-9 * math.max(1, made),
      "generator: the average amount of " .. product.name .. " in " .. prototype.name .. " does not count its chance of " .. chance)
    return chance
  end
  local found = average / made
  return found < 1 - 1e-9 and found or nil
end

---@param prototype LuaRecipePrototype
---@param index integer
---@return number average
---@return number|nil chance
local function average_amount(prototype, index)
  local average = prototype.get_product_amount(index)
  local product = assert(prototype.products[index], "generator: the recipe " .. prototype.name .. " has no product " .. index)
  local extra = product.extra_count_fraction
  local made = product.amount
  if not made then -- a product with a ranged amount says the least and the most instead
    made = (assert(product.amount_min, "generator: a product of " .. prototype.name .. " says no amount") + assert(product.amount_max, "generator: a product of " .. prototype.name .. " says no amount")) / 2
  end
  if (extra and extra > 0) or made <= 0 then
    return average, nil
  end
  return average, chance_of(prototype, product, average, made --[[@as number]])
end

-- Copy a recipe prototype into a plain table for the planner: the items it takes in `ingredients`, the fluids in `fluids` (the
-- layout brings them in through pipes, which only a step with two or more inputs can have: see `fluid_problem` in scripts/generator/stage_checks.lua). Each product
-- says whether it is an item or a fluid (the planner of cracking, scripts/planner/fluids/cracking.lua, takes a recipe that makes several fluids, and
-- the one of the centrifuges, scripts/planner/uranium/centrifuges.lua, one that makes two items). The amount of a product is its average in a craft
-- (`average_amount`), which also covers products with a random or ranged amount and a chance.
---@param prototype LuaRecipePrototype
---@return bpgen.Recipe
local function read_recipe(prototype)
  local recipe = {name = prototype.name, energy = prototype.energy, ingredients = {}, fluids = {}, products = {}}
  for _, ingredient in ipairs(prototype.ingredients) do
    local list = ({item = recipe.ingredients, fluid = recipe.fluids})[ingredient.type]
    assert(list, "generator: the game gives an ingredient of the type " .. tostring(ingredient.type) .. " in the recipe " .. prototype.name)
    list[#list + 1] = {
      name = ingredient.name, amount = ingredient.amount, fluidbox_index = ingredient.fluidbox_index,
      minimum_temperature = ingredient.minimum_temperature, maximum_temperature = ingredient.maximum_temperature, -- what a fluid ingredient allows of its temperature
    }
  end
  for index, product in ipairs(prototype.products) do
    local average, chance = average_amount(prototype, index)
    recipe.products[#recipe.products + 1] = {
      name = product.name, amount = average, type = product.type, fluidbox_index = product.fluidbox_index, chance = chance,
    }
  end
  return recipe
end

-- The machines of a category that the layouts can draw (a square of a size they know, see `layout.supports_machine_size`), so that a machine of a size
-- they cannot draw does not stand in the way of the ones they can. When the layouts can draw none of them, all stay, and the step is refused with the
-- message for a machine of a size that is not supported (see `stage_checks.stage_problem`), not as a recipe with no machine.
---@param machines bpgen.MachineDescriptor[]
---@return bpgen.MachineDescriptor[]
local function drawable(machines)
  local drawn = {}
  for _, machine in ipairs(machines) do
    if machine.tile_width == machine.tile_height and layout.supports_machine_size(machine.tile_width) then
      drawn[#drawn + 1] = machine
    end
  end
  return #drawn > 0 and drawn or machines
end

-- The machines the game has for a recipe, from the weakest to the best (see `part_machines.of_category`): those of the first of the recipe's
-- categories that has a machine, the ones the layouts can draw when there are any, or nil when no category has a machine.
---@param prototype LuaRecipePrototype
---@return bpgen.MachineDescriptor[]|nil
local function machine_choice(prototype)
  for _, category in ipairs(prototype.categories) do
    local machines = part_machines.of_category(category)
    if #machines > 0 then
      return drawable(machines)
    end
  end
  return nil
end

-- A recipe that makes an item, with the machines the game has for it.
---@class bpgen.Candidate
---@field prototype LuaRecipePrototype
---@field machines bpgen.MachineDescriptor[]

-- Whether a recipe that makes an item takes back something that is made from that item: the recipe that empties a filled barrel takes the filled
-- barrel, which the recipe that fills a barrel makes from the barrel the first gives back. Such a recipe makes the item from what is made from it (a loop),
-- so it is not what makes the item. When the item is the final product of the recipe the player picked, this is the final product being one of the
-- ingredients of a step of its own tree.
---@param prototype LuaRecipePrototype
---@param item_name string  an item the recipe makes
---@return boolean
local function takes_back(prototype, item_name)
  for _, ingredient in ipairs(prototype.ingredients) do
    if ingredient.type == "item" then
      local makers = prototypes.get_recipe_filtered({{filter = "has-product-item", elem_filters = {{filter = "name", name = ingredient.name}}}})
      for _, maker in pairs(makers) do
        for _, taken in ipairs(maker.ingredients) do
          if taken.type == "item" and taken.name == item_name then
            return true
          end
        end
      end
    end
  end
  return false
end

-- The recipes that make `item_name` in a machine the game has, leaving out those that take back what is made from it (see `takes_back`),
-- unless `keep_loops` says to keep them: the recipe derived for the item (`recipe_choices.item_maker`) is one of them even when it looks like a loop.
---@param item_name string
---@param keep_loops? boolean
---@return bpgen.Candidate[]
local function candidate_recipes(item_name, keep_loops)
  local filters = {{filter = "has-product-item", elem_filters = {{filter = "name", name = item_name}}}}
  local found = {}
  for _, prototype in pairs(prototypes.get_recipe_filtered(filters)) do
    local machines = machine_choice(prototype)
    if machines and (keep_loops or not takes_back(prototype, item_name)) then
      found[#found + 1] = {prototype = prototype, machines = machines}
    end
  end
  return found
end

-- What a burner machine burns: the best raw fuel of its categories, nothing for a machine on electricity or one that burns no raw item.
---@param machine bpgen.MachineDescriptor
---@return string|nil
local function fuel_of(machine)
  local source = machine.energy_source
  return source and source.kind == "burner" and part_fuels.best_raw(source.fuel_categories) or nil
end

---@param candidate bpgen.Candidate
---@param force LuaForce|nil  whose research decides the machine
---@param item_name string  the item the row makes, which the policy of the machines is told (a recipe can stand in several rows of one tree)
---@return bpgen.Production
local function production_of(candidate, force, item_name)
  local context = {recipe_name = candidate.prototype.name, item_name = item_name, category = candidate.prototype.categories[1]}
  local name = assert(parts.chosen_or_weakest("machine", force, candidate.machines, context),
    "generator: the game has no machine for " .. candidate.prototype.name)
  local machine
  for _, descriptor in ipairs(candidate.machines) do
    if descriptor.name == name then
      machine = descriptor
    end
  end
  return {recipe = read_recipe(candidate.prototype), machine = name, fuel = fuel_of(machine --[[@as bpgen.MachineDescriptor]])}
end

-- The recipe that makes an item: the only one there is, else the one derived for it (`recipe_choices.item_maker`, the best of the recipes that make
-- it from the map) when several do, or when the only ones look like loops (the barrels). Nil and the reason when the derived one cannot be built
-- though others can (the item is then refused, not taken as a raw one), when none can be built (the item is a raw one that the player supplies), or
-- when several can and none is derived.
---@param item_name string
---@param named string  the derived recipe
---@return bpgen.Candidate|nil
---@return integer count  how many recipes make the item in a machine the game has, the loops kept
local function derived_candidate(item_name, named)
  local candidates = candidate_recipes(item_name, true)
  for _, candidate in ipairs(candidates) do
    if candidate.prototype.name == named then
      return candidate, #candidates
    end
  end
  return nil, #candidates
end

---@param item_name string
---@return bpgen.Candidate|nil
---@return bpgen.ChainReason|nil reason
local function maker_of(item_name)
  local candidates = candidate_recipes(item_name, false)
  if #candidates == 1 then
    return candidates[1]
  end
  local named = recipe_choices.item_maker(item_name)
  if not named then
    return nil, #candidates == 0 and "no-recipe" or "ambiguous"
  end
  local found, count = derived_candidate(item_name, named)
  if found then
    return found
  end
  return nil, count == 0 and "no-recipe" or "no-maker"
end

-- How the game makes an item for a force, in the shape `chain.resolve` asks for (see `bpgen.RecipeLookup`). The recipe the player
-- picked makes its product as it is, whatever other recipes make it too (`picked`, with the product and how it is made); every
-- other item is made by the recipe `maker_of` gives.
---@param force LuaForce|nil
---@param picked {item: string, production: bpgen.Production}
---@return bpgen.RecipeLookup
local function production_lookup(force, picked)
  return function(item_name)
    if item_name == picked.item then
      return picked.production
    end
    local maker, reason = maker_of(item_name)
    if not maker then
      return nil, reason
    end
    return production_of(maker, force, item_name)
  end
end

-- One step of the recipe tree with what the game says about its machine, copied into
-- plain values, and the steps that make its ingredients. Returns nil if something is
-- missing (another mod could have removed or renamed it): the machine, or its crafting
-- speed, for this step or one of the steps below it.
---@class bpgen.StageData  one step and the machine that makes it
---@field item string  the item the step makes
---@field recipe bpgen.Recipe
---@field machine string  machine prototype name
---@field machine_type string  the type of the machine prototype: "furnace" or "assembling-machine", say
---@field fixed_recipe string|nil  the name of the one recipe the machine makes, which the game sets (the rocket silo makes only the rocket part), so a blueprint does not set it
---@field fuel string|nil  item the machine burns, the best raw fuel of its categories (scripts/generator/parts/fuels.lua)
---@field fuel_use number|nil  how many of `fuel` one machine burns a minute while it crafts; nil when the game does not say
---@field machine_speed number  with the modules the machines take: every productivity module, or a speed module in every slot
---@field slower_speeds? number[]  of machines that take speed modules: their speeds with fewer of them than they have slots, from none up
---@field modules? bpgen.StepModules  the modules the machines may take; nil when none
---@field energy_beacon? boolean  whether the beacon of this step holds efficiency modules and is for the energy: its machines' `boosted_speed` is the speed they have without it, and the planner builds it in a column of more than three machines whatever the number of machines (see `module_data.add_beacon`)
---@field boosted_speed? number  of machines a beacon may reach: their speed with their own modules and the beacon's (see `module_data.apply`); nil when none can have one, or the force has no beacon
---@field beacon? bpgen.BeaconData  the beacon that gives the machines that speed
---@field depth integer  how far the step is from the final product: 0 for the step of the recipe picked, one more for each step down, and one more than the step it serves for a step that makes its fluid or cracks what else that makes (see `module_tiers`)
---@field inserters? bpgen.RowInserters  the inserters the policy of the inserters chose for this row; nil only when the game has no plain inserter (the blueprint is then refused)
---@field belt_tier? bpgen.BeltTier  the tier the policy of the belts gave the output belt of this step, when it is not the blueprint's (see scripts/generator/belts/belt_tiers.lua)
---@field belt_speed? number  the speed of the slowest belt the step takes from or drops on, when it is slower than the blueprint's; its inserters are counted with it
---@field input_tiers? table<"a"|"b"|"c"|"d"|"fuel", bpgen.BeltTier>  the tiers the policy of the belts gave the input belts a step's column draws (belt a of a step fed raw items, the second input belt of a step built wide, the belt of fuel of one built wide that eats what another step makes, each woven belt a to d of a step that takes from them), when they are not the blueprint's
---@field machine_size integer|nil  nil when the machine is not square
---@field fluid_input boolean  whether the machine has a fluid box that takes a fluid in
---@field energy_source bpgen.EnergySource|nil  nil when the machine runs on something unhandled
---@field fuels table<string, true>  the items the machine can burn, empty for an electric one
---@field suppliers bpgen.StageData[]  the steps that make its made ingredients, in the recipe's order
---@field raw_item string|nil  the raw ingredient that goes with the made ones, if any
---@field coproducts? string[]  the other ingredients of the step above that this step's recipe makes too (see `bpgen.ChainStage.coproducts`)
---@field output_item? string  of a step whose product is a fluid that its recipe makes from items (the recipe that empties a barrel): the item it makes besides, which is what its machines put on the output belt, since a fluid does not ride one
---@field fluid_supplier? {job: bpgen.Job, fluid: string, amount: number, max_output: number|nil}  of a step of a recipe on belts that takes a fluid that machines make (petroleum gas): the part that makes it (a row of refineries, a chain), the fluid, how much one craft of the step takes of it, and the most the part makes a minute
---@field plants? {job: bpgen.Job, max_output: number|nil}  a step that is made in plants (plastic bar, explosives, battery) and stands as a block among the columns of machines (see scripts/layout/plants/plants_block.lua): the job of that part, with its own steps below it, and the most it makes a minute; the step has no steps below it in the tree of the recipe

-- The name of the one recipe a machine makes, which the game fixes (the rocket silo's), or nil for a machine that makes any recipe of its category. A
-- step is given a machine by the category of its recipe, so the fixed recipe of the machine has to be that recipe.
---@param machine LuaEntityPrototype
---@param recipe bpgen.Recipe
---@return string|nil
local function fixed_recipe_of(machine, recipe)
  local fixed = machine.fixed_recipe -- a recipe prototype
  assert(not fixed or fixed.name == recipe.name, "generator: the machine " .. machine.name .. " makes only " .. tostring(fixed and fixed.name) .. ", not " .. recipe.name)
  return fixed and fixed.name
end

-- A step that feeds another puts its product on a belt to it, from the output side of its machines, which a machine that keeps what it makes (one
-- that makes only one recipe, as the rocket silo makes the rocket part) has none of: such a machine is for a step that nothing takes from, so a game
-- with a recipe that takes its product is a stop with a message and not a blueprint whose next step is never fed.
---@param fed bpgen.ChainStage  the step that takes the product
---@param feeder bpgen.StageData  the step that makes it
local function check_can_feed(fed, feeder)
  assert(not feeder.fixed_recipe, "generator: the machine " .. feeder.machine .. " keeps what it makes, so " .. feeder.item .. " cannot go to the step for " .. fed.item)
end

-- What the game says of a step's machine, with the steps below it, before modules.
---@param stage bpgen.ChainStage
---@param machine LuaEntityPrototype
---@param machine_speed number
---@param suppliers bpgen.StageData[]
---@return bpgen.StageData
local function describe_stage(stage, machine, machine_speed, suppliers)
  local energy_source = game_data.read_energy_source(machine)
  return {
    item = stage.item, recipe = stage.recipe, machine = stage.machine, machine_type = machine.type, fixed_recipe = fixed_recipe_of(machine, stage.recipe), fuel = stage.fuel,
    fuel_use = game_data.read_fuel_use(machine, stage.fuel),
    machine_speed = machine_speed, machine_size = game_data.square_size(machine), fluid_input = game_data.takes_fluid(machine),
    energy_source = energy_source, fuels = game_data.burnable_by(energy_source), suppliers = suppliers,
    raw_item = stage.raw_item, coproducts = stage.coproducts,
  } --[[@as bpgen.StageData]] -- `read_stage` adds the depth, the inserters and the modules
end

---@param stage bpgen.ChainStage
---@param force LuaForce|nil  whose research decides the modules and the beacons of every row
---@param leftover boolean|nil  whether the machines take no productivity modules (see `module_data.available`)
---@param depth integer  how far the step is from the final product (see `bpgen.RowContext.depth`)
---@return bpgen.StageData|nil
local function read_stage(stage, force, leftover, depth)
  local machine = prototypes.entity[stage.machine]
  local machine_speed = machine and machine.get_crafting_speed()
  if not (machine and machine_speed) then
    return nil
  end
  local suppliers = {}
  for index, supplier in ipairs(stage.suppliers) do
    suppliers[index] = read_stage(supplier, force, leftover, depth + 1)
    if not suppliers[index] then
      return nil
    end
    check_can_feed(stage, suppliers[index])
  end
  local read = describe_stage(stage, machine, machine_speed, suppliers)
  local context = game_data.row_context(stage, leftover, depth)
  read.depth, read.inserters = depth, game_data.row_inserters(force, context)
  module_data.apply(read, machine, module_data.for_row(force, context))
  return read
end

-- The steps for the recipe the player picked with the data of their machines: the step that makes its product, with the steps that
-- make what it takes. Nil and the message for the player when it cannot be made from steps we can build or the game lacks a
-- machine.
---@param prototype LuaRecipePrototype  the recipe picked
---@param force LuaForce|nil  whose research decides the machines
---@param product_name? string  the product asked for, of a recipe that makes several (see `recipe_product.of`)
---@param no_productivity? boolean  whether the machines take no productivity modules (see `module_data.available`)
---@param depth? integer  how far the step is from the final product, when it makes something another step takes (0, the default: it is the final product)
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
function recipe_tree.read_root(prototype, force, product_name, no_productivity, depth)
  local product = recipe_product.of(prototype, product_name)
  if not product then
    return nil, messages.unsupported_recipe()
  end
  local machines = machine_choice(prototype)
  if not machines then
    return nil, messages.chain_problem("no-recipe", product.name)
  end
  local picked = {item = product.name, production = production_of({prototype = prototype, machines = machines}, force, product.name)}
  local stage, reason, culprit = chain.resolve(product.name, production_lookup(force, picked))
  if not stage then
    ---@cast reason bpgen.ChainReason -- there is always a reason when there is no step
    ---@cast culprit string
    return nil, messages.chain_problem(reason, culprit)
  end
  local root = read_stage(stage, force, no_productivity, depth or 0)
  if not root then
    return nil, messages.missing_prototype()
  end
  root.output_item = recipe_product.output_item(prototype, product)
  return root, nil
end

-- The prototype of the recipe the player picked, or nil and the message for the player when the game does not have it.
---@param recipe_name string
---@return LuaRecipePrototype|nil
---@return LocalisedString|nil error_message
function recipe_tree.picked_recipe(recipe_name)
  local prototype = prototypes.recipe[recipe_name]
  if not prototype then
    return nil, messages.chain_problem("no-recipe", recipe_name)
  end
  return prototype, nil
end

-- Whether the force has unlocked a recipe and the game has it. Nothing is unlocked without a force, and a recipe the force does not know is not
-- unlocked either.
---@param force LuaForce|nil
---@param recipe_name string
---@return boolean
local function is_unlocked(force, recipe_name)
  if not force then
    return false
  end
  local recipe = force.recipes[recipe_name]
  return recipe ~= nil and recipe.enabled and prototypes.recipe[recipe_name] ~= nil
end

-- The step of the recipe that makes more of the item a step's rate is of from what its machines have in excess (`recipe_choices.enrichment`: the Kovarex
-- process), with its machines and the modules they take, when the force has unlocked it. Nil and no message when there is none for the
-- step or the force has not unlocked it; nil and the message for the player when the game has no machine for it.
---@param stage bpgen.StageData  the step of the recipe picked, which the rate is of
---@param force LuaForce|nil
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
function recipe_tree.read_enrichment(stage, force)
  local name = recipe_choices.enrichment(assert(stage.recipe.name, "generator: a recipe has no name"), stage.item)
  if not (name and is_unlocked(force, name)) then
    return nil, nil
  end
  local prototype = prototypes.recipe[name]
  local machines = machine_choice(prototype)
  if not machines then
    return nil, messages.chain_problem("no-recipe", stage.item)
  end
  local step = production_of({prototype = prototype, machines = machines}, force, stage.item) --[[@as bpgen.ChainStage]]
  step.item, step.suppliers = stage.item, {}
  local read = read_stage(step, force, nil, stage.depth)
  if not read then
    return nil, messages.missing_prototype()
  end
  return read, nil
end

-- The recipes a recipe that makes a fluid needs: its own and those that turn what else it makes into that fluid (`recipe_choices.cracking`).
---@param recipe_name string
---@param fluid_name string
---@return string[]
local function recipes_with_crackings(recipe_name, fluid_name)
  local names, cracking = {recipe_name}, recipe_choices.cracking(recipe_name, fluid_name) or {}
  for _, name in ipairs(cracking.crack or {}) do
    names[#names + 1] = name
  end
  names[#names + 1] = cracking.leftover
  return names
end

-- Whether the force has unlocked a recipe that makes a fluid and the recipes it needs (see `recipes_with_crackings`), and the game has them.
-- Nothing is unlocked without a force, and a recipe the force does not know is not unlocked either.
---@param force LuaForce|nil
---@param recipe_name string
---@param fluid_name string
---@return boolean
local function unlocked_for(force, recipe_name, fluid_name)
  if not force then
    return false
  end
  for _, name in ipairs(recipes_with_crackings(recipe_name, fluid_name)) do
    local recipe = force.recipes[name]
    if not (recipe and recipe.enabled and prototypes.recipe[name]) then
      return false
    end
  end
  return true
end

-- The recipe that makes a fluid for a force: the last of the recipes that make it from a row of machines (`recipe_choices.fluid_supply`) that the
-- force has unlocked (with the recipes that crack what else it makes), the first when it has none or there is no force. Nil for a fluid that no
-- row of machines makes.
---@param fluid_name string
---@param force LuaForce|nil
---@return string|nil
function recipe_tree.fluid_maker(fluid_name, force)
  local supply = recipe_choices.supply_of_kind(fluid_name, "row")
  local tiers = supply and supply.tiers
  if not tiers then
    return nil
  end
  for index = #tiers, 2, -1 do
    if unlocked_for(force, tiers[index], fluid_name) then
      return tiers[index]
    end
  end
  return tiers[1]
end

-- The step of a recipe that makes a fluid, with its machines: of the product that is that fluid when the recipe makes several (an oil recipe).
-- Nil and the message for the player when the game lacks the recipe.
---@param recipe_name string|nil
---@param fluid_name string
---@param force LuaForce|nil
---@param depth integer  of the step: one more than that of the step that takes the fluid
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
local function read_maker_of(recipe_name, fluid_name, force, depth)
  local prototype = recipe_name and prototypes.recipe[recipe_name]
  if not prototype then
    return nil, messages.chain_problem("no-recipe", fluid_name)
  end
  return recipe_tree.read_root(prototype, force, #prototype.products > 1 and fluid_name or nil, nil, depth)
end

-- The step that makes a fluid that a recipe takes: the recipe `fluid_maker` gives for it with its machines. Nil and the message for the player
-- when no row of machines makes the fluid, or the game does not have the recipe.
---@param fluid_name string
---@param force LuaForce|nil
---@param depth integer  of the step: one more than that of the step that takes the fluid
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
function recipe_tree.read_maker(fluid_name, force, depth)
  return read_maker_of(recipe_tree.fluid_maker(fluid_name, force), fluid_name, force, depth)
end

-- Whether some recipe makes, beside the column of a step of a recipe on belts, a fluid the step takes: a chain, a row of machines or an oil
-- blueprint (`recipe_choices.fluid_supply`).
---@param fluid_name string
---@return boolean
function recipe_tree.has_supplier(fluid_name)
  return recipe_choices.fluid_supply(fluid_name) ~= nil
end

-- The step of the recipe that makes the fluid a step takes (see `has_supplier`), with its machines. Nil and the message for the player when the
-- game lacks the recipe, or it cannot be read.
---@param fluid_name string  one that `has_supplier` says yes to
---@param force LuaForce|nil
---@param depth integer  of the step: one more than that of the step that takes the fluid
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
function recipe_tree.read_supplier(fluid_name, force, depth)
  local supply = recipe_choices.fluid_supply(fluid_name)
  local recipe_name = supply and (supply.kind == "row" and recipe_tree.fluid_maker(fluid_name, force) or supply.recipe)
  return read_maker_of(recipe_name, fluid_name, force, depth)
end

-- The names of the machines of a step, the weakest first.
---@param machines bpgen.MachineDescriptor[]
---@return string[]
local function names_of(machines)
  local names = {}
  for index, machine in ipairs(machines) do
    names[index] = machine.name
  end
  return names
end

-- The recipe that makes a fluid a recipe takes, for the machine it is made in: the weakest of the recipes of `recipe_choices.fluid_supply` (a row of machines
-- has the machine of every one of its recipes in the basic recipe). False for a fluid no recipe makes (water, crude oil).
---@param fluid_name string
---@return LuaRecipePrototype|false
local function fluid_maker_prototype(fluid_name)
  local supply = recipe_choices.fluid_supply(fluid_name)
  local name = supply and (supply.tiers and supply.tiers[1] or supply.recipe)
  return name and prototypes.recipe[name] or false
end

-- The recipe that makes an ingredient of a recipe as the generator takes it: the one `maker_of` gives for an item, `fluid_maker_prototype` for a fluid. Nil for
-- a raw item or a fluid no recipe makes. Found once for each ingredient for the game's prototypes, since every recipe that takes it asks.
---@param ingredient Ingredient
---@return LuaRecipePrototype|nil
local function maker_of_ingredient(ingredient)
  local found = parts.memo("maker of " .. ingredient.type .. " " .. ingredient.name, function()
    if ingredient.type ~= "item" then
      return fluid_maker_prototype(ingredient.name)
    end
    local candidate = maker_of(ingredient.name)
    return candidate and candidate.prototype or false
  end)
  return found or nil
end

-- Adds the machines of a recipe, and of the recipes that make what it takes, to `lists`, each recipe once.
---@param prototype LuaRecipePrototype
---@param lists string[][]
---@param seen table<string, true>
local function add_machine_lists(prototype, lists, seen)
  if seen[prototype.name] then
    return
  end
  seen[prototype.name] = true
  local machines = machine_choice(prototype)
  if machines then
    lists[#lists + 1] = names_of(machines)
  end
  for _, ingredient in ipairs(prototype.ingredients) do
    local maker = maker_of_ingredient(ingredient)
    if maker then
      add_machine_lists(maker, lists, seen)
    end
  end
end

-- The machines that each step of the tree of a recipe is made in, one list of names for each step, the weakest first: the machines of the recipe's own
-- category, and those of the recipes that make what it takes down to the raw items, as the generator finds them (`maker_of`), the recipes that make the fluids
-- it takes included. A step can be built when the force can build any machine of its list. A recipe with no machine in the game has no list.
---@param prototype LuaRecipePrototype
---@return string[][]
function recipe_tree.machine_lists(prototype)
  local lists = {}
  add_machine_lists(prototype, lists, {})
  return lists
end

-- The machine's size in tiles. `dispatch.problem` has already refused a machine
-- that has none, so it is there by the time anything asks.
---@param stage bpgen.StageData
---@return integer
function recipe_tree.machine_size_of(stage)
  return stage.machine_size --[[@as integer]]
end

return recipe_tree
