-- spec/layout/builder_fluid_output_spec.lua
-- A column of machines that give a fluid by a pipe besides the item on their belt (the machine that empties a barrel gives its fluid back and the barrel),
-- which goes into chests at the end of the belt (scripts/layout/builder/fluid_output.lua). Positions are tiles, as in spec/layout_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.core.grid")
local picture = require("spec.support.picture")
local validator = require("spec.support.blueprint_validator")

local NAMES = builders.NAMES
local entities_named = builders.entities_named
local west, east = defines.direction.west, defines.direction.east

local MACHINES = {[NAMES.machine] = {size = 3, glyph = "M"}, ["wooden-chest"] = {size = 1, glyph = "C"}}

-- The shape of 3 x 3 machines with one input and one output inserter, a pipe at the middle row of the output side, and `unloaders` inserters that put the
-- item into chests.
local function shape_of(unloaders, changes)
  return builders.merged({
    machine_size = 3, input_inserters = 1, output_inserters = 1,
    fluid_output = {rows = {1}, unloaders = unloaders, unloader = NAMES.inserter, chest = "wooden-chest"},
  }, changes)
end

-- The catalog of the validator: the machine gives its fluid in the middle of the side opposite to the one it faces (the south side as it faces north).
local function catalog()
  local entries = builders.a_catalog{machine_size = 3, machine_needs_power = true}
  entries[NAMES.machine].fluid_connections = {output = {{x = 1, y = 3}}}
  entries["wooden-chest"] = {kind = "chest", width = 1, height = 1}
  entries[NAMES.bulk_inserter] = entries[NAMES.inserter]
  return entries
end

-- What the validator finds wrong with the column.
local function problems_of(machines, shape, names)
  return validator.validate(layout.build(machines, names or NAMES, shape), catalog())
end

describe("layout", function()
  describe("a column of machines that give a fluid", function()
    it("draws the pipe beside each machine, under the belt to the end that opens east to the trunk, and the chest of the item below the belt", function()
      assert.are.same({
        "v}MMM}v.....",
        "v+MMMwve=...",
        "v.MMM+v.=...",
        "v.MMM+v.=...",
        "v+MMMwve=...",
        "v}MMM}v.....",
        "......v}C...",
        "......v}C...",
        ".....+}.....",
        "......C.....",
        "............",
      }, picture.draw(layout.build(2, NAMES, shape_of(3)), MACHINES, 0, 0, 11, 10))
    end)

    it("leaves the middle tile of the output side to the pipe: the pole stands in the row of the machine its inserter is not in", function()
      assert.are.same({
        "v}MMM}v.....",
        "v+MMMwve=...",
        "v.MMM+v.=...",
        "v.MMM+v.=...",
        "v+MMMwve=...",
        "v}MMM}v.=...",
        "v}MMM}v.=...",
        "..MMMwve=...",
        "..MMM+v.....",
        "......v}C...",
        ".....+}.....",
        "......C.....",
      }, picture.draw(layout.build(3, NAMES, shape_of(2)), MACHINES, 0, 0, 11, 11))
    end)

    it("has the unloaders under the belt that winds, in the outer column of it", function()
      assert.are.same({
        "v}MMM}>v.....",
        "v+MMMw.ve=...",
        "v.MMM+.v.=...",
        "v.MMM+.v.=...",
        "v+MMMw.ve=...",
        "v}MMM}>v.....",
        ".......v}C...",
        "......+}.....",
        ".......C.....",
      }, picture.draw(layout.build(2, NAMES, shape_of(2, {output_tier = "bulk"})), MACHINES, 0, 0, 12, 8))
    end)

    it("faces the machines west, where the connection of what they give is in the middle of the side the output inserters are on", function()
      for _, machine in ipairs(entities_named(layout.build(3, NAMES, shape_of(1)), NAMES.machine)) do
        assert.are.equal(west, machine.direction)
      end
    end)

    it("starts an underground pipe in the middle row of every machine, facing the machine, and ends it east of the belt facing east", function()
      local entities = layout.build(3, NAMES, shape_of(1))

      local tiles = {}
      for _, pipe in ipairs(entities_named(entities, NAMES.pipe_to_ground)) do
        local tile = grid.top_left_tile(pipe.position)
        tiles[#tiles + 1] = {tile.x, tile.y, pipe.direction}
      end
      table.sort(tiles, function(first, second) return first[2] < second[2] or first[2] == second[2] and first[1] < second[1] end)
      assert.are.same({{5, 1, west}, {7, 1, east}, {5, 4, west}, {7, 4, east}, {5, 7, west}, {7, 7, east}}, tiles)
    end)

    it("has a trunk of pipes beside the ends, from the first to the last connection", function()
      local rows = {}
      for _, pipe in ipairs(entities_named(layout.build(3, NAMES, shape_of(1)), NAMES.pipe)) do
        local tile = grid.top_left_tile(pipe.position)
        assert.are.equal(8, tile.x)
        rows[#rows + 1] = tile.y
      end
      table.sort(rows)
      assert.are.same({1, 2, 3, 4, 5, 6, 7}, rows)
    end)

    it("has a chest for each unloader but the last, east of the belt, and the last below the end of it", function()
      local entities = layout.build(2, NAMES, shape_of(3))

      local chests = {}
      for _, chest in ipairs(entities_named(entities, "wooden-chest")) do
        local tile = grid.top_left_tile(chest.position)
        chests[#chests + 1] = {tile.x, tile.y}
      end
      table.sort(chests, function(first, second) return first[2] < second[2] end)
      assert.are.same({{8, 6}, {8, 7}, {6, 9}}, chests)
    end)

    it("passes the validator for one to seven machines, with a small and a medium pole, a plain belt and a belt that winds", function()
      for machines = 1, 7 do
        for _, names in ipairs({NAMES, builders.medium_pole_names()}) do
          for _, changes in ipairs({{}, {output_tier = "bulk"}}) do
            assert.are.same({}, problems_of(machines, shape_of(2, changes), names), machines .. " machines, " .. names.pole .. ", " .. tostring(changes.output_tier))
          end
        end
      end
    end)

    it("passes the validator with as many unloaders as it takes", function()
      for _, unloaders in ipairs({1, 2, 5, 13}) do
        assert.are.same({}, problems_of(4, shape_of(unloaders)), unloaders .. " unloaders")
      end
    end)

    it("passes the validator with a beacon between the two machines of each pair, whose rows have no pipe of the machines", function()
      for machines = 2, 7 do
        local shape = shape_of(2, {beacon = {name = "beacon", modules = {}}})

        assert.are.same({}, problems_of(machines, shape), machines .. " machines")
        assert.are.same({}, problems_of(machines, shape, builders.medium_pole_names()), machines .. " machines, medium pole")
      end
    end)

    it("wires the poles of the unloaders to the poles of the machines", function()
      local entities = layout.build(3, NAMES, shape_of(9))

      local poles = entities_named(entities, NAMES.pole)
      local by_number = {}
      for _, pole in ipairs(poles) do
        by_number[pole.entity_number] = pole
      end
      for _, pole in ipairs(poles) do
        for _, wire in ipairs(pole.wires or {}) do
          local to = by_number[wire[3]]
          assert.is_true(math.sqrt((pole.position.x - to.position.x) ^ 2 + (pole.position.y - to.position.y) ^ 2) <= 7.5)
        end
      end
      assert.are.same({}, validator.validate(entities, catalog()))
    end)

    for _, case in ipairs({
      {what = "2 x 2 machines", changes = {machine_size = 2}},
      {what = "two output inserters", changes = {output_inserters = 2}},
      {what = "a split output", changes = {output_split = true}},
    }) do
      it("refuses " .. case.what, function()
        assert.has_error(function() layout.build(2, NAMES, shape_of(1, case.changes)) end)
      end)
    end
  end)
end)
