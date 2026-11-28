-- scripts/layout/rows/mixed_belts.lua
-- The original way a row brings in its raw items, a belt for each chain with the ore on one lane and the fuel on the other (`rows.build`). Part of
-- the rows (scripts/layout/rows.lua).

local column_tree = require("scripts.layout.rows.column_tree")
local arcs = require("scripts.layout.rows.arcs")
local pipes_and_poles = require("scripts.layout.rows.pipes_and_poles")

local mixed_belts = {}

local south, west = defines.direction.south, defines.direction.west

-- A belt of raw items: from the west edge along its row, then down a column.
---@class bpgen.RawRun
---@field column bpgen.Column
---@field x integer  tile column it comes down
---@field row integer

-- The belts of raw items, in the order of their rows: the one that comes down furthest east has the top row. A block made apart has one for each
-- belt that comes into it.
---@param columns bpgen.Column[]
---@return bpgen.RawRun[]
local function raw_runs_of(columns)
  local runs = {}
  for _, column in ipairs(columns) do
    if column.kind == "plants" then
      for _, start in ipairs(column_tree.belt_starts_of(column)) do
        runs[#runs + 1] = {column = column, x = column.x0 + start.x, start = start}
      end
    elseif column.kind ~= "final" then
      runs[#runs + 1] = {column = column, x = column.x0 or column.x_source}
    end
  end
  table.sort(runs, function(first, second) return first.x > second.x end)
  for index, run in ipairs(runs) do
    run.row = index - 1
    run.column.raw_row = run.row
  end
  return runs
end

-- The first row of a block made apart: under every belt of raw items that comes down at or east of its west edge, its own included: they run
-- along the rows above, the one furthest east on the top row, and the ones east of the edge pass over some of the block. A block with a pipe leaves a
-- row free under them, where the underground pipe from above comes out of the ground (see scripts/corner_entries.lua).
---@param column bpgen.Column
---@param runs bpgen.RawRun[]
---@return integer
local function plants_first_row(column, runs)
  local under, has_pipe = 0, false
  for _, run in ipairs(runs) do
    under = under + (run.x >= column.x0 and 1 or 0)
  end
  for _, start in ipairs(column.starts) do
    has_pipe = has_pipe or not start.belt
  end
  return under + (has_pipe and 1 or 0)
end

-- The first row of a column: under the belts of raw items that pass over it, which are those that come
-- down east of it. A chain starts right under its own belt. A final column leaves a row free under them.
---@param column bpgen.Column
---@param runs bpgen.RawRun[]
---@return integer
local function first_row_of(column, runs)
  if column.kind == "chain" then
    return column.raw_row + 1
  end
  if column.kind == "plants" then
    return plants_first_row(column, runs)
  end
  local over = 0
  for _, run in ipairs(runs) do
    if run.x > column.x_source then
      over = over + 1
    end
  end
  return over > 0 and over + 1 or 0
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
  local west = runs[#runs].x - 1
  for _, run in ipairs(runs) do
    arcs.add_across(entities, names, west, run.x - 1, run.row)
    arcs.add_belt(entities, names, run.x, run.row, south)
    local column = run.column
    if column.kind == "chain" then
      local last = column.top + column.block.raw_belts[1].row - 1
      arcs.add_run(entities, names, run.x, run.row + 1, last, south)
    elseif column.kind == "plants" then
      arcs.add_run(entities, names, run.x, run.row + 1, column.top + run.start.y - 1, south)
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
    return top.block.entities, {top.fed}, {}
  end
  local columns = {}
  column_tree.flatten(top, columns)
  column_tree.place_across(columns)
  local runs = raw_runs_of(columns)
  set_rows(columns, runs, names)
  arcs.assign_arcs(top, columns)
  local entities = {}
  column_tree.place_blocks(entities, columns, names)
  add_raw_belts(entities, names, runs)
  arcs.add_arcs(entities, names, top)
  pipes_and_poles.add_supplier_links(entities, columns, names)
  local inlet_pole = #pipes_and_poles.pipe_trunks_of(columns) > 0 and pipes_and_poles.add_water_inlet(entities, columns, names) or nil
  local entries, entry_poles = pipes_and_poles.add_block_pipes(entities, columns, names, inlet_pole)
  entry_poles[#entry_poles + 1] = inlet_pole
  pipes_and_poles.join_poles(columns, (inlet_pole or has_plants(columns)) and pipes_and_poles.pole_bridge(entities, columns, names) or nil, entry_poles)
  return entities, raw_stages_of(runs), entries
end

return mixed_belts
