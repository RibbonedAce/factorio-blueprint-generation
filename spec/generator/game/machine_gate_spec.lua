-- spec/generator/game/machine_gate_spec.lua
-- Which machines a recipe is made in, and whether a force can build them (scripts/generator/game/machine_gate.lua): the recipe's own and those of every step of its
-- tree, and the recipes the picker of the window offers to a force (`generator.recipes_on_offer`), on the stand-in game.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local machine_gate = require("scripts.generator.game.machine_gate")
local policies = require("scripts.generator.parts.policies")

local a_recipe, a_machine, amount_of, fake_force = builders.a_recipe, builders.a_machine, builders.amount_of, builders.fake_force

local WHEN_MADE = {policies = {unlock = policies.unlock_when_made(true)}}

-- The set of the values of a list.
local function set_of(list)
  local set = {}
  for _, value in ipairs(list) do
    set[value] = true
  end
  return set
end

describe("the machines of a recipe", function()
  before_each(function()
    _G.prototypes = builders.fake_prototypes{
      furnace_speed = 1,
      machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}, ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3}},
      recipes = {
        ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"},
        ["iron-gear-wheel"] = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}},
        ["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}},
      },
    }
    _G.game = {surfaces = {nauvis = {}}}
  end)

  after_each(function()
    _G.game = nil
  end)

  describe("that the force cannot build", function()
    it("are none when it can build them all", function()
      assert.is_nil(machine_gate.locked_machine("iron-gear-wheel", fake_force{}))
    end)

    it("are the machine of the recipe's own category, the weakest of them when the force can build none of its machines", function()
      assert.are.equal("assembling-machine-1", machine_gate.locked_machine("pipe", fake_force{locked = {"assembling-machine-1", "assembling-machine-2"}}))
    end)

    it("are none while the force can build any one machine of the category, however weak, since the blueprint is built of that one", function()
      assert.is_nil(machine_gate.locked_machine("pipe", fake_force{locked = {"assembling-machine-1"}}))
      assert.is_nil(machine_gate.locked_machine("pipe", fake_force{locked = {"assembling-machine-2"}}))
    end)

    it("are the machine of a step down the tree of the recipe, which makes what the recipe takes", function()
      assert.are.equal("stone-furnace", machine_gate.locked_machine("iron-gear-wheel", fake_force{locked = {"stone-furnace"}}))
    end)

    it("are none for a recipe the game does not have", function()
      assert.is_nil(machine_gate.locked_machine("no-such-recipe", fake_force{locked = {"assembling-machine-1", "stone-furnace"}}))
    end)

    it("are by the unlock policy in effect: with the policy of what is made, the machines the force has made none of", function()
      local force = fake_force{made = {items = {"stone-furnace"}}}

      assert.is_nil(machine_gate.locked_machine("iron-plate", force)) -- the researched machines count, under the default
      policies.run(WHEN_MADE.policies, function()
        assert.is_nil(machine_gate.locked_machine("iron-plate", force))
        assert.are.equal("assembling-machine-1", machine_gate.locked_machine("pipe", force))
      end)
    end)
  end)

  describe("on offer in the picker of the window", function()
    it("are the recipes of what the force can build the machines of, and not those it cannot", function()
      local force = fake_force{locked = {"assembling-machine-1", "assembling-machine-2"}}

      local on_offer = set_of(generator.recipes_on_offer(force))

      assert.is_true(on_offer["iron-plate"])
      assert.is_nil(on_offer["iron-gear-wheel"])
      assert.is_nil(on_offer["pipe"])
    end)

    it("are all of them once the force can build their machines", function()
      local on_offer = set_of(generator.recipes_on_offer(fake_force{}))

      assert.is_true(on_offer["iron-plate"] and on_offer["iron-gear-wheel"] and on_offer["pipe"])
    end)

    it("are those of what the force has made the machines of, with the policy of what is made", function()
      local force = fake_force{made = {items = {"stone-furnace"}}}

      local on_offer = set_of(generator.recipes_on_offer(force, WHEN_MADE))

      assert.is_true(on_offer["iron-plate"])
      assert.is_nil(on_offer["pipe"])
    end)

    it("leave out of the filters of the picker what only those recipes make", function()
      local force = fake_force{locked = {"assembling-machine-1", "assembling-machine-2"}}

      local filters = generator.picker_filters(force)

      assert.are.same({"iron-plate"}, filters[1].elem_filters[1].name)
    end)
  end)
end)
