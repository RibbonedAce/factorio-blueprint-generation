-- scripts/gui.lua
-- The window the player uses: building it, reading what was entered, and putting the
-- finished blueprint on the cursor. control.lua registers the events and hands them to
-- the `on_*` functions at the bottom; what the window says comes from messages.lua, and
-- what a blueprint is from generator.lua. Everything here runs in event handlers, never
-- while control.lua is first loading.

-- A GUI element is indexed by the name of a child (`frame[NAME]`), which the game allows and the editor's declaration of `LuaGuiElement` does not.
---@diagnostic disable: undefined-field

local config = require("scripts.core.config")
local generator = require("scripts.generator")
local gui_options = require("scripts.gui.options")
local gui_pickers = require("scripts.gui.pickers")
local gui_preview = require("scripts.gui.preview")
local gui_ranking = require("scripts.gui.ranking")
local gui_window = require("scripts.gui.window")
local messages = require("scripts.messages")
local options = require("scripts.core.options")
local preview = require("scripts.gui.surface")
local recipes = require("scripts.generator.recipes.unlocked")
local shortcut = require("scripts.gui.shortcut")

local gui = {}

-- Names of the things we create, written once so a typo can't hide in a string.
-- They never change while the game runs, so file-level `local` constants like
-- these are safe (only variables that CHANGE at runtime cause multiplayer desyncs).
local SHORTCUT_NAME = shortcut.NAME
local FRAME_NAME, MAIN_NAME = gui_window.FRAME_NAME, gui_window.MAIN_NAME -- the window, and the main panel in it that holds the rows below, the options and the buttons
local RECIPE_ROW_NAME, RECIPE_BUTTON_NAME = gui_pickers.RECIPE_ROW_NAME, gui_pickers.RECIPE_BUTTON_NAME -- the first row, and the picker of the recipe in it
local PRODUCT_ROW_NAME, PRODUCT_BUTTON_NAME = gui_pickers.PRODUCT_ROW_NAME, gui_pickers.PRODUCT_BUTTON_NAME -- next to it, the picker of the product of a recipe that makes several
local RATE_ROW_NAME = "blueprint-generation-rate-row" -- the second row: the words, the rate field, the most it can be, and the "(i)"
local RATE_FIELD_NAME = "blueprint-generation-rate"
local MAX_RATE_LABEL_NAME = "blueprint-generation-max-rate"
local STATUS_NAME = "blueprint-generation-status" -- under the rate row, shown only when the recipe cannot be made: why
local GENERATE_BUTTON_NAME = "blueprint-generation-generate"
local CLOSE_BUTTON_NAME = "blueprint-generation-close"

-- The names of the elements of the options, and what is done with them, are in scripts/gui/options.lua.
local OPTION_PREFIX, CHECK_PREFIX, RANK_PREFIX = gui_options.OPTION_PREFIX, gui_options.CHECK_PREFIX, gui_options.RANK_PREFIX
local TOGGLE_PREFIX, SECTION_PREFIX = gui_options.TOGGLE_PREFIX, gui_options.SECTION_PREFIX
local saved_choices, chosen_in, kept_in, show_ranking = gui_options.saved_choices, gui_options.chosen_in, gui_options.kept_in, gui_options.show_ranking

-- The main panel of the window, whether a window is one this version built (an older version may have left one open in the saved game) and the window of a player,
-- which is none for an old one: scripts/gui/window.lua.
local main_of, is_current, window_of, window_above = gui_window.main_of, gui_window.is_current, gui_window.window_of, gui_window.window_above

-- What the pickers of the recipe and the product hold, and putting the second next to the first: scripts/gui/pickers.lua.
local picked_name, picked_product, lacks_product = gui_pickers.picked_name, gui_pickers.picked_product, gui_pickers.lacks_product
local listed, show_product_picker = gui_pickers.listed, gui_pickers.show_product_picker

-- What the player left in the window when it was last closed, which it shows again when it opens, for each player, in the saved game (`storage`): the recipe, the
-- product, the rate as it was typed, and the sections that were open. The choices of the options are kept apart, as they change (`gui_options.saved_choices`). Nothing
-- is kept for a player who has not closed the window yet, whose window starts with the recipe the mod is set to start with and a rate of 60.
---@class bpgen.SavedWindow
---@field recipe string|nil  nil: none was picked
---@field product string|nil  nil: none was picked
---@field rate string
---@field sections table<string, true>
---@field auto boolean|nil  whether the box of the automatic refresh was checked (nil for a window kept before there was one)

---@param player LuaPlayer
---@return bpgen.SavedWindow|nil
local function saved_window(player)
  storage.window_state = storage.window_state or {}
  return storage.window_state[player.index]
end

-- Keep what the window shows (the recipe, the product, the rate and the open sections) for the next time it opens.
---@param player LuaPlayer
---@param frame LuaGuiElement  our window
local function keep_window(player, frame)
  storage.window_state = storage.window_state or {}
  storage.window_state[player.index] = {
    recipe = picked_name(frame), product = picked_product(frame), rate = main_of(frame)[RATE_ROW_NAME][RATE_FIELD_NAME].text,
    sections = gui_options.open_sections(main_of(frame)), auto = gui_preview.auto_on(frame),
  }
end

-- Take down what a window leaves: keep what it shows for the next time, and empty the surface of the preview, so that the entities of the preview are not kept in
-- the saved game.
---@param player LuaPlayer
---@param frame LuaGuiElement  our window
local function take_down(player, frame)
  keep_window(player, frame)
  preview.clear(player.index)
  frame.destroy()
end

-- Remove our window if it is open, keeping what it shows for the next time. `player.gui.screen[FRAME_NAME]` looks up a direct child of the screen by name; it is nil
-- when there is no such child.
---@param player LuaPlayer
local function close_window(player)
  local frame = window_of(player)
  if frame then
    take_down(player, frame)
  end
end

-- What the generator is given for what the window has chosen and for the mod settings of the player: the policies of the choices and of the settings (see
-- scripts/core/options.lua).
---@param frame LuaGuiElement  our window
---@param player LuaPlayer  whose mod settings are read
---@return bpgen.GenerateOptions
local function generator_options(frame, player)
  local player_settings = settings.get_player_settings(player)
  return {policies = options.all_policies(chosen_in(main_of(frame)), function(name) return player_settings[name].value end)}
end

-- The force of a player. The game gives a `LuaForce` when it is read; the API's declaration also allows the name or the index of one, which only writing takes.
---@param player LuaPlayer
---@return LuaForce
local function force_of(player)
  return player.force --[[@as LuaForce]]
end

-- Show the options that go with the kind of product the picked recipe makes and hide the others (see `gui_options.show_for`).
---@param frame LuaGuiElement  our window
local function show_options_for(frame)
  local recipe_name = picked_name(frame)
  gui_options.show_for(main_of(frame), recipe_name and recipes.product_kind(recipe_name))
end

-- Show, at the right of the rate field, the most one blueprint of the picked recipe can make per minute, in a few words; when it cannot be made, "none" there
-- and, in the line under the row, why. The numbers are read from the game's data each time, so they follow the belt, inserters and recipe in the current game,
-- and the options chosen and the mod settings of the player.
---@param frame LuaGuiElement  our window
---@param player LuaPlayer  who has it open: the force it is for, and the settings it is read with
local function update_max_rate(frame, player)
  local recipe_name = picked_name(frame) -- nil if nothing picked
  local label, status = main_of(frame)[RATE_ROW_NAME][MAX_RATE_LABEL_NAME], main_of(frame)[STATUS_NAME]
  status.visible = false
  if not recipe_name then
    label.caption = messages.max_rate_no_pick()
  elseif lacks_product(frame, recipe_name) then
    label.caption = messages.max_rate_no_product()
  else
    local max_rate, problem = generator.max_rate(recipe_name, force_of(player), picked_product(frame), generator_options(frame, player))
    label.caption = max_rate and messages.max_rate(max_rate) or messages.max_rate_none()
    status.caption, status.visible = problem, max_rate == nil
  end
end

-- Build the window: the main panel at the left and the preview panel (scripts/gui/preview.lua) at the right. Everything the player can type or pick is a child of the
-- main panel, found again by name, so the GUI remembers its state while open; what the options and the window were left with is kept between openings, in `storage`.
---@param player LuaPlayer
local function open_window(player)
  close_window(player) -- never end up with two windows

  local frame = player.gui.screen.add{
    type = "frame",
    name = FRAME_NAME,
    caption = messages.window_title(),
    direction = "horizontal",
    tags = {layout = gui_window.LAYOUT}, -- what tells it from a window an older build left open (see `gui_window.is_current`)
  }
  frame.auto_center = true
  local main = frame.add{type = "flow", name = MAIN_NAME, direction = "vertical"}

  -- The recipe is picked in the game's own picker of recipes, so the icons are the ones of the player's crafting menu. It offers the
  -- recipes that make what the recipes the force has unlocked make (the list is read each time the window opens, so new
  -- research shows up the next time); a filter cannot name a recipe, so the picker also has other recipes of the same products,
  -- which are answered with the message under the rate field, as is a recipe that cannot be made for another reason.
  -- The recipes whose machines the force cannot build are left out too, by what the player's mod setting says is unlocked (the window's other options do
  -- not change what a force has unlocked). The same goes for the tiers of module of the options of the modules, which are shown for the tiers it has unlocked.
  local player_settings = settings.get_player_settings(player)
  local on_offer = {policies = options.setting_policies(function(name) return player_settings[name].value end)}
  local recipe_row = main.add{type = "flow", name = RECIPE_ROW_NAME, direction = "horizontal"}
  recipe_row.style.vertical_align = "center"
  gui_options.add_label(recipe_row, messages.recipe_label())
  local recipe_button = recipe_row.add{
    type = "choose-elem-button",
    name = RECIPE_BUTTON_NAME,
    elem_type = "recipe",
    elem_filters = generator.picker_filters(force_of(player), on_offer),
  }
  -- The player can still change or clear it. What shows is the recipe the window was closed with (none if it was closed with none), or the default one the first
  -- time; either only when it is on offer, as the picker takes no other.
  local saved = saved_window(player)
  ---@type string|nil
  local wanted = config.default_recipe
  if saved then
    wanted = saved.recipe
  end
  recipe_button.elem_value = listed(generator.recipes_on_offer(force_of(player), on_offer), wanted)
  recipe_row.add{type = "flow", name = PRODUCT_ROW_NAME, direction = "horizontal"} -- the picker of the product goes here, next to the one of the recipe
  show_product_picker(frame, saved)

  -- The rate: the words, the field, the most it can be, and the "(i)" that says what the rate is of. A line under the row says why a recipe cannot be made.
  local rate_row = main.add{type = "flow", name = RATE_ROW_NAME, direction = "horizontal"}
  rate_row.style.vertical_align = "center"
  gui_options.add_label(rate_row, messages.rate_label())
  local rate_field = rate_row.add{type = "textfield", name = RATE_FIELD_NAME, text = saved and saved.rate or "60", numeric = true, allow_decimal = true}
  rate_field.style.width = 64
  rate_row.add{type = "label", name = MAX_RATE_LABEL_NAME}
  gui_options.add_info(rate_row, "rate")
  local status = main.add{type = "label", name = STATUS_NAME, visible = false}
  status.style.single_line, status.style.maximal_width = false, 320 -- a message of several words wraps and does not stretch the window

  gui_options.add_all(main, player, {module_tiers = generator.unlocked_module_tiers(force_of(player), on_offer)})
  gui_options.open_again(main, saved and saved.sections or {})
  show_options_for(frame)
  update_max_rate(frame, player)

  local buttons = main.add{type = "flow", direction = "horizontal"}
  buttons.add{type = "button", name = CLOSE_BUTTON_NAME, caption = messages.close()}
  buttons.add{type = "button", name = GENERATE_BUTTON_NAME, caption = messages.generate()}
  gui_preview.add(frame, player) -- at the right of the main panel, there for as long as the window is
  gui_preview.set_auto(frame, saved ~= nil and saved.auto == true) -- as it was left; the preview is made when the window is shown (`gui.on_shortcut`)

  -- Makes the Esc and E keys close our window (this raises on_gui_closed).
  player.opened = frame
end

-- Read what the player entered and make the blueprint of it, or give the message for why it cannot be made: nothing picked, no product, a rate that is not one, or the
-- generator's own.
---@param player LuaPlayer
---@param frame LuaGuiElement  our window
---@return bpgen.Generated|nil
---@return LocalisedString|nil error_message
local function make_blueprint(player, frame)
  local recipe_name = picked_name(frame)                                   -- nil if nothing picked
  local rate = tonumber(main_of(frame)[RATE_ROW_NAME][RATE_FIELD_NAME].text) -- nil if the box is empty
  if not recipe_name then
    return nil, messages.no_pick()
  end
  if lacks_product(frame, recipe_name) then
    return nil, messages.no_product()
  end
  if not rate or rate <= 0 then
    return nil, messages.bad_rate()
  end
  return generator.generate(recipe_name, rate, force_of(player), picked_product(frame), generator_options(frame, player))
end

-- Whether the player typed in the rate field since the preview was last made, which waits for Enter or a click away from the field: kept for each player.
---@param player LuaPlayer
---@param pending boolean
local function set_rate_pending(player, pending)
  storage.rate_pending = storage.rate_pending or {}
  storage.rate_pending[player.index] = pending or nil
end

-- Make the blueprint again, as Generate does, and show it in the preview panel instead of putting it on the cursor: built on the surface of the preview, which the
-- camera looks at. When it cannot be made the panel says why, and the entities that were in it are taken away (the chunks stay, for the next one). It shows the rate
-- as typed, so nothing is left waiting for it.
---@param player LuaPlayer
local function refresh_preview(player)
  local frame = window_of(player)
  if not frame then
    return
  end
  set_rate_pending(player, false)
  local result, error_message = make_blueprint(player, frame)
  if not result then
    preview.empty(player.index)
    gui_preview.show_message(frame, error_message --[[@as LocalisedString]])
    return
  end
  gui_preview.show_built(frame, preview.build(player.index, result.entities))
end

-- Make the preview again if the box of the automatic refresh is checked.
---@param player LuaPlayer
local function refresh_if_auto(player)
  local frame = window_of(player)
  if frame and gui_preview.auto_on(frame) then
    refresh_preview(player)
  end
end

-- Something that the blueprint is made of changed (the recipe, the product or an option): show the maximum rate it gives, and make the preview again if it is asked to.
---@param player LuaPlayer
---@param frame LuaGuiElement  our window
local function after_change(player, frame)
  update_max_rate(frame, player)
  refresh_if_auto(player)
end

-- The rate that was typed is done with, as the player pressed Enter or clicked away from the field: make the preview again if it is asked to, once, and not for each
-- key. What was typed is not waiting for anything after that, whether the preview was made or not.
---@param player LuaPlayer
local function flush_rate(player)
  if storage.rate_pending and storage.rate_pending[player.index] then
    refresh_if_auto(player)
    set_rate_pending(player, false)
  end
end

-- What a click does to the preview of a rate that was typed, for the click on the element with this name. Not for what has a refresh, or none, of its own: the field
-- itself, Refresh, the box of the automatic refresh, Generate and Close.
---@param player LuaPlayer
---@param name string
local function flush_rate_on_click(player, name)
  local own = name == RATE_FIELD_NAME or name == gui_preview.REFRESH_NAME or name == gui_preview.AUTO_NAME or name == GENERATE_BUTTON_NAME or name == CLOSE_BUTTON_NAME
  if not own then
    flush_rate(player)
  end
end

-- Read what the player entered, generate the blueprint and put it on their cursor.
---@param player LuaPlayer
local function generate_blueprint(player)
  local frame = window_of(player)
  if not frame then
    return
  end

  -- Generate first, so a failure leaves the player's cursor untouched.
  local result, error_message = make_blueprint(player, frame)
  if not result then
    player.print((assert(error_message, "gui: a blueprint that is not made says why")))
    return
  end

  local cursor = player.cursor_stack
  if not cursor then
    player.print(messages.no_cursor())
    return
  end
  if not player.clear_cursor() then
    player.print(messages.cursor_full())
    return
  end
  if not cursor.set_stack("blueprint") then
    player.print(messages.no_cursor())
    return
  end

  -- A temporary cursor stack is deleted when the player clears the cursor, instead
  -- of being put into their inventory (like a blueprint taken from the library).
  player.cursor_stack_temporary = true

  cursor.set_blueprint_entities(result.entities --[[@as BlueprintEntity[] ]]) -- our entities carry the fields a blueprint entity has
  cursor.blueprint_description = result.description

  close_window(player)
  if settings.get_player_settings(player)[options.LOG_SETTING].value then
    player.print(result.message)
  end
end

-- The shortcut-bar button was clicked: open the window, or close it if open.
---@param event {prototype_name: string, player_index: integer}  the fields of `EventData.on_lua_shortcut` it reads
function gui.on_shortcut(event)
  if event.prototype_name ~= SHORTCUT_NAME then
    return -- some other mod's shortcut
  end
  local player = game.get_player(event.player_index)
  if not player then
    return
  end

  if window_of(player) then -- one of an older version is taken down by this, and a new window opened below
    close_window(player)
    return
  end
  local missing = shortcut.missing_for(player) -- the game greys the shortcut out when something is missing; this is for the second before it does
  if #missing > 0 then
    player.print(messages.basics_missing(missing))
    return
  end
  open_window(player)
  refresh_if_auto(player) -- the box was left checked: the preview is there when the window is
end

-- The player pressed a button that moves a thing of a list up or down: put it one place on in the list, keep the order for the next time the window opens, and
-- show the maximum rate it gives.
---@param player LuaPlayer
---@param button LuaGuiElement
local function move_in_ranking(player, button)
  local option, thing, offset, flow, frame = gui_ranking.move_of(button)
  if not (option and flow and frame) then
    return -- some other mod's button
  end
  local order = flow.tags.order --[[@as string[] ]]
  for index, name in ipairs(order) do
    if name == thing then
      order = options.moved(order, index, offset --[[@as integer]])
      break
    end
  end
  show_ranking(flow, option, order)
  saved_choices(player)[option.id] = order
  after_change(player, frame)
end

-- The player pressed the button of a section: show the options of the section if they are out of sight and hide them if they are shown, with the sign on the
-- button to match.
---@param button LuaGuiElement
local function toggle_section(button)
  local frame = window_above(button)
  if not frame then
    return -- some other mod's button
  end
  gui_options.toggle_section(main_of(frame), button.name:sub(#TOGGLE_PREFIX + 1))
end

-- The player pressed a button that moves the camera of the preview: do what it says in the window it is in. None for a button in a window an older version left open.
---@param button LuaGuiElement
local function press_preview_control(button)
  local frame = window_above(button)
  if frame then
    gui_preview.control(frame, button.name:sub(#gui_preview.CONTROL_PREFIX + 1))
  end
end

-- Any GUI button anywhere was clicked. Only react to our own buttons.
---@param event {element: LuaGuiElement, player_index: integer}  the fields of `EventData.on_gui_click` it reads
function gui.on_click(event)
  local name = event.element.name
  local player = game.get_player(event.player_index)
  if not player then
    return
  end

  flush_rate_on_click(player, name) -- a click away from the rate field ends what was typed in it
  if name == GENERATE_BUTTON_NAME then
    generate_blueprint(player)
  elseif name == gui_preview.REFRESH_NAME then
    refresh_preview(player)
  elseif gui_preview.is_control(name) then
    press_preview_control(event.element)
  elseif name == CLOSE_BUTTON_NAME then
    close_window(player)
  elseif name:sub(1, #RANK_PREFIX) == RANK_PREFIX then
    move_in_ranking(player, event.element)
  elseif name:sub(1, #TOGGLE_PREFIX) == TOGGLE_PREFIX then
    toggle_section(event.element)
  end
end

-- Our window, when the element is one of its two pickers (the one of the product stands next to the one of the recipe, in the same row), else nil.
---@param element LuaGuiElement
---@return LuaGuiElement|nil
local function window_of_picker(element)
  if element.name ~= PRODUCT_BUTTON_NAME and element.name ~= RECIPE_BUTTON_NAME then
    return nil
  end
  return window_above(element)
end

-- Keep what the window shows as chosen in every option for the next time it opens (what is not chosen in an option, as with a button left empty, is kept as
-- that), and show the maximum rate it gives.
---@param player LuaPlayer
---@param frame LuaGuiElement  our window
local function keep_chosen(player, frame)
  local saved, chosen = saved_choices(player), kept_in(main_of(frame))
  for _, option in ipairs(options.list) do
    saved[option.id] = chosen[option.id]
  end
  after_change(player, frame)
end

-- Our window, when the element is the button of an option that picks an item, which stands in it, else nil.
---@param element LuaGuiElement
---@return LuaGuiElement|nil
local function window_of_option_button(element)
  local frame = window_above(element)
  local ours = frame and element.name:sub(1, #OPTION_PREFIX) == OPTION_PREFIX
  return ours and frame or nil
end

-- The player picked another recipe or product, or cleared it: show the picker of the product that goes with the recipe, and the maximum rate. Or the player
-- picked another item in the button of an option, or cleared it: keep it for the next time the window opens.
---@param event {element: LuaGuiElement, player_index: integer}  the fields of `EventData.on_gui_elem_changed` it reads
function gui.on_elem_changed(event)
  local player = game.get_player(event.player_index)
  local option_window = window_of_option_button(event.element)
  if player and option_window then
    keep_chosen(player, option_window)
    return
  end
  local frame = window_of_picker(event.element) -- nil for some other mod's button
  if not (frame and player) then
    return
  end
  if event.element.name == RECIPE_BUTTON_NAME then
    show_product_picker(frame)
    show_options_for(frame)
  end
  after_change(player, frame)
end

-- The player chose another choice in the drop-down of an option: keep it for the next time the window opens, and show the maximum rate it gives.
---@param event {element: LuaGuiElement, player_index: integer}  the fields of `EventData.on_gui_selection_state_changed` it reads
function gui.on_selection_changed(event)
  local element, player = event.element, game.get_player(event.player_index)
  local frame = window_above(element)
  local ours = frame and element.name:sub(1, #OPTION_PREFIX) == OPTION_PREFIX
  if not (player and ours) then
    return -- some other mod's drop-down
  end
  keep_chosen(player, frame --[[@as LuaGuiElement]])
end

-- The player checked or unchecked the box of the automatic refresh: checking it makes the preview now. What it was left at is kept when the window closes.
---@param player LuaPlayer
---@param box LuaGuiElement
local function auto_toggled(player, box)
  if box.state then
    refresh_preview(player)
  end
end

-- The player checked or unchecked a checkbox of an option: keep what is checked for the next time the window opens, and show the maximum rate it gives. Or the box of
-- the automatic refresh, which is another thing.
---@param event {element: LuaGuiElement, player_index: integer}  the fields of `EventData.on_gui_checked_state_changed` it reads
function gui.on_checked_state_changed(event)
  local element, player = event.element, game.get_player(event.player_index)
  local frame = window_above(element)
  if player and frame and element.name == gui_preview.AUTO_NAME then
    return auto_toggled(player, element)
  end
  local ours = frame and element.name:sub(1, #CHECK_PREFIX) == CHECK_PREFIX
  if not (player and ours) then
    return -- some other mod's checkbox
  end
  keep_chosen(player, frame --[[@as LuaGuiElement]])
end

-- Whether an element is the rate field of our window, in a window this version built.
---@param element LuaGuiElement
---@return boolean
local function is_rate_field(element)
  return element.name == RATE_FIELD_NAME and window_above(element) ~= nil
end

-- The player typed in the rate field: only note that it is not done with, as the preview is not made for each key.
---@param event {element: LuaGuiElement, player_index: integer}  the fields of `EventData.on_gui_text_changed` it reads
function gui.on_text_changed(event)
  local player = game.get_player(event.player_index)
  if player and is_rate_field(event.element) then
    set_rate_pending(player, true)
  end
end

-- The player pressed Enter in the rate field: it is done with.
---@param event {element: LuaGuiElement, player_index: integer}  the fields of `EventData.on_gui_confirmed` it reads
function gui.on_confirmed(event)
  local player = game.get_player(event.player_index)
  if player and is_rate_field(event.element) then
    flush_rate(player)
  end
end

-- The player pressed Esc or E while our window was open.
---@param event {element?: LuaGuiElement, player_index: integer}  the fields of `EventData.on_gui_closed` it reads
function gui.on_closed(event)
  local element, player = event.element, game.get_player(event.player_index)
  if not (player and element and element.valid and element.name == FRAME_NAME) then
    return
  end
  if is_current(element) then
    take_down(player, element)
  else
    element.destroy() -- left open by an older version (see `is_current`)
  end
end

-- Take down the window a player left in the saved game, keeping what it showed for the next time (an older build's window, which cannot be read, is only destroyed),
-- or, for a player with no window, clear their preview surface, which a window that was open when the game was saved may have left entities on.
---@param player LuaPlayer
local function close_stale(player)
  local frame = window_of(player)
  if frame then
    take_down(player, frame)
  else
    preview.clear(player.index)
  end
end

-- The mod or the game changed since the save was made: the windows left open are taken down, and each player's preview surface cleared.
function gui.on_configuration_changed()
  for _, player in pairs(game.players) do
    close_stale(player)
  end
end

-- The first tick after a save was loaded (`control.lua` has this called once from `script.on_load`, which may not touch the game): in single player the window left
-- open in the save is taken down, so that no window of an older build is there to be pressed. The game raises no event for a player when a save is loaded in single
-- player. In multiplayer nothing happens: a player who joins loads the save and runs this alone, and changing a window on one peer would put the game out of step.
function gui.on_loaded()
  if not game.is_multiplayer() then
    gui.on_configuration_changed()
  end
end

return gui
