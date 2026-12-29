-- scripts/planner/throughput.lua
-- What every part of the planner starts from: how many of an item a craft makes, how fast a belt lane and an inserter move items, how many
-- machines a flow of items needs, how many a lane serves, and when an output belt winds. Pure maths on plain numbers, like the rest of the planner
-- (scripts/planner.lua).

local constants = require("scripts.core.constants")

local throughput = {}

-- Decimal numbers like 3.2 cannot be stored exactly, so 18.75 / 18.749999999999996
-- can come out as 1.0000000000000002 and round up to a whole extra machine.
-- Subtracting a tiny amount before rounding up avoids that.
local EPSILON = constants.EPSILON

-- An inserter drops items on the FAR lane of a belt that runs across its line (on a
-- curve, the inside lane; on a belt in line with it, the lane on the side to the right of
-- the way it faces), so the output inserters of a machine fill only one
-- lane of a plain output belt. The layout winds the belt when a machine has
-- exactly this many output inserters, so that each fills a different lane (see
-- layout.lua); the product then travels on both lanes.
local WINDING_OUTPUT_INSERTERS = constants.WINDING_OUTPUT_INSERTERS

-- The names of the input belts of a stage, in order: a, b and c are woven, and d is the belt the rows between the machines take (see scripts/layout/weave/gap.lua).
throughput.BELT_LETTERS = {"a", "b", "c", "d"}

-- Add up how many of `item_name` one craft of the recipe makes.
---@param recipe bpgen.Recipe
---@param item_name string
---@return number
function throughput.amount_made(recipe, item_name)
  ---@type number
  local total = 0
  for _, product in ipairs(recipe.products) do
    if product.name == item_name then
      total = total + product.amount
    end
  end
  return total
end

-- How many of `name`, an item or a fluid the recipe takes, go into one of the product.
---@param recipe bpgen.Recipe
---@param product_name string
---@param name string
---@return number
function throughput.taken_per_product(recipe, product_name, name)
  ---@type number
  local taken = 0
  for _, list in ipairs({recipe.ingredients, recipe.fluids}) do
    for _, ingredient in ipairs(list) do
      taken = taken + (ingredient.name == name and ingredient.amount or 0)
    end
  end
  return taken / throughput.amount_made(recipe, product_name)
end

-- The most of the product the recipe can make a minute from what `supplies` says comes in a minute of some of what it takes: as much as the
-- shortest of them allows. No limit (`math.huge`) when it names none.
---@param recipe bpgen.Recipe
---@param product_name string
---@param supplies table<string, number>  by the name of the item or the fluid
---@return number
function throughput.most_from(recipe, product_name, supplies)
  local most = math.huge
  for name, per_minute in pairs(supplies) do
    most = math.min(most, per_minute / throughput.taken_per_product(recipe, product_name, name))
  end
  return most
end

-- How many items ONE LANE of a belt carries per minute, from the belt's speed
-- (the `belt_speed` of the belt entity prototype). The prototype docs define the
-- speed as tiles travelled per tick relative to a full belt, and a full lane holds
-- 4 items per tile, so a lane moves belt_speed * 4 items/tick * 60 ticks/second.
-- (The standard belt's speed, 0.03125, gives 7.5 items/s, which is 450 per minute.)
local ITEMS_PER_LANE_PER_TILE = 4
throughput.TICKS_PER_SECOND = 60
throughput.SECONDS_PER_MINUTE = 60

---@param belt_speed number  the belt entity prototype's `belt_speed`
---@return number
function throughput.lane_items_per_minute(belt_speed)
  return belt_speed * ITEMS_PER_LANE_PER_TILE * throughput.TICKS_PER_SECOND * throughput.SECONDS_PER_MINUTE
end

-- How many ticks a full lane takes to carry one more item past a point: its items are a quarter of a tile apart and the belt
-- carries them `belt_speed` tiles a tick. (The basic belt's 0.03125 gives 8 ticks, which is the 7.5 items a second of
-- `lane_items_per_minute`.)
---@param belt_speed number  the belt entity prototype's `belt_speed`
---@return number
function throughput.item_interval_ticks(belt_speed)
  return 1 / (ITEMS_PER_LANE_PER_TILE * belt_speed)
end

-- How many items ONE INSERTER moves per minute, from its rotation speed (the inserter prototype's
-- `get_inserter_rotation_speed()`, in turns per tick), the items its hand holds in a swing (`stack_size`: one, and more once the
-- inserter capacity bonus is researched) and the speed of the belts it takes from and drops onto:
--   items a minute = stack_size * 60 ticks * 60 seconds / (time to fully rotate + (stack_size - 1) * wait), the times in ticks.
-- One swing, which is one full turn there and back, takes 1 / rotation_speed ticks and moves a hand of items. (With a hand of one
-- the basic inserter's 0.014 gives 50.4 items, which matches its known 0.83 swings a second.) A hand of more than one item holds
-- still at the belt for each item after the first: on the way in it waits for the next item to come along the belt to it, and on
-- the way out for the item it has just dropped to be carried clear of the place of the next. Each wait is `item_interval_ticks`
-- long, so a faster belt costs an inserter less. (A lane that carries less than a full lane makes an inserter wait longer, and the
-- items of other inserters on the belt can hold it up: not counted.)
---@param rotation_speed number
---@param stack_size integer  how many items one swing moves: at least one
---@param belt_speed number  of the belts it works with
---@return number
function throughput.inserter_items_per_minute(rotation_speed, stack_size, belt_speed)
  assert(stack_size >= 1, "planner: an inserter moves at least one item in a swing")
  local rotation_ticks = 1 / rotation_speed
  local waiting_ticks = (stack_size - 1) * throughput.item_interval_ticks(belt_speed)
  return stack_size * throughput.TICKS_PER_SECOND * throughput.SECONDS_PER_MINUTE / (rotation_ticks + waiting_ticks)
end

-- Whether every product of the recipe but the one named is a fluid.
---@param recipe bpgen.Recipe
---@param product_name string
---@return boolean
local function only_fluids_besides(recipe, product_name)
  for _, product in ipairs(recipe.products) do
    if product.name ~= product_name and product.type ~= "fluid" then
      return false
    end
  end
  return true
end

-- Whether this planner can handle the recipe: it must make the product (and
-- only the product, or the machine's output would clog with the rest, but for a fluid beside a product that is an item: the fluid leaves by a
-- pipe, as that of the recipe that empties a barrel does, which makes the barrel on the belt), and take time to craft.
---@param recipe bpgen.Recipe
---@param product_name string
---@return boolean
function throughput.is_supported(recipe, product_name)
  if throughput.amount_made(recipe, product_name) <= 0 or recipe.energy <= 0 then
    return false
  end
  local made, product_type = 0, nil
  for _, product in ipairs(recipe.products) do
    if product.name == product_name then
      made, product_type = made + 1, product.type
    end
  end
  return made == 1 and (#recipe.products == 1 or product_type ~= "fluid" and only_fluids_besides(recipe, product_name))
end

-- How many inserters it takes to move `items_per_machine` a minute when one moves
-- `inserter_items_per_minute`: at least one.
---@param items_per_machine number
---@param inserter_items_per_minute number
---@return integer
function throughput.inserters_needed(items_per_machine, inserter_items_per_minute)
  return math.max(1, math.ceil(items_per_machine / inserter_items_per_minute - EPSILON))
end

-- The request as it is planned for `rate` a minute of its product: a copy marked `one_lane` when one lane of the belt carries that rate, so
-- that no output belt winds to carry more, and the request itself otherwise. A most that a blueprint makes is worked out without the mark.
---@generic T: table
---@param request T  with the `lane_items_per_minute` of a lane
---@param rate number
---@return T
function throughput.for_rate(request, rate)
  if rate > request.lane_items_per_minute + EPSILON then
    return request
  end
  local marked = {}
  for key, value in pairs(request) do
    marked[key] = value
  end
  marked.one_lane = true
  return marked
end

-- How the output belt of machines winds for `inserters` output inserters each (see scripts/layout/output_side.lua): "double" for two, which fill a
-- lane each, "paired" for one when `one_inserter_pairs` (the machines go in twos and fill the lanes in turn), and nil for a plain belt with
-- the product on one lane. The assembling machines pair with a fast or a bulk inserter, the plants that make an item with a plain one.
---@param inserters integer
---@param one_inserter_pairs boolean|nil
---@return "double"|"paired"|nil
function throughput.winding_kind(inserters, one_inserter_pairs)
  if inserters == WINDING_OUTPUT_INSERTERS then
    return "double"
  end
  if inserters == 1 and one_inserter_pairs then
    return "paired"
  end
  return nil
end

-- How many machines' worth of product an output belt takes at the most, when one lane takes `one_lane` of them (a fraction): one lane's
-- worth on a plain belt, where the product is on one lane, two lanes' worth on a winding belt, and four on the two belts of a split
-- output ("split", see scripts/layout/split_belts.lua, and "transfer" when the next column takes the two belts). With two output inserters per machine
-- the winding belt gives each inserter a lane: an inserter that finds its lane full waits, and the machine's other inserter, on the other
-- lane, takes the rest (owner, 2026-11-13; the game has not shown it), so the belt takes two lanes' worth, whichever of the lanes fills
-- first. (A machine whose outer lane is full is then held to what its one other inserter moves, so near the most the belt carries the
-- machines may make a little less than their full speed: not counted.) With the paired winding belt every machine has one inserter, which
-- fills one lane, so the belt takes two lanes' worth when each lane has as many machines as fill it (see `belt_carried`).
---@param one_lane number
---@param winding "double"|"paired"|"split"|"transfer"|nil
---@return number
function throughput.belt_machines_worth(one_lane, winding)
  if winding == "split" or winding == "transfer" then
    return 4 * one_lane
  end
  if winding then
    return 2 * one_lane
  end
  return one_lane
end

-- What two lanes take from machines that fill them in turn: a lane gets half of them and, for an odd number, one lane one more; a lane
-- takes no more than it carries, whatever room the other has. (A machine whose lane is full waits.)
---@param machines number
---@param one_lane number
---@return number
local function taken_in_turns(machines, one_lane)
  return math.min(math.ceil(machines / 2), one_lane) + math.min(math.floor(machines / 2), one_lane)
end

-- The machines on each of the two belts of a split output: the pairs of machines go to the belts in turn, from the top, and an odd last
-- machine is a pair of one.
---@param machines integer
---@return integer first
---@return integer second
function throughput.split_machines(machines)
  local pair_count = math.ceil(machines / 2)
  local first = 2 * math.ceil(pair_count / 2)
  if machines % 2 == 1 and pair_count % 2 == 1 then
    first = first - 1 -- the pair of one is on the first belt
  end
  return first, machines - first
end

-- How many machines' worth of product the output belt takes from `machines` machines (see `belt_machines_worth` for the most it takes).
-- On the paired winding belt the machines fill the two lanes in turn, and on the belts of a split output each belt takes its pairs' the
-- same way, a machine of a pair on each lane (see `taken_in_turns`). The next column takes as much from each of the two belts it is
-- given ("transfer"), so the belts carry twice what the one with less carries.
---@param machines number  `math.huge` for as many as the belts take
---@param one_lane number
---@param winding "double"|"paired"|"split"|"transfer"|nil
---@return number
function throughput.belt_carried(machines, one_lane, winding)
  if winding == "paired" then
    return taken_in_turns(machines, one_lane)
  end
  if (winding == "split" or winding == "transfer") and machines < math.huge then
    local first, second = throughput.split_machines(machines --[[@as integer]]) -- `machines` is a whole count here: the infinite one is left out above
    local from_first, from_second = taken_in_turns(first, one_lane), taken_in_turns(second, one_lane)
    return winding == "split" and from_first + from_second or 2 * math.min(from_first, from_second)
  end
  return math.min(machines, throughput.belt_machines_worth(one_lane, winding))
end

-- The most machines the output belt takes product from, as a fraction on a belt that takes all of what each makes (see
-- `belt_machines_worth`); on the paired winding belt, on each lane as many whole machines as fill it (owner, 2026-11-29).
---@param one_lane number
---@param winding "double"|"paired"|nil
---@return number
function throughput.belt_most_machines(one_lane, winding)
  if winding == "paired" then
    return 2 * math.ceil(one_lane - EPSILON)
  end
  return throughput.belt_machines_worth(one_lane, winding)
end

-- How many whole machines it takes to do `machines_worth` of work: a fraction of a
-- machine still needs a whole one, and a stage always has at least one.
---@param machines_worth number
---@return integer
function throughput.whole_machines(machines_worth)
  return math.max(1, math.ceil(machines_worth - EPSILON))
end

-- The fewest machines whose output belt takes `load` machines' worth of work, no more than the belt carries: as many as the work takes,
-- and one more when the paired winding belt cannot take it from them, since the lane with the odd one has more than it carries. The two
-- belts of a split output may take up to three more, to the next number that four lanes share evenly, and up to four when the next
-- column takes them, which needs half from each.
---@param load number
---@param one_lane number
---@param winding "double"|"paired"|"split"|"transfer"|nil
---@return integer
function throughput.machines_for(load, one_lane, winding)
  local machines = throughput.whole_machines(load)
  local spare = ({split = 3, transfer = 4})[winding] or 1
  while spare > 0 and throughput.belt_carried(machines, one_lane, winding) < load - EPSILON do
    machines, spare = machines + 1, spare - 1
  end
  return machines
end

-- How many ticks ONE INSERTER takes to bring the items of one craft, `amounts` of each of several items (the items of a belt that two
-- items share): it moves them in turn, each in swings of a hand of `stack_size` (the last swing of an item with what is left), each swing
-- taking what `planner.inserter_items_per_minute` says for a hand of its size: a turn there and back and a wait for each item after the
-- first.
---@param rotation_speed number
---@param stack_size integer
---@param belt_speed number
---@param amounts number[]
---@return number
function throughput.inserter_ticks_for(rotation_speed, stack_size, belt_speed, amounts)
  local rotation_ticks, interval = 1 / rotation_speed, throughput.item_interval_ticks(belt_speed)
  ---@type number
  local ticks = 0
  for _, amount in ipairs(amounts) do
    local full = math.floor(amount / stack_size + EPSILON)
    local rest = amount - full * stack_size
    ticks = ticks + full * (rotation_ticks + (stack_size - 1) * interval)
    if rest > EPSILON then
      ticks = ticks + rotation_ticks + (rest - 1) * interval
    end
  end
  return ticks
end

return throughput
