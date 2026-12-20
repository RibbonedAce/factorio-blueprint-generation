-- spec/generator/kinds/cracking_spec.lua
-- The petroleum gas of advanced oil processing, with its heavy oil and light oil cracked into it (scripts/generator/kinds/cracking.lua),
-- in the stand-in game of spec/support/oil_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local oil_game = require("spec.support.oil_game")
local validator = require("spec.support.blueprint_validator")

local a_machine, a_recipe, fluid_of = builders.a_machine, builders.a_recipe, builders.fluid_of
local count_named, entities_named, fake_force = builders.count_named, builders.entities_named, builders.fake_force

local ADVANCED = "advanced-oil-processing"
local CHESTS = {"wooden-chest", "iron-chest", "steel-chest", "storage-chest"}

-- What a machine of three slots asks for, full of one module.
local PRODUCTIVE = {"productivity-module", "productivity-module", "productivity-module"}
local FAST = {"speed-module", "speed-module", "speed-module"}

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

-- The recipes of the stand-in game with advanced oil processing, with `changes` merged in.
local function recipes_with(changes)
  return builders.merged(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES), changes)
end

-- Machines of the base game's shapes with three module slots.
local function machines_with_slots()
  return {
    ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = oil_game.REFINERY_BOXES, module_slots = 3},
    ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = oil_game.PLANT_BOXES, module_slots = 3},
  }
end

local function game(changes)
  _G.prototypes = oil_game.the_cracking_game(changes)
end

describe("generator", function()
  describe("the heavy oil of advanced oil processing, with the rest turned into solid fuel", function()
    local function built(rate, changes, force)
      game(changes)
      local result = generator.generate(ADVANCED, rate, force, "heavy-oil")
      assert.is_not_nil(result)
      return result
    end

    local function counts(result)
      local found = {}
      for _, entity in ipairs(result.entities) do
        if entity.recipe then
          found[entity.recipe] = (found[entity.recipe] or 0) + 1
        end
      end
      return found
    end

    it("builds the refineries, the plants that crack light oil and the plants of solid fuel that the rate needs", function()
      local result = built(3000)

      assert.are.same({[ADVANCED] = 10, ["light-oil-cracking"] = 6, ["solid-fuel-from-petroleum-gas"] = 9}, counts(result))
    end)

    it("says what it makes of heavy oil and of solid fuel and what it takes a minute", function()
      local result = built(300)

      assert.are.same({"blueprint-generation.generated-with-leftover", "300", {"fluid-name.heavy-oil"}, "51", {"item-name.solid-fuel"}, {"",
        {"blueprint-generation.raw-amount", "1140", {"fluid-name.water"}}, ", ",
        {"blueprint-generation.raw-amount", "1200", {"fluid-name.crude-oil"}}}}, result.message)
    end)

    it("describes the blueprint with the machines of each column", function()
      local result = built(300)

      assert.are.equal("heavy-oil: 300 per minute from 1 x oil-refinery, 1 x chemical-plant, 1 x chemical-plant", result.description)
    end)

    it("puts the solid fuel into chests, as many unloaders as the fuel takes", function()
      local result = built(3000, nil, fake_force{}) -- 510 solid fuel a minute, and a fast inserter takes 144

      assert.are.equal(4, count_named(result.entities, "storage-chest"))
    end)

    it("takes the unloader that moves the most of those the force has", function()
      local result = built(3000, {bulk_inserter = true, bulk_inserter_rotation_speed = 0.1}, fake_force{})

      assert.are.equal(2, count_named(result.entities, "storage-chest")) -- a bulk inserter of this speed takes 360
    end)

    for _, case in ipairs({
      {chest = "storage-chest", locked = {}}, {chest = "steel-chest", locked = {"storage-chest"}},
      {chest = "iron-chest", locked = {"storage-chest", "steel-chest"}}, {chest = "wooden-chest", locked = {"storage-chest", "steel-chest", "iron-chest"}},
    }) do
      it("fills the " .. case.chest .. " when it is the best chest the force has researched", function()
        local result = built(3000, nil, fake_force{locked = case.locked})

        local found = {}
        for _, chest in ipairs(CHESTS) do
          found[chest] = count_named(result.entities, chest)
        end
        local expected = {["wooden-chest"] = 0, ["iron-chest"] = 0, ["steel-chest"] = 0, ["storage-chest"] = 0}
        expected[case.chest] = 4
        assert.are.same(expected, found)
      end)
    end

    for _, case in ipairs({
      {what = "the force has researched no chest", force = fake_force{locked = CHESTS}},
      {what = "nothing is known to be researched", force = nil},
    }) do
      it("ends the belt of solid fuel open when " .. case.what, function()
        local result = built(3000, nil, case.force)

        for _, chest in ipairs(CHESTS) do
          assert.are.equal(0, count_named(result.entities, chest))
        end
      end)
    end

    for _, rate in ipairs({100, 3000, 5000}) do
      it("builds a blueprint that passes the validator, with the rate " .. rate, function()
        local result = built(rate)

        assert.are.same({}, validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog()))
      end)

      it("builds a blueprint with chests and the medium pole that passes the validator, with the rate " .. rate, function()
        local result = built(rate, nil, fake_force{})

        assert.are.same({}, validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog()))
      end)
    end

    it("names the most it makes, which is what the two lanes of the belt of solid fuel carry", function()
      game()

      -- 900 solid fuel a minute, 4.25 for each 25 heavy oil
      assert.are.same({"blueprint-generation.max-rate", "5294.11"}, generator.max_rate_message(ADVANCED, nil, "heavy-oil"))
    end)

    it("carries twice as much on a fast belt", function()
      game{fast_belts = true}

      assert.are.same({"blueprint-generation.max-rate", "10588.23"}, generator.max_rate_message(ADVANCED, fake_force{}, "heavy-oil"))
    end)

    describe("modules", function()
      local function modules_game()
        return {module_tiers = 1, machines = machines_with_slots()}
      end

      it("keeps productivity modules out of the cracking and the solid fuel of the runoff, which take speed modules", function()
        local result = built(5000, modules_game(), fake_force{})

        assert.are.same({[ADVANCED] = PRODUCTIVE, ["light-oil-cracking"] = FAST, ["solid-fuel-from-petroleum-gas"] = FAST},
          requests_by_recipe(result))
      end)

      it("gives the machines of the runoff no modules when the force has productivity modules only", function()
        local result = built(5000, modules_game(), fake_force{locked = {"speed-module", "efficiency-module"}})

        assert.are.same({[ADVANCED] = PRODUCTIVE, ["light-oil-cracking"] = {}, ["solid-fuel-from-petroleum-gas"] = {}},
          requests_by_recipe(result))
      end)

      it("makes no less heavy oil at the most with modules than without them", function()
        game(modules_game())
        local plain = tonumber(generator.max_rate_message(ADVANCED, nil, "heavy-oil")[2])

        local moduled = tonumber(generator.max_rate_message(ADVANCED, fake_force{}, "heavy-oil")[2])

        assert.is_true(moduled >= plain)
      end)
    end)

    describe("when it cannot be built", function()
      local heavy = {"fluid-name.heavy-oil"}

      local function refusal(changes)
        game(changes)
        local result, message = generator.generate(ADVANCED, 100, nil, "heavy-oil")
        assert.is_nil(result)
        return message
      end

      it("says something is missing when the game lacks the recipe of the solid fuel", function()
        local recipes = recipes_with()
        recipes["solid-fuel-from-petroleum-gas"] = nil

        assert.are.same({"blueprint-generation.error-missing-prototype"}, refusal{recipes = recipes})
      end)

      it("refuses a recipe of solid fuel that takes another fluid than the cracked oil", function()
        local other = a_recipe{energy = 1, ingredients = {fluid_of(20, "water")}, products = {builders.amount_of(1, "solid-fuel")}, category = "chemistry"}

        assert.are.same({"blueprint-generation.error-cracking-shapes", heavy}, refusal{recipes = recipes_with({["solid-fuel-from-petroleum-gas"] = other})})
      end)

      it("refuses a pole whose wire cannot join the poles beside the plants of solid fuel", function()
        assert.are.same({"blueprint-generation.error-fluid-row-poles", heavy}, refusal{small_pole_wire_distance = 5.5})
      end)
    end)
  end)

  describe("the light oil of advanced oil processing, with the heavy oil cracked into it and the gas turned into solid fuel", function()
    local function built(rate, changes, force)
      game(changes)
      local result = generator.generate(ADVANCED, rate, force, "light-oil")
      assert.is_not_nil(result)
      return result
    end

    it("builds the refineries, the plants that crack heavy oil and the plants of solid fuel that the rate needs", function()
      local result = built(7650)

      local found = {}
      for _, entity in ipairs(result.entities) do
        if entity.recipe then
          found[entity.recipe] = (found[entity.recipe] or 0) + 1
        end
      end
      assert.are.same({[ADVANCED] = 10, ["heavy-oil-cracking"] = 3, ["solid-fuel-from-petroleum-gas"] = 6}, found)
    end)

    it("says what it makes of light oil and of solid fuel and what it takes a minute", function()
      local result = built(7650)

      assert.are.same({"blueprint-generation.generated-with-leftover", "7650", {"fluid-name.light-oil"}, "330", {"item-name.solid-fuel"}, {"",
        {"blueprint-generation.raw-amount", "8250", {"fluid-name.water"}}, ", ",
        {"blueprint-generation.raw-amount", "12000", {"fluid-name.crude-oil"}}}}, result.message)
    end)

    for _, rate in ipairs({100, 7650, 20000}) do
      it("builds a blueprint that passes the validator, with the rate " .. rate, function()
        local result = built(rate)

        assert.are.same({}, validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog()))
      end)

      it("builds a blueprint with chests and the medium pole that passes the validator, with the rate " .. rate, function()
        local result = built(rate, nil, fake_force{})

        assert.are.same({}, validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog()))
      end)
    end

    it("names the most it makes, which is what the two lanes of the belt of solid fuel carry", function()
      game()

      -- 900 solid fuel a minute, 2.75 for each 63.75 light oil
      assert.are.same({"blueprint-generation.max-rate", "20863.63"}, generator.max_rate_message(ADVANCED, nil, "light-oil"))
    end)

    it("keeps productivity modules in the cracking of heavy oil, which makes light oil, and out of the plants of solid fuel", function()
      local result = built(10000, {module_tiers = 1, machines = machines_with_slots()}, fake_force{})

      assert.are.same({[ADVANCED] = PRODUCTIVE, ["heavy-oil-cracking"] = PRODUCTIVE, ["solid-fuel-from-petroleum-gas"] = FAST},
        requests_by_recipe(result))
    end)

    it("refuses a cracking of heavy oil that makes another fluid", function()
      local other = a_recipe{
        energy = 2, ingredients = {fluid_of(30, "water"), fluid_of(40, "heavy-oil")}, products = {fluid_of(30, "petroleum-gas")}, category = "chemistry",
      }
      game{recipes = recipes_with({["heavy-oil-cracking"] = other})}

      local result, message = generator.generate(ADVANCED, 100, nil, "light-oil")

      assert.are.same({nil, {"blueprint-generation.error-cracking-shapes", {"fluid-name.light-oil"}}}, {result, message})
    end)
  end)

  describe("lubricant, made of the heavy oil of advanced oil processing", function()
    local function built(rate, changes, force)
      game(changes)
      local result = generator.generate("lubricant", rate, force)
      assert.is_not_nil(result)
      return result
    end

    it("builds the blueprint of heavy oil with the plants of lubricant as many as the rate takes", function()
      local result = built(3000)

      local found = {}
      for _, entity in ipairs(result.entities) do
        if entity.recipe then
          found[entity.recipe] = (found[entity.recipe] or 0) + 1
        end
      end
      assert.are.same({[ADVANCED] = 10, ["light-oil-cracking"] = 6, ["lubricant"] = 5, ["solid-fuel-from-petroleum-gas"] = 9}, found)
    end)

    it("says what it makes of lubricant and of solid fuel and what it takes a minute", function()
      local result = built(300)

      assert.are.same({"blueprint-generation.generated-with-leftover", "300", {"fluid-name.lubricant"}, "51", {"item-name.solid-fuel"}, {"",
        {"blueprint-generation.raw-amount", "1140", {"fluid-name.water"}}, ", ",
        {"blueprint-generation.raw-amount", "1200", {"fluid-name.crude-oil"}}}}, result.message)
    end)

    it("describes the blueprint with the machines of each column, the plants of lubricant before those of the solid fuel", function()
      local result = built(1000)

      assert.are.equal("lubricant: 1000 per minute from 4 x oil-refinery, 2 x chemical-plant, 2 x chemical-plant, 3 x chemical-plant",
        result.description)
    end)

    for _, rate in ipairs({100, 3000, 5000}) do
      it("builds a blueprint that passes the validator, with the rate " .. rate, function()
        local result = built(rate)

        assert.are.same({}, validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog()))
      end)

      it("builds a blueprint with chests and the medium pole that passes the validator, with the rate " .. rate, function()
        local result = built(rate, nil, fake_force{})

        assert.are.same({}, validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog()))
      end)
    end

    it("names the most it makes, which the two lanes of the belt of solid fuel hold", function()
      game()

      assert.are.same({"blueprint-generation.max-rate", "5294.11"}, generator.max_rate_message("lubricant"))
    end)

    it("keeps productivity modules in its plants and out of the runoff, which takes speed modules", function()
      local result = built(5000, {module_tiers = 1, machines = machines_with_slots()}, fake_force{})

      assert.are.same({
        [ADVANCED] = PRODUCTIVE, ["light-oil-cracking"] = FAST, ["lubricant"] = PRODUCTIVE, ["solid-fuel-from-petroleum-gas"] = FAST,
      }, requests_by_recipe(result))
    end)

    it("makes more lubricant at the most with modules than without them", function()
      game{module_tiers = 1, machines = machines_with_slots()}
      local plain = tonumber(generator.max_rate_message("lubricant")[2])

      local moduled = tonumber(generator.max_rate_message("lubricant", fake_force{})[2])

      assert.is_true(moduled > plain)
    end)

    it("refuses lubricant until the force has researched it", function()
      game()

      local result, message = generator.generate("lubricant", 100, fake_force{locked = {"lubricant"}})

      assert.are.same({nil, {"blueprint-generation.error-locked", {"fluid-name.lubricant"}}}, {result, message})
    end)

    describe("when it cannot be built", function()
      local lubricant = {"fluid-name.lubricant"}

      local function refusal(changes)
        game(changes)
        local result, message = generator.generate("lubricant", 100)
        assert.is_nil(result)
        return message
      end

      it("says something is missing when the game lacks advanced oil processing", function()
        local recipes = recipes_with()
        recipes[ADVANCED] = nil

        assert.are.same({"blueprint-generation.error-missing-prototype"}, refusal{recipes = recipes})
      end)

      it("says something is missing when advanced oil processing makes no heavy oil", function()
        local without = a_recipe{
          energy = 5, ingredients = {fluid_of(50, "water"), fluid_of(100, "crude-oil")},
          products = {fluid_of(45, "light-oil"), fluid_of(55, "petroleum-gas")}, category = "oil-processing",
        }

        assert.are.same({"blueprint-generation.error-missing-prototype"}, refusal{recipes = recipes_with({[ADVANCED] = without})})
      end)

      it("refuses a recipe of lubricant that makes a second thing", function()
        local two = a_recipe{
          energy = 1, ingredients = {fluid_of(10, "heavy-oil")}, products = {fluid_of(10, "lubricant"), fluid_of(1, "water")}, category = "chemistry",
        }

        assert.are.same({"blueprint-generation.error-cracking-shapes", lubricant}, refusal{recipes = recipes_with({["lubricant"] = two})})
      end)
    end)
  end)

  describe("a barrel of an oil, filled beside the oil blueprint that makes it", function()
    local function built(recipe, rate, force)
      game()
      return generator.generate(recipe, rate, force or fake_force{})
    end

    for _, case in ipairs({
      {recipe = "heavy-oil-barrel", most = "105.88"}, {recipe = "light-oil-barrel", most = "180"}, {recipe = "lubricant-barrel", most = "105.88"},
    }) do
      for _, rate in ipairs({1, 30, tonumber(case.most)}) do
        it("builds a " .. case.recipe .. " blueprint that passes the validator, with the rate " .. rate, function()
          local result = built(case.recipe, rate)

          assert.is_not_nil(result)
          assert.are.same({}, validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog()))
        end)
      end

      it("names the most " .. case.recipe .. " it makes", function()
        game()

        assert.are.same({"blueprint-generation.max-rate", case.most}, generator.max_rate_message(case.recipe, fake_force{}))
      end)

      it("takes water and crude oil for a " .. case.recipe .. ", which come in by a pump each, and none of the oil", function()
        local result = built(case.recipe, 30)

        local amounts = oil_game.taken(result)
        assert.is_true(amounts.water ~= nil and amounts["crude-oil"] ~= nil)
        assert.are.equal(2, count_named(result.entities, "pump"))
      end)

      it("refuses a " .. case.recipe .. " while the force has researched no chest", function()
        local result, message = built(case.recipe, 30, fake_force{locked = CHESTS})

        assert.is_nil(result)
        assert.are.equal("blueprint-generation.error-made-fluid-chest", message[1])
      end)
    end

    it("holds the machines of the oil blueprint and those that fill the barrels", function()
      local result = built("lubricant-barrel", 30)

      local found = {}
      for _, entity in ipairs(result.entities) do
        if entity.recipe then
          found[entity.recipe] = true
        end
      end
      assert.is_true(found[ADVANCED] and found["lubricant"] and found["solid-fuel-from-petroleum-gas"] and found["lubricant-barrel"])
    end)
  end)

  describe("rocket fuel, from solid fuel that plants make and light oil from the light oil blueprint beside its assemblers", function()
    local function built(rate)
      game()
      local result = generator.generate("rocket-fuel", rate, fake_force{})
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

    for _, rate in ipairs({1, 20, 45}) do
      it("builds a blueprint that passes the validator, each part with petroleum gas of its own, with the rate " .. rate, function()
        local result = built(rate)

        assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
      end)
    end

    it("builds a blueprint with no belts brought in for a force without splitters", function()
      game()

      local result = generator.generate("rocket-fuel", 20, fake_force{locked = {"splitter", "underground-belt"}})

      assert.is_not_nil(result)
      assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
    end)

    it("builds the assemblers with the assembling machine 3 once the force has unlocked it, with a blueprint that passes the validator", function()
      game{machines = oil_game.machines_with_assembler_3()}

      local result = generator.generate("rocket-fuel", 20, fake_force{})

      assert.is_not_nil(result)
      assert.are.same({true, 0}, {count_named(result.entities, "assembling-machine-3") > 0, count_named(result.entities, "assembling-machine-2")})
      assert.are.same({}, validator.validate(oil_game.named_by_system(result.entities), oil_game.systems_catalog()))
    end)

    it("names the most it makes, which is what one lane of the belt of solid fuel carries", function()
      game()

      -- 450 solid fuel a minute on a lane, 10 for each rocket fuel
      assert.are.same({"blueprint-generation.max-rate", "45"}, generator.max_rate_message("rocket-fuel", fake_force{}))
    end)

    it("makes its solid fuel from petroleum gas, though other recipes make solid fuel too", function()
      assert.are.same({
        [ADVANCED] = true, ["heavy-oil-cracking"] = true, ["light-oil-cracking"] = true, ["solid-fuel-from-petroleum-gas"] = true,
        ["rocket-fuel"] = true,
      }, recipes_in(built(20)))
    end)

    it("takes water and crude oil, which come in by a pump each, and neither solid fuel nor light oil", function()
      local result = built(20)

      assert.are.equal("blueprint-generation.generated", result.message[1]) -- no belt comes in
      local amounts = oil_game.taken(result)
      assert.is_true(amounts.water ~= nil and amounts["crude-oil"] ~= nil)
      assert.is_true(amounts["solid-fuel"] == nil and amounts["light-oil"] == nil)
      assert.are.equal(2, count_named(result.entities, "pump"))
    end)

    it("puts what the light oil leaves over into chests", function()
      assert.is_true(count_named(built(20).entities, "storage-chest") > 0)
    end)

    it("refuses rocket fuel when the game lacks solid fuel from petroleum gas, though other recipes make solid fuel", function()
      local recipes = recipes_with()
      recipes["solid-fuel-from-petroleum-gas"] = nil
      game{recipes = recipes}

      local result, message = generator.generate("rocket-fuel", 20, fake_force{})

      assert.are.same({nil, "blueprint-generation.error-no-recipe"}, {result, message and message[1]})
    end)
  end)

  describe("the petroleum gas of advanced oil processing, with its other oils cracked into it", function()
    local function built(rate, changes, force)
      game(changes)
      local result = generator.generate(ADVANCED, rate, force)
      assert.is_not_nil(result)
      return result
    end

    local function recipes_of(result, name)
      local found = {}
      for _, entity in ipairs(entities_named(result.entities, name)) do
        found[#found + 1] = entity.recipe
      end
      return found
    end

    it("builds the refineries and the plants of each cracking that the rate needs, with their recipes", function()
      local result = built(2340)

      assert.are.same({
        {ADVANCED, ADVANCED},
        {"heavy-oil-cracking", "light-oil-cracking", "light-oil-cracking"},
      }, {recipes_of(result, "oil-refinery"), recipes_of(result, "chemical-plant")})
    end)

    it("says what it makes and what it takes a minute", function()
      local result = built(2340)

      assert.are.same({"blueprint-generation.generated", "2340", {"fluid-name.petroleum-gas"}, {"",
        {"blueprint-generation.raw-amount", "3180", {"fluid-name.water"}}, ", ",
        {"blueprint-generation.raw-amount", "2400", {"fluid-name.crude-oil"}}}}, result.message)
    end)

    it("describes the blueprint with its refineries and the plants of each cracking", function()
      local result = built(2340)

      assert.are.equal("petroleum-gas: 2340 per minute from 2 x oil-refinery, 1 x chemical-plant, 2 x chemical-plant", result.description)
    end)

    it("brings the water and the crude oil in by a pipe with a pump above the layout, each with a panel of its fluid", function()
      local result = built(2340, nil, fake_force{})

      local pumps, top = entities_named(result.entities, "pump"), math.huge
      for _, refinery in ipairs(entities_named(result.entities, "oil-refinery")) do
        top = math.min(top, refinery.position.y)
      end
      assert.are.same({"crude-oil", "water"}, oil_game.panels_of(result.entities))
      assert.are.equal(2, #pumps)
      assert.is_true(pumps[1].position.y < top and pumps[2].position.y < top)
    end)

    for _, rate in ipairs({100, 5000, 20000}) do
      it("builds a blueprint that passes the validator, with the rate " .. rate, function()
        local result = built(rate)

        assert.are.same({}, validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog()))
      end)
    end

    it("builds with the medium electric pole once the force has researched it, and passes the validator", function()
      local result = built(5000, nil, fake_force{})

      assert.is_true(count_named(result.entities, "medium-electric-pole") > 0)
      assert.are.same({}, validator.validate(oil_game.named(result.entities), oil_game.cracking_catalog()))
    end)

    it("puts no pole between the medium pole above the first refinery and the one beside the first refineries", function()
      local result = built(2340, nil, fake_force{}) -- two refineries: a pole beside them, one above them, two beside the plants and two for the pumps

      assert.are.equal(6, count_named(result.entities, "medium-electric-pole"))
    end)

    it("names the most it makes, which is what the one pump of water allows", function()
      game()

      assert.are.same({"blueprint-generation.max-rate", "52650"}, generator.max_rate_message(ADVANCED)) -- 45 refineries
    end)

    it("names the most the refineries make that stand in the length a run of pipes may have, with a pump that moves more", function()
      game{pumping_speed = 1000}

      assert.are.same({"blueprint-generation.max-rate", "72540"}, generator.max_rate_message(ADVANCED)) -- 62 refineries
    end)

    it("refuses a rate above what the pump of water allows", function()
      game()

      local result, message = generator.generate(ADVANCED, 52651)

      assert.are.same({nil, {"blueprint-generation.error-rate-over-pump", "52650"}}, {result, message})
    end)

    describe("modules", function()
      local function modules_game()
        return {module_tiers = 1, machines = machines_with_slots()}
      end

      it("fills the machines of every column with productivity modules once the force has researched them", function()
        local result = built(2000, modules_game(), fake_force{})

        local productive = {"productivity-module", "productivity-module", "productivity-module"}
        assert.are.same({[ADVANCED] = productive, ["heavy-oil-cracking"] = productive, ["light-oil-cracking"] = productive}, requests_by_recipe(result))
      end)

      it("takes less crude oil for each unit of gas with productivity modules", function()
        local function crude_a_unit(result)
          return tonumber(oil_game.taken(result)["crude-oil"]) / tonumber(result.message[2])
        end
        local plain = crude_a_unit(built(2000, modules_game()))

        assert.is_true(crude_a_unit(built(2000, modules_game(), fake_force{})) < plain)
      end)

      it("gives the lone machine of a column the fewest speed modules its share takes, and efficiency modules in the other slots", function()
        local result = built(1500, modules_game(), fake_force{locked = {"productivity-module"}})

        local speed, thrift = "speed-module", "efficiency-module"
        assert.are.same({
          [ADVANCED] = {speed, speed, thrift}, ["heavy-oil-cracking"] = {thrift, thrift, thrift}, ["light-oil-cracking"] = {speed, thrift, thrift},
        }, requests_by_recipe(result))
      end)
    end)

    describe("when it cannot be built", function()
      -- The message that refuses the blueprint.
      local function refusal(changes)
        game(changes)
        local result, message = generator.generate(ADVANCED, 100)
        assert.is_nil(result)
        return message
      end

      local gas = {"fluid-name.petroleum-gas"}

      it("says something is missing when the game lacks the recipe of a cracking", function()
        local recipes = recipes_with()
        recipes["heavy-oil-cracking"] = nil

        assert.are.same({"blueprint-generation.error-missing-prototype"}, refusal{recipes = recipes})
      end)

      it("refuses a refinery whose connections are not where the layout draws its pipes", function()
        local swapped = {oil_game.REFINERY_BOXES[2], oil_game.REFINERY_BOXES[1], oil_game.REFINERY_BOXES[3], oil_game.REFINERY_BOXES[4],
          oil_game.REFINERY_BOXES[5]}
        local machines = machines_with_slots()
        machines["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = swapped}

        assert.are.same({"blueprint-generation.error-cracking-shapes", gas}, refusal{machines = machines})
      end)

      it("refuses a cracking whose recipe puts its fluids in other boxes of the plant", function()
        local function boxed(amount, name, box)
          return {name = name, amount = amount, type = "fluid", fluidbox_index = box}
        end
        local swapped = a_recipe{
          energy = 2, ingredients = {boxed(30, "water", 2), boxed(40, "heavy-oil", 1)}, products = {fluid_of(30, "light-oil")}, category = "chemistry",
        }

        assert.are.same({"blueprint-generation.error-cracking-shapes", gas}, refusal{recipes = recipes_with({["heavy-oil-cracking"] = swapped})})
      end)

      it("refuses a source whose recipe gives its fluids out of other boxes", function()
        local function boxed(amount, name, box)
          return {name = name, amount = amount, type = "fluid", fluidbox_index = box}
        end
        local reordered = a_recipe{
          energy = 5, ingredients = {fluid_of(50, "water"), fluid_of(100, "crude-oil")},
          products = {boxed(25, "heavy-oil", 3), boxed(45, "light-oil", 2), boxed(55, "petroleum-gas", 1)}, category = "oil-processing",
        }

        assert.are.same({"blueprint-generation.error-cracking-shapes", gas}, refusal{recipes = recipes_with({[ADVANCED] = reordered})})
      end)

      for _, case in ipairs({
        {what = "takes an item besides its fluids", ingredients = {fluid_of(50, "water"), fluid_of(100, "crude-oil"), builders.amount_of(1, "coal")}},
        {what = "takes one fluid only", ingredients = {fluid_of(100, "crude-oil")}},
      }) do
        it("refuses a source that " .. case.what, function()
          local source = a_recipe{
            energy = 5, ingredients = case.ingredients, products = oil_game.CRACKING_RECIPES[ADVANCED].products, category = "oil-processing",
          }

          assert.are.same({"blueprint-generation.error-cracking-shapes", gas}, refusal{recipes = recipes_with({[ADVANCED] = source})})
        end)
      end

      it("refuses a cracking that makes a second fluid", function()
        local two = a_recipe{
          energy = 2, ingredients = {fluid_of(30, "water"), fluid_of(40, "heavy-oil")}, products = {fluid_of(30, "light-oil"), fluid_of(1, "water")},
          category = "chemistry",
        }

        assert.are.same({"blueprint-generation.error-cracking-shapes", gas}, refusal{recipes = recipes_with({["heavy-oil-cracking"] = two})})
      end)

      it("refuses a pole that cannot reach a machine from beyond its pipes", function()
        assert.are.same({"blueprint-generation.error-fluid-row-poles", gas}, refusal{small_pole_supply_distance = 1.5})
      end)

      it("says something is missing without the underground pipe", function()
        assert.are.same({"blueprint-generation.error-missing-prototype"}, refusal{missing_entities = {"pipe-to-ground"}})
      end)
    end)
  end)
end)
