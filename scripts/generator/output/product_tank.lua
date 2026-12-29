-- scripts/generator/output/product_tank.lua
-- Puts a fluid a blueprint makes into the storage tank the player picked, at the open end of the pipe the fluid leaves by. The product pipe of every blueprint that
-- makes a fluid is the easternmost pipe it has, running down to the south end, where it is left open for the player to join. The tank is put beyond that end with
-- one of its pipe connections on the last tile of the pipe, so that the pipe joins it and nothing else does: every other connection of the tank is on a tile
-- that holds nothing. Of the tank's four connections (the base game's has one at a corner of each side, at the edge of the body) and the four ways it can face,
-- the first that fits is used, which for the base game's is the tank straight under the pipe; where something is in the way the pipe is run on south, a tile at a
-- time, until the tank fits. Pure, like scripts/generator/accounting.lua: it reads the entities of the finished layout and adds to them.

local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")

local product_tank = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

-- The way a tank faces after 0, 1, 2 and 3 quarter turns clockwise.
local FACING = {[0] = north, [1] = east, [2] = south, [3] = west}

-- The rows the tank takes beyond the lowest row of the blueprint, with a row to spare for the connections: below that nothing is in the way.
local ROOM = 2

---@class bpgen.ProductTankRequest
---@field tank string  prototype name of the tank
---@field size integer  tiles on a side of the tank
---@field connections {x: integer, y: integer}[]  the tiles of its pipe connections as it faces north, from its top-left tile (outside its body, see `fluid_boxes.read`)
---@field pipe string  prototype name of the pipe
---@field size_of fun(entity: bpgen.Entity): integer, integer  the tiles an entity covers across and along the map

---@class bpgen.ProductTankResult
---@field turns integer  quarter turns clockwise the tank is turned
---@field run integer  tiles of pipe added between the end of the pipe and the tank

-- The tile, from its top-left tile, that a tile of a square tank is on after `turns` quarter turns clockwise: the tank turns about its centre, which moves a
-- tile (x, y) of its `size` x `size` square to (size - 1 - y, x), and does the same for the tiles round it.
---@param tile {x: integer, y: integer}
---@param size integer
---@param turns integer
---@return integer x
---@return integer y
local function turned(tile, size, turns)
  local x, y = tile.x, tile.y
  for _ = 1, turns do
    x, y = size - 1 - y, x
  end
  return x, y
end

-- The tile of the last pipe of the product: the lowest tile of the easternmost column the pipe has a tile in.
---@param entities bpgen.Entity[]
---@param pipe string
---@return bpgen.Tile|nil
local function pipe_end(entities, pipe)
  local last
  for _, entity in ipairs(entities) do
    if entity.name == pipe then
      local tile = grid.top_left_tile(entity.position)
      if not last or tile.x > last.x or (tile.x == last.x and tile.y > last.y) then
        last = tile
      end
    end
  end
  return last
end

-- Whether none of the tiles holds something.
---@param tiles {x: integer, y: integer}[]
---@param taken table<number, true>
---@return boolean
local function all_free(tiles, taken)
  for _, tile in ipairs(tiles) do
    if taken[grid.key(tile.x, tile.y)] then
      return false
    end
  end
  return true
end

-- The tiles of the tank at (`left`, `top`) in the way of other things: its body, and the tiles of its connections but the one that joins the pipe.
---@param request bpgen.ProductTankRequest
---@param left integer
---@param top integer
---@param turns integer
---@param joined integer  the place in the list of connections of the one on the pipe
---@return {x: integer, y: integer}[]
local function tiles_it_needs(request, left, top, turns, joined)
  local tiles, size = {}, request.size
  for dx = 0, size - 1 do
    for dy = 0, size - 1 do
      tiles[#tiles + 1] = {x = left + dx, y = top + dy}
    end
  end
  for place, connection in ipairs(request.connections) do
    if place ~= joined then
      local x, y = turned(connection, size, turns)
      tiles[#tiles + 1] = {x = left + x, y = top + y}
    end
  end
  return tiles
end

-- Where a tank can stand with a connection on the tile `end_tile` of the pipe: its top-left tile and the quarter turns, for the first way of the four that fits.
---@param request bpgen.ProductTankRequest
---@param end_tile {x: integer, y: integer}
---@param taken table<number, true>
---@return {left: integer, top: integer, turns: integer}|nil
local function fitting(request, end_tile, taken)
  for turns = 0, 3 do
    for place, connection in ipairs(request.connections) do
      local x, y = turned(connection, request.size, turns)
      local left, top = end_tile.x - x, end_tile.y - y
      if all_free(tiles_it_needs(request, left, top, turns, place), taken) then
        return {left = left, top = top, turns = turns}
      end
    end
  end
  return nil
end

-- Adds `run` tiles of pipe below the end of the pipe, from the tile under it.
---@param entities bpgen.Entity[]
---@param request bpgen.ProductTankRequest
---@param end_tile bpgen.Tile
---@param run integer
local function add_run(entities, request, end_tile, run)
  for step = 1, run do
    entity_list.append(entities, {name = request.pipe, position = grid.position(end_tile.x, end_tile.y + step)})
  end
end

-- Puts the tank at the end of the pipe of the product that the entities have, as the header says. Gives what it did, or nil when the blueprint has no pipe, which
-- a blueprint that makes no fluid has not.
---@param entities bpgen.Entity[]
---@param request bpgen.ProductTankRequest
---@return bpgen.ProductTankResult|nil
function product_tank.add(entities, request)
  local end_tile = pipe_end(entities, request.pipe)
  if not end_tile then
    return nil
  end
  local taken, lowest = grid.taken_tiles(entities, request.size_of), end_tile.y
  for _, entity in ipairs(entities) do
    lowest = math.max(lowest, entity.position.y)
  end
  for run = 0, lowest - end_tile.y + request.size + ROOM do
    if run > 0 then
      if taken[grid.key(end_tile.x, end_tile.y + run)] then
        break -- the pipe cannot run on to where the tank would join it
      end
      taken[grid.key(end_tile.x, end_tile.y + run - 1)] = true -- the pipe of the run is where the tank cannot be
    end
    local found = fitting(request, {x = end_tile.x, y = end_tile.y + run} --[[@as {x: integer, y: integer}]], taken) -- the end of a pipe is on a tile, a run is whole
    if found then
      add_run(entities, request, end_tile, run)
      entity_list.append(entities, {name = request.tank, position = grid.position(found.left, found.top, request.size, request.size), direction = FACING[found.turns]})
      return {turns = found.turns, run = run}
    end
  end
  error("product tank: no room for the tank below the blueprint")
end

return product_tank
