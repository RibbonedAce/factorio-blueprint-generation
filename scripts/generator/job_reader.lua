-- scripts/generator/job_reader.lua
-- A job, what one call of the generator works with: which kind of blueprint the recipe picked gets (belts, plants, a chain of them), the parts it
-- splits into, the machines that make its fluids and what the force has unlocked. Part of the generator (scripts/generator.lua).

local config = require("scripts.config")
local planner = require("scripts.planner")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game_data")
local recipe_tree = require("scripts.generator.recipe_tree")
local accounting = require("scripts.generator.accounting")

local job_reader = {}

local in_order = accounting.in_order

-- What one call to `generator.generate` works with, built once and not changed afterwards.
-- The steps of the generator take it instead of the same values each: what the player asked
-- for, the tree of steps that makes it with their machines, and the game's numbers.
---@class bpgen.Job
---@field item_name string  the product of the recipe the player picked, or the one of its products picked (of a recipe that makes several)
---@field kind "belts"|"fluid_row"|"fluid_plant"|"item_fluid_chain"|"nested_chain"|"cracking"  how it is laid out (a nested chain is the blueprint of `item_fluid_chain.build_nested`: an item made from two items on belts and a fluid that a chain of its own makes; an item fluid chain is the blueprint of scripts/item_fluid_chain.lua, a fluid made from two items and a fluid, one item made in plants and the other on belts; cracking is the blueprint of scripts/cracking.lua, a recipe whose other products are cracked into the one asked for); the others: columns of machines with belts, a row of machines that make a fluid from a fluid (see scripts/fluid_row.lua), or plants that make an item from a fluid with the machines that make the fluid (see scripts/fluid_plant.lua)
---@field source? bpgen.StageData  of cracking: the step of the oil recipe, for the product its blueprint makes
---@field cracking? bpgen.StageData[]  of cracking: the steps that crack, in the order the fluids pass them (see `config.cracking`)
---@field leftover? bpgen.StageData  of cracking: the step that turns the fluid left after them into an item, when the config names one
---@field consumer? bpgen.StageData  of cracking: the step of the recipe picked, when it makes something of the oil recipe's product (see `config.cracked_fluids`)
---@field maker? bpgen.StageData  of a fluid plant: the step that makes the fluid the recipe takes
---@field made_fluid? string  of a fluid plant: the fluid of its recipe that the step makes (the other one, if it takes two, comes in by a pipe)
---@field parts? bpgen.ChainParts  of an item fluid chain: the step that makes the item made in plants (with `maker` and `made_fluid` for the machines that make its fluid) and the steps that make the other item on belts
---@field nested? bpgen.NestedParts  of a nested chain: the steps that make its two items and the recipe of the chain that makes its fluid
---@field chain_job? bpgen.Job  of a nested chain: the job of the chain that makes its fluid (see `nested`)
---@field rate_per_minute number  how much of it
---@field root bpgen.StageData  the step of the recipe the player picked, with the steps below it that make what it takes
---@field names bpgen.SharedNames  the prototype names every column builds with
---@field belt_speed number
---@field inserter bpgen.InserterData
---@field long_inserter bpgen.InserterData  the long-handed inserter's, or the plain inserter's when the game has none
---@field fast_inserter? bpgen.InserterData  the fast inserter's, when the force has researched it and the game gives its speed; nil: no fast inserters
---@field bulk_inserter? bpgen.InserterData  the same for the bulk inserter
---@field storage_chest? string  the prototype name of the storage chest, when the force has researched it and the game has it
---@field lamp_supply_distance? number  how far a pole powers, when the blueprint gets lamps (the force has unlocked the small lamp); nil: no lamps
---@field labels boolean  whether the belts the player brings in get display panels (see scripts/labels.lua)
---@field row_labels boolean  whether the start of the pipe that brings the fluid into a row of machines that make a fluid gets a display panel (the force has unlocked the display panel)
---@field inputs? bpgen.InputOptions  asks for the design that brings in one belt of each material (see scripts/inputs.lua); nil for the original design, a belt of raw items for every chain

-- A job for one part of a blueprint that is made of several (see scripts/item_fluid_chain.lua): this job with the fields given instead, such as another
-- step as its root and a rate of its own. It reads everything else from this job.
---@param job bpgen.Job
---@param fields table
---@return bpgen.Job
function job_reader.part_of(job, fields)
  return setmetatable(fields, {__index = job}) --[[@as bpgen.Job]]
end

-- The fluid of a plant's recipe that a row of machines makes: the one the config names a recipe for (the first one, which then has no
-- recipe to make it, when it names none). Nil when it names a recipe for more than one.
---@param recipe bpgen.Recipe
---@return string|nil
local function made_fluid_of(recipe)
  local made = {}
  for _, fluid in ipairs(recipe.fluids) do
    if config.fluid_makers[fluid.name] then
      made[#made + 1] = fluid.name
    end
  end
  if #made > 1 then
    return nil
  end
  return made[1] or recipe.fluids[1].name
end

-- Whether the recipe of a step is one for plants: one fluid or two and nothing else, or one raw item and one fluid that the config has
-- a recipe for (a recipe that takes a fluid that is raw and an item goes on belts, to a machine with a fluid input).
---@param stage bpgen.StageData
---@return boolean
local function takes_fluids_for_plants(stage)
  local items, fluids = #stage.recipe.ingredients, #stage.recipe.fluids
  if items == 0 then
    return fluids == 1 or fluids == 2
  end
  return items == 1 and fluids == 1 and #stage.suppliers == 0 and config.fluid_makers[stage.recipe.fluids[1].name] ~= nil
end

-- Whether a step is made in plants from fluids alone (sulfur: petroleum gas and water), which a blueprint of an item fluid chain builds with the
-- machines that make its fluid.
---@param stage bpgen.StageData
---@return boolean
local function is_plants_step(stage)
  return #stage.suppliers == 0 and #stage.recipe.ingredients == 0 and planner.is_plant_recipe(stage.recipe, stage.item)
end

-- Whether no step of the tree takes a fluid, which the layout of belts builds from raw items.
---@param stage bpgen.StageData
---@return boolean
local function takes_no_fluid(stage)
  if #stage.recipe.fluids > 0 then
    return false
  end
  for _, supplier in ipairs(stage.suppliers) do
    if not takes_no_fluid(supplier) then
      return false
    end
  end
  return true
end

-- The parts of a recipe with one made item, made in plants, and one raw item (explosives: sulfur made in plants, and coal): the raw one has
-- no machines, only a belt that comes in. Nil for any other recipe with one made item.
---@param root bpgen.StageData
---@return bpgen.ChainParts|nil
local function raw_item_parts_of(root)
  if root.raw_item and is_plants_step(root.suppliers[1]) then
    return {plants = root.suppliers[1], raw_item = root.raw_item}
  end
  return nil
end

-- The parts of a recipe with two made items, when one is made in plants and the other on belts, in either order; nil for any other two.
---@param first bpgen.StageData
---@param second bpgen.StageData
---@return bpgen.ChainParts|nil
local function two_made_parts_of(first, second)
  if is_plants_step(first) and takes_no_fluid(second) then
    return {plants = first, belts = second}
  end
  if is_plants_step(second) and takes_no_fluid(first) then
    return {plants = second, belts = first}
  end
  return nil
end

-- The steps that make the two items of a recipe that takes two items and a fluid, when one is made in plants and the other on belts (iron
-- plate), or is raw, or nil.
---@param root bpgen.StageData
---@return bpgen.ChainParts|nil
local function chain_parts_of(root)
  if #root.recipe.ingredients ~= 2 or #root.recipe.fluids ~= 1 then
    return nil
  end
  if #root.suppliers == 1 then
    return raw_item_parts_of(root)
  end
  return #root.suppliers == 2 and two_made_parts_of(root.suppliers[1], root.suppliers[2]) or nil
end

-- The parts of a recipe that takes two items and a fluid when both items are made on belts and a chain of its own makes the fluid (battery:
-- iron plate, copper plate and sulfuric acid), or nil.
---@param root bpgen.StageData
---@return bpgen.NestedParts|nil
local function nested_parts_of(root)
  if #root.recipe.ingredients ~= 2 or #root.recipe.fluids ~= 1 or #root.suppliers ~= 2 or root.recipe.products[1].type == "fluid" then
    return nil
  end
  local chain_recipe = config.fluid_chains[root.recipe.fluids[1].name]
  if chain_recipe and takes_no_fluid(root.suppliers[1]) and takes_no_fluid(root.suppliers[2]) then
    return {first = root.suppliers[1], second = root.suppliers[2], chain_recipe = chain_recipe}
  end
  return nil
end

-- The step that makes the fluid a step that is made in plants takes from a row of machines, and the name of that fluid. Nil and the message
-- for the player when the config names no recipe for it, or more than one of its fluids has one.
---@param stage bpgen.StageData  made in plants
---@param force LuaForce|nil
---@return bpgen.StageData|nil maker
---@return string|nil fluid
---@return LocalisedString|nil error_message
local function read_made_fluid(stage, force)
  local fluid = made_fluid_of(stage.recipe)
  if not fluid then
    return nil, nil, messages.fluid_row_recipe(stage.item)
  end
  local maker, problem = recipe_tree.read_maker(fluid, force)
  if not maker then
    return nil, nil, problem
  end
  return maker, fluid
end

-- How a recipe is laid out, and what its layout needs of the game.
---@class bpgen.Arrangement
---@field kind "belts"|"fluid_row"|"fluid_plant"|"item_fluid_chain"|"nested_chain"|"cracking"
---@field root bpgen.StageData  the step of the recipe the player picked, with the steps below it
---@field source? bpgen.StageData
---@field cracking? bpgen.StageData[]
---@field leftover? bpgen.StageData
---@field consumer? bpgen.StageData
---@field maker? bpgen.StageData  the step that makes the fluid the plants take
---@field nested? bpgen.NestedParts
---@field made_fluid? string
---@field parts? bpgen.ChainParts

-- The parts of an item fluid chain: the step made in plants and either the steps that make the other item on belts or the name of that item
-- when it is raw (it comes in by a belt and has no machines).
---@class bpgen.ChainParts
---@field plants bpgen.StageData
---@field belts? bpgen.StageData
---@field raw_item? string

-- The parts of a nested chain: the steps that make its two items on belts and the recipe of the chain that makes its fluid.
---@class bpgen.NestedParts
---@field first bpgen.StageData
---@field second bpgen.StageData
---@field chain_recipe string

-- The layout of a recipe with plants made of a step: the step that makes the fluid they take, and what the layout is called. Nil and the
-- message for the player when the fluid has no recipe to make it.
---@param plants bpgen.StageData  the step made in plants
---@param kind "fluid_plant"|"item_fluid_chain"
---@param parts bpgen.ChainParts|nil
---@param force LuaForce|nil
---@return bpgen.Arrangement|nil
---@return LocalisedString|nil error_message
local function read_plants_layout(plants, kind, parts, force)
  local maker, fluid, problem = read_made_fluid(plants, force)
  if not maker then
    return nil, problem
  end
  return {kind = kind, maker = maker, made_fluid = fluid, parts = parts}
end

-- How the recipe is laid out: "fluid_row" for one that makes a fluid, "item_fluid_chain" for one that makes a fluid from two items and a fluid,
-- one of the items made in plants and the other on belts, "fluid_plant" for one that makes an item from one fluid or two, or one fluid and
-- one raw item, and nothing else, with the step that makes the fluid and the name of the fluid it makes, and "belts" for the others. Nil
-- and the message for the player when the fluid of a plant has no recipe to make it.
---@param root bpgen.StageData  the step of the recipe the player picked
---@param force LuaForce|nil
---@return bpgen.Arrangement|nil
---@return LocalisedString|nil error_message
local function read_layout(root, force)
  local makes_fluid = root.recipe.products[1].type == "fluid"
  local parts = #root.recipe.ingredients > 0 and chain_parts_of(root) or nil
  if parts then
    return read_plants_layout(parts.plants, "item_fluid_chain", parts, force)
  end
  local nested = nested_parts_of(root)
  if nested then
    return {kind = "nested_chain", nested = nested}
  end
  if makes_fluid then
    return {kind = "fluid_row"}
  end
  if not takes_fluids_for_plants(root) then
    return {kind = "belts"}
  end
  return read_plants_layout(root, "fluid_plant", nil, force)
end

-- How the other products of a step's recipe are dealt with for the product it is asked for (see `config.cracking`), or nil.
---@param stage bpgen.StageData
---@return bpgen.CrackingRecipes|nil
local function cracking_of(stage)
  local by_product = config.cracking[stage.recipe.name]
  return by_product and by_product[stage.item]
end

-- Whether the game's recipe makes the fluid.
---@param prototype LuaRecipePrototype
---@param fluid_name string
---@return boolean
local function makes(prototype, fluid_name)
  for _, product in ipairs(prototype.products) do
    if product.name == fluid_name then
      return true
    end
  end
  return false
end

-- The step of a recipe by its name, or nil and the message for the player when the game lacks it or it cannot be read. With `kept`,
-- the fluid the blueprint makes of what is left over, a recipe that does not make it only handles the runoff, so its machines take no
-- productivity modules: each item more that they made of it would fill the leftover's belt, which holds the most the blueprint makes.
---@param name string
---@param force LuaForce|nil
---@param kept string|nil
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
local function named_step(name, force, kept)
  local prototype = prototypes.recipe[name]
  if not prototype then
    return nil, messages.missing_prototype()
  end
  return recipe_tree.read_root(prototype, force, nil, kept ~= nil and not makes(prototype, kept))
end

-- The arrangement of a recipe whose other products are cracked: each of the recipes that deal with them read as a step. Nil and the
-- message for the player when the game lacks one, or one cannot be read.
---@param root bpgen.StageData  whose recipe has other products to deal with
---@param force LuaForce|nil
---@return bpgen.Arrangement|nil
---@return LocalisedString|nil error_message
local function read_cracking_layout(root, force)
  local recipes = cracking_of(root) --[[@as bpgen.CrackingRecipes]]
  local arrangement = {kind = "cracking", source = root, cracking = {}}
  local kept = recipes.leftover and root.item -- nil without a leftover: then every step makes the blueprint's fluid
  for index, name in ipairs(recipes.crack) do
    local stage, problem = named_step(name, force, kept)
    if not stage then
      return nil, problem
    end
    arrangement.cracking[index] = stage
  end
  if recipes.leftover then
    local stage, problem = named_step(recipes.leftover, force, kept)
    if not stage then
      return nil, problem
    end
    arrangement.leftover = stage
  end
  return arrangement
end

-- The oil recipe whose blueprint makes the one fluid a step takes, when the step takes nothing else and makes a fluid and the config
-- names one (`config.cracked_fluids`); else nil.
---@param stage bpgen.StageData
---@return string|nil
local function oil_recipe_of(stage)
  local recipe = stage.recipe
  if #recipe.ingredients > 0 or #recipe.fluids ~= 1 or recipe.products[1].type ~= "fluid" then
    return nil
  end
  return config.cracked_fluids[recipe.fluids[1].name]
end

-- The arrangement of a recipe that takes a fluid of an oil recipe: that recipe's blueprint for the fluid, with the plants of the recipe
-- picked as its consumer. Nil and the message for the player when the game lacks the oil recipe, or one that does not make the fluid.
---@param root bpgen.StageData  the step of the recipe picked
---@param force LuaForce|nil
---@return bpgen.Arrangement|nil
---@return LocalisedString|nil error_message
local function read_consumer_layout(root, force)
  local fluid = root.recipe.fluids[1].name
  local prototype = prototypes.recipe[oil_recipe_of(root)]
  if not (prototype and makes(prototype, fluid)) then
    return nil, messages.missing_prototype()
  end
  local source, problem = recipe_tree.read_root(prototype, force, fluid)
  if not source then
    return nil, problem
  end
  local arrangement, layout_problem = read_cracking_layout(source, force)
  if arrangement then
    arrangement.consumer = root
  end
  return arrangement, layout_problem
end

-- The reader of the layout of the step of the recipe picked.
---@param root bpgen.StageData
---@return fun(root: bpgen.StageData, force: LuaForce|nil): bpgen.Arrangement|nil, LocalisedString|nil
local function layout_reader(root)
  if cracking_of(root) then
    return read_cracking_layout
  end
  return oil_recipe_of(root) and read_consumer_layout or read_layout
end

---@type fun(recipe_name: string, rate_per_minute: number, force: LuaForce|nil, product_name?: string): bpgen.Job|nil, LocalisedString|nil
local read_job

-- The step of the recipe the player picked, with the steps below it, and how the recipe is laid out (the arrangement has the step as its
-- `root`), or nil and the message for the player.
---@param prototype LuaRecipePrototype
---@param force LuaForce|nil
---@param product_name? string  the product picked, of a recipe that makes several
---@return bpgen.Arrangement|nil
---@return LocalisedString|nil error_message
local function read_arrangement(prototype, force, product_name)
  local root, problem = recipe_tree.read_root(prototype, force, product_name)
  if not root then
    return nil, problem
  end
  local arrangement, layout_problem = layout_reader(root)(root, force)
  if arrangement then
    arrangement.root = root
  end
  return arrangement, layout_problem
end

-- Gives a nested chain the job of the chain that makes its fluid. Nil and the message for the player when the recipe of that chain cannot
-- be read, or is not read as a chain: with no recipe for one of its items, which it then takes as a raw item, it can be a row of machines.
---@param job bpgen.Job  of a nested chain
---@param force LuaForce|nil
---@return bpgen.Job|nil
---@return LocalisedString|nil error_message
local function with_chain_job(job, force)
  local nested = job.nested --[[@as bpgen.NestedParts]]
  local chain_job, problem = read_job(nested.chain_recipe, 1, force)
  if not chain_job then
    return nil, problem
  end
  if chain_job.kind ~= "item_fluid_chain" then
    return nil, messages.made_fluid(job.item_name, job.root.recipe.fluids[1].name)
  end
  job.chain_job = chain_job
  return job, nil
end

-- The job with the arrangement of its recipe set on it: its product, its rate, its root and kind, the machines that make a fluid and, for a
-- nested chain, the job of the chain that makes its fluid. Nil and the message for the player when it cannot have that chain (see
-- `with_chain_job`).
---@param job bpgen.Job
---@param rate_per_minute number
---@param arrangement bpgen.Arrangement
---@param force LuaForce|nil
---@return bpgen.Job|nil
---@return LocalisedString|nil error_message
local function arranged(job, rate_per_minute, arrangement, force)
  job.item_name, job.rate_per_minute, job.root, job.kind = arrangement.root.item, rate_per_minute, arrangement.root, arrangement.kind
  job.maker, job.made_fluid, job.parts, job.nested = arrangement.maker, arrangement.made_fluid, arrangement.parts, arrangement.nested
  job.source, job.cracking, job.leftover, job.consumer = arrangement.source, arrangement.cracking, arrangement.leftover, arrangement.consumer
  if not arrangement.nested then
    return job
  end
  return with_chain_job(job, force)
end

-- The arrangements that make an item from fluids, which a step of a recipe can be made in as a block (see scripts/plants_block.lua).
local PLANTS_KINDS = {fluid_plant = true, item_fluid_chain = true, nested_chain = true}

-- The job of the part of a recipe that makes a step in plants, or in a row of machines that make a fluid: the step with the steps below it, laid out as
-- `read_layout` says, when that is one of `kinds`. Nil and no message when it is another, nil and the message for the player when the part cannot be read.
-- The rate of the job is a placeholder (1 a minute): the part is planned for the share of the rate that asks of it (`plan_blocks`, `plan_fluid_block` in scripts/generator/kinds/belts.lua), and the
-- most it makes does not depend on the rate.
---@param job bpgen.Job  of the recipe picked, from which the part reads the buildings
---@param stage bpgen.StageData
---@param kinds table<string, true>
---@param force LuaForce|nil
---@return bpgen.Job|nil part
---@return LocalisedString|nil error_message
local function read_part(job, stage, kinds, force)
  local arrangement, problem = read_layout(stage, force)
  if not arrangement or not kinds[arrangement.kind] then
    return nil, problem
  end
  arrangement.root = stage
  return arranged(job_reader.part_of(job, {}), 1, arrangement, force)
end

-- The leaf of the tree of a recipe for a step that is made in plants: the step with nothing below it, and the job of that part, with the steps
-- below the step. Nil when the step is not made in plants (nil too for the message), or nil and the message for the player when the part cannot
-- be read (the fluid its plants take has no recipe to make it).
---@param job bpgen.Job  of the recipe picked, from which the part reads the buildings
---@param stage bpgen.StageData
---@param force LuaForce|nil
---@return bpgen.StageData|nil leaf
---@return LocalisedString|nil error_message
local function plants_leaf_of(job, stage, force)
  local part, problem = read_part(job, stage, PLANTS_KINDS, force)
  if not part then
    return nil, problem
  end
  local leaf = {}
  for key, value in pairs(stage) do
    leaf[key] = value
  end
  leaf.suppliers, leaf.raw_item, leaf.plants = {}, nil, {job = part}
  return leaf, nil
end

-- Replaces the steps below `stage` that are made in plants by their leaves (see `plants_leaf_of`), going down the steps that are not. Gives the
-- message for the player when a part cannot be read.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@param force LuaForce|nil
---@return LocalisedString|nil error_message
local function split_plants(job, stage, force)
  for index, supplier in ipairs(stage.suppliers) do
    local leaf, problem = plants_leaf_of(job, supplier, force)
    if not leaf and not problem then
      problem = split_plants(job, supplier, force)
    end
    if problem then
      return problem
    end
    stage.suppliers[index] = leaf or supplier
  end
  return nil
end

-- The arrangements that make a fluid, which a step of a recipe that takes it can take it from, as a block (see scripts/layout/rows.lua).
local SUPPLIER_KINDS = {fluid_row = true, item_fluid_chain = true}

-- The first fluid a step takes that machines make (the config names a recipe for it), as the recipe has it, or nil.
---@param stage bpgen.StageData
---@return {name: string, amount: number}|nil
local function made_fluid_taken_by(stage)
  for _, fluid in ipairs(stage.recipe.fluids) do
    if config.fluid_makers[fluid.name] or config.fluid_chains[fluid.name] then
      return fluid
    end
  end
  return nil
end

-- The part that makes the fluid a step takes: the recipe the config names for the fluid (a row of machines, a chain), read like the recipe of any part.
-- Nil and the message for the player when the game has no such recipe or the recipe is not laid out as one that makes a fluid.
---@param job bpgen.Job
---@param stage bpgen.StageData  the step that takes the fluid
---@param fluid {name: string, amount: number}
---@param force LuaForce|nil
---@return {job: bpgen.Job, fluid: string, amount: number}|nil
---@return LocalisedString|nil error_message
local function fluid_supplier_of(job, stage, fluid, force)
  local prototype = prototypes.recipe[config.fluid_chains[fluid.name] or config.fluid_makers[fluid.name]]
  if not prototype then
    return nil, messages.chain_problem("no-recipe", fluid.name)
  end
  local root, problem = recipe_tree.read_root(prototype, force)
  if not root then
    return nil, problem
  end
  local part
  part, problem = read_part(job, root, SUPPLIER_KINDS, force)
  if not part then
    return nil, problem or messages.made_fluid(stage.item, fluid.name)
  end
  return {job = part, fluid = fluid.name, amount = fluid.amount}, nil
end

-- Gives every step of a recipe on belts that takes a fluid that machines make a part of its own that makes it (the steps made in plants, whose parts
-- take care of their fluids, aside). Gives the message for the player when a part cannot be read.
---@param job bpgen.Job
---@param force LuaForce|nil
---@return LocalisedString|nil error_message
local function split_fluid(job, force)
  for _, stage in ipairs(in_order(job.root, {})) do
    local fluid = not stage.plants and made_fluid_taken_by(stage)
    if fluid then
      local supplier, problem = fluid_supplier_of(job, stage, fluid, force)
      if not supplier then
        return problem
      end
      stage.fluid_supplier = supplier
    end
  end
  return nil
end

-- The job with its arrangement set (see `arranged`) and, for a recipe on belts, the steps made in plants split off (see `split_plants`) and the parts
-- that make the fluids its steps take (see `split_fluid`).
---@param job bpgen.Job  with what the game says
---@param prototype LuaRecipePrototype
---@param rate_per_minute number
---@param force LuaForce|nil
---@param product_name? string  the product picked, of a recipe that makes several
---@return bpgen.Job|nil
---@return LocalisedString|nil error_message
local function arranged_job(job, prototype, rate_per_minute, force, product_name)
  local arrangement, problem = read_arrangement(prototype, force, product_name)
  if not arrangement then
    return nil, problem
  end
  local arranged_one
  arranged_one, problem = arranged(job, rate_per_minute, arrangement, force)
  if not arranged_one then
    return nil, problem
  end
  if arranged_one.kind ~= "belts" then
    return arranged_one, nil
  end
  problem = split_plants(arranged_one, arranged_one.root, force) or split_fluid(arranged_one, force)
  return not problem and arranged_one or nil, problem
end

-- The job for this request, or nil and the message for the player when the recipe is
-- not supported or something it needs is missing from the game. The rate is of the
-- product of the recipe, or of the one picked of a recipe that makes several.
---@param recipe_name string  the recipe the player picked
---@param rate_per_minute number
---@param force LuaForce|nil  whose research decides the design of the inputs; nil takes the original
---@param product_name? string  the product picked, of a recipe that makes several; the one picked at the start when nil
---@return bpgen.Job|nil
---@return LocalisedString|nil error_message
function read_job(recipe_name, rate_per_minute, force, product_name)
  local prototype, problem = recipe_tree.picked_recipe(recipe_name)
  if not prototype then
    return nil, problem
  end
  local job
  job, problem = game_data.read_buildings(force)
  if not job then
    return nil, problem
  end
  job, problem = arranged_job(job --[[@as bpgen.Job]], prototype, rate_per_minute, force, product_name)
  if not job then
    return nil, problem
  end
  return game_data.add_unlocked(job, force) -- adds what the force has unlocked
end

job_reader.read_job = read_job -- the modules after this one ask it too

return job_reader
