-- scripts/layout/builder.lua
-- One column of machines while it is built (`bpgen.Builder`): where its columns and rows are, worked out from the shapes of its machines, and the
-- plans of its input belts. scripts/layout/builder/belts.lua adds the methods that draw its belts and scripts/layout/builder/machines.lua those of
-- the inserters, poles and pipes beside the machines. Part of the layout (scripts/layout.lua).

local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local input_side = require("scripts.layout.input_side")
local output_side = require("scripts.layout.output_side")
local split_belts = require("scripts.layout.split_belts")
local shared_names = require("scripts.core.shared_names")
local weave = require("scripts.layout.weave")
local limits = require("scripts.layout.limits")

local north = defines.direction.north

-- The tile column of each part of a column of machines, counted from the column's
-- own input belt (the x numbers in the diagrams of scripts/layout.lua). The machine starts at
-- MACHINE_OFFSET and covers `machine_size` columns; the output inserters and belt
-- follow it.
local INPUT_INSERTER_OFFSET = 1
local MACHINE_OFFSET = 2

-- The rows of the pattern of the two input belts of a column built wide: a pair of 2 x 2 furnaces, and for 3 x 3 furnaces too (see
-- the diagrams in scripts/layout.lua).
local WEAVE_ROWS = 4

-- The step of the one row of the weave that is plain belt: in a column with beacons, the pattern of four rows starts again for the second machine
-- of each pair, so that it ends in the last row of the machine (see `Builder:weave_step`).
local WEAVE_PLAIN_STEP = WEAVE_ROWS

-- The rows of a pair of 3 x 3 machines with a beacon between them: two patterns of four rows and a plain row between them.
local WEAVE_PAIR_ROWS = 2 * WEAVE_ROWS + 1

-- Where things go, worked out once from the shape.
---@class bpgen.Geometry
---@field size integer  machine size
---@field input_belt_column integer  where the belt that feeds the machines runs (the previous column's output belt, in a chain)
---@field input_inserter_column integer
---@field machine_column integer
---@field input_count integer  input inserters per machine that take from the input belt next to them
---@field input_tier bpgen.InserterTier  the tier of those
---@field long_count integer  long-handed input inserters per machine, in the rows under the plain ones
---@field output_count integer  output inserters per machine; none for machines that keep what they make (the rocket silo), which have no output side and no output belt
---@field output_tier bpgen.InserterTier  the tier of those
---@field modules? bpgen.InsertPlan[]  what each machine asks for (see `bpgen.Shape.modules`)
---@field beacon? bpgen.BeaconShape  a beacon stands between the two machines of each pair (see `bpgen.Shape.beacon` and `bpgen.MachineColumn.pair_gap`); nil for a column of one machine
---@field output_inserter_column integer
---@field output_belt_column integer  the belt the product leaves on: the outer one when the belt winds
---@field output_winds boolean  the output belt winds, so that the output inserters fill a lane each and both lanes carry product (see `Builder:add_winding_output_belt`)
---@field output_split boolean  the product leaves on two belts in the two columns of the winding belt (see `bpgen.Shape.output_split`); `output_winds` is then true
---@field has_pole_rows boolean  machines are separated by rows of poles
---@field powered_from_output boolean  the poles beside the output side power the inserters of the input side too (see `bpgen.Shape.powered_from_output`)
---@field belt_counts? table<string, integer>  of a column that takes from two or three woven belts of its own (see `Shape.input_belts`), the inserters of a machine on each belt
---@field weave boolean  the column draws its two or three input belts woven (see scripts/layout/weave.lua), which come up from the south
---@field gap_belt boolean  the column takes a fourth woven belt from the rows between its machines (see scripts/layout/weave/gap.lua), where a beacon would stand; it has no beacons
---@field fluid_output? bpgen.FluidOutput  the machines give a fluid by pipes at the rows `fluid_output.rows` of their output side, and the item that rides the belt goes into chests (see `Shape.fluid_output`)
---@field fluid boolean  the machines take a fluid in through pipes at the rows `fluid_connections` of their input side (see `Shape.fluid_input`)
---@field fluid_connections? integer[]  of a column with a fluid: the rows from the top of a machine of the connections of what it takes
---@field pipe_tunnel_column integer  of a column with a fluid: the tile column where the underground pipes start, west of the belts; the trunk of pipes is the column beside it
---@field from_below boolean  the ingredient comes on two belts from the column before, north up `input_belt_column` and the column west of it (see `bpgen.Shape.input_from_below`)
---@field second_belt boolean  the column draws its two input belts woven, the second in the column west of the input belt (see `Builder:add_woven_input_belts`)
---@field fuel_weave boolean  the column's fuel has a belt of its own in the column east of the input belt, woven with it (see `Builder:add_fuel_weave`); the inserters and the machines stand one column further east
---@field first_row integer  tile row where the belts start, the first machine's top edge (1 or more with pole rows) unless the column has a belt of fuel, and the row every column of a chain starts on
---@field first_machine_row integer  tile row of the first machine's top edge: `first_row`, or one machine lower for a column with a belt of fuel (`Shape.fuel_belt`), so that the plates of all the furnaces before it reach its inserters
---@field spacing integer  rows from one machine's top edge to the next

-- Whether the machines are separated by rows of poles: when an inserter takes every
-- tile beside a machine on one side, no tile is free for a pole. A full input side does not
-- count when the poles beside the output side reach it (`Shape.powered_from_output`), nor when the poles stand
-- beside the woven belts (`Shape.input_belts`) or beside the pipes (`Shape.fluid_input`).
---@param shape bpgen.Shape
---@return boolean
local function needs_pole_rows(shape)
  local input = (shape.powered_from_output or shape.input_belts or shape.fluid_input) and 0 or shape.input_inserters + (shape.long_inserters or 0)
  return math.max(input, shape.output_inserters) >= shape.machine_size
end

-- Where a column sits in its chain. A single column is a chain of one.
---@class bpgen.Place
---@field origin integer  tile column of the column's input belt
---@field first_row integer  tile row of the first machine's top edge: the same for every column of a chain
---@field feeds_next boolean  the output belt feeds another column of machines, so it stays a plain belt (but for a column of paired machines, whose belt winds in either case)
---@field draws_input_belt boolean  false when the previous column's output belt is this one's input belt
---@field draws_output_belt boolean  false when whoever uses the block draws its product belt (see `bpgen.Block`)
---@field load number  how many machines' worth of work the column does (see `bpgen.StageLayout`)
---@field takes_fuel boolean  the column burns fuel that rides the free lane of its input belt, which therefore runs south (see `bpgen.StageLayout.fuel_feed`)
---@field beside_pipe? boolean  of a column that takes a fluid: it draws no trunk of pipes, since the pipe beside it is its trunk (see `bpgen.BlockOptions.beside_pipe`)

-- Whether the output belt of a column winds, so that both its lanes carry product. Without pole rows, which would take the
-- rows the belt needs, it does for:
--   * paired machines (`Shape.output_paired`) with one output inserter each, of any size, whatever the belt feeds: the
--     machines go in twos and fill a lane each (see `Builder:add_winding_output_belt`), which needs at least two of them,
--     since one alone fills one lane;
--   * the last column of the blueprint (the belt of a column that feeds another is the next one's input belt, so it stays a
--     plain one) of 3x3 machines: with two output inserters, which fill a lane each, or with one fast or bulk inserter,
--     when the machines go in twos (see scripts/layout.lua). Not when one lane carries what is asked for (`Shape.output_plain`).
---@param shape bpgen.Shape
---@param place bpgen.Place
---@param has_pole_rows boolean
---@param machine_count integer
---@return boolean
local function winds_output(shape, place, has_pole_rows, machine_count)
  if has_pole_rows then
    return false
  end
  if shape.output_split then -- two belts in the columns of the winding one, however many machines there are
    return true
  end
  local fills_a_lane = shape.output_inserters == 1 and machine_count >= 2 -- one inserter each, with a partner to fill the other lane
  if shape.output_paired then
    return fills_a_lane
  end
  if place.feeds_next or shape.output_plain then
    return false
  end
  return output_side.winds(shape.machine_size, shape.output_inserters, machine_count, (shape.output_tier or "plain") ~= "plain")
end

-- The columns of the input inserters and of the machines, from the column of the input belt. The belt of the fuel of a
-- stage that has one (`Shape.fuel_belt`) is between the input belt and the inserters, which takes a column.
---@param shape bpgen.Shape
---@param origin integer  tile column of the input belt
---@return integer inserter_column
---@return integer machine_column
local function input_columns(shape, origin)
  local shift = shape.fuel_belt and 1 or 0
  return origin + INPUT_INSERTER_OFFSET + shift, origin + MACHINE_OFFSET + shift
end

-- Puts the tile columns of a column of machines in `geometry`, from its input belt east to its output belt, and the column
-- where the underground pipes of a fluid start, west of the belts.
---@param geometry bpgen.Geometry  with its `size` and `output_winds`
---@param shape bpgen.Shape
---@param place bpgen.Place
local function set_columns(geometry, shape, place)
  local inserter_column, machine_column = input_columns(shape, place.origin)
  geometry.input_belt_column = place.origin
  geometry.input_inserter_column = inserter_column
  geometry.machine_column = machine_column
  geometry.output_inserter_column = machine_column + geometry.size
  geometry.output_belt_column = machine_column + geometry.size + (geometry.output_winds and 2 or 1)
  geometry.pipe_tunnel_column = place.origin - (shape.input_belts and weave.PIPED_WIDTH or 0) - 1
  geometry.fluid_connections = shape.fluid_input and (shape.fluid_connections or {1}) or nil
end

-- The beacon of a column of `machine_count` machines: a machine alone has no partner to stand beside it, and in a column whose product leaves
-- on two belts (the pairs of machines stand side by side, and the beacons between one pair and the next) there are none for fewer than three.
---@param shape bpgen.Shape
---@param machine_count integer
---@return bpgen.BeaconShape|nil
local function beacon_of(shape, machine_count)
  return machine_count >= (shape.output_split and 3 or 2) and shape.beacon or nil
end

-- Whether the column takes a fourth belt from the rows between its machines (see scripts/layout/weave/gap.lua): its woven belts say how many inserters take from belt d.
---@param shape bpgen.Shape
---@return boolean
local function has_gap_belt(shape)
  return shape.input_belts ~= nil and shape.input_belts.d ~= nil
end

---@param shape bpgen.Shape
---@param place bpgen.Place
---@param machine_count integer
---@return bpgen.Geometry
local function geometry_of(shape, place, machine_count)
  local has_pole_rows, size = needs_pole_rows(shape), shape.machine_size
  local started = {
    size = size,
    input_count = shape.input_inserters,
    input_tier = shape.input_tier or "plain",
    long_count = shape.long_inserters or 0,
    output_count = shape.output_inserters,
    output_tier = shape.output_tier or "plain", modules = shape.modules,
    output_winds = winds_output(shape, place, has_pole_rows, machine_count), output_split = shape.output_split == true,
    has_pole_rows = has_pole_rows, beacon = beacon_of(shape, machine_count),
    powered_from_output = shape.powered_from_output == true,
    belt_counts = shape.input_belts,
    weave = shape.input_belts ~= nil, gap_belt = has_gap_belt(shape),
    fluid = shape.fluid_input == true, fluid_output = shape.fluid_output,
    second_belt = shape.second_input_belt == true, from_below = shape.input_from_below == true,
    fuel_weave = shape.fuel_belt == true,
    first_row = place.first_row,
    first_machine_row = place.first_row + (shape.fuel_belt and size or 0),
    spacing = has_pole_rows and size + 1 or size,
  }
  local geometry = started --[[@as bpgen.Geometry]] -- the tile columns are set just below
  set_columns(geometry, shape, place)
  return geometry
end

-- The poles added so far, on each side of the machines, top to bottom.
---@class bpgen.Poles
---@field input table<integer, bpgen.Entity>
---@field output table<integer, bpgen.Entity>

-- How a belt shared by two columns runs.
---@class bpgen.SharedBelt
---@field end_row integer  one past the belt's last tile
---@field direction defines.direction  the way the belt runs

-- A blueprint under construction: everything the steps of the layout share
-- (what is being built, where things go, the poles so far) lives in one table,
-- and each step is a method that reads and adds to it. `Builder.__index = Builder`
-- is Lua's way of giving every builder these methods: when `builder:add_belts()`
-- finds no `add_belts` in the builder itself, Lua looks it up in `Builder`. A
-- builder only lives for one `layout.build` call and is never stored in the save.
---@class (partial) bpgen.Builder  declared again, as partial, by the files that add methods to it (scripts/layout/builder/belts.lua, scripts/layout/builder/machines.lua, scripts/layout/builder/fluid_output.lua)
---@field entities bpgen.Entity[]  the blueprint so far
---@field geometry bpgen.Geometry
---@field names bpgen.Names
---@field pole_reach integer  how many rows above and below itself a pole powers (see `layout.pole_reach`)
---@field machine_count integer
---@field poles bpgen.Poles
---@field draws_input_belt boolean  false when the previous column's output belt is this one's input belt
---@field draws_output_belt boolean  false when whoever uses the block draws its product belt
---@field load number  how many machines' worth of work the column does, which decides which way the belt to the next column runs
---@field takes_fuel boolean  whether the column's input belt carries its fuel on the lane the product does not use
---@field beside_pipe? boolean  of a column that takes a fluid: it draws no trunk of pipes (see `bpgen.Place.beside_pipe`)
---@field shared_belt? bpgen.SharedBelt  how the output belt runs, when the next column shares it
---@field feed_row? integer  of a column whose ingredient comes from below, the row where the belts from the column before turn north to it (see `Builder:add_transfer`)
---@field winding_mirror? integer  while the winding belt that runs north is drawn: the sum of the rows a tile and its reflection are in (see `Builder:add_winding_tile`)
---@field pole_plan? {input: table<integer, integer>, output: table<integer, integer>}  the rows of the poles beside the machines, by machine number, once the machines are added (see `Builder:side_pole_plan`)
---@field before? bpgen.Builder  the column before this one in its chain, whose output belt this column's input belt is
---@field weave? bpgen.WeavePlan  of a column that takes from woven belts: the pattern for its machines (see scripts/layout/weave.lua)
---@field weave_pole_rows? integer[]  of such a column, the rows of the pattern where the poles beside the belts stand
---@field fluid_pole_rows? integer[]  of a column with a fluid and one input belt, the tile rows where the poles of the input side stand, in the tunnel column
local Builder = {}
Builder.__index = Builder

-- Refuses a column that gives a fluid and is not one the pipes are drawn for: 3 x 3 machines with one output inserter, no rows of poles and no split output.
---@param geometry bpgen.Geometry
local function assert_fluid_output(geometry)
  assert(not geometry.fluid_output or geometry.size == weave.MACHINE_SIZE and geometry.output_count == 1
    and not (geometry.has_pole_rows or geometry.output_split or geometry.powered_from_output),
    "layout: a fluid is given by 3 x 3 machines with one output inserter, no rows of poles and no split output")
end

-- Refuses a column whose poles cannot reach what the shape says they power: the input inserters from the output side, or every
-- row of the pairs beside a split output, which is drawn for 3 x 3 machines without rows of poles.
---@param geometry bpgen.Geometry
---@param pole_reach integer
local function assert_poles_reach(geometry, pole_reach)
  assert(not geometry.powered_from_output or pole_reach > geometry.size,
    "layout: the poles beside the output side do not reach the input inserters")
  assert(not geometry.output_split or geometry.output_winds and pole_reach >= split_belts.POLE_REACH and geometry.size == weave.MACHINE_SIZE,
    "layout: a split output is drawn for 3 x 3 machines, without rows of poles, with a pole that reaches three rows")
  assert_fluid_output(geometry)
end

-- `entities` is the list the blueprint is collected in, shared by all the columns
-- of a chain (so that the numbers are unique). `place` tells where the column sits.
---@param machine_count integer
---@param names bpgen.Names
---@param shape bpgen.Shape
---@param entities bpgen.Entity[]
---@param place bpgen.Place
---@return bpgen.Builder
function Builder.new(machine_count, names, shape, entities, place)
  local geometry = geometry_of(shape, place, machine_count)
  local pole_reach = limits.pole_reach(assert(names.pole_supply_distance, "layout: the names give no supply distance for the pole"))
  assert_poles_reach(geometry, pole_reach)
  local builder = setmetatable({
    entities = entities,
    geometry = geometry,
    names = names,
    pole_reach = pole_reach,
    machine_count = machine_count,
    poles = {input = {}, output = {}},
    draws_input_belt = place.draws_input_belt,
    -- a belt that winds is drawn with the column, whoever takes the product on; machines with no output inserters have no belt to draw
    draws_output_belt = geometry.output_count > 0 and (place.draws_output_belt or geometry.output_winds),
    load = place.load,
    takes_fuel = place.takes_fuel,
    beside_pipe = place.beside_pipe,
  }, Builder)
  if geometry.weave then
    builder:plan_weave()
  elseif geometry.fluid then
    builder:plan_fluid()
  end
  return builder
end

-- Stops when the weave is not drawn for the machines: for the 3 x 3 ones and the rocket silo, and only with a pipe for those of 3 x 3.
---@param geometry bpgen.Geometry
local function assert_weave_fits(geometry)
  assert(limits.max_woven_inserters(geometry.size), "layout: woven input belts are drawn for 3 x 3 machines and the rocket silo")
  assert(not geometry.fluid or geometry.size == weave.MACHINE_SIZE, "layout: woven input belts and a fluid are drawn for 3 x 3 machines")
  assert(geometry.long_count == 0, "layout: woven input belts take no long-handed inserters")
end

-- Stops when the woven belts go with something the weave leaves no room for: another weave, or, for the fourth belt (which takes the rows of the
-- beacons), a beacon, a fluid or a product on two belts.
---@param geometry bpgen.Geometry
local function assert_weave_alone(geometry)
  assert(not (geometry.powered_from_output or geometry.second_belt or geometry.fuel_weave), "layout: woven input belts do not go with another weave")
  assert(not (geometry.gap_belt and (geometry.fluid or geometry.beacon or geometry.output_split)),
    "layout: a fourth belt goes between machines that have no beacons, no fluid and one product belt")
end

-- Works out the pattern of the woven input belts of the column (see scripts/layout/weave.lua) and where the poles beside them stand.
-- The pattern is for 3 x 3 machines (and, with no pipe, the rocket silo: its inserters in the rows of a pattern, belt a plain in the others) and for
-- a column that draws its own input belts (the first of its block), with its poles beside the belts and not beside the output side (beside the
-- machines, for the silo, which has no output side); machines with a pipe have the pattern of `weave.plan_with_pipes`.
function Builder:plan_weave()
  local geometry = self.geometry
  assert_weave_fits(geometry)
  assert_weave_alone(geometry)
  assert(self.draws_input_belt, "layout: woven input belts come from outside the column, not from the column before it")
  local counts = assert(geometry.belt_counts, "layout: a column of woven belts counts the inserters of each")
  if geometry.fluid then
    assert(counts.a == 1 and counts.b == 1 and counts.c == nil, "layout: machines with a pipe take one inserter from each of two woven belts")
    self.weave = weave.plan_with_pipes(self.machine_count, self:machine_column().pair_gap)
  else
    self.weave = weave.plan(counts, self.machine_count, self:machine_column().pair_gap, geometry.size)
  end
  self.weave_pole_rows = self:pole_rows_of(self.weave)
end

-- The rows of the poles that power the inserters of `plan` (a weave plan, or the like), each within a wire of the one before. The plan of machines
-- bigger than the pattern says what else its poles must reach (`powered`: the beacons too) and has poles stand between those that reach, to bridge a wire.
---@param plan {inserters: {row: integer}[], free_taps: integer[], powered?: {row: integer}[]}
---@return integer[]
function Builder:pole_rows_of(plan)
  return weave.pole_rows({inserters = plan.powered or plan.inserters, free_taps = plan.free_taps}, self.pole_reach, self.names.pole_wire_distance, plan.powered ~= nil)
end

-- What `input_side` is asked for a column whose machines take a fluid (scripts/layout/input_side.lua), the same code that draws the west side
-- of the chemical plants that take an item. The machines face west, where their connections of what they take are: those of an assembling
-- machine are in the middle row, the row 1 of a machine of 3 x 3, the only size drawn (`plan_fluid`), and those of a chemical plant in its
-- top and its bottom row (`Shape.fluid_connections`).
---@return bpgen.InputSideRequest
function Builder:input_side_request()
  local geometry, names = self.geometry, self.names
  return {
    column = self:machine_column(), connections = assert(geometry.fluid_connections, "layout: the machines of a column with a fluid have their pipe connections"),
    inserters = geometry.input_count, inserter = self:inserter_name(geometry.input_tier), pipe_to_ground = shared_names.required(names, "pipe_to_ground"),
    pole = names.pole, pole_reach = self.pole_reach, pole_wire_distance = names.pole_wire_distance,
    inserter_column = geometry.input_inserter_column, tunnel_column = geometry.pipe_tunnel_column,
  }
end

-- The rows of the input inserters of machine `index` when the machines take a fluid: the top and the bottom row, since the
-- middle row is the fluid connection. A machine with one inserter has it in its top row when it is the first of a pair and in
-- its bottom row when it is the second (see `input_side.inserter_rows`).
---@param index integer
---@return integer[]
function Builder:fluid_input_rows(index)
  local request = self:input_side_request()
  return input_side.inserter_rows(request.column, request.connections, index, request.inserters)
end

-- Works out where the poles of a column with a fluid and one input belt stand: in the free tiles of the tunnel column, west of
-- the belt, which reach the input inserters two tiles away (the poles of a column with woven belts are in `plan_weave`).
function Builder:plan_fluid()
  local geometry = self.geometry
  assert(geometry.size == weave.MACHINE_SIZE, "layout: a fluid is taken in by 3 x 3 machines")
  assert(self.draws_input_belt, "layout: the pipes of a fluid come from outside the column, not from the column before it")
  assert(geometry.long_count == 0, "layout: machines that take a fluid have no long-handed inserters")
  assert(not (geometry.powered_from_output or geometry.second_belt or geometry.fuel_weave), "layout: a fluid does not go with another weave")
  self.fluid_pole_rows = input_side.pole_rows(self:input_side_request())
end

-- Stores an entity and numbers it, because blueprints identify entities by number.
---@param entity bpgen.NewEntity
---@return bpgen.Entity
function Builder:add(entity)
  return entity_list.append(self.entities, entity)
end

-- Records a copper wire (see `entity_list.connect_poles`).
---@param from bpgen.Entity
---@param to bpgen.Entity
function Builder.connect_poles(from, to)
  entity_list.connect_poles(from, to)
end

---@param from bpgen.Entity
---@param to bpgen.Entity
function Builder:connect(from, to)
  Builder.connect_poles(from, to)
end

-- The tile row of the top edge of machine number `index` (from 0): see `output_side.machine_top`.
---@param index integer
---@return integer
function Builder:machine_top(index)
  return output_side.machine_top(self:machine_column(), index)
end

-- Where the machines of the column stand, for the code that decides where the inserters and the poles go (scripts/layout/output_side.lua). A column
-- with beacons has the rows of a beacon between the two machines of each pair, or between one pair and the next when its product leaves on two
-- belts (`Shape.output_split`), whose pairs of machines stand side by side.
---@return bpgen.MachineColumn
function Builder:machine_column()
  local geometry = self.geometry
  return {
    first_row = geometry.first_machine_row, spacing = geometry.spacing, size = geometry.size, count = self.machine_count,
    pair_gap = (geometry.beacon or geometry.gap_belt) and constants.BEACON_SIZE or nil,
    between_pairs = geometry.beacon and geometry.output_split or nil,
    lone_gap = geometry.gap_belt and self.machine_count % 2 == 1 or nil,
  }
end

-- The tile row of the first of `count` inserters in a column beside machine number `index` (from 0): see `output_side.inserter_top`.
---@param index integer
---@param count integer
---@return integer
function Builder:inserter_top(index, count)
  return output_side.inserter_top(self:machine_column(), index, count)
end

-- The tile row of the first input inserter of machine `index`, plain and long-handed together.
---@param index integer
---@return integer
function Builder:input_top(index)
  return self:inserter_top(index, self.geometry.input_count + self.geometry.long_count)
end

-- The tile row of the first plain input inserter of machine `index`. The input inserters follow the same pattern
-- as the machines: the plain ones, then the long-handed ones under them, for a machine whose inserters are in its top
-- rows, and the mirror image for one whose inserters are in its bottom rows (plain, long | long, plain for two
-- machines), so that the plain inserters of two machines side by side stand together too.
---@param index integer
---@return integer
function Builder:plain_input_top(index)
  if index % 2 == 1 then
    return self:input_top(index) + self.geometry.long_count
  end
  return self:input_top(index)
end

-- The tile row of the first long-handed input inserter of machine `index`.
---@param index integer
---@return integer
function Builder:long_input_top(index)
  if index % 2 == 1 then
    return self:input_top(index)
  end
  return self:input_top(index) + self.geometry.input_count
end

-- The tile row of the last plain input inserter, where the input belt ends (the long-handed ones reach over it to
-- another belt).
---@return integer
function Builder:last_input_row()
  if self.geometry.fluid then
    local rows = self:fluid_input_rows(self.machine_count - 1)
    return rows[#rows]
  end
  return self:plain_input_top(self.machine_count - 1) + self.geometry.input_count - 1
end

-- The tile row of the first long-handed input inserter, in the first machine.
---@return integer
function Builder:first_long_row()
  return self:long_input_top(0)
end

-- The tile row of the last long-handed input inserter, in the last machine.
---@return integer
function Builder:last_long_row()
  return self:long_input_top(self.machine_count - 1) + self.geometry.long_count - 1
end

-- The tile row of the last tile of the input belts that the column draws. Belt a of a column built wide ends in the exit
-- of its hop under belt b's detour, which comes two rows under the last inserter when that inserter is in the second row of
-- the pattern: after an odd number of 2 x 2 furnaces, and after one or two more than a multiple of four 3 x 3 furnaces (with beacons,
-- after an odd number of them).
---@return integer
function Builder:last_input_belt_row()
  local last = self:last_input_row()
  local woven = self.geometry.second_belt or self.geometry.fuel_weave
  if woven and self:weave_step(last) == 1 then
    return last + 2
  end
  return last
end

-- One past the last row of the weave of the two belts that come from below (see `Builder:add_belts_from_below`): whole patterns
-- of four rows down to the last input inserter.
---@return integer
function Builder:from_below_end_row()
  local last = self:last_input_row()
  return last + WEAVE_ROWS - self:weave_step(last)
end

-- The tile row of the first output inserter of machine number `index` (from 0).
---@param index integer
---@return integer
function Builder:output_inserter_row(index)
  if self.geometry.output_split then
    return split_belts.inserter_top(self:machine_column(), index, self.geometry.output_count)
  end
  return self:inserter_top(index, self.geometry.output_count)
end

-- The tile row of the last output inserter, where the last machine drops its product.
---@return integer
function Builder:last_output_row()
  return self:output_inserter_row(self.machine_count - 1) + self.geometry.output_count - 1
end

-- One past the last row of the column of machines.
---@return integer
function Builder:end_row()
  return output_side.end_row(self:machine_column())
end

-- One past the last row the output belt runs to: where the belt to the next column ends when that column shares it
-- (see `bpgen.SharedBelt`), else the end of the column.
---@return integer
function Builder:output_belt_end_row()
  return self.shared_belt and self.shared_belt.end_row or self:end_row()
end

-- Whether the output belt runs north, to the next column, which needs the plates of the lowest machines.
---@return boolean
function Builder:output_runs_north()
  return self.shared_belt ~= nil and self.shared_belt.direction == north
end

-- One past the last row that the column takes with its belts: the winding belt that runs north starts a tile past the
-- end of its belt, which it needs behind its first stub (see `Builder:add_winding_output_belt`).
---@return integer
function Builder:extent_end_row()
  local extent = self:end_row()
  if self.geometry.output_winds and self:output_runs_north() then
    extent = math.max(extent, self:output_belt_end_row() + 1)
  end
  if self.geometry.output_split then
    extent = math.max(extent, split_belts.end_row(self:machine_column()))
  end
  if self.geometry.fluid_output then
    extent = math.max(extent, self:fluid_output_end_row())
  end
  if self.feed_row then
    extent = math.max(extent, self.feed_row + 2) -- the inner of the two belts turns one row under the outer
  end
  if self.geometry.weave then
    local pole_rows = assert(self.weave_pole_rows, "layout: a column of woven belts has the rows of its poles")
    local first = math.min(self:woven().first_row, pole_rows[1] or 0) -- the rows before row 0 of the pattern are below the machines
    extent = math.max(extent, self:weave_row(first) + 1)
  end
  return extent
end

-- The place of a row in the weave of the input belts: 0 to `WEAVE_ROWS` - 1, from the first row of the column. Where a beacon stands between the two
-- machines of each pair, the weave goes by the pair: the pattern of four rows starts at the top of the first machine, one row of plain belt
-- follows it (`WEAVE_PLAIN_STEP`) and a second pattern ends in the last row of the second machine, so that the two input inserters of every
-- machine, in the rows beside the first pattern for the first machine and the second for the second, have a tile of each belt. Where the beacons
-- stand between the pairs of a split output, the two machines of a pair stand side by side, the first with its inserters in its top rows and the
-- second in its bottom rows, and so the patterns of four rows follow each other from the top of the pair, and the plain row comes last.
---@param row integer
---@return integer
function Builder:weave_step(row)
  local geometry = self.geometry
  if not geometry.beacon then
    return (row - geometry.first_row) % WEAVE_ROWS
  end
  local offset = (row - geometry.first_machine_row) % WEAVE_PAIR_ROWS
  if geometry.output_split then
    return offset == WEAVE_PAIR_ROWS - 1 and WEAVE_PLAIN_STEP or offset % WEAVE_ROWS
  end
  if offset < WEAVE_ROWS then
    return offset
  end
  return offset == WEAVE_ROWS and WEAVE_PLAIN_STEP or offset - WEAVE_ROWS - 1
end

-- The tile row of row `row` of the pattern of the woven input belts (see scripts/layout/weave.lua), which counts from the first row
-- the belts reach, in the way they run: here north, towards the first machine, since they come up from the arcs of the
-- columns that make what the machines eat. Row 0 is the last row of the last machine.
---@param row integer
---@return integer
function Builder:weave_row(row)
  return self:end_row() - 1 - row
end

-- The prototype name of the inserter of a tier.
---@param tier bpgen.InserterTier
---@return string
function Builder:inserter_name(tier)
  local names = {plain = self.names.inserter, fast = self.names.fast_inserter, bulk = self.names.bulk_inserter}
  return (assert(names[tier], "layout: a side of " .. tier .. " inserters needs the name of that inserter"))
end

-- How many rows the column would take if it had only the machines the work needs (a
-- machine that is used for a fifth counts as a fifth), with the beacon that stands between two of them when it has beacons. That grows in
-- step with the rate, so comparing two columns' lengths gives the same answer at any rate.
---@return number
function Builder:length_for_load()
  return self.load * (self.geometry.spacing + (self:machine_column().pair_gap or 0) / 2)
end

Builder.needs_pole_rows = needs_pole_rows -- the chain asks it too

return Builder
