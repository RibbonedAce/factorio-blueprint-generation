-- scripts/layout/chain.lua
-- The columns of a chain, one for each stage, side by side and joined by their belts and by wire, and the blueprint of one column on its own.
-- Part of the layout (scripts/layout.lua).

local constants = require("scripts.core.constants")
local split_belts = require("scripts.layout.split_belts")
local Builder = require("scripts.layout.builder")
-- each of these adds its methods to Builder
require("scripts.layout.builder.belts")
require("scripts.layout.builder.machines")
require("scripts.layout.builder.fluid_output")

local chain = {}

local north, south = defines.direction.north, defines.direction.south

-- The columns of a chain, left to right, joined by wire: the top output pole of each
-- column to the top input pole of the next.
---@param builders bpgen.Builder[]
local function wire_columns(builders)
  local sizes = {}
  for _, builder in ipairs(builders) do
    for name, size in pairs(builder:machine_sizes()) do
      sizes[name] = size
    end
  end
  ---@type bpgen.Builder|nil
  local previous
  for _, builder in ipairs(builders) do
    if previous then
      Builder.wire_far(previous.poles.output[1], builder.poles.input[1] or builder.poles.output[1], previous.entities, previous.names, sizes)
    end
    previous = builder
  end
end

-- How the belt between a column and the next one runs: down to the lower of the
-- two columns' last needs, and north when the column is the longer of the two for the
-- work it does, so that the plates of its lowest machines still pass the next
-- column's inserters (see the diagram of the chain in scripts/layout.lua). Otherwise it runs south,
-- which carries the plates on to the next column's lower machines. The lengths come
-- from the work and not from the machines built, so the belt runs the same way for
-- 1 item a minute and for 100 (owner, 2026-11-06 22:59). Equal lengths (within
-- rounding) run north.
---@param builder bpgen.Builder
---@param next_builder bpgen.Builder
local function share_belt(builder, next_builder)
  local last_pickup_row = next_builder:last_input_row()
  local runs_north = not next_builder.takes_fuel -- fuel is side-loaded at the head, which has to be the top
    and builder:length_for_load() >= next_builder:length_for_load() * (1 - constants.EPSILON) -- two lengths this close (relative) are equal
    and builder:last_output_row() >= last_pickup_row -- else a plate dropped on it would have no inserter ahead of it
  -- A belt that runs south only reaches the inserters under the first drop: a column that starts lower (`first_machine_row`) than the
  -- next one must not leave an inserter of it above that.
  assert(runs_north or next_builder.takes_fuel or next_builder:input_top(0) >= builder:machine_top(0),
    "layout: a column that starts lower than the next one, whose belt runs south, leaves the inserters above it without plates")
  builder.shared_belt = {
    end_row = math.max(builder:last_output_row(), last_pickup_row) + 1, -- no tail below the last inserter that uses the belt
    direction = runs_north and north or south,
  }
end

-- The row every column of a chain starts on: one below the pole row that a column
-- with pole rows needs above its first machine, so that all the columns line up. A column with a fluid and woven belts needs
-- the row above its first machine too, for the last tiles of its pattern and a pole.
---@param stages bpgen.StageLayout[]
---@return integer
local function chain_first_row(stages)
  for _, stage in ipairs(stages) do
    if Builder.needs_pole_rows(stage.shape) or (stage.shape.fluid_input and stage.shape.input_belts) then
      return 1
    end
  end
  return 0
end

-- Where column `index` of a chain of `count` goes. The last column's output belt is the
-- chain's product belt: `options.product_belt` says whether this chain draws it (and
-- may wind it) or whoever uses the block does.
---@param stage bpgen.StageLayout
---@param index integer
---@param count integer
---@param origin integer  tile column of the column's input belt
---@param first_row integer
---@param options bpgen.BlockOptions
---@return bpgen.Place
local function place_of(stage, index, count, origin, first_row, options)
  local is_last = index == count
  return {
    origin = origin,
    first_row = first_row,
    feeds_next = not (is_last and options.product_belt),
    draws_input_belt = index == 1,
    draws_output_belt = not is_last or options.product_belt,
    load = stage.load or stage.machine_count,
    takes_fuel = stage.fuel_feed ~= nil,
    beside_pipe = index == 1 and options.beside_pipe, -- only the first column of a block takes a fluid
  }
end

-- Joins a column whose output is split over two belts to the next one, which takes both (see `Builder:add_transfer`): the belts
-- turn under the longer of the two, its braid or the next column's weave.
---@param builder bpgen.Builder
---@param next_builder bpgen.Builder
local function link_two_belts(builder, next_builder)
  assert(next_builder.geometry.from_below, "layout: a split output is taken on only by a column that takes two belts")
  next_builder.feed_row = math.max(split_belts.end_row(builder:machine_column()), next_builder:from_below_end_row())
end

-- Where the column after `builder` starts: its output belt, which is the next column's input belt, or, after a split output, two
-- columns east of it, where the inner of the two belts turns up.
---@param builder bpgen.Builder
---@return integer
local function next_origin(builder)
  return builder.geometry.output_belt_column + (builder.geometry.output_split and 2 or 0)
end

-- Joins a column to the one before it by one belt or by two.
---@param before bpgen.Builder
---@param builder bpgen.Builder
local function join_to(before, builder)
  builder.before = before
  local join = before.geometry.output_split and link_two_belts or share_belt
  join(before, builder)
end

-- The names one column of a chain builds with: the shared ones, with the inserters chosen for its row and the tiers of its belts.
---@param stage bpgen.StageLayout
---@param names bpgen.SharedNames
---@return bpgen.SharedNames
local function names_of(stage, names)
  local own = stage.inserter_names or names -- the inserters chosen for the row of the column, else the blueprint's
  return {
    machine = stage.machine, recipe = stage.recipe, belt = names.belt, inserter = own.inserter,
    long_inserter = own.long_inserter, fast_inserter = own.fast_inserter, bulk_inserter = own.bulk_inserter, underground = names.underground, splitter = names.splitter,
    pipe = names.pipe, pipe_to_ground = names.pipe_to_ground,
    pole = names.pole, pole_supply_distance = names.pole_supply_distance, pole_wire_distance = names.pole_wire_distance,
    tiers = names.tiers, tier_of = stage.belt_tiers, -- the tiers of belts the blueprint is drawn with, and those of the belts of this column
  }
end

-- One builder per column of a chain, left to right, each starting where the previous
-- column's output belt is, and the belt between two columns shared (or two belts, side by side east of a split output).
---@param stages bpgen.StageLayout[]
---@param names bpgen.SharedNames
---@param entities bpgen.Entity[]
---@param options bpgen.BlockOptions
---@return bpgen.Builder[]
local function columns_of(stages, names, entities, options)
  local builders = {}
  local origin = 0
  local first_row = chain_first_row(stages)
  for index, stage in ipairs(stages) do
    local stage_names = names_of(stage, names)
    local place = place_of(stage, index, #stages, origin, first_row, options)
    local builder = Builder.new(stage.machine_count, stage_names, stage.shape, entities, place)
    builders[index] = builder
    origin = next_origin(builder)
    if index > 1 then
      join_to(builders[index - 1], builder)
    end
    assert(not builder.takes_fuel or (index > 1 and not builders[index - 1].geometry.has_pole_rows),
      "layout: fuel comes down beside the output inserters of the column before, which needs a column with no pole row")
  end
  return builders
end

-- Where the fuel has to arrive for each column of the chain that takes it from the belt before it.
---@param stages bpgen.StageLayout[]
---@param builders bpgen.Builder[]
---@return bpgen.FuelFeed[]
local function fuel_feeds_of(stages, builders)
  local feeds = {}
  for index, builder in ipairs(builders) do
    if builder.takes_fuel then
      local woven = builder.geometry.fuel_weave
      feeds[#feeds + 1] = {
        stage = stages[index], belt_column = builder.geometry.input_belt_column + (woven and 1 or 0), row = builder.geometry.first_row, woven = woven,
      }
    end
  end
  return feeds
end

-- The poles of every column.
---@param builders bpgen.Builder[]
---@return bpgen.Entity[]
local function poles_of(builders)
  local poles = {}
  for _, builder in ipairs(builders) do
    for _, side in ipairs({builder.poles.input, builder.poles.output}) do
      for _, pole in ipairs(side) do
        poles[#poles + 1] = pole
      end
    end
  end
  return poles
end

-- One past the last row of the tallest column (and of the winding belt that runs north, which starts below the end of
-- its belt). When the first column is fed raw items, also one past the free row that
-- its belts need under their last tile, which would otherwise flow into whatever runs under the column (the last
-- machine of an odd number has its inserters in its bottom rows, so the belt reaches the bottom of the column). A column
-- that eats what other columns make has the rest of its belt drawn by whoever uses it.
---@param builders bpgen.Builder[]
---@param raw_fed boolean  whether the first column is fed raw items
---@return integer
local function tallest_end_row(builders, raw_fed)
  local height = 0
  for _, builder in ipairs(builders) do
    height = math.max(height, builder:extent_end_row())
    if builder.geometry.fuel_weave then
      height = math.max(height, builder:last_input_belt_row() + 2) -- the belt of its fuel ends in an exit, like a belt of raw items
    end
  end
  if raw_fed then
    height = math.max(height, assert(builders[1], "layout: a chain has a column"):last_input_belt_row() + 2)
  end
  return height
end

-- Where the belts of raw items start, in the block's frame: the input belt of the first column, and its second input belt
-- when the column draws one (every machine of such a column has an inserter that takes from it).
---@param stage bpgen.StageLayout
---@param first bpgen.Builder  the builder of the first column
---@return bpgen.RawBelt[]
local function raw_belts_of(stage, first)
  local geometry = first.geometry
  ---@type bpgen.RawBelt[]
  local belts = {{stage = stage, column = geometry.input_belt_column, row = geometry.first_row}}
  if geometry.second_belt then
    belts[2] = {stage = stage, column = geometry.input_belt_column - 1, row = geometry.first_row}
  end
  return belts
end

-- Where what the first column of a chain takes in comes from, in the block's frame (see `bpgen.Block`): the rows of its second
-- input belt (of a column with long-handed inserters), the rows of the trunks of its woven belts, and the top of its trunk of
-- pipes, or, for a column that draws from the pipe beside it, the column of its underground pipes. A column without them leaves
-- them out.
---@param block bpgen.Block
---@param first bpgen.Builder  the builder of the first column
local function add_input_rows(block, first)
  local geometry = first.geometry
  block.long_rows = geometry.long_count > 0 and {first = first:first_long_row(), last = first:last_long_row()} or nil
  block.trunk_rows = geometry.weave and first:trunk_rows() or nil
  if geometry.fluid and first.beside_pipe then
    block.pipe_taps = geometry.pipe_tunnel_column
  elseif geometry.fluid then
    block.pipe_trunk = {column = geometry.pipe_tunnel_column - 1, row = geometry.first_row}
  end
end

-- The rows where the output inserters of the last column drop onto the product belt, which whoever uses the block takes on from the end
-- of the belt: the rows of the inserters when the belt is theirs to draw, and none (the rows after the belt) when the column drew a belt that
-- winds, which runs to the end of the column and leaves by its outer column, or two belts (a split output), which end side by side in the
-- row before `split_belts.end_row`.
---@param last bpgen.Builder
---@param options bpgen.BlockOptions
---@return {first: integer, last: integer}
local function output_rows_of(last, options)
  if last.geometry.output_count == 0 then -- the machines keep what they make: nothing drops on a belt
    return {first = last:end_row(), last = last:end_row() - 1}
  end
  if last.geometry.output_split and not options.product_belt then
    local after = split_belts.end_row(last:machine_column())
    return {first = after, last = after - 1}
  end
  if last.geometry.output_winds and not options.product_belt then
    return {first = last:output_belt_end_row(), last = last:output_belt_end_row() - 1}
  end
  return {first = last:machine_top(0), last = last:last_output_row()}
end

-- `stages` go from the one fed raw items (or, for a column that eats what other columns
-- make, that column alone, whose input belt whoever uses it extends) to the last. Returns the
-- chain as a block: its entities, which are numbered from 1 in
-- a frame whose x = 0 is the input belt of the first column and y = 0 its first row, and
-- what whoever uses it needs to know about it (see `bpgen.Block`). The belt of the first
-- column is listed in `raw_belts`, as if it carried raw items: whoever uses a column that
-- is not fed raw items ignores it.
---@param stages bpgen.StageLayout[]  at least one
---@param names bpgen.SharedNames
---@param options bpgen.BlockOptions
---@return bpgen.Block
function chain.chain_block(stages, names, options)
  local entities = {}
  local builders = columns_of(stages, names, entities, options)
  for _, builder in ipairs(builders) do
    builder:add_belts()
    if builder.geometry.from_below then
      assert(builder.before, "layout: a column fed from below has the column before it"):add_transfer(builder)
    end
    builder:add_machines()
    builder:wire_poles()
  end
  wire_columns(builders)
  local first, last, first_stage = assert(builders[1], "layout: a chain has a column"), assert(builders[#builders], "layout: no last column"), assert(stages[1], "layout: no stage")
  local block = {
    entities = entities,
    poles = poles_of(builders),
    product_column = last.geometry.output_belt_column,
    output_rows = output_rows_of(last, options),
    height = tallest_end_row(builders, first_stage.suppliers == nil or first_stage.feed ~= nil),
    raw_belts = raw_belts_of(first_stage, first),
    fuel_feeds = fuel_feeds_of(stages, builders),
  } --[[@as bpgen.Block]] -- the rows of what the first column takes in are added just below
  add_input_rows(block, first)
  return block
end

-- The columns of a chain, from the raw items to the final product, which is drawn
-- (and may wind) at the end.
-- names: {belt, inserter, pole} prototype names (`machine` is each stage's own).
-- `stages` go from the one fed raw items to the one that makes the final product.
-- Returns a list of blueprint entities (tables with entity_number, name, position, ...).
---@param stages bpgen.StageLayout[]  at least one
---@param names bpgen.SharedNames
---@return bpgen.Entity[]
function chain.build_chain(stages, names)
  return chain.chain_block(stages, names, {product_belt = true}).entities
end

-- One column on its own: a chain of one stage.
-- names: {machine, recipe (optional), belt, inserter, pole} prototype names.
-- Returns a list of blueprint entities (tables with entity_number, name, position, ...).
---@param machine_count integer  at least 1
---@param names bpgen.Names
---@param shape bpgen.Shape  the machine size must be one `layout.supports_machine_size` accepts
---@return bpgen.Entity[]
function chain.build(machine_count, names, shape)
  return chain.build_chain({{machine_count = machine_count, machine = names.machine, recipe = names.recipe, shape = shape}}, names)
end

return chain
