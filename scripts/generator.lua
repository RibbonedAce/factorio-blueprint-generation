-- scripts/generator.lua
-- Turns the recipe a player picks and a rate into a blueprint: reads the job (scripts/generator/job_reader.lua), refuses a recipe not unlocked or a
-- machine that cannot be built with, and asks the job's kind (scripts/generator/kinds/) to plan and build it with the pure planner and layout modules.
-- This file and the modules of scripts/generator/ are the one place that reads the game's prototype data (recipes, machines). Only call it from event
-- handlers: `prototypes` does not exist while control.lua is first loading.

local messages = require("scripts.messages")
local messages_outputs = require("scripts.messages.outputs")
local recipes = require("scripts.generator.recipes.unlocked")
local job_reader = require("scripts.generator.job_reader")
local basics = require("scripts.generator.parts.basics")
local belt_tiers = require("scripts.generator.belts.belt_tiers")
local dispatch = require("scripts.generator.dispatch")
local machine_gate = require("scripts.generator.game.machine_gate")
local part_modules = require("scripts.generator.parts.modules")
local pump_limit = require("scripts.generator.game.pump_limit")
local policies = require("scripts.generator.parts.policies")

-- what each kind of job can do (see `bpgen.Kind`), by its name
dispatch.kinds.belts = require("scripts.generator.kinds.belts")
dispatch.kinds.fluid_row = require("scripts.generator.kinds.fluid_row")
dispatch.kinds.fluid_plant = require("scripts.generator.kinds.fluid_plant")
dispatch.kinds.item_fluid_chain = require("scripts.generator.kinds.item_fluid_chain")
dispatch.kinds.nested_chain = require("scripts.generator.kinds.nested_chain")
dispatch.kinds.cracking = require("scripts.generator.kinds.cracking")
dispatch.kinds.centrifuges = require("scripts.generator.kinds.centrifuges")

local generator = {}

-- The item whose recipe the force has not unlocked yet, or nil when the force has it. Only
-- the recipe the player picked is looked at (owner, 2026-11-08): in the game a recipe is never
-- unlocked before those of its ingredients, nor before the crafting machine it needs, and
-- the buildings (long-handed inserter, belt, splitter, underground belt, inserter, pole) are left to a later feature
-- that will unlock by the entities a blueprint places.
---@param job bpgen.Job
---@param force LuaForce
---@return string|nil item  the product of the recipe
local function locked_item(job, force)
  if recipes.is_locked(assert(job.root.recipe.name, "generator: the recipe of the job has a name"), force) then
    return job.root.item
  end
  return nil
end

-- The job for this request, with every machine checked, or nil and the message for the
-- player. With a `force`, a recipe the force has not unlocked is refused too.
---@param recipe_name string
---@param rate_per_minute number
---@param force LuaForce|nil
---@param product_name string|nil
---@return bpgen.Job|nil
---@return LocalisedString|nil error_message
local function read_buildable_job(recipe_name, rate_per_minute, force, product_name)
  local job, problem = job_reader.read_job(recipe_name, rate_per_minute, force, product_name)
  if not job then
    return nil, problem
  end
  local locked = force and locked_item(job, force)
  if locked then
    return nil, messages.locked(locked)
  end
  local machine = force and machine_gate.locked_machine(recipe_name, force)
  if machine then
    return nil, messages.machine_locked(machine)
  end
  problem = dispatch.problem(job)
  if problem then
    return nil, problem
  end
  return job, nil
end

-- The blueprint with a warning added to its message when the inserters at its chest (`bpgen.Job.output_chest`) move less than it makes a minute, which they
-- say once it is made.
---@param job bpgen.Job
---@param rate_per_minute number
---@param generated bpgen.Generated|nil
---@param problem LocalisedString|nil
---@return bpgen.Generated|nil
---@return LocalisedString|nil
local function warned_of_chest(job, rate_per_minute, generated, problem)
  local chest = job.output_chest
  if generated and chest and chest.capacity then
    generated.message = messages_outputs.with_chest_shortfall(generated.message, chest.capacity, rate_per_minute)
  end
  return generated, problem
end

---@class bpgen.GenerateOptions  what the player chose, which changes how a blueprint is made and not what it makes
---@field policies? table<bpgen.PolicyArea, bpgen.Policy>  the policies in place of the default ones, by area (see scripts/generator/parts/policies.lua)

-- The weakest part of each kind that every blueprint is built of (see scripts/generator/parts/basics.lua) that the force cannot build yet, which the window is not
-- offered until it can. Empty when it can build them all.
---@param force LuaForce
---@param options? bpgen.GenerateOptions
---@return bpgen.BasicPart[]
function generator.missing_basics(force, options)
  return (policies.run(options and options.policies, function() return basics.missing(force) end))
end

-- Whether the force can build the machines of a recipe and of every step of its tree, by what the unlock policy in effect says of the machines.
---@param force LuaForce
---@return fun(recipe_name: string): boolean
local function can_build_machines(force)
  return function(recipe_name) return machine_gate.locked_machine(recipe_name, force) == nil end
end

-- The recipes the window offers to a force: the ones it has unlocked and can build the machines of, which a player may pick (see `recipes.unlocked`).
---@param force LuaForce
---@param options? bpgen.GenerateOptions
---@return string[] names  sorted
function generator.recipes_on_offer(force, options)
  return (policies.run(options and options.policies, function() return recipes.unlocked(force, can_build_machines(force)) end))
end

-- The filters of the picker of recipes of the window: for what the recipes on offer make (see `recipes.picker_filters`).
---@param force LuaForce
---@param options? bpgen.GenerateOptions
---@return RecipePrototypeFilter[]
function generator.picker_filters(force, options)
  return (policies.run(options and options.policies, function() return recipes.picker_filters(force, can_build_machines(force)) end))
end

-- The tiers of module of which the force has unlocked a module, as a set (see `part_modules.unlocked_tiers`), which the window is built from: it shows the options
-- of the modules only for the tiers there are.
---@param force LuaForce
---@param options? bpgen.GenerateOptions
---@return table<integer, true>
function generator.unlocked_module_tiers(force, options)
  return (policies.run(options and options.policies, function() return part_modules.unlocked_tiers(force) end))
end

-- The line the window shows under the rate field: the most one blueprint of
-- `recipe_name` can make per minute, or the message for why it cannot be made.
---@param recipe_name string
---@param force LuaForce|nil  whose unlocked recipes count; nil counts them all
---@param product_name? string  the product picked, of a recipe that makes several; the one picked at the start when nil
---@param options? bpgen.GenerateOptions
---@return LocalisedString
function generator.max_rate_message(recipe_name, force, product_name, options)
  local max_rate, problem = generator.max_rate(recipe_name, force, product_name, options)
  if max_rate then
    return messages.max_rate(max_rate)
  end
  return (assert(problem, "generator: a recipe with no most rate says why"))
end

-- The most one blueprint of `recipe_name` can make per minute, or nil and the message for why it cannot be made. What the window shows at the right of the rate
-- field is the number, and the line under it the message.
---@param recipe_name string
---@param force LuaForce|nil  whose unlocked recipes count; nil counts them all
---@param product_name? string  the product picked, of a recipe that makes several; the one picked at the start when nil
---@param options? bpgen.GenerateOptions
---@return number|nil max_rate
---@return LocalisedString|nil problem
function generator.max_rate(recipe_name, force, product_name, options)
  return policies.run(options and options.policies, function()
    local job, problem = read_buildable_job(recipe_name, 1, force, product_name) -- the rate is not used
    if not job then
      ---@cast problem LocalisedString -- there is always a message when there is no job
      return nil, problem
    end
    local max_rate, reason = dispatch.max_rate_of(job)
    max_rate = pump_limit.below_most(job) or max_rate
    if not max_rate then
      ---@cast reason bpgen.PlanReason
      return nil, messages.plan_problem(reason)
    end
    return max_rate, nil
  end)
end

-- Make the blueprint for `rate_per_minute` of what the recipe `recipe_name` makes (of the product picked, for a recipe that makes several).
-- On success returns a table {entities, description, message}:
--   entities     the blueprint entities, ready for set_blueprint_entities
--   description  text for the blueprint's description field
--   message      a LocalisedString to show the player
-- On failure returns nil and a LocalisedString explaining why.
---@param recipe_name string
---@param rate_per_minute number  of the product of the recipe
---@param force LuaForce|nil  whose unlocked recipes count; nil counts them all
---@param product_name? string  the product picked, of a recipe that makes several; the one picked at the start when nil
---@param options? bpgen.GenerateOptions
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
function generator.generate(recipe_name, rate_per_minute, force, product_name, options)
  return policies.run(options and options.policies, function()
    local job, problem = read_buildable_job(recipe_name, rate_per_minute, force, product_name)
    if not job then
      return nil, problem
    end
    local pumped = pump_limit.below_most(job)
    if pumped and rate_per_minute > pumped then
      return nil, messages.rate_over_pump(pumped)
    end
    return warned_of_chest(job, rate_per_minute, dispatch.kinds[job.kind].generate(belt_tiers.for_root(job)))
  end)
end

return generator
