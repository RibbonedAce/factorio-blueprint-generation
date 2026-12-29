-- scripts/layout/builder/machines.lua
-- The machines of a column with the inserters beside them, the poles that power them, the pipes of their fluid and the wires. Requiring this file
-- adds these methods to `bpgen.Builder` (scripts/layout/builder.lua). Part of the layout (scripts/layout.lua).

local constants = require("scripts.core.constants")
local grid = require("scripts.core.grid")
local input_side = require("scripts.layout.input_side")
local inputs = require("scripts.layout.inputs.inputs")
local output_side = require("scripts.layout.output_side")
local pole_chain = require("scripts.layout.finishing.poles")
local shared_names = require("scripts.core.shared_names")
local split_belts = require("scripts.layout.split_belts")
---@class (partial) bpgen.Builder  the class of scripts/layout/builder.lua, declared again so that the methods defined here are members of it
local Builder = require("scripts.layout.builder")

local north, west = defines.direction.north, defines.direction.west

-- The pattern of the woven belts of a column that draws them, which it has once its machines are planned (it is optional on `bpgen.Builder`, since
-- a column of one belt has none).
---@return bpgen.WeavePlan
function Builder:woven()
  return (assert(self.weave, "layout: a column of woven belts has no pattern yet"))
end

-- The rows of the poles beside the machines of each side, by machine number, which a column has once its machines are planned (`Builder:plan_side_poles`).
---@return {input: table<integer, integer>, output: table<integer, integer>}
function Builder:pole_rows_plan()
  return (assert(self.pole_plan, "layout: the poles beside the machines are not planned yet"))
end

-- The input inserters of a column that takes from woven belts: each in the row of the pattern that shows its belt.
function Builder:add_weave_inserters()
  local geometry = self.geometry
  local name = self:inserter_name(geometry.input_tier)
  local weave = self:woven()
  for _, inserter in ipairs(weave.inserters) do
    self:add({name = name, position = grid.position(geometry.input_inserter_column, self:weave_row(inserter.row)), direction = west})
  end
  for _, inserter in ipairs(weave.gap_inserters or {}) do -- the fourth belt, in the rows between the machines
    local position = grid.position(geometry.input_belt_column + inserter.column, self:weave_row(inserter.row))
    self:add({name = name, position = position, direction = defines.direction[inserter.pick]})
  end
end

-- The poles of a column that takes from woven belts: in the free tiles of the column beside the inner one (the inner one
-- itself, for machines with a pipe), which reach the input inserters. The list of the input side goes from the top down.
function Builder:add_weave_poles()
  local column = self.geometry.input_belt_column + self:woven().pole_column
  for index = #self.weave_pole_rows, 1, -1 do
    local pole = self:add({name = self.names.pole, position = grid.position(column, self:weave_row(self.weave_pole_rows[index]))})
    self.poles.input[#self.poles.input + 1] = pole
  end
end

-- `count` inserters of prototype `name` in a column, one under the next, from row `top`.
-- An inserter's `direction` is the side it PICKS UP from. All of them move things
-- eastward (belt -> machine, machine -> belt), so all pick up from the west.
---@param name string
---@param column integer
---@param top integer
---@param count integer
function Builder:add_inserters(name, column, top, count)
  for row = top, top + count - 1 do
    self:add({name = name, position = grid.position(column, row), direction = west})
  end
end

-- One pole on one side of the machines, at the given row, added to that side's top-to-bottom list, with no pole between it and the last.
---@param side "input"|"output"
---@param row integer
function Builder:place_pole(side, row)
  local geometry = self.geometry
  local column = side == "input" and geometry.input_inserter_column or geometry.output_inserter_column
  local pole = self:add({name = self.names.pole, position = grid.position(column, row)})
  self.poles[side][#self.poles[side] + 1] = pole
end

-- Which machines get a pole on one side, and where, for `count` inserters on the side: the machines from the top down,
-- each unless a pole above it reaches its inserters (a pole powers `pole_reach` tiles each way: two for a small pole,
-- three for a medium one, which so powers the inserters of two machines of a pair with one pole). A machine whose
-- inserters are in its top rows has its pole in the free tile under them, one whose inserters are in its bottom rows
-- in the free tile above them. With `whole_machine` the poles also have to reach every row of the machine, which is
-- where the inserters of a full side on the other side of it stand (`Shape.powered_from_output`).
---@param count integer
---@param whole_machine? boolean
---@return table<integer, integer>  the tile row of the pole of each machine that has one, by machine number from 0
function Builder:side_pole_plan(count, whole_machine)
  return output_side.pole_plan(self:machine_column(), count, self.pole_reach, whole_machine)
end

-- Whether a tile of the column of a side's inserters has an entity on it already.
---@param side "input"|"output"
---@param row integer
---@return boolean
function Builder:is_taken(side, row)
  local geometry = self.geometry
  local column = side == "input" and geometry.input_inserter_column or geometry.output_inserter_column
  local at = grid.position(column, row)
  for _, entity in ipairs(self.entities) do
    if entity.position.x == at.x and entity.position.y == at.y then
      return true
    end
  end
  return false
end

-- One pole on one side of the machines, at the given row, added to that side's top-to-bottom list. When a wire does not reach from the last pole of the
-- side to it, poles go between them first. The machines of the rocket silo are 9 rows tall, so the poles of the two machines of a pair stand 13 rows apart (the
-- inserters of the first are in its top rows, those of the second in its bottom rows), and the pole beside a beacon between them is 8 from each.
-- They stand in the column of the inserters, in the rows between the two, as few as it takes and evenly spaced, each a wire's reach from the one before it.
-- Machines of 3 x 3 have poles within a wire of each other, so they get none.
---@param side "input"|"output"
---@param row integer
function Builder:add_pole(side, row)
  local wire, poles = self.names.pole_wire_distance, self.poles[side]
  local last = poles[#poles]
  if wire and last then
    for _, between in ipairs(self:bridge_rows(side, (grid.top_left_tile(last.position).y) --[[@as integer]], row, math.floor(wire) --[[@as integer]])) do -- a pole is one tile: its row is whole
      self:place_pole(side, between)
    end
  end
  self:place_pole(side, row)
end

-- The rows of the poles that bridge a wire from the pole at row `from` to the one at `row`: as few as it takes, evenly spaced; and where one of those
-- rows has something on it (a machine of more than three tiles has inserters beside its rows, and the poles of two machines stand further apart), each
-- on the furthest free row within reach of the one before it. None when a wire reaches.
---@param side "input"|"output"
---@param from integer
---@param row integer
---@param reach integer  how far a wire runs, in rows
---@return integer[]
function Builder:bridge_rows(side, from, row, reach)
  local gap = row - from
  local steps, even = math.ceil(gap / reach), {}
  for step = 1, steps - 1 do
    local between = from + math.floor(step * gap / steps)
    if self:is_taken(side, between) then
      return self:free_rows_within(side, from, row, reach)
    end
    even[#even + 1] = between
  end
  return even
end

-- The rows of bridge poles on the furthest free row within `reach` of the one before, from `from` to within reach of `row`.
---@param side "input"|"output"
---@param from integer
---@param row integer
---@param reach integer
---@return integer[]
function Builder:free_rows_within(side, from, row, reach)
  local rows = {}
  while row - from > reach do
    ---@type integer|nil
    local found
    for candidate = from + reach, from + 1, -1 do
      if not self:is_taken(side, candidate) then
        found = candidate
        break
      end
    end
    assert(found, string.format("layout: the poles of two machines are further apart than a wire reaches, with no free tile between them for another (%s side, rows %d to %d, a wire reaches %d)", side, from, row, reach))
    rows[#rows + 1], from = found, found
  end
  return rows
end

-- The poles beside the free tiles of one machine's two sides.
---@param index integer
function Builder:add_machine_poles(index)
  local plan = self:pole_rows_plan()
  local input, output = plan.input[index], plan.output[index]
  if input then
    self:add_pole("input", input)
  end
  if output then
    self:add_pole("output", output)
  end
end

-- The input inserters of machine `index`, beside it: in the rows the pipe leaves them for a machine that takes a fluid, else
-- plain ones and then long-handed ones. A column of woven belts has the inserters its pattern says (`add_weave_inserters`).
---@param index integer
function Builder:add_input_inserters(index)
  local geometry = self.geometry
  if geometry.weave then
    return
  end
  if geometry.fluid then
    input_side.add_machine_inserters(self.entities, self:input_side_request(), index)
    return
  end
  self:add_inserters(self:inserter_name(geometry.input_tier),geometry.input_inserter_column, self:plain_input_top(index), geometry.input_count)
  if geometry.long_count > 0 then
    self:add_inserters(shared_names.required(self.names, "long_inserter"), geometry.input_inserter_column, self:long_input_top(index), geometry.long_count)
  end
end

-- The number of the beacon that stands right above machine `index` (from 0), or nil when none does: above the second machine of each pair, and, in a
-- column whose pairs stand side by side (`Shape.output_split`), above the third, the fifth, ... machine, which is the first of a pair.
---@param index integer
---@return integer|nil
function Builder:beacon_above(index)
  local column = self:machine_column()
  if not column.pair_gap then
    return nil
  end
  local first = 0
  if not column.lone_gap then
    first = column.between_pairs and 2 or 1
  end
  if index < first or (index - first) % 2 ~= 0 then
    return nil
  end
  return math.floor((index - first) / 2) -- the difference is even
end

-- Beacon number `number` of the column (see `output_side.beacon_top`): it stands between two machines. The poles of the machines are further from it
-- than they reach, and from each other than a wire does, so each side that has poles of its own gets one beside the beacon, in its middle row. (A
-- column with rows of poles has poles in the rows at both ends of the beacon: see `Builder:add_pole_rows`.) The rows of a column with a fourth belt
-- (`geometry.gap_belt`) hold no beacon, only that pole, which also powers the inserters of the belt in the columns of the beacon.
---@param number integer  from 0, top to bottom
function Builder:add_beacon(number)
  local geometry = self.geometry
  local top, size = output_side.beacon_top(self:machine_column(), number), constants.BEACON_SIZE
  if geometry.beacon then
    self:add({name = geometry.beacon.name, position = grid.position(geometry.machine_column, top, size, size), items = geometry.beacon.modules})
  end
  if geometry.has_pole_rows then
    return
  end
  for _, side in ipairs({"input", "output"}) do
    if next(self:pole_rows_plan()[side]) then -- the input side may be powered from the output side, or across the belt
      self:add_pole(side, top + 1)
    end
  end
end

-- One machine with its inserters, and its poles if it is one of those that get them. A machine with a beacon above it has the beacon first,
-- so that the poles of the column are added from the top down. `index` counts machines from 0 down the column.
---@param index integer
function Builder:add_machine_row(index)
  local geometry = self.geometry
  local size = geometry.size

  local beacon = self:beacon_above(index)
  if beacon then
    self:add_beacon(beacon)
  end
  local direction = (geometry.fluid or geometry.fluid_output) and west or nil -- its fluid connection is on the side it faces
  self:add({
    name = self.names.machine, position = grid.position(geometry.machine_column, self:machine_top(index), size, size),
    recipe = self.names.recipe, direction = direction, items = geometry.modules,
  })
  self:add_input_inserters(index)
  self:add_inserters(self:inserter_name(geometry.output_tier), geometry.output_inserter_column, self:output_inserter_row(index), geometry.output_count)

  if not geometry.has_pole_rows then
    self:add_machine_poles(index)
  end
end

-- The rows of poles, top to bottom: above the first machine, between machines and below the last, and, in a column with beacons, one more row
-- of poles under the first machine of each pair, beside the top of its beacon: the row above the second machine is a beacon further.
---@return integer[]
function Builder:pole_row_list()
  local rows = {}
  for index = 0, self.machine_count - 1 do
    rows[#rows + 1] = self:machine_top(index) - 1
    if self.geometry.beacon and index % 2 == 0 and index + 1 < self.machine_count then
      rows[#rows + 1] = output_side.beacon_top(self:machine_column(), math.floor(index / 2)) -- `index` is even
    end
  end
  rows[#rows + 1] = self:end_row() - 1
  return rows
end

-- The rows of poles above the first machine, between machines and below the last.
function Builder:add_pole_rows()
  for _, row in ipairs(self:pole_row_list()) do
    self:add_pole("input", row)
    self:add_pole("output", row)
  end
end

-- Whether a pole in one of the `rows` powers the inserter in `row`: it is no more than `reach` rows away.
---@param rows integer[]
---@param row integer
---@param reach integer
---@return boolean
local function reached_by(rows, row, reach)
  for _, pole_row in ipairs(rows) do
    if math.abs(pole_row - row) <= reach then
      return true
    end
  end
  return false
end

-- Whether there is a column before this one whose poles could power its input inserters across the belt between them: neither
-- has poles in rows between its machines or beside woven belts, and the two columns of inserters are within reach of a pole.
---@return boolean
function Builder:could_be_powered_across()
  local before, geometry = self.before, self.geometry
  if not before or geometry.has_pole_rows or before.geometry.has_pole_rows or geometry.weave or before.geometry.weave then
    return false
  end
  return geometry.input_inserter_column - before.geometry.output_inserter_column <= self.pole_reach
end

-- Whether the poles beside the output inserters of the column before power every input inserter of this column across the
-- belt between them, so that this column's input side needs no poles of its own: the belt is shared, so the two columns
-- of inserters stand one belt apart (two tiles for a belt one wide, which a small pole powers, three for the winding belt,
-- two wide, which only a medium pole does), and a pole of the column before is within reach of the row of every inserter.
-- Poles in rows between machines (a full side) and the poles beside woven belts are left as they are.
---@return boolean
function Builder:powered_across()
  if not self:could_be_powered_across() then
    return false
  end
  local geometry = self.geometry
  local before = assert(self.before, "layout: a column powered across the belt has none before it") -- `could_be_powered_across` found it
  local rows = {}
  for _, row in pairs(before:pole_rows_plan().output) do
    rows[#rows + 1] = row
  end
  local count = geometry.input_count + geometry.long_count
  for index = 0, self.machine_count - 1 do
    local first = self:inserter_top(index, count)
    for row = first, first + count - 1 do
      if not reached_by(rows, row, self.pole_reach) then
        return false
      end
    end
  end
  return true
end

-- The pipes of a column whose machines take a fluid: in the middle row of every machine an underground pipe that comes out
-- in the tile beside the machine, the end that opens east, under the belts from the tunnel column, the end that opens west,
-- which a trunk of pipes joins in the column beside it. The trunk goes from the first row of the column to the middle row of the
-- last machine; `rows` takes it on from its top to a pump. A column beside the pipe of the block that makes its fluid has no
-- trunk: that pipe is its trunk.
function Builder:add_fluid_pipes()
  local geometry, names = self.geometry, self.names
  local pipe = assert(names.pipe, "layout: the names give no pipe for the fluid")
  assert(names.pipe_to_ground, "layout: the names give no underground pipe for the fluid")
  local request = self:input_side_request()
  input_side.add_tunnels(self.entities, request)
  if self.beside_pipe then
    return
  end
  for row = geometry.first_row, self:machine_top(self.machine_count - 1) + request.connections[#request.connections] do
    self:add({name = pipe, position = grid.position(geometry.pipe_tunnel_column - 1, row), direction = north})
  end
end

-- The poles of the input side of a column with a fluid and one input belt, in the tunnel column.
function Builder:add_tunnel_poles()
  for _, row in ipairs(assert(self.fluid_pole_rows, "layout: the tunnel column of a fluid has no rows of poles yet")) do
    local pole = self:add({name = self.names.pole, position = grid.position(self.geometry.pipe_tunnel_column, row)})
    self.poles.input[#self.poles.input + 1] = pole
  end
end

-- Where the poles of the two sides of the machines go, when they stand in the free tiles beside them: the input side has none
-- when the output side powers it, when woven belts or pipes have poles of their own, or when the column before powers it across
-- the belt.
function Builder:plan_side_poles()
  local geometry = self.geometry
  local from_output = geometry.powered_from_output
  self.pole_plan = {
    input = (from_output or geometry.weave or geometry.fluid or self:powered_across()) and {} or self:side_pole_plan(geometry.input_count + geometry.long_count),
    output = self:output_pole_plan(),
  }
end

-- Where the poles of the output side go, by machine: none for machines with no output inserters (the rocket silo), whose input side then has poles of
-- its own that power the machines too.
---@return table<integer, integer>
function Builder:output_pole_plan()
  local geometry = self.geometry
  if geometry.output_count == 0 then
    return {}
  end
  if geometry.output_split then
    return split_belts.pole_plan(self:machine_column(), geometry.output_count)
  end
  return output_side.pole_plan(self:machine_column(), geometry.output_count, self.pole_reach, geometry.powered_from_output, geometry.fluid_output ~= nil)
end

-- What goes with the machines of a column that takes woven belts or a fluid: the inserters and poles of the weave, the pipes
-- and, beside one belt, the poles in the tunnel column.
function Builder:add_input_extras()
  local geometry = self.geometry
  if geometry.weave then
    self:add_weave_inserters()
    self:add_weave_poles()
  end
  if geometry.fluid then
    self:add_fluid_pipes()
    if not geometry.weave then
      self:add_tunnel_poles()
    end
  end
end

-- The machines with their inserters, and the poles: in rows between them when the
-- sides are full, otherwise in the free tiles beside them.
function Builder:add_machines()
  self:plan_side_poles()
  for index = 0, self.machine_count - 1 do
    self:add_machine_row(index)
  end
  self:add_input_extras()
  if self.geometry.has_pole_rows then
    self:add_pole_rows()
  end
  if self.geometry.fluid_output then
    self:add_fluid_output()
    self:add_belt_unloaders()
  end
end

-- The poles of the two lists, one from each, that stand closest together, and how far apart that is.
---@param first table<integer, bpgen.Entity>
---@param second table<integer, bpgen.Entity>
---@return bpgen.Entity from
---@return bpgen.Entity to
---@return number apart
local function closest_poles(first, second)
  ---@type bpgen.Entity|nil
  local best_from
  ---@type bpgen.Entity|nil
  local best_to
  ---@type number|nil
  local best_apart
  for _, from in ipairs(first) do
    for _, to in ipairs(second) do
      local dx, dy = from.position.x - to.position.x, from.position.y - to.position.y
      local apart = math.sqrt(dx * dx + dy * dy)
      if not best_apart or apart < best_apart then
        best_from, best_to, best_apart = from, to, apart
      end
    end
  end
  assert(best_from and best_to and best_apart, "layout: a side of the column has no pole to join")
  return best_from, best_to, best_apart
end

-- Chain the poles down each side, then join the two sides at the top (a column whose input side is powered from the
-- output side has poles on the output side only). The sides of a column that takes from woven belts or from a pipe are five
-- or six tiles apart, so they are joined where they stand closest.
function Builder:wire_poles()
  local poles = self.poles
  for _, side in ipairs({poles.input, poles.output}) do
    for i = 2, #side do
      self:connect(side[i - 1], side[i])
    end
  end
  if self.geometry.output_count == 0 then -- no output side: the poles of the input side are all there are
    return
  end
  -- `layout.build` needs at least one machine, so there is a first pole on the output side.
  if self.geometry.weave or self.geometry.fluid then
    local from, to, apart = closest_poles(poles.input, poles.output)
    local wire = self.names.pole_wire_distance
    assert(not wire or apart <= wire, "layout: the poles beside the belts are further from the poles beside the output side than a wire reaches")
    self:connect(from, to)
  elseif poles.input[1] then
    self:join_sides()
  end
end

-- Joins the first pole of the input side to the first of the output side. The two stand a machine's width and more apart (the size and a tile
-- each side), so for a machine wider than a wire reaches (a furnace of 8 x 8 from a mod, with a small pole) poles go on the free tiles
-- between them, found as `poles.join` finds them for the columns of a blueprint.
function Builder:join_sides()
  Builder.wire_far(self.poles.input[1], self.poles.output[1], self.entities, self.names, self:machine_sizes())
end

-- How many tiles each machine of the column covers across, by name: the machine and the beacon (a column's entities have no other that is bigger than one
-- tile, but for the belts' splitters and the pumps, which `inputs.footprint` knows).
---@return table<string, integer>
function Builder:machine_sizes()
  local sizes = {[self.names.machine] = self.geometry.size}
  if self.geometry.beacon then
    sizes[self.geometry.beacon.name] = constants.BEACON_SIZE
  end
  return sizes
end

-- Wires two poles. When a wire does not reach from one to the other (a column of big machines, or two columns whose machines differ in size), poles go
-- on the free tiles between them, found as `poles.join` finds them for the columns of a blueprint; `machine_sizes` says which tiles the machines of
-- every column in `entities` cover.
---@param from bpgen.Entity
---@param to bpgen.Entity
---@param entities bpgen.Entity[]  all of the blueprint so far, where the bridge poles go
---@param names bpgen.SharedNames
---@param machine_sizes table<string, integer>
function Builder.wire_far(from, to, entities, names, machine_sizes)
  local wire = names.pole_wire_distance
  local dx, dy = from.position.x - to.position.x, from.position.y - to.position.y
  if not wire or math.sqrt(dx * dx + dy * dy) <= wire then
    Builder.connect_poles(from, to)
    return
  end
  local taken = grid.taken_tiles(entities, function(entity)
    return inputs.footprint(entity, names, machine_sizes)
  end)
  pole_chain.join({{from}, {to}}, {entities = entities, taken = taken, pole = names.pole, wire_distance = wire})
end

return Builder
