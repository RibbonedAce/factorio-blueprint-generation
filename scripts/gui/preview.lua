-- scripts/gui/preview.lua
-- The preview panel of the window, which stands to the right of the main panel and is always there while the window is open: a view as big as the player's screen
-- allows, a camera that shows the blueprint built on a surface of the player's own (scripts/gui/surface.lua), and under it a row of buttons that move the camera (zoom in
-- and out, back to the fit, and four arrows: the game's camera takes no mouse) and, at the right, the Refresh button that makes the blueprint again with what the main
-- panel says and shows it. The button is in the panel of the preview, apart from the Generate button, which puts the blueprint on the cursor. Until the first Refresh the
-- view says to press it, and when what the main panel asks for cannot be made it says why. Split from scripts/gui.lua, which keeps the window and its events.
-- Everything here runs in event handlers, never while control.lua is first loading.

-- A GUI element is indexed by the name of a child (`frame[NAME]`), which the game allows and the editor's declaration of `LuaGuiElement` does not.
---@diagnostic disable: undefined-field

local messages = require("scripts.messages")
local preview = require("scripts.gui.surface")

local gui_preview = {}

local PANEL_NAME = "blueprint-generation-preview-panel"
local VIEW_NAME = "blueprint-generation-preview-view" -- the box that holds the camera, the hint and the message, one of them in sight
local CAMERA_NAME = "blueprint-generation-preview-camera"
local HINT_NAME = "blueprint-generation-preview-hint"
local MESSAGE_NAME = "blueprint-generation-preview-message"
local BOTTOM_NAME = "blueprint-generation-preview-bottom" -- the row under the view: the buttons of the camera and Refresh. Not named as a button of the camera: it gets clicks too
local CONTROL_PREFIX = "blueprint-generation-preview-control-" -- and the id of the button (`messages.PREVIEW_CONTROLS`)
local CONTROL_SIZE = 28 -- pixels, wide and high, of a button of the camera

-- What each button of the camera does: how far it comes in or goes out (1 or -1), or how far across and down it moves (-1, 0 or 1), or that it goes back to the fit.
local ZOOM_WAYS = {["zoom-in"] = 1, ["zoom-out"] = -1}
local MOVES = {left = {-1, 0}, right = {1, 0}, up = {0, -1}, down = {0, 1}}

gui_preview.REFRESH_NAME = "blueprint-generation-refresh"
gui_preview.AUTO_NAME = "blueprint-generation-preview-auto" -- the checkbox of the automatic refresh, at the left of the Refresh button
gui_preview.PANEL_NAME = PANEL_NAME
gui_preview.CONTROL_PREFIX = CONTROL_PREFIX

-- The view of the panel of a window.
---@param frame LuaGuiElement  our window
---@return LuaGuiElement
local function view_of(frame)
  return frame[PANEL_NAME][VIEW_NAME]
end

-- The buttons of the camera of a window, in the row they are in.
---@param frame LuaGuiElement  our window
---@return LuaGuiElement[]
local function controls_of(frame)
  local buttons = {}
  for _, id in ipairs(messages.PREVIEW_CONTROLS) do
    buttons[#buttons + 1] = frame[PANEL_NAME][BOTTOM_NAME][CONTROL_PREFIX .. id]
  end
  return buttons
end

-- Let the buttons of the camera be pressed, or not: there is nothing to move while the camera is out of sight.
---@param frame LuaGuiElement  our window
---@param enabled boolean
local function enable_controls(frame, enabled)
  for _, button in ipairs(controls_of(frame)) do
    button.enabled = enabled
  end
end

-- Add the row of buttons that move the camera, at the left, and the Refresh button at the right.
---@param panel LuaGuiElement
local function add_bottom_row(panel)
  local bottom = panel.add{type = "flow", name = BOTTOM_NAME, direction = "horizontal"}
  for _, id in ipairs(messages.PREVIEW_CONTROLS) do
    local button = bottom.add{
      type = "button", name = CONTROL_PREFIX .. id, caption = messages.preview_control(id), tooltip = messages.preview_control_tip(id), enabled = false,
    }
    button.style.width, button.style.height, button.style.padding = id == "fit" and 40 or CONTROL_SIZE, CONTROL_SIZE, 0
  end
  bottom.add{type = "empty-widget"}.style.horizontally_stretchable = true -- pushes the checkbox and the Refresh button to the right
  bottom.add{type = "checkbox", name = gui_preview.AUTO_NAME, caption = messages.preview_auto(), tooltip = messages.preview_auto_tip(), state = false}
  bottom.add{type = "button", name = gui_preview.REFRESH_NAME, caption = messages.preview_refresh()}
end

-- Whether the box at the left of Refresh is checked: the preview is made again after each change.
---@param frame LuaGuiElement  our window
---@return boolean
function gui_preview.auto_on(frame)
  return frame[PANEL_NAME][BOTTOM_NAME][gui_preview.AUTO_NAME].state
end

-- Check or uncheck the box of the automatic refresh, which does not refresh by itself: the caller does (as a click on the box does).
---@param frame LuaGuiElement  our window
---@param on boolean
function gui_preview.set_auto(frame, on)
  frame[PANEL_NAME][BOTTOM_NAME][gui_preview.AUTO_NAME].state = on
end

-- Add the preview panel to the window: the view, as big as the player's screen allows, with the camera out of sight and the hint in sight, and under it the row of the
-- buttons. The size of the view is kept in the tags of the camera, for the fit and the arrows.
---@param frame LuaGuiElement  our window
---@param player LuaPlayer  whose screen it is
function gui_preview.add(frame, player)
  local view = preview.view_for(player.display_resolution, player.display_scale)
  local panel = frame.add{type = "frame", name = PANEL_NAME, direction = "vertical", style = "inside_shallow_frame"}
  panel.style.padding = 8
  local holder = panel.add{type = "flow", name = VIEW_NAME, direction = "vertical"}
  holder.style.width, holder.style.height = view.width, view.height
  holder.style.horizontal_align, holder.style.vertical_align = "center", "center"
  local camera = holder.add{type = "camera", name = CAMERA_NAME, position = {0, 0}, zoom = 1, visible = false, tags = {view = view}}
  camera.style.width, camera.style.height = view.width, view.height
  holder.add{type = "label", name = HINT_NAME, caption = messages.preview_hint()}
  local message = holder.add{type = "label", name = MESSAGE_NAME, visible = false}
  message.style.single_line, message.style.maximal_width = false, view.width - 16 -- why a blueprint cannot be made wraps, and does not stretch the window
  add_bottom_row(panel)
end

-- Whether the name of an element is that of a button of the camera: not the row they are in, nor another element that has a name that begins as theirs.
---@param name string
---@return boolean
function gui_preview.is_control(name)
  if name:sub(1, #CONTROL_PREFIX) ~= CONTROL_PREFIX then
    return false
  end
  local id = name:sub(#CONTROL_PREFIX + 1)
  for _, known in ipairs(messages.PREVIEW_CONTROLS) do
    if known == id then
      return true
    end
  end
  return false
end

-- Show a blueprint that was built: the camera looks at the surface it is on, at the middle of it, and is zoomed to fit it, and the hint and the message go. The box of
-- the blueprint is kept in the tags of the camera with the size of the view, for the button that goes back to the fit.
---@param frame LuaGuiElement  our window
---@param built bpgen.PreviewBuilt
function gui_preview.show_built(frame, built)
  local holder = view_of(frame)
  local camera = holder[CAMERA_NAME]
  local view = camera.tags.view --[[@as bpgen.PreviewView]]
  local position, zoom = preview.fit(built.box, view)
  camera.surface_index, camera.position, camera.zoom = built.surface_index, position, zoom
  camera.tags = {view = view, box = built.box}
  camera.visible = true
  holder[HINT_NAME].visible, holder[MESSAGE_NAME].visible = false, false
  enable_controls(frame, true)
end

-- Show why there is nothing to show: the camera and the hint go, and the message is the one the main panel gave.
---@param frame LuaGuiElement  our window
---@param caption LocalisedString
function gui_preview.show_message(frame, caption)
  local holder = view_of(frame)
  holder[CAMERA_NAME].visible, holder[HINT_NAME].visible = false, false
  holder[MESSAGE_NAME].caption, holder[MESSAGE_NAME].visible = caption, true
  enable_controls(frame, false)
end

-- A button of the camera was pressed: zoom in or out, or move across or up or down, from where the camera looks now, or go back to the fit of the blueprint. Nothing
-- happens while the camera is out of sight, which the buttons are out of use for.
---@param frame LuaGuiElement  our window
---@param id string  of the button, one of `messages.PREVIEW_CONTROLS`
function gui_preview.control(frame, id)
  local camera = view_of(frame)[CAMERA_NAME]
  if not camera.visible then
    return
  end
  local tags = camera.tags
  if id == "fit" then
    camera.position, camera.zoom = preview.fit(tags.box --[[@as bpgen.PreviewBox]], tags.view --[[@as bpgen.PreviewView]])
  elseif ZOOM_WAYS[id] then
    camera.zoom = preview.zoomed(camera.zoom, ZOOM_WAYS[id])
  else
    local move = assert(MOVES[id], "preview: no button called " .. id)
    camera.position = preview.panned(camera.position, camera.zoom, tags.view --[[@as bpgen.PreviewView]], move[1], move[2])
  end
end

return gui_preview
