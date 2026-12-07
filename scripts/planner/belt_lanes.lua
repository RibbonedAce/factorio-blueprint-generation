-- scripts/planner/belt_lanes.lua
-- Which belt and which lane each ingredient of a stage rides, whether its output belt winds, how many machines its belts serve and the stages built
-- wide (with a second input belt, or with output inserters on both lanes). Part of the planner (scripts/planner.lua).

local constants = require("scripts.constants")
local throughput = require("scripts.planner.throughput")
local inserter_flow = require("scripts.planner.inserter_flow")

local belt_lanes = {}

local EPSILON = constants.EPSILON

local WINDING_MACHINE_SIZE = constants.WINDING_MACHINE_SIZE
local FUELLESS_TWO_BELT_SIZE = 3 -- of a machine that burns no fuel and takes from two input belts (see `gains_from_second_belt`)

-- The input belt of a stage has two lanes, so a stage fed raw items takes at most this
-- many items from it: its ingredients and its fuel. A stage fed by other stages has up to
-- three belts, woven (see `bpgen.Belts` and scripts/weave.lua), so it takes at most three
-- times as many ingredients, one on each lane.
local LANES_PER_BELT = constants.LANES_PER_BELT
local MOST_BELTS = 3

-- The input belt of a stage that carries `item`, by letter (see `bpgen.Belts`): the belt that the product of the step that
-- makes it rides. Every ingredient of the stage is on one.
---@param belts bpgen.Belts
---@param item string  an ingredient of the stage
---@return "a"|"b"|"c"
function belt_lanes.belt_of(belts, item)
  for _, letter in ipairs(throughput.BELT_LETTERS) do
    for _, name in ipairs(belts[letter] or {}) do
      if name == item then
        return letter
      end
    end
  end
  error("planner: " .. item .. " is on none of the input belts of the stage")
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
-- scripts/weave.lua), so it does not count.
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
-- with one output inserter, fill a lane each, and nil when it is a plain belt with the product on one lane. The belt of a
-- stage built wide is paired, for any machine and whatever it feeds, and so is that of a stage whose product the stage that eats it takes
-- on both lanes (`paired`, see scripts/planner/double_lanes.lua). Otherwise only the root stage's belt winds, and only
-- on a 3x3 machine whose sides are not full: a full side takes a row of poles between the
-- machines (a machine fits a pole when an inserter does not take every tile beside it), and a winding belt has no room for
-- that. `limits.machine_size` is nil when the caller does not say, which leaves out the size and the rows of poles, and
-- the paired belt.
---@param stage bpgen.StageContext
---@return "double"|"paired"|nil
local function output_winding(stage)
  if stage.wide or stage.paired then
    return "paired"
  end
  local limits, rates = stage.request.inserters, stage.per_machine
  if stage.winds and limits and room_for_winding(limits, rates) then
    return winding_asked_for(limits, rates)
  end
  return nil
end

-- How many machines' worth of the stage's product one lane of its output belt takes.
---@param stage bpgen.StageContext
---@return number
local function one_lane_worth(stage)
  return stage.lane_items_per_minute / stage.per_machine.output
end

-- How many machines' worth of product the output belt can take (see `throughput.belt_machines_worth`): only the last stage's belt winds, and a
-- stage built wide has the paired winding belt.
---@param stage bpgen.StageContext
---@return number
local function output_machines_worth(stage)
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

-- The fewest machines of the stage whose output belt takes `load` machines' worth of work, no more than it carries (see
-- `throughput.machines_for`).
---@param stage bpgen.StageContext
---@param load number
---@return integer
function belt_lanes.machines_for(stage, load)
  return throughput.machines_for(load, one_lane_worth(stage), output_winding(stage))
end

-- How many machines' worth of work `machines` machines of the stage do: as much as they can, but no more than the belts carry, which
-- depends on how many machines there are for the paired winding belt (see `throughput.belt_carried`).
---@param stage bpgen.StageContext
---@param machines number
---@return number
function belt_lanes.working(stage, machines)
  return math.min(stage.machines_worth, throughput.belt_carried(machines, one_lane_worth(stage), output_winding(stage)))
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

-- The most belts a stage takes from: three, unless the limits say fewer (the pole of the blueprint does not reach the
-- inserters of three woven belts, or the belts are not woven and a long-handed inserter reaches one belt over belt a).
---@param stage bpgen.StageRequest
---@return integer
local function most_belts(stage)
  return stage.inserters and stage.inserters.most_belts or MOST_BELTS
end

-- The items on the lanes of the belts that feed a stage, or nil when they do not
-- fit. A stage fed raw items shares the two lanes of its belt among them and its fuel
-- (see `assign_lanes`). Every other stage eats the products of the stages that feed it,
-- each on the one lane its product travels on, and at most one raw item, which has no
-- stage (nothing could put a fuel on those belts), so it has at most as many ingredients as its belts
-- have lanes: six for three belts.
-- The stages that feed it make ingredients of its recipe, in any order. The one exception
-- is a stage that burns fuel and eats one made ingredient (see `fuel_lanes`).
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]  the stages that feed it
---@return string[]|nil lanes  the ingredients, in the recipe's order
---@return table<string, true>|nil raw  the ingredients that no stage makes; nil for a stage fed raw items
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
  for _, supplier in ipairs(suppliers) do
    if not unmade[supplier.request.product] then
      return nil
    end
    unmade[supplier.request.product] = nil
  end
  return both_lanes_of_wide(lanes, suppliers), unmade
end

-- The ways to put `count` ingredients on two belts, as the letter of the belt of each ingredient: those whose bit is set in
-- the number, from 1 up, go on belt b.
---@param count integer
---@return string[][]
local function two_belt_splits(count)
  local splits = {}
  for mask = 1, 2 ^ count - 1 do
    local letters = {}
    for index = 1, count do
      letters[index] = math.floor(mask / 2 ^ (index - 1)) % 2 == 1 and "b" or "a"
    end
    splits[#splits + 1] = letters
  end
  return splits
end

-- The belt of each of `count` ingredients that the digits of `number` in base three say (belt a is 0, b 1 and c 2, the first
-- ingredient being the lowest digit), and the place of the first ingredient on each belt.
---@param number integer
---@param count integer
---@return string[] letters
---@return table<string, integer> first
local function letters_of_number(number, count)
  local letters, first = {}, {}
  for index = 1, count do
    local letter = throughput.BELT_LETTERS[math.floor(number / 3 ^ (index - 1)) % 3 + 1]
    letters[index] = letter
    first[letter] = first[letter] or index
  end
  return letters, first
end

-- The ways to put `count` ingredients on three belts, all of them used. A split with belt c before belt b is another with the
-- two letters swapped, and is left out.
---@param count integer
---@return string[][]
local function three_belt_splits(count)
  local splits = {}
  for number = 0, 3 ^ count - 1 do
    local letters, first = letters_of_number(number, count)
    if first.a and first.b and first.c and first.b < first.c then
      splits[#splits + 1] = letters
    end
  end
  return splits
end

-- The ways to put `count` ingredients on belts, as the letter of the belt of each ingredient, for up to `belts` belts: first
-- those that use two belts, then those that use three.
---@param count integer
---@param belts integer  the most belts
---@return string[][]
local function splits_of(count, belts)
  local splits = two_belt_splits(count)
  if belts >= 3 then
    for _, letters in ipairs(three_belt_splits(count)) do
      splits[#splits + 1] = letters
    end
  end
  return splits
end

-- Whether no belt has more ingredients than it has lanes.
---@param belts bpgen.Belts
---@return boolean
local function fits_lanes(belts)
  for _, letter in ipairs(throughput.BELT_LETTERS) do
    if belts[letter] and #belts[letter] > LANES_PER_BELT then
      return false
    end
  end
  return true
end

-- The ingredients on the belts for one way of splitting them (see `splits_of`). Nil when a belt would have more than two, or
-- a raw ingredient would go on belt b or c (a belt of raw items fills both lanes, so it can only be side-loaded onto belt a).
-- Also gives how late in the recipe the ingredients of belt b and of belt c are, as the sums of their places.
---@param lanes string[]
---@param letters string[]  the belt of each ingredient
---@param raw table<string, true>
---@return bpgen.Belts|nil
---@return {b: integer, c: integer}|nil later
local function split_ingredients(lanes, letters, raw)
  local belts, later = {a = {}, b = {}}, {b = 0, c = 0}
  for index, name in ipairs(lanes) do
    local letter = letters[index]
    if letter ~= "a" and raw[name] then
      return nil
    end
    belts[letter] = belts[letter] or {}
    belts[letter][#belts[letter] + 1] = name
    later[letter] = (later[letter] or 0) + index
  end
  if not fits_lanes(belts) then
    return nil
  end
  return belts, later
end

-- How much of its full speed a machine can use for this split, or nil when its slots
-- cannot serve all the belts. Without an inserter limit every split is as good.
---@param inputs bpgen.PlanInput[]
---@param belts bpgen.Belts
---@param limits bpgen.InserterLimits|nil
---@return number|nil
local function split_fraction(inputs, belts, limits)
  if not limits then
    return 1
  end
  local flows = inserter_flow.flows_of(inputs, belts)
  local counts = inserter_flow.allotted_counts(flows, limits)
  return counts and inserter_flow.input_fraction(flows, counts, limits)
end

-- What decides between two splits that run the machine equally fast, in order, the smaller number winning: how many
-- ingredients are on belt c (none when there are two belts, so fewer belts win) and on belt b, and how early in the recipe
-- the ingredients of belt c and then of belt b are (so the ingredients go on the belts in the recipe's order where nothing
-- else decides).
---@param split {belts: bpgen.Belts, later: {b: integer, c: integer}}
---@return integer[]
local function tie_breaks(split)
  return {#(split.belts.c or {}), #split.belts.b, -split.later.c, -split.later.b}
end

-- Whether a split beats the best so far: it runs the machine faster, or equally fast with a smaller number in the first
-- place that `tie_breaks` differs.
---@param candidate {fraction: number, belts: bpgen.Belts, later: {b: integer, c: integer}}
---@param best {fraction: number, belts: bpgen.Belts, later: {b: integer, c: integer}}|nil
---@return boolean
local function is_better(candidate, best)
  if not best then
    return true
  end
  if math.abs(candidate.fraction - best.fraction) > EPSILON then
    return candidate.fraction > best.fraction
  end
  local here, there = tie_breaks(candidate), tie_breaks(best)
  for index = 1, #here do
    if here[index] ~= there[index] then
      return here[index] < there[index]
    end
  end
  return false
end

-- Which ingredients ride which belt. A stage with up to two ingredients keeps them all on
-- belt a. With more, the split that lets a machine run fastest (see
-- `is_better`): it depends only on what one machine eats, not on the rate. Nil when no
-- split fits.
---@param stage bpgen.StageRequest
---@param lanes string[]
---@param raw table<string, true>
---@return bpgen.Belts|nil
local function choose_belts(stage, lanes, raw)
  if #lanes <= LANES_PER_BELT then
    return {a = lanes, b = {}}
  end
  local inputs = inserter_flow.full_speed(stage)
  local best
  for _, letters in ipairs(splits_of(#lanes, most_belts(stage))) do
    local belts, later = split_ingredients(lanes, letters, raw)
    local fraction = belts and split_fraction(inputs, belts, stage.inserters)
    if belts and fraction then
      local candidate = {fraction = fraction, belts = belts, later = later}
      if is_better(candidate, best) then
        best = candidate
      end
    end
  end
  return best and best.belts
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
-- ingredient fill up before the two lanes of the winding output belt do. Each machine takes one inserter on each of the
-- two belts, which move together what one or two on the one belt did, so it may have had no more than two; and the two
-- belts are drawn for machines of 3 x 3 only, whose input side then keeps a free tile for the pole.
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@param per_machine bpgen.MachineRates
---@return boolean
local function gains_from_second_belt(stage, suppliers, per_machine)
  if stage.fuel ~= nil or not is_wide_kind(stage, suppliers) then
    return false
  end
  local limits = stage.inserters
  return limits ~= nil and limits.machine_size == FUELLESS_TWO_BELT_SIZE
    and per_machine.inputs[1].per_minute > per_machine.output + EPSILON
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
local function with_second_inserter(rates)
  local wide = {}
  for key, value in pairs(rates) do
    wide[key] = value
  end
  wide.input_inserters = 2
  return wide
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
---@return boolean wide
---@return string[] lanes
---@return bpgen.MachineRates per_machine
function belt_lanes.widened(stage, suppliers, lanes, per_machine, may_widen, second_belts)
  local second = may_widen and second_belts and gains_from_second_belt(stage, suppliers, per_machine)
  if not (second or may_widen and can_be_wide(stage, suppliers, per_machine)) then
    return false, lanes, per_machine
  end
  if stage.fuel == nil and not second then
    return true, lanes, per_machine
  end
  return true, wide_lanes(lanes, suppliers), with_second_inserter(per_machine)
end

-- The lanes, the belts and what one machine does for a stage fed by `suppliers`, before it is built wide, or nil when it
-- does not fit (see `stage_lanes`, `throughput.is_supported`).
---@param stage bpgen.StageRequest
---@param suppliers bpgen.StageContext[]
---@return string[]|nil lanes
---@return bpgen.Belts|nil belts
---@return bpgen.MachineRates|nil per_machine
function belt_lanes.machine_setup(stage, suppliers)
  local lanes, raw = stage_lanes(stage, suppliers)
  if not lanes or not throughput.is_supported(stage.recipe, stage.product) then
    return nil
  end
  local belts = choose_belts(stage, lanes, raw or {})
  local per_machine = belts and inserter_flow.rates_per_machine(stage, belts)
  if not per_machine then
    return nil
  end
  return lanes, belts, per_machine
end

return belt_lanes
