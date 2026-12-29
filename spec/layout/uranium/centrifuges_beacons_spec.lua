-- spec/layout/uranium/centrifuges_beacons_spec.lua
-- The column of centrifuges with beacons (scripts/layout/uranium/centrifuges.lua and scripts/layout/uranium/kovarex.lua): the ore machines with a beacon between the two machines of
-- each pair of them, and the pairs of the Kovarex process with a beacon between one pair and the next only. Where the beacons stand, what they reach, and
-- that the blueprint is one the validator and the tracer find sound.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the entity is nil

local builders = require("spec.support.builders")
local validator = require("spec.support.blueprint_validator")
local tracer = require("spec.support.belt_tracer")
local centrifuges = require("scripts.layout.uranium.centrifuges")
local grid = require("scripts.core.grid")

local south, west = defines.direction.south, defines.direction.west
local names = builders.NAMES

describe("centrifuges with beacons", function()
  local MODULES = {{id = {name = "speed-module-3"}, items = {in_inventory = {{inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1}}}}}
  local beacon = {name = "beacon", modules = MODULES}

  local function a_build(fields)
    local build = {
      machine = "centrifuge", recipe = "uranium-processing", count = 4, product = "uranium-235", other = "uranium-238",
      input_inserter = names.inserter, filter_inserter = names.fast_inserter, unloader = names.inserter, unloaders = 1, chest = "iron-chest",
      belt = names.belt, underground = names.underground, pole = builders.POLES.small.name, pole_supply_distance = builders.POLES.small.supply_distance,
      pole_wire_distance = builders.POLES.small.wire_distance, beacon = beacon,
    }
    for key, value in pairs(fields or {}) do
      build[key] = value
    end
    return build
  end

  local function with_medium_poles(fields)
    local pole = builders.POLES.medium
    local build = {pole = pole.name, pole_supply_distance = pole.supply_distance, pole_wire_distance = pole.wire_distance}
    for key, value in pairs(fields or {}) do
      build[key] = value
    end
    return build
  end

  local function a_catalog()
    local entries = builders.a_catalog{}
    entries["centrifuge"] = {kind = "machine", width = 3, height = 3, needs_power = true, circuit = true}
    entries["beacon"] = {kind = "machine", width = 3, height = 3, needs_power = true}
    entries["iron-chest"] = {kind = "chest", width = 1, height = 1}
    return entries
  end

  -- What each pair's recipe is asked for: the feeds and the exports are plain inserters, the links bulk ones, with the stock and the limit of a feed.
  local function pairs_of(count, with_beacons)
    return {
      count = count, recipe = "kovarex-enrichment-process", inserter = names.inserter, link_inserter = names.bulk_inserter, stock = 160, limit = 10,
      beacon = with_beacons and beacon or nil,
    }
  end

  -- The entity of the name whose one tile is the tile (x, y), or nil.
  local function at(entities, name, x, y)
    for _, entity in ipairs(entities) do
      if entity.name == name and entity.position.x == x + 0.5 and entity.position.y == y + 0.5 then
        return entity
      end
    end
    return nil
  end

  -- The top rows of the entities of the name that are `from` or further down, sorted.
  local function tops_of(entities, name, from)
    local rows = {}
    for _, entity in ipairs(builders.entities_named(entities, name)) do
      local row = grid.top_left_tile(entity.position, 3, 3).y
      if row >= (from or 0) then
        rows[#rows + 1] = row
      end
    end
    table.sort(rows)
    return rows
  end

  local function tracer_options()
    return {
      machines = {centrifuge = {size = 3, eats = {"uranium-ore"}, makes = "uranium-235"}}, raw = {centrifuge = true}, product = "uranium-235",
      supplies = {{x = 1, y = 1, item = "uranium-ore"}},
    }
  end

  describe("the ore machines", function()
    -- Four machines, the columns being the collector belt, the ore belt, the inserters of the west side, the machines, the inserters of the east side and
    -- the winding belt: each beacon (B) is in the rows between the two machines of its pair, with the ore belt going straight through them and a pole on
    -- each side, in its middle row.
    it("are drawn with the beacons between the two machines of each pair", function()
      local entities = centrifuges.build_block(a_build()).entities
      local machines = {centrifuge = {size = 3, glyph = "C"}, beacon = {size = 3, glyph = "B"}}

      assert.are.same({
        "vn}CCC}>v",
        "v<}CCC}>v",
        "vu+CCC+.v",
        "vv.BBB..v",
        "vv+BBB+.v",
        "vv.BBB..v",
        "vn+CCC+.v",
        "v<}CCC}>v",
        "vu}CCC}v<",
        "vn}CCC}>v",
        "v<}CCC}>v",
        "vu+CCC+.v",
        "vv.BBB..v",
        "vv+BBB+.v",
        "vv.BBB..v",
        "vn+CCC+.v",
        "v<}CCC}>v",
        "vu}CCC}v<",
      }, require("spec.support.picture").draw(entities, machines, 0, 1, 8, 18))
    end)

    it("have a beacon right under the first machine of each pair, in the rows between it and the second: four machines, rows 1, 7, 10 and 16", function()
      local entities = centrifuges.build_block(a_build()).entities

      assert.are.same({1, 7, 10, 16}, tops_of(entities, "centrifuge"))
      assert.are.same({4, 13}, tops_of(entities, "beacon"))
    end)

    it("have the modules the beacon is given, in the column of the machines", function()
      local entities = centrifuges.build_block(a_build()).entities

      for _, top in ipairs({4, 13}) do
        local entity = builders.entities_named(entities, "beacon")[top == 4 and 1 or 2]
        assert.are.same({3, top}, {grid.top_left_tile(entity.position, 3, 3).x, grid.top_left_tile(entity.position, 3, 3).y})
        assert.are.same(MODULES, entity.items)
      end
    end)

    it("have no beacon for a single machine, and none after the last machine of an odd number", function()
      local one = centrifuges.build_block(a_build({count = 1})).entities
      local five = centrifuges.build_block(a_build({count = 5})).entities

      assert.are.same({0, 2}, {builders.count_named(one, "beacon"), builders.count_named(five, "beacon")})
    end)

    it("have none when the build has none: the column it was", function()
      local entities = centrifuges.build_block(a_build({beacon = false})).entities

      assert.are.same({1, 4, 7, 10}, tops_of(entities, "centrifuge"))
      assert.are.equal(0, builders.count_named(entities, "beacon"))
    end)

    it("take the ore under the stubs as before, and on plain belts through the rows of a beacon", function()
      local entities = centrifuges.build_block(a_build()).entities

      for _, top in ipairs({1, 7, 10, 16}) do
        assert.are.same({"input", "output"}, {at(entities, names.underground, 1, top).type, at(entities, names.underground, 1, top + 2).type})
        assert.are.equal(west, at(entities, names.belt, 1, top + 1).direction) -- the stub of the excess
      end
      for _, row in ipairs({4, 5, 6, 13, 14, 15}) do
        assert.are.equal(south, at(entities, names.belt, 1, row).direction)
      end
    end)

    it("carry the ore on both lanes to the inserter of every machine, past the beacons", function()
      local entities = centrifuges.build_block(a_build()).entities

      for _, row in ipairs({1, 9, 10, 18}) do
        local lanes = tracer.lanes_at(entities, tracer_options(), 1, row)
        assert.are.same({{["uranium-ore"] = true}, {["uranium-ore"] = true}}, {lanes.left, lanes.right})
      end
    end)

    it("keep the collector belt whole down the column, through the rows of the beacons", function()
      local block = centrifuges.build_block(a_build())

      assert.are.same(builders.range(1, 19), builders.rows_in_column(block.entities, names.belt, 0))
    end)

    it("put the inserters of the east side in the top rows of a machine that is the first of its pair and in the bottom rows of the second", function()
      local entities = centrifuges.build_block(a_build()).entities

      for _, row in ipairs({1, 2, 8, 9, 10, 11, 17, 18}) do
        assert.is_not_nil(at(entities, names.fast_inserter, 6, row), "an output inserter at row " .. row)
      end
    end)

    it("keep one item on each lane of the winding belt to its end, past the rows of the beacons", function()
      local block = centrifuges.build_block(a_build())
      local lanes = tracer.lanes_at(block.entities, tracer_options(), block.product.column, block.product.last_row)

      assert.are.same({{["uranium-235"] = true}, {["uranium-238"] = true}}, {lanes.left, lanes.right})
    end)

    it("end the column in the row after the last machine, so that what comes under it starts where it did", function()
      local with = centrifuges.build_block(a_build({count = 4}))
      local odd = centrifuges.build_block(a_build({count = 5}))

      assert.are.same({18, 21}, {with.product.last_row, odd.product.last_row}) -- the fifth machine is at rows 19 to 21, with no beacon above it
    end)

    it("reach only the two machines of their pair, in columns of 2 to 9 machines", function()
      for count = 2, 9 do
        local entities = centrifuges.build_block(a_build({count = count})).entities
        for _, beacon_entity in ipairs(builders.entities_named(entities, "beacon")) do
          assert.are.equal(2, #builders.machines_reached(entities, beacon_entity, "centrifuge"), count .. " machines")
        end
      end
    end)

    for _, count in ipairs({2, 3, 4, 5, 6, 7, 8, 13}) do
      it("pass the validator with " .. count .. " machines and chests for the excess: every beacon, inserter and machine is powered, the wires reach", function()
        local entities = centrifuges.build(a_build({count = count, unloaders = 2}))

        assert.are.same({}, validator.validate(entities, a_catalog()))
      end)

      it("pass the validator with " .. count .. " machines and medium poles", function()
        local entities = centrifuges.build(a_build(with_medium_poles({count = count, unloaders = 2})))

        assert.are.same({}, validator.validate(entities, a_catalog()))
      end)
    end

    it("pass the validator for a column of one item alone, with a plain belt", function()
      local entities = centrifuges.build(a_build({count = 6, product_only = true}))

      assert.are.same({}, validator.validate(entities, a_catalog()))
    end)
  end)

  describe("the pairs of the Kovarex process", function()
    -- Four ore machines, without beacons unless the test says (the rows 1 to 12, and the first pair starts in row 14, a row under them, where the collector
    -- belt steps east), or with them (the machines in the rows 1 to 18 and the first pair in row 20); the pairs seven rows each, with the three rows of a
    -- beacon between one pair and the next when they have beacons.
    local function enriched(pair_count, with_beacons, fields)
      local build = a_build({count = 4, beacon = false, unloaders = 0, product_only = true, enrichment = pairs_of(pair_count, with_beacons)})
      for key, value in pairs(fields or {}) do
        build[key] = value
      end
      return centrifuges.build_block(build)
    end

    it("have a beacon in the three rows between one pair and the next, and none above the first or under the last: 4 pairs, 3 beacons", function()
      local entities = enriched(4, true).entities

      -- the pairs start at row 14 and are 10 rows apart: 14, 24, 34 and 44, the machines at 14 and 18, 24 and 28, ...
      assert.are.same({14, 18, 24, 28, 34, 38, 44, 48}, tops_of(entities, "centrifuge", 14))
      assert.are.same({21, 31, 41}, tops_of(entities, "beacon"))
    end)

    it("are seven rows apart as before when they have none", function()
      local entities = enriched(3, false).entities

      assert.are.same({14, 18, 21, 25, 28, 32}, tops_of(entities, "centrifuge", 14))
      assert.are.equal(0, builders.count_named(entities, "beacon"))
    end)

    it("reach only the second machine of the pair above and the first of the pair below", function()
      local entities = enriched(4, true).entities

      for _, beacon_entity in ipairs(builders.entities_named(entities, "beacon")) do
        local top = grid.top_left_tile(beacon_entity.position, 3, 3).y
        local reached = {}
        for _, tile in ipairs(builders.machines_reached(entities, beacon_entity, "centrifuge")) do
          reached[#reached + 1] = tile.y
        end
        assert.are.same({top - 3, top + 3}, reached)
      end
    end)

    it("have the ore machines' beacons too, which reach only machines of their own column", function()
      local entities = enriched(3, true, {beacon = beacon}).entities
      local reached = {}
      for _, beacon_entity in ipairs(builders.entities_named(entities, "beacon")) do
        reached[#reached + 1] = #builders.machines_reached(entities, beacon_entity, "centrifuge")
      end

      assert.are.same({2, 2, 2, 2}, reached) -- two for the four ore machines, two for the three pairs
    end)

    it("start under the ore machines with their beacons: row 20, after the machines in the rows 1 to 18 and a row to spare", function()
      local entities = enriched(2, true, {beacon = beacon}).entities

      assert.are.same({20, 24, 30, 34}, tops_of(entities, "centrifuge", 19))
    end)

    it("run the belt of the excess and the belt of the product on past the beacons, to the feed and the export of the last pair", function()
      local block = enriched(3, true)
      local rows = builders.rows_in_column(block.entities, names.belt, 1)

      assert.are.same(builders.range(14, 39), {table.unpack(rows, 5)}) -- the stubs of the ore machines first, then the belt of the excess to the last feed (row 39)
      assert.are.same({7, 40}, {block.product.column, block.product.last_row})
      assert.are.same(builders.range(1, 40), builders.rows_in_column(block.entities, names.belt, 7))
    end)

    it("have the beacon's pole in the column of the inserters, in the middle row of the beacon, between the poles of the two pairs", function()
      local entities = enriched(2, true).entities

      assert.is_not_nil(at(entities, builders.POLES.small.name, 2, 22)) -- the beacon is in the rows 21 to 23
    end)

    for _, pair_count in ipairs({2, 3, 4, 5, 8}) do
      it("pass the validator with " .. pair_count .. " pairs and beacons between them: everything is powered, the wires reach", function()
        local entities = centrifuges.build(a_build({count = 3, unloaders = 0, product_only = true, enrichment = pairs_of(pair_count, true)}))

        assert.are.same({}, validator.validate(entities, a_catalog()))
      end)

      it("pass the validator with " .. pair_count .. " pairs and medium poles, with the ore machines' beacons too", function()
        local entities = centrifuges.build(a_build(with_medium_poles({count = 5, unloaders = 0, product_only = false, enrichment = pairs_of(pair_count, true)})))

        assert.are.same({}, validator.validate(entities, a_catalog()))
      end)
    end

    it("pass the validator with beacons for the pairs alone", function()
      local entities = centrifuges.build(a_build({count = 3, beacon = false, unloaders = 0, product_only = true, enrichment = pairs_of(4, true)}))

      assert.are.same({}, validator.validate(entities, a_catalog()))
    end)
  end)
end)
