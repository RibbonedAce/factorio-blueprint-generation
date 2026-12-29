-- spec/layout/oil/cracking_beacons_spec.lua
-- Where the refineries and the chemical plants of the oil layouts stand when a beacon stands between the two machines of each pair of them
-- (scripts/layout/oil/cracking/source.lua and scripts/layout/oil/cracking/plants.lua). Rows are tile rows from the top of the blueprint.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local cracking_plants = require("scripts.layout.oil.cracking.plants")
local cracking_source = require("scripts.layout.oil.cracking.source")
local grid = require("scripts.core.grid")

local BEACON = {name = "beacon", modules = {}}

describe("refineries of the oil layouts", function()
  it("stand one under the other from the third row with no gap between the machines of a pair without beacons", function()
    assert.are.same({3, 8, 13, 18}, {cracking_source.top(0, 0), cracking_source.top(1, 0), cracking_source.top(2, 0), cracking_source.top(3, 0)})
  end)

  it("leave the rows of a beacon after each pair: the second of a pair 3 rows lower, the third right after the second", function()
    assert.are.same({3, 11, 16, 24}, {cracking_source.top(0, 3), cracking_source.top(1, 3), cracking_source.top(2, 3), cracking_source.top(3, 3)})
  end)

  it("have their connections where the machine puts them, mirrored in turn from the second, whatever the gap", function()
    local found = cracking_source.connections(2, 3)

    assert.are.same({4, 14}, found.water) -- the first has its water 1 row down, the mirrored second 3 rows down
    assert.are.same({6, 12}, found.crude)
    assert.are.same({3, 15}, found.heavy)
  end)

  it("end at the last row of the last refinery", function()
    assert.are.equal(20, cracking_source.last_row({source = {count = 3, beacon = BEACON}, pole = "pole"})) -- the third starts at row 16
    assert.are.equal(17, cracking_source.last_row({source = {count = 3}}))
  end)

  it("have a gap of a beacon's size only when they have beacons", function()
    assert.are.same({3, 0}, {cracking_source.gap({source = {beacon = BEACON}}), cracking_source.gap({source = {}})})
  end)

  it("have a beacon after each pair, east of the pair, with a pole beside it that powers it", function()
    local draw = {entities = {}, poles = {}, cols = {source = 10}, build = {source = {count = 5, beacon = BEACON}, pole = "pole"}}

    cracking_source.add_beacons(draw)

    local beacons, poles = {}, {}
    for _, entity in ipairs(draw.entities) do
      local tile = grid.top_left_tile(entity.position, 3, 3)
      if entity.name == "beacon" then
        beacons[#beacons + 1] = {tile.x, tile.y}
      else
        poles[#poles + 1] = {math.floor(entity.position.x), math.floor(entity.position.y)}
      end
    end
    assert.are.same({{12, 8}, {12, 21}}, beacons) -- after the refineries 0 (rows 3 to 7) and 2 (rows 16 to 20)
    assert.are.equal(2, #poles)
    assert.are.equal(2, #draw.poles)
  end)

  it("have no beacon without a beacon in the build", function()
    local draw = {entities = {}, poles = {}, cols = {source = 10}, build = {source = {count = 5}, pole = "pole"}}

    cracking_source.add_beacons(draw)

    assert.are.same({}, draw.entities)
  end)
end)

describe("chemical plants of the oil layouts", function()
  it("stand one under the other from the second row, a beacon's rows after each pair when they have beacons", function()
    assert.are.same({2, 5, 8, 11}, {cracking_plants.top(0, 0), cracking_plants.top(1, 0), cracking_plants.top(2, 0), cracking_plants.top(3, 0)})
    assert.are.same({2, 8, 11, 17}, {cracking_plants.top(0, 3), cracking_plants.top(1, 3), cracking_plants.top(2, 3), cracking_plants.top(3, 3)})
  end)

  it("take the water and the oil at the first and last rows of a plant, the other way round for the mirrored ones", function()
    assert.are.same({4, 2}, {cracking_plants.rows(0, 0)})
    assert.are.same({5, 7}, {cracking_plants.rows(1, 0)})
    assert.are.same({13, 11}, {cracking_plants.rows(2, 3)}) -- the third plant starts at row 11, after the first pair and its beacon
  end)

  it("end at the last row of the last plant", function()
    assert.are.equal(19, cracking_plants.last_row({count = 4, beacon = BEACON}))
    assert.are.equal(13, cracking_plants.last_row({count = 4}))
  end)

  it("have a pole for each pair in the middle of the rows of its beacon, the last one up at the end for a plant alone", function()
    local draw = {entities = {}, poles = {}, build = {pole = "pole"}}

    cracking_plants.add_poles(draw, 20, {count = 5, beacon = BEACON})

    local rows = {}
    for _, entity in ipairs(draw.entities) do
      rows[#rows + 1] = math.floor(entity.position.y)
    end
    assert.are.same({6, 15, 22}, rows) -- 2 + 4, 11 + 4, and the pole of the fifth plant (rows 20 to 22) moved up to its last row
  end)

  it("have a beacon after each pair, in the column of the plants", function()
    local draw = {entities = {}, poles = {}}

    cracking_plants.add_beacons(draw, {count = 5, beacon = BEACON}, 20)

    local tiles = {}
    for _, entity in ipairs(draw.entities) do
      local tile = grid.top_left_tile(entity.position, 3, 3)
      tiles[#tiles + 1] = {tile.x, tile.y}
    end
    assert.are.same({{20, 5}, {20, 14}}, tiles)
  end)

  it("have no beacon for plants without them", function()
    local draw = {entities = {}, poles = {}}

    cracking_plants.add_beacons(draw, {count = 5}, 20)

    assert.are.same({}, draw.entities)
  end)
end)
