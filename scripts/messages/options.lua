-- scripts/messages/options.lua
-- The words of the rows of the window that are the options (scripts/core/options.lua) and of the information icon at the end of a row: the words at the left of a row, the
-- choices and things of an option, the sign of a section's button, the buttons that move a thing of a list, and what the tooltip of the icon says. A few words
-- each, three at most: the longer explanation is the tooltip. Split from scripts/messages.lua, which holds the rest of what the player reads.

local messages_options = {}

-- A LocalisedString for a key of the [blueprint-generation] section of the locale file.
---@param key string
---@param ... LocalisedString|number|string  values for __1__, __2__ ... in the text
---@return LocalisedString
local function text(key, ...)
  return {"blueprint-generation." .. key, ...} --[[@as LocalisedString]]
end

-- What the information icon of a row of the window says when the mouse is on it: `tooltip-<id>` in the locale, the id of an option (see scripts/core/options.lua) or "rate".
---@param id string
---@return LocalisedString
function messages_options.tooltip(id)
  return text("tooltip-" .. id)
end

-- At the left of the row of an option (see scripts/core/options.lua), or above its list; its words are `option-<id>` in the locale, a few of them.
---@param option_id string
---@return LocalisedString
function messages_options.option_label(option_id)
  return text("option-" .. option_id)
end

-- The button that opens and closes a section of the window (see `bpgen.Option.section`): the words of the section (`section-<id>` in the locale) with a sign
-- before them that says what pressing it does, "[+]" to open it and "[-]" to close it.
---@param section_id string
---@param open boolean  whether the section is open now
---@return LocalisedString
function messages_options.section_toggle(section_id, open)
  return text(open and "section-toggle-open" or "section-toggle-closed", text("section-" .. section_id))
end

-- One thing of a list the player puts in order (see scripts/core/options.lua), with its place in it: "2. Speed"; its words are those of `messages_options.option_choice`.
---@param option_id string
---@param thing_id string
---@param place integer
---@return LocalisedString
function messages_options.option_place(option_id, thing_id, place)
  return {"", place .. ". ", text("option-" .. option_id .. "-" .. thing_id)} --[[@as LocalisedString]]
end

-- The buttons that move a thing of a list the player puts in order (see scripts/core/options.lua) up and down: "^" and "v".
---@return LocalisedString
function messages_options.option_move_up()
  return text("option-move-up")
end

---@return LocalisedString
function messages_options.option_move_down()
  return text("option-move-down")
end

-- One choice in the drop-down of an option, or one thing of its list or of its row of checkboxes; its words are `option-<id>-<choice>` in the locale.
---@param option_id string
---@param choice_id string
---@return LocalisedString
function messages_options.option_choice(option_id, choice_id)
  return text("option-" .. option_id .. "-" .. choice_id)
end

return messages_options
