-- scripts/gui_window.lua
-- Where the window of the mod and its two panels are, and which window is one this version of the mod built. Split from scripts/gui.lua, which builds the window and
-- handles its events. Everything here runs in event handlers, never while control.lua is first loading.

local gui_preview = require("scripts.gui_preview")

local gui_window = {}

gui_window.FRAME_NAME = "blueprint-generation-frame" -- the window: the main panel at the left and the preview panel (scripts/gui_preview.lua) at the right
gui_window.MAIN_NAME = "blueprint-generation-main" -- the main panel, the flow that holds the rows, the options and the buttons that act on them

-- The main panel of the window, which holds everything the player enters and the buttons that act on it.
---@param frame LuaGuiElement  our window
---@return LuaGuiElement
function gui_window.main_of(frame)
  return frame[gui_window.MAIN_NAME]
end

-- Whether a window is built as this version builds it, with the main panel and the preview panel. The saved game keeps the elements of a window, so one that an older
-- version left open is still there after a load, with its elements where the code no longer looks for them.
---@param frame LuaGuiElement  a window of ours
---@return boolean
function gui_window.is_current(frame)
  return frame[gui_window.MAIN_NAME] ~= nil and frame[gui_preview.PANEL_NAME] ~= nil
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
