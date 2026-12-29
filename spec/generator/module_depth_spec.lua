-- spec/generator/module_depth_spec.lua
-- The tier of module a row takes by how far it is from the final product (scripts/generator/game/module_tiers.lua): the step of the recipe picked takes the best tier
-- the force has researched, the steps that make what it takes the tier below, and every step below those the first tier. The beacons of a row hold the modules
-- of the row.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local game_data = require("scripts.generator.game.game_data")
local generator = require("scripts.generator")
local module_data = require("scripts.generator.game.module_data")
local module_tiers = require("scripts.generator.game.module_tiers")
local policies = require("scripts.generator.parts.policies")

local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local amount_of = builders.amount_of
local fake_force = builders.fake_force
local entities_named = builders.entities_named

-- The modules of a kind as `part_modules.kinds` lists them, with the tiers given.
local function modules_of_tiers(...)
  local modules = {}
  for index, tier in ipairs({...}) do
    modules[index] = {name = "module-" .. tier, tier = tier}
  end
  return modules
end

local function tiers_of(modules)
  local tiers = {}
  for index, module in ipairs(modules) do
    tiers[index] = module.tier
  end
  return tiers
end

describe("module tiers by the depth of a row", function()
  describe("the highest tier a row takes", function()
    local game = modules_of_tiers(1, 2, 3)

    it("is the best tier for the step of the recipe picked, the one below it for the steps that make its ingredients, and the first for the others", function()
      assert.are.same({3, 2, 1, 1, 1}, {module_tiers.cap(game, 0), module_tiers.cap(game, 1), module_tiers.cap(game, 2), module_tiers.cap(game, 3), module_tiers.cap(game, 9)})
    end)

    it("is the best tier of the game's modules, researched or not, so a game with four tiers gives the best to the final step", function()
      assert.are.same({4, 3, 1}, {module_tiers.cap(modules_of_tiers(1, 2, 3, 4), 0), module_tiers.cap(modules_of_tiers(1, 2, 3, 4), 1), module_tiers.cap(modules_of_tiers(1, 2, 3, 4), 2)})
    end)

    it("is never below the first tier, for a game whose modules have one tier", function()
      assert.are.same({1, 1, 1}, {module_tiers.cap(modules_of_tiers(1), 0), module_tiers.cap(modules_of_tiers(1), 1), module_tiers.cap(modules_of_tiers(1), 2)})
    end)

    it("asks for the depth of the row, which every row of the tree has", function()
      assert.has_error(function() module_tiers.cap(game, nil) end, "generator: a row of the tree has no depth, which decides the tier of its modules")
    end)
  end)

  describe("the modules a row takes of those the force has researched", function()
    local game = modules_of_tiers(1, 2, 3)

    it("are all of them for the final step, which the policy then chooses the best of", function()
      assert.are.same({1, 2, 3}, tiers_of(module_tiers.allowed(game, game, 0)))
    end)

    it("are those up to the tier below the best for the steps that make its ingredients", function()
      assert.are.same({1, 2}, tiers_of(module_tiers.allowed(game, game, 1)))
    end)

    it("are the first tier for every step below those", function()
      assert.are.same({1}, tiers_of(module_tiers.allowed(game, game, 2)))
    end)

    it("are the tiers researched so far when the force has not researched the best: the final step then takes the best it has", function()
      local researched = modules_of_tiers(1, 2)

      assert.are.same({{1, 2}, {1, 2}, {1}}, {tiers_of(module_tiers.allowed(researched, game, 0)), tiers_of(module_tiers.allowed(researched, game, 1)), tiers_of(module_tiers.allowed(researched, game, 2))})
    end)

    it("are none when the force has researched no module of a tier that low", function()
      assert.are.same({}, module_tiers.allowed(modules_of_tiers(2, 3), game, 2))
    end)
  end)

  describe("a blueprint of three steps", function()
    -- pipe takes gear, which takes plate, which takes ore: the pipes are the final product (depth 0), the gears make what it takes (1), the plates are below (2).
    local recipes = {
      ["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "gear")}, products = {amount_of(1, "pipe")}, productivity = true},
      ["gear"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "plate")}, products = {amount_of(1, "gear")}, productivity = true},
      ["plate"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "ore")}, products = {amount_of(1, "plate")}, productivity = true},
    }

    before_each(function()
      _G.prototypes = builders.fake_prototypes{
        module_tiers = 3, machines = {["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, module_slots = 2}}, recipes = recipes,
      }
    end)

    local function module_of(result, recipe)
      for _, machine in ipairs(entities_named(result.entities, "assembling-machine-2")) do
        if machine.recipe == recipe then
          return machine.items[1].id.name
        end
      end
      error("no machine makes " .. recipe)
    end

    local function modules_by_step(force, options)
      local result, message = generator.generate("pipe", 60, force, nil, options)
      assert.is_nil(message)
      return {module_of(result, "pipe"), module_of(result, "gear"), module_of(result, "plate")}
    end

    local function productivity(tier)
      return builders.module_name("productivity", tier)
    end

    -- The options of a call that allows only the tiers in `tiers` (the checkboxes of the window).
    local function allowing(tiers)
      return {policies = {module_tier = policies.module_tiers(tiers)}}
    end

    -- The tiers (the final step, its ingredients, the step below) each set of tiers allowed gives the machines, which the checkboxes of the window decide.
    local ALLOWED = {
      {{1, 2, 3}, {3, 2, 1}}, -- all three: the tier by the depth of the step
      {{1, 3}, {3, 1, 1}}, -- the 2s become 1s
      {{1, 2}, {2, 2, 1}}, -- the 3s become 2s
      {{2, 3}, {3, 2, 2}}, -- the 1s become 2s
      {{1}, {1, 1, 1}}, {{2}, {2, 2, 2}}, {{3}, {3, 3, 3}}, -- one tier: every machine takes it
    }

    it("gives each step the tier of the next allowed tiers when some are not allowed, and the one tier when only one is", function()
      for _, case in ipairs(ALLOWED) do
        local allowed, tiers = case[1], case[2]
        local expected = {productivity(tiers[1]), productivity(tiers[2]), productivity(tiers[3])}

        assert.are.same(expected, modules_by_step(fake_force{}, allowing(allowed)), table.concat(allowed, ","))
      end
    end)

    it("takes the best tier the force has researched for a tier that is allowed and not researched", function()
      local force = fake_force{locked = {productivity(3)}}

      assert.are.same({productivity(2), productivity(2), productivity(2)}, modules_by_step(force, allowing({3})))
    end)

    it("gives no machine any module when no tier is allowed", function()
      local result = generator.generate("pipe", 60, fake_force{}, nil, allowing({}))

      for _, machine in ipairs(entities_named(result.entities, "assembling-machine-2")) do
        assert.are.equal(0, #(machine.items or {}), machine.recipe)
      end
    end)

    it("gives the machines of the pipes tier 3, those of the gears tier 2 and those of the plates tier 1", function()
      assert.are.same({productivity(3), productivity(2), productivity(1)}, modules_by_step(fake_force{}))
    end)

    it("gives the final step the best tier the force has researched when it has not researched tier 3", function()
      local force = fake_force{locked = {productivity(3)}}

      assert.are.same({productivity(2), productivity(2), productivity(1)}, modules_by_step(force))
    end)

    it("gives every step the first tier when that is all the force has researched", function()
      local force = fake_force{locked = {productivity(2), productivity(3)}}

      assert.are.same({productivity(1), productivity(1), productivity(1)}, modules_by_step(force))
    end)
  end)

  describe("the beacons of a row", function()
    local row = {item = "pipe", recipe = {name = "pipe"}, machine = "assembling-machine-2"}

    before_each(function()
      _G.prototypes = builders.fake_prototypes{
        module_tiers = 3, beacon = true, machines = {["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, module_slots = 2}},
        recipes = {["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}},
      }
    end)

    local function beacon_module_at(depth)
      local _, beacon = module_data.for_row(fake_force{}, game_data.row_context(row, nil, depth))
      return beacon.module
    end

    it("hold the speed modules of the tier of their row", function()
      assert.are.same({builders.module_name("speed", 3), builders.module_name("speed", 2), builders.module_name("speed", 1)},
        {beacon_module_at(0), beacon_module_at(1), beacon_module_at(2)})
    end)

    it("hold the tiers the player allows: the 2s become 1s when the second tier is not allowed", function()
      local beacon = policies.run({module_tier = policies.module_tiers({1, 3})}, function()
        return {beacon_module_at(0), beacon_module_at(1), beacon_module_at(2)}
      end)

      assert.are.same({builders.module_name("speed", 3), builders.module_name("speed", 1), builders.module_name("speed", 1)}, beacon)
    end)

    it("are none, and the machines have no modules, when no tier is allowed", function()
      local modules, beacon = policies.run({module_tier = policies.module_tiers({})}, function()
        return module_data.for_row(fake_force{}, game_data.row_context(row, nil, 0))
      end)

      assert.is_nil(modules)
      assert.is_nil(beacon)
    end)
  end)
end)
