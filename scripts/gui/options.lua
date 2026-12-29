-- scripts/gui/options.lua
-- The options of the window (scripts/core/options.lua): building the element of each, reading what the player chose in them, keeping the choices between openings of
-- the window, showing the ones that go with the kind of product the recipe picked makes, and opening and closing the sections that hold some of them. Split from
-- scripts/gui.lua, which keeps the window and its events. Everything here runs in event handlers, never while control.lua is first loading.

local messages_options = require("scripts.messages.options")
local options = require("scripts.core.options")

local gui_options = {}

-- Names of the elements of the options, written once so a typo can't hide in a string (see scripts/gui.lua for the others).
local OPTION_PREFIX = "blueprint-generation-option-" -- the drop-down of an option (scripts/core/options.lua), or the list or the row of checkboxes of one, is named by it and the id of the option
local ROW_PREFIX = "blueprint-generation-row-" -- the row of an option, which holds its words, its element and its "(i)": this and the id of the option, so that all of it can be hidden at once
local INFO_PREFIX = "blueprint-generation-info-" -- the information icon of a row, whose tooltip says more than the row's few words: this and the id of the option (or "rate")
local INFO_SPRITE = "info" -- the base game's information icon, a sprite prototype of its own (the blue "i")
local CHECK_PREFIX = "blueprint-generation-check-" -- a checkbox of a row of them: this, the id of the option and the thing, with "/" between
local RANK_PREFIX = "blueprint-generation-rank-" -- a button that moves a thing of a list: this, the id of the option, the thing and "up" or "down", with "/" between
local TOGGLE_PREFIX = "blueprint-generation-toggle-" -- the button that opens and closes a section of options (see `bpgen.Option.section`): this and the id of the section
local SECTION_PREFIX = "blueprint-generation-section-" -- the flow of the options of a section, which its button shows and hides: this and the id of the section

-- How wide the words at the left of a row are (so that what follows them starts in the same column in every row), and the size of the small buttons that move a thing
-- of a list.
local LABEL_WIDTH = 64
local MOVE_BUTTON_WIDTH, MOVE_BUTTON_HEIGHT = 28, 24

gui_options.OPTION_PREFIX, gui_options.CHECK_PREFIX, gui_options.RANK_PREFIX = OPTION_PREFIX, CHECK_PREFIX, RANK_PREFIX
gui_options.TOGGLE_PREFIX, gui_options.SECTION_PREFIX, gui_options.INFO_PREFIX = TOGGLE_PREFIX, SECTION_PREFIX, INFO_PREFIX
gui_options.LABEL_WIDTH, gui_options.INFO_SPRITE = LABEL_WIDTH, INFO_SPRITE

-- What the player chose in each option, by the id of the option: the id of the choice of a drop-down, the order of the things of a list. It is kept between
-- openings of the window, for each player, in the saved game (`storage`), so that the options stay as they were left.
---@param player LuaPlayer
---@return table<string, string|string[]>
function gui_options.saved_choices(player)
  storage.option_choices = storage.option_choices or {}
  storage.option_choices[player.index] = storage.option_choices[player.index] or {}
  return storage.option_choices[player.index]
end

-- The things checked of a row of checkboxes, in the order of the option. A checkbox that is not shown is a thing the force has not unlocked (see
-- `bpgen.Option.check_shown`): for the generator (`for_saving` false) it does not count, so that a thing that is not there is not allowed, and a row with no
-- checkbox shown is as it is by default, all checked. To be kept for the next opening of the window (`for_saving`) every checkbox counts, a hidden one as it was
-- left, so that a thing unlocked later is as the player would have had it.
---@param option bpgen.Option
---@param row LuaGuiElement  the flow of the checkboxes
---@param for_saving boolean
---@return string[]
local function checked_of_row(option, row, for_saving)
  local checked, offered = {}, 0
  local checks = assert(option.checks, "gui_options: an option of checkboxes has its things")
  for _, thing in ipairs(checks) do
    local box = row[CHECK_PREFIX .. option.id .. "/" .. thing]
    if for_saving or box.visible then
      offered = offered + 1
      if box.state then
        checked[#checked + 1] = thing
      end
    end
  end
  return offered > 0 and checked or {table.unpack(checks)}
end

-- What the window shows as chosen in an option, from its element: the id of the choice of a drop-down, the order of a list (which its flow keeps in its tags),
-- the things checked of a row of checkboxes (see `checked_of_row`; none checked is an empty list), the name of what a button has picked (nil when it has none).
---@param option bpgen.Option
---@param element LuaGuiElement  the drop-down, the button, or the flow of the list or of the checkboxes
---@param for_saving boolean
---@return string|string[]|nil
local function chosen_of(option, element, for_saving)
  if option.ranking then
    return element.tags.order --[[@as string[] ]]
  end
  if option.elem then
    return element.elem_value --[[@as string|nil]]
  end
  if option.checks then
    return checked_of_row(option, element, for_saving)
  end
  local choices = assert(option.choices, "gui_options: a drop-down option has its choices")
  return assert(choices[element.selected_index], "gui_options: the drop-down of " .. option.id .. " has no choice selected").id
end

-- The element that the row of an option stands in: the flow of its section, or the window itself for an option that is in no section.
---@param frame LuaGuiElement  our window
---@param option bpgen.Option
---@return LuaGuiElement
local function holder_of(frame, option)
  return option.section and frame[SECTION_PREFIX .. option.section] or frame
end

-- The row of an option: the flow that holds its words, its element and its "(i)".
---@param frame LuaGuiElement  our window
---@param option bpgen.Option
---@return LuaGuiElement
local function row_of(frame, option)
  return holder_of(frame, option)[ROW_PREFIX .. option.id]
end

-- What the window shows as chosen in each option, by the id of the option (see `chosen_of`); an option with nothing picked is not in it.
---@param frame LuaGuiElement  our window
---@param for_saving boolean
---@return table<string, string|string[]>
local function read_choices(frame, for_saving)
  local chosen = {}
  for _, option in ipairs(options.list) do
    chosen[option.id] = chosen_of(option, row_of(frame, option)[OPTION_PREFIX .. option.id], for_saving)
  end
  return chosen
end

-- What the window shows as chosen in each option, for the generator: the things the force has not unlocked are not counted as checked.
---@param frame LuaGuiElement  our window
---@return table<string, string|string[]>
function gui_options.chosen_in(frame)
  return read_choices(frame, false)
end

-- What the window shows as chosen in each option, to be kept for the next time it opens: every checkbox counts, the hidden ones as they were left.
---@param frame LuaGuiElement  our window
---@return table<string, string|string[]>
function gui_options.kept_in(frame)
  return read_choices(frame, true)
end

-- Add a small button that moves a thing of a list, as wide as its one sign, in the table of the rows.
---@param rows LuaGuiElement  the table of the list
---@param name string
---@param caption LocalisedString
---@param enabled boolean
local function add_move_button(rows, name, caption, enabled)
  local button = rows.add{type = "button", name = name, caption = caption, enabled = enabled}
  button.style.width, button.style.height, button.style.padding = MOVE_BUTTON_WIDTH, MOVE_BUTTON_HEIGHT, 0
end

-- Put in the flow of a list one row for each thing, in `order`: its place and its words, and the small buttons that move it up and down, "^" and "v" (the first has
-- none to go up, the last none to go down). The rows are those of a table of three columns, so that the words, the Up buttons and the Down buttons each stand in a
-- column of their own, which does not change width when the order does. The order is kept in the tags of the flow.
---@param flow LuaGuiElement  the flow of the list, named by the option
---@param option bpgen.Option
---@param order string[]
function gui_options.show_ranking(flow, option, order)
  flow.clear()
  flow.tags = {order = order}
  local rows = flow.add{type = "table", column_count = 3}
  for index, thing in ipairs(order) do
    rows.add{type = "label", caption = messages_options.option_place(option.id, thing, index)}.style.minimal_width = LABEL_WIDTH
    local stem = RANK_PREFIX .. option.id .. "/" .. thing .. "/"
    add_move_button(rows, stem .. "up", messages_options.option_move_up(), index > 1)
    add_move_button(rows, stem .. "down", messages_options.option_move_down(), index < #order)
  end
end

-- Add the drop-down of an option, with the choice the player left it at.
---@param holder LuaGuiElement  the window, or the flow of the section of the option
---@param option bpgen.Option
---@param saved string|nil
local function add_dropdown(holder, option, saved)
  local items = {}
  for index, choice in ipairs(assert(option.choices, "gui_options: a drop-down option has its choices")) do
    items[index] = messages_options.option_choice(option.id, choice.id)
  end
  local _, selected = options.choice_of(option, saved)
  holder.add{type = "drop-down", name = OPTION_PREFIX .. option.id, items = items, selected_index = selected}
end

-- Add the list of an option, in the order the player left it in.
---@param holder LuaGuiElement  the window, or the flow of the section of the option
---@param option bpgen.Option
---@param saved string[]|nil
local function add_ranking(holder, option, saved)
  local flow = holder.add{type = "flow", name = OPTION_PREFIX .. option.id, direction = "vertical"}
  gui_options.show_ranking(flow, option, options.order_of(option, saved))
end

-- Add the row of checkboxes of an option, with the ones the player left checked (all of them the first time). A checkbox of a thing the force has not unlocked is
-- added out of sight (see `bpgen.Option.check_shown`).
---@param holder LuaGuiElement  the window, or the flow of the section of the option
---@param option bpgen.Option
---@param saved string[]|nil
---@param unlocked bpgen.Unlocked
local function add_checks(holder, option, saved, unlocked)
  local flow = holder.add{type = "flow", name = OPTION_PREFIX .. option.id, direction = "horizontal"}
  local checked = {}
  for _, thing in ipairs(options.checked_of(option, saved)) do
    checked[thing] = true
  end
  for _, thing in ipairs(assert(option.checks, "gui_options: an option of checkboxes has its things")) do
    flow.add{
      type = "checkbox", name = CHECK_PREFIX .. option.id .. "/" .. thing, caption = messages_options.option_choice(option.id, thing), state = checked[thing] == true,
      visible = option.check_shown == nil or option.check_shown(thing, unlocked),
    }
  end
end

-- Add the button of an option that picks an item, with what the player left it at (empty the first time, and when what was picked is not in the game any more).
---@param holder LuaGuiElement  the window, or the flow of the section of the option
---@param option bpgen.Option
---@param saved string|nil
local function add_picker(holder, option, saved)
  local button = holder.add{type = "choose-elem-button", name = OPTION_PREFIX .. option.id, elem_type = option.elem, elem_filters = option.elem_filters}
  if saved and prototypes[option.elem][saved] then
    button.elem_value = saved
  end
end

-- The flow of a section of options, with its button added before it the first time it is asked for: the button shows the words of the section, and the flow holds
-- its options, out of sight until the button is pressed. The button is out of sight too while the force has not unlocked what the section is for (see
-- `options.section_shown`).
---@param frame LuaGuiElement  our window
---@param section_id string
---@param unlocked bpgen.Unlocked
---@return LuaGuiElement
local function section_flow(frame, section_id, unlocked)
  local flow = frame[SECTION_PREFIX .. section_id]
  if flow then
    return flow
  end
  frame.add{
    type = "button", name = TOGGLE_PREFIX .. section_id, caption = messages_options.section_toggle(section_id, false), visible = options.section_shown(section_id, unlocked),
  }
  return frame.add{type = "flow", name = SECTION_PREFIX .. section_id, direction = "vertical", visible = false}
end

-- Add the words at the left of a row, a few of them, as wide as the words of every other row so that what follows them starts in the same column.
---@param parent LuaGuiElement
---@param caption LocalisedString
function gui_options.add_label(parent, caption)
  parent.add{type = "label", caption = caption}.style.minimal_width = LABEL_WIDTH
end

-- Add the base game's information icon (the blue "i", the sprite `info`) at the end of a row, whose tooltip says more than the row's few words (`tooltip-<id>` in the
-- locale).
---@param parent LuaGuiElement
---@param id string  of an option, or "rate"
function gui_options.add_info(parent, id)
  parent.add{type = "sprite", name = INFO_PREFIX .. id, sprite = INFO_SPRITE, tooltip = messages_options.tooltip(id)}
end

-- Add the element of an option to its row, as the player left it.
---@param row LuaGuiElement  the row of the option, or what it holds
---@param option bpgen.Option
---@param saved string|string[]|nil
---@param unlocked bpgen.Unlocked
local function add_element(row, option, saved, unlocked)
  if option.ranking then
    add_ranking(row, option, saved --[[@as string[]|nil]])
  elseif option.checks then
    add_checks(row, option, saved --[[@as string[]|nil]], unlocked)
  elseif option.elem then
    add_picker(row, option, saved --[[@as string|nil]])
  else
    add_dropdown(row, option, saved --[[@as string|nil]])
  end
end

-- Add the row of an option: its few words at the left, its element, and its "(i)" at the right, all in one row. A list of things the player puts in order is the
-- exception: its words and "(i)" are a row of their own, with the list under them, whose rows have each thing and its buttons side by side.
---@param holder LuaGuiElement  the window, or the flow of the section of the option
---@param option bpgen.Option
---@param saved string|string[]|nil
---@param unlocked bpgen.Unlocked
local function add_row(holder, option, saved, unlocked)
  local row = holder.add{type = "flow", name = ROW_PREFIX .. option.id, direction = option.ranking and "vertical" or "horizontal"}
  row.style.vertical_align = "center"
  if option.ranking then
    local header = row.add{type = "flow", direction = "horizontal"}
    gui_options.add_label(header, messages_options.option_label(option.id))
    gui_options.add_info(header, option.id)
    add_element(row, option, saved, unlocked)
  else
    gui_options.add_label(row, messages_options.option_label(option.id))
    add_element(row, option, saved, unlocked)
    gui_options.add_info(row, option.id)
  end
end

-- Add the row of each option, as the player left it, each in the flow of its section when it has one.
---@param frame LuaGuiElement  our window
---@param player LuaPlayer
---@param unlocked bpgen.Unlocked  what the player's force has unlocked, which decides what is shown
function gui_options.add_all(frame, player, unlocked)
  local saved = gui_options.saved_choices(player)
  for _, option in ipairs(options.list) do
    add_row(option.section and section_flow(frame, option.section, unlocked) or frame, option, saved[option.id], unlocked)
  end
end

-- Show the options that go with the kind of product the picked recipe makes (an item or a fluid: the chest for an item, the tank for a fluid) and hide the ones
-- that go with the other kind, each with its whole row. An option for every kind is always shown; with no recipe picked (`kind` is nil) the others are hidden.
-- What a hidden option holds is kept, and ignored by a blueprint of the other kind.
---@param frame LuaGuiElement  our window
---@param kind "item"|"fluid"|nil  of the product of the recipe picked
function gui_options.show_for(frame, kind)
  for _, option in ipairs(options.list) do
    row_of(frame, option).visible = option.product == nil or option.product == kind
  end
end

-- The sections of the window that are open now, by their id, for the window to keep (see `gui_options.open_again`).
---@param frame LuaGuiElement  our window
---@return table<string, true>
function gui_options.open_sections(frame)
  local open = {}
  for _, option in ipairs(options.list) do
    local flow = option.section and frame[SECTION_PREFIX .. option.section]
    if flow and flow.visible then
      open[option.section] = true
    end
  end
  return open
end

-- Open the sections of a window just built that were open when it was last closed. A section that is no longer there, or whose button is out of sight (what it is for
-- is not unlocked), stays closed.
---@param frame LuaGuiElement  our window
---@param open table<string, true>
function gui_options.open_again(frame, open)
  for section_id in pairs(open) do
    local button = frame[TOGGLE_PREFIX .. section_id]
    if button and button.visible then
      gui_options.toggle_section(frame, section_id)
    end
  end
end

-- Show the options of a section if they are out of sight and hide them if they are shown, with the sign on its button to match.
---@param frame LuaGuiElement  our window
---@param section_id string
function gui_options.toggle_section(frame, section_id)
  local flow = frame[SECTION_PREFIX .. section_id]
  flow.visible = not flow.visible
  frame[TOGGLE_PREFIX .. section_id].caption = messages_options.section_toggle(section_id, flow.visible)
end

return gui_options
