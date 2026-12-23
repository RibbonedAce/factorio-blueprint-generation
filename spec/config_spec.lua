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

    it("names recipes that a player can ask for", function()
      for _, name in ipairs(config.fluid_makers["petroleum-gas"]) do
        assert.is_true(config.recipes[name], name)
      end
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

    it("has the recipe that empties each of the barrels, which a player can ask for", function()
      for _, fluid in ipairs({"water", "crude-oil", "petroleum-gas", "sulfuric-acid", "heavy-oil", "light-oil", "lubricant"}) do
        assert.is_true(config.recipes["empty-" .. fluid .. "-barrel"], fluid)
      end
    end)

    it("names a recipe that a player can ask for", function()
      for item, recipe in pairs(config.item_makers) do
        assert.is_true(config.recipes[recipe], item)
      end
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

  describe("the recipes a player can ask for", function()
    it("has the recipe of an item that is made from raw items", function()
      assert.is_true(config.recipes["iron-plate"])
    end)

    it("has the recipe of an item that is made through other recipes", function()
      assert.is_true(config.recipes["iron-gear-wheel"])
    end)

    it("has basic oil processing, whose product is a fluid", function()
      assert.is_true(config.recipes["basic-oil-processing"])
    end)

    it("has solid fuel from petroleum gas, which takes a fluid and nothing else", function()
      assert.is_true(config.recipes["solid-fuel-from-petroleum-gas"])
    end)

    it("has sulfur, which takes petroleum gas and water", function()
      assert.is_true(config.recipes["sulfur"])
    end)

    it("has plastic bar, which takes coal and petroleum gas", function()
      assert.is_true(config.recipes["plastic-bar"])
    end)

    it("has the chemical science pack, which takes items made on belts and in plants", function()
      assert.is_true(config.recipes["chemical-science-pack"])
    end)

    it("has processing units and what is made from them", function()
      local names = {
        "processing-unit", "speed-module-2", "efficiency-module-2", "productivity-module-2", "battery-mk2-equipment", "energy-shield-mk2-equipment",
        "personal-laser-defense-equipment", "discharge-defense-equipment",
      }

      for _, name in ipairs(names) do
        assert.is_true(config.recipes[name], name)
      end
    end)

    it("has the other recipes made through parts made in plants or steel", function()
      local names = {
        "piercing-shotgun-shell", "poison-capsule", "slowdown-capsule", "substation", "tank", "low-density-structure", "passive-provider-chest",
        "storage-chest", "roboport", "selector-combinator", "electric-furnace", "distractor-capsule", "cannon-shell", "explosive-cannon-shell",
        "explosive-rocket", "laser-turret", "personal-roboport-equipment",
      }

      for _, name in ipairs(names) do
        assert.is_true(config.recipes[name], name)
      end
    end)

    it("has the robots and the armor made of electric engine units and flying robot frames", function()
      for _, name in ipairs({"logistic-robot", "construction-robot", "exoskeleton-equipment", "power-armor"}) do
        assert.is_true(config.recipes[name], name)
      end
    end)

    it("has rocket fuel, which takes solid fuel and light oil", function()
      assert.is_true(config.recipes["rocket-fuel"])
    end)

    it("has the recipes that take an oil of advanced oil processing: the two crackings and the solid fuel from the light oil and the heavy oil", function()
      for _, name in ipairs({"heavy-oil-cracking", "light-oil-cracking", "solid-fuel-from-light-oil", "solid-fuel-from-heavy-oil"}) do
        assert.is_true(config.recipes[name], name)
      end
    end)

    it("makes both oils for those recipes with the blueprint of advanced oil processing", function()
      assert.are.same({"advanced-oil-processing", "advanced-oil-processing"}, {config.cracked_fluids["heavy-oil"], config.cracked_fluids["light-oil"]})
    end)

    it("has advanced oil processing, which makes three fluids", function()
      assert.is_true(config.recipes["advanced-oil-processing"])
    end)

    it("has coal liquefaction, which takes coal, steam and the heavy oil it makes, and makes the three oils", function()
      assert.is_true(config.recipes["coal-liquefaction"])
    end)

    it("has uranium processing, which makes two items from one raw item", function()
      assert.is_true(config.recipes["uranium-processing"])
    end)

    it("has the uranium fuel cell, which takes both items that uranium processing makes", function()
      assert.is_true(config.recipes["uranium-fuel-cell"])
    end)

    it("has the atomic bomb, nuclear fuel and the reprocessing of spent fuel cells", function()
      for _, name in ipairs({"atomic-bomb", "nuclear-fuel", "nuclear-fuel-reprocessing"}) do
        assert.is_true(config.recipes[name], name)
      end
    end)

    it("has the express belts, assembling machine 3, the beacon, the modules of the third tier and the late buildings", function()
      local names = {
        "express-transport-belt", "express-underground-belt", "express-splitter", "assembling-machine-3", "beacon", "speed-module-3", "efficiency-module-3",
        "productivity-module-3", "rocket-silo", "cargo-landing-pad", "satellite",
      }

      for _, name in ipairs(names) do
        assert.is_true(config.recipes[name], name)
      end
    end)

    for _, recipe in ipairs({"nuclear-reactor", "heat-pipe", "heat-exchanger", "steam-turbine", "centrifuge"}) do
      it("has the " .. recipe .. ", of nuclear power", function()
        assert.is_true(config.recipes[recipe])
      end)
    end

    it("has the utility science pack", function()
      assert.is_true(config.recipes["utility-science-pack"])
    end)

    it("has the rocket part, the last recipe, which the rocket silo makes of processing units, low density structures and rocket fuel", function()
      assert.is_true(config.recipes["rocket-part"])
    end)

    it("has no recipe of the Kovarex process, which takes the items that uranium processing makes", function()
      assert.is_nil(config.recipes["kovarex-enrichment-process"])
    end)
  end)

  describe("the product the window starts with for a recipe that makes several", function()
    it("is petroleum gas for advanced oil processing and coal liquefaction and uranium-235 for uranium processing", function()
      assert.are.same({
        ["advanced-oil-processing"] = "petroleum-gas", ["coal-liquefaction"] = "petroleum-gas", ["uranium-processing"] = "uranium-235",
      }, config.default_products)
    end)

    it("belongs to a recipe that a player can ask for", function()
      for name in pairs(config.default_products) do
        assert.is_true(config.recipes[name], name)
      end
    end)
  end)

  describe("the default recipe", function()
    it("chooses the recipe of iron plate by default when the window opens", function()
      local default = config.default_recipe

      assert.are.equal("iron-plate", default)
    end)

    it("chooses a default that can be generated when the window opens", function()
      local recipe = config.recipes[config.default_recipe]

      assert.is_not_nil(recipe)
    end)
  end)
end)
