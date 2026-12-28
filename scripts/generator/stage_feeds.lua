-- scripts/generator/stage_feeds.lua
-- What a planned step takes from the belts that come in, and the belts a step built wide has besides its output belt: the raw items and the fuel it
-- eats a minute, by the belt each rides. Pure, like scripts/generator/accounting.lua, whose `demand` of each step it reads. Part of the generator
-- (scripts/generator.lua).

local stage_feeds = {}

-- What a step takes from the belts that come in, for the design that brings in one belt of each
-- material: its raw ingredients, then the fuel. A step with made ingredients takes either one raw
-- item and no fuel (the feed of its raw column), or only fuel (`fuel_problem` in stage_checks allows nothing else). A fluid does not
-- come in on a belt: the pipes bring it.
---@param planned bpgen.PlannedStage  with its `demand`
---@return bpgen.Feed
function stage_feeds.feed_of(planned)
  local items = {}
  for _, entry in ipairs(assert(planned.demand, "stage feeds: a planned step has what it takes")) do
    if not entry.is_fluid then
      items[#items + 1] = {name = entry.name, amount = entry.amount}
    end
  end
  return {items = items}
end

-- Whether a step takes from two input belts: the planner then gives the four lanes of both.
---@param planned bpgen.PlannedStage
---@return boolean
local function takes_two_belts(planned)
  return planned.plan.wide and #planned.plan.lanes == 4
end

-- How much of what a step takes of an item comes on the first of its two input belts. The fuel comes on it alone. Of
-- the ingredient of a step that burns fuel it takes what one lane carries, since the fuel has the other. A step that
-- burns none has the ingredient on both lanes of both belts and an inserter of each machine on each, so each brings half.
---@param planned bpgen.PlannedStage
---@param entry bpgen.Demand
---@param lane number  what one lane of a belt carries a minute
---@return number
local function on_first_belt(planned, entry, lane)
  if entry.is_fuel then
    return entry.amount
  end
  if planned.stage.fuel == nil then
    return entry.amount / 2
  end
  return math.min(entry.amount, lane)
end

-- What a step takes from its two input belts: what `on_first_belt` says on the first, and the rest of its ingredient on
-- the second.
---@param planned bpgen.PlannedStage  with its `demand`
---@param lane number  what one lane of a belt carries a minute
---@return bpgen.Feed first
---@return bpgen.Feed second
local function wide_feeds(planned, lane)
  local first, second = {}, {}
  for _, entry in ipairs(assert(planned.demand, "stage feeds: a planned step has what it takes")) do
    local on_first = on_first_belt(planned, entry, lane)
    first[#first + 1] = {name = entry.name, amount = on_first}
    if not entry.is_fuel then
      second[#second + 1] = {name = entry.name, amount = entry.amount - on_first}
    end
  end
  return {items = first}, {items = second}
end

-- What a step takes from the belts that come in, by where it rides: a step that eats only raw items takes it on the
-- belt of raw items that ends in it (the first result; for a step built wide, on two belts: the second result is what
-- the second one carries), a step that eats what another step makes and burns fuel takes the fuel on the free lane of
-- the belt between them (the third).
---@param planned bpgen.PlannedStage  with its `demand`
---@param lane number  what one lane of a belt carries a minute
---@return bpgen.Feed|nil feed
---@return bpgen.Feed|nil second_feed
---@return bpgen.Feed|nil fuel_feed
function stage_feeds.feeds_of(planned, lane)
  if #planned.suppliers > 0 then
    return nil, nil, planned.stage.fuel and stage_feeds.feed_of(planned) or nil
  end
  if takes_two_belts(planned) then
    local feed, second_feed = wide_feeds(planned, lane)
    return feed, second_feed, nil
  end
  return stage_feeds.feed_of(planned), nil, nil
end

-- The belts that a step built wide has besides its output belt: a second input belt, or, for a step fed by another one (steel plate from iron
-- plate), a belt of fuel of its own instead. A step that burns no fuel (the electric furnace) and gets enough from one belt has neither.
---@param planned bpgen.PlannedStage
---@return boolean second_input_belt
---@return boolean fuel_belt
function stage_feeds.belts_of_wide(planned)
  if not takes_two_belts(planned) then
    return false, false
  end
  local fuel_belt = #planned.suppliers > 0
  return not fuel_belt, fuel_belt
end

return stage_feeds
