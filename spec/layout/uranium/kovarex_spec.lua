-- spec/layout/uranium/kovarex_spec.lua
-- The pairs of centrifuges that make more uranium-235 of the uranium-238 (scripts/layout/uranium/kovarex.lua): where the machines, inserters and poles of a pair
-- stand, what each inserter is set to, and the wires: the red ones that tell the exports what the pair holds and the green ones that tell each feed
-- what its machine holds. The column they stand under is in spec/layout/uranium/centrifuges_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the entity is nil

local builders = require("spec.support.builders")
local kovarex = require("scripts.layout.uranium.kovarex")

local north, south, west = defines.direction.north, defines.direction.south, defines.direction.west
local names = builders.NAMES
local RED, GREEN, COPPER = defines.wire_connector_id.circuit_red, defines.wire_connector_id.circuit_green, defines.wire_connector_id.pole_copper

describe("kovarex", function()
  -- A pair at row 10: the machines at rows 10 and 14 (three rows each), the row between at 13, the feeds in the middle rows 11 and 15, the exports
  -- in the rows next to the gap, 12 and 14. The links are bulk inserters and the others plain ones, to tell them apart.
  local function a_request(fields)
    local request = {
      count = 1, first_row = 10, machine = "centrifuge", recipe = "kovarex-enrichment-process", inserter = names.inserter,
      link_inserter = names.bulk_inserter, product = "uranium-235", other = "uranium-238", stock = 160, limit = 10,
      columns = {inserters = 2, machines = 3, output = 6}, pole = builders.POLES.small.name, pole_reach = 2, pole_wire_distance = 7.5,
    }
    for key, value in pairs(fields or {}) do
      request[key] = value
    end
    return request
  end

  local function built(fields)
    local entities = {}
    local poles = kovarex.add(entities, a_request(fields))
    return entities, poles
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

  local function filter_of(inserter)
    return inserter.use_filters and inserter.filters[1].name or nil
  end

  describe("a pair", function()
    it("is two machines, one under the other with a row between: the second starts four rows under the first", function()
      local entities = built()

      assert.is_not_nil(machine_at(entities, 3, 10))
      assert.is_not_nil(machine_at(entities, 3, 14))
      assert.are.equal(7, kovarex.PAIR_HEIGHT)
    end)

    it("has machines set to the recipe and the modules they are given", function()
      local modules = {{id = {name = "productivity-module-3"}, items = {in_inventory = {{inventory = "crafter_modules", stack = 0}}}}}
      local entities = built({modules = modules})

      assert.are.same({"kovarex-enrichment-process", modules}, {machine_at(entities, 3, 10).recipe, machine_at(entities, 3, 14).items})
    end)

    it("has machines that report what they hold and what they are crafting, which is the stock of the pair", function()
      local entities = built()

      for _, top in ipairs({10, 14}) do
        assert.are.same({read_contents = true, include_in_crafting = true}, machine_at(entities, 3, top).control_behavior)
      end
    end)

    it("stacks pairs seven rows apart", function()
      local entities = built({count = 3})

      for _, top in ipairs({10, 14, 17, 21, 24, 28}) do
        assert.is_not_nil(machine_at(entities, 3, top), "a machine at row " .. top)
      end
    end)

    it("says where the belt of the excess ends: the row of the feed of the second machine, five rows under the top of the last pair", function()
      assert.are.equal(5, kovarex.LAST_FEED_ROW)
      assert.is_not_nil(at(built(), names.inserter, 2, 10 + kovarex.LAST_FEED_ROW))
    end)
  end)

  describe("the links", function()
    it("are two inserters in the row between the machines: one takes from the machine above, the other from the one below", function()
      local entities = built()
      local down, up = at(entities, names.bulk_inserter, 3, 13), at(entities, names.bulk_inserter, 5, 13)

      assert.are.same({north, south}, {down.direction, up.direction})
    end)

    it("are set to no item: they take everything a machine makes, both items, and the uranium-238 first", function()
      local entities = built()

      assert.are.same({nil, nil}, {filter_of(at(entities, names.bulk_inserter, 3, 13)), filter_of(at(entities, names.bulk_inserter, 5, 13))})
    end)

    it("are of the tier they are asked for, which is not that of the feeds and the exports", function()
      local entities = built({link_inserter = names.fast_inserter})

      assert.is_not_nil(at(entities, names.fast_inserter, 3, 13))
      assert.is_not_nil(at(entities, names.fast_inserter, 5, 13))
      assert.is_nil(at(entities, names.bulk_inserter, 3, 13))
    end)

    it("are on no circuit and no wire: they work whatever the pair holds", function()
      local entities = built()

      for _, column in ipairs({3, 5}) do
        local link = at(entities, names.bulk_inserter, column, 13)
        assert.are.same({nil, nil}, {link.control_behavior, link.wires})
      end
    end)
  end)

  describe("the west side of a machine", function()
    it("has a feed that takes from the belt in the middle row of the machine, which takes anything the belt has", function()
      local entities = built()
      local upper, lower = at(entities, names.inserter, 2, 11), at(entities, names.inserter, 2, 15)

      assert.are.same({west, nil, west, nil}, {upper.direction, filter_of(upper), lower.direction, filter_of(lower)})
    end)

    it("works while its machine holds less of the uranium-238 than the limit", function()
      local entities = built({limit = 10})

      for _, row in ipairs({11, 15}) do
        assert.are.same({
          circuit_enabled = true, circuit_condition = {first_signal = {name = "uranium-238"}, constant = 10, comparator = "<"},
        }, at(entities, names.inserter, 2, row).control_behavior)
      end
    end)

    it("has nothing but the feeds: nothing is put back on the belt", function()
      local entities = built()

      for _, row in ipairs({10, 12, 13, 14, 16}) do
        assert.is_nil(at(entities, names.inserter, 2, row), "an inserter at row " .. row)
      end
    end)
  end)

  describe("the east side of a machine", function()
    it("has an export in the row next to the gap that takes the uranium-235 out onto the belt of the product", function()
      local entities = built()
      local upper, lower = at(entities, names.inserter, 6, 12), at(entities, names.inserter, 6, 14)

      assert.are.same({west, "uranium-235", west, "uranium-235"}, {upper.direction, filter_of(upper), lower.direction, filter_of(lower)})
    end)

    it("takes one item a swing, so that it takes the one that is gained and no more", function()
      local entities = built()

      assert.are.same({1, 1}, {at(entities, names.inserter, 6, 12).override_stack_size, at(entities, names.inserter, 6, 14).override_stack_size})
    end)

    it("works while the pair holds more of the product than its stock", function()
      local entities = built({stock = 160})

      for _, row in ipairs({12, 14}) do
        assert.are.same({
          circuit_enabled = true, circuit_condition = {first_signal = {name = "uranium-235"}, constant = 160, comparator = ">"},
        }, at(entities, names.inserter, 6, row).control_behavior)
      end
    end)
  end)

  describe("the red wires", function()
    it("join the two machines, and each export to its machine, so that an export reads what the pair holds", function()
      local entities = built()
      local upper, lower = machine_at(entities, 3, 10), machine_at(entities, 3, 14)
      local upper_export, lower_export = at(entities, names.inserter, 6, 12), at(entities, names.inserter, 6, 14)

      assert.are.same({{upper.entity_number, RED, lower.entity_number, RED}}, upper.wires)
      assert.are.same({{upper_export.entity_number, RED, upper.entity_number, RED}}, upper_export.wires)
      assert.are.same({{lower_export.entity_number, RED, lower.entity_number, RED}}, lower_export.wires)
    end)
  end)

  describe("the green wires", function()
    it("join each feed to its own machine and to nothing else, so that a feed reads what its machine holds alone", function()
      local entities = built()
      local upper, lower = machine_at(entities, 3, 10), machine_at(entities, 3, 14)
      local upper_feed, lower_feed = at(entities, names.inserter, 2, 11), at(entities, names.inserter, 2, 15)

      assert.are.same({{upper_feed.entity_number, GREEN, upper.entity_number, GREEN}}, upper_feed.wires)
      assert.are.same({{lower_feed.entity_number, GREEN, lower.entity_number, GREEN}}, lower_feed.wires)
    end)

    it("are the only green wires: the machines and the exports have none", function()
      local entities = built()

      for _, entity in ipairs(entities) do
        for _, wire in ipairs(entity.wires or {}) do
          if wire[2] == GREEN then
            assert.are.equal(names.inserter, entity.name)
            assert.are.equal(2, math.floor(entity.position.x))
          end
        end
      end
    end)
  end)

  describe("the poles", function()
    it("stand in the middle of the row between the machines, one for each pair", function()
      local entities, poles = built({count = 2})

      assert.are.equal(2, #poles)
      assert.are.same({at(entities, builders.POLES.small.name, 4, 13), at(entities, builders.POLES.small.name, 4, 20)}, poles)
    end)

    it("are wired from the top down, one wire to the next, which a pair's height of seven reaches", function()
      local _, poles = built({count = 3})

      assert.are.same({{poles[1].entity_number, COPPER, poles[2].entity_number, COPPER}}, poles[1].wires)
      assert.are.same({{poles[2].entity_number, COPPER, poles[3].entity_number, COPPER}}, poles[2].wires)
      assert.is_nil(poles[3].wires)
    end)

    it("are not drawn when the pole does not reach two tiles, which the inserters of the two sides need", function()
      assert.has_error(function() built({pole_reach = 1}) end, "kovarex: a pole has to reach two tiles, to power the inserters on both sides of a machine")
    end)

    it("are not drawn when their wire does not reach from one pair to the next", function()
      assert.has_error(function() built({pole_wire_distance = 6.5}) end, "kovarex: a wire has to reach from the pole of one pair to the next")
    end)
  end)
end)
