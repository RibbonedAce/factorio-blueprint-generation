-- spec/layout/builder_belt_tiers_spec.lua
-- A column of a chain drawn with another tier of belts for one of its belts (`bpgen.StageLayout.belt_tiers`, scripts/layout/builder/belts.lua): only the
-- belts of that kind change their name, nothing moves, and the belts that have no tier of their own keep the blueprint's. A belt has one tier from end to end.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local builders = require("spec.support.builders")
local layout = require("scripts.layout")
local grid = require("scripts.core.grid")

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

    describe("a column that takes from three woven belts", function()
      local TIER_A = {belt = "a-belt", underground = "a-underground", splitter = "a-splitter"}
      local TIER_B = {belt = "b-belt", underground = "b-underground", splitter = "b-splitter"}
      local TIER_C = {belt = "c-belt", underground = "c-underground", splitter = "c-splitter"}
      local shape = {machine_size = 3, input_inserters = 3, input_belts = {a = 1, b = 1, c = 1}, output_inserters = 2}

      -- The entities of a column of `machines` machines with the tiers given for its belts, and the names that list every tier in use.
      local function entities_with(machines, belt_tiers)
        local names = builders.medium_pole_names()
        names.tiers = {BASE, TIER_A, TIER_B, TIER_C}
        local stage = {machine_count = machines, machine = NAMES.machine, shape = shape, suppliers = {}, belt_tiers = belt_tiers}
        return layout.chain_block({stage}, names, {product_belt = true}).entities
      end

      -- The entities of a column of two machines with the tiers given for its belts, and how many of them have each name.
      local function counts_with(belt_tiers)
        local counts = {}
        for _, entity in ipairs(entities_with(2, belt_tiers)) do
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

      it("keeps every underground belt's entrance and exit in one tier, for a column of any number of machines", function()
        for machines = 1, 9 do
          local ends = {}
          for _, entity in ipairs(entities_with(machines, {a = TIER_A, b = TIER_B, c = TIER_C})) do
            if entity.type == "input" or entity.type == "output" then
              local counts = ends[entity.name] or {input = 0, output = 0}
              counts[entity.type] = counts[entity.type] + 1
              ends[entity.name] = counts
            end
          end
          for name, counts in pairs(ends) do
            assert.are.equal(counts.input, counts.output, name .. " has an entrance without an exit, or an exit without an entrance, with " .. machines .. " machines")
          end
        end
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
