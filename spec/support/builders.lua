-- spec/support/builders.lua
-- Helpers that build the plain data the tests need, so a test body only has to
-- spell out the values its assertions depend on.
--
-- The rule for using them: a value a test's expectation depends on is passed in
-- by the test itself (`a_catalog{pole_wire_reach = 7}`), never left to a default
-- that the reader cannot see. Defaults are only for things the test does not care about.

local grid = require("scripts.core.grid")

local builders = {}

-- The two poles a blueprint may be built with, as the base game has them: the name, how far from its centre the pole
-- powers and how long a wire it holds, in tiles. The generator takes the medium pole instead of the small one when it is
-- unlocked.
---@type table<"small"|"medium", {name: string, supply_distance: number, wire_distance: number}>
builders.POLES = {
  small = {name = "small-electric-pole", supply_distance = 2.5, wire_distance = 7.5},
  medium = {name = "medium-electric-pole", supply_distance = 3.5, wire_distance = 9},
}

-- The prototype names the layout is given, with the small pole. They are labels here, nothing more.
---@type bpgen.Names
builders.NAMES = {
  machine = "stone-furnace",
  belt = "transport-belt",
  inserter = "inserter",
  long_inserter = "long-handed-inserter",
  fast_inserter = "fast-inserter",
  bulk_inserter = "bulk-inserter",
  pole = builders.POLES.small.name,
  pole_supply_distance = builders.POLES.small.supply_distance,
  pole_wire_distance = builders.POLES.small.wire_distance,
  lamp = "small-lamp",
  panel = "display-panel",
  splitter = "splitter",
  underground = "underground-belt",
  pipe = "pipe",
  pipe_to_ground = "pipe-to-ground",
  pump = "pump",
  pipeline_tiles = 320,
}

-- `NAMES` with the medium electric pole in place of the small one.
---@return bpgen.Names
function builders.medium_pole_names()
  local names = {}
  for key, value in pairs(builders.NAMES) do
    names[key] = value
  end
  names.pole = builders.POLES.medium.name
  names.pole_supply_distance = builders.POLES.medium.supply_distance
  names.pole_wire_distance = builders.POLES.medium.wire_distance
  return names
end

-- `{name = "iron-ore", amount = 1}` written as `amount_of(1, "iron-ore")`.
---@param amount number
---@param name string
---@return bpgen.RecipeItem
function builders.amount_of(amount, name)
  return {name = name, amount = amount}
end

-- A product that is made with a chance, as the game's `probability`: `{name = "uranium-235", amount = 1, probability = 0.007}` written as
-- `chance_of(0.007, "uranium-235")`, for a recipe's `products` (see `a_recipe`).
---@param probability number  between 0 and 1
---@param name string
---@param amount? number  default 1
---@return bpgen.RecipeItem
function builders.chance_of(probability, name, amount)
  return {name = name, amount = amount or 1, probability = probability} --[[@as bpgen.RecipeItem]]
end

--------------------------------------------------------------------------------
-- Blueprint entities. Positions are given as TILES: the top-left tile the entity
-- covers (see scripts/core/grid.lua), so `furnace(2, 0)` covers tiles x 2 to 3 and
-- y 0 to 1. The entity's centre position, which Factorio wants, is worked out
-- for you. Entity numbers are added by `blueprint_of`. Fractions are allowed to
-- build entities that are NOT lined up with the grid: `inserter(0.75, 0, ...)`.
--------------------------------------------------------------------------------

local MACHINE_SIZE = 2

-- Belts default to running south, like the generated ones; pass a direction to change that.
---@param tile_x number
---@param tile_y number
---@param direction? defines.direction  default south
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.belt(tile_x, tile_y, direction)
  return {name = builders.NAMES.belt, position = grid.position(tile_x, tile_y), direction = direction or defines.direction.south}
end

---@param tile_x number
---@param tile_y number
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.furnace(tile_x, tile_y)
  return {name = builders.NAMES.machine, position = grid.position(tile_x, tile_y, MACHINE_SIZE, MACHINE_SIZE)}
end

---@param tile_x number
---@param tile_y number
---@param direction? defines.direction
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.inserter(tile_x, tile_y, direction)
  return {name = builders.NAMES.inserter, position = grid.position(tile_x, tile_y), direction = direction}
end

-- A fast inserter: like `inserter`, with a name of its own.
---@param tile_x number
---@param tile_y number
---@param direction? defines.direction
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.fast_inserter(tile_x, tile_y, direction)
  return {name = builders.NAMES.fast_inserter, position = grid.position(tile_x, tile_y), direction = direction}
end

-- A long-handed inserter: like `inserter`, but it picks up from and drops onto the tile two tiles away.
---@param tile_x number
---@param tile_y number
---@param direction? defines.direction
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.long_inserter(tile_x, tile_y, direction)
  return {name = builders.NAMES.long_inserter, position = grid.position(tile_x, tile_y), direction = direction}
end

-- A splitter: two tiles side by side across the way it faces, so `splitter(2, 0, east)` covers tiles (2, 0) and (2, 1),
-- and `splitter(2, 0, south)` covers (2, 0) and (3, 0). `tile_x`, `tile_y` is its top-left tile.
---@param tile_x number
---@param tile_y number
---@param direction defines.direction  the way it moves items
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.splitter(tile_x, tile_y, direction)
  local across_east_west = direction == defines.direction.east or direction == defines.direction.west
  local width, height = 2, 1
  if across_east_west then
    width, height = 1, 2
  end
  return {name = builders.NAMES.splitter, position = grid.position(tile_x, tile_y, width, height), direction = direction}
end

-- One end of an underground belt: `kind` is "input" for the entrance and "output" for the exit, `direction` the way
-- the belt moves items at both ends.
---@param tile_x number
---@param tile_y number
---@param direction defines.direction
---@param kind "input"|"output"
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.underground(tile_x, tile_y, direction, kind)
  return {name = builders.NAMES.underground, position = grid.position(tile_x, tile_y), direction = direction, type = kind}
end

-- A pipe: it joins the pipes, the ends of underground pipes and the fluid connections of machines on its four sides.
---@param tile_x number
---@param tile_y number
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.pipe(tile_x, tile_y)
  return {name = builders.NAMES.pipe, position = grid.position(tile_x, tile_y), direction = defines.direction.north}
end

-- One end of an underground pipe. `direction` is the side its opening faces, where it joins an ordinary pipe or a
-- machine; the underground pipe runs the other way, to the end that faces the opposite way.
---@param tile_x number
---@param tile_y number
---@param direction defines.direction  the side of the opening
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.pipe_to_ground(tile_x, tile_y, direction)
  return {name = builders.NAMES.pipe_to_ground, position = grid.position(tile_x, tile_y), direction = direction}
end

-- Poles can be given another prototype name, for tests that need a second kind of pole.
---@param tile_x number
---@param tile_y number
---@param name? string  another pole prototype name
---@return table  an entity without its number yet (see `blueprint_of`)
function builders.pole(tile_x, tile_y, name)
  return {name = name or builders.NAMES.pole, position = grid.position(tile_x, tile_y)}
end

-- Gives the entities of a list their numbers (1, 2, 3, ... in the order of the list) and gives the list back.
---@param list table[]  entities from the builders above
---@return bpgen.Entity[]
function builders.numbered(list)
  for index, entity in ipairs(list) do
    entity.entity_number = index
  end
  return list
end

-- Gives the entities their numbers (1, 2, 3, ... in the order passed) and
-- returns them as a list, the way a blueprint holds them.
---@param ... table  entities from the builders above
---@return bpgen.Entity[]
function builders.blueprint_of(...)
  return builders.numbered({...})
end

-- The entities of the list that have the name, in the order of the list.
---@param entities table[]
---@param name string
---@return table[]
function builders.entities_named(entities, name)
  local found = {}
  for _, entity in ipairs(entities) do
    if entity.name == name then
      found[#found + 1] = entity
    end
  end
  return found
end

-- The top left tiles of the machines called `name` that a beacon reaches, top to bottom: those whose body is within 3 tiles of its own, in both
-- directions (the area of 9 x 9 around it).
---@param entities table[]
---@param beacon table  the entity of the beacon
---@param name string  of the machines
---@return {x: integer, y: integer}[]
function builders.machines_reached(entities, beacon, name)
  local at, reached = grid.top_left_tile(beacon.position, 3, 3), {}
  for _, machine in ipairs(builders.entities_named(entities, name)) do
    local tile = grid.top_left_tile(machine.position, 3, 3)
    if tile.x <= at.x + 5 and tile.x + 2 >= at.x - 3 and tile.y <= at.y + 5 and tile.y + 2 >= at.y - 3 then
      reached[#reached + 1] = tile
    end
  end
  table.sort(reached, function(a, b) return a.y < b.y end)
  return reached
end

-- Copies of the entities in which each entity called `name` is called by the column it stands in, among the columns of such entities from the
-- west: `names[1]` for the first, `names[2]` for the second, and so on. The validator and the belt tracer know machines by name, and the furnaces of
-- a chain (the iron plates, then the steel plates) are all stone furnaces, one column each.
---@param entities table[]
---@param name string
---@param names string[]
---@param size integer  how many tiles across the entities called `name` cover
---@return table[]
function builders.named_by_column(entities, name, names, size)
  local columns, order = {}, {}
  for _, entity in ipairs(entities) do
    local x = entity.name == name and grid.top_left_tile(entity.position, size, size).x or nil
    if x and not columns[x] then
      columns[x], order[#order + 1] = true, x
    end
  end
  table.sort(order)
  local named_at = {}
  for index, x in ipairs(order) do
    named_at[x] = assert(names[index], "builders: there are more columns of " .. name .. " than names for them")
  end
  local copies = {}
  for index, entity in ipairs(entities) do
    copies[index] = {}
    for key, value in pairs(entity) do
      copies[index][key] = value
    end
    if entity.name == name then
      copies[index].name = named_at[grid.top_left_tile(entity.position, size, size).x]
    end
  end
  return copies
end

-- The items of the belts that come in, from the top of the blueprint down, as the message of a blueprint in the design with one belt of each material
-- lists them (`message[5]` is a text that joins the names of the items).
---@param message table
---@return string[]
function builders.belts_named(message)
  local names = {}
  for _, item in ipairs(message[5]) do
    local name = type(item) == "table" and tostring(item[1]):match("^item%-name%.(.+)$")
    names[#names + 1] = name or nil
  end
  return names
end

-- How many entities of the list have the name.
---@param entities table[]
---@param name string
---@return integer
function builders.count_named(entities, name)
  return #builders.entities_named(entities, name)
end

-- The rows of the belts in one tile column, in order.
---@param entities table[]
---@param column integer
---@return integer[]
function builders.belt_rows(entities, column)
  local rows = {}
  for _, belt in ipairs(builders.entities_named(entities, builders.NAMES.belt)) do
    local tile = grid.top_left_tile(belt.position)
    if tile.x == column then
      rows[#rows + 1] = tile.y
    end
  end
  table.sort(rows)
  return rows
end

-- The columns of the entities of one name, one tile each, in one tile row, in order.
---@param entities table[]
---@param name string
---@param row integer
---@return integer[]
function builders.columns_in_row(entities, name, row)
  local columns = {}
  for _, entity in ipairs(builders.entities_named(entities, name)) do
    local tile = grid.top_left_tile(entity.position)
    if tile.y == row then
      columns[#columns + 1] = tile.x
    end
  end
  table.sort(columns)
  return columns
end

-- The rows of the entities of one name, one tile each, in one tile column, in order.
---@param entities table[]
---@param name string
---@param column integer
---@return integer[]
function builders.rows_in_column(entities, name, column)
  local rows = {}
  for _, entity in ipairs(builders.entities_named(entities, name)) do
    local tile = grid.top_left_tile(entity.position)
    if tile.x == column then
      rows[#rows + 1] = tile.y
    end
  end
  table.sort(rows)
  return rows
end

-- The rows from the top of the blueprint (the row 0) down of the entities with the name, in a column, in order: what is in the blueprint
-- and not the pipes that bring the start of a pipe to the corner above it (see scripts/layout/inputs/corner_entries.lua).
---@param entities bpgen.Entity[]
---@param name string
---@param column integer
---@return integer[]
function builders.body_rows_in_column(entities, name, column)
  local rows = {}
  for _, row in ipairs(builders.rows_in_column(entities, name, column)) do
    if row >= 0 then
      rows[#rows + 1] = row
    end
  end
  return rows
end

-- The whole numbers from `first` to `last`.
---@param first integer
---@param last integer
---@return integer[]
function builders.range(first, last)
  local numbers = {}
  for number = first, last do
    numbers[#numbers + 1] = number
  end
  return numbers
end

-- The directions the belts of one tile column face, each once, in the order they are first met.
---@param entities table[]
---@param column integer
---@return defines.direction[]
function builders.belt_directions(entities, column)
  local directions, seen = {}, {}
  for _, belt in ipairs(builders.entities_named(entities, builders.NAMES.belt)) do
    if grid.top_left_tile(belt.position).x == column and not seen[belt.direction] then
      seen[belt.direction] = true
      directions[#directions + 1] = belt.direction
    end
  end
  return directions
end

-- A copy of `base` with the fields of `changes` put in it (plain values; no field of either is looked into). Without `changes`,
-- a plain copy.
---@param base table
---@param changes? table
---@return table
function builders.merged(base, changes)
  local copy = {}
  for key, value in pairs(base) do
    copy[key] = value
  end
  for key, value in pairs(changes or {}) do
    copy[key] = value
  end
  return copy
end

-- The shortest distance between two of the tiles, or infinity when there are fewer than two.
---@param tiles {x: number, y: number}[]
---@return number
function builders.closest_pair(tiles)
  local closest = math.huge
  for i = 1, #tiles - 1 do
    for j = i + 1, #tiles do
      closest = math.min(closest, math.sqrt((tiles[i].x - tiles[j].x) ^ 2 + (tiles[i].y - tiles[j].y) ^ 2))
    end
  end
  return closest
end

-- Runs `run` with `module[name]` replaced by `replacement` and gives back what it gives. The original is back in its place
-- afterwards, also when `run` fails, which then fails with its own message.
---@generic R
---@param module table
---@param name string
---@param replacement function
---@param run fun(): R
---@return R
function builders.with_replaced(module, name, replacement, run)
  local original = module[name]
  module[name] = replacement
  local ok, result = pcall(run)
  module[name] = original
  if not ok then
    error(result, 0)
  end
  return result
end

-- Adds a copper wire from pole `from` to pole `to`. Both must already be numbered
-- (see `blueprint_of`). The wire is stored on `from`, as the layout stores it.
---@param from bpgen.Entity  already numbered
---@param to bpgen.Entity  already numbered
function builders.wire_between(from, to)
  local connector = defines.wire_connector_id.pole_copper
  from.wires = from.wires or {}
  ---@diagnostic disable-next-line: assign-type-mismatch  -- the fake `defines` uses strings, not Factorio's numbers
  from.wires[#from.wires + 1] = {from.entity_number, connector, to.entity_number, connector}
end

-- Adds a circuit wire from entity `from` to entity `to`, which both have a circuit connection: green, or red when `colour` says so. Both must
-- already be numbered (see `blueprint_of`). The wire is stored on `from`, as the layout stores it.
---@param from bpgen.Entity  already numbered
---@param to bpgen.Entity  already numbered
---@param colour? "red"|"green"  default green
function builders.circuit_between(from, to, colour)
  local connector = colour == "red" and defines.wire_connector_id.circuit_red or defines.wire_connector_id.circuit_green
  from.wires = from.wires or {}
  ---@diagnostic disable-next-line: assign-type-mismatch  -- the fake `defines` uses strings, not Factorio's numbers
  from.wires[#from.wires + 1] = {from.entity_number, connector, to.entity_number, connector}
end

--------------------------------------------------------------------------------
-- The validator's catalog (see spec/support/blueprint_validator.lua).
--------------------------------------------------------------------------------

-- Options (all optional):
--   pole_supply_radius   of the small pole, default 2.5
--   pole_wire_reach      of the small pole, default 7.5
--   medium_pole_supply_radius  of the medium pole, default 3.5
--   medium_pole_wire_reach     of the medium pole, default 9
--   machine_needs_power  default false
--   machine_size         tiles wide and tall, default 2
---@param options? {pole_supply_radius?: number, pole_wire_reach?: number, medium_pole_supply_radius?: number, medium_pole_wire_reach?: number, machine_needs_power?: boolean, machine_size?: integer}
---@return table<string, bpgen.CatalogEntry>
function builders.a_catalog(options)
  options = options or {}
  local names = builders.NAMES
  return {
    [names.machine] = {
      kind = "machine",
      width = options.machine_size or 2, height = options.machine_size or 2,
      needs_power = options.machine_needs_power or false,
    },
    [names.belt] = {kind = "belt", width = 1, height = 1},
    [names.splitter] = {kind = "belt", width = 2, height = 1, turns = true},
    [names.underground] = {kind = "belt", width = 1, height = 1},
    ["fast-transport-belt"] = {kind = "belt", width = 1, height = 1},
    ["fast-splitter"] = {kind = "belt", width = 2, height = 1, turns = true},
    ["fast-underground-belt"] = {kind = "belt", width = 1, height = 1},
    ["express-transport-belt"] = {kind = "belt", width = 1, height = 1},
    ["express-splitter"] = {kind = "belt", width = 2, height = 1, turns = true},
    ["express-underground-belt"] = {kind = "belt", width = 1, height = 1},
    [names.inserter] = {kind = "inserter", width = 1, height = 1, needs_power = true, circuit = true, filters = true},
    [names.fast_inserter] = {kind = "inserter", width = 1, height = 1, needs_power = true, circuit = true, filters = true},
    [builders.NAMES.bulk_inserter] = {kind = "inserter", width = 1, height = 1, needs_power = true, circuit = true, filters = true},
    [names.long_inserter] = {kind = "inserter", width = 1, height = 1, needs_power = true, reach = 2, circuit = true, filters = true},
    [builders.POLES.small.name] = {
      kind = "pole", width = 1, height = 1,
      supply_radius = options.pole_supply_radius or builders.POLES.small.supply_distance,
      wire_reach = options.pole_wire_reach or builders.POLES.small.wire_distance,
    },
    [builders.POLES.medium.name] = {
      kind = "pole", width = 1, height = 1,
      supply_radius = options.medium_pole_supply_radius or builders.POLES.medium.supply_distance,
      wire_reach = options.medium_pole_wire_reach or builders.POLES.medium.wire_distance,
    },
    ["beacon"] = {kind = "machine", width = 3, height = 3, needs_power = true},
    [names.lamp] = {kind = "lamp", width = 1, height = 1, needs_power = true},
    [names.panel] = {kind = "panel", width = 1, height = 1},
    [names.pipe] = {kind = "pipe", width = 1, height = 1},
    [names.pipe_to_ground] = {kind = "pipe_to_ground", width = 1, height = 1, reach = 10},
    [names.pump] = {kind = "pump", width = 1, height = 2, turns = true, needs_power = true}, -- two tiles along the way it faces: east or west along a row, south down a trunk
  }
end

--------------------------------------------------------------------------------
-- Stand-ins for the game's prototypes, for generator tests.
--------------------------------------------------------------------------------

-- A fluid in a recipe, for an ingredient or product that is not an item:
--     a_recipe{energy = 1, ingredients = {fluid_of(10, "water")}, products = {amount_of(1, "stone-brick")}}
---@param amount number
---@param name string
---@return bpgen.RecipeItem
function builders.fluid_of(amount, name)
  return {name = name, amount = amount, type = "fluid"} --[[@as bpgen.RecipeItem]]
end

-- A recipe prototype. The time, the amounts and the category are exactly what a
-- test's expectation depends on, so a test says them, except the category of a
-- recipe made by hand or in an assembler ("crafting"), which is the default; a
-- furnace's recipe says `category = "smelting"`. A recipe with several categories
-- (the game lists them all) says `categories = {"crushing", "smelting"}` instead.
--     a_recipe{energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}, category = "smelting"}
-- `productivity = true` lets the recipe take productivity modules (the game's `allow_productivity`), up to a bonus of
-- `maximum_productivity` (the game's own default is 3); a product may say how much of it productivity leaves out
-- (`ignored_by_productivity`) and, made with `chance_of`, how likely it is made: the game's average amount of it counts that.
---@param options {energy: number, ingredients: bpgen.RecipeItem[], products: bpgen.RecipeItem[], category?: string, categories?: string[], productivity?: boolean, maximum_productivity?: number}
---@return table
function builders.a_recipe(options)
  local function as_prototype_items(amounts)
    local items = {}
    for _, amount in ipairs(amounts) do
      items[#items + 1] = {
        type = amount.type or "item", name = amount.name, amount = amount.amount, fluidbox_index = amount.fluidbox_index,
        ignored_by_productivity = amount.ignored_by_productivity, probability = amount.probability,
      }
    end
    return items
  end

  local products = as_prototype_items(options.products)
  return {
    energy = options.energy,
    categories = options.categories or {options.category or "crafting"},
    ingredients = as_prototype_items(options.ingredients),
    products = products,
    get_product_amount = function(index) return products[index].amount * (products[index].probability or 1) end,
    allowed_effects = {speed = true, consumption = true, pollution = true, quality = true, productivity = options.productivity == true},
    maximum_productivity = options.maximum_productivity or 3,
  }
end

-- The effects of the modules of the game, by kind and tier (speed-module, speed-module-2, ...), as the game's data says.
builders.MODULES = {
  speed = {{speed = 0.2, consumption = 0.5}, {speed = 0.3, consumption = 0.6}, {speed = 0.5, consumption = 0.7}},
  efficiency = {{consumption = -0.3}, {consumption = -0.4}, {consumption = -0.5}},
  productivity = {
    {productivity = 0.04, speed = -0.05, consumption = 0.4, pollution = 0.05},
    {productivity = 0.06, speed = -0.1, consumption = 0.6, pollution = 0.07},
    {productivity = 0.1, speed = -0.15, consumption = 0.8, pollution = 0.1},
  },
}

-- The name of the module of a kind and a tier.
---@param kind string
---@param tier integer
---@return string
function builders.module_name(kind, tier)
  return tier == 1 and kind .. "-module" or kind .. "-module-" .. tier
end

-- A crafting machine prototype, for `fake_prototypes{machines = ...}`.
-- `crafting_speed = false` makes an entity that cannot craft.
-- The machine runs on electricity unless the options say otherwise: `burns` lists
-- the fuel categories a burner machine accepts, and `heat = true` makes a machine
-- with neither an electric nor a burner energy source (the game has others).
--     a_machine{crafting_speed = 0.5, size = 3}
--     a_machine{crafting_speed = 1, size = 2, burns = {"chemical"}}
-- `energy_usage` is what the machine uses while it crafts, in joules per tick; the default is 1500 (90 kW).
-- `type` is the prototype type, "assembling-machine" unless given; a furnace is "furnace" (it picks its own recipe).
-- `fluid_input = true` gives the machine a fluid box that takes a fluid in and one that gives one out (an assembling machine 2 has
-- both); `fluid_boxes` says the production type of each box instead ("input", "output", "input-output").
-- `pipe_boxes` gives the machine fluid boxes with a pipe connection each, as the game describes them: the production type, the
-- position of the connection from the centre of the machine as it faces north, which is the position of the tile of the MACHINE at
-- its edge (not of the pipe outside it), and the direction the connection points in. A refinery of 5 x 5 has an input under it at
-- {x = 1, y = 2}, pointing south (the game's own example is the assembling machine 2: `position = {0, -1}`, `direction = north`).
-- A box may say `connection_type` too, "normal" unless it says "underground" or "linked", and `no_position = true` for a connection
-- the game gives no position for. A box with more than one connection (the water of a boiler, which goes in and out at both ends) lists them in
-- `connections`, each with its `position` and `direction`, in place of the one of the box; a box with a `filter` takes that fluid only.
-- `target_temperature` is a boiler's. `fixed_recipe` is the name of the one recipe a machine makes (the rocket silo's), which the game gives as a recipe prototype.
--     a_machine{crafting_speed = 1, size = 5, pipe_boxes = {{production_type = "input", position = {x = 1, y = 2}, direction = defines.direction.south}}}
-- `module_slots` is how many modules the machine holds (the game's `module_inventory_size`, nil for none); it takes the
-- effects `allowed_effects` lists (speed, consumption, pollution and productivity unless said otherwise) from modules of
-- the categories `module_categories` lists (any unless said).
---@param options {crafting_speed: number|false, size: integer, height?: integer, burns?: string[], heat?: boolean, energy_usage?: number, type?: string, fluid_input?: boolean, fluid_boxes?: string[], pipe_boxes?: {production_type: string, position?: {x: number, y: number}, direction?: defines.direction, connection_type?: string, no_position?: boolean, connections?: {position: {x: number, y: number}, direction: defines.direction}[], filter?: string}[], module_slots?: integer, allowed_effects?: string[], module_categories?: string[], target_temperature?: number, fixed_recipe?: string}  `height` defaults to `size`; give it for a machine that is not square; `fluid_input` gives it a fluid box that takes a fluid in; `fluid_boxes` the production types of its fluid boxes, which `fluid_input` leaves to {"input", "output"}; `pipe_boxes` its fluid boxes with their pipe connections
---@return table
function builders.a_machine(options)
  return {
    type = options.type,
    crafting_speed = options.crafting_speed,
    width = options.size,
    height = options.height or options.size,
    burns = options.burns,
    heat = options.heat,
    energy_usage = options.energy_usage or 1500,
    fluid_input = options.fluid_input,
    fluid_boxes = options.fluid_boxes,
    pipe_boxes = options.pipe_boxes,
    module_slots = options.module_slots,
    allowed_effects = options.allowed_effects,
    module_categories = options.module_categories,
    target_temperature = options.target_temperature,
    fixed_recipe = options.fixed_recipe,
  }
end

-- A stand-in for the game's `prototypes` table. What exists is what the test
-- says: no recipe is there unless the test lists it.
--
-- Options (all optional):
--   items                   names of items that exist without being in any recipe; default none
--   recipes                 recipes by name, each made with `a_recipe`; default none.
--                           `recipe[name]` gives one, and `get_recipe_filtered` finds them by the items they make
--   furnace_speed           the stone furnace's crafting speed, default 1;
--                           `false` makes it an entity that cannot craft
--   machines                other crafting machines by name, each made with `a_machine`
--                           (the stone furnace is always there, 2 x 2); default none
--   belt_speed              the transport belt's speed, default 0.03125;
--                           `false` makes it an entity without a belt speed
--   long_inserter_rotation_speed the long-handed inserter's, default 0.02 (72 items a minute)
--   fast_inserter_rotation_speed the fast inserter's, default 0.04 (144 items a minute);
--                           `false` makes it an entity that is not an inserter
--   inserter_rotation_speed the inserter's rotation speed, default 0.014 (the basic
--                           inserter, 50.4 items a minute); `false` makes it an
--                           entity that is not an inserter
--   bulk_inserter           true gives the game the bulk inserter; default false (a force then has none to build)
--   bulk_inserter_rotation_speed the bulk inserter's, default 0.04
--   inserter_stacks         by inserter name ("inserter", "long-handed-inserter", "fast-inserter", "bulk-inserter"), how
--                           its stack size comes about, as {built_in = , takes_research = , bulk = }: `built_in` is the bonus
--                           the prototype has of its own, default 0, `false` makes the game not say; `takes_research` is
--                           whether the force's capacity bonus counts for it, default true, "unsaid" makes the game not say;
--                           `bulk` is whether that is the bulk inserter capacity bonus, default true for the bulk inserter
--                           only, "unsaid" makes the game not say. An inserter left out has the defaults
--   underground_distance    the most tiles the underground belt spans, default 5 (the basic one);
--                           `false` makes it an entity without that field
--   fast_belts              true gives the game the fast transport belt, splitter and underground belt, which a
--                           force that has unlocked all three builds with; default false (the basic ones only)
--   fast_belt_speed         the fast transport belt's speed, default 0.0625 (twice the basic one's);
--                           `false` makes it an entity without a belt speed
--   fast_underground_distance the most tiles the fast underground belt spans, default 7
--   express_belts           true gives the game the express transport belt, splitter and underground belt, like `fast_belts`
--   express_belt_speed      the express transport belt's speed, default 0.09375 (three times the basic one's)
--   express_underground_distance the most tiles the express underground belt spans, default 9
--   small_pole_supply_distance, medium_pole_supply_distance  how far the small and the medium electric pole
--                           power, default 2.5 and 3.5; `false` makes the game not say
--   small_pole_wire_distance, medium_pole_wire_distance  how long a wire they hold, default 7.5 and 9;
--                           `false` makes it an entity that holds none (0)
--   missing_entities        names of buildings the game does not have, default none
--   furnace_energy_usage    what the stone furnace uses while it crafts, in joules per tick; default 1500 (90 kW);
--                           `false` makes the game not say
--   furnace_effectivity     the share of the fuel's energy the stone furnace uses, default 1
--   coal_fuel_value         the energy of one coal in joules, default 4000000 (4 MJ)
--   module_tiers            gives the game the speed, efficiency and productivity modules of the first this many tiers
--                           (`builders.MODULES`), which a force has researched unless it locks them; default 0, none
--   beacon                  true gives the game the beacon as the base game has it (3 x 3, two slots, effectivity 1.5, an area that reaches 3 tiles,
--                           a profile that starts with 1, speed effects only); a table changes what it lists of `size`, `module_slots`,
--                           `distribution_effectivity`, `supply_area_distance`, `profile` and `allowed_effects`; default false (a force then has none to build)
--   fluid_data              by fluid name, what the game says of it besides its name: {heat_capacity = 200, default_temperature = 15}
--                           for steam, whose boiler heats it from the temperature of the water; default none
-- The buildings the layout uses (furnace, belt, inserter, pole, the medium pole that a force that
-- has unlocked it gets instead, and the splitter and the underground belt of the input design that
-- brings in one belt of each material) exist unless listed as missing. Every item a recipe mentions exists, and so does coal, the
-- fuel, in the fuel category "chemical". The stone furnace burns "chemical".
-- `get_item_filtered` understands only what the generator needs, filters of the
-- form {filter = "fuel-category", ["fuel-category"] = name} combined with "or"
-- (anything else is an error), and an empty list of filters gives every item,
-- as the worst case of what the game might do.
---@param options? {module_tiers?: integer, beacon?: boolean|table, items?: string[], recipes?: table<string, table>, fluid_data?: table<string, table>, furnace_speed?: number|false, machines?: table<string, table>, belt_speed?: number|false,express_belts?: boolean, express_belt_speed?: number, express_underground_distance?: number, fast_belts?: boolean, fast_belt_speed?: number|false, fast_underground_distance?: number, inserter_rotation_speed?: number|false, long_inserter_rotation_speed?: number, fast_inserter_rotation_speed?: number|false, bulk_inserter?: boolean, bulk_inserter_rotation_speed?: number, inserter_stacks?: table<string, {built_in?: number|false, takes_research?: boolean|"unsaid", bulk?: boolean|"unsaid"}>,underground_distance?: number|false, small_pole_supply_distance?: number|false, small_pole_wire_distance?: number|false, medium_pole_supply_distance?: number|false, medium_pole_wire_distance?: number|false, missing_entities?: string[]}
---@return table  a stand-in for the game's `prototypes`
function builders.fake_prototypes(options)
  options = options or {}
  local function option(value, default)
    if value == nil then
      return default
    end
    return value
  end
  local furnace_speed = option(options.furnace_speed, 1)
  local belt_speed = option(options.belt_speed, 0.03125)
  local rotation_speed = option(options.inserter_rotation_speed, 0.014)
  local long_rotation_speed = option(options.long_inserter_rotation_speed, 0.02)
  local fast_rotation_speed = option(options.fast_inserter_rotation_speed, 0.04)
  local underground_distance = option(options.underground_distance, 5)
  local small_supply_distance = option(options.small_pole_supply_distance, builders.POLES.small.supply_distance)
  local small_wire_distance = option(options.small_pole_wire_distance, builders.POLES.small.wire_distance)
  local medium_supply_distance = option(options.medium_pole_supply_distance, builders.POLES.medium.supply_distance)
  local medium_wire_distance = option(options.medium_pole_wire_distance, builders.POLES.medium.wire_distance)
  local furnace_energy_usage = option(options.furnace_energy_usage, 1500)
  local furnace_effectivity = option(options.furnace_effectivity, 1)
  local coal_fuel_value = option(options.coal_fuel_value, 4000000)

  local function as_set(names)
    local set = {}
    for _, name in ipairs(names) do
      set[name] = true
    end
    return set
  end
  -- The four positions of a pipe connection, one for each way the machine faces (north, east, south, west), from the one it has facing
  -- north: turning the machine a quarter clockwise moves the connection from (x, y) to (-y, x). The `direction` of a connection is the
  -- one it has facing north only, as in the game.
  local function turned_positions(position)
    return {
      {x = position.x, y = position.y}, {x = -position.y, y = position.x},
      {x = -position.x, y = -position.y}, {x = position.y, y = -position.x},
    }
  end
  -- The fluid boxes of a machine: those `pipe_boxes` has, each with the one pipe connection it says, else those `fluid_boxes`
  -- names, else an input and an output when `fluid_input` is set, else none. A box of those two kinds has the connection of the assembling
  -- machine 2: in the middle of the top side for what it takes (as an input or an input-output box), in the middle of the bottom side for what it gives.
  local function fluid_boxes(fields)
    local boxes = {}
    for index, box in ipairs(fields.pipe_boxes or {}) do
      local connections = {}
      for _, connection in ipairs(box.connections or {box}) do
        connections[#connections + 1] = {
          connection_type = box.connection_type or "normal", positions = box.no_position and {} or turned_positions(connection.position),
          direction = connection.direction,
        }
      end
      boxes[#boxes + 1] = {
        production_type = box.production_type, index = index, pipe_connections = connections,
        filter = box.filter and {name = box.filter} or nil, -- `builders.fake_prototypes` makes it the prototype of the fluid
      }
    end
    for _, production_type in ipairs(fields.fluid_boxes or (fields.fluid_input and {"input", "output"} or {})) do
      local takes = production_type ~= "output"
      boxes[#boxes + 1] = {
        production_type = production_type, index = #boxes + 1,
        pipe_connections = {{
          connection_type = "normal", positions = turned_positions({x = 0, y = takes and -1 or 1}),
          direction = takes and defines.direction.north or defines.direction.south,
        }},
      }
    end
    return boxes
  end
  -- Machines run on electricity unless they burn fuel or have a source the mod does not handle.
  -- The crafting categories of the base game's machines, by name (the machine of a recipe is found by them, as in the game).
  local MACHINE_CATEGORIES = {
    ["stone-furnace"] = {"smelting"}, ["steel-furnace"] = {"smelting"}, ["electric-furnace"] = {"smelting"},
    ["assembling-machine-1"] = {"crafting", "advanced-crafting"},
    ["assembling-machine-2"] = {"crafting", "advanced-crafting", "crafting-with-fluid"},
    ["assembling-machine-3"] = {"crafting", "advanced-crafting", "crafting-with-fluid"},
    ["oil-refinery"] = {"oil-processing"}, ["chemical-plant"] = {"chemistry"}, ["centrifuge"] = {"centrifuging"}, ["rocket-silo"] = {"rocket-building"},
  }
  local function categories_of(name)
    local categories = {}
    for _, category in ipairs(MACHINE_CATEGORIES[name] or {}) do
      categories[category] = true
    end
    return categories
  end
  local function entity(name, fields)
    fields = fields or {}
    local burner = fields.burns
    local electric = fields.electric or (fields.is_machine and not burner and not fields.heat)
    return {
      name = name,
      localised_name = {"entity-name." .. name},
      type = fields.type or (fields.is_machine and "assembling-machine" or nil),
      items_to_place_this = {{name = name, count = 1}}, -- the item of the same name, which the fake game gives a recipe of the same name (see `get_recipe_filtered`)
      get_max_health = function() return fields.health or 100 end,
      fluid_capacity = fields.fluid_capacity,
      logistic_mode = fields.logistic_mode,
      get_inventory_size = function() return fields.slots end,
      crafting_categories = fields.is_machine and categories_of(name) or nil,
      inserter_drop_position = fields.drop_position,
      energy_per_rotation = fields.energy_per_rotation,
      get_crafting_speed = function() return fields.crafting_speed or nil end,
      get_inserter_rotation_speed = function() return fields.rotation_speed or nil end,
      inserter_stack_size_bonus = fields.stack_size_bonus,
      uses_inserter_stack_size_bonus = fields.uses_stack_size_bonus,
      filter_count = fields.filter_count,
      bulk = fields.bulk,
      get_max_energy_usage = function() return fields.energy_usage or nil end,
      target_temperature = fields.target_temperature,
      belt_speed = fields.belt_speed or nil,
      max_underground_distance = fields.underground_distance or nil,
      get_supply_area_distance = function() return fields.supply_area_distance or nil end,
      get_max_wire_distance = function() return fields.max_wire_distance or 0 end,
      get_pumping_speed = function() return fields.pumping_speed or nil end,
      tile_width = fields.width or 1,
      tile_height = fields.height or 1,
      burner_prototype = burner and {fuel_categories = as_set(burner), effectivity = fields.effectivity or 1} or nil,
      electric_energy_source_prototype = electric and {} or nil,
      fluidbox_prototypes = fluid_boxes(fields),
      module_inventory_size = fields.module_slots,
      allowed_effects = fields.module_slots and as_set(fields.allowed_effects or {"speed", "consumption", "pollution", "productivity"}) or nil,
      allowed_module_categories = fields.module_categories and as_set(fields.module_categories) or nil,
      fixed_recipe = fields.fixed_recipe and {name = fields.fixed_recipe} or nil, -- a recipe prototype, as the game gives it
      distribution_effectivity = fields.distribution_effectivity,
      profile = fields.profile,
    }
  end
  local function item(name, fuel_categories, fuel_value)
    return {localised_name = {"item-name." .. name}, fuel_categories = as_set(fuel_categories or {}), fuel_value = fuel_value or 0, stack_size = 50}
  end
  -- An inserter: how fast it swings, and how its stack size comes about (the option `inserter_stacks`).
  local function inserter(name, speed)
    local stack = (options.inserter_stacks or {})[name] or {}
    local takes_research = option(stack.takes_research, true)
    if takes_research == "unsaid" then
      takes_research = nil -- a game that does not say; `false` is a game that says no
    end
    local bulk = option(stack.bulk, name == "bulk-inserter")
    if bulk == "unsaid" then
      bulk = nil
    end
    return entity(name, {
      type = "inserter", electric = true, bulk = bulk,
      drop_position = {0, name == "long-handed-inserter" and 2.2 or 1.2}, -- the drop position of the game's inserters: a tile and a fifth, or two and a fifth
      energy_per_rotation = ({["fast-inserter"] = 7000, ["bulk-inserter"] = 20000})[name] or 5000,
      rotation_speed = speed,
      stack_size_bonus = option(stack.built_in, 0) or nil,
      uses_stack_size_bonus = takes_research,
      filter_count = 5, -- every inserter of the game's data can be set to five items (data-raw: inserter, long-handed, fast, bulk, burner and stack)
    })
  end

  local entities = {
    ["stone-furnace"] = entity("stone-furnace", {type = "furnace", crafting_speed = furnace_speed, width = 2, height = 2, burns = {"chemical"}, is_machine = true, energy_usage = furnace_energy_usage or nil, effectivity = furnace_effectivity}),
    ["transport-belt"] = entity("transport-belt", {type = "transport-belt", belt_speed = belt_speed}),
    ["splitter"] = entity("splitter", {type = "splitter", belt_speed = belt_speed}),
    ["underground-belt"] = entity("underground-belt", {type = "underground-belt", belt_speed = belt_speed, underground_distance = underground_distance or nil}),
    ["inserter"] = inserter("inserter", rotation_speed),
    ["long-handed-inserter"] = inserter("long-handed-inserter", long_rotation_speed),
    ["fast-inserter"] = inserter("fast-inserter", fast_rotation_speed or nil),
    [builders.POLES.small.name] = entity(builders.POLES.small.name, {
      type = "electric-pole", supply_area_distance = small_supply_distance or nil, max_wire_distance = small_wire_distance or nil,
    }),
    [builders.POLES.medium.name] = entity(builders.POLES.medium.name, {
      type = "electric-pole", supply_area_distance = medium_supply_distance or nil, max_wire_distance = medium_wire_distance or nil,
    }),
    ["small-lamp"] = entity("small-lamp", {type = "lamp", electric = true, energy_usage = 83.3}),
    ["display-panel"] = entity("display-panel", {type = "display-panel"}),
    ["pipe"] = entity("pipe", {type = "pipe", fluid_capacity = 100}),
    ["pipe-to-ground"] = entity("pipe-to-ground", {type = "pipe-to-ground", fluid_capacity = 100, underground_distance = 10}),
    ["wooden-chest"] = entity("wooden-chest", {type = "container", slots = 16}),
    ["iron-chest"] = entity("iron-chest", {type = "container", slots = 32}),
    ["steel-chest"] = entity("steel-chest", {type = "container", slots = 48}),
    ["storage-chest"] = entity("storage-chest", {type = "logistic-container", logistic_mode = "storage", slots = 48}),
    ["pump"] = entity("pump", { -- a tick, as the base game's pump moves
      type = "pump", pumping_speed = option(options.pumping_speed, 20), fluid_capacity = 400, electric = true, energy_usage = 483.3,
    }),
  }
  if options.bulk_inserter then
    entities["bulk-inserter"] = inserter("bulk-inserter", option(options.bulk_inserter_rotation_speed, 0.04))
  end
  if options.beacon then
    local beacon = builders.merged({
      size = 3, module_slots = 2, distribution_effectivity = 1.5, supply_area_distance = 3, profile = {1, 0.7071, 0.5773, 0.5},
      allowed_effects = {"consumption", "speed", "pollution"},
    }, options.beacon == true and {} or options.beacon)
    entities["beacon"] = entity("beacon", {
      type = "beacon", electric = true, energy_usage = 8000,
      width = beacon.size, height = beacon.size, module_slots = beacon.module_slots, allowed_effects = beacon.allowed_effects,
      distribution_effectivity = beacon.distribution_effectivity, supply_area_distance = beacon.supply_area_distance, profile = beacon.profile,
    })
  end
  for name, machine in pairs(options.machines or {}) do
    machine.is_machine = true
    entities[name] = entity(name, machine)
  end
  if options.fast_belts then
    local speed = option(options.fast_belt_speed, 0.0625) or nil
    entities["fast-transport-belt"] = entity("fast-transport-belt", {type = "transport-belt", belt_speed = speed})
    entities["fast-splitter"] = entity("fast-splitter", {type = "splitter", belt_speed = speed})
    entities["fast-underground-belt"] = entity("fast-underground-belt", {type = "underground-belt", belt_speed = speed, underground_distance = option(options.fast_underground_distance, 7)})
  end
  if options.express_belts then
    local speed = option(options.express_belt_speed, 0.09375)
    entities["express-transport-belt"] = entity("express-transport-belt", {type = "transport-belt", belt_speed = speed})
    entities["express-splitter"] = entity("express-splitter", {type = "splitter", belt_speed = speed})
    entities["express-underground-belt"] = entity("express-underground-belt", {type = "underground-belt", belt_speed = speed, underground_distance = option(options.express_underground_distance, 9)})
  end
  for _, name in ipairs(options.missing_entities or {}) do
    entities[name] = nil
  end

  local recipes = options.recipes or {}
  for name, recipe in pairs(recipes) do
    recipe.name = name -- a recipe prototype knows its own name
  end
  local items = {["coal"] = item("coal", {"chemical"}, coal_fuel_value)}
  for _, name in ipairs(options.items or {}) do
    items[name] = items[name] or item(name)
  end
  for kind, tiers in pairs(builders.MODULES) do
    for tier = 1, options.module_tiers or 0 do
      local name = builders.module_name(kind, tier)
      items[name] = item(name)
      items[name].type, items[name].category, items[name].module_effects = "module", kind, tiers[tier]
      items[name].tier = tier
    end
  end
  local fluids = {}
  for _, recipe in pairs(recipes) do
    for _, amount in ipairs(recipe.ingredients) do
      if amount.type == "fluid" then
        fluids[amount.name] = {name = amount.name, localised_name = {"fluid-name." .. amount.name}}
      else
        items[amount.name] = items[amount.name] or item(amount.name)
      end
    end
    for _, amount in ipairs(recipe.products) do
      if amount.type == "fluid" then
        fluids[amount.name] = {name = amount.name, localised_name = {"fluid-name." .. amount.name}}
      else
        items[amount.name] = items[amount.name] or item(amount.name)
      end
    end
  end
  for name, data in pairs(options.fluid_data or {}) do -- what the game says of a fluid's heat: `heat_capacity` (joules to heat a unit by a degree), `default_temperature`
    fluids[name] = builders.merged({name = name, localised_name = {"fluid-name." .. name}}, data)
  end
  for _, machine in pairs(entities) do -- a fluid box with a filter names its fluid's prototype
    for _, box in ipairs(machine.fluidbox_prototypes) do
      box.filter = box.filter and assert(fluids[box.filter.name], "the fake game has no fluid " .. box.filter.name .. " for the filter of a fluid box")
    end
  end

  local function get_item_filtered(filters)
    local found = {}
    for name, prototype in pairs(items) do
      if #filters == 0 then
        found[name] = prototype
      end
      for _, filter in ipairs(filters) do
        assert(filter.mode == nil and (filter.filter == "fuel-category" or filter.filter == "type"),
          "the fake item filter only knows {filter = \"fuel-category\", [\"fuel-category\"] = name} and {filter = \"type\", type = name}")
        if filter.filter == "fuel-category" and prototype.fuel_categories[filter["fuel-category"]] then
          found[name] = prototype
        elseif filter.filter == "type" and prototype.type == filter.type then
          found[name] = prototype
        end
      end
    end
    return found
  end

  -- The recipes that make an item, by recipe name. Understands only the filter the generator uses,
  -- {filter = "has-product-item", elem_filters = {{filter = "name", name = item}}}.
  local function get_recipe_filtered(filters)
    assert(#filters == 1 and filters[1].filter == "has-product-item" and filters[1].mode == nil
      and #filters[1].elem_filters == 1 and filters[1].elem_filters[1].filter == "name"
      and type(filters[1].elem_filters[1].name) == "string",
      "the fake recipe filter only knows {filter = \"has-product-item\", elem_filters = {{filter = \"name\", name = item}}}")
    local wanted = filters[1].elem_filters[1].name
    local found = {}
    for recipe_name, recipe in pairs(recipes) do
      for _, product in ipairs(recipe.products) do
        if product.type == "item" and product.name == wanted then
          found[recipe_name] = recipe
        end
      end
    end
    if (entities[wanted] or (items[wanted] and items[wanted].type == "module")) and next(found) == nil then
      -- every building and every module has an item of its name and a recipe of its name, which a test locks by that name (`fake_force{locked = {"splitter"}}`)
      found[wanted] = {name = wanted, products = {{type = "item", name = wanted, amount = 1}}, ingredients = {}}
    end
    return found
  end

  -- The resources of the map: one for every item and fluid that no recipe makes, except the buildings, the modules and the fluids with a heat (steam, which
  -- a boiler makes). The base game has the ores, the oil, trees and fish for the same things. A recipe that empties a barrel (its name starts with "empty-")
  -- gives back what filled it, so it does not make the fluid.
  local function resources()
    local made = {}
    for recipe_name, recipe in pairs(recipes) do
      for _, product in ipairs(recipe_name:find("^empty%-") and {} or recipe.products) do
        made[(product.type or "item") .. " " .. product.name] = true
      end
    end
    local found = {}
    for name, prototype in pairs(items) do
      if not made["item " .. name] and prototype.type ~= "module" and not entities[name] then
        found["resource-" .. name] = {type = "resource", mineable_properties = {minable = true, products = {{type = "item", name = name}}}}
      end
    end
    for name in pairs(fluids) do
      if not made["fluid " .. name] and not (options.fluid_data or {})[name] then
        found["resource-" .. name] = {type = "resource", mineable_properties = {minable = true, products = {{type = "fluid", name = name}}}}
      end
    end
    return found
  end

  -- The entities of a type or of several, the only filter the discovery of parts uses: {{filter = "type", type = "pipe"}}. The resources are those of `resources`.
  local function get_entity_filtered(filters)
    assert(#filters == 1 and filters[1].filter == "type" and filters[1].mode == nil,
      "the fake entity filter only knows {{filter = \"type\", type = name or names}}")
    local wanted = as_set(type(filters[1].type) == "table" and filters[1].type or {filters[1].type})
    local found = wanted["resource"] and resources() or {}
    for name, prototype in pairs(entities) do
      if wanted[prototype.type] then
        found[name] = prototype
      end
    end
    return found
  end

  return {
    entity = entities, item = items, fluid = fluids, recipe = recipes, tile = {water = {fluid = {name = "water"}}},
    get_item_filtered = get_item_filtered, get_recipe_filtered = get_recipe_filtered, get_entity_filtered = get_entity_filtered,
  }
end

-- A stand-in for a force, which tells the generator which recipes the player can use:
-- `force.recipes[name]` is a recipe with `enabled`, or nil for a recipe the game does not
-- have. Every recipe is enabled unless the test lists it.
--
-- Options (all optional):
--   locked   names of recipes that are not unlocked yet
--   absent   names of recipes the force does not know at all
--   inserter_stack_size_bonus  what the force's research adds to the items an inserter moves in a swing, default 0;
--            `false` makes the force not say
--   bulk_inserter_capacity_bonus  the same for bulk inserters, default 0; `false` makes the force not say
--   made     what the force has made, for the statistics a spec of the unlock policy of `policies.unlock_when_made` reads: `items` it has crafted and
--            `entities` it has built, each as a list of names (nothing by default; the game has to have `surfaces` too)
---@param options? {locked?: string[], absent?: string[], inserter_stack_size_bonus?: number|false, bulk_inserter_capacity_bonus?: number|false, made?: {items?: string[], entities?: string[]}}
---@return table  a stand-in for a LuaForce
function builders.fake_force(options)
  options = options or {}
  local bonus = options.inserter_stack_size_bonus
  if bonus == nil then
    bonus = 0
  end
  local bulk_bonus = options.bulk_inserter_capacity_bonus
  if bulk_bonus == nil then
    bulk_bonus = 0
  end
  local locked, absent = {}, {}
  for _, name in ipairs(options.locked or {}) do
    locked[name] = true
  end
  for _, name in ipairs(options.absent or {}) do
    absent[name] = true
  end
  local recipes = setmetatable({}, {__index = function(_, name)
    if absent[name] then
      return nil
    end
    return {enabled = not locked[name]}
  end})
  local made = options.made or {}
  -- The statistics of the force on a surface: the total it counted in for a name, 1 for what it has made and 0 for the rest.
  local function statistics_of(names)
    local made_set = {}
    for _, name in ipairs(names or {}) do
      made_set[name] = true
    end
    return {get_input_count = function(name) return made_set[name] and 1 or 0 end}
  end
  return {
    recipes = recipes, inserter_stack_size_bonus = bonus or nil, bulk_inserter_capacity_bonus = bulk_bonus or nil,
    get_item_production_statistics = function() return statistics_of(made.items) end,
    get_entity_build_count_statistics = function() return statistics_of(made.entities) end,
  }
end

return builders
