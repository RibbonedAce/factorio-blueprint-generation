-- spec/planner/stage_tree_spec.lua
-- `planner.plan_tree` and `planner.max_tree_rate`: the plans of a tree of stages (scripts/planner/stage_tree.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  describe("plan_tree, for a recipe with two made ingredients", function()
    -- A furnace (speed 1, 3.2 s) makes 18.75 plates a minute. An assembler (speed 0.5, 0.5 s) crafts 60 times a
    -- minute: cables, 1 plate to 2 cables, eat 60 plates and make 120; circuits, 1 plate and 3 cables to 1, eat 60
    -- plates and 180 cables and make 60.
    local iron_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
    local copper_recipe = {energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}}
    local cable_recipe = {energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}
    local circuit_recipe = {
      energy = 0.5, ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")},
      products = {amount_of(1, "electronic-circuit")},
    }

    -- A stage of the tree with the stages that make its ingredients.
    local function tree_of(product, recipe, machine_speed, suppliers, fuel)
      return {stage = {product = product, recipe = recipe, machine_speed = machine_speed, fuel = fuel}, suppliers = suppliers}
    end

    local function iron_plates() return tree_of("iron-plate", iron_recipe, 1, {}, "coal") end
    local function copper_cables()
      return tree_of("copper-cable", cable_recipe, 0.5, {tree_of("copper-plate", copper_recipe, 1, {}, "coal")})
    end

    local function circuits(rate, circuit_stage)
      return {
        rate_per_minute = rate, lane_items_per_minute = 450,
        root = circuit_stage or tree_of("electronic-circuit", circuit_recipe, 0.5, {iron_plates(), copper_cables()}),
      }
    end

    it("builds for each ingredient the machines its share of the rate needs", function()
      local plans = planner.plan_tree(circuits(60))

      assert.are.equal(1, plans.plan.machines) -- 60 circuits a minute is one assembler
      assert.are.equal(4, plans.suppliers[1].plan.machines) -- 60 plates / 18.75 = 3.2
      assert.are.equal(2, plans.suppliers[2].plan.machines) -- 180 cables / 120 = 1.5
      assert.are.equal(5, plans.suppliers[2].suppliers[1].plan.machines) -- 90 plates for the cables / 18.75 = 4.8
    end)

    it("takes each made ingredient on a lane of its own", function()
      local plans = planner.plan_tree(circuits(60))

      assert.are.same({"iron-plate", "copper-cable"}, plans.plan.lanes)
    end)

    it("takes ore and fuel on the lanes of the stages fed raw items", function()
      local plans = planner.plan_tree(circuits(60))

      assert.are.same({"iron-ore", "coal"}, plans.suppliers[1].plan.lanes)
      assert.are.same({"copper-plate"}, plans.suppliers[2].plan.lanes)
    end)

    it("shows the root making what all its stages make together, which is at least the rate asked", function()
      local plans = planner.plan_tree(circuits(55))

      -- one assembler could make 60, 5 copper furnaces make 93.75 plates for 62.5 circuits' cables,
      -- but 3 iron furnaces make only 56.25 plates, one for each circuit
      assert.near(56.25, plans.plan.output_per_minute, 1e-6)
    end)

    it("shows the root making only what the chain of the second ingredient can feed", function()
      local plans = planner.plan_tree(circuits(50))

      -- 4 copper furnaces make 75 plates, which is 150 cables and so 50 circuits; 3 iron furnaces would allow 56.25
      assert.near(50, plans.plan.output_per_minute, 1e-6)
    end)

    it("refuses a rate that the lane of one ingredient cannot carry", function()
      local plans, reason, max_rate = planner.plan_tree(circuits(151))

      assert.is_nil(plans)
      assert.are.equal("rate-too-high", reason)
      assert.near(150, max_rate, 1e-6) -- one lane carries 450 cables, 3 for each circuit
    end)

    it("refuses a rate that the lane of the other ingredient cannot carry", function()
      local hungry = {
        energy = 0.5, ingredients = {amount_of(10, "iron-plate"), amount_of(3, "copper-cable")},
        products = {amount_of(1, "electronic-circuit")},
      }

      local _, reason, max_rate = planner.plan_tree(circuits(100, tree_of("electronic-circuit", hungry, 0.5, {iron_plates(), copper_cables()})))

      assert.are.equal("rate-too-high", reason)
      assert.near(45, max_rate, 1e-6) -- a lane carries 450 plates a minute, 10 for each circuit
    end)

    it("allows the rate when the lane of an ingredient is exactly full", function()
      local plans = planner.plan_tree(circuits(150))

      assert.are.equal(3, plans.plan.machines) -- 150 / 60 = 2.5, rounded up
      assert.are.equal(8, plans.suppliers[1].plan.machines) -- 150 plates / 18.75
      assert.are.equal(12, plans.suppliers[2].suppliers[1].plan.machines) -- 225 plates / 18.75
    end)

    it("names the same most as the refusal does", function()
      local _, _, refused_max = planner.plan_tree(circuits(1000))

      local max_rate = planner.max_tree_rate(circuits(1))

      assert.are.equal(refused_max, max_rate)
    end)

    it("gives nil and unsupported-recipe for the most when a stage far down the tree does not fit", function()
      local two_products = {energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate"), amount_of(1, "slag")}}
      local cables = tree_of("copper-cable", cable_recipe, 0.5, {tree_of("copper-plate", two_products, 1, {}, "coal")})

      local max_rate, reason = planner.max_tree_rate(circuits(60, tree_of("electronic-circuit", circuit_recipe, 0.5, {iron_plates(), cables})))

      assert.is_nil(max_rate)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("sizes the stages that feed a stage by what it eats of each, whatever order they are listed in", function()
      local swapped = tree_of("electronic-circuit", circuit_recipe, 0.5, {copper_cables(), iron_plates()})

      local plans = planner.plan_tree(circuits(60, swapped))

      assert.are.same({"iron-plate", "copper-cable"}, plans.plan.lanes) -- the recipe's order
      assert.are.equal(2, plans.suppliers[1].plan.machines) -- 180 cables / 120 = 1.5
      assert.are.equal(4, plans.suppliers[2].plan.machines) -- 60 plates / 18.75 = 3.2
    end)

    it("refuses a stage fed by a stage that makes none of its ingredients", function()
      local wrong = tree_of("electronic-circuit", circuit_recipe, 0.5, {iron_plates(), tree_of("stone-brick", iron_recipe, 1, {}, "coal")})

      local plans, reason = planner.plan_tree(circuits(60, wrong))

      assert.is_nil(plans)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("refuses a stage fed by two stages that make the same ingredient", function()
      local twice = tree_of("electronic-circuit", circuit_recipe, 0.5, {iron_plates(), iron_plates()})

      local plans, reason = planner.plan_tree(circuits(60, twice))

      assert.is_nil(plans)
      assert.are.equal("unsupported-recipe", reason)
    end)

    it("refuses a stage fed by made ingredients that burns fuel", function()
      local burning = tree_of("electronic-circuit", circuit_recipe, 0.5, {iron_plates(), copper_cables()}, "coal")

      local _, reason = planner.plan_tree(circuits(10, burning))

      assert.are.equal("unsupported-recipe", reason)
    end)

    it("passes the demand down through every level of a tree", function()
      -- One machine (speed 1, 1 s) crafts 60 a minute. T eats 2 U and 1 plate; U eats 3 plates and 1 gear; plates and gears come from ore.
      local function stage(product, ingredients, suppliers)
        local recipe = {energy = 1, ingredients = ingredients, products = {amount_of(1, product)}}
        return tree_of(product, recipe, 1, suppliers, #suppliers == 0 and "coal" or nil)
      end
      local plate = stage("plate", {amount_of(1, "ore")}, {})
      local gear = stage("gear", {amount_of(1, "scrap")}, {})
      local u = stage("u", {amount_of(3, "plate"), amount_of(1, "gear")}, {plate, gear})
      local t = stage("t", {amount_of(2, "u"), amount_of(1, "plate")}, {u, stage("plate", {amount_of(1, "ore")}, {})})

      local plans = planner.plan_tree{rate_per_minute = 60, lane_items_per_minute = 450, root = t}

      assert.are.equal(1, plans.plan.machines) -- 60 t
      assert.are.equal(2, plans.suppliers[1].plan.machines) -- 120 u
      assert.are.equal(6, plans.suppliers[1].suppliers[1].plan.machines) -- 360 plates for the u
      assert.are.equal(2, plans.suppliers[1].suppliers[2].plan.machines) -- 120 gears for the u
      assert.are.equal(1, plans.suppliers[2].plan.machines) -- 60 plates for the t
    end)
  end)

  describe("plan_tree, for a recipe with one made ingredient and a raw one", function()
    -- A pole: 1 wood and 2 cables make 2 poles, in 0.5 s. An assembler (speed 0.5) crafts 60 times a minute:
    -- 60 wood and 120 cables in, 120 poles out. Cables: 1 plate to 2 cables, 120 cables is one assembler.
    local pole_recipe = {
      energy = 0.5, ingredients = {amount_of(1, "wood"), amount_of(2, "copper-cable")}, products = {amount_of(2, "pole")},
    }
    local cable_recipe = {energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}
    local copper_recipe = {energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}}

    local function tree_of(product, recipe, machine_speed, suppliers, fuel)
      return {stage = {product = product, recipe = recipe, machine_speed = machine_speed, fuel = fuel}, suppliers = suppliers}
    end

    local function cables()
      return tree_of("copper-cable", cable_recipe, 0.5, {tree_of("copper-plate", copper_recipe, 1, {}, "coal")})
    end

    local function poles(rate, recipe)
      return {
        rate_per_minute = rate, lane_items_per_minute = 450,
        root = tree_of("pole", recipe or pole_recipe, 0.5, {cables()}),
      }
    end

    it("takes the raw item and the made one on a lane each, in the recipe's order", function()
      local plans = planner.plan_tree(poles(60))

      assert.are.same({"wood", "copper-cable"}, plans.plan.lanes)
    end)

    it("builds the machines of the made ingredient for its share of the rate", function()
      local plans = planner.plan_tree(poles(60))

      assert.are.equal(1, plans.plan.machines) -- 60 poles is 30 crafts, half an assembler
      assert.are.equal(1, plans.suppliers[1].plan.machines) -- 60 cables, half an assembler
      assert.are.equal(2, plans.suppliers[1].suppliers[1].plan.machines) -- 30 plates / 18.75 = 1.6
    end)

    it("sizes the made ingredient the same when the raw item comes after it in the recipe", function()
      local cable_first = {
        energy = 0.5, ingredients = {amount_of(2, "copper-cable"), amount_of(1, "wood")}, products = {amount_of(2, "pole")},
      }

      local plans = planner.plan_tree(poles(60, cable_first))

      assert.are.same({"copper-cable", "wood"}, plans.plan.lanes)
      assert.are.equal(2, plans.suppliers[1].suppliers[1].plan.machines) -- 30 plates / 18.75 = 1.6
    end)

    it("shows the stage eating the raw item as well", function()
      local plans = planner.plan_tree(poles(60))

      -- 2 copper furnaces make 37.5 plates, which is 75 cables and so 37.5 crafts of 1 wood and 2 cables
      assert.are.same({{name = "wood", per_minute = 37.5}, {name = "copper-cable", per_minute = 75}}, plans.plan.inputs)
    end)

    it("refuses a rate that the lane of the raw item cannot carry", function()
      local hungry = {
        energy = 0.5, ingredients = {amount_of(10, "wood"), amount_of(2, "copper-cable")}, products = {amount_of(2, "pole")},
      }

      local plans, reason, max_rate = planner.plan_tree(poles(100, hungry))

      assert.is_nil(plans)
      assert.are.equal("rate-too-high", reason)
      assert.near(90, max_rate, 1e-6) -- a lane carries 450 wood, 10 for each craft of 2 poles
    end)

    it("refuses a rate that the lane of the made ingredient cannot carry", function()
      local plans, reason, max_rate = planner.plan_tree(poles(1000))

      assert.is_nil(plans)
      assert.are.equal("rate-too-high", reason)
      assert.near(450, max_rate, 1e-6) -- a lane carries 450 cables, 2 for each craft of 2 poles
    end)
  end)

  describe("plan_tree, for a recipe that takes the product of a block made apart", function()
    -- An assembler (speed 0.5, 0.5 s) crafts 60 times a minute: gadgets, 1 plate and 2 plastic bars to 1, eat 60 plates and 120 plastic bars a minute
    -- and make 60. The plastic comes from a block that makes 100 a minute at the most, which is what the block says it makes, in a stage of its own.
    local iron_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
    local gadget_recipe = {energy = 0.5, ingredients = {amount_of(1, "iron-plate"), amount_of(2, "plastic-bar")}, products = {amount_of(1, "gadget")}}

    local function tree(max_output, plastic_per_gadget)
      local plastic = {stage = {product = "plastic-bar", recipe = {energy = 1, ingredients = {}, products = {amount_of(2, "plastic-bar")}}, machine_speed = 1, block = {max_output = max_output}}, suppliers = {}}
      local recipe = {energy = 0.5, ingredients = {amount_of(1, "iron-plate"), amount_of(plastic_per_gadget or 2, "plastic-bar")}, products = {amount_of(1, "gadget")}}
      return {
        rate_per_minute = 10, lane_items_per_minute = 450,
        root = {
          stage = {product = "gadget", recipe = recipe, machine_speed = 0.5},
          suppliers = {{stage = {product = "iron-plate", recipe = iron_recipe, machine_speed = 1, fuel = "coal"}, suppliers = {}}, plastic},
        },
      }
    end

    it("asks the block for what the rate needs of its product", function()
      local plans = planner.plan_tree(tree(100))

      -- 10 gadgets a minute take 20 plastic bars, a fifth of 100
      assert.near(0.2, plans.suppliers[2].plan.load, 1e-9)
    end)

    it("counts the block as one machine, which eats nothing from the belts", function()
      local plans = planner.plan_tree(tree(100))

      assert.are.same({1, {}}, {plans.suppliers[2].plan.machines, plans.suppliers[2].plan.inputs})
    end)

    it("limits the rate by what the block makes", function()
      assert.are.equal(50, planner.max_tree_rate(tree(100)))
    end)

    it("refuses a rate above that, naming the most", function()
      local request = tree(100)
      request.rate_per_minute = 51

      local plans, reason, max_rate = planner.plan_tree(request)

      assert.are.same({nil, "rate-too-high", 50}, {plans, reason, max_rate})
    end)

    it("limits the rate by the lane the product rides when the block makes more than a lane carries", function()
      -- the block could make 1,000 plastic bars a minute, and a lane carries 450 of them, which are 225 gadgets
      assert.are.equal(225, planner.max_tree_rate(tree(1000)))
    end)

    it("takes the product of the block on one lane of its belt, with the plates on the other", function()
      local plans = planner.plan_tree(tree(100))

      assert.are.same({"iron-plate", "plastic-bar"}, plans.plan.lanes)
    end)
  end)

  describe("plan_tree, for a recipe whose last step takes a fluid that a block makes (a limit from outside the planner)", function()
    -- A furnace makes 18.75 plates a minute and an assembler (speed 0.5, 0.5 s) makes 60 flasks of 2 plates. The fluid of the flasks comes from a block that makes
    -- only so much, which the request says as `most_per_minute`: the planner does not know the block.
    local iron_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
    local flask_recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "flask")}}

    local function tree(rate, most)
      return {
        rate_per_minute = rate, lane_items_per_minute = 450, most_per_minute = most,
        root = {
          stage = {product = "flask", recipe = flask_recipe, machine_speed = 0.5},
          suppliers = {{stage = {product = "iron-plate", recipe = iron_recipe, machine_speed = 1, fuel = "coal"}, suppliers = {}}},
        },
      }
    end

    it("limits the rate by it when it is below what the belts carry", function()
      assert.are.same({100, 225}, {planner.max_tree_rate(tree(10, 100)), planner.max_tree_rate(tree(10, nil))})
    end)

    it("changes nothing when it is above what the belts carry", function()
      assert.are.equal(225, planner.max_tree_rate(tree(10, 1000)))
    end)

    it("refuses a rate above it, naming it as the most", function()
      local plans, reason, max_rate = planner.plan_tree(tree(101, 100))

      assert.are.same({nil, "rate-too-high", 100}, {plans, reason, max_rate})
    end)

    it("makes no more than it allows when the whole machines could", function()
      local plans = planner.plan_tree(tree(21.6, 21.6))

      assert.near(21.6, plans.plan.output_per_minute, 1e-9)
      assert.are.equal(3, plans.suppliers[1].plan.machines)
    end)

    it("makes what the machines make when the limit is above it", function()
      local plans = planner.plan_tree(tree(21.6, 1000))

      assert.near(28.125, plans.plan.output_per_minute, 1e-9)
    end)
  end)
end)
