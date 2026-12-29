-- spec/layout/plants/plants_beacons_spec.lua
-- Plants with a beacon between the two plants of each pair (scripts/layout/plants/fluid_plant.lua and scripts/layout/plants/item_fluid_plants.lua): the rows of a beacon between
-- them, in the column of the plants, past which the pipes, the belts and the poles run, as the machines of a column of assembling machines have them
-- (scripts/layout/output_side.lua). Positions are TILES: the top-left tile an entity covers, with y growing down (see scripts/core/grid.lua). The plants are chemical
-- plants of 3 x 3 and the refineries 5 x 5, with the connections the specs of both modules give them.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local grid = require("scripts.core.grid")
local fluid_plant = require("scripts.layout.plants.fluid_plant")
local item_fluid_plants = require("scripts.layout.plants.item_fluid_plants")
local poles = require("scripts.layout.finishing.poles")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES
local BEACON = {name = "beacon", modules = {}}

local function refinery_boxes()
  return {
    {production_type = "input", tiles = {{x = 1, y = 5}}}, {production_type = "input", tiles = {{x = 3, y = 5}}},
    {production_type = "output", tiles = {{x = 0, y = -1}}}, {production_type = "output", tiles = {{x = 2, y = -1}}},
    {production_type = "output", tiles = {{x = 4, y = -1}}},
  }
end

local function plant_boxes()
  return {
    {production_type = "input", tiles = {{x = 0, y = -1}}}, {production_type = "input", tiles = {{x = 2, y = -1}}},
    {production_type = "output", tiles = {{x = 0, y = 3}}}, {production_type = "output", tiles = {{x = 2, y = 3}}},
  }
end

-- What `fluid_plant.build` is asked for: `makers` refineries and `plants` chemical plants, with a beacon between the two machines of each pair of them when the
-- test says, and the plants of two fluids or of an item and a fluid when it says.
local function request(makers, plants, kind, beacons)
  local asked = {
    makers = {
      machine = "oil-refinery", recipe = "basic-oil-processing", size = 5, count = makers, boxes = refinery_boxes(), rows = {inputs = 5, outputs = -1},
      pipe = NAMES.pipe, pole = NAMES.pole, pole_supply_distance = 2.5, pole_wire_distance = 7.5, beacon = beacons.makers and BEACON or nil,
    },
    plants = {
      machine = "chemical-plant", recipe = "plastic-bar", size = 3, count = plants, boxes = plant_boxes(), rows = {inputs = -1, outputs = 3},
      beacon = beacons.plants and BEACON or nil,
    },
    inserter = NAMES.inserter, belt = NAMES.belt,
  }
  if kind == "item" or kind == "two fluids" then
    asked.pipe_to_ground, asked.underground_reach = NAMES.pipe_to_ground, 10
  end
  asked.item_input = kind == "item" or nil
  asked.plants.fluid_boxes = kind == "two fluids" and {source = 1, supplied = 2} or nil
  return asked
end

local function catalog(kind)
  local entries = builders.a_catalog{}
  entries["oil-refinery"] = {
    kind = "machine", width = 5, height = 5, needs_power = true, networks = {input = "crude", output = "gas"},
    fluid_connections = {input = {{x = 1, y = 5}, {x = 3, y = 5}}, output = {{x = 0, y = -1}, {x = 2, y = -1}, {x = 4, y = -1}}},
  }
  entries["chemical-plant"] = {
    kind = "machine", width = 3, height = 3, needs_power = true,
    networks = kind ~= "two fluids" and {input = "gas"} or nil,
    fluid_connections = kind == "two fluids" and {gas = {{x = 0, y = -1}}, water = {{x = 2, y = -1}}} or {input = {{x = 0, y = -1}, {x = 2, y = -1}}},
  }
  entries["beacon"] = {kind = "machine", width = 3, height = 3, needs_power = true}
  entries[NAMES.pipe_to_ground] = {kind = "pipe_to_ground", width = 1, height = 1, reach = 10}
  return entries
end

-- The rows (top-left tile) of the entities of one name, and the columns they stand in, as {column, row} by row.
local function tiles_of(entities, name, size)
  local tiles = {}
  for _, entity in ipairs(entities) do
    if entity.name == name then
      local tile = grid.top_left_tile(entity.position, size, size)
      tiles[#tiles + 1] = {tile.x, tile.y}
    end
  end
  table.sort(tiles, function(first, second) return first[2] < second[2] end)
  return tiles
end

local function rows_of(tiles)
  local rows = {}
  for _, tile in ipairs(tiles) do
    rows[#rows + 1] = tile[2]
  end
  return rows
end

describe("plants with beacons", function()
  describe("fluid_plant.build for plants that take the gas", function()
    it("puts the rows of a beacon between the two plants of each pair and none after the last of an odd number", function()
      local entities = fluid_plant.build(request(2, 5, "gas", {plants = true}))

      assert.are.same({0, 6, 9, 15, 18}, rows_of(tiles_of(entities, "chemical-plant", 3)))
      assert.are.same({3, 12}, rows_of(tiles_of(entities, "beacon", 3)))
    end)

    it("puts the beacons in the column of the plants", function()
      local entities = fluid_plant.build(request(2, 4, "gas", {plants = true}))

      assert.are.same(tiles_of(entities, "chemical-plant", 3)[1][1], tiles_of(entities, "beacon", 3)[1][1])
    end)

    it("puts the beacons of the machines that make the fluid between each pair of them, in their column", function()
      local entities = fluid_plant.build(request(4, 2, "gas", {makers = true}))

      assert.are.same({0, 8, 13, 21}, rows_of(tiles_of(entities, "oil-refinery", 5)))
      assert.are.same({5, 18}, rows_of(tiles_of(entities, "beacon", 3)))
    end)

    for _, kind in ipairs({"gas", "item", "two fluids"}) do
      for _, counts in ipairs({{1, 1}, {2, 2}, {2, 3}, {3, 4}, {4, 7}, {5, 12}}) do
        for _, which in ipairs({{plants = true}, {makers = true}, {plants = true, makers = true}}) do
          it(string.format("passes the validator for %d machines that make the fluid and %d plants (%s) with beacons", counts[1], counts[2], kind), function()
            local entities = fluid_plant.build(request(counts[1], counts[2], kind, which))

            assert.are.same({}, validator.validate(entities, catalog(kind)))
          end)
        end
      end
    end
  end)

  describe("item_fluid_plants.build", function()
    local function boxes_above()
      return {
        {production_type = "input", tiles = {{x = 0, y = -1}}}, {production_type = "input", tiles = {{x = 2, y = -1}}},
        {production_type = "output", tiles = {{x = 0, y = 3}}}, {production_type = "output", tiles = {{x = 2, y = 3}}},
      }
    end

    local function asked(count, beacon)
      return {
        plants = {
          machine = "chemical-plant", recipe = "sulfuric-acid", size = 3, count = count, boxes = boxes_above(), rows = {inputs = -1, outputs = 3},
          beacon = beacon and BEACON or nil,
        },
        inserter = NAMES.inserter, belt = NAMES.belt, pipe = NAMES.pipe, pipe_to_ground = NAMES.pipe_to_ground, pole = NAMES.pole,
        pole_supply_distance = 2.5, pole_wire_distance = 7.5, underground_reach = 10,
      }
    end

    it("puts the rows of a beacon between the two plants of each pair", function()
      local block = item_fluid_plants.build(asked(5, true))

      assert.are.same({0, 6, 9, 15, 18}, rows_of(tiles_of(block.entities, "chemical-plant", 3)))
      assert.are.same({3, 12}, rows_of(tiles_of(block.entities, "beacon", 3)))
    end)

    it("ends the belt and the blueprint at the last plant, beacons included", function()
      assert.are.equal(20, item_fluid_plants.build(asked(5, true)).last_row)
      assert.are.equal(14, item_fluid_plants.build(asked(5, false)).last_row)
    end)

    it("builds the plants as before without a beacon", function()
      assert.are.equal(0, #tiles_of(item_fluid_plants.build(asked(5, false)).entities, "beacon", 3))
    end)

    for _, count in ipairs({1, 2, 3, 4, 5, 8, 11}) do
      it(string.format("passes the validator for %d plants with beacons: the underground pipes meet, powered, wired", count), function()
        local block = item_fluid_plants.build(asked(count, true))
        poles.join({{block.groups[1][1]}, {block.groups[2][1]}}) -- the chain joins the poles of the plants and of their inserters
        local entries = catalog("gas")
        entries["chemical-plant"].fluid_connections = {water = {{x = 0, y = -1}, {x = 2, y = -1}}, acid = {{x = 0, y = 3}, {x = 2, y = 3}}}
        entries["chemical-plant"].networks = nil

        assert.are.same({}, validator.validate(block.entities, entries))
      end)
    end

    it("asks for a wire that reaches from one plant to the next across the beacon", function()
      local request = asked(4, true)
      request.pole_wire_distance = 5

      assert.has_error(function() item_fluid_plants.build(request) end, "item_fluid_plants: a wire has to reach from the pole of one plant to the next")
    end)
  end)
end)
