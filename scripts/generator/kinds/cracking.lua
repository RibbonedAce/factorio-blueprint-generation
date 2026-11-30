-- scripts/generator/kinds/cracking.lua
-- The kind of a recipe whose other products are cracked into the one asked for (`config.cracking`: the petroleum gas of advanced
-- oil processing): its column of machines and the columns that crack, planned by scripts/planner/cracking.lua and laid out by
-- scripts/cracking.lua, with what comes in by pipe at the top left corner. Part of the generator (scripts/generator.lua).

local config = require("scripts.config")
local planner = require("scripts.planner")
local cracking = require("scripts.cracking")
local corner_entries = require("scripts.corner_entries")
local poles = require("scripts.poles")
local grid = require("scripts.grid")
local inputs = require("scripts.inputs")
local layout = require("scripts.layout")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game_data")
local recipe_tree = require("scripts.generator.recipe_tree")
local module_data = require("scripts.generator.module_data")
local fluid_row_kind = require("scripts.generator.kinds.fluid_row")

local cracking_kind = {}

-- The steps of the job: the one of the recipe picked, then the crackings in the order the fluids pass them.
---@param job bpgen.Job
---@return bpgen.StageData[]
local function stages_of(job)
  local stages = {job.root}
  for _, stage in ipairs(job.cracking) do
    stages[#stages + 1] = stage
  end
  return stages
end

-- The box each of the fluids of a list goes in or comes out of, by the fluid: the one the recipe says, else its place in the list.
---@param list bpgen.RecipeItem[]
---@return table<string, integer>
local function boxes_of(list)
  local found = {}
  for place, entry in ipairs(list) do
    found[entry.name] = entry.fluidbox_index or place
  end
  return found
end

-- The names of the fluids of a list by the box they go in or come out of.
---@param list bpgen.RecipeItem[]
---@return table<integer, string>
local function fluids_by_box(list)
  local found = {}
  for name, box in pairs(boxes_of(list)) do
    found[box] = name
  end
  return found
end

-- Whether the source's recipe is as the layout draws it: two fluids and nothing else taken, and three given, the product asked for from
-- the third box.
---@param job bpgen.Job
---@return boolean
local function source_fits(job)
  local recipe = job.root.recipe
  return #recipe.ingredients == 0 and #recipe.fluids == 2 and #recipe.products == 3 and fluids_by_box(recipe.products)[3] == job.item_name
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

-- Whether the recipes put their fluids where the layout draws them: each cracking takes the source's first fluid and one the source
-- gives, the first cracking the fluid of the source's first box, which it turns into that of the second box, and the second cracking
-- that one, which it turns into the product asked for, given from the third box.
---@param job bpgen.Job
---@return boolean
local function recipes_fit(job)
  local taken, given = fluids_by_box(job.root.recipe.fluids), fluids_by_box(job.root.recipe.products)
  local fit = source_fits(job)
  for position, stage in ipairs(job.cracking) do
    fit = fit and cracking_fits(stage.recipe, taken[1], given[position], given[position + 1])
  end
  return fit
end

-- Whether the machines are those the layout draws: the source's of the oil refinery's size and connections, the crackings' of the
-- chemical plant's, and two crackings.
---@param job bpgen.Job
---@return boolean
local function machines_fit(job)
  local fit = #job.cracking == 2
  for position, stage in ipairs(stages_of(job)) do
    fit = fit and cracking.fits(position == 1 and "source" or "plant", stage.machine_size, game_data.fluid_boxes_of(stage))
  end
  return fit
end

-- The reason the machines cannot be built with, as a message for the player, or nil: they are electric, square and of the shapes the
-- layout draws, their recipes put the fluids where it draws them, the pipes and the pump exist and the pole powers a machine from
-- beyond the pipes beside it.
---@param job bpgen.Job
---@return LocalisedString|nil
function cracking_kind.problem(job)
  for _, stage in ipairs(stages_of(job)) do
    local problem = fluid_row_kind.fluid_row_machine_problem(job, stage)
    if problem then
      return problem
    end
  end
  if not (machines_fit(job) and recipes_fit(job)) then
    return messages.cracking_shapes(job.item_name)
  end
  if not game_data.all_exist({job.names.pipe_to_ground, job.names.pump}) then
    return messages.missing_prototype()
  end
  return layout.pole_reach(job.names.pole_supply_distance) < 2 and messages.fluid_row_poles(job.item_name) or nil
end

-- What the planner is asked for the job.
---@param job bpgen.Job
---@return bpgen.CrackingRequest
local function request_of(job)
  local columns = {}
  for position, stage in ipairs(stages_of(job)) do
    local length = config.fluid_pipeline_tiles - cracking.PIPE_ROWS
    columns[position] = {
      recipe = stage.recipe, machine_speed = stage.machine_speed, slower_speeds = stage.slower_speeds,
      machines_that_fit = math.floor(length / recipe_tree.machine_size_of(stage)),
    }
  end
  local source = table.remove(columns, 1)
  return {product = job.item_name, source = source, steps = columns, rate_per_minute = job.rate_per_minute}
end

-- What `cracking.build` is asked for the machines of a plan.
---@param job bpgen.Job
---@param plan bpgen.CrackingPlan
---@return bpgen.CrackingBuild
local function build_of(job, plan)
  local columns = {}
  for position, stage in ipairs(stages_of(job)) do
    local column = position == 1 and plan.source or plan.steps[position - 1]
    columns[position] = {
      machine = stage.machine, recipe = stage.recipe.name, count = column.machines,
      modules = module_data.requests(stage, column.machines, column.speed_modules),
    }
  end
  local source = table.remove(columns, 1)
  return {
    source = source, steps = columns, pipe = job.names.pipe, pipe_to_ground = job.names.pipe_to_ground, pole = job.names.pole,
    pole_wire_distance = job.names.pole_wire_distance,
  }
end

-- The entries at the top left corner, a pipe with a pump for each fluid that comes in, wired to the poles of the layout (with poles
-- between them where a wire does not reach).
---@param job bpgen.Job
---@param entities bpgen.Entity[]
---@param starts {first: {x: integer, y: integer}, second: {x: integer, y: integer}}
---@param groups bpgen.Entity[][]  the poles of the layout, in groups wired inside
---@param sizes table<string, integer>
---@return {key: string, x: integer, y: integer}[]
local function add_entries(job, entities, starts, groups, sizes)
  local pipes = {}
  for _, key in ipairs({"first", "second"}) do
    pipes[#pipes + 1] = {key = key, x = starts[key].x, y = starts[key].y, name = job.names.pipe}
  end
  local entries = corner_entries.add(entities, pipes, {pump = job.names.pump, pole = job.names.pole})
  for _, pole in ipairs(corner_entries.poles_of(entries)) do
    groups[#groups + 1] = {pole}
  end
  poles.join(groups, {
    entities = entities, taken = grid.taken_tiles(entities, function(entity) return inputs.footprint(entity, job.names, sizes) end),
    pole = job.names.pole, wire_distance = job.names.pole_wire_distance,
  })
  return entries
end

-- The blueprint for the plan, and the words for the player: what it makes a minute and the fluids it takes.
---@param job bpgen.Job
---@param plan bpgen.CrackingPlan
---@return bpgen.Generated
local function assemble(job, plan)
  local entities, starts, groups = cracking.build(build_of(job, plan))
  local sizes, summaries = {}, {}
  for position, stage in ipairs(stages_of(job)) do
    sizes[stage.machine] = recipe_tree.machine_size_of(stage)
    local column = position == 1 and plan.source or plan.steps[position - 1]
    summaries[position] = {machines = column.machines, machine = stage.machine}
  end
  local entries = add_entries(job, entities, starts, groups, sizes)
  local brought = fluids_by_box(job.root.recipe.fluids)
  local things = {first = {name = brought[1], type = "fluid"}, second = {name = brought[2], type = "fluid"}}
  finishing.add_inlet_labels(job, entities, entries, things, sizes)
  finishing.add_row_lights(job, entities, entries, sizes)
  return {
    entities = entities,
    description = messages.description(job.item_name, plan.output_per_minute, summaries),
    message = messages.ready(plan.output_per_minute, job.item_name, plan.taken, nil),
  }
end

---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function cracking_kind.max_rate(job)
  return planner.max_cracking_rate(request_of(job))
end

-- What the blueprint takes a minute, at a rate no higher than the most it makes.
---@param job bpgen.Job
---@return bpgen.RawAmount[]
function cracking_kind.raws(job)
  local plan = assert(planner.plan_cracking(request_of(job)), "generator: the cracking cannot make what is asked of it, though the most it makes said it can")
  return plan.taken
end

-- The blueprint of the job, or nil and the message for the player when it cannot be planned.
---@param job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
function cracking_kind.generate(job)
  local plan, reason, max_rate = planner.plan_cracking(request_of(job))
  if not plan then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plan
    return nil, messages.plan_problem(reason, max_rate)
  end
  return assemble(job, plan)
end

return cracking_kind
