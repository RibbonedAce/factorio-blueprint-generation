-- scripts/layout/inputs/band_flows.lua
-- What each belt of the top band (scripts/layout/inputs/inputs.lua) carries on its busiest lane, from the plan of scripts/layout/inputs/feeds.lua, so that each belt can be given the
-- slowest tier that carries it (see .agents/belt-tiers-plan.md, phase 2). Pure, like scripts/layout/inputs/feeds.lua: it works with names and numbers.
--
-- A belt the player brings in, and a feeder, carry one item on both lanes: half of what the belt carries is on each lane. A trunk with two items has one on
-- each lane. A leaf's belt takes the same: the two items of a furnace, ore and fuel, one on each lane, or one item on both. After a splitter a belt carries
-- what the leaves beyond it take, not half of what came in: a leaf's belt takes only what its leaf eats.

local constants = require("scripts.core.constants")

local band_flows = {}

-- What the busiest lane of a belt that carries `total` items a minute of one item on both lanes carries.
---@param total number
---@return number
function band_flows.on_both_lanes(total)
  return total / constants.LANES_PER_BELT
end

-- What the busiest lane of a belt that takes these items carries: a belt with two items has one on each lane, so the larger of the two; with one item
-- it is on both lanes, so half of it.
---@param items {name: string, amount: number}[]
---@return number
function band_flows.of_items(items)
  if #items >= 2 then
    ---@type number
    local most = 0
    for _, item in ipairs(items) do
      most = math.max(most, item.amount)
    end
    return most
  end
  return band_flows.on_both_lanes(assert(items[1], "band flows: a belt that carries one item has one").amount)
end

-- What a leaf's belt carries on its busiest lane.
---@param leaf bpgen.FeedLeaf
---@return number
function band_flows.leaf(leaf)
  return band_flows.of_items(leaf.feed.items)
end

-- What a feeder carries on its busiest lane: its item on both lanes.
---@param feeder bpgen.Feeder
---@return number
function band_flows.feeder(feeder)
  return band_flows.on_both_lanes(feeder.flow)
end

-- What the segments of a bus carry on their busiest lane, from the top: the whole of what its feeders take before the first splitter, and after each
-- splitter what the feeders that are left take (the splitter above a feeder sends it out). The feeders go in the order of their rows.
---@param bus bpgen.PureBelt
---@return number[]  one for each feeder: the segment before the splitter above it, and the last, the end of the bus
function band_flows.bus(bus)
  local feeders = {}
  for index, feeder in ipairs(bus.feeders) do
    feeders[index] = feeder
  end
  table.sort(feeders, function(first, second) return first.row < second.row end)
  local flows, left = {}, 0
  for index = #feeders, 1, -1 do
    left = left + feeders[index].flow
    flows[index] = band_flows.on_both_lanes(left)
  end
  return flows
end

-- What the segments of a trunk carry on their busiest lane, one for each leaf from the west: the segment up to the splitter before it, which carries
-- what that leaf and the leaves after it take (the last segment carries the last leaf's own).
---@param trunk bpgen.Trunk
---@return number[]
function band_flows.trunk(trunk)
  local flows, left = {}, {}
  for index = #trunk.leaves, 1, -1 do
    for _, item in ipairs(trunk.leaves[index].feed.items) do
      left[item.name] = (left[item.name] or 0) + item.amount
    end
    local items = {}
    for _, name in ipairs(trunk.items) do
      items[#items + 1] = {name = name, amount = left[name] or 0}
    end
    flows[index] = band_flows.of_items(items)
  end
  return flows
end

return band_flows
