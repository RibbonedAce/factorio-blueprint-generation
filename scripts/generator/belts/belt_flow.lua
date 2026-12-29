-- scripts/generator/belts/belt_flow.lua
-- How many items a minute ride the busiest lane of a belt, from what the planner gives: a step on belts, a part made in plants (a planned block), and the final
-- plants of a chain. The policy of the belts is asked for a tier among those that carry that (see scripts/generator/belts/belt_tiers.lua), so every place of the
-- generator that asks it says its flow here. Each item is taken as all on one lane, which no belt carries more than. Pure, like scripts/generator/accounting.lua.

local belt_flow = {}

-- What a step makes a minute: what its machines make, or, for a step made in plants, what its plants make (the plan counts them as one machine that makes a whole
-- lane at most, which is more than the rate asks of them).
---@param planned bpgen.PlannedStage
---@return number
function belt_flow.made_by(planned)
  return planned.block and planned.block.output or planned.plan.output_per_minute
end

-- The most items a minute that ride a belt of a part made in plants: what it makes, if that is an item, what it has in excess, and the items it takes in.
---@param block bpgen.PlannedBlock
---@return number
function belt_flow.of_block(block)
  local most = block.excess and block.excess.amount or 0
  for _, raw in ipairs(block.raws) do
    if not block.fluids[raw.name] then
      most = math.max(most, raw.amount)
    end
  end
  return math.max(most, block.output)
end

-- The most items a minute on a belt of the final plants of a chain: each item they take, and the item they make when it is one.
---@param job bpgen.Job
---@param plan bpgen.ItemFluidPlantsPlan
---@return number
function belt_flow.of_final_plants(job, plan)
  local most = assert(job.root.recipe.products[1], "generator: the recipe makes nothing").type ~= "fluid" and plan.output_per_minute or 0
  for _, item in ipairs(plan.items) do
    most = math.max(most, item.amount)
  end
  return most
end

-- What the output belt of a step has to carry on its busiest lane: what the step makes, and at least the fuel the step after it takes from the free lane of that
-- belt, side-loaded at its head. A step made in plants of a kind that has one tier for all its belts (`one_tier`) has the most any of them carries.
---@param planned bpgen.PlannedStage
---@param fuel number  the fuel the step that takes this one's product takes a minute from the same belt
---@param one_tier boolean
---@return number
function belt_flow.of_output(planned, fuel, one_tier)
  local made = one_tier and planned.block and belt_flow.of_block(planned.block) or belt_flow.made_by(planned)
  return math.max(made, fuel)
end

return belt_flow
