-- scripts/planner/stage_tree.lua
-- The plans of a tree of stages on belts: what each stage needs to make its share of the rate, the most one blueprint can make, and the plans of a
-- chain of stages (a tree in which every stage is fed by the one before it). Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local throughput = require("scripts.planner.throughput")
local inserter_flow = require("scripts.planner.belts.inserter_flow")
local belt_lanes = require("scripts.planner.belts.belt_lanes")
local double_lanes = require("scripts.planner.belts.double_lanes")
local lone_machine = require("scripts.planner.lone_machine")
local beacons = require("scripts.planner.beacons")
local plain_stages = require("scripts.planner.plain_stages")

local stage_tree = {}

local EPSILON = constants.EPSILON

-- What the designs that make the most add to the stages built wide with their second ingredient belts, in the order they are tried: the
-- heaviest ingredient on both lanes for the stages of at most `doubled` made items, then the same with the root's product on two belts
-- (`split`), then two belts from a column into the next (`transfer`, see `Builder:add_transfer`; with `doubled`, the others on a third).
local WIDEST_DESIGNS = {{}, {doubled = 2}, {doubled = 3}, {split = true}, {split = true, doubled = 2}, {split = true, doubled = 3},
  {transfer = true}, {transfer = true, split = true}, {transfer = true, doubled = 2}, {transfer = true, doubled = 3},
  {transfer = true, split = true, doubled = 2}, {transfer = true, split = true, doubled = 3}}

-- After them, the designs with an ingredient on both lanes once more, with a single other ingredient on both lanes of its belt too (`other_too`).
for index = 1, #WIDEST_DESIGNS do
  local design = WIDEST_DESIGNS[index]
  if design.doubled then
    WIDEST_DESIGNS[#WIDEST_DESIGNS + 1] = {doubled = design.doubled, split = design.split, transfer = design.transfer, other_too = true}
  end
end

-- What one machine eats of `item` in a minute.
---@param inputs bpgen.PlanInput[]  what one machine eats, per ingredient
---@param item string  one of the ingredients
---@return number
local function eaten_of(inputs, item)
  ---@type number
  local eaten = 0
  for _, input in ipairs(inputs) do
    if input.name == item then
      eaten = eaten + input.per_minute
    end
  end
  return eaten
end

-- What one machine of a stage eats a minute of what a stage that feeds it makes, in the units of that stage's product. A block made apart that
-- makes other items with its product (see `bpgen.BlockRequest.also`: the uranium-238 with the uranium-235) is asked for as much as makes enough
-- of every one of them, so what the machine eats of an item the block makes much of counts as the little of the product that makes that much.
---@param stage bpgen.StageContext
---@param supplier bpgen.StageContext
---@return number
local function asked_of(stage, supplier)
  local inputs = stage.per_machine.inputs
  local asked = eaten_of(inputs, supplier.request.product)
  for _, also in ipairs(supplier.request.block and supplier.request.block.also or {}) do
    asked = math.max(asked, eaten_of(inputs, also.name) / also.per_product)
  end
  return asked
end

-- What all the machines eat together, in the recipe's order.
---@param inputs_per_machine bpgen.PlanInput[]
---@param machines number
---@return bpgen.PlanInput[]
local function total_inputs(inputs_per_machine, machines)
  local totals = {}
  for _, input in ipairs(inputs_per_machine) do
    totals[#totals + 1] = {name = input.name, per_minute = machines * input.per_minute}
  end
  return totals
end

---@class bpgen.StageContext  what the planner works out about one stage before it is asked for a rate
---@field request bpgen.StageRequest
---@field tree bpgen.StageTree  the stage in the tree of the request, which `bpgen.TreeRequest.plain` names
---@field suppliers bpgen.StageContext[]  the stages whose products it eats, in the order of the recipe's ingredients
---@field lane_items_per_minute number
---@field lanes string[]  the item on each lane of the belt that feeds the stage
---@field belts bpgen.Belts  which of its ingredients ride which input belt
---@field winds boolean  whether this stage's output belt may wind (only the root stage's can)
---@field one_lane? boolean  one lane carries the rate asked for (`bpgen.TreeRequest.one_lane`), so the root's belt does not wind after all
---@field per_machine bpgen.MachineRates
---@field wide boolean  whether the stage is built wide (see `bpgen.StageRequest.wide`)
---@field paired boolean  whether the stage puts its product on both lanes of its output belt, for the stage that takes it so (see scripts/planner/belts/double_lanes.lua)
---@field split? "split"|"transfer"  set when the stage puts its product on two belts (see `belt_lanes.can_split`): "transfer" when the next column takes both
---@field two_in? boolean  whether the stage takes its ingredient from two belts, those of the stage that feeds it
---@field machines_worth number  how many machines' worth of work the belts of a column carry before a lane is full (not a whole number)
---@field plain_share? number  of a stage built with beacons (see scripts/planner/beacons.lua), whose machines are worked out at their boosted speed: how much a machine that no beacon reaches (the last of an odd number) does of what one that a beacon reaches does

---@type fun(tree: bpgen.StageTree, request: bpgen.TreeRequest, is_root: boolean, widen: boolean, may_widen: boolean, paired?: boolean, transfer?: boolean): bpgen.StageContext|nil
local stage_context -- defined below: a stage is worked out with the stages that feed it

-- Whether the stage that makes the heavier ingredient of a stage puts its product on two belts, which the stage takes (`doubled.two_belts`).
---@param paired boolean  the supplier makes the item that `doubled` takes on both lanes
---@param doubled? bpgen.DoubledLanes
---@return boolean
local function sends_two_belts(paired, doubled)
  return paired and doubled ~= nil and doubled.two_belts == true
end

-- Whether a supplier makes an ingredient that `doubled` takes on both lanes: the heavier one, or the only other one when that goes so too.
---@param supplier bpgen.StageTree
---@param doubled? bpgen.DoubledLanes
---@return boolean
local function is_taken_doubled(supplier, doubled)
  local product = supplier.stage.product
  return doubled ~= nil and (product == doubled.item or product == doubled.other)
end

-- Whether a stage that is to put its product on both lanes cannot: its machines burn fuel and do not take the inserters of a wide furnace.
---@param context bpgen.StageContext
---@return boolean
local function lacks_both_lanes(context)
  return context.paired and context.request.fuel ~= nil and not context.wide
end

-- The context of one stage that feeds a stage, which takes its product on both lanes when `doubled` says so. Furnaces that burn fuel put their
-- product on both lanes only when built wide, which such a stage then may be whatever the stage that eats it takes besides.
---@param supplier bpgen.StageTree
---@param request bpgen.TreeRequest
---@param widen boolean
---@param may_widen boolean  whether the stage that eats its product lets every supplier be built wide
---@param doubled? bpgen.DoubledLanes
---@param transfer boolean  whether the stage that eats its product takes it from two belts all the same
---@return bpgen.StageContext|nil
local function supplier_context(supplier, request, widen, may_widen, doubled, transfer)
  local paired = is_taken_doubled(supplier, doubled)
  local heavier = paired and supplier.stage.product == (doubled --[[@as bpgen.DoubledLanes]]).item -- only the heavier comes on two belts; `paired` means `doubled` is there
  local may = may_widen or (widen and paired and supplier.stage.fuel ~= nil)
  local context = stage_context(supplier, request, false, widen, may, paired, transfer or sends_two_belts(heavier, doubled))
  if context and lacks_both_lanes(context) then
    return nil -- the design does not fit
  end
  return context
end

-- The contexts of the stages that feed a stage, or nil when one of them does not fit. A stage that feeds a stage that takes
-- its product on both lanes (see `belt_lanes.takes_both_lanes`) may be built wide where `widen` says so, and the stage that makes the
-- ingredient that `doubled` takes on both lanes puts its product on both (on two belts, with `doubled.two_belts`).
---@param tree bpgen.StageTree
---@param request bpgen.TreeRequest
---@param widen boolean
---@param may_widen boolean  whether the tree allows the stage itself to be built wide
---@param doubled? bpgen.DoubledLanes
---@return bpgen.StageContext[]|nil
local function supplier_contexts(tree, request, widen, may_widen, doubled)
  local suppliers = {}
  local suppliers_may_widen = widen and belt_lanes.takes_both_lanes(tree.stage, may_widen)
  local transfer = (request.transfer and #tree.suppliers == 1 and belt_lanes.can_take_two(tree.stage)) == true
  for index, supplier in ipairs(tree.suppliers) do
    suppliers[index] = supplier_context(supplier, request, widen, suppliers_may_widen, doubled, transfer)
    if not suppliers[index] then
      return nil
    end
  end
  return suppliers
end

-- The context of a stage that is a block made apart (see `bpgen.StageRequest.block`): it counts as one machine that makes `max_output` of
-- its product a minute at the most and eats nothing from the belts of the tree, since what it takes it brings in itself. Its product rides one lane
-- of the belt that takes it, so it makes no more than a lane carries.
---@param stage bpgen.StageRequest
---@param request bpgen.TreeRequest
---@return bpgen.StageContext
local function block_context(stage, request)
  local most = assert(stage.block).max_output
  return {
    request = stage, suppliers = {}, lane_items_per_minute = request.lane_items_per_minute, lanes = {stage.product}, belts = {a = {}}, winds = false,
    wide = false, paired = false, machines_worth = math.min(1, request.lane_items_per_minute / most),
    per_machine = {output = most, inputs = {}, input_inserters = 0, input_tier = "plain", long_inserters = 0, output_inserters = 0, output_tier = "plain"},
  } --[[@as bpgen.StageContext]] -- a block made apart has no `tree` and no split
end

-- The request of a stage as it is built, which has one output inserter on each machine when it is `paired`, and how it takes its
-- heavier ingredient on both lanes, when the tree asks for that and the stage is of the kind (see scripts/planner/belts/double_lanes.lua).
---@param tree bpgen.StageTree
---@param request bpgen.TreeRequest
---@param paired? boolean
---@return bpgen.StageRequest stage
---@return bpgen.DoubledLanes|nil doubled
local function built_stage(tree, request, paired)
  local stage = paired and double_lanes.paired_request(tree.stage) or tree.stage
  return stage, request.double_lanes and double_lanes.setup(tree, stage, request.double_lanes, request.transfer, request.other_too) or nil
end

-- The lanes, the belts and what one machine does for a stage fed by `suppliers`: those of `belt_lanes.machine_setup`, or the ones
-- that take the heavier ingredient on both lanes. Nil when the stage does not fit.
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@param doubled? bpgen.DoubledLanes
---@return string[]|nil lanes
---@return bpgen.Belts|nil belts
---@return bpgen.MachineRates|nil per_machine
local function setup_of(stage, suppliers, doubled)
  local lanes, belts, per_machine = belt_lanes.machine_setup(stage, suppliers)
  if lanes and doubled then
    return doubled.lanes, doubled.belts, doubled.per_machine
  end
  return lanes, belts, per_machine
end

-- How many belts the output of a stage may leave on: two for the root of a tree that asks for that, where the layout can draw it for
-- its machines (see `bpgen.InserterLimits.split_output`), else one.
---@param stage bpgen.StageRequest
---@param request bpgen.TreeRequest
---@param is_root boolean
---@return integer
local function output_belts(stage, request, is_root)
  return is_root and request.split_output == true and stage.inserters ~= nil and stage.inserters.split_output == true and 2 or 1
end

-- How a stage is built: wide, or with its ingredient on the two belts that a transfer from the stage before brings, with the lanes and
-- what one machine does then.
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@param setup {lanes: string[], per_machine: bpgen.MachineRates}  of the plain design
---@param may_widen boolean
---@param request bpgen.TreeRequest
---@param out_belts integer
---@return {wide: boolean, two_in: boolean?, lanes: string[], per_machine: bpgen.MachineRates}
local function as_built(stage, suppliers, setup, may_widen, request, out_belts)
  local wide, lanes, per_machine = belt_lanes.widened(stage, suppliers, setup.lanes, setup.per_machine, may_widen, request.second_belts, out_belts)
  local two_in = #suppliers == 1 and suppliers[1].split == "transfer" or nil
  if two_in then
    lanes, per_machine = belt_lanes.from_two(lanes, per_machine)
  end
  return {wide = wide, two_in = two_in, lanes = lanes, per_machine = per_machine}
end

-- How a stage that may put its product on `out_belts` belts splits it, or nil when it does not.
---@param context bpgen.StageContext
---@param out_belts integer
---@param transfer? boolean  the next stage can take two belts
---@return "split"|"transfer"|nil
local function split_of(context, out_belts, transfer)
  if out_belts ~= 2 or not belt_lanes.can_split(context) then
    return nil
  end
  return transfer and "transfer" or "split"
end

-- Everything the planner works out about a stage and the stages that feed it before
-- it is asked for a rate, or nil when one of them does not fit (see `stage_lanes` in belt_lanes,
-- `throughput.is_supported`). Only the root stage may wind its output belt, but for the stages built wide: a stage is built wide when
-- `may_widen` (the tree is built that way, and the stage is the root or feeds a stage that takes its product on both
-- lanes) and it is of the kind that can be (see `can_be_wide` and `gains_from_second_belt` in belt_lanes).
---@param tree bpgen.StageTree
---@param request bpgen.TreeRequest
---@param is_root boolean
---@param widen boolean  build the stages that can be built wide that way
---@param may_widen boolean  this stage may be one of them
---@param paired? boolean  the stage that eats this one's product takes it on both lanes (see `bpgen.TreeRequest.double_lanes`), so its machines have one output inserter each and their belt winds
---@param transfer? boolean  the stage that eats this one's product can take it on two belts (see `belt_lanes.can_take_two`)
---@return bpgen.StageContext|nil
function stage_context(tree, request, is_root, widen, may_widen, paired, transfer)
  if tree.stage.block then
    return block_context(tree.stage, request)
  end
  may_widen = plain_stages.may_widen(tree, request, may_widen) == true
  local stage, doubled = built_stage(tree, request, paired)
  local suppliers = supplier_contexts(tree, request, widen, may_widen, doubled)
  if not suppliers then
    return nil
  end
  local lanes, belts, per_machine = setup_of(stage, suppliers, doubled)
  if not (lanes and belts and per_machine) then
    return nil
  end
  local out_belts = transfer and 2 or output_belts(stage, request, is_root)
  local built = as_built(stage, suppliers, {lanes = lanes, per_machine = per_machine}, may_widen, request, out_belts)
  ---@type bpgen.StageContext
  local context = {
    request = stage, tree = tree, suppliers = suppliers, lane_items_per_minute = request.lane_items_per_minute, lanes = built.lanes, belts = belts,
    winds = is_root, one_lane = request.one_lane, wide = built.wide, two_in = built.two_in, paired = paired == true, per_machine = built.per_machine, machines_worth = 0,
  }
  context.split = split_of(context, out_belts, transfer)
  context.machines_worth = belt_lanes.machines_per_belt(context)
  return context
end

-- The context of the whole tree, whose root may be built wide when `widen` says the tree is.
---@param request bpgen.TreeRequest
---@param widen boolean
---@return bpgen.StageContext|nil
local function root_context(request, widen)
  return stage_context(request.root, request, true, widen, widen)
end

-- The context of the tree built wide with a second ingredient belt for the stages that burn no fuel and gain from one, and with what
-- `design` adds: the heaviest ingredient of each stage that eats no more made items than `doubled` on both lanes, and the output of the
-- root on two belts (`split`). These designs make the most. The stages are those of `root_context`, so it fits when they do, but for furnaces
-- that would have to be built wide and cannot be.
---@param request bpgen.TreeRequest
---@param design {doubled: integer?, split: boolean?, transfer: boolean?, other_too: boolean?}
---@return bpgen.StageContext|nil
local function widest_context(request, design)
  ---@type table<string, any>
  local asked = {}
  for key, value in pairs(request) do
    asked[key] = value
  end
  asked.second_belts = true
  asked.double_lanes, asked.split_output, asked.transfer, asked.other_too = design.doubled, design.split, design.transfer, design.other_too
  return root_context(asked --[[@as bpgen.TreeRequest]], true)
end

-- What the rate asks of every stage of a tree.
---@class bpgen.Sizes
---@field machines table<bpgen.StageContext, integer>
---@field loads table<bpgen.StageContext, number>  how many machines' worth of work the rate asks of the stage, a fraction
---@field rates table<bpgen.StageContext, bpgen.MachineRates>  what one machine of the stage does once its inserters fit its share
---@field speed_modules table<bpgen.StageContext, integer>  of a stage whose lone machine takes fewer speed modules than it has slots

-- How many machines a stage gets for `wanted` items a minute of its product, and the
-- same for the stages that feed it. The root stage gets as many as the rate needs. A
-- stage that feeds another gets as many as make what the stage it feeds needs to make
-- its own share of the rate, not what all the machines of that stage could eat: asking
-- for 1 gear a minute takes 2 plates a minute, so one furnace, even though the
-- assembler could eat more. (The rate is at most what the belts carry, see
-- `planner.plan_tree`, so no stage gets more machines than its belts carry.) Also gives
-- each stage's load: how many machines' worth of work the rate asks of it, which is
-- not a whole number (1 gear a minute asks a fifth of a furnace's plates, say).
---@param stage bpgen.StageContext
---@param wanted number
---@param sizes bpgen.Sizes
local function size_stages(stage, wanted, sizes)
  sizes.speed_modules[stage] = lone_machine.slow(stage, wanted)
  sizes.loads[stage] = wanted / stage.per_machine.output
  sizes.machines[stage] = belt_lanes.machines_for(stage, sizes.loads[stage])
  beacons.add(stage, wanted, sizes)
  for _, supplier in ipairs(stage.suppliers) do
    size_stages(supplier, wanted * asked_of(stage, supplier) / stage.per_machine.output, sizes)
  end
end

-- What one machine of a stage does for the work the rate asks (`load`). A machine that
-- is used for less than a whole (the stage has one machine and its load is under 1)
-- needs only the inserters for the share it uses: a machine that takes two inserters
-- to run flat out takes one for 40%. With two or more machines the first ones run flat
-- out (the belt gives the machines at its start all they can take; a machine at the end,
-- or one whose output lane is full, waits part of the time), so they keep every inserter.
---@param stage bpgen.StageContext
---@param load number
---@return bpgen.MachineRates
local function stage_rates(stage, load)
  local limits = stage.request.inserters
  local used = math.min(load, 1) -- the share of its full speed the busiest machine runs at
  if not limits or used >= 1 - EPSILON or stage.wide or stage.two_in or stage.plain_share then
    return stage.per_machine
  end
  return inserter_flow.rates_per_machine(stage.request, stage.belts, {share = used, rates = stage.per_machine}) --[[@as bpgen.MachineRates]] -- it fitted once, at full speed
end

-- Fills in what one machine does for a stage and for the stages that feed it.
---@param stage bpgen.StageContext
---@param sizes bpgen.Sizes  with the loads filled in
local function size_rates(stage, sizes)
  sizes.rates[stage] = stage_rates(stage, sizes.loads[stage])
  for _, supplier in ipairs(stage.suppliers) do
    size_rates(supplier, sizes)
  end
end

---@param root bpgen.StageContext
---@param rate_per_minute number
---@return bpgen.Sizes
local function sizes_for(root, rate_per_minute)
  local sizes = {machines = {}, loads = {}, rates = {}, speed_modules = {}}
  size_stages(root, rate_per_minute, sizes)
  size_rates(root, sizes)
  return sizes
end

-- The most of the root stage's product that a stage and the stages that feed it make
-- together, in items a minute. A stage makes what its machines make (`sizes` says how
-- many it has and what each does; nil for as many machines as its belts carry), but
-- no more than its belts carry, and the stage it feeds can only make as much as its
-- products allow. `needed` is how many items of the stage's product go into each item
-- of the root's.
---@param stage bpgen.StageContext
---@param needed number
---@param sizes? bpgen.Sizes
---@return number
local function final_output(stage, needed, sizes)
  local working = belt_lanes.working(stage, sizes and sizes.machines[stage] or math.huge)
  local rates = sizes and sizes.rates[stage] or stage.per_machine
  local most = working * rates.output / needed
  for _, supplier in ipairs(stage.suppliers) do
    local supplier_needed = needed * asked_of(stage, supplier) / stage.per_machine.output
    most = math.min(most, final_output(supplier, supplier_needed, sizes))
  end
  return most
end

-- The one of two contexts of a tree that makes more, the first when they make the same: a design with more lanes is taken only where it makes more.
---@param first bpgen.StageContext
---@param second? bpgen.StageContext  nil for a design that does not fit
---@return bpgen.StageContext
local function more_of(first, second)
  return second and final_output(second, 1) > final_output(first, 1) + EPSILON and second or first
end

-- The design that makes `rate` a minute, or the one that makes the most when none does (`rate` of math.huge gives that one): the plain
-- design, then the stages built wide, then those of `WIDEST_DESIGNS`, each only for a rate that the one before cannot make, so what an
-- earlier design makes is planned as it was.
---@param request bpgen.TreeRequest
---@param root bpgen.StageContext  the plain design
---@param rate number
---@return bpgen.StageContext
---@return fun(asked: bpgen.TreeRequest): bpgen.StageContext|nil rebuild  the same design for another request
local function design_for(request, root, rate)
  local function short()
    return rate > final_output(root, 1) + EPSILON
  end
  local function rebuild(asked) return root_context(asked, false) end
  if short() then
    root, rebuild = root_context(request, true) --[[@as bpgen.StageContext]], function(asked) return root_context(asked, true) end -- it fits when the same stages do, narrow
  end
  for _, design in ipairs(WIDEST_DESIGNS) do
    local wider = short() and more_of(root, widest_context(request, design))
    if wider and wider ~= root then
      root, rebuild = wider, function(asked) return widest_context(asked, design) end
    end
  end
  return root, rebuild
end

-- `machines` machines are built, but those past what the belts carry only wait, so
-- the stage makes and eats what its belts carry. A stage shown making less than that
-- (the root, when the stages before it cannot feed it fully) eats less as well.
---@param stage bpgen.StageContext
---@param machines integer
---@param load number  how many machines' worth of work the rate asks of the stage
---@param rates bpgen.MachineRates  what one machine of the stage does (see `stage_rates`)
---@param output? number  what the stage really makes a minute; all its machines can make by default
---@return bpgen.Plan
local function stage_plan(stage, machines, load, rates, output)
  output = output or belt_lanes.working(stage, machines) * rates.output
  return {
    machines = machines,
    load = load,
    output_per_minute = output,
    inputs = total_inputs(stage.per_machine.inputs, output / stage.per_machine.output), -- the same fractions of its inputs and output, trimmed or not
    lanes = stage.lanes,
    belts = stage.belts,
    input_inserters = rates.input_inserters,
    input_tier = rates.input_tier,
    long_inserters = rates.long_inserters,
    belt_inserters = rates.belt_inserters,
    output_inserters = rates.output_inserters,
    output_tier = rates.output_tier,
    wide = stage.wide,
    paired = stage.paired,
    split = stage.split and true,
    two_in = stage.two_in,
    output_plain = stage.winds and stage.one_lane,
    beaconed = stage.plain_share ~= nil or nil,
  }
end

-- The plans of a stage and of the stages that feed it. What the root stage makes is
-- what all the stages make together (`root_output`); an earlier stage shows what its
-- machines can make.
---@param stage bpgen.StageContext
---@param sizes bpgen.Sizes
---@param root_output? number  nil except for the root stage
---@return bpgen.PlanTree
local function plans_of(stage, sizes, root_output)
  local suppliers = {}
  for index, supplier in ipairs(stage.suppliers) do
    suppliers[index] = plans_of(supplier, sizes, nil)
  end
  local plan = stage_plan(stage, sizes.machines[stage], sizes.loads[stage], sizes.rates[stage], root_output)
  plan.speed_modules = sizes.speed_modules[stage]
  return {plan = plan, suppliers = suppliers}
end

-- request.rate_per_minute         how many of the root stage's product per minute
-- request.lane_items_per_minute   how many items one belt lane can carry per minute
-- request.root                    the stage that makes what the player wants, with
--                                 the stages that make its ingredients (see
--                                 `bpgen.StageTree`); each stage is
--   {product = item name, recipe = {energy = seconds,
--                                   ingredients = {{name = ..., amount = ...}},
--                                   products = {{name = ..., amount = ...}}},
--    machine_speed = the machine's crafting speed,
--    fuel = optional item the machine burns (a stage fed raw items, or one that eats
--           one made ingredient; it takes one lane of the input belt),
--    inserters = optional {items_per_minute, long_items_per_minute,
--           fast_items_per_minute, max_input, max_woven_input, most_belts,
--           max_output}: how much one inserter (a plain one, a long-handed one and a
--           fast one when the game has them) moves, and how many inserters the input
--           side (`max_woven_input` for a stage whose belts are woven, nil when they
--           are not) and the output side of a machine get. A machine that would need
--           more runs slower, at what they can move. Two output inserters put the
--           product on both lanes of the output belt, but only for the root stage (and
--           the stages the designs below put on both lanes)}
--
-- A stage fed raw items shares the two lanes of its input belt among them and its
-- fuel: one item fills both lanes, two items get a lane each, and more are refused. A
-- stage that burns fuel and eats the one product of the stage before it (steel plate from
-- iron plates) has that product on one lane and the fuel on the other.
-- Any other stage eats the products of the stages that feed it, and at most one raw
-- item more, each on the one lane it travels on. With one or two ingredients they all
-- ride the belt next to the machines (belt a). With more there are a second belt (b), and
-- a third (c) for a stage whose belts are woven. Woven belts (b and c woven with belt a
-- so that plain inserters take from all of them: see scripts/layout/weave.lua) are what the
-- layout draws when it has the splitters and underground belts for them
-- (`max_woven_input` is given); without them belt b is one column further out and
-- long-handed inserters take from it over belt a, and there are two belts. The planner
-- splits the ingredients between the belts, at most two on each and a raw one only on
-- belt a, so that a machine runs fastest (`choose_belts` in belt_lanes), with as few belts as it takes.
--
-- The plain design is tried first, then the stages built wide, then those with a second ingredient belt, and
-- last, when the belts are woven, the stages that eat two made items, and after them those that eat three, take the
-- heaviest of them on both lanes of belt a and the stage that makes it puts it on both lanes
-- (scripts/planner/belts/double_lanes.lua): each only for a rate that the one before cannot make, so what an earlier design
-- makes is planned as it was.
--
-- On success returns a tree of plans in the shape of the request's: for each stage
--   {machines, output_per_minute, inputs, lanes, belts, input_inserters,
--    long_inserters, belt_inserters, output_inserters}
--   inputs   {{name, per_minute}, ...} what the machines eat in total, per ingredient
--   lanes    the item on each lane of the input belts (two entries for a stage fed raw
--            items, one for each ingredient of any other)
--   belts    {a = {...}, b = {...}, c = {...}} which ingredients ride which belt (c only
--            for a stage that takes from three woven belts)
--   *_inserters  inserters per machine: on the input side that take from the column in front of them (all
--            of them for woven belts, those for belt a with long-handed ones for belt b) and on the
--            output side; `long_inserters` is the long-handed ones for belt b, and `belt_inserters` how
--            many of the input ones take from each woven belt, for a stage with more than one
-- Each stage makes what the stages it feeds eat, and the root makes at least the rate asked.
-- On failure returns nil, a reason string, and sometimes an extra value:
--   "unsupported-recipe"        a stage does not fit the belts, makes more than one
--                               product, or is not made by its product
--   "rate-too-high", max_rate   a belt lane cannot carry that rate, in some stage;
--                               max_rate is the most the root stage can make per
--                               minute in a single blueprint
--
-- Belt limits are counted in fractions of a machine (`machines_worth`): a lane that carries 4.5 machines' worth feeds 5, and limits the rate.
---@param request bpgen.TreeRequest
---@return bpgen.PlanTree|nil plans
---@return bpgen.PlanReason|nil reason
---@return number|nil max_rate  only with "rate-too-high"
function stage_tree.plan_tree(request)
  request = throughput.for_rate(request, request.rate_per_minute)
  local root = root_context(request, false)
  if not root then
    return nil, "unsupported-recipe"
  end
  local rebuild
  root, rebuild = design_for(request, root, request.rate_per_minute)
  local most = math.min(final_output(root, 1), request.most_per_minute or math.huge)
  if request.rate_per_minute > most + EPSILON then
    return nil, "rate-too-high", most
  end
  local sizes
  root, sizes = plain_stages.of(request, root, rebuild, {sizes = sizes_for, output = final_output})
  return plans_of(root, sizes, math.min(final_output(root, 1, sizes), request.most_per_minute or math.huge)) -- the machines, whole, can make more than a limit from outside allows
end

-- The most the root stage of the request can make per minute in a single blueprint,
-- the same number `plan_tree` names with "rate-too-high". The request's rate is not
-- used. Returns nil and "unsupported-recipe" when some stage does not fit the belts.
---@param request bpgen.TreeRequest
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function stage_tree.max_tree_rate(request)
  local root = root_context(request, false)
  if not root then
    return nil, "unsupported-recipe"
  end
  local widest = design_for(request, root, math.huge)
  return math.min(final_output(widest, 1), request.most_per_minute or math.huge), nil
end

return stage_tree
