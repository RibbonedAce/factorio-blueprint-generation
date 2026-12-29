-- scripts/layout/oil/cracking.lua
-- A source of fluids, the cracking of its other fluids, and the pipes between them: the oil refineries of advanced oil processing,
-- with the chemical plants that crack heavy oil into light oil or light oil into petroleum gas, and, for heavy and light oil, the
-- plants of the leftover, which turn the petroleum gas into solid fuel (see scripts/layout/oil/leftovers.lua). A layout for each of the three
-- fluids (`cracking.LAYOUTS`), after the owner's hand-built blueprints of petroleum gas and heavy oil (for two refineries and four
-- plants of each column), repeated for as many machines as asked for. For heavy and light oil the layout also has the plants of a
-- consumer at its east end (`CONSUMER_KINDS`): plants that take the oil alone and make a fluid (lubricant), plants that crack it with
-- water into the fluid of the next oil (heavy oil cracking, light oil cracking), and plants that make an item of it whose belt leaves
-- open (solid fuel from light or heavy oil). Pure, like scripts/layout.lua.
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

local cracking_plants = require("scripts.layout.oil.cracking.plants")
local cracking_source = require("scripts.layout.oil.cracking.source")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")
local layout = require("scripts.layout")
local leftovers = require("scripts.layout.oil.leftovers")
local liquefaction = require("scripts.layout.oil.liquefaction")
local pipes = require("scripts.layout.oil.cracking.pipes")

local cracking = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west
local pipe, underground, down, across, dips, dips_to, runs_of, assert_spans = pipes.pipe, pipes.underground, pipes.down, pipes.across, pipes.dips, pipes.dips_to, pipes.runs_of, pipes.assert_spans

local SOURCE_SIZE, PLANT_SIZE = cracking_source.SIZE, cracking_plants.SIZE
local source_gap, source_top, source_connections = cracking_source.gap, cracking_source.top, cracking_source.connections

-- The tile columns, from the west edge. HEAVY_OUT is the pipe of the heavy oil of the layout that makes it.
local WATER, STUB, SOURCE_IN, SOURCE, SOURCE_OUT, LIGHT, HEAVY_OUT = 0, 1, 2, 3, 8, 9, 10
local BRIDGE, FEED, PLANTS, MADE = 1, 2, 3, 6 -- from the trunk of a cracking

-- The columns of the refineries and of what stands east of them, which move east by `shift` columns when the layout has more to its west
-- than the water and the crude oil (the boilers and the belts of coal liquefaction, see scripts/layout/oil/liquefaction.lua).
---@param shift integer
---@return {source: integer, source_out: integer, light: integer, heavy_out: integer}
local function columns_of(shift)
  return {source = SOURCE + shift, source_out = SOURCE_OUT + shift, light = LIGHT + shift, heavy_out = HEAVY_OUT + shift}
end

-- A column of the shape of a layout that this layout has (one without a consumer has no column for its plants), or a stop that names it.
---@param value integer|nil
---@param what string
---@return integer
local function shape_column(value, what)
  return (assert(value, "cracking: the layout has no " .. what))
end

-- A layout with its columns moved east by `shift`.
---@param shape bpgen.CrackingShape
---@param shift integer
---@return bpgen.CrackingShape
local function shifted(shape, shift)
  local moved = {cracks = shape.cracks, trunks = {}}
  for index, trunk in ipairs(shape.trunks) do
    moved.trunks[index] = trunk + shift
  end
  for _, key in ipairs({"light_to", "gas_to", "leftover", "consumer", "outlet", "outlet_from"}) do
    moved[key] = shape[key] and shape[key] + shift
  end
  return moved --[[@as bpgen.CrackingShape]] -- the columns the layout lacks stay nil
end

-- What each layout draws, by the box of the source's fluid that it makes (1 heavy oil, 2 light oil, 3 petroleum gas).
---@class bpgen.CrackingShape
---@field cracks integer[]  the boxes of the fluids its crackings take, in order; each makes the fluid of the next box
---@field trunks integer[]  the column of the first pipe of each cracking, which is the pipe of what the one before it makes
---@field light_to integer  the column of the pipe that the row of the light oil joins
---@field gas_to integer  the column of the pipe that the row of the petroleum gas joins
---@field leftover? integer  the west column of the plants of the leftover; nil without one
---@field consumer? integer  the column of the pipe beside a consumer's plants, east of the leftover's chests, which is the pipe the fluid goes out by (`outlet`) when the layout has one; nil with no place for one
---@field outlet? integer  the column of the pipe that takes the fluid out east, for a block of another blueprint; nil with no such way out
---@field outlet_from? integer  the first column of the row to that pipe, east of where the fluid would go out; nil when the fluid is on that pipe already (the petroleum gas, which the last cracking makes into it)

---@type table<integer, bpgen.CrackingShape>
cracking.LAYOUTS = {
  [1] = {cracks = {2}, trunks = {12}, light_to = 12, gas_to = 18, leftover = 19, consumer = 28, outlet = 28, outlet_from = 11},
  [2] = {cracks = {1}, trunks = {11}, light_to = 17, gas_to = 19, leftover = 20, consumer = 29, outlet = 29, outlet_from = 18},
  [3] = {cracks = {1, 2}, trunks = {11, 17}, light_to = 17, gas_to = 23, outlet = 23},
}

-- The kinds of consumer the layouts draw (see `bpgen.CrackingBuild.consumer_kind`).
local CONSUMER_KINDS = {plain = true, cracking = true, item = true}

-- The tile rows: the water that crosses to the plants, the first row of the plants and of the refineries.
local WATER_ROW, PLANT_TOP, SOURCE_TOP = 0, cracking_plants.TOP, cracking_source.TOP

-- The pole above the first refinery that joins the poles of the refineries to those of the first cracking: three columns into the
-- refineries, in the top row of the plants, or a row above it where liquefaction has the row of its heavy oil.
local TOP_POLE_COLUMN, TOP_POLE_ROW, TOP_POLE_ROW_LIQUEFACTION = 3, 2, 1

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

-- The two rows below every column: where the light oil of the refineries goes to the cracking that takes it, and where the petroleum
-- gas goes along (to where it goes out, or to the plants of the leftover).
---@param build bpgen.CrackingBuild
---@return integer light
---@return integer gas
local function bottom_rows(build)
  local lowest = cracking_source.last_row(build)
  for _, step in ipairs(build.steps) do
    lowest = math.max(lowest, cracking_plants.last_row(step))
  end
  if build.leftover then
    lowest = math.max(lowest, cracking_plants.last_row(build.leftover))
  end
  if build.consumer then
    lowest = math.max(lowest, cracking_plants.last_row(build.consumer))
  end
  if build.beside_rows then
    lowest = math.max(lowest, PLANT_TOP + build.beside_rows - 1)
  end
  return lowest + 2, lowest + 4
end

-- The machines of a column, from the first row, facing the way given, every second one mirrored unless the place says none is.
---@param draw bpgen.CrackingDraw
---@param machines bpgen.CrackingMachines
---@param place {x: integer, y: integer, size: integer, facing: defines.direction, unmirrored?: boolean, gap?: integer}  `gap`: the rows after each pair of machines
local function add_machines(draw, machines, place)
  for index = 0, machines.count - 1 do
    local mirrored = not place.unmirrored and index % 2 == 1
    entity_list.append(draw.entities, {
      name = machines.machine, recipe = machines.recipe, direction = place.facing, mirror = mirrored or nil, items = machines.modules,
      position = grid.position(place.x, place.y + index * place.size + math.floor((index + 1) / 2) * (place.gap or 0), place.size, place.size),
    })
  end
end

-- The column the water of the plants comes along the top row to: the feed of the last plants that take it, those of the last cracking, or of the
-- consumer when it cracks too.
---@param draw bpgen.CrackingDraw
---@return integer
local function water_end(draw)
  if draw.build.consumer_kind == "cracking" then
    return shape_column(draw.shape.consumer, "consumer's plants") + FEED
  end
  return draw.shape.trunks[#draw.shape.trunks] + FEED
end

-- The water that crosses to the plants along the top row, from the pipe at the column `from`: under everything between it and the
-- refineries' output (an underground pipe), and on east above the plants, to the pipe of the last plants that take it (see `water_end`).
---@param draw bpgen.CrackingDraw
---@param from integer
local function add_water_row(draw, from)
  pipe(draw, from, WATER_ROW)
  underground(draw, from + 1, WATER_ROW, west)
  underground(draw, draw.cols.source_out - 2, WATER_ROW, east)
  across(draw, WATER_ROW, draw.cols.source_out - 1, water_end(draw))
end

-- What comes in: the water along the top, down its own column to the refineries and over to the plants, and the crude oil by the
-- connections of the refineries.
---@param draw bpgen.CrackingDraw
---@param rows table<string, integer[]>  of the refineries' connections
local function add_oil_inputs(draw, rows)
  local water, crude = runs_of(rows.water, 1), runs_of(rows.crude, 0)
  add_water_row(draw, WATER)
  down(draw, WATER, WATER_ROW + 1, water[#water].from)
  for _, run in ipairs(water) do
    pipe(draw, STUB, run.from)
    down(draw, SOURCE_IN, run.from, run.to)
  end
  underground(draw, SOURCE_IN, WATER_ROW, north) -- where the crude oil comes in
  dips(draw, SOURCE_IN, crude, WATER_ROW)
end

-- The first row of the refineries, the top row of the plants and the rows and the size liquefaction draws its west part by.
---@return bpgen.LiquefactionFrame
local function frame_of(build)
  return {top = SOURCE_TOP, water_row = WATER_ROW, loop_row = PLANT_TOP, size = SOURCE_SIZE, gap = source_gap(build)}
end

-- What comes in at the west: the water, and the crude oil, or for coal liquefaction the boilers, the belts of coal and the pipes of
-- steam and of heavy oil.
---@param draw bpgen.CrackingDraw
---@param rows table<string, integer[]>  of the refineries' connections
local function add_inputs(draw, rows)
  if not draw.build.liquefaction then
    add_oil_inputs(draw, rows)
    return
  end
  add_water_row(draw, liquefaction.WATER)
  liquefaction.add_west(draw, frame_of(draw.build))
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
  local cols = draw.cols
  local heavy_to = draw.build.product_box == 1 and cols.heavy_out or shape_column(draw.shape.trunks[1], "trunk for a first cracking")
  for _, row in ipairs(rows.heavy) do
    across(draw, row, cols.source_out, heavy_to - 1)
  end
  local light = {}
  for index, row in ipairs(rows.light) do
    pipe(draw, cols.source_out, row)
    light[index] = {from = row, to = row}
  end
  local gas_up = dips_to(draw, cols.source_out, runs_of(rows.gas, 0), gas_row, {})
  return dips_to(draw, cols.light, light, light_row, gas_up)
end

-- The heavy oil that the first cracking takes (of the layouts that do not make it): its pipe, from the top of the plants down to the
-- last heavy oil of the refineries and the last of the cracking's connections that takes it.
---@param draw bpgen.CrackingDraw
---@param rows integer[]  of the heavy oil of the refineries
local function add_heavy_to_cracking(draw, rows)
  local plants = assert(draw.build.steps[1], "cracking: a layout that takes heavy oil to a cracking has none")
  local _, last = cracking_plants.rows(plants.count - 1, cracking_plants.gap(plants)) -- the oil row of the last plant
  down(draw, shape_column(draw.shape.trunks[1], "trunk for a first cracking"), PLANT_TOP, math.max(rows[#rows], last))
end

-- The heavy oil of the layout that makes it: its pipe goes down from the refineries under the rows at the bottom and comes out below
-- them. And the pipe of light oil that the cracking takes, up from the bottom row beside its plants.
---@param draw bpgen.CrackingDraw
---@param rows table<string, integer[]>  of the refineries' connections
---@param light_up table<integer, true>  where the pipe of light oil beside it comes up
---@param light_row integer
---@param gas_row integer
local function add_heavy_out(draw, rows, light_up, light_row, gas_row)
  local avoid = {}
  for row in pairs(light_up) do
    avoid[row] = true
  end
  for _, row in ipairs(rows.light) do
    avoid[row] = true -- the pipe of light oil beside it has a pipe there
  end
  for _, bottom in ipairs({light_row, gas_row}) do
    avoid[bottom - 1], avoid[bottom], avoid[bottom + 1] = true, true, true
  end
  local runs, column = runs_of(rows.heavy, 1), draw.cols.heavy_out
  local first = table.remove(runs, 1)
  down(draw, column, first.from, first.to)
  underground(draw, column, first.to + 1, north)
  local exit = gas_row + 2
  dips_to(draw, column, runs, exit, avoid, first.to + 1)
  pipe(draw, column, exit)
  down(draw, shape_column(draw.shape.trunks[1], "trunk for a first cracking"), PLANT_TOP, light_row)
end

-- The pipe at the east end that the fluid the blueprint makes comes to along the row `row` below every column, from the column `from`,
-- where it comes out of the layout: under the leftover's belt and chests, which the player may take on south.
---@param draw bpgen.CrackingDraw
---@param row integer
---@param from integer
---@param trunk integer  the column of the pipe
local function add_outlet(draw, row, from, trunk)
  local under = shape_column(draw.shape.leftover, "leftover's plants") + PLANT_SIZE - 1 -- the east column of the leftover's plants, west of its output side
  across(draw, row, from, under - 1)
  underground(draw, under, row, west)
  assert_spans(under, trunk - 1)
  underground(draw, trunk - 1, row, east)
  down(draw, trunk, PLANT_TOP, row)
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

-- The pipe a block sends its fluid out by, its easternmost: the one east of a consumer's plants, else the outlet. The rows it spans are
-- those of the plants beside it, which start at `first_row`, and the tile where the water crosses to the plants ends, for a part that takes
-- water from it (a pipe along that row, east from the tile after it).
---@param build bpgen.CrackingBuild  of a block
---@param shape bpgen.CrackingShape
---@return bpgen.BlockProduct
local function product_of(build, shape)
  local column = build.consumer and shape_column(shape.consumer, "consumer's plants") + 1 + PLANT_SIZE or shape_column(shape.outlet, "outlet")
  local _, gas_row = bottom_rows(build)
  return {
    column = column, first_row = PLANT_TOP, last_row = shape.outlet_from and gas_row + 2 or gas_row, fluid = true,
    water = {x = shape_column(shape.trunks[#shape.trunks], "trunk for a last cracking") + FEED, y = WATER_ROW},
  }
end

-- One cracking, whose trunk is at the column `trunk`: its plants, the pipes of what they take, and the pipe of what they make, down
-- to the row `made_to`.
---@param draw bpgen.CrackingDraw
---@param step bpgen.CrackingMachines
---@param trunk integer
---@param made_to integer
local function add_step(draw, step, trunk, made_to)
  local water, oil, gap = {}, {}, cracking_plants.gap(step)
  for index = 0, step.count - 1 do
    water[index + 1], oil[index + 1] = cracking_plants.rows(index, gap)
  end
  for _, row in ipairs(oil) do
    pipe(draw, trunk + BRIDGE, row)
    pipe(draw, trunk + FEED, row)
  end
  underground(draw, trunk + FEED, WATER_ROW + 1, north)
  dips(draw, trunk + FEED, runs_of(water, 0), WATER_ROW + 1)
  add_machines(draw, step, {x = trunk + PLANTS, y = PLANT_TOP, size = PLANT_SIZE, facing = west, gap = gap})
  cracking_plants.add_beacons(draw, step, trunk + PLANTS)
  down(draw, trunk + MADE, PLANT_TOP, made_to)
end

-- The consumer's plants at the east end, beside the pipe of what the layout makes (see `add_outlet`). Plain ones, that take the fluid alone
-- and make a fluid (lubricant), face west beside it, none of them mirrored, and the pipe of what they make goes out at the bottom; ones that
-- crack it are a cracking whose trunk is that pipe, with the water that comes along the top row; ones that make an item are drawn with their
-- output side by `add_item_consumer`, after the poles.
---@param draw bpgen.CrackingDraw
---@param row integer
local function add_consumer(draw, row)
  local trunk, consumer, kind = shape_column(draw.shape.consumer, "consumer's plants"), draw.build.consumer --[[@as bpgen.CrackingMachines]], draw.build.consumer_kind
  add_outlet(draw, row, shape_column(draw.shape.outlet_from, "row to the outlet"), trunk)
  if kind == "cracking" then
    add_step(draw, consumer, trunk, row)
  elseif kind == "plain" then
    add_machines(draw, consumer, {x = trunk + 1, y = PLANT_TOP, size = PLANT_SIZE, facing = west, unmirrored = true, gap = cracking_plants.gap(consumer)})
    cracking_plants.add_beacons(draw, consumer, trunk + 1)
    down(draw, trunk + 1 + PLANT_SIZE, PLANT_TOP, row)
  end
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
  elseif draw.build.outlet and draw.shape.outlet_from then
    add_outlet(draw, gas_row + 2, draw.shape.outlet_from, shape_column(draw.shape.outlet, "outlet"))
  end
end

-- A pole at a tile, noted among the poles to wire.
---@param draw bpgen.CrackingDraw
---@param x integer
---@param y integer
local function pole(draw, x, y)
  draw.poles[#draw.poles + 1] = entity_list.append(draw.entities, {name = draw.build.pole, position = grid.position(x, y)})
end

-- The poles of the refineries: the one above the first, and a pole for each pair beside them, below the pair, or the poles of the belt of
-- coal and of the boilers (see scripts/layout/oil/liquefaction.lua).
---@param draw bpgen.CrackingDraw
local function add_source_poles(draw)
  local liquefied = draw.build.liquefaction ~= nil
  pole(draw, draw.cols.source + TOP_POLE_COLUMN, liquefied and TOP_POLE_ROW_LIQUEFACTION or TOP_POLE_ROW)
  if liquefied then
    liquefaction.add_poles(draw, pole, frame_of(draw.build))
    return
  end
  for index = 0, math.ceil(draw.build.source.count / 2) - 1 do
    pole(draw, STUB, source_top(2 * index, source_gap(draw.build)) + 6)
  end
end

-- A pole for each pair of machines of a column, beside it: below a pair of refineries, and beside a pair of plants (those of a
-- plain consumer west of its pipe, those of a cracking consumer where the other crackings have theirs; the plants of an item consumer have
-- the poles of their output side).
---@param draw bpgen.CrackingDraw
local function add_poles(draw)
  add_source_poles(draw)
  cracking_source.add_beacons(draw)
  for position, step in ipairs(draw.build.steps) do
    cracking_plants.add_poles(draw, shape_column(draw.shape.trunks[position], "trunk for that cracking") + BRIDGE, step)
  end
  local kind = draw.build.consumer_kind
  if kind == "plain" then
    cracking_plants.add_poles(draw, shape_column(draw.shape.consumer, "consumer's plants") - 1, draw.build.consumer --[[@as bpgen.CrackingMachines]])
  elseif kind == "cracking" then
    cracking_plants.add_poles(draw, shape_column(draw.shape.consumer, "consumer's plants") + BRIDGE, draw.build.consumer --[[@as bpgen.CrackingMachines]])
  end
end

-- The poles of the layout as groups wired inside, for `poles.join` to wire together: each pole on its own, but the first two, the one
-- above the first refinery and the one beside the first pair of refineries, wired here when a wire reaches from one to the other.
-- (`poles.join` keeps its wires a little under that and would put another pole between them.)
---@param own bpgen.Entity[]  the entities, in the order `add_poles` makes them
---@param wire_distance number
---@return bpgen.Entity[][]
local function groups_of(own, wire_distance)
  ---@type bpgen.Entity[][]
  local groups = {}
  for index, entity in ipairs(own) do
    groups[index] = {entity}
  end
  local above = assert(own[1], "cracking: the layout has no pole above the first refinery")
  local beside = assert(own[2], "cracking: the layout has no pole beside the first pair of refineries")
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
    add_step(draw, step, shape_column(draw.shape.trunks[position], "trunk for that cracking"), makes_light and light_row or gas_row)
  end
end

-- The heavy oil that the refineries make goes back to the pipe beside them that takes it in: a row of pipes above the first refinery runs
-- from that pipe to the pipe of the heavy oil east of them. That is the pipe of the product in the layout that makes it, which starts a
-- row under, so the row has a tile of it; and the pipe of the first cracking in the others, which starts in the row itself.
---@param draw bpgen.CrackingDraw
local function add_heavy_loop(draw)
  ---@type integer
  local last = draw.build.product_box == 1 and draw.cols.heavy_out or shape_column(draw.shape.trunks[1], "trunk for a first cracking") - 1
  liquefaction.add_loop(draw, frame_of(draw.build), last)
end

-- The source, the pipes of what comes in and of what the source gives, and the crackings, with the rows at the bottom.
---@param draw bpgen.CrackingDraw
local function add_columns(draw)
  local build, shape = draw.build, draw.shape
  local rows = source_connections(build.source.count, source_gap(build))
  local light_row, gas_row = bottom_rows(build)
  add_inputs(draw, rows)
  add_machines(draw, build.source, {x = draw.cols.source, y = SOURCE_TOP, size = SOURCE_SIZE, facing = east, gap = source_gap(build)})
  local light_up = add_source_outputs(draw, rows, light_row, gas_row)
  if build.product_box == 1 then
    add_heavy_out(draw, rows, light_up, light_row, gas_row)
  else
    add_heavy_to_cracking(draw, rows.heavy)
  end
  if build.liquefaction then
    add_heavy_loop(draw)
  end
  add_crackings(draw, light_row, gas_row)
  across(draw, light_row, draw.cols.light, shape.light_to - 1)
  across(draw, gas_row, draw.cols.source_out, shape.gas_to - 1)
  add_ends(draw, light_row, gas_row)
end

-- The plants of the leftover, beside the pipe of petroleum gas that the layout brings them, with their output side. Adds their pole
-- groups to `groups`.
---@param draw bpgen.CrackingDraw
---@param groups bpgen.Entity[][]
local function add_leftover(draw, groups)
  local place = {x = shape_column(draw.shape.leftover, "leftover's plants"), y = PLANT_TOP, pole = draw.build.pole, pole_wire_distance = draw.build.pole_wire_distance}
  for _, group in ipairs(leftovers.add(draw.entities, draw.build.leftover --[[@as bpgen.LeftoverBuild]], place)) do
    groups[#groups + 1] = group
  end
end

-- The plants of an item consumer, beside the pipe of what the layout makes, with their output side and a belt that goes on south and ends open
-- (the player takes what it carries, or a belt of their own does). Adds their pole groups to `groups`.
---@param draw bpgen.CrackingDraw
---@param groups bpgen.Entity[][]
local function add_item_consumer(draw, groups)
  local place = {x = shape_column(draw.shape.consumer, "consumer's plants") + 1, y = PLANT_TOP, pole = draw.build.pole, pole_wire_distance = draw.build.pole_wire_distance}
  for _, group in ipairs(leftovers.add(draw.entities, draw.build.consumer --[[@as bpgen.LeftoverBuild]], place)) do
    groups[#groups + 1] = group
  end
end

-- Stops when the consumer of a build is not one the layout draws: there is a place for it, it is of one of the kinds, and the belt of an item
-- consumer has no unloader (its item leaves the blueprint).
---@param build bpgen.CrackingBuild
---@param shape bpgen.CrackingShape
local function assert_consumer(build, shape)
  assert(not build.consumer or shape.consumer, "cracking: the layout has no place for a consumer")
  assert((build.consumer ~= nil) == (build.consumer_kind ~= nil) and (build.consumer_kind == nil or CONSUMER_KINDS[build.consumer_kind]),
    "cracking: a consumer is of one of the kinds the layout draws: plain, cracking or item")
  assert(build.consumer_kind ~= "item" or (build.consumer and build.consumer.unloaders == 0), "cracking: the belt of an item consumer leaves the blueprint, with no unloader on it")
end

-- The layout that makes the fluid of the box of the source that the build asks for, after checking that the crackings, the leftover, the
-- consumer and the block are the ones it has a place for.
---@param build bpgen.CrackingBuild
---@return bpgen.CrackingShape
local function shape_of(build)
  local shape = assert(cracking.LAYOUTS[build.product_box], "cracking: no layout makes the fluid of that box of the source")
  assert(#build.steps == #shape.cracks and (build.leftover ~= nil) == (shape.leftover ~= nil) and build.source.count >= 1,
    "cracking: the crackings or the leftover are not those of the layout, or its source has no machine")
  assert_consumer(build, shape)
  assert(not build.outlet or shape.outlet, "cracking: the layout cannot be a block that makes a fluid")
  assert(not (build.liquefaction and build.outlet), "cracking: the layout of coal liquefaction cannot be a block that makes a fluid")
  return shape
end

-- The tiles above the layout where the player's pipes (and the belt) come down to what comes in.
---@param build bpgen.CrackingBuild
---@return {first: {x: integer, y: integer}, second: {x: integer, y: integer}, items?: {x: integer, y: integer}}
local function entries_of(build)
  if build.liquefaction then
    return liquefaction.entries(frame_of(build))
  end
  return {first = {x = WATER, y = WATER_ROW}, second = {x = SOURCE_IN, y = WATER_ROW}}
end

-- The entities of the layout, numbered, its first tile column the water's and its first row the one the water crosses along. Gives
-- too the tiles where the player's pipes come down to what comes in (`first` the water, `second` the crude oil, above them; for coal
-- liquefaction `second` is the heavy oil that starts the refineries and `items` the belt of coal) and the groups of poles to wire
-- together. The petroleum gas goes out of the bottom right corner; the light and the heavy oil go out below the rows at the bottom,
-- what a consumer makes at the bottom of its pipe at the east end, and the item of the leftover into chests at the end of its belt, or
-- out at the south end.
---@param build bpgen.CrackingBuild
---@return bpgen.Entity[] entities
---@return {first: {x: integer, y: integer}, second: {x: integer, y: integer}, items?: {x: integer, y: integer}} entries
---@return bpgen.Entity[][] pole_groups
---@return bpgen.BlockProduct|nil product  of a block (`outlet`): the pipe it sends its fluid out by
function cracking.build(build)
  local shape = shape_of(build)
  local shift = build.liquefaction and liquefaction.SHIFT or 0
  local draw = {entities = {}, poles = {}, build = build, shape = shifted(shape, shift), cols = columns_of(shift)}
  add_columns(draw)
  add_poles(draw)
  local groups = groups_of(draw.poles, build.pole_wire_distance)
  if build.leftover then
    add_leftover(draw, groups)
  end
  if build.consumer_kind == "item" then
    add_item_consumer(draw, groups)
  end
  return draw.entities, entries_of(build), groups, build.outlet and product_of(build, draw.shape) or nil
end

return cracking
