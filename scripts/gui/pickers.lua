-- scripts/gui/pickers.lua
-- The two pickers at the top of the main panel, the one of the recipe and, next to it, the one of the product of a recipe that makes several: what they hold, and
-- putting the second next to the first. Split from scripts/gui.lua, which builds the window and handles its events. Everything here runs in event handlers, never
-- while control.lua is first loading.

-- A GUI element is indexed by the name of a child (`frame[NAME]`), which the game allows and the editor's declaration of `LuaGuiElement` does not.
---@diagnostic disable: undefined-field

local gui_window = require("scripts.gui.window")
local recipes = require("scripts.generator.recipes.unlocked")

local gui_pickers = {}

local main_of = gui_window.main_of

gui_pickers.RECIPE_ROW_NAME = "blueprint-generation-recipe-row" -- the first row: the words, the picker of the recipe and, next to it, the picker of the product
gui_pickers.RECIPE_BUTTON_NAME = "blueprint-generation-recipe"
gui_pickers.PRODUCT_ROW_NAME = "blueprint-generation-product-row" -- next to the recipe: the picker of the product, for a recipe that makes several
gui_pickers.PRODUCT_BUTTON_NAME = "blueprint-generation-product"

local RECIPE_ROW_NAME, RECIPE_BUTTON_NAME = gui_pickers.RECIPE_ROW_NAME, gui_pickers.RECIPE_BUTTON_NAME
local PRODUCT_ROW_NAME, PRODUCT_BUTTON_NAME = gui_pickers.PRODUCT_ROW_NAME, gui_pickers.PRODUCT_BUTTON_NAME

-- The name of the recipe the player picked, or nil when nothing is picked. The picker is a "recipe" picker, whose value is the
-- name of the recipe.
---@param frame LuaGuiElement  our window
---@return string|nil
function gui_pickers.picked_name(frame)
  return main_of(frame)[RECIPE_ROW_NAME][RECIPE_BUTTON_NAME].elem_value --[[@as string|nil]]
end

-- The name of the product the player picked of a recipe that makes several, or nil when there is no picker of one or nothing is
-- picked in it. The picker is a picker of items or of fluids, whose value is the name.
---@param frame LuaGuiElement  our window
---@return string|nil
function gui_pickers.picked_product(frame)
  local button = main_of(frame)[RECIPE_ROW_NAME][PRODUCT_ROW_NAME][PRODUCT_BUTTON_NAME]
  return button and button.elem_value --[[@as string|nil]]
end

-- Whether the recipe makes several things and the player has picked none of them.
---@param frame LuaGuiElement  our window
---@param recipe_name string
---@return boolean
function gui_pickers.lacks_product(frame, recipe_name)
  return recipes.product_choice(recipe_name) ~= nil and gui_pickers.picked_product(frame) == nil
end

-- The wanted name when it is one of the names, else nil.
---@param names string[]
---@param wanted string|nil
---@return string|nil
function gui_pickers.listed(names, wanted)
  for _, name in ipairs(names) do
    if name == wanted then
      return name
    end
  end
  return nil
end

-- Put next to the picker of the recipe the picker of the product, with no words of its own, for a recipe picked that makes several (see `recipes.product_choice`);
-- leave its place empty and out of sight for any other. The product is the one to start with, or, when the window is opened again with the recipe it was closed
-- with (`saved`), the one the player left, which may be none.
---@param frame LuaGuiElement  our window
---@param saved? bpgen.SavedWindow
function gui_pickers.show_product_picker(frame, saved)
  local row = main_of(frame)[RECIPE_ROW_NAME][PRODUCT_ROW_NAME]
  row.clear()
  local recipe_name = gui_pickers.picked_name(frame)
  local choice = recipe_name and recipes.product_choice(recipe_name)
  row.visible = choice ~= nil
  if not choice then
    return
  end
  local button = row.add{
    type = "choose-elem-button",
    name = PRODUCT_BUTTON_NAME,
    elem_type = choice.type,
    elem_filters = {{filter = "name", name = choice.names}},
  }
  button.elem_value = choice.default
  if saved and saved.recipe == recipe_name then
    button.elem_value = gui_pickers.listed(choice.names, saved.product)
  end
end

return gui_pickers
