-- spec/layout/finishing/poles_spec.lua
-- Joining the poles of the columns of a blueprint into one network (see scripts/layout/finishing/poles.lua). Positions are tiles
-- (see scripts/core/grid.lua): a pole on tile (7, 0) is at position (7.5, 0.5). A wire is stored once, on the pole it
-- starts from, as {from number, connector, to number, connector}.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local grid = require("scripts.core.grid")
local poles = require("scripts.layout.finishing.poles")

local NAMES = builders.NAMES
local CONNECTOR = defines.wire_connector_id.pole_copper
local SMALL_WIRE = NAMES.pole_wire_distance -- 7.5: poles are put at most 7 apart
local MEDIUM_WIRE = builders.POLES.medium.wire_distance -- 9: poles are put at most 8.5 apart

-- A pole with the number it has in the blueprint.
local function numbered_pole(number, tile_x, tile_y)
  local pole = builders.pole(tile_x, tile_y)
  pole.entity_number = number
  return pole
end

-- The bridge for a blueprint that has these poles, whose wire holds `wire_distance` tiles: bridge poles are added to the
-- same list.
local function bridge_for(entities, wire_distance, taken)
  return {entities = entities, taken = taken or {}, pole = NAMES.pole, wire_distance = wire_distance}
end

describe("poles", function()
  describe("joining groups of poles", function()
    it("wires the nearest pair of poles of two groups", function()
      local near_end, far_end = numbered_pole(2, 3, 0), numbered_pole(1, 0, 0)
      local first, second = numbered_pole(3, 6, 0), numbered_pole(4, 20, 0)

      poles.join({{far_end, near_end}, {first, second}})

      assert.are.same({{2, CONNECTOR, 3, CONNECTOR}}, near_end.wires)
    end)

    it("wires nothing else", function()
      local far_end, near_end = numbered_pole(1, 0, 0), numbered_pole(2, 3, 0)
      local first, second = numbered_pole(3, 6, 0), numbered_pole(4, 20, 0)

      poles.join({{far_end, near_end}, {first, second}})

      assert.is_nil(far_end.wires)
      assert.is_nil(first.wires)
      assert.is_nil(second.wires)
    end)

    it("joins the nearest group first, and the next to the nearest pole of the poles joined so far", function()
      local west, middle, east = numbered_pole(1, 0, 0), numbered_pole(2, 5, 0), numbered_pole(3, 10, 0)

      poles.join({{west}, {east}, {middle}})

      assert.are.same({{{1, CONNECTOR, 2, CONNECTOR}}, {{2, CONNECTOR, 3, CONNECTOR}}}, {west.wires, middle.wires})
    end)

    it("leaves out a group with no pole", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 5, 0)

      poles.join({{west}, {}, {east}})

      assert.are.same({{1, CONNECTOR, 2, CONNECTOR}}, west.wires)
    end)

    it("keeps the first of two pairs that are equally near", function()
      local first, second = numbered_pole(1, 0, 0), numbered_pole(2, 0, 10)
      local between = numbered_pole(3, 5, 5) -- 7.07 tiles from both

      poles.join({{first, second}, {between}})

      assert.are.same({{1, CONNECTOR, 3, CONNECTOR}}, first.wires)
      assert.is_nil(second.wires)
    end)

    it("joins the first of two groups that are equally near first", function()
      local middle, east, west = numbered_pole(1, 0, 0), numbered_pole(2, 5, 0), numbered_pole(3, -5, 0)

      poles.join({{middle}, {east}, {west}})

      assert.are.same({{1, CONNECTOR, 2, CONNECTOR}, {1, CONNECTOR, 3, CONNECTOR}}, middle.wires)
    end)

    it("starts from the first group that has a pole when the groups before it have none", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 5, 0)

      poles.join({{}, {west}, {east}})

      assert.are.same({{1, CONNECTOR, 2, CONNECTOR}}, west.wires)
    end)

    it("wires nothing for one group", function()
      local only = numbered_pole(1, 0, 0)

      poles.join({{only}})

      assert.is_nil(only.wires)
    end)

    it("wires poles that are far apart when there is no bridge, as the original design does", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 30, 0)

      poles.join({{west}, {east}})

      assert.are.same({{1, CONNECTOR, 2, CONNECTOR}}, west.wires)
    end)
  end)

  describe("bridging poles that are further apart than a wire reaches", function()
    it("wires poles that are exactly as far apart as a wire reaches without a pole between", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 7, 0)
      local entities = {west, east}

      poles.join({{west}, {east}}, bridge_for(entities, SMALL_WIRE))

      assert.are.equal(2, #entities)
    end)

    it("puts a pole as far toward the other pole as a wire reaches when they are further apart than that", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 8, 0)
      local entities = {west, east}

      poles.join({{west}, {east}}, bridge_for(entities, SMALL_WIRE))

      assert.are.same({x = 7.5, y = 0.5}, entities[3].position)
    end)

    it("names and numbers the pole it adds after the entities already there", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 14, 0)
      local entities = {west, east}

      poles.join({{west}, {east}}, bridge_for(entities, SMALL_WIRE))

      assert.are.same({NAMES.pole, 3}, {entities[3].name, entities[3].entity_number})
    end)

    it("wires the first pole to the new one and the new one to the second", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 14, 0)
      local entities = {west, east}

      poles.join({{west}, {east}}, bridge_for(entities, SMALL_WIRE))

      assert.are.same({{{1, CONNECTOR, 3, CONNECTOR}}, {{3, CONNECTOR, 2, CONNECTOR}}}, {west.wires, entities[3].wires})
    end)

    it("keeps the pole off a tile that holds something and goes as far as it can on a free one", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 14, 0)
      local entities = {west, east}

      poles.join({{west}, {east}}, bridge_for(entities, SMALL_WIRE, {[grid.key(7, 0)] = true})) -- the tile it would have used

      assert.are.same({{x = 6.5, y = 0.5}, {x = 13.5, y = 0.5}}, {entities[3].position, entities[4].position})
    end)

    it("chains as many poles as the gap needs", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 21, 0)
      local entities = {west, east}

      poles.join({{west}, {east}}, bridge_for(entities, SMALL_WIRE))

      assert.are.same({{x = 7.5, y = 0.5}, {x = 14.5, y = 0.5}}, {entities[3].position, entities[4].position})
    end)

    it("does not put a second pole on the tile of the first", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 14, 0)
      local taken = {}

      poles.join({{west}, {east}}, bridge_for({west, east}, SMALL_WIRE, taken))

      assert.is_true(taken[grid.key(7, 0)])
    end)

    it("wires medium poles that are 8 tiles apart without a pole between, which a small pole's wire would not hold", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 8, 0)
      local entities = {west, east}

      poles.join({{west}, {east}}, bridge_for(entities, MEDIUM_WIRE))

      assert.are.equal(2, #entities)
    end)

    it("puts a pole as far toward the other pole as a medium pole's wire reaches, 8 tiles of the 9 it holds", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 10, 0)
      local entities = {west, east}

      poles.join({{west}, {east}}, bridge_for(entities, MEDIUM_WIRE))

      assert.are.same({x = 8.5, y = 0.5}, entities[3].position)
    end)

    -- Columns `first` to `last` taken in rows 3 to 17: a tall block with free tiles above it.
    local function a_wall(first, last)
      local taken = {}
      for x = first, last do
        for y = 3, 17 do
          taken[grid.key(x, y)] = true
        end
      end
      return taken
    end

    it("goes by the next nearest pair when there is no room between the nearest two", function()
      local west_top, west_middle = numbered_pole(1, 0, 0), numbered_pole(2, 0, 10)
      local east_top, east_middle = numbered_pole(3, 9, 0), numbered_pole(4, 8, 10)
      local entities = {west_top, west_middle, east_top, east_middle}

      poles.join({{west_top, west_middle}, {east_top, east_middle}}, bridge_for(entities, SMALL_WIRE, a_wall(1, 7)))

      assert.are.same({{x = 7.5, y = 0.5}, {{1, CONNECTOR, 5, CONNECTOR}}}, {entities[5].position, west_top.wires})
    end)

    it("leaves no pole behind from a pair it could not bridge", function()
      local west_top, west_middle = numbered_pole(1, 0, 0), numbered_pole(2, 0, 10)
      local east_top, east_middle = numbered_pole(3, 17, 0), numbered_pole(4, 16, 10)
      local entities = {west_top, west_middle, east_top, east_middle}

      poles.join({{west_top, west_middle}, {east_top, east_middle}}, bridge_for(entities, SMALL_WIRE, a_wall(8, 15)))

      assert.are.same({6, {x = 7.5, y = 0.5}, {x = 14.5, y = 0.5}}, {#entities, entities[5].position, entities[6].position})
    end)

    it("gives up, saying so, when no free tile within reach is nearer to the other pole", function()
      local west, east = numbered_pole(1, 0, 0), numbered_pole(2, 14, 0)
      local taken = {}
      for x = -8, 16 do
        for y = -8, 8 do
          taken[grid.key(x, y)] = true
        end
      end

      assert.has_error(function() poles.join({{west}, {east}}, bridge_for({west, east}, SMALL_WIRE, taken)) end, "poles: no room for a pole between two poles")
    end)
  end)

  describe("choosing the pairs to wire", function()
    -- The pairs the first version of `poles.join` wired, with no bridge: it looked at every pole joined and every pole of every group that waits at each
    -- step, and took the closest pair (the first of equally near ones, in the order of the poles joined and of the groups) of the first closest group.
    -- Written out here as the one the faster version has to give the same pairs as.
    local function reference_links(groups)
      local waiting, joined, links = {}, {}, {}
      for _, group in ipairs(groups) do
        waiting[#waiting + 1] = group
      end
      for _, pole in ipairs(table.remove(waiting, 1)) do
        joined[#joined + 1] = pole
      end
      while #waiting > 0 do
        local best, best_index
        for index, group in ipairs(waiting) do
          local pair
          for _, pole in ipairs(joined) do
            for _, other in ipairs(group) do
              local apart = math.sqrt((pole.position.x - other.position.x) ^ 2 + (pole.position.y - other.position.y) ^ 2)
              if not pair or apart < pair.distance then
                pair = {from = pole, to = other, distance = apart}
              end
            end
          end
          if not best or pair.distance < best.distance then
            best, best_index = pair, index
          end
        end
        links[#links + 1] = best.from.entity_number .. ">" .. best.to.entity_number
        for _, pole in ipairs(table.remove(waiting, best_index)) do
          joined[#joined + 1] = pole
        end
      end
      table.sort(links)
      return links
    end

    -- The pairs `poles.join` wired, as the same text.
    local function wired_links(groups)
      local links = {}
      poles.join(groups)
      for _, group in ipairs(groups) do
        for _, pole in ipairs(group) do
          for _, wire in ipairs(pole.wires or {}) do
            links[#links + 1] = wire[1] .. ">" .. wire[3]
          end
        end
      end
      table.sort(links)
      return links
    end

    -- Groups of poles on whole tiles of a small square, which makes many pairs equally near, from a fixed sequence of numbers.
    local function random_groups(seed)
      local state = seed
      local function next_number(limit)
        state = (state * 1103515245 + 12345) % 2147483648
        return state % limit
      end
      local groups, number = {}, 0
      for _ = 1, 2 + next_number(11) do
        local group = {}
        for _ = 1, 1 + next_number(6) do
          number = number + 1
          group[#group + 1] = numbered_pole(number, next_number(25), next_number(25))
        end
        groups[#groups + 1] = group
      end
      return groups
    end

    it("wires the same pairs as looking at every pole of every group at each step, for forty sets of groups with many equally near pairs", function()
      for seed = 1, 40 do
        local expected = reference_links(random_groups(seed))

        local found = wired_links(random_groups(seed))

        assert.are.same(expected, found, "seed " .. seed)
      end
    end)
  end)
end)
