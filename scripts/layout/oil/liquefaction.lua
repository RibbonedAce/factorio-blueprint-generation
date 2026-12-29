-- scripts/layout/oil/liquefaction.lua
-- The west part of the oil layout of coal liquefaction (scripts/layout/oil/cracking.lua draws the refineries and everything east of them as it does
-- for advanced oil processing): the boilers that make the steam, the belts that bring the coal, the pipes of steam and of heavy oil, and the
-- inserters that put the coal into the refineries. After the owner's hand-built blueprint. Pure, like scripts/layout.lua.
--
-- The recipe takes coal, heavy oil and steam, and makes more heavy oil than it takes, with light oil and petroleum gas. The refineries
-- stand as in the oil layout (facing east, every second one mirrored) with the connections of what they take on their west side: the
-- heavy oil in the first box, the steam in the second. A column of pipes of heavy oil runs along them, under the inserters and the
-- steam with underground pipes, and a row of pipes above the first refinery joins it to the heavy oil the refineries make (the layout
-- east of them has that), so that the heavy oil goes round: what the refineries make beyond what they take goes on to be cracked or to
-- go out, and the player brings the heavy oil only to start them. The coal comes in on one belt, which a splitter divides between the
-- boilers' belt and the refineries' belt. The refineries' belt goes under the pipes of steam (underground belts), and an inserter
-- at each refinery takes the coal from it where it comes out of the ground.
--
-- Drawn as spec/layout/oil/liquefaction_spec.lua draws it, the first twelve columns of two refineries (R, and r mirrored) and one boiler (B) from the
-- top left tile of the blueprint: = a pipe, w e t b the ends of an underground pipe (its opening faces west, east, north or south), v < the
-- belts, S the splitter, [ ] and n u the two ends of an underground belt that runs west and south, } an inserter and + a pole. The
-- water row is the first, and the row where the heavy oil goes round the third; the refineries and the boilers start in the fourth:
--
--   ..=w.v=...e=   the water down to the boilers, and east to the plants under everything; the entries: water, coal, heavy oil
--   ..=.SS=...+.   the splitter divides the coal: west to the boilers' belt, south to the refineries' belt
--   v]=[<v======   the boilers' belt goes under the pipe of the water; the heavy oil goes round above the refineries
--   v}BB.n=RRRRR
--   .+BB=.=RRRRR   a pole beside the inserters of the boilers; the pipe of steam from the boiler
--   ..BB=+tRRRRR   a pole in the belt's hop, and the pipe of heavy oil goes under what stands in its column
--   ....===RRRRR   the pipe of steam to the refinery, across the belt where it is underground
--   ....=u}RRRRR   the inserter in the last row of the first refinery; the belt comes out of the ground at it
--   ....=n}rrrrr   and the inserter in the first row of the second, which is mirrored
--   ....===rrrrr
--   ....=+brrrrr
--   ......=rrrrr
--
-- A refinery takes its coal from the belt in its last row (mirrored: first), the heavy oil in its second row (fourth) and the steam in
-- its fourth (second), so that a pair of them shares an underground pipe of heavy oil over the two inserters and the two pipes of steam
-- between them. One inserter for each refinery takes the coal in: a faster inserter, not more of them, is what takes it in faster. The
-- boilers stand one under the other from the first row of the refineries, as many as the steam takes, each with an inserter that takes
-- the fuel from the belt beside it, and their water goes from one to the next.

local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")
local pipes = require("scripts.layout.oil.cracking.pipes")

local liquefaction = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west
local pipe, underground, down, across = pipes.pipe, pipes.underground, pipes.down, pipes.across

-- The tile columns, from the west edge: the belt of the boilers, their inserters, the boilers (two columns), the pipe of steam, the belt of
-- the refineries and the pipes and inserters beside them, and the columns that the refineries move east by (the oil layout has the
-- water and the crude oil in the three before them).
local FUEL, FUEL_INSERTERS, BOILER, STEAM, COAL, BESIDE = 0, 1, 2, 4, 5, 6
liquefaction.SHIFT = 4
liquefaction.WATER, liquefaction.COAL, liquefaction.HEAVY = BOILER, COAL, BESIDE

-- The size of a boiler: three tiles across and two along as it faces north, so as it stands, facing east, two columns wide and three rows
-- tall (`BOILER_TILES` are the tiles it covers there, for what is drawn around it).
local BOILER_ACROSS, BOILER_ALONG = 3, 2
local BOILER_WIDTH, BOILER_HEIGHT = BOILER_ALONG, BOILER_ACROSS
liquefaction.BOILER_TILES = {width = BOILER_WIDTH, height = BOILER_HEIGHT}

-- The pipe connections of the boiler facing north (three tiles across, two along), in the order of its boxes, as the base game has them:
-- the water, a box for what goes in, whose two connections let it in and out at both ends of the bottom row (so the boilers one under the
-- other pass it on), and the steam, a box for what comes out, at the middle of the top row. The layout draws its pipes at these tiles,
-- turned to face east.
local BOILER_CONNECTIONS = "input -1,1; input 3,1; output 1,-1"

-- The most tiles an underground belt of the layout spans, from its entrance to its exit: the refineries' belt goes under the rows between its
-- two inserters, a refinery's rows less one.
---@param size integer  the rows of a refinery
---@return integer
function liquefaction.belt_reach(size)
  return size - 1
end

-- Whether a machine is the size and has the pipe connections of the boiler the layout draws.
---@param across integer|nil  tiles across, facing north
---@param along integer|nil  tiles along, facing north
---@param boxes bpgen.FluidBox[]
---@return boolean
function liquefaction.fits(across, along, boxes)
  local parts = {}
  for _, box in ipairs(boxes) do
    for _, tile in ipairs(box.tiles) do
      parts[#parts + 1] = string.format("%s %d,%d", box.production_type, tile.x, tile.y)
    end
  end
  return across == BOILER_ACROSS and along == BOILER_ALONG and table.concat(parts, "; ") == BOILER_CONNECTIONS
end

-- Where the layout starts, as the oil layout has it (see `bpgen.LiquefactionFrame`).
---@class bpgen.LiquefactionFrame
---@field top integer  the first row of the first refinery, and of the first boiler
---@field water_row integer  the row the water crosses to the plants along, its first tile above the boilers' water
---@field loop_row integer  the row above the first refinery, where the heavy oil goes round
---@field size integer  the rows of a refinery
---@field gap integer  the rows of a beacon after each pair of refineries, 0 without beacons

-- The top row of each refinery, from the first.
---@param frame bpgen.LiquefactionFrame
---@param count integer
---@return integer[]
local function tops_of(frame, count)
  local tops = {}
  for index = 1, count do
    tops[index] = frame.top + (index - 1) * frame.size + math.floor(index / 2) * frame.gap
  end
  return tops
end

-- The rows of a refinery's inputs and its coal inserter, from its top row. The heavy oil is the first box of the machine and the steam the
-- second: in the second and fourth row of a refinery that is not mirrored, the other way round in one that is, and the coal inserter
-- stands in the last row of the first and in the first row of the second, so that two of them are side by side.
---@param top integer
---@param mirrored boolean
---@return {heavy: integer, steam: integer, coal: integer}
local function rows_of(top, mirrored)
  if mirrored then
    return {heavy = top + 3, steam = top + 1, coal = top}
  end
  return {heavy = top + 1, steam = top + 3, coal = top + 4}
end

-- The rows of every refinery's inputs and coal inserter, from the first.
---@param tops integer[]
---@return {heavy: integer, steam: integer, coal: integer}[]
local function refinery_rows(tops)
  local found = {}
  for index, top in ipairs(tops) do
    found[index] = rows_of(top, index % 2 == 0)
  end
  return found
end

-- The water that goes down to the first boiler: the first row of the pipe is the one the water row of the layout starts with.
---@param draw bpgen.CrackingDraw
---@param frame bpgen.LiquefactionFrame
local function add_water(draw, frame)
  down(draw, BOILER, frame.water_row + 1, frame.top - 1)
end

-- What coal liquefaction needs of the build (the boilers, the belts and the inserters of its fuel and coal), which every layout that draws it has
-- (it is optional on `bpgen.CrackingBuild`, which the other layouts of the oils share).
---@param draw bpgen.CrackingDraw
---@return bpgen.LiquefactionBuild
local function liquefied_of(draw)
  return (assert(draw.build.liquefaction, "liquefaction: the layout of coal liquefaction has no data for it"))
end

-- The boilers one under the other from the first row, each with the inserter that takes its fuel from the belt beside it, in its first
-- row. Gives the first row of each.
---@param draw bpgen.CrackingDraw
---@param frame bpgen.LiquefactionFrame
---@return integer[] tops
local function add_boilers(draw, frame)
  local liquefied = liquefied_of(draw)
  local boilers = liquefied.boilers
  local tops = {}
  for index = 1, boilers.count do
    tops[index] = frame.top + (index - 1) * BOILER_HEIGHT
    entity_list.append(draw.entities, {
      name = boilers.machine, direction = east, position = grid.position(BOILER, tops[index], BOILER_WIDTH, BOILER_HEIGHT),
    })
    entity_list.append(draw.entities, {
      name = liquefied.fuel_inserter, position = grid.position(FUEL_INSERTERS, tops[index]), direction = west,
    })
  end
  return tops
end

-- One tile of belt, or of an underground belt (`kind` "input" or "output") that runs the way given.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param y integer
---@param direction defines.direction
---@param kind? "input"|"output"
local function belt(draw, x, y, direction, kind)
  local liquefied = liquefied_of(draw)
  entity_list.append(draw.entities, {
    name = kind and liquefied.underground or liquefied.belt, position = grid.position(x, y), direction = direction, type = kind,
  })
end

-- The belt of the boilers, down their column from the row after the splitter to their last inserter, and the hop that brings it there
-- from the splitter, under the pipe of water down to the first boiler.
---@param draw bpgen.CrackingDraw
---@param frame bpgen.LiquefactionFrame
---@param boiler_tops integer[]
local function add_fuel_belt(draw, frame, boiler_tops)
  local row = frame.water_row + 2
  belt(draw, STEAM, row, west)
  belt(draw, BOILER + 1, row, west, "input")
  belt(draw, FUEL_INSERTERS, row, west, "output")
  for at = row, boiler_tops[#boiler_tops] do
    belt(draw, FUEL, at, south)
  end
end

-- The entry belt's first tile, the splitter under it and the belt of the refineries from the splitter: an underground belt from the first
-- row of each refinery to the fifth, under the pipe of steam that crosses to it, and the next one starts in the row after.
---@param draw bpgen.CrackingDraw
---@param frame bpgen.LiquefactionFrame
---@param tops integer[]  of the refineries
local function add_coal_belt(draw, frame, tops)
  local row = frame.water_row + 1
  belt(draw, COAL, frame.water_row, south)
  entity_list.append(draw.entities, {
    name = liquefied_of(draw).splitter, position = grid.position(STEAM, row, 2, 1), direction = south,
  })
  belt(draw, COAL, row + 1, south)
  for index, top in ipairs(tops) do
    belt(draw, COAL, top, south, "input")
    belt(draw, COAL, top + frame.size - 1, south, "output")
    for at = top + frame.size, (tops[index + 1] or 0) - 1 do
      belt(draw, COAL, at, south) -- the rows of a beacon between a pair of refineries
    end
  end
end

-- The pipes of steam: one down the column west of the belt from the first boiler's outlet to the last row anything takes it in at, and a
-- pipe across the belt (which goes under it) and the column of the inserters to each refinery's steam connection.
---@param draw bpgen.CrackingDraw
---@param rows {heavy: integer, steam: integer, coal: integer}[]
---@param boiler_tops integer[]
local function add_steam(draw, rows, boiler_tops)
  local last = boiler_tops[#boiler_tops] + 1
  for _, found in ipairs(rows) do
    pipe(draw, COAL, found.steam)
    pipe(draw, BESIDE, found.steam)
    last = math.max(last, found.steam)
  end
  down(draw, STEAM, assert(boiler_tops[1], "liquefaction: the boilers have no first row") + 1, last)
end

-- The rows of the column of heavy oil that its underground pipes pass under: from the second row of the first refinery of a pair to the
-- second of the second, which are the two ends of one hop.
---@param tops integer[]
---@return table<integer, integer>  the row of the end that opens to the north of each hop, to the row of the end that opens to the south
local function hops_of(tops)
  local hops = {}
  for index = 1, #tops - 1, 2 do
    local first, second = assert(tops[index], "liquefaction: a refinery has no first row"), assert(tops[index + 1], "liquefaction: a refinery has no first row")
    hops[first + 2] = second + 2
  end
  return hops
end

-- The column of pipes of heavy oil beside the refineries, from the top row to the heavy oil input of the last: plain pipes but under the
-- inserters and the steam of each pair, where an underground pipe goes from the middle row of the first refinery to that of the second.
---@param draw bpgen.CrackingDraw
---@param rows {heavy: integer, steam: integer, coal: integer}[]
---@param tops integer[]
local function add_heavy(draw, rows, tops)
  local hops, under = hops_of(tops), {}
  for first, last in pairs(hops) do
    for row = first, last do
      under[row] = true
    end
    underground(draw, BESIDE, first, north)
    underground(draw, BESIDE, last, south)
  end
  for row = 0, rows[#rows].heavy do
    if not under[row] then
      pipe(draw, BESIDE, row)
    end
  end
end

-- The inserter of each refinery that takes the coal from the belt, from the west.
---@param draw bpgen.CrackingDraw
---@param rows {heavy: integer, steam: integer, coal: integer}[]
local function add_coal_inserters(draw, rows)
  for _, found in ipairs(rows) do
    entity_list.append(draw.entities, {
      name = liquefied_of(draw).coal_inserter, position = grid.position(BESIDE, found.coal), direction = west,
    })
  end
end

-- Everything west of the refineries: the water to the boilers, the boilers and their belt, the refineries' belt and the splitter that divides
-- the entry belt between the two, the pipes of steam and of heavy oil and the inserters of coal. The refineries and the poles are the
-- layout's.
---@param draw bpgen.CrackingDraw
---@param frame bpgen.LiquefactionFrame
function liquefaction.add_west(draw, frame)
  local tops = tops_of(frame, draw.build.source.count)
  local rows = refinery_rows(tops)
  add_water(draw, frame)
  local boiler_tops = add_boilers(draw, frame)
  add_fuel_belt(draw, frame, boiler_tops)
  add_coal_belt(draw, frame, tops)
  add_steam(draw, rows, boiler_tops)
  add_heavy(draw, rows, tops)
  add_coal_inserters(draw, rows)
end

-- The row of pipes above the first refinery that joins the pipe of heavy oil beside the refineries to the heavy oil they make: from that pipe
-- east to the column `to`, the pipe of the heavy oil east of the refineries, which the layout has from the top row of the plants.
---@param draw bpgen.CrackingDraw
---@param frame bpgen.LiquefactionFrame
---@param to integer
function liquefaction.add_loop(draw, frame, to)
  across(draw, frame.loop_row, BESIDE + 1, to)
end

-- A pole for each refinery in the middle row of its hop of the belt, which powers the inserter and the refinery, and one for each two
-- boilers under the first of them, which powers their two inserters. The first is the one of the first refinery.
---@param draw bpgen.CrackingDraw
---@param pole fun(draw: bpgen.CrackingDraw, x: integer, y: integer)
---@param frame bpgen.LiquefactionFrame
function liquefaction.add_poles(draw, pole, frame)
  for _, top in ipairs(tops_of(frame, draw.build.source.count)) do
    pole(draw, COAL, top + 2)
  end
  for index = 1, liquefied_of(draw).boilers.count, 2 do
    pole(draw, FUEL_INSERTERS, frame.top + (index - 1) * BOILER_HEIGHT + 1)
  end
end

-- The tiles where what comes in starts, above the layout: the water, the heavy oil that starts the refineries and the belt of coal.
---@param frame bpgen.LiquefactionFrame
---@return {first: {x: integer, y: integer}, second: {x: integer, y: integer}, items: {x: integer, y: integer}}
function liquefaction.entries(frame)
  return {
    first = {x = BOILER, y = frame.water_row}, second = {x = BESIDE, y = frame.water_row}, items = {x = COAL, y = frame.water_row},
  }
end

return liquefaction
