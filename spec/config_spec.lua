-- spec/config_spec.lua
-- Facts about the hardcoded choices that other code relies on. The values are
-- written out here on purpose, so changing one in config.lua is a deliberate act.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local config = require("scripts.config")

describe("config", function()
  describe("the recipes that make the fluids that other recipes take", function()
    it("makes petroleum gas by basic oil processing, and by advanced oil processing once that is unlocked", function()
      assert.are.same({["petroleum-gas"] = {"basic-oil-processing", "advanced-oil-processing"}}, config.fluid_makers)
    end)

    it("makes petroleum gas by advanced oil processing with the other two oils cracked into it", function()
      local cracking = config.cracking["advanced-oil-processing"]["petroleum-gas"]

      assert.are.same({crack = {"heavy-oil-cracking", "light-oil-cracking"}}, cracking)
    end)
  end)

  describe("the enrichment of the excess of uranium processing", function()
    it("is the Kovarex process for the uranium-235 and nothing for the uranium-238, which the excess is of", function()
      assert.are.same({["uranium-processing"] = {["uranium-235"] = "kovarex-enrichment-process"}}, config.enrichment)
    end)
  end)

  describe("the recipes of items that several recipes make", function()
    it("makes solid fuel from petroleum gas, both uranium items by uranium processing, and each filled barrel by the recipe of its name", function()
      local expected = {
        ["solid-fuel"] = "solid-fuel-from-petroleum-gas", ["uranium-235"] = "uranium-processing", ["uranium-238"] = "uranium-processing",
      }
      for _, fluid in ipairs({"water", "crude-oil", "petroleum-gas", "sulfuric-acid", "heavy-oil", "light-oil", "lubricant"}) do
        expected[fluid .. "-barrel"] = fluid .. "-barrel"
      end
      assert.are.same(expected, config.item_makers)
    end)

  end)

  describe("the length of the pipes", function()
    it("takes a run of pipes to span 320 tiles at most, as the wiki says", function()
      assert.are.equal(320, config.fluid_pipeline_tiles)
    end)
  end)

  describe("the oils that the recipes which take them are made from", function()
    it("makes both oils with the blueprint of advanced oil processing", function()
      assert.are.same({"advanced-oil-processing", "advanced-oil-processing"}, {config.cracked_fluids["heavy-oil"], config.cracked_fluids["light-oil"]})
    end)
  end)

  describe("the product the window starts with for a recipe that makes several", function()
    it("is petroleum gas for advanced oil processing and coal liquefaction and uranium-235 for uranium processing", function()
      assert.are.same({
        ["advanced-oil-processing"] = "petroleum-gas", ["coal-liquefaction"] = "petroleum-gas", ["uranium-processing"] = "uranium-235",
      }, config.default_products)
    end)
  end)

  describe("the default recipe", function()
    it("chooses the recipe of iron plate by default when the window opens", function()
      local default = config.default_recipe

      assert.are.equal("iron-plate", default)
    end)
  end)
end)
