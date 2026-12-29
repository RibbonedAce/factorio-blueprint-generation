-- scripts/core/options.lua
-- The options the window offers the player, and the policies of the generator (scripts/generator/parts/policies.lua) each choice stands for. An option is either a
-- drop-down of choices, a list of things the player puts in order, a row of checkboxes, or a button that picks one item (or none). To add one, add an entry to
-- `options.list` and its words to locale/en/blueprint-generation.cfg (`option-<id>`, and `option-<id>-<choice or thing>` for each): the window builds the
-- element for every entry and gives the generator the policies of what is chosen. Pure: no game access, so that the specs can check it.

local policies = require("scripts.generator.parts.policies")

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
---@field checks? string[]  of a row of checkboxes: its things, which are all checked by default and which the locale has words for
---@field checks_policy? fun(checked: string[]): bpgen.Policy|nil  of a row of checkboxes: the policy of the things that are checked (in the order of `checks`), nil when all are
---@field elem? "item"  of a button that picks one thing, the kind of thing it picks: the player's pick is its name, and the button is empty (the default) when none is picked
---@field elem_filters? table[]  of such a button: the filters of the things it offers (see `LuaGuiElement.elem_filters`)
---@field elem_policy? fun(name: string|nil): bpgen.Policy|nil  of such a button: the policy of what is picked, nil for nothing picked
---@field product? "item"|"fluid"  the window shows the option only for a recipe whose product is of this kind (the chest for an item, the tank for a fluid); nil: for every recipe
---@field check_shown? fun(thing: string, unlocked: bpgen.Unlocked): boolean  of a row of checkboxes: whether the checkbox of a thing is shown, by what the force has unlocked; nil: every one is
---@field section? string  the id of the section of the window the option stands in, which the player opens and closes with a button of its own (its words are `section-<id>` in the locale); nil: in the window itself. The options of a section follow one another in `options.list`

---@class bpgen.Unlocked  what the force has unlocked that decides what the window shows
---@field module_tiers table<integer, true>  the tiers of module (the `tier` of the item) of which it has unlocked a module, as a set

-- Whether the checkbox of a tier of module is shown: when the force has unlocked a module of that tier; the things of the option are the numbers of the tiers.
---@param thing string
---@param unlocked bpgen.Unlocked
---@return boolean
local function module_tier_shown(thing, unlocked)
  return unlocked.module_tiers[tonumber(thing)] == true
end

-- The sections of the window that are not always shown, by their id, each with whether the force has unlocked what is in it: the modules, once it has unlocked a
-- module of some tier. A section that is not here is always shown.
---@type table<string, fun(unlocked: bpgen.Unlocked): boolean>
local SECTIONS_SHOWN = {
  modules = function(unlocked) return next(unlocked.module_tiers) ~= nil end,
}

-- Whether the section is shown, by what the force has unlocked.
---@param section_id string
---@param unlocked bpgen.Unlocked
---@return boolean
function options.section_shown(section_id, unlocked)
  local shown = SECTIONS_SHOWN[section_id]
  return shown == nil or shown(unlocked)
end

-- The policy of the module tiers that the tiers checked allow (see `policies.module_tiers`); the things of the option are the numbers of the tiers.
---@param checked string[]
---@return bpgen.Policy|nil
local function module_tiers_policy(checked)
  local tiers = {}
  for index, thing in ipairs(checked) do
    tiers[index] = tonumber(thing)
  end
  return policies.module_tiers(tiers)
end

---@type bpgen.Option[]
options.list = {
  -- The belts of a blueprint: the best the force has everywhere, or, for each place, the slowest that carries what the place carries.
  {id = "belts", area = "belt", choices = {{id = "best"}, {id = "slowest", policy = policies.shipped.belt.slowest}}},
  -- The modules: which effect of a module matters most to the player, then which next, and so on.
  {id = "modules", area = "module", ranking = policies.MODULE_EFFECTS, ranking_policy = policies.module_ranking, section = "modules"},
  -- The tiers of module the blueprint may use: all three give the best tier to the final step, the one below to the steps that make its ingredients and the
  -- first to the rest; a tier that is not checked is replaced by the next lowest that is, or the next highest when none is lower; none checked, no modules.
  {
    id = "module-tiers", area = "module_tier", checks = {"1", "2", "3"}, checks_policy = module_tiers_policy, check_shown = module_tier_shown, section = "modules",
  },
  -- The chest the product goes into, when the player picks one of the storage items (a chest of any kind): the belt of product ends in it, or the one inserter
  -- that makes the product drops into it; empty, the belt of product ends open.
  {
    id = "product-chest", area = "product_chest", elem = "item", elem_policy = policies.product_chest, product = "item",
    elem_filters = {{filter = "place-result", elem_filters = {{filter = "type", type = {"container", "logistic-container"}}}}},
  },
  -- The storage tank the fluid goes into, for a recipe that makes a fluid: the pipe of the product ends in it; empty, the pipe ends open.
  {
    id = "product-tank", area = "product_tank", elem = "item", elem_policy = policies.product_tank, product = "fluid",
    elem_filters = {{filter = "place-result", elem_filters = {{filter = "type", type = "storage-tank"}}}},
  },
}

-- The choice of a drop-down with that id, or the default (the first) when there is none or it is not one of its choices (a saved choice of a choice a later
-- version took away).
---@param option bpgen.Option
---@param choice_id string|nil
---@return bpgen.OptionChoice
---@return integer index  of the choice among the option's
function options.choice_of(option, choice_id)
  local choices = assert(option.choices, "options: the option " .. option.id .. " has no choices")
  for index, choice in ipairs(choices) do
    if choice.id == choice_id then
      return choice, index
    end
  end
  return (assert(choices[1], "options: the option " .. option.id .. " has no choices")), 1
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
  local ranking = assert(option.ranking, "options: the option " .. option.id .. " is not a list")
  local known = {}
  for _, thing in ipairs(ranking) do
    known[thing] = true
  end
  for _, thing in ipairs(saved or {}) do
    if known[thing] then
      add(thing)
    end
  end
  for _, thing in ipairs(ranking) do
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

-- The things of a row of checkboxes that are checked, in the order of the option: the things of `saved` that the option has, or all of them when nothing is
-- saved. An empty list is saved when none is checked, and then none is.
---@param option bpgen.Option
---@param saved string[]|nil
---@return string[]
function options.checked_of(option, saved)
  local checks = assert(option.checks, "options: the option " .. option.id .. " is not a row of checkboxes")
  if not saved then
    return {table.unpack(checks)}
  end
  local kept, checked = {}, {}
  for _, thing in ipairs(saved) do
    kept[thing] = true
  end
  for _, thing in ipairs(checks) do
    if kept[thing] then
      checked[#checked + 1] = thing
    end
  end
  return checked
end

-- The policy of an option for what is chosen in it: the policy of the choice of a drop-down, of the order of a list, of the things checked of a row of
-- checkboxes; nil for the default.
---@param option bpgen.Option
---@param chosen string|string[]|nil
---@return bpgen.Policy|nil
local function policy_of(option, chosen)
  if option.ranking then
    local of_order = assert(option.ranking_policy, "options: the list " .. option.id .. " has no policy of an order")
    return of_order(options.order_of(option, chosen --[[@as string[]|nil]]))
  end
  if option.checks then
    local of_checked = assert(option.checks_policy, "options: the row of checkboxes " .. option.id .. " has no policy of what is checked")
    return of_checked(options.checked_of(option, chosen --[[@as string[]|nil]]))
  end
  if option.elem then
    local of_pick = assert(option.elem_policy, "options: the button " .. option.id .. " has no policy of what is picked")
    return of_pick(chosen --[[@as string|nil]])
  end
  return options.choice_of(option, chosen --[[@as string|nil]]).policy
end

-- The policies the generator is given for what is chosen (the id of the choice of each drop-down, the order of each list and the things checked of each row of
-- checkboxes, by the id of the option; an option not in it has its default): a table of policies by area, or nil when every one is a default.
---@param chosen table<string, string|string[]>|nil
---@return table<bpgen.PolicyArea, bpgen.Policy>|nil
function options.policies_of(chosen)
  local set = {}
  for _, option in ipairs(options.list) do
    set[option.area] = policy_of(option, chosen and chosen[option.id])
  end
  return next(set) and set or nil
end

-- The name of the mod setting of the player (settings.lua) that makes a part count as unlocked only once the force has made one.
options.UNLOCK_SETTING = "blueprint-generation-unlock-by-making"

-- The name of the mod setting of the player (settings.lua) that asks for the message after a blueprint is made to be printed, the log of what the generator did.
options.LOG_SETTING = "blueprint-generation-print-log"

-- The policies the mod settings of a player stand for, by area, or nil when every one is a default. `value_of` gives the value of a setting by its name (for the
-- player of the window, `settings.get_player_settings(player)[name].value`).
---@param value_of fun(name: string): any
---@return table<bpgen.PolicyArea, bpgen.Policy>|nil
function options.setting_policies(value_of)
  ---@type table<bpgen.PolicyArea, bpgen.Policy>
  local set = {}
  local unlock = policies.unlock_when_made(value_of(options.UNLOCK_SETTING))
  if unlock then
    set.unlock = unlock
  end
  return next(set) and set or nil
end

-- The policies of the window's choices and those of the player's mod settings together: a table of policies by area, or nil when every one is a default.
---@param chosen table<string, string|string[]>|nil
---@param value_of fun(name: string): any
---@return table<bpgen.PolicyArea, bpgen.Policy>|nil
function options.all_policies(chosen, value_of)
  local set = {}
  for _, from in ipairs({options.policies_of(chosen) or {}, options.setting_policies(value_of) or {}}) do
    for area, policy in pairs(from) do
      set[area] = policy
    end
  end
  return next(set) and set or nil
end

return options
