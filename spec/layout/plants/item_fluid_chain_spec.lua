-- spec/layout/plants/item_fluid_chain_spec.lua
-- The blueprint of a recipe that takes items and a fluid, that puts the belts part (a block of furnaces), the plants part and the final plants
-- into one (see scripts/layout/plants/item_fluid_chain.lua). Positions are TILES: the top-left tile an entity covers, with y growing down (see
-- scripts/core/grid.lua). The plants part is drawn for 2 refineries of 5 x 5 and 3 plants of 3 x 3 that take two fluids (see
-- spec/layout/plants/fluid_plant_spec.lua): their belt is the column 14 and it ends in the row 8, and the refineries end in the row 9. The belts part is a
-- stand-in: a furnace of 2 x 2 with an inserter on each side and a belt on each, the belt of raw items first (the column 0), the product belt
-- the column 5 (rows 0 to 3). The final plants are drawn for 2 plants of 3 x 3 (see spec/layout/plants/item_fluid_plants_spec.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local grid = require("scripts.core.grid")
local item_fluid_chain = require("scripts.layout.plants.item_fluid_chain")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES
local range = builders.range
local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west

local function refinery_boxes()
  return {
    {production_type = "input", tiles = {{x = 1, y = 5}}}, {production_type = "input", tiles = {{x = 3, y = 5}}},
    {production_type = "output", tiles = {{x = 0, y = -1}}}, {production_type = "output", tiles = {{x = 2, y = -1}}}, {production_type = "output", tiles = {{x = 4, y = -1}}},
  }
end

local function plant_boxes()
  return {
    {production_type = "input", tiles = {{x = 0, y = -1}}}, {production_type = "input", tiles = {{x = 2, y = -1}}},
    {production_type = "output", tiles = {{x = 0, y = 3}}}, {production_type = "output", tiles = {{x = 2, y = 3}}},
  }
end

-- What `fluid_plant.build_block` is asked for: `makers` refineries and `plants` plants of the plants part, which take petroleum gas and water.
local function sulfur_request(makers, plants)
  return {
    makers = {
      machine = "oil-refinery", recipe = "basic-oil-processing", size = 5, count = makers, boxes = refinery_boxes(),
      rows = {inputs = 5, outputs = -1}, pipe = NAMES.pipe, pole = NAMES.pole, pole_supply_distance = 2.5, pole_wire_distance = 7.5,
    },
    plants = {
      machine = "sulfur-plant", recipe = "sulfur", size = 3, count = plants, boxes = plant_boxes(), rows = {inputs = -1, outputs = 3},
      fluid_boxes = {source = 1, supplied = 2},
    },
    inserter = NAMES.inserter, belt = NAMES.belt, pipe_to_ground = NAMES.pipe_to_ground, underground_reach = 10,
  }
end

-- What `item_fluid_plants.build` is asked for `count` final plants, the ones that make the acid.
local function final_request(count)
  return {
    plants = {machine = "acid-plant", recipe = "sulfuric-acid", size = 3, count = count, boxes = plant_boxes(), rows = {inputs = -1, outputs = 3}},
    inserter = NAMES.inserter, belt = NAMES.belt, pipe = NAMES.pipe, pipe_to_ground = NAMES.pipe_to_ground, pole = NAMES.pole,
    pole_supply_distance = 2.5, pole_wire_distance = 7.5, underground_reach = 10,
  }
end

-- The tiles of the stand-in block of furnaces, moved `x` columns east: a belt of raw items (the column 0 of the block, `rows` rows from the
-- top), an inserter that takes from it into the furnace (2, 0), an inserter that takes from the furnace onto the product belt (the column 5,
-- the same rows), a pole.
local function furnace_block(x, raw, rows)
  rows = rows or 4
  local list = {}
  local function add(entity)
    entity.entity_number = #list + 1
    list[#list + 1] = entity
    return entity
  end
  for row = 0, rows - 1 do
    add({name = NAMES.belt, position = grid.position(x, row), direction = south})
    add({name = NAMES.belt, position = grid.position(x + 5, row), direction = south})
  end
  add({name = NAMES.inserter, position = grid.position(x + 1, 0), direction = west})
  add({name = "stone-furnace", position = grid.position(x + 2, 0, 2, 2)})
  add({name = NAMES.inserter, position = grid.position(x + 4, 0), direction = west})
  local pole = add({name = NAMES.pole, position = grid.position(x + 3, 2)})
  return {entities = list, poles = {pole}, product = {column = x + 5, last_row = rows - 1}, raw = raw}
end

-- The block with its belt of raw items coming in from the north at its top.
local function iron_from_the_north(rows)
  return furnace_block(0, {{key = "iron", x = 0, y = 0}}, rows)
end

local SIZES = {["oil-refinery"] = 5, ["sulfur-plant"] = 3, ["acid-plant"] = 3, ["battery-plant"] = 3, ["stone-furnace"] = 2}

-- How many tiles across and along an entity of these specs covers.
local function size_of(entity)
  local size = SIZES[entity.name] or 1
  return size, size
end

-- What `item_fluid_chain.build` is asked for, with the block of furnaces (the belts part) given. The fluid the two kinds of plants take from
-- outside, the water, is the same unless the test says it is not.
local function request(belts_part, final_count, shared_fluid)
  return {
    plants_part = sulfur_request(2, 3), belts_part = belts_part, final_plants = final_request(final_count or 2), shared_fluid = shared_fluid ~= false,
    size_of = size_of,
  }
end

-- The entity that stands in the tile, or nil when none does.
local function entity_at(entities, tile_x, tile_y)
  for _, entity in ipairs(entities) do
    local tile = grid.top_left_tile(entity.position, SIZES[entity.name] or 1, SIZES[entity.name] or 1)
    if tile.x == tile_x and tile.y == tile_y then
      return entity
    end
  end
  return nil
end

-- What stands in the tile, by name and direction ("belt south"), or nil when nothing does.
local function at(entities, tile_x, tile_y)
  local entity = entity_at(entities, tile_x, tile_y)
  return entity and (entity.name .. (entity.direction and (" " .. entity.direction) or "")) or nil
end

-- The name of what stands in the tile, or nil.
local function name_at(entities, tile_x, tile_y)
  local entity = entity_at(entities, tile_x, tile_y)
  return entity and entity.name
end

-- The columns of the entities with the name in a row, sorted.
local function columns_in_row(entities, name, row)
  local columns = {}
  for _, entity in ipairs(entities) do
    local tile = grid.top_left_tile(entity.position)
    if entity.name == name and tile.y == row then
      columns[#columns + 1] = tile.x
    end
  end
  table.sort(columns)
  return columns
end

-- The catalog of the validator: the refineries that give petroleum gas, the plants of the plants part that take it and water, the final
-- plants that take water and give the acid, and the furnaces. The water of the final plants is the network of the water of the
-- others when it is the same fluid, and has a network of its own when it is not.
local function catalog(shared_fluid)
  local entries = builders.a_catalog{}
  entries["oil-refinery"] = {
    kind = "machine", width = 5, height = 5, needs_power = true, networks = {input = "crude", output = "gas"},
    fluid_connections = {input = {{x = 1, y = 5}, {x = 3, y = 5}}, output = {{x = 0, y = -1}, {x = 2, y = -1}, {x = 4, y = -1}}},
  }
  entries["sulfur-plant"] = {
    kind = "machine", width = 3, height = 3, needs_power = true, fluid_connections = {gas = {{x = 0, y = -1}}, water = {{x = 2, y = -1}}},
  }
  local water = shared_fluid == false and "final_fluid" or "water"
  entries["acid-plant"] = {
    kind = "machine", width = 3, height = 3, needs_power = true,
    fluid_connections = {[water] = {{x = 0, y = -1}, {x = 2, y = -1}}, acid = {{x = 0, y = 3}, {x = 2, y = 3}}},
  }
  entries["stone-furnace"] = {kind = "machine", width = 2, height = 2}
  return entries
end

describe("item_fluid_chain", function()
  describe("build", function()
    it("puts the belts part at the west, the plants part east of it and the final plants east of both", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      -- the furnaces are in the columns 0 to 5, the plants part starts 2 columns after (the column 7), its belt is the column 14 of its block,
      -- so the column 21, and the final plants start 2 columns after that; their belt is their column 2
      assert.are.same({
        belts_x = 0, belts_product = 5, plants_x = 7, plants_product = 21, final_x = 23, trunk = 23, belt_b = 25, arc_row = 10,
      }, chain.places)
      assert.are.same({"stone-furnace", "oil-refinery", "sulfur-plant", "acid-plant"}, {
        name_at(chain.entities, 2, 0), name_at(chain.entities, 9, 0), name_at(chain.entities, 17, 0), name_at(chain.entities, 27, 0),
      })
    end)

    it("leaves a free column between a block and the next", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      -- the product belt of the furnaces is the column 5 and the pole column of the next block starts in the column 7; the belt of the plants part
      -- is the column 21 and the trunk of the final plants the column 23
      assert.are.same({nil, nil, nil}, {name_at(chain.entities, 6, 0), name_at(chain.entities, 6, 5), name_at(chain.entities, 22, 0)})
    end)

    it("puts the arc under the refineries of the plants part, which end lower than its plants", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      assert.are.equal(10, chain.places.arc_row) -- the refineries end in the row 9
    end)

    it("puts the arc under a belts part that is taller than the rest", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north(14)))

      assert.are.equal(14, chain.places.arc_row)
    end)

    it("puts the arc under the final plants when they are the tallest", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north(), 5))

      assert.are.equal(15, chain.places.arc_row) -- 5 plants end in the row 14
    end)

    it("takes the belt of the belts part down its column to the row of the arc and through the lane gadget under it", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      assert.are.same({
        "transport-belt south", "transport-belt south", "transport-belt east", "transport-belt east", "transport-belt north",
      }, {at(chain.entities, 5, 4), at(chain.entities, 5, 10), at(chain.entities, 5, 11), at(chain.entities, 6, 11), at(chain.entities, 7, 11)})
    end)

    it("takes the gadget into the side of the arc, which has a stub behind it so that it stays straight", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      assert.are.same({"transport-belt east", "transport-belt east", nil, nil, nil}, {
        at(chain.entities, 6, 10), at(chain.entities, 7, 10), at(chain.entities, 5, 12), at(chain.entities, 6, 12), at(chain.entities, 7, 12),
      })
    end)

    it("runs the arc east along its row to the tile before the belt b", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      local columns = columns_in_row(chain.entities, NAMES.belt, 10)
      assert.are.same(range(5, 25), columns)
      assert.are.same({"transport-belt east", "transport-belt east", "transport-belt east"}, {at(chain.entities, 8, 10), at(chain.entities, 21, 10), at(chain.entities, 24, 10)})
    end)

    it("turns the arc north into the first tile of the belt b, which runs north along the final plants", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      assert.are.same({"transport-belt north", "transport-belt north", "transport-belt north", "transport-belt north", nil}, {
        at(chain.entities, 25, 10), at(chain.entities, 25, 6), at(chain.entities, 25, 5), at(chain.entities, 25, 0), at(chain.entities, 25, 11),
      })
    end)

    it("takes the belt of the plants part down the east side of its plants to the row above the arc, where its last tile points into the side of the arc", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      -- the belt of the plants ends in the row 8: the column goes on in the row 9, and the arc is the row 10
      assert.are.same({"transport-belt south", "transport-belt south", "transport-belt east"}, {at(chain.entities, 21, 8), at(chain.entities, 21, 9), at(chain.entities, 21, 10)})
    end)

    it("takes the belt of the plants part further down when the belts part is taller", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north(14)))

      assert.are.same({"transport-belt south", "transport-belt south", "transport-belt east"}, {at(chain.entities, 21, 8), at(chain.entities, 21, 13), at(chain.entities, 21, 14)})
    end)

    it("gives the entries at the west edge, the one that starts furthest east on the top row, with the water of both plants as one", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      assert.are.same({{key = "iron", x = 0, y = -1}, {key = "input", x = 0, y = -4}, {key = "supplied", x = 0, y = -7}}, chain.inlets)
    end)

    it("brings the water to both plants by one pipe along the top, down to the pipe of the plants part and the trunk of the final plants", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      -- the row -7 from the edge to the column 23, and the columns 16 and 23 down from it to the rows where the plants' pipes start
      assert.are.same(range(0, 23), columns_in_row(chain.entities, NAMES.pipe, -7))
      assert.are.same({"pipe", "pipe", "pipe", "pipe", nil}, {
        at(chain.entities, 16, -6), at(chain.entities, 16, -1), at(chain.entities, 23, -6), at(chain.entities, 23, -1), at(chain.entities, 12, -6),
      })
      assert.are.same(range(-7, 5), builders.rows_in_column(chain.entities, NAMES.pipe, 23))
    end)

    it("takes the crude oil to its own row, west of the water, so that nothing crosses", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      -- the crude oil pipe of the refineries is the column 8; its row is -4, and it reaches no further east than the column 8: the pipes
      -- further east in that row are the two legs of the water, which go down through it at the columns 16 and 23
      assert.are.same({range(0, 8), {16, 23}}, {{table.unpack(columns_in_row(chain.entities, NAMES.pipe, -4), 1, 9)}, {table.unpack(columns_in_row(chain.entities, NAMES.pipe, -4), 10)}})
    end)

    it("gives the fluid of the final plants an entry of its own when it is not the one the plants part takes", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north(), 2, false))

      assert.are.same({
        {key = "iron", x = 0, y = -1}, {key = "input", x = 0, y = -4}, {key = "supplied", x = 0, y = -7}, {key = "final_fluid", x = 0, y = -10},
      }, chain.inlets)
      -- the water of the plants part in the row -7 from the edge to the column 16, with the pipe of the other fluid going down through it at
      -- the column 23; the fluid of the final plants in the row -10 from the edge to the column 23
      local water_row = columns_in_row(chain.entities, NAMES.pipe, -7)
      assert.are.same({range(0, 16), {23}}, {{table.unpack(water_row, 1, 17)}, {table.unpack(water_row, 18)}})
      assert.are.same(range(0, 23), columns_in_row(chain.entities, NAMES.pipe, -10))
    end)

    it("takes a belt of raw items that runs south at the top of the block of the belts part straight down to it", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      assert.are.same({"transport-belt south", "transport-belt south"}, {at(chain.entities, 0, -1), at(chain.entities, 0, 3)})
    end)

    it("takes a belt that runs south at the first tile of the block, and is not in its first column, down the column it is in", function()
      local block = iron_from_the_north()
      block.raw = {{key = "iron", x = 2, y = 0}}

      local chain = item_fluid_chain.build(request(block))

      assert.are.same({"transport-belt south", "transport-belt east", {key = "iron", x = 0, y = -1}}, {at(chain.entities, 2, -1), at(chain.entities, 1, -1), chain.inlets[1]})
    end)

    describe("with a belts part that is only the belt of a raw item, which has no machines and no poles", function()
      local function raw_block()
        return {
          entities = {{entity_number = 1, name = NAMES.belt, position = grid.position(0, 0), direction = south}}, poles = {},
          product = {column = 0, last_row = 0}, raw = {{key = "coal", x = 0, y = 0}},
        }
      end

      it("brings the belt in at the top left, down its column to the arc, through the gadget and along the arc to the belt b", function()
        local chain = item_fluid_chain.build(request(raw_block()))

        -- the block is one column wide, so the plants part starts in the column 2 and the final plants in the column 18
        assert.are.equal(20, chain.places.belt_b)
        assert.are.same({"transport-belt south", "transport-belt south", "transport-belt east", "transport-belt north", "transport-belt north"}, {
          at(chain.entities, 0, -1), at(chain.entities, 0, 10), at(chain.entities, 1, 11), at(chain.entities, 2, 11), at(chain.entities, 20, 10),
        })
        assert.are.same({key = "coal", x = 0, y = -1}, chain.inlets[1])
      end)

      it("passes the validator: the poles of the other two blocks are one network", function()
        local chain = item_fluid_chain.build(request(raw_block()))

        assert.are.same({}, validator.validate(chain.entities, catalog()))
      end)
    end)

    it("numbers the entities from 1 with no gap", function()
      local chain = item_fluid_chain.build(request(iron_from_the_north()))

      assert.has_consecutive_numbers(chain.entities)
    end)

    for _, case in ipairs({{1, true}, {2, true}, {5, true}, {2, false}}) do
      it(string.format("passes the validator for %d final plants%s: powered, one network of poles, the pipes meet", case[1], case[2] and "" or ", the water not shared"), function()
        local chain = item_fluid_chain.build(request(iron_from_the_north(), case[1], case[2]))

        local problems = validator.validate(chain.entities, catalog(case[2]))

        assert.are.same({}, problems)
      end)
    end
  end)

  describe("build_block", function()
    it("gives the chain without its entries, with where what comes in starts and the poles of each part", function()
      local block = item_fluid_chain.build_block(request(iron_from_the_north(), 2))

      local keys = {}
      for _, start in ipairs(block.starts) do
        keys[#keys + 1] = start.key
      end
      table.sort(keys)
      assert.are.same({"final_fluid", "input", "iron", "supplied"}, keys)
      assert.are.equal(5, #block.groups)
    end)

    it("draws nothing above its first row, where build draws the entries", function()
      local block = item_fluid_chain.build_block(request(iron_from_the_north(), 2))
      local built = item_fluid_chain.build(request(iron_from_the_north(), 2))

      local function above(entities)
        local count = 0
        for _, entity in ipairs(entities) do
          count = count + (grid.top_left_tile(entity.position).y < 0 and 1 or 0)
        end
        return count
      end
      assert.are.same({0, true}, {above(block.entities), above(built.entities) > 0})
    end)
  end)

  describe("build_nested", function()
    -- the stand-in furnaces are 6 columns wide and the chain of the acid (2 plants of the acid) 32: the iron furnaces stand in the columns 0 to 5, the
    -- copper furnaces in 7 to 12, the chain in 14 to 45 (its last column, the poles of the plants of the acid, is the 45th) and the plants of the battery
    -- from the column 47: the trunk 47, the tunnels 48, the belt b 49 and the plants 51 to 53. Their pipe of the acid is the column 44.
    local function copper_from_the_north()
      return furnace_block(0, {{key = "copper", x = 0, y = 0}})
    end

    -- What `item_fluid_chain.build_nested` is asked for `count` plants of the battery, the chain being the one of the acid of two plants.
    local function nested_request(count)
      return {
        first_part = iron_from_the_north(), second_part = copper_from_the_north(),
        fluid_chain = item_fluid_chain.build_block(request(iron_from_the_north(), 2)),
        final_plants = {
          plants = {machine = "battery-plant", recipe = "battery", size = 3, count = count or 2, boxes = plant_boxes(), rows = {inputs = -1, outputs = 3}, item_output = true},
          inserter = NAMES.inserter, belt = NAMES.belt, pipe = NAMES.pipe, pipe_to_ground = NAMES.pipe_to_ground, pole = NAMES.pole,
          pole_supply_distance = 2.5, pole_wire_distance = 7.5, underground_reach = 10,
        },
        size_of = size_of,
      }
    end

    it("stands the parts from west to east, a column free after each: the two parts on belts, the chain and the plants of the battery", function()
      local result = item_fluid_chain.build_nested(nested_request())

      assert.are.same({0, 7, 14, 47, 47, 49}, {
        result.places.first_x, result.places.second_x, result.places.chain_x, result.places.final_x, result.places.trunk, result.places.belt_b,
      })
    end)

    it("puts the arc in the row under the lowest of the parts: the row 12, under the plants of the acid, which end in the row 11", function()
      local result = item_fluid_chain.build_nested(nested_request())

      assert.are.equal(12, result.places.arc_row)
    end)

    it("takes the next row for the pipe of the acid when a pole of the plants of the acid stands in the first", function()
      local asked = nested_request()
      table.insert(asked.fluid_chain.entities, {name = NAMES.pole, position = grid.position(31, 0), entity_number = #asked.fluid_chain.entities + 1})

      local result = item_fluid_chain.build_nested(asked)

      -- the chain is moved 14 columns east: the column 31 of its frame is the column 45 here, where the poles of its plants stand
      assert.are.same({NAMES.pole, NAMES.pipe, NAMES.pipe}, {name_at(result.entities, 45, 0), name_at(result.entities, 45, 2), name_at(result.entities, 46, 2)})
    end)

    it("runs the pipe of the acid into the trunk of the plants of the battery, along the first row, through the column of the poles of the acid plants", function()
      local result = item_fluid_chain.build_nested(nested_request())

      assert.are.same({NAMES.pipe, NAMES.pipe, NAMES.pipe, NAMES.pipe, NAMES.pole}, {
        name_at(result.entities, 44, 0), name_at(result.entities, 45, 0), name_at(result.entities, 46, 0), name_at(result.entities, 47, 0), name_at(result.entities, 45, 1),
      })
    end)

    it("brings the belt of the first part to the arc through the lane gadget, and the belt of the second part ends pointing into the side of the arc", function()
      local result = item_fluid_chain.build_nested(nested_request())

      local arc = result.places.arc_row
      assert.are.same({NAMES.belt .. " " .. south, NAMES.belt .. " " .. east, NAMES.belt .. " " .. north, NAMES.belt .. " " .. south, NAMES.belt .. " " .. east}, {
        at(result.entities, 5, arc), at(result.entities, 5, arc + 1), at(result.entities, 7, arc + 1), at(result.entities, 12, arc - 1), at(result.entities, 12, arc),
      })
    end)

    it("takes the arc into the foot of the belt b, which runs north beside the plants of the battery", function()
      local result = item_fluid_chain.build_nested(nested_request())

      local arc = result.places.arc_row
      assert.are.same({NAMES.belt .. " " .. east, NAMES.belt .. " " .. north, NAMES.belt .. " " .. north}, {
        at(result.entities, 48, arc), at(result.entities, 49, arc), at(result.entities, 49, 0),
      })
    end)

    it("puts the arc under everything, the chain included", function()
      local result = item_fluid_chain.build_nested(nested_request())

      local lowest = -math.huge
      for _, entity in ipairs(result.entities) do
        if entity.name ~= NAMES.belt then
          lowest = math.max(lowest, grid.top_left_tile(entity.position).y)
        end
      end
      assert.is_true(result.places.arc_row > lowest)
    end)

    it("gives the entries the name of their part before their key", function()
      local result = item_fluid_chain.build_nested(nested_request())

      local keys = {}
      for _, inlet in ipairs(result.inlets) do
        keys[#keys + 1] = inlet.key
      end
      table.sort(keys)
      assert.are.same({"chain:input", "chain:iron", "chain:supplied", "first:iron", "second:copper"}, keys)
    end)

    it("refuses a chain whose pipe of the fluid has no row where it reaches the trunk without meeting a pole", function()
      local asked = nested_request()
      asked.fluid_chain.final.output_exit_row = -1

      local build = function() item_fluid_chain.build_nested(asked) end

      assert.has_error(build, "item_fluid_chain: no row where the pipe of the fluid the chain makes reaches the trunk of the final plants")
    end)

    it("numbers the entities from 1 with no gap", function()
      local result = item_fluid_chain.build_nested(nested_request())

      assert.has_consecutive_numbers(result.entities)
    end)
  end)

  describe("with the band that brings in one belt of each material", function()
    local OPTIONS = {lane_items_per_minute = 450, underground_reach = 5}

    -- The block of furnaces with its belt taking ore and coal, as the band is asked for them.
    local function fed(block, ore)
      block.raw[1].feed = {items = {{name = ore, amount = 100}, {name = "coal", amount = 8}}}
      return block
    end

    local function banded(request_without)
      request_without.band = {names = NAMES, options = OPTIONS}
      return request_without
    end

    it("brings the belts of raw items in through one band at the top, and the pipes above it, each entry on a row of its own", function()
      local chain = item_fluid_chain.build(banded(request(fed(iron_from_the_north(), "iron-ore"))))

      -- the pipes come in above the band, two rows over its first row and three apart; the ore and the coal in the first and the third row of the band
      assert.are.same({{key = "supplied", x = 0, y = -6}, {key = "input", x = 0, y = -3}, {key = "iron-ore", x = 0, y = 0}, {key = "coal", x = 0, y = 2}}, chain.inlets)
    end)

    it("puts the blocks under the band: east of the mixer and 3 rows down, under the belt that comes down from the trunk", function()
      local chain = item_fluid_chain.build(banded(request(fed(iron_from_the_north(), "iron-ore"))))

      assert.are.same({"transport-belt south", "transport-belt south", "transport-belt east"}, {at(chain.entities, 4, 2), at(chain.entities, 4, 3), at(chain.entities, 1, 1)})
    end)

    it("takes the pipes down through the band, to where they start under it", function()
      local chain = item_fluid_chain.build(banded(request(fed(iron_from_the_north(), "iron-ore"))))

      -- the pipe of the crude oil starts in the first row of its block, which is the row 3 of the blueprint, and comes up to its entry, the row -3;
      -- the entry of the water, in the row -6, runs over its column
      local start = item_fluid_chain.build_block(request(iron_from_the_north())).starts[2]
      local rows = {}
      for _, entity in ipairs(chain.entities) do
        local tile = grid.top_left_tile(entity.position)
        if tile.x == start.x + 4 and entity.name == NAMES.pipe and tile.y < 3 then
          rows[#rows + 1] = tile.y
        end
      end
      table.sort(rows)
      assert.are.same({"input", -6, -3, -2, -1, 0, 1, 2}, {start.key, table.unpack(rows)})
    end)

    for _, count in ipairs({1, 2, 5}) do
      it(string.format("passes the validator for %d final plants: powered, one network of poles, the pipes meet", count), function()
        local chain = item_fluid_chain.build(banded(request(fed(iron_from_the_north(), "iron-ore"), count)))

        assert.are.same({}, validator.validate(chain.entities, catalog()))
      end)
    end

    it("refuses a block whose belt of raw items takes nothing from the band, next to one that does", function()
      local asked = banded({
        first_part = fed(iron_from_the_north(), "iron-ore"), second_part = iron_from_the_north(),
        fluid_chain = item_fluid_chain.build_block(request(fed(iron_from_the_north(), "iron-ore"), 2)),
        final_plants = final_request(2), size_of = size_of,
      })

      local build = function() item_fluid_chain.build_nested(asked) end

      assert.has_error(build, "item_fluid_chain: a belt of raw items has no feed, so the band cannot bring it in")
    end)

    describe("for a nested chain", function()
      local function nested_banded()
        local asked = {
          first_part = fed(iron_from_the_north(), "iron-ore"), second_part = fed(furnace_block(0, {{key = "copper", x = 0, y = 0}}), "copper-ore"),
          fluid_chain = item_fluid_chain.build_block(request(fed(iron_from_the_north(), "iron-ore"), 2)),
          final_plants = {
            plants = {machine = "battery-plant", recipe = "battery", size = 3, count = 2, boxes = plant_boxes(), rows = {inputs = -1, outputs = 3}, item_output = true},
            inserter = NAMES.inserter, belt = NAMES.belt, pipe = NAMES.pipe, pipe_to_ground = NAMES.pipe_to_ground, pole = NAMES.pole,
            pole_supply_distance = 2.5, pole_wire_distance = 7.5, underground_reach = 10,
          },
          size_of = size_of,
        }
        return banded(asked)
      end

      it("brings in the belts of all three furnaces through one band: one belt for each material, and the coal once", function()
        local result = item_fluid_chain.build_nested(nested_banded())

        local items = {}
        for _, inlet in ipairs(result.inlets) do
          if inlet.y >= 0 then
            items[#items + 1] = inlet.key
          end
        end
        assert.are.same({"coal", "iron-ore", "copper-ore"}, items)
      end)

      it("passes the validator", function()
        local result = item_fluid_chain.build_nested(nested_banded())
        local entries = catalog()
        entries["battery-plant"] = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_connections = {acid = {{x = 0, y = -1}, {x = 2, y = -1}}}}

        assert.are.same({}, validator.validate(result.entities, entries))
      end)

      it("numbers the entities from 1 with no gap", function()
        local result = item_fluid_chain.build_nested(nested_banded())

        assert.has_consecutive_numbers(result.entities)
      end)
    end)
  end)
end)
