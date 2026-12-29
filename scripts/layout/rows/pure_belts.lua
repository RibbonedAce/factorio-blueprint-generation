-- scripts/layout/rows/pure_belts.lua
-- The way a row brings in one belt of each material, an item on both lanes, through a band along the top (`rows.build_pure`). Part of the rows
-- (scripts/layout/rows.lua).

local entity_list = require("scripts.core.entity_list")
local feeds = require("scripts.layout.inputs.feeds")
local inputs = require("scripts.layout.inputs.inputs")
local column_tree = require("scripts.layout.rows.column_tree")
local arcs = require("scripts.layout.rows.arcs")
local pipes_and_poles = require("scripts.layout.rows.pipes_and_poles")

local pure_belts = {}

local south = defines.direction.south

-- The tile column that the rows gave a column, which the belts of its leaves are measured from.
---@param column bpgen.Column
---@return integer
local function x0_of(column)
  return (assert(column.x0, "rows: the column has no tile column yet"))
end

-- The row, in its block, where the first belt of raw items of a chain starts.
---@param column bpgen.Column  a chain
---@return integer
local function first_raw_row(column)
  local block = assert(column.block, "rows: a chain has no block")
  return assert(block.raw_belts[1], "rows: the block of a chain has no belt of raw items").row
end

-- The fuel that the stages of a chain burn, which comes down to the belt before the stage: a leaf for each, standing
-- in the list just after its chain (its place is a fraction past the chain's).
---@param column bpgen.Column  a chain
---@return bpgen.FeedLeaf[]
local function fuel_leaves_of(column)
  local feeds, leaves = assert(column.block, "rows: a chain has no block").fuel_feeds, {}
  for position, fuel in ipairs(feeds) do
    leaves[position] = {index = column.index + position / (#feeds + 1), feed = fuel.stage.fuel_feed, owner = column, fuel = fuel}
  end
  return leaves
end

-- The leaf for the second input belt of a chain built wide: it comes down just west of the chain's own belt, so the leaf
-- stands just before the chain's.
---@param column bpgen.Column  a chain built wide
---@return bpgen.FeedLeaf
local function second_leaf_of(column)
  return {index = column.index - 0.5, feed = assert(column.fed.second_feed, "rows: a stage built wide has no second feed"), second_of = column}
end

-- The leaves of a block made apart: one for each belt of raw items that comes into it, from the west, each in a place just after the one before
-- (the column itself has none), so that the trunks take them in the order of the columns.
---@param column bpgen.Column  a block made apart
---@return bpgen.FeedLeaf[]
local function plants_leaves_of(column)
  local belts, leaves = column_tree.belt_starts_of(column), {}
  for position, start in ipairs(belts) do
    leaves[position] = {
      index = column.index + position / (#belts + 1), plants = column, start = start,
      feed = assert(start.feed, "rows: a belt of raw items of a block made apart has no feed"),
    }
  end
  return leaves
end

-- Adds the leaves of a chain or a raw column to the list: the column itself, with the leaf of its second belt before it when it is built wide and
-- the leaves of its fuel after it.
---@param column bpgen.Column
---@param leaves bpgen.FeedLeaf[]
local function add_chain_leaves(column, leaves)
  column.feed = assert(column.fed.feed, "rows: a stage fed raw items has no feed")
  column.drop_x = nil
  column.fuel_leaves = column.block and fuel_leaves_of(column) or {}
  if column.wide_input then
    column.second_leaf = second_leaf_of(column)
    leaves[#leaves + 1] = column.second_leaf
  end
  leaves[#leaves + 1] = column --[[@as bpgen.FeedLeaf]] -- a chain or a raw column is the leaf of its own belt, and has its `feed` since just above
  for _, leaf in ipairs(column.fuel_leaves) do
    leaves[#leaves + 1] = leaf
  end
end

-- The chains and the raw columns among the columns, and the fuel their stages burn, and the belts of raw items of the blocks made apart: the
-- leaves, which take what they need from belts that come in. A chain keeps its fuel leaves in `fuel_leaves`, and a chain built wide its second
-- belt's leaf in `second_leaf`; a block made apart keeps its leaves in `plants_leaves`.
---@param columns bpgen.Column[]
---@return bpgen.FeedLeaf[]
local function leaves_of(columns)
  local leaves = {}
  for _, column in ipairs(columns) do
    if column.kind == "plants" then
      column.plants_leaves = plants_leaves_of(column)
      for _, leaf in ipairs(column.plants_leaves) do
        leaves[#leaves + 1] = leaf
      end
    elseif column.kind ~= "final" then
      add_chain_leaves(column, leaves)
    end
  end
  return leaves
end

-- Tells every leaf the tile column its belt comes down, once the columns are placed: the fuel of a stage comes
-- down beside the output inserters of the stage before it, one column west of the belt between them (the fuel of a stage
-- built wide, which has a belt of its own, in the column of that belt), and the second belt of a chain built wide in the
-- column of its own.
---@param leaves bpgen.FeedLeaf[]
local function set_drops(leaves)
  for _, leaf in ipairs(leaves) do
    if leaf.plants then
      leaf.drop_x = x0_of(leaf.plants) + assert(leaf.start, "rows: a leaf of a block made apart has no start").x
    elseif leaf.owner then
      local fuel = assert(leaf.fuel, "rows: a leaf of fuel has no feed of it")
      leaf.drop_x = x0_of(leaf.owner) + fuel.belt_column - (fuel.woven and 0 or 1)
    elseif leaf.second_of then
      leaf.drop_x = leaf.second_of.x_b
    else
      local raw = leaf --[[@as bpgen.Column]] -- a belt of a raw item is its column's own leaf
      leaf.drop_x = raw.x0 or raw.x_source
    end
  end
end

-- The first row of a chain: right under the last tile of the belts that come down to it, and low enough for the
-- fuel of its stages to turn into the heads of their belts (see `inputs.fuel_tail`).
---@param column bpgen.Column  a chain
---@param ends table<bpgen.FeedLeaf|bpgen.Column, integer>
---@return integer
local function chain_top(column, ends)
  local first_belt_row = ends[column] + 1
  if column.second_leaf then
    first_belt_row = math.max(first_belt_row, ends[column.second_leaf] + 1)
  end
  for _, leaf in ipairs(assert(column.fuel_leaves, "rows: a chain has no leaves of fuel")) do
    first_belt_row = math.max(first_belt_row, ends[leaf] + (assert(leaf.fuel, "rows: a leaf of fuel has no feed of it").woven and 1 or 2))
  end
  return first_belt_row - first_raw_row(column)
end

-- Gives every column its first row: a chain right under the last tile of the belt that comes down to it (see
-- `chain_top`), a final column under the trunks that pass over it; a raw column learns the row its belt comes down to.
-- The first row of a block made apart: under the lowest trunk that passes over its west edge, and so low that every belt of raw items that comes
-- into it ends in its own first tile in the block or above it (the belt goes on down from the end of the belt that comes down from the band).
---@param plan bpgen.FeedPlan
---@param column bpgen.Column
---@param ends table<bpgen.FeedLeaf|bpgen.Column, integer>
---@return integer
local function plants_top(plan, column, ends)
  local top = inputs.first_row_under(plan, x0_of(column))
  for _, leaf in ipairs(assert(column.plants_leaves, "rows: a block made apart has no leaves")) do
    top = math.max(top, ends[leaf] + 1 - assert(leaf.start, "rows: a leaf of a block made apart has no start").y) --[[@as integer]]
  end
  return top
end

---@param plan bpgen.FeedPlan
---@param columns bpgen.Column[]
---@param ends table<bpgen.FeedLeaf|bpgen.Column, integer>  of every leaf, the row of the last tile of its belt
---@param names bpgen.SharedNames
local function set_pure_rows(plan, columns, ends, names)
  for _, column in ipairs(columns) do
    if column.kind == "final" then
      column.top = inputs.first_row_under(plan, column.x_source)
    elseif column.kind == "plants" then
      column.top = plants_top(plan, column, ends)
    elseif column.block then
      column.top = chain_top(column, ends)
    else
      column.raw_row = ends[column]
    end
    if column.block then
      local placed = column_tree.placed(column)
      column.bottom = placed.top + placed.block.height
    end
  end
  column_tree.align_suppliers(columns, names)
end

-- The belts that come down to a chain by themselves, each with the row of the block where its belt starts: its own first
-- belt, and the fuel of the stages built wide that have a belt of their own. (The second belt of a chain built wide has
-- the lowest trunk of the chain's leaves, so its descent reaches the chain; it is the chain's own belt that goes on.)
---@param column bpgen.Column  a chain
---@return {leaf: bpgen.FeedLeaf, row: integer}[]
local function descents_of(column)
  ---@type {leaf: bpgen.FeedLeaf, row: integer}[]
  local descents = {{leaf = column --[[@as bpgen.FeedLeaf]], row = first_raw_row(column)}} -- a chain is the leaf of its own belt
  for _, leaf in ipairs(assert(column.fuel_leaves, "rows: a chain has no leaves of fuel")) do
    local fuel = assert(leaf.fuel, "rows: a leaf of fuel has no feed of it")
    if fuel.woven then
      descents[#descents + 1] = {leaf = leaf, row = fuel.row}
    end
  end
  return descents
end

-- The belt between the last tile of the descent of a chain and the first tile of its own belt, when `chain_top` put the
-- chain lower than right under the descent (a stage that burns fuel needs room for its fuel to turn in, and a chain built
-- wide has two belts that come down). The same for the second belt of a chain built wide, and for the fuel of a stage
-- built wide, which comes down straight into its own belt.
---@param entities bpgen.Entity[]
---@param columns bpgen.Column[]
---@param names bpgen.SharedNames
---@param ends table<bpgen.FeedLeaf|bpgen.Column, integer>
---@param tier_for? fun(per_lane: number, item: string): bpgen.BeltTierNames|nil  the tier of belts that carry that much on a lane (see `bpgen.InputOptions`)
local function add_chain_descents(entities, columns, names, ends, tier_for)
  for _, column in ipairs(columns) do
    if column.kind == "plants" then
      local top = column_tree.placed(column).top
      for _, leaf in ipairs(assert(column.plants_leaves, "rows: a block made apart has no leaves")) do
        local start = assert(leaf.start, "rows: a leaf of a block made apart has no start")
        arcs.add_run(entities, names, assert(leaf.drop_x, "rows: a leaf has the column of its belt"), ends[leaf] + 1, top + start.y - 1, south, inputs.leaf_tier(tier_for, leaf))
      end
    elseif column.block and column.kind ~= "final" then
      local top = column_tree.placed(column).top
      for _, descent in ipairs(descents_of(column)) do
        arcs.add_run(entities, names, assert(descent.leaf.drop_x, "rows: a leaf has the column of its belt"), ends[descent.leaf] + 1, top + descent.row - 1, south,
          inputs.leaf_tier(tier_for, descent.leaf))
      end
    end
  end
end

-- Adds the entities of the top band to the blueprint's, numbered after the ones there.
---@param entities bpgen.Entity[]
---@param band bpgen.NewEntity[]
local function add_band(entities, band)
  for _, entity in ipairs(band) do
    entity_list.append(entities, entity)
  end
end

-- The belts that bring the fuel from the end of its descent to the head of the belt before its stage, for every chain.
---@param columns bpgen.Column[]  with their rows
---@param names bpgen.SharedNames
---@param ends table<bpgen.FeedLeaf|bpgen.Column, integer>
---@param tier_for? fun(per_lane: number, item: string): bpgen.BeltTierNames|nil
---@return bpgen.NewEntity[]
local function fuel_tails(columns, names, ends, tier_for)
  local tails = {}
  for _, column in ipairs(columns) do
    for _, leaf in ipairs(column.fuel_leaves or {}) do
      local fuel = assert(leaf.fuel, "rows: a leaf of fuel has no feed of it")
      local tail = fuel.woven and {} or inputs.fuel_tail(names, leaf.drop_x, ends[leaf], column_tree.placed(column).top + fuel.row, inputs.leaf_tier(tier_for, leaf))
      for _, entity in ipairs(tail) do
        tails[#tails + 1] = entity
      end
    end
  end
  return tails
end

-- Finishes the blueprint of the design that takes one belt of each material: the water inlet of the columns that take a fluid, the pipes of the
-- blocks made apart (added to `supplies`, after the belts) and the wires of the poles.
---@param entities bpgen.Entity[]
---@param columns bpgen.Column[]  with their places
---@param names bpgen.SharedNames
---@param supplies bpgen.Supply[]
local function add_pipes_and_poles(entities, columns, names, supplies)
  pipes_and_poles.add_supplier_links(entities, columns, names)
  local entries, entry_poles, _, water = pipes_and_poles.add_fluid_inlets(entities, columns, names)
  for _, entry in ipairs(entries) do
    supplies[#supplies + 1] = entry
  end
  supplies[#supplies + 1] = water
  pipes_and_poles.join_poles(columns, pipes_and_poles.pole_bridge(entities, columns, names), entry_poles)
end

-- The blueprint for `root` in the design that takes one belt of each material (see the top of scripts/layout/rows.lua and
-- .agents/inputs-plan.md); `root` is as for `rows.build`, every stage fed raw items has its `feed`, and `names`
-- has the splitter and the underground belt. Works for a single chain too.
-- Returns the entities (numbered from 1) and the belts the player brings in, from the top down: where each
-- starts, at the west edge, and its item on both lanes.
---@param root bpgen.StageLayout
---@param names bpgen.SharedNames
---@param options bpgen.InputOptions
---@return bpgen.Entity[] entities
---@return bpgen.Supply[] supplies  the belts, then the pipes of the blocks made apart (their `type` is "fluid")
function pure_belts.build_pure(root, names, options)
  local top = column_tree.column_of(root, names, true)
  local columns = {}
  column_tree.flatten(top, columns)
  local leaves = leaves_of(columns)
  local plan = feeds.plan(leaves, options.lane_items_per_minute)
  column_tree.place_across(columns, inputs.start_column(plan))
  set_drops(leaves)
  local band, supplies, ends = inputs.lay(plan, names, options.underground_reach, options.tier_for)
  set_pure_rows(plan, columns, ends, names)
  if top.kind == "final" then
    arcs.mark_floors(columns, names)
    arcs.assign_arcs(top, columns)
  end
  local entities = {}
  column_tree.place_blocks(entities, columns, names)
  add_band(entities, band)
  add_chain_descents(entities, columns, names, ends, options.tier_for)
  add_band(entities, fuel_tails(columns, names, ends, options.tier_for))
  if top.kind == "final" then
    arcs.add_arcs(entities, names, top)
  end
  add_pipes_and_poles(entities, columns, names, supplies)
  return entities, supplies
end

return pure_belts
