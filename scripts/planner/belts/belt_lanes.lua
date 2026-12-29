-- scripts/planner/belts/belt_lanes.lua
-- Which belt and which lane each ingredient of a stage rides, whether its output belt winds, how many machines its belts serve and the stages built
-- wide (with a second input belt, or with output inserters on both lanes). Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local throughput = require("scripts.planner.throughput")
local inserter_flow = require("scripts.planner.belts.inserter_flow")
local belt_splits = require("scripts.planner.belts.belt_splits")

local belt_lanes = {}

local most_belts = belt_splits.most_belts

local EPSILON = constants.EPSILON

local WINDING_MACHINE_SIZE = constants.WINDING_MACHINE_SIZE
local FUELLESS_TWO_BELT_SIZE = 3 -- of a machine that burns no fuel and takes from two input belts (see `gains_from_second_belt`)

-- The input belt of a stage has two lanes, so a stage fed raw items takes at most this
-- many items from it: its ingredients and its fuel. A stage fed by other stages has up to
-- three belts, woven (see `bpgen.Belts` and scripts/layout/weave.lua), so it takes at most three
-- times as many ingredients, one on each lane; with a fourth belt, taken from the rows between the machines (scripts/layout/weave/gap.lua),
-- four times.
local LANES_PER_BELT = constants.LANES_PER_BELT

-- The input belt of a stage that carries `item`, by letter (see `bpgen.Belts`): the belt that the product of the step that
-- makes it rides. Every ingredient of the stage is on one.
---@param belts bpgen.Belts
---@param item string  an ingredient of the stage
---@return "a"|"b"|"c"|"d"
function belt_lanes.belt_of(belts, item)
  for _, letter in ipairs(throughput.BELT_LETTERS) do
    for _, name in ipairs(belts[letter] or {}) do
      if name == item then
        return letter --[[@as "a"|"b"|"c"|"d"]] -- `throughput.BELT_LETTERS` is these four
      end
    end
  end
  error("planner: " .. item .. " is on none of the input belts of the stage")
end

-- The second input belt of a stage that carries `item`, for the one ingredient a stage takes from two belts (see
-- `bpgen.DoubledLanes.two_belts`); nil for an item that rides one belt.
---@param belts bpgen.Belts
---@param item string  an ingredient of the stage
---@return "b"|"c"|nil
function belt_lanes.second_belt_of(belts, item)
  local first = belt_lanes.belt_of(belts, item)
  for _, letter in ipairs(throughput.BELT_LETTERS) do
    for _, name in ipairs(letter ~= first and belts[letter] or {}) do
      if name == item then
        return letter --[[@as "b"|"c"]]
      end
    end
  end
  return nil
end

-- The two lanes of the input belt, one item on each, or nil when the items do not
-- fit. The items are the ingredients plus the fuel, if the machine burns one:
--   one item (an ingredient, no fuel)   it fills both lanes
--   two items (ingredient and fuel, or two ingredients)   one lane each
---@param ingredients bpgen.RecipeItem[]
---@param fuel string|nil
---@return string[]|nil lanes  the item on the first lane, then on the second
local function assign_lanes(ingredients, fuel)
  local items = {}
  for _, ingredient in ipairs(ingredients) do
    items[#items + 1] = ingredient.name
  end
  if fuel then
    items[#items + 1] = fuel
  end
  if #ingredients == 0 or #items > LANES_PER_BELT then
    return nil
  end
  return {items[1], items[2] or items[1]}
end

-- How many of the two input lanes carry this item.
---@param lanes string[]
---@param item_name string
---@return integer
local function lanes_carrying(lanes, item_name)
  local count = 0
  for _, lane_item in ipairs(lanes) do
    if lane_item == item_name then
      count = count + 1
    end
  end
  return count
end

-- Whether the sides of the machines leave room for a winding belt: they are 3x3 and neither side is full (the plain and the
-- long-handed inserters of the input side together). Not knowing the size (`limits.machine_size` nil) leaves the question
-- open and says yes. A side of woven belts is full and takes no row of poles, which stand beside the belts (see
-- scripts/layout/weave.lua), so it does not count.
---@param limits bpgen.InserterLimits
---@param rates bpgen.MachineRates
---@return boolean
local function room_for_winding(limits, rates)
  local size = limits.machine_size
  if size == nil then
    return true
  end
  local input = rates.belt_inserters and 0 or rates.input_inserters + rates.long_inserters
  return size == WINDING_MACHINE_SIZE and math.max(input, rates.output_inserters) < size
end

-- The winding a machine's output inserters ask for when the belt can wind: "double" for two of them, which fill a lane
-- each, "paired" for one fast one, which fills a lane when the machines go in twos (nil when the caller does not give the
-- machine's size, which leaves out the paired belt), and nil for a plain belt.
---@param limits bpgen.InserterLimits
---@param rates bpgen.MachineRates
---@return "double"|"paired"|nil
local function winding_asked_for(limits, rates)
  return throughput.winding_kind(rates.output_inserters, limits.machine_size ~= nil and rates.output_tier ~= "plain")
end

-- How the output belt of the stage takes the product of its machines (see layout.lua), as "double" when it winds so
-- that the two output inserters of a machine fill a lane each, "paired" when it winds so that machines side by side, each
-- with one output inserter, fill a lane each, "split" when the product leaves on two belts (`split`, see `can_split`),
-- and nil when it is a plain belt with the product on one lane. The belt of a
-- stage built wide is paired, for any machine and whatever it feeds, and so is that of a stage whose product the stage that eats it takes
-- on both lanes (`paired`, see scripts/planner/belts/double_lanes.lua). Otherwise only the root stage's belt winds, and only
-- on a 3x3 machine whose sides are not full: a full side takes a row of poles between the
-- machines (a machine fits a pole when an inserter does not take every tile beside it), and a winding belt has no room for
-- that. `limits.machine_size` is nil when the caller does not say, which leaves out the size and the rows of poles, and
-- the paired belt.
---@param stage bpgen.StageContext
---@return "double"|"paired"|"split"|"transfer"|nil
local function output_winding(stage)
  if stage.split then
    return stage.split
  end
  if stage.wide or stage.paired then
    return "paired"
  end
  local limits, rates = stage.request.inserters, stage.per_machine
  if stage.winds and not stage.one_lane and limits and room_for_winding(limits, rates) then
    return winding_asked_for(limits, rates)
  end
  return nil
end

-- Whether the product of the stage can leave on two belts: the layout can draw that for its machines (`limits.split_output`), and its
-- belt winds as it is, so that each of the two belts carries two lanes.
---@param stage bpgen.StageContext
---@return boolean
function belt_lanes.can_split(stage)
  local limits = stage.request.inserters
  return limits ~= nil and limits.split_output == true and output_winding(stage) ~= nil
end

-- How many machines' worth of the stage's product one lane of its output belt takes.
---@param stage bpgen.StageContext
---@return number
local function one_lane_worth(stage)
  return stage.lane_items_per_minute / stage.per_machine.output
end

-- Whether the stage has an output belt: its machines hand their product out by inserters. The machines of a stage that keeps what it makes (the
-- rocket silo) have none, so no lane limits how many of them work.
---@param stage bpgen.StageContext
---@return boolean
local function has_output_belt(stage)
  return inserter_flow.has_output_side(stage.request.inserters)
end

-- How many machines' worth of product the output belt can take (see `throughput.belt_machines_worth`): only the last stage's belt winds, and a
-- stage built wide has the paired winding belt. As many as there are when it has no output belt.
---@param stage bpgen.StageContext
---@return number
local function output_machines_worth(stage)
  if not has_output_belt(stage) then
    return math.huge
  end
  return throughput.belt_machines_worth(one_lane_worth(stage), output_winding(stage))
end

-- How many machines' worth of work the belts of one column can carry before a lane
-- is full: the output belt, and the lanes that carry each ingredient (two lanes for
-- an ingredient that has the belt to itself). It is not a whole number: the belts
-- set the limit, so a column whose belts carry 4.5 machines' worth gets 5 machines,
-- and the last works at half speed.
---@param stage bpgen.StageContext
---@return number
function belt_lanes.machines_per_belt(stage)
  local most = output_machines_worth(stage)
  for _, input in ipairs(stage.per_machine.inputs) do
    local lanes = lanes_carrying(stage.lanes, input.name)
    most = math.min(most, lanes * stage.lane_items_per_minute / input.per_minute)
  end
  return most
end

-- How many of `machines` machines of a column with beacons no beacon reaches: the last of an odd number, which has no partner. In a column whose
-- product leaves on two belts (`split`), the pairs of machines stand side by side with a beacon between one pair and the next, and the first
-- machine has no beacon beside it, nor the last when the number is even.
---@param machines integer
---@param split boolean
---@return integer
function belt_lanes.unreached(machines, split)
  if not split then
    return machines % 2
  end
  return math.min(machines, machines % 2 == 0 and 2 or 1)
end

-- How many machines' worth of work `machines` machines of the stage can do before the belts limit them: all of them, but for a stage built
-- with beacons, whose machines no beacon reaches (see `belt_lanes.unreached`) do only `stage.plain_share` of what the others do.
---@param stage bpgen.StageContext
---@param machines number
---@return number
local function machines_able(stage, machines)
  if not stage.plain_share then
    return machines
  end
  return machines - belt_lanes.unreached(machines --[[@as integer]], stage.split ~= nil) * (1 - stage.plain_share) -- a count of whole machines
end

-- The fewest machines of the stage whose output belt takes `load` machines' worth of work, no more than it carries (see
-- `throughput.machines_for`), and that do it (see `machines_able`).
---@param stage bpgen.StageContext
---@param load number
---@return integer
function belt_lanes.machines_for(stage, load)
  local machines = throughput.whole_machines(load)
  if has_output_belt(stage) then
    machines = throughput.machines_for(load, one_lane_worth(stage), output_winding(stage))
  end
  while machines_able(stage, machines) < load - EPSILON do
    machines = machines + 1
  end
  return machines
end

-- How many machines' worth of work `machines` machines of the stage do: as much as they can (see `machines_able`), but no more than the belts
-- carry, which depends on how many machines there are for the paired winding belt (see `throughput.belt_carried`).
---@param stage bpgen.StageContext
---@param machines number
---@return number
function belt_lanes.working(stage, machines)
  local taken = machines
  if has_output_belt(stage) then
    taken = throughput.belt_carried(machines, one_lane_worth(stage), output_winding(stage))
  end
  local carried = math.min(stage.machines_worth, taken)
  return stage.plain_share and math.min(carried, machines_able(stage, machines)) or carried
end

-- The lanes of a stage that burns fuel and is fed by another stage: the one ingredient that
-- stage makes on one lane (its products travel on one lane), the fuel on the other. Nil for
-- anything else: with a second ingredient, or a second stage feeding it, no lane is free.
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@return string[]|nil lanes
---@return table<string, true>|nil raw  nothing: every ingredient is made
local function fuel_lanes(stage, suppliers)
  local ingredients = stage.recipe.ingredients
  if #ingredients ~= 1 or #suppliers ~= 1 or suppliers[1].request.product ~= ingredients[1].name then
    return nil
  end
  return {ingredients[1].name, stage.fuel}, {}
end

-- The lanes of a stage fed by one stage that is built wide: that stage's product rides both lanes of the belt between
-- them (see `takes_both_lanes`, which a stage that takes it so has), the lanes as they are for any other.
---@param lanes string[]  the ingredients, in the recipe's order
---@param suppliers bpgen.StageContext[]
---@return string[]
local function both_lanes_of_wide(lanes, suppliers)
  if suppliers[1] and suppliers[1].wide then
    lanes[2] = lanes[1]
  end
  return lanes
end

-- The items a stage that feeds another makes for it: its product, and the items a block made apart makes beside it (see
-- `bpgen.StageRequest.block`).
---@param supplier bpgen.StageContext
---@return string[]
local function items_of(supplier)
  local items = {supplier.request.product}
  for _, also in ipairs(supplier.request.block and supplier.request.block.also or {}) do
    items[#items + 1] = also.name
  end
  return items
end

-- Takes the items that the suppliers make out of `unmade`, the ingredients no stage makes, and gives the groups of items that one supplier makes
-- together, which ride one belt. Nil when a supplier makes an item that is not an ingredient, or that another supplier makes too.
---@param unmade table<string, true>
---@param suppliers bpgen.StageContext[]
---@return string[][]|nil together
local function take_supplied(unmade, suppliers)
  local together = {}
  for _, supplier in ipairs(suppliers) do
    local items = items_of(supplier)
    for _, item in ipairs(items) do
      if not unmade[item] then
        return nil
      end
      unmade[item] = nil
    end
    if #items > 1 then
      together[#together + 1] = items
    end
  end
  return together
end

-- The items on the lanes of the belts that feed a stage, or nil when they do not
-- fit. A stage fed raw items shares the two lanes of its belt among them and its fuel
-- (see `assign_lanes`). Every other stage eats the products of the stages that feed it,
-- each on the one lane its product travels on, and at most one raw item, which has no
-- stage (nothing could put a fuel on those belts), so it has at most as many ingredients as its belts
-- have lanes: six for three belts, eight for four.
-- The stages that feed it make ingredients of its recipe, in any order. The one exception
-- is a stage that burns fuel and eats one made ingredient (see `fuel_lanes`). A block made apart that makes two of its
-- ingredients puts them on the two lanes of one belt: they are a group that rides one belt (`together`).
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]  the stages that feed it
---@return string[]|nil lanes  the ingredients, in the recipe's order
---@return table<string, true>|nil raw  the ingredients that no stage makes; nil for a stage fed raw items
---@return string[][]|nil together  the groups of ingredients that one stage makes, which ride one belt
local function stage_lanes(stage, suppliers)
  if #suppliers == 0 then
    return assign_lanes(stage.recipe.ingredients, stage.fuel)
  end
  local ingredients = stage.recipe.ingredients
  if stage.fuel then
    return fuel_lanes(stage, suppliers)
  end
  if #ingredients > most_belts(stage) * LANES_PER_BELT then
    return nil
  end
  local lanes, unmade = {}, {}
  for index, ingredient in ipairs(ingredients) do
    lanes[index] = ingredient.name
    unmade[ingredient.name] = true
  end
  local together = take_supplied(unmade, suppliers)
  if not together then
    return nil
  end
  return both_lanes_of_wide(lanes, suppliers), unmade, together
end

-- Whether a stage takes the product of the stage that feeds it on both lanes of one belt: it eats that product and
-- nothing else (no second ingredient, no fuel, whose lane the product would have to leave free, and no fluid: the column that takes one
-- is a column of its own, which an arc brings the product to, and an arc carries one lane), so a supplier built wide, which puts its
-- product on both lanes, can feed it. (A stage with one ingredient has one supplier at most.) A stage that
-- burns fuel takes plates on both lanes only when it is built wide too (it has a belt of its own for the fuel), which it is
-- when it asks for it and the tree allows it (`may_widen`): its supplier is not built wide for nothing otherwise.
---@param stage bpgen.StageRequest
---@param may_widen boolean  whether the tree allows `stage` itself to be built wide
---@return boolean
function belt_lanes.takes_both_lanes(stage, may_widen)
  return #stage.recipe.ingredients == 1 and not stage.fluid and (stage.fuel == nil or (stage.wide == true and may_widen))
end

-- Whether a stage is of the kind that is built wide (see `bpgen.StageRequest.wide`): it asks for it and eats one ingredient. If it burns
-- fuel it is fed raw items (its belt has a lane of each, and a second belt) or by a stage that is built wide (the plates on both lanes of the
-- belt, and a belt of its own for the fuel). If it burns none it is fed raw items: its belt has the ingredient on both lanes already, and it
-- has a second belt of it only where the tree asks for that and it gains from one (see `gains_from_second_belt`).
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@return boolean
local function is_wide_kind(stage, suppliers)
  if stage.wide ~= true or #stage.recipe.ingredients ~= 1 then
    return false
  end
  local fed_wide = #suppliers == 1 and suppliers[1].wide
  return #suppliers == 0 or (stage.fuel ~= nil and fed_wide)
end

-- Whether the sides of a machine are what a stage built wide has: the layout knows the size of the machine, and a plain
-- inserter on each side moves what it needs (the second plain inserter, for belt b, then fills the input side).
---@param stage bpgen.StageRequest
---@param per_machine bpgen.MachineRates
---@return boolean
local function has_wide_sides(stage, per_machine)
  return stage.inserters ~= nil and stage.inserters.machine_size ~= nil
    and per_machine.input_inserters == 1 and per_machine.long_inserters == 0 and per_machine.output_inserters == 1
end

-- Whether a stage may be built wide.
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@param per_machine bpgen.MachineRates
---@return boolean
local function can_be_wide(stage, suppliers, per_machine)
  return is_wide_kind(stage, suppliers) and has_wide_sides(stage, per_machine)
end

-- Whether a second belt of its ingredient gets a stage that burns no fuel past what one belt carries: it is of the kind
-- that is built wide, and its machines eat more than they make (two stone for a brick), so that two lanes of the
-- ingredient fill up before the two lanes of the winding output belt do, or, with a split output, more than half of what
-- they make, since that has four lanes. Each machine takes one inserter on each of the
-- two belts, which move together what one or two on the one belt did, so it may have had no more than two; and the two
-- belts are drawn for machines of 3 x 3 only, whose input side then keeps a free tile for the pole.
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@param per_machine bpgen.MachineRates
---@param output_belts integer  how many belts the output of the stage may leave on: 1, or 2 for a split output
---@return boolean
local function gains_from_second_belt(stage, suppliers, per_machine, output_belts)
  if stage.fuel ~= nil or not is_wide_kind(stage, suppliers) then
    return false
  end
  local limits = stage.inserters
  local input = assert(per_machine.inputs[1], "planner: a stage that can be built wide eats an ingredient")
  return limits ~= nil and limits.machine_size == FUELLESS_TWO_BELT_SIZE
    and input.per_minute * output_belts > per_machine.output + EPSILON
    and per_machine.input_inserters <= 2 and per_machine.long_inserters == 0 and per_machine.output_inserters == 1
end

-- The four lanes of the two input belts of a stage built wide, from the two of the belt it would have. A stage fed raw
-- items keeps its ingredient and its fuel on belt a (the ingredient on both lanes when it burns none), and belt b carries
-- the ingredient on both lanes. A stage fed by one built wide has the ingredient on both lanes of the belt before it, and
-- its fuel on both lanes of a belt of its own.
---@param lanes string[]  the ingredient and the fuel
---@param suppliers bpgen.StageContext[]
---@return string[]
local function wide_lanes(lanes, suppliers)
  if #suppliers == 0 then
    return {lanes[1], lanes[2], lanes[1], lanes[1]}
  end
  return {lanes[1], lanes[1], lanes[2], lanes[2]}
end

-- What one machine does when it has a second plain input inserter, for belt b.
---@param rates bpgen.MachineRates
---@return bpgen.MachineRates
function belt_lanes.with_second_inserter(rates)
  ---@type table<string, any>
  local wide = {}
  for key, value in pairs(rates) do
    wide[key] = value
  end
  wide.input_inserters = 2
  return wide --[[@as bpgen.MachineRates]]
end

-- Whether a stage is built wide, with the lanes and the machine rates that go with it (as they were worked out when it is
-- not). `may_widen` is whether the tree asks for it of this stage (see `stage_context` in stage_tree). (A stage that burns fuel and
-- cannot be built wide after one that is, whose plates then fill both lanes of its belt and leave none for the fuel, is
-- planned with the lanes of a plain stage, so it makes no more than the plain design: the rate asked is refused.) A stage that burns
-- no fuel keeps its lanes and its inserters: what it has built wide is its output belt, which winds. It takes a second belt
-- of its ingredient only when `second_belts` says the tree asks for it and it gains from one (see `gains_from_second_belt`).
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@param lanes string[]
---@param per_machine bpgen.MachineRates
---@param may_widen boolean
---@param second_belts? boolean
---@param output_belts integer  how many belts the output of the stage may leave on (see `belt_lanes.can_split`)
---@return boolean wide
---@return string[] lanes
---@return bpgen.MachineRates per_machine
function belt_lanes.widened(stage, suppliers, lanes, per_machine, may_widen, second_belts, output_belts)
  local second = may_widen and second_belts and gains_from_second_belt(stage, suppliers, per_machine, output_belts)
  if not (second or may_widen and can_be_wide(stage, suppliers, per_machine)) then
    return false, lanes, per_machine
  end
  if stage.fuel == nil and not second then
    return true, lanes, per_machine
  end
  return true, wide_lanes(lanes, suppliers), belt_lanes.with_second_inserter(per_machine)
end

-- Whether a stage could take the product of the one stage that feeds it on two belts side by side (the next column after a split
-- output, see `Builder:add_transfer`): it eats that product and nothing else, burns nothing, takes no fluid, and the layout can draw
-- the belts for its machines (`limits.split_output`).
---@param stage bpgen.StageRequest
---@return boolean
function belt_lanes.can_take_two(stage)
  local limits = stage.inserters
  return limits ~= nil and limits.split_output == true and #stage.recipe.ingredients == 1 and not stage.fluid and stage.fuel == nil
    and not stage.block
end

-- The lanes and what one machine does of a stage that takes its one ingredient from two belts: the item on all four lanes, and one
-- input inserter for each belt.
---@param lanes string[]  the item on both lanes of one belt
---@param per_machine bpgen.MachineRates
---@return string[] lanes
---@return bpgen.MachineRates per_machine
function belt_lanes.from_two(lanes, per_machine)
  return {lanes[1], lanes[1], lanes[1], lanes[1]}, belt_lanes.with_second_inserter(per_machine)
end

-- The lanes, the belts and what one machine does for a stage fed by `suppliers`, before it is built wide, or nil when it
-- does not fit (see `stage_lanes`, `throughput.is_supported`).
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@return string[]|nil lanes
---@return bpgen.Belts|nil belts
---@return bpgen.MachineRates|nil per_machine
function belt_lanes.machine_setup(stage, suppliers)
  local lanes, raw, together = stage_lanes(stage, suppliers)
  if not lanes or not throughput.is_supported(stage.recipe, stage.product) then
    return nil
  end
  local belts = belt_splits.choose_belts(stage, lanes, raw or {}, together or {})
  local per_machine = belts and inserter_flow.rates_per_machine(stage, belts)
  if not per_machine then
    return nil
  end
  return lanes, belts, per_machine
end

return belt_lanes
