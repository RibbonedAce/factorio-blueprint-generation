-- tests/support/world.lua
-- A generated blueprint in the real game: placed on flat ground with its modules, filters and mirroring, powered by an electric energy interface,
-- its belts of what comes in kept full and its pipes fed by infinity pipes, and the ends of its belts watched for the product. Test tooling only; it
-- needs the game, so it runs under Factorio Test and not under busted.

local world = {}

-- The blueprint is placed this many tiles from the middle of the map, east and south, so that its top left and what comes in at its west edge are on
-- the ground of the map's own generation, away from the start.
world.ORIGIN = 400

-- What the player puts into each machine of a pair of the Kovarex process, as the message of a blueprint says: 80 U-235, a pair then holding the 160
-- that the process extracts above.
world.KOVAREX_SEED = 80

-- Flat, empty ground under the area of the blueprint and of what comes in, so that nothing of the map is in the way. Returns the area.
---@param surface LuaSurface
---@param entities bpgen.Entity[]
---@param inputs bpgen.Supply[]
---@return BoundingBox
local function clear_ground(surface, entities, inputs)
  local origin = world.ORIGIN
  local left, top, right, bottom = 0, 0, 0, 0
  for _, thing in ipairs(entities) do
    left, top = math.min(left, thing.position.x), math.min(top, thing.position.y)
    right, bottom = math.max(right, thing.position.x), math.max(bottom, thing.position.y)
  end
  for _, input in ipairs(inputs) do
    left, top = math.min(left, input.x), math.min(top, input.y)
  end
  local area = {{origin + left - 10, origin + top - 10}, {origin + right + 10, origin + bottom + 10}}
  surface.request_to_generate_chunks({origin + (left + right) / 2, origin + (top + bottom) / 2}, math.ceil(math.max(right - left, bottom - top) / 64) + 2)
  surface.force_generate_chunk_requests()
  for _, thing in ipairs(surface.find_entities_filtered{area = area}) do
    thing.destroy()
  end
  local tiles = {}
  for x = area[1][1], area[2][1] do
    for y = area[1][2], area[2][2] do
      tiles[#tiles + 1] = {name = "refined-concrete", position = {x, y}}
    end
  end
  surface.set_tiles(tiles)
  return area
end

-- What a blueprint entity can say that placing it handles: a field not in this set is not applied, so it is an error, and not a setting that is silently
-- missing from the placed blueprint (a paste applies all of them).
local HANDLED_FIELDS = {
  entity_number = true, name = true, position = true, direction = true, type = true, recipe = true, mirror = true, items = true,
  filters = true, use_filters = true, control_behavior = true, wires = true, override_stack_size = true,
  icon = true, always_show = true, -- the picture of a display panel: a label, which changes nothing of what the blueprint does
}

-- The circuit settings of a blueprint entity, as the game names them on the placed entity: the blueprint's `circuit_enabled` and `read_contents` are
-- `circuit_enable_disable` and `circuit_read_contents` there. Any other setting is an error.
---@param created LuaEntity
---@param settings table
local function apply_control_behavior(created, settings)
  local behavior = created.get_or_create_control_behavior()
  for key, value in pairs(settings) do
    if key == "circuit_enabled" then
      behavior.circuit_enable_disable = value
    elseif key == "circuit_condition" then
      behavior.circuit_condition = value
    elseif key == "read_contents" then
      behavior.circuit_read_contents = value
    elseif key == "include_in_crafting" then
      behavior.include_in_crafting = value
    else
      error("the test does not apply the circuit setting " .. key .. " of " .. created.name)
    end
  end
end

-- Places the entities of the blueprint. Returns every entity placed (by the blueprint's number for it), the machines and one pole.
---@return table<integer, LuaEntity> placed
---@return LuaEntity[] machines
---@return LuaEntity pole
local function place(entities, surface, force)
  local origin = world.ORIGIN
  local placed, machines, pole = {}, {}, nil
  for _, entity in ipairs(entities) do
    for key in pairs(entity) do
      assert(HANDLED_FIELDS[key], "the test does not apply the field " .. key .. " of " .. entity.name .. " (see HANDLED_FIELDS in tests/support/world.lua)")
    end
    local created = surface.create_entity{
      name = entity.name, position = {x = entity.position.x + origin, y = entity.position.y + origin}, direction = entity.direction,
      force = force, type = entity.type, recipe = entity.recipe, mirror = entity.mirror, raise_built = false,
    }
    assert(created, "the game did not place " .. entity.name .. " at " .. serpent.line(entity.position, {comment = false}))
    placed[entity.entity_number] = created
    for _, request in ipairs(entity.items or {}) do
      local slots = #request.items.in_inventory
      local inserted = created.get_module_inventory().insert{name = request.id.name, count = slots}
      assert(inserted == slots, entity.name .. " took " .. inserted .. " of " .. slots .. " " .. request.id.name)
    end
    for _, filter in ipairs(entity.filters or {}) do
      created.set_filter(filter.index, filter.name)
    end
    if entity.use_filters then
      created.use_filters = true -- the filters only count when the inserter is set to use them (the checkbox of its window)
    end
    if entity.control_behavior then
      apply_control_behavior(created, entity.control_behavior)
    end
    if entity.override_stack_size then
      created.inserter_stack_size_override = entity.override_stack_size -- the export inserters of a pair of the Kovarex process take one item a swing
    end
    if entity.recipe == "kovarex-enrichment-process" then
      assert(created.insert{name = "uranium-235", count = world.KOVAREX_SEED} == world.KOVAREX_SEED, "the seed did not fit the machine")
    end
    if entity.recipe or created.type == "furnace" then
      machines[#machines + 1] = created
    elseif created.type == "electric-pole" and not pole then
      pole = created
    end
  end
  -- The wires of the blueprint, as pasting it makes them (the game connects a pole it is given only to the poles near it that it picks itself, and so
  -- leaves a group of poles apart that the blueprint wires to the rest). A wire longer than the pole reaches is not made, as in a paste.
  for _, entity in ipairs(entities) do
    for _, wire in ipairs(entity.wires or {}) do
      placed[wire[1]].get_wire_connector(wire[2], true).connect_to(placed[wire[3]].get_wire_connector(wire[4], true), false, defines.wire_origin.player)
    end
  end
  return placed, machines, pole
end

-- An electric energy interface near a pole, with more power than the blueprint can draw.
---@return LuaEntity
local function power(surface, force, pole)
  local around = {x = math.floor(pole.position.x), y = math.floor(pole.position.y)}
  for dx = -4, 4 do
    for dy = -5, 5 do
      local at = {x = around.x + dx, y = around.y + dy}
      if surface.can_place_entity{name = "electric-energy-interface", position = at, force = force} then
        local interface = surface.create_entity{name = "electric-energy-interface", position = at, force = force}
        interface.electric_buffer_size = 1e15
        interface.power_production = 1e12
        interface.energy = 1e15
        if interface.electric_network_id == pole.electric_network_id then
          return interface
        end
        interface.destroy()
      end
    end
  end
  error("no electric energy interface could be placed in the supply area of the pole at " .. serpent.line(pole.position, {comment = false}))
end

-- The belts that bring an item in (each with the item to keep on both lanes of it); the pipes that bring a fluid in are given an infinity pipe.
---@return {belt: LuaEntity, item: string}[]
local function connect_inputs(surface, force, inputs)
  local origin = world.ORIGIN
  local feeds = {}
  for _, input in ipairs(inputs) do
    local x, y = origin + input.x + 0.5, origin + input.y + 0.5
    if input.type == "fluid" then
      local pipe = assert(surface.create_entity{name = "infinity-pipe", position = {x - 1, y}, force = force}, "no infinity pipe at the entry of " .. input.item)
      pipe.set_infinity_pipe_filter{name = input.item, percentage = 1, mode = "at-least"}
    else
      local belts = surface.find_entities_filtered{area = {{x - 0.4, y - 0.4}, {x + 0.4, y + 0.4}}, type = {"transport-belt", "underground-belt"}}
      assert(#belts == 1, "the entry of " .. input.item .. " at " .. serpent.line({input.x, input.y}) .. " is " .. #belts .. " belts")
      feeds[#feeds + 1] = {belt = belts[1], item = input.item}
    end
  end
  return feeds
end

-- The belts that end where nothing takes from them: the end of the belt of the product, and of what is left over.
---@return LuaEntity[]
local function belt_ends(surface, area)
  local taken = {}
  for _, inserter in ipairs(surface.find_entities_filtered{area = area, type = "inserter"}) do
    local target = inserter.pickup_target
    if target then
      taken[target.unit_number] = true
    end
  end
  local ends = {}
  for _, belt in ipairs(surface.find_entities_filtered{area = area, type = {"transport-belt", "underground-belt"}}) do
    if #belt.belt_neighbours.outputs == 0 and not taken[belt.unit_number]
      and not (belt.type == "underground-belt" and belt.belt_to_ground_type == "input") then
      ends[#ends + 1] = belt
    end
  end
  return ends
end

---@class bpgen.World
---@field surface LuaSurface
---@field force LuaForce
---@field area BoundingBox  the ground cleared for it
---@field placed table<integer, LuaEntity>  every entity, by the blueprint's number for it
---@field machines LuaEntity[]  the machines with a recipe and the furnaces
---@field interface LuaEntity  what powers it
---@field network uint32  the electric network the interface was on when the blueprint was built, which everything that needs power has to be on
---@field feeds {belt: LuaEntity, item: string}[]  the belts of what comes in
---@field ends LuaEntity[]  the ends of belts that nothing takes from

-- Places a blueprint and powers it and joins what comes in. A blueprint that says nothing of what comes in (the original design) is placed and
-- powered only, with no feeds.
---@param result bpgen.Generated
---@param surface LuaSurface
---@param force LuaForce
---@return bpgen.World
function world.build(result, surface, force)
  local area = clear_ground(surface, result.entities, result.inputs or {})
  local placed, machines, pole = place(result.entities, surface, force)
  local interface = power(surface, force, pole)
  local feeds = result.inputs and connect_inputs(surface, force, result.inputs) or {}
  return {
    surface = surface, force = force, area = area, placed = placed, machines = machines, interface = interface, network = interface.electric_network_id,
    feeds = feeds, ends = belt_ends(surface, area),
  }
end

-- Looks for the ends of belts again, which a test does a tick or two after the blueprint is placed: the game works out what each inserter takes from only then,
-- and a belt that an inserter takes from (the ring of a chest) is not an end that the product is drained from.
---@param built bpgen.World
function world.find_ends(built)
  built.ends = belt_ends(built.surface, built.area)
end

-- Takes a blueprint away again, with whatever was built on its ground.
---@param built bpgen.World
function world.clear(built)
  for _, thing in ipairs(built.surface.find_entities_filtered{area = built.area}) do
    thing.destroy()
  end
end

-- Keeps the belts of what comes in full on both lanes, and takes the product off the ends of the belts, as the player's belt away from the
-- blueprint would. Only the product is taken, so that nothing else that backs up at an end is lost.
---@param built bpgen.World
---@param product string
function world.keep_flowing(built, product)
  for _, feed in ipairs(built.feeds) do
    for line = 1, 2 do
      local lane = feed.belt.get_transport_line(line)
      while lane.can_insert_at_back() do
        lane.insert_at_back{name = feed.item}
      end
    end
  end
  for _, belt in ipairs(built.ends) do
    for line = 1, 2 do
      local lane = belt.get_transport_line(line)
      local count = lane.get_item_count(product)
      if count > 0 then
        lane.remove_item{name = product, count = count}
      end
    end
  end
end

return world
