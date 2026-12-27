-- scripts/gui.lua
-- The window the player uses: building it, reading what was entered, and putting the
-- finished blueprint on the cursor. control.lua registers the events and hands them to
-- the `on_*` functions at the bottom; what the window says comes from messages.lua, and
-- what a blueprint is from generator.lua. Everything here runs in event handlers, never
-- while control.lua is first loading.

local config = require("scripts.config")
local generator = require("scripts.generator")
local messages = require("scripts.messages")
local options = require("scripts.options")
local recipes = require("scripts.recipes")
local shortcut = require("scripts.shortcut")

local gui = {}

-- Names of the things we create, written once so a typo can't hide in a string.
-- They never change while the game runs, so file-level `local` constants like
-- these are safe (only variables that CHANGE at runtime cause multiplayer desyncs).
local SHORTCUT_NAME = shortcut.NAME
local FRAME_NAME = "blueprint-generation-frame"
local RECIPE_BUTTON_NAME = "blueprint-generation-recipe"
local PRODUCT_ROW_NAME = "blueprint-generation-product-row" -- under the recipe: the picker of the product, for a recipe that makes several
local PRODUCT_BUTTON_NAME = "blueprint-generation-product"
local RATE_FIELD_NAME = "blueprint-generation-rate"
local MAX_RATE_LABEL_NAME = "blueprint-generation-max-rate"
local GENERATE_BUTTON_NAME = "blueprint-generation-generate"
local CLOSE_BUTTON_NAME = "blueprint-generation-close"
local OPTION_PREFIX = "blueprint-generation-option-" -- the drop-down of an option (scripts/options.lua), or the list or the row of checkboxes of one, is named by it and the id of the option
local CAPTION_PREFIX = "blueprint-generation-caption-" -- the words above an option: this and the id of the option, so that they can be hidden with it
local CHECK_PREFIX = "blueprint-generation-check-" -- a checkbox of a row of them: this, the id of the option and the thing, with "/" between
local RANK_PREFIX = "blueprint-generation-rank-" -- a button that moves a thing of a list: this, the id of the option, the thing and "up" or "down", with "/" between

-- Remove our window if it is open. `player.gui.screen[FRAME_NAME]` looks up a
-- direct child of the screen by name; it is nil when there is no such child.
---@param player LuaPlayer
local function close_window(player)
  local frame = player.gui.screen[FRAME_NAME]
  if frame then
    frame.destroy()
  end
end

-- The name of the recipe the player picked, or nil when nothing is picked. The picker is a "recipe" picker, whose value is the
-- name of the recipe.
---@param frame LuaGuiElement  our window
---@return string|nil
local function picked_name(frame)
  return frame[RECIPE_BUTTON_NAME].elem_value --[[@as string|nil]]
end

-- The name of the product the player picked of a recipe that makes several, or nil when there is no picker of one or nothing is
-- picked in it. The picker is a picker of items or of fluids, whose value is the name.
---@param frame LuaGuiElement  our window
---@return string|nil
local function picked_product(frame)
  local button = frame[PRODUCT_ROW_NAME][PRODUCT_BUTTON_NAME]
  return button and button.elem_value --[[@as string|nil]]
end

-- Whether the recipe makes several things and the player has picked none of them.
---@param frame LuaGuiElement  our window
---@param recipe_name string
---@return boolean
local function lacks_product(frame, recipe_name)
  return recipes.product_choice(recipe_name) ~= nil and picked_product(frame) == nil
end

-- Put in the row under the recipe the picker of the product, with the product to start with picked, for a recipe picked that
-- makes several (see `recipes.product_choice`); leave the row empty and out of sight for any other.
---@param frame LuaGuiElement  our window
local function show_product_picker(frame)
  local row = frame[PRODUCT_ROW_NAME]
  row.clear()
  local recipe_name = picked_name(frame)
  local choice = recipe_name and recipes.product_choice(recipe_name)
  row.visible = choice ~= nil
  if not choice then
    return
  end
  row.add{type = "label", caption = messages.product_label()}
  local button = row.add{
    type = "choose-elem-button",
    name = PRODUCT_BUTTON_NAME,
    elem_type = choice.type,
    elem_filters = {{filter = "name", name = choice.names}},
  }
  button.elem_value = choice.default
end

-- What the player chose in each option, by the id of the option: the id of the choice of a drop-down, the order of the things of a list. It is kept between
-- openings of the window, for each player, in the saved game (`storage`), so that the options stay as they were left.
---@param player LuaPlayer
---@return table<string, string|string[]>
local function saved_choices(player)
  storage.option_choices = storage.option_choices or {}
  storage.option_choices[player.index] = storage.option_choices[player.index] or {}
  return storage.option_choices[player.index]
end

-- What the window shows as chosen in an option, from its element: the id of the choice of a drop-down, the order of a list (which its flow keeps in its tags),
-- the things checked of a row of checkboxes (in the order of the option; none checked is an empty list), the name of what a button has picked (nil when it
-- has none).
---@param option bpgen.Option
---@param element LuaGuiElement  the drop-down, the button, or the flow of the list or of the checkboxes
---@return string|string[]|nil
local function chosen_of(option, element)
  if option.ranking then
    return element.tags.order --[[@as string[] ]]
  end
  if option.elem then
    return element.elem_value --[[@as string|nil]]
  end
  if option.checks then
    local checked = {}
    for _, thing in ipairs(option.checks) do
      if element[CHECK_PREFIX .. option.id .. "/" .. thing].state then
        checked[#checked + 1] = thing
      end
    end
    return checked
  end
  return option.choices[element.selected_index].id
end

-- What the window shows as chosen in each option, by the id of the option (see `chosen_of`); an option with nothing picked is not in it.
---@param frame LuaGuiElement  our window
---@return table<string, string|string[]>
local function chosen_in(frame)
  local chosen = {}
  for _, option in ipairs(options.list) do
    chosen[option.id] = chosen_of(option, frame[OPTION_PREFIX .. option.id])
  end
  return chosen
end

-- What the generator is given for what the window has chosen and for the mod settings of the player: the policies of the choices and of the settings (see
-- scripts/options.lua).
---@param frame LuaGuiElement  our window
---@param player LuaPlayer  whose mod settings are read
---@return bpgen.GenerateOptions
local function generator_options(frame, player)
  local player_settings = settings.get_player_settings(player)
  return {policies = options.all_policies(chosen_in(frame), function(name) return player_settings[name].value end)}
end

-- Put in the flow of a list one row for each thing, in `order`: its place, its words, and the buttons that move it up and down (the first has none to go up, the
-- last none to go down). The rows are those of a table of three columns, so that the words, the Up buttons and the Down buttons each stand in a column of their
-- own, which does not change width when the order does. The order is kept in the tags of the flow.
---@param flow LuaGuiElement  the flow of the list, named by the option
---@param option bpgen.Option
---@param order string[]
local function show_ranking(flow, option, order)
  flow.clear()
  flow.tags = {order = order}
  local rows = flow.add{type = "table", column_count = 3}
  for index, thing in ipairs(order) do
    rows.add{type = "label", caption = messages.option_place(option.id, thing, index)}
    local stem = RANK_PREFIX .. option.id .. "/" .. thing .. "/"
    rows.add{type = "button", name = stem .. "up", caption = messages.option_move_up(), enabled = index > 1}
    rows.add{type = "button", name = stem .. "down", caption = messages.option_move_down(), enabled = index < #order}
  end
end

-- Add the drop-down of an option, with the choice the player left it at.
---@param frame LuaGuiElement  our window
---@param option bpgen.Option
---@param saved string|nil
local function add_dropdown(frame, option, saved)
  local items = {}
  for index, choice in ipairs(option.choices) do
    items[index] = messages.option_choice(option.id, choice.id)
  end
  local _, selected = options.choice_of(option, saved)
  frame.add{type = "drop-down", name = OPTION_PREFIX .. option.id, items = items, selected_index = selected}
end

-- Add the list of an option, in the order the player left it in.
---@param frame LuaGuiElement  our window
---@param option bpgen.Option
---@param saved string[]|nil
local function add_ranking(frame, option, saved)
  local flow = frame.add{type = "flow", name = OPTION_PREFIX .. option.id, direction = "vertical"}
  show_ranking(flow, option, options.order_of(option, saved))
end

-- Add the row of checkboxes of an option, with the ones the player left checked (all of them the first time).
---@param frame LuaGuiElement  our window
---@param option bpgen.Option
---@param saved string[]|nil
local function add_checks(frame, option, saved)
  local flow = frame.add{type = "flow", name = OPTION_PREFIX .. option.id, direction = "horizontal"}
  local checked = {}
  for _, thing in ipairs(options.checked_of(option, saved)) do
    checked[thing] = true
  end
  for _, thing in ipairs(option.checks) do
    flow.add{
      type = "checkbox", name = CHECK_PREFIX .. option.id .. "/" .. thing, caption = messages.option_choice(option.id, thing), state = checked[thing] == true,
    }
  end
end

-- Add the button of an option that picks an item, with what the player left it at (empty the first time, and when what was picked is not in the game any more).
---@param frame LuaGuiElement  our window
---@param option bpgen.Option
---@param saved string|nil
local function add_picker(frame, option, saved)
  local button = frame.add{type = "choose-elem-button", name = OPTION_PREFIX .. option.id, elem_type = option.elem, elem_filters = option.elem_filters}
  if saved and prototypes[option.elem][saved] then
    button.elem_value = saved
  end
end

-- Add the element of each option, as the player left it.
---@param frame LuaGuiElement  our window
---@param player LuaPlayer
local function add_options(frame, player)
  local saved = saved_choices(player)
  for _, option in ipairs(options.list) do
    frame.add{type = "label", name = CAPTION_PREFIX .. option.id, caption = messages.option_label(option.id)}
    if option.ranking then
      add_ranking(frame, option, saved[option.id] --[[@as string[]|nil]])
    elseif option.checks then
      add_checks(frame, option, saved[option.id] --[[@as string[]|nil]])
    elseif option.elem then
      add_picker(frame, option, saved[option.id] --[[@as string|nil]])
    else
      add_dropdown(frame, option, saved[option.id] --[[@as string|nil]])
    end
  end
end

-- Show the options that go with the kind of product the picked recipe makes (an item or a fluid: the chest for an item, the tank for a fluid) and hide the ones
-- that go with the other kind, with their words. An option for every kind is always shown; with no recipe picked the others are hidden. What a hidden option
-- holds is kept, and ignored by a blueprint of the other kind.
---@param frame LuaGuiElement  our window
local function show_options_for(frame)
  local recipe_name = picked_name(frame)
  local kind = recipe_name and recipes.product_kind(recipe_name)
  for _, option in ipairs(options.list) do
    local shown = option.product == nil or option.product == kind
    frame[CAPTION_PREFIX .. option.id].visible = shown
    frame[OPTION_PREFIX .. option.id].visible = shown
  end
end

-- Show, under the rate field, the most one blueprint of the picked recipe can make
-- per minute (or why that cannot be made). The text is read from the game's
-- data each time, so it follows the belt, inserters and recipe in the current game,
-- and the options chosen and the mod settings of the player.
---@param frame LuaGuiElement  our window
---@param player LuaPlayer  who has it open: the force it is for, and the settings it is read with
local function update_max_rate(frame, player)
  local recipe_name = picked_name(frame) -- nil if nothing picked
  local label = frame[MAX_RATE_LABEL_NAME]
  if not recipe_name then
    label.caption = messages.max_rate_no_pick()
  elseif lacks_product(frame, recipe_name) then
    label.caption = messages.max_rate_no_product()
  else
    label.caption = generator.max_rate_message(recipe_name, player.force, picked_product(frame), generator_options(frame, player))
  end
end

-- Build the window. Everything the player can type or pick is a child of
-- `frame` (the picker of the product in a row of its own), so Generate can find it
-- again by name later. That means the GUI itself remembers its state while it is open;
-- only the choices of the options are kept between openings, in `storage` (`saved_choices`).
---@param player LuaPlayer
local function open_window(player)
  close_window(player) -- never end up with two windows

  local frame = player.gui.screen.add{
    type = "frame",
    name = FRAME_NAME,
    caption = messages.window_title(),
    direction = "vertical",
  }
  frame.auto_center = true

  -- The recipe is picked in the game's own picker of recipes, so the icons are the ones of the player's crafting menu. It offers the
  -- recipes that make what the recipes the force has unlocked make (the list is read each time the window opens, so new
  -- research shows up the next time); a filter cannot name a recipe, so the picker also has other recipes of the same products,
  -- which are answered with the message under the rate field, as is a recipe that cannot be made for another reason.
  -- The recipes whose machines the force cannot build are left out too, by what the player's mod setting says is unlocked (the window's other options do
  -- not change which machines a force can build, and are not in the window yet).
  local player_settings = settings.get_player_settings(player)
  local on_offer = {policies = options.setting_policies(function(name) return player_settings[name].value end)}
  frame.add{type = "label", caption = messages.recipe_label()}
  local recipe_button = frame.add{
    type = "choose-elem-button",
    name = RECIPE_BUTTON_NAME,
    elem_type = "recipe",
    elem_filters = generator.picker_filters(player.force, on_offer),
  }
  -- The player can still change or clear it. The default only shows when it is on offer.
  for _, name in ipairs(generator.recipes_on_offer(player.force, on_offer)) do
    if name == config.default_recipe then
      recipe_button.elem_value = name
    end
  end
  frame.add{type = "flow", name = PRODUCT_ROW_NAME, direction = "vertical"}
  show_product_picker(frame)

  frame.add{type = "label", caption = messages.rate_label()}
  frame.add{type = "label", name = MAX_RATE_LABEL_NAME}
  frame.add{
    type = "textfield",
    name = RATE_FIELD_NAME,
    text = "60",
    numeric = true,
    allow_decimal = true,
  }

  add_options(frame, player)
  show_options_for(frame)
  update_max_rate(frame, player)

  local buttons = frame.add{type = "flow", direction = "horizontal"}
  buttons.add{type = "button", name = CLOSE_BUTTON_NAME, caption = messages.close()}
  buttons.add{type = "button", name = GENERATE_BUTTON_NAME, caption = messages.generate()}

  -- Makes the Esc and E keys close our window (this raises on_gui_closed).
  player.opened = frame
end

-- Read what the player entered, generate the blueprint and put it on their cursor.
---@param player LuaPlayer
local function generate_blueprint(player)
  local frame = player.gui.screen[FRAME_NAME]
  if not frame then
    return
  end

  local recipe_name = picked_name(frame)              -- nil if nothing picked
  local rate = tonumber(frame[RATE_FIELD_NAME].text) -- nil if the box is empty

  if not recipe_name then
    player.print(messages.no_pick())
    return
  end
  if lacks_product(frame, recipe_name) then
    player.print(messages.no_product())
    return
  end
  if not rate or rate <= 0 then
    player.print(messages.bad_rate())
    return
  end

  -- Generate first, so a failure leaves the player's cursor untouched.
  local result, error_message = generator.generate(recipe_name, rate, player.force, picked_product(frame), generator_options(frame, player))
  if not result then
    player.print(error_message)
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

  cursor.set_blueprint_entities(result.entities)
  cursor.blueprint_description = result.description

  close_window(player)
  if settings.get_player_settings(player)[options.LOG_SETTING].value then
    player.print(result.message)
  end
end

-- The shortcut-bar button was clicked: open the window, or close it if open.
---@param event EventData.on_lua_shortcut
function gui.on_shortcut(event)
  if event.prototype_name ~= SHORTCUT_NAME then
    return -- some other mod's shortcut
  end
  local player = game.get_player(event.player_index)
  if not player then
    return
  end

  if player.gui.screen[FRAME_NAME] then
    close_window(player)
    return
  end
  local missing = shortcut.missing_for(player) -- the game greys the shortcut out when something is missing; this is for the second before it does
  if #missing > 0 then
    player.print(messages.basics_missing(missing))
    return
  end
  open_window(player)
end

-- The option that is a list and has that id, or nil.
---@param id string
---@return bpgen.Option|nil
local function ranked_option(id)
  for _, option in ipairs(options.list) do
    if option.id == id and option.ranking then
      return option
    end
  end
  return nil
end

-- The flow of the list a button is in (the button stands in the table of its rows) and our window that holds it, or nil for a button that is not in our window.
---@param button LuaGuiElement
---@return LuaGuiElement|nil flow
---@return LuaGuiElement|nil frame
local function ranking_flow_of(button)
  local flow = button.parent and button.parent.parent
  local frame = flow and flow.parent
  if frame and frame.name == FRAME_NAME then
    return flow, frame
  end
  return nil
end

-- What a button that moves a thing of a list is for: the option, the thing, which way (-1 up, 1 down), the flow of the list and our window; nil for any other
-- button. The button stands in the table of the rows of the list, in the flow of the list, which stands in the window.
---@param button LuaGuiElement
---@return bpgen.Option|nil option
---@return string|nil thing
---@return integer|nil offset
---@return LuaGuiElement|nil flow
---@return LuaGuiElement|nil frame
local function ranking_move_of(button)
  local option_id, thing, way = button.name:sub(#RANK_PREFIX + 1):match("^([^/]+)/([^/]+)/(%a+)$")
  local option = option_id and ranked_option(option_id)
  local flow, frame = ranking_flow_of(button)
  if not (option and flow) then
    return nil
  end
  return option, thing, way == "up" and -1 or 1, flow, frame
end

-- The player pressed a button that moves a thing of a list up or down: put it one place on in the list, keep the order for the next time the window opens, and
-- show the maximum rate it gives.
---@param player LuaPlayer
---@param button LuaGuiElement
local function move_in_ranking(player, button)
  local option, thing, offset, flow, frame = ranking_move_of(button)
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
  update_max_rate(frame, player)
end

-- Any GUI button anywhere was clicked. Only react to our own buttons.
---@param event EventData.on_gui_click
function gui.on_click(event)
  local name = event.element.name
  local player = game.get_player(event.player_index)
  if not player then
    return
  end

  if name == GENERATE_BUTTON_NAME then
    generate_blueprint(player)
  elseif name == CLOSE_BUTTON_NAME then
    close_window(player)
  elseif name:sub(1, #RANK_PREFIX) == RANK_PREFIX then
    move_in_ranking(player, event.element)
  end
end

-- Our window, when the element is one of its two pickers (the one of the product stands in a row of its own), else nil.
---@param element LuaGuiElement
---@return LuaGuiElement|nil
local function window_of_picker(element)
  local parent = element.parent
  if element.name == PRODUCT_BUTTON_NAME then
    parent = parent and parent.parent
  elseif element.name ~= RECIPE_BUTTON_NAME then
    return nil
  end
  return parent and parent.name == FRAME_NAME and parent or nil
end

-- Keep what the window shows as chosen in every option for the next time it opens (what is not chosen in an option, as with a button left empty, is kept as
-- that), and show the maximum rate it gives.
---@param player LuaPlayer
---@param frame LuaGuiElement  our window
local function keep_chosen(player, frame)
  local saved, chosen = saved_choices(player), chosen_in(frame)
  for _, option in ipairs(options.list) do
    saved[option.id] = chosen[option.id]
  end
  update_max_rate(frame, player)
end

-- Our window, when the element is the button of an option that picks an item, which stands in it, else nil.
---@param element LuaGuiElement
---@return LuaGuiElement|nil
local function window_of_option_button(element)
  local frame = element.parent
  local ours = frame and frame.name == FRAME_NAME and element.name:sub(1, #OPTION_PREFIX) == OPTION_PREFIX
  return ours and frame or nil
end

-- The player picked another recipe or product, or cleared it: show the picker of the product that goes with the recipe, and the maximum rate. Or the player
-- picked another item in the button of an option, or cleared it: keep it for the next time the window opens.
---@param event EventData.on_gui_elem_changed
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
  update_max_rate(frame, player)
end

-- The player chose another choice in the drop-down of an option: keep it for the next time the window opens, and show the maximum rate it gives.
---@param event EventData.on_gui_selection_state_changed
function gui.on_selection_changed(event)
  local element, player = event.element, game.get_player(event.player_index)
  local frame = element.parent
  local ours = frame and frame.name == FRAME_NAME and element.name:sub(1, #OPTION_PREFIX) == OPTION_PREFIX
  if not (player and ours) then
    return -- some other mod's drop-down
  end
  keep_chosen(player, frame --[[@as LuaGuiElement]])
end

-- The player checked or unchecked a checkbox of an option: keep what is checked for the next time the window opens, and show the maximum rate it gives. A
-- checkbox stands in the flow of its row, which stands in our window.
---@param event EventData.on_gui_checked_state_changed
function gui.on_checked_state_changed(event)
  local element, player = event.element, game.get_player(event.player_index)
  local row = element.parent
  local frame = row and row.parent
  local ours = frame and frame.name == FRAME_NAME and element.name:sub(1, #CHECK_PREFIX) == CHECK_PREFIX
  if not (player and ours) then
    return -- some other mod's checkbox
  end
  keep_chosen(player, frame --[[@as LuaGuiElement]])
end

-- The player pressed Esc or E while our window was open.
---@param event EventData.on_gui_closed
function gui.on_closed(event)
  local element = event.element
  if element and element.valid and element.name == FRAME_NAME then
    element.destroy()
  end
end

return gui
