-- scripts/planner/belts/double_lanes.lua
-- A stage that eats two or three made items can take the heaviest of them on both lanes of its first input belt and the others on a second
-- belt, when the stage that makes the heaviest one puts its product on both lanes (its output belt winds in twos). One lane of a belt carries the same
-- however many machines a column has, so what a column eats of one item caps what it makes (a circuit eats three cables, which one lane
-- carries 150 circuits' worth of); two lanes of that item double it, and two belts of it, four lanes (`two_belts`: the heavier on belts a and b, the
-- others on a third, c), triple it. Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local inserter_flow = require("scripts.planner.belts.inserter_flow")

local double_lanes = {}

local EPSILON = constants.EPSILON

-- The belts a stage takes from in this design: one for the heavier ingredient, one for the others.
local BELTS = 2

-- The belts of the design that takes the heavier ingredient from two belts: the two of it, and one for the others.
local BELTS_ON_TWO = 3

-- The most items a stage takes in this design: the heavier one, and one on each lane of the other belt.
local MOST_ITEMS = 1 + constants.LANES_PER_BELT

-- How a stage takes its heavier ingredient on both lanes.
---@class bpgen.DoubledLanes
---@field item string  the ingredient taken on both lanes of belt a (and of belt b, when `two_belts`)
---@field lanes string[]  the item on each lane of the input belts: the heavier on both lanes of belt a (and of belt b, with `two_belts`), the others on one lane each of the belt after
---@field belts bpgen.Belts
---@field per_machine bpgen.MachineRates
---@field two_belts? boolean  the heavier ingredient comes on two belts, a and b, the others on belt c
---@field other? string  the only other ingredient, when the stage takes it on both lanes of its belt too

-- Whether the stage that makes an item can put its product on both lanes: its machines go in twos with one output inserter each, which
-- fill a lane each (see `bpgen.Shape.output_paired`). A machine that burns fuel keeps the plain belt (its poles stand on the output side).
---@param tree bpgen.StageTree
---@return boolean
function double_lanes.can_pair(tree)
  local stage = tree.stage
  return stage.block == nil and stage.fuel == nil and stage.inserters ~= nil and stage.inserters.machine_size ~= nil
end

-- Whether the stage that makes an item burns fuel and can be built wide, which puts its product on both lanes all the same (see
-- `bpgen.StageRequest.wide`): furnaces fed raw items, or fed by furnaces that are built so.
---@param tree bpgen.StageTree
---@return boolean
function double_lanes.can_widen(tree)
  local stage = tree.stage
  if not (stage.wide == true and stage.fuel ~= nil and #stage.recipe.ingredients == 1 and stage.inserters ~= nil) then
    return false
  end
  return stage.inserters.machine_size ~= nil and (#tree.suppliers == 0 or #tree.suppliers == 1 and double_lanes.can_widen(tree.suppliers[1]))
end

-- The request of a stage that puts its product on both lanes: one output inserter on each machine.
---@param stage bpgen.StageRequest
---@return bpgen.StageRequest
function double_lanes.paired_request(stage)
  ---@type table<string, any>
  local request = {}
  ---@type table<string, any>
  local limits = {}
  for key, value in pairs(stage) do
    request[key] = value
  end
  for key, value in pairs(assert(stage.inserters, "planner: a stage with paired inserters has limits for them")) do
    limits[key] = value
  end
  limits.max_output = 1
  request.inserters = limits
  return request --[[@as bpgen.StageRequest]]
end

-- Whether the machines of a stage have room for an inserter on each of two woven belts (see scripts/layout/weave.lua).
---@param limits bpgen.InserterLimits|nil
---@return boolean
local function has_room_for_two_belts(limits)
  return limits ~= nil and (limits.max_woven_input or 0) >= BELTS and (limits.most_belts or 0) >= BELTS
end

-- Whether a stage eats two items or up to `most`, and nothing else, each made by a stage of its own: no fuel, no fluid.
---@param tree bpgen.StageTree
---@param stage bpgen.StageRequest  the request of the stage as it is built
---@param most integer
---@return boolean
local function eats_made_items(tree, stage, most)
  local items = #stage.recipe.ingredients
  return items >= BELTS and items <= most and #tree.suppliers == items and stage.fuel == nil and stage.fluid ~= true
end

-- The stage of the tree's suppliers that makes an item.
---@param tree bpgen.StageTree
---@param item string
---@return bpgen.StageTree|nil
local function supplier_of(tree, item)
  for _, supplier in ipairs(tree.suppliers) do
    if supplier.stage.product == item then
      return supplier
    end
  end
  return nil
end

-- The heaviest ingredient, the one a machine eats most of in a minute at full speed, which one lane of a belt feeds the fewest
-- machines, and the others in the recipe's order. Nil when another weighs as much, or when the machine makes more of its product than it
-- eats of the heaviest (the lane of its own product limits it first, and two lanes of the ingredient would gain nothing).
---@param stage bpgen.StageRequest
---@return string|nil heavier
---@return string[] others
local function heaviest_first(stage)
  local inputs, output = inserter_flow.full_speed(stage)
  local heaviest = assert(inputs[1], "planner: a stage that eats made items has an ingredient")
  for _, input in ipairs(inputs) do
    if input.per_minute > heaviest.per_minute then
      heaviest = input
    end
  end
  local others = {}
  for _, input in ipairs(inputs) do
    if input ~= heaviest then
      if heaviest.per_minute <= input.per_minute + EPSILON then
        return nil, {}
      end
      others[#others + 1] = input.name
    end
  end
  if heaviest.per_minute <= output + EPSILON then
    return nil, {}
  end
  return heaviest.name, others
end

-- Whether the tree has a stage that makes each of the ingredients, and the one that makes the heavier can put its product on both lanes.
---@param tree bpgen.StageTree
---@param heavier string
---@param others string[]
---@return boolean
local function suppliers_fit(tree, heavier, others)
  for _, item in ipairs(others) do
    if not supplier_of(tree, item) then
      return false
    end
  end
  local supplier = supplier_of(tree, heavier)
  return supplier ~= nil and double_lanes.can_pair(supplier)
end

-- Whether the stage can take its heavier ingredient from two belts, whose maker puts it on two: the machines have room for an inserter on
-- each of three woven belts, and the layout can draw the output of the maker's machines on two belts (`limits.split_output`).
---@param tree bpgen.StageTree
---@param stage bpgen.StageRequest
---@param heavier string
---@return boolean
local function can_take_on_two_belts(tree, stage, heavier)
  local limits = stage.inserters
  local maker = supplier_of(tree, heavier)
  return limits ~= nil and (limits.max_woven_input or 0) >= BELTS_ON_TWO and (limits.most_belts or 0) >= BELTS_ON_TWO
    and maker ~= nil and maker.stage.inserters ~= nil and maker.stage.inserters.split_output == true
end

-- The item on each lane: the heavier on both lanes of each of its `carriers` belts, then the others, one lane each, but for `other`, the only
-- one of them when it has both lanes of its belt.
---@param heavier string
---@param carriers integer
---@param others string[]
---@param other? string
---@return string[]
local function lanes_of(heavier, carriers, others, other)
  local lanes = {}
  for lane = 1, carriers * constants.LANES_PER_BELT do
    lanes[lane] = heavier
  end
  for _, item in ipairs(others) do
    lanes[#lanes + 1] = item
  end
  lanes[#lanes + 1] = other -- nil adds nothing
  return lanes
end

-- The heavier ingredient on two belts, both lanes of each, and the others on a third: three woven belts with one inserter each.
---@param stage bpgen.StageRequest
---@param heavier string
---@param others string[]
---@param other? string
---@return bpgen.DoubledLanes|nil
local function setup_on_two_belts(stage, heavier, others, other)
  local belts = {a = {heavier}, b = {heavier}, c = others}
  local per_machine = inserter_flow.rates_per_machine(stage, belts)
  if not per_machine then
    return nil
  end
  return {item = heavier, lanes = lanes_of(heavier, BELTS, others, other), belts = belts, per_machine = per_machine, two_belts = true, other = other}
end

-- The heavier ingredient on both lanes of belt a, the others on belt b.
---@param stage bpgen.StageRequest
---@param heavier string
---@param others string[]
---@param other? string
---@return bpgen.DoubledLanes|nil
local function setup_on_one_belt(stage, heavier, others, other)
  local belts = {a = {heavier}, b = others}
  local per_machine = inserter_flow.rates_per_machine(stage, belts)
  if not per_machine then
    return nil
  end
  return {item = heavier, lanes = lanes_of(heavier, 1, others, other), belts = belts, per_machine = per_machine, other = other}
end

-- The heavier ingredient of a stage that is of the kind, and the others; nil when the stage is not, or the stage that makes the heavier
-- one cannot put it on both lanes.
---@param tree bpgen.StageTree
---@param stage bpgen.StageRequest
---@param most integer
---@return string|nil heavier
---@return string[] others
local function heavier_and_others(tree, stage, most)
  if not (has_room_for_two_belts(stage.inserters) and eats_made_items(tree, stage, most)) then
    return nil, {}
  end
  local heavier, others = heaviest_first(stage)
  if not (heavier and suppliers_fit(tree, heavier, others)) then
    return nil, {}
  end
  return heavier, others
end

-- The only other ingredient, when it is `wanted` on both lanes and the stage that makes it can put it so; nil when there are two others, which
-- share a belt.
---@param tree bpgen.StageTree
---@param others string[]
---@param wanted? boolean
---@return string|nil
local function pairable_other(tree, others, wanted)
  if not (wanted and #others == 1) then
    return nil
  end
  local maker = supplier_of(tree, others[1])
  if maker and (double_lanes.can_pair(maker) or double_lanes.can_widen(maker)) then
    return others[1]
  end
  return nil
end

-- How the stage takes its heavier ingredient on both lanes of belt a and the others on belt b, with what one machine does then; nil when
-- the stage is not of the kind, or the stage that makes the heavier ingredient cannot put it on both lanes. With `on_two_belts` it takes the
-- heavier ingredient on two belts, a and b, where the stage can and the maker of it can put its product on two (see `can_take_on_two_belts`),
-- and the others on belt c. With `other_too`, a single other ingredient takes both lanes of its belt as well, where its maker can put it so.
---@param tree bpgen.StageTree
---@param stage? bpgen.StageRequest  the request of the stage as it is built (its own, unless it puts its product on both lanes)
---@param most? integer  the most items the stage may eat (by default as many as fit: the heaviest, and one on each lane of the other belt)
---@param on_two_belts? boolean
---@param other_too? boolean
---@return bpgen.DoubledLanes|nil
function double_lanes.setup(tree, stage, most, on_two_belts, other_too)
  stage = stage or tree.stage
  local heavier, others = heavier_and_others(tree, stage, most or MOST_ITEMS)
  if not heavier then
    return nil
  end
  local other = pairable_other(tree, others, other_too)
  local on_two = on_two_belts and can_take_on_two_belts(tree, stage, heavier) and setup_on_two_belts(stage, heavier, others, other)
  return on_two or setup_on_one_belt(stage, heavier, others, other)
end

return double_lanes
