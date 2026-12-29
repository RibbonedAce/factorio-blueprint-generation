-- spec/planner/chain_coproducts_spec.lua
-- Two made ingredients of a step that one recipe makes together (the uranium-235 and the uranium-238 of uranium processing) are one step of the
-- chain, not two columns of the same machines (see `grouped` in scripts/planner/chain.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil

local chain = require("scripts.planner.chain")
local builders = require("spec.support.builders")

local amount_of = builders.amount_of

-- A way to make something: a recipe called `name` that eats one of each ingredient and makes the products, `{item, amount}` pairs.
---@param name string|nil
---@param ingredient_names string[]
---@param products {[1]: string, [2]: number}[]
---@return bpgen.Production
local function production(name, ingredient_names, products)
  local ingredients, made = {}, {}
  for index, ingredient in ipairs(ingredient_names) do
    ingredients[index] = amount_of(1, ingredient)
  end
  for index, product in ipairs(products) do
    made[index] = amount_of(product[2], product[1])
  end
  return {recipe = {name = name, energy = 1, ingredients = ingredients, products = made}, machine = "machine"}
end

-- A lookup over a table of items to how each is made; an item that is missing is raw.
---@param table_of_items table<string, bpgen.Production>
---@return bpgen.RecipeLookup
local function lookup_in(table_of_items)
  return function(item)
    local entry = table_of_items[item]
    if entry == nil then
      return nil, "no-recipe"
    end
    return entry
  end
end

-- The items of the suppliers of a step, in order.
---@param stage bpgen.ChainStage
---@return string[]
local function supplier_items(stage)
  local items = {}
  for index, supplier in ipairs(stage.suppliers) do
    items[index] = supplier.item
  end
  return items
end

describe("chain", function()
  describe("resolve, for a step whose made ingredients one recipe makes together", function()
    -- A recipe that splits ore into a little of a rare item and much of a common one, and a cell made of a plate, the rare item and the common one.
    local split = production("split", {"ore"}, {{"rare", 0.007}, {"common", 0.993}})
    local function lookup(listed)
      return lookup_in{
        cell = production("cell", listed or {"plate", "rare", "common"}, {{"cell", 1}}),
        plate = production("plate-recipe", {"iron-ore"}, {{"plate", 1}}), rare = split, common = split,
      }
    end

    it("makes one step of both, headed by the item the recipe makes least of, with the other as its coproduct", function()
      local stage = chain.resolve("cell", lookup())

      assert.are.same({"plate", "rare"}, supplier_items(stage))
      assert.are.same({"common"}, stage.suppliers[2].coproducts)
    end)

    it("heads the step with the rare item whichever of the two the recipe lists first", function()
      local stage = chain.resolve("cell", lookup({"plate", "common", "rare"}))

      assert.are.same({"plate", "rare"}, supplier_items(stage))
      assert.are.same({"common"}, stage.suppliers[2].coproducts)
    end)

    it("puts the step where the first of the two stood among the suppliers", function()
      local stage = chain.resolve("cell", lookup({"common", "plate", "rare"}))

      assert.are.same({"rare", "plate"}, supplier_items(stage))
    end)

    it("gives the step the steps below it of the recipe that makes them, which eats the ore, a raw item", function()
      local stage = chain.resolve("cell", lookup())

      assert.are.same({}, stage.suppliers[2].suppliers)
      assert.is_nil(stage.suppliers[2].raw_item)
    end)

    it("does not take the coproduct for a raw ingredient of the step above", function()
      local stage = chain.resolve("cell", lookup())

      assert.is_nil(stage.raw_item)
    end)

    it("gives a step with no coproducts none", function()
      local stage = chain.resolve("cell", lookup())

      assert.is_nil(stage.suppliers[1].coproducts)
    end)

    it("leaves two ingredients made by two recipes as two steps", function()
      local apart = lookup_in{
        cell = production("cell", {"rare", "common"}, {{"cell", 1}}),
        rare = production("rare-recipe", {"ore"}, {{"rare", 1}}), common = production("common-recipe", {"ore"}, {{"common", 1}}),
      }

      local stage = chain.resolve("cell", apart)

      assert.are.same({"rare", "common"}, supplier_items(stage))
      assert.is_nil(stage.suppliers[1].coproducts)
    end)

    it("leaves two ingredients made by recipes that have no name as two steps, as the labels of other specs are", function()
      local unnamed = lookup_in{
        cell = production("cell", {"rare", "common"}, {{"cell", 1}}),
        rare = production(nil, {"ore"}, {{"rare", 1}}), common = production(nil, {"ore"}, {{"common", 1}}),
      }

      assert.are.same({"rare", "common"}, supplier_items(chain.resolve("cell", unnamed)))
    end)

    it("still refuses a step that has more than eight made ingredients, however many of them one recipe makes", function()
      local names, table_of_items = {"rare", "common"}, {rare = split, common = split}
      for index = 1, 7 do
        names[#names + 1] = "part" .. index
        table_of_items["part" .. index] = production("part-recipe-" .. index, {"iron-ore"}, {{"part" .. index, 1}})
      end
      table_of_items.cell = production("cell", names, {{"cell", 1}})

      local stage, reason = chain.resolve("cell", lookup_in(table_of_items))

      assert.is_nil(stage)
      assert.are.equal("several-crafted", reason)
    end)

    it("gives no coproduct when the step above eats only one of the items the recipe makes", function()
      -- the cell takes the rare item only: the common one is not its ingredient
      local stage = chain.resolve("cell", lookup({"plate", "rare"}))

      assert.are.same({"plate", "rare"}, supplier_items(stage))
      assert.is_nil(stage.suppliers[2].coproducts)
    end)
  end)
end)
