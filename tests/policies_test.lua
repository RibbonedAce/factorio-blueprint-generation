-- tests/policies_test.lua
-- The policies of the generator (scripts/generator/parts/policies.lua) on the game's own prototypes: a policy given to a call changes which belt, machine,
-- module and recipe the blueprint is made with, where the default policies (the golden file of tests/generation_test.lua) make what they always did, and the
-- call after it, with none, feels nothing of it.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local policies = require("scripts.generator.parts.policies")
local recipe_makers = require("scripts.generator.recipes.makers")
local recipe_tree = require("scripts.generator.recipes.tree")
local placed = require("tests.support.placed")
local unlock = require("tests.support.unlock")

-- The first of the candidates: a policy that prefers the weakest.
local function weakest(candidates)
  return candidates[1]
end

-- The names of what the blueprint is made of, each once.
---@param result bpgen.Generated
---@return table<string, true>
local function names_in(result)
  local names = {}
  for _, entity in ipairs(result.entities) do
    names[entity.name] = true
  end
  return names
end

-- The names of the modules the blueprint asks for, each once.
---@param result bpgen.Generated
---@return table<string, true>
local function modules_in(result)
  local names = {}
  for _, entity in ipairs(result.entities) do
    for _, request in ipairs(entity.items or {}) do
      names[request.id.name] = true
    end
  end
  return names
end

-- The names of the modules the machines of the blueprint ask for (not the beacons, which hold speed modules whatever the machines take), each once.
---@param result bpgen.Generated
---@return table<string, true>
local function machine_modules_in(result)
  local names = {}
  for _, entity in ipairs(result.entities) do
    for _, request in ipairs(entity.name ~= "beacon" and entity.items or {}) do
      names[request.id.name] = true
    end
  end
  return names
end

-- The force with everything researched.
---@return LuaForce
local function everything()
  local force = game.forces.player
  unlock.apply(force, unlock.STATES.everything)
  return force
end

describe("the policies of the generator", function()
  test("the belts of the best tier by default, and of the first tier when the policy of the belts takes the first", function()
    local force = everything()

    local default = assert(generator.generate("iron-plate", 30, force))
    local slowest = assert(generator.generate("iron-plate", 30, force, nil, {policies = {belt = {id = "slowest", choose = weakest}}}))

    assert(names_in(default)["express-transport-belt"], "the best belt is not the express belt")
    assert(names_in(slowest)["transport-belt"], "the slowest policy builds no basic belt")
    assert(not names_in(slowest)["express-transport-belt"], "the slowest policy builds an express belt")
    assert(not names_in(slowest)["express-underground-belt"], "the slowest policy builds an express underground belt")
  end)

  test("the furnaces of the best kind by default, and the weakest when the policy of the machines takes the first", function()
    local force = everything()

    local default = assert(generator.generate("iron-plate", 30, force))
    local slowest = assert(generator.generate("iron-plate", 30, force, nil, {policies = {machine = {id = "weakest", choose = weakest}}}))

    assert(names_in(default)["electric-furnace"], "the best furnace is not the electric furnace")
    assert(names_in(slowest)["stone-furnace"], "the weakest policy builds no stone furnace")
    assert(not names_in(slowest)["electric-furnace"], "the weakest policy builds an electric furnace")
  end)

  test("productivity modules where a recipe takes them by default, and the efficiency modules when the policy of the modules offers no other kind", function()
    local force = everything()
    local efficiency_only = {id = "efficiency", offered = function(available) return {efficiency = available.efficiency} end}

    local default = assert(generator.generate("electronic-circuit", 30, force))
    local changed = assert(generator.generate("electronic-circuit", 30, force, nil, {policies = {module = efficiency_only}}))

    assert(modules_in(default)["productivity-module-3"], "the default asks for no productivity module")
    assert(modules_in(changed)["efficiency-module-3"], "the policy asks for no efficiency module")
    assert(not modules_in(changed)["productivity-module-3"], "the policy asks for a productivity module")
    assert(not modules_in(changed)["speed-module-3"], "the policy asks for a speed module")
  end)

  test("speed modules in the machines that take several when the player ranks speed before productivity, and efficiency modules in every machine when energy comes first", function()
    local force = everything()
    local speed_first = policies.module_ranking({"speed", "productivity", "energy", "pollution"})
    local energy_first = policies.module_ranking({"energy", "speed", "productivity", "pollution"})

    local default = assert(generator.generate("electronic-circuit", 600, force))
    local speed = assert(generator.generate("electronic-circuit", 600, force, nil, {policies = {module = speed_first}}))
    local energy = assert(generator.generate("electronic-circuit", 600, force, nil, {policies = {module = energy_first}}))

    assert(machine_modules_in(default)["productivity-module-3"], "the default asks for no productivity module")
    assert(machine_modules_in(speed)["speed-module-3"], "speed first asks for no speed module")
    assert(not machine_modules_in(speed)["productivity-module-3"], "speed first asks for a productivity module")
    assert(machine_modules_in(energy)["efficiency-module-3"], "energy first asks for no efficiency module")
    assert(not machine_modules_in(energy)["speed-module-3"], "energy first asks for a speed module in a machine")
    assert(not machine_modules_in(energy)["productivity-module-3"], "energy first asks for a productivity module")
  end)

  test("the tier of the modules follows the depth of the step: the final step takes tier 3, its ingredients tier 2 and the steps below tier 1", function()
    local result = assert(generator.generate("electronic-circuit", 600, everything()))

    local names, furnaces = {}, {}
    for _, entity in ipairs(result.entities) do
      local request = entity.items and entity.items[1]
      if entity.name == "electric-furnace" and request then
        furnaces[request.id.name] = true
      elseif entity.recipe and request then
        names[entity.recipe] = request.id.name
      end
    end
    assert(names["electronic-circuit"] == "productivity-module-3", "the circuits take " .. tostring(names["electronic-circuit"]))
    assert(names["copper-cable"] == "productivity-module-2", "the cables take " .. tostring(names["copper-cable"]))
    assert(furnaces["productivity-module-2"] and furnaces["productivity-module"], "the iron plates take tier 2 and the copper plates tier 1")
    assert(not furnaces["productivity-module-3"], "a furnace takes tier 3")
  end)

  -- The module items asked of the machines of a blueprint, by what they make: the first request of each assembling machine by its recipe, and the set of those
  -- of the electric furnaces (which have no recipe in the blueprint).
  ---@param blueprint bpgen.Generated
  ---@return table<string, string> by_recipe
  ---@return table<string, true> furnaces
  local function modules_asked(blueprint)
    local by_recipe, furnaces = {}, {}
    for _, entity in ipairs(blueprint.entities) do
      local request = entity.items and entity.items[1]
      if entity.name == "electric-furnace" and request then
        furnaces[request.id.name] = true
      elseif entity.recipe and request then
        by_recipe[entity.recipe] = request.id.name
      end
    end
    return by_recipe, furnaces
  end

  test("the tiers the player allows replace the others: with tiers 2 and 3 the 1s become 2s, with 1 and 3 the 2s become 1s", function()
    local force = everything()

    local by_recipe, furnaces = modules_asked(assert(generator.generate("electronic-circuit", 600, force, nil, {policies = {module_tier = policies.module_tiers({2, 3})}})))
    assert(by_recipe["electronic-circuit"] == "productivity-module-3" and by_recipe["copper-cable"] == "productivity-module-2", "the machines of 2 and 3 take another tier")
    assert(furnaces["productivity-module-2"] and not furnaces["productivity-module"], "a furnace takes tier 1 though only 2 and 3 are allowed")

    by_recipe, furnaces = modules_asked(assert(generator.generate("electronic-circuit", 600, force, nil, {policies = {module_tier = policies.module_tiers({1, 3})}})))
    assert(by_recipe["electronic-circuit"] == "productivity-module-3" and by_recipe["copper-cable"] == "productivity-module", "the cables do not take tier 1")
    assert(furnaces["productivity-module"] and not furnaces["productivity-module-2"], "a furnace takes tier 2 though only 1 and 3 are allowed")
  end)

  test("a single tier allowed gives every machine that tier, and none gives no modules and no beacons", function()
    local force = everything()

    local by_recipe, furnaces = modules_asked(assert(generator.generate("electronic-circuit", 600, force, nil, {policies = {module_tier = policies.module_tiers({1})}})))
    assert(by_recipe["electronic-circuit"] == "productivity-module" and by_recipe["copper-cable"] == "productivity-module", "tier 1 only is not in every assembling machine")
    assert(furnaces["productivity-module"] and not furnaces["productivity-module-2"] and not furnaces["productivity-module-3"], "a furnace takes another tier than 1")

    local none = assert(generator.generate("electronic-circuit", 600, force, nil, {policies = {module_tier = policies.module_tiers({})}}))
    for _, entity in ipairs(none.entities) do
      assert(entity.name ~= "beacon", "a beacon with no module tier allowed")
      assert(not entity.items or #entity.items == 0, entity.name .. " has modules with no module tier allowed")
    end
  end)

  test("a blueprint with the tiers 1 and 3 allowed is built in the real game: sound", function()
    async(600)
    local force = everything()

    placed.assert_sound(assert(generator.generate("electronic-circuit", 600, force, nil, {policies = {module_tier = policies.module_tiers({1, 3})}})))
  end)

  test("beacons of efficiency modules where machines with productivity modules use more energy than a beacon does, when energy is ranked before speed", function()
    local force = everything()
    local ranking = policies.module_ranking({"productivity", "energy", "speed", "pollution"})

    local default = assert(generator.generate("electronic-circuit", 600, force))
    local result = assert(generator.generate("electronic-circuit", 600, force, nil, {policies = {module = ranking}}))

    local function beacon_modules(blueprint)
      local names = {}
      for _, entity in ipairs(blueprint.entities) do
        for _, request in ipairs(entity.name == "beacon" and entity.items or {}) do
          names[request.id.name] = true
        end
      end
      return names
    end
    assert(beacon_modules(default)["speed-module-3"], "the default beacons hold no speed module")
    assert(beacon_modules(result)["efficiency-module-3"], "the beacons hold no efficiency module")
    assert(not beacon_modules(result)["speed-module-3"], "the beacons hold a speed module")
    assert(machine_modules_in(result)["productivity-module-3"], "the machines take no productivity module")
  end)

  test("a blueprint with beacons of efficiency modules is built in the real game: sound", function()
    async(600)
    local force = everything()
    local ranking = policies.module_ranking({"productivity", "energy", "speed", "pollution"})

    placed.assert_sound(assert(generator.generate("electronic-circuit", 600, force, nil, {policies = {module = ranking}})))
  end)

  test("a blueprint with the modules ranked another way is built in the real game: sound, with the modules in the machines", function()
    async(600)
    local force = everything()
    local result = assert(generator.generate("electronic-circuit", 600, force, nil,
      {policies = {module = policies.module_ranking({"energy", "speed", "productivity", "pollution"})}}))

    placed.assert_sound(result)
  end)

  test("the recipe that makes solid fuel by the rule of the funnel by default, and the first by name when the policy of the makers says so", function()
    everything()
    local by_name = {id = "by-name", better = function(first, second) return first.recipe.name < second.recipe.name end}
    local default = recipe_makers.maker_of("item", "solid-fuel")

    local changed = policies.run({maker = by_name}, function() return recipe_makers.maker_of("item", "solid-fuel") end)

    assert(default == "solid-fuel-from-petroleum-gas", "the default maker of solid fuel is " .. tostring(default))
    assert(changed == "solid-fuel-from-heavy-oil", "the maker of solid fuel by name is " .. tostring(changed))
  end)

  test("a policy of the makers is told which thing it chooses the maker of", function()
    everything()
    local told
    local asks = {id = "asks-maker", better = function(first, second, context)
      told = context
      return first.recipe.name < second.recipe.name
    end}

    policies.run({maker = asks}, function() recipe_makers.maker_of("item", "solid-fuel") end)

    assert(told and told.kind == "item" and told.name == "solid-fuel", "the makers were told something else")
  end)

  test("furnaces that burn fuel where a policy of the energy source puts burner first, and the electric furnace by default", function()
    local force = everything()
    local burner_first = {id = "burner", lead = function(entry) return {entry.source_kind == "burner" and 1 or 0} end}

    local default = assert(generator.generate("iron-plate", 30, force))
    local burner = assert(generator.generate("iron-plate", 30, force, nil, {policies = {energy_source = burner_first}}))

    assert(names_in(default)["electric-furnace"], "the default does not build the electric furnace")
    assert(names_in(burner)["steel-furnace"], "the burner policy builds no steel furnace")
    assert(not names_in(burner)["electric-furnace"], "the burner policy builds an electric furnace")
  end)

  test("a policy of the machines is told the item of its row: the plates and the gears of one blueprint are told apart", function()
    local force = everything()
    local told = {}

    generator.generate("iron-gear-wheel", 30, force, nil, {policies = {machine = {id = "asks", choose = function(candidates, context)
      told[context.item_name] = context.recipe_name
      return candidates[#candidates]
    end}}})

    assert(told["iron-plate"] == "iron-plate" and told["iron-gear-wheel"] == "iron-gear-wheel", "the machines were told something else")
  end)

  -- The step of the tree for an item, looked for below `stage`.
  ---@param stage bpgen.StageData
  ---@param item string
  ---@return bpgen.StageData|nil
  local function row_of(stage, item)
    if stage.item == item then
      return stage
    end
    for _, supplier in ipairs(stage.suppliers) do
      local found = row_of(supplier, item)
      if found then
        return found
      end
    end
    return nil
  end

  -- The tree of the electronic circuit with the policies in `set` in effect: its rows are the circuit, the copper cable and the plates.
  ---@param set table
  ---@return bpgen.StageData
  local function circuit_tree(set)
    local force = everything()
    return policies.run(set, function()
      return assert(recipe_tree.read_root(prototypes.recipe["electronic-circuit"], force))
    end)
  end

  test("the modules of one row are another kind than those of the others when the policy of the modules offers that for the row", function()
    local only_efficiency = {id = "cable-efficiency", offered = function(available, context)
      if context.item_name == "copper-cable" then
        return {efficiency = available.efficiency}
      end
      return available
    end}

    local default, changed = circuit_tree({}), circuit_tree({module = only_efficiency})

    assert(default.modules.productivity and row_of(default, "copper-cable").modules.productivity, "the default gives no productivity modules to both rows")
    assert(changed.modules.productivity, "the row of the circuit lost its productivity modules")
    local cable = row_of(changed, "copper-cable").modules
    -- the cables make what the circuit takes, so they take the tier below the best (see `module_tiers`)
    assert(cable.productivity == nil and cable.efficiency == "efficiency-module-2", "the cable row has " .. serpent.line(cable))
  end)

  test("one row has no beacon when the policy of the beacons gives it none, and the others keep theirs", function()
    local none_for_cables = {id = "no-cable-beacon", choose = function(candidates, context)
      return context.item_name ~= "copper-cable" and candidates[#candidates] or nil
    end}

    local default, changed = circuit_tree({}), circuit_tree({beacon = none_for_cables})

    assert(row_of(default, "copper-cable").beacon, "the default has no beacon for the cable row")
    assert(row_of(changed, "copper-cable").beacon == nil, "the cable row has a beacon")
    assert(changed.beacon, "the row of the circuit lost its beacon")
  end)

  test("one row has another inserter when the policy of the inserters chooses it for the row, and the blueprint is laid out with it", function()
    local fast_for_cables = {id = "cable-fast", choose = function(candidates, context)
      if context.role == "plain" and context.item_name == "copper-cable" then
        return candidates[#candidates]
      end
      return context.role == "plain" and candidates[1] or candidates[#candidates]
    end}
    local force = everything()

    local default, changed = circuit_tree({}), circuit_tree({inserter = fast_for_cables})
    local before = assert(generator.generate("electronic-circuit", 30, force))
    local after = assert(generator.generate("electronic-circuit", 30, force, nil, {policies = {inserter = fast_for_cables}}))

    assert(row_of(default, "copper-cable").inserters.names.inserter == "inserter", "the default cable row has not the plain inserter")
    assert(row_of(changed, "copper-cable").inserters.names.inserter == "fast-inserter", "the cable row has " .. row_of(changed, "copper-cable").inserters.names.inserter)
    assert(changed.inserters.names.inserter == "inserter", "the row of the circuit has " .. changed.inserters.names.inserter)
    assert(not names_in(before)["fast-inserter"], "the default blueprint has fast inserters")
    assert(names_in(after)["fast-inserter"], "the blueprint of the row's inserters has no fast inserter")
    assert(names_in(after)["inserter"], "the other rows lost the plain inserter")
  end)

  -- The names of the chests a blueprint is made of, sorted.
  ---@param result bpgen.Generated
  ---@return string
  local function chests_in(result)
    local found = {}
    for name in pairs(names_in(result)) do
      if name:find("chest", 1, true) then
        found[#found + 1] = name
      end
    end
    table.sort(found)
    return table.concat(found, " ")
  end

  -- A policy of the chests that takes the weakest for an item and the best for every other.
  ---@param item string
  ---@return table
  local function weakest_chest_for(item)
    return {id = "weakest-for-" .. item, choose = function(candidates, context)
      return context.item_name == item and candidates[1] or candidates[#candidates]
    end}
  end

  test("the chest an item goes into is the one the policy of the chests chooses for that item, and the other items keep theirs", function()
    local force = everything()

    local default = assert(generator.generate("empty-water-barrel", 30, force))
    local for_barrels = assert(generator.generate("empty-water-barrel", 30, force, nil, {policies = {chest = weakest_chest_for("barrel")}}))
    local for_fuel = assert(generator.generate("empty-water-barrel", 30, force, nil, {policies = {chest = weakest_chest_for("solid-fuel")}}))

    assert(chests_in(for_barrels) == "wooden-chest", "the barrels' chest is " .. chests_in(for_barrels))
    assert(chests_in(default) ~= "wooden-chest" and chests_in(default) ~= "", "the default chest is " .. chests_in(default))
    assert(chests_in(for_fuel) == chests_in(default), "a policy for another item changed the barrels' chest to " .. chests_in(for_fuel))
  end)

  test("a recipe whose item has no chest is refused with a message when the policy of the chests gives none for it", function()
    local force = everything()
    local none_for_barrels = {id = "no-barrel-chest", choose = function(candidates, context)
      return context.item_name ~= "barrel" and candidates[#candidates] or nil
    end}

    local result, message = generator.generate("empty-water-barrel", 30, force, nil, {policies = {chest = none_for_barrels}})

    assert(result == nil and message ~= nil, "the recipe was not refused")
  end)

  -- The best belts for the blueprint, and the slowest tier that carries what a place has to carry for the belts of each place: the policy the generator ships.
  local slowest_that_carries = policies.shipped.belt.slowest.choose

  test("the belts between the steps of a blueprint are of the slowest tier that carries them where the policy of the belts says so, and the rest of the blueprint keeps the best", function()
    local force = everything()

    local default = assert(generator.generate("electronic-circuit", 30, force))
    local tiered = assert(generator.generate("electronic-circuit", 30, force, nil, {policies = {belt = {id = "by-place", choose = slowest_that_carries}}}))

    assert(not names_in(default)["transport-belt"], "the default blueprint has basic belts")
    assert(names_in(tiered)["transport-belt"], "no belt of the blueprint has the basic tier")
    assert(names_in(tiered)["express-transport-belt"], "the rest of the blueprint lost the best tier")
    assert(#default.entities == #tiered.entities, "the blueprint has " .. #tiered.entities .. " entities, and had " .. #default.entities .. ": more than the belts changed")
  end)

  test("a blueprint with belts of two tiers passes the oracle in the real game: every inserter has what it takes from and drops on, and every belt is joined", function()
    local force = everything()
    async(600)

    local tiered = assert(generator.generate("electronic-circuit", 30, force, nil, {policies = {belt = {id = "by-place", choose = slowest_that_carries}}}))

    placed.assert_sound(tiered)
  end)

  test("a blueprint with belts of two tiers makes its product when it runs", function()
    local force = everything()
    async(3600 * 35)

    local tiered = assert(generator.generate("electronic-circuit", 30, force, nil, {policies = {belt = {id = "by-place", choose = slowest_that_carries}}}))

    placed.assert_makes(tiered, "electronic-circuit", 30)
  end)

  test("nothing of a policy is left behind: the next call with none builds the blueprint it built before", function()
    local force = everything()
    local before = assert(generator.generate("iron-plate", 30, force))
    generator.generate("iron-plate", 30, force, nil, {policies = {belt = {id = "slowest", choose = weakest}, machine = {id = "weakest", choose = weakest}}})

    local after = assert(generator.generate("iron-plate", 30, force))

    assert(#before.entities == #after.entities, "the blueprint has " .. #after.entities .. " entities, and had " .. #before.entities)
    assert(before.description == after.description, "the description changed: " .. after.description)
    assert(recipe_makers.maker_of("item", "solid-fuel") == "solid-fuel-from-petroleum-gas", "the maker of solid fuel is not the default one")
    assert(policies.signature() == "default", "the policies in effect are " .. policies.signature())
  end)
end)
