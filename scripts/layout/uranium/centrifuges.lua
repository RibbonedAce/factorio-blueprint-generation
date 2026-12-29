-- scripts/layout/uranium/centrifuges.lua
-- A column of centrifuges that take one raw item (uranium ore) and make two items from it by chance (uranium-235, rare, and uranium-238, the
-- excess), with the belt of ore, what puts the excess into chests, and the belt the two items leave on. Pure, like scripts/layout/plants/fluid_plant.lua.
-- It follows the owner's hand-built blueprint of a row of them, turned to run south (the prototype's belts run east).
--
-- The machines stand in a column, 3 x 3 and in twos like every column of machines (see scripts/layout/output_side.lua). On their east side is the
-- output side of every column of machines: each has two inserters, one set to each item, which drop on the winding belt, so that one item
-- rides one lane of it all the way down and the other item the other lane (`output_side.lane_of` says which inserter fills which lane).
--
-- When the columns that take from it want one of the two items only (`product_only`: the ammunition takes uranium-238 and no uranium-235),
-- each machine has one inserter on that side, set to that item, and the belt is plain. The other item then leaves by the west side alone, as
-- the excess does. A belt with both would be side-loaded onto one lane of the next column, and the item nothing takes would stop it.
--
-- On their west side each machine has an inserter that takes the ore in and an inserter that takes the excess out. The ore comes down a
-- belt beside them. The inserter that takes the excess out is set to the item the machines have too much of and is switched by a green wire from
-- its machine, which says what the machine holds (its contents, leaving out what is being crafted): it works when the machine holds more than one,
-- that is, when the output inserter has not taken the last (the lane of the belt is full) and the machine would stop with its output full and
-- the ore left in it. It drops the item on a stub belt that side-loads the collector belt, west of the ore belt, which takes what comes
-- down to chests under the last machine. The stub stands in the tile of the ore belt that the inserter drops on, so the ore belt goes under
-- it: an underground belt enters in the first row of each machine and comes out in its last, and the input inserter takes the ore from
-- the one of the two that is in its row. Drawn for two machines (M) and one inserter that puts into a chest (the columns: the collector, the
-- ore belt, the inserters, the machines, the output inserters, the winding belt; `(` and `)` are the ends of an underground belt, `<` a stub,
-- `i` an inserter, `+` a pole, `C` a chest, `>` `v` belts), with a small pole:
--
--   x:   0 1 2   3 4 5   6 7 8
--
--   0    . v .   . . .   . v .     the ore comes down in column 1, the belt of the product starts
--   1    v ( i   M M M   i > v     machine 1: takes the ore in at its first row and drops what it makes of the rare item on the curve
--   2    v < i   M M M   i > v     the stub of the excess; the inserter that takes the excess out; the second output inserter
--   3    v ) +   M M M   + . v     the ore belt comes out again; the poles under the inserters of a machine of the first of a pair
--   4    v ( +   M M M   + . v     machine 2: the poles above the inserters of the second
--   5    v < i   M M M   i > v
--   6    v ) i   M M M   i v <     the ore belt ends where the input inserter of the second machine takes from
--   7    v i C   . + .   . . v     the collector ends: an inserter takes the excess from the last tile into a chest; a pole powers it
--
-- A blueprint for the player builds the entry of the ore belt at the top left corner too (`centrifuges.build`).
--
-- With pairs of machines that make more of the product from the excess (`bpgen.CentrifugesBuild.enrichment`, drawn by scripts/layout/uranium/kovarex.lua) the
-- excess is not put into chests but taken by the pairs, which stand under the last ore machine: the collector belt goes on to the end of the
-- ore machines, steps one tile east two rows lower (so that the end of the ore belt, which is the column it steps into, does not feed it) and
-- runs down the west side of the pairs as their belt of the excess, which ends at the feed of the last of them. The belt of the product runs on
-- along their east side, where the exports of the pairs drop on it. There are no chests: what the pairs and a step that takes the other item do
-- not take stays on the belt of the excess, which fills, and the ore machines slow down until it moves. Drawn for two ore machines and one pair,
-- with two columns more than the diagram above, `s` the step of the collector belt and `e` the first tile of the belt of the excess (the rows of
-- the machines as above, then):
--
--   x:   0 1 2   3 4 5   6 7
--   7    v . .   . . .   . v     the tiles under the last ore machine: the collector belt, and nothing in the column of the ore belt
--   8    s e .   A A A   . v     the first row of the pair (the machines are drawn by scripts/layout/uranium/kovarex.lua)
--
-- The column is either for the product alone (a blueprint of the uranium-235, where nothing takes the uranium-238 off the belt) or has both
-- items on the winding belt, as the fuel cell takes them. In the second the cell takes the other item first: the inserters of the ore machines
-- that take the excess out work only while the machine holds more of it than its output inserter has taken, that is while its lane of the belt
-- is full, so the pairs get what the cell leaves. The belt goes on in the column the exports drop on, the inner column of the winding belt: a
-- belt that ends in the outer column (an odd number of ore machines) turns west into it in the row under the last ore machine. The two lanes
-- stay as they are through the curves, and an inserter drops on the far lane of a belt, the outer one, where the product rides.

local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")
local layout = require("scripts.layout")
local corner_entries = require("scripts.layout.inputs.corner_entries")
local poles = require("scripts.layout.finishing.poles")
local output_side = require("scripts.layout.output_side")
local constants = require("scripts.core.constants")
local kovarex = require("scripts.layout.uranium.kovarex")

local centrifuges = {}

local south, east, west = defines.direction.south, defines.direction.east, defines.direction.west

-- The tile columns, from the west edge of the block: the collector belt, the belt of the ore (with the stubs of the excess and its
-- undergrounds), the inserters of that side, the machines (3 x 3) and the inserters of the output side, which the winding belt follows.
local COLLECTOR, ORE, INSERTERS, MACHINES = 0, 1, 2, 3
local SIZE = constants.WINDING_MACHINE_SIZE
local OUTPUT = MACHINES + SIZE

-- The first row of the first machine: the row above it holds the end of the entry of the ore belt and the start of the product belt.
local FIRST_ROW = 1

-- What `centrifuges.build_block` is asked for: a column of centrifuges and what comes with them.
---@class bpgen.CentrifugesBuild
---@field machine string  prototype name of the machines
---@field recipe string  the recipe they are set to
---@field count integer  how many
---@field product string  the item of the rate, the one the machines make less of
---@field other string  the other item, the excess
---@field product_only? boolean  whether the belt carries the product alone (nothing takes the other item)
---@field modules? bpgen.InsertPlan[]  what each machine asks for
---@field input_inserter string  prototype name of the inserter that takes the ore in
---@field filter_inserter string  prototype name of the inserters that are set to an item: those that take the items out and the one that takes the excess out
---@field unloader string  prototype name of the inserters that put the excess into chests
---@field unloaders integer  how many, at least one (a column with pairs has none: its excess is not put into chests)
---@field chest string
---@field belt string
---@field underground string
---@field pole string
---@field pole_supply_distance number
---@field pole_wire_distance number
---@field enrichment? bpgen.PairsBuild  pairs of machines under the column that make more of the product from the excess (what a step that takes both items from the belt leaves of it, if the column has both on its belt)
---@field beacon? bpgen.BeaconShape  a beacon between the two machines of each pair of the machines of the column (not of the pairs under it), when it has beacons

-- The pairs of machines of a column that enrich the excess (see scripts/layout/uranium/kovarex.lua).
---@class bpgen.PairsBuild
---@field count integer  how many pairs, at least one
---@field recipe string  the recipe of their machines
---@field beacon? bpgen.BeaconShape  a beacon between one pair and the next, when the pairs have beacons
---@field modules? bpgen.InsertPlan[]  what each machine asks for in its module slots
---@field inserter string  the prototype name of the feeds and the exports of the pairs (the exports are set to an item)
---@field link_inserter string  the prototype name of the links between the two machines of a pair
---@field stock number  of the product: what a pair keeps, its exports work while it holds more
---@field limit number  of the other item: what the feed of a machine lets it hold

-- Where the end of the column is, which the pairs of machines move: the rows and the belt the collector belt, the inserters that put the excess
-- into chests (or the belt of the excess of the pairs, which has none), and the belt of the product run to.
---@class bpgen.ColumnTail
---@field bottom integer  the first row under the last ore machine
---@field collector_last integer  the last row of the collector belt in its own column
---@field belt_column? integer  without pairs: the column of the belt that the inserters that put into chests take from
---@field unloader_first? integer  without pairs: the row of the first of those inserters
---@field product_last integer  the last row of the belt of the product
---@field pairs_first? integer  with pairs: the row of the step of the collector belt, and the top of the first pair
---@field excess_last? integer  with pairs: the last row of the belt of the excess, the row of the feed of the last machine

-- The column of the ore machines, as `scripts/layout/output_side.lua` takes it: with the rows of a beacon between the two machines of each pair of them when
-- the column has beacons.
---@param build bpgen.CentrifugesBuild
---@return bpgen.MachineColumn
local function column_of(build)
  return {first_row = FIRST_ROW, spacing = SIZE, size = SIZE, count = build.count, pair_gap = build.beacon and constants.BEACON_SIZE or nil}
end

-- The tile row of the top of machine number `index` (from 0).
---@param build bpgen.CentrifugesBuild
---@param index integer
---@return integer
local function machine_top(build, index)
  return output_side.machine_top(column_of(build), index)
end

-- The machines of the column, facing north, set to the recipe and to the modules, and reading what they hold for the inserters that
-- take the excess (what is being crafted is left out, so that the ore it takes in does not count). A column for one item alone reads
-- nothing: its inserters take the other item whenever it is there. A column with beacons has them between the two machines of each pair.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@return bpgen.Entity[]
local function add_machines(entities, build)
  local machines = {}
  for index = 0, build.count - 1 do
    machines[#machines + 1] = entity_list.append(entities, {
      name = build.machine, recipe = build.recipe, items = build.modules, position = grid.position(MACHINES, machine_top(build, index), SIZE, SIZE),
      control_behavior = not build.product_only and {read_contents = true, include_in_crafting = false} or nil,
    })
  end
  if build.beacon then
    output_side.add_beacons(entities, column_of(build), build.beacon, MACHINES)
  end
  return machines
end

-- The belt of the ore beside one machine: it goes under the stub of the excess, from an entrance in the first row of the machine to an exit in
-- the last, and the stub, which side-loads the collector belt, is in the row between.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param top integer  the first row of the machine
local function add_ore_hop(entities, build, top)
  entity_list.append(entities, {name = build.underground, position = grid.position(ORE, top), direction = south, type = "input"})
  entity_list.append(entities, {name = build.belt, position = grid.position(ORE, top + 1), direction = west})
  entity_list.append(entities, {name = build.underground, position = grid.position(ORE, top + 2), direction = south, type = "output"})
end

-- The inserter that takes the ore in, which picks up from the ore belt, west of it (an inserter faces the side it picks up from). In the
-- first row of a machine that is the first of its pair, in the last of the second, as the inserters of the output side are.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param index integer
local function add_input_inserter(entities, build, index)
  local row = machine_top(build, index) + (index % 2 == 0 and 0 or SIZE - 1)
  entity_list.append(entities, {name = build.input_inserter, position = grid.position(INSERTERS, row), direction = west})
end

-- The inserter that takes the excess out of a machine onto its stub, in the middle row, facing east, where the machine is. It takes the
-- excess and nothing else, and works when its machine holds more than one of it, which a green wire from the machine says; in a column
-- for one item alone, where nothing takes the other, it has no wire and always works.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param index integer
---@param machine bpgen.Entity
local function add_excess_inserter(entities, build, index, machine)
  local inserter = entity_list.append(entities, {
    name = build.filter_inserter, position = grid.position(INSERTERS, machine_top(build, index) + 1), direction = east,
    filters = {{index = 1, name = build.other, quality = "normal", comparator = "="}}, use_filters = true,
  })
  if not build.product_only then
    inserter.control_behavior = {circuit_enabled = true, circuit_condition = {first_signal = {name = build.other}, constant = 1, comparator = ">"}}
    entity_list.connect_circuit(inserter, machine)
  end
end

-- A run of belt tiles facing south down one column, from the row `first` to the row `last`.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param column integer
---@param first integer
---@param last integer
local function add_run(entities, build, column, first, last)
  for row = first, last do
    entity_list.append(entities, {name = build.belt, position = grid.position(column, row), direction = south})
  end
end

-- The belt of the ore through the rows of the beacons, which stand between the two machines of each pair: plain belt, with no stub to go under.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild  with beacons
local function add_beacon_rows(entities, build)
  local column = column_of(build)
  for pair = 0, math.floor(build.count / 2) - 1 do
    local first = output_side.beacon_top(column, pair)
    add_run(entities, build, ORE, first, first + constants.BEACON_SIZE - 1)
  end
end

-- The ore belt, the stubs, the inserters of the west side and the green wires, for every machine, and the collector belt, which runs down
-- the column of the stubs from the row of the first machine to the row `last`.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param machines bpgen.Entity[]
---@param last integer  the last row of the collector
local function add_west_side(entities, build, machines, last)
  add_run(entities, build, COLLECTOR, FIRST_ROW, last)
  for index, machine in ipairs(machines) do
    add_ore_hop(entities, build, machine_top(build, index - 1))
    add_input_inserter(entities, build, index - 1)
    add_excess_inserter(entities, build, index - 1, machine)
  end
  if build.beacon then
    add_beacon_rows(entities, build)
  end
end

-- What `output_side.add` is asked for the machines: two inserters each, set to one item each, which fill a lane each of the winding belt, or,
-- for the product alone, one inserter each, set to it, on a plain belt.
---@param build bpgen.CentrifugesBuild
---@return bpgen.OutputSideRequest
local function output_request(build)
  local both = not build.product_only
  return {
    column = column_of(build), inserters = both and constants.WINDING_OUTPUT_INSERTERS or 1, winds = both,
    inserter = build.filter_inserter, belt = build.belt, pole = build.pole, pole_reach = layout.pole_reach(build.pole_supply_distance),
    pole_wire_distance = build.pole_wire_distance, inserter_column = OUTPUT,
    filter_of = function(index, number)
      return (not both or output_side.lane_of(index, number) == "outer") and build.product or build.other
    end,
  }
end

-- The poles of the west side, in the column of its inserters, wired from the top down: the same places as the poles of the output side (they
-- power two inserters beside each machine too).
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@return bpgen.Entity[]
local function add_west_poles(entities, build)
  local rows = output_side.pole_rows(column_of(build), constants.WINDING_OUTPUT_INSERTERS, layout.pole_reach(build.pole_supply_distance))
  return output_side.add_pole_chain(entities, build, INSERTERS, rows)
end

-- A row or a column of the end of the column that `tail_of` gives only to the kind of column that has it (the chests without pairs, the pairs with
-- them), or a stop that names it.
---@param value integer|nil
---@param what string
---@return integer
local function tail_field(value, what)
  return (assert(value, "centrifuges: the end of this kind of column has no " .. what))
end

-- The inserters that put the excess into chests, one under the other below the last machine, each taking from its tile of the collector belt into
-- the chest two columns east of it. A column with pairs has none.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param tail bpgen.ColumnTail  without pairs
local function add_unloaders(entities, build, tail)
  local first, belt_column = tail_field(tail.unloader_first, "row of the first inserter of the chests"), tail_field(tail.belt_column, "belt of the chests")
  for row = first, first + build.unloaders - 1 do
    entity_list.append(entities, {name = build.unloader, position = grid.position(belt_column + 1, row), direction = west})
    entity_list.append(entities, {name = build.chest, position = grid.position(belt_column + 2, row)})
  end
end

-- The poles of those inserters, in the column three east of the belt they take from, which stands free under the last machine: one for each run
-- of rows a pole powers, in its middle or on the last row. Gives them, each in a group of its own.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param tail bpgen.ColumnTail  without pairs
---@return bpgen.Entity[][]
local function add_unloader_poles(entities, build, tail)
  local groups, reach = {}, layout.pole_reach(build.pole_supply_distance)
  local first, belt_column = tail_field(tail.unloader_first, "row of the first inserter of the chests"), tail_field(tail.belt_column, "belt of the chests")
  local last = first + build.unloaders - 1
  for top = first, last, 2 * reach + 1 do
    groups[#groups + 1] = {entity_list.append(entities, {name = build.pole, position = grid.position(belt_column + 3, math.min(top + reach, last))})}
  end
  return groups
end

-- The belt of the product on along the pairs, in the column the exports of the pairs drop on (the one east of them, which is the inner column of a
-- winding belt). A winding belt that ends in the outer column turns west into it in the row under the last ore machine, as a curve whose
-- lanes are those of the belt. Gives the column.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param tail bpgen.ColumnTail
---@param belt_column integer  the column the belt of the ore machines ends in
---@return integer column  of the belt of the product
local function add_product_belt(entities, build, tail, belt_column)
  local drop = OUTPUT + 1
  if belt_column ~= drop then
    entity_list.append(entities, {name = build.belt, position = grid.position(belt_column, tail.bottom), direction = west})
  end
  add_run(entities, build, drop, tail.bottom, tail.product_last)
  return drop
end

-- The pairs of machines, with the step of the collector belt, the belt of the excess that runs down their west side to the feed of the last
-- machine, and the belt of the product on along their east side. Gives the poles of the pairs, wired from the top down, and the column of the
-- belt of the product.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild  with an `enrichment`
---@param tail bpgen.ColumnTail  with pairs
---@param belt_column integer  the column the belt of the ore machines ends in
---@return bpgen.Entity[] poles
---@return integer product_column
local function add_pairs(entities, build, tail, belt_column)
  local enrichment = build.enrichment --[[@as bpgen.PairsBuild]]
  local pairs_first = tail_field(tail.pairs_first, "row of the first pair")
  entity_list.append(entities, {name = build.belt, position = grid.position(COLLECTOR, pairs_first), direction = east})
  add_run(entities, build, ORE, pairs_first, tail_field(tail.excess_last, "last row of the belt of the excess"))
  local product_column = add_product_belt(entities, build, tail, belt_column)
  local poles = kovarex.add(entities, {
    count = enrichment.count, first_row = pairs_first, machine = build.machine, recipe = enrichment.recipe, modules = enrichment.modules,
    inserter = enrichment.inserter, link_inserter = enrichment.link_inserter, product = build.product, other = build.other,
    stock = enrichment.stock, limit = enrichment.limit, columns = {inserters = INSERTERS, machines = MACHINES, output = OUTPUT},
    pole = build.pole, pole_reach = layout.pole_reach(build.pole_supply_distance), pole_wire_distance = build.pole_wire_distance,
    beacon = enrichment.beacon,
  })
  return poles, product_column
end

-- Where the end of the column is (see `bpgen.ColumnTail`): the collector belt ends under the last machine, with the inserters that put into
-- chests beside it, or, with pairs, it goes on to the end of the ore machines and the pairs and their belts follow, with no chests.
---@param build bpgen.CentrifugesBuild
---@return bpgen.ColumnTail
local function tail_of(build)
  local bottom = output_side.end_row(column_of(build))
  if not build.enrichment then
    return {bottom = bottom, collector_last = bottom + build.unloaders - 1, belt_column = COLLECTOR, unloader_first = bottom, product_last = bottom - 1}
  end
  local pairs_first = bottom + 1
  local last_pair = kovarex.pair_top(pairs_first, build.enrichment.count - 1, build.enrichment.beacon ~= nil)
  return {
    bottom = bottom, collector_last = bottom, product_last = last_pair + kovarex.PAIR_HEIGHT - 1, pairs_first = pairs_first,
    excess_last = last_pair + kovarex.LAST_FEED_ROW,
  }
end

-- Where what comes in starts: the belt of ore, which runs south from the first row of the first machine.
---@param build bpgen.CentrifugesBuild
---@return bpgen.EntryStart[]
local function starts_of(build)
  return {{key = "ore", x = ORE, y = FIRST_ROW, name = build.belt, belt = true}}
end

-- The column of machines with its belts, inserters, chests and poles, in a frame whose top left tile is (0, 0), numbered, without the entry
-- of the ore belt and without the joining of its groups of poles (which whoever uses the block does).
---@param build bpgen.CentrifugesBuild
---@return {entities: bpgen.Entity[], groups: bpgen.Entity[][], starts: bpgen.EntryStart[], product: {column: integer, last_row: integer}}
function centrifuges.build_block(build)
  assert(build.count >= 1, "centrifuges: a column has a machine")
  assert(build.enrichment or build.unloaders >= 1, "centrifuges: a column has an inserter that puts the excess into a chest, unless it has pairs of machines")
  assert(not build.enrichment or build.enrichment.count >= 1, "centrifuges: a column with pairs of machines has at least one pair")
  local entities = {}
  local machines = add_machines(entities, build)
  local tail = tail_of(build)
  add_west_side(entities, build, machines, tail.collector_last)
  local groups = {add_west_poles(entities, build)}
  local east_poles, belt_column = output_side.add(entities, output_request(build))
  groups[#groups + 1] = east_poles
  if build.enrichment then
    local pair_poles
    pair_poles, belt_column = add_pairs(entities, build, tail, belt_column)
    groups[#groups + 1] = pair_poles
  else
    add_unloaders(entities, build, tail)
    for _, group in ipairs(add_unloader_poles(entities, build, tail)) do
      groups[#groups + 1] = group
    end
  end
  return {entities = entities, groups = groups, starts = starts_of(build), product = {column = belt_column, last_row = tail.product_last}}
end

-- The blueprint of the column on its own: the block with the entry of the ore belt at the top left corner (see scripts/layout/inputs/corner_entries.lua) and
-- its groups of poles wired into one network. Gives the entities and the entries of what comes in.
---@param build bpgen.CentrifugesBuild
---@return bpgen.Entity[] entities
---@return {key: string, x: integer, y: integer}[] entries
function centrifuges.build(build)
  local block = centrifuges.build_block(build)
  local entries = corner_entries.add(block.entities, block.starts)
  local beacon = build.beacon or (build.enrichment and build.enrichment.beacon) or {} -- the beacons of both columns are one prototype
  local taken = grid.taken_tiles(block.entities, function(entity)
    local across = (entity.name == build.machine or entity.name == beacon.name) and SIZE or 1
    return across, across
  end)
  poles.join(block.groups, {entities = block.entities, taken = taken, pole = build.pole, wire_distance = build.pole_wire_distance})
  return block.entities, entries
end

return centrifuges
