-- spec/planner/belts/inserter_flow_spec.lua
-- How many inserters feed and empty a machine, and which kind (scripts/planner/belts/inserter_flow.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local inserter_flow = require("scripts.planner.belts.inserter_flow")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  describe("plan, with inserters that limit how fast a machine can be fed and emptied", function()
    it("needs one inserter on each side when the flow is far below what an inserter moves", function()
      local recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}

      local plan = planner.plan{
        product = "iron-plate", rate_per_minute = 18.75, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450, fuel = "coal",
        inserters = {items_per_minute = 50, max_input = 3, max_output = 3},
      }

      assert.are.equal(1, plan.input_inserters) -- 18.75 ore a minute
      assert.are.equal(1, plan.output_inserters) -- 18.75 plates a minute
    end)

    it("needs more inserters on the busier side when a machine moves more than one inserter can", function()
      local recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 60, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
        inserters = {items_per_minute = 50, max_input = 3, max_output = 3},
      }

      assert.are.equal(3, plan.input_inserters) -- 60 x 0.5 / 0.5 = 60 crafts x 2 plates = 120; 120 / 50 = 2.4, rounded up
      assert.are.equal(2, plan.output_inserters) -- 60 gears; 60 / 50 = 1.2, rounded up
    end)

    it("does not add an inserter when rounding error makes an exact fit look slightly over", function()
      local recipe = {energy = 0.35, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 60, recipe = recipe,
        machine_speed = 0.35, lane_items_per_minute = 450,
        inserters = {items_per_minute = 60, max_input = 3, max_output = 3},
      }

      assert.are.equal(2, plan.input_inserters) -- 120 plates a minute, written by the computer as 120.00000000000001
    end)

    it("runs a machine slower when its inserters cannot move what it needs", function()
      local recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 25, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
        inserters = {items_per_minute = 50, max_input = 1, max_output = 1},
      }

      assert.are.equal(1, plan.machines)
      assert.are.equal(25, plan.output_per_minute) -- eats 120 at full speed, gets 50, so makes 60 x 50 / 120
      assert.are.equal(50, plan.inputs[1].per_minute)
      assert.are.equal(1, plan.input_inserters)
      assert.are.equal(1, plan.output_inserters)
    end)

    it("needs more machines when each one runs slower because of its inserters", function()
      local recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 60, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
        inserters = {items_per_minute = 50, max_input = 1, max_output = 1},
      }

      assert.are.equal(3, plan.machines) -- 60 / 25 = 2.4, rounded up
    end)

    it("slows a machine by its output side when that side is the busier one", function()
      local recipe = {energy = 1, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(4, "iron-plate")}}

      local plan = planner.plan{
        product = "iron-plate", rate_per_minute = 200, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450, fuel = "coal",
        inserters = {items_per_minute = 100, max_input = 2, max_output = 2},
      }

      assert.are.equal(1, plan.machines)
      assert.are.equal(200, plan.output_per_minute) -- makes 240 at full speed, 2 inserters move 200
      assert.are.equal(50, plan.inputs[1].per_minute) -- eats 60 at full speed, so 60 x 200 / 240
      assert.are.equal(1, plan.input_inserters)
      assert.are.equal(2, plan.output_inserters)
    end)

    it("slows a machine by all its ingredients together when they are more than the input inserters move", function()
      local recipe = {
        energy = 0.5,
        ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
        products = {amount_of(1, "electronic-circuit")},
      }

      local plan = planner.plan{
        product = "electronic-circuit", rate_per_minute = 30, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
        inserters = {items_per_minute = 60, max_input = 2, max_output = 2},
      }

      assert.are.equal(1, plan.machines)
      assert.near(30, plan.output_per_minute, 1e-6) -- eats 240 at full speed, 2 inserters move 120, so makes 60 x 120 / 240
      assert.near(30, plan.inputs[1].per_minute, 1e-6) -- 1 plate a craft
      assert.near(90, plan.inputs[2].per_minute, 1e-6) -- 3 cables a craft
    end)

    it("fits more machines on the input lanes when the machines are slowed by their inserters", function()
      local recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan, reason, max_rate = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 500, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
        inserters = {items_per_minute = 50, max_input = 1, max_output = 1},
      }

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(450, max_rate, 1e-6) -- each machine eats 50 and makes 25; 900 / 50 = 18 machines, and 18 x 25 fills the output lane
    end)

    it("counts one inserter per side when no inserter limit is given", function()
      local recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 60, recipe = recipe,
        machine_speed = 0.5, lane_items_per_minute = 450,
      }

      assert.are.equal(1, plan.input_inserters)
      assert.are.equal(1, plan.output_inserters)
    end)
  end)

  describe("plan, with each side's own inserter limit", function()
    it("slows a machine by the output side's limit when the input side has room", function()
      local recipe = {energy = 1, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(2, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 100, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
        inserters = {items_per_minute = 100, max_input = 3, max_output = 1},
      }

      assert.are.equal(1, plan.machines)
      assert.near(100, plan.output_per_minute, 1e-6) -- makes 60 crafts x 2 = 120, one inserter moves 100
      assert.near(50, plan.inputs[1].per_minute, 1e-6) -- eats 60, so 60 x 100 / 120
      assert.are.equal(1, plan.input_inserters)
      assert.are.equal(1, plan.output_inserters)
    end)

    it("slows a machine by the input side's limit when the output side has room", function()
      local recipe = {energy = 1, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}

      local plan = planner.plan{
        product = "iron-gear-wheel", rate_per_minute = 50, recipe = recipe,
        machine_speed = 1, lane_items_per_minute = 450,
        inserters = {items_per_minute = 100, max_input = 1, max_output = 3},
      }

      assert.are.equal(1, plan.machines)
      assert.near(100, plan.inputs[1].per_minute, 1e-6) -- eats 60 crafts x 2 = 120, one inserter moves 100
      assert.near(50, plan.output_per_minute, 1e-6) -- makes 60, so 60 x 100 / 120
    end)
  end)

  describe("plan, with fast inserters", function()
    -- A machine of speed 1 that crafts every second eats `flow` items of its one ingredient a minute and makes as many of its
    -- product. One plain inserter moves 50.4 a minute, one fast inserter 144 (so two move 288 and three 432). The planner
    -- takes the slots it is given: the generator gives two to a 3x3 machine (see `layout.max_input_inserters`), and these
    -- specs give three to show the whole ladder.
    local limits = {items_per_minute = 50.4, fast_items_per_minute = 144, max_input = 3, max_output = 3, machine_size = 3}

    local function recipe_moving(flow)
      return {energy = 1, ingredients = {amount_of(flow / 60, "plate")}, products = {amount_of(flow / 60, "part")}}
    end

    local function plan_moving(flow, inserters)
      return planner.plan{
        product = "part", rate_per_minute = flow, recipe = recipe_moving(flow), machine_speed = 1,
        lane_items_per_minute = 450, inserters = inserters or limits,
      }
    end

    local function ladder(plan)
      return {plan.input_inserters, plan.input_tier, plan.output_inserters, plan.output_tier}
    end

    it("uses one plain inserter on each side while that moves what the machine eats and makes", function()
      assert.are.same({1, "plain", 1, "plain"}, ladder(plan_moving(48)))
    end)

    it("keeps one plain inserter when the flow is exactly what it moves", function()
      assert.are.same({1, "plain", 1, "plain"}, ladder(plan_moving(50.4)))
    end)

    it("uses one fast inserter when one plain inserter is not enough", function()
      assert.are.same({1, "fast", 1, "fast"}, ladder(plan_moving(90)))
    end)

    it("uses one fast inserter, not two plain ones, for a flow only two plain inserters would move", function()
      assert.are.same({1, "fast", 1, "fast"}, ladder(plan_moving(100)))
    end)

    it("keeps one fast inserter when the flow is exactly what it moves", function()
      assert.are.same({1, "fast", 1, "fast"}, ladder(plan_moving(144)))
    end)

    it("uses two fast inserters when one is not enough", function()
      assert.are.same({2, "fast", 2, "fast"}, ladder(plan_moving(200)))
    end)

    it("keeps two fast inserters when the flow is exactly what they move", function()
      assert.are.same({2, "fast", 2, "fast"}, ladder(plan_moving(288)))
    end)

    it("uses three fast inserters when two are not enough", function()
      assert.are.same({3, "fast", 3, "fast"}, ladder(plan_moving(300)))
    end)

    describe("and bulk inserters", function()
      local with_bulk = {items_per_minute = 50.4, fast_items_per_minute = 144, bulk_items_per_minute = 300, max_input = 3, max_output = 3, machine_size = 3}

      it("keeps one fast inserter while that moves the flow", function()
        assert.are.same({1, "fast", 1, "fast"}, ladder(plan_moving(144, with_bulk)))
      end)

      it("uses one bulk inserter, not two fast ones, when one fast inserter is not enough", function()
        assert.are.same({1, "bulk", 1, "bulk"}, ladder(plan_moving(200, with_bulk)))
      end)

      it("keeps one bulk inserter when the flow is exactly what it moves", function()
        assert.are.same({1, "bulk", 1, "bulk"}, ladder(plan_moving(300, with_bulk)))
      end)

      it("uses two bulk inserters when one is not enough", function()
        assert.are.same({2, "bulk", 2, "bulk"}, ladder(plan_moving(500, with_bulk)))
      end)

      it("goes from plain to bulk when no fast inserter is given", function()
        local no_fast = {items_per_minute = 50.4, bulk_items_per_minute = 300, max_input = 3, max_output = 3, machine_size = 3}

        assert.are.same({1, "bulk", 1, "bulk"}, ladder(plan_moving(90, no_fast)))
      end)

      it("leaves out a bulk inserter that is no faster than the fast one", function()
        local slow_bulk = {items_per_minute = 50.4, fast_items_per_minute = 144, bulk_items_per_minute = 144, max_input = 3, max_output = 3, machine_size = 3}

        assert.are.same({2, "fast", 2, "fast"}, ladder(plan_moving(200, slow_bulk)))
      end)

      it("makes every inserter of a woven side a bulk one when one belt needs it", function()
        local woven = {items_per_minute = 50.4, fast_items_per_minute = 144, bulk_items_per_minute = 300, max_input = 2, max_woven_input = 2, max_output = 2, machine_size = 3}
        local request = {
          product = "part", machine_speed = 1, inserters = woven,
          recipe = {energy = 1, ingredients = {amount_of(200 / 60, "plate"), amount_of(40 / 60, "gear")}, products = {amount_of(40 / 60, "part")}},
        }

        local rates = inserter_flow.rates_per_machine(request, {a = {"plate"}, b = {"gear"}})

        assert.are.same({"bulk", {a = 1, b = 1}}, {rates.input_tier, rates.belt_inserters})
      end)

      it("winds the root's belt in pairs of machines with one bulk output inserter each", function()
        local stage = {product = "part", machine_speed = 1, inserters = with_bulk, recipe = {energy = 1, ingredients = {amount_of(1, "ore")}, products = {amount_of(4, "part")}}}

        local most = planner.max_tree_rate({rate_per_minute = 1, lane_items_per_minute = 450, root = {stage = stage, suppliers = {}}})

        assert.near(900, most, 1e-6) -- 240 a minute each: a lane takes 1.875 machines' worth, and each lane gets two
      end)
    end)

    it("gives each side the inserters its own flow needs", function()
      local recipe = {energy = 1, ingredients = {amount_of(5, "plate")}, products = {amount_of(2 / 3, "part")}} -- 300 in, 40 out
      local plan = planner.plan{product = "part", rate_per_minute = 40, recipe = recipe, machine_speed = 1, lane_items_per_minute = 450, inserters = limits}

      assert.are.same({3, "fast", 1, "plain"}, ladder(plan))
    end)

    it("uses plain inserters when the request gives no limits at all", function()
      local plan = planner.plan{product = "part", rate_per_minute = 90, recipe = recipe_moving(90), machine_speed = 1, lane_items_per_minute = 450}

      assert.are.same({1, "plain", 1, "plain"}, ladder(plan)) -- one inserter on each side, as ever without limits
    end)

    it("uses plain inserters only, as many as it takes, when no fast inserter is given", function()
      local plain_only = {items_per_minute = 50.4, max_input = 3, max_output = 3}

      assert.are.same({2, "plain", 2, "plain"}, ladder(plan_moving(90, plain_only)))
    end)

    it("runs the machine slower when even all its fast inserters cannot move what it needs", function()
      local two_slots = {items_per_minute = 50.4, fast_items_per_minute = 144, max_input = 2, max_output = 2, machine_size = 3}

      local plan = plan_moving(300, two_slots)

      assert.are.equal(2, plan.machines) -- two fast inserters move 288 of the 300 a minute, so one machine makes 288 and 300 take two
    end)

    it("gives a machine that is used for part of its time the inserters that share needs: one plain for 45 of its 300", function()
      local plan = planner.plan{
        product = "part", rate_per_minute = 45, recipe = recipe_moving(300), machine_speed = 1,
        lane_items_per_minute = 450, inserters = limits,
      }

      assert.are.same({1, "plain", 1, "plain"}, ladder(plan)) -- 45 a minute: one plain inserter moves them
    end)

    it("gives a machine that is used for part of its time a fast inserter when its share is more than a plain one moves", function()
      local plan = planner.plan{
        product = "part", rate_per_minute = 60, recipe = recipe_moving(300), machine_speed = 1,
        lane_items_per_minute = 450, inserters = limits,
      }

      assert.are.same({1, "fast", 1, "fast"}, ladder(plan)) -- 60 a minute is more than the 50.4 of a plain inserter
    end)

    describe("the paired winding belt of the root stage, which one fast output inserter per 3x3 machine fills in turns", function()
      -- Machines that eat 60 plates and make 120 parts a minute: one fast output inserter each (144 a minute), so a lane
      -- carries 3.75 machines' worth. The belt gives both lanes to the machines in turns, so a lane gets half of them and,
      -- for an odd number, one lane one more: 7 machines fill 3.75 of one lane and 3 of the other, 8 fill both.
      local function stage(product, input, output, extra)
        local recipe = {energy = 1, ingredients = {amount_of(input, extra and extra.eats or "ore")}, products = {amount_of(output, product)}}
        return {product = product, recipe = recipe, machine_speed = 1, inserters = limits}
      end

      local function max_rate_of(root, suppliers)
        return planner.max_tree_rate({rate_per_minute = 1, lane_items_per_minute = 450, root = {stage = root, suppliers = suppliers or {}}})
      end

      it("carries two full lanes when each machine has one fast output inserter", function()
        assert.near(900, max_rate_of(stage("part", 1, 2)), 1e-6) -- 4 machines on each lane, of which 3.75 are used
      end)

      local function plan_of(rate)
        return planner.plan_tree({rate_per_minute = rate, lane_items_per_minute = 450, root = {stage = stage("part", 1, 2), suppliers = {}}}).plan
      end

      it("builds the fewest machines when their lanes carry what is asked", function()
        assert.are.same({3, 7}, {plan_of(300).machines, plan_of(810).machines}) -- 7 carry 810: 3.75 and 3 machines' worth
      end)

      it("builds one machine more when a lane cannot take what its odd one makes", function()
        assert.are.equal(8, plan_of(840).machines)
      end)

      it("says it makes what the lanes carry", function()
        assert.are.same({810, 900}, {plan_of(810).output_per_minute, plan_of(840).output_per_minute})
      end)

      it("carries twice the whole machines of a lane when a lane carries a whole number of them", function()
        assert.near(900, max_rate_of(stage("part", 1, 1.5)), 1e-6) -- machines making 90 a minute: 5 on each lane, 10 machines
      end)

      it("carries one lane when one plain inserter moves what each machine makes", function()
        assert.near(450, max_rate_of(stage("part", 1, 2 / 3)), 1e-6) -- 40 a minute: a plain inserter; 450 / 40 machines' worth, each making 40
      end)

      it("winds the belt the other way, a lane for each of two fast inserters, when a machine makes more than one moves", function()
        assert.near(900, max_rate_of(stage("part", 1, 3)), 1e-6) -- 180 a minute: two fast inserters; 2 x 450 / 180 = 5 machines' worth, each making 180
      end)

      it("does not pair the belt of a stage that feeds another, which carries one lane", function()
        local first = stage("plate", 1, 2) -- makes 120 plates a minute a machine, with one fast inserter
        local second = stage("part", 1, 1, {eats = "plate"})

        local most = max_rate_of(second, {{stage = first, suppliers = {}}})

        assert.near(450, most, 1e-6) -- one lane of plates; the root alone would take 900
      end)
    end)

    describe("the output belt of the root stage, which winds for two output inserters on a 3x3 machine", function()
      -- 5 plates in and 3 parts out a craft, 60 crafts a minute: 300 in (three fast inserters, every tile beside the machine,
      -- so rows of poles between the machines) and 180 out (two fast inserters).
      local function max_rate_with(input_per_craft)
        local recipe = {energy = 1, ingredients = {amount_of(input_per_craft, "plate")}, products = {amount_of(3, "part")}}
        local request = {
          rate_per_minute = 1, lane_items_per_minute = 450,
          root = {stage = {product = "part", recipe = recipe, machine_speed = 1, inserters = limits}, suppliers = {}},
        }
        return planner.max_tree_rate(request)
      end

      it("winds when a side is not full: the two lanes carry what the machines make together", function()
        assert.near(900, max_rate_with(1), 1e-6) -- 2 x 450 / 180 = 5 machines' worth, each making 180
      end)

      it("does not wind when the input side is full, which takes a row of poles: the product rides one lane", function()
        assert.near(450, max_rate_with(5), 1e-6) -- 450 / 180 machines' worth, each making 180
      end)
    end)
  end)

  describe("flows_of, what each input belt brings a machine", function()
    local inputs = {{name = "cable", per_minute = 180}, {name = "plate", per_minute = 60}}

    it("is what the ingredients on the belt add up to, for each belt in use", function()
      assert.are.same({a = 180, b = 60}, inserter_flow.flows_of(inputs, {a = {"cable"}, b = {"plate"}}))
    end)

    it("counts an item on both lanes of a belt once, whichever way the belt lists it", function()
      assert.are.same({a = 60}, inserter_flow.flows_of(inputs, {a = {"plate", "plate"}, b = {}}))
    end)

    it("shares what a machine eats of an item that two belts bring between them, half from each", function()
      assert.are.same({a = 90, b = 90, c = 60}, inserter_flow.flows_of(inputs, {a = {"cable"}, b = {"cable"}, c = {"plate"}}))
    end)
  end)
end)
