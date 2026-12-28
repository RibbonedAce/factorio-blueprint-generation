-- scripts/gui_preview.lua
-- The preview panel of the window, which stands to the right of the main panel and is always there while the window is open: a square view, a camera that shows the
-- blueprint built on a surface of the player's own (scripts/preview.lua), and under it, at the right, the Refresh button that makes the blueprint again with what the
-- main panel says and shows it. The button is in the panel of the preview, apart from the Generate button, which puts the blueprint on the cursor. Until the first
-- Refresh the view says to press it, and when what the main panel asks for cannot be made it says why. Split from scripts/gui.lua, which keeps the window and its
-- events. Everything here runs in event handlers, never while control.lua is first loading.

local messages = require("scripts.messages")
local preview = require("scripts.preview")

local gui_preview = {}

local PANEL_NAME = "blueprint-generation-preview-panel"
local VIEW_NAME = "blueprint-generation-preview-view" -- the square that holds the camera, the hint and the message, one of them in sight
local CAMERA_NAME = "blueprint-generation-preview-camera"
local HINT_NAME = "blueprint-generation-preview-hint"
local MESSAGE_NAME = "blueprint-generation-preview-message"
local VIEW_SIZE = 400 -- pixels, wide and high

gui_preview.REFRESH_NAME = "blueprint-generation-refresh"
gui_preview.PANEL_NAME = PANEL_NAME

-- Add the preview panel to the window: the view, with the camera out of sight and the hint in sight, and the row of the Refresh button, at the right.
---@param frame LuaGuiElement  our window
function gui_preview.add(frame)
  local panel = frame.add{type = "frame", name = PANEL_NAME, direction = "vertical", style = "inside_shallow_frame"}
  panel.style.padding = 8
  local view = panel.add{type = "flow", name = VIEW_NAME, direction = "vertical"}
  view.style.width, view.style.height = VIEW_SIZE, VIEW_SIZE
  view.style.horizontal_align, view.style.vertical_align = "center", "center"
  local camera = view.add{type = "camera", name = CAMERA_NAME, position = {0, 0}, zoom = 1, visible = false}
  camera.style.width, camera.style.height = VIEW_SIZE, VIEW_SIZE
  view.add{type = "label", name = HINT_NAME, caption = messages.preview_hint()}
  local message = view.add{type = "label", name = MESSAGE_NAME, visible = false}
  message.style.single_line, message.style.maximal_width = false, VIEW_SIZE - 16 -- why a blueprint cannot be made wraps, and does not stretch the window

  local bottom = panel.add{type = "flow", direction = "horizontal"}
  bottom.add{type = "empty-widget"}.style.horizontally_stretchable = true -- pushes the button to the right
  bottom.add{type = "button", name = gui_preview.REFRESH_NAME, caption = messages.preview_refresh()}
end

-- The view of the panel of a window.
---@param frame LuaGuiElement  our window
---@return LuaGuiElement
local function view_of(frame)
  return frame[PANEL_NAME][VIEW_NAME]
end

-- Show a blueprint that was built: the camera looks at the surface it is on, at the middle of it, and is zoomed to fit it, and the hint and the message go.
---@param frame LuaGuiElement  our window
---@param built bpgen.PreviewBuilt
function gui_preview.show_built(frame, built)
  local view = view_of(frame)
  local position, zoom = preview.fit(built.box, VIEW_SIZE)
  local camera = view[CAMERA_NAME]
  camera.surface_index, camera.position, camera.zoom = built.surface_index, position, zoom
  camera.visible = true
  view[HINT_NAME].visible, view[MESSAGE_NAME].visible = false, false
end

-- Show why there is nothing to show: the camera and the hint go, and the message is the one the main panel gave.
---@param frame LuaGuiElement  our window
---@param caption LocalisedString
function gui_preview.show_message(frame, caption)
  local view = view_of(frame)
  view[CAMERA_NAME].visible, view[HINT_NAME].visible = false, false
  view[MESSAGE_NAME].caption, view[MESSAGE_NAME].visible = caption, true
end

return gui_preview
