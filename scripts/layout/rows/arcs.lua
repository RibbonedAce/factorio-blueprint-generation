-- scripts/layout/rows/arcs.lua
-- The belts that take the products between the columns of a row: the row of each arc, the lane gadget and the belts that go up into the final
-- columns, with the belt tiles themselves. Part of the rows (scripts/layout/rows.lua).

local belt_names = require("scripts.generator.belts.names")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")

local arcs = {}

local north, east, south = defines.direction.north, defines.direction.east, defines.direction.south

-- The input belts a final column can have, in the order their entities are drawn, which numbers them.
local BELTS = {"a", "b", "c", "d"}

-- How a product reaches the belt of the column that eats it.
---@class bpgen.Arc
---@field head boolean  whether it is the first product of its belt, which the belt starts with
---@field gadget boolean  whether it goes through the lane gadget: a head that shares its belt with another product
---@field rows integer  how many rows it takes: 2 with the gadget, else 1
---@field joins? boolean  whether it is the second product of a belt, which comes down onto the arc of the head and has no rows of its own (`joins_head`)
---@field row integer  its first row, once assigned

---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param column integer
---@param row integer
---@param direction defines.direction
---@param tier? bpgen.BeltTierNames  the tier of the belt the tile is in (the blueprint's when nil)
function arcs.add_belt(entities, names, column, row, direction, tier)
  entity_list.append(entities, {name = (tier or names).belt, position = grid.position(column, row), direction = direction})
end

-- A run of belt tiles down one column, all running the same way (nothing when `last_row` is above `first_row`).
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param column integer
---@param first_row integer
---@param last_row integer
---@param direction defines.direction
---@param tier? bpgen.BeltTierNames
function arcs.add_run(entities, names, column, first_row, last_row, direction, tier)
  for row = first_row, last_row do
    arcs.add_belt(entities, names, column, row, direction, tier)
  end
end

-- A run of belt tiles east along one row.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param first_column integer
---@param last_column integer
---@param row integer
---@param tier? bpgen.BeltTierNames
function arcs.add_across(entities, names, first_column, last_column, row, tier)
  for column = first_column, last_column do
    arcs.add_belt(entities, names, column, row, east, tier)
  end
end

-- The last step of a column that makes an item: the last of its machines' steps, or the step a block made apart stands for; nil for a belt of a raw item.
---@param column bpgen.Column
---@return bpgen.StageLayout|nil
local function last_stage(column)
  local stages = column.stages
  if stages then
    return stages[#stages]
  end
  if column.kind == "plants" then
    return column.fed --[[@as bpgen.StageLayout|nil]] -- a block made apart stands for a step, not a belt of a raw item
  end
  return nil
end

-- The tier of the belt of a column's product, which the policy of the belts gave its last step (`bpgen.StageLayout.belt_tiers`): nil for the blueprint's, and for a
-- column that has no step of its own (a belt of a raw item).
---@param column bpgen.Column
---@return bpgen.BeltTier|nil
local function product_tier(column)
  local stage = last_stage(column)
  return stage and stage.belt_tiers and stage.belt_tiers.out or nil
end

-- The tier of the belt that carries the products of the columns of a final column that ride input belt `belt`: the belt that comes up to the machines carries all of
-- them (what one puts on a lane and what the others side-load onto the other), so it has the fastest of their tiers, and the blueprint's, which is the fastest, when any of
-- them has none of its own.
---@param final bpgen.Column
---@param belt "a"|"b"|"c"|"d"
---@return bpgen.BeltTier|nil
local function tier_of_belt(final, belt)
  ---@type bpgen.BeltTier|nil
  local fastest
  for _, child in ipairs(final.children) do
    if child.belt == belt then
      local tier = product_tier(child)
      if tier == nil then
        return nil
      end
      if fastest == nil or tier.speed > fastest.speed then
        fastest = tier
      end
    end
  end
  return fastest
end

-- The row where the product belt of a column starts, and the row of its last output.
---@param column bpgen.Column
---@return integer
local function output_start(column)
  if not column.block then
    return assert(column.raw_row, "rows: a column with no block has no row for its belt") + 1
  end
  return assert(column.top, "rows: the column has no row yet") + column.block.output_rows.first
end

---@param column bpgen.Column
---@return integer
local function output_end(column)
  if not column.block then
    return assert(column.raw_row, "rows: a column with no block has no row for its belt") + 1
  end
  return assert(column.top, "rows: the column has no row yet") + column.block.output_rows.last
end

-- The first row the arc of `child` can take: under its last output, under the final column that eats it
-- (the belt that takes the product up passes all its inserters), and under the columns it passes.
---@param child bpgen.Column
---@param final bpgen.Column
---@param columns bpgen.Column[]
---@return integer
local function lowest_arc_row(child, final, columns)
  local lowest = math.max(assert(final.bottom, "rows: the final column has no bottom row yet"), output_end(child) + 1) --[[@as integer]]
  for index = child.index + 1, final.index - 1 do
    local passed = columns[index] --[[@as bpgen.Column]] -- every index between the two columns is a column
    lowest = math.max(lowest, passed.bottom or 0) --[[@as integer]]
  end
  return lowest
end

-- Whether something of a block puts its items on the row right under the block: a belt that runs south, or the exit of an underground belt, in the
-- last row of the block. The belt between two steps of a chain stops at its last input inserter, which is in the last row of the block when the
-- column of that step is the tallest and its last machine is the second of a pair (its inserter is in its bottom row).
---@param column bpgen.Column  with a block
---@param names bpgen.SharedNames
---@return boolean
local function feeds_row_under(column, names)
  local block = assert(column.block, "rows: the column has no block")
  local last = block.height - 1
  for _, entity in ipairs(block.entities) do
    local puts_out = belt_names.is_belt(names, entity.name) or (belt_names.is_underground(names, entity.name) and entity.type == "output")
    if puts_out and entity.direction == south and grid.top_left_tile(entity.position).y == last then
      return true
    end
  end
  return false
end

-- Gives every column that has a block the first row an arc that passes under it may take: right under the block, or one row lower when a belt
-- of the block ends in its last row, which would feed the side of an arc right under it and put what it carries on a lane that carries
-- something else. Run once the columns have their rows, before the arcs are given theirs.
---@param columns bpgen.Column[]
---@param names bpgen.SharedNames
function arcs.mark_floors(columns, names)
  for _, column in ipairs(columns) do
    if column.block then
      column.arc_floor = assert(column.bottom, "rows: the column has no bottom row yet") + (feeds_row_under(column, names) and 1 or 0)
    end
  end
end

-- The first row the arc of `child` can take under the columns it passes, from their floors (see `arcs.mark_floors`).
---@param child bpgen.Column
---@param final bpgen.Column
---@param columns bpgen.Column[]
---@return integer
local function clear_of_belt_ends(child, final, columns)
  local lowest = 0
  for index = child.index + 1, final.index - 1 do
    local passed = columns[index] --[[@as bpgen.Column]] -- every index between the two columns is a column
    lowest = math.max(lowest, passed.arc_floor or 0)
  end
  return lowest
end

-- Whether the product of `children[index]` goes down onto the arc of the head of its belt instead of running an arc of its
-- own: it is the second product of a belt (the head stands right before it in the list, west of it, so no other arc lies
-- between their rows) and has machines to come down from. Its items are side-loaded onto the lane of the arc that the head's
-- gadget leaves free, the west lane of the belt that comes up, as they were when they joined at the final column.
---@param children bpgen.Column[]
---@param index integer
---@return boolean
local function joins_head(children, index)
  local child, head = children[index] --[[@as bpgen.Column]], children[index - 1]
  local arc = assert(child.arc, "rows: a column that a final column eats has no arc")
  return not arc.head and child.kind ~= "raw" and head ~= nil and head.belt == child.belt
end

-- The lowest row that the second product of the belt of `children[index]` asks of its arc, which it joins (`joins_head`); 0 when none joins it.
---@param final bpgen.Column
---@param columns bpgen.Column[]
---@param index integer
---@return integer
local function second_floor(final, columns, index)
  local second = final.children[index + 1]
  if second and joins_head(final.children, index + 1) then
    return lowest_arc_row(second, final, columns) + 1
  end
  return 0
end

-- Gives the second product of the belt of `children[index]`, when it joins the arc, the row of that arc and no rows of its own. Whether one joined.
---@param children bpgen.Column[]
---@param index integer
---@param arc bpgen.Arc
---@return boolean
local function give_second(children, index, arc)
  local second = children[index + 1]
  if not (second and joins_head(children, index + 1)) then
    return false
  end
  local second_arc = assert(second.arc, "rows: the second product of a belt has no arc")
  second_arc.row, second_arc.rows, second_arc.joins = arc.row, 0, true
  return true
end

-- Gives the arc of `children[index]` of a final column its row, from how deep the arcs east of it go (`deepest`), and returns how
-- deep they go now. The second product of a belt (`joins_head`) has no arc of its own, so it leaves `deepest` as it is.
---@param final bpgen.Column
---@param columns bpgen.Column[]
---@param depths integer[]  how deep the final columns inside each child go
---@param index integer
---@param deepest integer
---@return integer
local function place_arc(final, columns, depths, index, deepest)
  local children = final.children
  local depth = assert(depths[index], "rows: a child of a final column has no depth")
  if joins_head(children, index) then
    return math.max(deepest, depth) --[[@as integer]]
  end
  local child = children[index] --[[@as bpgen.Column]]
  local arc = assert(child.arc, "rows: a column that a final column eats has no arc")
  arc.row = math.max(deepest, lowest_arc_row(child, final, columns), clear_of_belt_ends(child, final, columns),
    second_floor(final, columns, index))
  local joined = give_second(final.children, index, arc)
  local below = joined and assert(depths[index + 1], "rows: the second product of a belt has no depth") or 0
  return math.max(arc.row + arc.rows, depth, deepest, below) --[[@as integer]]
end

-- Gives the arcs of the columns that a final column eats their rows, from the east: an arc runs
-- deeper than the arcs of the columns east of it and than everything inside them. The second product of a belt has no arc
-- of its own: it comes down onto the arc of its head (`joins_head`), which runs a row below where its own arc would have, so
-- that it does not pass right under the belts of the second's columns that end in their last row. Returns the
-- first row below all the arcs of this final column and of the final columns inside it.
---@param final bpgen.Column
---@param columns bpgen.Column[]
---@return integer
function arcs.assign_arcs(final, columns)
  local children, depths = final.children, {}
  for index, child in ipairs(children) do
    depths[index] = child.kind == "final" and arcs.assign_arcs(child, columns) or 0
  end
  local deepest = 0
  for index = #children, 1, -1 do
    deepest = place_arc(final, columns, depths, index, deepest)
  end
  return deepest
end

-- The tile row of the last tile of the input belt that a final column draws itself.
---@param final bpgen.Column
---@param names bpgen.SharedNames
---@return integer
local function input_belt_end(final, names)
  local last = -1
  for _, entity in ipairs(assert(final.block, "rows: the final column has no block").entities) do
    local tile = grid.top_left_tile(entity.position)
    if belt_names.is_belt(names, entity.name) and tile.x == final.x0 then
      last = math.max(last, tile.y) --[[@as integer]]
    end
  end
  return last
end

-- The lane gadget: the belt of the head goes one row past the row of its arc, east for two tiles and
-- north into the side of the arc, whose first two tiles are a stub and the tile it feeds.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param x integer  tile column of the belt coming down
---@param row integer  the row of the arc
---@param own bpgen.BeltTierNames|nil  the tier of the head's own belt, which goes round the gadget
---@param shared bpgen.BeltTierNames|nil  the tier of the arc, which carries the head's product and what is side-loaded onto it
local function add_gadget(entities, names, x, row, own, shared)
  arcs.add_belt(entities, names, x, row + 1, east, own)
  arcs.add_belt(entities, names, x + 1, row + 1, east, own)
  arcs.add_belt(entities, names, x + 2, row + 1, north, own)
  arcs.add_belt(entities, names, x + 1, row, east, shared)
  arcs.add_belt(entities, names, x + 2, row, east, shared)
end

-- The belt of a column from its last output down and east to the tile before `target`, the column of the belt that eats it. Its own belt down to the arc
-- has the tier of the column's product; the arc, which carries what the columns of the same belt side-load onto it as well, has `shared`.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param child bpgen.Column
---@param target integer
---@param shared bpgen.BeltTierNames|nil  the tier of the belt the column's product rides (see `tier_of_belt`)
local function add_arc(entities, names, child, target, shared)
  local arc = assert(child.arc, "rows: a column that a final column eats has no arc")
  local x, own = child.x_source, product_tier(child)
  if arc.gadget then
    arcs.add_run(entities, names, x, output_start(child), arc.row, south, own)
    add_gadget(entities, names, x, arc.row, own, shared)
    arcs.add_across(entities, names, x + 3, target - 1, arc.row, shared)
  elseif arc.joins then
    arcs.add_run(entities, names, x, output_start(child), arc.row - 1, south, own) -- the last tile feeds the side of the head's arc
  else
    arcs.add_run(entities, names, x, output_start(child), arc.row - 1, south, own)
    arcs.add_across(entities, names, x, target - 1, arc.row, own)
  end
end

-- The tile column of each input belt of a final column: belt a is the inner column, belts b, c and d are further west, in that order.
---@param final bpgen.Column
---@param belt "a"|"b"|"c"|"d"
---@return integer
local function column_of_belt(final, belt)
  if belt == "a" then
    return (assert(final.x0, "rows: the final column has no place across yet"))
  end
  return (assert(({b = final.x_b, c = final.x_c, d = final.x_d})[belt], "rows: the column has no belt " .. belt))
end

-- The row of the arc of the head of each belt of a final column, by belt.
---@param final bpgen.Column
---@return table<string, integer>
local function heads_of(final)
  local heads = {}
  for _, child in ipairs(final.children) do
    local arc = assert(child.arc, "rows: a column that a final column eats has no arc")
    if arc.head then
      heads[child.belt] = arc.row
    end
  end
  return heads
end

-- The belts that carry the products north to the machines, from the arc of their head up to where the final column's own
-- belts begin: the tile under the first tile of each woven belt; where the belts are not woven, the end of belt a, and
-- the first long-handed inserter for belt b.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param final bpgen.Column
local function add_risers(entities, names, final)
  local heads = heads_of(final)
  local block, top = assert(final.block, "rows: the final column has no block"), assert(final.top, "rows: the final column has no row yet")
  if final.woven then
    local trunk_rows = assert(block.trunk_rows, "rows: the block of woven belts has no rows for their trunks")
    for _, belt in ipairs(BELTS) do -- not `pairs(heads)`, whose order changes from run to run in plain Lua
      if heads[belt] then
        arcs.add_run(entities, names, column_of_belt(final, belt), top + trunk_rows[belt] + 1, heads[belt], north, tier_of_belt(final, belt))
      end
    end
    return
  end
  if heads.a then
    arcs.add_run(entities, names, column_of_belt(final, "a"), input_belt_end(final, names) + 1, heads.a, north, tier_of_belt(final, "a"))
  end
  if heads.b then
    local long_rows = assert(block.long_rows, "rows: the block has no rows for its long-handed inserters")
    arcs.add_run(entities, names, column_of_belt(final, "b"), top + long_rows.first, heads.b, north, tier_of_belt(final, "b"))
  end
end

-- The arcs and the belts that take the products up, of a final column and of the final columns inside it.
---@param entities bpgen.Entity[]
---@param names bpgen.SharedNames
---@param final bpgen.Column
function arcs.add_arcs(entities, names, final)
  for _, child in ipairs(final.children) do
    if child.kind == "final" then
      arcs.add_arcs(entities, names, child)
    end
    add_arc(entities, names, child, column_of_belt(final, child.belt), tier_of_belt(final, child.belt))
  end
  add_risers(entities, names, final)
end

return arcs
