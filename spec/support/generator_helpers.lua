-- spec/support/generator_helpers.lua
-- What the specs of the generator share (spec/generator_spec.lua and spec/generator/): the messages they expect and what they look up.
-- The generator reads the game's prototype data (here a stand-in assigned to
-- the global `prototypes`) and ties the planner and layout together.
--
-- Each test says which prototypes exist: the recipe it needs, and the furnace and
-- belt speeds its numbers depend on. A furnace of speed 1 on a 3.2 s recipe makes
-- 60 / 3.2 = 18.75 items a minute. Which items can be generated is decided by
-- scripts/core/config.lua, so the tests use `iron-plate` and `stone-brick` for the two
-- recipe shapes; the shapes, not the names, are what is being tested. The electric
-- shapes (no fuel) use `iron-gear-wheel`, the one electric product, as a label.
--
-- Busted runs each spec file in its own sandbox, where a plain assignment would
-- only be visible inside the spec. The generator reads the REAL global
-- `prototypes`, so the specs assign `_G.prototypes` explicitly.

local builders = require("spec.support.builders")
local generator = require("scripts.generator")

local helpers = {}

-- The message for a blueprint that is ready: how much of the product it makes a minute, then the raw
-- items, the fuel and the fluids as {item, amount a minute} pairs, in the order the message lists them (a fluid has "fluid" as a
-- third entry).
local function ready_message(product, per_minute, raws)
  local list = {""}
  for index, raw in ipairs(raws) do
    if index > 1 then
      list[#list + 1] = ", "
    end
    list[#list + 1] = {"blueprint-generation.raw-amount", raw[2], {(raw[3] == "fluid" and "fluid-name." or "item-name.") .. raw[1]}}
  end
  return {"blueprint-generation.generated", per_minute, {"item-name." .. product}, list}
end

-- The message for a blueprint that takes one belt of each material: the same, and the items of the belts that come in,
-- from the top of the blueprint down.
local function ready_message_with_belts(product, per_minute, raws, belts)
  local message = ready_message(product, per_minute, raws)
  message[1] = "blueprint-generation.generated-with-belts"
  local list = {""}
  for index, name in ipairs(belts) do
    if index > 1 then
      list[#list + 1] = ", "
    end
    list[#list + 1] = {"item-name." .. name}
  end
  message[5] = list
  return message
end

-- What the generator tells the layout about the stages of a blueprint: the root stage `rows.build` or `rows.build_pure` is given.
---@param item string
---@param rate number
---@param force table
---@return table
local function layout_given(item, rate, force)
  local rows = require("scripts.layout.rows")
  local given
  local function remembering(build)
    return function(root, ...)
      given = root
      return build(root, ...)
    end
  end
  builders.with_replaced(rows, "build", remembering(rows.build), function()
    builders.with_replaced(rows, "build_pure", remembering(rows.build_pure), function()
      generator.generate(item, rate, force)
    end)
  end)
  return given
end

-- The distinct entity names used, sorted, as a list.
local function distinct_names_of(entities)
  local seen, names = {}, {}
  for _, entity in ipairs(entities) do
    if entity.name and not seen[entity.name] then
      seen[entity.name] = true
      names[#names + 1] = entity.name
    end
  end
  table.sort(names)
  return names
end

helpers.ready_message = ready_message
helpers.ready_message_with_belts = ready_message_with_belts
helpers.layout_given = layout_given
helpers.distinct_names_of = distinct_names_of

return helpers
