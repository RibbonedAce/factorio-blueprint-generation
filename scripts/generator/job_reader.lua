-- scripts/generator/job_reader.lua
-- A job, what one call of the generator works with: which kind of blueprint the recipe picked gets (belts, plants, a chain of them), the parts it
-- splits into, the machines that make its fluids and what the force has unlocked. Part of the generator (scripts/generator.lua).

local messages = require("scripts.messages")
local planner = require("scripts.planner")
local game_data = require("scripts.generator.game.game_data")
local recipe_tree = require("scripts.generator.recipes.tree")
local accounting = require("scripts.generator.accounting")
local arrangements = require("scripts.generator.arrangements")

local job_reader = {}

local in_order = accounting.in_order

-- What one call to `generator.generate` works with, built once and not changed afterwards.
-- The steps of the generator take it instead of the same values each: what the player asked
-- for, the tree of steps that makes it with their machines, and the game's numbers.
---@class bpgen.Job
---@field item_name string  the product of the recipe the player picked, or the one of its products picked (of a recipe that makes several)
---@field kind "belts"|"fluid_row"|"fluid_plant"|"item_fluid_chain"|"nested_chain"|"cracking"|"centrifuges"  how it is laid out (centrifuges are the column of machines of scripts/layout/uranium/centrifuges.lua, which make two items from one raw item by chance; a nested chain is the blueprint of `item_fluid_chain.build_nested`: an item made from two items on belts and a fluid that a chain of its own makes; an item fluid chain is the blueprint of scripts/layout/plants/item_fluid_chain.lua, a fluid made from two items and a fluid, one item made in plants and the other on belts; cracking is the blueprint of scripts/layout/oil/cracking.lua, a recipe whose other products are cracked into the one asked for); the others: columns of machines with belts, a row of machines that make a fluid from a fluid (see scripts/layout/plants/fluid_row.lua), or plants that make an item from a fluid with the machines that make the fluid (see scripts/layout/plants/fluid_plant.lua)
---@field source? bpgen.StageData  of cracking: the step of the oil recipe, for the product its blueprint makes
---@field boilers? bpgen.BoilerData  of cracking: the boilers that make the steam the oil recipe takes (coal liquefaction, see scripts/generator/game/steam_data.lua); nil for a recipe that takes none
---@field cracking? bpgen.StageData[]  of cracking: the steps that crack, in the order the fluids pass them (see `recipe_choices.cracking`)
---@field leftover? bpgen.StageData  of cracking: the step that turns the fluid left after them into an item, when the recipes of the game give one
---@field consumer? bpgen.StageData  of cracking: the step of the recipe picked, when it makes something of the oil recipe's product (see `recipe_choices.cracked_supply`)
---@field enrichment? bpgen.StageData  of centrifuges: the step whose machines make more of the item of the rate from the excess (the Kovarex process), when the force has unlocked it; nil: the column as it was before it
---@field other_taken_per_product? number  of centrifuges that are a part of a recipe on belts (the fuel cell): how many of the other item the step above takes for each one of the item, which it takes before the pairs of machines of `enrichment` do; nil when it takes none of it
---@field product_per_final? number  of a part of a recipe on belts: how much of the item of the part one unit of what the whole blueprint makes takes (0.8 uranium-235 for a spidertron), found down the tree of the recipe; nil for the job of the recipe the player picked
---@field maker? bpgen.StageData  of a fluid plant: the step that makes the fluid the recipe takes
---@field maker_part? bpgen.Job|false  of a fluid plant whose fluid an oil recipe makes with the other fluids it makes cracked into it (advanced oil processing): the part that makes it, of kind "cracking", with `maker` as its source; false when a row of the machines of `maker` makes it
---@field made_fluid? string  of a fluid plant: the fluid of its recipe that the step makes (the other one, if it takes two, comes in by a pipe)
---@field parts? bpgen.ChainParts  of an item fluid chain: the step that makes the item made in plants (with `maker` and `made_fluid` for the machines that make its fluid) and the steps that make the other item on belts
---@field nested? bpgen.NestedParts  of a nested chain: the steps that make its two items and the recipe of the chain that makes its fluid
---@field chain_job? bpgen.Job  of a nested chain: the job of the chain that makes its fluid (see `nested`)
---@field rate_per_minute number  how much of it
---@field max_rate_known? {most: number|nil, reason: bpgen.PlanReason|nil}  the most a blueprint of the job makes a minute, once it is asked (see `dispatch.max_rate_of`)
---@field root bpgen.StageData  the step of the recipe the player picked, with the steps below it that make what it takes
---@field names bpgen.SharedNames  the prototype names every column builds with
---@field belt_speed number
---@field inserter bpgen.InserterData
---@field long_inserter bpgen.InserterData  the long-handed inserter's, or the plain inserter's when the game has none
---@field fast_inserter? bpgen.InserterData  the fast inserter's, when the force has researched it and the game gives its speed; nil: no fast inserters
---@field bulk_inserter? bpgen.InserterData  the same for the bulk inserter
---@field can_split_belts boolean  whether the force has unlocked the splitter and the underground belt and the game has them (nothing is known without a force)
---@field force? LuaForce  whose research decides what the blueprint is built of; the chest for an item is chosen from it (see `game_data.chest_for`)
---@field lamp_supply_distance? number  how far a pole powers, when the blueprint gets lamps (the force has unlocked the small lamp); nil: no lamps
---@field labels boolean  whether the belts the player brings in get display panels (see scripts/layout/finishing/labels.lua)
---@field row_labels boolean  whether the start of the pipe that brings the fluid into a row of machines that make a fluid gets a display panel (the force has unlocked the display panel)
---@field input_options? bpgen.InputOptions  asks for the design that brings in one belt of each material (see scripts/layout/inputs/inputs.lua); nil for the original design, a belt of raw items for every chain
---@field one_product_belt? boolean  set on the job of a part whose item goes on to another part of the blueprint: it leaves on one belt, never split over two (see scripts/layout/split_belts.lua)
---@field output_chest? {name: string, capacity?: number}  the chest the product goes into, when the player picked one and the blueprint has a belt of product (see `game_data.product_chest_of`): the entity to build, and, once the blueprint is made, what its inserters move a minute when that is less than the blueprint makes (the generator warns of it). The table is shared by the jobs made from this one (`job_reader.part_of`), which write to it
---@field output_tank? bpgen.OutputTank  the storage tank the fluid product goes into, when the player picked one and the product leaves by a pipe (see `game_data.product_tank_of`)
---@field tiered? boolean  set on the job of a part made in plants (or of a blueprint of the kinds that are one) that has the belts of a tier of its own, one for all of them (see `belt_tiers.tiered_part`): its `names` and `belt_speed` are that tier's, and it may not be able to make what the blueprint's own belts can

-- A job for one part of a blueprint that is made of several (see scripts/layout/plants/item_fluid_chain.lua): this job with the fields given instead, such as another
-- step as its root and a rate of its own. It reads everything else from this job.
---@param job bpgen.Job
---@param fields table
---@return bpgen.Job
function job_reader.part_of(job, fields)
  return setmetatable(fields, {__index = job}) --[[@as bpgen.Job]]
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
  local arrangement, layout_problem = arrangements.reader_of(root)(root, force)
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
    return nil, messages.made_fluid(job.item_name, assert(job.root.recipe.fluids[1], "generator: the recipe takes no fluid").name)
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
  job.boilers, job.enrichment = arrangement.boilers, arrangement.enrichment
  job.maker_part = arrangement.maker_cracking and job_reader.part_of(job, {
    kind = "cracking", root = arrangement.maker, source = arrangement.maker, cracking = arrangement.maker_cracking,
    item_name = arrangement.made_fluid, rate_per_minute = 1,
  }) or false
  if not arrangement.nested then
    return job
  end
  return with_chain_job(job, force)
end

-- The arrangements that make an item in a block, which a step of a recipe can be made in (see scripts/layout/plants/plants_block.lua): from fluids, or, in
-- a column of centrifuges, two items from one raw item (the uranium-235 and the uranium-238 of the fuel cell).
local PLANTS_KINDS = {fluid_plant = true, item_fluid_chain = true, nested_chain = true, centrifuges = true}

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
  local arrangement, problem = arrangements.reader_of(stage)(stage, force)
  if not arrangement or not kinds[arrangement.kind] then
    return nil, problem
  end
  arrangement.root = stage
  return arranged(job_reader.part_of(job, {}), 1, arrangement, force)
end

-- How many of `name` the recipe of a step takes of it, or none.
---@param recipe bpgen.Recipe
---@param name string
---@return number
local function amount_taken(recipe, name)
  for _, ingredient in ipairs(recipe.ingredients) do
    if ingredient.name == name then
      return ingredient.amount
    end
  end
  return 0
end

-- How many of the other item that a step made in plants makes with its own (its `coproducts`) the step above takes for each one of its own: the 19
-- uranium-238 of the fuel cell for its one uranium-235. Nil for a step that makes nothing with its own.
---@param parent bpgen.StageData  the step above
---@param step bpgen.StageData  the step made in plants
---@return number|nil
local function taken_with_product(parent, step)
  local other = step.coproducts and step.coproducts[1]
  if not other then
    return nil
  end
  return amount_taken(parent.recipe, other) / amount_taken(parent.recipe, step.item)
end

-- The leaf of the tree of a recipe for a step that is made in plants: the step with nothing below it, and the job of that part, with the steps
-- below the step. The part is told how much of the other item it makes with its own the step above takes, which it takes before the pairs of
-- machines that make more of its own from that item do, and how much of its item one unit of the whole blueprint takes (`per_final`). Nil when
-- the step is not made in plants (nil too for the message), or nil and the message for the player when the part cannot be read (the fluid its
-- plants take has no recipe to make it).
---@param job bpgen.Job  of the recipe picked, from which the part reads the buildings
---@param stage bpgen.StageData
---@param force LuaForce|nil
---@param parent bpgen.StageData  the step above
---@param per_final number  how much of the item of the step one unit of what the whole blueprint makes takes
---@return bpgen.StageData|nil leaf
---@return LocalisedString|nil error_message
local function plants_leaf_of(job, stage, force, parent, per_final)
  local part, problem = read_part(job, stage, PLANTS_KINDS, force)
  if not part then
    return nil, problem
  end
  part.other_taken_per_product = taken_with_product(parent, stage)
  part.product_per_final = per_final
  ---@type table<string, any>
  local leaf = {}
  for key, value in pairs(stage) do
    leaf[key] = value
  end
  leaf.suppliers, leaf.raw_item, leaf.plants = {}, nil, {job = part}
  return leaf --[[@as bpgen.StageData]], nil
end

-- Replaces the steps below `stage` that are made in plants by their leaves (see `plants_leaf_of`), going down the steps that are not. Gives the
-- message for the player when a part cannot be read.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@param force LuaForce|nil
---@param per_final number  how much of the item of `stage` one unit of what the whole blueprint makes takes (one for the step of the recipe picked)
---@return LocalisedString|nil error_message
local function split_plants(job, stage, force, per_final)
  for index, supplier in ipairs(stage.suppliers) do
    local supplier_per_final = per_final * planner.taken_per_product(stage.recipe, stage.item, supplier.item)
    local leaf, problem = plants_leaf_of(job, supplier, force, stage, supplier_per_final)
    if not leaf and not problem then
      problem = split_plants(job, supplier, force, supplier_per_final)
    end
    if problem then
      return problem
    end
    stage.suppliers[index] = leaf or supplier
  end
  return nil
end

-- The arrangements that make a fluid, which a step of a recipe that takes it can take it from, as a block (see scripts/layout/rows.lua).
local SUPPLIER_KINDS = {fluid_row = true, item_fluid_chain = true, cracking = true}

-- The first fluid a step takes that machines make (some recipe makes it from the map), as the recipe has it, or nil.
---@param stage bpgen.StageData
---@return {name: string, amount: number}|nil
local function made_fluid_taken_by(stage)
  for _, fluid in ipairs(stage.recipe.fluids) do
    if recipe_tree.has_supplier(fluid.name) then
      return fluid
    end
  end
  return nil
end

-- The part that makes the fluid a step takes: the recipe that `recipe_choices.fluid_supply` gives for the fluid (a row of machines, a chain, an oil blueprint),
-- read like the recipe of any part. Nil and the message for the player when it cannot be read as one that makes a fluid.
---@param job bpgen.Job
---@param stage bpgen.StageData  the step that takes the fluid
---@param fluid {name: string, amount: number}
---@param force LuaForce|nil
---@return {job: bpgen.Job, fluid: string, amount: number}|nil
---@return LocalisedString|nil error_message
local function fluid_supplier_of(job, stage, fluid, force)
  local root, problem = recipe_tree.read_supplier(fluid.name, force, stage.depth + 1)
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
  problem = split_plants(arranged_one, arranged_one.root, force, 1) or split_fluid(arranged_one, force)
  return not problem and arranged_one or nil, problem
end

-- Gives the job the chest and the storage tank the player picked for its product (`output_chest`, `output_tank`), each only if the product is of the kind it takes.
-- The message for the player when what was picked cannot be built.
---@param job bpgen.Job  with the force it is for
---@return LocalisedString|nil problem
local function add_outputs(job)
  local chest, problem = game_data.product_chest_of(job)
  if problem then
    return problem
  end
  job.output_chest = chest and {name = chest} or nil
  job.output_tank, problem = game_data.product_tank_of(job)
  return problem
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
  job, problem = game_data.read_buildings(force, {recipe_name = recipe_name, rate_per_minute = rate_per_minute})
  if not job then
    return nil, problem
  end
  job, problem = arranged_job(job --[[@as bpgen.Job]], prototype, rate_per_minute, force, product_name)
  if not job then
    return nil, problem
  end
  game_data.add_unlocked(job, force) -- adds what the force has unlocked
  problem = add_outputs(job)
  return not problem and job or nil, problem
end

job_reader.read_job = read_job -- the modules after this one ask it too

return job_reader
