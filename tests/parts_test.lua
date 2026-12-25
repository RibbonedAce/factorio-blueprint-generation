-- tests/parts_test.lua
-- The discovery of parts (scripts/generator/parts.lua, part_inserters.lua and part_machines.lua) against the config that names them today: on the base game
-- the parts found, in order, are those the config lists, and the force can build a part by the new rule (an item places it, a recipe makes the item)
-- exactly when it could by the old one (a recipe of the name of the entity), in every state of research of the cover. This is what lets the config's
-- names go, one part at a time, without a blueprint changing (the golden file of tests/golden.lua stays as it is).
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local config = require("scripts.config")
local game_data = require("scripts.generator.game_data")
local parts = require("scripts.generator.parts")
local part_inserters = require("scripts.generator.part_inserters")
local part_machines = require("scripts.generator.part_machines")
local unlock = require("tests.support.unlock")

-- Fails with both lists when the parts found are not the ones expected, in order.
---@param found string[]
---@param expected string[]
---@param what string
local function same(found, expected, what)
  local found_text, expected_text = table.concat(found, ", "), table.concat(expected, ", ")
  assert(found_text == expected_text, string.format("%s: found [%s], but the config names [%s]", what, found_text, expected_text))
end

-- The names of a list of things that have one.
---@param list {name: string}[]
---@return string[]
local function names_of(list)
  local names = {}
  for index, entry in ipairs(list) do
    names[index] = entry.name
  end
  return names
end

-- Every entity the config names: the buildings, the tiers of belts, poles and chests, and the machines.
---@return string[]
local function config_entity_names()
  local names = {}
  for _, value in pairs(config.entities) do
    if type(value) == "string" then
      names[#names + 1] = value
    end
  end
  for _, list in ipairs({config.entities.poles, config.entities.chests}) do
    for _, name in ipairs(list) do
      names[#names + 1] = name
    end
  end
  for _, tier in ipairs(config.entities.belts) do
    names[#names + 1], names[#names + 2], names[#names + 3] = tier.belt, tier.splitter, tier.underground
  end
  for _, choice in pairs(config.machines) do
    for _, name in ipairs(choice.tiers) do
      names[#names + 1] = name
    end
  end
  return names
end

describe("the discovery of parts", function()
  test("finds the tiers of belts the config names, slowest first", function()
    local found, expected = {}, {}
    for _, tier in ipairs(parts.belt_tiers()) do
      found[#found + 1] = tier.belt .. "/" .. tier.splitter .. "/" .. tier.underground
    end
    for _, tier in ipairs(config.entities.belts) do
      expected[#expected + 1] = tier.belt .. "/" .. tier.splitter .. "/" .. tier.underground
    end
    same(found, expected, "belts")
  end)

  test("finds the poles of one tile that the config names, weakest first", function()
    same(names_of(parts.poles()), config.entities.poles, "poles")
  end)

  test("finds the chests the config names, from the smallest to the active provider", function()
    same(names_of(parts.chests()), config.entities.chests, "chests")
  end)

  test("finds the modules of each effect, from the first tier", function()
    for kind, expected in pairs(config.modules) do
      same(parts.modules(kind), expected, "modules of " .. kind)
    end
  end)

  test("finds the parts that stand alone", function()
    local types = {
      beacon = "beacon", lamp = "lamp", panel = "display-panel", pipe = "pipe", pipe_to_ground = "pipe-to-ground", pump = "pump",
    }
    for role, entity_type in pairs(types) do
      same(parts.names_of_type(entity_type), {config.entities[role]}, role)
    end
  end)

  test("finds the inserters by what they do: the plain, the long-handed, the fast and the bulk one", function()
    local found = part_inserters.read()
    assert(found.plain and found.long and found.fast and found.bulk, "the game lacks an inserter of a role")
    same({found.plain.name, found.long.name, found.fast.name, found.bulk.name},
      {config.entities.inserter, config.entities.long_inserter, config.entities.fast_inserter, config.entities.bulk_inserter}, "inserters")
  end)

  test("finds the machines of each category the config lists, weakest first", function()
    for category, choice in pairs(config.machines) do
      same(names_of(part_machines.of_category(category)), choice.tiers, "machines of " .. category)
    end
  end)

  test("describes a machine as the config's fuels say: a burner exactly where the config names a fuel", function()
    for category, choice in pairs(config.machines) do
      for _, machine in ipairs(part_machines.of_category(category)) do
        local burns = machine.energy_source ~= nil and machine.energy_source.kind == "burner"
        assert(burns == (choice.fuels ~= nil and choice.fuels[machine.name] ~= nil), machine.name .. " burns " .. tostring(burns) .. ", and the config says otherwise")
      end
    end
  end)

  test("describes the tiles, the speed and the connections of a machine from its prototype", function()
    local refinery = part_machines.of_category("oil-processing")[1]
    assert(refinery.tile_width == 5 and refinery.tile_height == 5, "an oil refinery covers " .. refinery.tile_width .. " x " .. refinery.tile_height)
    assert(#refinery.fluid_boxes >= 5, "an oil refinery has " .. #refinery.fluid_boxes .. " fluid boxes")
    local furnace = part_machines.of_category("smelting")[1]
    assert(furnace.tile_width == 2 and furnace.crafting_speed == 1 and #furnace.fluid_boxes == 0, "the first furnace is not a 2 x 2 furnace of speed 1")
    assert(furnace.energy_source and furnace.energy_source.kind == "burner", "the first furnace does not burn")
  end)

  test("can build a part by the new rule exactly when it could by the name, in every state of research", function()
    local force = game.forces.player
    local names = config_entity_names()
    for state_name, state in pairs(unlock.STATES) do
      unlock.apply(force, state)
      for _, name in ipairs(names) do
        assert(parts.can_build(force, name) == game_data.can_build(force, name), string.format("state %s: %s", state_name, name))
      end
    end
  end)

  test("cannot build anything without a force", function()
    assert(not parts.can_build(nil, "inserter"), "a part can be built without a force")
  end)
end)
