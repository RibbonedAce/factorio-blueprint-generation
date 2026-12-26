-- spec/gui_spec.lua
-- The window (scripts/gui.lua), with stand-ins for its elements and the player (spec/support/fake_gui.lua) and the game of
-- spec/support/oil_game.lua: the picker of the product that a recipe that makes several things has, and what it changes. The player's
-- picks are made as the game does it: the value of the picker changes, and the handler of the change is called.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` and `_G.game = ...` are how a spec fakes the game's globals

local builders = require("spec.support.builders")
local fake_gui = require("spec.support.fake_gui")
local generator = require("scripts.generator")
local gui = require("scripts.gui")
local oil_game = require("spec.support.oil_game")

local a_recipe, fluid_of = builders.a_recipe, builders.fluid_of

local ADVANCED = "advanced-oil-processing"

describe("the window", function()
  local advanced = a_recipe{
    energy = 5, ingredients = {fluid_of(50, "water"), fluid_of(100, "crude-oil")},
    products = {fluid_of(25, "heavy-oil"), fluid_of(45, "light-oil"), fluid_of(55, "petroleum-gas")}, category = "oil-processing",
  }
  local player, frame

  before_each(function()
    -- With the crackings: they make the gas the product to start with.
    _G.prototypes = oil_game.the_game{recipes = builders.merged(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES), {[ADVANCED] = advanced})}
    player = fake_gui.player(builders.fake_force{})
    _G.game = {get_player = function() return player end}
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
    frame = player.gui.screen["blueprint-generation-frame"]
  end)

  after_each(function()
    _G.game = nil
  end)

  local function product_row()
    return frame["blueprint-generation-product-row"]
  end

  local function product_picker()
    return product_row()["blueprint-generation-product"]
  end

  local function picks(picker, value)
    picker.elem_value = value
    gui.on_elem_changed({element = picker, player_index = 1})
  end

  local function picks_recipe(name)
    picks(frame["blueprint-generation-recipe"], name)
  end

  local function clicks_generate()
    gui.on_click({element = {name = "blueprint-generation-generate"}, player_index = 1})
  end

  local function max_rate_line()
    return frame["blueprint-generation-max-rate"].caption
  end

  it("has no picker of a product for the recipe it starts with, which makes one thing", function()
    assert.are.same({false, nil}, {product_row().visible, product_picker()})
  end)

  it("offers the products of a recipe that makes several, with the one the crackings turn the others into picked", function()
    picks_recipe(ADVANCED)

    local picker = product_picker()
    assert.are.same(
      {true, "fluid", {{filter = "name", name = {"heavy-oil", "light-oil", "petroleum-gas"}}}, "petroleum-gas"},
      {product_row().visible, picker.elem_type, picker.elem_filters, picker.elem_value})
  end)

  it("shows the most of the product picked", function()
    picks_recipe(ADVANCED)

    picks(product_picker(), "light-oil")

    assert.are.same(generator.max_rate_message(ADVANCED, player.force, "light-oil"), max_rate_line())
  end)

  it("asks for a product once the picker is emptied, and generates nothing without one", function()
    picks_recipe(ADVANCED)

    picks(product_picker(), nil)
    clicks_generate()

    assert.are.same({{"blueprint-generation.max-rate-no-product"}, {{"blueprint-generation.error-no-product"}}}, {max_rate_line(), player.printed})
  end)

  it("generates the product picked", function()
    picks_recipe(ADVANCED)
    picks(product_picker(), "heavy-oil")

    clicks_generate()

    local message = player.printed[1]
    assert.are.same({"blueprint-generation.generated-with-leftover", {"fluid-name.heavy-oil"}}, {message[1], message[3]})
  end)

  it("empties the row again when a recipe that makes one thing is picked", function()
    picks_recipe(ADVANCED)

    picks_recipe("iron-plate")

    assert.are.same({false, nil}, {product_row().visible, product_picker()})
  end)

  it("puts a blueprint on the cursor for a recipe with no picker of a product", function()
    clicks_generate()

    assert.is_true(#player.cursor_stack.entities > 0)
  end)
end)
