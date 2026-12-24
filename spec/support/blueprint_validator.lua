-- spec/support/blueprint_validator.lua
-- Checks that a list of blueprint entities is physically sensible, whatever
-- layout produced it. Test tooling only: the game never loads this folder.
--
--     local problems = validator.validate(entities, catalog)
--
-- `problems` is a list of readable strings; an empty list means the blueprint
-- passed. The checks, run in this order, are:
--   1. every entity is known to the catalog, and entity numbers are unique
--   2. every entity sits on the tile grid (odd sizes on half tiles, even on whole)
--   3. no two entities cover the same tile
--   4. every inserter picks up from, and drops onto, a belt, a machine or a chest,
--      and one of the two is a machine, or it takes from a belt into a chest
--   5. every entity that needs power is inside a pole's supply area
--   6. every copper wire joins two poles within reach, and all poles form one network; every circuit wire joins two entities with a
--      circuit connection (the catalog's `circuit`) by the same green or red connector at both ends, within `circuit_reach`; an inserter set
--      to an item (`use_filters`) is one the catalog says can be (`filters`); and an entity with a circuit condition
--      (`control_behavior.circuit_condition`) is on a wire network (the wires of one colour that meet) that a machine reporting its contents
--      (`control_behavior.read_contents`) is on
--   7. every machine that takes a fluid has a pipe at its fluid connection, every end of an underground pipe meets the other
--      end, and the machines and the pipes form one network with a free end to bring the fluid to
--   8. every machine with fixed fluid connections (the catalog's `fluid_connections`, turned for a machine that faces east or west and
--      flipped for a mirrored one) has a pipe at each, the pipes at the connections of one name (what the machines take, what they
--      give, or a box of a machine that takes two fluids) are one network and those of another name another, every pipe is in one
--      of them, and each has an open end
--   9. no run of pipes spans more tiles along a side than a pipeline may (a pump ends a run)
--
-- Deliberately NOT checked (the owner's decision): belt paths, because later
-- layouts may bend belts to save space, and item flow, because that is a
-- game-specific quirk. Sizes and ranges come from the catalog the caller passes
-- in, so the numbers in it can be made up: nothing here depends on their values.
--
-- The catalog maps an entity name to its description:
--   {kind = "belt" | "machine" | "chest" | "inserter" | "pole" | "lamp" | "panel" | "pipe" | "pipe_to_ground" | "pump",
--    width = tiles, height = tiles,
--    turns = true,                -- optional: covers height x width tiles facing east or west (a splitter, a pump)
--    needs_power = true,          -- optional, for things a pole must reach
--    reach = tiles,               -- inserters only: how far away it picks up and drops, default 1; underground pipes: how far
--                                 -- apart their two ends may be, default 10
--    caps = true,                 -- underground pipes only: an end with no other end may close a run of pipes it opens to (a
--                                 -- layout that keeps a fluid apart from the tile next to it so)
--    fluid_input = true,          -- machines only: it takes a fluid in, in the middle of the side it faces (its `direction`); a
--                                 -- table {[recipe name] = true} instead of true when only some recipes take one (an assembling
--                                 -- machine 2 takes water for concrete and nothing for a recipe of items)
--    supply_radius = tiles,       -- poles only: how far from its centre it powers
--    wire_reach = tiles,          -- poles only: the longest wire it can hold
--    circuit = true,              -- optional, for things that have a circuit connection (machines, inserters): circuit wires may join them
--    circuit_reach = tiles,       -- with `circuit`: the longest circuit wire it holds, default 9
--    filters = true}              -- inserters only: it can be set to take some items only (every inserter of the game's data can; a catalog leaves it out to say one cannot)
--
-- Like `layout.lua`, this reads the table `defines` (here the direction names
-- and the copper wire connector); a test must define it before calling.
--
-- Every check is its own small private function below. They share one "index"
-- of the blueprint, built first by `index_entities`:
--   index.catalog    the catalog passed in
--   index.usable     entities that passed checks 1 and 2, in blueprint order
--   index.by_number  every known entity with a valid, unique number, by number
--   index.by_tile    which usable entity covers each tile (filled by check 3)
--   index.poles      the usable poles

local validator = {}

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

-- The tile an inserter picks up from, relative to its own position, for each
-- direction name. It drops on the opposite side. (Assumption: an inserter's
-- direction is the side it picks up from. See .agents/project-status.md.)
local function pickup_offsets()
  local directions = defines.direction
  return {
    [directions.north] = {x = 0, y = -1},
    [directions.south] = {x = 0, y = 1},
    [directions.east] = {x = 1, y = 0},
    [directions.west] = {x = -1, y = 0},
  }
end

-- The four sides, as direction numbers (the game's `defines.direction` also has the in-between directions of a rail, which no entity here faces).
local function sides()
  local directions = defines.direction
  return {directions.north, directions.east, directions.south, directions.west}
end

-- A tile is named by its top-left corner, written as text so it can be a table key.
local function tile_key(x, y)
  return string.format("%g,%g", x, y)
end

-- The width and the height an entity covers as it stands. An entity that `turns` (a splitter) is
-- `width` x `height` facing north or south, and the other way round facing east or west.
local function size_of(entity, description)
  local directions = defines.direction
  if description.turns and (entity.direction == directions.east or entity.direction == directions.west) then
    return description.height, description.width
  end
  return description.width, description.height
end

local function tiles_of(entity, description)
  local keys = {}
  local width, height = size_of(entity, description)
  local left = entity.position.x - width / 2
  local top = entity.position.y - height / 2
  for dx = 0, width - 1 do
    for dy = 0, height - 1 do
      keys[#keys + 1] = tile_key(left + dx, top + dy)
    end
  end
  return keys
end

-- Is `value` a whole number (for an even size) or a whole number plus a half (odd size)?
local function on_grid(value, size)
  local expected_fraction = (size % 2 == 1) and 0.5 or 0
  return (value - expected_fraction) % 1 == 0
end

local function is_aligned(entity, description)
  local width, height = size_of(entity, description)
  return on_grid(entity.position.x, width) and on_grid(entity.position.y, height)
end

-- Adds "<name> #<number>: <text>" to `problems`; with no entity, just the text.
local function add_problem(problems, entity, text)
  local who = entity and string.format("%s #%s: ", tostring(entity.name), tostring(entity.entity_number)) or ""
  problems[#problems + 1] = who .. text
end

--------------------------------------------------------------------------------
-- Checks 1 and 2: known entities, unique numbers, aligned positions
--------------------------------------------------------------------------------

-- Why this entity cannot be used at all, as text, or nil if it is fine.
-- `description` is its catalog entry (nil when the name is unknown).
local function identity_fault(entity, description, by_number)
  if not description then
    return "is not in the catalog"
  end
  if by_number[entity.entity_number] then
    return "reuses an entity number"
  end
  if type(entity.entity_number) ~= "number" then
    return "has no entity number"
  end
end

local function kind_of(index, entity)
  return entity and index.catalog[entity.name].kind
end

local function usable_of_kind(index, kind)
  local found = {}
  for _, entity in ipairs(index.usable) do
    if kind_of(index, entity) == kind then
      found[#found + 1] = entity
    end
  end
  return found
end

-- Entities that fail here are left out of `usable`, so later checks can rely on
-- every usable entity having a catalog entry, a number and an aligned position.
local function index_entities(entities, catalog, problems)
  local index = {catalog = catalog, usable = {}, by_number = {}, by_tile = {}}
  for _, entity in ipairs(entities) do
    local description = catalog[entity.name]
    local fault = identity_fault(entity, description, index.by_number)
    if fault then
      add_problem(problems, entity, fault)
    else
      index.by_number[entity.entity_number] = entity
      if is_aligned(entity, description) then
        index.usable[#index.usable + 1] = entity
      else
        add_problem(problems, entity, "is not aligned to the tile grid")
      end
    end
  end
  index.poles = usable_of_kind(index, "pole")
  return index
end

--------------------------------------------------------------------------------
-- Check 3: overlaps
--------------------------------------------------------------------------------

-- Also fills `index.by_tile`, which the inserter check reads.
local function find_overlaps(index, problems)
  for _, entity in ipairs(index.usable) do
    for _, key in ipairs(tiles_of(entity, index.catalog[entity.name])) do
      local other = index.by_tile[key]
      if other then
        add_problem(problems, entity,
          string.format("overlaps %s #%d on tile %s", other.name, other.entity_number, key))
      else
        index.by_tile[key] = entity
      end
    end
  end
end

--------------------------------------------------------------------------------
-- Check 4: inserters
--------------------------------------------------------------------------------

-- The usable entity on the tile `dx`, `dy` tiles from a 1x1 entity, or nil.
-- (A 1x1 entity is centred on a half tile, so its tile's corner is 0.5 back.)
local function entity_beside(index, entity, dx, dy)
  return index.by_tile[tile_key(entity.position.x + dx - 0.5, entity.position.y + dy - 0.5)]
end

local function holds_items(kind)
  return kind == "belt" or kind == "machine" or kind == "chest"
end

local function check_inserter_ends(inserter, from, to, index, problems)
  local from_kind, to_kind = kind_of(index, from), kind_of(index, to)
  local picks_up, drops = holds_items(from_kind), holds_items(to_kind)
  if not picks_up then
    add_problem(problems, inserter, "has nothing to pick up from")
  end
  if not drops then
    add_problem(problems, inserter, "has nothing to drop onto")
  end
  local unloads = from_kind == "belt" and to_kind == "chest"
  if picks_up and drops and from_kind ~= "machine" and to_kind ~= "machine" and not unloads then
    add_problem(problems, inserter, "does not touch a machine")
  end
end

local function check_inserter(inserter, offsets, index, problems)
  local offset = offsets[inserter.direction]
  if not offset then
    add_problem(problems, inserter, "has no usable direction")
    return
  end
  if inserter.use_filters and not index.catalog[inserter.name].filters then
    add_problem(problems, inserter, "is set to an item, which this inserter cannot be")
  end
  local reach = index.catalog[inserter.name].reach or 1
  local from = entity_beside(index, inserter, offset.x * reach, offset.y * reach)
  local to = entity_beside(index, inserter, -offset.x * reach, -offset.y * reach)
  check_inserter_ends(inserter, from, to, index, problems)
end

local function check_inserters(index, problems)
  local offsets = pickup_offsets()
  for _, inserter in ipairs(usable_of_kind(index, "inserter")) do
    check_inserter(inserter, offsets, index, problems)
  end
end

--------------------------------------------------------------------------------
-- Check 5: power
--------------------------------------------------------------------------------

-- A pole's supply area is a square of `supply_radius` around its centre; an
-- entity is powered if its footprint overlaps that square.
local function is_powered(entity, description, index)
  local width, height = size_of(entity, description)
  for _, pole in ipairs(index.poles) do
    local radius = index.catalog[pole.name].supply_radius
    if math.abs(pole.position.x - entity.position.x) < radius + width / 2
        and math.abs(pole.position.y - entity.position.y) < radius + height / 2 then
      return true
    end
  end
  return false
end

local function check_power(index, problems)
  for _, entity in ipairs(index.usable) do
    local description = index.catalog[entity.name]
    if description.needs_power and not is_powered(entity, description, index) then
      add_problem(problems, entity, "is outside every pole's supply area")
    end
  end
end

--------------------------------------------------------------------------------
-- Check 6: wires and networks
--------------------------------------------------------------------------------

-- Groups poles that wires connect (a union-find over entity numbers).
-- `join` ignores numbers that are not poles in the network, such as a pole that
-- was already reported as misaligned.
local function new_network(poles)
  local parent = {}
  for _, pole in ipairs(poles) do
    parent[pole.entity_number] = pole.entity_number
  end

  local function find(number)
    while parent[number] ~= number do
      number = parent[number]
    end
    return number
  end

  local network = {}

  function network.join(first, second)
    if parent[first] and parent[second] then
      parent[find(first)] = find(second)
    end
  end

  ---@return integer
  function network.count()
    local roots, count = {}, 0
    for number in pairs(parent) do
      local root = find(number)
      if not roots[root] then
        roots[root] = true
        count = count + 1
      end
    end
    return count
  end

  return network
end

-- The connectors of the circuit wires, green and red, as a set.
local function circuit_connectors()
  return {[defines.wire_connector_id.circuit_green] = true, [defines.wire_connector_id.circuit_red] = true}
end

-- Whether the wire is a circuit wire: it uses a circuit connector (green or red), not the copper ones of the poles.
local function is_circuit_wire(wire)
  local connectors = circuit_connectors()
  return connectors[wire[2]] == true or connectors[wire[4]] == true
end

-- What is wrong with a wire between two poles, or nil.
local function copper_wire_fault(wire, from, to, index)
  local copper = defines.wire_connector_id.pole_copper
  if kind_of(index, from) ~= "pole" or kind_of(index, to) ~= "pole" then
    return "has a wire that does not join two poles"
  end
  if wire[2] ~= copper or wire[4] ~= copper then
    return "has a wire that does not use the copper connector"
  end
end

-- What is wrong with a circuit wire, or nil: it joins two entities the catalog gives a circuit connection (`circuit = true`), by the same
-- connector at both ends, green or red (a wire joins the connectors of one colour), and is no longer than `circuit_reach` (9 tiles by default).
local function circuit_wire_fault(wire, from, to, index)
  if not (from and to and index.catalog[from.name].circuit and index.catalog[to.name].circuit) then
    return "has a circuit wire to an entity that has no circuit connection"
  end
  if wire[2] ~= wire[4] or not circuit_connectors()[wire[2]] then
    return "has a circuit wire that does not use the green or the red connector at both ends"
  end
  local dx, dy = from.position.x - to.position.x, from.position.y - to.position.y
  local reach = math.min(index.catalog[from.name].circuit_reach or 9, index.catalog[to.name].circuit_reach or 9)
  if math.sqrt(dx * dx + dy * dy) > reach then
    return string.format("has a circuit wire to #%d that is longer than its reach", to.entity_number)
  end
end

-- Each wire is {source number, source connector, target number, target
-- connector}, listed on its source entity. Returns what is wrong with it, or nil.
local function wire_fault(owner, wire, from, to, index)
  if wire[1] ~= owner.entity_number then
    return "lists a wire that starts on another entity"
  end
  if is_circuit_wire(wire) then
    return circuit_wire_fault(wire, from, to, index)
  end
  return copper_wire_fault(wire, from, to, index)
end

local function is_longer_than_reach(from, to, catalog)
  local dx, dy = from.position.x - to.position.x, from.position.y - to.position.y
  local reach = math.min(catalog[from.name].wire_reach, catalog[to.name].wire_reach)
  return math.sqrt(dx * dx + dy * dy) > reach
end

local function check_wire(owner, wire, index, network, problems)
  local from, to = index.by_number[wire[1]], index.by_number[wire[3]]
  local fault = wire_fault(owner, wire, from, to, index)
  if fault then
    add_problem(problems, owner, fault)
    return
  end
  if is_circuit_wire(wire) then
    return -- a circuit wire carries signals and no power: it joins no pole network
  end
  if is_longer_than_reach(from, to, index.catalog) then
    add_problem(problems, owner,
      string.format("has a wire to #%d that is longer than its reach", to.entity_number))
  end
  network.join(from.entity_number, to.entity_number)
end

local function check_wires(index, problems)
  local network = new_network(index.poles)
  for _, owner in ipairs(index.usable) do
    for _, wire in ipairs(owner.wires or {}) do
      check_wire(owner, wire, index, network, problems)
    end
  end
  if network.count() > 1 then
    add_problem(problems, nil, string.format("the poles form %d separate networks", network.count()))
  end
end

-- The networks that circuit wires make: the wires of one colour that meet are one network, and an entity on a green and on a red wire is on
-- a network of each (a machine reports to both). A union-find over a connector and an entity number: gives `find`, which says which network
-- of the colour of `connector` the entity with `number` is on.
---@param index table
---@return fun(connector: any, number: integer): string
local function circuit_groups(index)
  local parent = {}
  local function find(key)
    parent[key] = parent[key] or key
    while parent[key] ~= key do
      key = parent[key]
    end
    return key
  end
  for _, owner in ipairs(index.usable) do
    for _, wire in ipairs(owner.wires or {}) do
      if is_circuit_wire(wire) and index.by_number[wire[3]] then
        parent[find(wire[2] .. ":" .. wire[1])] = find(wire[2] .. ":" .. wire[3])
      end
    end
  end
  return function(connector, number)
    return find(connector .. ":" .. number)
  end
end

-- Check 6, continued: an entity that is switched by a circuit condition (an inserter with one) is on a wire network that a machine reports to, one
-- that sets `read_contents`: else what the condition reads is nothing, and the entity works or stands for no reason. The networks of the two
-- colours are apart, so an inserter on a red wire needs a machine on that red network, whatever a green wire of the machine joins.
local function check_circuit_conditions(index, problems)
  local find, reporting, connectors = circuit_groups(index), {}, {defines.wire_connector_id.circuit_green, defines.wire_connector_id.circuit_red}
  for _, entity in ipairs(index.usable) do
    if entity.control_behavior and entity.control_behavior.read_contents then
      for _, connector in ipairs(connectors) do
        reporting[find(connector, entity.entity_number)] = true
      end
    end
  end
  for _, entity in ipairs(index.usable) do
    if entity.control_behavior and entity.control_behavior.circuit_condition then
      local reported = false
      for _, connector in ipairs(connectors) do
        reported = reported or reporting[find(connector, entity.entity_number)] == true
      end
      if not reported then
        add_problem(problems, entity, "has a circuit condition, and no machine that reports what it holds is on its wire network")
      end
    end
  end
end

--------------------------------------------------------------------------------
-- Check 7: fluids
--------------------------------------------------------------------------------

local UNDERGROUND_PIPE_REACH = 10

-- The key of the tile `distance` steps from the tile of `entity` that lies furthest in `direction`: the only tile of a 1x1 entity, the far
-- end of a pump, which is two tiles long.
local function tile_beyond(index, entity, direction, distance)
  local step = pickup_offsets()[direction]
  local width, height = size_of(entity, index.catalog[entity.name])
  local left, top = entity.position.x - width / 2, entity.position.y - height / 2
  return tile_key(left + (step.x > 0 and width - 1 or 0) + step.x * distance, top + (step.y > 0 and height - 1 or 0) + step.y * distance)
end

local function opposite(direction)
  local directions = defines.direction
  local turned = {
    [directions.north] = directions.south, [directions.south] = directions.north,
    [directions.east] = directions.west, [directions.west] = directions.east,
  }
  return turned[direction]
end

local function is_pipe(index, entity)
  local kind = kind_of(index, entity)
  return kind == "pipe" or kind == "pipe_to_ground" or kind == "pump"
end

-- Whether `piece` (a pipe or an end of an underground pipe) opens on its side `side`: an ordinary pipe on every side, an end
-- of an underground pipe only on the side of its opening, a pump on the two ends it faces along (it is two tiles long).
local function opens_to(index, piece, side)
  local kind = kind_of(index, piece)
  return kind == "pipe" or piece.direction == side or (kind == "pump" and opposite(piece.direction) == side)
end

-- Whether the pipe-like entity `other`, standing on the side `direction` of `entity`, joins it there.
local function joins_on_side(index, entity, other, direction)
  return opens_to(index, entity, direction) and opens_to(index, other, opposite(direction))
end

-- The end of an underground pipe at the other end of the one `entity` is the end of, or nil: the first end in line behind
-- it, within reach, which faces away from it. An end that faces across that line lets it pass.
local function underground_partner(index, entity)
  local direction = opposite(entity.direction)
  local reach = index.catalog[entity.name].reach or UNDERGROUND_PIPE_REACH
  for distance = 1, reach do
    local piece = index.by_tile[tile_beyond(index, entity, direction, distance)]
    if piece and kind_of(index, piece) == "pipe_to_ground" and (piece.direction == direction or piece.direction == entity.direction) then
      return piece.direction == direction and piece or nil
    end
  end
  return nil
end

-- The pipe-like entities next to `entity` that join it, and the other end of the underground pipe it is an end of.
local function joined_to(index, entity, problems)
  local joined = {}
  for _, direction in ipairs(sides()) do
    local other = index.by_tile[tile_beyond(index, entity, direction, 1)]
    if other and is_pipe(index, other) and joins_on_side(index, entity, other, direction) then
      joined[#joined + 1] = other
    end
  end
  if kind_of(index, entity) == "pipe_to_ground" then
    local partner = underground_partner(index, entity)
    if partner then
      joined[#joined + 1] = partner
    elseif not (index.catalog[entity.name].caps and #joined > 0) then -- a cap closes the run of pipes it opens to
      add_problem(problems, entity, "is an end of an underground pipe with no other end behind it within reach")
    end
  end
  return joined
end

-- The entity that stands at the fluid connection of a machine: on the middle tile just outside the side it faces.
local function connection_of(index, machine)
  local description = index.catalog[machine.name]
  local tile_x, tile_y = machine.position.x - description.width / 2, machine.position.y - description.height / 2
  local middle_x, middle_y = tile_x + math.floor(description.width / 2), tile_y + math.floor(description.height / 2)
  local directions = defines.direction
  local outside = {
    [directions.west] = {tile_x - 1, middle_y}, [directions.east] = {tile_x + description.width, middle_y},
    [directions.north] = {middle_x, tile_y - 1}, [directions.south] = {middle_x, tile_y + description.height},
  }
  local at = outside[machine.direction]
  return at and index.by_tile[tile_key(at[1], at[2])]
end

-- Groups entities that join (a union-find over entity numbers, like the one of the wires).
local function new_groups()
  local parent = {}
  local function find(number)
    parent[number] = parent[number] or number
    while parent[number] ~= number do
      number = parent[number]
    end
    return number
  end
  return {
    join = function(first, second) parent[find(first)] = find(second) end,
    same = function(first, second) return find(first) == find(second) end,
    root = find,
  }
end

-- Whether some pipe-like entity has a side that opens onto an empty tile, where the fluid can be brought in.
local function has_open_end(index, pipes)
  for _, entity in ipairs(pipes) do
    for _, direction in ipairs(sides()) do
      if opens_to(index, entity, direction) and not index.by_tile[tile_beyond(index, entity, direction, 1)] then
        return true
      end
    end
  end
  return false
end

-- Whether the machine takes a fluid in: its kind does for every recipe, or for the recipe it is set to.
local function takes_fluid(index, machine)
  local fluid = index.catalog[machine.name].fluid_input
  if type(fluid) == "table" then
    return machine.recipe ~= nil and fluid[machine.recipe] == true
  end
  return fluid == true
end

-- The fluid machines, each with the entity at its fluid connection, and a problem for every one that has none that fits.
local function fluid_machines(index, problems)
  local found = {}
  for _, machine in ipairs(usable_of_kind(index, "machine")) do
    if takes_fluid(index, machine) then
      local piece = connection_of(index, machine)
      if piece and is_pipe(index, piece) and opens_to(index, piece, opposite(machine.direction)) then
        found[#found + 1] = {machine = machine, piece = piece}
      else
        add_problem(problems, machine, "has no pipe at its fluid connection, which faces the way the machine does")
      end
    end
  end
  return found
end

-- The pipe-like entities, grouped by what joins them.
local function pipe_groups(index, problems)
  local pipes, groups = {}, new_groups()
  for _, entity in ipairs(index.usable) do
    if is_pipe(index, entity) then
      pipes[#pipes + 1] = entity
      groups.join(entity.entity_number, entity.entity_number)
      for _, other in ipairs(kind_of(index, entity) == "pump" and {} or joined_to(index, entity, problems)) do -- the pipes beside a pump join it
        groups.join(entity.entity_number, other.entity_number)
      end
    end
  end
  return pipes, groups
end

local function check_fluids(index, problems)
  local machines = fluid_machines(index, problems)
  local pipes, groups = pipe_groups(index, problems)
  local first = machines[1]
  for _, entry in ipairs(machines) do
    if not groups.same(entry.piece.entity_number, first.piece.entity_number) then
      add_problem(problems, entry.machine, "takes its fluid from a network of pipes other than the first machine's")
    end
  end
  for _, entity in ipairs(pipes) do
    if first and not groups.same(entity.entity_number, first.piece.entity_number) then
      add_problem(problems, entity, "belongs to a network of pipes that no machine takes its fluid from")
    end
  end
  if first and not has_open_end(index, pipes) then
    add_problem(problems, nil, "the pipes have no open end to bring the fluid to")
  end
end

--------------------------------------------------------------------------------
-- Check 8: machines whose fluids come in and go out at fixed tiles (a refinery)
--------------------------------------------------------------------------------

-- A connection tile of a machine facing north, as it is when the machine faces the way it does: turned a quarter clockwise for
-- east and a quarter counterclockwise for west. A mirrored machine is flipped across the way it faces first, which swaps its left
-- and right sides (the columns of a machine facing north). A machine that is not square (a boiler) is `width` x `height` facing north.
local function turned_tile(tile, direction, width, height, mirror)
  if mirror then
    tile = {x = width - 1 - tile.x, y = tile.y}
  end
  if direction == defines.direction.east then
    return height - 1 - tile.y, tile.x
  end
  if direction == defines.direction.west then
    return tile.y, width - 1 - tile.x
  end
  return tile.x, tile.y
end

-- The pipe-like entity at each pipe connection of a machine of one flow (a key of its `fluid_connections`: "input" and "output", or
-- the names of boxes), and a problem for each connection that has none. The tiles are from the top-left tile of the machine
-- facing north, and are turned for one that faces east or west, and flipped for one that is mirrored.
local function pieces_at(index, machine, flow, problems)
  local description = index.catalog[machine.name]
  local covers_x, covers_y = size_of(machine, description)
  local left, top = machine.position.x - covers_x / 2, machine.position.y - covers_y / 2
  local pieces = {}
  for _, tile in ipairs(description.fluid_connections[flow] or {}) do
    local x, y = turned_tile(tile, machine.direction, description.width, description.height, machine.mirror)
    local piece = index.by_tile[tile_key(left + x, top + y)]
    if piece and is_pipe(index, piece) then
      pieces[#pieces + 1] = piece
    else
      add_problem(problems, machine, string.format("has no pipe at its %s fluid connection, tile %d,%d of the machine", flow, tile.x, tile.y))
    end
  end
  return pieces
end

-- The pipes at the connections of one network, added to the groups (a network is a name, and a group is kept only if it has a pipe).
local function add_group(groups, label, pieces)
  if #pieces == 0 then
    return
  end
  if not groups.pieces[label] then
    groups.pieces[label] = {}
    groups.labels[#groups.labels + 1] = label
  end
  for _, piece in ipairs(pieces) do
    local list = groups.pieces[label]
    list[#list + 1] = piece
  end
end

-- Whether a machine that has fixed fluid connections faces a way they are worked out for.
local function check_facing(machine, problems)
  local way = machine.direction
  if way ~= nil and way ~= defines.direction.north and way ~= defines.direction.east and way ~= defines.direction.west then
    add_problem(problems, machine, "faces a way its fluid connections are not worked out for")
  end
end

-- The names of the flows of a machine's fluid connections, in alphabetical order.
local function flows_of(description)
  local flows = {}
  for flow in pairs(description.fluid_connections) do
    flows[#flows + 1] = flow
  end
  table.sort(flows)
  return flows
end

-- The pipes of such machines, by the network they are in: the ones at the connections of what they take are in the network
-- "input", and the ones at those of what they give in the network "output", unless the catalog entry says another name for one
-- (`networks = {input = "gas"}`), so that machines can take what others give. A machine that takes two fluids names its boxes
-- (`fluid_connections = {water = ..., gas = ...}`), and each is a network of that name.
local function connection_pieces(index, problems)
  local groups = {labels = {}, pieces = {}}
  for _, machine in ipairs(usable_of_kind(index, "machine")) do
    local description = index.catalog[machine.name]
    if description.fluid_connections then
      check_facing(machine, problems)
      for _, flow in ipairs(flows_of(description)) do
        add_group(groups, (description.networks or {})[flow] or flow, pieces_at(index, machine, flow, problems))
      end
    end
  end
  return groups
end

-- Every piece of `pieces` is in the network of the first, which is the one pipe network of that name.
local function in_one_network(groups, pieces, label, problems)
  for _, piece in ipairs(pieces) do
    if not groups.same(piece.entity_number, pieces[1].entity_number) then
      add_problem(problems, piece, string.format("is at a %s fluid connection that another network of pipes than the first one's serves", label))
    end
  end
end

-- Which network a pipe is in: the name of the first group that has it, or neither (nil).
local function label_of(groups, pipe, fluid_groups)
  for _, label in ipairs(fluid_groups.labels) do
    if groups.same(pipe.entity_number, fluid_groups.pieces[label][1].entity_number) then
      return label
    end
  end
  return nil
end

-- The networks are as many as their names, each has an open end, and no pipe is in none.
local function check_networks(index, problems, fluid_groups)
  local pipes, groups = pipe_groups(index, problems)
  local labels = fluid_groups.labels
  for _, label in ipairs(labels) do
    in_one_network(groups, fluid_groups.pieces[label], label, problems)
  end
  for first = 1, #labels do
    for second = first + 1, #labels do
      if groups.same(fluid_groups.pieces[labels[first]][1].entity_number, fluid_groups.pieces[labels[second]][1].entity_number) then
        add_problem(problems, nil, string.format("the pipes of the %s fluid and those of the %s fluid are one network", labels[first], labels[second]))
      end
    end
  end
  local ends = {}
  for _, pipe in ipairs(pipes) do
    local label = label_of(groups, pipe, fluid_groups)
    if label then
      ends[label] = ends[label] or {}
      ends[label][#ends[label] + 1] = pipe
    else
      add_problem(problems, pipe, "belongs to a network of pipes that no machine takes its fluid from or gives its fluid to")
    end
  end
  for _, label in ipairs(labels) do
    if not has_open_end(index, ends[label] or {}) then
      add_problem(problems, nil, string.format("the pipes of the %s fluid have no open end", label))
    end
  end
end

local function check_fluid_connections(index, problems)
  local groups = connection_pieces(index, problems)
  if #groups.labels > 0 then
    check_networks(index, problems, groups)
  end
end

---------------------------------------------------------------------------------
-- Check 9: how far a run of pipes spans
---------------------------------------------------------------------------------

-- The most tiles a run of pipes may span along a side: the game stops the flow of a longer one (`config.fluid_pipeline_tiles`).
local PIPELINE_TILES = 320

-- The box of each run of pipes, by the run: the pipes and underground pipes that join, a pump ending a run.
local function pipeline_runs(index)
  local pipes, groups = {}, new_groups()
  for _, entity in ipairs(index.usable) do
    if is_pipe(index, entity) and kind_of(index, entity) ~= "pump" then
      pipes[#pipes + 1] = entity
      for _, other in ipairs(joined_to(index, entity, {})) do -- check 7 reports what is wrong with the joins
        if kind_of(index, other) ~= "pump" then
          groups.join(entity.entity_number, other.entity_number)
        end
      end
    end
  end
  local boxes, found = {}, {}
  for _, pipe in ipairs(pipes) do
    local run, x, y = groups.root(pipe.entity_number), pipe.position.x, pipe.position.y
    if not boxes[run] then
      boxes[run] = {first = pipe, west = x, east = x, north = y, south = y}
      found[#found + 1] = boxes[run]
    end
    local box = boxes[run]
    box.west, box.east = math.min(box.west, x), math.max(box.east, x)
    box.north, box.south = math.min(box.north, y), math.max(box.south, y)
  end
  return found
end

local function check_pipeline_lengths(index, problems)
  for _, box in ipairs(pipeline_runs(index)) do
    local span = math.max(box.east - box.west, box.south - box.north) + 1
    if span > PIPELINE_TILES then
      add_problem(problems, box.first, string.format("is in a run of pipes %d tiles long, more than the %d a pipeline may span", span, PIPELINE_TILES))
    end
  end
end

--------------------------------------------------------------------------------

---@class bpgen.CatalogEntry  what the validator knows about one entity name
---@field kind "belt"|"machine"|"chest"|"inserter"|"pole"|"lamp"|"panel"|"pipe"|"pipe_to_ground"|"pump"
---@field width number  tiles
---@field height number  tiles
---@field turns? boolean  the entity covers `height` x `width` tiles when it faces east or west (a splitter)
---@field needs_power? boolean
---@field reach? number  inserters only: tiles away that it picks up and drops, 1 by default (2 for a long-handed inserter); underground pipes: how far apart their two ends may be, 10 by default
---@field fluid_input? boolean|table<string, true>  machines only: it takes a fluid in, in the middle of the side it faces, for every recipe (true) or for the recipes named
---@field fluid_connections? table<string, {x: integer, y: integer}[]>  machines only: the tiles of its pipe connections, from its top-left tile as it faces north (it has to), by flow: those of the fluids it takes (`input`) and those of the fluids it gives (`output`), or a name for each box (a machine that takes two fluids)
---@field networks? table<string, string>  machines with `fluid_connections` only: the name of the network of pipes that the connections of each flow are in, the name of the flow unless said (a machine that takes what another gives names the same network)
---@field caps? boolean  underground pipes only: an end with no other end may close a run of pipes it opens to
---@field supply_radius? number  poles only
---@field wire_reach? number  poles only

---@param entities table[]  normally bpgen.Entity, but damaged ones (no number, no position) are what it exists to report
---@param catalog table<string, bpgen.CatalogEntry>  keyed by entity name
---@return string[] problems  empty when the blueprint passed
function validator.validate(entities, catalog)
  local problems = {}
  local index = index_entities(entities, catalog, problems)
  find_overlaps(index, problems)
  check_inserters(index, problems)
  check_power(index, problems)
  check_wires(index, problems)
  check_circuit_conditions(index, problems)
  check_fluids(index, problems)
  check_fluid_connections(index, problems)
  check_pipeline_lengths(index, problems)
  return problems
end

return validator
