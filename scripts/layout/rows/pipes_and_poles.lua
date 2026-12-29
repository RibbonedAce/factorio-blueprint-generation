-- scripts/layout/rows/pipes_and_poles.lua
-- The pipes and wires that join the columns of a row: the links from the blocks that make a fluid, the trunks of pipes and the pumps where the fluids
-- come in, and the poles that join the columns into one network. Part of the rows (scripts/layout/rows.lua).

local constants = require("scripts.core.constants")
local corner_entries = require("scripts.layout.inputs.corner_entries")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")
local inputs = require("scripts.layout.inputs.inputs")
local layout = require("scripts.layout")
local pipe_spread = require("scripts.layout.rows.pipe_spread")
local poles = require("scripts.layout.finishing.poles")
local shared_names = require("scripts.core.shared_names")
local column_tree = require("scripts.layout.rows.column_tree")
local trunk_pumps = require("scripts.layout.rows.trunk_pumps")

local pipes_and_poles = {}

local north, east, south = defines.direction.north, defines.direction.east, defines.direction.south

-- The tiles a machine covers on a side, by the machine's name.
---@param columns bpgen.Column[]
---@return table<string, integer>
local function machine_sizes(columns)
  local sizes = {}
  for _, column in ipairs(columns) do
    for _, stage in ipairs(column.stages or {}) do
      sizes[stage.machine] = stage.shape.machine_size
      if stage.shape.beacon then
        sizes[stage.shape.beacon.name] = constants.BEACON_SIZE
      end
    end
    for machine, size in pairs(column.sizes or {}) do
      sizes[machine] = size
    end
  end
  return sizes
end

-- How many tiles each entity of the blueprint covers across and along the map.
---@param columns bpgen.Column[]
---@param names bpgen.SharedNames
---@return fun(entity: bpgen.Entity): integer, integer
local function footprint_of(columns, names)
  local sizes = machine_sizes(columns)
  return function(entity)
    return inputs.footprint(entity, names, sizes)
  end
end

-- What the bridge poles need to know of the blueprint: where they go (after its entities) and which tiles those cover.
---@param entities bpgen.Entity[]
---@param columns bpgen.Column[]
---@param names bpgen.SharedNames
---@return bpgen.PoleBridge
function pipes_and_poles.pole_bridge(entities, columns, names)
  return {
    entities = entities, taken = grid.taken_tiles(entities, footprint_of(columns, names)),
    pole = names.pole, wire_distance = assert(names.pole_wire_distance, "rows: the names give no wire distance for the pole"),
  }
end

-- Whether the tiles of a row from tile column `first` to `last` are free (they are when there are none).
---@param taken table<number, true>
---@param first integer
---@param last integer
---@param y integer
---@return boolean
local function is_row_free(taken, first, last, y)
  for x = first, last do
    if taken[grid.key(x, y)] then
      return false
    end
  end
  return true
end

-- The rows of a set, from the top.
---@param set table<integer, true>
---@return integer[]
local function sorted_rows(set)
  local list = {}
  for row in pairs(set) do
    list[#list + 1] = row
  end
  table.sort(list)
  return list
end

-- Joins the pipe of the block that makes the fluid a final column takes to the trunk of the pipes of the column, past a pole of the block east of
-- its pipe: along the first row where both have a pipe and the tiles between them are free. The blocks are placed already, so their entities are
-- where they are in the blueprint.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param taken table<number, true>
---@param final bpgen.Column  with a `supplier_column`, placed
local function add_link(entities, names, taken, final)
  local supplier = column_tree.placed(final.supplier_column --[[@as bpgen.Column]])
  local placed = column_tree.placed(final)
  local pipe_trunk = assert(placed.block.pipe_trunk, "rows: the column that takes a fluid has no trunk of pipes")
  local out_x, trunk_x = supplier.x0 + supplier.block.product_column, placed.x0 + pipe_trunk.column
  assert(trunk_x > out_x, "rows: the pipes of a column that takes a fluid are not east of the block that makes it")
  local trunk_rows = column_tree.pipe_rows(placed.block, names, trunk_x)
  for _, y in ipairs(sorted_rows(column_tree.pipe_rows(supplier.block, names, out_x))) do
    if trunk_rows[y] and is_row_free(taken, out_x + 1, trunk_x - 1, y) then
      for x = out_x + 1, trunk_x - 1 do
        entity_list.append(entities, {name = shared_names.required(names, "pipe"), position = grid.position(x, y)})
      end
      return
    end
  end
  error("rows: the pipe of a block that makes a fluid cannot be joined to the trunk of the pipes of the column that takes it")
end

-- The trunk of pipes that goes on down beside the underground pipes of a column, from the pipe of the block that makes the fluid.
---@class bpgen.PipeTrunk
---@field x integer  the tile column
---@field pipe_first integer  the first row of the pipe of the block
---@field first integer  the first row that has no pipe yet: the pipe of the block is above it
---@field last integer  the last row, that of the lowest underground pipe
---@field pumps? table<integer, true>  the first row of each pump that breaks it (see scripts/layout/rows/trunk_pumps.lua)

-- The first row of each pump that breaks a trunk, so that no run of its pipes spans more than a pipeline may. The run starts where the
-- pipe of the block does, which is as far up as the pipes joined to it go (the flood fill of `pipe_spread`).
---@param entities bpgen.Entity[]  the blocks and the columns, placed
---@param names bpgen.SharedNames
---@param trunk bpgen.PipeTrunk
---@return table<integer, true>
local function pump_rows(entities, names, trunk)
  local top = pipe_spread.rows_of(entities, names, trunk.x, trunk.pipe_first)
  local can_pump = trunk_pumps.place_check(entities, names, trunk.x, layout.pole_reach(names.pole_supply_distance))
  local longest = assert(names.pipeline_tiles, "rows: the names give no length a pipeline may have")
  local rows = {}
  for _, row in ipairs(trunk_pumps.rows(top, trunk.first, trunk.last, longest, can_pump)) do
    rows[row] = true
  end
  return rows
end

-- Draws a trunk from its first row to its last: plain pipes, and a pump facing down, the way the fluid goes from the block, in the two
-- rows from each of its `pumps`. Gives the rows that have a pipe.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param taken table<number, true>
---@param trunk bpgen.PipeTrunk  with its `pumps`
---@return table<integer, true> piped
local function add_trunk(entities, names, taken, trunk)
  local pumps = assert(trunk.pumps, "rows: the trunk has not been given its pumps")
  local piped, y = {}, trunk.first
  while y <= trunk.last do
    local length = pumps[y] and 2 or 1
    for row = y, y + length - 1 do
      assert(not taken[grid.key(trunk.x, row)], "rows: the pipe of a block that makes a fluid cannot go on down beside the column that takes it")
    end
    if length == 2 then
      entity_list.append(entities, {name = shared_names.required(names, "pump"), position = grid.position(trunk.x, y, 1, 2), direction = south})
    else
      entity_list.append(entities, {name = shared_names.required(names, "pipe"), position = grid.position(trunk.x, y)})
      piped[y] = true
    end
    y = y + length
  end
  return piped
end

-- Takes the pipe of the block that makes the fluid on down beside the underground pipes of the column that draws from it, to the
-- lowest of them, with pumps where the run of pipes would be longer than a pipeline may. The blocks are placed already.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param taken table<number, true>
---@param final bpgen.Column  with a `supplier_column` and `block.pipe_taps`, placed
local function add_pipe_beside(entities, names, taken, final)
  local supplier = column_tree.placed(final.supplier_column --[[@as bpgen.Column]])
  local placed = column_tree.placed(final)
  local out_x = supplier.x0 + supplier.block.product_column
  local pipe_taps = assert(placed.block.pipe_taps, "rows: the column that draws from a pipe has no column of taps")
  assert(placed.x0 + pipe_taps == out_x + 1, "rows: the pipes of a column that takes a fluid are not right east of the block that makes it")
  local pipe = column_tree.pipe_rows(supplier.block, names, out_x)
  local taps, out_rows = sorted_rows(column_tree.tap_rows(placed.block, names, out_x + 1)), sorted_rows(pipe)
  local pipe_first, pipe_last = assert(out_rows[1], "rows: the block that makes the fluid has a pipe"), assert(out_rows[#out_rows], "rows: the block that makes the fluid has a pipe")
  local trunk = {x = out_x, pipe_first = pipe_first, first = pipe_last + 1, last = assert(taps[#taps], "rows: a column that takes a fluid has taps")} --[[@as bpgen.PipeTrunk]] -- its pumps are given next
  trunk.pumps = pump_rows(entities, names, trunk)
  for y in pairs(add_trunk(entities, names, taken, trunk)) do
    pipe[y] = true
  end
  for _, y in ipairs(taps) do
    assert(pipe[y], "rows: an underground pipe of a column that takes a fluid has no pipe of the block that makes it beside it")
  end
end

-- Joins the pipe of every block that makes a fluid to the column that takes it: the column draws from it where it stands beside the
-- column's underground pipes (`add_pipe_beside`), else it is joined to the column's trunk (`add_link`).
---@param entities bpgen.Entity[]
---@param columns bpgen.Column[]  placed
---@param names bpgen.SharedNames
function pipes_and_poles.add_supplier_links(entities, columns, names)
  local size_of = footprint_of(columns, names)
  local taken, counted = {}, 0 -- the tiles of the first `counted` entities: a join only reads the set, and adds entities that the next one sees
  for _, column in ipairs(columns) do
    if column.supplier_column then
      local join = column_tree.placed(column).block.pipe_taps and add_pipe_beside or add_link
      grid.add_taken_tiles(taken, entities, counted + 1, size_of)
      counted = #entities
      join(entities, names, taken, column)
    end
  end
end

-- The most tiles of pipe that one pump serves: a pipe system longer than that needs another pump.
local MOST_PIPES_OF_A_PUMP = 320

local PIPE_REACH = constants.PIPE_REACH

-- The first entry of the pipes of the blocks made apart is this many rows above the first row of the blueprint, so that the display panel of the
-- belt that comes in at its first row has room (see scripts/layout/finishing/labels.lua).
local ENTRY_TOP = -2

-- The trunk of the pipes of a column that takes its fluid from the pump of the water inlet, in the frame of its block; nil for a column that takes no
-- fluid, or takes it from a block.
---@param column bpgen.Column
---@return {column: integer, row: integer}|nil
function pipes_and_poles.pumped_trunk(column)
  return column.block and not column.supplier_column and column.block.pipe_trunk or nil
end

-- The tops of those trunks, as tiles.
---@param columns bpgen.Column[]  with their places
---@return {x: integer, y: integer}[]
function pipes_and_poles.pipe_trunks_of(columns)
  local trunks = {}
  for _, column in ipairs(columns) do
    local trunk = pipes_and_poles.pumped_trunk(column)
    if trunk then
      local placed = column_tree.placed(column)
      trunks[#trunks + 1] = {x = placed.x0 + trunk.column, y = placed.top + trunk.row}
    end
  end
  return trunks
end

-- The tiles the entities cover, as a set of `grid.key`s, and the top left corner of the blueprint.
---@param entities bpgen.Entity[]
---@param columns bpgen.Column[]
---@param names bpgen.SharedNames
---@return table<number, true> taken
---@return integer left
---@return integer top
local function covered_by(entities, columns, names)
  local size_of = footprint_of(columns, names)
  local left, top = math.huge, math.huge
  for _, entity in ipairs(entities) do
    local tile = grid.top_left_tile(entity.position, size_of(entity))
    left, top = math.min(left, tile.x), math.min(top, tile.y)
  end
  return grid.taken_tiles(entities, size_of), left --[[@as integer]], top --[[@as integer]] -- a blueprint has entities
end

-- Whether every tile of a column from row `first` to row `last` is free.
---@param taken table<number, true>
---@param x integer
---@param first integer
---@param last integer
---@return boolean
local function is_free_between(taken, x, first, last)
  for y = first, last do
    if taken[grid.key(x, y)] then
      return false
    end
  end
  return true
end

-- The pipe from the top of a trunk up to the pipe along the top of the blueprint (the row `row`): plain pipes when the tiles
-- between are free, else an underground pipe from the tile above the trunk to the row under the pipe along the top, under the
-- belts that run over the column (the trunks of the belts that come in, or the belts of raw items). Where that is further
-- than an underground pipe spans, one goes under each run of belts in turn (see `corner_entries.add_pipe_column`).
---@param entities bpgen.Entity[]
---@param taken table<number, true>
---@param names bpgen.SharedNames
---@param trunk {x: integer, y: integer}
---@param row integer
local function add_pipe_up(entities, taken, names, trunk, row)
  local function add(name, y, direction)
    entity_list.append(entities, {name = name, position = grid.position(trunk.x, y), direction = direction})
  end
  local exit, entrance = row + 1, trunk.y - 1
  if is_free_between(taken, trunk.x, exit, entrance) then
    for y = exit, entrance do
      add(names.pipe, y, north)
    end
    return
  end
  if entrance - exit >= PIPE_REACH then
    corner_entries.add_pipe_column(entities, {x = trunk.x, name = shared_names.required(names, "pipe")}, exit, entrance, {taken = taken, pipe_to_ground = names.pipe_to_ground})
    return
  end
  assert(not taken[grid.key(trunk.x, exit)] and not taken[grid.key(trunk.x, entrance)], "rows: the pipe of a column that takes a fluid has no free tile to go under the belts from")
  add(names.pipe_to_ground, entrance, south)
  add(names.pipe_to_ground, exit, north)
end

-- The column of the last trunk of pipes, or `left` (the first column of the blueprint) when there are none: the pump stands west
-- of the pipes, so each trunk needs room for it.
---@param trunks {x: integer, y: integer}[]
---@param left integer
---@return integer
local function last_trunk_column(trunks, left)
  local last = left
  for _, trunk in ipairs(trunks) do
    assert(trunk.x >= left + 2, "rows: a column that takes a fluid has no room beside its pipes for a pump")
    last = math.max(last, trunk.x)
  end
  return last
end

-- The row of the pipe along the top of the blueprint: the row above it, or two above when a trunk has belts over it (its
-- underground pipe comes out in the row above the blueprint).
---@param taken table<number, true>
---@param trunks {x: integer, y: integer}[]
---@param top integer  the first row of the blueprint
---@return integer
local function pipe_row_of(taken, trunks, top)
  for _, trunk in ipairs(trunks) do
    if not is_free_between(taken, trunk.x, top, trunk.y - 1) then
      return top - 2
    end
  end
  return top - 1
end

-- How many pipes there are among some entities, the underground ones included.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@return integer
local function pipes_among(entities, names)
  local pipes = 0
  for _, entity in ipairs(entities) do
    pipes = pipes + ((entity.name == names.pipe or entity.name == names.pipe_to_ground) and 1 or 0)
  end
  return pipes
end

-- Stops when the pipes of the pump of the water inlet are more than one pump serves: `brought` of them bring the water to the columns that take it, and
-- the others are in those columns. The pipes of the blocks made apart are not the pump's.
---@param brought integer
---@param columns bpgen.Column[]
---@param names bpgen.SharedNames
local function assert_one_pump_serves(brought, columns, names)
  local pipes = brought
  for _, column in ipairs(columns) do
    if pipes_and_poles.pumped_trunk(column) then
      pipes = pipes + pipes_among(assert(column.block, "rows: a column with a trunk has no block").entities, names)
    end
  end
  assert(pipes <= MOST_PIPES_OF_A_PUMP, "rows: the pipes of the columns that take a fluid are more than one pump serves")
end

-- The water inlet of a blueprint with columns that take a fluid, in the corner where the belts come in (the top left): a pipe
-- along the row above the blueprint (two above when a trunk has belts over it), from a pump facing east, whose input, where the
-- player brings the water, is free to the west, to the last trunk, and from every trunk up to it (see `add_pipe_up`). A pole beside the pump powers it. Returns that
-- pole, for the wires.
---@param entities bpgen.Entity[]
---@param columns bpgen.Column[]
---@param names bpgen.SharedNames
---@return bpgen.Entity
function pipes_and_poles.add_water_inlet(entities, columns, names)
  local taken, left, top = covered_by(entities, columns, names)
  local trunks = pipes_and_poles.pipe_trunks_of(columns)
  local last = last_trunk_column(trunks, left)
  local row = pipe_row_of(taken, trunks, top)
  local function add(entity)
    return entity_list.append(entities, entity)
  end
  local before = pipes_among(entities, names)
  for _, trunk in ipairs(trunks) do
    add_pipe_up(entities, taken, names, trunk, row)
  end
  for x = left + 2, last do
    add({name = names.pipe, position = grid.position(x, row), direction = north})
  end
  add({name = names.pump, position = grid.position(left, row, 2, 1), direction = east})
  assert_one_pump_serves(pipes_among(entities, names) - before, columns, names)
  return add({name = names.pole, position = grid.position(left, row - 1)})
end

-- Wires the poles of the columns into one network (see scripts/layout/finishing/poles.lua).
---@param columns bpgen.Column[]  at least one has a pole
---@param bridge? bpgen.PoleBridge  to put poles between two that are further apart than a wire reaches
---@param extra bpgen.Entity[]  the poles of the pumps (of the water inlet and of the entries of the blocks), which join them too, each alone
function pipes_and_poles.join_poles(columns, bridge, extra)
  local groups = {}
  for _, column in ipairs(columns) do
    for _, group in ipairs(column.block and (column.block.pole_groups or {column.block.poles}) or {}) do
      groups[#groups + 1] = group
    end
  end
  for _, pole in ipairs(extra) do
    groups[#groups + 1] = {pole}
  end
  poles.join(groups, bridge)
end

-- The start of a pipe of a block made apart, in the tiles of the blueprint, with the number of its column before its key.
---@param column bpgen.Column
---@param start bpgen.EntryStart
---@return bpgen.EntryStart
local function absolute_start(column, start)
  ---@type table<string, any>
  local copy = {}
  for key, value in pairs(start) do
    copy[key] = value
  end
  local placed = column_tree.placed(column)
  copy.key = column.index .. ":" .. start.key
  copy.joins = start.joins and (column.index .. ":" .. start.joins) or nil
  copy.x, copy.y = placed.x0 + start.x, placed.top + start.y
  return copy --[[@as bpgen.EntryStart]]
end

-- Makes the starts of one fluid one entry: of the starts that no other joins (those that bring a fluid in), the later ones join the first, and so do
-- the starts that joined them. The player brings each fluid once, and it divides itself where the pipes meet, as pipes do.
---@param starts bpgen.EntryStart[]
local function join_one_fluid(starts)
  local first_of, joined_to = {}, {}
  for _, start in ipairs(starts) do
    if not start.joins then
      local first = first_of[assert(start.fluid, "rows: a pipe of a block made apart does not say its fluid")]
      if first then
        joined_to[start.key] = first.key
      else
        first_of[start.fluid] = start
      end
    end
  end
  for _, start in ipairs(starts) do
    start.joins = joined_to[start.key] or (start.joins and joined_to[start.joins]) or start.joins
  end
end

-- The starts of the pipes of the blocks made apart, in the tiles of the blueprint.
---@param columns bpgen.Column[]  with their places
---@return bpgen.EntryStart[]
local function block_starts_of(columns)
  local starts = {}
  for _, column in ipairs(columns) do
    for _, start in ipairs(column.kind == "plants" and column.starts or {}) do
      if not start.belt then
        starts[#starts + 1] = absolute_start(column, start)
      end
    end
  end
  return starts
end

-- The trunks of the columns that take their fluid from the water inlet, as starts of pipes that the entries of the blocks can bring in.
---@param columns bpgen.Column[]  with their places
---@param names bpgen.SharedNames
---@return bpgen.EntryStart[]
local function trunk_starts_of(columns, names)
  local starts = {}
  for _, column in ipairs(columns) do
    local trunk = pipes_and_poles.pumped_trunk(column)
    if trunk then
      local placed = column_tree.placed(column)
      starts[#starts + 1] = {
        key = "trunk:" .. column.index, x = placed.x0 + trunk.column, y = placed.top + trunk.row, name = shared_names.required(names, "pipe"),
        fluid = assert(column.fed.inlet_fluid, "rows: a column that takes a fluid from the water inlet does not say which"),
      }
    end
  end
  return starts
end

-- Whether one of the starts of the blocks brings a fluid that one of the trunks takes (the water of concrete and of advanced oil processing).
---@param trunks bpgen.EntryStart[]
---@param block_starts bpgen.EntryStart[]
---@return boolean
local function share_a_fluid(trunks, block_starts)
  local taken = {}
  for _, trunk in ipairs(trunks) do
    taken[trunk.fluid] = true
  end
  for _, start in ipairs(block_starts) do
    if taken[start.fluid] then
      return true
    end
  end
  return false
end

-- Brings in the pipes of the blocks made apart, and the trunks of the columns given with them, at the top left corner where the belts come in:
-- each fluid once (see `join_one_fluid`), on a row of its own above the blueprint (above the pipe of the water inlet, when it has one) and down to
-- where it starts, under the belts that run over its column with an underground pipe (see scripts/layout/inputs/corner_entries.lua). A row longer than a
-- pipeline may be has pumps along it. Gives the entries, from the top.
---@param entities bpgen.Entity[]
---@param columns bpgen.Column[]  with their places
---@param names bpgen.SharedNames
---@param starts bpgen.EntryStart[]  of the pipes to bring in
---@param inlet_pole? bpgen.Entity  the pole of the pump of the water inlet
---@return bpgen.Supply[]
---@return bpgen.Entity[] poles  of the pumps of the entries
local function add_entries(entities, columns, names, starts, inlet_pole)
  if #starts == 0 then
    return {}, {}
  end
  join_one_fluid(starts)
  local fluid_of = {}
  for _, start in ipairs(starts) do
    if not start.joins then
      fluid_of[start.key] = start.fluid
    end
  end
  local taken, left = covered_by(entities, columns, names)
  pipe_spread.note(entities, names, starts)
  local top = (inlet_pole and grid.top_left_tile(inlet_pole.position).y - 1 or ENTRY_TOP) --[[@as integer]] -- a pole is one tile: its top left is whole
  local entries = corner_entries.add(entities, starts, {
    top = top, taken = taken, west = left, pipe_to_ground = assert(names.pipe_to_ground, "rows: the names give no underground pipe for the pipes of a block"),
    pump = names.pump, pole = names.pole, longest = assert(names.pipeline_tiles, "rows: the names give no length a pipeline may have"),
  })
  local supplies = {}
  for index, entry in ipairs(entries) do
    supplies[index] = {x = entry.x, y = entry.y, item = fluid_of[entry.key], type = "fluid"}
  end
  return supplies, corner_entries.poles_of(entries)
end

-- The fluid the columns of the water inlet take, nil when they do not say (a layout built from plain tables; the generator always does).
---@param columns bpgen.Column[]  with their places
---@return string|nil
local function inlet_fluid_of(columns)
  local fluid
  for _, column in ipairs(columns) do
    local named = pipes_and_poles.pumped_trunk(column) and column.fed and column.fed.inlet_fluid
    assert(not (fluid and named) or fluid == named, "rows: the columns of one water inlet take different fluids")
    fluid = fluid or named
  end
  return fluid
end

-- Where the player brings the water of the water inlet in: the tile of its pump, whose west side is free (the pump is the row below its pole).
---@param columns bpgen.Column[]  with their places
---@param inlet_pole bpgen.Entity  the pole of the pump of the water inlet
---@return bpgen.Supply|nil
local function water_supply_of(columns, inlet_pole)
  local fluid = inlet_fluid_of(columns)
  if not fluid then
    return nil
  end
  local pole_tile = grid.top_left_tile(inlet_pole.position) -- a pole is one tile: its top left is whole
  return {x = pole_tile.x --[[@as integer]], y = (pole_tile.y + 1) --[[@as integer]], item = fluid, type = "fluid", unlabelled = true}
end

-- Brings in the fluids: the water inlet of the columns that take a fluid, and the entries of the pipes of the blocks made apart. When a block brings
-- a fluid that a column takes too (the water of concrete and of advanced oil processing), the columns have no inlet of their own: their trunks join
-- the entries, so that the player brings each fluid once.
---@param entities bpgen.Entity[]
---@param columns bpgen.Column[]  with their places
---@param names bpgen.SharedNames
---@return bpgen.Supply[] entries  the pipes that come in, from the top (none for the water inlet)
---@return bpgen.Entity[] poles  of the pumps, the water inlet's last
---@return bpgen.Entity|nil inlet_pole
---@return bpgen.Supply|nil water  where the player brings the water of the water inlet in: the tile of the pump, whose west side is free
function pipes_and_poles.add_fluid_inlets(entities, columns, names)
  local starts = block_starts_of(columns)
  local trunks = #starts > 0 and trunk_starts_of(columns, names) or {}
  local inlet_pole, water
  if share_a_fluid(trunks, starts) then
    for _, trunk in ipairs(trunks) do
      starts[#starts + 1] = trunk
    end
  elseif #pipes_and_poles.pipe_trunks_of(columns) > 0 then
    inlet_pole = pipes_and_poles.add_water_inlet(entities, columns, names)
    water = water_supply_of(columns, inlet_pole)
  end
  local supplies, poles_of_pumps = add_entries(entities, columns, names, starts, inlet_pole)
  poles_of_pumps[#poles_of_pumps + 1] = inlet_pole
  return supplies, poles_of_pumps, inlet_pole, water
end

return pipes_and_poles
