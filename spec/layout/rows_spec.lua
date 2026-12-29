-- spec/layout/rows_spec.lua
-- Recipes with several made ingredients, built as a row of columns (scripts/layout/rows.lua): every tree is checked by the generic
-- validator and the belt tracer.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local rows = require("scripts.layout.rows")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.rows_helpers")

local NAMES = builders.NAMES
local north, east, south = defines.direction.north, defines.direction.east, defines.direction.south
local west = defines.direction.west
-- The rows of the belts in one tile column, in order.
local belt_rows = builders.belt_rows
local UNDERGROUND_REACH = helpers.UNDERGROUND_REACH
local build_pure = helpers.build_pure
local furnaces = helpers.furnaces
local wood_supplier = helpers.wood_supplier
local assemblers = helpers.assemblers
local woven_assembler = helpers.woven_assembler
local fluid_assembler = helpers.fluid_assembler
local gadget_assembler = helpers.gadget_assembler
local on_belt = helpers.on_belt
local tile_of = helpers.tile_of
local named_entity_at = helpers.named_entity_at

-- Where the belt of a raw item that no furnace smelts (wood) starts: the west end of its row. (The belts of
-- raw items that furnaces smelt are found by the tracer itself, from the furnaces.)
local function supply_of(entities, raw_stages, item)
  for index, stage in ipairs(raw_stages) do
    if stage.raw_item == item then
      local row, west = index - 1, math.huge
      for _, entity in ipairs(entities) do
        local tile = tile_of(entity, 1)
        if entity.name == NAMES.belt and tile.y == row then
          west = math.min(west, tile.x)
        end
      end
      return {x = west, y = row, item = item}
    end
  end
end

describe("rows", function()
  describe("the whole blueprint, checked by the generic validator and the belt tracer", function()
    local machines = {
      ["iron-furnace"] = {size = 2, eats = {"iron-ore"}, makes = "iron-plate"},
      ["copper-furnace"] = {size = 2, eats = {"copper-ore"}, makes = "copper-plate"},
      ["cable-assembler"] = {size = 3, eats = {"copper-plate"}, makes = "copper-cable"},
      ["circuit-assembler"] = {size = 3, eats = {"iron-plate", "copper-cable"}, makes = "electronic-circuit"},
      ["gear-assembler"] = {size = 3, eats = {"iron-plate"}, makes = "iron-gear-wheel"},
      ["belt-assembler"] = {size = 3, eats = {"iron-plate", "iron-gear-wheel"}, makes = "transport-belt"},
      ["underground-assembler"] = {size = 3, eats = {"iron-plate", "transport-belt"}, makes = "underground-belt"},
      ["other-belt-assembler"] = {size = 3, eats = {"iron-plate", "iron-gear-wheel"}, makes = "other-belt"},
      ["double-assembler"] = {size = 3, eats = {"transport-belt", "other-belt"}, makes = "double-belt"},
      ["pole-assembler"] = {size = 3, eats = {"wood", "copper-cable"}, makes = "small-electric-pole"},
      ["brick-furnace"] = {size = 2, eats = {"stone"}, makes = "stone-brick"},
      ["steel-furnace"] = {size = 2, eats = {"iron-plate", "coal"}, makes = "steel-plate"},
      ["chest-assembler"] = {size = 3, eats = {"steel-plate"}, makes = "steel-chest"},
      ["armor-assembler"] = {size = 3, eats = {"copper-plate", "steel-plate"}, makes = "heavy-armor"},
      ["gadget-assembler"] = {size = 3, eats = {"iron-plate", "copper-cable", "stone-brick"}, makes = "gadget"},
      ["outer-assembler"] = {size = 3, eats = {"iron-plate", "gadget", "stone-brick"}, makes = "outer-gadget"},
      ["stick-assembler"] = {size = 3, eats = {"iron-plate"}, makes = "iron-stick"},
      ["concrete-assembler"] = {size = 3, eats = {"iron-stick", "stone-brick"}, makes = "concrete", fluid_input = true},
      ["fluid-gadget-assembler"] = {size = 3, eats = {"iron-plate", "copper-cable", "stone-brick"}, makes = "fluid-gadget", fluid_input = true},
      ["ore-concrete-assembler"] = {size = 3, eats = {"wood", "stone-brick"}, makes = "concrete", fluid_input = true}, -- a raw item (wood here) next to the bricks
      ["refined-assembler"] = {size = 3, eats = {"concrete", "iron-plate"}, makes = "refined", fluid_input = true}, -- takes the concrete of a column that takes a fluid
      ["refined-gadget"] = {size = 3, eats = {"concrete", "iron-plate", "stone-brick"}, makes = "refined-gadget", fluid_input = true},
      ["box-assembler"] = {size = 3, eats = {"electronic-circuit"}, makes = "box"}, -- the steps with one ingredient on top of a step with several inputs
      ["second-box-assembler"] = {size = 3, eats = {"box"}, makes = "second-box"},
      ["hazard-assembler"] = {size = 3, eats = {"concrete"}, makes = "hazard"},
      ["refined-hazard-assembler"] = {size = 3, eats = {"refined-gadget"}, makes = "refined-hazard"},
      ["press-assembler"] = {size = 3, eats = {"stone-brick"}, makes = "press"}, -- the tall middle step of a chain of three
      ["slab-assembler"] = {size = 3, eats = {"press"}, makes = "slab"},
      ["slab-gadget"] = {size = 3, eats = {"iron-plate", "copper-cable", "slab"}, makes = "slab-gadget"},
    }
    local raw = {["iron-furnace"] = true, ["copper-furnace"] = true, ["brick-furnace"] = true}

    local function catalog()
      local entries = builders.a_catalog{pole_supply_radius = 2.5, pole_wire_reach = 7.5}
      for name, machine in pairs(machines) do
        entries[name] = {kind = "machine", width = machine.size, height = machine.size, needs_power = machine.size == 3, fluid_input = machine.fluid_input}
      end
      return entries
    end

    -- What the belt of raw items of each furnace holds in the design that brings in one belt of each material: the ore
    -- on one lane and the fuel on the other.
    local raw_lanes = {
      ["iron-furnace"] = {"iron-ore", "coal"}, ["copper-furnace"] = {"copper-ore", "coal"}, ["brick-furnace"] = {"stone", "coal"},
    }
    -- The two ways to bring in the raw items, as every tree in this section is built and checked in each. `build` gives
    -- the entities and what the tracer needs to know about the belts of raw items (the stages fed raw items for the
    -- original design, the belts that come in for the other); `lanes` turns that into options of the tracer.
    local designs = {
      {
        suffix = "",
        build = function(root, names) return rows.build(root, names or NAMES) end,
        lanes = function(entities, raw_stages) return {supplies = {supply_of(entities, raw_stages, "wood")}} end,
      },
      {
        suffix = ", with one belt of each material",
        pure = true,
        build = build_pure,
        lanes = function(_, supplies) return {supplies = supplies, raw_lanes = raw_lanes, underground_reach = UNDERGROUND_REACH} end,
      },
    }

    -- The options of the tracer for a blueprint built in `design`: `base` and what the design adds to it.
    local function options_for(design, entities, second, base)
      for key, value in pairs(design.lanes(entities, second)) do
        base[key] = value
      end
      return base
    end

    -- Adds the two specs every tree gets in each design: the validator finds nothing wrong, and the tracer finds
    -- every item on a lane of its own where it is eaten.
    ---@param subject string  what is built, as in "when building <subject>"
    ---@param tree fun(): table  makes the tree
    ---@param product string  what the final column makes
    ---@param tracer_machines? table  what the tracer is told the machines eat and make; default `machines`
    ---@param eaten? string  what the second spec says is on a lane of its own, if not "every item"
    ---@param only_pure? boolean  for a tree that only the design with one belt of each material can build
    ---@param names? bpgen.Names  the names the blueprint is built with: those with the small pole by default
    local function it_builds_soundly(subject, tree, product, tracer_machines, eaten, only_pure, names)
      for _, design in ipairs(designs) do
        if design.pure or not only_pure then
          it("passes the validator when building " .. subject .. design.suffix, function()
            local entities = design.build(tree(), names)

            assert.are.same({}, validator.validate(entities, catalog()))
          end)

          it("puts " .. (eaten or "every item on a lane of its own where it is eaten") .. " when building " .. subject .. design.suffix, function()
            local entities, second = design.build(tree(), names)

            assert.are.same({}, tracer.problems(entities, options_for(design, entities, second, {
              machines = tracer_machines or machines, raw = raw, product = product,
            })))
          end)
        end
      end
    end

    -- Iron plates and copper cables to circuits, with the stages listed in either order.
    local function circuits(iron_count, copper_count, cable_count, circuit_count, iron_first)
      local cables = assemblers("cable-assembler", cable_count, 1, 2, {furnaces("copper-furnace", copper_count)})
      local iron = furnaces("iron-furnace", iron_count)
      local suppliers = iron_first and {iron, cables} or {cables, iron}
      return assemblers("circuit-assembler", circuit_count, 2, 1, suppliers)
    end

    for _, iron_count in ipairs({1, 4}) do
      for _, copper_count in ipairs({1, 5}) do
        for _, cable_count in ipairs({1, 3}) do
          for _, circuit_count in ipairs({1, 4}) do
            for _, iron_first in ipairs({true, false}) do
              local label = string.format("%d iron and %d copper furnaces, %d cable and %d circuit assemblers, %s first", iron_count, copper_count, cable_count, circuit_count, iron_first and "iron" or "cables")

              it_builds_soundly(label, function() return circuits(iron_count, copper_count, cable_count, circuit_count, iron_first) end, "electronic-circuit")
            end
          end
        end
      end
    end

    -- An underground belt is iron plates and transport belts; a transport belt is an iron plate and a gear,
    -- and a gear is made from iron plates: the circuit shape twice over.
    local function underground_belts(plate_count, gear_count, belt_count, underground_count, belts_first)
      local gears = assemblers("gear-assembler", gear_count, 2, 1, {furnaces("iron-furnace", plate_count)})
      local belts = assemblers("belt-assembler", belt_count, 2, 2, {furnaces("iron-furnace", plate_count), gears})
      local plates = furnaces("iron-furnace", plate_count)
      local suppliers = belts_first and {belts, plates} or {plates, belts}
      return assemblers("underground-assembler", underground_count, 2, 1, suppliers)
    end

    for _, plate_count in ipairs({1, 3}) do
      for _, gear_count in ipairs({1, 2}) do
        for _, belt_count in ipairs({1, 2}) do
          for _, underground_count in ipairs({1, 3}) do
            for _, belts_first in ipairs({true, false}) do
              local label = string.format("%d furnaces per plate column, %d gear, %d belt and %d underground assemblers, %s first", plate_count, gear_count, belt_count, underground_count, belts_first and "belts" or "plates")

              it_builds_soundly("a column inside a column with " .. label, function() return underground_belts(plate_count, gear_count, belt_count, underground_count, belts_first) end, "underground-belt")
            end
          end
        end
      end
    end

    -- Wood and cables to poles, with the stages listed in either order.
    local function poles(copper_count, cable_count, pole_count, wood_first)
      local cables = assemblers("cable-assembler", cable_count, 1, 2, {furnaces("copper-furnace", copper_count)})
      local wood = wood_supplier(30 * pole_count)
      return assemblers("pole-assembler", pole_count, 2, 1, wood_first and {wood, cables} or {cables, wood})
    end

    for _, copper_count in ipairs({1, 5}) do
      for _, cable_count in ipairs({1, 3}) do
        for _, pole_count in ipairs({1, 4}) do
          for _, wood_first in ipairs({true, false}) do
            local label = string.format("%d copper furnaces, %d cable and %d pole assemblers, wood %s", copper_count, cable_count, pole_count, wood_first and "first" or "second")

            it_builds_soundly(label, function() return poles(copper_count, cable_count, pole_count, wood_first) end, "small-electric-pole", nil,
              "the wood and the cables on a lane of their own where they are eaten")
          end
        end
      end
    end

    -- Steel plate is smelted from iron plates in a furnace that burns fuel, which rides the free lane of the belt of
    -- plates: only the design with one belt of each material builds it.
    local function steel_furnaces(count, suppliers)
      return {
        machine_count = count, machine = "steel-furnace", shape = {machine_size = 2, input_inserters = 1, output_inserters = 1},
        suppliers = suppliers, fuel_feed = {items = {{name = "coal", amount = 2 * count}}},
      }
    end

    for _, iron_count in ipairs({1, 3}) do
      for _, steel_count in ipairs({1, 3}) do
        for _, chest_count in ipairs({1, 2}) do
          local label = string.format("%d iron and %d steel furnaces and %d chest assemblers", iron_count, steel_count, chest_count)

          it_builds_soundly(label, function()
            return assemblers("chest-assembler", chest_count, 1, 1, {steel_furnaces(steel_count, {furnaces("iron-furnace", iron_count)})})
          end, "steel-chest", nil, nil, true)
        end
      end
    end

    -- Heavy armor eats copper plates and steel plates: the steel chain is a column of its own beside the copper furnaces.
    for _, iron_count in ipairs({1, 3}) do
      for _, copper_count in ipairs({1, 3}) do
        for _, armor_count in ipairs({1, 2}) do
          for _, steel_first in ipairs({true, false}) do
            local label = string.format("%d iron and %d copper furnaces and %d armor assemblers, %s first", iron_count, copper_count, armor_count, steel_first and "steel" or "copper")

            it_builds_soundly(label, function()
              local steel = steel_furnaces(2, {furnaces("iron-furnace", iron_count)})
              local copper = furnaces("copper-furnace", copper_count)
              return assemblers("armor-assembler", armor_count, 2, 1, steel_first and {steel, copper} or {copper, steel})
            end, "heavy-armor", nil, nil, true)
          end
        end
      end
    end

    -- A gadget of iron plates, cables and slabs, the slabs from a chain of bricks, presses and slabs whose middle step is the tallest. The arc of the
    -- cables passes under that chain, and the belt of bricks that the presses take from stops in the last row of the chain when the presses are an
    -- even number, where an arc right under it would be fed by it (see spec/layout/rows/arcs_spec.lua): the tracer finds every item alone on its lane.
    for _, press_count in ipairs({2, 3, 4, 5, 8}) do
      for _, slab_count in ipairs({1, 3}) do
        local label = string.format("%d press and %d slab assemblers, the chain of the slabs under the arc of the cables", press_count, slab_count)

        it_builds_soundly(label, function()
          local iron = furnaces("iron-furnace", 1)
          local cables = on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)}), "b")
          local pressed = assemblers("press-assembler", press_count, 1, 1, {furnaces("brick-furnace", 1)})
          local slabs = on_belt(assemblers("slab-assembler", slab_count, 1, 1, {pressed}), "b")
          return woven_assembler(1, {a = 1, b = 2}, {iron, cables, slabs}, "slab-gadget")
        end, "slab-gadget")
      end
    end

    -- The machines of the tracer, with the gadget assembler eating what the shape says.
    local function machines_eating(eats)
      local copy = {}
      for name, machine in pairs(machines) do
        copy[name] = machine
      end
      copy["gadget-assembler"] = {size = 3, eats = eats, makes = "gadget"}
      return copy
    end

    -- Gadgets from iron plates, cables, stone bricks and (in the last two shapes) gears, with their ingredients on woven belts,
    -- in every shape the weave has (see scripts/layout/weave.lua), the suppliers listed in either order. Three belts need the
    -- medium pole.
    local woven_shapes = {
      {
        label = "iron on belt a, cables and bricks on belt b, two inserters on belt b",
        counts = {a = 1, b = 2}, belts = {iron = "a", cables = "b", bricks = "b"}, eats = {"iron-plate", "copper-cable", "stone-brick"},
      },
      {
        label = "iron and cables on belt a, bricks on belt b, two inserters on belt a",
        counts = {a = 2, b = 1}, belts = {iron = "a", cables = "a", bricks = "b"}, eats = {"iron-plate", "copper-cable", "stone-brick"},
      },
      {
        label = "iron, cables and bricks on a belt each",
        counts = {a = 1, b = 1, c = 1}, belts = {iron = "a", cables = "b", bricks = "c"}, eats = {"iron-plate", "copper-cable", "stone-brick"}, medium = true,
      },
      {
        label = "four ingredients, two on each of two belts",
        counts = {a = 1, b = 2}, belts = {iron = "a", cables = "a", bricks = "b", gears = "b"},
        eats = {"iron-plate", "copper-cable", "stone-brick", "iron-gear-wheel"},
      },
      {
        label = "four ingredients on three belts",
        counts = {a = 1, b = 1, c = 1}, belts = {iron = "a", cables = "a", bricks = "b", gears = "c"},
        eats = {"iron-plate", "copper-cable", "stone-brick", "iron-gear-wheel"}, medium = true,
      },
      {
        label = "four ingredients on four belts, the fourth taken between the machines",
        counts = {a = 1, b = 1, c = 1, d = 1}, belts = {iron = "a", cables = "b", bricks = "c", gears = "d"},
        eats = {"iron-plate", "copper-cable", "stone-brick", "iron-gear-wheel"}, medium = true,
      },
    }

    -- The columns that make the ingredients of the gadgets, each on the belt `shape` says, listed in the recipe's order or backwards.
    local function gadget_suppliers(iron_count, brick_count, shape, forward)
      local suppliers = {
        iron = on_belt(furnaces("iron-furnace", iron_count), shape.belts.iron),
        cables = on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 2)}), shape.belts.cables),
        bricks = on_belt(furnaces("brick-furnace", brick_count), shape.belts.bricks),
        gears = shape.belts.gears and on_belt(assemblers("gear-assembler", 1, 2, 1, {furnaces("iron-furnace", 2)}), shape.belts.gears),
      }
      local order = shape.belts.gears and {"iron", "cables", "bricks", "gears"} or {"iron", "cables", "bricks"}
      local list = {}
      for index = 1, #order do
        list[index] = suppliers[order[forward and index or #order + 1 - index]]
      end
      return list
    end

    local function woven_gadgets(iron_count, brick_count, gadget_count, shape, forward)
      return woven_assembler(gadget_count, shape.counts, gadget_suppliers(iron_count, brick_count, shape, forward))
    end

    for _, shape in ipairs(woven_shapes) do
      for _, iron_count in ipairs({1, 4}) do
        for _, brick_count in ipairs({1, 3}) do
          for _, gadget_count in ipairs({1, 3}) do
            for _, forward in ipairs({true, false}) do
              local label = string.format("%d iron and %d brick furnaces and %d woven gadget assemblers, %s, %s", iron_count, brick_count, gadget_count, shape.label, forward and "listed in order" or "listed backwards")

              it_builds_soundly(label, function() return woven_gadgets(iron_count, brick_count, gadget_count, shape, forward) end, "gadget",
                machines_eating(shape.eats), nil, false, shape.medium and builders.medium_pole_names() or nil)
            end
          end
        end
      end
    end

    -- Concrete from iron sticks and bricks to machines that take a fluid, with one belt and with one or two inserters, in either
    -- order of its suppliers, with the small and the medium pole.
    local function concrete(brick_count, count, inserters, forward)
      local sticks = assemblers("stick-assembler", 1, 1, 1, {furnaces("iron-furnace", 1)})
      local bricks = furnaces("brick-furnace", brick_count)
      return fluid_assembler("concrete-assembler", count, inserters, nil, forward and {sticks, bricks} or {bricks, sticks})
    end

    for _, brick_count in ipairs({1, 3}) do
      for _, count in ipairs({1, 2, 5, 8}) do
        for _, inserters in ipairs({1, 2}) do
          for _, forward in ipairs({true, false}) do
            for _, poles in ipairs({{"small", NAMES}, {"medium", builders.medium_pole_names()}}) do
              local label = string.format("%d brick furnaces and %d concrete assemblers with %d inserter(s), %s first, the %s pole", brick_count, count, inserters, forward and "sticks" or "bricks", poles[1])

              it_builds_soundly(label, function() return concrete(brick_count, count, inserters, forward) end, "concrete", nil, nil, false, poles[2])
            end
          end
        end
      end
    end

    -- Concrete as the game has it: bricks and a raw item (wood stands for the iron ore) to machines that take a fluid, in either order.
    local function ore_concrete(brick_count, count, inserters, forward)
      local bricks = furnaces("brick-furnace", brick_count)
      return fluid_assembler("ore-concrete-assembler", count, inserters, nil, forward and {bricks, wood_supplier()} or {wood_supplier(), bricks})
    end

    for _, brick_count in ipairs({1, 3}) do
      for _, count in ipairs({1, 2, 5}) do
        for _, inserters in ipairs({1, 2}) do
          for _, forward in ipairs({true, false}) do
            for _, poles in ipairs({{"small", NAMES}, {"medium", builders.medium_pole_names()}}) do
              local label = string.format("%d brick furnaces and %d concrete assemblers with %d inserter(s) and a raw item, %s first, the %s pole", brick_count, count, inserters, forward and "bricks" or "the raw item", poles[1])

              it_builds_soundly(label, function() return ore_concrete(brick_count, count, inserters, forward) end, "concrete", nil, nil, false, poles[2])
            end
          end
        end
      end
    end

    -- Refined concrete: a column that takes a fluid inside another that takes one, which every blueprint with a pipe must join to
    -- the one pump. The inner column makes concrete from bricks and a raw item (wood stands for the ore); the outer one eats that
    -- and iron plates, or, woven, bricks too. Listed in either order, so that the belts of the iron furnaces run over the inner
    -- column, which its pipe has to go under, or not.
    local function nested_concrete(brick_count)
      return fluid_assembler("ore-concrete-assembler", 1, 1, nil, {furnaces("brick-furnace", brick_count), wood_supplier()})
    end

    local function refined_concrete(count, brick_count, forward)
      local inner, plates = nested_concrete(brick_count), furnaces("iron-furnace", 1)
      return fluid_assembler("refined-assembler", count, 1, nil, forward and {inner, plates} or {plates, inner})
    end

    local function refined_gadgets(count, brick_count, forward)
      local inner, plates, bricks = on_belt(nested_concrete(brick_count), "a"), on_belt(furnaces("iron-furnace", 1), "a"), on_belt(furnaces("brick-furnace", 1), "b")
      return fluid_assembler("refined-gadget", count, 2, {a = 1, b = 1}, forward and {inner, plates, bricks} or {bricks, plates, inner})
    end

    for _, brick_count in ipairs({1, 3}) do
      for _, count in ipairs({1, 2, 5}) do
        for _, forward in ipairs({true, false}) do
          for _, poles in ipairs({{"small", NAMES}, {"medium", builders.medium_pole_names()}}) do
            local label = string.format("%d brick furnaces for the inner column and %d outer assemblers, the inner column %s, the %s pole", brick_count, count, forward and "first" or "last", poles[1])

            it_builds_soundly("refined concrete from " .. label, function() return refined_concrete(count, brick_count, forward) end, "refined", nil, nil, false, poles[2])
            it_builds_soundly("refined concrete on two woven belts from " .. label, function() return refined_gadgets(count, brick_count, forward) end, "refined-gadget", nil, nil, false, poles[2])
          end
        end
      end
    end

    -- Columns of steps with one ingredient on top of a step with several inputs: boxes from circuits (and a second box from the
    -- boxes), hazard concrete from concrete (which takes a fluid), the same from the refined concrete of two woven belts.
    for _, iron_count in ipairs({1, 4}) do
      for _, circuit_count in ipairs({1, 3}) do
        for _, box_count in ipairs({1, 3}) do
          for _, iron_first in ipairs({true, false}) do
            local label = string.format("%d iron furnaces, %d circuit and %d box assemblers, %s first", iron_count, circuit_count, box_count, iron_first and "iron" or "cables")

            it_builds_soundly(label, function() return assemblers("box-assembler", box_count, 1, 1, {circuits(iron_count, 1, 1, circuit_count, iron_first)}) end, "box")
          end
        end
      end
    end

    for _, box_count in ipairs({1, 2}) do
      for _, second_count in ipairs({1, 2}) do
        local label = string.format("%d box and %d second box assemblers on top of circuits", box_count, second_count)

        it_builds_soundly(label, function()
          return assemblers("second-box-assembler", second_count, 1, 1, {assemblers("box-assembler", box_count, 1, 1, {circuits(1, 1, 1, 1, true)})})
        end, "second-box")
      end
    end

    for _, brick_count in ipairs({1, 3}) do
      for _, count in ipairs({1, 2, 5}) do
        for _, hazard_count in ipairs({1, 2}) do
          for _, forward in ipairs({true, false}) do
            for _, poles in ipairs({{"small", NAMES}, {"medium", builders.medium_pole_names()}}) do
              local label = string.format("%d brick furnaces, %d concrete and %d hazard assemblers, %s first, the %s pole", brick_count, count, hazard_count, forward and "bricks" or "the raw item", poles[1])
              local function tree()
                return assemblers("hazard-assembler", hazard_count, 1, 1, {ore_concrete(brick_count, count, 1, forward)})
              end

              it_builds_soundly("hazard concrete from " .. label, tree, "hazard", nil, nil, false, poles[2])
            end
          end
        end
      end
    end

    for _, count in ipairs({1, 3}) do
      for _, hazard_count in ipairs({1, 2}) do
        for _, forward in ipairs({true, false}) do
          for _, poles in ipairs({{"small", NAMES}, {"medium", builders.medium_pole_names()}}) do
            local label = string.format("%d refined and %d hazard assemblers, %s first, the %s pole", count, hazard_count, forward and "the concrete" or "the bricks", poles[1])

            it_builds_soundly("refined hazard concrete from " .. label, function()
              return assemblers("refined-hazard-assembler", hazard_count, 1, 1, {refined_gadgets(count, 1, forward)})
            end, "refined-hazard", nil, nil, false, poles[2])
          end
        end
      end
    end

    -- Gadgets that take a fluid too: three or four items on two woven belts, one inserter on each, the suppliers listed in either order.
    local fluid_shapes = {
      {
        label = "iron on belt a, cables and bricks on belt b",
        counts = {a = 1, b = 1}, belts = {iron = "a", cables = "b", bricks = "b"}, eats = {"iron-plate", "copper-cable", "stone-brick"},
      },
      {
        label = "four items, two on each belt",
        counts = {a = 1, b = 1}, belts = {iron = "a", cables = "a", bricks = "b", gears = "b"},
        eats = {"iron-plate", "copper-cable", "stone-brick", "iron-gear-wheel"},
      },
    }

    for _, shape in ipairs(fluid_shapes) do
      for _, iron_count in ipairs({1, 4}) do
        for _, gadget_count in ipairs({1, 2, 3, 6}) do
          for _, forward in ipairs({true, false}) do
            for _, poles in ipairs({{"small", NAMES}, {"medium", builders.medium_pole_names()}}) do
              local label = string.format("%d iron furnaces and %d gadget assemblers with a pipe, %s, %s, the %s pole", iron_count, gadget_count, shape.label, forward and "listed in order" or "listed backwards", poles[1])
              local function tree()
                return fluid_assembler("fluid-gadget-assembler", gadget_count, 2, shape.counts, gadget_suppliers(iron_count, 1, shape, forward))
              end
              local eating = {}
              for name, machine in pairs(machines) do
                eating[name] = machine
              end
              eating["fluid-gadget-assembler"] = {size = 3, eats = shape.eats, makes = "fluid-gadget", fluid_input = true}

              it_builds_soundly(label, tree, "fluid-gadget", eating, nil, false, poles[2])
            end
          end
        end
      end
    end

    -- Gadgets from iron plates, cables, stone bricks and (in the third shape) gears, for a final column whose second belt is
    -- reached by long-handed inserters: the recipe's ingredients split as 1 on belt a and 2 on belt b, as 2 and 1, and as 2
    -- and 2; the suppliers listed in either order.
    local long_shapes = {
      {label = "1 on belt a and 2 on belt b", on_b = {cables = true, bricks = true}, eats = {"iron-plate", "copper-cable", "stone-brick"}},
      {label = "2 on belt a and 1 on belt b", on_b = {bricks = true}, eats = {"iron-plate", "copper-cable", "stone-brick"}},
      {label = "2 on each belt", on_b = {bricks = true, gears = true}, eats = {"iron-plate", "copper-cable", "stone-brick", "iron-gear-wheel"}},
    }

    local function long_gadgets(iron_count, brick_count, gadget_count, shape, forward)
      local suppliers = {
        iron = furnaces("iron-furnace", iron_count),
        cables = assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 2)}),
        bricks = furnaces("brick-furnace", brick_count),
        gears = assemblers("gear-assembler", 1, 2, 1, {furnaces("iron-furnace", 2)}),
      }
      local order = shape.on_b.gears and {"iron", "cables", "bricks", "gears"} or {"iron", "cables", "bricks"}
      local list = {}
      for index = 1, #order do
        local name = order[forward and index or #order + 1 - index]
        list[index] = shape.on_b[name] and on_belt(suppliers[name], "b") or suppliers[name]
      end
      return gadget_assembler(gadget_count, list)
    end

    for _, shape in ipairs(long_shapes) do
      for _, iron_count in ipairs({1, 4}) do
        for _, brick_count in ipairs({1, 3}) do
          for _, gadget_count in ipairs({1, 3}) do
            for _, forward in ipairs({true, false}) do
              local label = string.format("%d iron and %d brick furnaces and %d long-handed gadget assemblers, %s, %s", iron_count, brick_count, gadget_count, shape.label, forward and "listed in order" or "listed backwards")

              it_builds_soundly(label, function() return long_gadgets(iron_count, brick_count, gadget_count, shape, forward) end, "gadget", machines_eating(shape.eats))
            end
          end
        end
      end
    end

    -- A long-handed gadget assembler that is itself one of the suppliers of an outer one: the inner column has a belt b of its own.
    for _, iron_count in ipairs({1, 3}) do
      for _, outer_count in ipairs({1, 2}) do
        for _, inner_on_b in ipairs({true, false}) do
          local label = string.format("%d iron furnaces and %d outer assemblers, the inner gadgets on belt %s", iron_count, outer_count, inner_on_b and "b" or "a")

          local function nested()
            local inner = gadget_assembler(1, {
              furnaces("iron-furnace", 1),
              assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)}),
              on_belt(furnaces("brick-furnace", 1), "b"),
            })
            local outer_suppliers = {furnaces("iron-furnace", iron_count), inner, on_belt(furnaces("brick-furnace", 2), "b")}
            if inner_on_b then
              on_belt(inner, "b")
              outer_suppliers[3] = furnaces("brick-furnace", 2)
            end
            return gadget_assembler(outer_count, outer_suppliers, "outer-assembler")
          end

          it_builds_soundly("a long-handed gadget inside a long-handed gadget with " .. label, nested, "outer-gadget")
        end
      end
    end

    for _, design in ipairs(designs) do
      it("puts a raw item alone on belt a, with the other two ingredients on belt b, which long-handed inserters reach" .. design.suffix, function()
        -- Wood rides both lanes of belt a and has the column furthest west.
        local suppliers = {
          wood_supplier(),
          on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 2)}), "b"),
          on_belt(furnaces("brick-furnace", 1), "b"),
        }

        local entities, second = design.build(gadget_assembler(2, suppliers))

        assert.are.same({}, validator.validate(entities, catalog()))
        assert.are.same({}, tracer.problems(entities, options_for(design, entities, second, {
          machines = machines_eating({"wood", "copper-cable", "stone-brick"}), raw = raw, product = "gadget",
        })))
      end)
    end

    -- A woven gadget assembler that is itself one of the suppliers of an outer one, which is woven too.
    for _, iron_count in ipairs({1, 3}) do
      for _, outer_count in ipairs({1, 2}) do
        for _, inner_belt in ipairs({"a", "b"}) do
          local label = string.format("%d iron furnaces and %d outer assemblers, the inner gadgets on belt %s", iron_count, outer_count, inner_belt)

          local function nested()
            local inner = on_belt(woven_assembler(1, {a = 1, b = 2}, {
              furnaces("iron-furnace", 1),
              on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)}), "b"),
              on_belt(furnaces("brick-furnace", 1), "b"),
            }), inner_belt)
            local outer_belts = inner_belt == "a" and {"a", "a", "b"} or {"a", "b", "b"}
            local outer_suppliers = {on_belt(furnaces("iron-furnace", iron_count), outer_belts[1]), inner, on_belt(furnaces("brick-furnace", 2), outer_belts[3])}
            return woven_assembler(outer_count, inner_belt == "a" and {a = 2, b = 1} or {a = 1, b = 2}, outer_suppliers, "outer-assembler")
          end

          it_builds_soundly("a woven gadget inside a woven gadget with " .. label, nested, "outer-gadget")
        end
      end
    end

    for _, design in ipairs(designs) do
      it("puts a raw item alone on belt a, with the other two ingredients on woven belt b" .. design.suffix, function()
        -- Wood rides both lanes of belt a and has the column furthest west.
        local suppliers = {
          wood_supplier(),
          on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 2)}), "b"),
          on_belt(furnaces("brick-furnace", 1), "b"),
        }

        local entities, second = design.build(woven_assembler(2, {a = 1, b = 2}, suppliers))

        assert.are.same({}, validator.validate(entities, catalog()))
        assert.are.same({}, tracer.problems(entities, options_for(design, entities, second, {
          machines = machines_eating({"wood", "copper-cable", "stone-brick"}), raw = raw, product = "gadget",
        })))
      end)
    end

    for _, design in ipairs(designs) do
      it("wires a tall tree from the poles of its columns" .. design.suffix, function()
        -- Six furnaces in each plate column make the columns of the transport belt tree 12 rows tall.
        local entities = design.build(underground_belts(6, 1, 1, 1, true))

        assert.are.same({}, validator.validate(entities, catalog()))
      end)
    end

    it("winds the output belt of the final column when each of its machines has two output inserters", function()
      local root = assemblers("circuit-assembler", 2, 2, 2, {furnaces("iron-furnace", 1), furnaces("copper-furnace", 1)})

      local entities = rows.build(root, NAMES)

      local product_belts = #belt_rows(entities, 18) + #belt_rows(entities, 19) -- the inner and the outer column
      assert.are.equal(1 + 2 * 4 + 2, product_belts) -- the start, a seam of two inserters for each of the two machines, the two rows between them
    end)

    -- A column that is itself a tree on both sides: two transport belt makers, each of plates and gears.
    local function two_trees(plate_count, belt_count)
      local function belt_maker(machine)
        local gears = assemblers("gear-assembler", 1, 2, 1, {furnaces("iron-furnace", plate_count)})
        return assemblers(machine, belt_count, 2, 2, {furnaces("iron-furnace", plate_count), gears})
      end
      return assemblers("double-assembler", 1, 2, 1, {belt_maker("belt-assembler"), belt_maker("other-belt-assembler")})
    end

    for _, plate_count in ipairs({1, 3}) do
      for _, belt_count in ipairs({1, 3}) do
        it_builds_soundly("two trees side by side, with " .. plate_count .. " furnaces per plate column and " .. belt_count .. " belt assemblers",
          function() return two_trees(plate_count, belt_count) end, "double-belt")
      end
    end

    -- The sweeps above would pass vacuously if the tracer were not told about the belts that come in and the lanes of the
    -- furnaces. This builds the circuit of iron plates and cables, turns the ore feeder of the copper mixer straight on
    -- instead of into it, and checks that the tracer, set up as in the sweeps, then reports a problem. (The rules of the
    -- tracer themselves, such as an underground belt with no exit, are tested in spec/tooling/belt_tracer_spec.lua.)
    it("is set up so that the tracer reports a band whose ore feeder does not turn into its mixer", function()
      local root = assemblers("circuit-assembler", 1, 2, 1, {
        furnaces("iron-furnace", 1),
        assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)}),
      })
      local entities, inputs = build_pure(root)
      local options = {
        machines = machines, raw = raw, raw_lanes = raw_lanes, product = "electronic-circuit",
        supplies = inputs, underground_reach = UNDERGROUND_REACH,
      }
      local sound = tracer.problems(entities, options)
      named_entity_at(entities, NAMES.belt, 5, 2, 1).direction = east

      local broken = tracer.problems(entities, options)

      assert.are.same({}, sound)
      assert.is_true(#broken > 0)
    end)

    it("lists the raw stages of a tree three levels deep from the top down", function()
      local root = underground_belts(1, 1, 1, 1, true)

      local _, raw_stages = rows.build(root, NAMES)

      assert.are.equal(3, #raw_stages)
    end)
  end)
end)
