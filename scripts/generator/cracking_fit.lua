-- scripts/generator/cracking_fit.lua
-- Whether the steps of a job of the kind "cracking" (scripts/generator/kinds/cracking.lua) are what the layouts of scripts/layout/oil/cracking.lua draw: the machines
-- of the oil refinery's and the chemical plant's shapes, and recipes that put their fluids in the boxes the layout has pipes at. Also which steps a job has,
-- in the order of the columns of its plan, and what kind of consumer it has. Part of the generator (scripts/generator.lua). Pure, but for the pole and
-- the machines it reads from the game through its siblings.

local cracking = require("scripts.layout.oil.cracking")
local layout = require("scripts.layout")
local game_data = require("scripts.generator.game.game_data")
local recipe_tree = require("scripts.generator.recipes.tree")
local fluid_plant_kind = require("scripts.generator.kinds.fluid_plant")

local cracking_fit = {}

-- How the plants of the consumer take what the layout makes and what they make of it: "item" when they make an item, "cracking" when they take
-- water too and make a fluid (heavy oil into light oil, light oil into petroleum gas), "plain" when they take the fluid alone and make a fluid
-- (lubricant). Nil for a job with no consumer.
---@param job bpgen.Job
---@return "plain"|"cracking"|"item"|nil
function cracking_fit.consumer_kind_of(job)
  local recipe = job.consumer and job.consumer.recipe
  if not recipe then
    return nil
  end
  if assert(recipe.products[1], "generator: the recipe makes nothing").type == "item" then
    return "item"
  end
  return #recipe.fluids == 2 and "cracking" or "plain"
end

-- The consumer of a job when it makes a fluid, which the planner counts as a last cracking; nil when it makes an item or there is none.
---@param job bpgen.Job
---@return bpgen.StageData|nil
function cracking_fit.fluid_consumer_of(job)
  return cracking_fit.consumer_kind_of(job) ~= "item" and job.consumer or nil
end

-- The consumer of a job when it makes an item, whose plants have an output side of their own; nil when it makes a fluid or there is none.
---@param job bpgen.Job
---@return bpgen.StageData|nil
function cracking_fit.item_consumer_of(job)
  return cracking_fit.consumer_kind_of(job) == "item" and job.consumer or nil
end

-- Every step of the job: the source, the crackings, the consumer when it makes a fluid, the leftover's, and the consumer when it makes an
-- item. The columns of the plan are in the same order.
---@param job bpgen.CrackingJob
---@return bpgen.StageData[]
function cracking_fit.stages_of(job)
  local stages = {job.source}
  for _, stage in ipairs(job.cracking) do
    stages[#stages + 1] = stage
  end
  stages[#stages + 1] = cracking_fit.fluid_consumer_of(job)
  stages[#stages + 1] = job.leftover
  stages[#stages + 1] = cracking_fit.item_consumer_of(job)
  return stages
end

-- The box each of the fluids of a list goes in or comes out of, by the fluid: the one the recipe says, else its place in the list.
---@param list bpgen.RecipeItem[]
---@return table<string, integer>
function cracking_fit.boxes_of(list)
  local found = {}
  for place, entry in ipairs(list) do
    found[entry.name] = entry.fluidbox_index or place
  end
  return found
end

-- The names of the fluids of a list by the box they go in or come out of.
---@param list bpgen.RecipeItem[]
---@return table<integer, string>
function cracking_fit.fluids_by_box(list)
  local found = {}
  for name, box in pairs(cracking_fit.boxes_of(list)) do
    found[box] = name
  end
  return found
end

local boxes_of, fluids_by_box = cracking_fit.boxes_of, cracking_fit.fluids_by_box

-- The box of the source's recipe that the fluid its blueprint makes comes out of, which picks the layout (see `cracking.LAYOUTS`).
---@param job bpgen.CrackingJob
---@return integer
function cracking_fit.product_box(job)
  local source = job.source
  return boxes_of(source.recipe.products)[source.item]
end

-- How much of a fluid a list of a recipe has, by its name: 0 for one it does not have.
---@param list bpgen.RecipeItem[]
---@param name string
---@return number
function cracking_fit.amount_in(list, name)
  for _, entry in ipairs(list) do
    if entry.name == name then
      return entry.amount
    end
  end
  return 0
end

-- Whether the recipe of coal liquefaction is as the layout draws it: one item, which the boilers burn as well, and two fluids, the first
-- of which the recipe makes in its first box too, and more of it than it takes (that is the heavy oil that goes round), and the steam
-- the boilers make in the second.
---@param job bpgen.CrackingJob  with boilers
---@return boolean
local function liquefaction_takes_fit(job)
  local recipe = job.source.recipe
  local boilers = assert(job.boilers, "generator: a job of coal liquefaction has no boilers")
  local taken, given = fluids_by_box(recipe.fluids), fluids_by_box(recipe.products)
  return #recipe.ingredients == 1 and #recipe.fluids == 2 and recipe.ingredients[1].name == boilers.fuel
    and taken[2] == boilers.fluid and taken[1] == given[1]
    and cracking_fit.amount_in(recipe.products, given[1]) > cracking_fit.amount_in(recipe.fluids, taken[1])
end

-- Whether the source's recipe takes what the layouts draw: two fluids and nothing else (advanced oil processing), or what
-- `liquefaction_takes_fit` says when it has boilers.
---@param job bpgen.CrackingJob
---@return boolean
local function source_takes_fit(job)
  if job.boilers then
    return liquefaction_takes_fit(job)
  end
  return #job.source.recipe.ingredients == 0 and #job.source.recipe.fluids == 2
end

-- Whether the source's recipe is as the layouts draw it, what `source_takes_fit` says taken and three fluids given, and the steps are
-- those of the layout of the product's box: its crackings, and a leftover when it has one.
---@param job bpgen.CrackingJob
---@return boolean
local function source_fits(job)
  local shape = cracking.LAYOUTS[cracking_fit.product_box(job)]
  return shape ~= nil and source_takes_fit(job) and #job.source.recipe.products == 3
    and #job.cracking == #shape.cracks and (job.leftover ~= nil) == (shape.leftover ~= nil)
end

-- Whether a cracking recipe is as the layout draws it: it takes two fluids, `water` in its first box and `cracked` in its second, and
-- gives `made` alone.
---@param recipe bpgen.Recipe
---@param water string
---@param cracked string
---@param made string
---@return boolean
local function cracking_fits(recipe, water, cracked, made)
  local boxes = boxes_of(recipe.fluids)
  return #recipe.fluids == 2 and boxes[water] == 1 and boxes[cracked] == 2 and #recipe.products == 1 and recipe.products[1].name == made
end

-- Whether the leftover's recipe takes the fluid `left` and nothing else, and makes one item.
---@param recipe bpgen.Recipe
---@param left string
---@return boolean
local function leftover_fits(recipe, left)
  return #recipe.ingredients == 0 and #recipe.fluids == 1 and recipe.fluids[1].name == left and #recipe.products == 1
    and recipe.products[1].type == "item"
end

-- The water the crackings take with the fluid they crack: the first fluid the source takes (advanced oil processing), or the one its
-- boilers take (coal liquefaction, which takes none of its own).
---@param job bpgen.CrackingJob
---@return string
local function water_of(job)
  if job.boilers then
    return job.boilers.water
  end
  return fluids_by_box(job.source.recipe.fluids)[1]
end

-- Whether the consumer's recipe takes the fluid the source's blueprint makes, and nothing else but the water of a cracking, and makes a fluid
-- (that of a cracking, or of its own) or an item, and the layout has a place for its plants.
---@param job bpgen.CrackingJob  with a consumer
---@return boolean
local function consumer_fits(job)
  local consumer = assert(job.consumer, "generator: a job with no consumer has no consumer to fit")
  local recipe, kind, fluid = consumer.recipe, cracking_fit.consumer_kind_of(job), job.source.item
  if cracking.LAYOUTS[cracking_fit.product_box(job)].consumer == nil or #recipe.ingredients ~= 0 then
    return false
  end
  if kind == "item" then
    return leftover_fits(recipe, fluid)
  elseif kind == "cracking" then
    return cracking_fits(recipe, water_of(job), fluid, assert(recipe.products[1], "generator: the recipe makes nothing").name)
  end
  return #recipe.fluids == 1 and recipe.fluids[1].name == fluid and #recipe.products == 1
end

-- Whether the recipes put their fluids where the layout draws them. Each cracking takes the water and one fluid the source gives, of the
-- box the layout says, which it turns into the one of the source's next box; a leftover takes that of the third box.
---@param job bpgen.CrackingJob
---@return boolean
local function recipes_fit(job)
  if not source_fits(job) then
    return false
  end
  local water, given = water_of(job), fluids_by_box(job.source.recipe.products)
  local fit = true
  for position, box in ipairs(cracking.LAYOUTS[cracking_fit.product_box(job)].cracks) do
    local step = assert(job.cracking[position], "generator: the layout cracks more fluids than the job has steps that crack") -- `source_fits` counted them
    fit = fit and cracking_fits(step.recipe, water, given[box], given[box + 1])
  end
  return fit and (not job.leftover or leftover_fits(job.leftover.recipe, given[3])) and (not job.consumer or consumer_fits(job))
end

-- Whether the machines are those the layout draws: the source's of the oil refinery's size and connections, the others' of the chemical
-- plant's, and the boilers of coal liquefaction, which the game says fit.
---@param job bpgen.CrackingJob
---@return boolean
local function machines_fit(job)
  local fit = not job.boilers or job.boilers.fits
  for position, stage in ipairs(cracking_fit.stages_of(job)) do
    fit = fit and cracking.fits(position == 1 and "source" or "plant", stage.machine_size, game_data.fluid_boxes_of(stage))
  end
  return fit
end

-- Whether the machines and the recipes of the job are those the layout draws.
---@param job bpgen.CrackingJob
---@return boolean
function cracking_fit.shapes_fit(job)
  return machines_fit(job) and recipes_fit(job)
end

-- Whether the pole can power the machines of the layout from beyond their pipes and, with a leftover or an item consumer, their output side.
---@param job bpgen.Job
---@return boolean
function cracking_fit.poles_fit(job)
  if layout.pole_reach(job.names.pole_supply_distance) < 2 then
    return false
  end
  local item_consumer = cracking_fit.item_consumer_of(job)
  return (not job.leftover or fluid_plant_kind.poles_fit_plant(job.names, recipe_tree.machine_size_of(job.leftover)))
    and (not item_consumer or fluid_plant_kind.poles_fit_plant(job.names, recipe_tree.machine_size_of(item_consumer)))
end

return cracking_fit
