-- scripts/layout/rows/mixed_belts.lua
-- The original way a row brings in its raw items, a belt for each chain with the ore on one lane and the fuel on the other (`rows.build`). Part of
-- the rows (scripts/layout/rows.lua).

local constants = require("scripts.core.constants")
local column_tree = require("scripts.layout.rows.column_tree")
local arcs = require("scripts.layout.rows.arcs")
local pipes_and_poles = require("scripts.layout.rows.pipes_and_poles")

local mixed_belts = {}

local south, west = defines.direction.south, defines.direction.west

-- The most belts of raw items side by side that a pipe passes under with one underground pipe, whose ends stand on the free rows before and after them,
-- and the free rows left after that many when a pipe has to pass under more: one where it comes out of the ground, one where it goes back in.
local MOST_BELTS_UNDER = constants.PIPE_REACH - 2
local ROWS_FOR_PIPES = 2

-- A belt of raw items: from the west edge along its row, then down a column.
---@class bpgen.RawRun
---@field column bpgen.Column
---@field x integer  tile column it comes down
---@field start? bpgen.EntryStart  of a belt that comes into a block made apart: where it starts in the block
---@field row integer

-- The tile column of the west edge of a column, which `column_tree.place_across` gives to every column before the rows are set.
---@param column bpgen.Column
---@return integer
local function x0_of(column)
  return (assert(column.x0, "rows: the column has no place across yet"))
end

-- The belts of raw items, from the one that comes down furthest east. A block made apart has one for each belt that comes into it.
---@param columns bpgen.Column[]
---@return {column: bpgen.Column, x: integer, start?: bpgen.EntryStart}[]
local function runs_from_east(columns)
  local runs = {}
  for _, column in ipairs(columns) do
    if column.kind == "plants" then
      for _, start in ipairs(column_tree.belt_starts_of(column)) do
        runs[#runs + 1] = {column = column, x = x0_of(column) + start.x, start = start}
      end
    elseif column.kind ~= "final" then
      runs[#runs + 1] = {column = column, x = column.x0 or column.x_source}
    end
  end
  table.sort(runs, function(first, second) return first.x > second.x end)
  return runs
end

-- How many belts of raw items pass over the tile column `x`: those that come down at it or east of it.
---@param runs {x: integer}[]
---@param x integer
---@return integer
local function belts_over(runs, x)
  local over = 0
  for _, run in ipairs(runs) do
    over = over + (run.x >= x and 1 or 0)
  end
  return over
end

-- The tile columns where the pipes of a block made apart start, added to `found`.
---@param found integer[]
---@param column bpgen.Column
local function add_start_columns(found, column)
  for _, start in ipairs(column.kind == "plants" and column.starts or {}) do
    found[#found + 1] = not start.belt and x0_of(column) + start.x or nil
  end
end

-- The tile columns of the pipes that come down from above the blueprint, under the belts of raw items: to where the pipes of the blocks made apart
-- start, and to the trunks of the columns that take a fluid from the pump.
---@param columns bpgen.Column[]  placed
---@return integer[]
local function pipe_columns_of(columns)
  local found = {}
  for _, column in ipairs(columns) do
    add_start_columns(found, column)
    local trunk = pipes_and_poles.pumped_trunk(column)
    found[#found + 1] = trunk and x0_of(column) + trunk.column or nil
  end
  return found
end

-- Whether more belts of raw items pass over one of those pipes than one underground pipe passes under.
---@param columns bpgen.Column[]
---@param runs {x: integer}[]
---@return boolean
local function has_pipe_under_too_many(columns, runs)
  for _, x in ipairs(pipe_columns_of(columns)) do
    if belts_over(runs, x) > MOST_BELTS_UNDER then
      return true
    end
  end
  return false
end

-- The belts of raw items, in the order of their rows: the one that comes down furthest east has the top row. The rows are side by side, but where a
-- pipe would have more of them to pass under than it can (see `has_pipe_under_too_many`), free rows follow every `MOST_BELTS_UNDER` belts.
---@param columns bpgen.Column[]
---@return bpgen.RawRun[]
local function raw_runs_of(columns)
  local runs = runs_from_east(columns) --[[@as bpgen.RawRun[] ]] -- their rows are given below
  local free = has_pipe_under_too_many(columns, runs) and ROWS_FOR_PIPES or 0
  for index, run in ipairs(runs) do
    run.row = index - 1 + free * math.floor((index - 1) / MOST_BELTS_UNDER)
    run.column.raw_row = run.row
  end
  return runs --[[@as bpgen.RawRun[] ]]
end

-- The first row under the belts of raw items that come down at or east of the tile column `from`, which pass over it: 0 when there are none.
---@param runs bpgen.RawRun[]
---@param from integer
---@return integer
local function row_under(runs, from)
  local under = 0
  for _, run in ipairs(runs) do
    if run.x >= from then
      under = math.max(under, run.row + 1)
    end
  end
  return under
end

-- The first row of a block made apart: under every belt of raw items that comes down at or east of its west edge, its own included: they run
-- along the rows above, the one furthest east on the top row, and the ones east of the edge pass over some of the block. A block with a pipe leaves a
-- row free under them, where the underground pipe from above comes out of the ground (see scripts/layout/inputs/corner_entries.lua).
---@param column bpgen.Column
---@param runs bpgen.RawRun[]
---@return integer
local function plants_first_row(column, runs)
  local has_pipe = false
  for _, start in ipairs(column.starts or {}) do
    has_pipe = has_pipe or not start.belt
  end
  return row_under(runs, x0_of(column)) + (has_pipe and 1 or 0)
end

-- The first row of a column: under the belts of raw items that pass over it, which are those that come
-- down east of it. A chain starts right under its own belt. A final column leaves a row free under them.
---@param column bpgen.Column
---@param runs bpgen.RawRun[]
---@return integer
local function first_row_of(column, runs)
  if column.kind == "chain" then
    return assert(column.raw_row, "rows: a chain has no row for its belt of raw items yet") + 1
  end
  if column.kind == "plants" then
    return plants_first_row(column, runs)
  end
  local under = row_under(runs, column.x_source + 1)
  return under > 0 and under + 1 or 0
end

---@param columns bpgen.Column[]
---@param runs bpgen.RawRun[]
---@param names bpgen.SharedNames
local function set_rows(columns, runs, names)
  for _, column in ipairs(columns) do
    if column.block then
      column.top = first_row_of(column, runs)
      column.bottom = column.top + column.block.height
    end
  end
  column_tree.align_suppliers(columns, names)
end

-- The belts of raw items: from the west edge east along their row, then down their column into
-- the first row of the chain (a belt of a raw item that goes with a made one is its arc).
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param runs bpgen.RawRun[]
local function add_raw_belts(entities, names, runs)
  if #runs == 0 then
    return -- parts made apart can bring in everything by pipe (rocket fuel)
  end
  local west = runs[#runs].x - 1
  for _, run in ipairs(runs) do
    arcs.add_across(entities, names, west, run.x - 1, run.row)
    arcs.add_belt(entities, names, run.x, run.row, south)
    local column = run.column
    if column.kind == "chain" then
      local placed = column_tree.placed(column)
      local belt = assert(placed.block.raw_belts[1], "rows: a chain has a belt of raw items")
      arcs.add_run(entities, names, run.x, run.row + 1, placed.top + belt.row - 1, south)
    elseif column.kind == "plants" then
      local start = assert(run.start, "rows: a belt that comes into a block made apart has the start it comes to")
      arcs.add_run(entities, names, run.x, run.row + 1, column_tree.placed(column).top + start.y - 1, south)
    end
  end
end

-- Whether the blueprint has a block made apart.
---@param columns bpgen.Column[]
---@return boolean
local function has_plants(columns)
  for _, column in ipairs(columns) do
    if column.kind == "plants" then
      return true
    end
  end
  return false
end

-- The stages fed raw items by the belts of raw items, from the top row down.
---@param runs bpgen.RawRun[]
---@return (bpgen.StageLayout|bpgen.RawSupplier)[]
local function raw_stages_of(runs)
  local stages = {}
  for index, run in ipairs(runs) do
    stages[index] = run.column.fed
  end
  return stages
end

-- Stops when a stage of the tree is built wide: its second input belt comes down from the band of the design that brings
-- in one belt of each material, which the original design has not.
---@param stage bpgen.StageLayout|bpgen.RawSupplier
local function refuse_wide(stage)
  local shape = stage.shape
  assert(not (shape and (shape.second_input_belt or shape.fuel_belt)), "rows: the original design cannot bring the second input belt of a column built wide")
  for _, supplier in ipairs(stage.suppliers or {}) do
    refuse_wide(supplier)
  end
end

-- The blueprint for `root`, the stage that makes the final product, with the stages that
-- make its ingredients in `suppliers`: none or one for a stage fed raw items or by a
-- chain, two or more for a stage with several made ingredients.
-- Returns the entities (numbered from 1) and the stages fed raw items, from the top of
-- the blueprint down, which is the order their belts of raw items come in. For a stage
-- with no more than one supplier at each step this is the same as `layout.build_chain`.
---@param root bpgen.StageLayout
---@param names bpgen.SharedNames
---@return bpgen.Entity[] entities
---@return (bpgen.StageLayout|bpgen.RawSupplier)[] raw_stages
---@return bpgen.Supply[] entries  the pipes of the blocks made apart that come in, from the top (the belts are the raw stages')
function mixed_belts.build(root, names)
  refuse_wide(root)
  local top = column_tree.column_of(root, names, true)
  if top.kind == "chain" then
    return assert(top.block, "rows: a chain has its block").entities, {top.fed}, {}
  end
  local columns = {}
  column_tree.flatten(top, columns)
  column_tree.place_across(columns)
  local runs = raw_runs_of(columns)
  set_rows(columns, runs, names)
  arcs.mark_floors(columns, names)
  arcs.assign_arcs(top, columns)
  local entities = {}
  column_tree.place_blocks(entities, columns, names)
  add_raw_belts(entities, names, runs)
  arcs.add_arcs(entities, names, top)
  pipes_and_poles.add_supplier_links(entities, columns, names)
  local entries, entry_poles, inlet_pole = pipes_and_poles.add_fluid_inlets(entities, columns, names)
  pipes_and_poles.join_poles(columns, (inlet_pole or has_plants(columns)) and pipes_and_poles.pole_bridge(entities, columns, names) or nil, entry_poles)
  return entities, raw_stages_of(runs), entries
end

return mixed_belts
