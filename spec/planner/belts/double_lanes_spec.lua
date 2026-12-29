-- spec/planner/belts/double_lanes_spec.lua
-- A stage that eats two made items takes the heavier of them on both lanes of its first input belt and the other alone on a second belt, and the
-- stage that makes the heavier puts it on both lanes of its output belt (scripts/planner/belts/double_lanes.lua, with scripts/planner/stage_tree.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the plan is nil

local double_lanes = require("scripts.planner.belts.double_lanes")
local planner = require("scripts.planner")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

describe("planner", function()
  -- Circuits from plates and cables, as in spec/planner/stage_tree_spec.lua. An assembler (speed 0.5, 0.5 s) crafts 60 times a minute: a circuit
  -- assembler eats 60 plates and 180 cables a minute at full speed and makes 60 circuits, a cable assembler eats 60 copper plates and makes 120
  -- cables. A plain inserter moves 50.4 items a minute; a machine of 3 x 3 has 2 slots for the inserters of one input belt and 3 for those of woven belts.
  local iron_recipe = {energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}}
  local copper_recipe = {energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}}
  local cable_recipe = {energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}}
  local circuit_recipe = {
    energy = 0.5, ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")}, products = {amount_of(1, "electronic-circuit")},
  }
  local WOVEN = {items_per_minute = 50.4, max_input = 2, max_woven_input = 3, most_belts = 2, max_output = 2, machine_size = 3}
  local UNWOVEN = {items_per_minute = 50.4, max_input = 2, max_output = 2, machine_size = 3} -- no splitter or underground belt: nothing is woven

  local function tree_of(product, recipe, machine_speed, suppliers, limits, fuel)
    return {stage = {product = product, recipe = recipe, machine_speed = machine_speed, inserters = limits, fuel = fuel}, suppliers = suppliers}
  end

  local function iron_plates() return tree_of("iron-plate", iron_recipe, 1, {}, nil, "coal") end
  local function copper_cables(limits)
    return tree_of("copper-cable", cable_recipe, 0.5, {tree_of("copper-plate", copper_recipe, 1, {}, nil, "coal")}, limits)
  end

  local function circuit_tree(limits, fuel)
    return tree_of("electronic-circuit", circuit_recipe, 0.5, {iron_plates(), copper_cables(limits)}, limits, fuel)
  end

  local function circuits(rate, limits)
    return {rate_per_minute = rate, lane_items_per_minute = 450, root = circuit_tree(limits)}
  end

  describe("max_tree_rate, for circuits whose cables one lane cannot carry", function()
    it("is what one lane of cables feeds when the belts cannot be woven", function()
      -- Two inserters on the one belt move 100.8 of the 240 plates and cables a minute: the machine runs at 0.42, 75.6 cables and 25.2 circuits.
      -- One lane carries 450 cables, 5.95 machines: 150 circuits.
      assert.near(150, planner.max_tree_rate(circuits(1, UNWOVEN)), 1e-6)
    end)

    it("is twice that when the belts can be woven, which takes the cables on both lanes", function()
      -- Two inserters on the cables (100.8 of 180) and one on the plates (50.4 of 60): the machine runs at 0.56, 100.8 cables and 33.6 circuits. Two lanes
      -- carry 900 cables, 8.93 machines: 300 circuits.
      assert.near(300, planner.max_tree_rate(circuits(1, WOVEN)), 1e-6)
    end)
  end)

  describe("plan_tree, for circuits above what one lane of cables feeds", function()
    it("takes the cables on both lanes of belt a, with the plates alone on belt b, three inserters on each machine", function()
      local plans = planner.plan_tree(circuits(200, WOVEN))

      assert.are.same({"copper-cable", "copper-cable", "iron-plate"}, plans.plan.lanes)
      assert.are.same({a = {"copper-cable"}, b = {"iron-plate"}}, plans.plan.belts)
      assert.are.same({3, {a = 2, b = 1}}, {plans.plan.input_inserters, plans.plan.belt_inserters})
    end)

    it("has the cable assemblers put the cables on both lanes: one output inserter on each, so that they go in twos", function()
      local plans = planner.plan_tree(circuits(200, WOVEN))

      assert.are.same({true, 1}, {plans.suppliers[2].plan.paired, plans.suppliers[2].plan.output_inserters})
      assert.is_false(plans.suppliers[1].plan.paired)
    end)

    it("builds the machines that the lanes carry", function()
      -- A circuit assembler makes 33.6 a minute: 200 / 33.6 = 5.95. A cable assembler makes what its one output inserter moves, 50.4 cables a minute, so the
      -- 600 cables a minute take 600 / 50.4 = 11.9.
      local plans = planner.plan_tree(circuits(200, WOVEN))

      assert.are.same({6, 12}, {plans.plan.machines, plans.suppliers[2].plan.machines})
    end)

    it("refuses a rate above what both lanes feed, naming it", function()
      local plan, reason, most = planner.plan_tree(circuits(301, WOVEN))

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(300, most, 1e-6)
    end)

    it("refuses a rate above what one lane feeds when the belts cannot be woven, naming that", function()
      local plan, reason, most = planner.plan_tree(circuits(151, UNWOVEN))

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(150, most, 1e-6)
    end)
  end)

  describe("plan_tree, for circuits that one lane of cables feeds", function()
    it("keeps a lane for each ingredient on one belt, and the cable assemblers' own output side", function()
      local plans = planner.plan_tree(circuits(100, WOVEN))

      assert.are.same({"iron-plate", "copper-cable"}, plans.plan.lanes)
      assert.are.same({false, false}, {plans.plan.paired, plans.suppliers[2].plan.paired})
    end)

    it("makes the same plan as when the belts cannot be woven, with the inserters that belt a has", function()
      local woven, unwoven = planner.plan_tree(circuits(100, WOVEN)), planner.plan_tree(circuits(100, UNWOVEN))

      assert.are.same({unwoven.plan.machines, unwoven.plan.belts}, {woven.plan.machines, woven.plan.belts})
    end)
  end)

  describe("plan_tree, for a stage of three made ingredients above a stage of two", function()
    -- A module takes 2 circuits, 2 iron plates and 4 cables, and its circuits take cables too. Plain, the circuits' one lane of cables makes 150
    -- circuits, 75 modules; with that doubled the lane of the module's own cables is first, 112.5 modules; with the module's cables doubled too, its
    -- circuits are, which two lanes of cables make 300 of: 150 modules.
    local module_recipe = {
      energy = 0.5, ingredients = {amount_of(2, "electronic-circuit"), amount_of(2, "iron-plate"), amount_of(4, "copper-cable")},
      products = {amount_of(1, "module")},
    }

    local function modules_at(rate)
      local root = tree_of("module", module_recipe, 0.5, {circuit_tree(WOVEN), iron_plates(), copper_cables(WOVEN)}, WOVEN)
      return {rate_per_minute = rate, lane_items_per_minute = 450, root = root}
    end

    it("doubles only the circuits' cables for a rate that this makes", function()
      local plans = planner.plan_tree(modules_at(100))

      assert.are.same({3, {"copper-cable", "copper-cable", "iron-plate"}}, {#plans.plan.lanes, plans.suppliers[1].plan.lanes})
    end)

    it("doubles the module's cables as well for a rate above that", function()
      local plans = planner.plan_tree(modules_at(140))

      assert.are.same({"copper-cable", "copper-cable", "electronic-circuit", "iron-plate"}, plans.plan.lanes)
    end)

    it("makes what both doubled give at the most", function()
      assert.near(150, planner.max_tree_rate(modules_at(1)), 1e-6)
    end)
  end)

  describe("setup", function()
    it("gives the heavier ingredient on both lanes of belt a and the other alone on belt b", function()
      local doubled = double_lanes.setup(circuit_tree(WOVEN))

      assert.are.same({"copper-cable", {"copper-cable", "copper-cable", "iron-plate"}, {a = {"copper-cable"}, b = {"iron-plate"}}},
        {doubled.item, doubled.lanes, doubled.belts})
    end)

    it("gives what one machine does with the inserters of that: two on the cables and one on the plates", function()
      local doubled = double_lanes.setup(circuit_tree(WOVEN))

      assert.are.same({3, {a = 2, b = 1}}, {doubled.per_machine.input_inserters, doubled.per_machine.belt_inserters})
      assert.near(33.6, doubled.per_machine.output, 1e-6)
    end)

    it("gives nothing when the belts cannot be woven", function()
      assert.is_nil(double_lanes.setup(circuit_tree(UNWOVEN)))
    end)

    it("gives nothing for a stage that burns fuel", function()
      assert.is_nil(double_lanes.setup(circuit_tree(WOVEN, "coal")))
    end)

    describe("of a stage with three made ingredients", function()
      -- A frame of 1 gear, 5 cables and 2 plates: the cables are the heaviest.
      local frame_recipe = {
        energy = 0.5, ingredients = {amount_of(1, "iron-gear-wheel"), amount_of(5, "copper-cable"), amount_of(2, "iron-plate")},
        products = {amount_of(1, "frame")},
      }
      local function gears()
        local recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}
        return tree_of("iron-gear-wheel", recipe, 0.5, {iron_plates()}, WOVEN)
      end

      it("gives the heaviest on both lanes of belt a and the two others, in the recipe's order, on a lane each of belt b", function()
        local tree = tree_of("frame", frame_recipe, 0.5, {gears(), copper_cables(WOVEN), iron_plates()}, WOVEN)

        local doubled = double_lanes.setup(tree)

        assert.are.same({"copper-cable", {"copper-cable", "copper-cable", "iron-gear-wheel", "iron-plate"}, {a = {"copper-cable"}, b = {"iron-gear-wheel", "iron-plate"}}},
          {doubled.item, doubled.lanes, doubled.belts})
      end)

      it("gives nothing when the design lets a stage that doubles eat two items at most", function()
        local tree = tree_of("frame", frame_recipe, 0.5, {gears(), copper_cables(WOVEN), iron_plates()}, WOVEN)

        assert.is_nil(double_lanes.setup(tree, nil, 2))
      end)

      it("gives nothing when no stage of the tree makes one of them, which would be a raw item on belt b", function()
        assert.is_nil(double_lanes.setup(tree_of("frame", frame_recipe, 0.5, {gears(), copper_cables(WOVEN)}, WOVEN)))
      end)

      it("gives nothing when two of them weigh the most", function()
        local recipe = {
          energy = 0.5, ingredients = {amount_of(1, "iron-gear-wheel"), amount_of(2, "copper-cable"), amount_of(2, "iron-plate")},
          products = {amount_of(1, "frame")},
        }

        assert.is_nil(double_lanes.setup(tree_of("frame", recipe, 0.5, {gears(), copper_cables(WOVEN), iron_plates()}, WOVEN)))
      end)
    end)

    it("gives nothing for a stage with one made ingredient", function()
      local tree = tree_of("copper-cable", cable_recipe, 0.5, {tree_of("copper-plate", copper_recipe, 1, {}, nil, "coal")}, WOVEN)

      assert.is_nil(double_lanes.setup(tree))
    end)

    it("gives nothing when the heavier ingredient is made by a block apart, whose machines have no output side to wind", function()
      local block = {stage = {product = "copper-cable", recipe = cable_recipe, machine_speed = 0.5, block = {max_output = 100}}, suppliers = {}}

      assert.is_nil(double_lanes.setup(tree_of("electronic-circuit", circuit_recipe, 0.5, {iron_plates(), block}, WOVEN)))
    end)

    it("gives nothing when the ingredients weigh the same", function()
      local recipe = {energy = 0.5, ingredients = {amount_of(1, "iron-plate"), amount_of(1, "iron-gear-wheel")}, products = {amount_of(1, "gadget")}}
      local gears = tree_of("iron-gear-wheel", {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}, 0.5, {iron_plates()}, WOVEN)

      assert.is_nil(double_lanes.setup(tree_of("gadget", recipe, 0.5, {iron_plates(), gears}, WOVEN)))
    end)

    it("gives nothing when the stage makes more of its product than it eats of its heavier ingredient, whose own lane limits it first", function()
      -- 120 plates and 60 gears a minute for 300 gadgets (5 a craft): the lane of the gadgets, not that of the plates, is the first to fill.
      local recipe = {energy = 0.5, ingredients = {amount_of(2, "iron-plate"), amount_of(1, "iron-gear-wheel")}, products = {amount_of(5, "gadget")}}
      local gears = tree_of("iron-gear-wheel", {energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}}, 0.5, {iron_plates()}, WOVEN)

      assert.is_nil(double_lanes.setup(tree_of("gadget", recipe, 0.5, {iron_plates(), gears}, WOVEN)))
    end)
  end)

  describe("the heavier ingredient on two belts, with the others on a third", function()
    -- Machines with room for three woven belts, whose output the layout can put on two belts: a, b and c with one inserter each. A circuit assembler
    -- then runs at 0.56, as with the two on belt a before: one plain inserter moves 50.4 of the 90 cables each belt brings. Four lanes of cables carry 1,800
    -- a minute, 17.9 machines' worth, which is 600 circuits; the one lane of plates, 450 a minute, 13.4 machines' worth: 450 circuits.
    local THREE_BELTS = {items_per_minute = 50.4, max_input = 2, max_woven_input = 3, most_belts = 3, max_output = 2, machine_size = 3, split_output = true}

    -- The cables of 450 circuits take 675 copper plates, more than a lane carries: the copper furnaces are built wide, which puts the plates on both lanes.
    local FURNACE = {items_per_minute = 50.4, max_input = 2, max_output = 2, machine_size = 2}
    local function wide_copper_plates()
      return {stage = {product = "copper-plate", recipe = copper_recipe, machine_speed = 1, inserters = FURNACE, fuel = "coal", wide = true}, suppliers = {}}
    end

    local function circuits_from_wide_furnaces(rate, limits)
      local cables = tree_of("copper-cable", cable_recipe, 0.5, {wide_copper_plates()}, limits)
      return {rate_per_minute = rate, lane_items_per_minute = 450, root = tree_of("electronic-circuit", circuit_recipe, 0.5, {iron_plates(), cables}, limits)}
    end

    it("makes 450 circuits a minute at the most, where the cables on both lanes of belt a made 300", function()
      assert.are.same({300, 450}, {planner.max_tree_rate(circuits_from_wide_furnaces(1, WOVEN)), planner.max_tree_rate(circuits_from_wide_furnaces(1, THREE_BELTS))})
    end)

    it("plans the same blueprint as before for a rate that the cables on both lanes of belt a make", function()
      local before = planner.plan_tree(circuits_from_wide_furnaces(300, WOVEN))
      local after = planner.plan_tree(circuits_from_wide_furnaces(300, THREE_BELTS))

      assert.are.same({before.plan.lanes, before.plan.belts}, {after.plan.lanes, after.plan.belts})
      assert.are.same({before.suppliers[2].plan.split, before.suppliers[2].plan.machines}, {after.suppliers[2].plan.split, after.suppliers[2].plan.machines})
    end)

    it("takes the cables on belts a and b and the plates alone on belt c, one inserter on each belt, for a rate above that", function()
      local plans = planner.plan_tree(circuits_from_wide_furnaces(400, THREE_BELTS))

      assert.are.same({"copper-cable", "copper-cable", "copper-cable", "copper-cable", "iron-plate"}, plans.plan.lanes)
      assert.are.same({a = {"copper-cable"}, b = {"copper-cable"}, c = {"iron-plate"}}, plans.plan.belts)
      assert.are.same({3, {a = 1, b = 1, c = 1}}, {plans.plan.input_inserters, plans.plan.belt_inserters})
    end)

    it("has the cable assemblers put the cables on two belts, both lanes of each, with one output inserter on each machine", function()
      local plans = planner.plan_tree(circuits_from_wide_furnaces(400, THREE_BELTS))

      assert.are.same({true, true, 1}, {plans.suppliers[2].plan.paired, plans.suppliers[2].plan.split, plans.suppliers[2].plan.output_inserters})
      assert.is_nil(plans.suppliers[1].plan.split)
    end)

    it("builds the machines that the lanes carry", function()
      -- 400 circuits take 400 / 33.6 = 11.9 circuit assemblers, and 1,200 cables take 1,200 / 50.4 = 23.8 cable assemblers, whose two belts take
      -- them in pairs, from each belt as much as the other.
      local plans = planner.plan_tree(circuits_from_wide_furnaces(400, THREE_BELTS))

      assert.are.same({12, 24}, {plans.plan.machines, plans.suppliers[2].plan.machines})
    end)

    it("refuses a rate above what four lanes of cables and a lane of plates feed, naming it", function()
      local plan, reason, most = planner.plan_tree(circuits_from_wide_furnaces(451, THREE_BELTS))

      assert.is_nil(plan)
      assert.are.equal("rate-too-high", reason)
      assert.near(450, most, 1e-6)
    end)

    describe("with the plates on both lanes of belt c, their furnaces burning no fuel", function()
      -- Electric furnaces can put their plates on both lanes, so belt c brings 900 a minute, and the four lanes of cables, 600 circuits, are first.
      -- The assemblers have fast inserters as well: the circuit column then winds its output belt, so one lane of circuits does not hold it at 450.
      local ELECTRIC = {items_per_minute = 50.4, max_input = 2, max_output = 2, machine_size = 3}
      local FAST = {items_per_minute = 50.4, fast_items_per_minute = 144, max_input = 2, max_woven_input = 3, most_belts = 3, max_output = 2, machine_size = 3, split_output = true}

      local function electric_iron_plates()
        return tree_of("iron-plate", iron_recipe, 2, {}, ELECTRIC)
      end

      local function circuits_from_electric_furnaces(rate)
        local cables = tree_of("copper-cable", cable_recipe, 0.5, {wide_copper_plates()}, FAST)
        local root = tree_of("electronic-circuit", circuit_recipe, 0.5, {electric_iron_plates(), cables}, FAST)
        return {rate_per_minute = rate, lane_items_per_minute = 450, root = root}
      end

      it("makes 600 circuits a minute at the most, where one lane of plates made 450", function()
        assert.are.equal(600, planner.max_tree_rate(circuits_from_electric_furnaces(1)))
      end)

      it("lists the plates on both lanes and has their furnaces put them so, for a rate above 450", function()
        local plans = planner.plan_tree(circuits_from_electric_furnaces(500))

        assert.are.same({"copper-cable", "copper-cable", "copper-cable", "copper-cable", "iron-plate", "iron-plate"}, plans.plan.lanes)
        assert.is_true(plans.suppliers[1].plan.paired)
        assert.is_nil(plans.suppliers[1].plan.split)
      end)

      it("leaves the plates on one lane for a rate that this makes", function()
        local plans = planner.plan_tree(circuits_from_electric_furnaces(450))

        assert.are.same({"copper-cable", "copper-cable", "copper-cable", "copper-cable", "iron-plate"}, plans.plan.lanes)
        assert.is_false(plans.suppliers[1].plan.paired)
      end)

      it("gives the plates on both lanes of belt b, when the cables come on belt a alone", function()
        local tree = tree_of("electronic-circuit", circuit_recipe, 0.5, {electric_iron_plates(), copper_cables(WOVEN)}, WOVEN)

        local doubled = double_lanes.setup(tree, nil, nil, false, true)

        assert.are.same({"iron-plate", {"copper-cable", "copper-cable", "iron-plate", "iron-plate"}}, {doubled.other, doubled.lanes})
      end)

      it("leaves the plates on one lane when their furnaces burn coal and cannot be built wide", function()
        local doubled = double_lanes.setup(circuit_tree(WOVEN), nil, nil, false, true)

        assert.are.same({nil, {"copper-cable", "copper-cable", "iron-plate"}}, {doubled.other, doubled.lanes})
      end)

      local function wide_iron_plates(limits)
        return {stage = {product = "iron-plate", recipe = iron_recipe, machine_speed = 1, inserters = limits, fuel = "coal", wide = true}, suppliers = {}}
      end

      local function circuits_from_wide_iron(rate, iron_limits)
        local cables = tree_of("copper-cable", cable_recipe, 0.5, {wide_copper_plates()}, FAST)
        local root = tree_of("electronic-circuit", circuit_recipe, 0.5, {wide_iron_plates(iron_limits), cables}, FAST)
        return {rate_per_minute = rate, lane_items_per_minute = 450, root = root}
      end

      it("has furnaces that burn coal built wide to put the plates on both lanes, for a rate above 450", function()
        local plans = planner.plan_tree(circuits_from_wide_iron(500, FURNACE))

        assert.are.same({"copper-cable", "copper-cable", "copper-cable", "copper-cable", "iron-plate", "iron-plate"}, plans.plan.lanes)
        assert.is_true(plans.suppliers[1].plan.wide)
      end)

      it("keeps those furnaces narrow for a rate that one lane of plates makes", function()
        local plans = planner.plan_tree(circuits_from_wide_iron(450, FURNACE))

        assert.is_false(plans.suppliers[1].plan.wide)
      end)

      it("leaves the plates on one lane when the furnaces take more inserters than a wide furnace has", function()
        -- Five ore to a plate and a plain inserter that moves 10 a minute: the furnace takes two on its input side, so no second belt of ore fits it.
        local slow = {items_per_minute = 10, max_input = 2, max_output = 2, machine_size = 2}
        local function hungry(wide)
          local request = circuits_from_wide_iron(1, slow)
          local stage = request.root.suppliers[1].stage
          stage.recipe, stage.wide = {energy = 3.2, ingredients = {amount_of(5, "iron-ore")}, products = {amount_of(1, "iron-plate")}}, wide
          return request
        end

        assert.are.equal(planner.max_tree_rate(hungry(nil)), planner.max_tree_rate(hungry(true)))
      end)
    end)

    describe("setup", function()
      it("gives the cables on belts a and b and the plates on belt c, when asked for two belts", function()
        local doubled = double_lanes.setup(circuit_tree(THREE_BELTS), nil, nil, true)

        assert.are.same({"copper-cable", true, {a = {"copper-cable"}, b = {"copper-cable"}, c = {"iron-plate"}}},
          {doubled.item, doubled.two_belts, doubled.belts})
        assert.are.same({3, {a = 1, b = 1, c = 1}}, {doubled.per_machine.input_inserters, doubled.per_machine.belt_inserters})
      end)

      it("gives the cables on both lanes of belt a alone when it is not asked for two belts", function()
        local doubled = double_lanes.setup(circuit_tree(THREE_BELTS))

        assert.are.same({nil, {a = {"copper-cable"}, b = {"iron-plate"}}}, {doubled.two_belts, doubled.belts})
      end)

      it("gives the cables on both lanes of belt a alone when the machines have room for two woven belts only", function()
        local doubled = double_lanes.setup(circuit_tree(WOVEN), nil, nil, true)

        assert.are.same({nil, {a = {"copper-cable"}, b = {"iron-plate"}}}, {doubled.two_belts, doubled.belts})
      end)

      it("gives the cables on both lanes of belt a alone when the layout cannot put the output of the cable assemblers on two belts", function()
        local no_split = {items_per_minute = 50.4, max_input = 2, max_woven_input = 3, most_belts = 3, max_output = 2, machine_size = 3}
        local tree = tree_of("electronic-circuit", circuit_recipe, 0.5, {iron_plates(), copper_cables(no_split)}, THREE_BELTS)

        local doubled = double_lanes.setup(tree, nil, nil, true)

        assert.are.same({nil, {a = {"copper-cable"}, b = {"iron-plate"}}}, {doubled.two_belts, doubled.belts})
      end)
    end)
  end)

  describe("can_pair", function()
    it("is true for a stage of machines with inserters that go in twos", function()
      assert.is_true(double_lanes.can_pair(copper_cables(WOVEN)))
    end)

    it("is false for a stage that burns fuel, which keeps its belt for its own poles", function()
      assert.is_false(double_lanes.can_pair(iron_plates()))
    end)

    it("is false for a stage with no limits of inserters, which has no output side to wind", function()
      assert.is_false(double_lanes.can_pair(copper_cables(nil)))
    end)

    it("is false for a block made apart", function()
      assert.is_false(double_lanes.can_pair({stage = {product = "plastic-bar", block = {max_output = 10}}, suppliers = {}}))
    end)
  end)

  describe("can_widen", function()
    local FURNACE = {items_per_minute = 50.4, max_input = 2, max_output = 2, machine_size = 2}

    local function wide(suppliers, product, recipe)
      local stage = {product = product or "iron-plate", recipe = recipe or iron_recipe, machine_speed = 1, inserters = FURNACE, fuel = "coal", wide = true}
      return {stage = stage, suppliers = suppliers or {}}
    end

    it("is true for furnaces that burn coal and are built wide", function()
      assert.is_true(double_lanes.can_widen(wide()))
    end)

    it("is true for furnaces fed by furnaces that are built wide", function()
      assert.is_true(double_lanes.can_widen(wide({wide()}, "steel-plate")))
    end)

    it("is false for furnaces fed by a stage that is not built so", function()
      assert.is_false(double_lanes.can_widen(wide({iron_plates()}, "steel-plate")))
    end)

    it("is false for furnaces that are not to be built wide", function()
      assert.is_false(double_lanes.can_widen(iron_plates()))
    end)

    it("is false for machines that burn no fuel, which go in twos instead", function()
      assert.is_false(double_lanes.can_widen(copper_cables(WOVEN)))
    end)
  end)

  describe("paired_request", function()
    it("is the stage with one output inserter, and leaves the stage as it was", function()
      local stage = copper_cables(WOVEN).stage

      local paired = double_lanes.paired_request(stage)

      assert.are.same({1, 2}, {paired.inserters.max_output, stage.inserters.max_output})
      assert.are.same({stage.recipe, stage.machine_speed}, {paired.recipe, paired.machine_speed})
    end)
  end)
end)
