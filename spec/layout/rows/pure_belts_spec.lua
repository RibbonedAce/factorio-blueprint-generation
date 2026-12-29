-- spec/layout/rows/pure_belts_spec.lua
-- The design with one belt of each material (scripts/layout/rows/pure_belts.lua). The trees are in spec/support/rows_helpers.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local picture = require("spec.support.picture")
local rows = require("scripts.layout.rows")
local tracer = require("spec.support.belt_tracer")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.rows_helpers")

local NAMES = builders.NAMES
local north, east, south = defines.direction.north, defines.direction.east, defines.direction.south
local build_pure = helpers.build_pure
local furnaces = helpers.furnaces
local crowded_furnaces = helpers.crowded_furnaces
local wood_supplier = helpers.wood_supplier
local assemblers = helpers.assemblers
local tile_of = helpers.tile_of
local named_entity_at = helpers.named_entity_at
local belts_in = helpers.belts_in

describe("rows", function()
  describe("the design that brings in one belt of each material", function()
    -- Every chain and every raw column is fed by a belt that comes down from a trunk along the top (see scripts/layout/inputs/inputs.lua),
    -- so the columns start under that band, from column 4 + 4 for each bus. The pictures draw the furnaces as i (iron)
    -- and c (copper), the cable assemblers as O, the circuit assemblers as E and the pole assemblers as P.
    local GLYPHS = {
      ["iron-furnace"] = {size = 2, glyph = "i"}, ["copper-furnace"] = {size = 2, glyph = "c"},
      ["cable-assembler"] = {size = 3, glyph = "O"}, ["circuit-assembler"] = {size = 3, glyph = "E"},
      ["pole-assembler"] = {size = 3, glyph = "P"}, ["steel-furnace"] = {size = 2, glyph = "s"}, ["chest-assembler"] = {size = 3, glyph = "T"},
    }

    local function drawn(entities, first_column, first_row, last_column, last_row)
      return picture.draw(entities, GLYPHS, first_column, first_row, last_column, last_row)
    end

    describe("a single chain", function()
      -- Two iron furnaces. The ore and the coal come in along rows 0 and 2, meet in the mixer in column 1 and ride
      -- the trunk in row 1 to column 4, where the belt of raw items of the chain starts (x from 0).
      --
      --      0123456789
      --   0 |>v........|
      --   1 |.>>>v.....|
      --   2 |>^..v.....|
      --   3 |....v}ii}v|
      --   4 |....v+ii+v|
      --   5 |....v.ii.v|
      --   6 |....v}ii}v|
      local entities, inputs = build_pure(furnaces("iron-furnace", 2))

      it("brings the ore and the coal to the chain through a trunk, which a single chain gets too", function()
        assert.are.same({
          ">v........",
          ".>>>v.....",
          ">^..v.....",
          "....v}ii}v",
          "....v+ii+v",
          "....v.ii.v",
          "....v}ii}v",
        }, drawn(entities, 0, 0, 9, 6))
      end)

      it("brings in the ore and the coal from the west edge, each along the row of its feeder", function()
        assert.are.same({{x = 0, y = 0, item = "iron-ore"}, {x = 0, y = 2, item = "coal"}}, inputs)
      end)

      it("numbers every entity once", function()
        assert.has_consecutive_numbers(entities)
      end)
    end)

    describe("a chain whose first column has a row of poles above its furnaces", function()
      -- The belt of the chain starts one row lower than the column (its first furnace has an inserter on both of its input
      -- tiles, so the poles stand above it), and the belt that comes down from the trunk ends in the row of the poles,
      -- which is the first row of the column.
      --
      --      0123456789
      --   0 |>v........|
      --   1 |.>>>v.....|
      --   2 |>^..v+..+.|
      --   3 |....v}ii}v|
      --   4 |....v}ii.v|
      local entities = build_pure(crowded_furnaces("iron-furnace", 1))

      it("starts the column in the row where the belt from the trunk ends, so that the belt of the chain follows it", function()
        assert.are.same({
          ">v........",
          ".>>>v.....",
          ">^..v+..+.",
          "....v}ii}v",
          "....v}ii.v",
        }, drawn(entities, 0, 0, 9, 4))
      end)
    end)

    describe("iron plates and cables to circuits", function()
      -- The coal feeds both trunks, so it is a bus (column 2); the copper trunk, whose chain is further east, is on top.
      -- Each chain starts right under the last tile of the belt that comes down to it, and the final column, which no
      -- trunk passes over, in the top row. The iron plates reach belt a (column 26) through the lane gadget (rows 9, 10).
      --
      --      012345678901234567890123456789012
      --   0 |>>v.......................^}EEE}v|
      --   1 |..v.......................^}EEE+v|
      --   2 |>(v.)v....................^+EEE.v|
      --   3 |..SS.>>>>>>>>>v...........^......|
      --   4 |..v>>^........v...........^......|
      --   5 |>(v.)v........v}cc}v}OOO}v^......|
      --   6 |..v..>>>v......+cc+.+OOO}v^......|
      --   7 |..>>>^..v............OOO+>^......|
      --   8 |........v}ii}v............^......|
      --   9 |.........+ii+v>>>>>>>>>>>>^......|
      --  10 |.............>>^.................|
      local iron = furnaces("iron-furnace", 1)
      local cables = assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)})
      local entities, inputs = build_pure(assemblers("circuit-assembler", 1, 2, 1, {iron, cables}))

      it("draws the band above the chains", function()
        assert.are.same({
          ">>v.............",
          "..v.............",
          ">(v.)v..........",
          "..SS.>>>>>>>>>v.",
          "..v>>^........v.",
          ">(v.)v........v}",
          "..v..>>>v......+",
          "..>>>^..v.......",
        }, drawn(entities, 0, 0, 15, 7))
      end)

      it("stands the columns side by side after the band, the iron furnace first", function()
        assert.is_not_nil(named_entity_at(entities, "iron-furnace", 10, 8, 2))
        assert.is_not_nil(named_entity_at(entities, "copper-furnace", 16, 5, 2))
        assert.is_not_nil(named_entity_at(entities, "cable-assembler", 21, 5, 3))
        assert.is_not_nil(named_entity_at(entities, "circuit-assembler", 28, 0, 3))
      end)

      it("brings in the coal, the copper ore and the iron ore from the top down", function()
        assert.are.same({
          {x = 0, y = 0, item = "coal"},
          {x = 0, y = 2, item = "copper-ore"},
          {x = 0, y = 5, item = "iron-ore"},
        }, inputs)
      end)

      it("numbers every entity once", function()
        assert.has_consecutive_numbers(entities)
      end)
    end)

    describe("wood next to cables, wood first", function()
      -- Wood is a trunk of its own with one item (row 4, under the copper trunk in row 1): no mixer, the belt that
      -- comes in at the west edge runs straight to column 5, where the raw column of the wood goes down.
      --
      --      0123456
      --   0 |>v.....
      --   1 |.>>>>>v
      --   2 |>^....v
      --   3 |......v
      --   4 |>>>>>v.
      local copper = furnaces("copper-furnace", 1)
      local cables = assemblers("cable-assembler", 1, 1, 2, {copper})
      local entities, inputs = build_pure(assemblers("pole-assembler", 1, 2, 1, {wood_supplier(), cables}))

      it("runs the belt of wood straight to its column, with no mixer", function()
        assert.are.same({
          ">v.....",
          ".>>>>>v",
          ">^....v",
          "......v",
          ">>>>>v.",
        }, drawn(entities, 0, 0, 6, 4))
      end)

      it("brings the wood in along the row of its trunk", function()
        assert.are.same({
          {x = 0, y = 0, item = "copper-ore"},
          {x = 0, y = 2, item = "coal"},
          {x = 0, y = 4, item = "wood"},
        }, inputs)
      end)
    end)

    describe("a final column shorter than the chains that hang under the band", function()
      -- The pole assembler is 3 rows tall and the cables chain hangs from its trunk, so the nearest poles of the
      -- two are further apart than a wire reaches. A pole on a free tile between them, (19, 4), wires them.
      local cables = assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)})
      local entities = build_pure(assemblers("pole-assembler", 1, 2, 1, {cables, wood_supplier()}))
      local bridge = entities[#entities]

      it("adds a pole after the other entities, on a free tile between the columns", function()
        assert.are.same({NAMES.pole, 19, 4}, {bridge.name, tile_of(bridge, 1).x, tile_of(bridge, 1).y})
      end)

      it("powers every machine", function()
        local catalog = builders.a_catalog{pole_supply_radius = 2.5, pole_wire_reach = 7.5}
        catalog["cable-assembler"] = {kind = "machine", width = 3, height = 3, needs_power = true}
        catalog["pole-assembler"] = {kind = "machine", width = 3, height = 3, needs_power = true}
        catalog["copper-furnace"] = {kind = "machine", width = 2, height = 2, needs_power = false}

        assert.are.same({}, validator.validate(entities, catalog))
      end)
    end)

    describe("the same blueprint with medium poles", function()
      -- The wire of a medium pole holds 9 tiles, 8.5 of them used, so the nearest poles of the two are within reach and
      -- no pole between them is needed.
      local medium = builders.medium_pole_names()
      local cables = assemblers("cable-assembler", 1, 1, 2, {furnaces("copper-furnace", 1)})
      local entities = build_pure(assemblers("pole-assembler", 1, 2, 1, {cables, wood_supplier()}), medium)

      it("adds no pole between the columns", function()
        assert.is_nil(named_entity_at(entities, medium.pole, 19, 4, 1)) -- where the small poles need one
      end)

      it("powers every machine and wires the poles into one network", function()
        local catalog = builders.a_catalog{}
        catalog["cable-assembler"] = {kind = "machine", width = 3, height = 3, needs_power = true}
        catalog["pole-assembler"] = {kind = "machine", width = 3, height = 3, needs_power = true}
        catalog["copper-furnace"] = {kind = "machine", width = 2, height = 2, needs_power = false}

        assert.are.same({}, validator.validate(entities, catalog))
      end)
    end)

    describe("a furnace that eats the plates another makes and burns fuel", function()
      -- Steel chests: iron furnaces (i) make plates, steel furnaces (s) smelt them, a chest assembler (T) eats the steel.
      -- The coal feeds the iron furnaces through their trunk and the steel furnaces through a trunk of its own (row 3): it
      -- comes down column 12, beside the output inserters of the iron furnaces, turns east in row 7 into the tile above the
      -- head of the belt between the two columns (column 13) and side-loads it, with a stub behind that tile (row 6).
      --
      --      11 12 13 14   (columns)
      --   6 |.  v  v  . |
      --   7 |.  >  v  . |
      --   8 |i  }  v  } |
      local steel_furnace = {
        machine_count = 1, machine = "steel-furnace", shape = {machine_size = 2, input_inserters = 1, output_inserters = 1},
        suppliers = {furnaces("iron-furnace", 1)}, fuel_feed = {items = {{name = "coal", amount = 2}}},
      }
      local entities, inputs = build_pure(assemblers("chest-assembler", 1, 1, 1, {steel_furnace}))

      it("brings the fuel down beside the iron furnaces and side-loads the head of the belt to the steel furnaces", function()
        assert.are.same({".vv.", ".>v.", "i}v}"}, drawn(entities, 11, 6, 14, 8))
      end)

      it("runs the belt between the iron furnaces and the steel furnaces south from its head", function()
        assert.are.equal(south, named_entity_at(entities, NAMES.belt, 13, 8, 1).direction)
      end)

      it("brings in the coal and the iron ore, the coal for both kinds of furnace on one belt", function()
        assert.are.same({{x = 0, y = 0, item = "coal"}, {x = 0, y = 5, item = "iron-ore"}}, inputs)
      end)
    end)

    describe("a chain pushed down by the fuel of its steel furnace", function()
      -- Two chains of iron furnaces and steel furnaces feed one assembler. The second chain's fuel comes down below the
      -- trunk of its iron ore, so its first belt tile (row 9) is lower than right under the end of the belt that comes
      -- down to it (row 7, the splitter's output in row 6 is a tile to the west). The tile between, in row 8, is a belt too.
      --
      --      7 8   (columns)
      --   6 |S >|
      --   7 |. v|
      --   8 |. v|   <- the tile between
      --   9 |. v|   <- the first tile of the chain's own belt
      local root = assemblers("final-assembler", 1, 2, 1, {
        {
          machine_count = 1, machine = "steel-furnace", shape = {machine_size = 2, input_inserters = 1, output_inserters = 1},
          suppliers = {furnaces("iron-furnace", 1)}, fuel_feed = {items = {{name = "coal", amount = 2}}},
        },
        {
          machine_count = 1, machine = "steel-furnace", shape = {machine_size = 2, input_inserters = 1, output_inserters = 1},
          suppliers = {furnaces("iron-furnace", 1)}, fuel_feed = {items = {{name = "coal", amount = 2}}},
        },
      })
      local entities = build_pure(root)

      it("runs the belt down every row between the end of the descent and its own first tile", function()
        assert.are.same({"8,7 " .. south, "8,8 " .. south, "8,9 " .. south}, belts_in(entities, 8, 7, 8, 9))
      end)
    end)

    describe("a chain whose first column is built wide: a second belt comes down beside the first", function()
      -- Four iron furnaces built wide (i) and a gear assembler (G): the ore comes down on two belts, the one beside the
      -- furnaces (column 9) with the ore on one lane and the coal on the other, the second (column 8) with the ore on both;
      -- in the furnaces' rows they are woven (n u the entrance and the exit of the hop of the first belt under the second's
      -- detour; see `layout.lua`).
      -- The mixed belt comes from the trunk in row 3, the pure one from the trunk of its own in row 6, which ends in column
      -- 8: so the mixed belt passes it. The belt between the columns runs north (the furnaces are the longer column) and
      -- winds, so that the plates ride both its lanes (x from 0, the belts that come in from the west edge: the coal in
      -- row 4, the ore in row 0).
      --
      --      0123456789012345678901
      --   0 |>>v...................|
      --   1 |..SS..................|
      --   2 |..v>>v................|
      --   3 |..v..>>>>v............|
      --   4 |>(v.)^...v............|
      --   5 |..v......v............|
      --   6 |..>>>>>>vv............|
      --   7 |........vv............|
      --   8 |........vn}ii}>^}GGG}v|
      --   9 |........>v}ii+.^}GGG+v|
      --  10 |........v<}ii.>^.GGG.v|
      --  11 |........vu}ii}^<......|
      --  12 |........vn}ii}>^......|
      --  13 |........>v}ii+.^......|
      --  14 |........v<}ii..^......|
      --  15 |........vu}ii}>^......|
      --  16 |..............^.......|
      local MEDIUM = builders.medium_pole_names()
      local WIDE_SHAPE = {
        machine_size = 2, input_inserters = 2, output_inserters = 1,
        output_paired = true, powered_from_output = true, second_input_belt = true,
      }
      local function wide_furnaces(count)
        return {
          machine_count = count, load = count, machine = "iron-furnace", shape = WIDE_SHAPE, suppliers = {},
          feed = {items = {{name = "iron-ore", amount = 300}, {name = "coal", amount = 20}}},
          second_feed = {items = {{name = "iron-ore", amount = 100}}},
        }
      end
      local glyphs = {["iron-furnace"] = {size = 2, glyph = "i"}, ["gear-assembler"] = {size = 3, glyph = "G"}}
      local root = assemblers("gear-assembler", 1, 2, 1, {wide_furnaces(4)})
      local entities, inputs = build_pure(root, MEDIUM)

      it("brings the ore and the coal down on two belts side by side, and winds the belt between the columns north", function()
        assert.are.same({
          ">>v...................",
          "..SS..................",
          "..v>>v................",
          "..v..>>>>v............",
          ">(v.)^...v............",
          "..v......v............",
          "..>>>>>>vv............",
          "........vv............",
          "........vn}ii}>^}GGG}v",
          "........>v}ii+.^}GGG+v",
          "........v<}ii.>^.GGG.v",
          "........vu}ii}^<......",
          "........vn}ii}>^......",
          "........>v}ii+.^......",
          "........v<}ii..^......",
          "........vu}ii}>^......",
          "..............^.......",
        }, picture.draw(entities, glyphs, 0, 0, 21, 16))
      end)

      it("brings in the coal and the ore from the west edge, each along the row of its feeder", function()
        assert.are.same({{x = 0, y = 0, item = "iron-ore"}, {x = 0, y = 4, item = "coal"}}, inputs)
      end)

      it("keeps the ore of the second belt on both lanes and the ore and the coal of the first on one each", function()
        local lanes_a = tracer.lanes_at(entities, {machines = {}, raw = {}, product = "x", supplies = inputs, underground_reach = 5}, 9, 12)
        local lanes_b = tracer.lanes_at(entities, {machines = {}, raw = {}, product = "x", supplies = inputs, underground_reach = 5}, 8, 12)

        assert.are.same({{left = {["iron-ore"] = true}, right = {coal = true}}, {left = {["iron-ore"] = true}, right = {["iron-ore"] = true}}}, {lanes_a, lanes_b})
      end)

      it("passes the tracer: each belt holds what the inserters that take from it need, and the plates reach the assembler", function()
        local machines = {
          ["iron-furnace"] = {size = 2, eats = {"iron-ore"}, makes = "iron-plate"},
          ["gear-assembler"] = {size = 3, eats = {"iron-plate"}, makes = "gear"},
        }

        local problems = tracer.problems(entities, {
          machines = machines, raw = {["iron-furnace"] = true}, product = "gear", supplies = inputs, underground_reach = 5,
          raw_lanes = {["iron-furnace"] = {"iron-ore", "coal"}}, raw_second_lanes = {["iron-furnace"] = {"iron-ore"}},
        })

        assert.are.same({}, problems)
      end)

      it("powers every machine and inserter", function()
        local catalog = builders.a_catalog{}
        catalog["iron-furnace"] = {kind = "machine", width = 2, height = 2, needs_power = true}
        catalog["gear-assembler"] = {kind = "machine", width = 3, height = 3, needs_power = true}

        assert.are.same({}, validator.validate(entities, catalog))
      end)

      it("numbers every entity once", function()
        assert.has_consecutive_numbers(entities)
      end)

      it("refuses it in the original design, whether the column stands alone or beside another", function()
        local message = "rows: the original design cannot bring the second input belt of a column built wide"

        assert.has_error(function() rows.build(wide_furnaces(4), MEDIUM) end, message)
        assert.has_error(function() rows.build(root, MEDIUM) end, message)
      end)
    end)

    describe("a chain built wide whose ore needs a trunk of its own", function()
      -- Ten furnaces; the winding belt now runs south, since the assemblers (three, beside the furnaces' first rows) and
      -- their column are not longer: with more assemblers than furnaces, the belt runs south to their last row.
      local MEDIUM = builders.medium_pole_names()
      local WIDE_SHAPE = {
        machine_size = 2, input_inserters = 2, output_inserters = 1,
        output_paired = true, powered_from_output = true, second_input_belt = true,
      }
      local wide = {
        machine_count = 4, load = 4, machine = "iron-furnace", shape = WIDE_SHAPE, suppliers = {},
        feed = {items = {{name = "iron-ore", amount = 300}, {name = "coal", amount = 20}}},
        second_feed = {items = {{name = "iron-ore", amount = 100}}},
      }

      -- What the validator and the tracer find wrong with the blueprint of the furnaces and the gear assemblers.
      local function problems_of(entities, inputs)
        local catalog = builders.a_catalog{}
        catalog["iron-furnace"] = {kind = "machine", width = 2, height = 2, needs_power = true}
        catalog["gear-assembler"] = {kind = "machine", width = 3, height = 3, needs_power = true}
        local machines = {
          ["iron-furnace"] = {size = 2, eats = {"iron-ore"}, makes = "iron-plate"},
          ["gear-assembler"] = {size = 3, eats = {"iron-plate"}, makes = "gear"},
        }

        local problems = validator.validate(entities, catalog)
        for _, problem in ipairs(tracer.problems(entities, {
          machines = machines, raw = {["iron-furnace"] = true}, product = "gear", supplies = inputs, underground_reach = 5,
          raw_lanes = {["iron-furnace"] = {"iron-ore", "coal"}}, raw_second_lanes = {["iron-furnace"] = {"iron-ore"}},
        })) do
          problems[#problems + 1] = problem
        end
        return problems
      end

      it("runs the winding belt south when the assemblers are the longer column, and the validator and tracer pass", function()
        local entities, inputs = build_pure(assemblers("gear-assembler", 6, 2, 1, {wide}), MEDIUM)

        assert.are.same({}, problems_of(entities, inputs))
      end)

      it("brings both belts down to a chain that stands a row lower, because its assemblers take rows of poles, and the validator and tracer pass", function()
        local entities, inputs = build_pure(assemblers("gear-assembler", 6, 3, 1, {wide}), MEDIUM) -- three inserters fill the side

        assert.are.same({}, problems_of(entities, inputs))
      end)
    end)

    describe("iron furnaces and steel furnaces built wide, the steel furnaces with a belt of fuel of their own", function()
      -- Four iron furnaces (i) built wide, four steel furnaces (s) after them and a chest assembler (T). The coal for the
      -- steel furnaces comes down from its trunk straight into the column beside their inserters, where the belt of fuel
      -- goes under, and the plates of the iron furnaces' winding belt detour through that column.
      local MEDIUM = builders.medium_pole_names()
      local iron = {
        machine_count = 4, load = 4, machine = "iron-furnace", suppliers = {},
        shape = {machine_size = 2, input_inserters = 2, output_inserters = 1, output_paired = true, powered_from_output = true, second_input_belt = true},
        feed = {items = {{name = "iron-ore", amount = 300}, {name = "coal", amount = 20}}},
        second_feed = {items = {{name = "iron-ore", amount = 100}}},
      }
      local steel = {
        machine_count = 4, load = 4, machine = "steel-furnace", suppliers = {iron},
        shape = {machine_size = 2, input_inserters = 2, output_inserters = 1, output_paired = true, powered_from_output = true, fuel_belt = true},
        fuel_feed = {items = {{name = "coal", amount = 5}}},
      }
      local entities, inputs = build_pure(assemblers("chest-assembler", 1, 1, 1, {steel}), MEDIUM)
      local glyphs = {["iron-furnace"] = {size = 2, glyph = "i"}, ["steel-furnace"] = {size = 2, glyph = "s"}, ["chest-assembler"] = {size = 3, glyph = "T"}}

      it("brings the coal down straight into the entrance of the belt of fuel, which is woven with the winding belt of plates", function()
        -- The coal comes down column 20 from its trunk (row 4), the iron ore down columns 12 and 13 from theirs (rows 10 and 7).
        -- The steel furnaces start one furnace lower (row 14), the belt of their steel runs north up to the assembler's first row.
        assert.are.same({
          ">>>>>>v...........................",
          ">>v...v...........................",
          "..v...v...........................",
          "..v...SS..........................",
          "..v...v>>>>>>>>>>>>>v.............",
          "..SS..v.............v.............",
          "..v>>(v.)v..........v.............",
          "..v...v..>>>>v......v.............",
          "..v...>>>^...v......v.............",
          "..v..........v......v.............",
          "..>>>>>>>>>>vv......v.............",
          "............vv....v.v.............",
          "............vn}ii}>vn.....^}TTT}v.",
          "............>v}ii+.>v.....^.TTT+v.",
          "............v<}ii..v<}ss}>^.TTT.v.",
          "............vu}ii}>vu}ss+.^.......",
          "............vn}ii}v<n}ss.>^.......",
          "............>v}ii+>>v}ss}^<.......",
          "............v<}ii..v<}ss}>^.......",
          "............vu}ii}>vu}ss+.^.......",
          "...................vn}ss..^.......",
          "...................>v}ss}>^.......",
          ".........................^........",
          "....................u.............",
          "..................................",
        }, picture.draw(entities, glyphs, 0, 0, 33, 24))
      end)

      it("passes the validator and the tracer: the steel furnaces see the plates and the coal, the iron furnaces the ore", function()
        local catalog = builders.a_catalog{}
        catalog["iron-furnace"] = {kind = "machine", width = 2, height = 2, needs_power = true}
        catalog["steel-furnace"] = {kind = "machine", width = 2, height = 2, needs_power = true}
        catalog["chest-assembler"] = {kind = "machine", width = 3, height = 3, needs_power = true}
        local machines = {
          ["iron-furnace"] = {size = 2, eats = {"iron-ore"}, makes = "iron-plate"},
          ["steel-furnace"] = {size = 2, eats = {"iron-plate", "coal"}, makes = "steel-plate"},
          ["chest-assembler"] = {size = 3, eats = {"steel-plate"}, makes = "chest"},
        }

        local problems = validator.validate(entities, catalog)
        for _, problem in ipairs(tracer.problems(entities, {
          machines = machines, raw = {["iron-furnace"] = true}, product = "chest", supplies = inputs, underground_reach = 5,
          raw_lanes = {["iron-furnace"] = {"iron-ore", "coal"}}, raw_second_lanes = {["iron-furnace"] = {"iron-ore"}},
        })) do
          problems[#problems + 1] = problem
        end

        assert.are.same({}, problems)
      end)

      it("refuses it in the original design", function()
        assert.has_error(function() rows.build(assemblers("chest-assembler", 1, 1, 1, {steel}), MEDIUM) end,
          "rows: the original design cannot bring the second input belt of a column built wide")
      end)

    end)

    describe("more iron ore than one belt carries", function()
      -- Three columns of 22 furnaces take 440 ore a minute each. A trunk carries a lane of ore, 450 a minute, so each column
      -- gets a trunk of its own; a belt that comes in carries two lanes, 900, so one belt of iron ore feeds two of the
      -- trunks and the third has a belt of its own. The coal feeds all three.
      local entities, inputs = build_pure(assemblers("underground-assembler", 1, 2, 1, {
        furnaces("iron-furnace", 22),
        assemblers("belt-assembler", 1, 2, 2, {furnaces("iron-furnace", 22), assemblers("gear-assembler", 1, 2, 1, {furnaces("iron-furnace", 22)})}),
      }))

      local function items_of(supplies)
        local items = {}
        for index, supply in ipairs(supplies) do
          items[index] = supply.item
        end
        return items
      end

      it("brings in a second belt of iron ore", function()
        assert.are.same({"coal", "iron-ore", "iron-ore"}, items_of(inputs))
      end)

      it("numbers every entity once", function()
        assert.has_consecutive_numbers(entities)
      end)
    end)
  end)
end)
