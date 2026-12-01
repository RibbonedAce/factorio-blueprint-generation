-- scripts/cracking.lua
-- A source of fluids, the cracking of its other fluids, and the pipes between them: the oil refineries of advanced oil processing,
-- with the chemical plants that crack heavy oil into light oil or light oil into petroleum gas, and, for heavy and light oil, the
-- plants of the leftover, which turn the petroleum gas into solid fuel (see scripts/leftovers.lua). A layout for each of the three
-- fluids (`cracking.LAYOUTS`), after the owner's hand-built blueprints of petroleum gas and heavy oil (for two refineries and four
-- plants of each column), repeated for as many machines as asked for. Pure, like scripts/layout.lua.
--
-- The refineries stand one under the other facing east, every second one mirrored, so that the water of two of them and then their
-- crude oil come in next to each other. The plants of each cracking stand one under the other facing west, every second one
-- mirrored the same way. From the west the columns are: the water that comes in, short pipes from it to the connections
-- (and the poles), the connections of what the refineries take (water and crude oil in turn), the refineries (R), the connections of
-- what they give (heavy oil, light oil and petroleum gas in turn), the pipe of light oil, a free column, then for each cracking a
-- pipe of the fluid it cracks, a column of short pipes and poles, the connections of its plants (water and the fluid it cracks in
-- turn), its plants (H and L) and the pipe of what it makes, which is the first pipe of the next cracking. Where pipes of two fluids
-- would touch, an underground pipe carries one past the other, and one end of an underground pipe, with no partner, keeps a pipe
-- apart from the next tile. Water crosses to the plants along a row of its own above them; the light oil of the refineries joins
-- the light oil of the first cracking along a row below every column, and the petroleum gas goes out along a row below that one, to
-- the bottom right corner. Drawn for two refineries and four plants of each cracking, from the head of the water (= a pipe, n s e w
-- the end of an underground pipe open on that side, + a pole):
--
--   =wn...e=============....   water crosses to the plants; crude oil comes in from above at the end open to the north (n)
--   =............n.....n....
--   =.....+....===HHH===LLL=   the first plants of the crackings start a row above the first refinery
--   =..RRRRR====.sHHH=.sLLL=
--   ===RRRRR.s.=.=HHH=.=LLL=
--   ... (see DEVELOPMENT.md for the whole)
--
-- Every column repeats: the refineries every 5 rows, their pipes every 10 (a pair of refineries); the plants every 3 rows, their
-- pipes every 6.
--
-- For light oil, the one cracking is that of the heavy oil, which stands where the first cracking of petroleum gas does; its light
-- oil meets that of the refineries along the row at the bottom and goes out below the rows. The petroleum gas goes along the lower row
-- to a pipe of its own, a column away, beside the plants of the leftover east of it.
--
-- For heavy oil, it is what the blueprint makes: it goes east to a pipe of its own beside that of the light oil, which goes down
-- under the rows at the bottom and out below them. The one cracking, of the light oil, stands a column further east, its pipe of light
-- oil coming up from the row at the bottom, and the plants of the leftover stand east of the pipe of petroleum gas that it makes and
-- the refineries send there along the bottom row.
--
-- With a consumer (lubricant, of heavy oil), the heavy oil does not go out: from where it would, it goes along a row to the
-- consumer's plants at the east end, which face west beside a pipe of it, under the leftover's output side and chests on the way;
-- what they make goes out at the bottom by a pipe along their other side.

local constants = require("scripts.constants")
local entity_list = require("scripts.entity_list")
local grid = require("scripts.grid")
local layout = require("scripts.layout")
local leftovers = require("scripts.leftovers")

local cracking = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

local SOURCE_SIZE, PLANT_SIZE = 5, 3

-- The tile columns, from the west edge. HEAVY_OUT is the pipe of the heavy oil of the layout that makes it.
local WATER, STUB, SOURCE_IN, SOURCE, SOURCE_OUT, LIGHT, HEAVY_OUT = 0, 1, 2, 3, 8, 9, 10
local BRIDGE, FEED, PLANTS, MADE = 1, 2, 3, 6 -- from the trunk of a cracking

-- What each layout draws, by the box of the source's fluid that it makes (1 heavy oil, 2 light oil, 3 petroleum gas).
---@class bpgen.CrackingShape
---@field cracks integer[]  the boxes of the fluids its crackings take, in order; each makes the fluid of the next box
---@field trunks integer[]  the column of the first pipe of each cracking, which is the pipe of what the one before it makes
---@field light_to integer  the column of the pipe that the row of the light oil joins
---@field gas_to integer  the column of the pipe that the row of the petroleum gas joins
---@field leftover? integer  the west column of the plants of the leftover; nil without one
---@field consumer? integer  the column of the pipe beside a consumer's plants, east of the leftover's chests; nil with no place for one
---@field outlet? integer  the column of the pipe that takes the fluid out east, for a block of another blueprint; nil with no such way out
---@field outlet_from? integer  the first column of the row to that pipe, east of where the fluid would go out

---@type table<integer, bpgen.CrackingShape>
cracking.LAYOUTS = {
  [1] = {cracks = {2}, trunks = {12}, light_to = 12, gas_to = 18, leftover = 19, consumer = 28, outlet = 28, outlet_from = 11},
  [2] = {cracks = {1}, trunks = {11}, light_to = 17, gas_to = 19, leftover = 20, outlet = 29, outlet_from = 18},
  [3] = {cracks = {1, 2}, trunks = {11, 17}, light_to = 17, gas_to = 23},
}

-- The tile rows: the water that crosses to the plants, the first row of the plants and of the refineries.
local WATER_ROW, PLANT_TOP, SOURCE_TOP = 0, 2, 3

-- The pole above the first refinery that joins the poles of the refineries to those of the first cracking.
local TOP_POLE = {x = 6, y = 2}

-- The most rows a network of pipes takes beyond those of the machines it runs along (the entries above them, the rows below them):
-- a network spans the rows of its machines and these at the most.
cracking.PIPE_ROWS = 7

-- The pipe connections of each machine facing north, in the order of its boxes, as the base game has them (the layout draws pipes
-- at these tiles, turned and mirrored).
local SHAPES = {
  source = {size = SOURCE_SIZE, connections = "input 1,5; input 3,5; output 0,-1; output 2,-1; output 4,-1"},
  plant = {size = PLANT_SIZE, connections = "input 0,-1; input 2,-1; output 0,3; output 2,3"},
}

-- Whether a machine has the size and the pipe connections of a shape the layout draws.
---@param shape "source"|"plant"
---@param size integer|nil
---@param boxes bpgen.FluidBox[]
---@return boolean
function cracking.fits(shape, size, boxes)
  local parts = {}
  for _, box in ipairs(boxes) do
    for _, tile in ipairs(box.tiles) do
      parts[#parts + 1] = string.format("%s %d,%d", box.production_type, tile.x, tile.y)
    end
  end
  return size == SHAPES[shape].size and table.concat(parts, "; ") == SHAPES[shape].connections
end

---@class bpgen.CrackingDraw  what the parts of the layout draw with
---@field entities bpgen.Entity[]
---@field poles bpgen.Entity[]
---@field build bpgen.CrackingBuild
---@field shape bpgen.CrackingShape  the layout of the product asked for

-- A pipe on one tile.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param y integer
local function pipe(draw, x, y)
  entity_list.append(draw.entities, {name = draw.build.pipe, position = grid.position(x, y)})
end

-- One end of an underground pipe, open on the side given.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param y integer
---@param direction defines.direction
local function underground(draw, x, y, direction)
  entity_list.append(draw.entities, {name = draw.build.pipe_to_ground, position = grid.position(x, y), direction = direction})
end

-- A run of pipes down a column, from row `first` to row `last`.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param first integer
---@param last integer
local function down(draw, x, first, last)
  for y = first, last do
    pipe(draw, x, y)
  end
end

-- A run of pipes east along a row, from column `first` to column `last`.
---@param draw bpgen.CrackingDraw
---@param y integer
---@param first integer
---@param last integer
local function across(draw, y, first, last)
  for x = first, last do
    pipe(draw, x, y)
  end
end

-- Stops unless an underground pipe spans from its end at the row `entrance` to its other end at the row `exit` below.
---@param entrance integer
---@param exit integer
local function assert_spans(entrance, exit)
  local gap = exit - entrance
  assert(gap >= 1 and gap < constants.PIPE_REACH, "cracking: no underground pipe spans from one of these ends to the other")
end

-- Pipes of one fluid down a column that passes the pipes of others: each run comes up between an end of an underground pipe above it
-- and one below it, which joins it to the next run under whatever lies between. The first run is joined to the end of an underground
-- pipe on the row `after`, when there is one above it (where it comes down from). Gives the row of the last end drawn, or `after`
-- when there is no run.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param runs {from: integer, to: integer}[]  from the top
---@param after integer|nil
---@return integer|nil
local function dips(draw, x, runs, after)
  for _, run in ipairs(runs) do
    if after then
      assert_spans(after, run.from - 1)
    end
    underground(draw, x, run.from - 1, south)
    down(draw, x, run.from, run.to)
    after = run.to + 1
    underground(draw, x, after, north)
  end
  return after
end

-- Pipes as `dips` draws them, and on down to the row `bottom`. Where one underground pipe cannot span so far (a column of plants much
-- taller than the refineries), they come up on the way, on none of the rows `avoid`, where another pipe comes up beside them. Gives
-- the rows they come up on. With no run and no row `after`, there is nothing to draw them from.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param runs {from: integer, to: integer}[]
---@param bottom integer
---@param avoid table<integer, true>
---@param after integer|nil
---@return table<integer, true>
local function dips_to(draw, x, runs, bottom, avoid, after)
  after = assert(dips(draw, x, runs, after), "cracking: no pipe to take down to the bottom row")
  local up = {}
  while bottom - 1 - after >= constants.PIPE_REACH do
    local row = math.min(after + constants.PIPE_REACH - 1, bottom - 3)
    while avoid[row] do
      row = row - 1
    end
    dips(draw, x, {{from = row, to = row}}, after)
    after, up[row] = row + 1, true
  end
  assert_spans(after, bottom - 1)
  underground(draw, x, bottom - 1, south)
  return up
end

-- The rows of a list put together into runs: the first `lead` rows alone, then two to a run (rows of a pair of machines that come
-- next to each other).
---@param rows integer[]  from the top
---@param lead integer  0 or 1
---@return {from: integer, to: integer}[]
local function runs_of(rows, lead)
  local runs = {}
  for index, row in ipairs(rows) do
    if index > lead and (index - lead) % 2 == 0 then
      runs[#runs].to = row
    else
      runs[#runs + 1] = {from = row, to = row}
    end
  end
  return runs
end

-- The rows of a refinery's connections, from the top of the blueprint: refineries are mirrored in turn from the second.
---@param index integer  from 0
---@return {water: integer, crude: integer, heavy: integer, light: integer, gas: integer}
local function source_rows(index)
  local top, mirrored = SOURCE_TOP + index * SOURCE_SIZE, index % 2 == 1
  local function at(plain, flipped)
    return top + (mirrored and flipped or plain)
  end
  return {water = at(1, 3), crude = at(3, 1), heavy = at(0, 4), light = at(2, 2), gas = at(4, 0)}
end

-- The rows of a plant's connections of what it takes: the water and the fluid it cracks.
---@param index integer  from 0
---@return integer water
---@return integer oil
local function plant_rows(index)
  local top = PLANT_TOP + index * PLANT_SIZE
  if index % 2 == 1 then
    return top, top + PLANT_SIZE - 1
  end
  return top + PLANT_SIZE - 1, top
end

-- Each kind of connection of the refineries, by its name, as a list of rows from the top.
---@param count integer
---@return table<string, integer[]>
local function source_connections(count)
  local found = {water = {}, crude = {}, heavy = {}, light = {}, gas = {}}
  for index = 0, count - 1 do
    for name, row in pairs(source_rows(index)) do
      found[name][index + 1] = row
    end
  end
  return found
end

-- The bottom row of a column of machines.
---@param top integer
---@param size integer
---@param count integer
---@return integer
local function bottom_of(top, size, count)
  return top + size * count - 1
end

-- The two rows below every column: where the light oil of the refineries goes to the cracking that takes it, and where the petroleum
-- gas goes along (to where it goes out, or to the plants of the leftover).
---@param build bpgen.CrackingBuild
---@return integer light
---@return integer gas
local function bottom_rows(build)
  local lowest = bottom_of(SOURCE_TOP, SOURCE_SIZE, build.source.count)
  for _, step in ipairs(build.steps) do
    lowest = math.max(lowest, bottom_of(PLANT_TOP, PLANT_SIZE, step.count))
  end
  if build.leftover then
    lowest = math.max(lowest, bottom_of(PLANT_TOP, PLANT_SIZE, build.leftover.count))
  end
  if build.consumer then
    lowest = math.max(lowest, bottom_of(PLANT_TOP, PLANT_SIZE, build.consumer.count))
  end
  return lowest + 2, lowest + 4
end

-- The machines of a column, from the first row, facing the way given, every second one mirrored unless the place says none is.
---@param draw bpgen.CrackingDraw
---@param machines bpgen.CrackingMachines
---@param place {x: integer, y: integer, size: integer, facing: defines.direction, unmirrored?: boolean}
local function add_machines(draw, machines, place)
  for index = 0, machines.count - 1 do
    local mirrored = not place.unmirrored and index % 2 == 1
    entity_list.append(draw.entities, {
      name = machines.machine, recipe = machines.recipe, direction = place.facing, mirror = mirrored or nil, items = machines.modules,
      position = grid.position(place.x, place.y + index * place.size, place.size, place.size),
    })
  end
end

-- What comes in: the water along the top, down its own column to the refineries and over to the plants, and the crude oil by the
-- connections of the refineries.
---@param draw bpgen.CrackingDraw
---@param rows table<string, integer[]>  of the refineries' connections
local function add_inputs(draw, rows)
  local water, crude = runs_of(rows.water, 1), runs_of(rows.crude, 0)
  pipe(draw, WATER, WATER_ROW)
  underground(draw, STUB, WATER_ROW, west)
  underground(draw, SOURCE_OUT - 2, WATER_ROW, east)
  across(draw, WATER_ROW, SOURCE_OUT - 1, draw.shape.trunks[#draw.shape.trunks] + FEED)
  down(draw, WATER, WATER_ROW + 1, water[#water].from)
  for _, run in ipairs(water) do
    pipe(draw, STUB, run.from)
    down(draw, SOURCE_IN, run.from, run.to)
  end
  underground(draw, SOURCE_IN, WATER_ROW, north) -- where the crude oil comes in
  dips(draw, SOURCE_IN, crude, WATER_ROW)
end

-- The pipes of what the refineries give: the heavy oil east, toward the first cracking or the pipe of its own, the light oil to its
-- own column and down to the bottom row, the petroleum gas down to the bottom row, below that of the light oil. Gives the rows the
-- pipe of light oil comes up on below the refineries.
---@param draw bpgen.CrackingDraw
---@param rows table<string, integer[]>
---@param light_row integer
---@param gas_row integer  below `light_row`
---@return table<integer, true>
local function add_source_outputs(draw, rows, light_row, gas_row)
  local heavy_to = draw.build.product_box == 1 and HEAVY_OUT or draw.shape.trunks[1]
  for _, row in ipairs(rows.heavy) do
    across(draw, row, SOURCE_OUT, heavy_to - 1)
  end
  local light = {}
  for index, row in ipairs(rows.light) do
    pipe(draw, SOURCE_OUT, row)
    light[index] = {from = row, to = row}
  end
  local gas_up = dips_to(draw, SOURCE_OUT, runs_of(rows.gas, 0), gas_row, {})
  return dips_to(draw, LIGHT, light, light_row, gas_up)
end

-- The heavy oil that the first cracking takes (of the layouts that do not make it): its pipe, from the top of the plants down to the
-- last heavy oil of the refineries and the last of the cracking's connections that takes it.
---@param draw bpgen.CrackingDraw
---@param rows integer[]  of the heavy oil of the refineries
local function add_heavy_to_cracking(draw, rows)
  local plants = draw.build.steps[1].count
  local last = bottom_of(PLANT_TOP, PLANT_SIZE, plants)
  last = last - (plants % 2 == 1 and PLANT_SIZE - 1 or 0) -- the oil row of the last plant
  down(draw, draw.shape.trunks[1], PLANT_TOP, math.max(rows[#rows], last))
end

-- The heavy oil of the layout that makes it: its pipe goes down from the refineries under the rows at the bottom and comes out below
-- them. And the pipe of light oil that the cracking takes, up from the bottom row beside its plants.
---@param draw bpgen.CrackingDraw
---@param rows integer[]  of the heavy oil of the refineries
---@param light_up table<integer, true>  where the pipe of light oil beside it comes up
---@param light_row integer
---@param gas_row integer
local function add_heavy_out(draw, rows, light_up, light_row, gas_row)
  local avoid = {}
  for row in pairs(light_up) do
    avoid[row] = true
  end
  for _, bottom in ipairs({light_row, gas_row}) do
    avoid[bottom - 1], avoid[bottom], avoid[bottom + 1] = true, true, true
  end
  local runs = runs_of(rows, 1)
  local first = table.remove(runs, 1)
  down(draw, HEAVY_OUT, first.from, first.to)
  underground(draw, HEAVY_OUT, first.to + 1, north)
  local exit = gas_row + 2
  dips_to(draw, HEAVY_OUT, runs, exit, avoid, first.to + 1)
  pipe(draw, HEAVY_OUT, exit)
  down(draw, draw.shape.trunks[1], PLANT_TOP, light_row)
end

-- The pipe at the east end that the fluid the blueprint makes comes to along the row `row` below every column, from the column `from`,
-- where it comes out of the layout: under the leftover's belt and chests, which the player may take on south.
---@param draw bpgen.CrackingDraw
---@param row integer
---@param from integer
---@param trunk integer  the column of the pipe
local function add_outlet(draw, row, from, trunk)
  local under = draw.shape.leftover + PLANT_SIZE - 1 -- the east column of the leftover's plants, west of its output side
  across(draw, row, from, under - 1)
  underground(draw, under, row, west)
  assert_spans(under, trunk - 1)
  underground(draw, trunk - 1, row, east)
  down(draw, trunk, PLANT_TOP, row)
end

-- The consumer's plants at the east end, facing west beside the pipe of what the layout makes (see `add_outlet`), and the pipe of what
-- the plants make, which goes out at the bottom.
---@param draw bpgen.CrackingDraw
---@param row integer
local function add_consumer(draw, row)
  local trunk = draw.shape.consumer
  add_outlet(draw, row, HEAVY_OUT + 1, trunk)
  add_machines(draw, draw.build.consumer, {x = trunk + 1, y = PLANT_TOP, size = PLANT_SIZE, facing = west, unmirrored = true})
  down(draw, trunk + 1 + PLANT_SIZE, PLANT_TOP, row)
end

-- The end of the layout that makes light oil: it goes out below the rows at the bottom, from the foot of the pipe it is cracked into,
-- under the row of the petroleum gas; and the pipe of petroleum gas beside the plants of the leftover.
---@param draw bpgen.CrackingDraw
---@param light_row integer
---@param gas_row integer
local function add_light_out(draw, light_row, gas_row)
  local light = draw.shape.light_to
  underground(draw, light, light_row + 1, north)
  underground(draw, light, gas_row + 1, south)
  pipe(draw, light, gas_row + 2)
  down(draw, draw.shape.gas_to, PLANT_TOP, gas_row)
end

-- What stands at the end of the fluid the blueprint makes: the way out of light oil below the rows, then a consumer's plants, or the
-- pipe east of everything that another blueprint takes the fluid from.
---@param draw bpgen.CrackingDraw
---@param light_row integer
---@param gas_row integer
local function add_ends(draw, light_row, gas_row)
  if draw.build.product_box == 2 then
    add_light_out(draw, light_row, gas_row)
  end
  if draw.build.consumer then
    add_consumer(draw, gas_row + 2)
  elseif draw.build.outlet then
    add_outlet(draw, gas_row + 2, draw.shape.outlet_from, draw.shape.outlet)
  end
end

-- The pipe a block sends its fluid out by, its easternmost: the one east of a consumer's plants, else the outlet.
---@param build bpgen.CrackingBuild  of a block
---@param shape bpgen.CrackingShape
---@return {column: integer, last_row: integer, fluid: boolean}
local function product_of(build, shape)
  local column = build.consumer and shape.consumer + 1 + PLANT_SIZE or shape.outlet
  local _, gas_row = bottom_rows(build)
  return {column = column, last_row = gas_row + 2, fluid = true}
end

-- One cracking, whose trunk is at the column `trunk`: its plants, the pipes of what they take, and the pipe of what they make, down
-- to the row `made_to`.
---@param draw bpgen.CrackingDraw
---@param step bpgen.CrackingMachines
---@param trunk integer
---@param made_to integer
local function add_step(draw, step, trunk, made_to)
  local water, oil = {}, {}
  for index = 0, step.count - 1 do
    water[index + 1], oil[index + 1] = plant_rows(index)
  end
  for _, row in ipairs(oil) do
    pipe(draw, trunk + BRIDGE, row)
    pipe(draw, trunk + FEED, row)
  end
  underground(draw, trunk + FEED, WATER_ROW + 1, north)
  dips(draw, trunk + FEED, runs_of(water, 0), WATER_ROW + 1)
  add_machines(draw, step, {x = trunk + PLANTS, y = PLANT_TOP, size = PLANT_SIZE, facing = west})
  down(draw, trunk + MADE, PLANT_TOP, made_to)
end

-- A pole at a tile, noted among the poles to wire.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param y integer
local function pole(draw, x, y)
  draw.poles[#draw.poles + 1] = entity_list.append(draw.entities, {name = draw.build.pole, position = grid.position(x, y)})
end

-- A pole for each pair of plants of a column, in the column given, in the middle of their rows, moved up to the last row of a plant
-- that is alone at the end.
---@param draw bpgen.CrackingDraw
---@param column integer
---@param count integer  of the plants
local function add_plant_poles(draw, column, count)
  local last = bottom_of(PLANT_TOP, PLANT_SIZE, count)
  for index = 0, math.ceil(count / 2) - 1 do
    pole(draw, column, math.min(PLANT_TOP + 4 + 2 * PLANT_SIZE * index, last))
  end
end

-- A pole for each pair of machines of a column, beside it: below a pair of refineries, and beside a pair of plants (those of a
-- consumer west of its pipe).
---@param draw bpgen.CrackingDraw
local function add_poles(draw)
  pole(draw, TOP_POLE.x, TOP_POLE.y)
  for index = 0, math.ceil(draw.build.source.count / 2) - 1 do
    pole(draw, STUB, SOURCE_TOP + 6 + 2 * SOURCE_SIZE * index)
  end
  for position, step in ipairs(draw.build.steps) do
    add_plant_poles(draw, draw.shape.trunks[position] + BRIDGE, step.count)
  end
  if draw.build.consumer then
    add_plant_poles(draw, draw.shape.consumer - 1, draw.build.consumer.count)
  end
end

-- The poles of the layout as groups wired inside, for `poles.join` to wire together: each pole on its own, but the first two, the one
-- above the first refinery and the one beside the first pair of refineries, wired here when a wire reaches from one to the other.
-- (`poles.join` keeps its wires a little under that and would put another pole between them.)
---@param own bpgen.Entity[]  in the order `add_poles` makes them
---@param wire_distance number
---@return bpgen.Entity[][]
local function groups_of(own, wire_distance)
  local groups = {}
  for index, entity in ipairs(own) do
    groups[index] = {entity}
  end
  local above, beside = own[1], own[2]
  local dx, dy = above.position.x - beside.position.x, above.position.y - beside.position.y
  if math.sqrt(dx * dx + dy * dy) <= wire_distance then
    layout.connect_poles(above, beside)
    groups[1] = {above, beside}
    table.remove(groups, 2)
  end
  return groups
end

-- The crackings, each making into the row of the light oil or into that of the petroleum gas.
---@param draw bpgen.CrackingDraw
---@param light_row integer
---@param gas_row integer
local function add_crackings(draw, light_row, gas_row)
  for position, step in ipairs(draw.build.steps) do
    local makes_light = draw.shape.cracks[position] == 1 -- a cracking of heavy oil
    add_step(draw, step, draw.shape.trunks[position], makes_light and light_row or gas_row)
  end
end

-- The source, the pipes of what comes in and of what the source gives, and the crackings, with the rows at the bottom.
---@param draw bpgen.CrackingDraw
local function add_columns(draw)
  local build, shape = draw.build, draw.shape
  local rows = source_connections(build.source.count)
  local light_row, gas_row = bottom_rows(build)
  add_inputs(draw, rows)
  add_machines(draw, build.source, {x = SOURCE, y = SOURCE_TOP, size = SOURCE_SIZE, facing = east})
  local light_up = add_source_outputs(draw, rows, light_row, gas_row)
  if build.product_box == 1 then
    add_heavy_out(draw, rows.heavy, light_up, light_row, gas_row)
  else
    add_heavy_to_cracking(draw, rows.heavy)
  end
  add_crackings(draw, light_row, gas_row)
  across(draw, light_row, LIGHT, shape.light_to - 1)
  across(draw, gas_row, SOURCE_OUT, shape.gas_to - 1)
  add_ends(draw, light_row, gas_row)
end

-- The plants of the leftover, beside the pipe of petroleum gas that the layout brings them, with their output side. Adds their pole
-- groups to `groups`.
---@param draw bpgen.CrackingDraw
---@param groups bpgen.Entity[][]
local function add_leftover(draw, groups)
  local place = {x = draw.shape.leftover, y = PLANT_TOP, pole = draw.build.pole, pole_wire_distance = draw.build.pole_wire_distance}
  for _, group in ipairs(leftovers.add(draw.entities, draw.build.leftover --[[@as bpgen.LeftoverBuild]], place)) do
    groups[#groups + 1] = group
  end
end

-- The entities of the layout, numbered, its first tile column the water's and its first row the one the water crosses along. Gives
-- too the tiles where the player's pipes come down to what comes in (`first` the water, `second` the crude oil, above them) and the
-- groups of poles to wire together. The petroleum gas goes out of the bottom right corner; the light and the heavy oil go out below
-- the rows at the bottom, what a consumer makes at the bottom of its pipe at the east end, and the item of the leftover into chests
-- at the end of its belt, or out at the south end.
---@param build bpgen.CrackingBuild
---@return bpgen.Entity[] entities
---@return {first: {x: integer, y: integer}, second: {x: integer, y: integer}} entries
---@return bpgen.Entity[][] pole_groups
---@return {column: integer, last_row: integer, fluid: boolean}|nil product  of a block (`outlet`): the pipe it sends its fluid out by
function cracking.build(build)
  local shape = assert(cracking.LAYOUTS[build.product_box], "cracking: no layout makes the fluid of that box of the source")
  assert(#build.steps == #shape.cracks and (build.leftover ~= nil) == (shape.leftover ~= nil) and build.source.count >= 1,
    "cracking: the crackings or the leftover are not those of the layout, or its source has no machine")
  assert(not build.consumer or shape.consumer, "cracking: the layout has no place for a consumer")
  assert(not build.outlet or shape.outlet, "cracking: the layout cannot be a block that makes a fluid")
  local draw = {entities = {}, poles = {}, build = build, shape = shape}
  add_columns(draw)
  add_poles(draw)
  local groups = groups_of(draw.poles, build.pole_wire_distance)
  if build.leftover then
    add_leftover(draw, groups)
  end
  local entries = {first = {x = WATER, y = WATER_ROW}, second = {x = SOURCE_IN, y = WATER_ROW}}
  return draw.entities, entries, groups, build.outlet and product_of(build, shape) or nil
end

return cracking
