-- scripts/layout/plants/fluid_row.lua
-- A row of machines that take a fluid and give one, with no belt and no inserter: the oil refinery that makes petroleum gas from
-- crude oil. Pure, like scripts/layout.lua.
--
-- The machines stand side by side with no gap, facing north (the way a blueprint entity faces with no direction), and the finished
-- row is turned a quarter clockwise (`fluid_row.turn`): they then stand one under the other, facing east, with the fluid coming in
-- at the north end and going out at the south end. The picture below is the row before it is turned. Each has
-- pipe connections on two opposite sides, the ones of the fluids it takes on one and the ones of the fluids it gives on the
-- other (the game says where, see `bpgen.FluidBox`); a row of pipes runs along each side, past every connection of every
-- machine, so that the one the recipe uses is joined whichever of them it is. The pipe of the fluid that comes in starts at the
-- west edge of the blueprint, where the player joins it, and the one of the fluid that goes out ends at the east edge. A pole
-- stands beyond the pipes that bring the fluid in, one for each machine. Drawn for three machines of 5 x 5 with the connections of
-- the oil refinery (the fluids it takes at columns 1 and 3 under it, the fluids it gives at columns 0, 2 and 4 above it),
-- = a pipe and + a pole:
--
--   =============== the fluid that goes out, from column 0 to the last column of the last machine
--   [ M ][ M ][ M ]
--   [ M ][ M ][ M ]
--   ============== the fluid that comes in, from column 0 (the west edge) to column 3 of the last machine
--   ..+....+....+   a pole under the middle column of each machine
--
-- With beacons (`request.beacon`, 5dg in .agents/feature-log.md) the machines go in twos, and the three columns after each pair hold a beacon,
-- which reaches the two machines beside it. The rows of pipes run on through the gap, as does the row of poles, which has one more pole under the
-- middle of each beacon, and the beacon stands in the three rows of the machines nearest the poles, whose supply area reaches the first row of the
-- machines beyond the pipes (the pole beyond the pipes that bring the fluid in is the only one that powers it).
--
-- A machine whose connections are not in such rows (see `fluid_row.rows_of`) is not laid out.

local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")
local layout = require("scripts.layout")

local fluid_row = {}

local north, east = defines.direction.north, defines.direction.east

-- Whether a pipe connection is on the tile just outside the machine, above or under it, in line with one of its columns.
---@param tile {x: integer, y: integer}
---@param size integer
---@return boolean
local function outside(tile, size)
  return (tile.y == -1 or tile.y == size) and tile.x >= 0 and tile.x < size
end

-- The tile row of the pipe connections of the boxes of a production type, or nil when none has one, one is not outside the machine
-- above or under it, or they are not all in the same row.
---@param boxes bpgen.FluidBox[]
---@param production_type string
---@param size integer
---@return integer|nil
local function row_of(boxes, production_type, size)
  local row
  for _, box in ipairs(boxes) do
    if box.production_type == production_type then
      for _, tile in ipairs(box.tiles) do
        if not outside(tile, size) or (row and row ~= tile.y) then
          return nil
        end
        row = tile.y
      end
    end
  end
  return row
end

-- The rows of pipes of a machine: the one of the fluids it takes and the one of the fluids it gives, on opposite sides of it. Nil
-- when its connections are not in rows like that (a box that takes and gives, a connection at the side, both kinds on one side).
---@param boxes bpgen.FluidBox[]
---@param size integer  tiles across and along the map
---@return bpgen.FluidRows|nil
function fluid_row.rows_of(boxes, size)
  local inputs, outputs = row_of(boxes, "input", size), row_of(boxes, "output", size)
  if inputs and outputs and inputs ~= outputs then
    return {inputs = inputs, outputs = outputs}
  end
  return nil
end

-- The first and the last column, in a machine, of the pipe connections of the boxes of a production type.
---@param boxes bpgen.FluidBox[]
---@param production_type string
---@return integer first
---@return integer last
local function columns_of(boxes, production_type)
  ---@type integer|nil
  local first
  ---@type integer|nil
  local last
  for _, box in ipairs(boxes) do
    if box.production_type == production_type then
      for _, tile in ipairs(box.tiles) do
        first, last = math.min(first or tile.x, tile.x) --[[@as integer]], math.max(last or tile.x, tile.x) --[[@as integer]]
      end
    end
  end
  assert(first and last, "fluid_row: the machine has no pipe connection of " .. production_type)
  return first, last
end

-- The tile column of the left side of the machine `index` (from 0): the machines stand side by side, with the width of a beacon after each pair
-- of them when the row has beacons.
---@param request bpgen.FluidRowBuild
---@param index integer
---@return integer
local function left_of(request, index)
  local gap = request.beacon and constants.BEACON_SIZE or 0
  return index * request.size + math.floor((index + 1) / 2) * gap
end

---@param entities bpgen.Entity[]
---@param request bpgen.FluidRowBuild
---@param top integer  the tile row of the top of the machines
local function add_machines(entities, request, top)
  for index = 0, request.count - 1 do
    entity_list.append(entities, {
      name = request.machine, recipe = request.recipe, items = request.modules,
      position = grid.position(left_of(request, index), top, request.size, request.size),
    })
  end
end

-- A beacon in the gap after each pair of machines, in the rows of the machines on the side of the pole row, so that a pole there powers it (its supply
-- area reaches the first row of the machines beyond the pipes, see `fluid_row.build`).
---@param entities bpgen.Entity[]
---@param request bpgen.FluidRowBuild
---@param top integer  the tile row of the top of the machines
local function add_beacons(entities, request, top)
  local beacon, size = request.beacon, constants.BEACON_SIZE
  if not beacon then
    return
  end
  local row = top + (request.rows.inputs == request.size and request.size - size or 0)
  for pair = 0, math.floor(request.count / 2) - 1 do
    entity_list.append(entities, {
      name = beacon.name, items = beacon.modules, position = grid.position(left_of(request, 2 * pair) + request.size, row, size, size),
    })
  end
end

-- A row of pipes from tile column `first` to `last`.
---@param entities bpgen.Entity[]
---@param pipe string
---@param row integer
---@param first integer
---@param last integer
local function add_pipes(entities, pipe, row, first, last)
  for column = first, last do
    entity_list.append(entities, {name = pipe, position = grid.position(column, row)})
  end
end

-- The tile columns of the poles, from the west: one under the middle column of each machine, and with beacons one under the middle column of each.
---@param request bpgen.FluidRowBuild
---@return integer[]
local function pole_columns(request)
  local columns = {}
  for index = 0, request.count - 1 do
    columns[#columns + 1] = left_of(request, index) + math.floor(request.size / 2)
  end
  for pair = 0, request.beacon and math.floor(request.count / 2) - 1 or -1 do
    columns[#columns + 1] = left_of(request, 2 * pair) + request.size + math.floor(constants.BEACON_SIZE / 2)
  end
  table.sort(columns)
  return columns
end

-- The poles, each wired to the one before it.
---@param entities bpgen.Entity[]
---@param request bpgen.FluidRowBuild
---@param row integer
local function add_poles(entities, request, row)
  local poles = {}
  for _, column in ipairs(pole_columns(request)) do
    poles[#poles + 1] = entity_list.append(entities, {name = request.pole, position = grid.position(column, row)})
  end
  for index = 2, #poles do
    layout.connect_poles(poles[index - 1], poles[index])
  end
end

-- The entities of a row of `request.count` machines with the pipes and the poles, numbered, with the blueprint starting at its
-- top-left tile (0, 0). The pole beyond the pipes of the fluid that comes in is two tiles from the machine, which a pole
-- has to reach, and the poles are a machine apart, which a wire has to reach.
---@param request bpgen.FluidRowBuild
---@return bpgen.Entity[]
---@return {input: {x: integer, y: integer}, output: {x: integer, y: integer}} entries  the tiles where the pipes start and end
function fluid_row.build(request)
  assert(layout.pole_reach(request.pole_supply_distance) >= 2, "fluid_row: a pole has to reach two tiles to power a machine from beyond its pipes")
  assert(request.size <= request.pole_wire_distance, "fluid_row: a wire has to reach from the pole of one machine to the next")
  local inputs, outputs = request.rows.inputs --[[@as integer]], request.rows.outputs --[[@as integer]] -- the rows of the pipes, whole
  local pole_row = inputs == request.size and request.size + 1 or -2
  local top = 0 - math.min(inputs, outputs, pole_row) --[[@as integer]] -- one of the pipe rows is above the machines (-1), so this is 1 or 2
  local _, last_in = columns_of(request.boxes, "input")
  local first_out, last_out = columns_of(request.boxes, "output")
  local last_machine = left_of(request, request.count - 1)
  local entities = {}
  add_machines(entities, request, top)
  add_beacons(entities, request, top)
  add_pipes(entities, request.pipe, inputs + top, 0, last_machine + last_in)
  add_pipes(entities, request.pipe, outputs + top, first_out, last_machine + last_out)
  add_poles(entities, request, pole_row + top)
  local entries = {input = {x = 0, y = inputs + top}, output = {x = last_machine + last_out, y = outputs + top}}
  return entities, entries
end

-- Turns a finished row a quarter clockwise: the machines then face east instead of north, and the row stands from north to south
-- instead of from west to east, so that the fluid comes in at the north end and goes out at the south end. The entities and the
-- tiles of `entries` are moved in place; the entries are returned.
---@param entities bpgen.Entity[]
---@param entries {input: {x: integer, y: integer}, output: {x: integer, y: integer}}
---@param machine string  the name of the machines, which are `size` tiles on a side
---@param size integer
---@param beacon? string  the name of the beacons of the row, if it has them
---@return {input: {x: integer, y: integer}, output: {x: integer, y: integer}}
function fluid_row.turn(entities, entries, machine, size, beacon)
  local sizes = {[machine] = size, [beacon or false] = constants.BEACON_SIZE}
  local function tiles_of(entity)
    local across = sizes[entity.name] or 1
    return grid.top_left_tile(entity.position, across, across), across
  end
  local height = 0
  for _, entity in ipairs(entities) do
    local tile, across = tiles_of(entity)
    height = math.max(height, tile.y + across) --[[@as integer]]
  end
  for _, entity in ipairs(entities) do
    local tile, across = tiles_of(entity)
    entity.position = grid.position(height - across - tile.y, tile.x, across, across)
    if entity.name == machine then
      entity.direction = east
    end
  end
  for _, entry in pairs(entries) do
    entry.x, entry.y = height - 1 - entry.y, entry.x
  end
  return entries
end

return fluid_row
