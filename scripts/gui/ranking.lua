-- scripts/gui/ranking.lua
-- What a button that moves a thing of a list up or down is for: which option, which thing and which way. Split from scripts/gui.lua, which moves the thing and keeps the
-- order. The rows of the list are drawn by scripts/gui/options.lua. Everything here runs in event handlers, never while control.lua is first loading.

local gui_options = require("scripts.gui.options")
local gui_window = require("scripts.gui.window")
local options = require("scripts.core.options")

local gui_ranking = {}

local RANK_PREFIX = gui_options.RANK_PREFIX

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

-- The flow of the list a button is in (the button stands in the table of its rows, in the flow of the list) and our window that holds it, or nil for a button that
-- is not in our window.
---@param button LuaGuiElement
---@return LuaGuiElement|nil flow
---@return LuaGuiElement|nil frame
local function ranking_flow_of(button)
  local flow = button.parent and button.parent.parent
  local frame = flow and gui_window.window_above(flow)
  if frame then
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
function gui_ranking.move_of(button)
  local option_id, thing, way = button.name:sub(#RANK_PREFIX + 1):match("^([^/]+)/([^/]+)/(%a+)$")
  local option = option_id and ranked_option(option_id)
  local flow, frame = ranking_flow_of(button)
  if not (option and flow) then
    return nil
  end
  return option, thing, way == "up" and -1 or 1, flow, frame
end

return gui_ranking
