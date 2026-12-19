-- spec/kovarex_spec.lua
-- The pairs of centrifuges that make more uranium-235 of the uranium-238 (scripts/kovarex.lua): where the machines, inserters and poles of a pair
-- stand, what each inserter is set to, and the green wires that tell the exports what the pair holds. The column they stand under is in
-- spec/centrifuges_spec.lua.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the entity is nil

local builders = require("spec.support.builders")
local kovarex = require("scripts.kovarex")

local north, east, south, west = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west
local names = builders.NAMES
local GREEN, COPPER = defines.wire_connector_id.circuit_green, defines.wire_connector_id.pole_copper

describe("kovarex", function()
  local function a_request(fields)
    local request = {
      count = 1, first_row = 10, machine = "centrifuge", recipe = "kovarex-enrichment-process", inserter = names.inserter,
      product = "uranium-235", other = "uranium-238", stock = 160, columns = {inserters = 2, machines = 3, output = 6},
      pole = builders.POLES.small.name, pole_reach = 2, pole_wire_distance = 7.5,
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
  end)

  describe("the links", function()
    it("are two inserters in the row between the machines, set to the product: one takes from the machine above, the other from the one below", function()
      local entities = built()
      local down, up = at(entities, names.inserter, 3, 13), at(entities, names.inserter, 5, 13)

      assert.are.same({north, "uranium-235", south, "uranium-235"}, {down.direction, filter_of(down), up.direction, filter_of(up)})
    end)

    it("are on no circuit: they work whatever the pair holds", function()
      local entities = built()

      assert.are.same({nil, nil}, {at(entities, names.inserter, 3, 13).control_behavior, at(entities, names.inserter, 5, 13).control_behavior})
    end)
  end)

  describe("the west side of a machine", function()
    it("has a feed that takes from the belt in the row of the machine away from the gap, which takes anything the belt has", function()
      local entities = built()
      local upper, lower = at(entities, names.inserter, 2, 11), at(entities, names.inserter, 2, 15)

      assert.are.same({west, nil, west, nil}, {upper.direction, filter_of(upper), lower.direction, filter_of(lower)})
    end)

    it("has a return in the row next to the gap that puts the uranium-238 the machine gives back on the belt", function()
      local entities = built()
      local upper, lower = at(entities, names.inserter, 2, 12), at(entities, names.inserter, 2, 14)

      assert.are.same({east, "uranium-238", east, "uranium-238"}, {upper.direction, filter_of(upper), lower.direction, filter_of(lower)})
    end)
  end)

  describe("the east side of a machine", function()
    it("has an export in the row next to the gap that takes the uranium-235 out onto the belt of the product", function()
      local entities = built()
      local upper, lower = at(entities, names.inserter, 6, 12), at(entities, names.inserter, 6, 14)

      assert.are.same({west, "uranium-235", west, "uranium-235"}, {upper.direction, filter_of(upper), lower.direction, filter_of(lower)})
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

  describe("the green wires", function()
    it("join the two machines, and each export to its machine, and nothing else", function()
      local entities = built()
      local upper, lower = machine_at(entities, 3, 10), machine_at(entities, 3, 14)
      local upper_export, lower_export = at(entities, names.inserter, 6, 12), at(entities, names.inserter, 6, 14)

      assert.are.same({{upper.entity_number, GREEN, lower.entity_number, GREEN}}, upper.wires)
      assert.are.same({{upper_export.entity_number, GREEN, upper.entity_number, GREEN}}, upper_export.wires)
      assert.are.same({{lower_export.entity_number, GREEN, lower.entity_number, GREEN}}, lower_export.wires)
    end)

    it("are on no other entity: the links, the feeds and the returns have none", function()
      local entities = built()

      for _, spot in ipairs({{3, 13}, {5, 13}, {2, 11}, {2, 15}, {2, 12}, {2, 14}}) do
        assert.is_nil(at(entities, names.inserter, spot[1], spot[2]).wires)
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
