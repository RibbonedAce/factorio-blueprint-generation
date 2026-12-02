-- spec/generator/kinds/fluid_plant_advanced_spec.lua
-- Plants that make an item from petroleum gas (solid fuel, sulfur, plastic bar), when advanced oil processing makes the gas, with the other two oils
-- cracked into it, once the force has unlocked it (`config.fluid_makers`), and basic oil processing until then. The stand-ins of the game are those of
-- spec/support/oil_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local oil_game = require("spec.support.oil_game")
local picture = require("spec.support.picture")
local validator = require("spec.support.blueprint_validator")

local count_named, fake_force = builders.count_named, builders.fake_force

local ADVANCED = "advanced-oil-processing"

local function built(recipe, rate, force)
  _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}
  local result = generator.generate(recipe, rate, force or fake_force{})
  assert.is_not_nil(result)
  return result
end

local function recipes_in(result)
  local found = {}
  for _, entity in ipairs(result.entities) do
    if entity.recipe then
      found[entity.recipe] = true
    end
  end
  return found
end

local function set_of(...)
  local set = {}
  for _, name in ipairs({...}) do
    set[name] = true
  end
  return set
end

-- The three recipes, what the blueprint of each takes (the stand-in recipes are the game's), and the machines of its picture.
local CASES = {
  {recipe = "solid-fuel-from-petroleum-gas", item = "solid-fuel", takes = {"crude-oil", "water"}},
  {recipe = "sulfur", item = "sulfur", takes = {"crude-oil", "water"}},
  {recipe = "plastic-bar", item = "plastic-bar", takes = {"crude-oil", "water", "coal"}},
}

describe("plants whose petroleum gas advanced oil processing makes", function()
  for _, case in ipairs(CASES) do
    describe("for " .. case.recipe, function()
      it("makes the gas by advanced oil processing, with the heavy oil cracked into light oil and the light oil into the gas", function()
        local found = recipes_in(built(case.recipe, 20))

        assert.are.same(set_of(ADVANCED, "heavy-oil-cracking", "light-oil-cracking", case.recipe), found)
      end)

      for _, rate in ipairs({0.1, 1, 20, 100}) do
        it("builds a blueprint that passes the validator, with the rate " .. rate, function()
          local result = built(case.recipe, rate)

          assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
        end)
      end

      it("builds one that passes it at the most it makes", function()
        _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}
        local force = fake_force{}
        local most = tonumber(generator.max_rate_message(case.recipe, force)[2])

        local result = generator.generate(case.recipe, most, force)

        assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
      end)

      it("takes " .. table.concat(case.takes, ", ") .. ", the crude oil and the water by a pump each, and no other fluid", function()
        local result = built(case.recipe, 20)

        local amounts = oil_game.taken(result)
        for _, name in ipairs(case.takes) do
          assert.is_not_nil(amounts[name], name)
        end
        assert.are.equal(2, count_named(result.entities, "pump"))
        assert.is_nil(amounts["petroleum-gas"])
      end)

      it("has a display panel for the crude oil, the water and what else comes in, once, each", function()
        local result = built(case.recipe, 20)

        local wanted = {}
        for _, name in ipairs(case.takes) do
          wanted[#wanted + 1] = name
        end
        table.sort(wanted)
        assert.are.same(wanted, oil_game.panels_of(result.entities))
      end)

      it("builds the basic one, with a row of refineries, for a force that has not unlocked advanced oil processing", function()
        _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}

        local result = generator.generate(case.recipe, 20, fake_force{locked = {ADVANCED}})

        assert.are.same(set_of("basic-oil-processing", case.recipe), recipes_in(result))
      end)

      it("builds the basic one for a force that lacks a recipe that cracks, though it has unlocked advanced oil processing", function()
        _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}

        local result = generator.generate(case.recipe, 20, fake_force{locked = {"light-oil-cracking"}})

        assert.are.same(set_of("basic-oil-processing", case.recipe), recipes_in(result))
      end)

      it("builds the basic one with no force", function()
        _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}

        local result = generator.generate(case.recipe, 20)

        assert.are.same(set_of("basic-oil-processing", case.recipe), recipes_in(result))
      end)
    end)
  end

  -- The numbers of the stand-in recipes: a refinery's work at speed 1 takes 1,200 crude oil and 1,590 water a minute and makes 1,170 petroleum gas.
  describe("what it makes and takes", function()
    it("makes 100.8 sulfur from 2 refineries and the plants that crack and make it, taking the water of the cracking and of the sulfur", function()
      local result = built("sulfur", 100)

      -- 100.8 sulfur take 1,512 gas (30 for 2), which 2 refineries make (2,340); their crackings take 2 x 1,590 water and the sulfur 1,512
      assert.are.same({"blueprint-generation.generated", "100.8"}, {result.message[1], result.message[2]})
      assert.are.same({["crude-oil"] = "2400", water = "4692"}, oil_game.taken(result))
      assert.are.equal("sulfur: 100.8 per minute from 2 x oil-refinery, 4 x chemical-plant", result.description)
    end)

    it("makes 117 solid fuel from the gas of 2 refineries, 20 a solid fuel, and takes the water of the crackings", function()
      local result = built("solid-fuel-from-petroleum-gas", 100)

      assert.are.same({"blueprint-generation.generated", "117"}, {result.message[1], result.message[2]})
      assert.are.same({["crude-oil"] = "2400", water = "3180"}, oil_game.taken(result))
      assert.are.equal("solid-fuel: 117 per minute from 2 x oil-refinery, 5 x chemical-plant", result.description)
    end)

    it("makes 100.8 plastic bars, the most that a plant moves, from the gas of one refinery, and takes the coal beside the crude oil and the water", function()
      local result = built("plastic-bar", 100)

      assert.are.same({"blueprint-generation.generated-with-belts", "100.8"}, {result.message[1], result.message[2]})
      assert.are.same({["crude-oil"] = "1200", water = "1590", coal = "50.4"}, oil_game.taken(result))
      assert.are.equal("plastic-bar: 100.8 per minute from 1 x oil-refinery, 3 x chemical-plant", result.description)
    end)

    it("takes less crude oil than basic oil processing does for the same sulfur: 1,200 for a gas that takes 2,240 there", function()
      _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}
      local basic = generator.generate("plastic-bar", 100, fake_force{locked = {ADVANCED}})
      local advanced = generator.generate("plastic-bar", 100, fake_force{})

      assert.are.same({"2240", "1200"}, {oil_game.taken(basic)["crude-oil"], oil_game.taken(advanced)["crude-oil"]})
    end)

    it("names the most of each, which the lanes of the belt of its item hold", function()
      _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}
      local force = fake_force{}

      assert.are.same({"900", "806.4", "806.4"}, {
        generator.max_rate_message("solid-fuel-from-petroleum-gas", force)[2], generator.max_rate_message("sulfur", force)[2],
        generator.max_rate_message("plastic-bar", force)[2],
      })
    end)

    it("refuses a rate above it, naming it", function()
      _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}

      local result, message = generator.generate("sulfur", 806.5, fake_force{})

      assert.are.same({nil, {"blueprint-generation.error-rate-too-high", "806.4"}}, {result, message})
    end)
  end)

  -- The smallest blueprint of each, from the first column and the first row of the blueprint, as the layout of petroleum gas draws it with the plants
  -- standing east of the pipe the last cracking makes the gas into (R a refinery, H a plant that cracks heavy oil, L one that cracks light oil), with
  -- the entries above and west of it left out.
  describe("the layout", function()
    local MACHINES = {
      ["oil-refinery"] = {size = 5, glyph = "R"}, ["heavy-plant"] = {size = 3, glyph = "H"}, ["light-plant"] = {size = 3, glyph = "L"},
      ["fuel-plant"] = {size = 3, glyph = "S"}, ["sulfur-plant"] = {size = 3, glyph = "U"}, ["plastic-plant"] = {size = 3, glyph = "C"},
    }

    -- The picture of a recipe at the rate of one a minute, which is one machine of each, with a force that has neither lamps nor panels.
    local function drawn(recipe, last_column)
      _G.prototypes = oil_game.the_cracking_game{pumping_speed = 100}
      local result = generator.generate(recipe, 1, fake_force{locked = {"small-lamp", "display-panel", "medium-electric-pole", "splitter"}})
      return picture.draw(oil_game.named(result.entities), MACHINES, 0, 0, last_column, 11)
    end

    it("puts the plants of solid fuel beside the pipe of the gas, as high as the plants that crack, with the pipe going down to the row of the gas", function()
      assert.are.same({
        "=wt...e=============............",
        "=............t.....t........v...",
        "=.....+....===HHH===LLL=SSS}>v..",
        "=..RRRRR====.bHHH=.bLLL=SSS}>v..",
        "===RRRRR.b..+=HHH=+=LLL=SSS+.v..",
        "..bRRRRR==...t...=.t...=+.......",
        "..=RRRRRbt.......=.....=........",
        "..tRRRRR=........=.....=........",
        "...+....tb.......=.....=........",
        ".+.......=========.....=........",
        "........b..............=........",
        "........================........",
      }, drawn("solid-fuel-from-petroleum-gas", 31))
    end)

    it("takes the water of the plants of sulfur from the row the water crosses along, down the column of the pipes of the water beside them", function()
      assert.are.same({
        "=wt...e===================......",
        "=............t.....t.....=....v.",
        "=.....+....===HHH===LLL=.=UUU}>v",
        "=..RRRRR====.bHHH=.bLLL=+.UUU}>v",
        "===RRRRR.b..+=HHH=+=LLL===UUU+.v",
        "..bRRRRR==...t...=.t...=........",
        "..=RRRRRbt.......=.....=........",
        "..tRRRRR=........=.....=........",
        "...+....tb.......=.....=........",
        ".+.......=========.....=........",
        "........b..............=........",
        "........================........",
      }, drawn("sulfur", 31))
    end)

    it("takes the coal of the plants of plastic bar on a belt that comes down beside them, with the pipe of the gas under it", function()
      assert.are.same({
        "=wt...e=============.....v.......",
        "=............t.....t.....v.....v.",
        "=.....+....===HHH===LLL=wveCCC}>v",
        "=..RRRRR====.bHHH=.bLLL=+v}CCC}>v",
        "===RRRRR.b..+=HHH=+=LLL=wveCCC+.v",
        "..bRRRRR==...t...=.t...=.........",
        "..=RRRRRbt.......=.....=.........",
        "..tRRRRR=........=.....=.........",
        "...+....tb.......=.....=.........",
        ".+.......=========.....=.........",
        "........b..............=.........",
        "........================.........",
      }, drawn("plastic-bar", 32))
    end)
  end)
end)
