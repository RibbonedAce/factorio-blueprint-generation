-- spec/layout_spec.lua
-- What the furnace-column layout builds. Positions are TILES read off the diagram
-- at the top of scripts/layout.lua (the top-left tile an entity covers, y growing
-- down; see scripts/core/grid.lua): x = 0 input belt, 1 input inserters, 2 furnace
-- (covering columns 2 and 3), 4 output inserters, 5 output belt. Every furnace is
-- two tiles tall, so furnace number i (from 0) starts at y = 2i.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local validator = require("spec.support.blueprint_validator")
local helpers = require("spec.support.layout_helpers")

local NAMES = builders.NAMES
local entities_named = builders.entities_named
local count_named = builders.count_named
local name_at = helpers.name_at
local direction_at = helpers.direction_at
local tiles_of = helpers.tiles_of
local directions_of = helpers.directions_of

local function count_wires(entities)
  local total = 0
  for _, entity in ipairs(entities) do
    total = total + #(entity.wires or {})
  end
  return total
end

describe("layout", function()
  describe("how many of each thing", function()
    it("builds one machine for each machine asked for", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(3, NAMES, shape)

      assert.are.equal(3, count_named(entities, NAMES.machine))
    end)

    it("builds as many belt tiles as the column needs, with the input belt ending at the last inserter", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(3, NAMES, shape)

      assert.are.equal(11, count_named(entities, NAMES.belt)) -- 3 furnaces x 2 rows = 6 output; the last inserter is in row 4, so 5 input
    end)

    it("builds one input and one output inserter per machine when each side needs one", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(3, NAMES, shape)

      assert.are.equal(6, count_named(entities, NAMES.inserter))
    end)

    it("builds a pole on each side when there is one machine", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(1, NAMES, shape)

      assert.are.equal(2, count_named(entities, NAMES.pole))
    end)

    it("lets two machines share their poles", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(2, NAMES, shape)

      assert.are.equal(2, count_named(entities, NAMES.pole))
    end)

    it("builds a new pair of poles when a third machine is added", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(3, NAMES, shape)

      assert.are.equal(4, count_named(entities, NAMES.pole))
    end)

    it("builds a pole pair for every second machine", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(5, NAMES, shape)

      assert.are.equal(6, count_named(entities, NAMES.pole))
    end)

    it("builds nothing beyond the machines, belts, inserters and poles", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(3, NAMES, shape)

      assert.are.equal(24, #entities) -- 3 furnaces + 11 belts + 6 inserters + 4 poles
    end)

    it("numbers the entities in order, one number each", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(1, NAMES, shape)

      local numbers = {}
      for _, entity in ipairs(entities) do
        numbers[#numbers + 1] = entity.entity_number
      end
      assert.are.same({1, 2, 3, 4, 5, 6, 7, 8}, numbers) -- 3 belts + furnace + 2 inserters + 2 poles
    end)
  end)

  describe("where things stand", function()
    it("lays the belts along the column, with the input belt ending at the last input inserter", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(2, NAMES, shape)

      local belts = entities_named(entities, NAMES.belt)

      assert.are.same({
        {x = 0, y = 0}, {x = 0, y = 1}, {x = 0, y = 2}, {x = 0, y = 3}, -- the second furnace's input inserter is in its bottom row, 3
        {x = 5, y = 0}, {x = 5, y = 1}, {x = 5, y = 2}, {x = 5, y = 3},
      }, tiles_of(belts))
    end)

    it("makes the input belt just long enough for the inserter when there is one machine", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(1, NAMES, shape)

      local belts = entities_named(entities, NAMES.belt)

      assert.are.same({
        {x = 0, y = 0},
        {x = 5, y = 0}, {x = 5, y = 1},
      }, tiles_of(belts))
    end)

    it("makes every belt run south", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(1, NAMES, shape)

      local belts = entities_named(entities, NAMES.belt)

      local south = defines.direction.south
      assert.are.same({south, south, south}, directions_of(belts))
    end)

    it("places the parts in order across the first machine's row, from the input belt to the output belt", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(1, NAMES, shape)

      assert.are.equal(NAMES.belt, name_at(entities, 0, 0))
      assert.are.equal(NAMES.inserter, name_at(entities, 1, 0))
      assert.are.equal(NAMES.machine, name_at(entities, 2, 0, 2))
      assert.are.equal(NAMES.inserter, name_at(entities, 4, 0))
      assert.are.equal(NAMES.belt, name_at(entities, 5, 0))
    end)

    it("stacks machines directly one below the next when more than one is built", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(2, NAMES, shape)

      assert.are.equal(NAMES.machine, name_at(entities, 2, 0, 2))
      assert.are.equal(NAMES.machine, name_at(entities, 2, 2, 2))
    end)

    it("makes inserters pick up from the input side and drop on the output side", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(1, NAMES, shape)

      local input_direction = direction_at(entities, 1, 0) -- picks up from the input belt, drops into the furnace
      local output_direction = direction_at(entities, 4, 0) -- picks up from the furnace, drops onto the output belt

      assert.are.equal(defines.direction.west, input_direction)
      assert.are.equal(defines.direction.west, output_direction)
    end)

    it("puts poles in the free tile beside the inserters, for every second machine", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(3, NAMES, shape)

      local poles = entities_named(entities, NAMES.pole)

      assert.are.same({
        {x = 1, y = 1}, {x = 4, y = 1}, -- under the first furnace's inserters (in row 0), which reach those of the second (in row 3)
        {x = 1, y = 5}, {x = 4, y = 5}, -- under the third furnace's inserters (in row 4)
      }, tiles_of(poles))
    end)

    it("puts the inserters of a pair of machines apart, the first machine's in its top row and the second's in its bottom row", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(3, NAMES, shape)

      local inserters = entities_named(entities, NAMES.inserter)
      assert.are.same({
        {x = 1, y = 0}, {x = 4, y = 0}, -- first furnace: rows 0 and 1
        {x = 1, y = 3}, {x = 4, y = 3}, -- second furnace: rows 2 and 3
        {x = 1, y = 4}, {x = 4, y = 4}, -- third furnace, alone: like the first, beside the second's
      }, tiles_of(inserters))
    end)
  end)

  describe("wires", function()
    it("joins a machine's two poles with a wire", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(1, NAMES, shape)

      assert.are.equal(1, count_wires(entities))
    end)

    it("chains the poles down each side and join the two sides at the top", function()
      local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
      local entities = layout.build(3, NAMES, shape)

      assert.are.equal(3, count_wires(entities))
    end)
  end)

  describe("the whole blueprint, checked by the generic validator", function()
    for _, machine_count in ipairs({1, 2, 3, 4, 5, 24}) do
      it("passes the validator when building " .. machine_count .. " 3x3 machines separated by pole rows", function()
        local shape = {machine_size = 3, input_inserters = 3, output_inserters = 2}
        local powered_catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

        local entities = layout.build(machine_count, NAMES, shape)
        local problems = validator.validate(entities, powered_catalog)

        assert.are.same({}, problems)
      end)

      it("passes the validator when building " .. machine_count .. " 3x3 machines fed by two inserters and emptied by three", function()
        local shape = {machine_size = 3, input_inserters = 2, output_inserters = 3}
        local powered_catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

        local entities = layout.build(machine_count, NAMES, shape)
        local problems = validator.validate(entities, powered_catalog)

        assert.are.same({}, problems)
      end)

      it("passes the validator when building " .. machine_count .. " 3x3 machines fed and emptied by one inserter each, with no pole row", function()
        local shape = {machine_size = 3, input_inserters = 1, output_inserters = 1}
        local powered_catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

        local entities = layout.build(machine_count, NAMES, shape)
        local problems = validator.validate(entities, powered_catalog)

        assert.are.same({}, problems)
      end)

      it("passes the validator when building " .. machine_count .. " 3x3 machines fed by two inserters and emptied by two", function()
        local shape = {machine_size = 3, input_inserters = 2, output_inserters = 2}
        local powered_catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

        local entities = layout.build(machine_count, NAMES, shape)
        local problems = validator.validate(entities, powered_catalog)

        assert.are.same({}, problems)
      end)

      it("passes the validator when building " .. machine_count .. " 3x3 machines fed by one inserter and emptied by two", function()
        local shape = {machine_size = 3, input_inserters = 1, output_inserters = 2}
        local powered_catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

        local entities = layout.build(machine_count, NAMES, shape)
        local problems = validator.validate(entities, powered_catalog)

        assert.are.same({}, problems)
      end)

      it("passes the validator when building " .. machine_count .. " 3x3 machines with free tiles beside them", function()
        local shape = {machine_size = 3, input_inserters = 2, output_inserters = 1}
        local powered_catalog = builders.a_catalog{machine_size = 3, machine_needs_power = true}

        local entities = layout.build(machine_count, NAMES, shape)
        local problems = validator.validate(entities, powered_catalog)

        assert.are.same({}, problems)
      end)

      it("passes the validator when building " .. machine_count .. " 2x2 machines with two inserters on each side", function()
        local shape = {machine_size = 2, input_inserters = 2, output_inserters = 2}
        local powered_catalog = builders.a_catalog{machine_size = 2, machine_needs_power = true}

        local entities = layout.build(machine_count, NAMES, shape)
        local problems = validator.validate(entities, powered_catalog)

        assert.are.same({}, problems)
      end)
    end
  end)

  describe("the whole blueprint of furnaces, checked by the generic validator", function()
    for _, furnace_count in ipairs({1, 2, 3, 4, 5, 24}) do
      it("passes the validator when building " .. furnace_count .. " furnaces", function()
        local small_pole_catalog = builders.a_catalog{pole_supply_radius = 2.5, pole_wire_reach = 7.5}

        local shape = {machine_size = 2, input_inserters = 1, output_inserters = 1}
        local entities = layout.build(furnace_count, NAMES, shape)
        local problems = validator.validate(entities, small_pole_catalog)

        assert.are.same({}, problems)
      end)
    end
  end)
end)
