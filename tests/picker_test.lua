-- tests/picker_test.lua
-- Which recipes the window offers, in the real game (scripts/generator/recipes/unlocked.lua): the recipes the force has unlocked and that are not hidden, and the
-- recipes the picker shows for the filters it is given, which the game itself works out (`prototypes.get_recipe_filtered` takes the filters of a
-- `choose-elem-button` of recipes).
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local messages = require("scripts.messages")
local policies = require("scripts.generator.parts.policies")
local recipes = require("scripts.generator.recipes.unlocked")

---@param list string[]
---@return table<string, true>
local function set_of(list)
  local set = {}
  for _, name in ipairs(list) do
    set[name] = true
  end
  return set
end

-- The names of the recipes the picker shows for a force, as a set.
---@param force LuaForce
---@return table<string, true>
local function shown_to(force)
  local shown = {}
  for name in pairs(prototypes.get_recipe_filtered(recipes.picker_filters(force))) do
    shown[name] = true
  end
  return shown
end

describe("the recipes on offer", function()
  local force

  before_each(function()
    force = game.forces.player
  end)

  test("a force that has researched nothing is offered the recipes it starts with, and no recipe that is locked or hidden", function()
    force.reset()

    local offered = recipes.unlocked(force)

    local names = set_of(offered)
    assert(names["iron-plate"] and names["iron-gear-wheel"], "a recipe the game starts with is not on offer")
    assert(not names["uranium-processing"] and not names["advanced-oil-processing"], "a recipe of later research is on offer")
    for _, name in ipairs(offered) do
      assert(force.recipes[name].enabled, name .. " is on offer but locked")
      assert(not prototypes.recipe[name].hidden, name .. " is on offer but hidden")
    end
  end)

  test("the names are in order", function()
    force.research_all_technologies()

    local offered = recipes.unlocked(force)

    local sorted = {table.unpack(offered)}
    table.sort(sorted)
    assert(table.concat(sorted, ",") == table.concat(offered, ","), "the names are not sorted")
  end)

  test("once everything is researched, every recipe that is not hidden and makes something is on offer", function()
    force.reset()
    force.research_all_technologies()

    local names = set_of(recipes.unlocked(force))

    for name, prototype in pairs(prototypes.recipe) do
      local pickable = not prototype.hidden and #prototype.products > 0
      assert(names[name] == (pickable or nil), name .. (pickable and " is not on offer" or " is hidden or makes nothing, and is on offer"))
    end
    assert(not names["parameter-0"], "the placeholder of a blueprint parameter is on offer")
  end)

  test("a recipe that is locked is left out, and not the recipes of what is made from it", function()
    force.research_all_technologies()
    force.recipes["iron-gear-wheel"].enabled = false

    local names = set_of(recipes.unlocked(force))
    force.recipes["iron-gear-wheel"].enabled = true

    assert(not names["iron-gear-wheel"], "a locked recipe is on offer")
    assert(names["inserter"] and names["iron-plate"], "the recipes of what is made from the gear are not on offer")
  end)
end)

-- The names of the recipes the picker of the window shows for a force: those of what it can build the machines of.
---@param force LuaForce
---@return table<string, true>
local function shown_on_offer(force)
  local shown = {}
  for name in pairs(prototypes.get_recipe_filtered(generator.picker_filters(force))) do
    shown[name] = true
  end
  return shown
end

describe("the recipes on offer to a force that cannot build the machines of some", function()
  local force

  before_each(function()
    force = game.forces.player
    force.reset()
  end)

  after_each(function()
    force.research_all_technologies()
  end)

  test("a force at the start of the game is offered what its furnaces make, and not what is made in the assembling machine, which Automation unlocks", function()
    local on_offer = set_of(generator.recipes_on_offer(force))

    assert(on_offer["iron-plate"] and on_offer["copper-plate"], "a recipe made in a furnace is not on offer")
    assert(not on_offer["iron-gear-wheel"], "the gear is on offer, though the force cannot build the assembling machine 1")
    assert(not on_offer["electronic-circuit"], "the circuit is on offer, though the force cannot build the assembling machine 1")
  end)

  test("the picker shows the same: the recipes made in the furnace, and not what the assembling machine makes", function()
    local shown = shown_on_offer(force)

    assert(shown["iron-plate"], "the picker does not show the recipe of the iron plate")
    assert(not shown["iron-gear-wheel"], "the picker shows the gear, though the force cannot build the assembling machine 1")
  end)

  test("the recipes made in the assembling machine are on offer once the force researches it, and so is the recipe of what they make", function()
    force.technologies["automation"].researched = true

    local on_offer = set_of(generator.recipes_on_offer(force))
    local shown = shown_on_offer(force)

    assert(on_offer["iron-gear-wheel"] and shown["iron-gear-wheel"], "the gear is not on offer after Automation")
  end)

  test("the generator refuses a recipe made in a machine the force cannot build, naming the machine, and the line under the rate field says it", function()
    local result, message = generator.generate("iron-gear-wheel", 60, force)
    local line = generator.max_rate_message("iron-gear-wheel", force)

    assert(result == nil, "a blueprint was made")
    assert(serpent.line(message) == serpent.line(messages.machine_locked("assembling-machine-1")), "the reason is " .. serpent.line(message, {comment = false}))
    assert(serpent.line(line) == serpent.line(message), "the line under the rate field is " .. serpent.line(line, {comment = false}))
  end)

  test("a recipe whose own machine the force can build is refused for a machine further down its tree, naming that machine", function()
    force.technologies["automation"].researched = true
    force.recipes["stone-furnace"].enabled = false

    local result, message = generator.generate("iron-gear-wheel", 60, force)

    assert(result == nil, "a blueprint was made")
    assert(serpent.line(message) == serpent.line(messages.machine_locked("stone-furnace")), "the reason is " .. serpent.line(message, {comment = false}))
  end)

  test("with every machine researched, the recipes on offer are all that the force has unlocked, as before", function()
    force.research_all_technologies()

    assert(table.concat(generator.recipes_on_offer(force), ",") == table.concat(recipes.unlocked(force), ","), "some recipe is left out")
  end)

  test("with the policy of what is made, the recipes on offer are those of the machines the force has made", function()
    force.research_all_technologies()
    local when_made = {policies = {unlock = policies.unlock_when_made(true)}}
    for _, surface in pairs(game.surfaces) do
      force.get_item_production_statistics(surface).clear()
      force.get_entity_build_count_statistics(surface).clear()
    end

    local before = set_of(generator.recipes_on_offer(force, when_made))
    force.get_item_production_statistics(game.surfaces[1]).set_input_count("stone-furnace", 1)
    local after = set_of(generator.recipes_on_offer(force, when_made))

    assert(not before["iron-plate"], "a recipe is on offer though the force has made no furnace")
    assert(after["iron-plate"], "the recipe of the iron plate is not on offer, though the force has made a furnace")
    assert(not after["iron-gear-wheel"], "the gear is on offer though the force has made no assembling machine")
  end)
end)

describe("the filters of the picker of recipes", function()
  local force

  before_each(function()
    force = game.forces.player
    force.reset()
    force.research_all_technologies()
  end)

  test("show every recipe a player can pick, the recipes that make a fluid and the recipes that empty a barrel included", function()
    local shown = shown_to(force)

    for _, name in ipairs(recipes.unlocked(force)) do
      if name ~= "kovarex-enrichment-process" then -- the next test is about the Kovarex process
        assert(shown[name], name .. " is on offer, and the picker does not show it")
      end
    end
    assert(shown["empty-water-barrel"] and shown["empty-crude-oil-barrel"], "the recipes that empty a barrel of water or of crude oil are not shown")
    assert(shown["advanced-oil-processing"] and shown["uranium-processing"], "a recipe of oil or of uranium is not shown")
  end)

  test("leave out the Kovarex process, which makes more of an item it takes, and keep the recipes that make the item or take it", function()
    local shown = shown_to(force)

    assert(not shown["kovarex-enrichment-process"], "the Kovarex process is in the picker")
    assert(shown["uranium-processing"] and shown["uranium-fuel-cell"], "a recipe that makes or takes uranium-235 is not shown")
  end)

  test("show no hidden recipe", function()
    for name in pairs(shown_to(force)) do
      assert(not prototypes.recipe[name].hidden, name .. " is hidden and shown")
    end
  end)

  test("show the recipes a force has unlocked, and leave out what it has not researched", function()
    force.reset()

    local shown = shown_to(force)

    assert(shown["iron-plate"] and shown["iron-gear-wheel"], "a recipe the game starts with is not shown")
    assert(not shown["uranium-processing"] and not shown["advanced-oil-processing"], "a recipe of later research is shown")
  end)
end)

describe("the products a player picks one of", function()
  test("the oils of advanced oil processing, with the petroleum gas to start with", function()
    local choice = assert(recipes.product_choice("advanced-oil-processing"))

    local names = {table.unpack(choice.names)}
    table.sort(names)
    assert(choice.type == "fluid" and choice.default == "petroleum-gas", "not a choice of fluids with the gas to start with")
    assert(table.concat(names, ",") == "heavy-oil,light-oil,petroleum-gas", "the oils are " .. table.concat(names, ","))
  end)

  test("the two items of uranium processing, with the uranium-235 to start with", function()
    local choice = assert(recipes.product_choice("uranium-processing"))

    local names = {table.unpack(choice.names)}
    table.sort(names)
    assert(choice.type == "item" and choice.default == "uranium-235", "not a choice of items with the uranium-235 to start with")
    assert(table.concat(names, ",") == "uranium-235,uranium-238", "the items are " .. table.concat(names, ","))
  end)

  test("none for a recipe that makes one thing, or one the config names no product to start with, or one the game does not have", function()
    assert(recipes.product_choice("iron-plate") == nil, "a recipe of one product has a choice")
    assert(recipes.product_choice("basic-oil-processing") == nil, "a recipe the config names no product for has a choice")
    assert(recipes.product_choice("not-a-recipe") == nil, "a recipe the game does not have has a choice")
  end)
end)

describe("the kind of product of a recipe, which says whether the window shows the chest or the tank", function()
  test("an item for the recipes that make items, the ones that make two of them and the one that fills a barrel", function()
    for _, name in ipairs({"iron-plate", "electronic-circuit", "uranium-processing", "solid-fuel-from-light-oil", "water-barrel", "plastic-bar"}) do
      assert(recipes.product_kind(name) == "item", name .. " is " .. tostring(recipes.product_kind(name)))
    end
  end)

  test("a fluid for the recipes that make fluids, the ones that make several of them and the ones that empty a barrel", function()
    for _, name in ipairs({"basic-oil-processing", "advanced-oil-processing", "light-oil-cracking", "sulfuric-acid", "lubricant", "empty-water-barrel", "empty-crude-oil-barrel"}) do
      assert(recipes.product_kind(name) == "fluid", name .. " is " .. tostring(recipes.product_kind(name)))
    end
  end)

  test("none for a recipe the game does not have, and a kind for every recipe on offer once everything is researched", function()
    assert(recipes.product_kind("not-a-recipe") == nil, "a recipe the game does not have has a kind")
    for name in pairs(shown_to(game.forces.player)) do
      local kind = recipes.product_kind(name)
      assert(kind == "item" or kind == "fluid", name .. " is " .. tostring(kind))
    end
  end)
end)
