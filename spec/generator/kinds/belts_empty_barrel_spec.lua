-- spec/generator/kinds/belts_empty_barrel_spec.lua
-- The recipes that empty a barrel: each takes the filled barrel and gives 50 units of its fluid by a pipe and the empty barrel on a belt. The blueprint is
-- the one that fills the barrels of that fluid (the barrels are made of steel, the fluid comes in by a pipe or from the machines that make it) with a last
-- column of machines that empty them: the fluid leaves by a pipe east of their belt, and the barrels go into chests at the end of the belt. The rate is in
-- units of the fluid a minute, and the message names the barrels that go into the chests. The stand-ins of the game are those of
-- spec/support/oil_game.lua, with the recipes of the barrels that the game has; the fluids that machines make are made as they are for the barrels that fill.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local grid = require("scripts.grid")
local oil_game = require("spec.support.oil_game")
local validator = require("spec.support.blueprint_validator")

local fake_force = builders.fake_force
local west = defines.direction.west

local CHESTS = {"wooden-chest", "iron-chest", "steel-chest", "storage-chest"}

-- What each recipe makes at the most on basic belts, and what the blueprint has at a few rates: the machines that empty the barrels, and the chests that
-- the barrels (and what an oil blueprint leaves over) go into.
local CASES = {
  {recipe = "empty-water-barrel", fluid = "water", rates = {1, 500, 3000, 9000}, most = "9000", emptiers = {1, 1, 1, 2}},
  {recipe = "empty-crude-oil-barrel", fluid = "crude-oil", rates = {1, 3000, 9000}, most = "9000", emptiers = {1, 1, 2}},
  {recipe = "empty-petroleum-gas-barrel", fluid = "petroleum-gas", rates = {1, 3000, 9000}, most = "9000", emptiers = {1, 1, 2}},
  {recipe = "empty-sulfuric-acid-barrel", fluid = "sulfuric-acid", rates = {1, 1500, 4500}, most = "4500", emptiers = {1, 1, 1}},
  {recipe = "empty-heavy-oil-barrel", fluid = "heavy-oil", rates = {1, 1764, 5294.11}, most = "5294.11", emptiers = {1, 1, 1}},
  {recipe = "empty-light-oil-barrel", fluid = "light-oil", rates = {1, 3000, 9000}, most = "9000", emptiers = {1, 1, 2}},
  {recipe = "empty-lubricant-barrel", fluid = "lubricant", rates = {1, 1764, 5294.11}, most = "5294.11", emptiers = {1, 1, 1}},
}

local function the_game(changes)
  _G.prototypes = oil_game.the_cracking_game(changes)
end

-- The blueprint of a recipe for a rate, for a force that has the splitter and the underground belt the barrels need (the steel of a barrel takes fuel from a belt).
local function built(recipe, rate, force)
  return generator.generate(recipe, rate, force or fake_force{})
end

local function count_with(entities, test)
  local count = 0
  for _, entity in ipairs(entities) do
    count = count + (test(entity) and 1 or 0)
  end
  return count
end

describe("a recipe that empties a barrel", function()
  before_each(function()
    the_game()
  end)

  for _, case in ipairs(CASES) do
    describe(case.recipe, function()
      it("builds the blueprint through the validator at each rate up to the most, with a pipe for the fluid and chests for the barrels", function()
        for _, rate in ipairs(case.rates) do
          local result, message = built(case.recipe, rate)

          assert.is_not_nil(result, message and message[1])
          assert.are.same({}, validator.validate(oil_game.named_emptying(result.entities), oil_game.emptying_catalog()), case.recipe .. " at " .. rate)
          assert.has_consecutive_numbers(result.entities)
        end
      end)

      it("has the machines that empty the barrels in a column of its own, facing west, one for each", function()
        for index, rate in ipairs(case.rates) do
          local result = built(case.recipe, rate)

          local emptiers = {}
          for _, entity in ipairs(result.entities) do
            if entity.recipe == case.recipe then
              emptiers[#emptiers + 1] = entity
            end
          end
          assert.are.equal(case.emptiers[index], #emptiers, "at " .. rate)
          for _, emptier in ipairs(emptiers) do
            assert.are.equal(west, emptier.direction)
          end
        end
      end)

      it("has two ends of an underground pipe for each machine that empties barrels, east of them", function()
        local result = built(case.recipe, case.rates[#case.rates])

        local emptiers, ends = {}, 0
        for _, entity in ipairs(result.entities) do
          if entity.recipe == case.recipe then
            emptiers[#emptiers + 1] = grid.top_left_tile(entity.position, 3, 3).x
          end
        end
        for _, entity in ipairs(result.entities) do
          if entity.name == "pipe-to-ground" and grid.top_left_tile(entity.position).x > emptiers[1] then
            ends = ends + 1
          end
        end
        assert.are.equal(2 * #emptiers, ends)
      end)

      it("says the rate in " .. case.fluid .. " and the barrels that go into chests", function()
        local result = built(case.recipe, case.rates[2])

        assert.is_true(result.description:find(case.fluid .. ": ", 1, true) == 1, result.description)
        local kept = result.message[4]
        assert.are.equal("blueprint-generation.kept-into-chests", kept[1])
        assert.are.equal("item-name.barrel", kept[2][2][3][1])
      end)

      it("makes barrels for the rate that the fluid takes: one for each 50 units", function()
        local result = built(case.recipe, case.rates[2])

        local made = tonumber(result.message[2][2]) -- the fluid made a minute, in the message
        local kept = tonumber(result.message[4][2][2][2]) -- the barrels that go into chests
        assert.is_true(math.abs(kept - made / 50) < 0.01, made .. " units and " .. kept .. " barrels")
        assert.is_true(made >= case.rates[2])
      end)

      it("refuses a rate above the most, " .. case.most .. " a minute", function()
        local result, message = built(case.recipe, tonumber(case.most) + 1)

        assert.is_nil(result)
        assert.are.same({"blueprint-generation.error-rate-too-high", case.most}, message)
      end)

      it("says the most it makes for the window", function()
        assert.are.same({"blueprint-generation.max-rate", case.most}, generator.max_rate_message(case.recipe, fake_force{}))
      end)

      it("is refused while the force has not unlocked the recipe", function()
        local result, message = built(case.recipe, 10, fake_force{locked = {case.recipe}})

        assert.is_nil(result)
        assert.are.equal("blueprint-generation.error-locked", message[1])
      end)
    end)
  end

  describe("what it refuses", function()
    it("refuses a force that has no chest to put the barrels in, and names the fluid", function()
      local result, message = built("empty-water-barrel", 10, fake_force{locked = CHESTS})

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-fluid-output-chest", {"fluid-name.water"}}, message)
    end)

    it("refuses without a force, which has no chest known and no splitter for the steel of the barrels", function()
      local result = generator.generate("empty-water-barrel", 10, nil)

      assert.is_nil(result)
    end)

    it("refuses a machine whose connection for what it gives is not on the side opposite to the one it takes", function()
      local odd = builders.a_machine{
        crafting_speed = 0.75, size = 3, pipe_boxes = {
          {production_type = "input", position = {x = 0, y = -1}, direction = defines.direction.north},
          {production_type = "output", position = {x = 0, y = -1}, direction = defines.direction.north},
        },
      }
      the_game({machines = builders.merged(oil_game.machines_with_assembler_3(), {["assembling-machine-2"] = odd, ["assembling-machine-3"] = odd})})

      local result, message = built("empty-water-barrel", 10)

      assert.is_nil(result)
      assert.are.same({"blueprint-generation.error-fluid-output-unsupported", {"fluid-name.water"}}, message)
    end)
  end)

  describe("the chests of the barrels", function()
    it("are as many as the barrels a minute take inserters of the best kind the force has: one at 1 barrel, more at the most", function()
      local small, large = built("empty-water-barrel", 1), built("empty-water-barrel", 9000)

      local function chests(result)
        return count_with(result.entities, function(entity) return entity.name:find("chest", 1, true) ~= nil end)
      end
      assert.are.equal(1, chests(small))
      assert.are.equal(2, chests(large))
    end)

    it("are of the best kind the force has researched", function()
      local result = built("empty-water-barrel", 10, fake_force{locked = {"iron-chest", "steel-chest", "storage-chest"}})

      assert.are.equal(1, count_with(result.entities, function(entity) return entity.name == "wooden-chest" end))
    end)
  end)

  describe("a blueprint of the recipe that fills the barrels of a raw fluid", function()
    for _, recipe in ipairs({"water-barrel", "crude-oil-barrel"}) do
      it("is as it was for " .. recipe .. ", with no pipe east of its belt and no chest", function()
        local result = built(recipe, 10)

        assert.are.same({}, validator.validate(oil_game.named_emptying(result.entities), oil_game.emptying_catalog()))
        assert.are.equal(0, count_with(result.entities, function(entity) return entity.name:find("chest", 1, true) ~= nil end))
      end)
    end
  end)
end)
