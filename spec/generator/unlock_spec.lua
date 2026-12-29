-- spec/generator/unlock_spec.lua
-- What counts as unlocked for the parts a blueprint is built of (scripts/generator/parts.lua, scripts/generator/game/production.lua), by the unlock policy of
-- `policies.unlock_when_made`: researched by default, and, with the policy, made at least once by the force (crafted or built), on any surface, on the stand-in game.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local messages = require("scripts.messages")
local parts = require("scripts.generator.parts")
local policies = require("scripts.generator.parts.policies")

local a_recipe, a_machine, amount_of, fake_force = builders.a_recipe, builders.a_machine, builders.amount_of, builders.fake_force
local count_named = builders.count_named

local WHEN_MADE = {policies = {unlock = policies.unlock_when_made(true)}}

-- The game: pipes in assembling machines of two tiers, with the belts of two tiers, on two surfaces; and the surfaces the statistics are counted over.
local function game()
  _G.prototypes = builders.fake_prototypes{
    machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}, ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3}},
    fast_belts = true,
    recipes = {["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}},
  }
  _G.game = {surfaces = {nauvis = {}, orbit = {}}}
end

describe("what counts as unlocked", function()
  before_each(game)

  after_each(function()
    _G.game = nil
  end)

  describe("by default", function()
    it("is that the force has researched it, whatever it has made", function()
      local force = fake_force{locked = {"assembling-machine-2"}}

      assert.is_true(parts.can_build(force, "assembling-machine-1"))
      assert.is_false(parts.can_build(force, "assembling-machine-2"))
      assert.is_true(parts.item_unlocked(force, "assembling-machine-1"))
    end)

    it("is not changed by what it has made", function()
      local force = fake_force{locked = {"assembling-machine-2"}, made = {entities = {"assembling-machine-2"}, items = {"assembling-machine-2"}}}

      assert.is_false(parts.can_build(force, "assembling-machine-2"))
    end)
  end)

  describe("when the player asks for what the force has made", function()
    it("is that the force has crafted an item that places the entity, or built the entity", function()
      local force = fake_force{made = {items = {"assembling-machine-1"}, entities = {"assembling-machine-2"}}}

      policies.run(WHEN_MADE.policies, function()
        assert.is_true(parts.can_build(force, "assembling-machine-1"))
        assert.is_true(parts.can_build(force, "assembling-machine-2"))
      end)
    end)

    it("is not that it has researched it, so a part it has never made is not unlocked", function()
      local force = fake_force{made = {items = {"assembling-machine-1"}}}

      policies.run(WHEN_MADE.policies, function()
        assert.is_false(parts.can_build(force, "assembling-machine-2"))
        assert.is_false(parts.item_unlocked(force, "assembling-machine-2"))
        assert.is_true(parts.item_unlocked(force, "assembling-machine-1"))
      end)
    end)

    it("holds a part the force has made though its recipe is locked again, as the statistics say", function()
      local force = fake_force{locked = {"assembling-machine-1"}, made = {items = {"assembling-machine-1"}}}

      policies.run(WHEN_MADE.policies, function()
        assert.is_true(parts.can_build(force, "assembling-machine-1"))
      end)
    end)

    it("counts what was made on any surface", function()
      local made_on_orbit = fake_force{made = {items = {"assembling-machine-1"}}}
      _G.game = {surfaces = {orbit = {}}}

      policies.run(WHEN_MADE.policies, function()
        assert.is_true(parts.can_build(made_on_orbit, "assembling-machine-1"))
      end)
    end)

    it("is no more than the default again after the call", function()
      local force = fake_force{made = {}}

      policies.run(WHEN_MADE.policies, function() assert.is_false(parts.can_build(force, "assembling-machine-1")) end)

      assert.is_true(parts.can_build(force, "assembling-machine-1"))
    end)
  end)

  describe("in a blueprint", function()
    local function pipes(force, options)
      return generator.generate("pipe", 30, force, nil, options)
    end

    it("is built of the machines the force has made, and not the better ones it has only researched", function()
      local force = fake_force{made = {items = {"assembling-machine-1"}}}

      local result = assert(pipes(force, WHEN_MADE))

      assert.is_true(count_named(result.entities, "assembling-machine-1") > 0)
      assert.are.equal(0, count_named(result.entities, "assembling-machine-2"))
    end)

    it("is the same blueprint as the default when the force has made every item the game has", function()
      local everything = {} -- the stand-in game gives each entity the item of its name (see `items_to_place_this` in spec/support/builders.lua)
      for _, set in ipairs({prototypes.item, prototypes.entity}) do
        for name in pairs(set) do
          everything[#everything + 1] = name
        end
      end

      local by_default = assert(pipes(fake_force{}))
      local by_making = assert(pipes(fake_force{made = {items = everything}}, WHEN_MADE))

      assert.are.same(by_default.entities, by_making.entities)
    end)

    it("falls back to the weakest belt when the force has made none, as with nothing researched", function()
      local result = assert(pipes(fake_force{made = {items = {"assembling-machine-1"}}}, WHEN_MADE))

      assert.are.equal(0, count_named(result.entities, "fast-transport-belt"))
      assert.are.equal(0, count_named(result.entities, "assembling-machine-2"))
    end)

    it("refuses the recipe, naming the machine, when the force has made none of the machines it is made in", function()
      local result, message = pipes(fake_force{made = {}}, WHEN_MADE)

      assert.is_nil(result)
      assert.are.same(messages.machine_locked("assembling-machine-1"), message)
    end)
  end)
end)
