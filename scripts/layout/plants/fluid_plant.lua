-- scripts/layout/plants/fluid_plant.lua
-- Machines that make an item from a fluid, with the machines that make the fluid: the chemical plants that make solid fuel from
-- petroleum gas, fed by the oil refineries that make the gas from crude oil. Pure, like scripts/layout/plants/fluid_row.lua, which draws the
-- machines that make the fluid (turned, so that they stand one under the other facing east).
--
-- The pipe that takes the fluid out of the machines that make it is the pipe that brings it in to the plants, which stand east of
-- it, facing west (the side that takes the fluid is the one that faces the pipe). Their east side is the output side of a column of
-- 3 x 3 machines, which `scripts/layout/output_side.lua` draws for these plants and for the assembling machines alike: the inserters that
-- drop the item on a belt that runs south beside them (the first plant of a pair has its inserter in its top row, the second in its
-- bottom row), the poles in the column of the inserters, and a belt that winds when each plant has two inserters or they go in twos.
-- A pole of the machines that make the fluid is wired to the poles of the plants (with a pole between them where a wire does not
-- reach). Drawn for two refineries (R) and three plants (C) with one inserter each, with a pipe =, a pole + and an inserter }, from
-- the north (the crude oil pipe at the column 1 goes up to the west edge above the blueprint, where it comes in, as
-- `scripts/layout/inputs/corner_entries.lua` has it):
--
--   x:   0 1  2 3 4 5 6   7  8 9 10  11 12
--
--        . =  [R R R R R] =  [C C C]  }  v
--        . =  [R R R R R] =  [C C C]  +  v
--        + =  [R R R R R] =  [C C C]  .  v
--        . =  [R R R R R] =  [C C C]  .  v
--        . =  [R R R R R] =  [C C C]  +  v
--        . =  [R R R R R] =  [C C C]  }  v
--        . =  [R R R R R] =  [C C C]  }  v
--        + =  [R R R R R] =  [C C C]  .  v
--        . =  [R R R R R] =  [C C C]  .  v
--        . .  [R R R R R] =  . . .    .  .
--
-- The machines that make the fluid have to take it in from the side that turns to the west when they are turned (see
-- `fluid_row.turn`), which puts the pipe that takes the fluid out on the east.
--
-- The fluid can be made by a block of several columns of machines instead of a row (`request.maker_block`: the oil blueprint of advanced oil
-- processing, scripts/layout/oil/cracking.lua, with the other oils cracked into petroleum gas). Its pipe that takes the fluid out, its easternmost, is the
-- pipe G beside the plants, which stand from the row its `product.first_row` says, so everything below is drawn that many rows lower (`plants.top`).
-- The water that comes in for the block is the water of the plants too: a pipe goes on east from where the water row of the block ends and down to
-- the pipes of the water beside the plants, so the water comes in once. The entries of the block (its water, its crude oil) are those of the plants.
--
-- A recipe that takes an item too (plastic bar: coal and petroleum gas) has a belt of the item on the west side of the plants, where
-- their pipe connections are, as the concrete columns have it (see scripts/layout.lua): from the pipe that takes the gas out (G) east
-- are a column where the underground pipes start (T), the belt that brings the item in (b), and a column of inserters next to the plants
-- (i). At each connection row of a plant an underground pipe goes from i, where its end opens east to the plant, under the belt to T, where
-- its end opens west to G. An inserter in a row of i that has no connection takes the item from the belt into the plant, and poles in T
-- power it: scripts/layout/input_side.lua draws that west side, the same as for the assembling machine that takes a fluid. The east side is as for
-- plants that take no item (an inserter and the belt the product leaves by). Drawn for plants with the connections at their top and
-- bottom rows (u is the end of an underground pipe, < an inserter that faces west):
--
--   G T b i  plants
--
--   = u v u  [C C C]     the connection at the top row
--   = + v <  [C C C]     the pole, the belt and the inserter
--   = u v u  [C C C]     the connection at the bottom row
--
-- A recipe that takes a second fluid, one that nothing makes in the blueprint (sulfur: petroleum gas and water), has two more
-- columns of pipes between that pipe (G) and the plants. A plant takes one fluid at its top row and the other at its bottom row, and
-- every second plant is mirrored, so that the bottom row of a plant and the top row of the next take the same fluid. The column next
-- to the plants (i) has a pipe at the rows of both, and the pipes of the fluid that comes in (W) are joined by a pipe to ground
-- (n: the end whose open side is north, s: the one whose open side is south) past those of the fluid the machines make, which
-- have a pipe beside them in the column (o) beside the pipe G, and so are joined to it. Drawn for three plants (the top row of
-- the first takes W), from the north, the fluid W coming in at the top of the column i:
--
--   x:   G o i  plants
--
--        = . W  [C C C]
--        = . n  [C C C]
--        = o o  [C C C]     the rows of the pipes o: the bottom of the first plant and the top of the second take the fluid
--        = o o  [C C C]     the machines make
--        = . s  [C C C]
--        = . W  [C C C]
--        = . W  [C C C]
--        = . n  [C C C]

local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local fluid_row = require("scripts.layout.plants.fluid_row")
local grid = require("scripts.core.grid")
local input_side = require("scripts.layout.input_side")
local layout = require("scripts.layout")
local corner_entries = require("scripts.layout.inputs.corner_entries")
local poles = require("scripts.layout.finishing.poles")
local output_side = require("scripts.layout.output_side")

local fluid_plant = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

-- Which way a plant faces so that the side that takes the fluid is on the west: west (a quarter counterclockwise from north) when
-- that side is above it as it faces north, east (a quarter clockwise) when it is under it.
---@param rows bpgen.FluidRows
---@param size integer
---@return defines.direction
local function facing_of(rows, size)
  assert(rows.inputs == -1 or rows.inputs == size, "fluid_plant: the connections of what the plants take are not above or under them")
  return rows.inputs == -1 and west or east
end

-- Where a tile outside a plant facing north is when the plant faces west or east: the tiles are counted from the top-left tile
-- of the plant, which is (0, 0).
---@param tile {x: integer, y: integer}
---@param size integer
---@param facing defines.direction
---@return {x: integer, y: integer}
local function turned(tile, size, facing)
  if facing == west then
    return {x = tile.y, y = size - 1 - tile.x}
  end
  return {x = size - 1 - tile.y, y = tile.x}
end

-- Where a tile outside a plant facing north is when the plant faces west or east (see `turned`), for the modules that lay out plants of their
-- own beside the machines of this one.
---@param tile {x: integer, y: integer}
---@param size integer
---@param facing defines.direction  west or east
---@return {x: integer, y: integer}
function fluid_plant.turn_tile(tile, size, facing)
  return turned(tile, size, facing)
end

-- The first and the last row, from the top of a plant, of the pipe connections of what it takes.
---@param plants table  `bpgen.FluidPlantBuild.plants`
---@param facing defines.direction
---@return integer first
---@return integer last
local function input_rows(plants, facing)
  ---@type integer|nil  set in the loop below (the check of the editor does not follow a loop)
  local first
  ---@type integer|nil
  local last
  for _, box in ipairs(plants.boxes) do
    for _, tile in ipairs(box.production_type == "input" and box.tiles or {}) do
      local at = turned(tile, plants.size, facing)
      assert(at.x == -1, "fluid_plant: a pipe connection of what the plants take is not on their west side")
      first, last = math.min(first or at.y, at.y), math.max(last or at.y, at.y)
    end
  end
  assert(first and last, "fluid_plant: the plants take no fluid")
  return first, last
end

-- The row from the top of a plant turned to face the way given, not mirrored, of the one pipe connection of a fluid box, or nil when
-- the box has not one, or it is not on the side that faces the pipes.
---@param box bpgen.FluidBox
---@param size integer
---@param facing defines.direction
---@return integer|nil
local function connection_row(box, size, facing)
  local at = #box.tiles == 1 and turned(box.tiles[1], size, facing)
  if at and at.x == -1 then
    return at.y
  end
  return nil
end

-- The row from the top of a plant, with the plant turned to face the way given and not mirrored, of the pipe connection of each of
-- its two fluid boxes that take a fluid, in the order of the boxes. Nil when the boxes are not two with one connection each, at the
-- top row and the bottom row of the side that faces the pipes (what a recipe with two fluids needs).
---@param boxes bpgen.FluidBox[]
---@param size integer
---@param plant_rows bpgen.FluidRows  the rows of the pipes of the plant, from `fluid_row.rows_of`: which way it faces comes of them
---@return integer[]|nil
function fluid_plant.two_input_rows(boxes, size, plant_rows)
  local facing, rows = facing_of(plant_rows, size), {}
  for _, box in ipairs(boxes) do
    if box.production_type == "input" then
      local row = connection_row(box, size, facing)
      if not row then
        return nil
      end
      rows[#rows + 1] = row
    end
  end
  if #rows == 2 and math.min(rows[1], rows[2]) == 0 and math.max(rows[1], rows[2]) == size - 1 then
    return rows
  end
  return nil
end

-- The row of the first plant: the top of the blueprint, unless a block that makes the fluid has its pipe start lower (`bpgen.FluidPlantBuild.plants.top`).
---@param plants table  `bpgen.FluidPlantBuild.plants`
---@return integer
local function top_of(plants)
  return plants.top or 0
end

-- The column of plants as the output side and the input side draw it: with the rows of a beacon after each pair of plants when the plants have beacons.
-- The pipes beside the plants stretch over those rows: the pipe that takes the fluid out of the machines that make it is filled in to the last
-- connection, and the pipes of the fluid that comes in beside plants that take two fluids run from the bottom row of a plant to the top row of the next.
---@param plants table  `bpgen.FluidPlantBuild.plants`
---@return bpgen.MachineColumn
local function plants_column(plants)
  return {
    first_row = top_of(plants), spacing = plants.size, size = plants.size, count = plants.count,
    pair_gap = plants.beacon and constants.BEACON_SIZE or nil,
  }
end

-- The plants, one under the other from the top, in a column, with a beacon after each pair when they have them. A plant is mirrored when
-- `mirrored(index)` says so (index from 0).
---@param entities bpgen.Entity[]
---@param plants table
---@param column integer  of the plants
---@param facing defines.direction
---@param mirrored? fun(index: integer): boolean
local function add_plants(entities, plants, column, facing, mirrored)
  local rows = plants_column(plants)
  for index = 0, plants.count - 1 do
    entity_list.append(entities, {
      name = plants.machine, recipe = plants.recipe, direction = facing, mirror = mirrored and mirrored(index) or nil,
      position = grid.position(column, output_side.machine_top(rows, index), plants.size, plants.size), items = plants.modules,
    })
  end
  if plants.beacon then
    output_side.add_beacons(entities, rows, plants.beacon, column)
  end
end

-- The pipes that are missing from the rows `first` to `last` of a column, and from the rows between that and the pipes already
-- there, so that the pipe is whole.
---@param entities bpgen.Entity[]
---@param pipe string
---@param column integer
---@param first integer
---@param last integer
local function fill_pipes(entities, pipe, column, first, last)
  local present = {}
  for _, entity in ipairs(entities) do
    local tile = entity.name == pipe and grid.top_left_tile(entity.position)
    if tile and tile.x == column then
      present[tile.y] = true
      first, last = math.min(first, tile.y) --[[@as integer]], math.max(last, tile.y) --[[@as integer]]
    end
  end
  for row = first, last do
    if not present[row] then
      entity_list.append(entities, {name = pipe, position = grid.position(column, row)})
    end
  end
end

-- A pipe in each of the rows `first` to `last` of a column.
---@param entities bpgen.Entity[]
---@param pipe string
---@param column integer
---@param first integer
---@param last integer
local function add_pipes(entities, pipe, column, first, last)
  for row = first, last do
    entity_list.append(entities, {name = pipe, position = grid.position(column, row)})
  end
end

-- The rows of the pipes at the connections that take the same fluid, the stretch `index` (from 0 to the number of plants): the
-- top row of the first plant alone, the bottom row of a plant with the top row of the next, and the bottom row of the last alone.
---@param plants table
---@param index integer
---@return integer first
---@return integer last
local function stretch_rows(plants, index)
  local rows = plants_column(plants)
  if index == 0 then
    return top_of(plants), top_of(plants)
  end
  local above = output_side.machine_top(rows, index - 1) + plants.size - 1 -- the bottom row of the plant above
  if index == plants.count then
    return above, above
  end
  return above, output_side.machine_top(rows, index) -- with a beacon between a pair, the rows of the beacon lie between the two
end

-- The pipes of the fluid that comes in and the fluid the machines make, in the two columns beside the plants (see the head of this
-- file): the stretches of an even index take the one that comes in. Gives the tile where the one that comes in enters.
---@param entities bpgen.Entity[]
---@param request bpgen.FluidPlantBuild
---@param column integer  of the pipe that takes the fluid out of the machines that make it
---@return {x: integer, y: integer}
local function add_two_fluid_pipes(entities, request, column)
  local plants, pipe, ground = request.plants, request.makers.pipe, request.pipe_to_ground
  assert(ground, "fluid_plant: no pipe to ground for the pipes of two fluids")
  assert(2 * plants.size - 3 <= request.underground_reach, "fluid_plant: a pipe to ground does not reach under the pipes of the other fluid")
  local outer, inner = column + 1, column + 2
  fill_pipes(entities, pipe, column, top_of(plants), output_side.end_row(plants_column(plants)) - 1)
  for index = 0, plants.count do
    local first, last = stretch_rows(plants, index)
    add_pipes(entities, pipe, inner, first, last)
    if index % 2 == 1 then
      add_pipes(entities, pipe, outer, first, last)
    else
      if index >= 2 then
        entity_list.append(entities, {name = ground, position = grid.position(inner, first - 1), direction = south})
      end
      if index + 2 <= plants.count then
        entity_list.append(entities, {name = ground, position = grid.position(inner, last + 1), direction = north})
      end
    end
  end
  return {x = inner, y = top_of(plants)}
end

-- What `output_side.add` is asked for the plants that make an item: the inserters beside each plant (one or two) that take the item out, their
-- poles and the belt they drop on, which winds when the plan says so. The same code as for the assembling machines (scripts/layout/output_side.lua).
---@param request bpgen.FluidPlantBuild
---@param inserter_column integer
---@return bpgen.OutputSideRequest
local function output_request(request, inserter_column)
  local plants, makers = request.plants, request.makers
  return {
    column = plants_column(plants),
    inserters = request.output_inserters or 1, winds = request.output_winds == true,
    inserter = request.output_inserter or request.inserter, belt = request.belt, pole = makers.pole, pole_reach = layout.pole_reach(makers.pole_supply_distance),
    pole_wire_distance = makers.pole_wire_distance, inserter_column = inserter_column,
  }
end

-- The rows from the top of a plant of the pipe connections of what it takes, turned to face the way given, once each, from the top.
---@param plants table  `bpgen.FluidPlantBuild.plants`
---@param facing defines.direction
---@return integer[]
local function connection_rows(plants, facing)
  local seen, rows = {}, {}
  for _, box in ipairs(plants.boxes) do
    for _, tile in ipairs(box.production_type == "input" and box.tiles or {}) do
      local row = turned(tile, plants.size, facing).y
      if not seen[row] then
        seen[row] = true
        rows[#rows + 1] = row
      end
    end
  end
  table.sort(rows)
  return rows
end

-- What `input_side.add` is asked for the plants that take an item too: the underground pipes that take the fluid under the belt to each
-- connection of each plant, the inserter that takes the item in and its pole. The same code as for the assembling machine that takes a
-- fluid (scripts/layout/input_side.lua).
---@param request bpgen.FluidPlantBuild
---@param column integer  of G, the pipe that takes the fluid out of the machines that make it
---@param facing defines.direction
---@return bpgen.InputSideRequest
local function input_request(request, column, facing)
  local plants, makers = request.plants, request.makers
  return {
    column = plants_column(plants),
    connections = connection_rows(plants, facing), inserters = 1,
    inserter = request.item_inserter or request.inserter, pipe_to_ground = assert(request.pipe_to_ground, "fluid_plant: plants that take an item and a fluid have an underground pipe"),
    pole = makers.pole, pole_reach = layout.pole_reach(makers.pole_supply_distance), pole_wire_distance = makers.pole_wire_distance,
    inserter_column = column + 3, tunnel_column = column + 1,
  }
end

-- The west side of plants that take an item too (see the head of this file): the belt that brings the item in and the input side of the
-- plants (`input_side.add`: the underground pipes under the belt, the inserter at each plant, the poles in the column T). Gives the poles.
---@param entities bpgen.Entity[]
---@param request bpgen.FluidPlantBuild
---@param column integer  of G, the pipe that takes the fluid out of the machines that make it
---@param facing defines.direction
---@return bpgen.Entity[]
local function add_item_side(entities, request, column, facing)
  local plants = request.plants
  assert(request.pipe_to_ground, "fluid_plant: no pipe to ground for the pipes under the belt of the item")
  local poles = input_side.add(entities, input_request(request, column, facing))
  for y = top_of(plants), output_side.end_row(plants_column(plants)) - 1 do
    entity_list.append(entities, {name = request.belt, position = grid.position(column + 2, y), direction = south})
  end
  return poles
end

-- The poles of the entities with the name.
---@param entities bpgen.Entity[]
---@param name string
---@return bpgen.Entity[]
local function poles_of(entities, name)
  local found = {}
  for _, entity in ipairs(entities) do
    if entity.name == name then
      found[#found + 1] = entity
    end
  end
  return found
end

-- Wires the top pole of the machines that make the fluid to the top pole of the plants (each group is wired inside already), with
-- poles between them where a wire does not reach. The top is where it is done because the tiles above the first row are free: the
-- nearest two poles of tall columns are in the middle, with the machines and pipes between them.
---@param entities bpgen.Entity[]
---@param request bpgen.FluidPlantBuild
---@param groups bpgen.Entity[][]  the poles of the machines that make the fluid and of the plants, from the top
---@param entry_poles bpgen.Entity[]  the poles of the pumps of the entries
local function join_poles(entities, request, groups, entry_poles)
  local sizes = {[request.plants.machine] = request.plants.size}
  for machine, size in pairs(request.maker_block and request.maker_block.sizes or {[request.makers.machine] = request.makers.size}) do
    sizes[machine] = size
  end
  for _, beacon in pairs({plants = request.plants.beacon, makers = request.makers.beacon}) do -- whichever the blueprint has
    sizes[beacon.name] = constants.BEACON_SIZE
  end
  local taken = grid.taken_tiles(entities, function(entity)
    local across = sizes[entity.name] or 1
    return across, across
  end)
  local firsts = {}
  for _, group in ipairs(groups) do
    firsts[#firsts + 1] = {group[1]}
  end
  for _, pole in ipairs(entry_poles) do
    firsts[#firsts + 1] = {pole}
  end
  poles.join(firsts, {
    entities = entities, taken = taken, pole = request.makers.pole, wire_distance = request.makers.pole_wire_distance,
  })
end

-- Where what comes in starts (see scripts/layout/inputs/corner_entries.lua): the pipe that brings the fluid to the machines that make it, the one of
-- the fluid that comes in beside the plants, if there is one, and the belt of the item the plants take, if they take one.
---@param request bpgen.FluidPlantBuild
---@param entries table  `fluid_plant.build_block`'s
---@param belt_column? integer  of the belt that brings the item in, for plants that take one
---@return bpgen.EntryStart[]
local function inlet_starts(request, entries, belt_column)
  local pipe = request.makers.pipe
  local starts = {{key = "input", x = entries.input.x, y = entries.input.y, name = pipe}}
  if entries.supplied then
    starts[#starts + 1] = {key = "supplied", x = entries.supplied.x, y = entries.supplied.y, name = pipe}
  end
  if belt_column then
    starts[#starts + 1] = {key = "items", x = belt_column, y = top_of(request.plants), name = request.belt, belt = true}
  end
  return starts
end

-- The water of a block that makes the fluid, to the pipes of the water beside the plants: a pipe goes on east along the row where the water of
-- the block crosses to its plants, from the tile after the end of it, and down the column where the water comes in beside the plants.
---@param entities bpgen.Entity[]
---@param pipe string
---@param water {x: integer, y: integer}  the end of the pipe of the block along that row
---@param supplied {x: integer, y: integer}  where the water comes in beside the plants, the top of the pipe down to it
local function join_water(entities, pipe, water, supplied)
  add_pipes(entities, pipe, supplied.x, water.y + 1, supplied.y - 1)
  for column = water.x + 1, supplied.x do
    entity_list.append(entities, {name = pipe, position = grid.position(column, water.y)})
  end
end

-- The plants and the pipes beside them, east of the pipe that takes the fluid out of the machines that make it (the column given).
-- Gives the column of the plants.
---@param entities bpgen.Entity[]
---@param entries table  `fluid_plant.build`'s: gets the entry of the fluid that comes in, for plants that take two
---@param request bpgen.FluidPlantBuild
---@param column integer
---@param facing defines.direction
---@return integer
local function add_plants_and_pipes(entities, entries, request, column, facing)
  local plants = request.plants
  local first, last = input_rows(plants, facing)
  if not plants.fluid_boxes then
    local plant_column = column + (request.item_input and 4 or 1)
    add_plants(entities, plants, plant_column, facing)
    fill_pipes(entities, request.makers.pipe, column, top_of(plants) + first, output_side.machine_top(plants_column(plants), plants.count - 1) + last)
    return plant_column
  end
  local rows = assert(fluid_plant.two_input_rows(plants.boxes, plants.size, plants.rows), "fluid_plant: the connections of what the plants take are not at their top and bottom rows")
  local source_on_top = rows[plants.fluid_boxes.source] == 0
  add_plants(entities, plants, column + 3, facing, function(index) return source_on_top == (index % 2 == 0) end)
  local supplied = add_two_fluid_pipes(entities, request, column)
  if entries.water then
    join_water(entities, request.makers.pipe, entries.water, supplied)
  else
    entries.supplied = supplied
  end
  return column + 3
end

-- The tile of the start with the key given, among those of a block that makes the fluid.
---@param block bpgen.PlantsBlock
---@param key string
---@return {x: integer, y: integer}
local function start_tile(block, key)
  for _, start in ipairs(block.starts) do
    if start.key == key then
      return {x = start.x, y = start.y}
    end
  end
  error("fluid_plant: the block that makes the fluid has no start " .. key)
end

-- The machines that make the fluid, drawn: a row of them, turned (see `fluid_row.turn`), or the block that makes it. Gives the entities, the tiles
-- where the pipes of what comes in start (for a block also where the water row of its plants ends: `water`), the groups of poles wired
-- inside, and the column of the pipe the fluid leaves by, which the plants stand beside. A block has the water first and the crude oil second
-- among its starts (see `cracking.build`).
---@param request bpgen.FluidPlantBuild
---@return bpgen.Entity[] entities
---@return table entries
---@return bpgen.Entity[][] groups
---@return integer column
local function add_makers(request)
  local block = request.maker_block
  if block then
    local entries = {input = start_tile(block, "second"), supplied = start_tile(block, "first"), water = block.product.water}
    local groups = {}
    for index, group in ipairs(block.pole_groups) do
      groups[index] = group
    end
    return block.entities, entries, groups, block.product.column
  end
  local makers = request.makers
  assert(makers.rows.inputs == makers.size, "fluid_plant: the machines that make the fluid have to take it in on the side that turns to the west")
  local entities, entries = fluid_row.build(makers)
  fluid_row.turn(entities, entries, makers.machine, makers.size, makers.beacon and makers.beacon.name or nil)
  return entities, entries, {poles_of(entities, makers.pole)}, entries.output.x
end

-- The blueprint of the machines that make the fluid (turned, see `fluid_row.build` and `fluid_row.turn`, or the block of `request.maker_block`)
-- and of the plants east of the pipe that takes the fluid out, with the inserters, the belts and the poles, numbered, with the blueprint
-- starting at its top-left tile (0, 0), but not the entries of what comes in, which `entries.starts` says (see scripts/layout/inputs/corner_entries.lua), and
-- not the joining of the groups of poles. For a blueprint made of several (see scripts/layout/plants/item_fluid_chain.lua), which does those.
---@param request bpgen.FluidPlantBuild
---@return {entities: bpgen.Entity[], entries: table, groups: bpgen.Entity[][], product_belt: {column: integer, last_row: integer}}
function fluid_plant.build_block(request)
  local plants = request.plants
  local entities, entries, groups, column = add_makers(request)
  local facing = facing_of(plants.rows, plants.size)
  local plant_column = add_plants_and_pipes(entities, entries, request, column, facing)
  local inserter_column = plant_column + plants.size
  entries.starts = inlet_starts(request, entries, request.item_input and column + 2 or nil)
  local plant_poles, belt_column = output_side.add(entities, output_request(request, inserter_column))
  groups[#groups + 1] = plant_poles
  if request.item_input then
    groups[#groups + 1] = add_item_side(entities, request, column, facing)
  end
  return {
    entities = entities, entries = entries, groups = groups,
    product_belt = {column = belt_column, last_row = output_side.end_row(plants_column(plants)) - 1},
  }
end

-- The entities of the machines that make the fluid and of the plants east of the pipe that takes the fluid out, with the inserters, the
-- belts, the poles and the entries of what comes in, numbered, with the blueprint starting at its top-left tile (0, 0). Gives the tiles
-- where the pipes of the machines that make the fluid start and end too: the plants take from the second.
---@param request bpgen.FluidPlantBuild
---@return bpgen.Entity[]
---@return {input: {x: integer, y: integer}, output?: {x: integer, y: integer}, supplied?: {x: integer, y: integer}, inlets: bpgen.EntryStart[]} entries  `supplied`: where the fluid that comes in beside the machines that make the fluid starts, for plants that take two (the water of a block, which they share); `inlets`: the entries of what comes in, at the west edge (keys "input", "supplied", "items"), see scripts/layout/inputs/corner_entries.lua
function fluid_plant.build(request)
  local block = fluid_plant.build_block(request)
  block.entries.inlets = corner_entries.add(block.entities, block.entries.starts, {pump = request.pump, pole = request.makers.pole})
  join_poles(block.entities, request, block.groups, corner_entries.poles_of(block.entries.inlets))
  return block.entities, block.entries
end

return fluid_plant
