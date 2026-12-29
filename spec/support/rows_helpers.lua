-- spec/support/rows_helpers.lua
-- What the specs of the rows share (spec/layout/rows_spec.lua and spec/layout/rows/): small trees of stages, and lookups in the result.
-- Positions are TILES read off the diagrams in the small trees below (the top-left tile an entity covers, y growing down; see
-- scripts/core/grid.lua).

local builders = require("spec.support.builders")
local grid = require("scripts.core.grid")
local rows = require("scripts.layout.rows")
local NAMES = builders.NAMES

local helpers = {}

-- The most tiles the underground belt spans in the design that brings in one belt of each material (the basic one's).
local UNDERGROUND_REACH = 5

-- The blueprint for `root` in the design that brings in one belt of each material, with a basic belt (450 items a
-- minute on a lane): its entities and the belts that come in, from the top down.
local function build_pure(root, names)
  return rows.build_pure(root, names or NAMES, {lane_items_per_minute = 450, underground_reach = UNDERGROUND_REACH})
end

-- The ore each furnace smelts, for the feed of the design that brings in one belt of each material.
local ORES = {["iron-furnace"] = "iron-ore", ["copper-furnace"] = "copper-ore", ["brick-furnace"] = "stone"}

-- What a column of `count` furnaces takes from the belts that come in: some ore on one lane and some coal on the other.
-- (`rows.build`, the original design, ignores it.)
local function furnace_feed(machine, count)
  return {items = {{name = ORES[machine], amount = 20 * count}, {name = "coal", amount = 2 * count}}}
end

-- A column of 2 x 2 furnaces, one inserter on each side, or of 3 x 3 assemblers.
local function furnaces(machine, count)
  return {
    machine_count = count, machine = machine, shape = {machine_size = 2, input_inserters = 1, output_inserters = 1},
    suppliers = {}, feed = furnace_feed(machine, count),
  }
end

-- Furnaces with an inserter on every tile of their input side, which leaves no tile for a pole there: the column
-- gets a row of poles above its first furnace, and its belts start one row lower.
local function crowded_furnaces(machine, count)
  return {
    machine_count = count, machine = machine, shape = {machine_size = 2, input_inserters = 2, output_inserters = 1},
    suppliers = {}, feed = furnace_feed(machine, count),
  }
end

-- The belt of wood that goes with made ingredients: a raw item that no furnace smelts.
local function wood_supplier(per_minute)
  return {raw_item = "wood", feed = {items = {{name = "wood", amount = per_minute or 30}}}}
end

local function assemblers(machine, count, input_inserters, output_inserters, suppliers)
  return {
    machine_count = count, machine = machine,
    shape = {machine_size = 3, input_inserters = input_inserters, output_inserters = output_inserters},
    suppliers = suppliers or {},
  }
end

-- An assembler whose machines take from two or three woven belts (see scripts/layout/weave.lua), with the inserters on each belt
-- that `counts` says, by belt. The belt each supplier rides is its `belt` ("a" when it has none). `machine` says which
-- assembler it is, for the tracer.
local function woven_assembler(count, counts, suppliers, machine)
  local total = 0
  for _, inserters in pairs(counts) do
    total = total + inserters
  end
  return {
    machine_count = count, machine = machine or "gadget-assembler",
    shape = {machine_size = 3, input_inserters = total, input_belts = counts, output_inserters = 1},
    suppliers = suppliers,
  }
end

-- An assembler whose machines take a fluid through a pipe in the middle row of their input side (see scripts/layout.lua): from one
-- belt with `inserters` inserters (belts nil), or with one inserter on each of two woven belts (`belts` {a = 1, b = 1}).
local function fluid_assembler(machine, count, inserters, belts, suppliers)
  return {
    machine_count = count, machine = machine,
    shape = {machine_size = 3, input_inserters = inserters, input_belts = belts, output_inserters = 1, fluid_input = true},
    suppliers = suppliers,
  }
end

-- An assembler whose machines each have a plain inserter and a long-handed one (in the row under it), for a blueprint that
-- cannot weave its belts. The plain inserter takes from belt a, the input belt next to the inserters; the long-handed one
-- from belt b, one column further west. `machine` says which assembler it is, for the tracer.
local function gadget_assembler(count, suppliers, machine)
  return {
    machine_count = count, machine = machine or "gadget-assembler",
    shape = {machine_size = 3, input_inserters = 1, long_inserters = 1, output_inserters = 1},
    suppliers = suppliers,
  }
end

-- A column of machines of 9 x 9 that keep what they make (the rocket silo): each has a plain inserter and a long-handed one on its input side, as the
-- column of a blueprint that cannot weave its belts, and no output inserter, so the column has no output belt. `machine` says which machine it is, for
-- the tracer.
local function silo(count, suppliers, machine)
  return {
    machine_count = count, machine = machine or "silo",
    shape = {machine_size = 9, input_inserters = 1, long_inserters = 1, output_inserters = 0},
    suppliers = suppliers,
  }
end

-- The same column of silos for a blueprint that can weave its belts: a plain inserter for each of the two woven belts, in the three rows of the
-- pattern of the weave (scripts/layout/weave.lua), whatever the other rows of the machines show.
local function woven_silo(count, suppliers, machine)
  return {
    machine_count = count, machine = machine or "silo",
    shape = {machine_size = 9, input_inserters = 2, input_belts = {a = 1, b = 1}, output_inserters = 0},
    suppliers = suppliers,
  }
end

-- The same column, said to ride `belt`.
local function on_belt(stage, belt)
  stage.belt = belt
  return stage
end

local function tile_of(entity, size)
  return grid.top_left_tile(entity.position, size, size)
end

local function named_entity_at(entities, name, x, y, size)
  for _, entity in ipairs(entities) do
    local tile = tile_of(entity, size)
    if entity.name == name and tile.x == x and tile.y == y then
      return entity
    end
  end
end

-- The belts inside a box of tiles as "x,y direction", row by row from the west.
local function belts_in(entities, first_column, first_row, last_column, last_row)
  local found = {}
  for _, entity in ipairs(entities) do
    local tile = tile_of(entity, 1)
    if entity.name == NAMES.belt and tile.x >= first_column and tile.x <= last_column and tile.y >= first_row and tile.y <= last_row then
      found[#found + 1] = {x = tile.x, y = tile.y, text = tile.x .. "," .. tile.y .. " " .. entity.direction}
    end
  end
  table.sort(found, function(first, second)
    return first.y < second.y or (first.y == second.y and first.x < second.x)
  end)
  local texts = {}
  for index, belt in ipairs(found) do
    texts[index] = belt.text
  end
  return texts
end

helpers.UNDERGROUND_REACH = UNDERGROUND_REACH
helpers.build_pure = build_pure
helpers.furnaces = furnaces
helpers.crowded_furnaces = crowded_furnaces
helpers.wood_supplier = wood_supplier
helpers.assemblers = assemblers
helpers.woven_assembler = woven_assembler
helpers.fluid_assembler = fluid_assembler
helpers.gadget_assembler = gadget_assembler
helpers.silo = silo
helpers.woven_silo = woven_silo
helpers.on_belt = on_belt
helpers.tile_of = tile_of
helpers.named_entity_at = named_entity_at
helpers.belts_in = belts_in

return helpers
