-- spec/support/fake_gui.lua
-- Stand-ins for the elements of the game's window and for a player, as far as scripts/gui.lua uses them: `add` gives the child element
-- it makes from the values given (the runtime API's LuaGuiElement.add), `clear` removes the children, `destroy` removes the element, and
-- an element gives a child of its own by the child's name. An element is visible unless it is made otherwise. Test tooling only: the game
-- never loads this folder.

local fake_gui = {}

-- An element made from the values `add` is given, with its parent.
---@param params table
---@param parent? table
---@return table
function fake_gui.element(params, parent)
  local element, children = {visible = true, valid = true}, {} -- the real element's `valid`: false once it is destroyed
  for key, value in pairs(params) do
    element[key] = value
  end
  element.parent = parent
  element.tags = element.tags or {} -- the real element's `tags`: an empty table when none were given
  element.style = {} -- the real element's `style`: what the window sets on it (width, height, padding, ...) is kept here
  element.children = children -- the real element's `children`: its child elements, in order
  function element.add(child_params)
    local child = fake_gui.element(child_params, element)
    children[#children + 1] = child
    return child
  end
  function element.clear()
    for index = #children, 1, -1 do
      children[index] = nil
    end
  end
  function element.remove_child(child)
    for index = #children, 1, -1 do
      if children[index] == child then
        table.remove(children, index)
      end
    end
  end
  function element.destroy()
    element.valid = false
    parent.remove_child(element)
  end
  return setmetatable(element, {__index = function(_, key)
    for _, child in ipairs(children) do
      if rawget(child, "name") == key then
        return child
      end
    end
  end})
end

-- A player of a force, with an empty screen of 1920 x 1080 at 100% and a cursor that takes a blueprint: what is printed to the player is kept in `printed`,
-- and the entities put on the cursor in `cursor_stack.entities`.
---@param force table
---@return table
function fake_gui.player(force)
  local printed, cursor = {}, {}
  local player = {
    index = 1, force = force, printed = printed, cursor_stack = cursor, gui = {screen = fake_gui.element({name = "screen"})},
    display_resolution = {width = 1920, height = 1080}, display_scale = 1,
  }
  function player.print(message)
    printed[#printed + 1] = message
  end
  function player.clear_cursor()
    return true
  end
  function cursor.set_stack()
    return true
  end
  function cursor.set_blueprint_entities(entities)
    cursor.entities = entities
  end
  return player
end

return fake_gui
