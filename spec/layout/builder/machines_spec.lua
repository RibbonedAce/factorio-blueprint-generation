-- spec/layout/builder/machines_spec.lua
-- The machines, inserters and poles of a column (scripts/layout/builder/machines.lua). Positions are tiles, as in spec/layout_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.core.grid")
local picture = require("spec.support.picture")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.layout_helpers")

local NAMES = builders.NAMES
local entities_named = builders.entities_named
local count_named = builders.count_named
local entity_at = helpers.entity_at
local name_at = helpers.name_at
local direction_at = helpers.direction_at
local tiles_of = helpers.tiles_of
local directions_of = helpers.directions_of

describe("layout", function()
  describe("a 3x3 machine fed by three inserters and emptied by two", function()
    it("puts an inserter beside each row of the machine when every row of the input side is used", function()
      local shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}

      local entities = layout.build(1, NAMES, shape)

      assert.are.equal(NAMES.machine, name_at(entities, 2, 1, 3)) -- the machine starts below the top row of poles
      assert.are.equal(NAMES.inserter, name_at(entities, 1, 1))
      assert.are.equal(NAMES.inserter, name_at(entities, 1, 2))
      assert.are.equal(NAMES.inserter, name_at(entities, 1, 3))
    end)

    it("puts the output inserters in the machine's first rows when the output side is not full", function()
      local shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}

      local entities = layout.build(1, NAMES, shape)

      assert.are.equal(NAMES.inserter, name_at(entities, 5, 1))
      assert.are.equal(NAMES.inserter, name_at(entities, 5, 2))
      assert.is_nil(name_at(entities, 5, 3))
    end)

    it("separates machines with a row of poles when the inserters leave no free tile", function()
      local shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}

      local entities = layout.build(2, NAMES, shape)

      local poles = entities_named(entities, NAMES.pole)
      assert.are.same({
        {x = 1, y = 0}, {x = 5, y = 0}, -- above the first machine
        {x = 1, y = 4}, {x = 5, y = 4}, -- between the machines
        {x = 1, y = 8}, {x = 5, y = 8}, -- below the second machine
      }, tiles_of(poles))
    end)

    it("starts the next machine one row below the pole row", function()
      local shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}

      local entities = layout.build(2, NAMES, shape)

      assert.are.equal(NAMES.machine, name_at(entities, 2, 1, 3))
      assert.are.equal(NAMES.machine, name_at(entities, 2, 5, 3))
    end)

    it("runs the belts from the first machine to the last inserter and the bottom pole row when machines are separated by pole rows", function()
      local shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}

      local entities = layout.build(2, NAMES, shape)

      local belts = entities_named(entities, NAMES.belt)
      assert.are.same({
        {x = 0, y = 1}, {x = 0, y = 2}, {x = 0, y = 3}, {x = 0, y = 4}, {x = 0, y = 5}, {x = 0, y = 6}, {x = 0, y = 7}, -- last input inserter is in row 7
        {x = 6, y = 1}, {x = 6, y = 2}, {x = 6, y = 3}, {x = 6, y = 4}, {x = 6, y = 5}, {x = 6, y = 6}, {x = 6, y = 7}, {x = 6, y = 8},
      }, tiles_of(belts))
    end)

    it("makes every inserter pick up from the west when machines are separated by pole rows", function()
      local shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}

      local entities = layout.build(1, NAMES, shape)

      local inserters = entities_named(entities, NAMES.inserter)
      local west = defines.direction.west
      assert.are.same({west, west, west, west, west}, directions_of(inserters))
    end)
  end)

  describe("a 3x3 machine with a free tile beside it, fed by two inserters and emptied by one", function()
    it("puts each side's pole in the first free tile after that side's inserters", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 1}

      local entities = layout.build(2, NAMES, shape)

      local poles = entities_named(entities, NAMES.pole)
      assert.are.same({
        {x = 1, y = 2}, -- under the two input inserters of the first machine, in rows 0 and 1
        {x = 5, y = 1}, -- under the one output inserter of the first machine, in row 0
        {x = 1, y = 3}, -- above the two input inserters of the second machine, in rows 4 and 5, which the first pole does not reach
        {x = 5, y = 4}, -- above the one output inserter of the second machine, in row 5
      }, tiles_of(poles))
    end)
  end)

  describe("a 3x3 machine fed by two inserters and emptied by two, the most that leave a tile for a pole", function()
    it("puts the poles in the free tile beside the inserters of each machine, under the first's and above the second's", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

      local entities = layout.build(2, NAMES, shape)

      local poles = entities_named(entities, NAMES.pole)
      assert.are.same({
        {x = 1, y = 2}, {x = 5, y = 2}, -- under the two inserters of the first machine, in rows 0 and 1
        {x = 1, y = 3}, {x = 5, y = 3}, -- above the two inserters of the second machine, in rows 4 and 5
      }, tiles_of(poles))
    end)

    it("stacks machines with no pole row between them when each side leaves a free tile", function()
      local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

      local entities = layout.build(2, NAMES, shape)

      assert.are.equal(NAMES.machine, name_at(entities, 2, 0, 3))
      assert.are.equal(NAMES.machine, name_at(entities, 2, 3, 3)) -- rows 3 to 5, right after rows 0 to 2
    end)
  end)

  describe("a 3x3 machine fed by a plain and a long-handed inserter and emptied by one", function()
    -- The plain inserter takes from the input belt in column 0; the long-handed one, in the same column of
    -- inserters, takes from the belt one column further west (column -1), over the input belt.
    local shape = {machine_size = 3, input_inserters = 1, long_inserters = 1, output_inserters = 1}

    it("puts the long-handed inserter under the plain one in the first machine and above it in the second, in the same column", function()
      local entities = layout.build(2, NAMES, shape)

      assert.are.equal(NAMES.inserter, name_at(entities, 1, 0)) -- the first machine's pair is in its top rows, 0 and 1: plain, long
      assert.are.equal(NAMES.long_inserter, name_at(entities, 1, 1))
      assert.are.equal(NAMES.long_inserter, name_at(entities, 1, 4)) -- the second machine's, in its bottom rows, 4 and 5: long, plain
      assert.are.equal(NAMES.inserter, name_at(entities, 1, 5))
      assert.are.equal(2, count_named(entities, NAMES.long_inserter))
    end)

    it("repeats the pattern for the next pair: plain, long | long, plain | plain, long | long, plain", function()
      local entities = layout.build(4, NAMES, shape)

      local rows = {}
      for row = 0, 11 do
        local name = name_at(entities, 1, row)
        rows[#rows + 1] = name == NAMES.inserter and "P" or name == NAMES.long_inserter and "L" or "."
      end
      assert.are.same({"P", "L", ".", ".", "L", "P", "P", "L", ".", ".", "L", "P"}, rows) -- machines in rows 0-2, 3-5, 6-8 and 9-11
    end)

    it("points the long-handed inserters the same way as the plain ones, at the machine", function()
      local entities = layout.build(1, NAMES, shape)

      assert.are.equal(direction_at(entities, 1, 0), direction_at(entities, 1, 1))
    end)

    it("puts the pole of the input side under the long-handed inserter of the first machine and above the second's", function()
      local entities = layout.build(2, NAMES, shape)

      local poles = entities_named(entities, NAMES.pole)
      assert.are.same({
        {x = 1, y = 2}, -- under the first machine's plain inserter in row 0 and long-handed one in row 1
        {x = 5, y = 1}, -- under the one output inserter in row 0
        {x = 1, y = 3}, -- above the second machine's, in rows 4 and 5, which the first pole does not reach
        {x = 5, y = 4}, -- above its output inserter, in row 5
      }, tiles_of(poles))
    end)

    it("stacks machines with no pole row between them when the two inserters leave a tile free", function()
      local entities = layout.build(2, NAMES, shape)

      assert.are.equal(NAMES.machine, name_at(entities, 2, 0, 3))
      assert.are.equal(NAMES.machine, name_at(entities, 2, 3, 3))
    end)

    it("separates the machines with rows of poles when the inserters fill every tile beside them", function()
      local full = {machine_size = 3, input_inserters = 2, long_inserters = 1, output_inserters = 1}

      local entities = layout.build(2, NAMES, full)

      assert.are.equal(NAMES.machine, name_at(entities, 2, 1, 3)) -- a row of poles above the first machine
      assert.are.equal(NAMES.machine, name_at(entities, 2, 5, 3)) -- and one between the machines
    end)

    it("ends the input belt at the last plain inserter, not at the last long-handed one", function()
      local entities = layout.build(2, NAMES, shape)

      local rows = {}
      for _, belt in ipairs(entities_named(entities, NAMES.belt)) do
        if grid.top_left_tile(belt.position).x == 0 then
          rows[#rows + 1] = grid.top_left_tile(belt.position).y
        end
      end
      table.sort(rows)
      assert.are.same({0, 1, 2, 3, 4, 5}, rows) -- the second machine's plain inserter is in row 5, its long-handed one in row 4
    end)

    it("passes the validator when a belt runs in the column west of the input belt for the long-handed inserters", function()
      local entities = layout.build(2, NAMES, shape)
      for row = 0, 5 do
        local belt = builders.belt(-1, row)
        belt.entity_number = #entities + 1
        entities[#entities + 1] = belt
      end
      local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

      local problems = validator.validate(entities, catalog)

      assert.are.same({}, problems)
    end)
  end)

  describe("fast inserters", function()
    local function names_without_fast_inserter()
      return {
        machine = NAMES.machine, belt = NAMES.belt, inserter = NAMES.inserter, long_inserter = NAMES.long_inserter, pole = NAMES.pole,
        pole_supply_distance = NAMES.pole_supply_distance, pole_wire_distance = NAMES.pole_wire_distance,
      }
    end

    it("draws the input side with fast inserters when the shape says so, and the output side with plain ones", function()
      local shape = {machine_size = 2, input_inserters = 1, input_tier = "fast", output_inserters = 1}

      local entities = layout.build(1, NAMES, shape)

      assert.are.same({NAMES.fast_inserter, NAMES.inserter}, {name_at(entities, 1, 0), name_at(entities, 4, 0)})
    end)

    it("draws a side with bulk inserters when the shape says so", function()
      local shape = {machine_size = 2, input_inserters = 1, input_tier = "bulk", output_inserters = 1, output_tier = "bulk"}

      local entities = layout.build(1, NAMES, shape)

      assert.are.same({NAMES.bulk_inserter, NAMES.bulk_inserter}, {name_at(entities, 1, 0), name_at(entities, 4, 0)})
    end)

    it("draws the output side with fast inserters when the shape says so, and the input side with plain ones", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1, output_tier = "fast"}

      local entities = layout.build(1, NAMES, shape)

      assert.are.same({NAMES.inserter, NAMES.fast_inserter}, {name_at(entities, 1, 0), name_at(entities, 4, 0)})
    end)

    it("draws every inserter of a side with the same prototype, one under the next", function()
      local shape = {machine_size = 3, input_inserters = 2, input_tier = "fast", output_inserters = 1}

      local entities = layout.build(1, NAMES, shape)

      assert.are.same({NAMES.fast_inserter, NAMES.fast_inserter}, {name_at(entities, 1, 0), name_at(entities, 1, 1)})
    end)

    it("keeps a long-handed inserter long-handed under a fast one", function()
      local shape = {machine_size = 3, input_inserters = 1, input_tier = "fast", long_inserters = 1, output_inserters = 1}

      local entities = layout.build(1, NAMES, shape)

      assert.are.same({NAMES.fast_inserter, NAMES.long_inserter}, {name_at(entities, 1, 0), name_at(entities, 1, 1)})
    end)

    it("draws plain inserters when the shape says nothing, as it always did", function()
      local entities = layout.build(1, NAMES, {machine_size = 2, input_inserters = 1, output_inserters = 1})

      assert.are.equal(0, count_named(entities, NAMES.fast_inserter))
    end)

    describe("three fast inserters on a 3x3 machine, which take every tile beside it", function()
      -- No tile is free for a pole, so the machines stand 4 rows apart with a row of poles above each (rows 0, 4 and 8).
      local shape = {machine_size = 3, input_inserters = 3, input_tier = "fast", output_inserters = 1}
      local entities = layout.build(2, NAMES, shape)

      it("stands the machines apart, the first in row 1 and the second in row 5", function()
        assert.is_not_nil(entity_at(entities, 2, 1, 3))
        assert.is_not_nil(entity_at(entities, 2, 5, 3))
      end)

      it("puts the three inserters of each machine under each other, and a pole in the row above", function()
        assert.are.same({NAMES.pole, NAMES.fast_inserter, NAMES.fast_inserter, NAMES.fast_inserter},
          {name_at(entities, 1, 0), name_at(entities, 1, 1), name_at(entities, 1, 2), name_at(entities, 1, 3)})
      end)

      it("passes the validator, every inserter fed, emptied and powered", function()
        local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

        assert.are.same({}, validator.validate(entities, catalog))
      end)
    end)

    describe("the winding belt for one fast output inserter on each 3x3 machine, the machines in twos", function()
      -- Columns 5 (the output inserters), 6 (the inner belt) and 7 (the outer belt) for four machines, rows -1 to 11: the
      -- belt starts in the inner column, a tile behind the first curve; the first machine's inserter (row 0, the top row
      -- of the machine) drops on that curve (outer lane); the belt goes on in the outer column; the second and third
      -- machine's inserters stand together (rows 5 and 6, the bottom row of the second machine and the top row of the
      -- third) and drop on a stub that side-loads (inner lane) and on the curve where the belt turns west (outer lane);
      -- the belt hops back to the outer column (row 7) and the fourth machine's inserter drops on a stub (inner lane).
      --
      --      567
      --  -1 |.v.
      --   0 |}>v      the first machine's inserter drops on the curve
      --   1 |+.v      pole: under the first machine's inserter
      --   2 |..v
      --   3 |..v
      --   4 |+.v      pole: above the second machine's inserter, which reaches the third's
      --   5 |}>v      the second machine's inserter drops on the stub
      --   6 |}v<      the belt turns west; the third machine's inserter drops on the curve
      --   7 |.>v      the belt hops back to the outer column
      --   8 |..v
      --   9 |..v
      --  10 |+.v      pole: above the fourth machine's inserter
      --  11 |}>v      the fourth machine's inserter drops on the stub
      local shape = {machine_size = 3, input_inserters = 1, input_tier = "fast", output_inserters = 1, output_tier = "fast"}
      local machines = {[NAMES.machine] = {size = 3, glyph = "M"}}

      local function drawn(count, last_row)
        return picture.draw(layout.build(count, NAMES, shape), machines, 5, -1, 7, last_row)
      end

      it("weaves the belt between the inner and the outer column, a seam for the first machine and one for every pair after it", function()
        assert.are.same({".v.", "}>v", "+.v", "..v", "..v", "+.v", "}>v", "}v<", ".>v", "..v", "..v", "+.v", "}>v"}, drawn(4, 11))
      end)

      it("puts the inserters of the second and the third machine side by side, and the first one alone at the top", function()
        local entities = layout.build(4, NAMES, shape)
        local rows = {}
        for _, entity in ipairs(entities_named(entities, NAMES.fast_inserter)) do
          local tile = grid.top_left_tile(entity.position)
          if tile.x == 5 then
            rows[#rows + 1] = tile.y
          end
        end
        table.sort(rows)

        assert.are.same({0, 5, 6, 11}, rows)
      end)

      it("ends two machines with a stub for the second, which side-loads the belt coming down in the outer column", function()
        assert.are.same({".v.", "}>v", "+.v", "..v", "..v", "+.v", "}>v"}, drawn(2, 5))
      end)

      it("hops back to the outer column after a pair when there is room, and draws no belt below the column", function()
        local rows = drawn(3, 9) -- rows -1 to 9, the column ends in row 8

        assert.are.same({"}>v", "}v<", ".>v", "..v", "..."}, {rows[7], rows[8], rows[9], rows[10], rows[11]})
      end)

      it("gives the fifth machine, the second of the pair after the fourth, the curve where the belt turns west", function()
        local rows = drawn(5, 15) -- rows -1 to 15; the fourth and fifth machine's inserters are in rows 11 and 12

        assert.are.same({"}>v", "}v<"}, {rows[13], rows[14]})
      end)

      -- The output inserter, the pole and the belt of a plain output belt, in columns 5 and 6, for the first machine.
      local plain_belt = {"}v", "+v", ".v"}

      it("does not pair one machine alone, which has a plain output belt", function()
        local entities = layout.build(1, NAMES, shape)

        assert.are.same(plain_belt, picture.draw(entities, machines, 5, 0, 6, 2))
      end)

      it("does not wind for machines with a plain output inserter, whose one lane the plain belt keeps", function()
        local plain = {machine_size = 3, input_inserters = 1, output_inserters = 1}
        local entities = layout.build(4, NAMES, plain)

        assert.are.same(plain_belt, picture.draw(entities, machines, 5, 0, 6, 2))
      end)

      it("does not wind a column that feeds another column, whose output belt is the next column's input belt", function()
        local stages = {
          {machine_count = 4, machine = NAMES.machine, shape = shape},
          {machine_count = 4, machine = NAMES.machine, shape = shape},
        }

        local block = layout.chain_block(stages, NAMES, {product_belt = false})

        assert.are.same({"}^", "+^", ".^"}, picture.draw(block.entities, machines, 5, 0, 6, 2)) -- two columns of equal length: the belt runs north
      end)

      it("passes the validator for an even and an odd number of machines, every inserter fed, emptied and powered", function()
        local catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

        assert.are.same({}, validator.validate(layout.build(4, NAMES, shape), catalog))
        assert.are.same({}, validator.validate(layout.build(5, NAMES, shape), catalog))
      end)

      describe("which lane each inserter fills, found by making a different thing in every machine", function()
        -- The machines of the column are renamed one by one so that each makes its own product. When two machines whose
        -- inserters share a lane make different things, the tracer reports a lane that carries both.
        local function lane_problems(count, makes)
          local entities = layout.build(count, NAMES, shape)
          local machine_options, index = {}, 0
          for _, entity in ipairs(entities) do
            if entity.name == NAMES.machine then
              index = index + 1
              entity.name = "machine-" .. index
              machine_options[entity.name] = {size = 3, eats = {}, makes = makes[index]}
            end
          end
          local problems = {}
          for _, problem in ipairs(tracer.problems(entities, {machines = machine_options, raw = {}, product = "nothing"})) do
            if problem:find("lane", 1, true) then
              problems[#problems + 1] = problem
            end
          end
          return problems
        end

        it("fills the outer lane from the first and the third machine and the inner lane from the second and the fourth", function()
          assert.are.same({}, lane_problems(4, {"outer", "inner", "outer", "inner"}))
        end)

        it("reports two different things on one lane, as when the first two machines are made to fill the same one", function()
          assert.is_true(#lane_problems(4, {"outer", "outer", "inner", "inner"}) > 0)
        end)

        it("goes on alternating, outer, inner, outer, inner, ..., for eight machines", function()
          assert.are.same({}, lane_problems(8, {"o", "i", "o", "i", "o", "i", "o", "i"}))
        end)

        it("alternates for five machines too, which end with a pair after the hop back to the outer column", function()
          assert.are.same({}, lane_problems(5, {"o", "i", "o", "i", "o"}))
        end)
      end)
    end)

    it("refuses a shape that wants fast inserters when the layout is not given their name", function()
      local shape = {machine_size = 2, input_inserters = 1, input_tier = "fast", output_inserters = 1}

      assert.has_error(function() layout.build(1, names_without_fast_inserter(), shape) end)
    end)

    describe("how many inserters a side may have", function()
      it("is one fewer than the machine is tall for the input side, plain or fast, which leaves a tile for a pole", function()
        assert.are.same({1, 2}, {layout.max_input_inserters(2), layout.max_input_inserters(3)})
      end)

      it("is at most the two that the winding belt serves for the output side, plain or fast", function()
        assert.are.same({1, 2}, {layout.max_output_inserters(2), layout.max_output_inserters(3)})
      end)
    end)
  end)

  describe("the recipe of the machines", function()
    local shape = {machine_size = 3, input_inserters = 1, output_inserters = 1}

    local function names_with(recipe)
      return {
        machine = "assembling-machine-1", belt = NAMES.belt, inserter = NAMES.inserter, pole = NAMES.pole,
        pole_supply_distance = NAMES.pole_supply_distance, pole_wire_distance = NAMES.pole_wire_distance, recipe = recipe,
      }
    end

    local function recipes_of(entities, machine_name)
      local recipes = {}
      for _, entity in ipairs(entities_named(entities, machine_name)) do
        recipes[#recipes + 1] = entity.recipe or "none"
      end
      return recipes
    end

    it("sets the recipe named in the names on every machine of a column", function()
      local entities = layout.build(3, names_with("iron-gear-wheel"), shape)

      assert.are.same({"iron-gear-wheel", "iron-gear-wheel", "iron-gear-wheel"}, recipes_of(entities, "assembling-machine-1"))
    end)

    it("sets no recipe when none is named, as for a furnace, which picks its own", function()
      local entities = layout.build(2, names_with(nil), shape)

      assert.are.same({"none", "none"}, recipes_of(entities, "assembling-machine-1"))
    end)

    it("sets the recipe of each column of a chain from its own stage", function()
      local entities = layout.build_chain({
        {machine_count = 2, machine = "stone-furnace", shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}},
        {machine_count = 1, machine = "assembling-machine-1", recipe = "iron-gear-wheel", shape = shape},
      }, NAMES)

      assert.are.same({"none", "none"}, recipes_of(entities, "stone-furnace"))
      assert.are.same({"iron-gear-wheel"}, recipes_of(entities, "assembling-machine-1"))
    end)
  end)

  describe("built with the medium electric pole", function()
    -- A medium pole powers three tiles away from its own where a small one powers two, so one pole beside the first
    -- machine reaches the inserters of the next ones: three furnaces, or both machines of a pair of 3x3 machines.
    local MEDIUM = builders.medium_pole_names()
    local furnace_shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
    local assembler_shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}

    -- The tiles of the poles of the entities, in the order they were added.
    local function pole_tiles(entities, names)
      local tiles = {}
      for _, pole in ipairs(entities_named(entities, names.pole)) do
        local tile = grid.top_left_tile(pole.position)
        tiles[#tiles + 1] = {tile.x, tile.y}
      end
      return tiles
    end

    it("lets three furnaces share the pole on each side, under the first one's inserter", function()
      local entities = layout.build(3, MEDIUM, furnace_shape)

      assert.are.same({{1, 1}, {4, 1}}, pole_tiles(entities, MEDIUM))
    end)

    it("gives the fourth furnace a pole above its inserter, which the first pole is too far from", function()
      local entities = layout.build(4, MEDIUM, furnace_shape)

      assert.are.same({{1, 1}, {4, 1}, {1, 6}, {4, 6}}, pole_tiles(entities, MEDIUM))
    end)

    it("lets two 3x3 machines with two inserters on each side share the pole on each side, under the first one's inserters", function()
      local entities = layout.build(2, MEDIUM, assembler_shape)

      assert.are.same({{1, 2}, {5, 2}}, pole_tiles(entities, MEDIUM))
    end)

    it("takes a pole for each of the two machines with small poles, whose two tiles do not reach the second one's inserters", function()
      local entities = layout.build(2, NAMES, assembler_shape)

      assert.are.same({{1, 2}, {5, 2}, {1, 3}, {5, 3}}, pole_tiles(entities, NAMES))
    end)

    local column_shapes = {
      {label = "2x2 machines fed and emptied by one inserter", machine = NAMES.machine, shape = furnace_shape},
      {label = "2x2 machines separated by pole rows", machine = NAMES.machine, shape = {machine_size = 2, input_inserters = 2, output_inserters = 1}},
      {label = "3x3 machines fed and emptied by two inserters", machine = "assembling-machine-1", shape = assembler_shape},
      {label = "3x3 machines fed by one inserter and emptied by one", machine = "assembling-machine-1", shape = {machine_size = 3, input_inserters = 1, output_inserters = 1}},
      {label = "3x3 machines separated by pole rows", machine = "assembling-machine-1", shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}},
    }

    local function medium_catalog()
      local catalog = builders.a_catalog{}
      catalog[NAMES.machine] = {kind = "machine", width = 2, height = 2, needs_power = true}
      catalog["assembling-machine-1"] = {kind = "machine", width = 3, height = 3, needs_power = true}
      return catalog
    end

    for _, column in ipairs(column_shapes) do
      for _, machine_count in ipairs({1, 2, 3, 4, 5, 7, 24}) do
        it("powers every machine and inserter of " .. machine_count .. " " .. column.label .. ", the poles in one network", function()
          local entities = layout.build_chain({{machine_count = machine_count, machine = column.machine, shape = column.shape}}, MEDIUM)

          assert.are.same({}, validator.validate(entities, medium_catalog()))
        end)
      end
    end

    for _, first in ipairs(column_shapes) do
      for _, second in ipairs(column_shapes) do
        for _, counts in ipairs({{1, 1}, {3, 1}, {1, 4}, {7, 3}}) do
          it("passes the validator when " .. first.label .. " feed " .. second.label .. ", " .. counts[1] .. " and " .. counts[2] .. " machines", function()
            local entities = layout.build_chain({
              {machine_count = counts[1], machine = first.machine, shape = first.shape},
              {machine_count = counts[2], machine = second.machine, shape = second.shape},
            }, MEDIUM)

            assert.are.same({}, validator.validate(entities, medium_catalog()))
          end)
        end
      end
    end
  end)
end)
