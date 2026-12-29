-- spec/planner/fluids/fluid_blocks_spec.lua
-- The rows of machines that make a fluid and the plants they feed (scripts/planner/fluids/fluid_blocks.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

describe("planner", function()
  describe("a row of machines that make a fluid from a fluid", function()
    -- 100 units of one fluid make 45 of another in 5 s: a machine of speed 1 makes 9 a second, 540 a minute, and takes in 1,200. A run
    -- of pipes has as many machines as stand in 320 tiles, 64 of 5 x 5: it carries all they need (the wiki: no limit of its flow).
    local crude = {name = "crude", amount = 100}
    local recipe = {energy = 5, ingredients = {}, fluids = {crude}, products = {builders.fluid_of(45, "gas")}}

    local function recipe_with(changes)
      return builders.merged(recipe, changes)
    end

    local function request(changes)
      return builders.merged({product = "gas", recipe = recipe, machine_speed = 1, rate_per_minute = 1000, machines_that_fit = 64}, changes)
    end

    describe("is_fluid_recipe", function()
      it("takes a recipe that takes one fluid and makes the product", function()
        assert.is_true(planner.is_fluid_recipe(recipe, "gas"))
      end)

      it("refuses a recipe that takes an item as well", function()
        local with_item = recipe_with{ingredients = {builders.amount_of(1, "iron-plate")}}

        assert.is_false(planner.is_fluid_recipe(with_item, "gas"))
      end)

      it("refuses a recipe that takes two fluids", function()
        local two_fluids = recipe_with{fluids = {crude, {name = "water", amount = 50}}}

        assert.is_false(planner.is_fluid_recipe(two_fluids, "gas"))
      end)

      it("refuses a recipe that takes no fluid", function()
        local no_fluid = recipe_with{fluids = {}}

        assert.is_false(planner.is_fluid_recipe(no_fluid, "gas"))
      end)

      it("refuses a recipe that makes more than one product", function()
        local two = recipe_with{products = {builders.fluid_of(45, "gas"), builders.fluid_of(25, "oil")}}

        assert.is_false(planner.is_fluid_recipe(two, "gas"))
      end)

      it("refuses a recipe that makes something other than the product", function()
        assert.is_false(planner.is_fluid_recipe(recipe, "oil"))
      end)

      it("refuses a recipe that takes no time, which no rate comes from", function()
        assert.is_false(planner.is_fluid_recipe(recipe_with{energy = 0}, "gas"))
      end)
    end)

    describe("plan_fluid_row", function()
      it("gives as many machines as the rate needs, which make a little more than asked", function()
        local plan = planner.plan_fluid_row(request{rate_per_minute = 1000})

        assert.are.same({machines = 2, output_per_minute = 1080, per_machine = 540}, plan) -- 1000 / 540 = 1.85 machines, 2 x 540
      end)

      it("gives one machine for the most one machine makes", function()
        local plan = planner.plan_fluid_row(request{rate_per_minute = 540})

        assert.are.equal(1, plan.machines)
      end)

      it("makes more from a machine of a better crafting speed", function()
        local plan = planner.plan_fluid_row(request{machine_speed = 2, rate_per_minute = 1000})

        assert.are.same({machines = 1, output_per_minute = 1080, per_machine = 1080}, plan)
      end)

      it("refuses a rate that needs more machines than stand in the length of a run of pipes, naming the most the row makes", function()
        local plan, reason, max_rate = planner.plan_fluid_row(request{machines_that_fit = 2, rate_per_minute = 1081})

        assert.are.same({nil, "rate-too-high", 1080}, {plan, reason, max_rate}) -- 2 x 540
      end)

      it("allows the most that stand in the length", function()
        local plan = planner.plan_fluid_row(request{machines_that_fit = 2, rate_per_minute = 1080})

        assert.are.equal(2, plan.machines)
      end)

      it("does not limit the machines by what they take in: a row of 64 takes in 76,800 crude oil a minute from one pipe", function()
        local plan = planner.plan_fluid_row(request{rate_per_minute = 34560})

        assert.are.equal(64, plan.machines)
      end)

      it("refuses a recipe the planner cannot handle", function()
        local plan, reason = planner.plan_fluid_row(request{recipe = recipe_with{energy = 0}})

        assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
      end)
    end)

    describe("max_fluid_row_rate", function()
      it("gives what as many machines as stand in the length of a run of pipes make", function()
        assert.are.equal(34560, planner.max_fluid_row_rate(request{})) -- 64 machines of 540
      end)

      it("gives more from machines that craft faster, as many of them", function()
        assert.are.equal(69120, planner.max_fluid_row_rate(request{machine_speed = 2})) -- 64 machines of 1,080
      end)

      it("gives one machine's worth at least, however long the machine is", function()
        assert.are.equal(540, planner.max_fluid_row_rate(request{machines_that_fit = 0}))
      end)

      it("gives no rate, and the reason, for a recipe it cannot handle", function()
        local max_rate, reason = planner.max_fluid_row_rate(request{recipe = recipe_with{energy = 0}})

        assert.are.same({nil, "unsupported-recipe"}, {max_rate, reason})
      end)
    end)
  end)

  describe("a plant of machines that make an item from a fluid that a row of machines makes", function()
    -- 20 gas make 1 solid fuel in 2 s (half as fast as the game's recipe): a machine of speed 1 makes 30 a minute and takes 600 gas.
    -- The gas comes from machines that make 45 of it from 100 crude oil in 5 s: 540 a minute from 1,200 crude oil each. A lane of the
    -- belt carries 450 a minute.
    local fuel = {energy = 2, ingredients = {}, fluids = {{name = "gas", amount = 20}}, products = {builders.amount_of(1, "fuel")}}
    local gas_maker = {energy = 5, ingredients = {}, fluids = {{name = "crude", amount = 100}}, products = {builders.fluid_of(45, "gas")}}

    local function request(changes)
      return builders.merged({
        product = "fuel", recipe = fuel, machine_speed = 1, maker_recipe = gas_maker, maker_speed = 1, rate_per_minute = 100,
        makers_that_fit = 64, plants_that_fit = 106, lane_items_per_minute = 450, inserter_items_per_minute = 90,
      }, changes)
    end

    describe("plan_fluid_plant", function()
      it("gives as many machines as the rate needs and as many that make the fluid as those take", function()
        local plan = planner.plan_fluid_plant(request{rate_per_minute = 100})

        -- 100 / 30 = 3.3 machines, 4, which could make 120. The 100 asked take 2,000 gas: 3.7 machines of 540, 4, whose 2,160 gas (from
        -- 4,800 crude oil) makes 108
        assert.are.equal(4, plan.plants)
        assert.are.equal(4, plan.makers)
        assert.are.same({108, 30, 2160}, {plan.output_per_minute, plan.per_plant, plan.fluid_per_minute})
        assert.near(4800, plan.source_per_minute, 1e-6)
      end)

      it("gives as many machines that make the fluid as the rate takes, not as many as the machines of the plant could take", function()
        local plan = planner.plan_fluid_plant(request{rate_per_minute = 10})

        -- 10 a minute take 200 gas: 1 machine of 540, where the plant's one machine could take 600
        assert.are.same({1, 1}, {plan.plants, plan.makers})
      end)

      it("makes what the machines that make the fluid supply when that is less than the machines of the plant could make", function()
        local plan = planner.plan_fluid_plant(request{rate_per_minute = 10})

        -- 540 gas make 27 a minute, from 1,200 crude oil
        assert.are.same({27, 30, 540}, {plan.output_per_minute, plan.per_plant, plan.fluid_per_minute})
        assert.near(1200, plan.source_per_minute, 1e-6)
      end)

      it("needs a second machine for the fluid when the first makes less than the rate takes", function()
        local plan = planner.plan_fluid_plant(request{rate_per_minute = 28})

        assert.are.same({1, 2}, {plan.plants, plan.makers}) -- 560 gas against 540
      end)

      it("makes less from a machine whose inserter cannot move what it makes, and takes less fluid for it", function()
        local plan = planner.plan_fluid_plant(request{rate_per_minute = 100, inserter_items_per_minute = 20})

        -- 20 a minute from each machine, from 400 gas: 5 machines, 2,000 gas, 4 machines for it
        assert.are.same({5, 4, 100, 20, 2000}, {plan.plants, plan.makers, plan.output_per_minute, plan.per_plant, plan.fluid_per_minute})
      end)

      it("keeps one output inserter for a machine that makes what one moves, 90 a minute, and gives two for a little more, when the request allows two", function()
        -- a machine makes 30 a minute at speed 1: speed 3 makes 90 and speed 3.02 makes 90.6
        local exact = planner.plan_fluid_plant(request{machine_speed = 3, output_inserters_max = 2})
        local more = planner.plan_fluid_plant(request{machine_speed = 3.02, output_inserters_max = 2})

        assert.are.same({1, 2}, {exact.output_inserters, more.output_inserters})
      end)

      it("winds the belt for two plants with one inserter each when the request allows it, and keeps a plain belt for one plant alone", function()
        -- a lane of 45 a minute, less than the 60 of two plants
        local two = planner.plan_fluid_plant(request{output_inserters_max = 2, rate_per_minute = 60, lane_items_per_minute = 45})
        local alone = planner.plan_fluid_plant(request{output_inserters_max = 2, rate_per_minute = 30})

        assert.are.same({{2, true}, {1, false}}, {{two.plants, two.output_winds}, {alone.plants, alone.output_winds}})
      end)

      it("keeps a plain belt when one lane carries the rate, though the plants could wind it", function()
        local plan = planner.plan_fluid_plant(request{output_inserters_max = 2, rate_per_minute = 450})

        assert.are.same({15, false}, {plan.plants, plan.output_winds})
      end)

      it("refuses a rate that needs more machines than a lane of the belt carries, naming the most", function()
        local plan, reason, max_rate = planner.plan_fluid_plant(request{rate_per_minute = 451})

        assert.are.same({nil, "rate-too-high", 450}, {plan, reason, max_rate}) -- 15 machines of 30
      end)

      it("allows the most a lane carries", function()
        local plan = planner.plan_fluid_plant(request{rate_per_minute = 450})

        assert.are.equal(15, plan.plants)
      end)

      it("allows the most a lane carries when float rounding puts the count just under a whole number", function()
        -- 3.33 a minute from each machine: 450 / 3.3333333333333335 is 134.99999999999997, which is 135 machines
        local slow = request{machine_speed = 0.5, recipe = builders.merged(fuel, {energy = 9}), rate_per_minute = 450, inserter_items_per_minute = 1000, plants_that_fit = 1000}

        local plan = planner.plan_fluid_plant(slow)

        assert.are.equal(135, plan.plants)
      end)

      it("refuses a rate that needs more fluid than the machines that make it make, which are as many as fit in the length of the pipe", function()
        -- 5 machines of 540 make 2,700 gas: 4 machines of the plant take 2,400, not 3,000
        local plan, reason, max_rate = planner.plan_fluid_plant(request{makers_that_fit = 5, rate_per_minute = 150})

        assert.are.same({nil, "rate-too-high", 120}, {plan, reason, max_rate})
      end)

      it("refuses a rate that needs more machines of the plant than fit in the length of the pipe, naming the most", function()
        local plan, reason, max_rate = planner.plan_fluid_plant(request{plants_that_fit = 3, rate_per_minute = 100})

        assert.are.same({nil, "rate-too-high", 90}, {plan, reason, max_rate})
      end)

      it("has one machine at least, however little fits", function()
        local plan = planner.plan_fluid_plant(request{makers_that_fit = 0, plants_that_fit = 0, rate_per_minute = 10})

        assert.are.equal(1, plan.plants)
      end)

      it("counts what a craft makes: a recipe that makes two items a craft makes twice as much from the same fluid", function()
        local twice = builders.merged(fuel, {products = {builders.amount_of(2, "fuel")}})

        local plan = planner.plan_fluid_plant(request{recipe = twice, rate_per_minute = 100})

        -- 60 a minute from each machine (30 crafts of 2, from 600 gas): 2 machines. The 100 asked take 1,000 gas: 2 machines of 540,
        -- whose 1,080 gas makes 108
        assert.are.same({2, 2, 108, 60, 1080}, {plan.plants, plan.makers, plan.output_per_minute, plan.per_plant, plan.fluid_per_minute})
      end)

      it("refuses a recipe that takes two items", function()
        local with_items = builders.merged(fuel, {ingredients = {builders.amount_of(1, "iron-plate"), builders.amount_of(1, "copper-plate")}})

        local plan, reason = planner.plan_fluid_plant(request{recipe = with_items})

        assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
      end)

      it("refuses a recipe that takes an item and two fluids", function()
        local too_much = builders.merged(fuel, {ingredients = {builders.amount_of(1, "coal")}, fluids = {{name = "gas", amount = 20}, {name = "water", amount = 5}}})

        local plan, reason = planner.plan_fluid_plant(request{recipe = too_much})

        assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
      end)

      it("refuses a fluid that the machines of the row do not make", function()
        local other = builders.merged(gas_maker, {products = {builders.fluid_of(45, "oil")}})

        local plan, reason = planner.plan_fluid_plant(request{maker_recipe = other})

        assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
      end)
    end)

    describe("a recipe that takes an item, which comes in by a belt", function()
      -- 1 coal and 20 gas make 2 plastic in 1 s: a machine of speed 1 makes 120 a minute, held to the 90 that its output inserter moves
      -- (the request's); the input inserter moves 50 coal a minute, which is 100 plastic, and the belt that brings the coal in carries 900.
      local plastic = {
        energy = 1, ingredients = {builders.amount_of(1, "coal")}, fluids = {{name = "gas", amount = 20}}, products = {builders.amount_of(2, "plastic")},
      }

      local function plastic_request(changes)
        return request(builders.merged({
          product = "plastic", recipe = plastic, rate_per_minute = 100, input_inserter_items_per_minute = 50, item_belt_items_per_minute = 900,
        }, changes))
      end

      it("takes the recipes of one item and one fluid", function()
        assert.is_true(planner.is_plant_recipe(plastic, "plastic"))
      end)

      it("makes what the output inserter moves and takes the item and the fluid for it", function()
        local plan = planner.plan_fluid_plant(plastic_request{rate_per_minute = 180})

        -- 90 a minute from each: 45 crafts, 45 coal and 900 gas. 180 / 90 is 2 machines, which take 1,800 gas: 4 machines of 540
        assert.are.same({2, 4, 180, 90, 1800}, {plan.plants, plan.makers, plan.output_per_minute, plan.per_plant, plan.fluid_per_minute})
        assert.are.same({{name = "coal", amount = 90}}, plan.items)
        assert.are.same({}, plan.supplied)
      end)

      it("makes less when the input inserter cannot bring the item fast enough, 30 coal a minute being 60 plastic", function()
        local plan = planner.plan_fluid_plant(plastic_request{input_inserter_items_per_minute = 30, rate_per_minute = 120})

        assert.are.same({2, 60, {{name = "coal", amount = 60}}}, {plan.plants, plan.per_plant, plan.items}) -- 120 / 60 is 2 machines, of 30 coal
      end)

      describe("for a recipe that takes 2 coal and makes 3 plastic in a craft", function()
        local heavy = {
          energy = 1, ingredients = {builders.amount_of(2, "coal")}, fluids = {{name = "gas", amount = 20}}, products = {builders.amount_of(3, "plastic")},
        }

        -- 180 a minute from the machine and from an output inserter of 1,000; the input inserter's 60 coal a minute is 30 crafts, 90 plastic
        local function heavy_request(changes)
          return plastic_request(builders.merged({recipe = heavy, inserter_items_per_minute = 1000, input_inserter_items_per_minute = 60}, changes))
        end

        it("counts what a craft takes and what it makes against the input inserter: 60 coal is 30 crafts, 90 plastic", function()
          local plan = planner.plan_fluid_plant(heavy_request{rate_per_minute = 90})

          assert.are.same({1, 90, {{name = "coal", amount = 60}}}, {plan.plants, plan.per_plant, plan.items})
        end)

        it("limits the plants by the coal the belt carries, 60 a minute for each machine: 100 is 1 machine", function()
          local max = planner.max_fluid_plant_rate(heavy_request{item_belt_items_per_minute = 100})

          assert.are.equal(90, max)
        end)

        it("allows the machines the belt carries the coal of: 180 is 3 machines of 60", function()
          local max = planner.max_fluid_plant_rate(heavy_request{item_belt_items_per_minute = 180})

          assert.are.equal(270, max)
        end)
      end)

      it("has no item for a recipe of fluids only", function()
        local plan = planner.plan_fluid_plant(request{rate_per_minute = 100})

        assert.are.same({}, plan.items)
      end)

      it("limits the plants by what the belt that brings the item in carries: 100 a minute of coal is 2 machines of 45", function()
        local plan, reason, max_rate = planner.plan_fluid_plant(plastic_request{item_belt_items_per_minute = 100, rate_per_minute = 200})

        assert.are.same({nil, "rate-too-high", 180}, {plan, reason, max_rate})
      end)

      it("allows the most the belt carries", function()
        local plan = planner.plan_fluid_plant(plastic_request{item_belt_items_per_minute = 100, rate_per_minute = 180})

        assert.are.equal(2, plan.plants)
      end)

      it("stops when the input inserter is not given, which is a bug of the caller", function()
        local build = function() planner.plan_fluid_plant(plastic_request{input_inserter_items_per_minute = false}) end

        assert.has_error(build)
      end)
    end)

    describe("a recipe that takes a second fluid, which comes in by a pipe", function()
      -- 30 water and 30 gas make 2 sulfur in 1 s: a machine of speed 1 makes 120 a minute and takes 1,800 gas, held to the 90 that its
      -- inserter moves (the request's): 45 crafts a minute, from 1,350 gas and 1,350 water.
      local sulfur = {
        energy = 1, ingredients = {}, fluids = {{name = "water", amount = 30}, {name = "gas", amount = 30}}, products = {builders.amount_of(2, "sulfur")},
      }

      local function sulfur_request(changes)
        return request(builders.merged({product = "sulfur", recipe = sulfur, rate_per_minute = 100}, changes))
      end

      it("takes the recipes of one fluid or two, and of nothing else", function()
        local three = builders.merged(sulfur, {fluids = {{name = "a", amount = 1}, {name = "b", amount = 1}, {name = "c", amount = 1}}})
        local with_item = builders.merged(sulfur, {ingredients = {builders.amount_of(1, "iron-plate")}})

        assert.are.same({true, true, false, false}, {
          planner.is_plant_recipe(sulfur, "sulfur"), planner.is_plant_recipe(fuel, "fuel"), planner.is_plant_recipe(three, "sulfur"),
          planner.is_plant_recipe(with_item, "sulfur"),
        })
      end)

      it("takes the gas of the machines that make it by the fluid they make, whichever the recipe lists first", function()
        local plan = planner.plan_fluid_plant(sulfur_request{rate_per_minute = 180})

        -- 180 / 90: 2 machines, 180 a minute, from 2,700 gas: 5 machines of 540, from 6,000 crude oil
        assert.are.same({2, 5, 180, 90, 2700}, {plan.plants, plan.makers, plan.output_per_minute, plan.per_plant, plan.fluid_per_minute})
        assert.near(6000, plan.source_per_minute, 1e-6)
      end)

      it("says how much of the fluid that comes in the plants take a minute", function()
        local plan = planner.plan_fluid_plant(sulfur_request{rate_per_minute = 180})

        assert.are.same({{name = "water", amount = 2700}}, plan.supplied) -- 2 machines x 45 crafts x 30
      end)

      it("says no fluid comes in for a recipe of one fluid", function()
        local plan = planner.plan_fluid_plant(request{rate_per_minute = 100})

        assert.are.same({}, plan.supplied)
      end)

      it("limits the rate by the lane of the belt, as for one fluid: 5 machines of 90", function()
        assert.are.equal(450, planner.max_fluid_plant_rate(sulfur_request{}))
      end)

      it("refuses a recipe that takes none of the fluid the machines of the row make", function()
        local no_gas = builders.merged(sulfur, {fluids = {{name = "water", amount = 30}, {name = "oil", amount = 30}}})

        local plan, reason = planner.plan_fluid_plant(sulfur_request{recipe = no_gas})

        assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
      end)
    end)

    describe("max_fluid_plant_rate", function()
      it("gives what the machines make that a lane carries, 15 of 30", function()
        assert.are.equal(450, planner.max_fluid_plant_rate(request{}))
      end)

      it("gives what two lanes carry when the request allows winding and the plants go in twos with one inserter each: 30 of 30", function()
        local max = planner.max_fluid_plant_rate(request{output_inserters_max = 2, makers_that_fit = 1000, plants_that_fit = 1000})

        assert.near(900, max, 1e-6)
      end)

      it("gives one machine's worth at least, however little fits", function()
        assert.are.equal(30, planner.max_fluid_plant_rate(request{makers_that_fit = 0, plants_that_fit = 0}))
      end)

      it("gives no rate, and the reason, for a recipe it cannot handle", function()
        local max_rate, reason = planner.max_fluid_plant_rate(request{recipe = builders.merged(fuel, {energy = 0})})

        assert.are.same({nil, "unsupported-recipe"}, {max_rate, reason})
      end)
    end)

    -- The fluid made by a block of several columns of machines (the oil blueprint of advanced oil processing), which the request describes by the
    -- fluid it makes, the most of it a minute and what it makes of it when asked for some: here whole sets of machines that make 500 gas each, at
    -- the most 1,200, with nothing of a row of machines in the request.
    describe("a plant whose fluid a block of several columns of machines makes", function()
      local function block_request(changes)
        local asked = {}
        local given = request(builders.merged({
          maker_recipe = {energy = 5, ingredients = {}, fluids = {{name = "crude", amount = 100}, {name = "water", amount = 50}},
            products = {builders.fluid_of(25, "heavy"), builders.fluid_of(55, "gas")}},
          maker_fluid = "gas", maker_most = 1200,
          maker_supply = function(gas)
            asked[#asked + 1] = gas
            local sets = math.ceil(gas / 500 - 1e-9)
            return {output = sets * 500, block = {sets = sets}}
          end,
        }, changes))
        return given, asked
      end

      it("asks the block for the gas the rate takes, and makes what that gas makes", function()
        local given, asked = block_request{rate_per_minute = 25}

        local plan = planner.plan_fluid_plant(given)

        -- 25 a minute take 500 gas, one set; the one plant of 30 could take 600
        assert.are.same({500}, asked)
        assert.are.same({1, 1}, {plan.plants, plan.maker_block.sets})
        assert.are.same({25, 500}, {plan.output_per_minute, plan.fluid_per_minute})
      end)

      it("makes what the block supplies when that is less than the plants could make", function()
        local given = block_request{rate_per_minute = 25, maker_supply = function(gas) return {output = 400, block = {gas = gas}} end}

        local plan = planner.plan_fluid_plant(given)

        assert.are.same({20, 400}, {plan.output_per_minute, plan.fluid_per_minute}) -- 400 gas make 20 of the 30 the plant could
      end)

      it("has no machines of a row in the plan, which the block says instead", function()
        local plan = planner.plan_fluid_plant((block_request{rate_per_minute = 25}))

        assert.are.same({nil, nil, nil}, {plan.makers, plan.maker_speed_modules, plan.source_per_minute})
      end)

      it("takes the gas of the fluid the request says the block makes, whichever product of its recipe comes first", function()
        local given = block_request{rate_per_minute = 25}

        assert.is_not_nil(planner.plan_fluid_plant(given)) -- the first product of the recipe is the heavy oil
      end)

      it("limits the plants by the most the block makes: 1,200 gas feed two plants of 600", function()
        local given = block_request{rate_per_minute = 100}

        local plan, reason, max_rate = planner.plan_fluid_plant(given)

        assert.are.same({nil, "rate-too-high", 60}, {plan, reason, max_rate})
      end)

      it("names the most the plants make with what the block makes at the most", function()
        assert.are.equal(60, planner.max_fluid_plant_rate((block_request{})))
      end)

      it("does not use the machines that fit of a row, which a block does not have", function()
        assert.are.equal(60, planner.max_fluid_plant_rate((block_request{makers_that_fit = 0})))
      end)

      it("refuses a block that makes no fluid the plants take", function()
        local max_rate, reason = planner.max_fluid_plant_rate((block_request{maker_fluid = "water"}))

        assert.are.same({nil, "unsupported-recipe"}, {max_rate, reason})
      end)
    end)
  end)
end)
