-- spec/planner/fluids/item_fluid_blocks_spec.lua
-- The plants that make a fluid or an item from two items and a fluid (scripts/planner/fluids/item_fluid_blocks.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

describe("planner", function()
  describe("plants that make a fluid from two items and a fluid", function()
    -- 5 sulfur and 1 iron plate and 100 water make 50 sulfuric acid in 1 s: a machine of speed 1 makes 3,000 a minute, but its one inserter,
    -- that moves 50.4 items a minute when its hand holds one, brings the 6 items of a craft in 8.4 crafts a minute: 420 a minute.
    local acid = {
      energy = 1, ingredients = {builders.amount_of(5, "sulfur"), builders.amount_of(1, "iron-plate")}, fluids = {{name = "water", amount = 100}},
      products = {builders.fluid_of(50, "sulfuric-acid")},
    }

    local function request(changes)
      return builders.merged({
        product = "sulfuric-acid", recipe = acid, machine_speed = 1, rate_per_minute = 1000, inserter_rotation_speed = 0.014, inserter_stack_size = 1,
        belt_speed = 0.03125, plants_that_fit = 106,
      }, changes)
    end

    describe("is_item_fluid_recipe", function()
      it("takes a recipe of two items and one fluid that makes the fluid", function()
        assert.is_true(planner.is_item_fluid_recipe(acid, "sulfuric-acid"))
      end)

      it("refuses a recipe of one item, three items, two fluids or no fluid", function()
        local one_item = builders.merged(acid, {ingredients = {builders.amount_of(5, "sulfur")}})
        local three_items = builders.merged(acid, {ingredients = {builders.amount_of(5, "sulfur"), builders.amount_of(1, "iron-plate"), builders.amount_of(1, "coal")}})
        local two_fluids = builders.merged(acid, {fluids = {{name = "water", amount = 100}, {name = "steam", amount = 1}}})
        local no_fluid = builders.merged(acid, {fluids = {}})

        assert.are.same({false, false, false, false}, {
          planner.is_item_fluid_recipe(one_item, "sulfuric-acid"), planner.is_item_fluid_recipe(three_items, "sulfuric-acid"),
          planner.is_item_fluid_recipe(two_fluids, "sulfuric-acid"), planner.is_item_fluid_recipe(no_fluid, "sulfuric-acid"),
        })
      end)

      it("refuses a recipe that makes something else too, or takes no time", function()
        local two_products = builders.merged(acid, {products = {builders.fluid_of(50, "sulfuric-acid"), builders.amount_of(1, "stone")}})
        local instant = builders.merged(acid, {energy = 0})

        assert.are.same({false, false}, {planner.is_item_fluid_recipe(two_products, "sulfuric-acid"), planner.is_item_fluid_recipe(instant, "sulfuric-acid")})
      end)
    end)

    describe("plan_item_fluid_plants", function()
      it("holds a plant down to what its inserter brings of the six items of a craft: 8.4 crafts, 420 a minute", function()
        local plan = planner.plan_item_fluid_plants(request{rate_per_minute = 420})

        assert.near(8.4, plan.crafts_each, 1e-9)
        assert.are.equal(1, plan.plants)
        assert.near(420, plan.output_per_minute, 1e-9)
      end)

      it("takes as many plants as the rate needs, a whole number making a little more than asked", function()
        local plan = planner.plan_item_fluid_plants(request{rate_per_minute = 1000})

        assert.are.equal(3, plan.plants)
        assert.near(1260, plan.output_per_minute, 1e-9)
        assert.near(420, plan.per_plant, 1e-9)
      end)

      it("says what the plants take a minute: the sulfur and the iron plates in the order of the recipe, and the water", function()
        local plan = planner.plan_item_fluid_plants(request{rate_per_minute = 1000})

        -- 3 plants of 8.4 crafts: 25.2 crafts a minute
        assert.are.same({"sulfur", "iron-plate", "water"}, {plan.items[1].name, plan.items[2].name, plan.fluids[1].name})
        assert.near(126, plan.items[1].amount, 1e-9)
        assert.near(25.2, plan.items[2].amount, 1e-9)
        assert.near(2520, plan.fluids[1].amount, 1e-9)
      end)

      it("makes more from an inserter that moves more, a hand of two items: 11.9 crafts", function()
        local plan = planner.plan_item_fluid_plants(request{inserter_stack_size = 2})

        assert.near(3600 / (2 * (1 / 0.014 + 8) + 2 / 0.014), plan.crafts_each, 1e-9)
      end)

      it("is held down by the machine when the inserter brings more than it crafts: a machine of speed 0.1 makes 6 crafts", function()
        local plan = planner.plan_item_fluid_plants(request{machine_speed = 0.1})

        assert.near(6, plan.crafts_each, 1e-9)
      end)

      it("counts the time of a craft: a recipe of 10 seconds is 6 crafts a minute at speed 1", function()
        local slow = builders.merged(acid, {energy = 10})

        local plan = planner.plan_item_fluid_plants(request{recipe = slow})

        assert.near(6, plan.crafts_each, 1e-9)
      end)

      it("refuses a rate that needs more plants than stand in the length of a run of pipes, naming the most", function()
        local plan, reason, max_rate = planner.plan_item_fluid_plants(request{plants_that_fit = 2, rate_per_minute = 841})

        assert.are.same({nil, "rate-too-high"}, {plan, reason})
        assert.near(840, max_rate, 1e-9)
      end)

      it("refuses a second plant when only one stands in the length", function()
        local plan, reason, max_rate = planner.plan_item_fluid_plants(request{plants_that_fit = 1, rate_per_minute = 421})

        assert.are.same({nil, "rate-too-high"}, {plan, reason})
        assert.near(420, max_rate, 1e-9)
      end)

      it("allows the most that stand in the length", function()
        local plan = planner.plan_item_fluid_plants(request{plants_that_fit = 2, rate_per_minute = 840})

        assert.are.equal(2, plan.plants)
      end)

      it("has one plant at least, however little stands in the length", function()
        local plan = planner.plan_item_fluid_plants(request{plants_that_fit = 0, rate_per_minute = 10})

        assert.are.equal(1, plan.plants)
      end)

      it("refuses a recipe it cannot handle", function()
        local plan, reason = planner.plan_item_fluid_plants(request{recipe = builders.merged(acid, {energy = 0})})

        assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
      end)
    end)

    describe("plants that make an item", function()
      -- 1 sulfur and 1 coal and 10 water make 2 explosives in 4 s: a machine of speed 1 makes 15 crafts a minute, 30 explosives. The one input
      -- inserter brings the 2 items of a craft in 25.2 crafts and the output inserter takes the 2 explosives away in 25.2 crafts.
      local explosives = {
        energy = 4, ingredients = {builders.amount_of(1, "sulfur"), builders.amount_of(1, "coal")}, fluids = {{name = "water", amount = 10}},
        products = {builders.amount_of(2, "explosives")},
      }

      local function item_request(changes)
        return builders.merged({
          product = "explosives", recipe = explosives, machine_speed = 1, rate_per_minute = 100, inserter_rotation_speed = 0.014, inserter_stack_size = 1,
          belt_speed = 0.03125, plants_that_fit = 106, lane_items_per_minute = 450,
        }, changes)
      end

      it("takes a recipe whose product is an item", function()
        assert.is_true(planner.is_item_fluid_recipe(explosives, "explosives"))
      end)

      it("makes what the machine makes when both inserters keep up: 15 crafts, 30 a minute, and 4 plants for 100", function()
        local plan = planner.plan_item_fluid_plants(item_request{})

        assert.near(15, plan.crafts_each, 1e-9)
        assert.are.same({4, 30}, {plan.plants, plan.per_plant})
      end)

      it("is held down by the output inserter when it brings more than it takes away: 3 items a craft take 16.8 crafts", function()
        local heavy = builders.merged(explosives, {products = {builders.amount_of(3, "explosives")}})

        local plan = planner.plan_item_fluid_plants(item_request{recipe = heavy, machine_speed = 4})

        assert.near(3600 / (3 / 0.014), plan.crafts_each, 1e-9)
      end)

      it("is not held down by an output inserter when it makes a fluid", function()
        local plan = planner.plan_item_fluid_plants(request{machine_speed = 1, lane_items_per_minute = 100, rate_per_minute = 1000})

        assert.near(8.4, plan.crafts_each, 1e-9)
        assert.are.equal(3, plan.plants)
      end)

      it("refuses a rate that needs more plants than a lane of the belt it leaves on carries, naming the most: 3 plants of 30 in 100", function()
        local plan, reason, max_rate = planner.plan_item_fluid_plants(item_request{lane_items_per_minute = 100, rate_per_minute = 91})

        assert.are.same({nil, "rate-too-high"}, {plan, reason})
        assert.near(90, max_rate, 1e-9)
      end)

      it("allows what a lane carries", function()
        local plan = planner.plan_item_fluid_plants(item_request{lane_items_per_minute = 100, rate_per_minute = 90})

        assert.are.equal(3, plan.plants)
      end)

      it("has one plant at least, however little a lane carries", function()
        local plan = planner.plan_item_fluid_plants(item_request{lane_items_per_minute = 10, rate_per_minute = 20})

        assert.are.equal(1, plan.plants)
      end)

      it("gives a plant two output inserters when one cannot move what the machine makes and the request allows two", function()
        -- a machine of speed 4 makes 60 crafts, 120 explosives, where one inserter moves 50.4: two move 100.8
        local plan = planner.plan_item_fluid_plants(item_request{machine_speed = 4, output_inserters_max = 2, rate_per_minute = 100})

        assert.are.equal(2, plan.output_inserters)
      end)

      it("gives one when the request allows no more, or when one is enough", function()
        local held = planner.plan_item_fluid_plants(item_request{machine_speed = 4, rate_per_minute = 100})
        local enough = planner.plan_item_fluid_plants(item_request{output_inserters_max = 2})

        assert.are.same({1, 1}, {held.output_inserters, enough.output_inserters})
      end)

      it("carries what two lanes carry when it has two inserters: 900 a minute, not 450", function()
        local one = planner.plan_item_fluid_plants(item_request{machine_speed = 4, rate_per_minute = 100})
        local two = planner.max_item_fluid_plants_rate(item_request{machine_speed = 4, output_inserters_max = 2, plants_that_fit = 1000})

        -- a plant of 2 inserters makes what the input inserter lets it: 25.2 crafts, 50.4 a minute; 900 / 50.4 is 17 plants
        assert.are.equal(1, one.output_inserters)
        assert.near(17 * 50.4, two, 1e-6)
      end)

      it("winds the belt for plants that go in twos with one inserter each when the request allows it, for more than a lane carries", function()
        local plan = planner.plan_item_fluid_plants(item_request{output_inserters_max = 2, rate_per_minute = 100, lane_items_per_minute = 90})

        assert.are.same({1, true}, {plan.output_inserters, plan.output_winds})
      end)

      it("keeps a plain belt when one lane carries the rate, though the plants could wind it", function()
        local plan = planner.plan_item_fluid_plants(item_request{output_inserters_max = 2, rate_per_minute = 100})

        assert.are.same({false, 4}, {plan.output_winds, plan.plants})
      end)

      it("keeps a plain belt for one plant alone, and when the request allows no winding", function()
        local alone = planner.plan_item_fluid_plants(item_request{output_inserters_max = 2, rate_per_minute = 30})
        local plain = planner.plan_item_fluid_plants(item_request{rate_per_minute = 100})

        assert.are.same({false, false}, {alone.output_winds, plain.output_winds})
      end)

      it("winds the belt for exactly two plants with one inserter each, the fewest that go in twos", function()
        local plan = planner.plan_item_fluid_plants(item_request{output_inserters_max = 2, rate_per_minute = 60, lane_items_per_minute = 45})

        assert.are.same({2, true}, {plan.plants, plan.output_winds})
      end)

      it("keeps one output inserter for a machine that makes what one moves, 50.4 a minute, and gives two for a little more", function()
        -- a machine makes 30 a minute at speed 1: speed 1.68 makes 50.4 and speed 1.7 makes 51
        local exact = planner.plan_item_fluid_plants(item_request{machine_speed = 1.68, output_inserters_max = 2})
        local more = planner.plan_item_fluid_plants(item_request{machine_speed = 1.7, output_inserters_max = 2})

        assert.are.same({1, 2}, {exact.output_inserters, more.output_inserters})
      end)

      it("makes one plant's worth at the most when a lane carries less than that", function()
        local max = planner.max_item_fluid_plants_rate(item_request{lane_items_per_minute = 10})

        assert.near(30, max, 1e-9)
      end)

      it("carries two lanes then: 900 a minute at the most, 30 plants of 30", function()
        local max = planner.max_item_fluid_plants_rate(item_request{output_inserters_max = 2, plants_that_fit = 1000})

        assert.near(900, max, 1e-6)
      end)

      it("gives a plant that makes a fluid one output inserter", function()
        local plan = planner.plan_item_fluid_plants(request{output_inserters_max = 2})

        assert.are.equal(1, plan.output_inserters)
      end)

      it("is not limited by a lane when the request names none", function()
        local plan = planner.plan_item_fluid_plants(item_request{lane_items_per_minute = false, rate_per_minute = 3000})

        assert.are.equal(100, plan.plants)
      end)
    end)

    describe("held_to", function()
      -- 1,000 a minute take 3 plants, which make 1,260: 126 sulfur, 25.2 iron plates and 2,520 water
      local function planned()
        return planner.plan_item_fluid_plants(request{})
      end

      it("holds what the plants make down to the most given, and what they take with it", function()
        local held = planner.held_to(planned(), 630)

        assert.near(630, held.output_per_minute, 1e-9)
        assert.near(63, held.items[1].amount, 1e-9)
        assert.near(12.6, held.items[2].amount, 1e-9)
        assert.near(1260, held.fluids[1].amount, 1e-9)
        assert.are.same({3, 420}, {held.plants, math.floor(held.per_plant + 0.5)})
      end)

      it("leaves the plan as it is when the plants make less than the most given", function()
        local plan = planned()

        assert.are.same(plan, planner.held_to(plan, 5000))
      end)

      it("does not change the plan it is given", function()
        local plan = planned()

        planner.held_to(plan, 630)

        assert.are.same(planned(), plan)
      end)
    end)

    describe("max_item_fluid_plants_rate", function()
      it("gives what as many plants as stand in the length make", function()
        assert.near(106 * 420, planner.max_item_fluid_plants_rate(request{}), 1e-6)
      end)

      it("gives one plant's worth at least", function()
        assert.near(420, planner.max_item_fluid_plants_rate(request{plants_that_fit = 0}), 1e-9)
      end)

      it("gives no rate, and the reason, for a recipe it cannot handle", function()
        local max_rate, reason = planner.max_item_fluid_plants_rate(request{recipe = builders.merged(acid, {fluids = {}})})

        assert.are.same({nil, "unsupported-recipe"}, {max_rate, reason})
      end)
    end)
  end)
end)
