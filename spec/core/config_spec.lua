-- spec/core/config_spec.lua
-- Facts about the hardcoded choices that other code relies on. The values are
-- written out here on purpose, so changing one in config.lua is a deliberate act.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local config = require("scripts.core.config")

describe("config", function()
  describe("the length of the pipes", function()
    it("takes a run of pipes to span 320 tiles at most, as the wiki says", function()
      assert.are.equal(320, config.fluid_pipeline_tiles)
    end)
  end)

  describe("the default recipe", function()
    it("chooses the recipe of iron plate by default when the window opens", function()
      local default = config.default_recipe

      assert.are.equal("iron-plate", default)
    end)
  end)

  describe("what it holds", function()
    it("holds no recipe of the special cases, which the generator derives from the recipes of the game", function()
      local names = {}
      for name in pairs(config) do
        names[#names + 1] = name
      end
      table.sort(names)

      assert.are.same({"default_recipe", "fluid_pipeline_tiles"}, names)
    end)
  end)
end)
