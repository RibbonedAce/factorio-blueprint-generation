-- scripts/planner/chain_requests.lua
-- A chain of stages, and one stage on its own, asked of the planner of trees (scripts/planner/stage_tree.lua): a chain is a tree in
-- which every stage is fed by the one before it. Part of the planner (scripts/planner.lua).

local stage_tree = require("scripts.planner.stage_tree")

local chain_requests = {}

-- Nil for no stages.
---@param stages bpgen.StageRequest[]  from the stage fed raw items to the last
---@return bpgen.StageTree|nil
local function chain_tree(stages)
  local tree
  for _, stage in ipairs(stages) do
    tree = {stage = stage, suppliers = tree and {tree} or {}}
  end
  return tree
end

-- The plans of a chain's tree as a list, first stage first.
---@param plans bpgen.PlanTree
---@return bpgen.Plan[]
local function chain_plans(plans)
  local list = {}
  ---@type bpgen.PlanTree|nil
  local tree = plans
  while tree do
    table.insert(list, 1, tree.plan)
    tree = tree.suppliers[1]
  end
  return list
end

-- request.rate_per_minute         how many of the last stage's product per minute
-- request.lane_items_per_minute   how many items one belt lane can carry per minute
-- request.stages                  the stages in order, from the one fed raw items to
--                                 the one that makes what the player wants (see
--                                 `planner.plan_tree` for what a stage is)
--
-- A later stage eats only the product of the stage before it.
-- On success returns one plan table per stage, in the same order, with the fields
-- `plan_tree` names. On failure returns the same as `plan_tree`.
---@param request bpgen.ChainRequest
---@return bpgen.Plan[]|nil plans
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  only with "rate-too-high"
function chain_requests.plan_chain(request)
  local root = chain_tree(request.stages)
  if not root then
    return nil, "unsupported-recipe"
  end
  local plans, reason, max_rate = stage_tree.plan_tree{
    rate_per_minute = request.rate_per_minute,
    lane_items_per_minute = request.lane_items_per_minute,
    root = root,
  }
  if not plans then
    return nil, reason, max_rate
  end
  return chain_plans(plans)
end

-- The most the last stage of the request can make per minute in a single column, the
-- same number `plan_chain` names with "rate-too-high". The request's rate is not used.
-- Returns nil and "unsupported-recipe" when some stage does not fit the belts.
---@param request bpgen.ChainRequest
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function chain_requests.max_rate(request)
  local root = chain_tree(request.stages)
  if not root then
    return nil, "unsupported-recipe"
  end
  return stage_tree.max_tree_rate{
    rate_per_minute = request.rate_per_minute,
    lane_items_per_minute = request.lane_items_per_minute,
    root = root,
  }
end

-- One stage on its own: `plan_chain` with a single stage. The request has the
-- fields of a chain request's one stage, plus `rate_per_minute` and
-- `lane_items_per_minute`, and the answer is that stage's plan.
---@param request bpgen.PlanRequest
---@return bpgen.Plan|nil plan
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  only with "rate-too-high"
function chain_requests.plan(request)
  local plans, reason, max_rate = chain_requests.plan_chain{
    rate_per_minute = request.rate_per_minute,
    lane_items_per_minute = request.lane_items_per_minute,
    stages = {request},
  }
  if not plans then
    return nil, reason, max_rate
  end
  return plans[1]
end

return chain_requests
