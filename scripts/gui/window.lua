-- scripts/gui/window.lua
-- Where the window of the mod and its two panels are, and which window is one this version of the mod built. Split from scripts/gui.lua, which builds the window and
-- handles its events. Everything here runs in event handlers, never while control.lua is first loading.

-- A GUI element is indexed by the name of a child (`frame[NAME]`), which the game allows and the editor's declaration of `LuaGuiElement` does not.
---@diagnostic disable: undefined-field

local gui_window = {}

gui_window.FRAME_NAME = "blueprint-generation-frame" -- the window: the main panel at the left and the preview panel (scripts/gui/preview.lua) at the right
gui_window.MAIN_NAME = "blueprint-generation-main" -- the main panel, the flow that holds the rows, the options and the buttons that act on them

-- The layout of the window, kept in the tags of the frame when it is built: the number that tells a window of this version from one an older build left open in a
-- saved game. Raise it whenever an element that a handler looks up by name is moved, renamed or added (a window built before has none of it): a window with another
-- number, or none, is taken down and not read.
gui_window.LAYOUT = 1

-- The main panel of the window, which holds everything the player enters and the buttons that act on it.
---@param frame LuaGuiElement  our window
---@return LuaGuiElement
function gui_window.main_of(frame)
  return frame[gui_window.MAIN_NAME]
end

-- Whether a window is built as this version builds it (it has the layout number of `gui_window.LAYOUT`). The saved game keeps the elements of a window, so one that
-- an older build left open is still there after a load, with its elements where the code no longer looks for them.
---@param frame LuaGuiElement  a window of ours
---@return boolean
function gui_window.is_current(frame)
  return frame.tags.layout == gui_window.LAYOUT
end

-- Our window, when the element stands somewhere in it (in a row, in the flow of a section, in a table: the elements of the window are in rows), else nil: the
-- parents of the element are looked through up to the screen. A window of an older version (see `is_current`) is not one: what is pressed in it is left alone, and
-- the shortcut, Esc and the buttons that act on the window take it down.
---@param element LuaGuiElement
---@return LuaGuiElement|nil
function gui_window.window_above(element)
  local holder = element.parent
  while holder and holder.name ~= gui_window.FRAME_NAME do
    holder = holder.parent
  end
  return holder and gui_window.is_current(holder) and holder or nil
end

-- The window of the player, when there is one built as this version builds it. One of an older version is taken down, with nothing of it kept, and nil is given.
---@param player LuaPlayer
---@return LuaGuiElement|nil
function gui_window.window_of(player)
  local frame = player.gui.screen[gui_window.FRAME_NAME]
  if frame and not gui_window.is_current(frame) then
    frame.destroy()
    return nil
  end
  return frame
end

return gui_window
