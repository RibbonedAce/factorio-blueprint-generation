-- spec/recipes_spec.lua
-- Which recipes the window offers: the ones of the config the force has unlocked, and the filters of the picker (see
-- scripts/recipes.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local config = require("scripts.config")
local recipes = require("scripts.recipes")

local fake_prototypes, a_recipe, fake_force = builders.fake_prototypes, builders.a_recipe, builders.fake_force
local amount_of, fluid_of, chance_of = builders.amount_of, builders.fluid_of, builders.chance_of

describe("recipes", function()
  local plate = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}
  local brick = a_recipe{energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}, category = "smelting"}
  local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
  local inserter = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "inserter")}}

  local function game()
    return fake_prototypes{recipes = {["iron-plate"] = plate, ["stone-brick"] = brick, ["iron-gear-wheel"] = gear, ["inserter"] = inserter}}
  end

  describe("the recipes on offer", function()
    local function contains(list, name)
      for _, entry in ipairs(list) do
        if entry == name then
          return true
        end
      end
      return false
    end

    it("lists the recipes that are unlocked", function()
      _G.prototypes = game()

      local offered = recipes.unlocked(fake_force{})

      assert.is_true(contains(offered, "inserter"))
      assert.is_true(contains(offered, "iron-gear-wheel"))
      assert.is_true(contains(offered, "iron-plate"))
    end)

    it("leaves out the recipe that is locked, and not the recipes of what is made from it", function()
      _G.prototypes = game()

      local offered = recipes.unlocked(fake_force{locked = {"iron-gear-wheel"}})

      assert.is_false(contains(offered, "iron-gear-wheel"))
      assert.is_true(contains(offered, "inserter")) -- its gears are not looked at
      assert.is_true(contains(offered, "iron-plate"))
      assert.is_true(contains(offered, "stone-brick"))
    end)

    it("keeps a recipe that cannot be made for another reason, so choosing it says why", function()
      local odd = a_recipe{energy = 1, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "odd-thing")}, category = "no-machine-makes-this"}
      _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = plate, ["odd-thing"] = odd}}

      local offered = recipes.unlocked(fake_force{})

      assert.is_true(contains(offered, "odd-thing"))
    end)

    it("lists no recipe the game does not have, and none that is hidden", function()
      local hidden = a_recipe{energy = 1, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "iron-ore")}}
      hidden.hidden = true
      _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = plate, ["iron-ore-recycling"] = hidden}}

      local offered = recipes.unlocked(fake_force{})

      assert.are.same({"iron-plate"}, offered)
    end)

    it("lists the names in order", function()
      _G.prototypes = game()

      local offered = recipes.unlocked(fake_force{})

      local sorted = {table.unpack(offered)}
      table.sort(sorted)
      assert.are.same(sorted, offered)
    end)

    it("counts the recipes of the force it is given", function()
      _G.prototypes = game()

      local with_everything = recipes.unlocked(fake_force{})
      local without_inserter = recipes.unlocked(fake_force{locked = {"inserter"}})

      assert.are.equal(#with_everything - 1, #without_inserter)
      assert.is_false(contains(without_inserter, "inserter"))
      assert.is_true(contains(without_inserter, "iron-plate"))
    end)
  end)

  describe("the products a player picks one of", function()
    local advanced = a_recipe{
      energy = 5, ingredients = {fluid_of(50, "water"), fluid_of(100, "crude-oil")},
      products = {fluid_of(25, "heavy-oil"), fluid_of(45, "light-oil"), fluid_of(55, "petroleum-gas")}, category = "oil-processing",
    }

    it("gives the products of a recipe that makes several, with the one the config names to start with", function()
      _G.prototypes = fake_prototypes{recipes = {["advanced-oil-processing"] = advanced}}

      local choice = recipes.product_choice("advanced-oil-processing")

      assert.are.same({type = "fluid", names = {"heavy-oil", "light-oil", "petroleum-gas"}, default = "petroleum-gas"}, choice)
    end)

    it("gives the two items of uranium processing, with the uranium-235 to start with", function()
      local uranium = a_recipe{
        energy = 12, ingredients = {amount_of(10, "uranium-ore")}, products = {amount_of(0.007, "uranium-235"), amount_of(0.993, "uranium-238")},
        category = "centrifuging",
      }
      _G.prototypes = fake_prototypes{recipes = {["uranium-processing"] = uranium}}

      assert.are.same({type = "item", names = {"uranium-235", "uranium-238"}, default = "uranium-235"}, recipes.product_choice("uranium-processing"))
    end)

    it("gives none for a recipe that makes one thing", function()
      _G.prototypes = game()

      assert.is_nil(recipes.product_choice("iron-plate"))
    end)

    it("gives none for a recipe the config names no product to start with, whatever it makes", function()
      _G.prototypes = fake_prototypes{recipes = {["basic-oil-processing"] = advanced}}

      assert.is_nil(recipes.product_choice("basic-oil-processing"))
    end)

    it("gives none for a recipe the game does not have", function()
      _G.prototypes = game()

      assert.is_nil(recipes.product_choice("advanced-oil-processing"))
    end)

    -- The refusal of a recipe the config starts with `default`, added to it for one test.
    local function problem_of_added(name, recipe, default)
      config.default_products[name] = default
      _G.prototypes = fake_prototypes{recipes = {[name] = recipe}}
      local ok, problem = pcall(recipes.product_choice, name)
      config.default_products[name] = nil
      assert.is_false(ok)
      return problem
    end

    it("stops for a recipe that makes items and fluids, which one picker cannot show", function()
      local mixed = a_recipe{energy = 1, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "iron-stick"), fluid_of(1, "water")}}

      local problem = problem_of_added("mixed-thing", mixed, "iron-stick")

      assert.is_truthy(problem:find("one picker cannot show both the items and the fluids that this recipe makes: mixed-thing", 1, true))
    end)

    it("stops for a recipe that does not make the product the config starts with", function()
      local problem = problem_of_added("other-oil", advanced, "lubricant")

      assert.is_truthy(problem:find("the recipe other-oil does not make the product the config starts with, lubricant", 1, true))
    end)
  end)

  describe("the filters of the picker of recipes, which cannot name a recipe", function()
    -- The picker is a list of the game's recipes, and a filter of recipes cannot ask for a recipe by its name. So the filters
    -- ask for what the recipes on offer make: the ones that make one of their items and no fluid, or one of their fluids, and
    -- that are not hidden (a hidden recipe, such as the recycling of an item, can make them too).
    local oil = a_recipe{energy = 5, ingredients = {fluid_of(100, "crude-oil")}, products = {fluid_of(45, "petroleum-gas")}, category = "oil-processing"}

    it("ask for the recipes that make an item of the recipes on offer, make no fluid and are not hidden", function()
      _G.prototypes = game()

      local filters = recipes.picker_filters(fake_force{})

      assert.are.same({
        {filter = "has-product-item", elem_filters = {{filter = "name", name = {"inserter", "iron-gear-wheel", "iron-plate", "stone-brick"}}}},
        {filter = "has-product-fluid", invert = true, mode = "and"},
        {filter = "hidden", invert = true, mode = "and"},
      }, filters)
    end)

    it("leave out the items of the recipes that are locked", function()
      _G.prototypes = game()

      local filters = recipes.picker_filters(fake_force{locked = {"inserter", "stone-brick"}})

      assert.are.same({"iron-gear-wheel", "iron-plate"}, filters[1].elem_filters[1].name)
    end)

    it("also ask for the recipes that make a fluid of the recipes on offer, which take the place of the recipes that make no fluid", function()
      _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"},
        ["basic-oil-processing"] = oil}}

      local filters = recipes.picker_filters(fake_force{})

      assert.are.same({
        {filter = "has-product-item", elem_filters = {{filter = "name", name = {"iron-plate"}}}},
        {filter = "has-product-fluid", invert = true, mode = "and"},
        {filter = "hidden", invert = true, mode = "and"},
        {filter = "has-product-fluid", elem_filters = {{filter = "name", name = {"petroleum-gas"}}}, mode = "or"},
        {filter = "hidden", invert = true, mode = "and"},
      }, filters)
    end)

    -- The game lists the barrel before the fluid in the recipes that empty one (the 2.1 data), so a barrel of water is the only recipe on offer
    -- that makes water, and its fluid has to be asked for besides the barrel that comes first.
    it("ask for the fluid of a recipe that empties a barrel, whichever product the game lists first", function()
      local empty = a_recipe{energy = 0.2, ingredients = {amount_of(1, "water-barrel")}, products = {amount_of(1, "barrel"), fluid_of(50, "water")}, category = "crafting-with-fluid"}
      _G.prototypes = fake_prototypes{recipes = {["empty-water-barrel"] = empty}}

      local filters = recipes.picker_filters(fake_force{})

      assert.are.same({
        {filter = "has-product-item", elem_filters = {{filter = "name", name = {}}}},
        {filter = "has-product-fluid", invert = true, mode = "and"},
        {filter = "hidden", invert = true, mode = "and"},
        {filter = "has-product-fluid", elem_filters = {{filter = "name", name = {"water"}}}, mode = "or"},
        {filter = "hidden", invert = true, mode = "and"},
      }, filters)
    end)

    it("name a product once, though two recipes on offer make it", function()
      _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"},
        ["iron-plate-from-scrap"] = a_recipe{energy = 1.6, ingredients = {amount_of(1, "scrap")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}}}

      local filters = recipes.picker_filters(fake_force{})

      assert.are.same({"iron-plate"}, filters[1].elem_filters[1].name)
    end)

    it("leave out a recipe the game does not have", function()
      _G.prototypes = fake_prototypes{recipes = {["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"}}}

      local filters = recipes.picker_filters(fake_force{})

      assert.are.same({"iron-plate"}, filters[1].elem_filters[1].name)
    end)
  end)

  describe("the filters of the picker of recipes, which leave out the recipe that makes more of an item", function()
    -- The game's recipes of uranium, with the amounts of its data: the process makes the two items of ore by chance, the Kovarex process takes
    -- 40 of one and 5 of the other and gives 41 and 2 (so it takes the uranium-235 and makes it too), and the fuel cell takes both.
    local uranium = a_recipe{energy = 12, category = "centrifuging", ingredients = {amount_of(10, "uranium-ore")},
      products = {chance_of(0.007, "uranium-235"), chance_of(0.993, "uranium-238")}}
    local kovarex = a_recipe{energy = 60, category = "centrifuging", ingredients = {amount_of(40, "uranium-235"), amount_of(5, "uranium-238")},
      products = {amount_of(41, "uranium-235"), amount_of(2, "uranium-238")}}
    local fuel_cell = a_recipe{energy = 10, ingredients = {amount_of(10, "iron-plate"), amount_of(1, "uranium-235"), amount_of(19, "uranium-238")},
      products = {amount_of(10, "uranium-fuel-cell")}}
    -- The recycling of a fuel cell makes uranium-235 too, and is hidden.
    local recycling = a_recipe{energy = 0.1, category = "recycling", ingredients = {amount_of(1, "uranium-fuel-cell")}, products = {amount_of(1, "uranium-235")}}
    recycling.hidden = true

    local function game()
      return fake_prototypes{recipes = {
        ["iron-plate"] = plate, ["uranium-processing"] = uranium, ["uranium-fuel-cell"] = fuel_cell, ["kovarex-enrichment-process"] = kovarex,
        ["uranium-fuel-cell-recycling"] = recycling,
      }}
    end

    -- Whether filters of recipes ask for a recipe, as the game's documentation says they work: each filter holds for the recipe or not
    -- (`invert` turns that around), the filters that follow one with `mode` "and" hold together with it, and the recipe is asked for
    -- when all the filters of one such run hold ("and" goes before "or"). It knows the filters of the picker, with one name filter.
    local function asked_for(filters, recipe)
      local function has(entries, kind, item_filters)
        local wanted = {}
        if item_filters then
          assert(#item_filters == 1 and item_filters[1].filter == "name", "this stand-in knows one name filter of items")
          for _, name in ipairs(type(item_filters[1].name) == "table" and item_filters[1].name or {item_filters[1].name}) do
            wanted[name] = true
          end
        end
        for _, entry in ipairs(entries) do
          if entry.type == kind and (not item_filters or wanted[entry.name]) then
            return true
          end
        end
        return false
      end

      local function holds(filter)
        local held
        if filter.filter == "has-product-item" then
          held = has(recipe.products, "item", filter.elem_filters)
        elseif filter.filter == "has-product-fluid" then
          held = has(recipe.products, "fluid", filter.elem_filters)
        elseif filter.filter == "has-ingredient-item" then
          held = has(recipe.ingredients, "item", filter.elem_filters)
        elseif filter.filter == "hidden" then
          held = recipe.hidden == true
        else
          error("this stand-in does not know the recipe filter " .. tostring(filter.filter))
        end
        return held ~= (filter.invert == true)
      end

      local asked, run = false, nil
      for _, filter in ipairs(filters) do
        local held = holds(filter)
        if run ~= nil and filter.mode == "and" then
          run = run and held
        else
          asked = asked or run == true
          run = held
        end
      end
      return asked or run == true
    end

    it("ask for the recipes that lack the item as an ingredient, or lack it as a product, once a recipe on offer makes it", function()
      _G.prototypes = game()

      local filters = recipes.picker_filters(fake_force{})

      local names = {"iron-plate", "uranium-235", "uranium-fuel-cell"}
      assert.are.same({
        {filter = "has-product-item", elem_filters = {{filter = "name", name = names}}},
        {filter = "has-product-fluid", invert = true, mode = "and"},
        {filter = "hidden", invert = true, mode = "and"},
        {filter = "has-ingredient-item", elem_filters = {{filter = "name", name = "uranium-235"}}, invert = true, mode = "and"},
        {filter = "has-product-item", elem_filters = {{filter = "name", name = names}}, mode = "or"},
        {filter = "has-product-fluid", invert = true, mode = "and"},
        {filter = "hidden", invert = true, mode = "and"},
        {filter = "has-product-item", elem_filters = {{filter = "name", name = "uranium-235"}}, invert = true, mode = "and"},
      }, filters)
    end)

    it("leave out the Kovarex process, which takes the uranium-235 and makes it with more, and keep the recipes that make it or take it", function()
      _G.prototypes = game()

      local filters = recipes.picker_filters(fake_force{})

      assert.are.same({
        ["iron-plate"] = true, ["uranium-processing"] = true, ["uranium-fuel-cell"] = true, ["kovarex-enrichment-process"] = false,
        ["uranium-fuel-cell-recycling"] = false,
      }, {
        ["iron-plate"] = asked_for(filters, plate), ["uranium-processing"] = asked_for(filters, uranium), ["uranium-fuel-cell"] = asked_for(filters, fuel_cell),
        ["kovarex-enrichment-process"] = asked_for(filters, kovarex), ["uranium-fuel-cell-recycling"] = asked_for(filters, recycling),
      })
    end)

    it("would have the Kovarex process in the picker, by the uranium-235 it makes, were the item not enriched by another recipe", function()
      _G.prototypes = game()
      local enrichment = config.enrichment
      config.enrichment = {}

      local filters = recipes.picker_filters(fake_force{})

      config.enrichment = enrichment
      assert.are.same({true, true}, {asked_for(filters, kovarex), asked_for(filters, uranium)})
    end)

    it("leave the filters as they are while no recipe on offer makes the item, as no recipe that makes more of it is asked for then", function()
      _G.prototypes = game()

      local filters = recipes.picker_filters(fake_force{locked = {"uranium-processing"}})

      assert.are.same({
        {filter = "has-product-item", elem_filters = {{filter = "name", name = {"iron-plate", "uranium-fuel-cell"}}}},
        {filter = "has-product-fluid", invert = true, mode = "and"},
        {filter = "hidden", invert = true, mode = "and"},
      }, filters)
      assert.is_false(asked_for(filters, kovarex))
    end)

    it("leave out the recipes of every item that another recipe makes more of, a group of filters for each way of lacking them", function()
      local gear_doubling = a_recipe{energy = 1, ingredients = {amount_of(2, "iron-gear-wheel")}, products = {amount_of(3, "iron-gear-wheel")}}
      local gear = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
      _G.prototypes = fake_prototypes{recipes = {
        ["iron-plate"] = plate, ["iron-gear-wheel"] = gear, ["uranium-processing"] = uranium, ["uranium-fuel-cell"] = fuel_cell,
      }}
      config.enrichment["iron-gear-wheel"] = {["iron-gear-wheel"] = "gear-doubling"}

      local filters = recipes.picker_filters(fake_force{})

      config.enrichment["iron-gear-wheel"] = nil
      -- Two items, so four groups, each of the three filters every group has and two that lack the items.
      assert.are.equal(4 * (3 + 2), #filters)
      assert.are.same({
        ["gear-doubling"] = false, ["kovarex-enrichment-process"] = false, ["iron-gear-wheel"] = true, ["uranium-processing"] = true,
        ["uranium-fuel-cell"] = true,
      }, {
        ["gear-doubling"] = asked_for(filters, gear_doubling), ["kovarex-enrichment-process"] = asked_for(filters, kovarex),
        ["iron-gear-wheel"] = asked_for(filters, gear), ["uranium-processing"] = asked_for(filters, uranium),
        ["uranium-fuel-cell"] = asked_for(filters, fuel_cell),
      })
    end)
  end)
end)
