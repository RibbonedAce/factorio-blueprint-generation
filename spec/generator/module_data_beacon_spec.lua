-- spec/generator/module_data_beacon_spec.lua
-- The beacon the force can build, the speed it gives the machines it reaches, and the request a blueprint makes for its modules
-- (scripts/generator/module_data.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local module_data = require("scripts.generator.module_data")

local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local amount_of = builders.amount_of
local fake_force = builders.fake_force

describe("module_data, for beacons", function()
  -- Sets the fake game, with an assembling machine of speed 1 and two slots, the gear recipe, the modules of the first `tiers` tiers (one
  -- unless the changes say), and the beacon of the base game (3 x 3, two slots, effectivity 1.5) unless they say otherwise.
  local function game(changes)
    changes = changes or {}
    local recipe = builders.merged({energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}, changes.recipe)
    _G.prototypes = builders.fake_prototypes{
      module_tiers = changes.tiers or 1,
      beacon = changes.beacon == nil and true or changes.beacon,
      machines = {["assembler"] = a_machine(builders.merged({crafting_speed = 1, size = 3, module_slots = 2}, changes.machine))},
      recipes = {["iron-gear-wheel"] = a_recipe(recipe)},
    }
  end

  local function beacon_of(force)
    local force_with_research = force or fake_force{}
    return module_data.beacon(force_with_research, module_data.available(force_with_research))
  end

  -- What `apply` leaves of the step of the gear recipe in the assembler, for a force that has researched everything but what it locks.
  local function applied(force)
    local researched = force or fake_force{}
    local available = module_data.available(researched)
    local stage = {
      recipe = {name = "iron-gear-wheel", products = {{name = "iron-gear-wheel", amount = 1, type = "item"}}}, machine_speed = 1,
    }
    module_data.apply(stage, prototypes.entity["assembler"], available, module_data.beacon(researched, available))
    return stage
  end

  describe("beacon", function()
    it("gives the beacon with the best speed module the force has researched in every slot", function()
      game{tiers = 3}

      local beacon = beacon_of(fake_force{locked = {"speed-module-3"}})

      assert.are.same({"beacon", "speed-module-2", 2}, {beacon.name, beacon.module, beacon.slots})
    end)

    it("gives the speed it adds to a machine it reaches alone: its effectivity times the speed of its modules", function()
      game{tiers = 3}

      local beacon = beacon_of()

      assert.near(1.5, beacon.bonus, 1e-9) -- 1.5 x two modules of +50 %
    end)

    it("gives none without a force", function()
      game()

      assert.is_nil(module_data.beacon(nil, module_data.available(fake_force{})))
    end)

    it("gives none when the force has not researched the beacon", function()
      game()

      assert.is_nil(beacon_of(fake_force{locked = {"beacon"}}))
    end)

    it("gives none when the game has no beacon", function()
      game{beacon = false}

      assert.is_nil(beacon_of())
    end)

    it("gives none without a speed module, which every beacon of a blueprint holds", function()
      game()

      assert.is_nil(beacon_of(fake_force{locked = {"speed-module"}}))
    end)

    it("gives none when the beacon takes no speed effect", function()
      game{beacon = {allowed_effects = {"consumption"}}}

      assert.is_nil(beacon_of())
    end)

    it("stops at a beacon that is not 3 x 3, which the layout cannot draw", function()
      game{beacon = {size = 5}}

      assert.has_error(function() beacon_of() end, "generator: the layout draws a beacon of 3 x 3 whose area reaches 3 tiles, which beacon is not")
    end)

    it("stops at a beacon whose area reaches further than 3 tiles, which would reach machines beside the two of a pair", function()
      game{beacon = {supply_area_distance = 4}}

      assert.has_error(function() beacon_of() end, "generator: the layout draws a beacon of 3 x 3 whose area reaches 3 tiles, which beacon is not")
    end)

    it("stops at a beacon that gives a machine less than all its effect when it is the only one that reaches it", function()
      game{beacon = {profile = {0.5}}}

      assert.has_error(function() beacon_of() end, "generator: a machine that one beacon reaches does not get all of its effect")
    end)
  end)

  describe("apply, with a beacon", function()
    it("gives the speed the machines have with a beacon: their own modules and the beacon's added up", function()
      game()

      local stage = applied(fake_force{locked = {"productivity-module"}})

      assert.near(2, stage.boosted_speed, 1e-9) -- 1 x (1 + two speed modules of +20 % + 1.5 x two of +20 %)
    end)

    it("takes what the productivity modules of the machines take from the beacon's speed", function()
      game{recipe = {productivity = true}}

      local stage = applied()

      assert.near(1.5, stage.boosted_speed, 1e-9) -- 1 x (1 - two modules of 5 % + 1.5 x two of 20 %)
    end)

    it("counts the speed as one sum before the least a machine can have", function()
      game{recipe = {productivity = true}}
      prototypes.item["productivity-module"].module_effects = {productivity = 0.04, speed = -0.6}

      local stage = applied()

      assert.near(0.4, stage.boosted_speed, 1e-9) -- 1 + (-1.2 + 0.6) is 0.4, where the least speed of 0.2 with the 0.6 would be 0.8
    end)

    it("gives machines without module slots no boosted speed", function()
      game{machine = {module_slots = false}}

      assert.is_nil(applied().boosted_speed)
    end)

    it("gives machines that do not allow the speed effect no boosted speed", function()
      game{machine = {allowed_effects = {"consumption"}}}

      assert.is_nil(applied().boosted_speed)
    end)

    it("gives a recipe that does not allow the speed effect no boosted speed", function()
      game()
      prototypes.recipe["iron-gear-wheel"].allowed_effects.speed = false

      assert.is_nil(applied().boosted_speed)
    end)

    it("gives no boosted speed to a force that cannot build the beacon", function()
      game()

      assert.is_nil(applied(fake_force{locked = {"beacon"}}).boosted_speed)
    end)

    it("keeps the speed of the machines without a beacon as it is", function()
      game()

      assert.near(1.4, applied().machine_speed, 1e-9) -- two speed modules of +20 %
    end)

    it("names the beacon the machines are given", function()
      game()

      assert.are.equal("beacon", applied().beacon.name)
    end)
  end)

  describe("beacon_items", function()
    it("asks for the speed module in every slot of the beacon, from the first", function()
      game{tiers = 3}

      local items = module_data.beacon_items(beacon_of())

      assert.are.same({{id = {name = "speed-module-3"}, items = {in_inventory = {
        {inventory = "beacon_modules", stack = 0}, {inventory = "beacon_modules", stack = 1},
      }}}}, items)
    end)
  end)

  describe("beacon_shape", function()
    it("gives the beacon and what it asks for to a step planned with beacons", function()
      game()
      local stage = applied()

      local shape = module_data.beacon_shape(stage, true)

      assert.are.same({"beacon", "speed-module"}, {shape.name, shape.modules[1].id.name})
    end)

    it("gives nothing to a step planned without them", function()
      game()
      local stage = applied()

      assert.is_nil(module_data.beacon_shape(stage, nil))
    end)

    it("stops at a step planned with beacons that has none", function()
      game()
      local stage = applied(fake_force{locked = {"beacon"}})

      assert.has_error(function() module_data.beacon_shape(stage, true) end, "generator: a step is planned with beacons, which the game does not give it")
    end)
  end)
end)
