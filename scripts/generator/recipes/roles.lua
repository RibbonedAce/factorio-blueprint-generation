-- scripts/generator/recipes/roles.lua
-- What the recipes of the game are for, read from the graph of the recipes (scripts/generator/recipes/graph.lua) by the rules of
-- .agents/special-recipes-plan.md and not named in the config: for a recipe that makes several things, the recipes that turn its other products
-- into the one asked for (the crackings of oil, the Kovarex process), the one recipe that turns what is left into a single item, and the product
-- the picker starts with. Part of the generator (scripts/generator.lua). Nothing here names a recipe, an item or a fluid.

local parts = require("scripts.generator.parts")
local policies = require("scripts.generator.parts.policies")
local recipe_graph = require("scripts.generator.recipes.graph")

local recipe_roles = {}

---@class bpgen.Made  a thing a craft makes more of than it takes (or, with a negative amount, takes more of than it makes)
---@field key string
---@field kind bpgen.ThingKind
---@field name string
---@field amount number

---@class bpgen.Edge  a recipe that turns one thing of a set of products into another
---@field recipe string
---@field from string  the key of the thing it takes
---@field to string  the key of the thing it makes
---@field ratio number  how much of `to` a craft makes for each unit of `from` it takes
---@field raw_items integer  how many raw items from outside the set it takes

---@class bpgen.Path
---@field ratio number  how much of the end a unit of the start makes
---@field via bpgen.Edge[]  the converters on the way, the fewest

---@class bpgen.Handling  what is done with the other products of a recipe, for the product asked for
---@field converters string[]  the recipes that turn the other products towards the product asked for, or into the one the leftover recipe takes, in the order the fluids pass them
---@field leftover string|nil  the recipe that turns what is left into one item
---@field unsunk string[]  the names of the things left that no recipe turns into an item
---@field fluids_stuck boolean  whether one of them is a fluid, which cannot be carried off or stored: the recipe cannot be built for this product

local MOST_RAW_ITEMS = 1 -- the raw items a recipe of a chain may take besides what is in the chain (owner 2026-12-25), the free raws not counted
local TOLERANCE = 1e-9

-- What a craft makes (positive) or takes (negative) of each thing, by key: a thing that a recipe both takes and makes counts only for the difference.
---@param recipe bpgen.GraphRecipe
---@return table<string, bpgen.Made>
local function net_of(recipe)
  return parts.memo("net of " .. recipe.name, function()
    local net = {}
    local function add(flow, sign)
      local key = recipe_graph.key(flow.kind, flow.name)
      net[key] = net[key] or {key = key, kind = flow.kind, name = flow.name, amount = 0}
      net[key].amount = net[key].amount + sign * flow.amount
    end
    for _, flow in ipairs(recipe.products) do
      add(flow, 1)
    end
    for _, flow in ipairs(recipe.ingredients) do
      add(flow, -1)
    end
    return net
  end)
end

-- The things of a net that have the sign (1 for made, -1 for taken), by key.
---@param net table<string, bpgen.Made>
---@param sign integer
---@return bpgen.Made[]
local function entries(net, sign)
  local list = {}
  for _, entry in pairs(net) do
    if sign * entry.amount > TOLERANCE then
      list[#list + 1] = entry
    end
  end
  table.sort(list, function(first, second) return first.key < second.key end)
  return list
end

-- How many of the things that are not in the set are raw items the map gives, or nil when one of them is neither such an item nor free (a made thing,
-- a fluid that runs out, a raw that nothing on the map gives).
---@param things bpgen.Made[]
---@param inside table<string, any>
---@return integer|nil
local function outside_items(things, inside)
  local items = 0
  for _, thing in ipairs(things) do
    if not inside[thing.key] then
      if thing.kind == "item" and recipe_graph.is_obtainable("item", thing.name) then
        items = items + 1
      elseif not recipe_graph.is_free(thing.kind, thing.name) then
        return nil
      end
    end
  end
  return items
end

---@param things bpgen.Made[]
---@param inside table<string, any>
---@return boolean
local function all_inside(things, inside)
  for _, thing in ipairs(things) do
    if not inside[thing.key] then
      return false
    end
  end
  return true
end

-- Adds the edges of a recipe that turns things of the set into others of it: it makes nothing outside the set (tipping the balance makes no
-- side product of its own), takes at least one thing of the set, and takes besides only free raws and at most `MOST_RAW_ITEMS` raw item.
---@param edges bpgen.Edge[]
---@param candidate bpgen.GraphRecipe
---@param inside table<string, any>
local function add_edges(edges, candidate, inside)
  local net = net_of(candidate)
  local made, taken = entries(net, 1), entries(net, -1)
  local items = outside_items(taken, inside)
  if not items or items > MOST_RAW_ITEMS or not all_inside(made, inside) then
    return
  end
  for _, from in ipairs(taken) do
    for _, to in ipairs(inside[from.key] and made or {}) do
      edges[#edges + 1] = {recipe = candidate.name, from = from.key, to = to.key, ratio = to.amount / -from.amount, raw_items = items}
    end
  end
end

-- The converters of a recipe's products: the edges of the recipes that turn one of them into another.
---@param recipe bpgen.GraphRecipe
---@param inside table<string, any>  the products by key
---@return bpgen.Edge[]
local function converter_edges(recipe, inside)
  local edges = {}
  for _, candidate in ipairs(recipe_graph.graph().recipes) do
    if candidate ~= recipe and not candidate.undoes then
      add_edges(edges, candidate, inside)
    end
  end
  return edges
end

---@param list bpgen.Edge[]
---@param edge bpgen.Edge
---@return bpgen.Edge[]
local function appended(list, edge)
  local copy = {table.unpack(list)}
  copy[#copy + 1] = edge
  return copy
end

-- The things a thing can be turned into by the converters, with the shortest way to each (the first by recipe name when two are as short). The
-- product asked for is never turned into anything else.
---@param start string  a key
---@param edges bpgen.Edge[]
---@param wanted string  the key of the product asked for
---@return table<string, bpgen.Path>
local function paths_from(start, edges, wanted)
  ---@type table<string, bpgen.Path>
  local found = {[start] = {ratio = 1, via = {}}}
  local queue, head = {start}, 1
  while head <= #queue do
    local at = queue[head]
    head = head + 1
    for _, edge in ipairs(edges) do
      if edge.from == at and edge.from ~= wanted and not found[edge.to] then
        found[edge.to] = {ratio = found[at].ratio * edge.ratio, via = appended(found[at].via, edge)}
        queue[#queue + 1] = edge.to
      end
    end
  end
  return found
end

-- Splits the other products into those a converter can turn into the one asked for (with the converters on the way) and those it cannot.
---@param others bpgen.Made[]
---@param edges bpgen.Edge[]
---@param wanted string
---@return table<string, bpgen.Edge>
---@return bpgen.Made[]
local function route_to_wanted(others, edges, wanted)
  local used, left = {}, {}
  for _, thing in ipairs(others) do
    local path = paths_from(thing.key, edges, wanted)[wanted]
    if path then
      for _, edge in ipairs(path.via) do
        used[edge.recipe] = edge
      end
    else
      left[#left + 1] = thing
    end
  end
  return used, left
end

---@class bpgen.SinkOption
---@field recipe string
---@field stacks number  the stacks of the item made per craft of the recipe whose products are being handled
---@field raw_items integer
---@field key string  the thing the leftovers are all turned into

-- A recipe that turns the thing `from` into one item: it takes nothing else from the chain (rocket fuel takes solid fuel and light oil, two things
-- of the leftovers, so whatever their rates, some would stay), only free raws and at most one raw item, and makes that one item alone. The stacks
-- of the item per unit of `from`, and the raw items it takes, or nil when it is not such a recipe.
---@param candidate bpgen.GraphRecipe
---@param from bpgen.Made
---@return number|nil stacks_per_unit
---@return integer|nil raw_items
local function sink_of(candidate, from)
  if candidate.undoes or #candidate.products ~= 1 or candidate.products[1].kind ~= "item" then
    return nil
  end
  local net = net_of(candidate)
  local items = outside_items(entries(net, -1), {[from.key] = true})
  if not items or items > MOST_RAW_ITEMS or not net[from.key] or net[from.key].amount >= 0 then
    return nil
  end
  local item = assert(prototypes.item[candidate.products[1].name], "generator: the game has no item " .. candidate.products[1].name)
  return candidate.products[1].amount / (-net[from.key].amount * item.stack_size), items
end

-- How much of a thing the leftovers make when each is turned into it, per craft, or nil when one of them cannot be.
---@param left bpgen.Made[]
---@param paths table<string, bpgen.Path>[]  by leftover, in order
---@param key string
---@return number|nil
local function made_of(left, paths, key)
  ---@type number
  local total = 0
  for index, thing in ipairs(left) do
    local path = assert(paths[index], "recipe roles: a leftover has no paths")[key]
    if not path then
      return nil
    end
    total = total + thing.amount * path.ratio
  end
  return total
end

-- Every recipe that turns one thing all the leftovers can be turned into, into one item.
---@param left bpgen.Made[]
---@param paths table<string, bpgen.Path>[]
---@param inside table<string, bpgen.Made>  the products by key
---@return bpgen.SinkOption[]
local function sink_options(left, paths, inside)
  local options = {}
  for key, target in pairs(inside) do
    local amount = made_of(left, paths, key)
    if amount then
      for _, taker in ipairs(recipe_graph.takers_of(target.kind, target.name)) do
        local stacks, raw_items = sink_of(taker, target)
        if stacks then
          options[#options + 1] = {recipe = taker.name, stacks = amount * stacks, raw_items = raw_items, key = key}
        end
      end
    end
  end
  return options
end

-- The converters on the way from each leftover to a thing.
---@param paths table<string, bpgen.Path>[]  by leftover
---@param key string
---@return bpgen.Edge[]
local function converters_along(paths, key)
  local used = {}
  for _, by_end in ipairs(paths) do
    for _, edge in ipairs(by_end[key].via) do
      used[#used + 1] = edge
    end
  end
  return used
end

-- The best recipe that turns what is left into one item, after the converters turned it all into one thing, with the converters on the way: the best by
-- the policy of the leftovers, by default the fewest stacks of the item, then the fewest raw items from outside, then the first name.
---@param left bpgen.Made[]
---@param edges bpgen.Edge[]
---@param wanted string
---@param inside table<string, bpgen.Made>
---@param context {recipe_name: string, product_name: string}  the recipe whose leftovers these are and the product asked for, which the policy is told
---@return bpgen.SinkOption|nil
---@return bpgen.Edge[]
local function best_sink(left, edges, wanted, inside, context)
  local paths, better = {}, assert(policies.of("leftover").better, "recipe roles: the policy of the leftovers has no way to tell which is better")
  for index, thing in ipairs(left) do
    paths[index] = paths_from(thing.key, edges, wanted)
  end
  local best
  for _, option in ipairs(sink_options(left, paths, inside)) do
    if not best or better(option, best, context) then
      best = option
    end
  end
  return best, best and converters_along(paths, best.key) or {}
end

-- Whether another converter of the list makes what the edge takes, so that the edge has to come after it.
---@param edge bpgen.Edge
---@param pending bpgen.Edge[]
---@return boolean
local function waits(edge, pending)
  for _, other in ipairs(pending) do
    if other ~= edge and other.to == edge.from then
      return true
    end
  end
  return false
end

-- The converters in the order the fluids pass them: one that takes what another makes comes after it.
---@param used table<string, bpgen.Edge>
---@return string[]
local function in_order(used)
  local pending, ordered = {}, {}
  for _, edge in pairs(used) do
    pending[#pending + 1] = edge
  end
  table.sort(pending, function(first, second) return first.recipe < second.recipe end)
  while #pending > 0 do
    local index = 1
    while index < #pending and waits(pending[index], pending) do
      index = index + 1
    end
    ordered[#ordered + 1] = table.remove(pending, index).recipe
  end
  return ordered
end

-- The products of a recipe in the order it lists them, and by key: only what a craft makes more of than it takes.
---@param recipe bpgen.GraphRecipe
---@return bpgen.Made[]
---@return table<string, bpgen.Made>
local function products_of(recipe)
  local net, list, by_key = net_of(recipe), {}, {}
  for _, product in ipairs(recipe.products) do
    local made = net[recipe_graph.key(product.kind, product.name)]
    if made.amount > TOLERANCE and not by_key[made.key] then
      list[#list + 1], by_key[made.key] = made, made
    end
  end
  return list, by_key
end

-- The recipe of that name with its products (see `products_of`), or nil when the game does not have it.
---@param recipe_name string
---@return bpgen.GraphRecipe|nil
---@return bpgen.Made[]|nil
---@return table<string, bpgen.Made>|nil
local function read_products(recipe_name)
  local recipe = recipe_graph.graph().by_name[recipe_name]
  if not recipe then
    return nil
  end
  local list, by_key = products_of(recipe)
  return recipe, list, by_key
end

-- The product with that name, or nil.
---@param list bpgen.Made[]
---@param name string
---@return bpgen.Made|nil
local function named(list, name)
  for _, thing in ipairs(list) do
    if thing.name == name then
      return thing
    end
  end
  return nil
end

---@param list bpgen.Made[]
---@param wanted bpgen.Made
---@return bpgen.Made[]
local function others_than(list, wanted)
  local others = {}
  for _, thing in ipairs(list) do
    if thing ~= wanted then
      others[#others + 1] = thing
    end
  end
  return others
end

---@param things bpgen.Made[]
---@return string[]
local function names_of(things)
  local names = {}
  for _, thing in ipairs(things) do
    names[#names + 1] = thing.name
  end
  return names
end

---@param things bpgen.Made[]
---@return boolean
local function has_fluid(things)
  for _, thing in ipairs(things) do
    if thing.kind == "fluid" then
      return true
    end
  end
  return false
end

---@param recipe bpgen.GraphRecipe
---@param wanted bpgen.Made
---@param list bpgen.Made[]
---@param by_key table<string, bpgen.Made>
---@return bpgen.Handling
local function handle(recipe, wanted, list, by_key)
  local edges = converter_edges(recipe, by_key)
  local used, left = route_to_wanted(others_than(list, wanted), edges, wanted.key)
  local sink, sink_edges = nil, {}
  if #left > 0 then
    sink, sink_edges = best_sink(left, edges, wanted.key, by_key, {recipe_name = recipe.name, product_name = wanted.name})
  end
  for _, edge in ipairs(sink_edges) do
    used[edge.recipe] = edge
  end
  local stuck = sink and {} or left
  return {converters = in_order(used), leftover = sink and sink.recipe or nil, unsunk = names_of(stuck), fluids_stuck = has_fluid(stuck)}
end

-- What is done with the other products of a recipe when the product asked for is `product_name`: the converters, the recipe that turns what is
-- left into one item, and the leftovers that no recipe turns into an item (a belt carries the items off, but a fluid cannot be stored). Nil when
-- the recipe does not make that product, makes only one, or takes apart another recipe (emptying a barrel).
---@param recipe_name string
---@param product_name string
---@return bpgen.Handling|nil
function recipe_roles.handling(recipe_name, product_name)
  return parts.memo("handling " .. recipe_name .. " " .. product_name, function()
    local recipe, list, by_key = read_products(recipe_name)
    if not list then
      return false
    end
    assert(recipe and by_key, "recipe roles: the products of a recipe come with the recipe and their keys")
    local wanted = named(list, product_name)
    if not (wanted and #list > 1) or recipe.undoes then
      return false
    end
    return handle(recipe, wanted, list, by_key)
  end) or nil
end

-- Whether a recipe makes several things (more of two or more than it takes), which a recipe that takes apart another does not.
---@param recipe_name string
---@return boolean
function recipe_roles.makes_several(recipe_name)
  local recipe, list = read_products(recipe_name)
  return recipe ~= nil and not recipe.undoes and #list > 1
end

-- How much of a product a craft of the recipe makes when the converters turn the other products into it, per craft: its own amount and what each
-- other product that a converter turns into it adds. Nil when the recipe does not make the product.
---@param list bpgen.Made[]
---@param wanted bpgen.Made
---@param edges bpgen.Edge[]
---@return number
local function converted_total(list, wanted, edges)
  local total = wanted.amount
  for _, other in ipairs(others_than(list, wanted)) do
    local path = paths_from(other.key, edges, wanted.key)[wanted.key]
    total = total + (path and other.amount * path.ratio or 0)
  end
  return total
end

---@param recipe_name string
---@param product_name string
---@return number|nil
function recipe_roles.yield_of(recipe_name, product_name)
  return parts.memo("yield " .. recipe_name .. " " .. product_name, function()
    local recipe, list, by_key = read_products(recipe_name)
    if not list then
      return false
    end
    assert(recipe and by_key, "recipe roles: the products of a recipe come with the recipe and their keys")
    local wanted = named(list, product_name)
    if not wanted then
      return false
    end
    return converted_total(list, wanted, #list > 1 and converter_edges(recipe, by_key) or {})
  end) or nil
end

-- The names of the recipes that are converters of some recipe that makes several things (the crackings of oil, the Kovarex process): they tip the
-- balance of the products of another recipe and are not makers of their own.
---@return table<string, true>
function recipe_roles.converter_recipes()
  return parts.memo("converter recipes", function()
    local names = {}
    for _, recipe in ipairs(recipe_graph.graph().recipes) do
      local list, by_key = nil, nil
      if recipe_roles.makes_several(recipe.name) then
        list, by_key = products_of(recipe)
      end
      if list and by_key then
        for _, edge in ipairs(converter_edges(recipe, by_key)) do
          names[edge.recipe] = true
        end
      end
    end
    return names
  end)
end

-- Whether the converters turn every other product of the list into the candidate.
---@param list bpgen.Made[]
---@param edges bpgen.Edge[]
---@param candidate bpgen.Made
---@return boolean
local function reached_by_all(list, edges, candidate)
  for _, other in ipairs(list) do
    if not paths_from(other.key, edges, candidate.key)[candidate.key] then
      return false
    end
  end
  return true
end

-- The name of the first product of the list that the converters turn every other product into, or nil when there is none.
---@param list bpgen.Made[]
---@param edges bpgen.Edge[]
---@return string|nil
local function reached_product(list, edges)
  for _, candidate in ipairs(list) do
    if reached_by_all(list, edges, candidate) then
      return candidate.name
    end
  end
  return nil
end

-- The product that the picker starts with for a recipe that makes several: the one that the converters turn every other product into, else the
-- first product the recipe lists. Nil for a recipe that makes nothing more than it takes.
---@param recipe_name string
---@return string|nil
function recipe_roles.default_product(recipe_name)
  return parts.memo("default product " .. recipe_name, function()
    local recipe, list, by_key = read_products(recipe_name)
    if not (list and #list > 0) then
      return false
    end
    assert(recipe and by_key, "recipe roles: the products of a recipe come with the recipe and their keys")
    local edges = #list > 1 and converter_edges(recipe, by_key) or {}
    return reached_product(list, edges) or assert(list[1], "recipe roles: a recipe with products has a first").name
  end) or nil
end

return recipe_roles
