-- spec/layout/uranium/kovarex_pair_model_spec.lua
-- What a pair of centrifuges that make more uranium-235 does over time (scripts/layout/uranium/kovarex.lua), as spec/support/kovarex_pair_model.lua plays it
-- out from the entities the generator builds: the stock it keeps (put in by hand, split between its two machines, since a hand puts 148 at most into
-- an input), the one uranium-235 a craft it lets leave, the seed it is started with, what the links and the wires of the two colours do, a belt of
-- the product that is full for a while, the limits of the machines (inserters stop at 80 in an input, a full output takes nothing from an
-- inserter), a pair that the belt brings less uranium-238 than it eats (starved: it crafts a third of what it gets), and whether the pair can stop
-- for good. The model is of the rules the owner read off the game; the owner has seen a pair of this design work for over 20 minutes at 64 times the
-- speed, seeded with 40 in each machine, but not all of it.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local kovarex = require("scripts.layout.uranium.kovarex")
local model = require("spec.support.kovarex_pair_model")

local names = builders.NAMES

-- A plain inserter swings in 1 / 0.014 ticks, a fast one and a bulk one in 1 / 0.04, and each moves one item a swing but the bulk one, which
-- moves five with its capacity bonuses (the stand-in game's numbers, which are the game's).
local PLAIN, FAST, BULK = {swing = 1 / 0.014, hand = 1}, {swing = 1 / 0.04, hand = 1}, {swing = 1 / 0.04, hand = 5}
local TIERS = {[names.inserter] = PLAIN, [names.fast_inserter] = FAST, [names.bulk_inserter] = BULK}

local URANIUM_235, URANIUM_238 = "uranium-235", "uranium-238"
local RED, GREEN = defines.wire_connector_id.circuit_red, defines.wire_connector_id.circuit_green

-- The entities of one pair as the generator builds them (the links are bulk inserters), with `fields` over the request.
---@param fields? table
---@return table[]
local function pair_entities(fields)
  local request = builders.merged({
    count = 1, first_row = 0, machine = "centrifuge", recipe = "kovarex-enrichment-process", inserter = names.inserter,
    link_inserter = names.bulk_inserter, product = URANIUM_235, other = URANIUM_238, stock = 160, limit = 10,
    columns = {inserters = 2, machines = 3, output = 6}, pole = builders.POLES.small.name, pole_reach = 2, pole_wire_distance = 7.5,
  }, fields)
  local entities = {}
  kovarex.add(entities, request)
  return entities
end

---@param entities table[]
---@param tiers? table<string, {swing: number, hand: integer}>
local function pair_of(entities, tiers)
  return model.read_pair(entities, {machine = "centrifuge", inserters = tiers or TIERS})
end

-- The entities with the wires of one colour taken off them.
---@param entities table[]
---@param colour integer  the connector of the wires to cut
---@return table[]
local function without_wires(entities, colour)
  for _, entity in ipairs(entities) do
    local kept = {}
    for _, wire in ipairs(entity.wires or {}) do
      if wire[2] ~= colour then
        kept[#kept + 1] = wire
      end
    end
    entity.wires = #kept > 0 and kept or nil
  end
  return entities
end

-- A run of the pair the generator builds, with `options` over the minutes and the seed 80 + 80.
---@param options table
---@return table
local function run_of(options)
  return model.run(pair_of(pair_entities()), builders.merged({seed = {upper = 80, lower = 80}}, options))
end

describe("a pair of machines that make more uranium-235", function()
  describe("the model of it", function()
    it("gives, when it jumps over the ticks in which nothing changes, what playing out every tick gives", function()
      local options = {minutes = 30, seed = {upper = 100, lower = 100}, blocked = {from = 10, to = 20}, speed = 0.7, productivity = 0.2}
      local entities = pair_entities()

      local jumping = model.run(pair_of(entities), options)
      local every_tick = model.run(pair_of(entities), builders.merged(options, {every_tick = true}))

      assert.are.same({every_tick.series, every_tick.first_export}, {jumping.series, jumping.first_export})
    end)

    it("refuses a seed above what a hand puts into an input, 148, in one machine: the 160 are split between the two", function()
      local pair = pair_of(pair_entities())

      assert.has_error(function() model.run(pair, {minutes = 1, seed = {upper = 160}}) end,
        "the model: a hand puts 148 at most into the input of a machine, so the upper machine cannot be seeded with 160")
    end)

    it("has inserters that move one item stop at 80 uranium-235 in an input, which is two crafts' worth", function()
      local pair = pair_of(pair_entities({link_inserter = names.fast_inserter}))

      local result = model.run(pair, {minutes = 120, seed = {upper = 80, lower = 80}, blocked = {from = 20, to = 100}})

      assert.are.equal(80, result.peak.in235)
    end)

    it("lets inserters that move 12 go over it, to 91 at the most: one that finds 79 puts all 12 in", function()
      local stack = {swing = 1 / 0.04, hand = 12}
      local pair = pair_of(pair_entities(), {[names.inserter] = PLAIN, [names.bulk_inserter] = stack})

      local result = model.run(pair, {minutes = 120, seed = {upper = 80, lower = 80}, blocked = {from = 20, to = 100}})

      assert.is_true(result.peak.in235 > 80 and result.peak.in235 <= 91)
    end)

    it("reads the stock the exports wait for and the limit the feeds keep off the entities", function()
      local pair = pair_of(pair_entities())

      assert.are.same({160, 10}, {pair.threshold, pair.limit})
    end)

    it("reads the hand of an export as one item, whatever its tier moves, and that of a feed as what its tier moves", function()
      local pair = pair_of(pair_entities(), {[names.inserter] = {swing = 1 / 0.014, hand = 3}, [names.bulk_inserter] = BULK})

      local exports, feeds = {}, {}
      for _, inserter in ipairs(pair.inserters) do
        if inserter.to == "product" then
          exports[#exports + 1] = inserter.hand
        elseif inserter.from == "feed" then
          feeds[#feeds + 1] = inserter.hand
        end
      end

      assert.are.same({{1, 1}, {3, 3}}, {exports, feeds})
    end)
  end)

  describe("started with the stock it keeps, 160, split between the two machines", function()
    -- Half an hour of a pair whose machines hold 80 each of the 160 the player put in, with `fields` over the request for the pair and `options`
    -- over those of the run.
    local function half_an_hour(fields, options)
      return model.run(pair_of(pair_entities(fields)), builders.merged({minutes = 30, seed = {upper = 80, lower = 80}}, options))
    end

    it("crafts at full speed from the start: two machines, a craft a minute each", function()
      local result = half_an_hour()

      assert.near(2, model.rate(result, 10, 30).crafts, 0.05)
    end)

    it("lets one uranium-235 leave for every craft: what the crafts gain", function()
      local result = half_an_hour()

      local rate = model.rate(result, 10, 30)

      assert.near(1, rate.exported / rate.crafts, 0.02)
    end)

    it("keeps all the rest: what it was started with and what it made is in the machines, the hands of the inserters, or has left", function()
      local result = half_an_hour()

      local crafts = result.series[#result.series].crafts
      assert.are.equal(160 + crafts, result.world.exported + model.uranium_235_held(result.world))
    end)

    it("crafts at 0.7 of the speed with two productivity modules 3, 1.4 a minute for the two machines", function()
      local result = half_an_hour(nil, {speed = 0.7, productivity = 0.2})

      assert.near(1.4, model.rate(result, 10, 30).crafts, 0.05)
    end)

    it("lets out 1.2 a craft with them: the bonus of 0.2 adds to the one uranium-235 gained", function()
      local result = half_an_hour(nil, {speed = 0.7, productivity = 0.2})

      local rate = model.rate(result, 10, 30)

      assert.near(1.2, rate.exported / rate.crafts, 0.03)
    end)

    -- A beacon between one pair and the next reaches one machine of each pair (the planner counts the pairs between the first and the last at the
    -- speed a beacon gives, and these two at the plain speed): the model has the machines at 2.2 times the speed (two productivity modules 3 and
    -- a beacon of two speed modules 3) and at 1.
    describe("with one machine that a beacon reaches and one that it does not", function()
      it("crafts at the speed of the slower: two machines at 1 craft a minute, though one of them could do 2.2", function()
        local upper = half_an_hour(nil, {speeds = {upper = 2.2, lower = 1}})
        local lower = half_an_hour(nil, {speeds = {upper = 1, lower = 2.2}})

        assert.near(2, model.rate(upper, 10, 30).crafts, 0.05)
        assert.near(2, model.rate(lower, 10, 30).crafts, 0.05)
      end)

      it("crafts at the faster speed when a beacon reaches both: 4.4 a minute", function()
        local result = half_an_hour(nil, {speeds = {upper = 2.2, lower = 2.2}})

        assert.near(4.4, model.rate(result, 10, 30).crafts, 0.1)
      end)

      it("lets out the same for every craft as before", function()
        local rate = model.rate(half_an_hour(nil, {speeds = {upper = 2.2, lower = 2.2}}), 10, 30)

        assert.near(1, rate.exported / rate.crafts, 0.03)
      end)
    end)

    it("crafts at full speed with fast links and with plain ones as well: the stock hides the time they take", function()
      for _, link in ipairs({names.fast_inserter, names.inserter}) do
        local result = half_an_hour({link_inserter = link})

        assert.near(2, model.rate(result, 10, 30).crafts, 0.05)
      end
    end)

    it("does not keep up with a stock of 120, which is why the stock is 160: a machine waits for what the other made", function()
      local result = model.run(pair_of(pair_entities({stock = 120})), {minutes = 30, seed = {upper = 60, lower = 60}})

      assert.is_true(model.rate(result, 10, 30).crafts < 1.95)
    end)

    it("lets nothing out when the red wires that tell the exports what the pair holds are cut", function()
      local result = model.run(pair_of(without_wires(pair_entities(), RED)), {minutes = 10, seed = {upper = 80, lower = 80}})

      assert.are.equal(0, result.world.exported)
    end)

    it("takes one uranium-235 an export swing, though its inserter moves three: the pair keeps its stock", function()
      local tiers = {[names.inserter] = {swing = 1 / 0.014, hand = 3}, [names.bulk_inserter] = BULK}

      local result = model.run(pair_of(pair_entities(), tiers), {minutes = 30, seed = {upper = 80, lower = 80}})

      assert.are.equal(160, model.uranium_235_held(result.world))
    end)

    it("takes more than it gains without that, and goes under its stock: 158", function()
      local tiers = {[names.inserter] = {swing = 1 / 0.014, hand = 3}, [names.bulk_inserter] = BULK}
      local entities = pair_entities()
      for _, entity in ipairs(entities) do
        entity.override_stack_size = nil
      end

      local result = model.run(pair_of(entities, tiers), {minutes = 30, seed = {upper = 80, lower = 80}})

      assert.are.equal(158, model.uranium_235_held(result.world))
    end)
  end)

  describe("the uranium-238 the feeds let in", function()
    it("is 5 in an input at the most, besides the 5 a craft is eating: the limit of 10 counts the craft that is running", function()
      local result = run_of({minutes = 30})

      assert.are.equal(5, result.peak.in238)
    end)

    it("is up to 10 in an input without the green wires, where inserters stop: the feeds then read nothing", function()
      local pair = pair_of(without_wires(pair_entities(), GREEN))

      local result = model.run(pair, {minutes = 30, seed = {upper = 80, lower = 80}})

      assert.are.equal(10, result.peak.in238)
    end)

    it("is kept by a feed that reads its own machine alone: on one network for the whole pair the feeds hold back too much, 1.95 a minute", function()
      -- one network of one colour for everything makes each feed read both machines, as the circuits did before they were separated
      local entities = pair_entities()
      for _, entity in ipairs(entities) do
        for _, wire in ipairs(entity.wires or {}) do
          wire[2], wire[4] = GREEN, GREEN
        end
      end

      local result = model.run(pair_of(entities), {minutes = 30, seed = {upper = 80, lower = 80}})

      assert.is_true(model.rate(result, 10, 30).crafts < 1.98)
    end)
  end)

  describe("when the belt brings less uranium-238 than the pair eats, 6 a minute: a starved pair", function()
    -- The pair with the 160 it keeps, on a belt that brings `supply` uranium-238 a minute, run for `minutes`; the rates are those of its last 40.
    local function starved(supply, minutes, seed)
      local result = run_of({minutes = minutes, supply = supply, seed = seed})
      return model.rate(result, minutes - 40, minutes), result
    end

    it("crafts a third of what the belt brings and lets out all it gains: 3 a minute is a craft and an export a minute", function()
      local rate = starved(3, 150)

      assert.near(1, rate.crafts, 0.03)
      assert.near(1, rate.exported, 0.03)
    end)

    it("does the same with a tenth of what it eats, as a fuel cell of 1 cell a minute leaves it: 0.6 a minute is a craft every 5 minutes", function()
      local rate = starved(0.6, 400)

      assert.near(0.2, rate.crafts, 0.03)
      assert.near(0.2, rate.exported, 0.03)
    end)

    it("is at full speed when the belt brings all that it eats, 6 a minute: 2 crafts and 2 exports a minute", function()
      local rate = starved(6, 150)

      assert.near(2, rate.crafts, 0.03)
      assert.near(2, rate.exported, 0.03)
    end)

    it("lets its first uranium-235 out the minute it gains one when it was started with the 160, and later from 40 in each machine: after 52 minutes on 4.965 a minute", function()
      local _, seeded = starved(4.965, 90)
      local _, minimal = starved(4.965, 90, {upper = 40, lower = 40})

      assert.is_true(seeded.first_export < 5)
      assert.is_true(minimal.first_export > 50 and minimal.first_export < 55) -- the 80 it has to gain at 1.655 a minute
    end)

    it("takes 432 minutes to let the first one out from 40 in each machine when it gets 0.5864 a minute, the pair of the fuel cell of 1 cell a minute", function()
      local _, result = starved(0.5864, 500, {upper = 40, lower = 40})

      assert.is_true(result.first_export > 420 and result.first_export < 445)
    end)

    it("gives, when it jumps over the ticks in which nothing changes, what playing out every tick gives", function()
      local options = {minutes = 40, seed = {upper = 40, lower = 40}, supply = 4.965}
      local jumping = run_of(options)
      local every_tick = run_of(builders.merged(options, {every_tick = true}))

      assert.are.same({every_tick.series, every_tick.first_export}, {jumping.series, jumping.first_export})
    end)

    it("has no freeze to report: it waits for the belt between two items, which is not a stop for good", function()
      local _, result = starved(0.6, 200)

      assert.is_nil(result.frozen)
    end)
  end)

  describe("started by hand with the least, 40 in each machine", function()
    -- An hour and a half of a pair with 40 uranium-235 in each of its machines, with `tiers` for its inserters.
    local function ninety_minutes(tiers, fields)
      return model.run(pair_of(pair_entities(fields), tiers), {minutes = 90, seed = {upper = 40, lower = 40}})
    end

    it("builds up its stock, and then lets one uranium-235 out for every craft", function()
      local rate = model.rate(ninety_minutes(), 60, 90)

      assert.near(1, rate.exported / rate.crafts, 0.02)
    end)

    it("is then at full speed", function()
      assert.near(2, model.rate(ninety_minutes(), 60, 90).crafts, 0.05)
    end)

    it("makes its first export within 50 minutes with bulk links: the 80 it holds are 80 crafts short of the stock", function()
      local result = ninety_minutes()

      assert.is_true(result.first_export ~= nil and result.first_export < 50)
    end)

    it("starts both machines at once: nearly full speed from the first minutes", function()
      assert.is_true(model.rate(ninety_minutes(), 0, 30).crafts > 1.8)
    end)

    it("is slower to start with plain links, where one machine works while the other waits for the inserters: 1.2 a minute", function()
      local result = ninety_minutes(nil, {link_inserter = names.inserter})

      assert.near(1.2, model.rate(result, 0, 30).crafts, 0.1)
      assert.near(2, model.rate(result, 60, 90).crafts, 0.05)
    end)

    it("starts with 40 in one machine too, only later: its first export comes within two hours, and it is then at full speed", function()
      local result = model.run(pair_of(pair_entities()), {minutes = 240, seed = {upper = 40}})

      assert.is_true(result.first_export ~= nil and result.first_export < 120)
      assert.near(2, model.rate(result, 180, 240).crafts, 0.05)
    end)

    it("does nothing with less, 39 uranium-235 being no craft", function()
      local result = model.run(pair_of(pair_entities()), {minutes = 10, seed = {upper = 39}})

      assert.are.same({0, 0}, {result.series[#result.series].crafts, result.world.exported})
    end)
  end)

  describe("when the belt of the product is full for half an hour", function()
    -- An hour and a half of a pair with the stock, the belt full from minute 20 to minute 50.
    local function with_a_full_belt()
      return run_of({minutes = 90, blocked = {from = 20, to = 50}})
    end

    it("is back at full speed when the belt takes the product again", function()
      local result = with_a_full_belt()

      assert.near(2, model.rate(result, 70, 90).crafts, 0.05)
    end)

    it("loses nothing: what is not on the belt is in the machines and the hands of the inserters", function()
      local result = with_a_full_belt()

      local crafts = result.series[#result.series].crafts
      assert.are.equal(160 + crafts, result.world.exported + model.uranium_235_held(result.world))
    end)
  end)

  describe("when the outputs of the machines are full, which a machine takes nothing from an inserter with (seen in the game)", function()
    -- Five hours of a pair whose belt of the product takes nothing, so nothing leaves: its machines make until their outputs hold the most.
    local function with_nothing_leaving(minutes)
      return run_of({minutes = minutes, blocked = {from = 0, to = 301}})
    end

    it("stops with the most in each output, 82 uranium-235, when nothing leaves", function()
      local machines = with_nothing_leaving(300).world.machines

      assert.are.same({82, 82}, {machines[1].out235, machines[2].out235})
    end)

    it("takes nothing into its inputs then, though they have room: all they hold is the 40 uranium-235 of one more craft", function()
      local machines = with_nothing_leaving(300).world.machines

      assert.are.same({40, 40}, {machines[1].in235, machines[2].in235})
    end)

    it("would fill them to 80 and 5, where the inserters and the feeds stop, if the machines did not refuse", function()
      local never = {refuse_output_at = {[URANIUM_235] = 1000, [URANIUM_238] = 1000}}

      local machines = run_of(builders.merged(never, {minutes = 300, blocked = {from = 0, to = 301}})).world.machines

      assert.are.same({80, 80, 5, 5}, {machines[1].in235, machines[2].in235, machines[1].in238, machines[2].in238})
    end)

    it("makes no more crafts then", function()
      local result = with_nothing_leaving(300)

      assert.are.equal(result.series[201].crafts, result.series[#result.series].crafts)
    end)

    it("holds more than the stock, which is what lets the exports open it when the belt takes the product again", function()
      local world = with_nothing_leaving(300).world

      assert.is_true(model.uranium_235_held(world) > 160)
    end)
  end)

  describe("whether it can stop for good, its two machines each waiting for the other to take", function()
    -- The output a machine refuses an inserter at, by item, for a run that says it.
    local function refusing_at(uranium_235, uranium_238)
      return {refuse_output_at = {[URANIUM_235] = uranium_235, [URANIUM_238] = uranium_238}}
    end

    it("keeps a stock below what the full outputs of its two machines hold together, so that the exports can open it", function()
      local pair = pair_of(pair_entities())

      assert.is_true(pair.threshold < 2 * model.full_output[URANIUM_235])
    end)

    it("does not, with what the owner measured, whatever it was seeded with, with or without modules, a full belt as well, and links of each tier", function()
      local stopped = {}
      for _, link in ipairs({names.bulk_inserter, names.fast_inserter}) do
        for _, setup in ipairs({{speed = 1, productivity = 0}, {speed = 0.7, productivity = 0.2}}) do
          for _, seed in ipairs({{upper = 40, lower = 40}, {upper = 80, lower = 80}, {upper = 148, lower = 12}, {upper = 100, lower = 0}}) do
            for _, blocked in ipairs({false, true}) do
              local options = {minutes = 150, seed = seed, blocked = blocked and {from = 20, to = 50} or nil}
              local result = model.run(pair_of(pair_entities({link_inserter = link})), builders.merged(setup, options))
              if result.frozen or model.rate(result, 120, 150).crafts < 0.95 * 2 * setup.speed then
                stopped[#stopped + 1] = string.format("%s, speed %.1f, seed %d + %d, belt %s", link, setup.speed, seed.upper, seed.lower, blocked and "full" or "free")
              end
            end
          end
        end
      end

      assert.are.same({}, stopped)
    end)

    it("does not either if an inserter that holds an item may drop it where the input has come to the limit since it took the item up", function()
      local stopped = {}
      for _, seed in ipairs({{upper = 40, lower = 40}, {upper = 148, lower = 12}, {upper = 100, lower = 0}}) do
        local options = {minutes = 150, seed = seed, drop_ignores_limit = true, blocked = {from = 20, to = 50}}
        local result = model.run(pair_of(pair_entities()), options)
        if result.frozen or model.rate(result, 120, 150).crafts < 1.9 then
          stopped[#stopped + 1] = string.format("seed %d + %d", seed.upper, seed.lower)
        end
      end

      assert.are.same({}, stopped)
    end)

    it("does, if the machines refuse with a craft's worth in their outputs, 41: two machines that end a craft together wait for each other", function()
      local result = run_of(builders.merged(refusing_at(41, 2), {minutes = 10, seed = {upper = 40, lower = 40}}))

      assert.is_true(result.frozen ~= nil and result.frozen < 2)
    end)

    it("does, if they refuse with 42, which a productivity bonus makes, once the belt of the product has been full", function()
      local options = {minutes = 90, speed = 0.7, productivity = 0.2, blocked = {from = 20, to = 50}}

      local result = run_of(builders.merged(refusing_at(42, 3), options))

      assert.is_true(result.frozen ~= nil)
    end)

    it("does not, if they refuse with 82, which the owner measured: the same run is back at full speed", function()
      local options = {minutes = 90, speed = 0.7, productivity = 0.2, blocked = {from = 20, to = 50}}

      local result = run_of(builders.merged(refusing_at(82, 4), options))

      assert.is_nil(result.frozen)
      assert.near(1.4, model.rate(result, 70, 90).crafts, 0.05)
    end)
  end)
end)
