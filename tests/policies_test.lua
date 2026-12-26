-- tests/policies_test.lua
-- The policies of the generator (scripts/generator/policies.lua) on the game's own prototypes: a policy given to a call changes which belt, machine,
-- module and recipe the blueprint is made with, where the default policies (the golden file of tests/generation_test.lua) make what they always did, and the
-- call after it, with none, feels nothing of it.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local policies = require("scripts.generator.policies")
local recipe_makers = require("scripts.generator.recipe_makers")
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
