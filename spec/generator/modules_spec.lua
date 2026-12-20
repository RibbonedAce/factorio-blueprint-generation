-- spec/generator/modules_spec.lua
-- The modules the blueprints ask for once the force has researched them (scripts/generator.lua and the modules it uses).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")
local oil_game = require("spec.support.oil_game")

local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local amount_of = builders.amount_of
local fake_force = builders.fake_force
local count_named = builders.count_named
local entities_named = builders.entities_named

-- The names of the modules the entity asks for, one for each slot it fills.
local function modules_of(entity)
  local names = {}
  for _, request in ipairs(entity.items or {}) do
    for _ in ipairs(request.items.in_inventory) do
      names[#names + 1] = request.id.name
    end
  end
  return names
end

-- What every machine named `name` asks for, each list of modules once.
local function requests_of(result, name)
  local seen, found = {}, {}
  for _, entity in ipairs(entities_named(result.entities, name)) do
    local modules = modules_of(entity)
    local key = table.concat(modules, " ")
    if not seen[key] then
      seen[key] = true
      found[#found + 1] = modules
    end
  end
  return found
end

describe("generator", function()
  describe("modules, which the blueprint asks for once the force has researched them", function()
    -- A stone furnace (speed 1, no slots) makes 18.75 plates a minute. An assembling machine 2 (speed 0.75, two slots)
    -- makes 90 pipes a minute without modules, 108 with one speed module and 126 with two; gears, which take
    -- productivity modules (-5 % speed and +4 % output each), 48.6 a minute from 2 x 45 plates each.
    local recipes = {
      ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting", productivity = true},
      ["iron-gear-wheel"] = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}, productivity = true},
      ["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}},
    }
    local function game(changes)
      _G.prototypes = builders.fake_prototypes(builders.merged({
        module_tiers = 1,
        machines = {
          ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
          ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, module_slots = 2},
        },
        recipes = recipes,
      }, changes))
    end
    local speed, efficiency, productive = "speed-module", "efficiency-module", "productivity-module"

    local function generate(recipe, rate, force)
      local result, message = generator.generate(recipe, rate, force)
      assert.is_nil(message)
      return result
    end

    -- the machines of the last step for `rate` pipes a minute, with what they ask for
    local function pipes(rate, force)
      local result = generate("pipe", rate, force or fake_force{})
      return {count_named(result.entities, "assembling-machine-2"), requests_of(result, "assembling-machine-2")}
    end

    it("asks for none without a force", function()
      game()

      local result = generate("pipe", 100, nil)

      assert.are.same({{}}, requests_of(result, "assembling-machine-1"))
    end)

    it("asks for none before any module is researched", function()
      game()

      local result = generate("pipe", 100, fake_force{locked = {speed, efficiency, productive}})

      assert.are.same({{}}, requests_of(result, "assembling-machine-2"))
    end)

    it("fills the machines of a recipe that takes productivity with productivity modules", function()
      game()

      local result = generate("iron-gear-wheel", 30, fake_force{})

      assert.are.same({{productive, productive}}, requests_of(result, "assembling-machine-2"))
    end)

    it("asks the steps below for what a recipe takes with productivity", function()
      game()

      -- 108 gears a minute take 200 plates with the bonus of 8 % (11 furnaces), 216 without it (12)
      local result = generate("iron-gear-wheel", 108, fake_force{})

      assert.are.equal(11, count_named(result.entities, "stone-furnace"))
    end)

    it("asks for none for a furnace, which has no slots", function()
      game()

      local result = generate("iron-gear-wheel", 30, fake_force{})

      assert.are.same({{}}, requests_of(result, "stone-furnace"))
    end)

    it("asks for none for an assembling machine 1", function()
      game()

      local result = generate("pipe", 100, fake_force{locked = {"assembling-machine-2"}})

      assert.are.same({{}}, requests_of(result, "assembling-machine-1"))
    end)

    it("fills every slot of several machines with speed modules, which take fewer machines", function()
      game()

      assert.are.same({2, {{speed, speed}}}, pipes(200)) -- three without modules
    end)

    it("gives a lone machine one speed module and one efficiency module when one speed module is enough", function()
      game()

      assert.are.same({1, {{speed, efficiency}}}, pipes(100))
    end)

    it("gives a lone machine efficiency modules when it needs no speed", function()
      game()

      assert.are.same({1, {{efficiency, efficiency}}}, pipes(50))
    end)

    it("gives a lone machine speed modules when it needs them all", function()
      game()

      assert.are.same({1, {{speed, speed}}}, pipes(120))
    end)

    it("takes the best tier the force has researched", function()
      game{module_tiers = 3}

      local _, requests = table.unpack(pipes(200, fake_force{locked = {"speed-module-3"}}))

      assert.are.same({{"speed-module-2", "speed-module-2"}}, requests)
    end)

    it("takes speed modules for a recipe that takes productivity before productivity is researched", function()
      game()

      local result = generate("iron-gear-wheel", 200, fake_force{locked = {productive}})

      assert.are.same({{speed, speed}}, requests_of(result, "assembling-machine-2"))
    end)

    it("asks for each module in a slot of the module inventory", function()
      game()

      local result = generate("pipe", 100, fake_force{})
      local machine = entities_named(result.entities, "assembling-machine-2")[1]

      assert.are.same({
        {id = {name = speed}, items = {in_inventory = {{inventory = defines.inventory.crafter_modules, stack = 0}}}},
        {id = {name = efficiency}, items = {in_inventory = {{inventory = defines.inventory.crafter_modules, stack = 1}}}},
      }, machine.items)
    end)

    it("builds a blueprint with modules that passes the validator", function()
      game()
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-2"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generate("iron-gear-wheel", 200, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)

    -- The assembling machine 3 too, which has a crafting speed of 1.25 and four slots: it makes 150 pipes a minute without modules, 180, 210, 240
    -- and 270 with one to four speed modules.
    local function with_assembler_3()
      return {
        ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
        ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, module_slots = 2},
        ["assembling-machine-3"] = a_machine{crafting_speed = 1.25, size = 3, module_slots = 4},
      }
    end

    -- the machines of the last step for `rate` pipes a minute, with what they ask for, in a game with the assembling machine 3
    local function pipes_in_3(rate, force)
      game{machines = with_assembler_3()}
      local result = generate("pipe", rate, force or fake_force{})
      return {count_named(result.entities, "assembling-machine-3"), requests_of(result, "assembling-machine-3")}
    end

    it("fills the four slots of an assembling machine 3 with productivity modules", function()
      game{machines = with_assembler_3()}

      local result = generate("iron-gear-wheel", 30, fake_force{})

      assert.are.same({{productive, productive, productive, productive}}, requests_of(result, "assembling-machine-3"))
    end)

    it("asks for the four modules each in a slot of its own, from the first", function()
      game{machines = with_assembler_3()}

      local result = generate("iron-gear-wheel", 30, fake_force{})
      local machine = entities_named(result.entities, "assembling-machine-3")[1]

      local function slot(stack)
        return {inventory = defines.inventory.crafter_modules, stack = stack}
      end
      assert.are.same({{id = {name = productive}, items = {in_inventory = {slot(0), slot(1), slot(2), slot(3)}}}}, machine.items)
    end)

    it("fills the two slots of an assembling machine 2 when the force has not unlocked the third", function()
      game{machines = with_assembler_3()}

      local result = generate("iron-gear-wheel", 30, fake_force{locked = {"assembling-machine-3"}})

      assert.are.same({{productive, productive}}, requests_of(result, "assembling-machine-2"))
    end)

    it("fills every slot of several assembling machines 3 with speed modules, which take fewer machines", function()
      assert.are.same({2, {{speed, speed, speed, speed}}}, pipes_in_3(400))
      assert.are.same({3, {{}}}, pipes_in_3(400, fake_force{locked = {speed, efficiency, productive}}))
    end)

    it("gives a lone assembling machine 3 as few speed modules as meet the rate, and efficiency modules in the slots left", function()
      assert.are.same({1, {{speed, speed, efficiency, efficiency}}}, pipes_in_3(200)) -- 210 a minute with two speed modules, 180 with one
    end)

    it("gives a lone assembling machine 3 efficiency modules in every slot when it needs no speed", function()
      assert.are.same({1, {{efficiency, efficiency, efficiency, efficiency}}}, pipes_in_3(100))
    end)

    it("gives a lone assembling machine 3 speed modules in every slot when it needs them all", function()
      assert.are.same({1, {{speed, speed, speed, speed}}}, pipes_in_3(260)) -- 270 a minute with four, 240 with three
    end)

    it("builds a blueprint with four modules in each machine that passes the validator", function()
      game{machines = with_assembler_3()}
      local catalog = builders.a_catalog{machine_size = 2, machine_needs_power = false}
      catalog["assembling-machine-3"] = {kind = "machine", width = 3, height = 3, needs_power = true}

      local result = generate("iron-gear-wheel", 300, fake_force{})

      assert.are.same({}, validator.validate(result.entities, catalog))
    end)
  end)

  describe("modules, in the rows and plants of the recipes with fluids", function()
    local function a_game()
      local recipes = {}
      for name, recipe in pairs(oil_game.RECIPES) do
        recipes[name] = recipe
      end
      for _, name in ipairs({"basic-oil-processing", "sulfur"}) do
        local changed = builders.merged(recipes[name], {})
        changed.allowed_effects = builders.merged(changed.allowed_effects, {productivity = true})
        recipes[name] = changed
      end
      _G.prototypes = builders.fake_prototypes{
        module_tiers = 1, furnace_speed = 1, items = oil_game.ITEMS, recipes = recipes,
        machines = {
          ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
          ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, fluid_input = true, module_slots = 2},
          ["oil-refinery"] = a_machine{crafting_speed = 1, size = 5, pipe_boxes = oil_game.REFINERY_BOXES, module_slots = 3},
          ["chemical-plant"] = a_machine{crafting_speed = 1, size = 3, pipe_boxes = oil_game.PLANT_BOXES, module_slots = 3},
        },
      }
    end
    local productive = {"productivity-module", "productivity-module", "productivity-module"}

    it("fills a row of refineries with productivity modules", function()
      a_game()

      local result = generator.generate("basic-oil-processing", 100, fake_force{})

      assert.are.same({productive}, requests_of(result, "oil-refinery"))
    end)

    it("fills plants and the machines that make their fluid", function()
      a_game()

      local result = generator.generate("sulfur", 100, fake_force{})

      assert.are.same({{productive}, {productive}}, {requests_of(result, "chemical-plant"), requests_of(result, "oil-refinery")})
    end)

    it("gives plants with speed modules a faster inserter when plain ones cannot take what they make", function()
      a_game()
      local force = fake_force{locked = {"productivity-module"}}

      local result = generator.generate("sulfur", 300, force)

      assert.are.same({{{"speed-module", "speed-module", "speed-module"}}, true},
        {requests_of(result, "chemical-plant"), count_named(result.entities, "fast-inserter") > 0})
    end)

    it("gives plants without speed modules a fast inserter too, when a plain one cannot take what they make", function()
      a_game()

      local result = generator.generate("sulfur", 300, fake_force{})

      assert.is_true(count_named(result.entities, "fast-inserter") > 0)
    end)

    it("keeps plain inserters beside the plants for a force without the fast inserter", function()
      a_game()

      local result = generator.generate("sulfur", 300, fake_force{locked = {"fast-inserter"}})

      assert.are.equal(0, count_named(result.entities, "fast-inserter"))
    end)
  end)
end)
