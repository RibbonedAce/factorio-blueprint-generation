-- scripts/options.lua
-- The options the window offers the player (a drop-down each), and the policies of the generator (scripts/generator/policies.lua) each choice stands for. To
-- add an option, add an entry to `options.list` and its words to locale/en/blueprint-generation.cfg (`option-<id>` and `option-<id>-<choice>`): the window builds a
-- drop-down for every entry and gives the generator the policies of what is chosen. Pure: no game access, so that the specs can check it.

local policies = require("scripts.generator.policies")

local options = {}

---@class bpgen.OptionChoice
---@field id string  never changes: it is what the choice is kept by, in the player's saved game and in the locale
---@field policy? bpgen.Policy  what the generator is given for this choice; nil for the default of the option's area

---@class bpgen.Option
---@field id string  never changes, as the id of a choice
---@field area bpgen.PolicyArea  the area of the generator the option decides
---@field choices bpgen.OptionChoice[]  the first is the default

---@type bpgen.Option[]
options.list = {
  -- The belts of a blueprint: the best the force has everywhere, or, for each place, the slowest that carries what the place carries.
  {id = "belts", area = "belt", choices = {{id = "best"}, {id = "slowest", policy = policies.shipped.belt.slowest}}},
}

-- The choice of an option with that id, or the default (the first) when there is none or it is not one of its choices (a saved choice of a choice a later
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

-- The policies the generator is given for what is chosen (the id of the choice of each option, by the id of the option; an option not in it has its default):
-- a table of policies by area, or nil when every one is a default.
---@param chosen table<string, string>|nil
---@return table<bpgen.PolicyArea, bpgen.Policy>|nil
function options.policies_of(chosen)
  local set = {}
  for _, option in ipairs(options.list) do
    local choice = options.choice_of(option, chosen and chosen[option.id])
    set[option.area] = choice.policy
  end
  return next(set) and set or nil
end

return options
