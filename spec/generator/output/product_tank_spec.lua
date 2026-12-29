-- spec/generator/output/product_tank_spec.lua
-- The storage tank at the open end of the pipe of the product (see scripts/generator/output/product_tank.lua): which way it stands, and where it goes when something is in
-- the way. Positions are TILES (see scripts/core/grid.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, ...) the editor cannot see

local entity_list = require("scripts.core.entity_list")
local grid = require("scripts.core.grid")
local product_tank = require("scripts.generator.output.product_tank")

local north, east = defines.direction.north, defines.direction.east

-- The tank of the base game: 3 x 3, with a pipe connection at a corner of each side, as it faces north (the tile outside its body that a pipe stands on, from its
-- top-left tile).
local VANILLA = {{x = 0, y = -1}, {x = 2, y = 3}, {x = 3, y = 0}, {x = -1, y = 2}}

-- A blueprint with a pipe in the column 10 from the row 0 to the row 5, with a pipe beside it in the column 4 that goes further down and a pole.
local function with_pipe()
  local entities = {}
  for row = 0, 5 do
    entity_list.append(entities, {name = "pipe", position = grid.position(10, row)})
  end
  return entities
end

local function request(changes)
  local made = {tank = "storage-tank", size = 3, connections = VANILLA, pipe = "pipe", size_of = function() return 1, 1 end}
  for key, value in pairs(changes or {}) do
    made[key] = value
  end
  return made
end

-- The tiles a tank covers, as a set of "x,y".
local function body_of(tank, size)
  local tile, covered = grid.top_left_tile(tank.position, size, size), {}
  for dx = 0, size - 1 do
    for dy = 0, size - 1 do
      covered[(tile.x + dx) .. "," .. (tile.y + dy)] = true
    end
  end
  return covered
end

-- The entity of the name that is last in the list.
local function last_named(entities, name)
  for place = #entities, 1, -1 do
    if entities[place].name == name then
      return entities[place]
    end
  end
  error("no " .. name)
end

describe("product_tank", function()
  it("puts the tank straight under the end of the pipe, with the connection at its top left on the last tile of the pipe", function()
    local entities = with_pipe()

    local result = product_tank.add(entities, request())

    local tank = last_named(entities, "storage-tank")
    assert.are.same({10, 6}, {grid.top_left_tile(tank.position, 3, 3).x, grid.top_left_tile(tank.position, 3, 3).y})
    assert.are.same({north, 0, 0}, {tank.direction, result.turns, result.run})
  end)

  it("numbers the tank after the entities there are, from 1 with no gap", function()
    local entities = with_pipe()

    product_tank.add(entities, request())

    assert.are.equal(7, #entities)
    assert.are.equal(7, entities[7].entity_number)
  end)

  it("is put beside the pipe, turned, when something is in the way under it", function()
    local entities = with_pipe()
    entity_list.append(entities, {name = "pole", position = grid.position(11, 7)}) -- in the body of the tank that stands under the pipe

    local result = product_tank.add(entities, request())

    local tank = last_named(entities, "storage-tank")
    assert.is_nil(body_of(tank, 3)["11,7"])
    assert.are.equal(0, result.run)
    assert.is_not_nil(tank)
  end)

  it("keeps the connections that do not join the pipe off anything that is there", function()
    local entities = with_pipe()
    entity_list.append(entities, {name = "pipe", position = grid.position(12, 9)}) -- where the south connection of the tank under the pipe would join this pipe

    product_tank.add(entities, request())

    local tank = last_named(entities, "storage-tank")
    local body = body_of(tank, 3)
    assert.is_nil(body["12,9"])
    assert.are_not.same({10, 6}, {grid.top_left_tile(tank.position, 3, 3).x, grid.top_left_tile(tank.position, 3, 3).y})
  end)

  it("runs the pipe on south, a tile at a time, when walls on both sides leave no room beside it", function()
    local entities = with_pipe()
    for row = 4, 30 do
      for _, column in ipairs({5, 6, 7, 8, 9, 11, 12, 13, 14, 15}) do
        entity_list.append(entities, {name = "wall", position = grid.position(column, row)})
      end
    end
    local before = #entities

    local result = product_tank.add(entities, request())

    local tank = last_named(entities, "storage-tank")
    assert.is_true(result.run > 0)
    assert.are.equal(before + result.run + 1, #entities) -- the pipes of the run and the tank
    assert.is_true(grid.top_left_tile(tank.position, 3, 3).y > 30)
    assert.are.same({10, 5 + result.run}, {grid.top_left_tile(entities[before + result.run].position).x, grid.top_left_tile(entities[before + result.run].position).y})
  end)

  it("turns a tank with one connection, in the middle of its north side, a quarter clockwise to stand west of the pipe when it fits neither under it nor east of it", function()
    local entities = with_pipe()
    entity_list.append(entities, {name = "wall", position = grid.position(10, 7)}) -- in the way of the tank under the end of the pipe, which faces north
    entity_list.append(entities, {name = "wall", position = grid.position(12, 5)}) -- in the way of the tank east of it, which faces west

    local result = product_tank.add(entities, request({connections = {{x = 1, y = -1}}}))

    -- one quarter turn takes the connection to the middle of the east side, the tile (3, 1) from the top left: the tank stands west of the last tile of the pipe (10, 5)
    local tank = last_named(entities, "storage-tank")
    assert.are.same({1, east, 7, 4}, {result.turns, tank.direction, grid.top_left_tile(tank.position, 3, 3).x, grid.top_left_tile(tank.position, 3, 3).y})
  end)

  it("does nothing for a blueprint with no pipe", function()
    local entities = {{name = "belt", entity_number = 1, position = grid.position(0, 0)}}

    assert.is_nil(product_tank.add(entities, request()))
    assert.are.equal(1, #entities)
  end)
end)
