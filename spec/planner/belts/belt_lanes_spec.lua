-- spec/planner/belts/belt_lanes_spec.lua
-- Which lanes of the belts of a stage carry what, and the furnaces built wide (scripts/planner/belts/belt_lanes.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  describe("plan, for a machine with no fuel and one ingredient (both lanes carry it)", function()
    it("puts the ingredient on both input lanes when the machine needs no fuel", function()
      local recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 10, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
      }

      assert.are.same({"iron-plate", "iron-plate"}, plan.lanes)
    end)

    it("fits more machines on the input belt when the ingredient has both lanes to itself", function()
      local recipe = {energy = 3.2, ingredients = {amount_of(3, "iron-ore")}, products = {amount_of(1, "iron-plate")}}

      local plan = planner.plan{
        product = "iron-plate", rate_per_minute = 300, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
      }

      assert.are.equal(16, plan.machines) -- 300 / 18.75; 900 / (18.75 crafts x 3 ore) = 16
    end)

    it("refuses the rate when both input lanes are full, naming the most that fits", function()
      local recipe = {energy = 3.2, ingredients = {amount_of(3, "iron-ore")}, products = {amount_of(1, "iron-plate")}}

      local plan, reason, max_rate = planner.plan{
        product = "iron-plate", rate_per_minute = 301, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
      }

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(300, max_rate, 1e-6) -- 16 machines x 18.75
    end)

    it("gives the ingredient only one lane when a fuel takes the other", function()
      local recipe = {energy = 3.2, ingredients = {amount_of(3, "iron-ore")}, products = {amount_of(1, "iron-plate")}}

      local plan, reason, max_rate = planner.plan{
        product = "iron-plate", rate_per_minute = 160, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450, fuel = "coal",
      }

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(150, max_rate, 1e-6) -- 450 / 56.25 = 8 machines x 18.75
    end)

    it("does not remove a machine when rounding error makes an exact output lane fit look slightly over", function()
      -- Seven machines make exactly 600 a minute, the whole lane, but 600 / 85.714... comes out as 6.999999999999999.
      local recipe = {energy = 0.35, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 600, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 600,
      }

      assert.are.equal(7, plan.machines) -- 600 gears / 85.714... a machine
    end)

    it("keeps the product on one lane when the input uses both lanes", function()
      local recipe = {energy = 1, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(2, "iron-plate")}}

      local plan, reason, max_rate = planner.plan{
        product = "iron-plate", rate_per_minute = 451, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
      }

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(450, max_rate, 1e-6) -- each machine makes 60 crafts x 2 = 120; the lane takes 450 / 120 = 3.75 machines' worth
    end)
  end)

  describe("plan, for a machine with two ingredients (one lane each)", function()
    it("puts one ingredient on each input lane when the recipe has two", function()
      local recipe = {
        energy = 0.5,
        ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
        products = {amount_of(1, "electronic-circuit")},
      }

      local plan = planner.plan{
        product = "electronic-circuit", rate_per_minute = 60, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
      }

      assert.are.same({"iron-plate", "copper-cable"}, plan.lanes)
    end)

    it("totals each ingredient separately when the recipe has two", function()
      local recipe = {
        energy = 0.5,
        ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
        products = {amount_of(1, "electronic-circuit")},
      }

      local plan = planner.plan{
        product = "electronic-circuit", rate_per_minute = 120, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
      }

      assert.are.equal(2, plan.machines) -- 60 crafts a minute each
      assert.are.equal("iron-plate", plan.inputs[1].name)
      assert.near(120, plan.inputs[1].per_minute, 1e-6) -- 2 machines x 60 crafts x 1
      assert.are.equal("copper-cable", plan.inputs[2].name)
      assert.near(360, plan.inputs[2].per_minute, 1e-6) -- 2 machines x 60 crafts x 3
    end)

    it("builds a machine for the part of a machine that the lane of the most eaten ingredient can still feed", function()
      local recipe = {
        energy = 0.5,
        ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
        products = {amount_of(1, "electronic-circuit")},
      }

      local plan = planner.plan{
        product = "electronic-circuit", rate_per_minute = 150, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
      }

      assert.are.equal(3, plan.machines) -- the cable lane feeds 450 / 180 = 2.5 machines' worth
      assert.near(150, plan.output_per_minute, 1e-6) -- 2.5 x 60, not 3 x 60
      assert.near(450, plan.inputs[2].per_minute, 1e-6) -- 2.5 machines x 60 crafts x 3 cables: the whole lane
    end)

    it("limits the rate by the ingredient whose lane fills first when the recipe has two", function()
      local recipe = {
        energy = 0.5,
        ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
        products = {amount_of(1, "electronic-circuit")},
      }

      local plan, reason, max_rate = planner.plan{
        product = "electronic-circuit", rate_per_minute = 151, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
      }

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(150, max_rate, 1e-6) -- 450 / 180 = 2.5 machines' worth x 60; the plates alone would allow 7.5
    end)

    it("limits the rate by the first ingredient when its lane fills first", function()
      local recipe = {
        energy = 0.5,
        ingredients = {amount_of(3, "copper-cable"), amount_of(1, "iron-plate")},
        products = {amount_of(1, "electronic-circuit")},
      }

      local plan, reason, max_rate = planner.plan{
        product = "electronic-circuit", rate_per_minute = 151, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
      }

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(150, max_rate, 1e-6) -- the same recipe with its ingredients listed the other way round
    end)

    it("counts inserters for both ingredients together when they share a machine's input side", function()
      local recipe = {
        energy = 0.5,
        ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
        products = {amount_of(1, "electronic-circuit")},
      }

      local plan = planner.plan{
        product = "electronic-circuit", rate_per_minute = 60, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
        inserters = {items_per_minute = 100, max_input = 3, max_output = 3},
      }

      assert.are.equal(3, plan.input_inserters) -- 60 crafts x (1 plate + 3 cables) = 240; 240 / 100 = 2.4, rounded up
      assert.are.equal(1, plan.output_inserters) -- 60 circuits
    end)
  end)

  describe("plan, for recipes that do not fit the input belt", function()
    it("does not support the recipe when two ingredients and a fuel need three lanes", function()
      local recipe = {
        energy = 3.2,
        ingredients = {amount_of(1, "iron-ore"), amount_of(1, "stone")},
        products = {amount_of(1, "iron-plate")},
      }

      local plan, reason = planner.plan{
        product = "iron-plate", rate_per_minute = 10, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450, fuel = "coal",
      }

      assert.is_nil(plan)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("does not support the recipe when it has three ingredients", function()
      local recipe = {
        energy = 0.5,
        ingredients = {amount_of(1, "iron-plate"), amount_of(1, "iron-gear-wheel"), amount_of(1, "electronic-circuit")},
        products = {amount_of(1, "inserter")},
      }

      local plan, reason = planner.plan{
        product = "inserter", rate_per_minute = 10, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
      }

      assert.is_nil(plan)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("does not support the recipe when it has no ingredients", function()
      local recipe = {energy = 1, ingredients = {}, products = {amount_of(1, "iron-plate")}}

      local plan, reason = planner.plan{
        product = "iron-plate", rate_per_minute = 10, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
      }

      assert.is_nil(plan)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("does not support the recipe when it makes a second product that would clog the machine", function()
      local recipe = {
        energy = 1,
        ingredients = {amount_of(1, "iron-ore")},
        products = {amount_of(1, "iron-plate"), amount_of(1, "stone")},
      }

      local plan, reason = planner.plan{
        product = "iron-plate", rate_per_minute = 10, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
      }

      assert.is_nil(plan)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("does not support the recipe when it takes no time", function()
      local instant = {energy = 0, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}

      local plan, reason = planner.plan{
        product = "iron-plate", rate_per_minute = 10, recipe = instant,
        machine_speed = 1, lane_items_per_minute = 450, fuel = "coal",
      }

      assert.is_nil(plan)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("does not support the request when the recipe does not make the product", function()
      local recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}

      local plan, reason = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 10, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450, fuel = "coal",
      }

      assert.is_nil(plan)
      assert.are.equal("unsupported-recipe", reason)
    end)
  end)

  describe("plan, with the product on one lane or two", function()
    it("keeps the product on one lane when one inserter empties each machine", function()
      local recipe = {energy = 1, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan, reason, max_rate = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 451, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
        inserters = {items_per_minute = 100, max_input = 2, max_output = 2},
      }

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(450, max_rate, 1e-6) -- makes and eats 60 a minute, one inserter each side; 450 / 60 = 7.5 machines' worth
    end)

    it("uses both output lanes when two inserters empty each machine", function()
      local recipe = {energy = 1, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(2, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 480, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
        inserters = {items_per_minute = 100, max_input = 2, max_output = 2},
      }

      assert.are.equal(4, plan.machines) -- one lane alone would stop at 450 (450 / 120 = 3.75 machines' worth)
      assert.are.equal(2, plan.output_inserters) -- 120 a minute needs two inserters of 100
    end)

    it("limits the rate by what the two lanes carry together when two inserters empty each machine", function()
      local recipe = {energy = 1, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(2, "iron-gear-wheel")}}

      local plan, reason, max_rate = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 901, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
        inserters = {items_per_minute = 100, max_input = 2, max_output = 2},
      }

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(900, max_rate, 1e-6) -- 2 x 450 / 120 = 7.5 machines' worth x 120, whichever lane fills first
    end)

    it("takes a rate that one lane cannot carry when two inserters empty each machine, as the second lane takes the rest", function()
      local recipe = {energy = 1, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(2, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 541, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
        inserters = {items_per_minute = 100, max_input = 2, max_output = 2},
      }

      assert.are.equal(5, plan.machines) -- 541 / 120 = 4.5; the lane of one inserter's 100 each would have stopped at 540
    end)

    it("keeps the product on one lane when three inserters empty each machine, which the belt cannot wind for", function()
      local recipe = {energy = 1, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(5, "iron-gear-wheel")}}

      local plan, reason, max_rate = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 451, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
        inserters = {items_per_minute = 100, max_input = 3, max_output = 3},
      }

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(450, max_rate, 1e-6) -- each machine makes 60 crafts x 5 = 300 and needs 3 inserters; 450 / 300 = 1.5 machines' worth
    end)
  end)

  describe("a furnace stage that may be built wide: a second input belt, an output belt that winds in twos", function()
    -- A furnace column makes 18.75 plates a minute a furnace, and a lane carries 450: 24 furnaces fill the lane of ore and the
    -- lane of plates. Built wide, the ore rides three lanes (the second belt carries it on both) and the plates two, which
    -- the winding belt in twos carries for 2 * 24 = 48 furnaces (24 on each lane, which is a lane full): 48 * 18.75 = 900
    -- plates a minute.
    local plate_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
    local gear_recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
    local furnace_inserters = {items_per_minute = 50.4, max_input = 1, max_output = 1, machine_size = 2}
    local assembler_inserters = {items_per_minute = 50.4, max_input = 2, max_output = 2, machine_size = 3}

    local function furnace(options)
      options = options or {}
      return {
        product = "iron-plate", recipe = plate_recipe, machine_speed = 1, fuel = options.fuel == nil and "coal" or options.fuel or nil,
        inserters = options.inserters == nil and furnace_inserters or options.inserters, wide = options.wide,
      }
    end

    local function gear_assembler()
      return {product = "iron-gear-wheel", recipe = gear_recipe, machine_speed = 0.5, inserters = assembler_inserters}
    end

    it("builds the furnaces plain while the rate fits what a plain column makes", function()
      local plan = planner.plan{rate_per_minute = 450, lane_items_per_minute = 450, product = "iron-plate", recipe = plate_recipe,
        machine_speed = 1, fuel = "coal", inserters = furnace_inserters, wide = true}

      assert.are.same({24, false, {"iron-ore", "coal"}}, {plan.machines, plan.wide, plan.lanes})
    end)

    it("builds them wide when the rate is above that, with three lanes of ore and a second plain input inserter, for belt b", function()
      local plan = planner.plan{rate_per_minute = 451, lane_items_per_minute = 450, product = "iron-plate", recipe = plate_recipe,
        machine_speed = 1, fuel = "coal", inserters = furnace_inserters, wide = true}

      assert.are.same({25, true, {"iron-ore", "coal", "iron-ore", "iron-ore"}, 2}, {plan.machines, plan.wide, plan.lanes, plan.input_inserters})
    end)

    it("makes 900 plates a minute at the most, with 48 furnaces, where it made 450 with 24", function()
      local request = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace{wide = true}}}
      local plain = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace()}}

      assert.are.same({900, 450}, {planner.max_rate(request), planner.max_rate(plain)})
    end)

    it("plans the most with 48 furnaces", function()
      local plans = planner.plan_chain{rate_per_minute = 900, lane_items_per_minute = 450, stages = {furnace{wide = true}}}

      assert.are.same({48, true}, {plans[1].machines, plans[1].wide})
    end)

    it("refuses a rate above that, naming the most", function()
      local plans, reason, most = planner.plan_chain{rate_per_minute = 901, lane_items_per_minute = 450, stages = {furnace{wide = true}}}

      assert.are.same({nil, "rate-too-high", 900}, {plans, reason, most})
    end)

    it("does not build furnaces wide that are not asked to be, and refuses the rate", function()
      local plans, reason, most = planner.plan_chain{rate_per_minute = 451, lane_items_per_minute = 450, stages = {furnace()}}

      assert.are.same({nil, "rate-too-high", 450}, {plans, reason, most})
    end)

    it("does not build furnaces wide when the layout does not know the size of the machine", function()
      local stage = furnace{wide = true, inserters = {items_per_minute = 50.4, max_input = 1, max_output = 1}}

      assert.are.equal(450, planner.max_rate{rate_per_minute = 1, lane_items_per_minute = 450, stages = {stage}})
    end)

    it("does not build furnaces wide when one plain inserter on a side is not all the machine gets", function()
      local stage = furnace{wide = true, inserters = {items_per_minute = 50.4, max_input = 2, max_output = 2, machine_size = 2}}
      stage.recipe = {energy = 0.5, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}} -- 120 plates a minute: two inserters a side

      local plain = {product = stage.product, recipe = stage.recipe, machine_speed = 1, fuel = "coal", inserters = stage.inserters}

      assert.are.equal(planner.max_rate{rate_per_minute = 1, lane_items_per_minute = 450, stages = {plain}},
        planner.max_rate{rate_per_minute = 1, lane_items_per_minute = 450, stages = {stage}})
    end)

    describe("a machine that burns no fuel (the electric furnace), which has only the output belt that winds in twos", function()
      -- Its one belt has the ore on both lanes already, so what built wide adds is the two lanes of plates: 48 machines fill them, as
      -- the 48 that burn fuel do, and no second belt or second inserter for plates (bricks, below, take a second belt).
      local steel_recipe = {energy = 16, ingredients = {amount_of(5, "iron-plate")}, products = {amount_of(1, "steel-plate")}}
      local steel = {product = "steel-plate", recipe = steel_recipe, machine_speed = 1, inserters = furnace_inserters, wide = true}

      it("makes a plain column at a rate it fits, with the ore on both lanes of its belt", function()
        local plan = planner.plan{rate_per_minute = 450, lane_items_per_minute = 450, product = "iron-plate", recipe = plate_recipe,
          machine_speed = 1, inserters = furnace_inserters, wide = true}

        assert.are.same({24, false, {"iron-ore", "iron-ore"}}, {plan.machines, plan.wide, plan.lanes})
      end)

      it("builds it wide when the rate is above that, with the same lanes and one plain input inserter", function()
        local plan = planner.plan{rate_per_minute = 451, lane_items_per_minute = 450, product = "iron-plate", recipe = plate_recipe,
          machine_speed = 1, inserters = furnace_inserters, wide = true}

        assert.are.same({25, true, {"iron-ore", "iron-ore"}, 1}, {plan.machines, plan.wide, plan.lanes, plan.input_inserters})
      end)

      it("makes 900 plates a minute at the most, where it made 450", function()
        local wide = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace{wide = true, fuel = false}}}
        local plain = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace{fuel = false}}}

        assert.are.same({900, 450}, {planner.max_rate(wide), planner.max_rate(plain)})
      end)

      it("builds the machines of a chain wide, and the stage that eats their plates takes them on both lanes", function()
        local request = {rate_per_minute = 226, lane_items_per_minute = 450, stages = {furnace{wide = true, fuel = false}, gear_assembler()}}

        local plans = planner.plan_chain(request)

        assert.are.same({{25, true, {"iron-ore", "iron-ore"}}, {5, false, {"iron-plate", "iron-plate"}}},
          {{plans[1].machines, plans[1].wide, plans[1].lanes}, {plans[2].machines, plans[2].wide, plans[2].lanes}})
      end)

      it("makes 180 steel a minute at the most from the machines that eat their plates, where it made 90", function()
        local wide = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace{wide = true, fuel = false}, steel}}
        local plain = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace{fuel = false}, steel}}

        assert.are.same({180, 90}, {planner.max_rate(wide), planner.max_rate(plain)}) -- 48 machines eat the 900 plates of 48, 24 the 450 of 24
      end)

      it("leaves a machine plain that is fed by another stage, which makes the plates it eats on both lanes", function()
        local plans = planner.plan_chain{rate_per_minute = 180, lane_items_per_minute = 450, stages = {furnace{wide = true, fuel = false}, steel}}

        assert.are.same({true, false, {"iron-plate", "iron-plate"}}, {plans[1].wide, plans[2].wide, plans[2].lanes})
      end)

      it("does not build it wide when the layout does not know the size of the machine", function()
        local stage = furnace{wide = true, fuel = false, inserters = {items_per_minute = 50.4, max_input = 1, max_output = 1}}

        assert.are.equal(450, planner.max_rate{rate_per_minute = 1, lane_items_per_minute = 450, stages = {stage}})
      end)

      describe("that eats more than it makes (two stone for a brick), which takes a second belt of ore when one is not enough", function()
        -- A machine at speed 2 makes 37.5 bricks a minute from 75 stone. One belt brings 900 stone, 450 bricks (12 machines);
        -- two bring 1800, the 900 bricks that the two lanes of the winding belt take (24 machines).
        local brick_recipe = {energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1, "stone-brick")}}
        local three_by_three = {items_per_minute = 50.4, max_input = 3, max_output = 3, machine_size = 3}

        local function bricks(options)
          options = options or {}
          return {
            product = "stone-brick", recipe = options.recipe or brick_recipe, machine_speed = options.speed or 2,
            inserters = options.inserters or three_by_three, wide = options.wide ~= false,
          }
        end

        local function most_of(stage)
          return planner.max_rate{rate_per_minute = 1, lane_items_per_minute = 450, stages = {stage}}
        end

        local function planned(rate, stage)
          return planner.plan_chain{rate_per_minute = rate, lane_items_per_minute = 450, stages = {stage}}[1]
        end

        it("keeps one plain column at a rate one belt of ore brings", function()
          local plan = planned(450, bricks())

          assert.are.same({12, false, {"stone", "stone"}, 2}, {plan.machines, plan.wide, plan.lanes, plan.input_inserters})
        end)

        it("takes a second belt of ore above that, one of the two inserters of every machine on each belt", function()
          local plan = planned(451, bricks())

          assert.are.same({13, true, {"stone", "stone", "stone", "stone"}, 2, "plain"},
            {plan.machines, plan.wide, plan.lanes, plan.input_inserters, plan.input_tier})
        end)

        it("makes 900 bricks a minute at the most, where one belt of ore made 450", function()
          assert.are.same({900, 450}, {most_of(bricks()), most_of(bricks{wide = false})})
        end)

        local with_fast = {items_per_minute = 50.4, fast_items_per_minute = 144, max_input = 3, max_output = 3, machine_size = 3}

        it("takes a second inserter for the second belt where one fast inserter fed the machine", function()
          local plain, wide = planned(450, bricks{inserters = with_fast}), planned(900, bricks{inserters = with_fast})

          assert.are.same({{1, "fast"}, {2, "fast"}}, {{plain.input_inserters, plain.input_tier}, {wide.input_inserters, wide.input_tier}})
        end)

        it("keeps the one belt when the winding output belt alone makes the rate, as with productivity", function()
          -- 1.2 bricks from 2 stone: the one belt of 900 stone brings 540 bricks, more than the 450 of a lane of them.
          local productive = {energy = 3.2, ingredients = {amount_of(2, "stone")}, products = {amount_of(1.2, "stone-brick")}}

          local wide, widest = planned(540, bricks{recipe = productive, inserters = with_fast}), planned(541, bricks{recipe = productive, inserters = with_fast})

          assert.are.same({{true, {"stone", "stone"}}, {true, {"stone", "stone", "stone", "stone"}}},
            {{wide.wide, wide.lanes}, {widest.wide, widest.lanes}})
        end)

        it("takes no second belt for machines that are not 3 x 3", function()
          assert.are.equal(450, most_of(bricks{inserters = {items_per_minute = 50.4, max_input = 2, max_output = 2, machine_size = 2}}))
        end)

        it("takes no second belt for a machine that needs three inserters for what it eats, which two belts cannot give it", function()
          assert.are.equal(450, most_of(bricks{speed = 4})) -- 150 stone a minute
        end)

        it("feeds a stage that takes the bricks on both lanes: 180 walls a minute, where one belt of ore made 90", function()
          -- A wall takes 5 bricks; an assembler makes 7.5 a minute, so it eats 37.5 bricks.
          local wall_recipe = {energy = 4, ingredients = {amount_of(5, "stone-brick")}, products = {amount_of(1, "stone-wall")}}
          local wall = {product = "stone-wall", recipe = wall_recipe, machine_speed = 0.5, inserters = assembler_inserters}
          local function most(wide)
            return planner.max_rate{rate_per_minute = 1, lane_items_per_minute = 450, stages = {bricks{wide = wide}, wall}}
          end

          assert.are.same({180, 90}, {most(true), most(false)})
        end)

        it("keeps the one belt of ore for bricks when the tree is built wide for another stage and they fit it", function()
          -- A widget takes 100 gears and a wall. Three widgets a minute are 600 plates for the gears, which only wide plate
          -- machines make, and 15 bricks, which one belt of ore brings.
          local wall_recipe = {energy = 4, ingredients = {amount_of(5, "stone-brick")}, products = {amount_of(1, "stone-wall")}}
          local wall = {product = "stone-wall", recipe = wall_recipe, machine_speed = 0.5, inserters = assembler_inserters}
          local widget_recipe = {energy = 1, ingredients = {amount_of(100, "iron-gear-wheel"), amount_of(1, "stone-wall")}, products = {amount_of(1, "widget")}}
          local widget = {product = "widget", recipe = widget_recipe, machine_speed = 1, inserters = assembler_inserters}
          local gears = {stage = gear_assembler(), suppliers = {{stage = furnace{wide = true, fuel = false}, suppliers = {}}}}
          local walls = {stage = wall, suppliers = {{stage = bricks(), suppliers = {}}}}

          local plans = planner.plan_tree{rate_per_minute = 3, lane_items_per_minute = 450, root = {stage = widget, suppliers = {gears, walls}}}

          local plates, brick_plan = plans.suppliers[1].suppliers[1].plan, plans.suppliers[2].suppliers[1].plan
          assert.are.same({true, {"stone", "stone"}}, {plates.wide, brick_plan.lanes})
        end)
      end)
    end)

    it("builds the furnaces of a chain wide, and the stage that eats their plates takes them on both lanes", function()
      local request = {rate_per_minute = 226, lane_items_per_minute = 450, stages = {furnace{wide = true}, gear_assembler()}}

      local plans = planner.plan_chain(request)

      assert.are.same({{25, true, {"iron-ore", "coal", "iron-ore", "iron-ore"}}, {5, false, {"iron-plate", "iron-plate"}}}, -- 226 gears are 4.5 assemblers of 50.4
        {{plans[1].machines, plans[1].wide, plans[1].lanes}, {plans[2].machines, plans[2].wide, plans[2].lanes}})
    end)

    it("makes more gears with wide furnaces than with plain ones: 450 a minute, where it made 225", function()
      local wide = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace{wide = true}, gear_assembler()}}
      local plain = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace(), gear_assembler()}}

      assert.are.same({450, 225}, {planner.max_rate(wide), planner.max_rate(plain)})
    end)

    it("leaves the furnaces of a chain plain at a rate the plain chain makes", function()
      local plans = planner.plan_chain{rate_per_minute = 225, lane_items_per_minute = 450, stages = {furnace{wide = true}, gear_assembler()}}

      assert.are.same({false, {"iron-plate"}}, {plans[1].wide, plans[2].lanes})
    end)

    it("leaves the furnaces plain that feed a stage that burns fuel too: the fuel needs the lane the plates would take", function()
      local steel_recipe = {energy = 16, ingredients = {amount_of(5, "iron-plate")}, products = {amount_of(1, "steel-plate")}}
      local steel = {product = "steel-plate", recipe = steel_recipe, machine_speed = 1, fuel = "coal", inserters = furnace_inserters}
      local wide = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace{wide = true}, steel}}
      local plain = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace(), steel}}

      assert.are.equal(planner.max_rate(plain), planner.max_rate(wide))
    end)

    describe("steel furnaces after furnaces built wide, which take their fuel on a belt of their own", function()
      -- A steel furnace eats 5 plates every 16 s: 18.75 a minute, like a furnace makes, and makes 3.75 steel a minute. The
      -- plates ride both lanes of the belt (900 a minute from 48 furnaces) and the fuel has a belt of its own, so 48
      -- steel furnaces make 180 where the plain design, with the fuel on a lane of the plates' belt, made 90.
      local steel_recipe = {energy = 16, ingredients = {amount_of(5, "iron-plate")}, products = {amount_of(1, "steel-plate")}}
      local function steel(options)
        options = options or {}
        return {
          product = "steel-plate", recipe = steel_recipe, machine_speed = 1, fuel = "coal", wide = options.wide,
          inserters = options.inserters or furnace_inserters,
        }
      end

      it("makes 180 steel a minute at the most, with 48 steel furnaces, where it made 90", function()
        local wide = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace{wide = true}, steel{wide = true}}}
        local plain = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace(), steel()}}

        assert.are.same({180, 90}, {planner.max_rate(wide), planner.max_rate(plain)})
      end)

      it("builds both wide, the steel furnaces with the plates on two lanes and the fuel on two of its own", function()
        local plans = planner.plan_chain{rate_per_minute = 100, lane_items_per_minute = 450, stages = {furnace{wide = true}, steel{wide = true}}}

        assert.are.same({{true, 27}, {true, 27, {"iron-plate", "iron-plate", "coal", "coal"}, 2}},
          {{plans[1].wide, plans[1].machines}, {plans[2].wide, plans[2].machines, plans[2].lanes, plans[2].input_inserters}})
      end)

      it("builds both plain at a rate the plain design makes", function()
        local plans = planner.plan_chain{rate_per_minute = 90, lane_items_per_minute = 450, stages = {furnace{wide = true}, steel{wide = true}}}

        assert.are.same({false, false, {"iron-plate", "coal"}}, {plans[1].wide, plans[2].wide, plans[2].lanes})
      end)

      it("leaves the steel furnaces and the iron furnaces before them plain when the stage that eats the steel eats more", function()
        -- A widget takes 100 gears and a steel plate. Three widgets a minute are 600 plates for the gears, which only wide
        -- furnaces make, so the tree is built wide, but not the steel furnaces: the widget does not take steel on both lanes.
        local widget_recipe = {energy = 1, ingredients = {amount_of(100, "iron-gear-wheel"), amount_of(1, "steel-plate")}, products = {amount_of(1, "widget")}}
        local widget = {product = "widget", recipe = widget_recipe, machine_speed = 1, inserters = assembler_inserters}
        local gears = {stage = gear_assembler(), suppliers = {{stage = furnace{wide = true}, suppliers = {}}}}
        local steel_chain = {stage = steel{wide = true}, suppliers = {{stage = furnace{wide = true}, suppliers = {}}}}

        local plans = planner.plan_tree{rate_per_minute = 3, lane_items_per_minute = 450, root = {stage = widget, suppliers = {gears, steel_chain}}}

        assert.are.same({true, false, false}, {
          plans.suppliers[1].suppliers[1].plan.wide, plans.suppliers[2].plan.wide, plans.suppliers[2].suppliers[1].plan.wide,
        }) -- the iron furnaces of the gears, the steel furnaces, the iron furnaces of the steel
      end)

      it("makes no more than the plain design when the steel furnaces cannot be built wide", function()
        local unknown_size = {items_per_minute = 50.4, max_input = 1, max_output = 1}
        local request = {rate_per_minute = 1, lane_items_per_minute = 450, stages = {furnace{wide = true}, steel{wide = true, inserters = unknown_size}}}

        assert.are.equal(90, planner.max_rate(request))
      end)
    end)

    it("leaves the furnaces plain that feed a stage with a second ingredient: the lane is that ingredient's", function()
      local alloy_recipe = {energy = 1, ingredients = {amount_of(1, "iron-plate"), amount_of(1, "copper-plate")}, products = {amount_of(1, "alloy")}}
      local copper = furnace()
      copper.product, copper.recipe = "copper-plate", {energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}}
      local wide_copper = furnace{wide = true}
      wide_copper.product, wide_copper.recipe = copper.product, copper.recipe
      local alloy = {product = "alloy", recipe = alloy_recipe, machine_speed = 0.5, inserters = assembler_inserters}
      local wide = {rate_per_minute = 1, lane_items_per_minute = 450, root = {stage = alloy, suppliers = {{stage = furnace{wide = true}, suppliers = {}}, {stage = wide_copper, suppliers = {}}}}}
      local plain = {rate_per_minute = 1, lane_items_per_minute = 450, root = {stage = alloy, suppliers = {{stage = furnace(), suppliers = {}}, {stage = copper, suppliers = {}}}}}

      assert.are.equal(planner.max_tree_rate(plain), planner.max_tree_rate(wide))
    end)

    describe("when the design is built wide for a rate that a plain one cannot make", function()
      -- A widget takes 100 gears and a pipe. Three widgets a minute are 600 plates for the gears, more than a plain column makes, so the
      -- design is built wide, with the furnaces that make the plates of the pipes: 3 plates a minute, 3 / 18.75 of a furnace.
      local function plans_for_widgets()
        local pipe_recipe = {energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}
        local widget_recipe = {energy = 1, ingredients = {amount_of(100, "iron-gear-wheel"), amount_of(1, "pipe")}, products = {amount_of(1, "widget")}}
        local pipe_assembler = {product = "pipe", recipe = pipe_recipe, machine_speed = 0.5, inserters = assembler_inserters}
        local widget = {product = "widget", recipe = widget_recipe, machine_speed = 1, inserters = assembler_inserters}
        local gears = {stage = gear_assembler(), suppliers = {{stage = furnace{wide = true}, suppliers = {}}}}
        local pipes = {stage = pipe_assembler, suppliers = {{stage = furnace{wide = true}, suppliers = {}}}}

        return planner.plan_tree{rate_per_minute = 3, lane_items_per_minute = 450, root = {stage = widget, suppliers = {gears, pipes}}}
      end

      it("builds plain the furnaces whose plates one lane carries, with one input inserter", function()
        local pipe_furnaces = plans_for_widgets().suppliers[2].suppliers[1].plan

        assert.are.same({1, false, 1}, {pipe_furnaces.machines, pipe_furnaces.wide, pipe_furnaces.input_inserters})
      end)

      it("keeps wide, with both input inserters, the furnaces whose plates fill more than a lane", function()
        local gear_furnaces = plans_for_widgets().suppliers[1].suppliers[1].plan

        assert.are.same({true, 2}, {gear_furnaces.wide, gear_furnaces.input_inserters})
      end)
    end)
  end)

  describe("belt_of, the input belt of a stage that an ingredient rides", function()
    local belts = {a = {"circuit", "gear"}, b = {"plate"}, c = {"stick"}}

    it("says belt a for an ingredient that is on it", function()
      assert.are.equal("a", planner.belt_of(belts, "gear"))
    end)

    it("says belt b for an ingredient that is on it", function()
      assert.are.equal("b", planner.belt_of(belts, "plate"))
    end)

    it("says belt c for an ingredient that is on it", function()
      assert.are.equal("c", planner.belt_of(belts, "stick"))
    end)

    it("says belt a for the ingredient of a stage that has no belt c", function()
      assert.are.equal("a", planner.belt_of({a = {"plate", "cable"}, b = {}}, "cable"))
    end)

    it("refuses an item that is on none of the belts", function()
      assert.has_error(function() planner.belt_of(belts, "wood") end, "planner: wood is on none of the input belts of the stage")
    end)
  end)
end)
