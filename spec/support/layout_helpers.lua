-- spec/support/layout_helpers.lua
-- What the specs of the layout share (spec/layout_spec.lua and spec/layout/): they only look things up in the result.

local builders = require("spec.support.builders")
local grid = require("scripts.core.grid")
local tracer = require("spec.support.belt_tracer")
local NAMES = builders.NAMES

local helpers = {}

-- The blueprint of `block` with a belt tile under the first tile of each belt of its pattern (`columns` says the tile column
-- each comes up in, by belt letter), each with its own item on both lanes, and what the tracer is told of it: the machine eats `eats`.
---@param block table
---@param columns table<string, integer>
---@param eats string[]
---@return table[] entities
---@return table options
local function with_supplies(block, columns, eats)
  local entities, supplies = block.entities, {}
  for _, belt in ipairs({"a", "b", "c", "d"}) do
    local column, row = columns[belt], block.trunk_rows[belt]
    if column and row then
      entities[#entities + 1] = {name = NAMES.belt, position = grid.position(column, row + 1), direction = defines.direction.north, entity_number = #entities + 1}
      supplies[#supplies + 1] = {x = column, y = row + 1, item = "item-" .. belt}
    end
  end
  return entities, {machines = {[NAMES.machine] = {size = 3, eats = eats, makes = "product"}}, raw = {[NAMES.machine] = true}, product = "product", supplies = supplies}
end

-- The item on the tile of the belt column in each of `rows`: the belt the inserter there takes from.
---@param block table
---@param columns table<string, integer>
---@param eats string[]
---@param rows integer[]
---@return string[]
local function items_by_row(block, columns, eats, rows)
  local entities, options = with_supplies(block, columns, eats)
  local items = {}
  for _, row in ipairs(rows) do
    local lanes = tracer.lanes_at(entities, options, 0, row)
    local left, right = next(lanes.left), next(lanes.right)
    items[#items + 1] = left == right and left or "mixed"
  end
  return items
end

-- The entity whose top-left tile is (tile_x, tile_y), or nil. `size` is how many
-- tiles wide and tall it is (default 1, a furnace is 2).
local function entity_at(entities, tile_x, tile_y, size)
  for _, entity in ipairs(entities) do
    local tile = grid.top_left_tile(entity.position, size, size)
    if tile.x == tile_x and tile.y == tile_y then
      return entity
    end
  end
end

-- What stands on a tile, as a name; nil if nothing does.
local function name_at(entities, tile_x, tile_y, size)
  local entity = entity_at(entities, tile_x, tile_y, size)
  return entity and entity.name
end

-- Which way the entity on a tile faces; nil if nothing stands there.
local function direction_at(entities, tile_x, tile_y)
  local entity = entity_at(entities, tile_x, tile_y)
  return entity and entity.direction
end

-- The top-left tiles of 1x1 entities, in order.
local function tiles_of(entities)
  local tiles = {}
  for _, entity in ipairs(entities) do
    tiles[#tiles + 1] = grid.top_left_tile(entity.position)
  end
  return tiles
end

local function directions_of(entities)
  local directions = {}
  for _, entity in ipairs(entities) do
    directions[#directions + 1] = entity.direction
  end
  return directions
end

-- Every wire as the tiles of the two poles it joins, "(column,row)--(column,row)", in alphabetical order.
local function wires_of(block)
  local by_number, wires = {}, {}
  for _, entity in ipairs(block.entities) do
    by_number[entity.entity_number] = entity
  end
  local function tile_of(entity)
    local tile = grid.top_left_tile(entity.position)
    return "(" .. tile.x .. "," .. tile.y .. ")"
  end
  for _, entity in ipairs(block.entities) do
    for _, wire in ipairs(entity.wires or {}) do
      wires[#wires + 1] = tile_of(by_number[wire[1]]) .. "--" .. tile_of(by_number[wire[3]])
    end
  end
  table.sort(wires)
  return wires
end

helpers.with_supplies = with_supplies
helpers.items_by_row = items_by_row
helpers.entity_at = entity_at
helpers.name_at = name_at
helpers.direction_at = direction_at
helpers.tiles_of = tiles_of
helpers.directions_of = directions_of
helpers.wires_of = wires_of

return helpers
