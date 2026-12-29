-- spec/layout/uranium/centrifuges_spec.lua
-- A column of centrifuges that make two items from one raw item (scripts/layout/uranium/centrifuges.lua): where each machine, belt, inserter, chest and pole
-- stands, which items ride which lane of the belts, and that the blueprint is one the validator and the tracer find sound.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the entity is nil

local builders = require("spec.support.builders")
local validator = require("spec.support.blueprint_validator")
local tracer = require("spec.support.belt_tracer")
local centrifuges = require("scripts.layout.uranium.centrifuges")
local grid = require("scripts.core.grid")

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

  describe("a column with pairs of machines that make more of the product from the excess", function()
    -- What the pairs are asked for: the feeds and the exports are plain inserters, the links bulk ones, with the stock and the limit of a feed.
    local function pairs_of(count)
      return {count = count, recipe = "kovarex-enrichment-process", inserter = names.inserter, link_inserter = names.bulk_inserter, stock = 160, limit = 10}
    end

    -- Two ore machines (rows 1 to 6, the first row under them is 7) and two pairs: the step of the collector belt in row 8, where the first pair starts, the
    -- second pair at row 15, the end of the pairs at row 22. The column has no inserters that put into chests.
    local function enriched(fields)
      local build = a_build({count = 2, unloaders = 0, product_only = true, enrichment = pairs_of(2)})
      for key, value in pairs(fields or {}) do
        build[key] = value
      end
      return centrifuges.build_block(build)
    end

    it("keeps the collector belt in its column down to the end of the ore machines, and steps it east two rows under the ore belt's end", function()
      local entities = enriched().entities

      assert.are.same(builders.range(1, 8), builders.rows_in_column(entities, names.belt, 0))
      assert.are.same({south, east}, {at(entities, names.belt, 0, 7).direction, at(entities, names.belt, 0, 8).direction})
    end)

    it("leaves the tile under the end of the ore belt empty, so that the ore does not run on to the pairs", function()
      local entities = enriched().entities

      assert.is_nil(at(entities, names.belt, 1, 7))
    end)

    it("runs the belt of the excess down the column of the ore belt, from the step to the feed of the last machine, in row 20", function()
      local entities = enriched().entities
      local rows = builders.rows_in_column(entities, names.belt, 1)

      assert.are.same({2, 5}, {rows[1], rows[2]}) -- the stubs of the ore machines
      assert.are.same(builders.range(8, 20), {table.unpack(rows, 3)})
      assert.are.equal(south, at(entities, names.belt, 1, 8).direction)
    end)

    it("ends that belt at the feed of the last machine: the inserter it takes from stands in row 20, in the column beside it", function()
      local entities = enriched().entities
      local feed = at(entities, names.inserter, 2, 20)

      assert.are.same({west, "uranium-238"}, {feed.direction, feed.control_behavior.circuit_condition.first_signal.name})
      assert.is_nil(at(entities, names.belt, 1, 21))
    end)

    it("has no chest and no inserter that puts into one: the pairs take the excess, and what they do not take stays on the belt", function()
      local entities = enriched({unloaders = 0}).entities

      assert.are.equal(0, builders.count_named(entities, "iron-chest"))
      for _, row in ipairs({21, 22, 23}) do
        assert.is_nil(at(entities, names.inserter, 2, row), "an inserter at row " .. row)
      end
    end)

    it("takes no unloaders into account, so a column that has pairs has none: the same blueprint for any number", function()
      local none, some = enriched({unloaders = 0}), enriched({unloaders = 3})

      assert.are.equal(#none.entities, #some.entities)
    end)

    it("runs the belt of the product on along the pairs, to the last row of the last pair", function()
      local block = enriched()

      assert.are.same({7, 21}, {block.product.column, block.product.last_row})
      assert.are.same(builders.range(1, 21), builders.rows_in_column(block.entities, names.belt, 7))
    end)

    it("is for the product alone: the ore machines have one inserter set to it on the east side, as a column for one item", function()
      local entities = enriched().entities

      assert.are.equal("uranium-235", at(entities, names.fast_inserter, 6, 1).filters[1].name)
      assert.is_nil(at(entities, names.fast_inserter, 6, 2))
    end)

    it("takes all the excess out of the ore machines onto the collector belt, with no wire and no condition", function()
      local entities = enriched().entities
      local inserter = at(entities, names.fast_inserter, 2, 2)

      assert.are.same({"uranium-238", nil, nil}, {inserter.filters[1].name, inserter.wires, inserter.control_behavior})
    end)

    it("carries the excess round the step to the feeds of the pairs, on the lane the stubs put it on", function()
      local entities = enriched().entities
      local before, after = tracer.lanes_at(entities, tracer_options(), 0, 7), tracer.lanes_at(entities, tracer_options(), 1, 9)

      assert.are.same({{["uranium-238"] = true}, {}}, {before.left, before.right})
      assert.are.same({{["uranium-238"] = true}, {}}, {after.left, after.right})
    end)

    it("does not carry the ore onto the belt of the excess", function()
      local entities = enriched().entities
      local lanes = tracer.lanes_at(entities, tracer_options(), 1, 9)

      assert.is_nil(lanes.left["uranium-ore"])
      assert.is_nil(lanes.right["uranium-ore"])
    end)

    it("has the pairs under the ore machines: the first pair starts in the row of the step", function()
      local entities = enriched().entities

      assert.is_not_nil(machine_at(entities, 3, 8))
      assert.is_not_nil(machine_at(entities, 3, 12))
      assert.is_not_nil(machine_at(entities, 3, 15))
      assert.is_not_nil(machine_at(entities, 3, 19))
    end)

    it("gives the poles of the pairs as a group of their own, wired into the network with the others", function()
      local block = enriched()
      local counts = {}
      for index, group in ipairs(block.groups) do
        counts[index] = #group
      end

      assert.are.same({2, 2, 2}, counts) -- the west side of the two ore machines, their east side, and the two pairs
    end)

    describe("with both items on the winding belt, as the part of a fuel cell has them", function()
      local function with_both(count, pairs_count)
        return enriched({product_only = false, count = count, enrichment = pairs_of(pairs_count)})
      end

      it("runs the belt of the product on in the inner column along the pairs, for an even number of ore machines (2, with 2 pairs) and an odd one (3, with 1)", function()
        local even, odd = with_both(2, 2), with_both(3, 1)

        assert.are.same({{7, 21}, {7, 17}}, {{even.product.column, even.product.last_row}, {odd.product.column, odd.product.last_row}})
      end)

      it("keeps one item on each lane down the pairs, where their exports drop the uranium-235 on the lane that carries it", function()
        for _, block in ipairs({with_both(2, 2), with_both(3, 1)}) do
          local lanes = tracer.lanes_at(block.entities, tracer_options(), block.product.column, block.product.last_row)

          assert.are.same({{["uranium-235"] = true}, {["uranium-238"] = true}}, {lanes.left, lanes.right})
        end
      end)

      it("turns the belt west into the inner column in the row under the last ore machine when it ends in the outer one (3 ore machines)", function()
        local entities = with_both(3, 1).entities

        assert.are.same({west, south}, {at(entities, names.belt, 8, 10).direction, at(entities, names.belt, 7, 10).direction})
      end)

      it("keeps the excess inserters of the ore machines wired to them, so that the cell takes the other item first", function()
        local entities = with_both(2, 1).entities
        local inserter, machine = at(entities, names.fast_inserter, 2, 2), machine_at(entities, 3, 1)

        assert.are.same({"uranium-238", true}, {inserter.filters[1].name, inserter.control_behavior.circuit_enabled})
        assert.are.same({read_contents = true, include_in_crafting = false}, machine.control_behavior)
      end)

      for _, count in ipairs({1, 2, 3, 4, 5}) do
        it("passes the validator with " .. count .. " ore machines and 2 pairs: every inserter has what it takes from and drops on, everything is powered", function()
          local build = a_build({count = count, unloaders = 0, product_only = false, enrichment = pairs_of(2)})

          assert.are.same({}, validator.validate(centrifuges.build(build), a_catalog()))
        end)
      end
    end)

    for _, pairs_count in ipairs({1, 2, 3, 6}) do
      it("passes the validator with " .. pairs_count .. " pairs: every inserter has what it takes from and drops on, everything is powered, the wires reach", function()
        local build = a_build({count = 3, unloaders = 0, product_only = true, enrichment = pairs_of(pairs_count)})

        assert.are.same({}, validator.validate(centrifuges.build(build), a_catalog()))
      end)
    end

    it("passes the validator with medium poles, which reach three tiles", function()
      local pole = builders.POLES.medium
      local build = a_build({
        count = 3, unloaders = 0, product_only = true, pole = pole.name, pole_supply_distance = pole.supply_distance, pole_wire_distance = pole.wire_distance,
        enrichment = pairs_of(4),
      })

      assert.are.same({}, validator.validate(centrifuges.build(build), a_catalog()))
    end)

    it("is refused without a pair, and a column without pairs is refused without an inserter that puts into a chest", function()
      assert.has_error(function() centrifuges.build_block(a_build({unloaders = 0})) end,
        "centrifuges: a column has an inserter that puts the excess into a chest, unless it has pairs of machines")
      assert.has_error(function() enriched({enrichment = pairs_of(0)}) end, "centrifuges: a column with pairs of machines has at least one pair")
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
