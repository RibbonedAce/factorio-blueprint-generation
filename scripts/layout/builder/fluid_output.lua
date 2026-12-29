-- scripts/layout/builder/fluid_output.lua
-- The output side of a column whose machines give a fluid by a pipe besides the item that rides its belt: the machines that empty a barrel give the
-- fluid back and the empty barrel. The machines face west, so that the connection of what they give is in the middle row of the side the output inserters
-- are on, and the one inserter of each machine stands in its top row (the first of a pair) or its bottom row (the second), with its pole in the other
-- free row of that side (`output_side.pole_plan`, with `apart`), so that the middle tile stays free for the pipe. An underground pipe goes from it under
-- the belt to the tunnel column, whose end opens east to the trunk of pipes, one column further east, where the fluid leaves the blueprint at its south
-- end. The belt of the item goes on below the machines to inserters that put it into chests (as scripts/layout/oil/leftovers.lua draws them). Drawn for two
-- machines with a plain belt and two chests (`e` the end of an underground pipe, `=` a pipe, `v` a belt, `i` an inserter, `C` a chest, `+` a pole):
--
--   [M M M] i v e =     row 0: the inserter of the first machine, drops on the belt
--   [M M M] e v e =     row 1: the connection: the underground pipe starts beside the machine and comes out east of the belt
--   [M M M] + v . =     row 2: the pole of the first machine
--   [M M M] + v . .     row 3: the pole of the second machine
--   [M M M] e v e =     row 4: the connection of the second
--   [M M M] i v . .     row 5: the inserter of the second machine
--   . . .   . i C       the belt goes on: an inserter takes from it into a chest east of it
--   . . .   + i .       the last inserter takes from the end of the belt
--   . . .   . C .       into the chest below it
--
-- Requiring this file adds these methods to `bpgen.Builder` (scripts/layout/builder.lua). Part of the layout (scripts/layout.lua).

local grid = require("scripts.core.grid")
---@class (partial) bpgen.Builder  the class of scripts/layout/builder.lua, declared again so that the methods defined here are members of it
local Builder = require("scripts.layout.builder")

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

-- The tile column where the ends of the underground pipes come out: right east of the output belt.
---@return integer
function Builder:fluid_tunnel_column()
  return self.geometry.output_belt_column + 1
end

-- The pipes of the fluid the machines give: an underground pipe from beside every connection of every machine, under the belt to the tunnel column, and
-- the trunk of pipes beside it, from the first connection to the last.
function Builder:add_fluid_output()
  local geometry, names = self.geometry, self.names
  local pipe = assert(names.pipe, "layout: the names give no pipe for the fluid the machines give")
  local underground = assert(names.pipe_to_ground, "layout: the names give no underground pipe for the fluid the machines give")
  local rows = (geometry.fluid_output --[[@as bpgen.FluidOutput]]).rows
  for index = 0, self.machine_count - 1 do
    for _, row in ipairs(rows) do
      local at = self:machine_top(index) + row
      self:add({name = underground, position = grid.position(geometry.output_inserter_column, at), direction = west})
      self:add({name = underground, position = grid.position(self:fluid_tunnel_column(), at), direction = east})
    end
  end
  local first_row = assert(rows[1], "layout: the machines that give a fluid have a row for its connection")
  for row = self:machine_top(0) + first_row, self:machine_top(self.machine_count - 1) + rows[#rows] do
    self:add({name = pipe, position = grid.position(self:fluid_tunnel_column() + 1, row), direction = north})
  end
end

-- The poles of the inserters that take the item off the end of the belt, west of it: one for each run of rows a pole powers, in its middle or on the last
-- inserter's row. They go after the poles of the output side, which the wires follow.
---@param first integer  the row of the first of the inserters
---@param last integer  the row of the last
function Builder:add_unloader_poles(first, last)
  local column = self.geometry.output_belt_column - 1
  for top = first, last, 2 * self.pole_reach + 1 do
    local pole = self:add({name = self.names.pole, position = grid.position(column, math.min(top + self.pole_reach, last))})
    self.poles.output[#self.poles.output + 1] = pole
  end
end

-- The belt on below the machines, with the inserters that take the item off it into chests: all but the last beside the belt, putting into a chest east of
-- it, and the last at the end of the belt, putting into the chest below it.
function Builder:add_belt_unloaders()
  local geometry = self.geometry
  local out = geometry.fluid_output --[[@as bpgen.FluidOutput]]
  local column, first = geometry.output_belt_column, self:end_row()
  local last = first + out.unloaders - 1
  for row = first, last - 1 do
    self:add({name = self:belt_names("out").belt, position = grid.position(column, row), direction = south})
    self:add({name = out.unloader, position = grid.position(column + 1, row), direction = west})
    self:add({name = out.chest, position = grid.position(column + 2, row)})
  end
  self:add({name = out.unloader, position = grid.position(column, last), direction = north})
  self:add({name = out.chest, position = grid.position(column, last + 1)})
  self:add_unloader_poles(first, last)
end

-- One past the last row of the chests under the belt, which the column takes besides its machines.
---@return integer
function Builder:fluid_output_end_row()
  return self:end_row() + (self.geometry.fluid_output --[[@as bpgen.FluidOutput]]).unloaders + 1
end

return Builder
