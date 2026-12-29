-- scripts/planner/chain.lua
-- Works out the steps that turn raw items into the item the player wants: the item is
-- made from ingredients, each of which is raw or made from ingredients of its own, and so
-- on until everything is raw. Pure: it knows nothing of the game, only of a `lookup`
-- function that says how an item is made.
--
-- The result is a tree of steps, each with the steps that make its made ingredients. Ingredients that one
-- recipe makes together (the two uranium items of uranium processing) are one step, the one it makes least
-- of heading it and the others its `coproducts`. A
-- step whose ingredients are all raw has none (the first step of a chain). A step with one
-- made ingredient is fed by a straight chain of steps, or by a step with several inputs (a
-- column on top of the column that takes them). A step with two to eight made
-- ingredients is fed by that many blocks, one on each lane of its input belts (two lanes
-- a belt, and a second belt for the third and fourth, reached by long-handed inserters or
-- woven with the first, a third woven belt for the fifth and sixth, and a fourth belt, taken
-- from the rows between the machines, for the seventh and eighth: see
-- scripts/layout/rows.lua, scripts/layout/weave.lua and scripts/layout/weave/gap.lua). A step
-- with made ingredients and one raw ingredient is fed by the blocks that make the first
-- and by a belt of the second, which takes a lane too (`ChainStage.raw_item`). The
-- following are refused:
--   * a step with more than eight made ingredients (it needs more lanes than four belts have);
--   * a step with made ingredients and more than eight ingredients in all, or more than one
--     raw ingredient (a belt of raw items fills both lanes, so it is side-loaded onto a
--     lane of its own, and only one is laid out);
--   * a step with one made ingredient and a raw one, when the made one is itself made from
--     two or more inputs (a column that takes two things on top of a block with several
--     inputs is not laid out yet).

local chain = {}

-- The most made ingredients a step can have, and the most ingredients in all of a step that
-- has any: one for each lane of its four input belts (a force that cannot weave the fourth, or the third, refuses the step, see
-- `stage_checks.belts_problem`). And the most raw ones that go with them.
local MOST_MADE_INGREDIENTS = 8
local MOST_INGREDIENTS = 8
local MOST_RAW_INGREDIENTS = 1

-- An ingredient that something makes, with how it is made.
---@class bpgen.MadeIngredient
---@field name string
---@field production bpgen.Production
---@field coproducts? string[]  the other ingredients that the same recipe makes (see `grouped`)

-- The ingredients of a recipe that something makes, with how each is made.
-- Raw ingredients are left out. Returns nil, reason and the item when the way an
-- ingredient is made cannot be used.
---@param production bpgen.Production
---@param lookup bpgen.RecipeLookup
---@return bpgen.MadeIngredient[]|nil crafted
---@return bpgen.ChainReason|nil reason
---@return string|nil item  the ingredient with the problem
local function crafted_ingredients(production, lookup)
  local crafted = {}
  for _, ingredient in ipairs(production.recipe.ingredients) do
    local made, reason = lookup(ingredient.name)
    if made then
      crafted[#crafted + 1] = {name = ingredient.name, production = made}
    elseif reason ~= "no-recipe" then
      ---@cast reason bpgen.ChainReason -- an item the lookup could not give is always given with a reason
      return nil, reason, ingredient.name
    end
  end
  return crafted
end

-- Why a step cannot be built from its made ingredients, or nil when it can: when it has
-- more than eight, or more than eight ingredients in all, or more than one raw one.
---@param production bpgen.Production
---@param crafted bpgen.MadeIngredient[]  its made ingredients
---@return bpgen.ChainReason|nil
local function branching_reason(production, crafted)
  if #crafted > MOST_MADE_INGREDIENTS then
    return "several-crafted"
  end
  local ingredients = #production.recipe.ingredients
  if #crafted > 0 and (ingredients > MOST_INGREDIENTS or ingredients - #crafted > MOST_RAW_INGREDIENTS) then
    return "extra-ingredient"
  end
  return nil
end

-- The raw ingredient that goes with the made ones, or nil when every ingredient is made (or
-- none is). `branching_reason` has left room for one at most.
---@param production bpgen.Production
---@param crafted bpgen.MadeIngredient[]  its made ingredients
---@return string|nil
local function raw_ingredient(production, crafted)
  if #crafted == 0 then
    return nil
  end
  for _, ingredient in ipairs(production.recipe.ingredients) do
    local is_made = false
    for _, made in ipairs(crafted) do
      is_made = is_made or made.name == ingredient.name
    end
    if not is_made then
      return ingredient.name
    end
  end
  return nil
end

-- How many of `item` one craft of the recipe makes.
---@param recipe bpgen.Recipe
---@param item string
---@return number
local function amount_in(recipe, item)
  ---@type number
  local amount = 0
  for _, product in ipairs(recipe.products) do
    if product.name == item then
      amount = amount + product.amount
    end
  end
  return amount
end

-- The ingredient of a group that one recipe makes together to be asked for: the one the recipe makes least of (the first of equals), so
-- that the machines are counted for the scarce item and make the others in excess. Gives it with the names of the others as its
-- `coproducts`, in the recipe's order.
---@param members bpgen.MadeIngredient[]  made by one recipe, at least two
---@return bpgen.MadeIngredient
local function head_of(members)
  local head = assert(members[1], "chain: a group made by one recipe has a member")
  for _, made in ipairs(members) do
    if amount_in(made.production.recipe, made.name) < amount_in(head.production.recipe, head.name) then
      head = made
    end
  end
  local coproducts = {}
  for _, made in ipairs(members) do
    if made ~= head then
      coproducts[#coproducts + 1] = made.name
    end
  end
  return {name = head.name, production = head.production, coproducts = coproducts}
end

-- The made ingredients split into groups, each the ingredients that one recipe makes, in the order of the first of each. A recipe with no
-- name is its own (the specs of this module have none).
---@param crafted bpgen.MadeIngredient[]
---@return bpgen.MadeIngredient[][]
local function groups_of(crafted)
  local by_recipe, groups = {}, {}
  for _, made in ipairs(crafted) do
    local name = made.production.recipe.name
    local group = name and by_recipe[name]
    if not group then
      group = {}
      groups[#groups + 1] = group
      if name then
        by_recipe[name] = group
      end
    end
    group[#group + 1] = made
  end
  return groups
end

-- The made ingredients of a step, with those that one recipe makes together put into one, which stands where the first of them did: the two
-- uranium items of uranium processing, which one column of machines makes, are one step with a coproduct, and not two columns of the same
-- machines. An ingredient that no other shares its recipe with stays as it is.
---@param crafted bpgen.MadeIngredient[]
---@return bpgen.MadeIngredient[]
local function grouped(crafted)
  local result = {}
  for _, group in ipairs(groups_of(crafted)) do
    result[#result + 1] = #group == 1 and group[1] or head_of(group)
  end
  return result
end

-- How many things a step takes from other steps and from belts: one for each step that makes an ingredient, and one
-- for a raw ingredient that goes with them.
---@param stage bpgen.ChainStage|bpgen.StageData  anything with `suppliers` and `raw_item`
---@return integer
function chain.input_count(stage)
  return #stage.suppliers + (stage.raw_item and 1 or 0)
end

-- The step for `item` once the steps that make its made ingredients are known, or nil
-- and why not: a step with one made ingredient and a raw one cannot be fed by a step with
-- two inputs (a fork further down was refused where it started).
---@param item string
---@param production bpgen.Production
---@param suppliers bpgen.ChainStage[]
---@param raw_item string|nil  the raw ingredient that goes with the made ones
---@return bpgen.ChainStage|nil
---@return bpgen.ChainReason|nil reason
---@return string|nil item  the item the reason is about
local function stage_of(item, production, suppliers, raw_item)
  if #suppliers == 1 and raw_item and chain.input_count(suppliers[1]) > 1 then
    return nil, "fork-in-chain", item
  end
  return {
    item = item, recipe = production.recipe, machine = production.machine, fuel = production.fuel,
    suppliers = suppliers, raw_item = raw_item,
  }
end

-- The step that makes `item`, with the steps that make its ingredients, in the recipe's
-- order. `seen` holds the items on the way down from the item asked for, to catch a
-- recipe that loops (two ingredients may share an item below them: that is no loop).
---@param item string
---@param production bpgen.Production
---@param lookup bpgen.RecipeLookup
---@param seen table<string, true>
---@return bpgen.ChainStage|nil
---@return bpgen.ChainReason|nil reason
---@return string|nil item  the item the reason is about
local function stage_for(item, production, lookup, seen)
  local crafted, reason, culprit = crafted_ingredients(production, lookup)
  if not crafted then
    return nil, reason, culprit
  end
  local branching = branching_reason(production, crafted)
  if branching then
    return nil, branching, item
  end
  local suppliers = {}
  for index, ingredient in ipairs(grouped(crafted)) do
    if seen[ingredient.name] == true then
      return nil, "cycle", ingredient.name
    end
    seen[ingredient.name] = true
    local supplier, supplier_reason, supplier_item = stage_for(ingredient.name, ingredient.production, lookup, seen)
    seen[ingredient.name] = nil
    if not supplier then
      return nil, supplier_reason, supplier_item
    end
    supplier.coproducts = ingredient.coproducts
    suppliers[index] = supplier
  end
  return stage_of(item, production, suppliers, raw_ingredient(production, crafted))
end

-- The step that makes `item`, with the steps that make what it needs. On failure
-- returns nil, a reason (see `bpgen.ChainReason`) and the item the reason is about.
---@param item string
---@param lookup bpgen.RecipeLookup
---@return bpgen.ChainStage|nil stage
---@return bpgen.ChainReason|nil reason
---@return string|nil item
function chain.resolve(item, lookup)
  local production, reason = lookup(item)
  if production then
    return stage_for(item, production, lookup, {[item] = true})
  end
  return nil, reason, item
end

return chain
