-- spec/layout/oil/cracking_spec.lua
-- The layout of a source of fluids and of the crackings of its other fluids (scripts/layout/oil/cracking.lua), drawn for a source of the size and the pipe
-- connections of the oil refinery and plants of those of the chemical plant, as the owner's hand-built blueprint of advanced oil processing does it.
-- Positions are TILES: the top-left tile an entity covers, with y growing down (see scripts/core/grid.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local cracking = require("scripts.layout.oil.cracking")
local grid = require("scripts.core.grid")
local oil_game = require("spec.support.oil_game")
local picture = require("spec.support.picture")
local poles = require("scripts.layout.finishing.poles")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES
local east, west = defines.direction.east, defines.direction.west

local SIZES = {["oil-refinery"] = 5, ["chemical-plant"] = 3}

-- What the machines are drawn as, by the recipe, in small letters when they are mirrored.
local MACHINES = {
  ["advanced-oil-processing"] = {size = 5, glyph = "R"}, ["advanced-oil-processing mirrored"] = {size = 5, glyph = "r"},
  ["heavy-oil-cracking"] = {size = 3, glyph = "H"}, ["heavy-oil-cracking mirrored"] = {size = 3, glyph = "h"},
  ["light-oil-cracking"] = {size = 3, glyph = "L"}, ["light-oil-cracking mirrored"] = {size = 3, glyph = "l"},
  ["solid-fuel-from-petroleum-gas"] = {size = 3, glyph = "S"}, ["storage-chest"] = {size = 1, glyph = "C"},
  ["lubricant"] = {size = 3, glyph = "U"},
  ["solid-fuel-from-light-oil"] = {size = 3, glyph = "F"}, ["solid-fuel-from-heavy-oil"] = {size = 3, glyph = "G"},
}

-- What `cracking.build` is asked for so many refineries, plants that crack heavy oil and plants that crack light oil.
local function request(refineries, heavy, light, changes)
  return builders.merged({
    product_box = 3,
    source = {machine = "oil-refinery", recipe = "advanced-oil-processing", count = refineries},
    steps = {
      {machine = "chemical-plant", recipe = "heavy-oil-cracking", count = heavy},
      {machine = "chemical-plant", recipe = "light-oil-cracking", count = light},
    },
    pipe = NAMES.pipe, pipe_to_ground = NAMES.pipe_to_ground, pole = NAMES.pole, pole_wire_distance = NAMES.pole_wire_distance,
  }, changes)
end

-- What `cracking.build` is asked for a layout with a leftover, for the box of the source it makes, with so many refineries, plants that
-- crack the recipe named and plants of solid fuel, and the changes to the plants of solid fuel: one inserter each, a plain belt and one
-- unloader unless they say.
local function leftover_request(product_box, recipe, refineries, cracking_plants, fuel, changes)
  local build = request(refineries, 1, 1, {product_box = product_box})
  build.steps = {{machine = "chemical-plant", recipe = recipe, count = cracking_plants}}
  build.leftover = builders.merged({
    machine = "chemical-plant", recipe = "solid-fuel-from-petroleum-gas", count = fuel, belt = NAMES.belt, inserter = NAMES.inserter,
    inserters = 1, winds = false, pole_reach = 2, unloaders = 1, unloader = NAMES.bulk_inserter, chest = "storage-chest",
  }, changes)
  return build
end

local function heavy_request(refineries, light, fuel, changes)
  return leftover_request(1, "light-oil-cracking", refineries, light, fuel, changes)
end

local function light_request(refineries, heavy, fuel, changes)
  return leftover_request(2, "heavy-oil-cracking", refineries, heavy, fuel, changes)
end

-- The layout of heavy oil with plants of lubricant as its consumer.
local function lubricant_request(refineries, light, fuel, lubricant, changes)
  local build = heavy_request(refineries, light, fuel, changes)
  build.consumer, build.consumer_kind = {machine = "chemical-plant", recipe = "lubricant", count = lubricant}, "plain"
  return build
end

-- The layout of a box of the source with plants that crack as its consumer (a cracking of the fluid the layout makes, with the water that comes along the top).
local function cracking_consumer_request(build, recipe, count)
  build.consumer, build.consumer_kind = {machine = "chemical-plant", recipe = recipe, count = count}, "cracking"
  return build
end

-- The layout of a box of the source with plants that make an item of the fluid it makes as its consumer: an output side of their own, and a belt that
-- leaves the blueprint open (no unloader).
local function item_consumer_request(build, recipe, count, changes)
  build.consumer = builders.merged({
    machine = "chemical-plant", recipe = recipe, count = count, belt = NAMES.belt, inserter = NAMES.inserter, inserters = 1, winds = false,
    pole_reach = 2, unloaders = 0,
  }, changes)
  build.consumer_kind = "item"
  return build
end

-- The picture of the entities between the columns and rows given, the machines drawn by their recipes.
local function drawn(entities, width, height, first_column)
  local copies = {}
  for index, entity in ipairs(entities) do
    local copy = builders.merged(entity, {})
    if entity.recipe then
      copy.name = entity.mirror and entity.recipe .. " mirrored" or entity.recipe
    end
    copies[index] = copy
  end
  return picture.draw(copies, MACHINES, first_column or 0, 0, width - 1, height - 1)
end

-- The top-left tiles of entities of one tile, as {x, y}.
local function tiles_of(entities)
  local tiles = {}
  for index, entity in ipairs(entities) do
    local tile = grid.top_left_tile(entity.position, 1, 1)
    tiles[index] = {tile.x, tile.y}
  end
  return tiles
end

-- The tiles of the poles of each group, as {x, y}.
local function tiles_by_group(groups)
  local found = {}
  for index, group in ipairs(groups) do
    found[index] = tiles_of(group)
  end
  return found
end

-- What the validator finds wrong with the layout asked for, its poles wired as the generator wires them. With `consumer_recipe`, the plants of that
-- recipe are the consumer of a cracking, named apart (see `oil_game.named_consumer`).
local function problems_with(build, pole, consumer_recipe)
  build.pole, build.pole_wire_distance = pole.name, pole.wire_distance
  local entities, _, groups = cracking.build(build)
  local function footprint(entity)
    local size = SIZES[entity.name] or 1
    return size, size
  end
  poles.join(groups, {entities = entities, taken = grid.taken_tiles(entities, footprint), pole = pole.name, wire_distance = pole.wire_distance})
  return validator.validate(oil_game.named_consumer(entities, consumer_recipe), oil_game.cracking_catalog())
end

local function problems_of(refineries, heavy, light, pole)
  return problems_with(request(refineries, heavy, light), pole)
end

describe("cracking, the layout of a source of fluids and the crackings of its other fluids", function()
  it("draws the owner's blueprint for two refineries and four plants of each cracking", function()
    local entities = cracking.build(request(2, 4, 4))

    assert.are.same({
      "=wt...e=============....",
      "=............t.....t....",
      "=.....+....===HHH===LLL=",
      "=..RRRRR====.bHHH=.bLLL=",
      "===RRRRR.b.=.=HHH=.=LLL=",
      "=.bRRRRR==.=.=hhh=.=lll=",
      "=.=RRRRRbt.=+thhh=+tlll=",
      "=.=RRRRR=..===hhh===lll=",
      "=.=rrrrr=..===HHH===LLL=",
      "=+=rrrrrtb.=.bHHH=.bLLL=",
      "=.trrrrr==.=.=HHH=.=LLL=",
      "===rrrrr.t.=.=hhh=.=lll=",
      "...rrrrr====+thhh=+tlll=",
      "...........===hhh===lll=",
      ".........b.......=.....=",
      ".........=========.....=",
      "........b..............=",
      "........================",
    }, drawn(entities, 24, 18))
  end)

  it("draws one machine of each column, with the runs of pipes that nothing follows capped by an end of an underground pipe", function()
    local entities = cracking.build(request(1, 1, 1))

    assert.are.same({
      "=wt...e=============....",
      "=............t.....t....",
      "=.....+....===HHH===LLL=",
      "=..RRRRR====.bHHH=.bLLL=",
      "===RRRRR.b..+=HHH=+=LLL=",
      "..bRRRRR==...t...=.t...=",
      "..=RRRRRbt.......=.....=",
      "..tRRRRR=........=.....=",
      "........tb.......=.....=",
      ".+.......=========.....=",
      "........b..............=",
      "........================",
    }, drawn(entities, 24, 12))
  end)

  it("faces the refineries east and the plants west, each column from the top with every second machine mirrored", function()
    local entities = cracking.build(request(3, 1, 2))

    local found = {}
    for _, entity in ipairs(entities) do
      if entity.recipe then
        found[#found + 1] = {entity.recipe, entity.direction, entity.mirror == true}
      end
    end
    assert.are.same({
      {"advanced-oil-processing", east, false}, {"advanced-oil-processing", east, true}, {"advanced-oil-processing", east, false},
      {"heavy-oil-cracking", west, false}, {"light-oil-cracking", west, false}, {"light-oil-cracking", west, true},
    }, found)
  end)

  it("gives the machines of each column the modules it asks for", function()
    local productive, quick = {{name = "productivity-module"}}, {{name = "speed-module"}}
    local build = request(1, 1, 1)
    build.source.modules, build.steps[2].modules = productive, quick

    local entities = cracking.build(build)

    local found = {}
    for _, entity in ipairs(entities) do
      if entity.recipe then
        found[entity.recipe] = entity.items or false
      end
    end
    assert.are.same({["advanced-oil-processing"] = productive, ["heavy-oil-cracking"] = false, ["light-oil-cracking"] = quick}, found)
  end)

  it("gives the tiles where the water and the crude oil come in", function()
    local _, entries = cracking.build(request(2, 4, 4))

    assert.are.same({first = {x = 0, y = 0}, second = {x = 2, y = 0}}, entries)
  end)

  it("gives the poles to wire, beside the pairs of each column of machines, each on its own for a pole with a short wire", function()
    local _, _, groups = cracking.build(request(3, 1, 4))

    assert.are.same({{{6, 2}}, {{1, 9}}, {{1, 19}}, {{12, 4}}, {{18, 6}}, {{18, 12}}}, tiles_by_group(groups))
  end)

  it("wires the pole above the first refinery to the one beside the first refineries when a wire reaches that far", function()
    local medium = builders.POLES.medium
    local _, _, groups = cracking.build(request(2, 4, 4, {pole = medium.name, pole_wire_distance = medium.wire_distance}))

    assert.are.same({{{6, 2}, {1, 9}}, {{12, 6}}, {{12, 12}}, {{18, 6}}, {{18, 12}}}, tiles_by_group(groups))
    local above, beside = groups[1][1], groups[1][2]
    assert.are.same({{above.entity_number, "pole_copper", beside.entity_number, "pole_copper"}}, above.wires)
  end)

  for _, pole in ipairs({builders.POLES.small, builders.POLES.medium}) do
    it("passes the validator with odd and even numbers of machines in every column, for the " .. pole.name, function()
      local found = {}
      for refineries = 1, 4 do
        for _, heavy in ipairs({1, 2, 5}) do
          for _, light in ipairs({1, 4, 9}) do
            for _, problem in ipairs(problems_of(refineries, heavy, light, pole)) do
              found[#found + 1] = string.format("%d %d %d: %s", refineries, heavy, light, problem)
            end
          end
        end
      end

      assert.are.same({}, found)
    end)
  end

  it("brings the light oil and the petroleum gas of a few refineries down past many more plants, coming up on the way", function()
    local entities = cracking.build(request(1, 2, 12))

    -- The pipes that come up below the refinery's rows, in the column of the gas (8) and in that of the light oil (9), never side by side.
    local up = {}
    for _, entity in ipairs(entities) do
      local tile = grid.top_left_tile(entity.position, 1, 1)
      if entity.name == NAMES.pipe and (tile.x == 8 or tile.x == 9) and tile.y > 10 and tile.y < 38 then
        up[#up + 1] = {tile.x, tile.y}
      end
    end
    assert.are.same({{8, 17}, {8, 27}, {8, 37}, {9, 15}, {9, 25}, {9, 35}}, up)
    assert.are.same({}, problems_of(1, 2, 12, builders.POLES.small))
  end)

  local WRONG_STEPS = "cracking: the crackings or the leftover are not those of the layout, or its source has no machine"

  it("stops for another number of crackings", function()
    local build = request(1, 1, 1)
    build.steps[2] = nil

    assert.has_error(function() cracking.build(build) end, WRONG_STEPS)
  end)

  it("stops for a product no layout makes", function()
    local build = request(1, 1, 1, {product_box = 4})

    assert.has_error(function() cracking.build(build) end, "cracking: no layout makes the fluid of that box of the source")
  end)

  describe("with a leftover, for heavy oil", function()
    it("draws the owner's blueprint for two refineries and four plants of each column, with the mod's output side", function()
      local entities = cracking.build(heavy_request(2, 4, 4))

      assert.are.same({
        "=wt...e========.........",
        "=.............t.........",
        "=.....+.....===LLL=SSS}v",
        "=..RRRRR===.=.bLLL=SSS+v",
        "===RRRRR.bt.=.=LLL=SSS.v",
        "=.bRRRRR==..=.=lll=SSS.v",
        "=.=RRRRRbt..=+tlll=SSS+v",
        "=.=RRRRR=...===lll=SSS}v",
        "=.=rrrrr=...===LLL=SSS}v",
        "=+=rrrrrtb..=.bLLL=SSS.v",
        "=.trrrrr==..=.=LLL=SSS.v",
        "===rrrrr.tb.=.=lll=SSS.v",
        "...rrrrr===.=+tlll=SSS+v",
        "..........t.===lll=SSS}v",
        ".........b..=.....=...+}",
        ".........====.....=....C",
        "........b.........=.....",
        "........===========.....",
        "..........b.............",
        "..........=.............",
      }, drawn(entities, 24, 20))
    end)

    it("carries the belt of the item on below the plants to an inserter and a chest for each unloader, the last at its end", function()
      local entities = cracking.build(heavy_request(1, 1, 3, {inserters = 2, winds = true, unloaders = 3}))

      assert.are.same({
        ".........",
        ".....v...",
        "=SSS}>v..",
        "=SSS}>v..",
        "=SSS+.v..",
        "=SSS+.v..",
        "=SSS}>v..",
        "=SSS}v<..",
        "=SSS}>v..",
        "=SSS}>v..",
        "=SSS+.v..",
        "=.....v}C",
        "=.....v}C",
        "=....+}..",
        "=.....C..",
      }, drawn(entities, 27, 15, 18))
    end)

    it("ends the belt open below the last plant without unloaders", function()
      local entities = cracking.build(heavy_request(1, 1, 3, {unloaders = 0}))

      local chests, lowest = 0, 0
      for _, entity in ipairs(entities) do
        chests = chests + (entity.name == "storage-chest" and 1 or 0)
        if entity.name == NAMES.belt then
          lowest = math.max(lowest, grid.top_left_tile(entity.position, 1, 1).y)
        end
      end
      assert.are.same({0, 10}, {chests, lowest}) -- the three plants stand in the rows 2 to 10
    end)

    it("gives the output side of the leftover as one group of poles, already wired", function()
      local _, _, groups = cracking.build(heavy_request(2, 4, 4))

      local sizes = {}
      for index, group in ipairs(groups) do
        sizes[index] = #group
      end
      assert.are.same({1, 1, 1, 1, 3, 1}, sizes) -- above and beside the refineries, two of the cracking, the output side, the unloader
    end)

    it("stops for two crackings with a leftover", function()
      local build = heavy_request(1, 1, 1)
      build.steps[2] = build.steps[1]

      assert.has_error(function() cracking.build(build) end, WRONG_STEPS)
    end)
  end)

  describe("with a leftover, for light oil", function()
    it("cracks the heavy oil where petroleum gas does and sends the light oil out below, with the gas going to the solid fuel", function()
      local entities = cracking.build(light_request(2, 2, 4))

      assert.are.same({
        "=wt...e=======...........",
        "=............t...........",
        "=.....+....===HHH=.=SSS}v",
        "=..RRRRR====.bHHH=.=SSS+v",
        "===RRRRR.b.=.=HHH=.=SSS.v",
        "=.bRRRRR==.=.=hhh=.=SSS.v",
        "=.=RRRRRbt.=+thhh=.=SSS+v",
        "=.=RRRRR=..===hhh=.=SSS}v",
        "=.=rrrrr=..=.....=.=SSS}v",
        "=+=rrrrrtb.=.....=.=SSS.v",
        "=.trrrrr==.=.....=.=SSS.v",
        "===rrrrr.t.=.....=.=SSS.v",
        "...rrrrr====.....=.=SSS+v",
        ".................=.=SSS}v",
        ".........b.......=.=...+}",
        ".........=========.=....C",
        "........b........t.=.....",
        "........============.....",
        ".................b.......",
        ".................=.......",
      }, drawn(entities, 25, 20))
    end)
  end)

  describe("with a consumer, the plants of lubricant that take the heavy oil", function()
    it("takes the heavy oil on along a row below to the plants at the east end, whose lubricant goes out below them", function()
      local entities = cracking.build(lubricant_request(2, 4, 4, 2))

      assert.are.same({
        "=wt...e========..................",
        "=.............t..................",
        "=.....+.....===LLL=SSS}v....=UUU=",
        "=..RRRRR===.=.bLLL=SSS+v....=UUU=",
        "===RRRRR.bt.=.=LLL=SSS.v....=UUU=",
        "=.bRRRRR==..=.=lll=SSS.v....=UUU=",
        "=.=RRRRRbt..=+tlll=SSS+v...+=UUU=",
        "=.=RRRRR=...===lll=SSS}v....=UUU=",
        "=.=rrrrr=...===LLL=SSS}v....=...=",
        "=+=rrrrrtb..=.bLLL=SSS.v....=...=",
        "=.trrrrr==..=.=LLL=SSS.v....=...=",
        "===rrrrr.tb.=.=lll=SSS.v....=...=",
        "...rrrrr===.=+tlll=SSS+v....=...=",
        "..........t.===lll=SSS}v....=...=",
        ".........b..=.....=...+}....=...=",
        ".........====.....=....C....=...=",
        "........b.........=.........=...=",
        "........===========.........=...=",
        "..........b.................=...=",
        "..........===========w.....e=...=",
      }, drawn(entities, 33, 20))
    end)

    it("passes the heavy oil under the output side of the leftover and under its chests, however far down they reach", function()
      local entities = cracking.build(lubricant_request(1, 1, 1, 1, {unloaders = 13}))

      assert.are.same({
        "=wt...e========..................",
        "=.............t..................",
        "=.....+.....===LLL=SSS}v....=UUU=",
        "=..RRRRR===.=.bLLL=SSS+v....=UUU=",
        "===RRRRR.bt.=+=LLL=SSS.v...+=UUU=",
        "..bRRRRR==..=.t...=....v}C..=...=",
        "..=RRRRRbt..=.....=....v}C..=...=",
        "..tRRRRR=...=.....=...+v}C..=...=",
        "........tb..=.....=....v}C..=...=",
        ".+.......====.....=....v}C..=...=",
        "........b.........=....v}C..=...=",
        "........===========....v}C..=...=",
        "..........b...........+v}C..=...=",
        "..........===========w.v}C.e=...=",
        ".......................v}C.......",
        ".......................v}C.......",
        ".......................v}C.......",
        "......................+}.........",
        ".......................C.........",
      }, drawn(entities, 33, 19))
    end)

    it("faces the plants of the consumer west, none of them mirrored", function()
      local entities = cracking.build(lubricant_request(1, 1, 1, 3))

      local found = {}
      for _, entity in ipairs(entities) do
        if entity.recipe == "lubricant" then
          found[#found + 1] = {entity.direction, entity.mirror == true}
        end
      end
      assert.are.same({{west, false}, {west, false}, {west, false}}, found)
    end)

    it("stops for a consumer in a layout with no place for one: that of petroleum gas", function()
      local build = request(1, 1, 1)
      build.consumer, build.consumer_kind = {machine = "chemical-plant", recipe = "lubricant", count = 1}, "plain"

      assert.has_error(function() cracking.build(build) end, "cracking: the layout has no place for a consumer")
    end)
  end)

  describe("with a consumer that cracks, the plants that take the oil of the layout with water", function()
    it("draws the cracking of the heavy oil east of the leftover, with the water along the top row and the light oil going out below", function()
      local entities = cracking.build(cracking_consumer_request(leftover_request(1, "light-oil-cracking", 2, 4, 4), "heavy-oil-cracking", 4))

      assert.are.same({
        "=wt...e========================.........",
        "=.............t...............t.........",
        "=.....+.....===LLL=SSS}v....===HHH=.....",
        "=..RRRRR===.=.bLLL=SSS+v....=.bHHH=.....",
        "===RRRRR.bt.=.=LLL=SSS.v....=.=HHH=.....",
        "=.bRRRRR==..=.=lll=SSS.v....=.=hhh=.....",
        "=.=RRRRRbt..=+tlll=SSS+v....=+thhh=.....",
        "=.=RRRRR=...===lll=SSS}v....===hhh=.....",
        "=.=rrrrr=...===LLL=SSS}v....===HHH=.....",
        "=+=rrrrrtb..=.bLLL=SSS.v....=.bHHH=.....",
        "=.trrrrr==..=.=LLL=SSS.v....=.=HHH=.....",
        "===rrrrr.tb.=.=lll=SSS.v....=.=hhh=.....",
        "...rrrrr===.=+tlll=SSS+v....=+thhh=.....",
        "..........t.===lll=SSS}v....===hhh=.....",
        ".........b..=.....=...+}....=.....=.....",
        ".........====.....=....C....=.....=.....",
        "........b.........=.........=.....=.....",
        "........===========.........=.....=.....",
        "..........b.................=.....=.....",
        "..........===========w.....e=.....=.....",
      }, drawn(entities, 40, 20))
    end)

    it("draws the cracking of the light oil east of the leftover of the layout of light oil, the petroleum gas going out below", function()
      local entities = cracking.build(cracking_consumer_request(leftover_request(2, "heavy-oil-cracking", 2, 4, 4), "light-oil-cracking", 4))

      assert.are.same({
        "=wt...e=========================..........",
        "=............t.................t..........",
        "=.....+....===HHH=.=SSS}v....===LLL=......",
        "=..RRRRR====.bHHH=.=SSS+v....=.bLLL=......",
        "===RRRRR.b.=.=HHH=.=SSS.v....=.=LLL=......",
        "=.bRRRRR==.=.=hhh=.=SSS.v....=.=lll=......",
        "=.=RRRRRbt.=+thhh=.=SSS+v....=+tlll=......",
        "=.=RRRRR=..===hhh=.=SSS}v....===lll=......",
        "=.=rrrrr=..===HHH=.=SSS}v....===LLL=......",
        "=+=rrrrrtb.=.bHHH=.=SSS.v....=.bLLL=......",
        "=.trrrrr==.=.=HHH=.=SSS.v....=.=LLL=......",
        "===rrrrr.t.=.=hhh=.=SSS.v....=.=lll=......",
        "...rrrrr====+thhh=.=SSS+v....=+tlll=......",
        "...........===hhh=.=SSS}v....===lll=......",
        ".........b.......=.=...+}....=.....=......",
        ".........=========.=....C....=.....=......",
        "........b........t.=.........=.....=......",
        "........============.........=.....=......",
        ".................b...........=.....=......",
        ".................=====w.....e=.....=......",
      }, drawn(entities, 42, 20))
    end)

    it("faces the plants west, every second one mirrored like those of the other crackings", function()
      local entities = cracking.build(cracking_consumer_request(leftover_request(1, "light-oil-cracking", 1, 1, 1), "heavy-oil-cracking", 3))

      local found = {}
      for _, entity in ipairs(entities) do
        if entity.recipe == "heavy-oil-cracking" then
          found[#found + 1] = {entity.direction, entity.mirror == true}
        end
      end
      assert.are.same({{west, false}, {west, true}, {west, false}}, found)
    end)

    it("passes the validator for both layouts, with plants of each height, with the water of the consumer joined to that of the others", function()
      for _, pole in ipairs({builders.POLES.small, builders.POLES.medium}) do
        for _, box in ipairs({{1, "light-oil-cracking", "heavy-oil-cracking"}, {2, "heavy-oil-cracking", "light-oil-cracking"}}) do
          for _, plants in ipairs({1, 2, 3, 4, 7}) do
            local build = cracking_consumer_request(leftover_request(box[1], box[2], 3, 2, 2), box[3], plants)

            assert.are.same({}, problems_with(build, pole, box[3]), box[3] .. " with " .. plants .. " plants")
          end
        end
      end
    end)

    it("stops for a consumer of a kind the layouts do not draw", function()
      local build = cracking_consumer_request(leftover_request(1, "light-oil-cracking", 1, 1, 1), "heavy-oil-cracking", 1)
      build.consumer_kind = "wide"

      assert.has_error(function() cracking.build(build) end, "cracking: a consumer is of one of the kinds the layout draws: plain, cracking or item")
    end)

    it("stops for a consumer with no kind", function()
      local build = cracking_consumer_request(leftover_request(1, "light-oil-cracking", 1, 1, 1), "heavy-oil-cracking", 1)
      build.consumer_kind = nil

      assert.has_error(function() cracking.build(build) end, "cracking: a consumer is of one of the kinds the layout draws: plain, cracking or item")
    end)
  end)

  describe("with a consumer that makes an item, the plants of solid fuel from the oil of the layout", function()
    it("draws the plants of the heavy oil east of the leftover, with an output side and a belt that ends open", function()
      local entities = cracking.build(item_consumer_request(leftover_request(1, "light-oil-cracking", 2, 4, 4), "solid-fuel-from-heavy-oil", 4))

      assert.are.same({
        "=wt...e========.........................",
        "=.............t.........................",
        "=.....+.....===LLL=SSS}v....=GGG}v......",
        "=..RRRRR===.=.bLLL=SSS+v....=GGG+v......",
        "===RRRRR.bt.=.=LLL=SSS.v....=GGG.v......",
        "=.bRRRRR==..=.=lll=SSS.v....=GGG.v......",
        "=.=RRRRRbt..=+tlll=SSS+v....=GGG+v......",
        "=.=RRRRR=...===lll=SSS}v....=GGG}v......",
        "=.=rrrrr=...===LLL=SSS}v....=GGG}v......",
        "=+=rrrrrtb..=.bLLL=SSS.v....=GGG.v......",
        "=.trrrrr==..=.=LLL=SSS.v....=GGG.v......",
        "===rrrrr.tb.=.=lll=SSS.v....=GGG.v......",
        "...rrrrr===.=+tlll=SSS+v....=GGG+v......",
        "..........t.===lll=SSS}v....=GGG}v......",
        ".........b..=.....=...+}....=...........",
        ".........====.....=....C....=...........",
        "........b.........=.........=...........",
        "........===========.........=...........",
        "..........b.................=...........",
        "..........===========w.....e=...........",
      }, drawn(entities, 40, 20))
    end)

    it("draws the plants of the light oil east of the leftover of the layout of light oil", function()
      local entities = cracking.build(item_consumer_request(leftover_request(2, "heavy-oil-cracking", 2, 4, 4), "solid-fuel-from-light-oil", 4))

      assert.are.same({
        "=wt...e=======............................",
        "=............t............................",
        "=.....+....===HHH=.=SSS}v....=FFF}v.......",
        "=..RRRRR====.bHHH=.=SSS+v....=FFF+v.......",
        "===RRRRR.b.=.=HHH=.=SSS.v....=FFF.v.......",
        "=.bRRRRR==.=.=hhh=.=SSS.v....=FFF.v.......",
        "=.=RRRRRbt.=+thhh=.=SSS+v....=FFF+v.......",
        "=.=RRRRR=..===hhh=.=SSS}v....=FFF}v.......",
        "=.=rrrrr=..===HHH=.=SSS}v....=FFF}v.......",
        "=+=rrrrrtb.=.bHHH=.=SSS.v....=FFF.v.......",
        "=.trrrrr==.=.=HHH=.=SSS.v....=FFF.v.......",
        "===rrrrr.t.=.=hhh=.=SSS.v....=FFF.v.......",
        "...rrrrr====+thhh=.=SSS+v....=FFF+v.......",
        "...........===hhh=.=SSS}v....=FFF}v.......",
        ".........b.......=.=...+}....=............",
        ".........=========.=....C....=............",
        "........b........t.=.........=............",
        "........============.........=............",
        ".................b...........=............",
        ".................=====w.....e=............",
      }, drawn(entities, 42, 20))
    end)

    it("takes no water: the pipe along the top row ends at the last cracking", function()
      local entities = cracking.build(item_consumer_request(leftover_request(1, "light-oil-cracking", 2, 4, 4), "solid-fuel-from-heavy-oil", 4))

      local row = drawn(entities, 40, 1)[1]
      assert.are.equal("=wt...e========.........................", row)
    end)

    it("stops when the belt of the consumer has an unloader, which would take what leaves the blueprint", function()
      local build = item_consumer_request(leftover_request(1, "light-oil-cracking", 1, 1, 1), "solid-fuel-from-heavy-oil", 1, {unloaders = 1})

      assert.has_error(function() cracking.build(build) end, "cracking: the belt of an item consumer leaves the blueprint, with no unloader on it")
    end)

    it("passes the validator for both layouts, winding belts and several plants, for the small and the medium pole", function()
      for _, pole in ipairs({builders.POLES.small, builders.POLES.medium}) do
        for _, box in ipairs({{1, "light-oil-cracking", "solid-fuel-from-heavy-oil", "heavy-fuel-plant"}, {2, "heavy-oil-cracking", "solid-fuel-from-light-oil", "light-fuel-plant"}}) do
          for _, plants in ipairs({1, 2, 5}) do
            local build = item_consumer_request(leftover_request(box[1], box[2], 3, 2, 2, {winds = true, inserters = 2}), box[3], plants, {winds = true, inserters = 2})

            assert.are.same({}, problems_with(build, pole), box[3] .. " with " .. plants .. " plants")
          end
        end
      end
    end)
  end)

  describe("with a leftover", function()
    local function with_tall_consumer(refineries, cracking_plants, fuel, changes)
      return lubricant_request(refineries, cracking_plants, fuel, 2 * refineries + 1, changes)
    end

    for _, case in ipairs({
      {what = "heavy oil", build = heavy_request}, {what = "light oil", build = light_request}, {what = "lubricant", build = with_tall_consumer},
    }) do
      for _, pole in ipairs({builders.POLES.small, builders.POLES.medium}) do
        local name = "passes the validator for " .. case.what .. " with columns of different heights, winding belts and several unloaders, for the "
        it(name .. pole.name, function()
          local found = {}
          for refineries = 1, 3 do
            for _, cracking_plants in ipairs({1, 6}) do
              for _, fuel in ipairs({{1, 1, false, 0}, {4, 1, true, 1}, {9, 2, true, 4}}) do
                local build = case.build(refineries, cracking_plants, fuel[1], {inserters = fuel[2], winds = fuel[3], unloaders = fuel[4]})
                build.leftover.pole_reach = pole == builders.POLES.small and 2 or 3
                for _, problem in ipairs(problems_with(build, pole)) do
                  found[#found + 1] = string.format("%d %d %d: %s", refineries, cracking_plants, fuel[1], problem)
                end
              end
            end
          end

          assert.are.same({}, found)
        end)
      end
    end
  end)

  -- The layout of petroleum gas as a block of another blueprint: the plants that take the gas stand east of the pipe the last cracking makes it into,
  -- which is the outlet, from the row the plants of the crackings start in, and the pipe spans the rows they take.
  describe("petroleum gas as a block that the plants of another part stand beside", function()
    local function product_of(refineries, heavy, light, beside_rows)
      local _, _, _, product = cracking.build(request(refineries, heavy, light, {outlet = true, beside_rows = beside_rows}))
      return product
    end

    it("takes the gas out by the pipe the last cracking makes it into, which is the easternmost", function()
      local entities, _, _, product = cracking.build(request(2, 4, 4, {outlet = true}))

      local east_most = 0
      for _, entity in ipairs(entities) do
        local size = SIZES[entity.name] or 1
        east_most = math.max(east_most, grid.top_left_tile(entity.position, size, size).x + size - 1)
      end
      assert.are.same({23, true}, {product.column, product.fluid})
      assert.are.equal(23, east_most)
    end)

    it("draws nothing for the layout of petroleum gas that it does not draw without the outlet", function()
      local without = cracking.build(request(2, 4, 4))
      local with = cracking.build(request(2, 4, 4, {outlet = true}))

      assert.are.equal(#without, #with)
    end)

    it("starts the rows of the plants beside the pipe where the plants of the crackings start, and ends the pipe on the row of the gas", function()
      local product = product_of(2, 4, 4)

      assert.are.same({2, 17}, {product.first_row, product.last_row}) -- the plants of the crackings end in the row 13, the gas goes along the row 17
    end)

    it("spans the rows of the plants beside it: more of them than the machines take move the pipe and its row down", function()
      assert.are.same({17, 35}, {product_of(2, 4, 4).last_row, product_of(2, 4, 4, 30).last_row}) -- 30 rows from the row 2 end in the row 31
    end)

    it("keeps the rows as they are for plants beside it that take fewer rows than the machines do", function()
      assert.are.equal(product_of(2, 4, 4).last_row, product_of(2, 4, 4, 6).last_row)
    end)

    it("says where the water row that crosses to the plants ends, for a part that takes water from it", function()
      assert.are.same({x = 19, y = 0}, product_of(2, 4, 4).water)
    end)

    it("passes the validator with the pipe spanning the rows of plants beside it", function()
      for _, beside_rows in ipairs({6, 30}) do
        local build = request(2, 4, 4, {outlet = true, beside_rows = beside_rows})

        assert.are.same({}, problems_with(build, builders.POLES.small), beside_rows)
      end
    end)
  end)

  describe("fits, whether a machine has the size and the connections the layout draws", function()
    local function boxes(tiles)
      local found = {}
      for index, box in ipairs(tiles) do
        found[index] = {production_type = box[1], tiles = {{x = box[2], y = box[3]}}}
      end
      return found
    end
    local refinery = boxes({{"input", 1, 5}, {"input", 3, 5}, {"output", 0, -1}, {"output", 2, -1}, {"output", 4, -1}})
    local plant = boxes({{"input", 0, -1}, {"input", 2, -1}, {"output", 0, 3}, {"output", 2, 3}})

    it("is so for the oil refinery as the source and for the chemical plant as a cracking", function()
      assert.are.same({true, true}, {cracking.fits("source", 5, refinery), cracking.fits("plant", 3, plant)})
    end)

    it("is not so for a machine of another size", function()
      assert.is_false(cracking.fits("source", 7, refinery))
    end)

    it("is not so for a machine with other connections", function()
      local swapped = boxes({{"input", 3, 5}, {"input", 1, 5}, {"output", 0, -1}, {"output", 2, -1}, {"output", 4, -1}})

      assert.are.same({false, false}, {cracking.fits("source", 5, swapped), cracking.fits("plant", 3, refinery)})
    end)
  end)
end)
