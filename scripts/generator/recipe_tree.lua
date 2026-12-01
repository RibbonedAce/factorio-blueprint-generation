-- scripts/generator/recipe_tree.lua
-- The recipes of the game as a tree of steps: the recipe and the machine (the config's choices) for the item a player picks and for each item its
-- recipe takes, down to the raw items, with what the game says of each machine. Part of the generator (scripts/generator.lua).

local config = require("scripts.config")
local chain = require("scripts.chain")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game_data")
local module_data = require("scripts.generator.module_data")
local recipes = require("scripts.recipes")

local recipe_tree = {}

-- Copy a recipe prototype into a plain table for the planner: the items it takes in `ingredients`, the fluids in `fluids` (the
-- layout brings them in through pipes, which only a step with two or more inputs can have: see `fluid_problem` in scripts/generator/stage_checks.lua). Each product
-- says whether it is an item or a fluid (only the planner of cracking, scripts/planner/cracking.lua, takes a recipe with more than one).
---@param prototype LuaRecipePrototype
---@return bpgen.Recipe
local function read_recipe(prototype)
  local recipe = {name = prototype.name, energy = prototype.energy, ingredients = {}, fluids = {}, products = {}}
  for _, ingredient in ipairs(prototype.ingredients) do
    local list = ({item = recipe.ingredients, fluid = recipe.fluids})[ingredient.type]
    assert(list, "generator: the game gives an ingredient of the type " .. tostring(ingredient.type) .. " in the recipe " .. prototype.name)
    list[#list + 1] = {name = ingredient.name, amount = ingredient.amount, fluidbox_index = ingredient.fluidbox_index}
  end
  for index, product in ipairs(prototype.products) do
    -- get_product_amount gives the average amount per craft, which also covers
    -- products with a random or ranged amount.
    recipe.products[#recipe.products + 1] = {
      name = product.name, amount = prototype.get_product_amount(index), type = product.type, fluidbox_index = product.fluidbox_index,
    }
  end
  return recipe
end

-- The machine the config picks for a recipe: the one for the first of the recipe's
-- categories that has one, or nil when none has.
---@param prototype LuaRecipePrototype
---@return bpgen.MachineChoice|nil
local function machine_choice(prototype)
  for _, category in ipairs(prototype.categories) do
    local choice = config.machines[category]
    if choice then
      return choice
    end
  end
  return nil
end

-- A recipe that makes an item, with the machine the config picks for it.
---@class bpgen.Candidate
---@field prototype LuaRecipePrototype
---@field choice bpgen.MachineChoice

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

-- The recipes that make `item_name` in a machine the config names, leaving out those that take back what is made from it (see `takes_back`).
---@param item_name string
---@return bpgen.Candidate[]
local function candidate_recipes(item_name)
  local filters = {{filter = "has-product-item", elem_filters = {{filter = "name", name = item_name}}}}
  local found = {}
  for _, prototype in pairs(prototypes.get_recipe_filtered(filters)) do
    local choice = machine_choice(prototype)
    if choice and not takes_back(prototype, item_name) then
      found[#found + 1] = {prototype = prototype, choice = choice}
    end
  end
  return found
end

---@param candidate bpgen.Candidate
---@param force LuaForce|nil  whose research decides the machine
---@return bpgen.Production
local function production_of(candidate, force)
  return {recipe = read_recipe(candidate.prototype), machine = game_data.best_tier(force, candidate.choice.tiers), fuel = candidate.choice.fuel}
end

-- The recipe that makes an item: the one the config names for it (`config.item_makers`, for an item that several recipes make), else
-- the only one there is. Nil and the reason when the named one cannot be built (the item is then refused, not taken as a raw one), or
-- when none or several make an item that is not named.
---@param item_name string
---@return bpgen.Candidate|nil
---@return bpgen.ChainReason|nil reason
local function maker_of(item_name)
  local candidates = candidate_recipes(item_name)
  local named = config.item_makers[item_name]
  if named then
    for _, candidate in ipairs(candidates) do
      if candidate.prototype.name == named then
        return candidate
      end
    end
    return nil, "no-maker"
  end
  if #candidates == 1 then
    return candidates[1]
  end
  return nil, #candidates == 0 and "no-recipe" or "ambiguous"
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
    return production_of(maker, force)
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
---@field fuel string|nil  item the machine burns, set by the config
---@field fuel_use number|nil  how many of `fuel` one machine burns a minute while it crafts; nil when the game does not say
---@field machine_speed number  with the modules the machines take: every productivity module, or a speed module in every slot
---@field slower_speeds? number[]  of machines that take speed modules: their speeds with fewer of them than they have slots, from none up
---@field modules? bpgen.StepModules  the modules the machines may take; nil when none
---@field machine_size integer|nil  nil when the machine is not square
---@field fluid_input boolean  whether the machine has a fluid box that takes a fluid in
---@field energy_source bpgen.EnergySource|nil  nil when the machine runs on something unhandled
---@field fuels table<string, true>  the items the machine can burn, empty for an electric one
---@field suppliers bpgen.StageData[]  the steps that make its made ingredients, in the recipe's order
---@field raw_item string|nil  the raw ingredient that goes with the made ones, if any
---@field fluid_supplier? {job: bpgen.Job, fluid: string, amount: number, max_output: number|nil}  of a step of a recipe on belts that takes a fluid that machines make (petroleum gas): the part that makes it (a row of refineries, a chain), the fluid, how much one craft of the step takes of it, and the most the part makes a minute
---@field plants? {job: bpgen.Job, max_output: number|nil}  a step that is made in plants (plastic bar, explosives, battery) and stands as a block among the columns of machines (see scripts/plants_block.lua): the job of that part, with its own steps below it, and the most it makes a minute; the step has no steps below it in the tree of the recipe

---@param stage bpgen.ChainStage
---@param modules bpgen.AvailableModules|nil  what the force has researched, which changes the numbers of the steps that take it
---@return bpgen.StageData|nil
local function read_stage(stage, modules)
  local machine = prototypes.entity[stage.machine]
  local machine_speed = machine and machine.get_crafting_speed()
  if not (machine and machine_speed) then
    return nil
  end
  local suppliers = {}
  for index, supplier in ipairs(stage.suppliers) do
    suppliers[index] = read_stage(supplier, modules)
    if not suppliers[index] then
      return nil
    end
  end
  local energy_source = game_data.read_energy_source(machine)
  local read = {
    item = stage.item, recipe = stage.recipe, machine = stage.machine, machine_type = machine.type, fuel = stage.fuel,
    fuel_use = game_data.read_fuel_use(machine, stage.fuel),
    machine_speed = machine_speed, machine_size = game_data.square_size(machine), fluid_input = game_data.takes_fluid(machine),
    energy_source = energy_source, fuels = game_data.burnable_by(energy_source), suppliers = suppliers,
    raw_item = stage.raw_item,
  }
  module_data.apply(read, machine, modules)
  return read
end

-- The product of a recipe that is asked for: the one named, which the recipe has to make, or else the one picked at the start for a
-- recipe whose product the player picks (see `recipes.product_choice`), or else its first. Nil for a recipe that makes nothing.
---@param prototype LuaRecipePrototype
---@param product_name string|nil
---@return Product|nil
local function product_of(prototype, product_name)
  local choice = recipes.product_choice(prototype.name)
  local wanted = product_name or (choice and choice.default)
  if not wanted then
    return prototype.products[1]
  end
  for _, product in ipairs(prototype.products) do
    if product.name == wanted then
      return product
    end
  end
  error("generator: the recipe " .. prototype.name .. " does not make " .. wanted)
end

-- The steps for the recipe the player picked with the data of their machines: the step that makes its product, with the steps that
-- make what it takes. Nil and the message for the player when it cannot be made from steps we can build or the game lacks a
-- machine.
---@param prototype LuaRecipePrototype  the recipe picked
---@param force LuaForce|nil  whose research decides the machines
---@param product_name? string  the product asked for, of a recipe that makes several (see `product_of`)
---@param no_productivity? boolean  whether the machines take no productivity modules (see `module_data.available`)
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
function recipe_tree.read_root(prototype, force, product_name, no_productivity)
  local product = product_of(prototype, product_name)
  if not product then
    return nil, messages.unsupported_recipe()
  end
  local choice = machine_choice(prototype)
  if not choice then
    return nil, messages.chain_problem("no-recipe", product.name)
  end
  local picked = {item = product.name, production = production_of({prototype = prototype, choice = choice}, force)}
  local stage, reason, culprit = chain.resolve(product.name, production_lookup(force, picked))
  if not stage then
    ---@cast reason bpgen.ChainReason -- there is always a reason when there is no step
    ---@cast culprit string
    return nil, messages.chain_problem(reason, culprit)
  end
  local root = read_stage(stage, module_data.available(force, no_productivity))
  if not root then
    return nil, messages.missing_prototype()
  end
  return root, nil
end

-- The prototype of the recipe the player picked, or nil and the message for the player when the config does not list it or
-- the game does not have it (another mod could have removed a recipe the config names).
---@param recipe_name string
---@return LuaRecipePrototype|nil
---@return LocalisedString|nil error_message
function recipe_tree.picked_recipe(recipe_name)
  if not config.recipes[recipe_name] then
    return nil, messages.unsupported_pick()
  end
  local prototype = prototypes.recipe[recipe_name]
  if not prototype then
    return nil, messages.chain_problem("no-recipe", recipe_name)
  end
  return prototype, nil
end

-- The step that makes a fluid that a recipe takes: the recipe the config names for it (`config.fluid_makers`) with its machines.
-- Nil and the message for the player when the config names none, or the game does not have it.
---@param fluid_name string
---@param force LuaForce|nil
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
function recipe_tree.read_maker(fluid_name, force)
  local recipe_name = config.fluid_makers[fluid_name]
  local prototype = recipe_name and prototypes.recipe[recipe_name]
  if not prototype then
    return nil, messages.chain_problem("no-recipe", fluid_name)
  end
  return recipe_tree.read_root(prototype, force)
end

-- The recipe the config names to make, beside the column of a step of a recipe on belts, a fluid the step takes: of a chain, of a row of
-- machines or of an oil blueprint. Nil for a fluid that no part of a blueprint makes.
---@param fluid_name string
---@return string|nil
function recipe_tree.supplier_recipe(fluid_name)
  return config.fluid_chains[fluid_name] or config.fluid_makers[fluid_name] or config.oil_fluids[fluid_name]
end

-- The step of that recipe (see `supplier_recipe`) with its machines. Nil and the message for the player when the game lacks the recipe,
-- or it cannot be read.
---@param fluid_name string  one that `supplier_recipe` names a recipe for
---@param force LuaForce|nil
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
function recipe_tree.read_supplier(fluid_name, force)
  local prototype = prototypes.recipe[recipe_tree.supplier_recipe(fluid_name)]
  if not prototype then
    return nil, messages.chain_problem("no-recipe", fluid_name)
  end
  -- an oil recipe makes several fluids, so the one asked for is named
  return recipe_tree.read_root(prototype, force, config.oil_fluids[fluid_name] and fluid_name)
end

-- The machine's size in tiles. `dispatch.problem` has already refused a machine
-- that has none, so it is there by the time anything asks.
---@param stage bpgen.StageData
---@return integer
function recipe_tree.machine_size_of(stage)
  return stage.machine_size --[[@as integer]]
end

return recipe_tree
