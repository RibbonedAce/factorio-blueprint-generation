-- spec/planner/plain_stages_spec.lua
-- A design built wide for a rate that a plain one cannot make leaves plain the stages whose product one lane of their belt carries (see
-- scripts/planner/plain_stages.lua).

local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("a design built wide", function()
  local plate_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
  local steel_recipe = {energy = 16, ingredients = {amount_of(5, "iron-plate")}, products = {amount_of(1, "steel-plate")}}
  local pipe_recipe = {energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}}
  local furnace_inserters = {items_per_minute = 50.4, max_input = 1, max_output = 1, machine_size = 2}
  local assembler_inserters = {items_per_minute = 50.4, max_input = 2, max_output = 2, machine_size = 3}

  local function furnace()
    return {product = "iron-plate", recipe = plate_recipe, machine_speed = 1, fuel = "coal", inserters = furnace_inserters, wide = true}
  end

  describe("for steel, whose furnaces eat five plates for each they make", function()
    -- One lane of plates feeds 26 steel furnaces, 90 steel a minute; both lanes feed 52, which the wide design makes up to 180 with.
    local steel = {product = "steel-plate", recipe = steel_recipe, machine_speed = 1, fuel = "coal", inserters = furnace_inserters, wide = true}

    it("keeps the steel furnaces wide where one lane of plates would not feed what the rate asks, though one lane carries the steel", function()
      local plans = planner.plan_chain{rate_per_minute = 100, lane_items_per_minute = 450, stages = {furnace(), steel}}

      assert.are.same({true, true}, {plans[1].wide, plans[2].wide})
    end)

    it("makes the rate asked, with the machines that make it", function()
      local plans = planner.plan_chain{rate_per_minute = 100, lane_items_per_minute = 450, stages = {furnace(), steel}}

      assert.is_true(plans[2].output_per_minute >= 100)
    end)

    it("builds the steel furnaces plain at a rate that one lane of plates feeds", function()
      local plans = planner.plan_chain{rate_per_minute = 90, lane_items_per_minute = 450, stages = {furnace(), steel}}

      assert.are.same({false, false}, {plans[1].wide, plans[2].wide})
    end)
  end)

  describe("for a tree whose one made item takes more than a lane of plates and another takes few", function()
    -- A widget takes 100 gears and a pipe. Three widgets a minute are 600 plates for the gears, more than a plain column makes.
    local function widget_tree()
      local gear_recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
      local widget_recipe = {energy = 1, ingredients = {amount_of(100, "iron-gear-wheel"), amount_of(1, "pipe")}, products = {amount_of(1, "widget")}}
      local gears = {product = "iron-gear-wheel", recipe = gear_recipe, machine_speed = 0.5, inserters = assembler_inserters}
      local pipes = {product = "pipe", recipe = pipe_recipe, machine_speed = 0.5, inserters = assembler_inserters}
      local widget = {product = "widget", recipe = widget_recipe, machine_speed = 1, inserters = assembler_inserters}
      return {
        rate_per_minute = 3, lane_items_per_minute = 450,
        root = {stage = widget, suppliers = {
          {stage = gears, suppliers = {{stage = furnace(), suppliers = {}}}},
          {stage = pipes, suppliers = {{stage = furnace(), suppliers = {}}}},
        }},
      }
    end

    it("builds wide only the furnaces whose plates fill more than a lane", function()
      local plans = planner.plan_tree(widget_tree())

      assert.are.same({true, false}, {plans.suppliers[1].suppliers[1].plan.wide, plans.suppliers[2].suppliers[1].plan.wide})
    end)
  end)
end)
