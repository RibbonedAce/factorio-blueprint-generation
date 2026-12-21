-- spec/generator/kinds/belts_rocket_part_spec.lua
-- The rocket part, the last recipe: built in the rocket silo, 9 x 9 tiles, which keeps what it makes (see `config.keeps_product`), from the
-- processing units, low density structures and rocket fuel that the blueprints above it make. The stand-ins of the game are those of
-- spec/support/oil_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local grid = require("scripts.grid")
local oil_game = require("spec.support.oil_game")
local recipes = require("scripts.recipes")
local validator = require("spec.support.blueprint_validator")

local count_named, entities_named, fake_force = builders.count_named, builders.entities_named, builders.fake_force

-- The blueprint of a rocket part at a rate, in the stand-in game with the changes given.
local function built(rate, changes)
  _G.prototypes = oil_game.the_rocket_game(changes)
  local result, message = generator.generate("rocket-part", rate, fake_force{})
  assert.is_not_nil(result, "the rocket part at " .. rate .. " is refused: " .. tostring(message and message[1]))
  return result
end

-- The catalog of the validator, with the beacon for every system of the oils.
local function catalog()
  local entries = oil_game.systems_catalog()
  entries.beacon = {kind = "machine", width = 3, height = 3, needs_power = true}
  for system = 1, 8 do
    entries["beacon@" .. system] = entries.beacon
  end
  return entries
end

-- What the validator finds wrong with the blueprint: powered, wired, piped and fed.
local function problems_of(result)
  return validator.validate(oil_game.acid_apart(oil_game.named_by_system(result.entities), catalog()))
end

describe("the rocket part", function()
  describe("in a game with no modules", function()
    -- A silo at crafting speed 1 crafts every 3 seconds: 20 rocket parts a minute. A lane of circuits, 20 for each processing unit, and a lane of
    -- copper plates, 20 for each low density structure, make 22.5 of them a minute at the most.
    for _, case in ipairs({{rate = 1, silos = 1}, {rate = 20, silos = 1}, {rate = 21, silos = 2}, {rate = 22.5, silos = 2}}) do
      it("builds " .. case.silos .. " silo(s) for " .. case.rate .. " a minute, a blueprint that passes the validator", function()
        local result = built(case.rate)

        assert.are.equal(case.silos, count_named(result.entities, "rocket-silo"))
        assert.are.same({}, problems_of(result))
      end)
    end

    it("says the most it makes, what a lane of circuits and a lane of copper plates feed: 20 for each processing unit and low density structure", function()
      _G.prototypes = oil_game.the_rocket_game()

      assert.are.same({"blueprint-generation.max-rate", "22.5"}, generator.max_rate_message("rocket-part", fake_force{}))
    end)

    it("refuses a rate above that", function()
      _G.prototypes = oil_game.the_rocket_game()

      local result = generator.generate("rocket-part", 23, fake_force{})

      assert.is_nil(result)
    end)

    it("leaves the recipe of the silo to the game, which fixes it", function()
      local result = built(21)

      for _, silo in ipairs(entities_named(result.entities, "rocket-silo")) do
        assert.is_nil(silo.recipe)
      end
    end)

    it("has no inserter, belt or pole east of the silos, which hand nothing out", function()
      local result = built(21)

      local east = -math.huge
      for _, silo in ipairs(entities_named(result.entities, "rocket-silo")) do
        east = math.max(east, grid.top_left_tile(silo.position, 9, 9).x + 8)
      end
      for _, entity in ipairs(result.entities) do
        if entity.name == "inserter" or entity.name == "long-handed-inserter" or entity.name == "transport-belt" then
          assert.is_true(grid.top_left_tile(entity.position).x <= east, entity.name .. " at " .. entity.position.x .. "," .. entity.position.y)
        end
      end
    end)

    -- The three ingredients ride two woven belts: a plain inserter for each belt, none long-handed. The design with a long-handed inserter, for a
    -- column that cannot weave, is checked at the level of the rows (spec/layout/rows_silo_spec.lua): the generator builds no rocket part for a force
    -- that cannot weave, since the processing unit takes a fluid and three ingredients, which need the weave (`stage_checks.fluid_buildings_problem`).
    it("gives each silo two plain inserters on its west side, one for each woven belt, and none long-handed", function()
      local result = built(21)

      for _, silo in ipairs(entities_named(result.entities, "rocket-silo")) do
        local tile = grid.top_left_tile(silo.position, 9, 9)
        local found = {}
        for _, entity in ipairs(result.entities) do
          local at = grid.top_left_tile(entity.position)
          if at.x == tile.x - 1 and at.y >= tile.y and at.y < tile.y + 9 and (entity.name == "inserter" or entity.name == "long-handed-inserter") then
            found[entity.name] = (found[entity.name] or 0) + 1
          end
        end
        assert.are.same({inserter = 2}, found)
      end
    end)
  end)

  describe("in a game with the modules of the third tier", function()
    local function slot(stack)
      return {inventory = defines.inventory.crafter_modules, stack = stack}
    end

    -- Four productivity modules take 60 % of the speed and give 40 % more parts: a silo makes 8 crafts a minute, 11.2 rocket parts.
    for _, case in ipairs({{rate = 1, silos = 1}, {rate = 11, silos = 1}, {rate = 12, silos = 2}, {rate = 31.5, silos = 3}}) do
      it("builds " .. case.silos .. " silo(s) for " .. case.rate .. " a minute, a blueprint that passes the validator", function()
        local result = built(case.rate, {module_tiers = 3})

        assert.are.equal(case.silos, count_named(result.entities, "rocket-silo"))
        assert.are.same({}, problems_of(result))
      end)
    end

    it("fills every slot of every silo with a productivity module", function()
      local result = built(12, {module_tiers = 3})

      for _, silo in ipairs(entities_named(result.entities, "rocket-silo")) do
        assert.are.same({{id = {name = "productivity-module-3"}, items = {in_inventory = {slot(0), slot(1), slot(2), slot(3)}}}}, silo.items)
      end
    end)

    it("says the most it makes, 40 % more than without modules: a craft of a silo makes 1.4 parts from the same 22.5 units and structures", function()
      _G.prototypes = oil_game.the_rocket_game{module_tiers = 3}

      assert.are.same({"blueprint-generation.max-rate", "31.5"}, generator.max_rate_message("rocket-part", fake_force{}))
    end)
  end)

  describe("for a player who has not researched the rocket silo", function()
    local function offered(force)
      for _, name in ipairs(recipes.unlocked(force)) do
        if name == "rocket-part" then
          return true
        end
      end
      return false
    end

    it("is not offered by the window, and is offered once the force has unlocked it", function()
      _G.prototypes = oil_game.the_rocket_game()

      assert.are.same({false, true}, {offered(fake_force{locked = {"rocket-part"}}), offered(fake_force{})})
    end)

    it("is refused, naming the item", function()
      _G.prototypes = oil_game.the_rocket_game()

      local result, message = generator.generate("rocket-part", 11, fake_force{locked = {"rocket-part"}})

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-locked", {"item-name.rocket-part"}}, message)
    end)
  end)

  describe("in a game whose silo makes another recipe than the rocket part", function()
    -- A game the mod does not know (another mod could change the silo): the step would be built in a machine that cannot make its recipe.
    it("stops with a message, not a blueprint with a silo that makes something else", function()
      _G.prototypes = oil_game.the_rocket_game()
      _G.prototypes.entity["rocket-silo"].fixed_recipe = {name = "satellite-part"}

      assert.has_error(function() generator.generate("rocket-part", 11, fake_force{}) end, "generator: the machine rocket-silo makes only satellite-part, not rocket-part")
    end)
  end)

  describe("in a game with a recipe that takes the rocket part", function()
    -- A game the mod does not know (another mod could add one): the silo keeps its parts, so the step that takes them would never be fed.
    it("stops with a message, not a blueprint whose next step has nothing to take", function()
      local recipes = builders.merged(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES), oil_game.ROCKET_RECIPES)
      recipes["rocket-silo"] = builders.a_recipe{energy = 30, ingredients = {builders.amount_of(1, "rocket-part")}, products = {builders.amount_of(1, "rocket-silo")}}
      _G.prototypes = oil_game.the_rocket_game{recipes = recipes}

      assert.has_error(function() generator.generate("rocket-silo", 1, fake_force{}) end,
        "generator: the machine rocket-silo keeps what it makes, so rocket-part cannot go to the step for rocket-silo")
    end)
  end)

  describe("in a game with fast belts, the modules of the third tier and the beacon", function()
    -- A lane of a fast belt carries twice what the basic one's does: 45 processing units and low density structures a minute, which a silo that makes
    -- 40 % more parts turns into 63 parts.
    local game = {module_tiers = 3, beacon = true, fast_belts = true}

    it("takes fewer silos with a beacon between the two silos of each pair, once more than three are needed without", function()
      local with, without = built(60, game), built(60, {module_tiers = 3, fast_belts = true})

      assert.is_true(count_named(without.entities, "rocket-silo") > 3)
      assert.is_true(count_named(with.entities, "rocket-silo") < count_named(without.entities, "rocket-silo"))
      assert.is_true(count_named(with.entities, "beacon") >= 1)
      assert.are.same({}, problems_of(with))
    end)

    it("builds no beacon for the three silos or fewer", function()
      local result = built(30, game)

      assert.are.equal(0, count_named(result.entities, "beacon"))
    end)
  end)
end)
