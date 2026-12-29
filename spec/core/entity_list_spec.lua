-- spec/core/entity_list_spec.lua
-- How an entity gets its number as it is added to the entity list of a blueprint (see scripts/core/entity_list.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local entity_list = require("scripts.core.entity_list")

describe("entity_list", function()
  describe("merge", function()
    local function two_poles()
      local first = {name = "pole", entity_number = 1, position = {x = 0.5, y = 0.5}}
      local second = {name = "pole", entity_number = 2, position = {x = 3.5, y = 0.5}}
      first.wires = {{1, "copper", 2, "copper"}}
      return {first, second, {name = "belt", entity_number = 3, position = {x = 1.5, y = 2.5}, direction = "south"}}
    end

    it("adds the entities moved by the tiles, after the ones in the target", function()
      local target = {{name = "lamp", entity_number = 1, position = {x = 9.5, y = 9.5}}}

      local added = entity_list.merge(target, two_poles(), 10, 5)

      assert.are.same({{10.5, 5.5}, {13.5, 5.5}, {11.5, 7.5}}, {
        {added[1].position.x, added[1].position.y}, {added[2].position.x, added[2].position.y}, {added[3].position.x, added[3].position.y},
      })
      assert.are.same({2, 3, 4}, {added[1].entity_number, added[2].entity_number, added[3].entity_number})
      assert.are.equal(4, #target)
    end)

    it("keeps what else an entity has, the direction", function()
      local target = {}

      local added = entity_list.merge(target, two_poles(), 0, 0)

      assert.are.same({"belt", "south"}, {added[3].name, added[3].direction})
    end)

    it("gives the wires of the poles the new numbers of the poles they join", function()
      local target = {{name = "lamp", entity_number = 1, position = {x = 0.5, y = 0.5}}, {name = "lamp", entity_number = 2, position = {x = 0.5, y = 1.5}}}

      local added = entity_list.merge(target, two_poles(), 4, 0)

      assert.are.same({{3, "copper", 4, "copper"}}, added[1].wires)
    end)

    it("leaves the entities of the source as they were", function()
      local source = two_poles()

      entity_list.merge({}, source, 5, 5)

      assert.are.same({{0.5, 0.5}, {1, "copper", 2, "copper"}}, {{source[1].position.x, source[1].position.y}, source[1].wires[1]})
    end)

    it("gives no wires to an entity that had none", function()
      local added = entity_list.merge({}, two_poles(), 0, 0)

      assert.is_nil(added[2].wires)
    end)

    it("gives a circuit wire between an inserter and a machine the new numbers too, and keeps what the inserter is set to", function()
      local source = {}
      local machine = entity_list.append(source, {name = "machine", position = {x = 1.5, y = 1.5}})
      local inserter = entity_list.append(source, {
        name = "inserter", position = {x = 0.5, y = 0.5}, use_filters = true, filters = {{index = 1, name = "uranium-238"}},
      })
      entity_list.connect_circuit(inserter, machine)
      local target = {{name = "lamp", entity_number = 1, position = {x = 9.5, y = 9.5}}}

      local added = entity_list.merge(target, source, 3, 0)

      assert.are.same({{3, defines.wire_connector_id.circuit_green, 2, defines.wire_connector_id.circuit_green}}, added[2].wires)
      assert.are.same({true, "uranium-238"}, {added[2].use_filters, added[2].filters[1].name})
    end)
  end)

  describe("remove", function()
    local function four()
      local list = {}
      local first = entity_list.append(list, {name = "pole"})
      local belt = entity_list.append(list, {name = "belt"})
      local third = entity_list.append(list, {name = "pole"})
      local fourth = entity_list.append(list, {name = "pole"})
      entity_list.connect_poles(first, third)
      entity_list.connect_poles(first, fourth)
      entity_list.connect_poles(third, belt)
      return list
    end

    it("numbers what is left from 1 with no gap, in the order it was", function()
      local list = four()

      entity_list.remove(list, {[2] = true})

      assert.are.same({"pole", "pole", "pole"}, {list[1].name, list[2].name, list[3].name})
      assert.are.same({1, 2, 3}, {list[1].entity_number, list[2].entity_number, list[3].entity_number})
      assert.are.equal(3, #list)
    end)

    it("gives the wires the new numbers of the entities they join", function()
      local list = four()

      entity_list.remove(list, {[2] = true})

      local copper = defines.wire_connector_id.pole_copper
      assert.are.same({{1, copper, 2, copper}, {1, copper, 3, copper}}, list[1].wires)
    end)

    it("drops a wire that leads to an entity that is gone", function()
      local list = four()

      entity_list.remove(list, {[2] = true})

      assert.are.same({}, list[2].wires)
    end)

    it("leaves a list alone when nothing is to go", function()
      local list = four()

      entity_list.remove(list, {})

      assert.are.same({1, 2, 3, 4}, {list[1].entity_number, list[2].entity_number, list[3].entity_number, list[4].entity_number})
    end)
  end)

  describe("connect_circuit", function()
    it("records a green wire on the entity it starts from, from the connector of one to the same connector of the other", function()
      local list = {}
      local machine = entity_list.append(list, {name = "machine"})
      local inserter = entity_list.append(list, {name = "inserter"})

      entity_list.connect_circuit(inserter, machine)

      local green = defines.wire_connector_id.circuit_green
      assert.are.same({{2, green, 1, green}}, inserter.wires)
      assert.is_nil(machine.wires)
    end)

    it("adds a second wire after the first", function()
      local list = {}
      local first = entity_list.append(list, {name = "machine"})
      local second = entity_list.append(list, {name = "machine"})
      local inserter = entity_list.append(list, {name = "inserter"})

      entity_list.connect_circuit(inserter, first)
      entity_list.connect_circuit(inserter, second)

      assert.are.same({1, 2}, {inserter.wires[1][3], inserter.wires[2][3]})
    end)

    it("records a red wire from the red connectors when it is asked for one", function()
      local list = {}
      local machine = entity_list.append(list, {name = "machine"})
      local inserter = entity_list.append(list, {name = "inserter"})

      entity_list.connect_circuit(inserter, machine, "red")

      local red = defines.wire_connector_id.circuit_red
      assert.are.same({{2, red, 1, red}}, inserter.wires)
    end)

    it("records a green wire when it is asked for one by name, as it does without", function()
      local list = {}
      local machine = entity_list.append(list, {name = "machine"})
      local inserter = entity_list.append(list, {name = "inserter"})

      entity_list.connect_circuit(inserter, machine, "green")

      local green = defines.wire_connector_id.circuit_green
      assert.are.same({{2, green, 1, green}}, inserter.wires)
    end)

    it("refuses a colour that is neither", function()
      local list = {}
      local machine = entity_list.append(list, {name = "machine"})
      local inserter = entity_list.append(list, {name = "inserter"})

      assert.has_error(function() entity_list.connect_circuit(inserter, machine, "blue") end, "entity_list: a circuit wire is red or green")
    end)
  end)

  describe("append", function()
    it("numbers the first entity of an empty list 1", function()
      local list = {}

      local belt = entity_list.append(list, {name = "belt"})

      assert.are.equal(1, belt.entity_number)
    end)

    it("numbers an entity after the ones that are in the list", function()
      local list = {{name = "belt", entity_number = 1}, {name = "belt", entity_number = 2}}

      local inserter = entity_list.append(list, {name = "inserter"})

      assert.are.equal(3, inserter.entity_number)
    end)

    it("puts the entity at the end of the list", function()
      local list = {{name = "belt", entity_number = 1}}

      entity_list.append(list, {name = "inserter"})

      assert.are.same({"belt", "inserter"}, {list[1].name, list[2].name})
    end)

    it("gives back the table it was given, with the number in it", function()
      local list = {}
      local entity = {name = "belt"}

      local numbered = entity_list.append(list, entity)

      assert.are.equal(entity, numbered)
    end)
  end)
end)
