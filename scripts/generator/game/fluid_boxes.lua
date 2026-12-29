-- scripts/generator/game/fluid_boxes.lua
-- The fluid boxes of a machine of the game as plain data: where the pipes of each connect, for the machine facing north. It takes the prototype of
-- the machine and gives tiles, so that the layouts know nothing of the game. Pure of any other game access, like scripts/generator/accounting.lua.

local fluid_boxes = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

-- The tile beyond a tile of a machine, as a step in tiles, by the way a pipe connection points.
---@type table<defines.direction, {x: integer, y: integer}>
local CONNECTION_STEPS = {
  [north] = {x = 0, y = -1}, [east] = {x = 1, y = 0}, [south] = {x = 0, y = 1}, [west] = {x = -1, y = 0},
}

-- The tiles a machine covers, counted from its top-left tile as it faces north: `size` across and `height` along (the same for a square one).
---@class bpgen.MachineTiles
---@field width integer
---@field height integer

-- Whether a tile is one of the tiles of a machine, counted from its top-left tile.
---@param tile {x: integer, y: integer}
---@param tiles bpgen.MachineTiles
---@return boolean
local function on_machine(tile, tiles)
  return tile.x >= 0 and tile.x < tiles.width and tile.y >= 0 and tile.y < tiles.height
end

-- How big a machine is, in words: "5 tiles on a side" for a square one, else its tiles across and along.
---@param tiles bpgen.MachineTiles
---@return string
local function size_text(tiles)
  if tiles.width == tiles.height then
    return string.format("%d tiles on a side", tiles.width)
  end
  return string.format("%d tiles across, %d along", tiles.width, tiles.height)
end

-- The tile of the pipe at a pipe connection of a machine, from its top-left tile, as it faces north. The game gives
-- a connection as the position, from the centre of the machine, of the tile OF THE MACHINE it is on, at its edge, and the way it
-- points (its own example is the assembling machine 2: `position = {0, -1}`, `direction = north`, so the connection is on the top
-- row, in the middle). The pipe stands on the tile beyond, outside the machine. `positions` has the position for each of the four
-- ways the machine can face, the one for north first. Nil for a connection that is not an ordinary one (an underground one, a
-- linked one).
---@param connection PipeConnectionDefinition
---@param tiles bpgen.MachineTiles
---@return {x: integer, y: integer}|nil
local function connection_tile(connection, tiles)
  if connection.connection_type ~= "normal" then
    return nil
  end
  local position = assert(connection.positions[1], "generator: the game does not give the position of a pipe connection of the machine")
  local step = assert(CONNECTION_STEPS[connection.direction], "generator: the game gives a pipe connection of the machine a direction other than north, east, south or west")
  local centre = position --[[@as {x: number, y: number}]] -- the API also allows the array form {x, y}, which the game does not give a connection
  local on = {x = math.floor(tiles.width / 2 + centre.x), y = math.floor(tiles.height / 2 + centre.y)}
  local beyond = {x = on.x + step.x, y = on.y + step.y}
  assert(on_machine(on, tiles) and not on_machine(beyond, tiles), string.format(
    "generator: a pipe connection of the machine is on the tile %d,%d and points to the tile %d,%d, which is not from a tile at the edge of the machine to one outside it (%s)",
    on.x, on.y, beyond.x, beyond.y, size_text(tiles)))
  return beyond
end

-- The fluid boxes of a machine as plain data: where the pipes of each connect, for the machine facing north. A machine that is not
-- square (a boiler) gives its height too.
---@param machine LuaEntityPrototype
---@param size integer  tiles across
---@param height? integer  tiles along; the same as `size` unless given
---@return bpgen.FluidBox[]
function fluid_boxes.read(machine, size, height)
  local covered = {width = size, height = height or size}
  local boxes = {}
  for _, box in ipairs(machine.fluidbox_prototypes) do
    local tiles = {}
    for _, connection in ipairs(box.pipe_connections) do
      tiles[#tiles + 1] = connection_tile(connection, covered)
    end
    boxes[#boxes + 1] = {production_type = box.production_type, tiles = tiles}
  end
  return boxes
end

return fluid_boxes
