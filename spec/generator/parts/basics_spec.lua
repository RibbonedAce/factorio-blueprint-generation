-- spec/generator/parts/basics_spec.lua
-- The weakest part of each kind that every blueprint is built of (scripts/generator/parts/basics.lua), found in the stand-in game without naming them, and which of them a
-- force cannot build yet, researched or, with the unlock policy of `policies.unlock_when_made`, made. The machines are not among them (spec/generator/game/machine_gate_spec.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local basics = require("scripts.generator.parts.basics")
local policies = require("scripts.generator.parts.policies")

local a_recipe, a_machine, amount_of, fake_force = builders.a_recipe, builders.a_machine, builders.amount_of, builders.fake_force

local WHEN_MADE = {policies = {unlock = policies.unlock_when_made(true)}}

-- The names of a list of basic parts, by the kind.
local function names_of(list)
  local names = {}
  for _, part in ipairs(list) do
    names[part.what] = part.name
  end
  return names
end

describe("the basic parts", function()
  before_each(function()
    _G.prototypes = builders.fake_prototypes{
      machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}, ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3}},
      fast_belts = true,
      recipes = {
        ["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}},
        ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"},
      },
    }
    _G.game = {surfaces = {nauvis = {}}}
  end)

  after_each(function()
    _G.game = nil
  end)

  it("are the weakest belt, inserter and pole, none of them named by the code, and no machine", function()
    local found = basics.parts()

    assert.are.same({"belt", "inserter", "pole"}, {found[1].what, found[2].what, found[3].what})
    assert.are.equal(3, #found)
    assert.are.same({belt = "transport-belt", inserter = "inserter", pole = "small-electric-pole"}, names_of(found))
  end)

  describe("that the force cannot build", function()
    it("are none when it can build them all", function()
      assert.are.same({}, basics.missing(fake_force{}))
    end)

    it("are the ones it has not researched, in the order of a blueprint", function()
      local missing = basics.missing(fake_force{locked = {"inserter", "small-electric-pole"}})

      assert.are.same({"inserter", "small-electric-pole"}, {missing[1].name, missing[2].name})
      assert.are.equal(2, #missing)
    end)

    it("are not the machines a force has not unlocked, which a recipe is held to and not the window", function()
      assert.are.same({}, basics.missing(fake_force{locked = {"assembling-machine-1", "assembling-machine-2"}}))
    end)

    it("are the ones it has not made, when the policy asks for what is made, and not those it has researched", function()
      local force = fake_force{made = {items = {"transport-belt"}}}

      local missing = generator.missing_basics(force, WHEN_MADE)

      assert.are.same({"inserter", "small-electric-pole"}, {missing[1].name, missing[2].name})
      assert.are.equal(2, #missing)
    end)

    it("count what it has built as made, as well as what it has crafted", function()
      local force = fake_force{made = {items = {"transport-belt", "inserter"}, entities = {"small-electric-pole"}}}

      assert.are.same({}, generator.missing_basics(force, WHEN_MADE))
    end)

    it("are none for the default again after a call that asked for what is made", function()
      local force = fake_force{made = {}}

      assert.are.equal(3, #generator.missing_basics(force, WHEN_MADE))
      assert.are.same({}, generator.missing_basics(force))
    end)
  end)
end)
