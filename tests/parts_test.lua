-- tests/parts_test.lua
-- The discovery of parts (scripts/generator/parts.lua, part_inserters.lua and part_machines.lua) against the config that names them today: on the base game
-- the parts found, in order, are those the config lists, and the force can build a part by the new rule (an item places the entity, a recipe makes the item)
-- exactly when it could by the old one (a recipe of the name of the entity), in every state of research of the cover. This is what lets the config's
-- names go, one part at a time, without a blueprint changing (the golden file of tests/golden.lua stays as it is). The rankings are those of
-- .agents/factorio-test-plan.md.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local config = require("scripts.config")
local parts = require("scripts.generator.parts")
local part_boilers = require("scripts.generator.part_boilers")
local part_fuels = require("scripts.generator.part_fuels")
local part_inserters = require("scripts.generator.part_inserters")
local part_machines = require("scripts.generator.part_machines")
local part_modules = require("scripts.generator.part_modules")
local unlock = require("tests.support.unlock")

-- Fails with both lists when the parts found are not the ones expected, in order.
---@param found string[]
---@param expected string[]
---@param what string
local function same(found, expected, what)
  local found_text, expected_text = table.concat(found, ", "), table.concat(expected, ", ")
  assert(found_text == expected_text, string.format("%s: found [%s], but the config names [%s]", what, found_text, expected_text))
end

-- The rule the generator used before the discovery of parts: the force has unlocked a recipe of the name of the entity, and the game has the entity.
---@param force LuaForce
---@param name string
---@return boolean
local function can_build_by_name(force, name)
  local recipe = force.recipes[name]
  return recipe ~= nil and recipe.enabled and prototypes.entity[name] ~= nil
end

-- The name of the best part of a ranked list (the last).
---@param list {name: string}[]
---@return string
local function best(list)
  assert(#list > 0, "no part found")
  return list[#list].name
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
    same(parts.names_of(parts.poles()), config.entities.poles, "poles")
  end)

  test("finds the chests the config names, from the smallest container to the active provider chest", function()
    same(parts.names_of(parts.chests()), config.entities.chests, "chests")
  end)

  test("finds the modules of each effect, from the first tier", function()
    for kind, expected in pairs(config.modules) do
      same(parts.modules(kind), expected, "modules of " .. kind)
    end
  end)

  test("finds the parts that stand alone, the best of each being the config's", function()
    assert(best(parts.beacons()) == config.entities.beacon, "beacon: " .. best(parts.beacons()))
    assert(best(parts.lamps()) == config.entities.lamp, "lamp: " .. best(parts.lamps()))
    assert(best(parts.panels()) == config.entities.panel, "panel: " .. best(parts.panels()))
    assert(best(parts.pipes("pipe")) == config.entities.pipe, "pipe: " .. best(parts.pipes("pipe")))
    assert(best(parts.pipes("pipe-to-ground")) == config.entities.pipe_to_ground, "underground pipe: " .. best(parts.pipes("pipe-to-ground")))
    assert(best(parts.pumps()) == config.entities.pump, "pump: " .. best(parts.pumps()))
  end)

  test("reads the reach of the underground pipe and the beacon from the prototype", function()
    local pipe = parts.pipes("pipe-to-ground")[1]
    assert(pipe.reach == 10, "an underground pipe reaches " .. pipe.reach)
    local beacon = parts.beacons()[1]
    assert(beacon.supply_distance == 3 and beacon.effectivity == 1.5 and beacon.slots == 2, "the beacon reads " .. serpent.line(beacon, {comment = false}))
  end)

  test("finds the inserters by what they do: the plain, the long-handed, the fast and the bulk one", function()
    local found = part_inserters.read()
    assert(found.plain and found.long and found.fast and found.bulk, "the game lacks an inserter of a role")
    same({found.plain.name, found.long.name, found.fast.name, found.bulk.name},
      {config.entities.inserter, config.entities.long_inserter, config.entities.fast_inserter, config.entities.bulk_inserter}, "inserters")
  end)

  test("finds the machines of each category the config lists, weakest first", function()
    for category, choice in pairs(config.machines) do
      same(parts.names_of(part_machines.of_category(category)), choice.tiers, "machines of " .. category)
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
    assert(not furnace.productivity_allowed and furnace.module_slots == 0, "the first furnace takes modules")
  end)

  test("ranks the fuel of each burner machine the config names: raw items first, then the stack's energy, then the fuel value", function()
    for category, choice in pairs(config.machines) do
      for _, machine in ipairs(part_machines.of_category(category)) do
        if machine.energy_source.kind == "burner" then
          local fuel = best(part_fuels.of(machine.energy_source.fuel_categories))
          assert(fuel == choice.fuels[machine.name], machine.name .. " burns " .. fuel .. ", and the config says " .. tostring(choice.fuels[machine.name]))
        end
      end
    end
    local fuels = part_fuels.of({"chemical"})
    assert(best(fuels) == "coal", "the best chemical fuel is " .. best(fuels))
    local seen_raw = false
    for _, fuel in ipairs(fuels) do
      assert(fuel.raw or not seen_raw, fuel.name .. " is made, and comes after a raw fuel")
      seen_raw = seen_raw or fuel.raw
    end
    assert(#fuels >= 2 and fuels[#fuels - 1].name == "wood", "wood is not the second best fuel")
  end)

  test("finds the boilers that make the steam of coal liquefaction, and leaves out the heat exchanger", function()
    same(parts.names_of(part_boilers.making("steam", {})), config.steam_makers.steam.tiers, "boilers")
    local boilers = part_boilers.making("steam", {maximum = 100})
    assert(#boilers == 0, "a boiler makes steam below 100 degrees")
  end)

  test("ranks the modules a machine takes by their effects, as the config's kinds do", function()
    local assembler, furnace = prototypes.entity["assembling-machine-3"], prototypes.entity["stone-furnace"]
    assert(best(part_modules.for_machine(assembler)) == config.modules.productivity[#config.modules.productivity], "assembling machine 3 takes " .. best(part_modules.for_machine(assembler)))
    assert(best(part_modules.for_machine(furnace)) == config.modules.speed[#config.modules.speed], "a stone furnace takes " .. best(part_modules.for_machine(furnace)))
    assert(best(part_modules.for_machine(assembler, true)) == config.modules.speed[#config.modules.speed], "a leftover machine takes " .. best(part_modules.for_machine(assembler, true)))
    assert(best(part_modules.for_machine(prototypes.entity[config.entities.beacon])) == config.modules.speed[#config.modules.speed], "a beacon takes another module")
    local names = parts.names_of(part_modules.for_machine(furnace))
    assert(table.concat(names, ","):find("efficiency-module-3", 1, true), "a furnace does not take efficiency modules")
    assert(not table.concat(names, ","):find("productivity", 1, true), "a furnace takes productivity modules")
  end)

  test("can build a part by the new rule exactly when it could by the name, in every state of research", function()
    local force = game.forces.player
    local names = config_entity_names()
    for state_name, state in pairs(unlock.STATES) do
      unlock.apply(force, state)
      for _, name in ipairs(names) do
        assert(parts.can_build(force, name) == can_build_by_name(force, name), string.format("state %s: %s", state_name, name))
      end
    end
  end)

  test("cannot build anything without a force", function()
    assert(not parts.can_build(nil, "inserter"), "a part can be built without a force")
  end)
end)
