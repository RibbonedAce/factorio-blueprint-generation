-- scripts/kovarex.lua
-- Pairs of centrifuges that make more uranium-235 of the uranium-238 the column of ore machines has in excess (scripts/centrifuges.lua puts them
-- under that column), by the Kovarex enrichment process: 40 uranium-235 and 5 uranium-238 in, 41 and 2 out. The 40 are never lost: the two
-- machines of a pair hand each other everything they make, and only the one that is gained leaves. The design, and the model that checked it,
-- are in .agents/kovarex-pair.md. Pure, like scripts/centrifuges.lua.
--
-- A pair is seven rows, machine A, a row between, machine B (3 x 3, the columns: the belt of the excess that comes down west of the inserters, the
-- inserters of that side, the machines, the inserters of the other side, the belt of the product; `f` the feed, `r` the return, `e` the export,
-- `<` `>` the links, `+` a pole, `A` `B` the machines, `v` belts):
--
--   x:   1 2   3 4 5   6 7
--   0    v .   A A A   . v
--   1    v f   A A A   . v     the feed takes the uranium-238 a craft eats from the belt
--   2    v r   A A A   e v     the return puts on the belt the uranium-238 a craft gives back (so that every machine takes it, not only the one
--                              that made it); the export takes the uranium-235 out onto the belt of the product
--   3    v .   > + <   . v     the links: the one on the left takes from A and puts into B, the one on the right the other way; the pole
--   4    v r   B B B   e v        between them powers the inserters of both machines
--   5    v f   B B B   . v
--   6    v .   B B B   . v
--
-- The machines report what they hold and what they are crafting (`read_contents` and `include_in_crafting`), so a green wire from one to the
-- other and from each to its export gives the exports the uranium-235 the whole pair holds. An export works only while that is more than the
-- stock the pair keeps; everything else runs free. The links and the exports are set to the uranium-235 and the returns to the uranium-238: a link
-- that took the uranium-238 too could hold one its target has no room for, with the uranium-235 queued behind it.

local entity_list = require("scripts.entity_list")
local grid = require("scripts.grid")

local kovarex = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

-- The machines are 3 x 3 (the generator refuses any other).
local SIZE = 3

-- The rows of a pair: two machines and the row between them, which holds the links and the pole.
kovarex.PAIR_HEIGHT = 2 * SIZE + 1

-- The tile columns the pairs stand in, from the edge of the block.
---@class bpgen.PairsColumns
---@field inserters integer  of the feed and the return, which take from and put on the belt of the excess west of it
---@field machines integer  of the left tile of the machines
---@field output integer  of the exports, which put on the belt of the product east of it

-- What `kovarex.add` is asked for.
---@class bpgen.PairsRequest
---@field count integer  how many pairs
---@field first_row integer  the tile row of the top of the first
---@field machine string
---@field recipe string
---@field modules? bpgen.InsertPlan[]  what each machine asks for in its module slots
---@field inserter string  the prototype name of every inserter of the pairs
---@field product string  the item that goes round and is gained (uranium-235)
---@field other string  the item the machines eat (uranium-238)
---@field stock number  what a pair keeps of the product: its exports work while it holds more
---@field columns bpgen.PairsColumns
---@field pole string
---@field pole_reach integer  how many tiles each way a pole powers
---@field pole_wire_distance number

-- An inserter of the pairs, set to an item if it is given one. It faces the side it picks up from.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param column integer
---@param row integer
---@param direction defines.direction
---@param item? string
---@return bpgen.Entity
local function add_inserter(entities, request, column, row, direction, item)
  local inserter = entity_list.append(entities, {name = request.inserter, position = grid.position(column, row), direction = direction})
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

-- The links in the row between the machines, one each way, and the pole between them. Gives the pole.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param gap integer  the row between the machines
---@return bpgen.Entity
local function add_links(entities, request, gap)
  local column = request.columns.machines
  add_inserter(entities, request, column, gap, north, request.product)
  add_inserter(entities, request, column + 2, gap, south, request.product)
  return entity_list.append(entities, {name = request.pole, position = grid.position(column + 1, gap)})
end

-- The feed, the return and the export of one machine, in its two rows next to the gap: the return and the export in the one next to it, the
-- feed in the other. The export works while the pair holds more than its stock (the green wire gives it what the machine holds, and the wire
-- between the machines what the other holds).
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param machine bpgen.Entity
---@param top integer  of the machine
---@param upper boolean  whether the gap is under it
local function add_sides(entities, request, machine, top, upper)
  local columns = request.columns
  local next_to_gap = upper and top + SIZE - 1 or top
  add_inserter(entities, request, columns.inserters, upper and next_to_gap - 1 or next_to_gap + 1, west)
  add_inserter(entities, request, columns.inserters, next_to_gap, east, request.other)
  local export = add_inserter(entities, request, columns.output, next_to_gap, west, request.product)
  export.control_behavior = {circuit_enabled = true, circuit_condition = {first_signal = {name = request.product}, constant = request.stock, comparator = ">"}}
  entity_list.connect_circuit(export, machine)
end

-- One pair with its top at `top`. Gives its pole.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@param top integer
---@return bpgen.Entity
local function add_pair(entities, request, top)
  local upper, lower = add_machine(entities, request, top), add_machine(entities, request, top + SIZE + 1)
  entity_list.connect_circuit(upper, lower)
  add_sides(entities, request, upper, top, true)
  add_sides(entities, request, lower, top + SIZE + 1, false)
  return add_links(entities, request, top + SIZE)
end

-- The pairs, one under the other from `first_row`: the machines, their inserters, the green wires, and a pole in each, which powers everything of
-- its pair and is wired to the one before it. Gives the poles, from the top down.
---@param entities bpgen.Entity[]
---@param request bpgen.PairsRequest
---@return bpgen.Entity[]
function kovarex.add(entities, request)
  assert(request.pole_reach >= 2, "kovarex: a pole has to reach two tiles, to power the inserters on both sides of a machine")
  assert(request.pole_wire_distance >= kovarex.PAIR_HEIGHT, "kovarex: a wire has to reach from the pole of one pair to the next")
  local poles = {}
  for index = 0, request.count - 1 do
    poles[#poles + 1] = add_pair(entities, request, request.first_row + index * kovarex.PAIR_HEIGHT)
    if #poles > 1 then
      entity_list.connect_poles(poles[#poles - 1], poles[#poles])
    end
  end
  return poles
end

return kovarex
