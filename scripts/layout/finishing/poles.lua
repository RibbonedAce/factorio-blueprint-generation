-- scripts/layout/finishing/poles.lua
-- Wires the poles of a blueprint's columns into one network. Pure, like scripts/layout.lua.
--
-- Each column is already wired inside. The nearest column is joined to the poles joined so far, by the
-- nearest pair of poles. The layout does not read the reach of a pole from the game: the specs check that
-- these wires are short enough for the shapes the generator makes.
--
-- The input design that brings in one belt of each material (.agents/inputs-plan.md) hangs the chains lower
-- than a short final column, which can leave the nearest pair further apart than a wire reaches. Given a
-- `bridge`, the module then puts poles on free tiles between them, each as far toward the other end as a
-- wire reaches. Where something wide stands between the nearest pair, so that no free tile leads on, the next
-- nearest pair that has such tiles is wired instead (a tall block of refineries has free tiles above it).

local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")

local poles = {}

-- How much less than the game allows two poles of a bridge are put apart: a little under the 7.5 tiles of a small pole
-- (and the 9 of a medium one).
local WIRE_MARGIN = 0.5

-- Two poles and how far apart they are.
---@class bpgen.PolePair
---@field from bpgen.Entity
---@field to bpgen.Entity
---@field distance number

-- Appends the items of `more` to `list`, and gives back `list`.
---@generic T
---@param list T[]
---@param more T[]
---@return T[]
local function append(list, more)
  for _, item in ipairs(more) do
    list[#list + 1] = item
  end
  return list
end

---@param first bpgen.Position
---@param second bpgen.Position
---@return number
local function distance(first, second)
  local dx, dy = first.x - second.x, first.y - second.y
  return math.sqrt(dx * dx + dy * dy)
end

-- The closest pair of a pole of `joined` from the place `from` on and a pole of `group`, or `best`, the closest pair that the poles of `joined` before
-- that place gave, when none of them is closer (a pair is kept over an equally near one that comes after it). Looking at the poles in the order they
-- were joined in, and at those of `group` in its order, this is the pair that looking at all of `joined` at once gives.
---@param joined bpgen.Entity[]
---@param from integer  the place in `joined` of the first pole to look at
---@param group bpgen.Entity[]
---@param best bpgen.PolePair|nil
---@return bpgen.PolePair|nil
local function closest_pair_from(joined, from, group, best)
  for place = from, #joined do
    local pole = joined[place]
    for _, other in ipairs(group) do
      local apart = distance(pole.position, other.position)
      if not best or apart < best.distance then
        best = {from = pole, to = other, distance = apart}
      end
    end
  end
  return best
end

-- Gives each group of `waiting` the closest pair it has to the poles of `joined` from the place `from` on, when that is closer than the pair it has.
---@param joined bpgen.Entity[]
---@param from integer
---@param waiting bpgen.Entity[][]
---@param bests table<integer, bpgen.PolePair>  by the place of the group in `waiting`
local function update_closest(joined, from, waiting, bests)
  for index, group in ipairs(waiting) do
    bests[index] = closest_pair_from(joined, from, group, bests[index])
  end
end

-- The group among `waiting` that is closest to the poles in `joined`, with the pair of poles that are closest (the first of the groups that
-- are equally near), from the closest pair of each (see `update_closest`), or nil when there is no group.
---@param bests table<integer, bpgen.PolePair>
---@return bpgen.PolePair|nil
---@return integer|nil index  of the group in `waiting`
local function closest_group(bests)
  local best, best_index
  for index, pair in ipairs(bests) do
    if not best or pair.distance < best.distance then
      best, best_index = pair, index
    end
  end
  return best, best_index
end

-- How far apart two poles of a bridge may be and still be wired.
---@param bridge bpgen.PoleBridge
---@return number
local function bridge_reach(bridge)
  return bridge.wire_distance - WIRE_MARGIN
end

-- The free tile within wire reach of `from` that is closest to `to`, as a position, or nil when there is none.
---@param taken table<number, true>
---@param reach number  how far a wire runs
---@param from bpgen.Position
---@param to bpgen.Position
---@return bpgen.Position|nil
local function free_tile_toward(taken, reach, from, to)
  local best, best_apart
  local span, origin = math.floor(reach), grid.top_left_tile(from)
  for dx = -span, span do
    for dy = -span, span do
      local x, y = origin.x + dx, origin.y + dy
      local centre = grid.position(x, y)
      if not taken[grid.key(x, y)] and distance(centre, from) <= reach then
        local apart = distance(centre, to)
        if not best or apart < best_apart then
          best, best_apart = centre, apart
        end
      end
    end
  end
  return best
end

-- Where the poles go that carry a wire from the first pole of the pair to the second: each on the free tile within reach of the one
-- before it that is closest to the second. None when the two are within reach, or when there is no bridge to put poles in. Nil when
-- the way ends where no free tile within reach is nearer to the second pole. Nothing is placed yet.
---@param pair bpgen.PolePair
---@param bridge bpgen.PoleBridge|nil
---@return bpgen.Position[]|nil
local function places_between(pair, bridge)
  local places, previous, target = {}, pair.from.position, pair.to.position
  while bridge and distance(previous, target) > bridge_reach(bridge) do
    local centre = free_tile_toward(bridge.taken, bridge_reach(bridge), previous, target)
    if not centre or distance(centre, target) >= distance(previous, target) then
      return nil
    end
    places[#places + 1] = centre
    previous = centre
  end
  return places
end

-- Every pair of a pole of `joined` and a pole of a group of `waiting`, the nearest first. Pairs equally far apart stay in the order
-- `closest_group` looks at them, so the first of this list is the pair it gives.
---@param joined bpgen.Entity[]
---@param waiting bpgen.Entity[][]
---@return {pair: bpgen.PolePair, index: integer, order: integer}[]
local function pairs_by_distance(joined, waiting)
  local list = {}
  for index, group in ipairs(waiting) do
    for _, pole in ipairs(joined) do
      for _, other in ipairs(group) do
        local pair = {from = pole, to = other, distance = distance(pole.position, other.position)}
        list[#list + 1] = {pair = pair, index = index, order = #list + 1}
      end
    end
  end
  table.sort(list, function(first, second)
    if first.pair.distance ~= second.pair.distance then
      return first.pair.distance < second.pair.distance
    end
    return first.order < second.order
  end)
  return list
end

-- The pair of poles to wire next, the group of `waiting` it reaches and where the poles between the two go: the nearest pair, or when
-- there is no room between those two, the nearest pair that has room. (The nearest two poles of tall blocks are in their middle, with
-- machines and pipes between them, while the tiles above the blocks are free.)
---@param joined bpgen.Entity[]
---@param waiting bpgen.Entity[][]  at least one, each with a pole
---@param bests table<integer, bpgen.PolePair>  the closest pair of each group of `waiting` to the poles joined (see `update_closest`)
---@param bridge bpgen.PoleBridge|nil
---@return bpgen.PolePair
---@return integer index
---@return bpgen.Position[] places
local function next_link(joined, waiting, bests, bridge)
  local nearest, nearest_index = closest_group(bests)
  ---@cast nearest bpgen.PolePair -- every group of `waiting` has a pole, and so does `joined`
  ---@cast nearest_index integer
  local places = places_between(nearest, bridge)
  if places then
    return nearest, nearest_index, places
  end
  for _, candidate in ipairs(pairs_by_distance(joined, waiting)) do
    places = places_between(candidate.pair, bridge)
    if places then
      return candidate.pair, candidate.index, places
    end
  end
  error("poles: no room for a pole between two poles", 0) -- 0: the message alone, with no file and line before it
end

-- Wires the two poles of the pair, through a new pole at each of the places.
---@param pair bpgen.PolePair
---@param places bpgen.Position[]  none without a bridge
---@param bridge bpgen.PoleBridge|nil
local function connect(pair, places, bridge)
  local previous = pair.from
  for _, centre in ipairs(places) do
    ---@cast bridge bpgen.PoleBridge -- there are places only with a bridge
    local tile = grid.top_left_tile(centre)
    bridge.taken[grid.key(tile.x, tile.y)] = true
    local pole = entity_list.append(bridge.entities, {name = bridge.pole, position = centre})
    entity_list.connect_poles(previous, pole)
    previous = pole
  end
  entity_list.connect_poles(previous, pair.to)
end

-- Joins groups of poles into one network. Each group is already wired inside; the nearest group
-- is joined to the poles joined so far, by the nearest pair of poles (see `next_link` for a pair with no room between). A group
-- with no pole is left out.
---@param groups bpgen.Entity[][]  at least one group has a pole
---@param bridge? bpgen.PoleBridge  to put poles between two that are further apart than a wire reaches
function poles.join(groups, bridge)
  local waiting = {}
  for _, group in ipairs(groups) do
    if #group > 0 then
      waiting[#waiting + 1] = group
    end
  end
  local joined = append({}, table.remove(waiting, 1))
  local bests = {}
  update_closest(joined, 1, waiting, bests)
  while #waiting > 0 do
    local pair, index, places = next_link(joined, waiting, bests, bridge)
    connect(pair, places, bridge)
    local before = #joined
    append(joined, table.remove(waiting, index))
    table.remove(bests, index)
    update_closest(joined, before + 1, waiting, bests) -- only the poles that joined now are new to the groups that wait
  end
end

return poles
