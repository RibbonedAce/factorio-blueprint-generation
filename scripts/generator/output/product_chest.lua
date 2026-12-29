-- scripts/generator/output/product_chest.lua
-- Puts what a blueprint makes into a chest the player picked, in place of the open end of its belt of product. Two cases, by how many inserters drop the
-- product on that belt:
--   * One inserter (one machine that needs no more): the belt is taken away and the inserter drops into a chest on the tile the belt was on.
--   * More: the belt goes on to the chest and ends in a ring around it, with an inserter on each side of the chest that takes from the belt next to it. One
--     inserter of the slowest tier that moves the product is used, else the best tier, as many of it as it takes, up to four, one for each side. This is the
--     ring for four (`i` an inserter, `C` the chest, `+` a pole, arrows the belt), the belt coming down from above:
--
--       . . v . .       the belt comes down the column of the chest
--       . . v . .
--       . . > > v       and turns east in the row above the north inserter, which takes from it
--       . . i + v       the pole is inside the ring, beside the north inserter and above the east one
--       ^ i C i v       the east inserter takes from the belt going down the east side, the west inserter from its end, going up the west side
--       ^ . i . v       the south inserter takes from the belt on the bottom row
--       ^ < < < <
--
--     The inserters are put in the order north, east, south, west, and the belt goes round only as far as the last one: one inserter ends the belt at the tile
--     above the chest, two take it down the east side, three along the bottom, four up the west side. The ring is put right under the end of the belt of product,
--     or, where something is in the way, further down the same column, which the belt runs on along.
-- Pure, like scripts/generator/accounting.lua: it reads the entities of the finished layout and adds to them.

local belt_names = require("scripts.generator.belts.names")
local belts_blocks = require("scripts.generator.belts.belts_blocks")
local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")
local poles = require("scripts.layout.finishing.poles")

local product_chest = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

---@type table<defines.direction, {x: integer, y: integer}>  the tile a thing facing a way looks at, as a step
local STEPS = {
  [north] = {x = 0, y = -1}, [east] = {x = 1, y = 0}, [south] = {x = 0, y = 1}, [west] = {x = -1, y = 0},
}

-- The belt of the ring, in tiles from the chest in the order it is drawn: it comes in above the chest and turns east, goes round the east side, the south side
-- and up the west side.
---@type {x: integer, y: integer, direction: defines.direction}[]
local PATH = {
  {x = 0, y = -2, direction = east}, {x = 1, y = -2, direction = east}, {x = 2, y = -2, direction = south}, {x = 2, y = -1, direction = south},
  {x = 2, y = 0, direction = south}, {x = 2, y = 1, direction = south}, {x = 2, y = 2, direction = west}, {x = 1, y = 2, direction = west},
  {x = 0, y = 2, direction = west}, {x = -1, y = 2, direction = west}, {x = -2, y = 2, direction = north}, {x = -2, y = 1, direction = north},
  {x = -2, y = 0, direction = north},
}

-- The sides of the chest, in the order inserters are put on them: the tile of the inserter from the chest, the side it takes from (an inserter faces the side it
-- picks up from) and how many tiles of `PATH` the belt has to run to reach the tile it takes from.
---@type {x: integer, y: integer, picks: defines.direction, belt_tiles: integer}[]
local SIDES = {
  {x = 0, y = -1, picks = north, belt_tiles = 1}, {x = 1, y = 0, picks = east, belt_tiles = 5},
  {x = 0, y = 1, picks = south, belt_tiles = 9}, {x = -1, y = 0, picks = west, belt_tiles = 13},
}

local POLE = {x = 1, y = -1} -- inside the ring: every inserter is within two tiles of it, which a small pole powers

-- The rows the ring takes below the chest row, which with the rows it sits below the end of the belt bound where it can be put.
local RING_ROWS = 6

---@class bpgen.ChestPiece
---@field x integer  the tile
---@field y integer
---@field kind "belt"|"inserter"|"chest"|"pole"
---@field direction? defines.direction

---@class bpgen.ProductChestRequest
---@field chest string  prototype name of the chest
---@field names bpgen.SharedNames  the belts, the inserters and the pole of the blueprint
---@field rate number  items of the product a minute that the belt carries
---@field inserters {name: string, per_minute: number}[]  the inserters that take from a belt, the slowest first, each with what one moves a minute
---@field pole string
---@field pole_wire_distance number
---@field size_of fun(entity: bpgen.Entity): integer, integer  the tiles an entity covers across and along the map

---@class bpgen.ProductChestResult
---@field direct boolean  the chest is where the one inserter drops, with no belt
---@field inserters integer
---@field capacity? number  what its inserters move a minute (of a ring)

-- The belts of the entities by the tile they run on, and the belts that run on to each tile.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@return table<number, integer> on  the place of the belt on each tile
---@return table<number, integer[]> feeding  the places of the belts that run on to each tile
local function belt_map(entities, names)
  local on, feeding = {}, {}
  for place, entity in ipairs(entities) do
    if belt_names.is_belt(names, entity.name) then
      local tile, way = grid.top_left_tile(entity.position), STEPS[entity.direction or north]
      on[grid.key(tile.x, tile.y)] = place
      local front = grid.key(tile.x + way.x, tile.y + way.y)
      feeding[front] = feeding[front] or {}
      feeding[front][#feeding[front] + 1] = place
    end
  end
  return on, feeding
end

-- The belts that lead to the last belt of the product, itself included: as a set of places in the list, and as a set of the tiles they are on.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param last bpgen.Tile  the tile of the last belt
---@return table<integer, true> places
---@return table<number, true> tiles
---@return bpgen.Entity last_belt
local function belts_to(entities, names, last)
  local on, feeding = belt_map(entities, names)
  local first = assert(on[grid.key(last.x, last.y)], "product chest: there is no belt where the belt of the product ends")
  local places, tiles, queue = {[first] = true}, {}, {first}
  while #queue > 0 do
    local place = table.remove(queue)
    local tile = grid.top_left_tile(assert(entities[place], "product chest: a belt that leads to the end is not in the list").position)
    tiles[grid.key(tile.x, tile.y)] = true
    for _, feeder in ipairs(feeding[grid.key(tile.x, tile.y)] or {}) do
      if not places[feeder] then
        places[feeder] = true
        queue[#queue + 1] = feeder
      end
    end
  end
  local last_belt = assert(entities[first], "product chest: the last belt of the product is not in the list")
  return places, tiles, last_belt
end

-- The tile an inserter drops on: the one opposite the side it faces, which is where it picks up from.
---@param inserter bpgen.Entity
---@return bpgen.Tile
local function drop_tile(inserter)
  local tile, way = grid.top_left_tile(inserter.position), STEPS[inserter.direction or north]
  return {x = tile.x - way.x, y = tile.y - way.y}
end

-- The names of the inserters of the blueprint: every one it draws (a blueprint without a fast or a bulk inserter has none of that name).
---@param names bpgen.SharedNames
---@return table<string, true>
local function inserter_names(names)
  local set = {}
  for _, name in pairs({names.inserter, names.long_inserter, names.fast_inserter, names.bulk_inserter}) do
    set[name] = true
  end
  return set
end

-- The places of the inserters that drop on one of the tiles.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param tiles table<number, true>
---@return integer[]
local function droppers_on(entities, names, tiles)
  local found, inserters = {}, inserter_names(names)
  for place, entity in ipairs(entities) do
    if inserters[entity.name] then
      local drop = drop_tile(entity)
      if tiles[grid.key(drop.x, drop.y)] then
        found[#found + 1] = place
      end
    end
  end
  return found
end

-- The belt goes away and the one inserter that dropped on it drops into a chest on its tile.
---@param entities bpgen.Entity[]
---@param request bpgen.ProductChestRequest
---@param places table<integer, true>  of the belts
---@param dropper bpgen.Entity
---@return bpgen.ProductChestResult
local function add_direct(entities, request, places, dropper)
  local drop = drop_tile(dropper)
  entity_list.remove(entities, places)
  entity_list.append(entities, {name = request.chest, position = grid.position(drop.x, drop.y)})
  return {direct = true, inserters = 1}
end

-- The inserter that takes the product into the chest and how many of it: one of the slowest tier of which one moves the rate, else as many of the best tier as
-- it takes, at most one for each side of the chest.
---@param request bpgen.ProductChestRequest
---@return {name: string, per_minute: number} inserter
---@return integer count
local function inserters_for(request)
  for _, candidate in ipairs(request.inserters) do
    if request.rate <= candidate.per_minute + constants.EPSILON then
      return candidate, 1
    end
  end
  local best = request.inserters[#request.inserters]
  return best, math.min(#SIDES, math.ceil(request.rate / best.per_minute - constants.EPSILON))
end

-- The things of the ring of `count` inserters around a chest on tile (`chest_x`, `chest_y`), and the belt that runs down the column of the chest from the row
-- under `end_row` to the ring.
---@param count integer
---@param chest_x integer
---@param chest_y integer
---@param end_row integer
---@return bpgen.ChestPiece[]
local function pieces_of(count, chest_x, chest_y, end_row)
  local pieces = {{x = chest_x, y = chest_y, kind = "chest"}, {x = chest_x + POLE.x, y = chest_y + POLE.y, kind = "pole"}}
  for row = end_row + 1, chest_y - 3 do
    pieces[#pieces + 1] = {x = chest_x, y = row, kind = "belt", direction = south}
  end
  for index = 1, assert(SIDES[count], "product chest: the ring has no side for " .. count .. " inserters").belt_tiles do
    local tile = assert(PATH[index], "product chest: the path of the belt to the ring is shorter than its side says")
    pieces[#pieces + 1] = {x = chest_x + tile.x, y = chest_y + tile.y, kind = "belt", direction = count == 1 and south or tile.direction}
  end
  for index = 1, count do
    local side = assert(SIDES[index], "product chest: the ring has no side for inserter " .. index)
    pieces[#pieces + 1] = {x = chest_x + side.x, y = chest_y + side.y, kind = "inserter", direction = side.picks}
  end
  return pieces
end

-- Whether none of the tiles of the pieces holds something.
---@param pieces bpgen.ChestPiece[]
---@param taken table<number, true>
---@return boolean
local function all_free(pieces, taken)
  for _, piece in ipairs(pieces) do
    if taken[grid.key(piece.x, piece.y)] then
      return false
    end
  end
  return true
end

-- The pieces of the ring in the first place it fits, which is right under the end of the belt when nothing is there and, when something is, further down the
-- column of the belt, which the belt runs on along: below the lowest entity of the blueprint nothing is in the way.
---@param entities bpgen.Entity[]
---@param count integer
---@param end_tile {column: integer, last_row: integer}
---@param taken table<number, true>
---@return bpgen.ChestPiece[]
local function place_ring(entities, count, end_tile, taken)
  ---@type number
  local lowest = end_tile.last_row
  for _, entity in ipairs(entities) do
    lowest = math.max(lowest, entity.position.y)
  end
  for chest_y = end_tile.last_row + 3, lowest + RING_ROWS do
    local pieces = pieces_of(count, end_tile.column, chest_y, end_tile.last_row)
    if all_free(pieces, taken) then
      return pieces
    end
  end
  error("product chest: no room for the chest below the blueprint")
end

-- Adds the pieces as entities: the belt of the name of the end of the belt it goes on, the inserters, the chest and the pole, which it gives.
---@param entities bpgen.Entity[]
---@param pieces bpgen.ChestPiece[]
---@param named table<string, string>  the entity name for each kind of piece: "belt", "inserter", "chest" and "pole"
---@return bpgen.Entity pole
local function add_pieces(entities, pieces, named)
  local pole
  for _, piece in ipairs(pieces) do
    local added = entity_list.append(entities, {name = named[piece.kind], position = grid.position(piece.x, piece.y), direction = piece.direction})
    pole = piece.kind == "pole" and added or pole
  end
  return pole --[[@as bpgen.Entity]] -- the ring has one
end

-- Wires the pole of the ring to the nearest of the poles the blueprint has, with poles between them when they are further apart than a wire reaches.
---@param entities bpgen.Entity[]
---@param request bpgen.ProductChestRequest
---@param pole bpgen.Entity
---@param taken table<number, true>
local function wire_pole(entities, request, pole, taken)
  local existing = {}
  for _, entity in ipairs(entities) do
    if entity.name == request.pole and entity ~= pole then
      existing[#existing + 1] = entity
    end
  end
  if #existing > 0 then
    poles.join({existing, {pole}}, {entities = entities, taken = taken, pole = request.pole, wire_distance = request.pole_wire_distance})
  end
end

-- The belt goes on to a ring of inserters around the chest.
---@param entities bpgen.Entity[]
---@param request bpgen.ProductChestRequest
---@param end_tile {column: integer, last_row: integer}
---@param last bpgen.Entity  the last belt of the product
---@return bpgen.ProductChestResult
local function add_ring(entities, request, end_tile, last)
  local inserter, count = inserters_for(request)
  local taken = grid.taken_tiles(entities, request.size_of)
  local pieces = place_ring(entities, count, end_tile, taken)
  for _, piece in ipairs(pieces) do
    taken[grid.key(piece.x, piece.y)] = true
  end
  local pole = add_pieces(entities, pieces, {belt = last.name, inserter = inserter.name, chest = request.chest, pole = request.pole})
  wire_pole(entities, request, pole, taken)
  return {direct = false, inserters = count, capacity = count * inserter.per_minute}
end

-- Puts the chest at the end of the belt of product that the entities have (see `belts_blocks.find_product_end`), as the header says. Gives what it did, or nil
-- when there is no belt of product, which a blueprint that keeps what it makes has not.
---@param entities bpgen.Entity[]
---@param request bpgen.ProductChestRequest
---@return bpgen.ProductChestResult|nil
function product_chest.add(entities, request)
  local end_tile = belts_blocks.find_product_end(entities, request.names)
  if not end_tile then
    return nil
  end
  local places, tiles, last = belts_to(entities, request.names, {x = end_tile.column, y = end_tile.last_row})
  local droppers = droppers_on(entities, request.names, tiles)
  if #droppers == 1 then
    return add_direct(entities, request, places, assert(entities[droppers[1]], "product chest: the inserter that drops on the belt is not in the list"))
  end
  return add_ring(entities, request, end_tile, last)
end

return product_chest
