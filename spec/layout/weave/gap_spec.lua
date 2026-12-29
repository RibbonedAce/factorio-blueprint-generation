-- spec/layout/weave/gap_spec.lua
-- The fourth belt of the woven input belts, belt d (scripts/layout/weave/gap.lua): taken from the three rows between the two machines of each pair, which a
-- column of 3 x 3 machines has no beacon in. The plan is drawn from the source of the belts, so a gap follows every second machine, the last of an odd number
-- having a gap of its own after it.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local weave = require("scripts.layout.weave")
local weave_gap = require("scripts.layout.weave.gap")

-- The patterns of belts a, b and c that a column with a fourth belt may have.
local PATTERNS = {
  abc = {a = 1, b = 1, c = 1, d = 1},
  aba = {a = 2, b = 1, d = 1},
  bba = {a = 1, b = 2, d = 1},
}
local MOST_MACHINES = 13

-- The tile of each entry of the plan, as "column,row" (a splitter takes two columns).
local function tiles_of(plan)
  local taken = {}
  for _, entry in ipairs(plan.tiles) do
    local columns = entry.kind == "splitter" and 2 or 1
    for offset = 0, columns - 1 do
      local key = (entry.column + offset) .. "," .. entry.row
      assert.is_nil(taken[key], "two tiles at " .. key)
      taken[key] = entry
    end
  end
  return taken
end

-- The plan of a pattern with that many machines.
local function plan_of(name, machines)
  return weave.plan(PATTERNS[name], machines, weave_gap.ROWS)
end

describe("the fourth belt of the weave", function()
  for name in pairs(PATTERNS) do
    describe("with the pattern " .. name, function()
      it("puts no two tiles on one tile, for one to " .. MOST_MACHINES .. " machines", function()
        for machines = 1, MOST_MACHINES do
          tiles_of(plan_of(name, machines))
        end
      end)

      it("takes belt d with one inserter for each machine, from a gap that is next to it", function()
        for machines = 1, MOST_MACHINES do
          local plan = plan_of(name, machines)
          assert.are.equal(machines, #plan.gap_inserters, machines .. " machines")
          for _, inserter in ipairs(plan.gap_inserters) do
            assert.are.equal(weave.INSERTERS + 2, inserter.column)
            assert.is_true(inserter.row >= 0 and inserter.row < plan.row_count, "an inserter outside the machines' rows")
          end
        end
      end)

      it("has a gap after every second machine, the last of an odd number having one of its own", function()
        for machines = 1, MOST_MACHINES do
          local splitters = 0
          for _, entry in ipairs(plan_of(name, machines).tiles) do
            splitters = splitters + ((entry.kind == "splitter" and entry.column == weave_gap.TRUNK) and 1 or 0)
          end
          assert.are.equal(math.ceil(machines / 2), splitters, machines .. " machines")
        end
      end)

      it("starts belt d at the first gap and keeps the three columns of its trunk and tap to itself in the rows of a gap", function()
        for machines = 1, MOST_MACHINES do
          local plan = plan_of(name, machines)
          local taken = tiles_of(plan)
          local first = plan.starts.d
          assert.is_not_nil(taken[weave_gap.TRUNK .. "," .. first], "the first gap has a splitter")
          for column = weave_gap.TAP, weave_gap.ENTRANCE do
            for _, entry in ipairs(plan.tiles) do
              if entry.column == column and entry.row == first + 1 then
                assert.is_true(entry.kind == "belt" or entry.kind == "entrance", "something else than the tap at column " .. column)
              end
            end
          end
        end
      end)
    end)
  end

  it("takes its tap under the trunks and belt a in one underground belt that spans what a basic one spans, and no more", function()
    local plan = plan_of("abc", 2)

    local entrance, exit
    for _, entry in ipairs(plan.tiles) do
      if entry.way == "east" and entry.kind == "entrance" and entry.column == weave_gap.ENTRANCE then
        entrance = entry
      elseif entry.way == "east" and entry.kind == "exit" and entry.column == weave.INSERTERS then
        exit = entry
      end
    end

    assert.is_not_nil(entrance)
    assert.is_not_nil(exit)
    assert.are.equal(entrance.row, exit.row)
    assert.are.equal(weave.REACH, exit.column - entrance.column)
  end)

  it("has an inserter facing each machine of a pair: one picking up from the north and one from the south", function()
    local plan = plan_of("abc", 2)

    local picks = {}
    for _, inserter in ipairs(plan.gap_inserters) do
      picks[#picks + 1] = inserter.pick
    end

    assert.are.same({"north", "south"}, picks)
  end)

  it("has no inserter facing south for a machine with no machine after the gap", function()
    local plan = plan_of("abc", 1)

    assert.are.equal(1, #plan.gap_inserters)
    assert.are.equal("north", plan.gap_inserters[1].pick)
  end)

  it("refuses a fourth belt where the gap is not three rows or the machines are not 3 x 3", function()
    assert.has_error(function() weave.plan(PATTERNS.abc, 2, 2) end)
    assert.has_error(function() weave.plan(PATTERNS.abc, 2, nil) end)
    assert.has_error(function() weave.plan(PATTERNS.abc, 2, weave_gap.ROWS, 9) end)
  end)

  it("leaves the plan of three belts as it was: no tiles in the columns of belt d, no inserters of the rows between machines", function()
    local plan = weave.plan({a = 1, b = 1, c = 1}, 4, 3)

    assert.is_nil(plan.gap_inserters)
    assert.is_nil(plan.starts.d)
    for _, entry in ipairs(plan.tiles) do
      assert.is_true(entry.column > weave_gap.ENTRANCE - 1 or entry.column < weave_gap.TRUNK, "a tile of belt d in a plan with three belts")
    end
  end)
end)
