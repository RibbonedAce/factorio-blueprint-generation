-- scripts/messages/outputs.lua
-- The words about where the product of a blueprint goes, when the player picked a chest for an item or a storage tank for a fluid: why one cannot be used, and
-- the warning that the inserters at a chest move less than the blueprint makes. Split from scripts/messages.lua, which holds the rest of what the player reads.

local messages = require("scripts.messages")

local messages_outputs = {}

-- A LocalisedString for a key of the [blueprint-generation] section of the locale file.
---@param key string
---@param ... LocalisedString|number|string  values for __1__, __2__ ... in the text
---@return LocalisedString
local function text(key, ...)
  return {"blueprint-generation." .. key, ...} --[[@as LocalisedString]]
end

-- Why the chest the player picked for the product cannot be used: what it places is larger than one tile, which the blueprint draws no chest for.
---@param item_name string  the item of the chest
---@return LocalisedString
function messages_outputs.product_chest_size(item_name)
  return text("error-product-chest-size", messages.item(item_name))
end

-- Why the same cannot be used: the force has not unlocked it.
---@param item_name string  the item of the chest
---@return LocalisedString
function messages_outputs.product_chest_locked(item_name)
  return text("error-product-chest-locked", messages.item(item_name))
end

-- Why the storage tank the player picked for the fluid cannot be used: it is not a square one with its pipe connections at the edge of its body, as the base game's is.
---@param item_name string  the item of the tank
---@return LocalisedString
function messages_outputs.product_tank_shape(item_name)
  return text("error-product-tank-shape", messages.item(item_name))
end

-- Why the same cannot be used: the force has not unlocked it.
---@param item_name string  the item of the tank
---@return LocalisedString
function messages_outputs.product_tank_locked(item_name)
  return text("error-product-tank-locked", messages.item(item_name))
end

-- The message of a blueprint that is ready, with a warning that the inserters at its chest move less than the blueprint makes, so that its belt backs up
-- (four inserters, one for each side of the chest, are the most the ring has).
---@param message LocalisedString
---@param takes number  what the inserters move a minute
---@param makes number  what the blueprint makes a minute
---@return LocalisedString
function messages_outputs.with_chest_shortfall(message, takes, makes)
  return {"", message, "\n", text("chest-too-slow", messages.number(takes), messages.number(makes))}
end

return messages_outputs
