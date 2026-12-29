-- spec/tooling/blueprint_validator_spec.lua
-- A checker that never complains proves nothing, so these specs hand-build tiny
-- blueprints, break them in one specific way, and expect that problem (and only
-- a problem of that kind) to be reported. The blueprints do not come from the
-- layout, so each example shows every coordinate it relies on.
--
-- Coordinates are tiles: (x, y) is the top-left tile an entity covers, with y
-- growing downward (see scripts/core/grid.lua). The 2x2 furnace at (2, 0) covers
-- tiles x 2 to 3 and y 0 to 1. An inserter at (1, 0) facing west picks up from
-- tile (0, 0) and drops onto tile (2, 0).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- entities come from `blueprint_of`, which numbers every one
---@diagnostic disable: param-type-mismatch  -- some entities are damaged on purpose, and the fake `defines` holds strings, not Factorio's numbers

local builders = require("spec.support.builders")
local validator = require("spec.support.blueprint_validator")

local belt, furnace, inserter, pole = builders.belt, builders.furnace, builders.inserter, builders.pole
local long_inserter = builders.long_inserter
local blueprint_of, wire_between, a_catalog = builders.blueprint_of, builders.wire_between, builders.a_catalog
local west, north = defines.direction.west, defines.direction.north
local east, south = defines.direction.east, defines.direction.south
local pipe, pipe_to_ground = builders.pipe, builders.pipe_to_ground

describe("blueprint validator", function()
  describe("a blueprint that is fine", function()
    it("reports no problems when a belt feeds a furnace through a powered inserter", function()
      local entities = blueprint_of(belt(0, 0), inserter(1, 0, west), furnace(2, 0), pole(1, 1))

      local problems = validator.validate(entities, a_catalog{})

      assert.are.same({}, problems)
    end)

    it("reports no problems when the blueprint has only belts, whichever way they turn", function()
      local entities = blueprint_of(belt(0, 0, defines.direction.east), belt(1, 0, north))

      local problems = validator.validate(entities, a_catalog{})

      assert.are.same({}, problems)
    end)
  end)

  describe("names, numbers and the tile grid", function()
    it("reports an entity when the catalog does not know it", function()
      local mystery_belt = belt(0, 0)
      mystery_belt.name = "mystery-belt"
      local entities = blueprint_of(mystery_belt)

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("not in the catalog", problems)
    end)

    it("reports an entity when it has no number", function()
      local numberless = belt(0, 0) -- not passed through blueprint_of, so it has no number

      local problems = validator.validate({numberless}, a_catalog{})

      assert.has_item_containing("has no entity number", problems)
    end)

    it("reports two entities when they share a number", function()
      local entities = blueprint_of(belt(0, 0), belt(0, 1))
      entities[2].entity_number = entities[1].entity_number

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("reuses an entity number", problems)
    end)

    it("reports a 1x1 entity when it is off the half-tile grid", function()
      local entities = blueprint_of(inserter(0.75, 0, west))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("not aligned to the tile grid", problems)
    end)

    it("reports a 2x2 furnace when it sits on a half tile", function()
      local entities = blueprint_of(furnace(2.5, 0))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("not aligned to the tile grid", problems)
    end)
  end)

  describe("overlaps", function()
    it("reports two poles when they are on the same tile", function()
      local entities = blueprint_of(pole(1, 1), pole(1, 1))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("overlaps", problems)
    end)

    it("reports a pole when it stands on a corner tile of a furnace", function()
      local entities = blueprint_of(furnace(2, 0), pole(2, 0)) -- the furnace covers tile (2, 0)

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("overlaps", problems)
    end)
  end)

  describe("a splitter, which is two tiles wide across the way it faces", function()
    local splitter = builders.splitter
    local south, east = defines.direction.south, defines.direction.east

    it("reports no problems when it faces south and a belt stands beside its two tiles", function()
      local entities = blueprint_of(splitter(2, 0, south), belt(1, 0), belt(4, 0)) -- it covers tiles (2, 0) and (3, 0)

      local problems = validator.validate(entities, a_catalog{})

      assert.are.same({}, problems)
    end)

    it("reports a belt when it stands on the second tile of a splitter that faces south", function()
      local entities = blueprint_of(splitter(2, 0, south), belt(3, 0))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("overlaps", problems)
    end)

    it("covers the tile under it instead when it faces east", function()
      local entities = blueprint_of(splitter(2, 0, east), belt(3, 0), belt(2, 1)) -- it covers tiles (2, 0) and (2, 1)

      local problems = validator.validate(entities, a_catalog{})

      assert.are.same({"transport-belt #3: overlaps splitter #1 on tile 2,1"}, problems) -- the belt at (2, 1); the one at (3, 0) is free
    end)

    it("reports a splitter when it sits off the grid for the way it faces", function()
      local turned = splitter(2, 0, south)
      turned.direction = east -- still positioned as the splitter that faces south

      local problems = validator.validate(blueprint_of(turned), a_catalog{})

      assert.has_item_containing("not aligned to the tile grid", problems)
    end)
  end)

  describe("inserters", function()
    it("reports an inserter when it has no direction", function()
      local entities = blueprint_of(inserter(1, 0, nil), pole(1, 1))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("no usable direction", problems)
    end)

    it("reports an inserter when nothing is on its pickup tile", function()
      local entities = blueprint_of(inserter(1, 0, west), furnace(2, 0), pole(1, 1)) -- tile (0, 0) is empty

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("nothing to pick up from", problems)
    end)

    it("reports an inserter when it picks up from a pole", function()
      local entities = blueprint_of(pole(0, 0), inserter(1, 0, west), furnace(2, 0))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("nothing to pick up from", problems)
    end)

    it("reports an inserter when nothing is on its drop tile", function()
      local entities = blueprint_of(belt(0, 0), inserter(1, 0, west), pole(1, 1)) -- tile (2, 0) is empty

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("nothing to drop onto", problems)
    end)

    it("reports both ends when an inserter points at open ground and a pole", function()
      -- Facing north it picks up from tile (1, -1), which is empty, and drops onto tile (1, 1), a pole.
      local entities = blueprint_of(inserter(1, 0, north), furnace(2, 0), pole(1, 1))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("nothing to pick up from", problems)
      assert.has_item_containing("nothing to drop onto", problems)
    end)

    it("reports an inserter when it moves items from one belt to another with no machine involved", function()
      local entities = blueprint_of(belt(0, 0), inserter(1, 0, west), belt(2, 0), pole(1, 1))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("does not touch a machine", problems)
    end)

    local function catalog_with_chest()
      local catalog = a_catalog{}
      catalog["storage-chest"] = {kind = "chest", width = 1, height = 1}
      return catalog
    end

    local function chest(tile_x, tile_y)
      return {name = "storage-chest", position = {x = tile_x + 0.5, y = tile_y + 0.5}}
    end

    it("accepts an inserter that takes from a belt into a chest", function()
      local entities = blueprint_of(belt(0, 0), inserter(1, 0, west), chest(2, 0), pole(1, 1))

      assert.are.same({}, validator.validate(entities, catalog_with_chest()))
    end)

    it("reports an inserter that takes from a chest onto a belt with no machine involved", function()
      local entities = blueprint_of(chest(0, 0), inserter(1, 0, west), belt(2, 0), pole(1, 1))

      local problems = validator.validate(entities, catalog_with_chest())

      assert.has_item_containing("does not touch a machine", problems)
    end)
  end)

  describe("long-handed inserters, which reach two tiles", function()
    it("reports no problems when a long-handed inserter picks up two tiles away, over a belt, and drops two tiles in", function()
      -- Facing west at (2, 0) it picks up from tile (0, 0), over the belt in (1, 0), and drops onto tile (4, 0), the far column of the furnace.
      local entities = blueprint_of(belt(0, 0), belt(1, 0), long_inserter(2, 0, west), furnace(3, 0), pole(2, 1))

      local problems = validator.validate(entities, a_catalog{})

      assert.are.same({}, problems)
    end)

    it("reports a long-handed inserter when only the tile next to it holds something to pick up", function()
      local entities = blueprint_of(belt(1, 0), long_inserter(2, 0, west), furnace(3, 0), pole(2, 1)) -- tile (0, 0) is empty

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("nothing to pick up from", problems)
    end)

    it("reports a long-handed inserter when only the tile next to it holds something to drop onto", function()
      local entities = blueprint_of(belt(0, 0), long_inserter(2, 0, west), belt(3, 0), pole(2, 1)) -- tile (4, 0) is empty

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("nothing to drop onto", problems)
    end)

    it("reports a long-handed inserter when it moves items from one belt to another with no machine involved", function()
      local entities = blueprint_of(belt(0, 0), long_inserter(2, 0, west), belt(4, 0), pole(2, 1))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("does not touch a machine", problems)
    end)
  end)

  describe("power: supply area", function()
    it("reports an inserter as unpowered when no pole is near", function()
      local entities = blueprint_of(belt(0, 0), inserter(1, 0, west), furnace(2, 0))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("outside every pole's supply area", problems)
    end)

    it("powers an inserter when it is within the pole's supply area", function()
      local entities = blueprint_of(belt(0, 0), inserter(1, 0, west), furnace(2, 0), pole(1, 2))

      local problems = validator.validate(entities, a_catalog{pole_supply_radius = 2.5})

      assert.are.same({}, problems)
    end)

    it("does not power an inserter when the supply area only touches its edge", function()
      -- The pole on tile row 3 is centred at y = 3.5, so it powers everything down to
      -- y = 1.0 (3.5 - 2.5). The inserter covers y = 0 to 1, so the two only share an
      -- edge, not any floor space.
      local entities = blueprint_of(belt(0, 0), inserter(1, 0, west), furnace(2, 0), pole(1, 3))

      local problems = validator.validate(entities, a_catalog{pole_supply_radius = 2.5})

      assert.has_item_containing("outside every pole's supply area", problems)
    end)

    it("powers a machine when the supply area overlaps its side edge", function()
      local entities = blueprint_of(furnace(2, 0), pole(5, 1)) -- its centre is 2.5 tiles from the furnace's centre, but only 1.5 from its edge

      local problems = validator.validate(entities, a_catalog{machine_needs_power = true, pole_supply_radius = 2.5})

      assert.are.same({}, problems)
    end)

    it("does not power a machine when a pole is too far to its side", function()
      local entities = blueprint_of(furnace(2, 0), pole(7, 1)) -- its centre is 4.5 tiles from the furnace's centre, 3.5 from its edge

      local problems = validator.validate(entities, a_catalog{machine_needs_power = true, pole_supply_radius = 2.5})

      assert.has_item_containing("outside every pole's supply area", problems)
    end)

    it("powers a machine when the supply area overlaps its bottom edge", function()
      local entities = blueprint_of(furnace(2, 0), pole(1, 3)) -- its centre is 2.5 tiles below the furnace's centre, 1.5 below its edge

      local problems = validator.validate(entities, a_catalog{machine_needs_power = true, pole_supply_radius = 2.5})

      assert.are.same({}, problems)
    end)

    it("does not power a machine when a pole is too far below it", function()
      local entities = blueprint_of(furnace(2, 0), pole(1, 5)) -- its centre is 4.5 tiles below the furnace's centre, 3.5 below its edge

      local problems = validator.validate(entities, a_catalog{machine_needs_power = true, pole_supply_radius = 2.5})

      assert.has_item_containing("outside every pole's supply area", problems)
    end)
  end)

  describe("power: wires and networks", function()
    it("joins two poles into one network when a wire connects them", function()
      local first, second = pole(0, 0), pole(5, 0)
      local entities = blueprint_of(first, second)
      wire_between(first, second)

      local problems = validator.validate(entities, a_catalog{pole_wire_reach = 7.5})

      assert.are.same({}, problems)
    end)

    it("reports separate networks when poles have no wire between them", function()
      local entities = blueprint_of(pole(0, 0), pole(5, 0))

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("separate networks", problems)
    end)

    it("accepts a wire when it is exactly as long as the reach", function()
      local first, second = pole(0, 0), pole(7, 0) -- 7 tiles apart
      local entities = blueprint_of(first, second)
      wire_between(first, second)

      local problems = validator.validate(entities, a_catalog{pole_wire_reach = 7})

      assert.are.same({}, problems)
    end)

    it("reports a wire when it is longer than the reach", function()
      local first, second = pole(0, 0), pole(8, 0) -- 8 tiles apart
      local entities = blueprint_of(first, second)
      wire_between(first, second)

      local problems = validator.validate(entities, a_catalog{pole_wire_reach = 7})

      assert.has_item_containing("longer than its reach", problems)
    end)

    it("limits a wire by the shorter reach of its two poles", function()
      local first = pole(0, 0)                  -- reach 7.5
      local second = pole(5, 0, "short-pole")   -- reach 3, 5 tiles away
      local catalog = a_catalog{pole_wire_reach = 7.5}
      catalog["short-pole"] = {kind = "pole", width = 1, height = 1, supply_radius = 1, wire_reach = 3}
      local entities = blueprint_of(first, second)
      wire_between(first, second)

      local problems = validator.validate(entities, catalog)

      assert.has_item_containing("longer than its reach", problems)
    end)

    it("reports a wire when it is listed on an entity it does not start from", function()
      local first, second = pole(0, 0), pole(5, 0)
      local entities = blueprint_of(first, second)
      wire_between(first, second)
      first.wires[1][1] = second.entity_number -- now claims to start on the second pole

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("starts on another entity", problems)
    end)

    it("reports a wire when it goes to something that is not a pole", function()
      local a_pole, a_belt = pole(0, 0), belt(3, 0)
      local entities = blueprint_of(a_pole, a_belt)
      wire_between(a_pole, a_belt)

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("does not join two poles", problems)
    end)

    it("reports a wire to a misaligned pole as a problem, not a crash", function()
      local first, second = pole(0, 0), pole(4.75, 0) -- the second is off the tile grid
      local entities = blueprint_of(first, second)
      wire_between(first, second)

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("not aligned to the tile grid", problems)
    end)

    it("still reports separate networks when a wire goes to a misaligned pole", function()
      local first, second, misaligned = pole(0, 0), pole(5, 0), pole(9.75, 0)
      local entities = blueprint_of(first, second, misaligned)
      wire_between(first, misaligned) -- the first and second poles are still not connected to each other

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("separate networks", problems)
    end)

    it("reports a wire when it does not use the copper connector", function()
      local first, second = pole(0, 0), pole(5, 0)
      local entities = blueprint_of(first, second)
      wire_between(first, second)
      first.wires[1][2] = "something_else"

      local problems = validator.validate(entities, a_catalog{})

      assert.has_item_containing("copper connector", problems)
    end)
  end)

  describe("circuit wires, which join an inserter and a machine that both have a circuit connection", function()
    -- A belt at (0, 0) feeds the furnace at (2, 0) through the inserter at (1, 0); a pole powers them; a circuit wire joins the inserter and
    -- the furnace. The catalog gives the furnace a circuit connection, which the inserters of the builders' catalog have.
    local function circuit_catalog()
      local catalog = a_catalog{}
      catalog[builders.NAMES.machine].circuit = true
      return catalog
    end

    -- The blueprint with the wire, and more entities when given; and the inserter, which the wire starts from.
    local function wired(...)
      local feeder, machine = inserter(1, 0, west), furnace(2, 0)
      local entities = blueprint_of(belt(0, 0), feeder, machine, pole(1, 1), ...)
      builders.circuit_between(feeder, machine)
      return entities, feeder
    end

    it("reports no problems for a wire between them", function()
      local entities = wired()

      assert.are.same({}, validator.validate(entities, circuit_catalog()))
    end)

    it("joins no pole network: a pole that only a circuit wire could be thought to reach is a network of its own", function()
      local entities = wired(pole(9, 1))

      assert.has_item_containing("separate networks", validator.validate(entities, circuit_catalog()))
    end)

    it("is reported when an end of it has no circuit connection in the catalog", function()
      local entities = wired()

      assert.has_item_containing("no circuit connection", validator.validate(entities, a_catalog{}))
    end)

    it("is reported when it does not use the green or the red connector at both ends", function()
      local entities, feeder = wired()
      feeder.wires[1][4] = "something_else"

      assert.has_item_containing("green or the red connector", validator.validate(entities, circuit_catalog()))
    end)

    it("is reported when it uses a green connector at one end and a red one at the other", function()
      local entities, feeder = wired()
      feeder.wires[1][4] = defines.wire_connector_id.circuit_red

      assert.has_item_containing("green or the red connector", validator.validate(entities, circuit_catalog()))
    end)

    it("reports no problems for a red wire between them", function()
      local feeder, machine = inserter(1, 0, west), furnace(2, 0)
      local entities = blueprint_of(belt(0, 0), feeder, machine, pole(1, 1))
      builders.circuit_between(feeder, machine, "red")

      assert.are.same({}, validator.validate(entities, circuit_catalog()))
    end)

    it("is reported when it is longer than the reach of the circuit connection, 9 tiles unless the catalog says", function()
      local feeder, machine, far = inserter(1, 0, west), furnace(2, 0), furnace(20, 0)
      local entities = blueprint_of(belt(0, 0), feeder, machine, far, pole(1, 1))
      builders.circuit_between(feeder, far)

      assert.has_item_containing("circuit wire to #4 that is longer", validator.validate(entities, circuit_catalog()))
    end)

    it("is reported when it starts on an entity other than the one that lists it", function()
      local entities, feeder = wired()
      feeder.wires[1][1] = 99

      assert.has_item_containing("starts on another entity", validator.validate(entities, circuit_catalog()))
    end)

    describe("with a condition on the inserter", function()
      -- The inserter works while the signal of the uranium-235 is above 160, which the furnace reports to the wire when it has `read_contents`.
      local CONDITION = {circuit_enabled = true, circuit_condition = {first_signal = {name = "uranium-235"}, constant = 160, comparator = ">"}}

      it("is fine when a machine on its wire network reports what it holds", function()
        local entities, feeder = wired()
        feeder.control_behavior = CONDITION
        entities[3].control_behavior = {read_contents = true, include_in_crafting = true}

        assert.are.same({}, validator.validate(entities, circuit_catalog()))
      end)

      it("is reported when no machine on its wire network reports what it holds", function()
        local entities, feeder = wired()
        feeder.control_behavior = CONDITION

        assert.has_item_containing("no machine that reports what it holds", validator.validate(entities, circuit_catalog()))
      end)

      it("is reported when the machine that reports is on another wire network", function()
        local other = furnace(6, 0)
        other.control_behavior = {read_contents = true}
        local entities, feeder = wired(other)
        feeder.control_behavior = CONDITION

        assert.has_item_containing("no machine that reports what it holds", validator.validate(entities, circuit_catalog()))
      end)

      it("is not asked of an inserter that has no condition, whatever the machines report", function()
        local entities = wired()
        entities[3].control_behavior = {read_contents = true}

        assert.are.same({}, validator.validate(entities, circuit_catalog()))
      end)

      it("is fine when the machine that reports is on a red network and the inserter is on that red network, whatever a green wire joins", function()
        local feeder, machine, other = inserter(1, 0, west), furnace(2, 0), furnace(2, 2)
        local entities = blueprint_of(belt(0, 0), feeder, machine, other, pole(1, 1))
        builders.circuit_between(feeder, machine, "red")
        builders.circuit_between(machine, other, "green")
        feeder.control_behavior, machine.control_behavior = CONDITION, {read_contents = true}

        assert.are.same({}, validator.validate(entities, circuit_catalog()))
      end)

      it("is reported when the machine that reports is only on the network of the other colour: two networks of two colours do not meet", function()
        local feeder, machine, other = inserter(1, 0, west), furnace(2, 0), furnace(2, 2)
        local entities = blueprint_of(belt(0, 0), feeder, machine, other, pole(1, 1))
        builders.circuit_between(feeder, machine, "green")
        builders.circuit_between(machine, other, "red")
        feeder.control_behavior, other.control_behavior = CONDITION, {read_contents = true}

        assert.has_item_containing("no machine that reports what it holds", validator.validate(entities, circuit_catalog()))
      end)
    end)
  end)

  describe("inserters set to an item", function()
    it("are fine when the catalog says the inserter can be: the fast inserter", function()
      local fast = builders.fast_inserter(1, 0, west)
      fast.use_filters, fast.filters = true, {{index = 1, name = "iron-plate", quality = "normal", comparator = "="}}
      local entities = blueprint_of(belt(0, 0), fast, furnace(2, 0), pole(1, 1))

      assert.are.same({}, validator.validate(entities, a_catalog{}))
    end)

    it("are fine for the plain inserter too, which the game's data says can be set to five items", function()
      local plain = inserter(1, 0, west)
      plain.use_filters, plain.filters = true, {{index = 1, name = "iron-plate", quality = "normal", comparator = "="}}
      local entities = blueprint_of(belt(0, 0), plain, furnace(2, 0), pole(1, 1))

      assert.are.same({}, validator.validate(entities, a_catalog{}))
    end)

    it("are reported when the catalog says the inserter cannot be, as it does of a game that gives it no filters", function()
      local plain = inserter(1, 0, west)
      plain.use_filters, plain.filters = true, {{index = 1, name = "iron-plate", quality = "normal", comparator = "="}}
      local entities = blueprint_of(belt(0, 0), plain, furnace(2, 0), pole(1, 1))
      local catalog = a_catalog{}
      catalog[builders.NAMES.inserter].filters = nil

      assert.has_item_containing("set to an item", validator.validate(entities, catalog))
    end)

    it("are not asked for when the inserter takes whatever it finds", function()
      local entities = blueprint_of(belt(0, 0), inserter(1, 0, west), furnace(2, 0), pole(1, 1))

      assert.are.same({}, validator.validate(entities, a_catalog{}))
    end)
  end)

  describe("fluids, which machines take in through a pipe", function()
    -- A 3 x 3 assembling machine 2 at tile (5, 0) faces west, so its fluid connection is the tile (4, 1) beside the middle of its
    -- west side. An underground pipe from there runs west under the tiles 2 and 3, to its other end at (1, 1), and an ordinary
    -- pipe at (0, 1) is where the fluid comes in.
    local function catalog_with_machine()
      local catalog = a_catalog{}
      catalog["assembling-machine-2"] = {kind = "machine", width = 3, height = 3, fluid_input = true}
      return catalog
    end

    local function machine(tile_x, tile_y)
      return {name = "assembling-machine-2", position = require("scripts.core.grid").position(tile_x, tile_y, 3, 3), direction = west}
    end

    it("reports no problems when an underground pipe joins the fluid connection of a machine to a pipe that is open", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.are.same({}, problems)
    end)

    it("reports a machine when nothing stands at its fluid connection", function()
      local entities = blueprint_of(machine(5, 0), pipe(0, 1))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("has no pipe at its fluid connection", problems)
    end)

    it("reports a machine when the underground pipe at its fluid connection opens away from it", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, west), pipe_to_ground(1, 1, east), pipe(0, 1))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("has no pipe at its fluid connection", problems)
    end)

    it("reports an end of an underground pipe when no other end is behind it", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe(3, 1))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("no other end behind it within reach", problems)
    end)

    it("joins two ends of an underground pipe past an end that faces across their line", function()
      local entities = blueprint_of(
        machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(2, 1, north), pipe(2, 0), pipe(1, 0), pipe(0, 0), pipe(0, 1), pipe_to_ground(1, 1, west))
      local catalog = catalog_with_machine()
      catalog["pipe-to-ground"].caps = true -- the end that faces across closes the run of pipes above it

      assert.are.same({}, validator.validate(entities, catalog))
    end)

    it("accepts an end of an underground pipe with no other end that closes a run of pipes, for underground pipes that cap runs", function()
      local catalog = catalog_with_machine()
      catalog["pipe-to-ground"].caps = true
      local entities = blueprint_of(machine(5, 0), pipe(4, 1), pipe(3, 1), pipe_to_ground(2, 1, east))

      assert.are.same({}, validator.validate(entities, catalog))
    end)

    it("still reports an end with no other end that opens onto nothing, for underground pipes that cap runs", function()
      local catalog = catalog_with_machine()
      catalog["pipe-to-ground"].caps = true
      local entities = blueprint_of(machine(5, 0), pipe(4, 1), pipe(3, 1), pipe_to_ground(1, 1, west))

      local problems = validator.validate(entities, catalog)

      assert.has_item_containing("no other end behind it within reach", problems)
    end)

    it("reports an end of an underground pipe when the other end is further away than it reaches", function()
      local catalog = catalog_with_machine()
      catalog["pipe-to-ground"].reach = 2
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1))

      local problems = validator.validate(entities, catalog)

      assert.has_item_containing("no other end behind it within reach", problems)
    end)

    it("reports an end of an underground pipe when the end behind it opens the same way, so that the two do not join", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, east), pipe(0, 1))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("no other end behind it within reach", problems)
    end)

    it("reports a pipe that no machine takes fluid from", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1), pipe(9, 9))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("belongs to a network of pipes that no machine takes its fluid from", problems)
    end)

    it("does not join an ordinary pipe to the side of an underground pipe, which opens on one side only", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1), pipe(1, 0))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("belongs to a network of pipes that no machine takes its fluid from", problems)
    end)

    it("reports two machines when their pipes are two networks", function()
      local entities = blueprint_of(
        machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1),
        machine(5, 6), pipe_to_ground(4, 7, east), pipe_to_ground(1, 7, west), pipe(0, 7))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("takes its fluid from a network of pipes other than the first machine's", problems)
    end)

    it("reports no problems when two machines take their fluid from one pipe that runs along them", function()
      local entities = blueprint_of(
        machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west),
        machine(5, 3), pipe_to_ground(4, 4, east), pipe_to_ground(1, 4, west),
        pipe(0, 1), pipe(0, 2), pipe(0, 3), pipe(0, 4))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.are.same({}, problems)
    end)

    it("reports pipes when nothing is free beside them to bring the fluid to", function()
      local entities = blueprint_of(
        machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1),
        belt(-1, 1), belt(0, 0), belt(0, 2))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("no open end to bring the fluid to", problems)
    end)

    it("expects a pipe at a machine of a kind that takes a fluid only for some recipes when its recipe is one of them", function()
      local catalog = catalog_with_machine()
      catalog["assembling-machine-2"].fluid_input = {concrete = true}
      local wet = machine(5, 0)
      wet.recipe = "concrete"
      local entities = blueprint_of(wet, pipe(0, 1))

      local problems = validator.validate(entities, catalog)

      assert.has_item_containing("has no pipe at its fluid connection", problems)
    end)

    it("expects no pipe at a machine of a kind that takes a fluid only for some recipes when its recipe is another", function()
      local catalog = catalog_with_machine()
      catalog["assembling-machine-2"].fluid_input = {concrete = true}
      local dry = machine(5, 0)
      dry.recipe = "iron-stick"
      local entities = blueprint_of(dry)

      local problems = validator.validate(entities, catalog)

      assert.are.same({}, problems)
    end)

    it("expects no pipe at a machine of a kind that takes a fluid only for some recipes when it has no recipe", function()
      local catalog = catalog_with_machine()
      catalog["assembling-machine-2"].fluid_input = {concrete = true}
      local entities = blueprint_of(machine(5, 0))

      local problems = validator.validate(entities, catalog)

      assert.are.same({}, problems)
    end)

    -- A pump is two tiles long and joins the pipe beside the end it faces along: here it covers the tiles (-2, 1) and (-1, 1) and
    -- faces east, so its output is beside the pipe at (0, 1) and its input, (-3, 1), is where the fluid comes in. The pole at
    -- (-1, 0) powers it.
    local function pump(tile_x, tile_y, direction)
      return {name = builders.NAMES.pump, position = require("scripts.core.grid").position(tile_x, tile_y, 2, 1), direction = direction}
    end

    it("reports no problems when a pump faces the trunk of pipes, powered by a pole", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1), pump(-2, 1, east), pole(-1, 0))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.are.same({}, problems)
    end)

    it("reports a pump that no pipe is beside, so that it joins nothing", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1), pump(-5, 1, east), pole(-4, 0))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("belongs to a network of pipes that no machine takes its fluid from", problems)
    end)

    -- The trunk pipe at (0, 4) goes up under the belts at (0, 1) and (0, 2): an underground pipe from (0, 3), whose opening faces
    -- south to the trunk, to (0, 0), whose opening faces north to the pipe at (0, -1), where the fluid comes in.
    local function machine_with_trunk(...)
      return blueprint_of(machine(5, 3), pipe_to_ground(4, 4, east), pipe_to_ground(1, 4, west), pipe(0, 4), pipe(0, -1), belt(0, 1), belt(0, 2), ...)
    end

    it("reports no problems when an underground pipe goes up under two belts to the pipe where the fluid comes in", function()
      local entities = machine_with_trunk(pipe_to_ground(0, 3, defines.direction.south), pipe_to_ground(0, 0, north))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.are.same({}, problems)
    end)

    it("reports the ends of a vertical underground pipe when both face south, so that the two do not join", function()
      local entities = machine_with_trunk(pipe_to_ground(0, 3, defines.direction.south), pipe_to_ground(0, 0, defines.direction.south))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("no other end behind it within reach", problems)
    end)

    it("reports a pump that no pole powers", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1), pump(-2, 1, east))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("outside every pole's supply area", problems)
    end)

    -- A pump down a trunk of pipes covers the tiles (0, 2) and (0, 3) and faces south: its input is the pipe at (0, 1), which the machine's
    -- underground pipes join, and its output the pipe at (0, 4). It joins nothing on its sides.
    local function pump_down(tile_x, tile_y)
      return {name = builders.NAMES.pump, position = require("scripts.core.grid").position(tile_x, tile_y, 1, 2), direction = south}
    end

    it("reports no problems when a pump faces down a trunk of pipes, powered by a pole beside it", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1), pump_down(0, 2), pipe(0, 4), pole(1, 3))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.are.same({}, problems)
    end)

    it("reports a pump that faces down when no pole powers it", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1), pump_down(0, 2), pipe(0, 4))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("outside every pole's supply area", problems)
    end)

    it("reports a pipe beside a pump that faces down, which joins only the pipes above and under it", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1), pump_down(0, 2), pipe(0, 4), pipe(1, 2), pole(-1, 3))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("belongs to a network of pipes that no machine takes its fluid from", problems)
    end)

    it("reports a pump that faces down over a tile that another entity covers, which it covers two tiles of", function()
      local entities = blueprint_of(machine(5, 0), pipe_to_ground(4, 1, east), pipe_to_ground(1, 1, west), pipe(0, 1), pump_down(0, 2), belt(0, 3), pole(1, 3))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("overlaps pump #5 on tile 0,3", problems)
    end)

    it("reports nothing about pipes when no machine takes a fluid", function()
      local entities = blueprint_of(pipe(0, 0), pipe(1, 0))

      local problems = validator.validate(entities, a_catalog{})

      assert.are.same({}, problems)
    end)
  end)

  describe("machines with fixed fluid connections, one network of pipes for what they take and another for what they give", function()
    -- A machine of one tile at (0, 1) takes its fluid at the tile above it and gives its own at the tile under it: the pipes at (0, 0)
    -- and (0, 2).
    local function catalog_with_machine()
      local catalog = a_catalog{}
      catalog["valve"] = {kind = "machine", width = 1, height = 1, fluid_connections = {input = {{x = 0, y = -1}}, output = {{x = 0, y = 1}}}}
      return catalog
    end

    local function machine(direction)
      return {name = "valve", position = require("scripts.core.grid").position(0, 1), direction = direction}
    end

    it("reports no problems when each fluid has its pipes, which are open at an end", function()
      local entities = blueprint_of(machine(), pipe(0, 0), pipe(0, 2))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.are.same({}, problems)
    end)

    it("reports a machine when nothing stands at the connection of what it takes, and only that", function()
      local entities = blueprint_of(machine(), pipe(0, 2))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("has no pipe at its input fluid connection", problems)
      assert.are.equal(1, #problems)
    end)

    it("reports a machine when nothing stands at the connection of what it gives, and only that", function()
      local entities = blueprint_of(machine(), pipe(0, 0))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("has no pipe at its output fluid connection", problems)
      assert.are.equal(1, #problems)
    end)

    it("reports a machine when something that is not a pipe stands at its connection", function()
      local entities = blueprint_of(machine(), belt(0, 0), pipe(0, 2))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("has no pipe at its input fluid connection", problems)
    end)

    it("checks the pipes of a machine that only takes a fluid in", function()
      local catalog = a_catalog{}
      catalog["valve"] = {kind = "machine", width = 1, height = 1, fluid_connections = {input = {{x = 0, y = -1}}, output = {}}}
      local entities = blueprint_of(machine(), pipe(0, 0), pipe(5, 5))

      local problems = validator.validate(entities, catalog)

      assert.has_item_containing("belongs to a network of pipes that no machine takes its fluid from or gives its fluid to", problems)
    end)

    it("checks the pipes of a machine that only gives a fluid out", function()
      local catalog = a_catalog{}
      catalog["valve"] = {kind = "machine", width = 1, height = 1, fluid_connections = {input = {}, output = {{x = 0, y = 1}}}}
      local entities = blueprint_of(machine(), pipe(0, 2), pipe(5, 5))

      local problems = validator.validate(entities, catalog)

      assert.has_item_containing("belongs to a network of pipes that no machine takes its fluid from or gives its fluid to", problems)
    end)

    it("reports the pipes of what a machine takes and of what it gives when they are one network", function()
      local entities = blueprint_of(machine(), pipe(0, 0), pipe(0, 2), pipe(1, 0), pipe(1, 1), pipe(1, 2))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("are one network", problems)
    end)

    it("reports a pipe that is in neither network", function()
      local entities = blueprint_of(machine(), pipe(0, 0), pipe(0, 2), pipe(5, 5))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("belongs to a network of pipes that no machine takes its fluid from or gives its fluid to", problems)
    end)

    it("reports a network of pipes with no open end", function()
      -- the pipe at (0, 0) has a belt on each of its other three sides
      local entities = blueprint_of(machine(), pipe(0, 0), pipe(0, 2), belt(-1, 0), belt(1, 0), belt(0, -1))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("the pipes of the input fluid have no open end", problems)
    end)

    it("turns the connections of a machine that faces east a quarter clockwise: the fluid it takes comes in at its east side", function()
      local entities = blueprint_of(machine(east), pipe(1, 1), pipe(-1, 1))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.are.same({}, problems)
    end)

    it("reports a machine that faces east when its pipes stand where it faces north", function()
      local entities = blueprint_of(machine(east), pipe(0, 0), pipe(0, 2))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("has no pipe at its input fluid connection", problems)
    end)

    it("turns the connections of a machine that faces west a quarter counterclockwise: the fluid it takes comes in at its west side", function()
      local entities = blueprint_of(machine(west), pipe(-1, 1), pipe(1, 1))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.are.same({}, problems)
    end)

    describe("machines that name the network of their pipes, so that one takes what the other gives", function()
      local grid = require("scripts.core.grid")

      local function catalog_with_two()
        local catalog = a_catalog{}
        catalog["source"] = {kind = "machine", width = 1, height = 1, fluid_connections = {output = {{x = 0, y = 1}}}, networks = {output = "gas"}}
        catalog["sink"] = {kind = "machine", width = 1, height = 1, fluid_connections = {input = {{x = 0, y = -1}}}, networks = {input = "gas"}}
        return catalog
      end

      local function placed(name, tile_x, tile_y)
        return {name = name, position = grid.position(tile_x, tile_y)}
      end

      it("reports no problems when the pipe at the connection of one is the pipe at the connection of the other", function()
        local entities = blueprint_of(placed("source", 0, 1), placed("sink", 0, 3), pipe(0, 2))

        local problems = validator.validate(entities, catalog_with_two())

        assert.are.same({}, problems)
      end)

      it("reports the machine whose pipe is another network than the one of the same name", function()
        local entities = blueprint_of(placed("source", 0, 1), pipe(0, 2), placed("sink", 5, 3), pipe(5, 2))

        local problems = validator.validate(entities, catalog_with_two())

        assert.has_item_containing("is at a gas fluid connection that another network of pipes than the first one's serves", problems)
      end)
    end)

    describe("machines that take two fluids, a box for each, and that are mirrored", function()
      local grid = require("scripts.core.grid")

      -- The machine is 3 x 3, with a connection of the box "left" above its column 0 and one of "right" above its column 2 as it faces
      -- north; the tap gives into the network "left", through a pipe at tile (0, 0).
      local function catalog_with_duo()
        local catalog = a_catalog{}
        catalog["duo"] = {kind = "machine", width = 3, height = 3, fluid_connections = {left = {{x = 0, y = -1}}, right = {{x = 2, y = -1}}}}
        catalog["tap"] = {kind = "machine", width = 1, height = 1, fluid_connections = {output = {{x = 0, y = 1}}}, networks = {output = "left"}}
        return catalog
      end

      -- The duo's top-left tile is (0, 2), so its connections are the tiles (0, 1) and (2, 1).
      local function duo_with_tap(mirror)
        return blueprint_of(
          {name = "tap", position = grid.position(0, -1)}, pipe(0, 0), pipe(0, 1), pipe(2, 1),
          {name = "duo", position = grid.position(0, 2, 3, 3), mirror = mirror}
        )
      end

      it("reports no problems when the pipe of a box is at its connection and the network of its name is the one the pipe is in", function()
        local problems = validator.validate(duo_with_tap(nil), catalog_with_duo())

        assert.are.same({}, problems)
      end)

      it("puts the connections of a mirrored machine on the other column, which takes the box 'left' away from the pipe of the tap", function()
        local problems = validator.validate(duo_with_tap(true), catalog_with_duo())

        assert.has_item_containing("is at a left fluid connection that another network of pipes than the first one's serves", problems)
      end)
    end)

    it("reports a machine that faces south, which its connections are not worked out for", function()
      local entities = blueprint_of(machine(defines.direction.south), pipe(0, 0), pipe(0, 2))

      local problems = validator.validate(entities, catalog_with_machine())

      assert.has_item_containing("faces a way its fluid connections are not worked out for", problems)
    end)
  end)

  describe("how far a run of pipes spans", function()
    -- A pipe on each tile of the row 0 from the column `first` to `last`, added to `list`.
    local function pipes_along(list, first, last)
      for x = first, last do
        list[#list + 1] = pipe(x, 0)
      end
      return list
    end

    local function problems_of(list)
      return validator.validate(blueprint_of(table.unpack(list)), a_catalog{})
    end

    it("accepts a run of 320 tiles, as long as a pipeline may be", function()
      assert.are.same({}, problems_of(pipes_along({}, 0, 319)))
    end)

    it("reports a run of 321 tiles", function()
      assert.has_item_containing("is in a run of pipes 321 tiles long", problems_of(pipes_along({}, 0, 320)))
    end)

    it("counts the runs on either side of a pump apart", function()
      local list = pipes_along({}, 0, 199)
      list[#list + 1] = {name = "pump", position = require("scripts.core.grid").position(200, 0, 2, 1), direction = east}
      list[#list + 1] = pole(200, 1)

      assert.are.same({}, problems_of(pipes_along(list, 202, 400)))
    end)

    -- A pipe on each tile of the column 0 from the row `first` to `last`, added to `list`.
    local function pipes_down(list, first, last)
      for y = first, last do
        list[#list + 1] = pipe(0, y)
      end
      return list
    end

    it("reports a run of 401 pipes down a column", function()
      assert.has_item_containing("is in a run of pipes 401 tiles long", problems_of(pipes_down({}, 0, 400)))
    end)

    it("counts the runs above and under a pump that faces down apart", function()
      local list = pipes_down({}, 0, 199)
      list[#list + 1] = {name = "pump", position = require("scripts.core.grid").position(0, 200, 1, 2), direction = south}
      list[#list + 1] = pole(1, 201)

      assert.are.same({}, problems_of(pipes_down(list, 202, 400)))
    end)
  end)
end)
