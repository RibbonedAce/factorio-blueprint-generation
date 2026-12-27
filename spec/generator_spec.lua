-- spec/generator_spec.lua
-- The public functions of the generator (scripts/generator.lua): the most one blueprint can make, and the recipes not yet unlocked.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local messages = require("scripts.messages")
local oil_game = require("spec.support.oil_game")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local fake_force = builders.fake_force
local amount_of = builders.amount_of
local fluid_of = builders.fluid_of

describe("generator", function()
  describe("the most one blueprint can make, shown under the rate field", function()
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

    it("names the most a lane carries when the item is made in one step", function()
      _G.prototypes = fake_prototypes{furnace_speed = 1, recipes = {["iron-plate"] = plate}}

      assert.are.same({"blueprint-generation.max-rate", "450"}, generator.max_rate_message("iron-plate"))
    end)

    it("names the number a refused rate names, for a chain", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }

      local _, refusal = generator.generate("iron-gear-wheel", 1000)

      assert.are.same({"blueprint-generation.max-rate", refusal[2]}, generator.max_rate_message("iron-gear-wheel"))
      assert.are.equal("225", refusal[2])
    end)

    it("follows the belt speed of the game", function()
      _G.prototypes = fake_prototypes{belt_speed = 0.03125, furnace_speed = 1, recipes = {["iron-plate"] = plate}}
      local slow = generator.max_rate_message("iron-plate")
      _G.prototypes = fake_prototypes{belt_speed = 0.0625, furnace_speed = 1, recipes = {["iron-plate"] = plate}}
      local fast = generator.max_rate_message("iron-plate")

      assert.are.same({"blueprint-generation.max-rate", "450"}, slow)
      assert.are.same({"blueprint-generation.max-rate", "900"}, fast)
    end)

    it("gives the message of the refusal when the item cannot be made", function()
      _G.prototypes = fake_prototypes{recipes = {}}

      assert.are.same({"blueprint-generation.error-no-recipe", "recipe-not-listed"}, generator.max_rate_message("recipe-not-listed"))
      assert.are.same({"blueprint-generation.error-no-recipe", "iron-plate"}, generator.max_rate_message("iron-plate"))
    end)

    it("gives the message of the refusal when a machine cannot be built", function()
      _G.prototypes = fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3, height = 4}},
        recipes = {["iron-plate"] = plate, ["iron-gear-wheel"] = gear},
      }

      local _, refusal = generator.generate("iron-gear-wheel", 10)

      assert.are.same(refusal, generator.max_rate_message("iron-gear-wheel"))
    end)
  end)

  describe("a recipe that makes several things", function()
    -- Each product of advanced oil processing has a blueprint of its own (see spec/generator/kinds/cracking_spec.lua).
    local function game()
      return oil_game.the_cracking_game()
    end

    it("is asked for the product the window starts with when no product is named", function()
      _G.prototypes = game()

      local result = generator.generate("advanced-oil-processing", 10)

      assert.are.equal("petroleum-gas: ", result.description:sub(1, 15))
    end)

    it("is asked for the product named", function()
      _G.prototypes = game()

      local result = generator.generate("advanced-oil-processing", 10, nil, "light-oil")

      assert.are.equal("light-oil: ", result.description:sub(1, 11))
    end)

    it("shows the most of the product named under the rate field", function()
      _G.prototypes = game()

      assert.are.same({"blueprint-generation.max-rate", "5294.11"}, generator.max_rate_message("advanced-oil-processing", nil, "heavy-oil"))
    end)

    it("stops for a product the recipe does not make", function()
      _G.prototypes = game()

      assert.has_error(function() generator.generate("advanced-oil-processing", 10, nil, "lubricant") end,
        "generator: the recipe advanced-oil-processing does not make lubricant")
    end)
  end)

  describe("recipes the player has not unlocked", function()
    -- The same stand-in game as for three made ingredients: plates and bricks from furnaces, gears and inserters
    -- from assemblers, "inserter" taking three ingredients. Only the recipe of the product is looked at; the
    -- ingredients, the machines and the buildings are not (the game unlocks them first, or a later feature does).
    local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
    local brick = a_recipe{energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}, category = "smelting"}
    local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
    local inserter = a_recipe{
      energy = 0.5, ingredients = {amount_of(1, "iron-gear-wheel"), amount_of(1, "stone-brick"), amount_of(1, "iron-plate")},
      products = {amount_of(1, "inserter")},
    }

    local function game()
      return fake_prototypes{
        furnace_speed = 1,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {["iron-plate"] = plate, ["stone-brick"] = brick, ["iron-gear-wheel"] = gear, ["inserter"] = inserter},
      }
    end

    local function locked_message(item)
      return {"blueprint-generation.error-locked", {"item-name." .. item}}
    end

    it("builds the blueprint when the recipe of the item is unlocked", function()
      _G.prototypes = game()

      local result = generator.generate("inserter", 36, fake_force{})

      assert.is_not_nil(result)
    end)

    it("refuses the item when its own recipe is locked, naming the item", function()
      _G.prototypes = game()

      local result, message = generator.generate("inserter", 36, fake_force{locked = {"inserter"}})

      assert.is_nil(result)
      assert.are.same(locked_message("inserter"), message)
    end)

    it("does not look at the recipes of the ingredients made on the way, which the game unlocks first", function()
      _G.prototypes = game()

      local result = generator.generate("inserter", 36, fake_force{locked = {"iron-gear-wheel", "stone-brick", "iron-plate"}})

      assert.is_not_nil(result)
    end)

    it("refuses the recipe, naming the machine, when the force has not unlocked the machine it is made in", function()
      _G.prototypes = game()

      local result, message = generator.generate("inserter", 36, fake_force{locked = {"assembling-machine-1"}})

      assert.is_nil(result)
      assert.are.same(messages.machine_locked("assembling-machine-1"), message)
    end)

    it("refuses the recipe when the machine of a step down its tree is not unlocked, naming that machine", function()
      _G.prototypes = game()

      local result, message = generator.generate("inserter", 36, fake_force{locked = {"stone-furnace"}})

      assert.is_nil(result)
      assert.are.same(messages.machine_locked("stone-furnace"), message)
    end)

    it("does not look at the long-handed inserter, even for an item with three ingredients", function()
      _G.prototypes = game()

      local result = generator.generate("inserter", 36, fake_force{locked = {"long-handed-inserter"}})

      assert.is_not_nil(result)
    end)

    it("does not look at the long-handed inserter when the blueprint takes its second belt with them, without the splitter", function()
      _G.prototypes = game()

      local result = generator.generate("inserter", 36, fake_force{locked = {"long-handed-inserter", "splitter"}})

      assert.is_not_nil(result)
    end)

    it("does not look at the belt, the inserter and the pole every blueprint places", function()
      _G.prototypes = game()

      local result = generator.generate("iron-plate", 10, fake_force{locked = {"transport-belt", "inserter", "small-electric-pole"}})

      assert.is_not_nil(result)
    end)

    it("does not hold a recipe against the player that the force does not know at all", function()
      _G.prototypes = game()

      local result = generator.generate("inserter", 36, fake_force{absent = {"inserter"}})

      assert.is_not_nil(result)
    end)

    it("shows the same message under the rate field for a locked item, and the rate for one that is not", function()
      _G.prototypes = game()
      local force = fake_force{locked = {"iron-gear-wheel", "medium-electric-pole"}} -- without the medium pole no step is built wide

      assert.are.same(locked_message("iron-gear-wheel"), generator.max_rate_message("iron-gear-wheel", force))
      assert.are.same({"blueprint-generation.max-rate", "450"}, generator.max_rate_message("iron-plate", force))
    end)

    it("leaves the recipes unchecked when no force is given", function()
      _G.prototypes = game()

      assert.is_not_nil(generator.generate("iron-gear-wheel", 36))
      assert.are.same({"blueprint-generation.max-rate", "225"}, generator.max_rate_message("iron-gear-wheel"))
    end)
  end)
end)
