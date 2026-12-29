-- tests/parts_test.lua
-- The discovery of parts (scripts/generator/parts.lua and the files of scripts/generator/parts/: inserters, machines, fuels, boilers and modules) against
-- the parts of the base game, which this test names (the generator names none): the parts found, in order, are the ones listed below, and the force can
-- build a part by the rule of the generator (an item places the entity, a recipe makes the item) exactly when it could by the recipe of the entity's
-- name, in every state of research of the cover. The rankings are those of .agents/factorio-test-plan.md.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local parts = require("scripts.generator.parts")
local part_boilers = require("scripts.generator.parts.boilers")
local part_fuels = require("scripts.generator.parts.fuels")
local part_inserters = require("scripts.generator.parts.inserters")
local part_machines = require("scripts.generator.parts.machines")
local part_modules = require("scripts.generator.parts.modules")
local unlock = require("tests.support.unlock")

-- The parts of the base game, weakest first.
local BELTS = {
  "transport-belt/splitter/underground-belt", "fast-transport-belt/fast-splitter/fast-underground-belt",
  "express-transport-belt/express-splitter/express-underground-belt",
}
local POLES = {"small-electric-pole", "medium-electric-pole"}
local CHESTS = {"wooden-chest", "iron-chest", "steel-chest", "storage-chest", "active-provider-chest"}
local MODULES = {
  speed = {"speed-module", "speed-module-2", "speed-module-3"},
  efficiency = {"efficiency-module", "efficiency-module-2", "efficiency-module-3"},
  productivity = {"productivity-module", "productivity-module-2", "productivity-module-3"},
}
local ASSEMBLERS = {"assembling-machine-1", "assembling-machine-2", "assembling-machine-3"}
local MACHINES = {
  smelting = {"stone-furnace", "steel-furnace", "electric-furnace"}, crafting = ASSEMBLERS, ["advanced-crafting"] = ASSEMBLERS,
  ["crafting-with-fluid"] = {"assembling-machine-2", "assembling-machine-3"}, ["oil-processing"] = {"oil-refinery"}, chemistry = {"chemical-plant"},
  centrifuging = {"centrifuge"}, ["rocket-building"] = {"rocket-silo"},
}
local BURNERS = {["stone-furnace"] = "coal", ["steel-furnace"] = "coal"} -- the machines that burn, and what
local SINGLE_PARTS = {
  "inserter", "long-handed-inserter", "fast-inserter", "bulk-inserter", "beacon", "small-lamp", "display-panel", "pipe", "pipe-to-ground", "pump",
}

-- The rule the generator used before the discovery of parts: the force has unlocked a recipe of the name of the entity, and the game has the entity.
---@param force LuaForce
---@param name string
---@return boolean
local function can_build_by_name(force, name)
  local recipe = force.recipes[name]
  return recipe ~= nil and recipe.enabled and prototypes.entity[name] ~= nil
end

-- Fails with both lists when the parts found are not the ones expected, in order.
---@param found string[]
---@param expected string[]
---@param what string
local function same(found, expected, what)
  local found_text, expected_text = table.concat(found, ", "), table.concat(expected, ", ")
  assert(found_text == expected_text, string.format("%s: found [%s], but the base game has [%s]", what, found_text, expected_text))
end

-- The name of the best part of a ranked list (the last).
---@param list {name: string}[]
---@return string
local function best(list)
  assert(#list > 0, "no part found")
  return list[#list].name
end

-- Every entity named above: the entities of the belts, poles, chests, machines and the single parts.
---@return string[]
local function every_entity_name()
  local names = {}
  for _, belt in ipairs(BELTS) do
    for name in belt:gmatch("[^/]+") do
      names[#names + 1] = name
    end
  end
  for _, list in ipairs({POLES, CHESTS, SINGLE_PARTS}) do
    for _, name in ipairs(list) do
      names[#names + 1] = name
    end
  end
  for _, list in pairs(MACHINES) do
    for _, name in ipairs(list) do
      names[#names + 1] = name
    end
  end
  return names
end

describe("the discovery of parts", function()
  test("finds the tiers of belts of the base game, slowest first", function()
    local found = {}
    for _, tier in ipairs(parts.belt_tiers()) do
      found[#found + 1] = tier.belt .. "/" .. tier.splitter .. "/" .. tier.underground
    end
    same(found, BELTS, "belts")
  end)

  test("finds the poles of one tile, weakest first", function()
    same(parts.names_of(parts.poles()), POLES, "poles")
  end)

  test("finds the chests, from the smallest container to the active provider chest", function()
    same(parts.names_of(parts.chests()), CHESTS, "chests")
  end)

  test("finds the modules of each kind, from the first tier", function()
    for kind, expected in pairs(MODULES) do
      same(parts.names_of(part_modules.kinds()[kind]), expected, "modules of " .. kind)
    end
  end)

  test("finds the parts that stand alone, the best of each being the base game's", function()
    assert(best(parts.beacons()) == "beacon", "beacon: " .. best(parts.beacons()))
    assert(best(parts.lamps()) == "small-lamp", "lamp: " .. best(parts.lamps()))
    assert(best(parts.panels()) == "display-panel", "panel: " .. best(parts.panels()))
    assert(best(parts.pipes("pipe")) == "pipe", "pipe: " .. best(parts.pipes("pipe")))
    assert(best(parts.pipes("pipe-to-ground")) == "pipe-to-ground", "underground pipe: " .. best(parts.pipes("pipe-to-ground")))
    assert(best(parts.pumps()) == "pump", "pump: " .. best(parts.pumps()))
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
    same({found.plain.name, found.long.name, found.fast.name, found.bulk.name}, {"inserter", "long-handed-inserter", "fast-inserter", "bulk-inserter"}, "inserters")
  end)

  test("finds the machines of each crafting category, weakest first", function()
    for category, expected in pairs(MACHINES) do
      same(parts.names_of(part_machines.of_category(category)), expected, "machines of " .. category)
    end
  end)

  test("describes a machine as a burner exactly where the base game's machine burns", function()
    for category in pairs(MACHINES) do
      for _, machine in ipairs(part_machines.of_category(category)) do
        local burns = machine.energy_source ~= nil and machine.energy_source.kind == "burner"
        assert(burns == (BURNERS[machine.name] ~= nil), machine.name .. " burns " .. tostring(burns) .. ", and the base game says otherwise")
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

  test("ranks the fuel of each burner machine: raw items first, then the stack's energy, then the fuel value", function()
    for category in pairs(MACHINES) do
      for _, machine in ipairs(part_machines.of_category(category)) do
        if machine.energy_source.kind == "burner" then
          local fuel = part_fuels.best_raw(machine.energy_source.fuel_categories)
          assert(fuel == BURNERS[machine.name], machine.name .. " burns " .. tostring(fuel) .. ", and the base game's burns " .. tostring(BURNERS[machine.name]))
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
    same(parts.names_of(part_boilers.making("steam", {})), {"boiler"}, "boilers")
    local boilers = part_boilers.making("steam", {maximum = 100})
    assert(#boilers == 0, "a boiler makes steam below 100 degrees")
  end)

  test("ranks the modules a machine takes by their effects", function()
    local assembler, furnace = prototypes.entity["assembling-machine-3"], prototypes.entity["stone-furnace"]
    assert(best(part_modules.for_machine(assembler)) == "productivity-module-3", "assembling machine 3 takes " .. best(part_modules.for_machine(assembler)))
    assert(best(part_modules.for_machine(furnace)) == "speed-module-3", "a stone furnace takes " .. best(part_modules.for_machine(furnace)))
    assert(best(part_modules.for_machine(assembler, true)) == "speed-module-3", "a leftover machine takes " .. best(part_modules.for_machine(assembler, true)))
    assert(best(part_modules.for_machine(prototypes.entity["beacon"])) == "speed-module-3", "a beacon takes another module")
    local names = parts.names_of(part_modules.for_machine(furnace))
    assert(table.concat(names, ","):find("efficiency-module-3", 1, true), "a furnace does not take efficiency modules")
    assert(not table.concat(names, ","):find("productivity", 1, true), "a furnace takes productivity modules")
  end)

  test("can build a part by the rule of the generator exactly when it could by the name, in every state of research", function()
    local force = game.forces.player
    local names = every_entity_name()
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
