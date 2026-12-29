-- scripts/layout/inputs/inputs.lua
-- The top band of a blueprint that takes one belt of each material (see .agents/inputs-plan.md and
-- scripts/layout/inputs/feeds.lua, which decides what feeds what): the belts that come in, the buses that divide
-- them, the mixers that put the ore on one lane and the fuel on the other, the trunks along the top
-- and the belts that come down from them to the chains. Pure, like scripts/layout.lua.
--
-- Circuits from iron plates and cables (i iron furnace, c copper furnace, O cable assembler, E circuit assembler,
-- } an inserter, + a pole, S a splitter, ( ) the entrance and the exit of an underground belt that runs east):
--
--       012345678901234567890123456789012
--    0 |>>v.......................^}EEE}v|   the coal comes in and runs down its bus, column 2
--    1 |..v.......................^}EEE+v|
--    2 |>(v.)v....................^+EEE.v|   the copper ore goes under the bus and turns south into the copper mixer
--    3 |..SS.>>>>>>>>>v...........^......|   the splitter of the bus; the copper trunk (its first tile is the mixer)
--    4 |..v>>^........v...........^......|   the coal turns north into the copper mixer; the copper belt comes down
--    5 |>(v.)v........v}cc}v}OOO}v^......|   the iron ore goes under the bus and turns south into the iron mixer
--    6 |..v..>>>v......+cc+.+OOO}v^......|   the iron trunk, which turns south in column 8, at the iron furnaces
--    7 |..>>>^..v............OOO+>^......|   the end of the bus: the coal turns north into the iron mixer
--    8 |........v}ii}v............^......|
--    9 |.........+ii+v>>>>>>>>>>>>^......|   the iron plates reach belt a (column 26) through the lane gadget of rows 9 and 10
--   10 |.............>>^.................|
--
-- With N buses (the pure belts that feed two trunks or more), the rules are:
--   * a bus comes in at row b (0 for the one furthest east), runs east to column 4N - 2 - 4b and down it; a
--     splitter above every feeder but the last sends the feeder out to the east. A pure belt that feeds one
--     trunk comes in at x = 0 on the row of its feeder.
--   * a feeder runs east along its row to the column before the mixer. Where a bus stands in its way it goes
--     under it (in at the column before the bus, out two after it); buses are 4 columns apart so that an exit
--     and the next entrance can be side by side.
--   * the mixer of a trunk with two items is in column 4N + 1: the trunk's first tile faces east with nothing
--     behind it, the ore feeder turns south into its north side and the fuel feeder north into its south side.
--     A belt fed from both sides stays straight, so each side-loads one lane. A trunk with one item has no mixer:
--     its feeder row is the trunk.
--   * the trunks are 3 rows apart (the ore feeder above, the fuel feeder below), the first N + 2 rows from the
--     top (1 without a bus). A trunk runs east; at each of its leaves but the last a splitter facing east (the
--     leaf's column minus 1) sends the leaf's belt out, and the trunk turns south at the last.
--   * the belt of a leaf comes down from the trunk, under every trunk below that reaches further east than the
--     leaf (in the row before the trunk, out the row after it).
--   * the columns of the blueprint start in column 4N + 4.

local band_flows = require("scripts.layout.inputs.band_flows")
local belt_names = require("scripts.generator.belts.names")
local grid = require("scripts.core.grid")

local inputs = {}

local north, east, south = defines.direction.north, defines.direction.east, defines.direction.south

-- Buses stand this many columns apart, so that where a feeder goes under a bus the exit and the next entrance can be side by side.
local BUS_SPACING = 4
-- A trunk takes this many rows: the ore feeder above it, the trunk, the fuel feeder below.
local TRUNK_ROWS = 3
-- The fewest rows between two feeders of one bus (see `feeder_rows`).
local MIN_FEEDER_GAP = 2
-- The fewest tiles an underground belt has to span: a feeder goes under a bus from the tile before it to the tile two after it.
inputs.MIN_REACH = 3
local MIN_REACH = inputs.MIN_REACH
-- How far a feeder row is from its trunk's row, by the role of the feeder.
local FEEDER_OFFSET = {a = -1, b = 1, pure = 0}

-- A value that an earlier phase of the layout gives (the row of a trunk, the column of a bus, the column a leaf's belt comes down), or a stop that
-- names it when that phase has not run.
---@param value integer|nil  a row or a column of the layout
---@param what string
---@return integer
local function laid(value, what)
  return (assert(value, "inputs: " .. what .. " is not laid out yet"))
end

-- The first item of a trunk, which they all have.
---@param items string[]
---@return string
local function first_item(items)
  return (assert(items[1], "inputs: a belt of the band carries no item"))
end

-- The name of the first item that a leaf takes, which they all take.
---@param leaf bpgen.FeedLeaf
---@return string
local function first_leaf_item(leaf)
  return (assert(leaf.feed.items[1], "inputs: a leaf takes no item")).name
end

-- The entities of the top band as they are drawn, without their numbers.
---@class bpgen.Band
---@field entities bpgen.NewEntity[]
---@field names bpgen.SharedNames
---@field buses bpgen.PureBelt[]
---@field supplies bpgen.Supply[]
---@field tier_for? fun(per_lane: number, item: string): bpgen.BeltTierNames|nil  the tier of belts that carry that much on a lane (nil: the blueprint's)
local Band = {}
Band.__index = Band

---@param names bpgen.SharedNames
---@param buses bpgen.PureBelt[]
---@param tier_for? fun(per_lane: number, item: string): bpgen.BeltTierNames|nil
---@return bpgen.Band
local function new_band(names, buses, tier_for)
  return setmetatable({entities = {}, names = names, buses = buses, supplies = {}, tier_for = tier_for}, Band)
end

-- The tier the belts of the band that carry `per_lane` items a minute of `item` on their busiest lane are drawn with: the one the policy of the belts
-- gives them, or nil for the blueprint's (the band draws with that unless a policy gives a slower tier, which the belt carries).
---@param per_lane number
---@param item string
---@return bpgen.BeltTierNames|nil
function Band:tier_of(per_lane, item)
  return self.tier_for and self.tier_for(per_lane, item) or nil
end

---@param column integer
---@param row integer
---@param way defines.direction
---@param tier? bpgen.BeltTierNames  the names of the tier of this belt (the blueprint's when nil)
function Band:add_belt(column, row, way, tier)
  self.entities[#self.entities + 1] = {name = (tier or self.names).belt, position = grid.position(column, row), direction = way}
end

-- A splitter covers two tiles across the way it faces, from (column, row): to the east of it when it faces north
-- or south, under it when it faces east or west. It has the tier of the belt that goes into it.
---@param column integer
---@param row integer
---@param way defines.direction
---@param tier? bpgen.BeltTierNames
function Band:add_splitter(column, row, way, tier)
  local width, height = 1, 2
  if way == north or way == south then
    width, height = 2, 1
  end
  local name = assert((tier or self.names).splitter, "inputs: the names give no splitter for the band")
  self.entities[#self.entities + 1] = {name = name, position = grid.position(column, row, width, height), direction = way}
end

---@param column integer
---@param row integer
---@param way defines.direction
---@param kind "input"|"output"  the entrance or the exit
---@param tier? bpgen.BeltTierNames  an entrance and its exit have the same tier
function Band:add_underground(column, row, way, kind, tier)
  local name = assert((tier or self.names).underground, "inputs: the names give no underground belt for the band")
  self.entities[#self.entities + 1] = {name = name, position = grid.position(column, row), direction = way, type = kind}
end

-- Belts east along `row` from column `first` to column `last`.
---@param first integer
---@param last integer
---@param row integer
---@param tier? bpgen.BeltTierNames
function Band:add_across(first, last, row, tier)
  for column = first, last do
    self:add_belt(column, row, east, tier)
  end
end

-- The bus whose entrance is the tile at `column` in `row`: a feeder there goes under it.
---@param column integer
---@param row integer
---@return bpgen.PureBelt|nil
function Band:bus_ahead(column, row)
  for _, bus in ipairs(self.buses) do
    if laid(bus.column, "the column of a bus") - 1 == column and row >= laid(bus.entry, "the entry of a bus") and row <= laid(bus.last, "the last row of a bus") then
      return bus
    end
  end
  return nil
end

-- Belts east along `row` from column `first` to column `last`, going under the buses that stand in the way in that row.
---@param row integer
---@param first integer
---@param last integer
---@param tier? bpgen.BeltTierNames
function Band:add_route(row, first, last, tier)
  local column = first
  while column <= last do
    local bus = self:bus_ahead(column, row)
    if bus then
      local bus_column = laid(bus.column, "the column of a bus")
      self:add_underground(column, row, east, "input", tier)
      self:add_underground(bus_column + 2, row, east, "output", tier)
      column = bus_column + 3
    else
      self:add_belt(column, row, east, tier)
      column = column + 1
    end
  end
end

-- How many tiles a splitter covers across and along the map: two across the way it faces.
---@param splitter bpgen.Entity
---@return integer width
---@return integer height
local function splitter_footprint(splitter)
  local across_x = splitter.direction == north or splitter.direction == south
  return across_x and 2 or 1, across_x and 1 or 2
end

-- How many tiles a pump covers across and along the map: two along the way it faces, one across.
---@param pump bpgen.Entity
---@return integer width
---@return integer height
local function pump_footprint(pump)
  local along_y = pump.direction == north or pump.direction == south
  return along_y and 1 or 2, along_y and 2 or 1
end

-- How many tiles an entity of the blueprint covers across and along the map: a splitter two across the way it faces, a pump
-- two along it, a machine as many as `machine_sizes` says of its name (a number for a square one, its width and height as it stands for
-- one that is not: a boiler), anything else (belts, inserters, poles) one.
---@param entity bpgen.Entity
---@param names bpgen.SharedNames
---@param machine_sizes table<string, integer|bpgen.MachineTiles>  the tiles of each machine, by name
---@return integer width
---@return integer height
function inputs.footprint(entity, names, machine_sizes)
  if belt_names.is_splitter(names, entity.name) then
    return splitter_footprint(entity)
  end
  if entity.name == names.pump then
    return pump_footprint(entity)
  end
  local size = machine_sizes[entity.name] or 1
  if type(size) == "table" then
    return size.width, size.height
  end
  return size, size
end

-- The tile column of the mixers: after the buses, which are 4 columns apart, the first one 3 columns before it.
---@param plan bpgen.FeedPlan
---@return integer
local function mixer_column(plan)
  return BUS_SPACING * #plan.buses + 1
end

-- The tile column the first column of the blueprint starts in: after the mixers, with room for the first splitter.
---@param plan bpgen.FeedPlan
---@return integer
function inputs.start_column(plan)
  return mixer_column(plan) + 3
end

-- The first row a column may start in when its product belt stands in column `x`: two rows under the lowest
-- trunk that reaches further east than `x` (the row between is left free), or the top row when none does.
---@param plan bpgen.FeedPlan
---@param x integer
---@return integer
function inputs.first_row_under(plan, x)
  local lowest
  for _, trunk in ipairs(plan.trunks) do
    if trunk.east > x then
      lowest = math.max(lowest or 0, laid(trunk.row, "the row of a trunk")) --[[@as integer]]
    end
  end
  return lowest and lowest + 2 or 0
end

-- Gives the trunks their rows, 3 apart from the first row under the entrances of the buses, and the column of
-- their last leaf.
---@param plan bpgen.FeedPlan
local function give_trunk_rows(plan)
  local first = #plan.buses > 0 and #plan.buses + 2 or 1
  for number, trunk in ipairs(plan.trunks) do
    trunk.row = first + TRUNK_ROWS * (number - 1)
    local east_most = 0
    for _, leaf in ipairs(trunk.leaves) do
      east_most = math.max(east_most, laid(leaf.drop_x, "the column a belt comes down")) --[[@as integer]]
    end
    trunk.east = east_most
  end
end

-- Gives every feeder the row of the belt that brings it: above its trunk for the ore, below for the fuel, on it for a trunk with one item.
---@param plan bpgen.FeedPlan
local function give_feeder_rows(plan)
  for _, belt in ipairs(plan.belts) do
    for _, feeder in ipairs(belt.feeders) do
      feeder.row = feeder.trunk.row + FEEDER_OFFSET[feeder.role]
    end
  end
end

-- The rows of the feeders of a belt, from the top. Two feeders of a bus are at least 2 rows apart: the splitter above a feeder
-- takes the row after the belt that leaves the splitter before it, so the splitters do not meet. (The coal of a trunk that
-- carries it alone, row f + 2, can be that close to the fuel feeder of the trunk above it, row f.)
---@param belt bpgen.PureBelt
---@return integer[]
local function feeder_rows(belt)
  local found = {}
  for _, feeder in ipairs(belt.feeders) do
    found[#found + 1] = feeder.row
  end
  table.sort(found)
  for index = 2, #found do
    assert(found[index] - found[index - 1] >= MIN_FEEDER_GAP, "inputs: two feeders of a bus are too close")
  end
  return found
end

-- Says where a bus stands: the column it comes down, the row it comes in, and the row of its last feeder.
---@param bus bpgen.PureBelt
---@param bus_count integer
local function place_bus(bus, bus_count)
  local rows_of_feeders = feeder_rows(bus)
  local place = laid(bus.bus, "the place of a bus among the buses")
  bus.column = BUS_SPACING * bus_count - 2 - BUS_SPACING * place
  bus.entry = place
  bus.last = rows_of_feeders[#rows_of_feeders]
end

-- Notes a belt that the player brings in, at the west edge.
---@param row integer
---@param item string
function Band:add_supply(row, item)
  self.supplies[#self.supplies + 1] = {x = 0, y = row, item = item}
end

-- The tier of what a feeder carries: its item on both lanes.
---@param feeder bpgen.Feeder
---@param item string
---@return bpgen.BeltTierNames|nil
function Band:feeder_tier(feeder, item)
  return self:tier_of(band_flows.feeder(feeder), item)
end

-- One tile of a bus: a splitter where it is the row above a feeder, else a belt down, with the start of the
-- feeder beside it where a feeder leaves.
---@param column integer
---@param row integer
---@param peel table<integer, bpgen.BeltTierNames|false>  the rows where a feeder leaves, with the tier of the feeder (false for the blueprint's)
---@param split table<integer, true>  the rows of the splitters
---@param tier? bpgen.BeltTierNames  the tier of the segment of the bus the tile is in (a splitter has the tier of the belt that goes into it)
function Band:add_bus_tile(column, row, peel, split, tier)
  if split[row] then
    self:add_splitter(column, row, south, tier)
    return
  end
  self:add_belt(column, row, south, tier)
  if peel[row] ~= nil then
    self:add_belt(column + 1, row, east, peel[row] or nil)
  end
end

-- The rows where the feeders of a bus leave, with the tier of each (false for the blueprint's), and the rows of the splitters above them: all
-- but the last feeder leave the bus at a splitter.
---@param bus bpgen.PureBelt
---@return table<integer, bpgen.BeltTierNames|false> peel
---@return table<integer, true> split
function Band:feeders_of_bus(bus)
  local by_row = {}
  for _, feeder in ipairs(bus.feeders) do
    by_row[feeder.row] = self:feeder_tier(feeder, bus.item) or false
  end
  local rows_of_feeders = feeder_rows(bus)
  local peel, split = {}, {}
  for index = 1, #rows_of_feeders - 1 do
    local row = rows_of_feeders[index] --[[@as integer]] -- every index up to the count is a row
    peel[row] = by_row[row]
    split[row - 1] = true
  end
  return peel, split
end

-- A bus: it comes in from the west, runs down its column with a splitter above every feeder but the last, and ends
-- turning east in the row of the last feeder. What it carries falls after each splitter, so each segment has the tier its flow needs.
---@param bus bpgen.PureBelt
function Band:add_bus(bus)
  local flows = band_flows.bus(bus)
  local column, entry, last = laid(bus.column, "the column of a bus"), laid(bus.entry, "the entry of a bus"), laid(bus.last, "the last row of a bus")
  local segment, tier = 1, self:tier_of(flows[1] --[[@as number]], bus.item)
  self:add_supply(entry, bus.item)
  self:add_across(0, column - 1, entry, tier)
  self:add_belt(column, entry, south, tier)
  local peel, split = self:feeders_of_bus(bus)
  for row = entry + 1, last - 1 do
    self:add_bus_tile(column, row, peel, split, tier)
    if split[row] then
      segment = segment + 1
      tier = self:tier_of(flows[segment] --[[@as number]], bus.item) -- a segment for every splitter
    end
  end
  self:add_belt(column, last, east, tier)
end

-- A feeder from where it leaves its bus (or comes in, for a pure belt that feeds one trunk) to the column before the mixer.
---@param belt bpgen.PureBelt
---@param feeder bpgen.Feeder
---@param mixer integer  the tile column of the mixers
function Band:add_feeder(belt, feeder, mixer)
  local tier, row = self:feeder_tier(feeder, belt.item), laid(feeder.row, "the row of a feeder")
  if belt.bus == nil then
    self:add_supply(row, belt.item)
    self:add_route(row, 0, mixer - 1, tier)
    return
  end
  local column = laid(belt.column, "the column of a bus")
  local starts_at = row == belt.last and column + 1 or column + 2 -- the last feeder is the end of the bus itself
  self:add_route(row, starts_at, mixer - 1, tier)
end

-- The tier of a trunk's feeder of one of its items: that item on both lanes, as much as the whole trunk takes of it.
---@param trunk bpgen.Trunk
---@param item string
---@return bpgen.BeltTierNames|nil
function Band:trunk_feeder_tier(trunk, item)
  return self:tier_of(band_flows.on_both_lanes(trunk.demand[item]), item)
end

-- The first tiles of a trunk with two items: the mixer, where the ore feeder turns into the north side of the
-- trunk's first tile and the fuel feeder into its south side. A trunk with one item starts as a belt east.
---@param trunk bpgen.Trunk
---@param mixer integer
---@param tier? bpgen.BeltTierNames  the tier of the first segment of the trunk, which the first tile belongs to
function Band:add_mixer(trunk, mixer, tier)
  local row = laid(trunk.row, "the row of a trunk")
  if trunk.mixed then
    self:add_belt(mixer, row - 1, south, self:trunk_feeder_tier(trunk, first_item(trunk.items)))
    self:add_belt(mixer, row + 1, north, self:trunk_feeder_tier(trunk, assert(trunk.items[2], "inputs: a mixed trunk carries one item")))
  end
  self:add_belt(mixer, row, east, tier)
end

-- The rows of the trunks below `trunk` that reach further east than `leaf`, from the top: its belt goes under them.
---@param plan bpgen.FeedPlan
---@param trunk bpgen.Trunk
---@param leaf bpgen.FeedLeaf
---@return integer[]
local function rows_to_cross(plan, trunk, leaf)
  local found = {}
  for _, other in ipairs(plan.trunks) do
    if other.row > trunk.row and other.east > leaf.drop_x then
      found[#found + 1] = other.row
    end
  end
  table.sort(found)
  return found
end

-- The belt that comes down from `trunk` to `leaf`, under the trunks in its way. Returns the row of its last tile.
-- Trunks are 3 rows apart, so each entrance is in the row right after the last tile before it, unless a trunk stands
-- between that does not reach this far: the belt runs on down the surface there. (The trunks that reach furthest east are
-- on top but for the second belt of a chain built wide, whose trunk can stand under those of a block made apart, which
-- reach less far.)
---@param plan bpgen.FeedPlan
---@param trunk bpgen.Trunk
---@param leaf bpgen.FeedLeaf
---@param tier? bpgen.BeltTierNames  the tier of the belt of the leaf, which carries what the leaf takes
---@return integer
function Band:add_descent(plan, trunk, leaf, tier)
  local column, last = laid(leaf.drop_x, "the column a belt comes down"), laid(trunk.row, "the row of a trunk") + 1
  self:add_belt(column, last, south, tier)
  for _, row in ipairs(rows_to_cross(plan, trunk, leaf)) do
    for between = last + 1, row - 2 do
      self:add_belt(column, between, south, tier)
    end
    self:add_underground(column, row - 1, south, "input", tier)
    self:add_underground(column, row + 1, south, "output", tier)
    last = row + 1
  end
  return last
end

-- The tiers of the segments of a trunk, one for each leaf: the belt up to the splitter before the leaf, which carries what the leaf and those after it take.
---@param trunk bpgen.Trunk
---@return (bpgen.BeltTierNames|false)[]
function Band:trunk_tiers(trunk)
  local tiers = {}
  for index, flow in ipairs(band_flows.trunk(trunk)) do
    tiers[index] = self:tier_of(flow, first_item(trunk.items)) or false
  end
  return tiers
end

-- The trunk from its mixer to its last leaf, with a splitter before every leaf but the last, and the belt of every
-- leaf down from it. Adds the row of the last tile of each belt to `ends`. A splitter has the tier of the belt that goes into it, and the belt after it
-- carries less: what the leaves beyond it take.
---@param plan bpgen.FeedPlan
---@param trunk bpgen.Trunk
---@param mixer integer
---@param ends table<bpgen.FeedLeaf, integer>
function Band:add_trunk(plan, trunk, mixer, ends)
  local column, tiers = mixer + 1, self:trunk_tiers(trunk)
  for index, leaf in ipairs(trunk.leaves) do
    local is_last, tier = index == #trunk.leaves, tiers[index] or nil
    local drop_x, row = laid(leaf.drop_x, "the column a belt comes down"), laid(trunk.row, "the row of a trunk")
    self:add_across(column, drop_x - (is_last and 1 or 2), row, tier)
    if is_last then
      self:add_belt(drop_x, row, south, tier)
    else
      self:add_splitter(drop_x - 1, row, east, tier)
      self:add_belt(drop_x, row, east, tiers[index + 1] or nil)
      column = drop_x + 1
    end
    ends[leaf] = self:add_descent(plan, trunk, leaf, self:tier_of(band_flows.leaf(leaf), first_leaf_item(leaf)))
  end
end

-- The belt that brings fuel to the head of the belt between two stages of a chain, from the last tile of its descent
-- (the band draws the descent itself): down the column of the output inserters of the stage before, then east into
-- the tile above the head. That tile runs south with a stub behind it, so it stays straight and the side-load puts
-- the fuel on its near (west) lane, which the plates, dropped on the far lane, leave free; it runs on into the head.
--
--      c c+1
--    v .         <- last row of the descent, drawn by the band
--    v .         <- rows between, as many as it takes
--    v v         <- the stub, on the row above the side-load
--    > v         <- the fuel turns east into the tile above the head
--    . .         <- the first tile of the belt between the two stages (drawn by its stage)
---@param names bpgen.SharedNames
---@param column integer  the tile column the fuel comes down
---@param last integer  the row of the last tile of the descent
---@param head integer  the row of the first tile of the belt between the two stages, at least two rows below `last`
---@param tier? bpgen.BeltTierNames  the tier of the belt of the fuel, which goes on from its descent (the blueprint's when nil)
---@return bpgen.NewEntity[]
function inputs.fuel_tail(names, column, last, head, tier)
  assert(head >= last + 2, "inputs: no room for the fuel to turn into the head of the belt")
  local band = new_band(names, {})
  for row = last + 1, head - 2 do
    band:add_belt(column, row, south, tier)
  end
  band:add_belt(column, head - 1, east, tier)
  band:add_belt(column + 1, head - 2, south, tier)
  band:add_belt(column + 1, head - 1, south, tier)
  return band.entities
end

-- The belts of a column that run south from row `first` to row `last` (none when `last` is above `first`): the belt of a leaf from the last tile
-- of its descent to the first tile of the block it comes down to, when the block stands lower than the descent ends.
---@param names bpgen.SharedNames
---@param column integer
---@param first integer
---@param last integer
---@param tier? bpgen.BeltTierNames  the tier of the belt of the leaf, which goes on from its descent (the blueprint's when nil)
---@return bpgen.NewEntity[]
function inputs.belts_down(names, column, first, last, tier)
  local band = new_band(names, {})
  for row = first, last do
    band:add_belt(column, row, south, tier)
  end
  return band.entities
end

-- The tier of the belt of a leaf, from where it leaves its trunk to where it reaches its block: the one the policy of the belts gives what the leaf takes, as
-- for the part of it that the band draws (`Band:add_trunk`). Nil for the blueprint's, or when no policy asked for tiers.
---@param tier_for? fun(per_lane: number, item: string): bpgen.BeltTierNames|nil
---@param leaf bpgen.FeedLeaf
---@return bpgen.BeltTierNames|nil
function inputs.leaf_tier(tier_for, leaf)
  return tier_for and tier_for(band_flows.leaf(leaf), first_leaf_item(leaf)) or nil
end

-- The top band for this plan, once the columns are placed (every leaf has its `drop_x`): the entities (without
-- numbers), the belts the player brings in from the top down, and for every leaf the row of the last tile of its belt.
-- Gives the trunks and the feeders their rows and the buses their places.
---@param plan bpgen.FeedPlan
---@param names bpgen.SharedNames
---@param reach integer  the most tiles an underground belt spans
---@param tier_for? fun(per_lane: number, item: string): bpgen.BeltTierNames|nil  the tier of belts that carry that much on a lane, for the policy of the belts
---@return bpgen.NewEntity[] entities
---@return bpgen.Supply[] supplies
---@return table<bpgen.FeedLeaf, integer> ends
function inputs.lay(plan, names, reach, tier_for)
  assert(reach >= MIN_REACH, "inputs: the underground belt does not span enough tiles")
  local band = new_band(names, plan.buses, tier_for)
  give_trunk_rows(plan)
  give_feeder_rows(plan)
  for _, bus in ipairs(plan.buses) do
    place_bus(bus, #plan.buses)
  end
  for _, bus in ipairs(plan.buses) do
    band:add_bus(bus)
  end
  local mixer, ends = mixer_column(plan), {}
  for _, belt in ipairs(plan.belts) do
    for _, feeder in ipairs(belt.feeders) do
      band:add_feeder(belt, feeder, mixer)
    end
  end
  for _, trunk in ipairs(plan.trunks) do
    band:add_mixer(trunk, mixer, band:trunk_tiers(trunk)[1] or nil)
    band:add_trunk(plan, trunk, mixer, ends)
  end
  table.sort(band.supplies, function(first, second) return first.y < second.y end)
  return band.entities, band.supplies, ends
end

return inputs
