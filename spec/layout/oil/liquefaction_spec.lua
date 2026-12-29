-- spec/layout/oil/liquefaction_spec.lua
-- The layout of coal liquefaction (scripts/layout/oil/liquefaction.lua, drawn with scripts/layout/oil/cracking.lua): the boilers, the belts of coal, the pipes of
-- steam and of heavy oil and the inserters west of the refineries, after the owner's hand-built blueprint, and the pipes that take what
-- the refineries make east of them as the layout of advanced oil processing does. Positions are TILES: the top-left tile an entity covers,
-- with y growing down (see scripts/core/grid.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local cracking = require("scripts.layout.oil.cracking")
local grid = require("scripts.core.grid")
local oil_game = require("spec.support.oil_game")
local picture = require("spec.support.picture")
local poles = require("scripts.layout.finishing.poles")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES

-- What the machines are drawn as, by the recipe, in small letters when they are mirrored; the boiler by its name.
local MACHINES = {
  ["coal-liquefaction"] = {size = 5, glyph = "R"}, ["coal-liquefaction mirrored"] = {size = 5, glyph = "r"},
  ["heavy-oil-cracking"] = {size = 3, glyph = "H"}, ["heavy-oil-cracking mirrored"] = {size = 3, glyph = "h"},
  ["light-oil-cracking"] = {size = 3, glyph = "L"}, ["light-oil-cracking mirrored"] = {size = 3, glyph = "l"},
  ["solid-fuel-from-petroleum-gas"] = {size = 3, glyph = "S"}, ["storage-chest"] = {size = 1, glyph = "C"},
  lubricant = {size = 3, glyph = "U"}, boiler = {width = 3, height = 2, glyph = "B"},
}

-- What `cracking.build` is asked for, so many refineries and boilers, and plants that crack heavy oil and light oil (for the petroleum gas
-- layout, the third box of the refinery).
local function request(refineries, boilers, heavy, light, changes)
  return builders.merged({
    product_box = 3,
    source = {machine = "oil-refinery", recipe = "coal-liquefaction", count = refineries},
    steps = {
      {machine = "chemical-plant", recipe = "heavy-oil-cracking", count = heavy},
      {machine = "chemical-plant", recipe = "light-oil-cracking", count = light},
    },
    liquefaction = {
      boilers = {machine = "boiler", count = boilers}, fuel_inserter = NAMES.inserter, coal_inserter = NAMES.bulk_inserter,
      belt = NAMES.belt, splitter = NAMES.splitter, underground = NAMES.underground,
    },
    pipe = NAMES.pipe, pipe_to_ground = NAMES.pipe_to_ground, pole = NAMES.pole, pole_wire_distance = NAMES.pole_wire_distance,
  }, changes)
end

-- The same for a layout with a leftover, for the box of the source it makes: one cracking and plants of solid fuel, one inserter each, a
-- plain belt and one unloader.
local function leftover_request(product_box, recipe, refineries, boilers, cracking_plants, fuel)
  local build = request(refineries, boilers, 1, 1, {product_box = product_box})
  build.steps = {{machine = "chemical-plant", recipe = recipe, count = cracking_plants}}
  build.leftover = {
    machine = "chemical-plant", recipe = "solid-fuel-from-petroleum-gas", count = fuel, belt = NAMES.belt, inserter = NAMES.inserter,
    inserters = 1, winds = false, pole_reach = 2, unloaders = 1, unloader = NAMES.bulk_inserter, chest = "storage-chest",
  }
  return build
end

-- The picture of the entities between the columns and rows given, the machines drawn by their recipes.
local function drawn(entities, width, height)
  local copies = {}
  for index, entity in ipairs(entities) do
    local copy = builders.merged(entity, {})
    if entity.recipe then
      copy.name = entity.mirror and entity.recipe .. " mirrored" or entity.recipe
    end
    copies[index] = copy
  end
  return picture.draw(copies, MACHINES, 0, 0, width - 1, height - 1)
end

local function footprint(entity)
  if entity.name == "boiler" then
    return 2, 3
  end
  if entity.name == NAMES.splitter then
    return 2, 1
  end
  local size = ({["oil-refinery"] = 5, ["chemical-plant"] = 3})[entity.name] or 1
  return size, size
end

-- The entities of the layout asked for, with its poles wired as the generator wires them.
local function built(build, pole)
  build.pole, build.pole_wire_distance = pole.name, pole.wire_distance
  local entities, entries, groups = cracking.build(build)
  poles.join(groups, {entities = entities, taken = grid.taken_tiles(entities, footprint), pole = pole.name, wire_distance = pole.wire_distance})
  return entities, entries
end

-- What the validator finds wrong with the layout asked for. (The catalog has the refinery of coal liquefaction, which takes heavy oil
-- and steam, and the boilers facing east: the first of a column takes the water, which goes on to the others through the connections
-- they have to each other.)
local function problems_with(build, pole)
  local entities = built(build, pole)
  return validator.validate(oil_game.named(entities), oil_game.cracking_catalog())
end

-- What the belt tracer finds wrong with the coal: the belt that comes in at the top (what the player supplies, on both lanes) has to
-- reach, as coal on both lanes, the belt that every inserter of the refineries and of the boilers takes from.
local function coal_problems(build, pole)
  local entities, entries = built(build, pole)
  return tracer.problems(entities, {
    machines = {["oil-refinery"] = {size = 5, eats = {"coal"}}, boiler = {width = 3, height = 2, eats = {"coal"}}},
    raw = {["oil-refinery"] = true, boiler = true}, raw_lanes = {["oil-refinery"] = {"coal"}, boiler = {"coal"}}, product = "solid-fuel",
    supplies = {{x = entries.items.x, y = entries.items.y, item = "coal"}},
  })
end

describe("coal liquefaction, the layout of its refineries, boilers and belts", function()
  it("draws the boilers beside the belts, the refineries' belt under the pipes of steam, and the heavy oil going round", function()
    local entities = cracking.build(request(4, 2, 2, 2))

    assert.are.same({
      "..=w.v=...e=============....",
      "..=.SS=...+......t.....t....",
      "v]=[<v============HHH===LLL=",
      "v}BB.n=RRRRR====.bHHH=.bLLL=",
      "v+BB=.=RRRRR.b.=.=HHH=.=LLL=",
      "v.BB=+tRRRRR==.=.=hhh=.=lll=",
      "v}BB===RRRRRbt.=+thhh=+tlll=",
      "..BB=u}RRRRR=..===hhh===lll=",
      "..BB=n}rrrrr=..=.....=.....=",
      "....===rrrrrtb.=.....=.....=",
      "....=+brrrrr==.=.....=.....=",
      "....=.=rrrrr.t.=.....=.....=",
      "....=u=rrrrr====.....=.....=",
      "....=n=RRRRR====.....=.....=",
      "....=.=RRRRR.b.=.....=.....=",
      "....=+tRRRRR==.=.....=.....=",
      "....===RRRRRbt.=.....=.....=",
      "....=u}RRRRR=..=.....=.....=",
      "....=n}rrrrr=..=.....=.....=",
      "....===rrrrrtb.=.....=.....=",
      ".....+brrrrr==.=.....=.....=",
      "......=rrrrr.t.=.....=.....=",
      ".....u.rrrrr====.....=.....=",
      ".............b.......=.....=",
      ".............=========.....=",
      "............b..............=",
      "............================",
    }, drawn(entities, 28, 27))
  end)

  it("draws one refinery with one boiler, with no underground pipe of heavy oil and the inserter in the last row", function()
    local entities = cracking.build(request(1, 1, 1, 1))

    assert.are.same({
      "..=w.v=...e=============....",
      "..=.SS=...+......t.....t....",
      "v]=[<v============HHH===LLL=",
      "v}BB.n=RRRRR====.bHHH=.bLLL=",
      ".+BB=.=RRRRR.b..+=HHH=+=LLL=",
      "..BB=+.RRRRR==...t...=.t...=",
      "....===RRRRRbt.......=.....=",
      ".....u}RRRRR=........=.....=",
      "............tb.......=.....=",
      ".............=========.....=",
      "............b..............=",
      "............================",
    }, drawn(entities, 28, 12))
  end)

  it("gives the entries where the water, the heavy oil that starts the refineries and the belt of coal come down", function()
    local _, entries = cracking.build(request(2, 1, 1, 1))

    assert.are.same({first = {x = 2, y = 0}, second = {x = 6, y = 0}, items = {x = 5, y = 0}}, entries)
  end)

  describe("the machines and pipes of it", function()
    -- The validator checks that every pipe is in the network of its fluid and no two networks touch, that the machines take and give their
    -- fluids at the pipes, that every inserter picks up from and drops onto a belt or a machine, that everything that needs power is
    -- powered and the poles are wired in one network.
    for _, pole in ipairs({builders.POLES.small, builders.POLES.medium}) do
      for _, case in ipairs({{1, 1, 1, 1}, {2, 1, 1, 1}, {3, 1, 1, 2}, {4, 2, 2, 2}, {5, 2, 2, 3}, {8, 3, 3, 4}}) do
        it(string.format("is sound with %d refineries and %d boilers, the %s pole", case[1], case[2], pole.name), function()
          assert.are.same({}, problems_with(request(case[1], case[2], case[3], case[4]), pole))
        end)
      end
    end

    it("is sound for the light oil layout", function()
      assert.are.same({}, problems_with(leftover_request(2, "heavy-oil-cracking", 3, 1, 1, 1), builders.POLES.medium))
    end)

    it("is sound for the heavy oil layout", function()
      assert.are.same({}, problems_with(leftover_request(1, "light-oil-cracking", 3, 1, 2, 1), builders.POLES.medium))
    end)

    it("is sound for the heavy oil layout with the plants of lubricant east of it", function()
      local build = leftover_request(1, "light-oil-cracking", 3, 1, 2, 1)
      build.consumer, build.consumer_kind = {machine = "chemical-plant", recipe = "lubricant", count = 2}, "plain"

      assert.are.same({}, problems_with(build, builders.POLES.medium))
    end)
  end)

  describe("the coal", function()
    -- The belt that comes in at the top is divided by the splitter: one belt goes down the boilers, the other down the refineries, where it
    -- goes under the pipes of steam, and an inserter at each machine takes from it.
    for _, case in ipairs({{1, 1}, {2, 1}, {3, 1}, {4, 2}, {7, 3}}) do
      it(string.format("reaches the inserters of %d refineries and %d boilers", case[1], case[2]), function()
        assert.are.same({}, coal_problems(request(case[1], case[2], 2, 2), builders.POLES.medium))
      end)
    end

    it("does not reach an inserter of the refineries when a piece of the belt is gone", function()
      local build = request(2, 1, 1, 1)
      build.pole, build.pole_wire_distance = builders.POLES.medium.name, builders.POLES.medium.wire_distance
      local entities, entries = cracking.build(build)
      local kept = {}
      for _, entity in ipairs(entities) do
        local tile = grid.top_left_tile(entity.position, 1, 1)
        if not (tile.x == 5 and tile.y == 7) then -- the exit of the first refinery's hop
          kept[#kept + 1] = entity
        end
      end

      local problems = tracer.problems(kept, {
        machines = {["oil-refinery"] = {size = 5, eats = {"coal"}}, boiler = {width = 3, height = 2, eats = {"coal"}}},
        raw = {["oil-refinery"] = true, boiler = true}, raw_lanes = {["oil-refinery"] = {"coal"}, boiler = {"coal"}}, product = "solid-fuel",
        supplies = {{x = entries.items.x, y = entries.items.y, item = "coal"}},
      })

      assert.has_item_containing("meets no exit within reach", problems)
    end)
  end)
end)
