-- scripts/planner/plain_stages.lua
-- A design that makes the rate builds every stage that can be built wide that way (see `stage_tree.design_for`), whatever each of them is asked
-- for. A stage that makes no more than one lane of its output belt carries gains nothing from putting its product on both lanes, so the
-- design is worked out again with such stages built plain, as they are in the plain design. What the design makes is not changed: the stages
-- stay wide where the rate needs them. Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")

local plain_stages = {}

local EPSILON = constants.EPSILON

-- Whether a stage of the tree may be built wide: the tree allows it, and the stage is not one of those that `request.plain` names.
---@param tree bpgen.StageTree
---@param request bpgen.TreeRequest
---@param may_widen boolean|nil  whether the tree allows the stage to be built wide
---@return boolean|nil
function plain_stages.may_widen(tree, request, may_widen)
  return may_widen and not (request.plain and request.plain[tree])
end

-- Adds to `found` the stages built wide whose belt carries on one lane all that the stage makes for the rate asked. The stages that put
-- their product on two belts, or take it from two, and those whose product the next stage takes on both lanes keep the design they have.
---@param stage bpgen.StageContext
---@param sizes bpgen.Sizes
---@param found table<bpgen.StageTree, true>
---@return table<bpgen.StageTree, true> found
local function one_lane_stages(stage, sizes, found)
  local made = sizes.loads[stage] * stage.per_machine.output
  if stage.wide and not (stage.split or stage.two_in or stage.paired) and made <= stage.lane_items_per_minute + EPSILON then
    found[stage.tree] = true
  end
  for _, supplier in ipairs(stage.suppliers) do
    one_lane_stages(supplier, sizes, found)
  end
  return found
end

-- The stages of `plain`, built so, whose belts carry less than the work asked of them: the stage that takes its ingredient from a lane
-- where it had two, for one, eats more of it than one lane carries.
---@param stage bpgen.StageContext
---@param sizes bpgen.Sizes
---@param plain table<bpgen.StageTree, true>
---@param lacking bpgen.StageTree[]
---@return bpgen.StageTree[] lacking
local function lacking_stages(stage, sizes, plain, lacking)
  if plain[stage.tree] and stage.machines_worth < sizes.loads[stage] - EPSILON then
    lacking[#lacking + 1] = stage.tree
  end
  for _, supplier in ipairs(stage.suppliers) do
    lacking_stages(supplier, sizes, plain, lacking)
  end
  return lacking
end

---@class bpgen.PlainTools
---@field sizes fun(root: bpgen.StageContext, rate: number): bpgen.Sizes
---@field output fun(root: bpgen.StageContext, needed: number, sizes: bpgen.Sizes): number

-- The design worked out again for the request with the stages of `plain` built plain, what the rate asks of it, and the stages of `plain`
-- whose belts then carry less than that. Nil when the design does not fit, or when no stage lacks that and it would not make the rate.
---@param request bpgen.TreeRequest
---@param plain table<bpgen.StageTree, true>
---@param rebuild fun(asked: bpgen.TreeRequest): bpgen.StageContext|nil
---@param tools bpgen.PlainTools
---@return bpgen.StageContext|nil root
---@return bpgen.Sizes|nil sizes
---@return bpgen.StageTree[]|nil lacking
local function rebuilt(request, plain, rebuild, tools)
  ---@type table<string, any>
  local asked = {}
  for key, value in pairs(request) do
    asked[key] = value
  end
  asked.plain = plain
  local root = rebuild(asked --[[@as bpgen.TreeRequest]])
  if not root then
    return nil
  end
  local rate = request.rate_per_minute
  local sizes = tools.sizes(root, rate)
  local lacking = lacking_stages(root, sizes, plain, {})
  if #lacking == 0 and tools.output(root, 1, sizes) < rate - EPSILON then
    return nil
  end
  return root, sizes, lacking
end

-- The design that makes the rate, with the stages that one lane serves built plain, and what the rate asks of its stages: the design as it
-- is when no stage is of the kind, or when it would no longer make the rate without them. A stage that one plain lane does not serve, since it
-- eats more than a lane of its ingredient (two stone for a brick), is left wide, and the rest worked out again.
---@param request bpgen.TreeRequest
---@param root bpgen.StageContext  the design that makes the rate
---@param rebuild fun(asked: bpgen.TreeRequest): bpgen.StageContext|nil  the same design for another request
---@param tools bpgen.PlainTools
---@return bpgen.StageContext root
---@return bpgen.Sizes sizes
function plain_stages.of(request, root, rebuild, tools)
  local sizes = tools.sizes(root, request.rate_per_minute)
  local plain = one_lane_stages(root, sizes, {})
  while next(plain) do
    local narrower, narrower_sizes, lacking = rebuilt(request, plain, rebuild, tools)
    if not (narrower and narrower_sizes and lacking) then
      break
    end
    if #lacking == 0 then
      return narrower, narrower_sizes
    end
    for _, tree in ipairs(lacking) do
      plain[tree] = nil
    end
  end
  return root, sizes
end

return plain_stages
