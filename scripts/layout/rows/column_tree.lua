-- scripts/layout/rows/column_tree.lua
-- The columns of a row: which steps get a column (a tree, the columns of what a final column eats before it), the block of each, where the columns
-- stand from west to east, the rows of the blocks made apart that feed them, and putting the blocks into the blueprint. Part of the rows
-- (scripts/layout/rows.lua).

local belt_names = require("scripts.generator.belts.names")
local grid = require("scripts.core.grid")
local layout = require("scripts.layout")
local shared_names = require("scripts.core.shared_names")
local weave = require("scripts.layout.weave")

local column_tree = {}

local north = defines.direction.north

-- One column of the blueprint, with the product it sends to its parent.
---@class bpgen.Column
---@field kind "raw"|"chain"|"final"|"plants"|"twin"  a belt of a raw item, a chain fed raw items, the column that eats other columns' products, a block made apart (see `bpgen.PlantsBlock`), or the inner belt of a column whose product leaves on two (see `inner_belt_of`)
---@field starts? bpgen.EntryStart[]  of a block made apart: where what comes in starts
---@field sizes? table<string, integer>  of a block made apart: the tiles on a side of its machines
---@field plants_leaves? bpgen.FeedLeaf[]  of a block made apart: what its belts of raw items take from the belts that come in (`rows.build_pure` only)
---@field fuel_leaves? bpgen.FeedLeaf[]  of a chain: the leaves of the fuel its stages burn, kept apart from its belt of raw items (`rows.build_pure` only)
---@field supplier_column? bpgen.Column  of a final column that takes a fluid that a block makes: the column of that block, right west of the pipes of the final column, with no arc (what it makes comes by a pipe)
---@field belt "a"|"b"|"c"|"d"  the input belt of the parent that its product rides
---@field fed bpgen.StageLayout|bpgen.RawSupplier  the stage a belt of raw items feeds (a chain: its first); the stage of a final column
---@field stages? bpgen.StageLayout[]  the stages whose machines the column holds, nil for a raw item; a final column has the stage that takes what other columns make and the steps with one ingredient after it
---@field feed? bpgen.Feed  of a chain or a raw column, what it takes from the belts that come in (`rows.build_pure` only)
---@field drop_x? integer  of a chain or a raw column, the tile column its belt of raw items comes down (`rows.build_pure` only)
---@field children bpgen.Column[]  of a final column: the columns that make what it eats, belt a first
---@field parent? bpgen.Column
---@field block? bpgen.Block  not for a raw item
---@field arc? bpgen.Arc  not for the root
---@field woven? boolean  of a final column: whether it takes from two or three woven belts (see scripts/layout/weave.lua), which stand west of its inner column, belt b two columns and belt c four columns west of belt a (one column, beside a pipe: `fluid`)
---@field fluid? boolean  of a final column: whether its machines take a fluid through a pipe in the middle row of their input side (see `bpgen.Shape.fluid_input`), with two columns for the pipes west of the belts, one when the pipe of its `supplier_column` stands beside them (`bpgen.Block.pipe_taps`)
---@field belts_used? integer  of a final column: how many input belts have ingredients on them (1 for a column with a belt a only; 2 for one whose second belt is reached by long-handed inserters or woven; 3 or 4 when woven, the fourth being the belt between the machines: scripts/layout/weave/gap.lua)
---@field has_belt_b? boolean  of a final column that is not woven: whether a second input belt stands west of belt a, for its long-handed inserters
---@field wide_input? boolean  of a chain: whether its first stage is built wide, with a second input belt that comes down from the band west of belt a (see `bpgen.StageRequest.wide`; `rows.build_pure` only)
---@field second_leaf? bpgen.FeedLeaf  of a chain built wide: what its second input belt takes from the belts that come in
---@field index integer  place in the row of columns, from the west
---@field x_b? integer  tile column of belt b: west of belt a for the long-handed inserters, two columns west of it when woven (one, when it takes a fluid)
---@field x_c? integer  tile column of belt c, of a column that takes from three woven belts
---@field x_d? integer  tile column of belt d, of a column that takes from four woven belts: the trunk of the belt that the rows between the machines take
---@field x0? integer  tile column of the input belt (belt a for a final column); nil for a raw item
---@field x_source integer  tile column of the product belt (for a raw item: of its belt)
---@field raw_row? integer  row of its belt of raw items
---@field top? integer  its first row
---@field bottom? integer  one past its last row
---@field arc_floor? integer  the first row an arc that passes under it may take: its `bottom`, one more when a belt of its block ends in its last row (see `arcs.mark_floors`)

-- A column that has a block and that the rows have given its tile column and its first row: every column but a belt of a raw item, once `place_across`
-- and the first rows are done.
---@class bpgen.PlacedColumn : bpgen.Column
---@field block bpgen.Block
---@field x0 integer
---@field top integer

-- The column as a placed one, or a stop when it has no block or the rows have not placed it yet.
---@param column bpgen.Column
---@return bpgen.PlacedColumn
function column_tree.placed(column)
  assert(column.block and column.x0 and column.top, "rows: the column has no block, or the rows have not placed it yet")
  return column --[[@as bpgen.PlacedColumn]]
end

-- Whether a stage starts a final column of its own, the columns that make what it eats standing before it: it takes two or more
-- things from other columns, or one from a block made apart (which is a column of its own, not a step of a chain), or it takes a fluid,
-- whose pipes need columns beside its belt (see `bpgen.Shape.fluid_input`).
---@param stage bpgen.StageLayout
---@return boolean
local function starts_final_column(stage)
  local suppliers = stage.suppliers or {}
  if #suppliers ~= 1 then
    return #suppliers >= 2
  end
  return assert(suppliers[1]).plants ~= nil or (stage.shape ~= nil and stage.shape.fluid_input == true)
end

-- The stages of a column, from the first to `stage`: the stages down a straight chain of steps with one supplier each, which
-- starts at a stage fed raw items, or at a stage that starts a final column (see `starts_final_column`: the steps above it, each
-- with one ingredient, stand beside it).
---@param stage bpgen.StageLayout
---@return bpgen.StageLayout[]
local function chain_of(stage)
  local chain = {}
  ---@type bpgen.StageLayout|nil
  local current = stage
  while current do
    table.insert(chain, 1, current)
    if starts_final_column(current) then
      break
    end
    current = (current.suppliers or {})[1] --[[@as bpgen.StageLayout|nil]] -- a raw item has no suppliers, which ends the chain
  end
  return chain
end

-- The columns of a final column's suppliers: those of belt a first, then those of belt b, of belt c and of belt d, each in
-- the recipe's order.
---@param children bpgen.Column[]
---@return bpgen.Column[]
local function belt_a_first(children)
  local ordered = {}
  for _, belt in ipairs({"a", "b", "c", "d"}) do
    for _, child in ipairs(children) do
      if child.belt == belt then
        ordered[#ordered + 1] = child
      end
    end
  end
  return ordered
end

-- How many belts a final column takes from, when `counts` says how many of its children ride each belt.
---@param counts table<string, integer>  by belt letter
---@return integer
local function belts_used_of(counts)
  if counts.d > 0 then
    return 4
  end
  if counts.c > 0 then
    return 3
  end
  return counts.b > 0 and 2 or 1
end

-- How many of the children of a final column ride each belt.
---@param children bpgen.Column[]
---@return table<string, integer> counts  by belt letter
local function children_per_belt(children)
  local counts = {a = 0, b = 0, c = 0, d = 0}
  for _, child in ipairs(children) do
    counts[child.belt] = counts[child.belt] + 1
  end
  return counts
end

-- Stops when a final column takes from belts that the way it is drawn has no room for: woven belts are for more than one belt, and only woven ones
-- go beyond two (a column that takes a fluid takes two at most).
---@param final bpgen.Column  with its `belts_used`
local function assert_belts_fit(final)
  assert(not final.woven or final.belts_used >= 2, "rows: a column takes from woven belts only when it takes from more than one belt")
  assert(final.belts_used < 3 or final.woven, "rows: a column takes from three belts only when they are woven")
  assert(not final.fluid or final.belts_used <= 2, "rows: a column that takes a fluid takes from two belts at most")
end

-- Says how each child of a final column reaches it: the first product of a belt is its head, and
-- a head that has company on its belt goes through the lane gadget.
---@param final bpgen.Column
local function mark_arcs(final)
  local counts, seen = children_per_belt(final.children), {}
  for _, child in ipairs(final.children) do
    local head = not seen[child.belt]
    local gadget = head and counts[child.belt] >= 2
    child.arc = {head = head, gadget = gadget, rows = gadget and 2 or 1, row = 0}
    child.parent = final
    seen[child.belt] = true
  end
  final.belts_used = belts_used_of(counts)
  final.has_belt_b = counts.b > 0 and not final.woven
  assert_belts_fit(final)
end

-- The column of a block made apart: it has the entities, the poles and the product belt of the blocks of the other columns, so that the rest of
-- the rows places it, joins its poles and runs the arc of its product from it as for them; its belts of raw items and its pipes are `starts`.
---@param stage bpgen.StageLayout  with `plants`
---@param belt "a"|"b"|"c"|"d"
---@return bpgen.Column
local function plants_column(stage, belt)
  local plants = stage.plants --[[@as bpgen.PlantsBlock]]
  return { -- its `index`, its place and its arc are given by the rows that follow
    kind = "plants", belt = belt, fed = stage, children = {}, starts = plants.starts, sizes = plants.sizes,
    block = {
      entities = plants.entities, pole_groups = plants.pole_groups, product_column = plants.product.column, width = plants.width,
      height = plants.height, output_rows = {first = plants.product.last_row + 1, last = plants.product.last_row}, raw_belts = {}, fuel_feeds = {},
    },
  } --[[@as bpgen.Column]]
end

---@type fun(stage: bpgen.StageLayout|bpgen.RawSupplier, names: bpgen.SharedNames, is_root: boolean): bpgen.Column
local column_of -- defined below: a final column is made of the columns of its suppliers

-- Stops when a stage from `first` on has a block that makes a fluid: only the first stage of a final column that takes a fluid takes one.
---@param stages bpgen.StageLayout[]
---@param first integer
local function refuse_fluid_suppliers(stages, first)
  for index = first, #stages do
    assert(not stages[index].fluid_supplier, "rows: a block that makes a fluid is taken only by the first stage of a column that takes a fluid")
  end
end

-- The column of the block that makes the fluid a final column takes: it stands right west of the pipes of the final column and has no arc.
---@param block bpgen.PlantsBlock
---@return bpgen.Column
local function supplier_column_of(block)
  assert(block.product.fluid, "rows: a block that makes an item cannot make the fluid a column takes")
  local stage = {plants = block} -- a stage that is only its block: the rest of a stage's fields are of machines it has none of
  return plants_column(stage --[[@as bpgen.StageLayout]], "a")
end

-- Whether the pipe a block sends its fluid out by is its easternmost column, so that the column that takes the fluid can draw from it
-- right beside it. The chain of the sulfuric acid has a pole east of its pipe, which the pipes are joined past instead.
---@param block bpgen.PlantsBlock
---@return boolean
local function ends_in_pipe(block)
  return block.width == block.product.column + 1
end

-- The inner belt of a column whose product leaves on two belts (`bpgen.Shape.output_split`), which the stage that eats it takes on two of its
-- input belts: it is the same column, one tile column west of the outer belt, and has an arc of its own, so the arcs treat it as a column that
-- has no machines. It reads everything it does not say from the column (its place, its rows, its block).
---@param column bpgen.Column  the column that makes the product; its belt is the outer one
---@param belt "a"|"b"|"c"|"d"  the input belt of the stage that eats it that the inner belt rides
---@return bpgen.Column
local function inner_belt_of(column, belt)
  local twin = {kind = "twin", belt = belt, children = {}}
  return setmetatable(twin, {__index = function(_, key)
    if key == "x_source" then
      return column.x_source - 1
    end
    return column[key]
  end})
end

-- The columns of the suppliers of a final column, in the order of the recipe: a supplier whose product leaves on two belts has two entries,
-- the inner belt (a twin of the column) before the column, which is the outer belt, so that the arcs go from the east and the outer one
-- is shallower.
---@param first bpgen.StageLayout  the stage of the final column that takes from the others
---@param names bpgen.SharedNames
---@return bpgen.Column[]
local function children_of(first, names)
  local children = {}
  for _, supplier in ipairs(first.suppliers or {}) do
    local child = column_of(supplier, names, false)
    if supplier.second_belt then
      children[#children + 1] = inner_belt_of(child, child.belt)
      child.belt = supplier.second_belt
    end
    children[#children + 1] = child
  end
  return children
end

-- The column that takes what other columns make, with the columns of its suppliers, and the columns of the steps with one
-- ingredient that stand after it, each beside the one before (`stages`, the first of which takes from the other columns).
---@param stages bpgen.StageLayout[]  the first has two or more suppliers
---@param belt "a"|"b"|"c"|"d"
---@param names bpgen.SharedNames
---@param is_root boolean
---@return bpgen.Column
local function final_column(stages, belt, names, is_root)
  local first = assert(stages[1], "rows: a final column has no stage that takes from the other columns")
  refuse_fluid_suppliers(stages, 2)
  local children = children_of(first, names)
  local beside = first.fluid_supplier ~= nil and ends_in_pipe(first.fluid_supplier)
  ---@type table<string, any>
  local final = { -- its `index`, its place and its arc are given by the rows that follow
    kind = "final", belt = belt, fed = first, children = belt_a_first(children), stages = stages,
    block = layout.chain_block(stages, names, {product_belt = is_root, beside_pipe = beside}), woven = first.shape.input_belts ~= nil,
    fluid = first.shape.fluid_input == true,
  }
  if first.fluid_supplier then
    assert(final.fluid, "rows: a column that takes no fluid has a block that makes one")
    final.supplier_column = supplier_column_of(first.fluid_supplier)
  end
  local column = final --[[@as bpgen.Column]]
  mark_arcs(column)
  return column
end

-- The column of a stage, with the columns of the stages that make its ingredients.
---@param stage bpgen.StageLayout|bpgen.RawSupplier
---@param names bpgen.SharedNames
---@param is_root boolean  whether this makes the final product of the blueprint, which draws its product belt
---@return bpgen.Column
function column_of(stage, names, is_root)
  local belt = (stage.belt == "b" or stage.belt == "c" or stage.belt == "d") and stage.belt or "a"
  if stage.plants then
    assert(not stage.plants.product.fluid, "rows: a block that makes a fluid cannot be the column that makes an item")
    return plants_column(stage, belt)
  end
  if stage.raw_item then
    return {kind = "raw", belt = belt, fed = stage, children = {}} --[[@as bpgen.Column]] -- its `index` and its tile column are given by the rows that follow
  end
  local stages = chain_of(stage --[[@as bpgen.StageLayout]]) -- not a raw item
  local first = assert(stages[1], "rows: a chain has no stage")
  if starts_final_column(first) then
    return final_column(stages, belt, names, is_root)
  end
  refuse_fluid_suppliers(stages, 1)
  return {
    kind = "chain", belt = belt, fed = first, children = {}, stages = stages, wide_input = first.shape.second_input_belt == true,
    block = layout.chain_block(stages, names, {product_belt = is_root}),
  } --[[@as bpgen.Column]]
end

-- Lists the columns from the west: the columns of a stage's ingredients, the block that makes the fluid the stage takes (right west of its pipes),
-- then the stage.
---@param column bpgen.Column
---@param columns bpgen.Column[]  the list so far
function column_tree.flatten(column, columns)
  for _, child in ipairs(column.children) do
    if child.kind ~= "twin" then -- the inner belt of a column that is listed once
      column_tree.flatten(child, columns)
    end
  end
  if column.supplier_column then
    column_tree.flatten(column.supplier_column, columns)
  end
  columns[#columns + 1] = column
  column.index = #columns
end

-- Where the trunks of the woven belts of a column stand, when its first tile column is `cursor`: how many columns they take,
-- and the columns of belt b, of belt c (nil for two belts) and of belt d (nil for fewer than four). Belt d is the westernmost, then c, then b,
-- each two columns further east.
---@param column bpgen.Column  a final column that takes from woven belts
---@param cursor integer
---@return integer width
---@return integer x_b
---@return integer|nil x_c
---@return integer|nil x_d
local function woven_columns(column, cursor)
  if column.fluid then
    return weave.PIPED_WIDTH, cursor, nil, nil
  end
  local belts = column.belts_used
  local width = weave.WIDTH[belts]
  return width, cursor + width - 2, belts >= 3 and cursor + width - 4 or nil, belts == 4 and cursor or nil
end

-- Gives a final column or a chain the tile columns west of its inner column, from `cursor`: the columns of its pipes, the
-- columns of its woven belts, or the column of the belt b of its long-handed inserters (a chain built wide has one for its
-- second belt). Returns the tile column of its inner column.
---@param column bpgen.Column
---@param cursor integer
---@return integer
local function place_beside_belt_a(column, cursor)
  if column.fluid then
    local block = assert(column.block, "rows: a column that takes a fluid has no block")
    cursor = cursor + layout.PIPE_COLUMNS - (block.pipe_taps and 1 or 0) -- no trunk beside the pipe of a block
  end
  if column.woven then
    local width
    width, column.x_b, column.x_c, column.x_d = woven_columns(column, cursor)
    return cursor + width
  end
  if column.has_belt_b or column.wide_input then
    column.x_b = cursor
    return cursor + 1
  end
  return cursor
end

-- The first tile column east of a column that has a block: the one after its product belt, which is the rightmost column of a block of
-- machines, and the one after the easternmost tile of a block made apart (a winding belt has a column east of the one the product leaves on).
---@param column bpgen.Column  placed, with a block
---@return integer
local function east_edge(column)
  if column.kind == "plants" then
    local block = assert(column.block, "rows: a block made apart has no block")
    return assert(column.x0, "rows: the column has no tile column yet") + assert(block.width, "rows: a block made apart has no width")
  end
  return column.x_source + 1
end

-- Gives every column its tile columns, side by side from column `start` (0 by default): a final column that takes a fluid, from
-- woven belts or with a belt b for its long-handed inserters has columns of its own west of belt a (see
-- `place_beside_belt_a`).
---@param columns bpgen.Column[]
---@param start? integer
function column_tree.place_across(columns, start)
  local cursor = start or 0
  for _, column in ipairs(columns) do
    if column.kind == "raw" then
      column.x_source = cursor + 1
      cursor = cursor + 2
    else
      local x0 = place_beside_belt_a(column, cursor)
      column.x0 = x0
      column.x_source = x0 + assert(column.block, "rows: a column that is not a raw item has no block").product_column
      cursor = east_edge(column)
    end
  end
end

-- The starts of the belts of raw items of a block made apart.
---@param column bpgen.Column  a block made apart
---@return bpgen.EntryStart[]
function column_tree.belt_starts_of(column)
  local belts = {}
  for _, start in ipairs(column.starts or {}) do
    if start.belt then
      belts[#belts + 1] = start
    end
  end
  table.sort(belts, function(first, second) return first.x < second.x end)
  return belts
end

-- The rows that have an entity of one tile named `name` in a tile column of a block, in the frame of its entities (the block's own,
-- or the blueprint's once the block is placed).
---@param block bpgen.Block
---@param name string
---@param x integer
---@return table<integer, true>
local function rows_with(block, name, x)
  local found = {}
  for _, entity in ipairs(block.entities) do
    local tile = grid.top_left_tile(entity.position)
    if entity.name == name and tile.x == x then
      found[tile.y] = true
    end
  end
  return found
end

-- The rows that have a plain pipe in a tile column of a block (see `rows_with`).
---@param block bpgen.Block
---@param names bpgen.SharedNames
---@param x integer
---@return table<integer, true>
function column_tree.pipe_rows(block, names, x)
  local found = rows_with(block, shared_names.required(names, "pipe"), x)
  assert(next(found), "rows: there is no pipe in the column a block sends its fluid by, or the trunk of the pipes of the column that takes it")
  return found
end

-- The rows where the underground pipes of a column that draws from the pipe of a block start, in a tile column (see `rows_with`).
---@param block bpgen.Block
---@param names bpgen.SharedNames
---@param x integer
---@return table<integer, true>
function column_tree.tap_rows(block, names, x)
  local found = rows_with(block, shared_names.required(names, "pipe_to_ground"), x)
  assert(next(found), "rows: a column that draws from the pipe of a block has no underground pipe beside it")
  return found
end

-- The first and the last of a set of rows.
---@param set table<integer, true>
---@return integer first
---@return integer last
local function span_of(set)
  local first, last = math.huge, -math.huge
  for row in pairs(set) do
    first, last = math.min(first, row), math.max(last, row)
  end
  return first --[[@as integer]], last --[[@as integer]] -- the sets are never empty (`pipe_rows` and `tap_rows` stop on one)
end

---@param column bpgen.Column
---@param by integer
local function push_down(column, by)
  local placed = column_tree.placed(column)
  placed.top, placed.bottom = placed.top + by, assert(placed.bottom, "rows: the column has no bottom row yet") + by
end

-- Moves the column that takes a fluid from a block, or the block, down until the pipe the block sends the fluid out by and the trunk of the pipes
-- of the column have a row in common (the machines of the column can be fewer than the pipe is long), so that the pipes can be joined.
---@param column bpgen.Column  a final column with a `supplier_column`, both with their first rows
---@param names bpgen.SharedNames
local function align_with_supplier(column, names)
  local final = column_tree.placed(column)
  local supplier = column_tree.placed(column.supplier_column --[[@as bpgen.Column]])
  local pipe_trunk = assert(final.block.pipe_trunk, "rows: the column that takes a fluid has no trunk of pipes")
  local trunk_first, trunk_last = span_of(column_tree.pipe_rows(final.block, names, pipe_trunk.column))
  local out_first, out_last = span_of(column_tree.pipe_rows(supplier.block, names, supplier.block.product_column))
  local pipe_below = supplier.top + out_first - (final.top + trunk_last)
  local trunk_below = final.top + trunk_first - (supplier.top + out_last)
  if pipe_below > 0 then
    push_down(column, pipe_below)
  elseif trunk_below > 0 then
    push_down(supplier, trunk_below)
  end
end

-- Moves a column that draws from the pipe of a block down until its first underground pipe stands beside that pipe: the pipe then
-- goes on down beside the rest of them (see `pipes_and_poles.add_supplier_links`).
---@param column bpgen.Column  a final column with a `supplier_column` and `block.pipe_taps`, both with their first rows
---@param names bpgen.SharedNames
local function align_beside_pipe(column, names)
  local final = column_tree.placed(column)
  local supplier = column_tree.placed(column.supplier_column --[[@as bpgen.Column]])
  local pipe_taps = assert(final.block.pipe_taps, "rows: the column has no column of taps beside the pipe")
  local first_tap = span_of(column_tree.tap_rows(final.block, names, pipe_taps))
  local first_out = span_of(column_tree.pipe_rows(supplier.block, names, supplier.block.product_column))
  local above = supplier.top + first_out - (final.top + first_tap)
  if above > 0 then
    push_down(column, above)
  end
end

-- Aligns every column that takes a fluid from a block with that block (see `align_beside_pipe` and `align_with_supplier`).
---@param columns bpgen.Column[]  with their first rows
---@param names bpgen.SharedNames
function column_tree.align_suppliers(columns, names)
  for _, column in ipairs(columns) do
    if column.supplier_column then
      local align = column_tree.placed(column).block.pipe_taps and align_beside_pipe or align_with_supplier
      align(column, names)
    end
  end
end

-- Adds the entities of a block to `entities`, numbered after the ones already there.
-- The wires of the block name its own numbers, which move along with them.
---@param entities bpgen.Entity[]
---@param block bpgen.Block
local function absorb(entities, block)
  local offset = #entities
  for _, entity in ipairs(block.entities) do
    entity.entity_number = entity.entity_number + offset
    for _, wire in ipairs(entity.wires or {}) do
      wire[1] = wire[1] + offset
      wire[3] = wire[3] + offset
    end
    entities[#entities + 1] = entity
  end
end

-- The belt of a final column that feeds its machines runs north, towards the top of the blueprint,
-- where the products arrive from the bottom.
---@param column bpgen.Column  a final column, placed
---@param names bpgen.SharedNames
local function face_north(column, names)
  local final = column_tree.placed(column)
  for _, entity in ipairs(final.block.entities) do
    if belt_names.is_belt(names, entity.name) and grid.top_left_tile(entity.position).x == final.x0 then
      entity.direction = north
    end
  end
end

-- Moves the block of every column to its place and adds its entities.
---@param entities bpgen.Entity[]
---@param columns bpgen.Column[]
---@param names bpgen.SharedNames
function column_tree.place_blocks(entities, columns, names)
  for _, column in ipairs(columns) do
    if column.block then
      local placed = column_tree.placed(column)
      for _, entity in ipairs(placed.block.entities) do
        entity.position.x = entity.position.x + placed.x0
        entity.position.y = entity.position.y + placed.top
      end
      if column.kind == "final" and not column.woven then
        face_north(column, names)
      end
      absorb(entities, placed.block)
    end
  end
end

column_tree.column_of = column_of -- the other modules of the rows ask it too

return column_tree
