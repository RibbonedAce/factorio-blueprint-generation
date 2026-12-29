-- spec/generator/recipes/tree_enrichment_spec.lua
-- The recipe that makes more of the item a step's rate is of from the excess of the step's machines (the Kovarex process for uranium-235, named by
-- `recipe_choices.enrichment`): read once the force has unlocked it (scripts/generator/recipes/tree.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local recipe_tree = require("scripts.generator.recipes.tree")
local uranium_game = require("spec.support.uranium_game")

local fake_force = builders.fake_force

local KOVAREX = "kovarex-enrichment-process"

-- The step of uranium processing whose rate is of `item`, as much of it as the reading of the enrichment looks at.
local function step_of(item)
  return {recipe = {name = "uranium-processing"}, item = item, depth = 0}
end

describe("recipe tree", function()
  describe("the enrichment of the excess of a step", function()
    before_each(function()
      _G.prototypes = uranium_game.prototypes{kovarex = true}
    end)

    it("is the Kovarex process, in a centrifuge, when the force has unlocked it and the rate is of the uranium-235", function()
      local step = recipe_tree.read_enrichment(step_of("uranium-235"), fake_force{})

      assert.are.same({KOVAREX, "centrifuge", "uranium-235"}, {step.recipe.name, step.machine, step.item})
    end)

    it("has the speed of its machine, which the pairs take their crafts a minute from", function()
      local step = recipe_tree.read_enrichment(step_of("uranium-235"), fake_force{})

      assert.are.equal(1, step.machine_speed)
    end)

    it("takes no step below it: the pairs make it from the excess of the column, not from anything made by a part", function()
      local step = recipe_tree.read_enrichment(step_of("uranium-235"), fake_force{})

      assert.are.same({}, step.suppliers)
    end)

    it("is nothing, and no message, for the other item of the recipe: the config names none for the uranium-238", function()
      assert.are.same({nil, nil}, {recipe_tree.read_enrichment(step_of("uranium-238"), fake_force{})})
    end)

    it("is nothing, and no message, for a recipe the config names none for", function()
      assert.are.same({nil, nil}, {recipe_tree.read_enrichment({recipe = {name = "iron-plate"}, item = "iron-plate"}, fake_force{})})
    end)

    it("is nothing, and no message, while the force has not unlocked the process", function()
      assert.are.same({nil, nil}, {recipe_tree.read_enrichment(step_of("uranium-235"), fake_force{locked = {KOVAREX}})})
    end)

    it("is nothing, and no message, when the force does not know the process at all", function()
      assert.are.same({nil, nil}, {recipe_tree.read_enrichment(step_of("uranium-235"), fake_force{absent = {KOVAREX}})})
    end)

    it("is nothing, and no message, without a force: nothing is unlocked", function()
      assert.are.same({nil, nil}, {recipe_tree.read_enrichment(step_of("uranium-235"), nil)})
    end)

    it("is nothing, and no message, when the game does not have the recipe, though the force says it is unlocked", function()
      _G.prototypes = uranium_game.prototypes()

      assert.are.same({nil, nil}, {recipe_tree.read_enrichment(step_of("uranium-235"), fake_force{})})
    end)
  end)
end)
