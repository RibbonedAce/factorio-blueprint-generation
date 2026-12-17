-- spec/generator/game_data_filters_spec.lua
-- What the generator reads of the inserters besides how fast they swing: how many items each can be set to, and what the tiers the force has
-- move a minute, with the one that puts items into chests (scripts/generator/game_data.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local game_data = require("scripts.generator.game_data")

local fake_force = builders.fake_force

describe("game_data", function()
  -- The job part the generator starts from, with what the force has unlocked, in a game with `changes` (options of `fake_prototypes`).
  local function job_of(force, changes)
    _G.prototypes = builders.fake_prototypes(changes)
    local job = game_data.read_buildings(force)
    return game_data.add_unlocked(job --[[@as bpgen.Job]], force)
  end

  describe("the inserters that can be set to an item", function()
    it("are all of them, as the game's data says: the plain, the fast and the bulk inserter and the long-handed one can be set to 5 items", function()
      local job = job_of(fake_force{}, {bulk_inserter = true})

      assert.are.same({5, 5, 5, 5}, {job.inserter.filters, job.fast_inserter.filters, job.bulk_inserter.filters, job.long_inserter.filters})
    end)

    it("are none of those that a game gives no filters: an inserter that takes whatever it finds says 0", function()
      _G.prototypes = builders.fake_prototypes()
      _G.prototypes.entity["inserter"].filter_count = 0

      assert.are.equal(0, game_data.read_buildings(nil).inserter.filters)
    end)

    it("have to say it: the game that gives no number of filters for an inserter is a bug that stops", function()
      _G.prototypes = builders.fake_prototypes()
      _G.prototypes.entity["inserter"].filter_count = nil

      assert.has_error(function() game_data.read_buildings(nil) end, "generator: the game does not give the number of filters of inserter")
    end)
  end)

  describe("what the inserters of each tier move a minute", function()
    it("is what the planner counts for each tier the job has, from the speed of the belts", function()
      local job = job_of(fake_force{})

      local rates = game_data.rates_of({plain = job.inserter, fast = job.fast_inserter}, job.belt_speed)

      assert.near(50.4, rates.plain, 1e-9)
      assert.near(144, rates.fast, 1e-9)
    end)

    it("leaves out a tier that is not given", function()
      local job = job_of(fake_force{})

      local rates = game_data.rates_of({plain = job.inserter}, job.belt_speed)

      assert.are.same({true, true}, {rates.plain ~= nil, rates.fast == nil})
    end)
  end)

  describe("the inserter that puts items into a chest from the end of a belt", function()
    it("is the one of the tiers the force has that moves the most, the fast inserter's 144 over the plain one's 50.4", function()
      local unloader = game_data.unloader_of(job_of(fake_force{}))

      assert.are.same({"fast", 144}, {unloader.tier, unloader.rate})
    end)

    it("is a bulk inserter that swings much faster", function()
      local unloader = game_data.unloader_of(job_of(fake_force{}, {bulk_inserter = true, bulk_inserter_rotation_speed = 0.1}))

      assert.are.same({"bulk", 360}, {unloader.tier, unloader.rate})
    end)

    it("is the plain inserter when the force has no faster one", function()
      local unloader = game_data.unloader_of(job_of(fake_force{locked = {"fast-inserter", "bulk-inserter"}}))

      assert.are.equal("plain", unloader.tier)
    end)

    describe("the chest", function()
      -- A game that has the active provider chest too (the stand-in's chests are the four that come before it).
      local function chest_of(force)
        _G.prototypes = builders.fake_prototypes()
        _G.prototypes.entity["active-provider-chest"] = _G.prototypes.entity["storage-chest"]
        return game_data.add_unlocked(game_data.read_buildings(force) --[[@as bpgen.Job]], force).chest
      end

      it("is the active provider chest once the force has it, which robots empty", function()
        assert.are.equal("active-provider-chest", chest_of(fake_force{}))
      end)

      it("is the storage chest while the force has not got it", function()
        assert.are.equal("storage-chest", chest_of(fake_force{locked = {"active-provider-chest"}}))
      end)

      it("is the wooden chest for a force that has only that one", function()
        assert.are.equal("wooden-chest", chest_of(fake_force{locked = {"active-provider-chest", "storage-chest", "steel-chest", "iron-chest"}}))
      end)
    end)

    it("is nothing when the force has no chest: the belt ends open", function()
      local chests = {"wooden-chest", "iron-chest", "steel-chest", "storage-chest"}

      assert.is_nil(game_data.unloader_of(job_of(fake_force{locked = chests})))
    end)
  end)
end)
