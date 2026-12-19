-- spec/generator/kinds/liquefaction_spec.lua
-- Coal liquefaction: its refineries take coal, steam and the heavy oil they make, and boilers make the steam (scripts/generator/kinds/cracking.lua,
-- with the boilers of scripts/generator/steam_data.lua and the layout of scripts/liquefaction.lua), in the stand-in game of spec/support/oil_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local grid = require("scripts.grid")
local oil_game = require("spec.support.oil_game")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")

local a_machine, a_recipe, amount_of, fluid_of = builders.a_machine, builders.a_recipe, builders.amount_of, builders.fluid_of
local count_named, fake_force = builders.count_named, builders.fake_force

local LIQUEFACTION = "coal-liquefaction"

-- What a machine of three slots asks for, full of one module.
local PRODUCTIVE = {"productivity-module", "productivity-module", "productivity-module"}
local FAST = {"speed-module", "speed-module", "speed-module"}

local function game(changes)
  _G.prototypes = oil_game.the_cracking_game(changes)
end

-- The recipes of the stand-in game with `changes` merged in.
local function recipes_with(changes)
  return builders.merged(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES), changes)
end

-- The recipe of coal liquefaction as the game has it, with the products and the ingredients that `changes` says instead.
local function liquefaction_recipe(changes)
  local fields = builders.merged({
    energy = 5, ingredients = {amount_of(10, "coal"), fluid_of(25, "heavy-oil"), fluid_of(50, "steam")},
    products = {fluid_of(90, "heavy-oil"), fluid_of(20, "light-oil"), fluid_of(10, "petroleum-gas")}, category = "oil-processing",
  }, changes)
  return a_recipe(fields)
end

-- Machines of the base game's shapes with three module slots, and the boiler.
local function machines_with_slots()
  return {
    ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = oil_game.REFINERY_BOXES, module_slots = 3},
    ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = oil_game.PLANT_BOXES, module_slots = 3},
    boiler = oil_game.BOILER,
  }
end

-- How many machines of each recipe a blueprint has, and how many of each other entity.
local function counts(result)
  local found = {}
  for _, entity in ipairs(result.entities) do
    local key = entity.recipe or entity.name
    found[key] = (found[key] or 0) + 1
  end
  return found
end

-- What each machine set to a recipe asks for, by the recipe: the names of the modules, one for each slot.
local function requests_by_recipe(result)
  local found = {}
  for _, entity in ipairs(result.entities) do
    if entity.recipe then
      local names = {}
      for _, request in ipairs(entity.items or {}) do
        for _ in ipairs(request.items.in_inventory) do
          names[#names + 1] = request.id.name
        end
      end
      found[entity.recipe] = names
    end
  end
  return found
end

-- What the belt tracer finds wrong with the coal of a blueprint: the belt that comes in at the top left (the westmost belt that runs east) brings
-- it, on both lanes, to the belt that the inserters of every refinery and boiler take it from.
local function coal_problems(result)
  local start
  for _, entity in ipairs(result.entities) do
    if entity.name == "transport-belt" and entity.direction == defines.direction.east then
      local tile = grid.top_left_tile(entity.position, 1, 1)
      if not start or tile.x < start.x then
        start = tile
      end
    end
  end
  return tracer.problems(result.entities, {
    machines = {["oil-refinery"] = {size = 5, eats = {"coal"}}, boiler = {width = 3, height = 2, eats = {"coal"}}},
    raw = {["oil-refinery"] = true, boiler = true}, raw_lanes = {["oil-refinery"] = {"coal"}, boiler = {"coal"}}, product = "solid-fuel",
    supplies = {{x = start.x, y = start.y, item = "coal"}},
  })
end

local function validator_problems(result)
  return validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog())
end

describe("generator", function()
  describe("the petroleum gas of coal liquefaction, with the oils it makes cracked into it", function()
    local function built(rate, changes, force)
      game(changes)
      local result = generator.generate(LIQUEFACTION, rate, force or fake_force{}, "petroleum-gas")
      assert.is_not_nil(result)
      return result
    end

    it("builds the boilers, the refineries and the plants that the rate needs", function()
      local result = built(2000)

      local found = counts(result)
      assert.are.same({boiler = 1, [LIQUEFACTION] = 3, ["heavy-oil-cracking"] = 2, ["light-oil-cracking"] = 3},
        {boiler = found.boiler, [LIQUEFACTION] = found[LIQUEFACTION], ["heavy-oil-cracking"] = found["heavy-oil-cracking"], ["light-oil-cracking"] = found["light-oil-cracking"]})
    end)

    it("takes the heavy oil it makes back, so it takes only coal, for the refineries and the boilers, and water", function()
      local result = built(2000)

      -- 36 crafts a minute: 10 coal each and 0.375 for the 50 steam (a boiler burns 27 a minute for 3600), and 50 steam, 48.75 and 68.75 of water
      assert.are.same({"", {"blueprint-generation.generated", "2010", {"fluid-name.petroleum-gas"}, {"",
        {"blueprint-generation.raw-amount", "373.5", {"item-name.coal"}}, ", ",
        {"blueprint-generation.raw-amount", "6030", {"fluid-name.water"}}}}, "\n",
        {"blueprint-generation.oil-seed", {"fluid-name.heavy-oil"}, "75"}}, result.message)
    end)

    it("says how much heavy oil starts the refineries: what one craft of each takes", function()
      assert.are.same({"blueprint-generation.oil-seed", {"fluid-name.heavy-oil"}, "25"}, built(100).message[4])
    end)

    it("describes the blueprint with the boilers before the machines of the oil", function()
      local result = built(2000)

      assert.are.equal("petroleum-gas: 2010 per minute from 1 x boiler, 3 x oil-refinery, 2 x chemical-plant, 3 x chemical-plant", result.description)
    end)

    it("has as many boilers as the steam takes, one for 3600 units a minute", function()
      local result = built(4500) -- 84 crafts of 50 steam, 4200 a minute

      assert.are.same({2, 7}, {counts(result).boiler, counts(result)[LIQUEFACTION]})
    end)

    describe("the inserters that put the coal into the refineries", function()
      it("are the best the force has: a fast inserter at each refinery", function()
        local result = built(2000)

        assert.are.same({3, 1, 0}, {count_named(result.entities, "fast-inserter"), count_named(result.entities, "inserter"), count_named(result.entities, "bulk-inserter")})
      end)

      it("are bulk inserters when those move the most", function()
        local result = built(2000, {bulk_inserter = true, bulk_inserter_rotation_speed = 0.1})

        assert.are.same({3, 1, 0}, {count_named(result.entities, "bulk-inserter"), count_named(result.entities, "inserter"), count_named(result.entities, "fast-inserter")})
      end)

      it("are plain ones before the force has more, which feed fewer crafts a minute, so the refineries are more", function()
        local result = built(2000, nil, fake_force{locked = {"fast-inserter"}})

        -- 46.15 coal a minute, 4.6 crafts; the plain inserters of the boilers are one more
        assert.are.same({8, 9}, {counts(result)[LIQUEFACTION], count_named(result.entities, "inserter")})
      end)
    end)

    for _, rate in ipairs({1, 100, 2000, 4500, 4800}) do
      it("builds a blueprint that passes the validator, with the rate " .. rate, function()
        assert.are.same({}, validator_problems(built(rate)))
      end)

      it("builds a blueprint whose coal reaches every inserter, with the rate " .. rate, function()
        assert.are.same({}, coal_problems(built(rate)))
      end)
    end

    it("has a display panel beside each of the three entries: the water, the coal and the heavy oil that starts it", function()
      local result = built(2000)

      assert.are.same({"coal", "heavy-oil", "water"}, oil_game.panels_of(result.entities))
    end)

    it("names the most it makes, which the two lanes of the belt of coal carry: 900 a minute, 10.375 for each 55.83 of gas", function()
      game()

      assert.are.same({"blueprint-generation.max-rate", "4843.37"}, generator.max_rate_message(LIQUEFACTION, fake_force{}, "petroleum-gas"))
    end)

    it("carries three times as much on an express belt", function()
      game{express_belts = true}

      assert.are.same({"blueprint-generation.max-rate", "14530.12"}, generator.max_rate_message(LIQUEFACTION, fake_force{}, "petroleum-gas"))
    end)

    it("builds the petroleum gas when no product is picked", function()
      game()

      local result = generator.generate(LIQUEFACTION, 100, fake_force{})

      assert.are.same({"blueprint-generation.generated", "670", {"fluid-name.petroleum-gas"}}, {result.message[2][1], result.message[2][2], result.message[2][3]})
    end)

    describe("modules", function()
      it("keeps productivity modules in the refineries, which make more of what they take back and of the rest", function()
        local result = built(5000, {module_tiers = 1, machines = machines_with_slots()})

        assert.are.same(PRODUCTIVE, requests_by_recipe(result)[LIQUEFACTION])
      end)

      it("makes no less at the most with modules than without them", function()
        game{module_tiers = 1, machines = machines_with_slots()}
        local plain = tonumber(generator.max_rate_message(LIQUEFACTION, fake_force{locked = {"speed-module", "efficiency-module", "productivity-module"}}, "petroleum-gas")[2])

        local moduled = tonumber(generator.max_rate_message(LIQUEFACTION, fake_force{}, "petroleum-gas")[2])

        assert.is_true(moduled >= plain)
      end)
    end)
  end)

  describe("the light oil of coal liquefaction, with the heavy oil cracked into it and the gas turned into solid fuel", function()
    local function built(rate, changes)
      game(changes)
      local result = generator.generate(LIQUEFACTION, rate, fake_force{}, "light-oil")
      assert.is_not_nil(result)
      return result
    end

    it("builds a refinery, a plant that cracks heavy oil and a plant of solid fuel, with a chest", function()
      local found = counts(built(300))

      assert.are.same({boiler = 1, [LIQUEFACTION] = 1, ["heavy-oil-cracking"] = 1, ["solid-fuel-from-petroleum-gas"] = 1, ["storage-chest"] = 1},
        {boiler = found.boiler, [LIQUEFACTION] = found[LIQUEFACTION], ["heavy-oil-cracking"] = found["heavy-oil-cracking"],
          ["solid-fuel-from-petroleum-gas"] = found["solid-fuel-from-petroleum-gas"], ["storage-chest"] = found["storage-chest"]})
    end)

    it("says what it makes of light oil and of solid fuel and what it takes a minute, and what starts the refineries", function()
      local result = built(300)

      assert.are.same({"", {"blueprint-generation.generated-with-leftover", "825", {"fluid-name.light-oil"}, "6", {"item-name.solid-fuel"}, {"",
        {"blueprint-generation.raw-amount", "124.5", {"item-name.coal"}}, ", ",
        {"blueprint-generation.raw-amount", "1185", {"fluid-name.water"}}}}, "\n",
        {"blueprint-generation.oil-seed", {"fluid-name.heavy-oil"}, "25"}}, result.message)
    end)

    for _, rate in ipairs({1, 300, 5000, 5900}) do
      it("builds a blueprint that passes the validator and whose coal reaches every inserter, with the rate " .. rate, function()
        local result = built(rate)

        assert.are.same({{}, {}}, {validator_problems(result), coal_problems(result)})
      end)
    end

    it("names the most it makes", function()
      game()

      assert.are.same({"blueprint-generation.max-rate", "5963.85"}, generator.max_rate_message(LIQUEFACTION, fake_force{}, "light-oil"))
    end)
  end)

  describe("the heavy oil of coal liquefaction, with the light oil cracked into gas and the gas turned into solid fuel", function()
    local function built(rate, changes)
      game(changes)
      local result = generator.generate(LIQUEFACTION, rate, fake_force{}, "heavy-oil")
      assert.is_not_nil(result)
      return result
    end

    it("makes the heavy oil it makes beyond what it takes: 65 for each craft", function()
      local result = built(300)

      assert.are.same({"blueprint-generation.generated-with-leftover", "780", {"fluid-name.heavy-oil"}, "14", {"item-name.solid-fuel"}, {"",
        {"blueprint-generation.raw-amount", "124.5", {"item-name.coal"}}, ", ",
        {"blueprint-generation.raw-amount", "840", {"fluid-name.water"}}}}, result.message[2])
    end)

    for _, rate in ipairs({1, 300, 5000, 5600}) do
      it("builds a blueprint that passes the validator and whose coal reaches every inserter, with the rate " .. rate, function()
        local result = built(rate)

        assert.are.same({{}, {}}, {validator_problems(result), coal_problems(result)})
      end)
    end

    it("keeps productivity modules in the refineries and speed modules in what only carries off the runoff", function()
      local result = built(5000, {module_tiers = 1, machines = machines_with_slots()})

      assert.are.same({[LIQUEFACTION] = PRODUCTIVE, ["light-oil-cracking"] = FAST, ["solid-fuel-from-petroleum-gas"] = FAST}, requests_by_recipe(result))
    end)
  end)

  describe("when it cannot be built", function()
    local gas = {"fluid-name.petroleum-gas"}

    -- The message of the refusal at the rate 100 with the force given (any force when none is, `false` for no force at all).
    local function refusal(changes, force)
      game(changes)
      if force == nil then
        force = fake_force{}
      end
      local result, message = generator.generate(LIQUEFACTION, 100, force or nil, "petroleum-gas")
      assert.is_nil(result)
      return message
    end

    it("says something is missing when the game lacks the boiler", function()
      assert.are.same({"blueprint-generation.error-missing-prototype"}, refusal{missing_entities = {"boiler"}})
    end)

    it("refuses it until the force has researched it", function()
      assert.are.same({"blueprint-generation.error-locked", gas}, refusal(nil, fake_force{locked = {LIQUEFACTION}}))
    end)

    it("asks for the splitter when the force has not researched it, which divides the belt of coal", function()
      assert.are.same({"blueprint-generation.error-liquefaction-belts", gas}, refusal(nil, fake_force{locked = {"splitter"}}))
    end)

    it("asks for the underground belt when the force has not researched it, which takes the belt under the pipes of steam", function()
      assert.are.same({"blueprint-generation.error-liquefaction-belts", gas}, refusal(nil, fake_force{locked = {"underground-belt"}}))
    end)

    it("refuses an underground belt that spans less than a refinery is tall", function()
      assert.are.same({"blueprint-generation.error-liquefaction-belts", gas}, refusal{underground_distance = 3})
    end)

    it("asks for them when nothing is known to be researched", function()
      assert.are.same({"blueprint-generation.error-liquefaction-belts", gas}, refusal(nil, false))
    end)

    it("refuses a pole that does not power two tiles, which the machines are beyond the pipes by", function()
      assert.are.same({"blueprint-generation.error-fluid-row-poles", gas}, refusal{medium_pole_supply_distance = 1.5})
    end)

    it("refuses a boiler that burns something else than the fuel of the config", function()
      local boiler = a_machine{
        type = "boiler", crafting_speed = false, size = 3, height = 2, burns = {"nuclear"}, energy_usage = 30000, target_temperature = 165,
        pipe_boxes = oil_game.BOILER_BOXES,
      }
      local machines = builders.merged(machines_with_slots(), {boiler = boiler})

      assert.are.same({"blueprint-generation.error-fuel-mismatch", {"entity-name.boiler"}}, refusal{machines = machines})
    end)

    it("refuses a boiler whose steam comes out elsewhere", function()
      local boiler = a_machine{
        type = "boiler", crafting_speed = false, size = 3, height = 2, burns = {"chemical"}, energy_usage = 30000, target_temperature = 165,
        pipe_boxes = {oil_game.BOILER_BOXES[1], {production_type = "output", filter = "steam", position = {x = 0, y = 0.5}, direction = defines.direction.south}},
      }
      local machines = builders.merged(machines_with_slots(), {boiler = boiler})

      assert.are.same({"blueprint-generation.error-cracking-shapes", gas}, refusal{machines = machines})
    end)

    it("refuses a recipe that makes no more heavy oil than it takes, which then would not go round", function()
      local recipe = liquefaction_recipe{products = {fluid_of(20, "heavy-oil"), fluid_of(20, "light-oil"), fluid_of(10, "petroleum-gas")}}

      assert.are.same({"blueprint-generation.error-cracking-shapes", gas}, refusal{recipes = recipes_with({[LIQUEFACTION] = recipe})})
    end)

    it("refuses a recipe that takes the steam in the first box and the heavy oil in the second", function()
      local recipe = liquefaction_recipe{ingredients = {
        amount_of(10, "coal"), {name = "heavy-oil", amount = 25, type = "fluid", fluidbox_index = 2}, {name = "steam", amount = 50, type = "fluid", fluidbox_index = 1},
      }}

      assert.are.same({"blueprint-generation.error-cracking-shapes", gas}, refusal{recipes = recipes_with({[LIQUEFACTION] = recipe})})
    end)

    it("refuses a recipe that takes another item than the fuel of the boilers", function()
      local recipe = liquefaction_recipe{ingredients = {amount_of(10, "wood"), fluid_of(25, "heavy-oil"), fluid_of(50, "steam")}}

      assert.are.same({"blueprint-generation.error-cracking-shapes", gas}, refusal{recipes = recipes_with({[LIQUEFACTION] = recipe})})
    end)
  end)
end)
