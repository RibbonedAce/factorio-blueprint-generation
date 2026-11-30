-- spec/layout/rows/pipes_and_poles_spec.lua
-- The pipes of a column that takes a fluid (scripts/layout/rows/pipes_and_poles.lua). The trees are in spec/support/rows_helpers.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local picture = require("spec.support.picture")
local rows = require("scripts.layout.rows")
local helpers = require("spec.support.rows_helpers")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES
local north, east, south = defines.direction.north, defines.direction.east, defines.direction.south
local west = defines.direction.west
local entities_named = builders.entities_named
local count_named = builders.count_named
local build_pure = helpers.build_pure
local furnaces = helpers.furnaces
local wood_supplier = helpers.wood_supplier
local assemblers = helpers.assemblers
local fluid_assembler = helpers.fluid_assembler
local on_belt = helpers.on_belt
local tile_of = helpers.tile_of
local named_entity_at = helpers.named_entity_at

-- The rows of the entities of one name in one tile column, in order.
local function rows_of(entities, name, column)
  local found = {}
  for _, entity in ipairs(entities) do
    local tile = tile_of(entity, 1)
    if entity.name == name and tile.x == column then
      found[#found + 1] = tile.y
    end
  end
  table.sort(found)
  return found
end

describe("rows", function()
  describe("a final column that takes a fluid, with the pipes of its machines west of its belts", function()
    -- Concrete: iron sticks (an assembler fed by an iron furnace) and bricks (a furnace) on belt a, to machines that each have a
    -- pipe in the middle row of their input side (see scripts/layout.lua). The column has two columns more west of belt a: the one where
    -- the underground pipes start (W, which open west; E, beside the machines, opens east) and, one further west, the trunk of pipes
    -- (=), whose top end is open, where the player brings the water. With more than two items, belt b has its trunk in the column
    -- beside the inner one, and the tunnel and the trunk of pipes are west of it. Pictures: C the machines, x from 0.
    local concrete_machines = {
      ["concrete-assembler"] = {size = 3, glyph = "C"}, ["gadget-assembler"] = {size = 3, glyph = "G"},
      ["ore-concrete-assembler"] = {size = 3, glyph = "C"}, ["hazard-assembler"] = {size = 3, glyph = "H"},
    }

    local function concrete_tree(count, inserters)
      local sticks = assemblers("stick-assembler", 1, 1, 1, {furnaces("iron-furnace", 1)})
      return fluid_assembler("concrete-assembler", count, inserters or 1, nil, {sticks, furnaces("brick-furnace", 1)})
    end

    local function rows_of_refined()
      local inner = fluid_assembler("ore-concrete-assembler", 1, 1, nil, {furnaces("brick-furnace", 1), wood_supplier()})
      return fluid_assembler("refined-assembler", 2, 1, nil, {inner, furnaces("iron-furnace", 1)})
    end

    local function drawn(entities, first_column, last_column, last_row)
      return picture.draw(entities, concrete_machines, first_column, 0, last_column, last_row)
    end

    it("draws one belt, one inserter, two machines in the original design: the pipes, then belt a, which comes up from the arc of the bricks", function()
      local entities = rows.build(concrete_tree(2), NAMES)

      assert.are.same({
        ".=.^}CCC}v",
        "v=w^eCCC+v",
        "v=+^.CCC.v",
        "v=.^.CCC.v",
        "v=w^eCCC+v",
        "v.+^}CCC}v",
        "v..^......",
        ">>>^......",
      }, drawn(entities, 17, 26, 7))
    end)

    it("draws a column of machines beside the column that takes the fluid, with one ingredient: the belt between them is its input belt", function()
      local concrete = fluid_assembler("ore-concrete-assembler", 2, 1, nil, {furnaces("brick-furnace", 1), wood_supplier()})
      local entities = rows.build(assemblers("hazard-assembler", 2, 1, 1, {concrete}), NAMES)

      assert.are.same({
        "=.^}CCC}^}HHH}v",
        "=w^eCCC+^.HHH+v",
        "=+^.CCC.^.HHH.v",
        "=.^.CCC.^.HHH.v",
        "=w^eCCC+^.HHH+v",
        ".+^}CCC}^}HHH}v",
        ">>^............",
        ">>^............",
      }, drawn(entities, 8, 22, 7))
    end)

    it("draws two belts, two machines in the original design: belt b makes a detour for the rows of each pair of inserters", function()
      local woven = fluid_assembler("gadget-assembler", 2, 2, {a = 1, b = 1}, {
        furnaces("iron-furnace", 1),
        on_belt(assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)}), "b"),
        on_belt(furnaces("brick-furnace", 1), "b"),
      })
      local entities = rows.build(woven, NAMES)

      assert.are.same({
        ".=..+......",
        "v=..U}GGG}v",
        "v=w..eGGG+v",
        "v=.^<}GGG.v",
        "v=.>^}GGG.v",
        "v=w^+eGGG+v",
        "v..^N}GGG}v",
        "v..^^......",
        ">>>^^......",
      }, drawn(entities, 23, 33, 8))
    end)

    local designs = {
      {label = "the original design", build = function(root) return rows.build(root, NAMES) end},
      {label = "the design with one belt of each material", build = function(root) return (build_pure(root)) end},
    }

    for _, design in ipairs(designs) do
      describe("one belt, two machines, in " .. design.label, function()
        local entities = design.build(concrete_tree(2))
        -- Belt a stands two columns east of the trunk of pipes: the machine has its inserters in the column before it, and the
        -- inserter column and the belt are the first two columns before that.
        local machine_column = tile_of(entities_named(entities, "concrete-assembler")[1], 3).x
        local belt_column = machine_column - 2

        it("stands the trunk of pipes two columns west of belt a, from the row above the blueprint to the middle row of its last machine", function()
          assert.are.same({-1, 0, 1, 2, 3, 4}, rows_of(entities, NAMES.pipe, belt_column - 2))
        end)

        local function belts_left()
          local left = math.huge
          for _, belt in ipairs(entities_named(entities, NAMES.belt)) do
            left = math.min(left, tile_of(belt, 1).x)
          end
          return left
        end

        it("puts a pump in the corner where the belts come in, in the row above them, facing east", function()
          local pump = entities_named(entities, NAMES.pump)[1]

          assert.are.same({belts_left(), -1 + 0.5, east}, {pump.position.x - 1, pump.position.y, pump.direction})
        end)

        it("joins the pump to the trunk with pipes along the row above the blueprint, and powers it with a pole above it", function()
          assert.are.same({true, true}, {named_entity_at(entities, NAMES.pipe, belts_left() + 2, -1, 1) ~= nil, named_entity_at(entities, NAMES.pole, belts_left(), -2, 1) ~= nil})
        end)

        it("faces the machines west", function()
          assert.are.equal(west, named_entity_at(entities, "concrete-assembler", machine_column, 0, 3).direction)
        end)

        it("runs belt a north in the column between the tunnel and the inserters, up to the first machine", function()
          assert.are.equal(north, named_entity_at(entities, NAMES.belt, belt_column, 0, 1).direction)
        end)
      end)
    end

    describe("a column that takes a fluid inside another that does, the belts of the iron furnaces running over it", function()
      -- The inner column comes first, so the belts of the furnaces after it run over it and its trunk of pipes goes up under them.
      for _, design in ipairs(designs) do
        local entities = design.build(rows_of_refined())

        it("has one pump, in " .. design.label, function()
          assert.are.equal(1, count_named(entities, NAMES.pump))
        end)

        it("puts the pump two rows above the blueprint, in " .. design.label .. ", since the pipe comes out in the row between", function()
          assert.are.equal(-2 + 0.5, entities_named(entities, NAMES.pump)[1].position.y)
        end)

        it("takes the pipe of the inner column up under the belts by an underground pipe, opening south above its trunk and north above the belts, in " .. design.label, function()
          local opens = {}
          for _, piece in ipairs(entities_named(entities, NAMES.pipe_to_ground)) do
            opens[piece.direction] = (opens[piece.direction] or 0) + 1
          end

          assert.are.same({[south] = 1, [north] = 1}, {[south] = opens[south], [north] = opens[north]})
        end)
      end
    end)

    describe("a column that takes a fluid with more belts over it than one underground pipe spans", function()
      -- The column that takes the fluid is the westmost, under the belts of every furnace and every raw item of the tree that stands after it.
      local function pair(name, first, second)
        return assemblers(name .. "-assembler", 1, 2, 1, {first, second})
      end

      local function with_raw(item)
        return pair(item, {raw_item = item, feed = {items = {{name = item, amount = 30}}}}, furnaces("iron-furnace", 1))
      end

      local function deep_tree()
        local function two() return pair("pair", furnaces("iron-furnace", 1), furnaces("copper-furnace", 1)) end
        local eight = pair("eight", pair("four", two(), two()), pair("other-four", two(), two()))
        local wet = fluid_assembler("ore-concrete-assembler", 1, 1, nil, {furnaces("brick-furnace", 1), wood_supplier()})
        return pair("last", wet, pair("most", eight, pair("raws", with_raw("plank"), with_raw("resin"))))
      end

      local function entries()
        local found = builders.a_catalog{}
        for _, name in ipairs({"pair", "four", "other-four", "eight", "most", "raws", "plank", "resin", "last", "ore-concrete"}) do
          found[name .. "-assembler"] = {kind = "machine", width = 3, height = 3, needs_power = true, fluid_input = name == "ore-concrete"}
        end
        for _, name in ipairs({"iron", "copper", "brick"}) do
          found[name .. "-furnace"] = {kind = "machine", width = 2, height = 2, needs_power = false}
        end
        return found
      end

      for _, design in ipairs(designs) do
        it("takes the pipe up under each run of belts in turn, in " .. design.label, function()
          local entities = design.build(deep_tree())

          assert.is_true(count_named(entities, NAMES.pipe_to_ground) >= 6) -- the pair beside the machine, and two pairs or more on the way up
          assert.are.same({}, validator.validate(entities, entries()))
        end)
      end
    end)

    it("stands the machines two columns further east than the same column without a fluid, for the pipes", function()
      local with_fluid = rows.build(concrete_tree(2), NAMES)
      local plain_stage = concrete_tree(2)
      plain_stage.shape.fluid_input = nil
      local without_fluid = rows.build(plain_stage, NAMES)

      assert.are.equal(2, tile_of(entities_named(with_fluid, "concrete-assembler")[1], 3).x - tile_of(entities_named(without_fluid, "concrete-assembler")[1], 3).x)
    end)
  end)
end)
