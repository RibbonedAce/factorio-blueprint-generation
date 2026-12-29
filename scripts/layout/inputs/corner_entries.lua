-- scripts/layout/inputs/corner_entries.lua
-- Brings the start of everything the player connects to the top left corner, where the belts they bring in start: each pipe or belt
-- goes up from the tile it starts at, above the blueprint, and west along a row of its own to the west edge, where its end is open
-- to the west and the player joins it (as the water inlet of the concrete columns does, see scripts/layout/rows.lua). Pure, like
-- scripts/layout/plants/fluid_row.lua.
--
-- The rows are ROWS_APART rows apart, so that no two touch (two fluids would mix, and the panels need room), the one that starts
-- furthest west on the row nearest the blueprint and the one furthest east on the top row, as the belts of raw items have it, so that
-- none crosses another. Drawn for a pipe and a belt that start at the columns 1 and 5 of a blueprint (= a pipe, > and v a belt, o the
-- entry, whose open end is west):
--
--   o>>>>v            row -4: the entry of the belt that starts at the column 5
--   . . . v
--   . . . v
--   o=. . v           row -1: the entry of the pipe that starts at the column 1
--   . = . . v         row 0 and below: the blueprint, with its pipe and belt starting here
--
-- Two pipes of one fluid that start at different columns are one entry (`joins`): the pipe of the one that starts furthest east goes up to
-- the row and west along it to the edge, as above, and the other goes up to the same row and joins it there, so that the player brings the
-- fluid once and it divides itself, as pipes do (there is no splitter to build). The entry is on the row that its furthest start has:
--
--   o=======          row -4: the entry that joins the pipes that start at the columns 3 and 7
--   ...=...=
--   ...=...=
--   o=.=...=          row -1: the entry of the pipe that starts at the column 1, west of both
--   .=.=...=          row 0 and below: the blueprint, with the three pipes starting here
--
-- Another entry may start between two of its starts. The leg of the western one then has to cross the row of that entry, and goes under
-- it with an underground pipe, from the tile before the row to the tile after it:
--
--   o=======          row -4: the entry that joins the pipes that start at the columns 3 and 7
--   ...=...=
--   ...u...=
--   o=====.=          row -1: the entry of the pipe that starts at the column 5
--   ...u.=.=          row 0 and below: the blueprint, with the three pipes starting here
--   ...=.=.=
--
-- A blueprint with belts across the way of a pipe (the band that divides the belts that come in, see scripts/layout/inputs/inputs.lua, which the pipes
-- come down through from above) gives `taken`, the tiles that are in use: a pipe goes under a run of them with an underground pipe, one
-- tile before the run and one after it (`u` is the end of an underground pipe), and the entries come in above the first row of the blueprint
-- as `top` says. The belts of the band are drawn here as `-`:
--
--   o=======v         row -4
--   . . . . =
--   . . . . u         the tile before the belts
--   - - - - -         the belts that the pipe goes under
--   . . . . u         the tile after them
--   . . . . =
--
-- The game stops the flow of a run of pipes that spans too far (`longest`). A row that would make such a run
-- is broken by a pump facing east, in two tiles where no leg comes down, with its pole in the row above (P is the pole, pp the pump):
--
--   . . . P . . . .   row -2
--   o=====pp=======   row -1: the run west of the pump and the run east of it are counted apart
--
-- The panels that tell what each entry is are put beside them (scripts/layout/finishing/labels.lua).

local constants = require("scripts.core.constants")
local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")

local corner_entries = {}

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

local ROWS_APART = 3

-- The tile where a pipe or a belt starts (a pipe opens to the north, a belt runs south), what it is made of, and a key the caller
-- gives it to find the entry again.
---@class bpgen.EntryStart
---@field key string
---@field x integer
---@field y integer
---@field name string  prototype name of the pipe or the belt
---@field belt? boolean  a belt: the tiles run east along the row and south down the column, where a pipe has no direction
---@field fluid? string  of a pipe: the fluid it brings, which the blocks of a blueprint made of several (see scripts/layout/rows.lua) use to bring a fluid in once, however many take it
---@field feed? bpgen.Feed  of a belt of raw items that the band of scripts/layout/inputs/shared_band.lua brings down: what it takes a minute; the band draws the belt as far as its first tile, so `corner_entries` is not asked for it
---@field joins? string  of a pipe: the key of the start of another pipe, of the same fluid, whose entry this one joins (see the head of this file)
---@field spread? {first: integer, last: integer}  of a pipe: the first and the last tile column of the pipes joined to it, when they reach beyond its own column (see scripts/layout/rows/pipe_spread.lua)

-- The tiles of a run of an entry, from `first` to `last` along the column or the row `across`, going the way given (nothing for a pipe).
---@param entities bpgen.Entity[]
---@param start bpgen.EntryStart
---@param run {along: "column"|"row", across: integer, first: integer, last: integer, direction?: defines.direction}
local function add_run(entities, start, run)
  for at = run.first, run.last do
    local tile = run.along == "column" and {x = run.across, y = at} or {x = at, y = run.across}
    entity_list.append(entities, {name = start.name, position = grid.position(tile.x, tile.y), direction = run.direction})
  end
end

-- What a run of an entry is asked for.
---@class bpgen.EntryOptions
---@field top? integer  the first row of the blueprint: the entries come in above it (the top row of the starts by default)
---@field west? integer  the column of the west edge of the blueprint, where the entries open to the west (0 by default)
---@field taken? table<number, true>  the tiles in use, as `grid.key`s: a pipe goes under them
---@field pipe_to_ground? string  the prototype name of the underground pipe, when `taken` is given
---@field pump? string  the prototype name of a pump: each pipe entry then starts with a pump facing east, in the two tiles west of the west edge, which the player's pipe feeds, so that the long pipe that brings the fluid in has its flow divided from the others'; needs `pole`
---@field pole? string  the prototype name of the pole that powers the pump of each entry, in the row under it (the panel that tells what the entry is goes above)
---@field longest? integer  how many tiles across a run of pipes may span: a row of a pipe that would span more is broken by pumps, which need `pump` and `pole` (none without it)

-- The last row of the run of taken tiles that starts at the row `from`, in the column `x` down to the row `last`. Taken tiles with one free tile
-- between them are one run: an underground pipe comes out of the ground on a tile that no taken tile follows, which a pipe would have to continue on.
---@param taken table<number, true>
---@param x integer
---@param from integer  a taken row
---@param last integer  the last row of the pipe
---@return integer
local function end_of_run(taken, x, from, last)
  local after = from
  while taken[grid.key(x, after + 1)] or (after + 2 <= last and taken[grid.key(x, after + 2)]) do
    after = after + 1
  end
  return after
end

-- A pipe down the tile column of `start`, from row `first` to row `last`: plain pipes, and where tiles are taken an underground pipe from the tile
-- before them to the tile after them.
---@param entities bpgen.Entity[]
---@param start {x: integer, name: string}  the column, and the prototype name of the pipe
---@param first integer
---@param last integer
---@param options bpgen.EntryOptions
function corner_entries.add_pipe_column(entities, start, first, last, options)
  local taken, row = options.taken or {}, first
  local function add(name, at, direction)
    assert(not taken[grid.key(start.x, at)] and at >= first and at <= last, "corner_entries: a pipe has no free tile to come out of the ground at")
    entity_list.append(entities, {name = name, position = grid.position(start.x, at), direction = direction})
  end
  while row <= last do
    if taken[grid.key(start.x, row + 1)] and row + 1 <= last then
      local after = end_of_run(taken, start.x, row + 1, last)
      assert(after + 1 - row < constants.PIPE_REACH, "corner_entries: a pipe has to pass under more belts than an underground pipe spans")
      add(assert(options.pipe_to_ground, "corner_entries: no underground pipe for a pipe that crosses belts or pipes"), row, north)
      add(options.pipe_to_ground, after + 1, south)
      row = after + 2
    else
      add(start.name, row)
      row = row + 1
    end
  end
end

-- The row of an entry, from the west edge to the column of its far start, broken by a pump at each column of `breaks`, two tiles each.
---@param entities bpgen.Entity[]
---@param start bpgen.EntryStart
---@param row integer
---@param options bpgen.EntryOptions
---@param breaks integer[]  from the west
---@return bpgen.Entity[] poles  of those pumps
local function add_row(entities, start, row, options, breaks)
  local first, pole_list = options.west or 0, {}
  local direction = start.belt and east or nil
  for _, at in ipairs(breaks) do
    add_run(entities, start, {along = "row", across = row, first = first, last = at - 1, direction = direction})
    local pump = assert(options.pump, "corner_entries: a row that is broken by a pump has no pump to break it with")
    local pole = assert(options.pole, "corner_entries: a row that is broken by a pump has no pole for it")
    entity_list.append(entities, {name = pump, position = grid.position(at, row, 2, 1), direction = east})
    pole_list[#pole_list + 1] = entity_list.append(entities, {name = pole, position = grid.position(at, row - 1)})
    first = at + 2
  end
  add_run(entities, start, {along = "row", across = row, first = first, last = start.x - 1, direction = direction})
  return pole_list
end

-- The tiles of one entry: up from the tile where it starts to the row, and west along it to the edge.
---@param entities bpgen.Entity[]
---@param start bpgen.EntryStart
---@param row integer
---@param options bpgen.EntryOptions
---@param breaks integer[]  where pumps break the row (see `break_columns`)
---@return bpgen.Entity|nil pole  of the pump at the west end
---@return bpgen.Entity[] break_poles  of the pumps along the row
local function add_line(entities, start, row, options, breaks)
  if start.belt then
    add_run(entities, start, {along = "column", across = start.x, first = row, last = start.y - 1, direction = south})
  else
    corner_entries.add_pipe_column(entities, start, row, start.y - 1, options)
  end
  local west, pole = options.west or 0, nil
  if options.pump and not start.belt then
    assert(options.pole, "corner_entries: a pump needs a pole")
    entity_list.append(entities, {name = options.pump, position = grid.position(west - 2, row, 2, 1), direction = east}) -- west of the edge: the pipe runs to its east end
    pole = entity_list.append(entities, {name = options.pole, position = grid.position(west - 2, row + 1)})
  end
  return pole, add_row(entities, start, row, options, breaks)
end

-- One entry: the starts that come in as one, the one the others join first.
---@class bpgen.Entry
---@field starts bpgen.EntryStart[]  the first is the one the others join, the others follow in the order they were given
---@field far bpgen.EntryStart  the start furthest east: the row of the entry is by its column

-- The start an entry is named for: the first, which the others join.
---@param entry bpgen.Entry
---@return bpgen.EntryStart
local function lead_of(entry)
  return (assert(entry.starts[1], "corner_entries: an entry has a start"))
end

-- The starts as entries: each start that joins none is an entry, with the starts that join it.
---@param starts bpgen.EntryStart[]
---@return bpgen.Entry[]
local function entries_of(starts)
  ---@type table<string, bpgen.Entry>
  local by_key = {}
  ---@type bpgen.Entry[]
  local entries = {}
  for _, start in ipairs(starts) do
    if not start.joins then
      by_key[start.key] = {starts = {start}, far = start}
      entries[#entries + 1] = by_key[start.key]
    end
  end
  for _, start in ipairs(starts) do
    if start.joins then
      local entry = assert(by_key[start.joins], "corner_entries: a start joins the entry of a start that is not there")
      assert(not (start.belt or lead_of(entry).belt), "corner_entries: only pipes join each other")
      entry.starts[#entry.starts + 1] = start
      entry.far = start.x > entry.far.x and start or entry.far
    end
  end
  return entries
end

-- The columns of the legs. Stops when two starts are in the same one, whose legs would be on top of each other.
---@param starts bpgen.EntryStart[]
---@return table<integer, true>
local function leg_columns(starts)
  local columns = {}
  for _, start in ipairs(starts) do
    assert(not columns[start.x], "corner_entries: two starts are in the same column")
    columns[start.x] = true
  end
  return columns
end

-- The first and the last tile column that the pipes of a start reach.
---@param start bpgen.EntryStart
---@return integer first
---@return integer last
local function spread_of(start)
  if start.spread then
    return start.spread.first, start.spread.last
  end
  return start.x, start.x
end

-- How many tiles across the run of the row of an entry spans from the column `from` up to the column `before`, with the pipes of the legs
-- that come down from that part of it.
---@param entry bpgen.Entry
---@param from integer
---@param before integer  the column after the far start for the whole row from `from`
---@return integer
local function reach_of(entry, from, before)
  local first, last = from, before - 1
  for _, leg in ipairs(entry.starts) do
    if leg.x >= from and leg.x < before then
      local west, east = spread_of(leg)
      first, last = math.min(first, west), math.max(last, east)
    end
  end
  return last - first + 1
end

-- Where a pump breaks the row of an entry whose run from the column `from` is too long: as far east as the run before the pump allows, in
-- two tiles where no leg comes down (the pole takes the one above the first).
---@param entry bpgen.Entry
---@param from integer
---@param legs table<integer, true>  the columns of every leg
---@param longest integer
---@return integer
local function place_of_pump(entry, from, legs, longest)
  for at = entry.far.x - 3, from + 1, -1 do -- a plain pipe stays on each side of the pump
    if not (legs[at] or legs[at + 1]) and reach_of(entry, from, at) <= longest then
      return at
    end
  end
  error("corner_entries: no place for a pump in a run of pipes too long to carry its fluid")
end

-- The columns where pumps break the row of an entry, from the west, so that no run of its pipes spans more than `options.longest` tiles
-- (none without it, or for a belt).
---@param entry bpgen.Entry
---@param legs table<integer, true>  the columns of every leg
---@param options bpgen.EntryOptions
---@return integer[]
local function break_columns(entry, legs, options)
  local breaks, from, longest = {}, options.west or 0, options.longest
  if not longest or lead_of(entry).belt then
    return breaks
  end
  while reach_of(entry, from, entry.far.x + 1) > longest do
    local at = place_of_pump(entry, from, legs, longest)
    breaks[#breaks + 1] = at
    from = at + 2
  end
  return breaks
end

-- What `corner_entries.add` gives of an entry on the row `row`: where it comes in, and the poles of its pumps.
---@param entry bpgen.Entry
---@param row integer
---@param pole bpgen.Entity|nil  of the pump at the west end
---@param break_poles bpgen.Entity[]  of the pumps along the row
---@param options bpgen.EntryOptions
---@return {key: string, x: integer, y: integer, pole?: bpgen.Entity, break_poles?: bpgen.Entity[]}
local function record_of(entry, row, pole, break_poles, options)
  return {
    key = lead_of(entry).key, x = pole and (options.west or 0) - 2 or 0, y = row, pole = pole,
    break_poles = break_poles[1] and break_poles or nil,
  }
end

-- What the leg down to `start`, one of an entry that does not make its row, has to go under: the tiles in use, and the rows of the
-- entries it crosses. Those are under the row of its entry, since their furthest start is west of the entry's, and they run east up to
-- that start, so the leg crosses the ones whose furthest start is east of its column.
---@param ordered bpgen.Entry[]  from the row nearest the blueprint
---@param index integer  of the entry of `start`
---@param start bpgen.EntryStart
---@param options bpgen.EntryOptions
---@param row_of fun(index: integer): integer
---@return bpgen.EntryOptions
local function under_crossed_rows(ordered, index, start, options, row_of)
  local taken = options.taken and setmetatable({}, {__index = options.taken}) or {} -- the tiles in use, and over them the rows crossed (not a copy of the tiles)
  for below = 1, index - 1 do
    if assert(ordered[below], "corner_entries: an entry is under the one of the start").far.x > start.x then
      taken[grid.key(start.x, row_of(below))] = true
    end
  end
  ---@type table<string, any>
  local leg = {}
  for key, value in pairs(options) do
    leg[key] = value
  end
  leg.taken = taken
  return leg --[[@as bpgen.EntryOptions]]
end

-- The first row of the blueprint: the one the options give, or the top row of the starts.
---@param starts bpgen.EntryStart[]
---@param options bpgen.EntryOptions
---@return integer
local function first_row_of(starts, options)
  if options.top then
    return options.top
  end
  local top = math.huge
  for _, start in ipairs(starts) do
    top = math.min(top, start.y)
  end
  return top --[[@as integer]] -- the least of the rows of the starts, which are whole
end

-- The pipes and belts of the entries of `starts`, appended to `entities`. Gives the entry of each, at the west edge, in the order of the
-- entries from the west: the key is that of the start the others join, when there are several.
---@param entities bpgen.Entity[]
---@param starts bpgen.EntryStart[]
---@param options? bpgen.EntryOptions
---@return {key: string, x: integer, y: integer, pole?: bpgen.Entity, break_poles?: bpgen.Entity[]}[] entries  `x` is 0 and `y` the row of the entry; `pole` powers the pump of an entry that has one, `break_poles` those along its row
function corner_entries.add(entities, starts, options)
  options = options or {}
  local ordered = entries_of(starts)
  local legs = leg_columns(starts)
  table.sort(ordered, function(first, second) return first.far.x < second.far.x end)
  local top = first_row_of(starts, options)
  local function row_of(index) return top - 1 - ROWS_APART * (index - 1) end
  local entries = {}
  for index, entry in ipairs(ordered) do
    local row = row_of(index)
    local pole, break_poles = add_line(entities, entry.far, row, options, break_columns(entry, legs, options))
    for _, start in ipairs(entry.starts) do
      if start ~= entry.far then
        corner_entries.add_pipe_column(entities, start, row + 1, start.y - 1, under_crossed_rows(ordered, index, start, options, row_of))
      end
    end
    entries[index] = record_of(entry, row, pole, break_poles, options)
  end
  return entries
end

-- The poles of the pumps of some entries (those that have one), the ones at the west end and the ones along the rows.
---@param entries {pole?: bpgen.Entity, break_poles?: bpgen.Entity[]}[]
---@return bpgen.Entity[]
function corner_entries.poles_of(entries)
  local found = {}
  for _, entry in ipairs(entries) do
    found[#found + 1] = entry.pole
    for _, pole in ipairs(entry.break_poles or {}) do
      found[#found + 1] = pole
    end
  end
  return found
end

return corner_entries
