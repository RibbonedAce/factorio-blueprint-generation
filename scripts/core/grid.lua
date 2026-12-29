-- scripts/core/grid.lua
-- Converts between the two ways of saying where an entity is.
--
--   TILE:      the top-left tile the entity covers, as whole numbers. x grows to
--              the east and y grows to the south (down the page). A furnace that
--              covers tiles x 2 to 3 and y 0 to 1 is at tile (2, 0). This is how
--              the layout and the tests think.
--   POSITION:  the centre of the entity, which is what Factorio blueprints want.
--              That same furnace is at position (3, 1); a 1x1 belt on tile
--              (0, 0) is at position (0.5, 0.5).
--
-- The centre is the tile plus half the entity's size, so the "+ 0.5" lives here
-- and nowhere else. Sizes are in tiles and default to 1x1. The module also names the tiles
-- of a set of tiles (`grid.key`) and says which tiles a list of entities covers
-- (`grid.taken_tiles`), so that no other module writes either. Pure: no game access.

local grid = {}

-- The centre position of an entity whose top-left tile is (tile_x, tile_y).
---@param tile_x number
---@param tile_y number
---@param width? number  tiles, default 1
---@param height? number  tiles, default 1
---@return bpgen.Position
function grid.position(tile_x, tile_y, width, height)
  return {x = tile_x + (width or 1) / 2, y = tile_y + (height or 1) / 2}
end

-- The top-left tile of an entity centred at `position`. The numbers are not whole
-- if the entity is not lined up with the tile grid.
---@param position bpgen.Position
---@param width? number  tiles, default 1
---@param height? number  tiles, default 1
---@return bpgen.Tile
function grid.top_left_tile(position, width, height)
  return {x = position.x - (width or 1) / 2, y = position.y - (height or 1) / 2}
end

-- How many rows a column of the key has room for: a tile's row is added to its column times this. A power of two, so that the sum is exact for
-- the whole and half numbers the tiles are (and the rows of a blueprint, which are far fewer than this, never reach the next column's keys).
local ROWS_PER_COLUMN = 2 ^ 24

-- The name of a tile in a set of tiles: a number that is the same for 3 and 3.0, so that a tile found by arithmetic on positions finds the one
-- written down as whole numbers, and different for different tiles. (A number and not a text, because a set of tiles is built and asked about
-- millions of times for the biggest blueprints.)
---@param x number
---@param y number
---@return number
function grid.key(x, y)
  return x * ROWS_PER_COLUMN + y
end

-- Adds the tiles that the entities of a list from the place `first` on cover to a set of tiles, from each one's top-left tile, and gives the set.
-- `size_of` says how many tiles an entity covers across and along the map. The same as `grid.key` for every tile, written out so that no table is
-- made for each entity.
---@param taken table<number, true>
---@param entities bpgen.Entity[]
---@param first integer
---@param size_of fun(entity: bpgen.Entity): integer, integer
---@return table<number, true>
function grid.add_taken_tiles(taken, entities, first, size_of)
  for place = first, #entities do
    local entity = entities[place]
    local width, height = size_of(entity)
    local left, top = entity.position.x - width / 2, entity.position.y - height / 2
    for dx = 0, width - 1 do
      local column = (left + dx) * ROWS_PER_COLUMN
      for dy = 0, height - 1 do
        taken[column + (top + dy)] = true
      end
    end
  end
  return taken
end

-- The tiles that hold something, as a set of `grid.key`s: every tile each entity covers, from its top-left tile.
-- `size_of` says how many tiles an entity covers across and along the map.
---@param entities bpgen.Entity[]
---@param size_of fun(entity: bpgen.Entity): integer, integer
---@return table<number, true>
function grid.taken_tiles(entities, size_of)
  return grid.add_taken_tiles({}, entities, 1, size_of)
end

return grid
