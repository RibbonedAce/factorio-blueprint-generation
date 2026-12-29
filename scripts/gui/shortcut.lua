-- scripts/gui/shortcut.lua
-- Whether the shortcut that opens the window is available to a player. It is, once the player's force can build the weakest part of each kind that every blueprint
-- is built of (the belt, the electric inserter, the pole and the machine of the main crafting category: `generator.missing_basics`), by the rule of the player's
-- mod settings: researched, or, with the setting that asks for what has been made, made. The game raises no event when a force makes something, so control.lua
-- asks again every second for the players there are. Everything here runs in event handlers, never while control.lua is first loading.

local generator = require("scripts.generator")
local options = require("scripts.core.options")

local shortcut = {}

-- The name of the shortcut (data.lua).
shortcut.NAME = "blueprint-generation-open"

-- The policies of the player's mod settings, as the window gives them to the generator.
---@param player LuaPlayer
---@return bpgen.GenerateOptions
function shortcut.options_of(player)
  local player_settings = settings.get_player_settings(player)
  return {policies = options.setting_policies(function(name) return player_settings[name].value end)}
end

-- The names of the weakest parts of each kind that the player's force cannot build yet, by the player's mod settings; empty when it can build them all.
---@param player LuaPlayer
---@return string[]
function shortcut.missing_for(player)
  local names = {}
  for index, part in ipairs(generator.missing_basics(player.force --[[@as LuaForce]], shortcut.options_of(player))) do -- the API also allows a force name or index
    names[index] = part.name
  end
  return names
end

-- Makes the shortcut available to the player when nothing is missing, and unavailable when something is.
---@param player LuaPlayer
function shortcut.refresh(player)
  local available = #shortcut.missing_for(player) == 0
  if player.is_shortcut_available(shortcut.NAME) ~= available then
    player.set_shortcut_available(shortcut.NAME, available)
  end
end

-- Every second: the shortcut of each player who is in the game.
function shortcut.on_second()
  for _, player in pairs(game.connected_players) do
    shortcut.refresh(player)
  end
end

-- A player was created or came in: the shortcut as it is for them, before the next second.
---@param event {player_index: integer}
function shortcut.on_player(event)
  local player = game.get_player(event.player_index)
  if player then
    shortcut.refresh(player)
  end
end

-- A mod setting of a player changed: the shortcut as it is for them now. A setting of the whole game (`runtime-global`) names no player.
---@param event EventData.on_runtime_mod_setting_changed
function shortcut.on_setting_changed(event)
  local index = event.player_index
  if event.setting == options.UNLOCK_SETTING and index then
    shortcut.on_player({player_index = index})
  end
end

return shortcut
