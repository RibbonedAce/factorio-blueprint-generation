-- spec/generator/output/product_chest_spec.lua
-- The chest at the end of the belt of product (see scripts/generator/output/product_chest.lua): a chest where the one inserter drops, or a ring of inserters of
-- the right speed around a chest at the end of the belt. Positions are TILES (see scripts/core/grid.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, ...) the editor cannot see

local builders = require("spec.support.builders")
local grid = require("scripts.core.grid")
local output_side = require("scripts.layout.output_side")
local product_chest = require("scripts.generator.output.product_chest")

local NAMES = builders.NAMES
local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

-- The last column of a blueprint: `count` machines of 3 x 3 with `inserters` output inserters each, in the tile column 10, and the belt of their product in
-- the column 11. With one machine and one inserter the belt is 3 tiles from row 0; with two machines of one inserter each it ends in row 5.
local function final_column(count, inserters)
  local entities = {}
  output_side.add(entities, {
    column = {first_row = 0, spacing = 3, size = 3, count = count}, inserters = inserters, winds = false, inserter = NAMES.inserter, belt = NAMES.belt,
    pole = NAMES.pole, pole_reach = 2, pole_wire_distance = 7.5, inserter_column = 10,
  })
  return entities
end

local function request(changes)
  return builders.merged({
    chest = "iron-chest", names = NAMES, rate = 30, pole = NAMES.pole, pole_wire_distance = 7.5, size_of = function() return 1, 1 end,
    inserters = {{name = NAMES.inserter, per_minute = 45}, {name = NAMES.fast_inserter, per_minute = 140}, {name = NAMES.bulk_inserter, per_minute = 280}},
  }, changes)
end

-- What the entities with the name are, as {x, y, direction} of their tiles, from the top row and left to right.
local function things(entities, name, first)
  local found = {}
  for place = first or 1, #entities do
    local entity = entities[place]
    if entity.name == name then
      local tile = grid.top_left_tile(entity.position)
      found[#found + 1] = {tile.x, tile.y, entity.direction}
    end
  end
  table.sort(found, function(a, b) return a[2] ~= b[2] and a[2] < b[2] or a[2] == b[2] and a[1] < b[1] end)
  return found
end

-- The same, in tiles from the tile (`x`, `y`).
local function around(found, x, y)
  local moved = {}
  for index, thing in ipairs(found) do
    moved[index] = {thing[1] - x, thing[2] - y, thing[3]}
  end
  return moved
end

describe("product_chest", function()
  describe("with one inserter", function()
    it("takes the belt away and puts the chest on the tile the inserter dropped on", function()
      local entities = final_column(1, 1)

      local result = product_chest.add(entities, request())

      assert.are.same({}, things(entities, NAMES.belt))
      assert.are.same({{11, 0}}, things(entities, "iron-chest"))
      assert.is_true(result.direct)
    end)

    it("keeps the inserter and its pole, numbered from 1 with no gap", function()
      local entities = final_column(1, 1)

      product_chest.add(entities, request())

      local numbers = {}
      for _, entity in ipairs(entities) do
        numbers[#numbers + 1] = entity.entity_number
      end
      assert.are.same({{10, 0, west}}, things(entities, NAMES.inserter))
      assert.are.equal(1, #things(entities, NAMES.pole))
      assert.are.same({1, 2, 3}, numbers)
    end)
  end)

  describe("with more", function()
    -- The ring is drawn in the rows after the belt: the entities added after the ones of the column.
    local function ring(count_rate, changes)
      local entities = final_column(2, 1)
      local before = #entities
      local result = product_chest.add(entities, request(builders.merged({rate = count_rate}, changes)))
      return entities, before, result
    end

    it("draws the ring of four as the blueprint of the owner does, round a chest three rows under the end of the belt", function()
      local entities, before = ring(3000)

      local chest = things(entities, "iron-chest")[1]
      assert.are.same({11, 8}, {chest[1], chest[2]})
      assert.are.same({{0, -2, east}, {1, -2, east}, {2, -2, south}, {2, -1, south}, {-2, 0, north}, {2, 0, south}, {-2, 1, north}, {2, 1, south},
        {-2, 2, north}, {-1, 2, west}, {0, 2, west}, {1, 2, west}, {2, 2, west}}, around(things(entities, NAMES.belt, before + 1), chest[1], chest[2]))
      assert.are.same({{0, -1, north}, {-1, 0, west}, {1, 0, east}, {0, 1, south}}, around(things(entities, NAMES.bulk_inserter), chest[1], chest[2]))
    end)

    it("puts a pole inside the ring, wired to a pole of the blueprint", function()
      local entities, before = ring(3000)

      local chest = things(entities, "iron-chest")[1]
      local pole = things(entities, NAMES.pole, before + 1)[1]
      local ring_pole
      for place = before + 1, #entities do
        if entities[place].name == NAMES.pole then
          ring_pole = entities[place]
        end
      end
      local wired = false
      for _, entity in ipairs(entities) do
        for _, wire in ipairs(entity.wires or {}) do
          wired = wired or wire[3] == ring_pole.entity_number
        end
      end
      assert.are.same({1, -1}, {pole[1] - chest[1], pole[2] - chest[2]})
      assert.is_true(wired)
    end)

    it("ends the belt above the chest for one inserter, which is the slowest tier that moves the rate", function()
      local entities, before, result = ring(40)

      local chest = things(entities, "iron-chest")[1]
      assert.are.same({{0, -2, south}}, around(things(entities, NAMES.belt, before + 1), chest[1], chest[2]))
      assert.are.same({{0, -1, north}}, around(things(entities, NAMES.inserter, before + 1), chest[1], chest[2]))
      assert.are.same({1, 45}, {result.inserters, result.capacity})
    end)

    it("takes the fast inserter when the plain one moves too little, and one is enough", function()
      local entities, _, result = ring(100)

      assert.are.same({1, 140}, {result.inserters, result.capacity})
      assert.are.equal(1, #things(entities, NAMES.fast_inserter))
    end)

    it("takes as many of the best inserter as it needs when no single one moves the rate", function()
      local entities, _, result = ring(500)

      assert.are.same({2, 560}, {result.inserters, result.capacity})
      assert.are.equal(2, #things(entities, NAMES.bulk_inserter))
    end)

    it("takes the east side after the north one, the south side third and the west side last", function()
      local entities, before = ring(800)

      local chest = things(entities, "iron-chest")[1]
      assert.are.same({{0, -1, north}, {1, 0, east}, {0, 1, south}}, around(things(entities, NAMES.bulk_inserter), chest[1], chest[2]))
      assert.are.equal(9, #things(entities, NAMES.belt, before + 1)) -- the belt goes round three sides and no further
    end)

    it("stops at four inserters, and says what they move when it is less than the rate", function()
      local entities, _, result = ring(3000)

      assert.are.equal(4, #things(entities, NAMES.bulk_inserter))
      assert.are.same({4, 1120}, {result.inserters, result.capacity})
    end)

    it("is put further down, the belt running on to it, when something stands in its way", function()
      local entities = final_column(2, 1)
      entities[#entities + 1] = {name = NAMES.pole, position = grid.position(9, 8), entity_number = #entities + 1}

      product_chest.add(entities, request({rate = 3000}))

      local chest = things(entities, "iron-chest")[1]
      assert.are.same({11, 9}, {chest[1], chest[2]})
      assert.are.same({11, 6, south}, things(entities, NAMES.belt)[7])
    end)

    it("gives the belt that goes on the tier of the end of the belt it goes on from", function()
      local entities = final_column(2, 1)
      for _, entity in ipairs(entities) do
        if entity.name == NAMES.belt then
          entity.name = "fast-transport-belt"
        end
      end
      local names = builders.merged(NAMES, {tiers = {{belt = NAMES.belt}, {belt = "fast-transport-belt"}}})

      product_chest.add(entities, request({names = names, rate = 3000}))

      assert.are.equal(0, #things(entities, NAMES.belt))
      assert.are.equal(6 + 13, #things(entities, "fast-transport-belt"))
    end)
  end)

  describe("with no belt of product", function()
    it("does nothing", function()
      local entities = {{name = NAMES.pole, entity_number = 1, position = grid.position(0, 0)}}

      assert.is_nil(product_chest.add(entities, request()))
      assert.are.equal(1, #entities)
    end)
  end)
end)
