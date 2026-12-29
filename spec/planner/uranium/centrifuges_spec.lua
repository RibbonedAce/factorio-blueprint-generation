-- spec/planner/uranium/centrifuges_spec.lua
-- The machines that split one item into two by chance (uranium ore into uranium-235 and uranium-238): how many a rate of the rarer item
-- needs, the inserters they get, and the most a belt of ore feeds (scripts/planner/uranium/centrifuges.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local planner = require("scripts.planner")

describe("planner", function()
  -- Uranium processing as the game's average amounts give it: 10 ore in 12 seconds make 0.007 of uranium-235 and 0.993 of uranium-238.
  local function uranium(scale)
    scale = scale or 1
    return {
      energy = 12, ingredients = {{name = "uranium-ore", amount = 10}}, fluids = {},
      products = {{name = "uranium-235", amount = 0.007 * scale, type = "item"}, {name = "uranium-238", amount = 0.993 * scale, type = "item"}},
    }
  end

  -- A made-up recipe whose second item is more than the item it takes: 1 item makes 0.5 of one and 3.5 of the other, so the other, which one
  -- lane of the belt takes away, is what limits the machines, and a machine makes much of it.
  local function amplified()
    return {
      energy = 12, ingredients = {{name = "ore", amount = 1}}, fluids = {},
      products = {{name = "rare", amount = 0.5, type = "item"}, {name = "common", amount = 3.5, type = "item"}},
    }
  end

  -- A plain inserter moves 50.4 items a minute, a fast one 138 and a bulk one 288, and each can be set to an item, as the game's data says of
  -- every inserter.
  local function request(fields)
    local made = {
      recipe = uranium(), product = "uranium-235", machine_speed = 1, rate_per_minute = 0.035, lane_items_per_minute = 450,
      inserters = {plain = 50.4, fast = 138, bulk = 288}, filtering = {plain = 50.4, fast = 138, bulk = 288}, unload_items_per_minute = 50,
    }
    for key, value in pairs(fields or {}) do
      made[key] = value
    end
    return made
  end

  describe("the recipe of the machines that split an item", function()
    it("is one that takes one item and makes two others", function()
      assert.is_true(planner.is_centrifuge_recipe(uranium(), "uranium-235"))
    end)

    it("is also said for the other item the recipe makes", function()
      assert.is_true(planner.is_centrifuge_recipe(uranium(), "uranium-238"))
    end)

    it("is not said for an item that the recipe does not make", function()
      assert.is_false(planner.is_centrifuge_recipe(uranium(), "iron-plate"))
    end)

    it("is not a recipe that makes three items", function()
      local recipe = uranium()
      recipe.products[3] = {name = "stone", amount = 1, type = "item"}

      assert.is_false(planner.is_centrifuge_recipe(recipe))
    end)

    it("is not a recipe that makes a fluid", function()
      local recipe = uranium()
      recipe.products[2].type = "fluid"

      assert.is_false(planner.is_centrifuge_recipe(recipe))
    end)

    it("is not a recipe that takes two items or a fluid", function()
      local two_items, with_fluid = uranium(), uranium()
      two_items.ingredients[2] = {name = "stone", amount = 1}
      with_fluid.fluids[1] = {name = "water", amount = 10}

      assert.are.same({false, false}, {planner.is_centrifuge_recipe(two_items), planner.is_centrifuge_recipe(with_fluid)})
    end)
  end)

  describe("a column planned for the commoner item", function()
    -- uranium-238: 4.965 a minute from each machine at speed 1, which takes 50 ore
    local function common(fields)
      local made = request{product = "uranium-238", rate_per_minute = 10}
      for key, value in pairs(fields or {}) do
        made[key] = value
      end
      return made
    end

    it("sets to an item an inserter that moves the more of the two, here the product", function()
      -- a plain inserter that moves 4 a minute, less than the uranium-238 of a machine and more than its uranium-235
      local plan = planner.plan_centrifuges(common{filtering = {plain = 4, fast = 138}})

      assert.are.equal("fast", plan.filter_tier)
    end)

    it("makes no more than one lane of its belt carries of the product", function()
      local most = planner.max_centrifuge_rate(common{lane_items_per_minute = 30}) -- one belt of ore would feed one machine; a lane takes six

      assert.near(4.965, most, 1e-9)
    end)
  end)

  describe("the machines for a rate of the rarer item", function()
    it("is one machine for what one machine makes, 0.035 a minute at speed 1", function()
      assert.are.equal(1, planner.plan_centrifuges(request()).machines)
    end)

    it("is two machines for a rate a little above that", function()
      assert.are.equal(2, planner.plan_centrifuges(request({rate_per_minute = 0.036})).machines)
    end)

    it("makes what all the machines make of both items and takes what they take of the ore", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 0.036}))

      assert.near(0.07, plan.output_per_minute, 1e-9)
      assert.near(9.93, plan.other_per_minute, 1e-9)
      assert.near(100, plan.ore_per_minute, 1e-9)
    end)

    it("counts the amounts a productivity bonus gives, which the recipe it is given has", function()
      -- two modules of +10% each and -15% speed each: 0.7 of the speed and 1.2 of the amounts, 3.5 crafts a minute
      local plan = planner.plan_centrifuges(request({recipe = uranium(1.2), machine_speed = 0.7, rate_per_minute = 0.0294}))

      assert.are.equal(1, plan.machines)
      assert.near(0.0294, plan.output_per_minute, 1e-9)
      assert.near(4.1706, plan.other_per_minute, 1e-9)
      assert.near(35, plan.ore_per_minute, 1e-9)
    end)

    it("is as many as the other item needs when it is asked for too", function()
      local plan = planner.plan_centrifuges(request({other_rate_per_minute = 20}))

      assert.are.equal(5, plan.machines)
    end)
  end)

  describe("the inserters of the machines", function()
    it("takes the ore in with a plain inserter when one moves it, 50 a minute at speed 1", function()
      assert.are.equal("plain", planner.plan_centrifuges(request()).input_tier)
    end)

    it("takes it in with a fast inserter when a plain one cannot, 100 a minute at speed 2", function()
      assert.are.equal("fast", planner.plan_centrifuges(request({machine_speed = 2})).input_tier)
    end)

    it("takes it in with a bulk inserter when a fast one cannot, 200 a minute at speed 4", function()
      assert.are.equal("bulk", planner.plan_centrifuges(request({machine_speed = 4})).input_tier)
    end)

    it("holds the machine to what its input inserter moves when none moves the ore", function()
      -- 50 a minute of the ore at speed 1, 30 moved: 0.6 of the speed
      local plan = planner.plan_centrifuges(request({inserters = {plain = 30}, rate_per_minute = 0.021}))

      assert.are.equal(1, plan.machines)
      assert.near(0.021, plan.output_per_minute, 1e-9)
      assert.near(30, plan.ore_per_minute, 1e-9)
    end)

    it("sets the inserters that take the items out to an item with a plain inserter, which moves what they take", function()
      assert.are.equal("plain", planner.plan_centrifuges(request()).filter_tier)
    end)

    it("skips a tier that cannot be set to an item: with only the fast and the bulk inserter given, the fast one", function()
      assert.are.equal("fast", planner.plan_centrifuges(request({filtering = {fast = 138, bulk = 288}})).filter_tier)
    end)

    it("sets them with a bulk inserter when the machine makes more of the other item than a fast one moves", function()
      -- speed 10: 50 crafts a minute, 50 of the item it takes (a plain inserter moves it) and 175 of the other item, more than 138
      local plan = planner.plan_centrifuges(request({recipe = amplified(), product = "rare", machine_speed = 10, rate_per_minute = 25}))

      assert.are.same({"plain", "bulk"}, {plan.input_tier, plan.filter_tier})
    end)

    it("stops when no inserter can be set to an item", function()
      assert.has_error(function() planner.plan_centrifuges(request({filtering = {}})) end, "planner: there is no inserter to move the items of a side")
    end)

    it("takes the excess of the other item to chests with as many inserters as it takes, 2 for 9.93 a minute at 5 each", function()
      local plan = planner.plan_centrifuges(request({rate_per_minute = 0.036, unload_items_per_minute = 5}))

      assert.are.equal(2, plan.unloaders)
    end)

    it("takes it with one inserter that moves it all", function()
      assert.are.equal(1, planner.plan_centrifuges(request({rate_per_minute = 0.036})).unloaders)
    end)
  end)

  describe("the most a belt of ore feeds", function()
    it("is 18 machines at speed 1, whose 50 ore a minute each fill both lanes of 450, 0.63 a minute", function()
      assert.near(0.63, planner.max_centrifuge_rate(request()), 1e-9)
    end)

    it("is 25 machines with two productivity modules 3, 35 ore a minute each, 0.735 a minute", function()
      local most = planner.max_centrifuge_rate(request({recipe = uranium(1.2), machine_speed = 0.7}))

      assert.near(0.735, most, 1e-9)
    end)

    it("is held to what one lane takes of the excess when that is less, 25 machines of 17.5 a minute for a lane of 450", function()
      -- 5 crafts a minute make 5 ore's worth (both lanes feed 180 machines) and 2.5 of the rare item and 17.5 of the other each
      assert.near(25 * 2.5, planner.max_centrifuge_rate(request({recipe = amplified(), product = "rare"})), 1e-9)
    end)

    it("refuses a rate above it, and says the most", function()
      local plan, reason, most = planner.plan_centrifuges(request({rate_per_minute = 0.64}))

      assert.are.same({nil, "rate-too-high"}, {plan, reason})
      assert.near(0.63, most, 1e-9)
    end)

    it("is not made for a recipe that is not a split of one item", function()
      local recipe = uranium()
      recipe.products[3] = {name = "stone", amount = 1, type = "item"}

      local plan, reason = planner.plan_centrifuges(request({recipe = recipe}))

      assert.are.same({nil, "unsupported-recipe"}, {plan, reason})
    end)
  end)
end)
