-- scripts/generator/arrangements.lua
-- How the recipe of a step is laid out and what its layout needs of the game: the kind of blueprint it gets (belts, plants, a chain of them, the
-- cracking of an oil recipe), the parts it splits into and the steps that make the fluids its plants take. Reads recipes through the tree of
-- scripts/generator/recipes/tree.lua and gives `bpgen.Arrangement`s, which scripts/generator/job_reader.lua puts in a job. Part of the generator
-- (scripts/generator.lua).

local planner = require("scripts.planner")
local messages = require("scripts.messages")
local recipe_choices = require("scripts.generator.recipes.choices")
local recipe_tree = require("scripts.generator.recipes.tree")
local part_boilers = require("scripts.generator.parts.boilers")
local steam_data = require("scripts.generator.game.steam_data")

local arrangements = {}

-- The fluid of a plant's recipe that a row of machines makes (`recipe_choices.fluid_supply`): the first one, which then has no recipe to make it,
-- when none is. Nil when a row makes more than one.
---@param recipe bpgen.Recipe
---@return string|nil
local function made_fluid_of(recipe)
  local made = {}
  for _, fluid in ipairs(recipe.fluids) do
    if recipe_choices.supply_of_kind(fluid.name, "row") then
      made[#made + 1] = fluid.name
    end
  end
  if #made > 1 then
    return nil
  end
  return made[1] or assert(recipe.fluids[1], "generator: a recipe that makes no item takes no fluid").name
end

-- Whether the recipe of a step is one for plants: one fluid or two and nothing else, or one raw item and one fluid that a row of machines makes
-- (a recipe that takes a fluid that is raw and an item goes on belts, to a machine with a fluid input).
---@param stage bpgen.StageData
---@return boolean
local function takes_fluids_for_plants(stage)
  local items, fluids = #stage.recipe.ingredients, #stage.recipe.fluids
  if items == 0 then
    return fluids == 1 or fluids == 2
  end
  return items == 1 and fluids == 1 and #stage.suppliers == 0 and recipe_choices.supply_of_kind(assert(stage.recipe.fluids[1], "generator: a step with one fluid takes none").name, "row") ~= nil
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

-- Whether a step is one that machines make two items of from one raw item (uranium processing: ore into uranium-235 and uranium-238), which a
-- blueprint of its own builds.
---@param stage bpgen.StageData
---@return boolean
local function is_centrifuge_step(stage)
  return #stage.suppliers == 0 and planner.is_centrifuge_recipe(stage.recipe, stage.item)
end

-- The parts of a recipe with one made item, made in plants, and one raw item (explosives: sulfur made in plants, and coal): the raw one has
-- no machines, only a belt that comes in. Nil for any other recipe with one made item.
---@param root bpgen.StageData
---@return bpgen.ChainParts|nil
local function raw_item_parts_of(root)
  local supplier = root.suppliers[1]
  if root.raw_item and supplier and is_plants_step(supplier) then
    return {plants = supplier, raw_item = root.raw_item}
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
  if #root.recipe.ingredients ~= 2 or #root.recipe.fluids ~= 1 or #root.suppliers ~= 2 or assert(root.recipe.products[1], "generator: a recipe makes nothing").type == "fluid" then
    return nil
  end
  local chain = recipe_choices.supply_of_kind(assert(root.recipe.fluids[1], "generator: a recipe with one fluid takes none").name, "chain")
  if chain and takes_no_fluid(root.suppliers[1]) and takes_no_fluid(root.suppliers[2]) then
    return {first = root.suppliers[1], second = root.suppliers[2], chain_recipe = chain.recipe}
  end
  return nil
end

-- How the other products of a step's recipe are dealt with for the product it is asked for (see `recipe_choices.cracking`), or nil.
---@param stage bpgen.StageData
---@return bpgen.CrackingRecipes|nil
local function cracking_of(stage)
  return recipe_choices.cracking(assert(stage.recipe.name, "generator: a recipe has no name"), stage.item)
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
---@param depth integer  of the step: one more than that of the step it serves
---@return bpgen.StageData|nil
---@return LocalisedString|nil error_message
local function named_step(name, force, kept, depth)
  local prototype = prototypes.recipe[name]
  if not prototype then
    return nil, messages.missing_prototype()
  end
  return recipe_tree.read_root(prototype, force, nil, kept ~= nil and not makes(prototype, kept), depth)
end

-- The fluid a recipe takes that boilers make (coal liquefaction takes steam), as the recipe says it, or nil: a boiler of the game makes it at a
-- temperature the recipe allows.
---@param recipe bpgen.Recipe
---@return bpgen.RecipeItem|nil
local function steam_fluid_of(recipe)
  for _, fluid in ipairs(recipe.fluids) do
    if #part_boilers.making(fluid.name, steam_data.limits_of(fluid)) > 0 then
      return fluid
    end
  end
  return nil
end

-- Gives the arrangement of a recipe whose source takes steam the boilers that make it. Nil, or nil and the message for the player when the
-- game lacks them or they cannot burn a fuel the generator can feed.
---@param arrangement bpgen.Arrangement
---@param force LuaForce|nil
---@return LocalisedString|nil error_message
local function add_boilers(arrangement, force)
  local steam = steam_fluid_of(assert(arrangement.source, "generator: the arrangement of a cracking has no oil recipe").recipe)
  if not steam then
    return nil
  end
  local boilers, problem = steam_data.read(steam.name, force, steam_data.limits_of(steam))
  arrangement.boilers = boilers
  return problem
end

-- The arrangement of a recipe whose other products are cracked: each of the recipes that deal with them read as a step. Nil and the
-- message for the player when the game lacks one, or one cannot be read.
---@param root bpgen.StageData  whose recipe has other products to deal with
---@param force LuaForce|nil
---@return bpgen.Arrangement|nil
---@return LocalisedString|nil error_message
local function read_cracking_layout(root, force)
  local recipes = cracking_of(root) --[[@as bpgen.CrackingRecipes]]
  local started = {kind = "cracking", source = root, cracking = {}}
  local arrangement = started --[[@as bpgen.Arrangement]] -- `root` is added by `arrangements.read`
  local boilers_problem = add_boilers(arrangement, force)
  if boilers_problem then
    return nil, boilers_problem
  end
  local kept = recipes.leftover and root.item -- nil without a leftover: then every step makes the blueprint's fluid
  for index, name in ipairs(recipes.crack) do
    local stage, problem = named_step(name, force, kept, root.depth + 1)
    if not stage then
      return nil, problem
    end
    started.cracking[index] = stage
  end
  if recipes.leftover then
    local stage, problem = named_step(recipes.leftover, force, kept, root.depth + 1)
    if not stage then
      return nil, problem
    end
    arrangement.leftover = stage
  end
  return arrangement
end

-- What makes the fluid a step that is made in plants takes: the step of the recipe that makes it, the name of the fluid, and the steps that crack
-- what else that recipe makes into it, when it makes several fluids (advanced oil processing; nil for a recipe that makes the one).
---@class bpgen.MadeFluid
---@field maker bpgen.StageData
---@field fluid string
---@field cracking? bpgen.StageData[]

-- What makes the fluid a step that is made in plants takes. Nil and the message for the player when no recipe makes it from the map, or more
-- than one of its fluids has one, or the recipes cannot be read.
---@param stage bpgen.StageData  made in plants
---@param force LuaForce|nil
---@return bpgen.MadeFluid|nil
---@return LocalisedString|nil error_message
local function read_made_fluid(stage, force)
  local fluid = made_fluid_of(stage.recipe)
  if not fluid then
    return nil, messages.fluid_row_recipe(stage.item)
  end
  local maker, problem = recipe_tree.read_maker(fluid, force, stage.depth + 1)
  if not maker then
    return nil, problem
  end
  if not cracking_of(maker) then
    return {maker = maker, fluid = fluid}
  end
  local oil, oil_problem = read_cracking_layout(maker, force)
  if not oil then
    return nil, oil_problem
  end
  return {maker = maker, fluid = fluid, cracking = oil.cracking}
end

-- How a recipe is laid out, and what its layout needs of the game.
---@class bpgen.Arrangement
---@field kind "belts"|"fluid_row"|"fluid_plant"|"item_fluid_chain"|"nested_chain"|"cracking"|"centrifuges"
---@field root bpgen.StageData  the step of the recipe the player picked, with the steps below it
---@field source? bpgen.StageData
---@field boilers? bpgen.BoilerData  of cracking: the boilers that make the steam the source's recipe takes (coal liquefaction)
---@field cracking? bpgen.StageData[]
---@field leftover? bpgen.StageData
---@field consumer? bpgen.StageData
---@field enrichment? bpgen.StageData  of centrifuges: the step that makes more of the item the rate is of from the excess, when the force has unlocked it (see `recipe_choices.enrichment`)
---@field maker? bpgen.StageData  the step that makes the fluid the plants take
---@field maker_cracking? bpgen.StageData[]  the steps that crack what else that step makes into the fluid, when it makes several (advanced oil processing)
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
  local made, problem = read_made_fluid(plants, force)
  if not made then
    return nil, problem
  end
  return {kind = kind, maker = made.maker, maker_cracking = made.cracking, made_fluid = made.fluid, parts = parts} --[[@as bpgen.Arrangement]] -- `root` is added by `arrangements.read`
end

-- The layout of a step that machines make two items of from one raw item: the column of centrifuges, with the step that enriches the excess
-- when a recipe makes more of the item of the rate from the excess of the other and the force has unlocked it. Nil and the message for the player when that step cannot
-- be read.
---@param root bpgen.StageData
---@param force LuaForce|nil
---@return bpgen.Arrangement|nil
---@return LocalisedString|nil error_message
local function read_centrifuge_layout(root, force)
  local enrichment, problem = recipe_tree.read_enrichment(root, force)
  if problem then
    return nil, problem
  end
  return {kind = "centrifuges", enrichment = enrichment} --[[@as bpgen.Arrangement]] -- `root` is added by `arrangements.read`
end

-- Whether a step makes a fluid by machines that have nothing else to put on a belt: not the recipe that empties a barrel, whose fluid leaves by a pipe
-- and whose barrel rides a belt (see `bpgen.StageData.output_item`), which is made on belts.
---@param root bpgen.StageData
---@return boolean
local function makes_fluid_alone(root)
  return assert(root.recipe.products[1], "generator: a recipe makes nothing").type == "fluid" and root.output_item == nil
end

-- How the recipe is laid out: "centrifuges" for one that makes two items from one raw item, "fluid_row" for one that makes a fluid, "item_fluid_chain" for one that makes a fluid from two items and a fluid,
-- one of the items made in plants and the other on belts, "fluid_plant" for one that makes an item from one fluid or two, or one fluid and
-- one raw item, and nothing else, with the step that makes the fluid and the name of the fluid it makes, and "belts" for the others. Nil
-- and the message for the player when the fluid of a plant has no recipe to make it.
---@param root bpgen.StageData  the step of the recipe the player picked
---@param force LuaForce|nil
---@return bpgen.Arrangement|nil
---@return LocalisedString|nil error_message
local function read_layout(root, force)
  if is_centrifuge_step(root) then
    return read_centrifuge_layout(root, force)
  end
  local makes_fluid = makes_fluid_alone(root)
  local parts = #root.recipe.ingredients > 0 and chain_parts_of(root) or nil
  if parts then
    return read_plants_layout(parts.plants, "item_fluid_chain", parts, force)
  end
  local nested = nested_parts_of(root)
  if nested then
    return {kind = "nested_chain", nested = nested} --[[@as bpgen.Arrangement]] -- `root` is added by `arrangements.read`
  end
  if makes_fluid then
    return {kind = "fluid_row"} --[[@as bpgen.Arrangement]]
  end
  if not takes_fluids_for_plants(root) then
    return {kind = "belts"} --[[@as bpgen.Arrangement]]
  end
  return read_plants_layout(root, "fluid_plant", nil, force)
end

-- The fluid a step takes that an oil recipe makes (a fluid supplied as an oil blueprint that the oil recipe itself makes, see
-- `recipe_choices.fluid_supply`), when it takes nothing else but one more fluid (the water of a cracking) and makes a fluid, or an item that plants
-- make of it; else nil.
---@param stage bpgen.StageData
---@return string|nil
local function cracked_fluid_of(stage)
  local recipe = stage.recipe
  if #recipe.ingredients > 0 or #recipe.fluids < 1 or #recipe.fluids > 2 or #recipe.products < 1 then
    return nil
  end
  local found
  for _, fluid in ipairs(recipe.fluids) do
    if recipe_choices.cracked_supply(fluid.name) then
      if found then
        return nil
      end
      found = fluid.name
    end
  end
  return found
end

-- The oil recipe whose blueprint makes the fluid a step takes (see `cracked_fluid_of`), or nil.
---@param stage bpgen.StageData
---@return string|nil
local function oil_recipe_of(stage)
  local fluid = cracked_fluid_of(stage)
  local supply = fluid and recipe_choices.fluid_supply(fluid)
  return supply and supply.recipe
end

-- The arrangement of a recipe that takes a fluid of an oil recipe: that recipe's blueprint for the fluid, with the plants of the recipe
-- picked as its consumer. Nil and the message for the player when the game lacks the oil recipe, or one that does not make the fluid.
---@param root bpgen.StageData  the step of the recipe picked
---@param force LuaForce|nil
---@return bpgen.Arrangement|nil
---@return LocalisedString|nil error_message
local function read_consumer_layout(root, force)
  local fluid = cracked_fluid_of(root) --[[@as string]]
  local prototype = prototypes.recipe[oil_recipe_of(root)]
  if not (prototype and makes(prototype, fluid)) then
    return nil, messages.missing_prototype()
  end
  local source, problem = recipe_tree.read_root(prototype, force, fluid, nil, root.depth + 1)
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
function arrangements.reader_of(root)
  if cracking_of(root) then
    return read_cracking_layout
  end
  return oil_recipe_of(root) and read_consumer_layout or read_layout
end

return arrangements
