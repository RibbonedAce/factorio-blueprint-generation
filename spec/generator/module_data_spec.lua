-- spec/generator/module_data_spec.lua
-- The modules the force has researched, what the machines of a step may take of them, what that changes, and the request
-- a blueprint makes for them (scripts/generator/module_data.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local module_data = require("scripts.generator.module_data")

local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local amount_of = builders.amount_of
local fake_force = builders.fake_force

describe("module_data", function()
  local function gear_recipe(changes)
    return a_recipe(builders.merged({energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}, changes))
  end

  -- Sets the fake game, with an assembling machine of speed 1 and two slots, the gear recipe the changes say, and the
  -- modules of the first `tiers` tiers.
  local function game(changes)
    changes = changes or {}
    _G.prototypes = builders.fake_prototypes{
      module_tiers = changes.tiers or 1,
      machines = {["assembler"] = a_machine(builders.merged({crafting_speed = 1, size = 3, module_slots = 2}, changes.machine))},
      recipes = {["iron-gear-wheel"] = gear_recipe(changes.recipe)},
    }
  end

  -- What `apply` leaves of the step of the gear recipe in the assembler, for a force that has researched every module.
  local function applied(force)
    local stage = {
      recipe = {name = "iron-gear-wheel", products = {{name = "iron-gear-wheel", amount = 1, type = "item"}}}, machine_speed = 1,
    }
    module_data.apply(stage, prototypes.entity["assembler"], module_data.available(force or fake_force{}))
    return stage
  end

  local no_productivity = {locked = {"productivity-module"}}

  describe("available", function()
    it("takes the best tier of each kind the force has researched", function()
      game{tiers = 3}

      local available = module_data.available(fake_force{locked = {"speed-module-3"}})

      assert.are.same({"speed-module-2", "efficiency-module-3", "productivity-module-3"},
        {available.speed.name, available.efficiency.name, available.productivity.name})
    end)

    it("takes nothing without a force", function()
      game()

      assert.is_nil(module_data.available(nil))
    end)

    it("leaves out a kind the force has not researched", function()
      game()

      local available = module_data.available(fake_force{locked = {"productivity-module"}})

      assert.are.same({true, false}, {available.speed ~= nil, available.productivity ~= nil})
    end)

    it("takes nothing when the game has no modules", function()
      game{tiers = 0}

      assert.is_nil(module_data.available(fake_force{}))
    end)

    it("rounds the effects to the four decimals the game counts", function()
      game()
      prototypes.item["speed-module"].module_effects = {speed = 0.20000000298023224}

      assert.are.equal(0.2, module_data.available(fake_force{}).speed.speed)
    end)

    it("stops when the game does not say what a speed module adds", function()
      game()
      prototypes.item["speed-module"].module_effects = {}

      assert.has_error(function() module_data.available(fake_force{}) end, "generator: the game does not give the speed effect of speed-module")
    end)
  end)

  describe("apply", function()
    it("takes productivity in every slot when the machine and the recipe allow it", function()
      game{recipe = {productivity = true}}

      assert.are.same({slots = 2, productivity = "productivity-module"}, applied().modules)
    end)

    it("takes speed and efficiency for a recipe that does not allow productivity", function()
      game()

      assert.are.same({slots = 2, speed = "speed-module", efficiency = "efficiency-module"}, applied().modules)
    end)

    it("takes nothing for a machine without slots", function()
      game{machine = {module_slots = false}}

      assert.is_nil(applied().modules)
    end)

    it("leaves out an effect the machine does not allow", function()
      game{recipe = {productivity = true}, machine = {allowed_effects = {"consumption"}}}

      assert.are.same({slots = 2, efficiency = "efficiency-module"}, applied().modules)
    end)

    it("leaves out a category the machine does not allow", function()
      game{recipe = {productivity = true}, machine = {module_categories = {"speed"}}}

      assert.are.same({slots = 2, speed = "speed-module"}, applied().modules)
    end)

    it("leaves out an effect the recipe does not allow", function()
      game()
      prototypes.recipe["iron-gear-wheel"].allowed_effects.speed = false

      assert.are.same({slots = 2, efficiency = "efficiency-module"}, applied().modules)
    end)

    it("changes nothing without modules to take", function()
      game{tiers = 0}

      local stage = applied()

      assert.are.same({1, 1}, {stage.machine_speed, stage.recipe.products[1].amount})
    end)

    it("adds the productivity bonus to what a craft makes, and keeps what it made before", function()
      game{recipe = {productivity = true}}

      local product = applied().recipe.products[1]

      assert.are.same({1, "iron-gear-wheel"}, {product.batch, product.name})
      assert.near(1.08, product.amount, 1e-9) -- two modules of 4 %
    end)

    it("caps the bonus at the most the recipe allows", function()
      game{recipe = {productivity = true, maximum_productivity = 0.05}}

      assert.near(1.05, applied().recipe.products[1].amount, 1e-9)
    end)

    it("leaves out of the bonus what productivity ignores", function()
      game{recipe = {productivity = true, products = {{name = "iron-gear-wheel", amount = 1, ignored_by_productivity = 0.5}}}}

      assert.near(1.04, applied().recipe.products[1].amount, 1e-9)
    end)

    it("slows the machine by what the productivity modules take", function()
      game{recipe = {productivity = true}}

      assert.near(0.9, applied().machine_speed, 1e-9) -- two modules of -5 %
    end)

    it("never slows a machine below a fifth of its speed", function()
      game{recipe = {productivity = true}}
      prototypes.item["productivity-module"].module_effects = {productivity = 0.04, speed = -0.6}

      assert.near(0.2, applied().machine_speed, 1e-9)
    end)

    it("gives the speed with every speed module, and the speeds with fewer", function()
      game()

      local stage = applied(fake_force(no_productivity))

      assert.near(1.4, stage.machine_speed, 1e-9)
      assert.are.same({2, 1, 1.2}, {#stage.slower_speeds, stage.slower_speeds[1], stage.slower_speeds[2]})
    end)

    it("leaves the speed of a machine that takes only efficiency modules", function()
      game{machine = {allowed_effects = {"consumption"}}}

      local stage = applied()

      assert.are.same({1, nil}, {stage.machine_speed, stage.slower_speeds})
    end)
  end)

  describe("items", function()
    local function slot(stack)
      return {inventory = defines.inventory.crafter_modules, stack = stack}
    end

    it("asks for each module in a slot of its own", function()
      local items = module_data.items({{name = "speed-module", count = 2}, {name = "efficiency-module", count = 1}})

      assert.are.same({
        {id = {name = "speed-module"}, items = {in_inventory = {slot(0), slot(1)}}},
        {id = {name = "efficiency-module"}, items = {in_inventory = {slot(2)}}},
      }, items)
    end)

    it("asks for nothing without modules", function()
      assert.is_nil(module_data.items(nil))
    end)
  end)
end)
