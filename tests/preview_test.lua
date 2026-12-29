-- tests/preview_test.lua
-- The preview of a blueprint (scripts/gui/surface.lua) in the real game: the entities of a blueprint built for real, and not as ghosts, on a surface of their own for a
-- player, for some of each kind of blueprint; that they belong to a force of their own, so that what the player's force has built is not changed; that building again
-- replaces what was there, and that clearing one player's preview leaves another's. The camera that shows them is in the window, which a test of the game cannot open.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local preview = require("scripts.gui.surface")
local unlock = require("tests.support.unlock")

local PREVIEW_FORCE = "blueprint-generation-preview"
local KEY, OTHER_KEY = 9001, 9002 -- stand-ins for the indexes of two players: there is no player in a test of the game

-- The recipes tried: belts and furnaces, belts with woven ingredients, a refinery with pipes, and a chain.
local RECIPES = {
  {recipe = "iron-plate", rate = 60},
  {recipe = "electronic-circuit", rate = 60},
  {recipe = "basic-oil-processing", rate = 10},
  {recipe = "plastic-bar", rate = 60},
}

-- The force with everything researched.
---@return LuaForce
local function everything()
  local force = game.forces.player
  unlock.apply(force, unlock.STATES.everything)
  return force
end

-- What the generator makes of a recipe, for the force with everything researched.
---@param recipe string
---@param rate number
---@return bpgen.Generated
local function blueprint_of(recipe, rate)
  return assert(generator.generate(recipe, rate, everything()))
end

-- The surface of a player's preview.
---@param key integer
---@return LuaSurface
local function surface_of(key)
  return assert(game.surfaces["blueprint-generation-preview-" .. key], "the player has no surface of the preview")
end

-- The entities on a surface, but the requests of modules, which belong to the machines they wait to be put in.
---@param surface LuaSurface
---@return LuaEntity[]
local function entities_on(surface)
  local found = {}
  for _, entity in ipairs(surface.find_entities_filtered{}) do
    if entity.type ~= "item-request-proxy" then
      found[#found + 1] = entity
    end
  end
  return found
end

-- The modules a blueprint asks for, by name: one for each slot its entities list.
---@param entities table[]
---@return table<string, integer>
local function modules_asked_for(entities)
  local counts = {}
  for _, entity in ipairs(entities) do
    for _, plan in ipairs(entity.items or {}) do
      counts[plan.id.name] = (counts[plan.id.name] or 0) + #plan.items.in_inventory
    end
  end
  return counts
end

-- The modules that are in the machines and the beacons on a surface, by name.
---@param surface LuaSurface
---@return table<string, integer>
local function modules_in(surface)
  local counts = {}
  for _, entity in ipairs(entities_on(surface)) do
    local inventory = entity.get_module_inventory()
    for _, item in ipairs(inventory and inventory.get_contents() or {}) do
      counts[item.name] = (counts[item.name] or 0) + item.count
    end
  end
  return counts
end

describe("the preview of a blueprint", function()
  after_each(function()
    preview.clear(KEY)
    preview.clear(OTHER_KEY)
  end)

  for _, kind in ipairs(RECIPES) do
    test("builds " .. kind.recipe .. " as real entities, one for each entity of the blueprint, with no ghost left", function()
      local result = blueprint_of(kind.recipe, kind.rate)

      local built = preview.build(KEY, result.entities)

      local surface = surface_of(KEY)
      assert(built.count == #result.entities, string.format("%d entities built for a blueprint of %d", built.count, #result.entities))
      assert(#entities_on(surface) == built.count, string.format("%d entities on the surface, %d built", #entities_on(surface), built.count))
      assert(#surface.find_entities_filtered{type = "entity-ghost"} == 0, "a ghost is left")
      assert(built.surface_index == surface.index, "the surface the camera is given is not the one built on")
    end)

    test("gives for " .. kind.recipe .. " a box that holds every entity, to put the camera on", function()
      local built = preview.build(KEY, blueprint_of(kind.recipe, kind.rate).entities)

      local box = built.box
      for _, entity in ipairs(entities_on(surface_of(KEY))) do
        local x, y = entity.position.x, entity.position.y
        assert(x >= box.left and x <= box.right and y >= box.top and y <= box.bottom, string.format("%s at %.1f, %.1f is outside the box", entity.name, x, y))
      end
      assert(box.right > box.left and box.bottom > box.top, "the box has no area")
    end)
  end

  for _, kind in ipairs({{recipe = "electronic-circuit", rate = 600}, {recipe = "iron-gear-wheel", rate = 600}, {recipe = "plastic-bar", rate = 120}}) do
    test("has the modules of " .. kind.recipe .. " in its machines and beacons, as the blueprint lists them, and no request for one left", function()
      local result = blueprint_of(kind.recipe, kind.rate)
      local asked = modules_asked_for(result.entities)
      assert(next(asked), "the blueprint asks for no module, which the test is about")

      preview.build(KEY, result.entities)

      local surface = surface_of(KEY)
      local found = modules_in(surface)
      for name, count in pairs(asked) do
        assert(found[name] == count, string.format("%s: %d in the preview, %d in the blueprint", name, found[name] or 0, count))
      end
      for name in pairs(found) do
        assert(asked[name], name .. " is in the preview and not in the blueprint")
      end
      assert(#surface.find_entities_filtered{type = "item-request-proxy"} == 0, "a request for modules is left")
    end)
  end

  test("belongs to a force of its own, not the player's", function()
    preview.build(KEY, blueprint_of("iron-plate", 60).entities)

    for _, entity in ipairs(entities_on(surface_of(KEY))) do
      assert(entity.force.name == PREVIEW_FORCE, string.format("%s belongs to %s", entity.name, entity.force.name))
    end
  end)

  test("leaves alone what the player's force has built, which the unlock policy of what is made counts", function()
    local force, result = everything(), blueprint_of("iron-plate", 60)
    local statistics = force.get_entity_build_count_statistics(game.surfaces[1])
    local before = {belts = statistics.get_input_count("transport-belt"), inserters = statistics.get_input_count("inserter")}

    preview.build(KEY, result.entities)

    assert(statistics.get_input_count("transport-belt") == before.belts, "the belts the force built changed")
    assert(statistics.get_input_count("inserter") == before.inserters, "the inserters the force built changed")
  end)

  test("replaces what was there when it is built again, for the same player", function()
    local result = blueprint_of("iron-plate", 60)
    preview.build(KEY, result.entities)

    local built = preview.build(KEY, blueprint_of("iron-plate", 120).entities)

    assert(#entities_on(surface_of(KEY)) == built.count, "the entities of the first preview are left")
  end)

  test("is emptied for one player and not for another", function()
    local result = blueprint_of("iron-plate", 60)
    preview.build(KEY, result.entities)
    local other = preview.build(OTHER_KEY, result.entities)

    preview.clear(KEY)

    assert(#entities_on(surface_of(KEY)) == 0, "the entities are left")
    assert(#entities_on(surface_of(OTHER_KEY)) == other.count, "the other player's preview was emptied")
  end)

  test("is still there a tick later, as the window needs it to be, since the surface is only cleared when the window is closed", function()
    async(600)
    local built = preview.build(KEY, blueprint_of("iron-plate", 60).entities)

    after_ticks(2, function()
      assert(#entities_on(surface_of(KEY)) == built.count, string.format("%d entities a tick later, %d built", #entities_on(surface_of(KEY)), built.count))
      done()
    end)
  end)

  test("can be built again in a later tick after it was cleared, which is what closing the window and refreshing it again do", function()
    async(600)
    local result = blueprint_of("iron-plate", 60)
    preview.build(KEY, result.entities)
    preview.clear(KEY)

    after_ticks(2, function()
      assert(#entities_on(surface_of(KEY)) == 0, "the entities are left a tick after it was cleared")
      assert(not surface_of(KEY).is_chunk_generated({0, 0}), "the chunks are left a tick after it was cleared")
      local built = preview.build(KEY, result.entities)
      after_ticks(2, function()
        assert(#entities_on(surface_of(KEY)) == built.count, string.format("%d entities a tick after it was built again, %d built", #entities_on(surface_of(KEY)), built.count))
        done()
      end)
    end)
  end)

  test("has its entities taken away, and its chunks kept, when it is emptied for the next one", function()
    preview.build(KEY, blueprint_of("iron-plate", 60).entities)

    preview.empty(KEY)

    assert(#entities_on(surface_of(KEY)) == 0, "the entities are left")
    assert(surface_of(KEY).is_chunk_generated({0, 0}), "the chunks went with the entities")
  end)

  test("is emptied only if it was ever built, and without an error otherwise", function()
    preview.clear(OTHER_KEY + 1) -- no surface for this one

    assert(game.surfaces["blueprint-generation-preview-" .. (OTHER_KEY + 1)] == nil, "clearing made a surface")
  end)

  test("has the floor of a lab and daylight, so that the camera shows it as it is", function()
    preview.build(KEY, blueprint_of("iron-plate", 60).entities)

    local surface = surface_of(KEY)
    assert(surface.always_day, "the surface has a night")
    assert(surface.generate_with_lab_tiles, "the surface is not made of lab tiles")
  end)
end)
