-- spec/config_spec.lua
-- Facts about the hardcoded choices that other code relies on. The values are
-- written out here on purpose, so changing one in config.lua is a deliberate act.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local config = require("scripts.config")

describe("config", function()
  describe("the machines", function()
    it("smelts in a stone furnace burning coal, in a steel furnace once it is unlocked, and in an electric furnace once that is", function()
      local choice = config.machines.smelting

      assert.are.same({
        tiers = {"stone-furnace", "steel-furnace", "electric-furnace"}, fuels = {["stone-furnace"] = "coal", ["steel-furnace"] = "coal"},
      }, choice)
    end)

    it("names a fuel for every furnace of the smelting category that burns, and none for the electric furnace", function()
      local choice = config.machines.smelting

      assert.are.same({"coal", "coal", nil}, {choice.fuels["stone-furnace"], choice.fuels["steel-furnace"], choice.fuels["electric-furnace"]})
    end)

    it("crafts in a basic assembling machine, which burns nothing, and in assembling machines 2 and 3 once they are unlocked", function()
      local choice = config.machines.crafting

      assert.are.same({tiers = {"assembling-machine-1", "assembling-machine-2", "assembling-machine-3"}}, choice)
    end)

    it("crafts the advanced category in the same machines", function()
      local choice = config.machines["advanced-crafting"]

      assert.are.same({tiers = {"assembling-machine-1", "assembling-machine-2", "assembling-machine-3"}}, choice)
    end)

    it("crafts with a fluid in the assembling machines that take one, the second and the third", function()
      local choice = config.machines["crafting-with-fluid"]

      assert.are.same({tiers = {"assembling-machine-2", "assembling-machine-3"}}, choice)
    end)
  end)

  describe("the machine of the recipes of chemistry", function()
    it("is the chemical plant, which burns nothing", function()
      assert.are.same({tiers = {"chemical-plant"}}, config.machines.chemistry)
    end)
  end)

  describe("the recipes that make the fluids that other recipes take", function()
    it("makes petroleum gas by basic oil processing, and by advanced oil processing once that is unlocked", function()
      assert.are.same({["petroleum-gas"] = {"basic-oil-processing", "advanced-oil-processing"}}, config.fluid_makers)
    end)

    it("makes petroleum gas by advanced oil processing with the other two oils cracked into it", function()
      local cracking = config.cracking["advanced-oil-processing"]["petroleum-gas"]

      assert.are.same({crack = {"heavy-oil-cracking", "light-oil-cracking"}}, cracking)
    end)
  end)

  describe("the machine of the recipes of centrifuging", function()
    it("is the centrifuge, which burns nothing", function()
      assert.are.same({tiers = {"centrifuge"}}, config.machines.centrifuging)
    end)
  end)

  describe("the machine of the recipes of rocket building", function()
    it("is the rocket silo, which burns nothing", function()
      assert.are.same({tiers = {"rocket-silo"}}, config.machines["rocket-building"])
    end)

    it("is one of the machines that keep what they make, whose rocket parts no inserter takes out", function()
      assert.are.same({["rocket-silo"] = true}, config.keeps_product)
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
    it("takes an underground pipe to span 10 tiles at most, as the wiki says", function()
      assert.are.equal(10, config.pipe_to_ground_reach)
    end)

    it("takes a run of pipes to span 320 tiles at most, as the wiki says", function()
      assert.are.equal(320, config.fluid_pipeline_tiles)
    end)
  end)

  describe("the tiers of the poles and the belts", function()
    it("has the small pole for every blueprint and the medium pole once it is unlocked", function()
      local poles = config.entities.poles

      assert.are.same({"small-electric-pole", "medium-electric-pole"}, poles)
    end)

    it("has the basic belt, splitter and underground belt, and the fast and the express ones as a whole", function()
      local belts = config.entities.belts

      assert.are.same({
        {belt = "transport-belt", splitter = "splitter", underground = "underground-belt"},
        {belt = "fast-transport-belt", splitter = "fast-splitter", underground = "fast-underground-belt"},
        {belt = "express-transport-belt", splitter = "express-splitter", underground = "express-underground-belt"},
      }, belts)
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
