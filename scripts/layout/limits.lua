-- scripts/layout/limits.lua
-- What a column of machines can hold: how far a pole reaches, the most inserters on a side of a machine, the sizes of machine the layout powers
-- and the most woven belts. Part of the layout (scripts/layout.lua), whose public functions these are.

local constants = require("scripts.core.constants")
local input_side = require("scripts.layout.input_side")
local output_side = require("scripts.layout.output_side")
local weave = require("scripts.layout.weave")

local limits = {}

-- The output belt winds (see the diagram in scripts/layout.lua) for machines of 3 x 3 with this many output inserters (scripts/layout/output_side.lua).
local WINDING_OUTPUT_INSERTERS = constants.WINDING_OUTPUT_INSERTERS

-- The 9 is the rocket silo, whose poles stand in the column of its inserters, with poles between them where they are further apart than a wire reaches
-- (see `Builder:add_pole`, and `weave_poles.beside_machines` for its woven belts). It is the only size with a design of its own besides 3 x 3.
local ROCKET_SILO_SIZE = 9
-- The smallest square machine a column can hold: an input inserter and a pole stand beside it, which one tile cannot take. A larger one gets
-- `size - 1` inserters on a side and a pole in the tile that is left (see `limits.max_input_inserters`).
local SMALLEST_MACHINE_SIZE = 2

-- How many tiles away from its own, along a row or a column, a pole powers. An entity is powered when the supply area
-- covers part of it, so the supply distance 2.5 of a small pole reaches the tiles up to 2 away, the 3.5 of a medium
-- pole up to 3.
---@param supply_distance number  how far from its centre the pole powers, in tiles
---@return integer
function limits.pole_reach(supply_distance)
  return math.ceil(supply_distance - 0.5)
end

-- The most inserters the input side of a machine gets when it takes from one belt, or from two when the second is reached
-- by long-handed inserters (plain and long-handed together):
-- one fewer than the machine is tall, so one tile beside the machine stays free for a
-- pole. With every tile beside it taken by an inserter, the machines would have to be
-- spaced apart with a row of poles between them (see "pole row" in scripts/layout.lua). (A machine that
-- takes from woven belts gets as many as it is tall, since its poles stand beside the belts:
-- `layout.max_woven_inserters`.)
-- (Fast inserters take the same slots as plain ones: two on a side of a 3x3 machine, which a fast
-- inserter serves nearly six plain ones' worth. A shape with an inserter on every tile, and rows of
-- poles between the machines, is laid out but not asked for.)
-- With `poles` (what the poles of the blueprint reach), no more than the poles can wire: on a machine with many rows the free tile of each machine is at
-- the top or the bottom of it by turns, so the poles of neighbours stand up to twice the size apart with nothing free between them, and a wire that is
-- shorter than that leaves the machines fewer inserters to a side (a machine of 5 x 5 and a small pole: three, not four).
---@param machine_size integer
---@param poles? bpgen.PoleReach
---@return integer
function limits.max_input_inserters(machine_size, poles)
  return limits.wired(machine_size, machine_size - 1, poles)
end

-- The most inserters the output side gets: the same, but never more than the two
-- that the winding output belt serves (one for each lane). More would need splitters
-- or underground belts.
---@param machine_size integer
---@param poles? bpgen.PoleReach
---@return integer
function limits.max_output_inserters(machine_size, poles)
  return limits.wired(machine_size, math.min(WINDING_OUTPUT_INSERTERS, machine_size - 1), poles)
end

-- What the poles of a blueprint reach: how many tiles each way they power (`limits.pole_reach`) and how far a wire runs.
---@class bpgen.PoleReach
---@field reach integer
---@field wire number

-- `most` inserters to a side, or fewer when the poles of the machines of `machine_size` with that many stand further apart than a wire reaches (see
-- `output_side.longest_wire_with`); at least one.
---@param machine_size integer
---@param most integer
---@param poles? bpgen.PoleReach  nil when nothing is known of the poles
---@return integer
function limits.wired(machine_size, most, poles)
  if not poles then
    return most
  end
  local count = most
  while count > 1 and output_side.longest_wire_with(machine_size, count, poles.reach) > math.floor(poles.wire) do
    count = count - 1
  end
  return count
end

-- Whether `layout.build` can lay out a machine this many tiles wide and tall: a square machine of 2 x 2 or larger, with the plain input belts (belt a, and
-- belt b over it with long-handed inserters) and the plain output belt. The woven belts and the winding output belt are drawn for 3 x 3 (and the woven
-- belts for the rocket silo), and what a machine of another size cannot have of them is for the planner to leave out (`limits.max_woven_inserters`).
---@param machine_size integer|nil
---@return boolean
function limits.supports_machine_size(machine_size)
  return machine_size ~= nil and machine_size >= SMALLEST_MACHINE_SIZE and machine_size == math.floor(machine_size)
end

-- The most inserters the input side of a machine gets when it takes from two or three woven belts (see scripts/layout/weave.lua):
-- every row of a machine of 3 x 3, since the poles stand beside the belts and not beside the machines, and the three rows of the pattern
-- of the rocket silo, whose other rows have no inserter. Nil for a machine the pattern is not drawn for.
---@param machine_size integer
---@return integer|nil
function limits.max_woven_inserters(machine_size)
  return (machine_size == weave.MACHINE_SIZE or machine_size == ROCKET_SILO_SIZE) and weave.MACHINE_SIZE or nil
end

-- The most inserters the input side of a machine gets when it takes a fluid through pipes at the rows `connections` of that side (see
-- "A machine that takes a fluid" in scripts/layout.lua): the rows no connection takes, from one belt or, one on each, from two woven belts. For the
-- connection of an assembling machine, in the middle row, they are the top and the bottom row; the chemical plant has two connections, in
-- those rows, and the middle row is the one. Nil for a machine the pipes are not drawn for.
---@param machine_size integer
---@param connections integer[]  the rows from the top of the machine of the connections of what it takes
---@return integer|nil
function limits.max_fluid_inserters(machine_size, connections)
  local free = #input_side.free_rows(machine_size, connections)
  return machine_size == weave.MACHINE_SIZE and free > 0 and free or nil
end

-- The most belts a column of machines can take from, woven (see scripts/layout/weave.lua), when its pole powers the inserters
-- `pole_reach` rows away: three belts with one inserter each leave few free tiles for poles, which only a pole that reaches
-- three rows serves, and two belts get by with two. One means none: the pole cannot power the inserters beside woven belts.
---@param pole_reach integer  how many rows each way the pole powers (see `layout.pole_reach`)
---@return integer
function limits.most_woven_belts(pole_reach)
  if pole_reach >= 3 then
    return 3
  end
  return pole_reach >= 2 and 2 or 1
end

-- The most belts a column of machines of 3 x 3 can take from, when it takes a fourth belt from the rows between its machines (belt d: see
-- scripts/layout/weave/gap.lua) besides the woven ones: four where the three woven belts are drawn, since the inserters of the fourth belt stand in the
-- rows of a pair of machines and need the poles of the beacon's rows, and the same as `limits.most_woven_belts` for a pole that reaches less.
---@param pole_reach integer  how many rows each way the pole powers (see `layout.pole_reach`)
---@return integer
function limits.most_input_belts(pole_reach)
  local woven = limits.most_woven_belts(pole_reach)
  return woven == 3 and 4 or woven
end

-- The most tiles belt a goes under in the woven input belts: an underground belt has to span so many.
limits.WEAVE_REACH = weave.REACH

-- How many belts a column of machines takes from when they are not woven: the belt next to the machines (belt a), and one
-- column further out (belt b), which long-handed inserters reach over belt a.
limits.LONG_HANDED_BELTS = 2

-- The tile columns of the pipes of a column that takes a fluid, west of everything else of it: the trunk of pipes and, beside
-- it, the column where the underground pipes start (see `Geometry.pipe_tunnel_column`).
limits.PIPE_COLUMNS = 2

return limits
