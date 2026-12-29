-- scripts/layout/uranium/kovarex.lua
-- Pairs of centrifuges that make more uranium-235 of the uranium-238 the column of ore machines has in excess (scripts/layout/uranium/centrifuges.lua puts them
-- under that column), by the Kovarex enrichment process: 40 uranium-235 and 5 uranium-238 in, 41 and 2 out. The 40 are never lost: the two
-- machines of a pair hand each other everything they make, and only the one that is gained leaves. The uranium-238 that a craft gives back goes
-- the same way, so the belt of the excess is only ever taken from. The design, and the model that checked it, are in .agents/kovarex-pair.md.
-- Pure, like scripts/layout/uranium/centrifuges.lua. It follows the owner's hand-built pair, made from the first design of it, which ran for over 20 minutes at
-- 64 times the speed with 40 uranium-235 put into each machine (2026-12-19).
--
-- A pair is seven rows, machine A, a row between, machine B (3 x 3, the columns: the belt of the excess that comes down west of the inserters, the
-- inserters of that side, the machines, the inserters of the other side, the belt of the product; `f` the feed, `e` the export, `<` `>` the links,
-- `+` a pole, `A` `B` the machines, `v` belts):
--
--   x:   1 2   3 4 5   6 7
--   0    v .   A A A   . v
--   1    v f   A A A   . v     the feed takes the uranium-238 a craft eats from the belt, while the machine holds less than two crafts' worth
--   2    v .   A A A   e v     the export takes the uranium-235 that is gained out onto the belt of the product, one at a time
--   3    v .   > + <   . v     the links: the one on the left takes from A and puts into B, the one on the right the other way; the pole
--   4    v .   B B B   e v        between them powers the inserters of both machines
--   5    v f   B B B   . v
--   6    v .   B B B   . v
--
-- The links take everything a machine makes, both items, and put it into the other machine: an inserter that is set to no item takes the
-- uranium-238 from the output before the uranium-235 and only what the other machine wants (the owner saw it), so each craft's 41 and 2 reach the
-- other machine, which crafts from them. The uranium-238 therefore only goes in (by the feeds) and round (by the links), and nothing is put back
-- on the belt. The links are the inserters that move the most (43 items a craft each way), so they are the best tier the force has, bulk
-- inserters, and the others are the slowest that does their work.
--
-- The machines report what they hold and what they are crafting (`read_contents` and `include_in_crafting`), on two networks that do not meet:
-- the exports and the two machines are on a red one, so each export is told the uranium-235 the whole pair holds and works only while that is
-- more than the stock the pair keeps (the hand of an export is one item, so that it takes the one gained and no more); each feed is on a green
-- wire to its own machine alone and works only while that machine holds less of the uranium-238 than `limit` (two crafts' worth, counting the
-- craft that is running). Everything else runs free.
--
-- With beacons (`bpgen.PairsRequest.beacon`) there is one in the three rows between each pair and the next and none at the ends, so that the second
-- machine of a pair and the first of the next have one beside them and the first machine of the first pair and the last of the last have none (the
-- beacon reaches three tiles past itself: the machines a row or more of links away from it are out of its reach). A pair runs at the speed of its
-- slower machine, since the two hand each other everything, so the first pair and the last run at the plain speed. A pole beside each beacon, in
-- the column of the inserters, powers it and joins the poles of the two pairs, which are further apart than a wire reaches with the beacon between.

local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")

local kovarex = {}

local north, south, west = defines.direction.north, defines.direction.south, defines.direction.west

-- The machines are 3 x 3 (the generator refuses any other).
local SIZE = 3

-- The rows of a pair: two machines and the row between them, which holds the links and the pole.
kovarex.PAIR_HEIGHT = 2 * SIZE + 1

-- The row of the feed of the second machine of a pair, from the top of the pair: the last row of the pair that the belt of the excess has to reach.
kovarex.LAST_FEED_ROW = SIZE + 2

-- The tile columns the pairs stand in, from the edge of the block.
---@class bpgen.PairsColumns
---@field inserters integer  of the feeds, which take from the belt of the excess west of it
---@field machines integer  of the left tile of the machines
---@field output integer  of the exports, which put on the belt of the product east of it

-- What `kovarex.add` is asked for.
---@class bpgen.PairsRequest
---@field count integer  how many pairs
---@field first_row integer  the tile row of the top of the first
---@field machine string
---@field recipe string
---@field modules? bpgen.InsertPlan[]  what each machine asks for in its module slots
---@field inserter string  the prototype name of the feeds and the exports
---@field link_inserter string  the prototype name of the links, which move the most
---@field product string  the item that goes round and is gained (uranium-235)
---@field other string  the item the machines eat (uranium-238)
---@field stock number  what a pair keeps of the product: its exports work while it holds more
---@field limit number  of the other item: a feed works while its machine holds less
---@field columns bpgen.PairsColumns
---@field pole string
---@field pole_reach integer  how many tiles each way a pole powers
---@field pole_wire_distance number
---@field beacon? bpgen.BeaconShape  a beacon between each pair and the next, when the pairs have beacons

-- The tile row of the top of pair number `index` (from 0) of pairs from `first_row` down: a pair's height under the one before it, and with beacons the
-- rows of a beacon between them.
---@param first_row integer
---@param index integer
---@param beaconed boolean  whether the pairs have beacons
---@return integer
function kovarex.pair_top(first_row, index, beaconed)
  return first_row + index * (kovarex.PAIR_HEIGHT + (beaconed and constants.BEACON_SIZE or 0))
end

-- An inserter of the pairs, set to an item if it is given one. It faces the side it picks up from.
---@param entities bpgen.Entity[]
---@param name string  the prototype name of the inserter
---@param column integer
---@param row integer
---@param direction defines.direction
---@param item? string
---@return bpgen.Entity
local function add_inserter(entities, name, column, row, direction, item)
  local inserter = entity_list.append(entities, {name = name, position = grid.position(column, row), direction = direction})
  if item then
    entity_list.set_filter(inserter, item)
  end
  return inserter
end

-- A machine of a pair, set to the recipe and the modules, reading what it holds with what it is crafting.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param top integer
---@return bpgen.Entity
local function add_machine(entities, request, top)
  return entity_list.append(entities, {
    name = request.machine, recipe = request.recipe, items = request.modules, position = grid.position(request.columns.machines, top, SIZE, SIZE),
    control_behavior = {read_contents = true, include_in_crafting = true},
  })
end

-- The links in the row between the machines, one each way, and the pole between them. They are set to no item and on no circuit. Gives the pole.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param gap integer  the row between the machines
---@return bpgen.Entity
local function add_links(entities, request, gap)
  local column = request.columns.machines
  add_inserter(entities, request.link_inserter, column, gap, north)
  add_inserter(entities, request.link_inserter, column + 2, gap, south)
  return entity_list.append(entities, {name = request.pole, position = grid.position(column + 1, gap)})
end

-- The feed of a machine, in the row of the machine away from the gap: it takes from the belt of the excess, which carries the other item only,
-- while the machine holds less of it than the limit (a green wire from the machine says what it holds, and nothing else is on that wire).
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param machine bpgen.Entity
---@param row integer
local function add_feed(entities, request, machine, row)
  local feed = add_inserter(entities, request.inserter, request.columns.inserters, row, west)
  feed.control_behavior = {circuit_enabled = true, circuit_condition = {first_signal = {name = request.other}, constant = request.limit, comparator = "<"}}
  entity_list.connect_circuit(feed, machine, "green")
end

-- The export of a machine, in the row next to the gap, which takes the product out onto the belt of the product one at a time while the pair
-- holds more of it than its stock (a red wire from the machine, and the red wire between the machines, give it what the pair holds).
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param machine bpgen.Entity
---@param row integer
local function add_export(entities, request, machine, row)
  local export = add_inserter(entities, request.inserter, request.columns.output, row, west, request.product)
  export.override_stack_size = 1
  export.control_behavior = {circuit_enabled = true, circuit_condition = {first_signal = {name = request.product}, constant = request.stock, comparator = ">"}}
  entity_list.connect_circuit(export, machine, "red")
end

-- The feed and the export of one machine, in its rows: the export in the row next to the gap, the feed in the one beside it.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param machine bpgen.Entity
---@param top integer  of the machine
---@param upper boolean  whether the gap is under it
local function add_sides(entities, request, machine, top, upper)
  local next_to_gap = upper and top + SIZE - 1 or top
  add_feed(entities, request, machine, upper and next_to_gap - 1 or next_to_gap + 1)
  add_export(entities, request, machine, next_to_gap)
end

-- One pair with its top at `top`. Gives its pole.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param top integer
---@return bpgen.Entity
local function add_pair(entities, request, top)
  local upper, lower = add_machine(entities, request, top), add_machine(entities, request, top + SIZE + 1)
  entity_list.connect_circuit(upper, lower, "red")
  add_sides(entities, request, upper, top, true)
  add_sides(entities, request, lower, top + SIZE + 1, false)
  return add_links(entities, request, top + SIZE)
end

-- The beacon in the rows above the pair whose top is `top`, between it and the pair above, with the pole beside it in the column of the inserters, at
-- the middle row: it powers the beacon, and a wire reaches from it to the pole of each of the two pairs. Gives the pole.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest  with a beacon
---@param top integer
---@return bpgen.Entity
local function add_beacon(entities, request, top)
  local size, first = constants.BEACON_SIZE, top - constants.BEACON_SIZE
  local beacon = assert(request.beacon, "kovarex: a pair with a beacon has one")
  entity_list.append(entities, {name = beacon.name, position = grid.position(request.columns.machines, first, size, size), items = beacon.modules})
  return entity_list.append(entities, {name = request.pole, position = grid.position(request.columns.inserters, first + 1)})
end

-- Adds a pole to the list of the poles, from the top down, and wires it to the one before it.
---@param poles bpgen.Entity[]
---@param pole bpgen.Entity
local function append_pole(poles, pole)
  poles[#poles + 1] = pole
  if #poles > 1 then
    entity_list.connect_poles(assert(poles[#poles - 1], "kovarex: a pole after the first has one before it"), pole)
  end
end

-- The pairs, one under the other from `first_row`: the machines, their inserters, the wires, and a pole in each, which powers everything of
-- its pair and is wired to the one before it, through the pole of the beacon between them when there is one. Gives the poles, from the top down.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@return bpgen.Entity[]
function kovarex.add(entities, request)
  assert(request.pole_reach >= 2, "kovarex: a pole has to reach two tiles, to power the inserters on both sides of a machine")
  assert(request.pole_wire_distance >= kovarex.PAIR_HEIGHT, "kovarex: a wire has to reach from the pole of one pair to the next")
  local poles = {}
  for index = 0, request.count - 1 do
    local top = kovarex.pair_top(request.first_row, index, request.beacon ~= nil)
    if request.beacon and index > 0 then
      append_pole(poles, add_beacon(entities, request, top))
    end
    append_pole(poles, add_pair(entities, request, top))
  end
  return poles
end

return kovarex
