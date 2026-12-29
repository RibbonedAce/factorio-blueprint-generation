-- scripts/generator/kinds/nested_chain.lua
-- The kind of an item that plants make from two items made on belts and a fluid that a chain of its own makes (see `item_fluid_chain.build_nested`),
-- also as a part of another blueprint. Part of the generator (scripts/generator.lua).

local constants = require("scripts.core.constants")
local planner = require("scripts.planner")
local inputs = require("scripts.layout.inputs.inputs")
local item_fluid_chain = require("scripts.layout.plants.item_fluid_chain")
local plants_block = require("scripts.layout.plants.plants_block")
local accounting = require("scripts.generator.accounting")
local belt_tiers = require("scripts.generator.belts.belt_tiers")
local finishing = require("scripts.generator.finishing")
local messages = require("scripts.messages")
local job_reader = require("scripts.generator.job_reader")
local recipe_tree = require("scripts.generator.recipes.tree")
local stage_checks = require("scripts.generator.stage_checks")
local fluid_plant_kind = require("scripts.generator.kinds.fluid_plant")
local fluid_row_kind = require("scripts.generator.kinds.fluid_row")
local belts_kind = require("scripts.generator.kinds.belts")
local item_fluid_chain_kind = require("scripts.generator.kinds.item_fluid_chain")

local nested_chain_kind = {}

local in_order = accounting.in_order

-- The reason a nested chain cannot be built, as a message for the player, or nil: the steps on belts that make its two items, the chain that
-- makes its fluid, and the plants of the recipe.
---@param job bpgen.Job
---@return LocalisedString|nil
local function nested_chain_problem(job)
  local nested = job.nested --[[@as bpgen.NestedParts]]
  for _, root in ipairs({nested.first, nested.second}) do
    for _, stage in ipairs(in_order(root, {})) do
      local problem = stage_checks.stage_problem(job, stage)
      if problem then
        return problem
      end
    end
  end
  return item_fluid_chain_kind.item_fluid_chain_problem(job.chain_job --[[@as bpgen.Job]]) or item_fluid_chain_kind.item_fluid_plants_problem(job, job.root)
end

-- The jobs of the parts of a nested chain for the rates they are given: the steps on belts that make each item, and the chain that makes the
-- fluid (a job of its own, read with the recipe of the nested chain).
---@param job bpgen.Job
---@param rates {first: number, second: number, fluid: number}
---@return bpgen.Job first_job
---@return bpgen.Job second_job
---@return bpgen.Job chain_job
local function nested_jobs(job, rates)
  local nested = job.nested --[[@as bpgen.NestedParts]]
  local function belts_job(root, rate) -- its item goes on to the plants, on one belt
    return job_reader.part_of(job, {root = root, kind = "belts", item_name = root.item, rate_per_minute = rate, one_product_belt = true})
  end
  local first, second = belts_job(nested.first, rates.first), belts_job(nested.second, rates.second)
  return first, second, job_reader.part_of(job.chain_job --[[@as bpgen.Job]], {rate_per_minute = rates.fluid})
end

-- What the parts of a nested chain can make a minute at most, as the plants would take it: the two items (each side-loads one lane of the belt
-- b, whatever the lanes of its own belt carry) and the fluid, from the chain that makes it. Nil when a part has steps the planner cannot handle.
---@param job bpgen.Job
---@return {first: number, second: number, fluid: number}|nil
local function nested_most(job)
  local first_job, second_job, chain_job = nested_jobs(job, {first = 1, second = 1, fluid = 1})
  local first, second = planner.max_tree_rate(belts_kind.tree_request(first_job)), planner.max_tree_rate(belts_kind.tree_request(second_job))
  local fluid = item_fluid_chain_kind.item_fluid_chain_max_rate(chain_job)
  if not (first and second and fluid) then
    return nil
  end
  local lane = planner.lane_items_per_minute(job.belt_speed)
  return {first = math.min(first, lane), second = math.min(second, lane), fluid = fluid}
end

-- The limit of the plants of a nested chain (see `item_fluid_chain.plant_limit`): what its parts supply. Nil and the
-- reason when a part has a recipe the planner cannot handle.
---@param job bpgen.Job
---@return bpgen.ChainLimit|nil
---@return bpgen.PlanReason|nil reason
local function most_nested_plants(job)
  local request = item_fluid_chain_kind.item_fluid_request(job, 1)
  request.rate_per_minute, request.slower_speeds = 0, nil -- the most a plant makes, with a speed module in every slot
  local one, reason = planner.plan_item_fluid_plants(request)
  local most = one and nested_most(job)
  if not (one and most) then
    return nil, reason or "unsupported-recipe"
  end
  local nested = job.nested --[[@as bpgen.NestedParts]]
  local supplied = planner.most_from(job.root.recipe, job.root.item, {
    [nested.first.item] = most.first, [nested.second.item] = most.second, [assert(job.root.recipe.fluids[1], "generator: the recipe takes no fluid").name] = most.fluid,
  })
  return item_fluid_chain_kind.plant_limit(job, supplied, one.per_plant), nil
end

---@class bpgen.NestedChainPlans
---@field final bpgen.ItemFluidPlantsPlan  the plants of the recipe
---@field final_job bpgen.Job  the job they were planned with and are drawn by: the nested chain's, or a tiered one (see `item_fluid_chain_kind.plan_final`)
---@field first bpgen.PlannedStage  the steps that make the first item
---@field second bpgen.PlannedStage
---@field chain bpgen.ItemFluidChainPlans  the chain that makes the fluid
---@field first_job bpgen.Job
---@field second_job bpgen.Job
---@field chain_job bpgen.Job

-- The plans of the parts of a nested chain, each for what the rate asked takes of what it makes (not for what the whole plants of the
-- recipe could take), and the plans of those plants held to what the parts supply.
---@param job bpgen.Job
---@param final bpgen.ItemFluidPlantsPlan  the plants of the recipe, planned for the rate
---@param final_job bpgen.Job  the job they were planned with
---@return bpgen.NestedChainPlans
local function with_parts(job, final, final_job)
  local nested, fluid = job.nested --[[@as bpgen.NestedParts]], assert(job.root.recipe.fluids[1], "generator: the recipe takes no fluid").name
  local function taken(name)
    return job.rate_per_minute * planner.taken_per_product(job.root.recipe, job.root.item, name)
  end
  local first_job, second_job, chain_job = nested_jobs(job, {first = taken(nested.first.item), second = taken(nested.second.item), fluid = taken(fluid)})
  local first, second, chain = belts_kind.make_plans(first_job), belts_kind.make_plans(second_job), item_fluid_chain_kind.plan_item_fluid_chain(chain_job)
  assert(first and second and chain, "generator: the parts of a nested chain cannot make what its plants take, though the most they make said they can")
  first = belt_tiers.refine(first_job, first, belts_kind.make_plans) -- the steps on belts of each part have the belts the policy of the belts chooses
  second = belt_tiers.refine(second_job, second, belts_kind.make_plans)
  local most = planner.most_from(job.root.recipe, job.root.item, {
    [nested.first.item] = first.plan.output_per_minute, [nested.second.item] = second.plan.output_per_minute, [fluid] = chain.final.output_per_minute,
  })
  return {
    final = planner.held_to(final, most), final_job = final_job, first = first, second = second, chain = chain,
    first_job = first_job, second_job = second_job, chain_job = chain_job,
  }
end

-- The plans of the parts of a nested chain for the rate asked for, or nil, the reason and the most it can make.
---@param job bpgen.Job
---@return bpgen.NestedChainPlans|nil
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  given with "rate-too-high"
local function plan_nested_chain(job)
  local limit, reason = most_nested_plants(job)
  if not limit then
    return nil, reason
  end
  if job.rate_per_minute > limit.most + constants.EPSILON then
    return nil, "rate-too-high", limit.most
  end
  local final, why, max_rate, final_job = item_fluid_chain_kind.plan_final(job, limit.plants)
  if not final then
    return nil, why, max_rate
  end
  return with_parts(job, final, final_job)
end

-- The most a nested chain makes a minute (see `most_nested_plants`), or nil and why not.
---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
local function nested_chain_max_rate(job)
  local limit, reason = most_nested_plants(job)
  if not limit then
    return nil, reason
  end
  return limit.most, nil
end

-- One part of a nested chain, made apart, with what it takes a minute, what its entries bring, the tiles on a side of its machines and what
-- its machines are.
---@class bpgen.NestedPart
---@field block bpgen.BeltsBlock|bpgen.ItemFluidChainBlock
---@field raws bpgen.RawAmount[]
---@field things table<string, {name: string, type: "item"|"fluid"}>  by the key of the entry (see `item_fluid_chain.build_nested`)
---@field sizes table<string, integer>
---@field summaries bpgen.StageSummary[]

-- The part of a nested chain that makes an item on belts.
---@param job bpgen.Job  the job of its steps
---@param planned bpgen.PlannedStage
---@return bpgen.NestedPart
local function belts_part(job, planned)
  local raws = accounting.raw_amounts(planned) -- also notes what each step takes, which the layout needs
  local block, root = item_fluid_chain_kind.belts_block(job, planned)
  return {block = block, raws = raws, things = {}, sizes = finishing.machine_sizes_of(root, {}), summaries = accounting.stage_summaries(planned)}
end

-- The part of a nested chain that makes the fluid: a chain, made apart (see `item_fluid_chain.build_block`).
---@param job bpgen.Job  the job of the chain
---@param plans bpgen.ItemFluidChainPlans
---@return bpgen.NestedPart
local function chain_part(job, plans)
  local block, belts_root, belts_raws = item_fluid_chain_kind.second_item_block(job, plans)
  local sizes = item_fluid_chain_kind.chain_sizes(job, belts_root)
  return {
    block = item_fluid_chain.build_block(item_fluid_chain_kind.chain_request(job, plans, block, sizes)), raws = item_fluid_chain_kind.chain_raws(job, plans, belts_raws),
    things = item_fluid_chain_kind.chain_things(job, plans), sizes = sizes, summaries = item_fluid_chain_kind.chain_summaries(job, plans),
  }
end

-- What the entries of a nested chain bring, by the key of the entry: the key of its part's entry with the name of the part before it.
---@param parts table<string, bpgen.NestedPart>
---@return table<string, {name: string, type: "item"|"fluid"}>
local function nested_things(parts)
  local things = {}
  for name, part in pairs(parts) do
    for key, thing in pairs(part.things) do
      things[name .. ":" .. key] = thing
    end
  end
  return things
end

-- The tiles on a side of each machine of a nested chain: those of its parts and of its plants.
---@param job bpgen.Job
---@param parts table<string, bpgen.NestedPart>
---@return table<string, integer>
local function nested_sizes(job, parts)
  local sizes = {[job.root.machine] = recipe_tree.machine_size_of(job.root)}
  if job.root.beacon then
    sizes[job.root.beacon.name] = constants.BEACON_SIZE
  end
  for _, part in pairs(parts) do
    for machine, size in pairs(part.sizes) do
      sizes[machine] = size
    end
  end
  return sizes
end

-- What `item_fluid_chain.build_nested` and `item_fluid_chain.build_nested_block` are asked for the plans of a nested chain.
---@param job bpgen.Job
---@param plans bpgen.NestedChainPlans
---@param parts table<string, bpgen.NestedPart>
---@param sizes table<string, integer>
---@return bpgen.NestedChainBuild
local function nested_request(job, plans, parts, sizes)
  return {
    first_part = parts.first.block --[[@as bpgen.BeltsBlock]], second_part = parts.second.block --[[@as bpgen.BeltsBlock]],
    fluid_chain = parts.chain.block --[[@as bpgen.ItemFluidChainBlock]], final_plants = item_fluid_chain_kind.item_fluid_plants_request(plans.final_job, plans.final), band = item_fluid_chain_kind.band_of(job),
    pump = job.names.pump, size_of = function(entity) return inputs.footprint(entity, job.names, sizes) end,
  }
end

-- The machines of a nested chain for the description of the blueprint: those of its parts, then its own plants and their beacons.
---@param job bpgen.Job
---@param plans table
---@param parts table
---@return bpgen.StageSummary[]
local function nested_summaries(job, plans, parts)
  local own = fluid_row_kind.summaries_of(job.root, {machines = plans.final.plants, beaconed = plans.final.plants_beaconed})
  return accounting.merged_summaries({parts.first.summaries, parts.second.summaries, parts.chain.summaries, own})
end

-- The item asked for, made in plants from two items made on belts and a fluid that a chain makes (see `item_fluid_chain.build_nested`): the
-- blueprint of the steps that make each item, of the chain that makes the fluid, and of the plants, and the words for the player.
---@param job bpgen.Job
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
local function generate_nested_chain(job)
  local plans, reason, max_rate = plan_nested_chain(job)
  if not plans then
    ---@cast reason bpgen.PlanReason -- the planner always gives a reason when it gives no plan
    return nil, messages.plan_problem(reason, max_rate)
  end
  local parts = {first = belts_part(plans.first_job, plans.first), second = belts_part(plans.second_job, plans.second), chain = chain_part(plans.chain_job, plans.chain)}
  local sizes = nested_sizes(job, parts)
  local built = item_fluid_chain.build_nested(nested_request(job, plans, parts, sizes))
  local things = item_fluid_chain_kind.entry_things(job, built.inlets, nested_things(parts))
  finishing.add_product_chest(job, built.entities, sizes, plans.final.output_per_minute)
  local supplies = finishing.add_inlet_labels(job, built.entities, built.inlets, things, sizes)
  finishing.add_row_lights(job, built.entities, built.inlets, sizes)
  local made, raws = plans.final.output_per_minute, accounting.merged_raws({parts.first.raws, parts.second.raws, parts.chain.raws})
  local summaries = nested_summaries(job, plans, parts)
  return {
    entities = built.entities, description = messages.description(job.item_name, made, summaries),
    message = messages.ready(made, job.root.item, raws, item_fluid_chain_kind.belts_from_the_top(job, built.inlets, things)),
    inputs = supplies,
  }
end

-- A nested chain that makes an item (battery), planned for the rate of the job.
---@param job bpgen.Job
---@return bpgen.PlannedBlock
local function plan_nested_block(job)
  local plans = assert(plan_nested_chain(job), "generator: the parts of a nested chain cannot make what the recipe asks of it, though the most they make said they can")
  local parts = {first = belts_part(plans.first_job, plans.first), second = belts_part(plans.second_job, plans.second), chain = chain_part(plans.chain_job, plans.chain)}
  local sizes = nested_sizes(job, parts)
  local by_key, names = fluid_plant_kind.fluids_of(nested_things(parts))
  local summaries = nested_summaries(job, plans, parts)
  return {
    output = plans.final.output_per_minute, raws = accounting.merged_raws({parts.first.raws, parts.second.raws, parts.chain.raws}), fluids = names, summaries = summaries,
    build = function() return plants_block.of_nested(item_fluid_chain.build_nested_block(nested_request(job, plans, parts, sizes)), by_key, {}, sizes) end,
  }
end

-- What the generator asks of this kind (see `bpgen.Kind`).
nested_chain_kind.problem = nested_chain_problem
nested_chain_kind.max_rate = nested_chain_max_rate
nested_chain_kind.generate = generate_nested_chain
nested_chain_kind.plan_block = plan_nested_block

return nested_chain_kind
