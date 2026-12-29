-- tests/recipe_graph_test.lua
-- The graph of the recipes (scripts/generator/recipes/graph.lua) on the base game's own recipes, which this test names (the generator names none): which
-- things are raw, and which raws are free. The rules are those of .agents/special-recipes-plan.md.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local recipe_graph = require("scripts.generator.recipes.graph")

-- The raw things of the base game that the oil, the uranium and the barrels depend on.
local RAW_ITEMS = {"coal", "iron-ore", "copper-ore", "stone", "uranium-ore", "wood"}
local RAW_FLUIDS = {"crude-oil", "water", "steam"}
-- Things made from others, some of them of the loops of barrels and of the Kovarex process.
local MADE_ITEMS = {"iron-plate", "barrel", "solid-fuel", "plastic-bar", "sulfur", "uranium-235", "uranium-238", "crude-oil-barrel", "rocket-fuel"}
local MADE_FLUIDS = {"petroleum-gas", "light-oil", "heavy-oil", "lubricant", "sulfuric-acid"}

describe("the graph of the recipes", function()
  test("holds the recipes that make something and are not hidden, and who makes and takes what", function()
    local graph = recipe_graph.graph()
    assert(graph.by_name["advanced-oil-processing"], "advanced oil processing is not in the graph")
    assert(not graph.by_name["parameter-0"], "a placeholder of a blueprint parameter is in the graph")
    local oil = graph.by_name["advanced-oil-processing"]
    assert(#oil.products == 3 and #oil.ingredients == 2, "advanced oil processing takes two things and makes three")
    local makers = {}
    for _, recipe in ipairs(recipe_graph.makers_of("fluid", "petroleum-gas")) do
      makers[#makers + 1] = recipe.name
    end
    assert(table.concat(makers, ",") == "advanced-oil-processing,basic-oil-processing,coal-liquefaction,empty-petroleum-gas-barrel,light-oil-cracking",
      "the makers of petroleum gas are " .. table.concat(makers, ","))
    local takers = {}
    for _, recipe in ipairs(recipe_graph.takers_of("item", "uranium-238")) do
      takers[recipe.name] = true
    end
    assert(takers["kovarex-enrichment-process"] and takers["uranium-fuel-cell"], "the Kovarex process and the fuel cell do not take uranium-238")
    assert(not takers["uranium-processing"], "uranium processing takes uranium-238")
  end)

  test("marks the recipes that empty a barrel as taking apart what filling it puts together, and no other", function()
    local graph = recipe_graph.graph()
    for _, name in ipairs({"water", "crude-oil", "petroleum-gas", "light-oil", "heavy-oil", "lubricant", "sulfuric-acid"}) do
      assert(graph.by_name["empty-" .. name .. "-barrel"].undoes == name .. "-barrel", "the emptying of the barrel of " .. name .. " does not undo its filling")
      assert(graph.by_name[name .. "-barrel"].undoes == nil, "the filling of the barrel of " .. name .. " undoes something")
    end
    local undoing = {}
    for _, recipe in ipairs(graph.recipes) do
      if recipe.undoes then
        undoing[#undoing + 1] = recipe.name
      end
    end
    assert(#undoing == 7, "the recipes that undo another are " .. table.concat(undoing, ","))
    assert(graph.by_name["kovarex-enrichment-process"].undoes == nil, "the Kovarex process undoes a recipe")
  end)

  test("counts the average of a product that comes by chance", function()
    local products = {}
    for _, product in ipairs(recipe_graph.graph().by_name["uranium-processing"].products) do
      products[product.name] = product.amount
    end
    assert(math.abs(products["uranium-235"] - 0.007) < 1e-9, "uranium-235 of uranium processing averages " .. tostring(products["uranium-235"]))
    assert(math.abs(products["uranium-238"] - 0.993) < 1e-9, "uranium-238 of uranium processing averages " .. tostring(products["uranium-238"]))
  end)

  test("takes the ores, the oil in the ground, the water and the steam for raw, and what a recipe makes for made", function()
    for _, name in ipairs(RAW_ITEMS) do
      assert(recipe_graph.is_raw("item", name), name .. " is not raw")
    end
    for _, name in ipairs(RAW_FLUIDS) do
      assert(recipe_graph.is_raw("fluid", name), name .. " is not raw")
    end
    for _, name in ipairs(MADE_ITEMS) do
      assert(not recipe_graph.is_raw("item", name), name .. " is raw")
    end
    for _, name in ipairs(MADE_FLUIDS) do
      assert(not recipe_graph.is_raw("fluid", name), name .. " is raw")
    end
  end)

  test("takes water for the only free raw of the game, and the crude oil of a patch that runs out, the ores and the steam for scarce", function()
    local free = {}
    for name in pairs(prototypes.fluid) do
      if recipe_graph.is_free("fluid", name) then
        free[#free + 1] = name
      end
    end
    assert(table.concat(free, ",") == "water", "the free raws of the game are " .. table.concat(free, ","))
    for _, name in ipairs({"crude-oil", "steam"}) do
      assert(not recipe_graph.is_free("fluid", name), name .. " is free")
    end
    for _, name in ipairs(RAW_ITEMS) do
      assert(not recipe_graph.is_free("item", name), name .. " is free")
    end
  end)

  test("lists the raw items and fluids of the game, for the owner to see", function()
    local raw = {}
    for name in pairs(prototypes.item) do
      if recipe_graph.is_raw("item", name) and #recipe_graph.takers_of("item", name) > 0 then
        raw[#raw + 1] = "item " .. name
      end
    end
    for name in pairs(prototypes.fluid) do
      if recipe_graph.is_raw("fluid", name) then
        raw[#raw + 1] = "fluid " .. name
      end
    end
    table.sort(raw)
    log("RAW THINGS THAT SOME RECIPE TAKES\n" .. table.concat(raw, "\n"))
  end)
end)
