-- spec/generator/kinds/uranium_fuel_cell_spec.lua
-- The uranium fuel cell, which takes both items of uranium processing with iron plates: one column of centrifuges (scripts/centrifuges.lua) makes both
-- of them, as a block among the columns of the recipe on belts (see scripts/plants_block.lua), and its belt carries one item on each lane and is the
-- first input belt of the assembling machines. The stand-in game is that of spec/support/uranium_game.lua: 10 plates, 1 uranium-235 and 19 uranium-238
-- make 10 cells in 10 seconds, in an assembling machine 2 (speed 0.75, 4.5 crafts a minute).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local job_reader = require("scripts.generator.job_reader")
local belts_kind = require("scripts.generator.kinds.belts")
local uranium_game = require("spec.support.uranium_game")
local validator = require("spec.support.blueprint_validator")

local fake_force, count_named = builders.fake_force, builders.count_named

local CELL = "uranium-fuel-cell"

local function game(changes)
  _G.prototypes = uranium_game.prototypes(changes)
end

describe("generator", function()
  describe("a recipe that takes uranium-238 and no uranium-235", function()
    local ROUND = "uranium-rounds-magazine"

    before_each(function()
      require("scripts.config").recipes[ROUND] = true
      local recipes = uranium_game.recipes()
      recipes[ROUND] = builders.a_recipe{energy = 10, ingredients = {builders.amount_of(1, "iron-plate"), builders.amount_of(1, "uranium-238")},
        products = {builders.amount_of(1, ROUND)}}
      game{recipes = recipes}
    end)

    it("has centrifuges that take the uranium-238 out onto the belt and only the uranium-235 into the chest", function()
      local result = assert(generator.generate(ROUND, 4, fake_force{}))

      local filtered = {}
      for _, entity in ipairs(result.entities) do
        if entity.filters then
          filtered[entity.filters[1].name] = (filtered[entity.filters[1].name] or 0) + 1
        end
      end
      local machines = count_named(result.entities, "centrifuge")
      assert.are.same({["uranium-238"] = machines, ["uranium-235"] = machines}, filtered)
    end)
  end)

  describe("the uranium fuel cell", function()
    local function built(rate, changes, force)
      game(changes)
      local result, message = generator.generate(CELL, rate, force or fake_force{})
      assert.is_not_nil(result, message and message[1])
      return result
    end

    local function refused(rate, changes, force)
      game(changes)
      local result, message = generator.generate(CELL, rate, force or fake_force{})
      assert.is_nil(result)
      return message
    end

    -- The planned steps of the recipe, with the belts of the root.
    local function planned_for(rate)
      game()
      local job = assert(job_reader.read_job(CELL, rate, fake_force{}))
      return assert(belts_kind.make_plans(job)), job
    end

    describe("what it reads of the recipe", function()
      it("makes one step of the two uranium items, made by a column of centrifuges, and another of the plates", function()
        local _, job = planned_for(1)

        local suppliers = job.root.suppliers
        assert.are.same({"iron-plate", "uranium-235"}, {suppliers[1].item, suppliers[2].item})
        assert.are.equal("centrifuges", suppliers[2].plants.job.kind)
      end)

      it("makes the column of centrifuges a part with pairs of machines when the force has the Kovarex process, told that the cell takes 19 uranium-238 for each uranium-235", function()
        game({kovarex = true})
        local job = assert(job_reader.read_job(CELL, 1, fake_force{}))
        assert(belts_kind.make_plans(job))

        local part = job.root.suppliers[2].plants.job
        assert.are.same({"kovarex-enrichment-process", 19}, {part.enrichment.recipe.name, part.other_taken_per_product})
      end)

      it("makes the column of centrifuges a part with no pairs of machines when the force lacks the process, which takes the cell's excess to the chests as before", function()
        local _, job = planned_for(1)

        assert.is_nil(job.root.suppliers[2].plants.job.enrichment)
      end)

      it("names the uranium-238 as made by the step of the uranium-235, which the rate is of", function()
        local _, job = planned_for(1)

        assert.are.same({"uranium-238"}, job.root.suppliers[2].coproducts)
      end)

      it("puts both uranium items on the first input belt and the iron plates on the second", function()
        local planned = planned_for(1)

        assert.are.same({a = {"uranium-235", "uranium-238"}, b = {"iron-plate"}}, planned.plan.belts)
      end)
    end)

    describe("what it builds", function()
      it("builds one column of centrifuges for both items: 3 for 1 a minute, 0.035 of uranium-235 each, and one assembling machine set to the recipe", function()
        local result = built(1)

        assert.are.equal(3, count_named(result.entities, "centrifuge"))
        assert.are.equal(1, count_named(result.entities, "assembling-machine-2"))
        for _, entity in ipairs(result.entities) do
          if entity.name == "assembling-machine-2" then
            assert.are.equal(CELL, entity.recipe)
          end
        end
      end)

      it("makes what the whole machines make, 1.05 cells for the 0.105 uranium-235 of 3 centrifuges", function()
        assert.are.equal("uranium-fuel-cell: 1.05 per minute from 1 x stone-furnace, 3 x centrifuge, 1 x assembling-machine-2", built(1).description)
      end)

      it("has a pair of Kovarex machines when the force has the process: 1 cell a minute takes a centrifuge and a pair, which make 2.3 with the uranium-238 the cell leaves them", function()
        local plain, with_process = built(1), built(1, {kovarex = true})

        assert.are.equal("uranium-fuel-cell: 2.3 per minute from 1 x stone-furnace, 1 x centrifuge, 2 x centrifuge (kovarex-enrichment-process), 1 x assembling-machine-2",
          with_process.description)
        assert.are_not.same(plain.entities, with_process.entities)
      end)

      it("says the ore of the centrifuges and of the furnace as what comes in, and not the uranium-238, which the centrifuges make", function()
        local ready = {
          "blueprint-generation.generated-with-belts", "1.05", {"item-name.uranium-fuel-cell"}, {"", {"blueprint-generation.raw-amount", "1.05", {"item-name.iron-ore"}}, ", ",
            {"blueprint-generation.raw-amount", "150", {"item-name.uranium-ore"}}, ", ", {"blueprint-generation.raw-amount", "0.08", {"item-name.coal"}}},
          {"", {"item-name.iron-ore"}, ", ", {"item-name.coal"}, ", ", {"item-name.uranium-ore"}},
        }

        local message = built(1).message

        assert.are.same(ready, message[2])
      end)

      it("says what the centrifuges make of uranium-238, which goes into their chests when the cells do not take it: 14.9 a minute from 3", function()
        local message = built(1).message

        assert.are.same({"blueprint-generation.excess-into-chests", {"", {"blueprint-generation.raw-amount", "14.9", {"item-name.uranium-238"}}}}, message[4])
      end)

      it("passes the validator: every inserter has what it takes from and what it drops on, everything is powered", function()
        for _, rate in ipairs({0.1, 1, 6.3}) do
          local result = built(rate)

          assert.are.same({}, validator.validate(result.entities, uranium_game.catalog()))
          assert.has_consecutive_numbers(result.entities)
        end
      end)

      it("puts the excess of the centrifuges into a chest, as the column on its own does", function()
        assert.are.equal(1, count_named(built(1).entities, "storage-chest"))
      end)
    end)

    describe("the most it makes", function()
      it("is 6.3 cells a minute on the basic belts: 18 centrifuges, which one belt of ore feeds, make 0.63 uranium-235", function()
        game()

        assert.are.same({"blueprint-generation.max-rate", "6.3"}, generator.max_rate_message(CELL, fake_force{}))
        assert.are.equal(18, count_named(built(6.3).entities, "centrifuge"))
      end)

      it("refuses a rate above that, and says the most", function()
        assert.are.same({"blueprint-generation.error-rate-too-high", "6.3"}, refused(6.4))
      end)

      it("is twice that on fast belts, which carry twice the ore", function()
        game({fast_belts = true})

        assert.are.same({"blueprint-generation.max-rate", "12.6"}, generator.max_rate_message(CELL, fake_force{}))
      end)

      it("is more with the best productivity modules in the machines of both steps, which give more of each item and more cells", function()
        game({module_tiers = 3})

        -- 25 centrifuges at speed 0.7 with +20% make 0.735 uranium-235, and the assembling machine makes 12 cells of its 10 for each
        assert.are.same({"blueprint-generation.max-rate", "8.82"}, generator.max_rate_message(CELL, fake_force{}))
      end)

      it("puts the productivity modules in the assembling machine", function()
        local result = built(1, {module_tiers = 3})

        for _, entity in ipairs(result.entities) do
          if entity.name == "assembling-machine-2" then
            assert.are.same({"productivity-module-3", 2}, {entity.items[1].id.name, #entity.items[1].items.in_inventory})
          end
        end
      end)
    end)

    -- With the Kovarex process the uranium-238 the cell does not take makes more uranium-235 in pairs of machines (see .agents/kovarex-plan.md): the
    -- cell takes its 19 for each uranium-235 first, and the pairs get what is left.
    describe("when the force has the Kovarex process", function()
      local function with_process(changes)
        local merged = {kovarex = true}
        for key, value in pairs(changes or {}) do
          merged[key] = value
        end
        return merged
      end

      local function planned_with_process(rate)
        game(with_process())
        local job = assert(job_reader.read_job(CELL, rate, fake_force{}))
        return assert(belts_kind.make_plans(job))
      end

      it("plans an ore machine and a pair for 1 cell a minute: they make 0.2305 uranium-235, the pair slowed by the little uranium-238 the cell leaves it, and none is put aside", function()
        local block = planned_with_process(1).suppliers[2].block

        assert.are.same({{machines = 1, machine = "centrifuge"}, {machines = 2, machine = "centrifuge (kovarex-enrichment-process)"}}, block.summaries)
        assert.near(5.07 / 22, block.output, 1e-9) -- (4.965 + 0.035 x 3) / (3 + 19), where the ore machine and a pair at full speed would make 0.035 + 2
        assert.is_nil(block.excess)
      end)

      it("tells the block what the player starts by hand: one pair, with at least 40 uranium-235 in each machine, or 160 split between the two", function()
        local block = planned_with_process(1).suppliers[2].block

        assert.are.same({pairs = 1, item = "uranium-235", seed = 40, stock = 160}, block.enriched)
      end)

      it("has no chests and so no row for them or under them: 12 rows for an ore machine and a pair", function()
        local made = planned_with_process(1).suppliers[2].block.build()

        -- row 0 above the machines, 3 rows of the ore machine, the row under it, and the 7 of the pair; the belt of the excess ends in the last row but one
        assert.are.equal(12, made.height)
      end)

      it("makes the cells the uranium-235 allows, whole machines and all: 2.3 for the 1 asked, 20.74 for 20 (9 ore machines, an odd number, and a pair)", function()
        assert.are.equal("2.3", built(1, with_process()).description:match("(%d+%.?%d*) per minute"))
        assert.are.equal("uranium-fuel-cell: 20.74 per minute from 2 x stone-furnace, 9 x centrifuge, 2 x centrifuge (kovarex-enrichment-process), 1 x assembling-machine-2",
          built(20, with_process()).description)
      end)

      it("tells the player how many pairs to start by hand and with what, and nothing of the uranium-238, which is not put into chests", function()
        local message = built(1, with_process()).message

        assert.are.same({"blueprint-generation.pairs-to-seed", "1", {"item-name.uranium-235"}, "40", "160"}, message[4])
        assert.are.equal(4, #message)
      end)

      it("makes the most with 18 ore machines and 2 pairs, which one belt of ore feeds: 41.48 cells a minute, not 6.3", function()
        game(with_process())

        assert.are.same({"blueprint-generation.max-rate", "41.48"}, generator.max_rate_message(CELL, fake_force{}))
        assert.are.equal(22, count_named(built(41.48, with_process()).entities, "centrifuge")) -- the ore machines and the four of the pairs
      end)

      it("refuses a rate above that, and says the most", function()
        assert.are.same({"blueprint-generation.error-rate-too-high", "41.48"}, refused(41.49, with_process()))
      end)

      it("makes 82.96 on fast belts, which carry the ore of 36 machines, and more with the best productivity modules in the machines of both steps", function()
        game(with_process({fast_belts = true}))
        assert.are.same({"blueprint-generation.max-rate", "82.96"}, generator.max_rate_message(CELL, fake_force{}))

        -- 25 ore machines at 0.7 speed leave the cell and the pairs 4.1706 of uranium-238 each, and the cell room for 4.935 uranium-235 (12 cells for each); fast belts: 51
        game(with_process({module_tiers = 3}))
        assert.are.same({"blueprint-generation.max-rate", "59.22"}, generator.max_rate_message(CELL, fake_force{}))
        game(with_process({module_tiers = 3, fast_belts = true}))
        assert.are.same({"blueprint-generation.max-rate", "120.8"}, generator.max_rate_message(CELL, fake_force{})) -- 120.8088, shown as the whole hundredths it can make
      end)

      it("passes the validator with an even and an odd number of ore machines: every inserter has what it takes from and drops on, the wires reach", function()
        for _, rate in ipairs({0.1, 1, 5, 20, 41.48}) do
          local result = built(rate, with_process())

          assert.are.same({}, validator.validate(result.entities, uranium_game.catalog()), "at " .. rate)
          assert.has_consecutive_numbers(result.entities)
        end
      end)

      it("is built as it was while the force has not unlocked the process", function()
        local result = built(1, with_process(), fake_force{locked = {"kovarex-enrichment-process"}})

        assert.are.equal("uranium-fuel-cell: 1.05 per minute from 1 x stone-furnace, 3 x centrifuge, 1 x assembling-machine-2", result.description)
      end)

      it("is refused when no inserter the force has moves what the machines of a pair hand each other, and the window says so", function()
        local slow = with_process({inserter_rotation_speed = 0.005, fast_inserter_rotation_speed = 0.005}) -- 18 a minute
        local locked = fake_force{locked = {"bulk-inserter"}}

        assert.are.same({"blueprint-generation.error-pair-inserters"}, refused(1, slow, locked))
        assert.are.same({"blueprint-generation.error-pair-inserters"}, generator.max_rate_message(CELL, locked))
      end)
    end)

    describe("what it refuses", function()
      it("refuses when the force has no chest for the excess, and names the uranium-235", function()
        local message = refused(1, nil, fake_force{locked = {"wooden-chest", "iron-chest", "steel-chest", "storage-chest"}})

        assert.are.same({"blueprint-generation.error-centrifuge-chest", {"item-name.uranium-235"}}, message)
      end)

      it("refuses when the player has no force, as for the column on its own: no chest is known for the excess", function()
        game()

        local result, message = generator.generate(CELL, 1)

        assert.is_nil(result)
        assert.are.same({"blueprint-generation.error-centrifuge-chest", {"item-name.uranium-235"}}, message)
      end)
    end)
  end)
end)
