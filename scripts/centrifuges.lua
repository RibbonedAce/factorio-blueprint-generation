-- scripts/centrifuges.lua
-- A column of centrifuges that take one raw item (uranium ore) and make two items from it by chance (uranium-235, rare, and uranium-238, the
-- excess), with the belt of ore, what puts the excess into chests, and the belt the two items leave on. Pure, like scripts/fluid_plant.lua.
-- It follows the owner's hand-built blueprint of a row of them, turned to run south (the prototype's belts run east).
--
-- The machines stand in a column, 3 x 3 and in twos like every column of machines (see scripts/output_side.lua). On their east side is the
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

local entity_list = require("scripts.entity_list")
local grid = require("scripts.grid")
local layout = require("scripts.layout")
local corner_entries = require("scripts.corner_entries")
local poles = require("scripts.poles")
local output_side = require("scripts.output_side")
local constants = require("scripts.constants")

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
---@field unloaders integer  how many, at least one
---@field chest string
---@field belt string
---@field underground string
---@field pole string
---@field pole_supply_distance number
---@field pole_wire_distance number

-- The tile row of the top of machine number `index` (from 0).
---@param index integer
---@return integer
local function machine_top(index)
  return FIRST_ROW + index * SIZE
end

-- The machines of the column, facing north, set to the recipe and to the modules, and reading what they hold for the inserters that
-- take the excess (what is being crafted is left out, so that the ore it takes in does not count). A column for one item alone reads
-- nothing: its inserters take the other item whenever it is there.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@return bpgen.Entity[]
local function add_machines(entities, build)
  local machines = {}
  for index = 0, build.count - 1 do
    machines[#machines + 1] = entity_list.append(entities, {
      name = build.machine, recipe = build.recipe, items = build.modules, position = grid.position(MACHINES, machine_top(index), SIZE, SIZE),
      control_behavior = not build.product_only and {read_contents = true, include_in_crafting = false} or nil,
    })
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
  local row = machine_top(index) + (index % 2 == 0 and 0 or SIZE - 1)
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
    name = build.filter_inserter, position = grid.position(INSERTERS, machine_top(index) + 1), direction = east,
    filters = {{index = 1, name = build.other, quality = "normal", comparator = "="}}, use_filters = true,
  })
  if not build.product_only then
    inserter.control_behavior = {circuit_enabled = true, circuit_condition = {first_signal = {name = build.other}, constant = 1, comparator = ">"}}
    entity_list.connect_circuit(inserter, machine)
  end
end

-- The ore belt, the stubs, the inserters of the west side and the green wires, for every machine, and the collector belt, which runs down
-- the column of the stubs from the row of the first machine to the row `last`.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param machines bpgen.Entity[]
---@param last integer  the last row of the collector
local function add_west_side(entities, build, machines, last)
  for row = FIRST_ROW, last do
    entity_list.append(entities, {name = build.belt, position = grid.position(COLLECTOR, row), direction = south})
  end
  for index, machine in ipairs(machines) do
    add_ore_hop(entities, build, machine_top(index - 1))
    add_input_inserter(entities, build, index - 1)
    add_excess_inserter(entities, build, index - 1, machine)
  end
end

-- What `output_side.add` is asked for the machines: two inserters each, set to one item each, which fill a lane each of the winding belt, or,
-- for the product alone, one inserter each, set to it, on a plain belt.
---@param build bpgen.CentrifugesBuild
---@return bpgen.OutputSideRequest
local function output_request(build)
  local both = not build.product_only
  return {
    column = {first_row = FIRST_ROW, spacing = SIZE, size = SIZE, count = build.count}, inserters = both and constants.WINDING_OUTPUT_INSERTERS or 1, winds = both,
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
  local column = {first_row = FIRST_ROW, spacing = SIZE, size = SIZE, count = build.count}
  local plan = output_side.pole_plan(column, constants.WINDING_OUTPUT_INSERTERS, layout.pole_reach(build.pole_supply_distance))
  local found, previous = {}, nil
  for index = 0, build.count - 1 do
    local row = plan[index]
    if row then
      assert(not previous or row - previous <= build.pole_wire_distance, "centrifuges: a wire has to reach from one pole to the next")
      found[#found + 1] = entity_list.append(entities, {name = build.pole, position = grid.position(INSERTERS, row)})
      if #found > 1 then
        entity_list.connect_poles(found[#found - 1], found[#found])
      end
      previous = row
    end
  end
  return found
end

-- The inserters that put the excess into chests, one under the other below the last machine, each taking from its tile of the collector belt
-- into the chest east of it.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param first integer  the row of the first
local function add_unloaders(entities, build, first)
  for row = first, first + build.unloaders - 1 do
    entity_list.append(entities, {name = build.unloader, position = grid.position(ORE, row), direction = west})
    entity_list.append(entities, {name = build.chest, position = grid.position(INSERTERS, row)})
  end
end

-- The poles of those inserters, in the column of the machines, which stands free under the last one: one for each run of rows a pole powers,
-- in its middle or on the last row. Gives them, each in a group of its own.
---@param entities bpgen.Entity[]
---@param build bpgen.CentrifugesBuild
---@param first integer
---@return bpgen.Entity[][]
local function add_unloader_poles(entities, build, first)
  local groups, last, reach = {}, first + build.unloaders - 1, layout.pole_reach(build.pole_supply_distance)
  for top = first, last, 2 * reach + 1 do
    groups[#groups + 1] = {entity_list.append(entities, {name = build.pole, position = grid.position(MACHINES, math.min(top + reach, last))})}
  end
  return groups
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
  assert(build.count >= 1 and build.unloaders >= 1, "centrifuges: a column has a machine and an inserter that puts the excess into a chest")
  local entities = {}
  local machines = add_machines(entities, build)
  local bottom = machine_top(build.count) -- the first row under the last machine
  add_west_side(entities, build, machines, bottom + build.unloaders - 1)
  local groups = {add_west_poles(entities, build)}
  local east_poles, belt_column = output_side.add(entities, output_request(build))
  groups[#groups + 1] = east_poles
  add_unloaders(entities, build, bottom)
  for _, group in ipairs(add_unloader_poles(entities, build, bottom)) do
    groups[#groups + 1] = group
  end
  return {entities = entities, groups = groups, starts = starts_of(build), product = {column = belt_column, last_row = bottom - 1}}
end

-- The blueprint of the column on its own: the block with the entry of the ore belt at the top left corner (see scripts/corner_entries.lua) and
-- its groups of poles wired into one network. Gives the entities and the entries of what comes in.
---@param build bpgen.CentrifugesBuild
---@return bpgen.Entity[] entities
---@return {key: string, x: integer, y: integer}[] entries
function centrifuges.build(build)
  local block = centrifuges.build_block(build)
  local entries = corner_entries.add(block.entities, block.starts)
  local taken = grid.taken_tiles(block.entities, function(entity)
    local across = entity.name == build.machine and SIZE or 1
    return across, across
  end)
  poles.join(block.groups, {entities = block.entities, taken = taken, pole = build.pole, wire_distance = build.pole_wire_distance})
  return block.entities, entries
end

return centrifuges
