-- spec/layout/builder_belt_tiers_spec.lua
-- A column of a chain drawn with another tier of belts for one of its belts (`bpgen.StageLayout.belt_tiers`, scripts/layout/builder_belts.lua): only the
-- belts of that kind change their name, nothing moves, and the belts that have no tier of their own keep the blueprint's.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.grid")

local NAMES = builders.NAMES

describe("layout", function()
  describe("a column drawn with another tier of belts for its output belt", function()
    local FAST = {belt = "fast-transport-belt", underground = "fast-underground-belt", splitter = "fast-splitter"}
    local BASE = {belt = NAMES.belt, underground = NAMES.underground, splitter = NAMES.splitter}
    local ASSEMBLER = "assembling-machine-1"
    local first_shape = {machine_size = 3, input_inserters = 1, output_inserters = 1}
    local second_shape = {machine_size = 3, input_inserters = 2, output_inserters = 1}

    -- Two columns, the first (furnaces) with the tiers given for its belts, and the names that list every tier in use.
    local function chain(belt_tiers)
      local names = builders.medium_pole_names()
      names.tiers = belt_tiers and {BASE, FAST} or nil
      return layout.build_chain({
        {machine_count = 3, load = 3, machine = NAMES.machine, shape = first_shape, belt_tiers = belt_tiers},
        {machine_count = 2, load = 2, machine = ASSEMBLER, shape = second_shape},
      }, names)
    end

    -- The tile columns the belts of one name are in, sorted.
    local function columns_of(entities, name)
      local seen, found = {}, {}
      for _, entity in ipairs(entities) do
        local column = grid.top_left_tile(entity.position).x
        if entity.name == name and not seen[column] then
          seen[column] = true
          found[#found + 1] = column
        end
      end
      table.sort(found)
      return found
    end

    local function positions_of(entities)
      local found = {}
      for _, entity in ipairs(entities) do
        found[#found + 1] = entity.position.x .. "," .. entity.position.y .. " " .. tostring(entity.direction)
      end
      table.sort(found)
      return found
    end

    it("draws every belt with the blueprint's belt when no column is given a tier", function()
      local entities = chain(nil)

      assert.are.same({}, columns_of(entities, FAST.belt))
      assert.is_true(#columns_of(entities, BASE.belt) >= 2)
    end)

    it("draws the output belt of the column with the tier it was given, and its input belt with the blueprint's", function()
      local entities = chain({out = FAST})

      local fast, base = columns_of(entities, FAST.belt), columns_of(entities, BASE.belt)

      assert.are.equal(1, #fast) -- the one belt between the two columns
      assert.is_true(#base >= 1) -- the input belt of the first column, and the output belt of the second
      for _, column in ipairs(base) do
        assert.are_not.equal(fast[1], column)
      end
    end)

    it("moves nothing: every entity stands where it stood, facing the same way, with only the belts of one column renamed", function()
      local plain, tiered = chain(nil), chain({out = FAST})

      assert.are.same(positions_of(plain), positions_of(tiered))
      assert.are.equal(#plain, #tiered)
    end)

    describe("a stretch of the output belt that has a tier of its own", function()
      -- The producer with the stretches given for its output belt, and the consumer after it: a consumer with more machines than the producer takes
      -- the belt south, one with fewer takes it north (see `share_belt` in scripts/layout/chain.lua).
      local function stretched_by_belt(producer, consumer, by_belt)
        local names = builders.medium_pole_names()
        names.tiers = {BASE, FAST}
        return layout.build_chain({
          {machine_count = producer, load = producer, machine = NAMES.machine, shape = first_shape, belt_stretches = by_belt},
          {machine_count = consumer, load = consumer, machine = ASSEMBLER, shape = second_shape},
        }, names)
      end

      local function stretched(producer, consumer, stretches)
        return stretched_by_belt(producer, consumer, stretches and {out = stretches} or nil)
      end

      -- The tile rows of the belts named `name` in the tile columns `columns`, from the top.
      local function rows_in(entities, name, columns)
        local rows = {}
        for _, entity in ipairs(entities) do
          local tile = grid.top_left_tile(entity.position)
          if entity.name == name and columns[tile.x] then
            rows[#rows + 1] = tile.y
          end
        end
        table.sort(rows)
        return rows
      end

      -- The tile columns the stretch's belts are in, as a set.
      local function columns_of_fast(entities)
        local set = {}
        for _, column in ipairs(columns_of(entities, FAST.belt)) do
          set[column] = true
        end
        return set
      end

      it("draws the head of a belt that runs south with it, and the rest of the belt with the tier of the belt", function()
        local entities = stretched(4, 6, {{first = 1, last = 2, tier = FAST}})
        local columns = columns_of_fast(entities)

        local fast, base = rows_in(entities, FAST.belt, columns), rows_in(entities, BASE.belt, columns)

        assert.is_true(#fast > 0 and #base > 0)
        assert.is_true(fast[#fast] < base[1]) -- every fast tile is above every basic one: the head is the top
      end)

      it("draws the head of a belt that runs north with it: the bottom, which the machines at the bottom put their product on first", function()
        local entities = stretched(6, 4, {{first = 1, last = 2, tier = FAST}})
        local columns = columns_of_fast(entities)

        local fast, base = rows_in(entities, FAST.belt, columns), rows_in(entities, BASE.belt, columns)

        assert.is_true(#fast > 0 and #base > 0)
        assert.is_true(base[#base] < fast[1]) -- every fast tile is below every basic one
      end)

      it("draws the tail of a belt that runs south with it: the rows of the last machines of the column that takes from it, to the end of the belt", function()
        local entities = stretched(4, 6, {{first = 1, last = 2, tail = true, tier = FAST}})
        local columns = columns_of_fast(entities)

        local fast, base = rows_in(entities, FAST.belt, columns), rows_in(entities, BASE.belt, columns)

        assert.is_true(#fast > 0 and #base > 0)
        assert.is_true(base[#base] < fast[1]) -- every fast tile is below every basic one: the tail is the bottom
      end)

      it("draws the tail of a belt that runs north with it: the top, where the flow ends", function()
        local entities = stretched(6, 4, {{first = 1, last = 2, tail = true, tier = FAST}})
        local columns = columns_of_fast(entities)

        local fast, base = rows_in(entities, FAST.belt, columns), rows_in(entities, BASE.belt, columns)

        assert.is_true(#fast > 0 and #base > 0)
        assert.is_true(fast[#fast] < base[1]) -- every fast tile is above every basic one
      end)

      it("draws the tail of the first input belt of the first column with it, to the last input inserter", function()
        local entities = stretched_by_belt(6, 8, {a = {{first = 1, last = 2, tail = true, tier = FAST}}})
        local columns = columns_of_fast(entities)

        local fast, base = rows_in(entities, FAST.belt, columns), rows_in(entities, BASE.belt, columns)

        assert.is_true(#fast > 0 and #base > 0)
        assert.is_true(base[#base] < fast[1]) -- the belt runs south, so its tail is at the bottom
      end)

      it("moves nothing for a stretch at the tail either", function()
        local plain = stretched(6, 8, nil)

        assert.are.same(positions_of(plain), positions_of(stretched(6, 8, {{first = 1, last = 3, tail = true, tier = FAST}})))
        assert.are.same(positions_of(plain), positions_of(stretched_by_belt(6, 8, {a = {{first = 1, last = 3, tail = true, tier = FAST}}})))
      end)

      it("draws a stretch in the middle of the belt with its tier, between two stretches of the tier of the belt", function()
        local entities = stretched(6, 8, {{first = 2, last = 3, tier = FAST}})
        local columns = columns_of_fast(entities)

        local fast, base = rows_in(entities, FAST.belt, columns), rows_in(entities, BASE.belt, columns)

        assert.is_true(base[1] < fast[1] and fast[#fast] < base[#base]) -- basic tiles above it and below it
        for _, row in ipairs(base) do
          assert.is_true(row < fast[1] or row > fast[#fast]) -- and none among its rows
        end
      end)

      it("covers more tiles the more machines the stretch has", function()
        local function fast_tiles(entities)
          local count = 0
          for _, entity in ipairs(entities) do
            count = count + (entity.name == FAST.belt and 1 or 0)
          end
          return count
        end

        local short = fast_tiles(stretched(6, 8, {{first = 1, last = 1, tier = FAST}}))
        local long = fast_tiles(stretched(6, 8, {{first = 1, last = 3, tier = FAST}}))

        assert.is_true(short > 0)
        assert.is_true(long > short)
      end)

      it("moves nothing: the same entities stand where they stood, whatever the stretches", function()
        local plain, stretches = stretched(6, 8, nil), stretched(6, 8, {{first = 1, last = 3, tier = FAST}})

        assert.are.same(positions_of(plain), positions_of(stretches))
        assert.are.equal(#plain, #stretches)
      end)
    end)

    describe("a column that takes from three woven belts", function()
      local TIER_A = {belt = "a-belt", underground = "a-underground", splitter = "a-splitter"}
      local TIER_B = {belt = "b-belt", underground = "b-underground", splitter = "b-splitter"}
      local TIER_C = {belt = "c-belt", underground = "c-underground", splitter = "c-splitter"}
      local shape = {machine_size = 3, input_inserters = 3, input_belts = {a = 1, b = 1, c = 1}, output_inserters = 2}

      -- The entities of a column of two machines with the tiers given for its belts, and how many of them have each name.
      local function counts_with(belt_tiers)
        local names = builders.medium_pole_names()
        names.tiers = {BASE, TIER_A, TIER_B, TIER_C}
        local stage = {machine_count = 2, machine = NAMES.machine, shape = shape, suppliers = {}, belt_tiers = belt_tiers}
        local counts = {}
        for _, entity in ipairs(layout.chain_block({stage}, names, {product_belt = true}).entities) do
          counts[entity.name] = (counts[entity.name] or 0) + 1
        end
        return counts
      end

      it("draws the undergrounds and splitters of each belt with the tier of that belt", function()
        local counts = counts_with({a = TIER_A, b = TIER_B, c = TIER_C})

        assert.is_true((counts[TIER_A.underground] or 0) > 0) -- belt a goes under the others in hops
        assert.are.equal(nil, counts[TIER_B.underground]) -- belt b has none
        assert.is_true((counts[TIER_C.underground] or 0) > 0) -- belt c goes under belt b to its taps
        assert.are.equal(nil, counts[TIER_A.splitter]) -- belt a has no splitter
        assert.is_true((counts[TIER_B.splitter] or 0) > 0 and (counts[TIER_C.splitter] or 0) > 0)
      end)

      it("draws what has no tier of its own with the blueprint's, and nothing of a belt that was given one with it", function()
        local counts = counts_with({b = TIER_B})

        assert.is_true((counts[BASE.underground] or 0) > 0) -- the hops of belt a and the undergrounds of belt c
        assert.is_true((counts[BASE.splitter] or 0) > 0) -- the splitters of the trunk of belt c
        assert.is_true((counts[TIER_B.splitter] or 0) > 0) -- the splitters of the trunk of belt b, which has a tier of its own
        assert.are.equal(nil, counts[TIER_B.underground]) -- belt b has no undergrounds
      end)

      -- The entities of a column of `machines` machines with the stretches given for its belts (by letter), and the tiers listed.
      local function entities_with_stretches(machines, stretches)
        local names = builders.medium_pole_names()
        names.tiers = {BASE, TIER_A, TIER_B, TIER_C}
        local stage = {machine_count = machines, machine = NAMES.machine, shape = shape, suppliers = {}, belt_stretches = stretches}
        return layout.chain_block({stage}, names, {product_belt = true}).entities
      end

      -- How many undergrounds of each name are an entrance and how many an exit.
      local function ends_by_name(entities)
        local ends = {}
        for _, entity in ipairs(entities) do
          if entity.type == "input" or entity.type == "output" then
            local counts = ends[entity.name] or {input = 0, output = 0}
            counts[entity.type] = counts[entity.type] + 1
            ends[entity.name] = counts
          end
        end
        return ends
      end

      it("draws the tail of each woven belt with the tier of its stretch, and keeps every underground belt's entrance and exit in one tier", function()
        local entities = entities_with_stretches(8, {
          a = {{first = 1, last = 3, tail = true, tier = TIER_A}},
          b = {{first = 1, last = 3, tail = true, tier = TIER_B}},
          c = {{first = 1, last = 3, tail = true, tier = TIER_C}},
        })

        local ends = ends_by_name(entities)

        assert.is_true(ends[TIER_A.underground] ~= nil and ends[TIER_C.underground] ~= nil) -- the stretches of a and c have undergrounds of their own
        assert.is_true(ends[BASE.underground] ~= nil) -- and the rest of those belts is drawn with the blueprint's
        for name, counts in pairs(ends) do
          assert.are.equal(counts.input, counts.output, name .. " has an entrance without an exit, or an exit without an entrance")
        end
      end)

      it("moves nothing for stretches of the woven belts", function()
        local plain = entities_with_stretches(8, nil)
        local stretched = entities_with_stretches(8, {a = {{first = 1, last = 3, tail = true, tier = TIER_A}}, c = {{first = 2, last = 5, tail = true, tier = TIER_C}}})

        assert.are.same(positions_of(plain), positions_of(stretched))
      end)

      it("moves nothing: the same entities stand where they stood, whatever the tiers", function()
        local plain, tiered = counts_with(nil), counts_with({a = TIER_A, b = TIER_B, c = TIER_C})
        local plain_total, tiered_total = 0, 0
        for _, count in pairs(plain) do
          plain_total = plain_total + count
        end
        for _, count in pairs(tiered) do
          tiered_total = tiered_total + count
        end

        assert.are.equal(plain_total, tiered_total)
      end)
    end)

    it("draws the input belt of the first column with the tier it was given for belt a", function()
      local entities = chain({a = FAST})

      local fast = columns_of(entities, FAST.belt)

      assert.are.equal(1, #fast) -- the input belt that the first column draws itself
      assert.is_true(fast[1] < columns_of(entities, BASE.belt)[#columns_of(entities, BASE.belt)])
    end)
  end)
end)
