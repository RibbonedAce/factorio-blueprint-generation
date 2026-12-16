-- spec/centrifuges_spec.lua
-- A column of centrifuges that make two items from one raw item (scripts/centrifuges.lua): where each machine, belt, inserter, chest and pole
-- stands, which items ride which lane of the belts, and that the blueprint is one the validator and the tracer find sound.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the entity is nil

local builders = require("spec.support.builders")
local validator = require("spec.support.blueprint_validator")
local tracer = require("spec.support.belt_tracer")
local centrifuges = require("scripts.centrifuges")
local grid = require("scripts.grid")

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west
local names = builders.NAMES
local GREEN = defines.wire_connector_id.circuit_green

describe("centrifuges", function()
  local function a_build(fields)
    local build = {
      machine = "centrifuge", recipe = "uranium-processing", count = 2, product = "uranium-235", other = "uranium-238",
      input_inserter = names.inserter, filter_inserter = names.fast_inserter, unloader = names.inserter, unloaders = 1, chest = "iron-chest",
      belt = names.belt, underground = names.underground, pole = builders.POLES.small.name, pole_supply_distance = builders.POLES.small.supply_distance,
      pole_wire_distance = builders.POLES.small.wire_distance,
    }
    for key, value in pairs(fields or {}) do
      build[key] = value
    end
    return build
  end

  local function a_catalog()
    local entries = builders.a_catalog{}
    entries["centrifuge"] = {kind = "machine", width = 3, height = 3, needs_power = true, circuit = true}
    entries["iron-chest"] = {kind = "chest", width = 1, height = 1}
    return entries
  end

  -- The entity of the name whose one tile is the tile (x, y), or nil.
  local function at(entities, name, x, y)
    for _, entity in ipairs(entities) do
      if entity.name == name and entity.position.x == x + 0.5 and entity.position.y == y + 0.5 then
        return entity
      end
    end
    return nil
  end

  -- The machine whose top left tile is (x, y).
  local function machine_at(entities, x, y)
    for _, entity in ipairs(entities) do
      if entity.name == "centrifuge" and entity.position.x == x + 1.5 and entity.position.y == y + 1.5 then
        return entity
      end
    end
    return nil
  end

  local function tracer_options()
    return {
      machines = {centrifuge = {size = 3, eats = {"uranium-ore"}, makes = "uranium-235"}}, raw = {centrifuge = true}, product = "uranium-235",
      supplies = {{x = 1, y = 1, item = "uranium-ore"}},
    }
  end

  describe("the machines", function()
    it("stand in a column east of the belts of the west side, one under the other, set to the recipe", function()
      local entities = centrifuges.build_block(a_build({count = 3})).entities

      for index = 0, 2 do
        assert.are.equal("uranium-processing", machine_at(entities, 3, 1 + 3 * index).recipe)
      end
    end)

    it("ask for the modules they are given", function()
      local modules = {{id = {name = "productivity-module-3"}, items = {in_inventory = {{inventory = "crafter_modules", stack = 0}}}}}
      local entities = centrifuges.build_block(a_build({modules = modules})).entities

      assert.are.same(modules, machine_at(entities, 3, 1).items)
    end)

    it("report what they hold, leaving out what they are crafting", function()
      local entities = centrifuges.build_block(a_build()).entities

      assert.are.same({read_contents = true, include_in_crafting = false}, machine_at(entities, 3, 4).control_behavior)
    end)
  end)

  describe("the ore belt", function()
    it("goes under the stub of each machine, from an entrance in its first row to an exit in its last", function()
      local entities = centrifuges.build_block(a_build({count = 2})).entities

      for _, top in ipairs({1, 4}) do
        local entrance, exit = at(entities, names.underground, 1, top), at(entities, names.underground, 1, top + 2)
        assert.are.same({"input", south, "output", south}, {entrance.type, entrance.direction, exit.type, exit.direction})
      end
    end)

    it("starts at the first row of the first machine, where its entry comes down", function()
      local block = centrifuges.build_block(a_build())

      assert.are.same({{key = "ore", x = 1, y = 1, name = names.belt, belt = true}}, block.starts)
    end)

    it("is taken in by an inserter in the first row of a machine that is the first of its pair and in the last of the second", function()
      local entities = centrifuges.build_block(a_build({count = 2})).entities

      assert.are.same({names.inserter, west}, {at(entities, names.inserter, 2, 1).name, at(entities, names.inserter, 2, 1).direction})
      assert.are.same({names.inserter, west}, {at(entities, names.inserter, 2, 6).name, at(entities, names.inserter, 2, 6).direction})
    end)

    it("carries the ore on both lanes to every machine's inserter", function()
      local entities = centrifuges.build_block(a_build({count = 4})).entities

      for _, row in ipairs({3, 6, 9, 12}) do
        local lanes = tracer.lanes_at(entities, tracer_options(), 1, row)
        assert.are.same({{["uranium-ore"] = true}, {["uranium-ore"] = true}}, {lanes.left, lanes.right})
      end
    end)
  end)

  describe("what takes the excess out of a machine", function()
    it("is a stub belt in the middle row of the machine, on the ore belt's tile, that faces the collector belt", function()
      local entities = centrifuges.build_block(a_build({count = 2})).entities

      for _, row in ipairs({2, 5}) do
        assert.are.equal(west, at(entities, names.belt, 1, row).direction)
      end
    end)

    it("is an inserter in that row facing the machine, which takes the excess only", function()
      local entities = centrifuges.build_block(a_build()).entities
      local inserter = at(entities, names.fast_inserter, 2, 2)

      assert.are.same({east, true, {{index = 1, name = "uranium-238", quality = "normal", comparator = "="}}}, {inserter.direction, inserter.use_filters, inserter.filters})
    end)

    it("works when the machine holds more than one of the excess", function()
      local entities = centrifuges.build_block(a_build()).entities
      local inserter = at(entities, names.fast_inserter, 2, 5)

      assert.are.same({
        circuit_enabled = true, circuit_condition = {first_signal = {name = "uranium-238"}, constant = 1, comparator = ">"},
      }, inserter.control_behavior)
    end)

    it("is joined to its own machine by a green wire, and to no other", function()
      local entities = centrifuges.build_block(a_build({count = 3})).entities

      for index = 0, 2 do
        local inserter, machine = at(entities, names.fast_inserter, 2, 2 + 3 * index), machine_at(entities, 3, 1 + 3 * index)
        assert.are.same({{inserter.entity_number, GREEN, machine.entity_number, GREEN}}, inserter.wires)
      end
    end)
  end)

  describe("the collector belt", function()
    it("runs south in the first column from the first row to the last inserter that puts into a chest", function()
      local entities = centrifuges.build_block(a_build({count = 2, unloaders = 2})).entities
      local rows = builders.rows_in_column(entities, names.belt, 0)

      assert.are.same(builders.range(1, 8), rows)
    end)

    it("takes what the stubs put on it into the left lane", function()
      local entities = centrifuges.build_block(a_build({count = 3})).entities
      local lanes = tracer.lanes_at(entities, tracer_options(), 0, 10)

      assert.are.same({{["uranium-238"] = true}, {}}, {lanes.left, lanes.right})
    end)

    it("ends in an inserter that puts into a chest next to it, one for each unloader, under the last machine", function()
      local entities = centrifuges.build_block(a_build({count = 2, unloaders = 2})).entities

      for _, row in ipairs({7, 8}) do
        local inserter = at(entities, names.inserter, 1, row)
        assert.are.same({west, "iron-chest"}, {inserter.direction, at(entities, "iron-chest", 2, row).name})
      end
    end)
  end)

  describe("the output side", function()
    it("has two inserters at each machine, one set to each item", function()
      local entities = centrifuges.build_block(a_build({count = 2})).entities

      for _, rows in ipairs({{1, 2}, {5, 6}}) do
        local first, second = at(entities, names.fast_inserter, 6, rows[1]), at(entities, names.fast_inserter, 6, rows[2])
        local items = {first.filters[1].name, second.filters[1].name}
        table.sort(items)
        assert.are.same({"uranium-235", "uranium-238"}, items)
      end
    end)

    for _, count in ipairs({1, 2, 3, 4, 5, 8}) do
      it("puts one item on one lane of the belt and the other on the other, with " .. count .. " machines", function()
        local block = centrifuges.build_block(a_build({count = count}))
        local lanes = tracer.lanes_at(block.entities, tracer_options(), block.product.column, block.product.last_row)

        assert.are.same({{["uranium-235"] = true}, {["uranium-238"] = true}}, {lanes.left, lanes.right})
      end)
    end

    it("gives where the product leaves: in the inner column of the belt for two machines and the outer for three", function()
      local two, three = centrifuges.build_block(a_build({count = 2})), centrifuges.build_block(a_build({count = 3}))

      assert.are.same({{7, 6}, {8, 9}}, {{two.product.column, two.product.last_row}, {three.product.column, three.product.last_row}})
    end)
  end)

  describe("a column for one item alone", function()
    local function alone(count)
      return centrifuges.build_block(a_build({count = count, product = "uranium-238", other = "uranium-235", product_only = true}))
    end

    it("has one inserter at each machine on the output side, set to the product", function()
      local entities = alone(2).entities

      for _, row in ipairs({1, 6}) do
        assert.are.equal("uranium-238", at(entities, names.fast_inserter, 6, row).filters[1].name)
      end
      assert.is_nil(at(entities, names.fast_inserter, 6, 2))
    end)

    it("puts the product on a plain belt, one lane of it", function()
      local block = alone(4)
      local options = tracer_options()
      options.machines.centrifuge.makes = "uranium-238"
      local lanes = tracer.lanes_at(block.entities, options, block.product.column, block.product.last_row)

      assert.are.equal(7, block.product.column)
      assert.are.same({{["uranium-238"] = true}, {}}, {lanes.left, lanes.right})
    end)

    it("takes the other item out as the excess", function()
      local entities = alone(1).entities

      assert.are.equal("uranium-235", at(entities, names.fast_inserter, 2, 2).filters[1].name)
    end)

    it("takes it whenever it is there: no wire, no condition, and machines that report nothing", function()
      local entities = alone(2).entities
      local inserter, machine = at(entities, names.fast_inserter, 2, 2), machine_at(entities, 3, 1)

      assert.are.same({}, {inserter.wires, inserter.control_behavior, machine.wires, machine.control_behavior})
    end)
  end)

  describe("the blueprint of the column on its own", function()
    for _, count in ipairs({1, 2, 3, 7}) do
      it("passes the validator with " .. count .. " machines: every inserter has what it takes from and drops on, and everything is powered", function()
        local entities = centrifuges.build(a_build({count = count, unloaders = 2}))

        assert.are.same({}, validator.validate(entities, a_catalog()))
      end)
    end

    it("has the entry of the ore belt at the top left corner, running east to where the belt comes down", function()
      local entities, entries = centrifuges.build(a_build())

      assert.are.same({{key = "ore", x = 0, y = 0}}, entries)
      assert.are.equal(east, at(entities, names.belt, 0, 0).direction)
    end)
  end)

  describe("the poles", function()
    it("power the inserters of both sides and the machines with small poles, which reach two tiles, for 7 machines", function()
      local entities = centrifuges.build(a_build({count = 7}))

      assert.are.same({}, validator.validate(entities, a_catalog()))
    end)

    it("power them with the medium pole too, which reaches three", function()
      local pole = builders.POLES.medium
      local entities = centrifuges.build(a_build({count = 7, pole = pole.name, pole_supply_distance = pole.supply_distance, pole_wire_distance = pole.wire_distance}))

      assert.are.same({}, validator.validate(entities, a_catalog()))
    end)

    it("are fewer with the medium pole, whose reach covers the inserters of two machines", function()
      local small = centrifuges.build(a_build({count = 7}))
      local pole = builders.POLES.medium
      local medium = centrifuges.build(a_build({count = 7, pole = pole.name, pole_supply_distance = pole.supply_distance, pole_wire_distance = pole.wire_distance}))

      assert.is_true(builders.count_named(medium, pole.name) < builders.count_named(small, builders.POLES.small.name))
    end)
  end)

  describe("a mistake", function()
    it("is not found when the inserters set to an item are plain inserters, which the game's data says can be set to five", function()
      local entities = centrifuges.build(a_build({filter_inserter = names.inserter}))

      assert.are.same({}, validator.validate(entities, a_catalog()))
    end)

    it("is found when an inserter is set to an item that the catalog says it cannot be set to", function()
      local entities = centrifuges.build(a_build())
      local catalog = a_catalog()
      catalog[names.fast_inserter].filters = nil

      assert.is_true(#validator.validate(entities, catalog) > 0)
    end)

    it("is found when a circuit wire joins an entity that has no circuit connection", function()
      local entities = centrifuges.build(a_build())
      local catalog = a_catalog()
      catalog["centrifuge"].circuit = nil

      assert.is_true(#validator.validate(entities, catalog) > 0)
    end)
  end)
end)
