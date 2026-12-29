-- spec/data_spec.lua
-- The prototype the mod adds (data.lua): the shortcut that opens the window, as the game's data stage reads it. The file is run with a stand-in for `data:extend`.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.data = ...` is how a spec fakes the game's global

local shortcut = require("scripts.gui.shortcut")

-- The prototypes the file gives to `data:extend`, in order.
---@return table[]
local function declared()
  local given = {}
  _G.data = {extend = function(_, prototypes) for _, prototype in ipairs(prototypes) do given[#given + 1] = prototype end end}
  dofile("data.lua")
  _G.data = nil
  return given
end

describe("the shortcut the mod adds", function()
  local prototype = declared()[1]

  it("is the one the code opens the window for, and raises an event for control.lua", function()
    assert.are.same({"shortcut", shortcut.NAME, "lua"}, {prototype.type, prototype.name, prototype.action})
  end)

  it("is blue, like the base game's own blueprint shortcuts (the new blueprint and the new blueprint book)", function()
    assert.are.equal("blue", prototype.style)
  end)

  it("has an icon and a small icon of the mod's own, of the sizes it says, which are files of the mod", function()
    assert.are.same({56, 24}, {prototype.icon_size, prototype.small_icon_size})
    for _, path in ipairs({prototype.icon, prototype.small_icon}) do
      local file = path:gsub("^__blueprint%-generation__/", "")
      local handle = io.open(file, "rb")
      assert.is_not_nil(handle, path)
      handle:close()
    end
  end)
end)
