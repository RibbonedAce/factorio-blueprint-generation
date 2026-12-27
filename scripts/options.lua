-- scripts/options.lua
-- The options the window offers the player, and the policies of the generator (scripts/generator/policies.lua) each choice stands for. An option is either a
-- drop-down of choices, or a list of things the player puts in order. To add one, add an entry to `options.list` and its words to
-- locale/en/blueprint-generation.cfg (`option-<id>`, and `option-<id>-<choice or thing>` for each): the window builds the element for every entry and gives the
-- generator the policies of what is chosen. Pure: no game access, so that the specs can check it.

local policies = require("scripts.generator.policies")

local options = {}

---@class bpgen.OptionChoice
---@field id string  never changes: it is what the choice is kept by, in the player's saved game and in the locale
---@field policy? bpgen.Policy  what the generator is given for this choice; nil for the default of the option's area

---@class bpgen.Option
---@field id string  never changes, as the id of a choice
---@field area bpgen.PolicyArea  the area of the generator the option decides
---@field choices? bpgen.OptionChoice[]  of a drop-down: the first is the default
---@field ranking? string[]  of a list the player puts in order: its things, in the default order, which are also what the locale has words for
---@field ranking_policy? fun(order: string[]): bpgen.Policy|nil  of a list: the policy of an order, nil for the default order

---@type bpgen.Option[]
options.list = {
  -- The belts of a blueprint: the best the force has everywhere, or, for each place, the slowest that carries what the place carries.
  {id = "belts", area = "belt", choices = {{id = "best"}, {id = "slowest", policy = policies.shipped.belt.slowest}}},
  -- The modules: which effect of a module matters most to the player, then which next, and so on.
  {id = "modules", area = "module", ranking = policies.MODULE_EFFECTS, ranking_policy = policies.module_ranking},
}

-- The choice of a drop-down with that id, or the default (the first) when there is none or it is not one of its choices (a saved choice of a choice a later
-- version took away).
---@param option bpgen.Option
---@param choice_id string|nil
---@return bpgen.OptionChoice
---@return integer index  of the choice among the option's
function options.choice_of(option, choice_id)
  for index, choice in ipairs(option.choices) do
    if choice.id == choice_id then
      return choice, index
    end
  end
  return option.choices[1], 1
end

-- The order of a list: the things of `saved` that the option has, once each and in the order saved, then the ones it has that `saved` lacks, in the default
-- order (a list saved before a thing was added, or of a thing a later version took away, is still a whole order).
---@param option bpgen.Option
---@param saved string[]|nil
---@return string[]
function options.order_of(option, saved)
  local order, seen = {}, {}
  local function add(thing)
    if not seen[thing] then
      seen[thing] = true
      order[#order + 1] = thing
    end
  end
  local known = {}
  for _, thing in ipairs(option.ranking) do
    known[thing] = true
  end
  for _, thing in ipairs(saved or {}) do
    if known[thing] then
      add(thing)
    end
  end
  for _, thing in ipairs(option.ranking) do
    add(thing)
  end
  return order
end

-- The order with the thing at `index` swapped with the one `offset` places on (-1 to move it up, 1 to move it down); the same order when there is no place there.
---@param order string[]
---@param index integer
---@param offset integer
---@return string[]
function options.moved(order, index, offset)
  local moved = {table.unpack(order)}
  local target = index + offset
  if moved[index] and moved[target] then
    moved[index], moved[target] = moved[target], moved[index]
  end
  return moved
end

-- The policy of an option for what is chosen in it: the policy of the choice of a drop-down, of the order of a list; nil for the default.
---@param option bpgen.Option
---@param chosen string|string[]|nil
---@return bpgen.Policy|nil
local function policy_of(option, chosen)
  if option.ranking then
    return option.ranking_policy(options.order_of(option, chosen --[[@as string[]|nil]]))
  end
  return options.choice_of(option, chosen --[[@as string|nil]]).policy
end

-- The policies the generator is given for what is chosen (the id of the choice of each drop-down, and the order of each list, by the id of the option; an
-- option not in it has its default): a table of policies by area, or nil when every one is a default.
---@param chosen table<string, string|string[]>|nil
---@return table<bpgen.PolicyArea, bpgen.Policy>|nil
function options.policies_of(chosen)
  local set = {}
  for _, option in ipairs(options.list) do
    set[option.area] = policy_of(option, chosen and chosen[option.id])
  end
  return next(set) and set or nil
end

return options
