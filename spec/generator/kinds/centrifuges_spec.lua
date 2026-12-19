-- spec/generator/kinds/centrifuges_spec.lua
-- The uranium-235 of uranium processing, with the uranium-238 that is left (scripts/generator/kinds/centrifuges.lua), in the stand-in game of
-- spec/support/uranium_game.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local job_reader = require("scripts.generator.job_reader")
local uranium_game = require("spec.support.uranium_game")
local validator = require("spec.support.blueprint_validator")

local fake_force, count_named = builders.fake_force, builders.count_named

local PROCESSING = "uranium-processing"

-- The machines of a blueprint set to the recipe, and what each asks for in its module slots.
local function machines_of(result)
  local found = {}
  for _, entity in ipairs(result.entities) do
    if entity.name == "centrifuge" then
      found[#found + 1] = entity
    end
  end
  return found
end

local function game(changes)
  _G.prototypes = uranium_game.prototypes(changes)
end

describe("generator", function()
  describe("uranium processing", function()
    local function built(rate, changes, force)
      game(changes)
      local result = generator.generate(PROCESSING, rate, force or fake_force{})
      assert.is_not_nil(result)
      return result
    end

    local function refused(rate, changes, force)
      game(changes)
      local result, message = generator.generate(PROCESSING, rate, force or fake_force{})
      assert.is_nil(result)
      return message
    end

    it("builds the machines the rate of uranium-235 needs: 0.035 a minute each, so 2 for 0.07", function()
      local machines = machines_of(built(0.07))

      assert.are.equal(2, #machines)
      assert.are.equal(PROCESSING, machines[1].recipe)
    end)

    it("rounds up to whole machines: 3 for 0.071", function()
      assert.are.equal(3, #machines_of(built(0.071)))
    end)

    it("says what it makes of both items and takes a minute", function()
      assert.are.same({"blueprint-generation.generated-with-excess", "0.07", {"item-name.uranium-235"}, "9.93", {"item-name.uranium-238"}, {"",
        {"blueprint-generation.raw-amount", "100", {"item-name.uranium-ore"}}}}, built(0.07).message)
    end)

    it("describes the blueprint with its machines", function()
      assert.are.equal("uranium-235: 0.07 per minute from 2 x centrifuge", built(0.07).description)
    end)

    it("fills the module slots with the best productivity module the force has, which makes the machines slower and make more", function()
      local result = built(0.0588, {module_tiers = 3}) -- 0.0294 a minute each: 2 machines at speed 0.7 with +20%

      local machines = machines_of(result)
      assert.are.equal(2, #machines)
      assert.are.same({"productivity-module-3", 2}, {machines[1].items[1].id.name, #machines[1].items[1].items.in_inventory})
    end)

    it("takes the ore of both lanes of a belt at the most: 18 machines of 50 a minute at speed 1, 0.63 uranium-235 a minute", function()
      game()

      assert.are.same({"blueprint-generation.max-rate", "0.63"}, generator.max_rate_message(PROCESSING, fake_force{}))
    end)

    it("takes more machines of what the modules leave: 25 at speed 0.7, 35 ore a minute each, 0.73", function()
      game({module_tiers = 3})

      assert.are.same({"blueprint-generation.max-rate", "0.73"}, generator.max_rate_message(PROCESSING, fake_force{}))
    end)

    it("refuses a rate above that, and says the most", function()
      assert.are.same({"blueprint-generation.error-rate-too-high", "0.63"}, refused(0.64))
    end)

    it("passes the validator: every inserter has what it takes from and what it drops on, everything is powered", function()
      local result = built(0.2) -- 6 machines

      assert.are.same({}, validator.validate(result.entities, uranium_game.catalog()))
    end)

    it("puts the excess into one chest when one inserter moves it all, the best chest the force has", function()
      local result = built(0.2)

      assert.are.equal(1, count_named(result.entities, "storage-chest"))
    end)

    it("takes the best chest the force has researched", function()
      local result = built(0.2, nil, fake_force{locked = {"storage-chest", "steel-chest"}})

      assert.are.equal(1, count_named(result.entities, "iron-chest"))
    end)

    it("takes more inserters to the chests when the excess is more than one moves: 36 machines on fast belts make 179 a minute, an inserter moves 144", function()
      local result = built(1.26, {fast_belts = true})

      assert.are.same({36, 2}, {#machines_of(result), count_named(result.entities, "storage-chest")})
    end)
  end)

  describe("uranium processing with the rate of the uranium-238, the item the player picks of the two it makes", function()
    local URANIUM_238 = "uranium-238"

    local function built(rate, changes, force)
      game(changes)
      local result = generator.generate(PROCESSING, rate, force or fake_force{}, URANIUM_238)
      assert.is_not_nil(result)
      return result
    end

    it("builds the machines the rate of uranium-238 needs: 4.965 a minute each, so 2 for 9.93", function()
      assert.are.equal(2, #machines_of(built(9.93)))
    end)

    it("rounds up to whole machines: 3 for 9.94", function()
      assert.are.equal(3, #machines_of(built(9.94)))
    end)

    it("says what it makes of both items, the rate being of the uranium-238", function()
      assert.are.same({"blueprint-generation.generated-with-excess", "9.93", {"item-name.uranium-238"}, "0.07", {"item-name.uranium-235"}, {"",
        {"blueprint-generation.raw-amount", "100", {"item-name.uranium-ore"}}}}, built(9.93).message)
    end)

    it("describes the blueprint with the item the rate is of", function()
      assert.are.equal("uranium-238: 9.93 per minute from 2 x centrifuge", built(9.93).description)
    end)

    it("takes the ore of both lanes of a belt at the most: 18 machines, 89.37 uranium-238 a minute", function()
      game()

      assert.are.same({"blueprint-generation.max-rate", "89.37"}, generator.max_rate_message(PROCESSING, fake_force{}, URANIUM_238))
    end)

    it("refuses a rate above that, and says the most", function()
      game()
      local result, message = generator.generate(PROCESSING, 90, fake_force{}, URANIUM_238)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-rate-too-high", "89.37"}, message)
    end)

    it("passes the validator", function()
      assert.are.same({}, validator.validate(built(29.79).entities, uranium_game.catalog())) -- 6 machines
    end)

    it("is still of the uranium-235 when no product is picked", function()
      game()

      assert.are.same({"blueprint-generation.max-rate", "0.63"}, generator.max_rate_message(PROCESSING, fake_force{}))
    end)
  end)

  describe("the inserters of uranium processing", function()
    local function built(rate, changes, force)
      game(changes)
      local result = generator.generate(PROCESSING, rate, force or fake_force{})
      assert.is_not_nil(result)
      return result
    end

    it("are plain inserters set to the items, as the plain inserter can be, where one moves what a side takes: only the unloader is fast", function()
      local result = built(0.63) -- 18 machines: 18 inserters that take the ore in, 54 set to an item, one inserter that puts 89 a minute into a chest

      assert.are.same({72, 1}, {count_named(result.entities, "inserter"), count_named(result.entities, "fast-inserter")})
    end)

    it("set to an item are the plain inserters the force starts with, when it has no faster one", function()
      local result = built(0.2, nil, fake_force{locked = {"fast-inserter", "bulk-inserter"}}) -- 6 machines, 30 a minute for one unloader

      assert.are.same({25, 0}, {count_named(result.entities, "inserter"), count_named(result.entities, "fast-inserter")})
      assert.are.same({}, validator.validate(result.entities, uranium_game.catalog()))
    end)

    it("take as many plain unloaders as the excess needs when the force has no faster one: 89 a minute, 50 for each", function()
      local result = built(0.63, nil, fake_force{locked = {"fast-inserter", "bulk-inserter"}})

      assert.are.same({74, 2}, {count_named(result.entities, "inserter"), count_named(result.entities, "storage-chest")})
    end)

    it("climb to the fast inserter for a side that one plain inserter does not serve: a machine of speed 2 takes 100 ore a minute", function()
      local quick = {machines = {centrifuge = builders.a_machine{crafting_speed = 2, size = 3, module_slots = 2}}}

      local result = built(0.13, quick) -- 2 machines: their ore comes in by fast inserters, the items go out by plain ones set to them, and the unloader is fast

      assert.are.same({6, 3}, {count_named(result.entities, "inserter"), count_named(result.entities, "fast-inserter")})
    end)
  end)

  describe("uranium processing without what it is built with", function()
    local function refused(changes, force)
      game(changes)
      local result, message = generator.generate(PROCESSING, 0.07, force or fake_force{})
      assert.is_nil(result)
      return message
    end

    it("is refused when no inserter of the game can be set to an item", function()
      game()
      for _, name in ipairs({"inserter", "fast-inserter", "bulk-inserter", "long-handed-inserter"}) do
        local prototype = _G.prototypes.entity[name]
        if prototype then
          prototype.filter_count = 0
        end
      end
      local result, message = generator.generate(PROCESSING, 0.07, fake_force{})

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-centrifuge-inserters", {"item-name.uranium-235"}}, message)
    end)

    it("is not refused when only the plain inserter can be set to an item", function()
      game()
      for _, name in ipairs({"fast-inserter", "bulk-inserter"}) do
        local prototype = _G.prototypes.entity[name]
        if prototype then
          prototype.filter_count = 0
        end
      end

      assert.is_not_nil(generator.generate(PROCESSING, 0.07, fake_force{}))
    end)

    it("is refused when the force has no chest", function()
      local message = refused(nil, fake_force{locked = uranium_game.CHESTS})

      assert.are.same({"blueprint-generation.error-centrifuge-chest", {"item-name.uranium-235"}}, message)
    end)

    it("is refused when the pole does not reach two tiles", function()
      local message = refused({small_pole_supply_distance = 1.5, medium_pole_supply_distance = 1.5})

      assert.are.same({"blueprint-generation.error-centrifuge-poles", {"item-name.uranium-235"}}, message)
    end)

    it("is refused when the machine is not 3 x 3", function()
      local message = refused({machines = {centrifuge = builders.a_machine{crafting_speed = 1, size = 2, module_slots = 2}}})

      assert.are.same({"blueprint-generation.error-unsupported-machine"}, message)
    end)

    it("is refused when nothing is known to be researched, since no chest is known to put the excess in", function()
      game()
      local result, message = generator.generate(PROCESSING, 0.07, nil)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-centrifuge-chest", {"item-name.uranium-235"}}, message)
    end)
  end)

  describe("uranium processing once the force has the Kovarex process", function()
    local KOVAREX = "kovarex-enrichment-process"

    local function built(rate, changes, force)
      local options = builders.merged({kovarex = true}, changes)
      game(options)
      local result = generator.generate(PROCESSING, rate, force or fake_force{})
      assert.is_not_nil(result)
      return result
    end

    local function refused(rate, changes, force)
      game(builders.merged({kovarex = true}, changes))
      local result, message = generator.generate(PROCESSING, rate, force or fake_force{})
      assert.is_nil(result)
      return message
    end

    -- How many machines are set to the recipe.
    local function set_to(result, recipe)
      local count = 0
      for _, machine in ipairs(machines_of(result)) do
        count = count + (machine.recipe == recipe and 1 or 0)
      end
      return count
    end

    it("reads the Kovarex process as the enrichment of the job of the uranium-235", function()
      game({kovarex = true})

      local job = job_reader.read_job(PROCESSING, 5, fake_force{})

      assert.are.equal(KOVAREX, job.enrichment.recipe.name)
    end)

    it("reads no enrichment into the job of the uranium-238, which the pairs do not make", function()
      game({kovarex = true})

      local job = job_reader.read_job(PROCESSING, 5, fake_force{}, "uranium-238")

      assert.is_nil(job.enrichment)
    end)

    it("builds ore machines and pairs of machines that make more of the uranium-235: 3 and 3 pairs for 5 a minute", function()
      local result = built(5)

      assert.are.same({3, 6}, {set_to(result, PROCESSING), set_to(result, KOVAREX)})
    end)

    it("says what it makes, the ore it takes, how many pairs there are and what to put into each machine by hand: and nothing of the excess, which is not put aside", function()
      assert.are.same(
        {"blueprint-generation.generated-enriched", "5.07", {"item-name.uranium-235"}, {"", {"blueprint-generation.raw-amount", "150", {"item-name.uranium-ore"}}}, "3", "40", "160"},
        built(5).message)
    end)

    it("describes the blueprint with the ore machines and the machines of the pairs", function()
      assert.are.equal("uranium-235: 5.07 per minute from 3 x centrifuge, 6 x centrifuge (kovarex-enrichment-process)", built(5).description)
    end)

    it("fills the module slots of all the machines with productivity modules, which add to the one uranium-235 a craft gains only", function()
      local result = built(5, {module_tiers = 3}) -- 3 ore machines at 0.0294 and the pairs that eat what they make of the uranium-238: 5.09292

      local pair_machine = machines_of(result)[5]
      assert.are.equal(KOVAREX, pair_machine.recipe)
      assert.are.same({"productivity-module-3", 2}, {pair_machine.items[1].id.name, #pair_machine.items[1].items.in_inventory})
      assert.are.equal("uranium-235: 5.09 per minute from 3 x centrifuge, 6 x centrifuge (kovarex-enrichment-process)", result.description)
    end)

    it("makes the most of the uranium-235 that one belt of ore gives with the pairs that eat all its uranium-238: 30.42 a minute, 18 machines and 15 pairs", function()
      game({kovarex = true})

      assert.are.same({"blueprint-generation.max-rate", "30.42"}, generator.max_rate_message(PROCESSING, fake_force{}))
    end)

    it("makes more with the modules, 25 ore machines: 42.44 a minute", function()
      game({kovarex = true, module_tiers = 3})

      assert.are.same({"blueprint-generation.max-rate", "42.44"}, generator.max_rate_message(PROCESSING, fake_force{}))
    end)

    it("refuses a rate above that, and says the most", function()
      assert.are.same({"blueprint-generation.error-rate-too-high", "30.42"}, refused(31))
    end)

    it("is built for the most as it says", function()
      local result = built(30.42)

      assert.are.same({18, 30}, {set_to(result, PROCESSING), set_to(result, KOVAREX)})
    end)

    it("builds an ore machine and a pair for the least, a pair that is slowed by the little uranium-238 it gets: 3 centrifuges for 0.07 a minute", function()
      local result = built(0.07)

      assert.are.same({1, 2}, {set_to(result, PROCESSING), set_to(result, KOVAREX)})
      assert.are.equal("uranium-235: 1.69 per minute from 1 x centrifuge, 2 x centrifuge (kovarex-enrichment-process)", result.description)
    end)

    it("passes the validator: every inserter has what it takes from and what it drops on, everything is powered, the wires reach", function()
      for _, rate in ipairs({0.5, 5, 30.42}) do
        assert.are.same({}, validator.validate(built(rate).entities, uranium_game.catalog()), "at " .. rate)
      end
    end)

    it("passes the validator with the modules too", function()
      assert.are.same({}, validator.validate(built(30, {module_tiers = 3}).entities, uranium_game.catalog()))
    end)

    it("puts none of what the pairs leave of the excess into chests: it builds no chest, and the ore machines slow down when nothing takes it", function()
      assert.are.equal(0, count_named(built(5).entities, "storage-chest"))
    end)

    -- The game with the bulk inserter, which holds two items in a swing of its own (the bonus built into it), against the one of the fast inserter.
    local WITH_BULK = {bulk_inserter = true, inserter_stacks = {["bulk-inserter"] = {built_in = 1}}}

    it("links the two machines of a pair with the best inserters the force has: fast ones without bulk inserters, bulk ones with them", function()
      assert.are.equal(0, count_named(built(5).entities, "bulk-inserter"))
      assert.are.equal(6, count_named(built(5, WITH_BULK).entities, "bulk-inserter")) -- two for each of 3 pairs
    end)

    it("does not take the bulk inserter for the links when it moves no more than the fast one, which costs less", function()
      assert.are.equal(0, count_named(built(5, {bulk_inserter = true}).entities, "bulk-inserter"))
    end)

    it("passes the validator with bulk inserters for the links too", function()
      for _, rate in ipairs({0.5, 5, 30.42}) do
        assert.are.same({}, validator.validate(built(rate, WITH_BULK).entities, uranium_game.catalog()), "at " .. rate)
      end
    end)

    it("is of the uranium-235 when the item of the rate is not picked, as it starts in the window", function()
      game({kovarex = true})

      assert.are.same({"blueprint-generation.max-rate", "30.42"}, generator.max_rate_message(PROCESSING, fake_force{}))
    end)

    it("is not built for the uranium-238 the player picks: its blueprint is as it was", function()
      game({kovarex = true})
      local result = generator.generate(PROCESSING, 9.93, fake_force{}, "uranium-238")

      assert.are.same({2, 0}, {set_to(result, PROCESSING), set_to(result, KOVAREX)})
      assert.are.equal("uranium-238: 9.93 per minute from 2 x centrifuge", result.description)
    end)

    it("is as it was while the force has not unlocked the process", function()
      local result = built(0.07, nil, fake_force{locked = {KOVAREX}})

      assert.are.same({2, 0}, {set_to(result, PROCESSING), set_to(result, KOVAREX)})
      assert.are.equal("uranium-235: 0.07 per minute from 2 x centrifuge", result.description)
    end)

    it("is as it was when the force does not know the process at all", function()
      local result = built(0.07, nil, fake_force{absent = {KOVAREX}})

      assert.are.same({2, 0}, {set_to(result, PROCESSING), set_to(result, KOVAREX)})
    end)

    it("is as it was without a force: nothing is unlocked, and no chest is known to be", function()
      game({kovarex = true})
      local result, message = generator.generate(PROCESSING, 0.07, nil)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-centrifuge-chest", {"item-name.uranium-235"}}, message)
    end)

    it("is refused when no inserter the force has moves what the machines of a pair hand each other, 43 a minute", function()
      local slow = {inserter_rotation_speed = 0.005, fast_inserter_rotation_speed = 0.005} -- 18 a minute
      local locked = fake_force{locked = {"bulk-inserter"}}

      assert.are.same({"blueprint-generation.error-pair-inserters"}, refused(5, slow, locked))
    end)

    it("is refused when the wire of the pole does not reach from the pole of one pair to the next, seven tiles", function()
      local message = refused(5, {small_pole_wire_distance = 6.5, medium_pole_wire_distance = 6.5})

      assert.are.same({"blueprint-generation.error-centrifuge-poles", {"item-name.uranium-235"}}, message)
    end)

    it("is built as it was with that same pole while the force has not unlocked the process: it is the pairs that need the longer wire", function()
      local result = built(0.07, {small_pole_wire_distance = 6.5, medium_pole_wire_distance = 6.5}, fake_force{locked = {KOVAREX}})

      assert.are.same({2, 0}, {set_to(result, PROCESSING), set_to(result, KOVAREX)})
    end)
  end)

  describe("the column of uranium processing as a block of a recipe on belts", function()
    local dispatch = require("scripts.generator.dispatch")
    local job_reader = require("scripts.generator.job_reader")

    -- What the generator plans for the column when a recipe on belts takes its items (the fuel cell takes both).
    local function planned(rate, changes)
      game(changes)
      return dispatch.plan_block(assert(job_reader.read_job(PROCESSING, rate, fake_force{})))
    end

    it("makes at least the rate it is asked for, as many whole machines make: 0.07 of uranium-235 from 2", function()
      local block = planned(0.07)

      assert.near(0.07, block.output, 1e-9)
      assert.are.same({{machines = 2, machine = "centrifuge"}}, block.summaries)
    end)

    it("makes more than it is asked for when the machines are whole: 3 machines for 0.071", function()
      local block = planned(0.071)

      assert.near(0.105, block.output, 1e-9)
      assert.are.same({{machines = 3, machine = "centrifuge"}}, block.summaries)
    end)

    it("takes the ore of its machines, an item that comes in by a belt and no fluid", function()
      local block = planned(0.07)

      assert.are.same({{name = "uranium-ore", amount = 100}}, block.raws)
      assert.are.same({}, block.fluids)
    end)

    it("is drawn as a block whose one start is the belt of ore, with what the machines take of it", function()
      local made = planned(0.07).build()

      assert.are.equal(1, #made.starts)
      assert.are.same({"ore", true, {items = {{name = "uranium-ore", amount = 100}}}}, {made.starts[1].key, made.starts[1].belt, made.starts[1].feed})
      assert.are.same({centrifuge = 3}, made.sizes)
    end)

    it("is drawn with the belt that carries both items as its product", function()
      local made = planned(0.07).build()

      assert.is_true(made.width > made.product.column)
      assert.is_nil(made.product.fluid)
    end)
  end)
end)
