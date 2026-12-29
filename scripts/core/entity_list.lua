-- scripts/core/entity_list.lua
-- The entity list of a blueprint: blueprints identify entities by number, so an entity gets its number as it is added, from 1
-- and with no gaps. Pure, like scripts/layout.lua.

local entity_list = {}

-- Adds `entity` at the end of `list` and gives it the number of its place.
---@param list bpgen.Entity[]
---@param entity bpgen.NewEntity
---@return bpgen.Entity
function entity_list.append(list, entity)
  local numbered = entity --[[@as bpgen.Entity]] -- it gets its number just below
  list[#list + 1] = numbered
  numbered.entity_number = #list
  return numbered
end

-- Records a copper wire between two poles. Each wire is stored once, on the pole it starts from, as {from number, connector, to number,
-- connector}.
---@param from bpgen.Entity
---@param to bpgen.Entity
function entity_list.connect_poles(from, to)
  local connector = defines.wire_connector_id.pole_copper
  from.wires = from.wires or {}
  from.wires[#from.wires + 1] = {from.entity_number, connector, to.entity_number, connector}
end

-- Records a circuit wire between two entities that have a circuit connection (a machine and an inserter that reads it, say): green, or red when
-- `colour` says so. Stored once, on the entity it starts from, as the copper wires of the poles are. The wires of one colour make a network of
-- their own, so two entities that share a machine can be on networks that do not meet (the machine reports to the green and to the red).
---@param from bpgen.Entity
---@param to bpgen.Entity
---@param colour? "red"|"green"  default green
function entity_list.connect_circuit(from, to, colour)
  assert(colour == nil or colour == "red" or colour == "green", "entity_list: a circuit wire is red or green")
  local connector = colour == "red" and defines.wire_connector_id.circuit_red or defines.wire_connector_id.circuit_green
  from.wires = from.wires or {}
  from.wires[#from.wires + 1] = {from.entity_number, connector, to.entity_number, connector}
end

-- Sets an inserter to take one item only (of normal quality), as the game's blueprint says it.
---@param inserter bpgen.Entity
---@param item string
function entity_list.set_filter(inserter, item)
  inserter.filters, inserter.use_filters = {{index = 1, name = item, quality = "normal", comparator = "="}}, true
end

-- The wires of an entity that is kept, in the numbers of the list it is kept in: a wire to an entity that is gone is left out.
---@param wires table[]
---@param numbers table<integer, integer>  the new number of each entity that is kept, by its old one
---@return table[]
local function renumbered_wires(wires, numbers)
  local kept = {}
  for _, wire in ipairs(wires) do
    local to = numbers[wire[3]]
    if to then
      kept[#kept + 1] = {numbers[wire[1]], wire[2], to, wire[4]}
    end
  end
  return kept
end

-- Takes the entities at the places in `gone` out of `list` and numbers the rest again from 1 with no gap, as a list is: the wires they have are changed to
-- the new numbers, and those that lead to an entity that is gone are dropped.
---@param list bpgen.Entity[]
---@param gone table<integer, true>  the places in the list of the entities that go
function entity_list.remove(list, gone)
  local kept, numbers = {}, {}
  for place, entity in ipairs(list) do
    if not gone[place] then
      kept[#kept + 1] = entity
      numbers[entity.entity_number] = #kept
    end
  end
  for place = #list, 1, -1 do
    list[place] = nil
  end
  for place, entity in ipairs(kept) do
    list[place], entity.entity_number = entity, place
    entity.wires = entity.wires and renumbered_wires(entity.wires, numbers) or nil
  end
end

-- Adds the entities of `source` to `target`, each moved `dx` tiles east and `dy` tiles south and numbered after the ones in `target`,
-- and the wires of `source` with them (a wire says the numbers of the two entities it joins, which are not the same any more). The
-- entities of `source` are left as they are. For putting blueprints made apart into one (see scripts/layout/plants/item_fluid_chain.lua).
---@param target bpgen.Entity[]
---@param source bpgen.Entity[]  numbered from 1 with no gap, as an entity list is
---@param dx number
---@param dy number
---@return bpgen.Entity[] added  the new entities, in the order of `source`
function entity_list.merge(target, source, dx, dy)
  local added, numbers = {}, {}
  for index, entity in ipairs(source) do
    ---@type table<string, any>
    local copy = {}
    for key, value in pairs(entity) do
      copy[key] = value
    end
    copy.position, copy.wires = {x = entity.position.x + dx, y = entity.position.y + dy}, nil
    entity_list.append(target, copy --[[@as bpgen.NewEntity]])
    numbers[entity.entity_number], added[index] = copy.entity_number, copy
  end
  for index, entity in ipairs(source) do
    if entity.wires then
      local wires = {}
      for _, wire in ipairs(entity.wires) do
        wires[#wires + 1] = {numbers[wire[1]], wire[2], numbers[wire[3]], wire[4]}
      end
      added[index].wires = wires
    end
  end
  return added
end

return entity_list
