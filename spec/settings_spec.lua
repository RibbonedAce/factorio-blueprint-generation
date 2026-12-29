-- spec/settings_spec.lua
-- The mod settings of the player (settings.lua): that each is a setting of one player, with a name and words in the locale file, and that the options module reads the
-- one it knows. The file is run with a stand-in for `data.extend`, as the game runs it in its settings stage.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.data = ...` is how a spec fakes the game's global

local options = require("scripts.core.options")

local LOCALE_FILE = "locale/en/blueprint-generation.cfg"

-- The settings the file declares: what it gives to `data:extend`, in order.
---@return table[]
local function declared()
  local given = {}
  _G.data = {extend = function(_, prototypes) for _, prototype in ipairs(prototypes) do given[#given + 1] = prototype end end}
  dofile("settings.lua")
  _G.data = nil
  return given
end

-- The text of the locale file by key within a section.
---@param section string
---@return table<string, string>
local function texts_of(section)
  local texts, current = {}, nil
  for line in io.lines(LOCALE_FILE) do
    current = line:match("^%[([%w%-]+)%]$") or current
    local key, text = line:match("^([%w%-]+)=(.*)$")
    if key and current == section then
      texts[key] = text
    end
  end
  return texts
end

describe("the mod settings", function()
  it("are each a setting of the player, with a name and a description in the locale file", function()
    local names, descriptions = texts_of("mod-setting-name"), texts_of("mod-setting-description")

    for _, setting in ipairs(declared()) do
      assert.are.equal("runtime-per-user", setting.setting_type, setting.name)
      assert.is_not_nil(names[setting.name], "no name for " .. setting.name)
      assert.is_not_nil(descriptions[setting.name], "no description for " .. setting.name)
    end
  end)

  it("have a locale text only for a setting the file declares", function()
    local declared_names = {}
    for _, setting in ipairs(declared()) do
      declared_names[setting.name] = true
    end

    for _, section in ipairs({"mod-setting-name", "mod-setting-description"}) do
      for key in pairs(texts_of(section)) do
        assert.is_true(declared_names[key] == true, section .. " has a text for " .. key .. ", which settings.lua does not declare")
      end
    end
  end)

  it("hold the one the options module reads, off to start with", function()
    local found
    for _, setting in ipairs(declared()) do
      found = found or (setting.name == options.UNLOCK_SETTING and setting)
    end

    assert.is_truthy(found)
    assert.are.same({"bool-setting", false}, {found.type, found.default_value})
  end)

  it("hold the one that asks for the log after a blueprint is made, on to start with, as it was before there was a setting", function()
    local found
    for _, setting in ipairs(declared()) do
      found = found or (setting.name == options.LOG_SETTING and setting)
    end

    assert.is_truthy(found)
    assert.are.same({"bool-setting", true}, {found.type, found.default_value})
  end)
end)
