-- scripts/layout/oil/leftovers.lua
-- The plants that make an item of the fluid left after cracking (the solid fuel of the petroleum gas of the heavy oil layout, see
-- scripts/layout/oil/cracking.lua), their output side, and what takes the item away: inserters that put it into chests at the end of the belt,
-- or nothing, and the belt ends open at the bottom. Pure, like scripts/layout.lua.
--
-- The plants are 3 x 3 and stand one under the other facing west, beside a pipe of their fluid, which both the connections of what
-- they take touch. East of them is the output side of every column of machines (scripts/layout/output_side.lua): the inserters, their poles,
-- and the belt, which may wind in two columns. With chests, the belt goes on below the plants in the column it ends in, with an
-- inserter beside it for every unloader but the last, which puts what it takes into a chest east of it; the last unloader stands at
-- the end of the belt and puts into a chest below it. Poles stand west of the belt, one for every few rows. Drawn for three
-- unloaders below the last plant, with a small pole (b the belt, i an inserter, C a chest, + a pole):
--
--   . b . .    the belt beside the last row of the last plant
--   . b i C    below the plants: an inserter takes from the belt into a chest east of it
--   . b i C
--   + i . .    the last inserter takes from the end of the belt
--   . C . .    into the chest below it

local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")
local output_side = require("scripts.layout.output_side")

local leftovers = {}

local north, south, west = defines.direction.north, defines.direction.south, defines.direction.west

local PLANT_SIZE = 3

-- Where the column of plants stands, and the pole of the blueprint.
---@class bpgen.LeftoverPlace
---@field x integer  the west column of the plants
---@field y integer  the top row of the first plant
---@field pole string  prototype name
---@field pole_wire_distance number

-- An entity of one tile, facing the way given if it faces any.
---@param entities bpgen.Entity[]
---@param name string
---@param x integer
---@param y integer
---@param direction? defines.direction
---@return bpgen.Entity
local function add(entities, name, x, y, direction)
  return entity_list.append(entities, {name = name, position = grid.position(x, y), direction = direction})
end

-- The plants, from the top, facing west.
---@param entities bpgen.Entity[]
---@param build bpgen.LeftoverBuild
---@param at bpgen.LeftoverPlace
local function add_plants(entities, build, at)
  local column = leftovers.column_of(build, at)
  for index = 0, build.count - 1 do
    entity_list.append(entities, {
      name = build.machine, recipe = build.recipe, direction = west, items = build.modules,
      position = grid.position(at.x, output_side.machine_top(column, index), PLANT_SIZE, PLANT_SIZE),
    })
  end
  if build.beacon then
    output_side.add_beacons(entities, column, build.beacon, at.x)
  end
end

-- The column of plants as the output side draws it: a beacon's rows after each pair of plants when the plants have beacons.
---@param build bpgen.LeftoverBuild
---@param at bpgen.LeftoverPlace
---@return bpgen.MachineColumn
function leftovers.column_of(build, at)
  return {
    first_row = at.y, spacing = PLANT_SIZE, size = PLANT_SIZE, count = build.count, pair_gap = build.beacon and constants.BEACON_SIZE or nil,
  }
end

-- The output side of the plants. Gives its poles, wired, and the column its belt ends in.
---@param entities bpgen.Entity[]
---@param build bpgen.LeftoverBuild
---@param at bpgen.LeftoverPlace
---@return bpgen.Entity[] poles
---@return integer belt_column
local function add_output_side(entities, build, at)
  return output_side.add(entities, {
    column = leftovers.column_of(build, at), inserter_column = at.x + PLANT_SIZE,
    inserter = build.inserter, inserters = build.inserters, winds = build.winds, belt = build.belt, pole = at.pole,
    pole_reach = build.pole_reach, pole_wire_distance = at.pole_wire_distance,
  })
end

-- The belt on below the plants, from the row `first` in the column `column`, and the unloaders with their chests.
---@param entities bpgen.Entity[]
---@param build bpgen.LeftoverBuild  with at least one unloader
---@param column integer
---@param first integer
local function add_unloaders(entities, build, column, first)
  local unloader, chest = build.unloader --[[@as string]], build.chest --[[@as string]]
  local last = first + build.unloaders - 1
  for row = first, last - 1 do
    add(entities, build.belt, column, row, south)
    add(entities, unloader, column + 1, row, west)
    add(entities, chest, column + 2, row)
  end
  add(entities, unloader, column, last, north)
  add(entities, chest, column, last + 1)
end

-- The poles that power the unloaders, west of the belt: one for each run of rows a pole powers, in its middle or on the last
-- unloader's row. Gives them, each on its own.
---@param entities bpgen.Entity[]
---@param build bpgen.LeftoverBuild
---@param at bpgen.LeftoverPlace
---@param column integer  of the belt
---@param first integer
---@return bpgen.Entity[][]
local function add_unloader_poles(entities, build, at, column, first)
  local groups, last = {}, first + build.unloaders - 1
  for top = first, last, 2 * build.pole_reach + 1 do
    groups[#groups + 1] = {add(entities, at.pole, column - 1, math.min(top + build.pole_reach, last))}
  end
  return groups
end

-- The column of plants and what takes their item away, appended to `entities`. Gives the poles in groups wired inside, for
-- `poles.join` to wire to the others.
---@param entities bpgen.Entity[]
---@param build bpgen.LeftoverBuild
---@param at bpgen.LeftoverPlace
---@return bpgen.Entity[][]
function leftovers.add(entities, build, at)
  assert(build.unloaders == 0 or (build.unloader and build.chest), "leftovers: an unloader needs an inserter and a chest")
  add_plants(entities, build, at)
  local poles, column = add_output_side(entities, build, at)
  local groups = {poles}
  if build.unloaders > 0 then
    local first = output_side.end_row(leftovers.column_of(build, at))
    add_unloaders(entities, build, column, first)
    for _, group in ipairs(add_unloader_poles(entities, build, at, column, first)) do
      groups[#groups + 1] = group
    end
  end
  return groups
end

return leftovers
