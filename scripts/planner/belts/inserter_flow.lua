-- scripts/planner/belts/inserter_flow.lua
-- How many inserters the machines of a stage get on each side, shared between its input belts, and what one machine eats and makes with them:
-- the plain, the fast, the bulk and the long-handed inserters. Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local throughput = require("scripts.planner.throughput")

local inserter_flow = {}

local EPSILON = constants.EPSILON

-- How much of its full speed a machine can use on one side: 1 unless the flow
-- of that side (items a minute) is more than its inserters can move.
---@param flow number
---@param most_movable number
---@return number
local function side_fraction(flow, most_movable)
  if flow <= most_movable then
    return 1
  end
  return most_movable / flow
end

-- Whether the machines of a stage have an output side: inserters that take the product out. A machine that keeps what it makes has none
-- (`max_output` of 0: the rocket silo, whose rocket parts go into the rocket and no inserter can take them), and runs as fast as its input
-- side feeds it, since nothing it makes has to be moved. Without limits a machine has the one plain inserter of `bare_counts`.
---@param limits bpgen.InserterLimits|nil
---@return boolean
function inserter_flow.has_output_side(limits)
  return limits == nil or limits.max_output > 0
end

-- The letters of the belts that carry something, belt a first.
---@param belts bpgen.Belts
---@return string[]
local function belts_in_use(belts)
  local used = {"a"}
  for _, letter in ipairs({"b", "c", "d"}) do
    if belts[letter] and #belts[letter] > 0 then
      used[#used + 1] = letter
    end
  end
  return used
end

-- How many inserters a machine's input side has on each belt (a letter and the count): all of one tier, but for belt b
-- when the belts are not woven, whose inserters are long-handed.
---@class bpgen.InputInserters
---@field a integer
---@field b? integer
---@field c? integer
---@field d? integer  the one inserter of the fourth belt, which stands in the rows between the machines (scripts/layout/weave/gap.lua)
---@field tier? bpgen.InserterTier  of the inserters that are not long-handed; nil while the split is only being compared with others

-- What one machine eats of each ingredient and makes a minute at full speed.
---@param request bpgen.StageRequest
---@return bpgen.PlanInput[] inputs
---@return number output
function inserter_flow.full_speed(request)
  local recipe = request.recipe
  local crafts_per_minute = 60 * request.machine_speed / recipe.energy
  local inputs = {}
  for _, ingredient in ipairs(recipe.ingredients) do
    inputs[#inputs + 1] = {name = ingredient.name, per_minute = crafts_per_minute * ingredient.amount}
  end
  return inputs, crafts_per_minute * throughput.amount_made(recipe, request.product)
end

-- How many of the belts in use carry each item: one, but for the heaviest ingredient of a stage that takes it from two belts. (A belt
-- that has an item on both its lanes may list it twice: it is one belt.)
---@param belts bpgen.Belts
---@return table<string, integer>
local function carriers_of(belts)
  local carriers = {}
  for _, letter in ipairs(belts_in_use(belts)) do
    local listed = {}
    for _, name in ipairs(belts[letter]) do
      if not listed[name] then
        listed[name] = true
        carriers[name] = (carriers[name] or 0) + 1
      end
    end
  end
  return carriers
end

-- How many items a minute the ingredients named in `names` add up to on one belt: an item that two belts carry brings half of
-- what the machine eats of it on each.
---@param inputs bpgen.PlanInput[]
---@param names string[]
---@param carriers table<string, integer>
---@return number
local function flow_of(inputs, names, carriers)
  local wanted = {}
  for _, name in ipairs(names) do
    wanted[name] = true
  end
  ---@type number
  local total = 0
  for _, input in ipairs(inputs) do
    if wanted[input.name] then
      total = total + input.per_minute / carriers[input.name]
    end
  end
  return total
end

-- How many items a minute each belt in use brings, by letter, at full speed.
---@param inputs bpgen.PlanInput[]
---@param belts bpgen.Belts
---@return table<string, number>
function inserter_flow.flows_of(inputs, belts)
  local flows, carriers = {}, carriers_of(belts)
  for _, letter in ipairs(belts_in_use(belts)) do
    flows[letter] = flow_of(inputs, belts[letter], carriers)
  end
  return flows
end

---@class bpgen.TierRate  a tier of inserter a side may take, and what one inserter of it moves a minute
---@field tier bpgen.InserterTier
---@field rate number

-- The tiers a side may take, slowest first: plain, then each faster one the game has researched (`limits` gives its
-- figure). A tier that moves no more than the one before it is left out: it would gain nothing.
---@param limits bpgen.InserterLimits
---@return bpgen.TierRate[]
local function tiers_of(limits)
  local tiers = {{tier = "plain", rate = limits.items_per_minute}}
  for _, faster in ipairs({{tier = "fast", rate = limits.fast_items_per_minute or 0}, {tier = "bulk", rate = limits.bulk_items_per_minute or 0}}) do
    if faster.rate > tiers[#tiers].rate then
      tiers[#tiers + 1] = faster
    end
  end
  return tiers
end

-- The tier a side takes for `flow` items a minute: the first of which one inserter moves it, else the best.
---@param flow number
---@param limits bpgen.InserterLimits
---@return bpgen.TierRate
local function tier_for(flow, limits)
  local tiers = tiers_of(limits)
  for _, candidate in ipairs(tiers) do
    if flow <= candidate.rate + EPSILON then
      return candidate
    end
  end
  return tiers[#tiers]
end

inserter_flow.tier_for = tier_for -- the plants of the recipes with fluids choose theirs with it too

-- What one inserter of a tier moves a minute.
---@param tier bpgen.InserterTier
---@param limits bpgen.InserterLimits
---@return number
local function rate_of(tier, limits)
  local rates = {plain = limits.items_per_minute, fast = limits.fast_items_per_minute, bulk = limits.bulk_items_per_minute}
  return (assert(rates[tier], "planner: the limits give no figure for the inserters of a side"))
end

-- The inserters a side of a machine needs for `flow` items a minute: one of the slowest tier of which one moves it, else
-- as many of the best tier as it takes.
---@param flow number
---@param limits bpgen.InserterLimits
---@return integer count
---@return bpgen.InserterTier tier
local function side_inserters(flow, limits)
  local chosen = tier_for(flow, limits)
  return throughput.inserters_needed(flow, chosen.rate), chosen.tier
end

-- What one long-handed inserter moves a minute: the figure the limits give, or a plain inserter's when they give none.
---@param limits bpgen.InserterLimits
---@return number
local function long_rate(limits)
  return limits.long_items_per_minute or limits.items_per_minute
end

-- Whether the inserters that take from belt `letter` are long-handed: those of belt b when the belts are not woven (the
-- limits give no slots for woven belts), which reach over belt a to the column one further out.
---@param letter string
---@param limits bpgen.InserterLimits
---@return boolean
local function is_long_handed(letter, limits)
  return letter == "b" and limits.max_woven_input == nil
end

-- What one inserter that takes from belt `letter` moves a minute: a long-handed one's figure for belt b when it is not
-- woven, else that of `tier`, and the best the game has when there is none (a split being compared with others).
---@param letter string
---@param tier bpgen.InserterTier|nil
---@param limits bpgen.InserterLimits
---@return number
local function inserter_rate(letter, tier, limits)
  if is_long_handed(letter, limits) then
    return long_rate(limits)
  end
  if not tier then
    local tiers = tiers_of(limits)
    return tiers[#tiers].rate
  end
  return rate_of(tier, limits)
end

-- The most items a minute that one belt brings to the inserters that are not long-handed (which come in one kind only).
---@param flows table<string, number>  items a minute, by belt letter
---@param limits bpgen.InserterLimits
---@return number
local function busiest_flow(flows, limits)
  ---@type number
  local most = 0
  for letter, flow in pairs(flows) do
    if not is_long_handed(letter, limits) then
      most = math.max(most, flow)
    end
  end
  return most
end

-- The inserters the input side of a machine needs on each belt for `flows` (items a minute, by belt letter): at least one on
-- each. All the inserters of the side that are not long-handed are of the tier the busiest of their belts takes (see
-- `tier_for`), as many as each belt needs. The long-handed inserters of belt b are as many as it needs of them. (For one
-- belt this is `side_inserters`.)
---@param flows table<string, number>
---@param limits bpgen.InserterLimits
---@return table<string, integer> counts  by belt letter
---@return bpgen.InserterTier tier
local function needed_inserters(flows, limits)
  local tier = tier_for(busiest_flow(flows, limits), limits).tier
  local counts = {}
  for letter, flow in pairs(flows) do
    counts[letter] = throughput.inserters_needed(flow, inserter_rate(letter, tier, limits))
  end
  return counts, tier
end

-- How much of its full speed a machine can use for what the inserters of its input
-- side can move: the belt that holds it back the most decides.
-- The inserters that are not long-handed are of the tier `counts.tier`, and the best the game has when there is none (a
-- split being compared with others).
---@param flows table<string, number>  items a minute that each belt brings, at full speed, by belt letter
---@param counts bpgen.InputInserters
---@param limits bpgen.InserterLimits
---@return number
function inserter_flow.input_fraction(flows, counts, limits)
  ---@type number
  local fraction = 1
  for letter, flow in pairs(flows) do
    fraction = math.min(fraction, side_fraction(flow, counts[letter] * inserter_rate(letter, counts.tier, limits)))
  end
  return fraction
end

-- The ways to share `total` slots between `parts` belts, at least one slot each, the first belt's share growing first.
---@param total integer
---@param parts integer
---@return integer[][]
local function compositions(total, parts)
  if parts == 1 then
    return {{total}}
  end
  local found = {}
  for first = 1, total - parts + 1 do
    for _, rest in ipairs(compositions(total - first, parts - 1)) do
      found[#found + 1] = {first, table.unpack(rest)}
    end
  end
  return found
end

-- The letters of the belts that `flows` has, belt a first.
---@param flows table<string, number>
---@return string[]
local function letters_in(flows)
  local letters = {}
  for _, letter in ipairs(throughput.BELT_LETTERS) do
    if flows[letter] then
      letters[#letters + 1] = letter
    end
  end
  return letters
end

-- The split of the `slots` of a machine between the belts `letters` (at least one slot each) that lets the machine run
-- fastest, the first one when several do.
---@param letters string[]
---@param flows table<string, number>  by belt letter
---@param slots integer
---@param limits bpgen.InserterLimits
---@return bpgen.InputInserters
local function best_allotment(letters, flows, slots, limits)
  ---@type bpgen.InputInserters|nil
  local best
  ---@type number|nil
  local best_fraction
  for _, shares in ipairs(compositions(slots, #letters)) do
    ---@type table<string, integer>
    local counts = {}
    for position, letter in ipairs(letters) do
      counts[letter] = shares[position]
    end
    local fraction = inserter_flow.input_fraction(flows, counts --[[@as bpgen.InputInserters]], limits)
    if not best_fraction or fraction > best_fraction + EPSILON then
      best, best_fraction = counts --[[@as bpgen.InputInserters]], fraction
    end
  end
  return (assert(best, "planner: the slots of a machine can be shared between its belts"))
end

-- How many input slots a machine has for `belts` belts: the woven slots when the belts are woven, which serve two or three
-- belts. Without them belt b is reached by long-handed inserters, which share the slots of one belt with the plain ones of
-- belt a, and there is no third belt: none.
---@param belts integer  how many belts carry something
---@param limits bpgen.InserterLimits
---@return integer
local function slots_for(belts, limits)
  if limits.max_woven_input then
    return limits.max_woven_input
  end
  return belts == 2 and limits.max_input or 0
end

-- What the woven belts bring, which the slots of a machine are shared between: the flows without the fourth belt's.
---@param flows table<string, number>  by belt letter
---@return table<string, number>
local function woven_flows(flows)
  local woven = {}
  for letter, flow in pairs(flows) do
    if letter ~= "d" then
      woven[letter] = flow
    end
  end
  return woven
end

-- How the input slots of a machine are shared between the belts: all to belt a when it is the only one, otherwise the
-- best split (see `best_allotment`). The fourth belt, belt d, has one inserter of its own, in the rows between the machines
-- (scripts/layout/weave/gap.lua), and takes no slot of the woven belts. Nil when the machine has too few slots for the belts.
---@param flows table<string, number>  by belt letter, the belts in use
---@param limits bpgen.InserterLimits
---@return bpgen.InputInserters|nil
function inserter_flow.allotted_counts(flows, limits)
  if #letters_in(flows) == 1 then
    return {a = limits.max_input}
  end
  local woven = woven_flows(flows)
  local letters = letters_in(woven)
  local slots = slots_for(#letters, limits)
  if slots < #letters then
    return nil
  end
  local counts = best_allotment(letters, woven, slots, limits)
  counts.d = flows.d and 1 or nil
  return counts
end

-- The counts cut down to what a machine that is used for `share` of its time needs:
-- a machine that takes two inserters to run flat out takes one for 40%.
---@param counts bpgen.InputInserters
---@param flows table<string, number>  by belt letter
---@param limits bpgen.InserterLimits
---@param share number
---@return bpgen.InputInserters
local function trimmed_counts(counts, flows, limits, share)
  local scaled = {}
  for letter, flow in pairs(flows) do
    scaled[letter] = share * flow
  end
  local needed, tier = needed_inserters(scaled, limits)
  ---@type table<string, any>
  local trimmed = {tier = tier}
  for letter in pairs(flows) do
    trimmed[letter] = math.min(counts[letter], needed[letter])
  end
  return trimmed --[[@as bpgen.InputInserters]]
end

---@class bpgen.MachineRates  what ONE machine does each minute, once its inserters are counted
---@field output number  items of the product it makes
---@field inputs bpgen.PlanInput[]  what it eats, per ingredient, in the recipe's order
---@field input_inserters integer  inserters on its input side that take from the column in front of them: all of them for one belt or for woven belts, those of belt a for a belt b that long-handed inserters reach
---@field input_tier bpgen.InserterTier  the tier of those
---@field long_inserters integer  long-handed inserters on its input side, for belt b, when its belts are not woven (0 otherwise)
---@field belt_inserters? table<string, integer>  how many of the input inserters take from each belt (a letter and the count), when the machine takes from more than one woven belt (see scripts/layout/weave.lua)
---@field output_inserters integer  on its output side
---@field output_tier bpgen.InserterTier  the tier of those

---@class bpgen.SideInserters  the inserters of both sides of a machine
---@field input table<string, integer>  by belt letter
---@field input_tier bpgen.InserterTier
---@field output integer
---@field output_tier bpgen.InserterTier

-- The inserters of a machine that runs at `fraction` of its full speed: what each side needs for the flow it then has.
---@param flows table<string, number>  by belt letter
---@param output number  what it makes at full speed
---@param fraction number
---@param limits bpgen.InserterLimits
---@return bpgen.SideInserters
local function inserters_for(flows, output, fraction, limits)
  local scaled = {}
  for letter, flow in pairs(flows) do
    scaled[letter] = flow * fraction
  end
  local input, input_tier = needed_inserters(scaled, limits)
  if not inserter_flow.has_output_side(limits) then
    return {input = input, input_tier = input_tier, output = 0, output_tier = "plain"}
  end
  local output_count, output_tier = side_inserters(output * fraction, limits)
  return {input = input, input_tier = input_tier, output = output_count, output_tier = output_tier}
end

-- The inserters of a machine when the caller sets no limits: one on each belt and one on the output, plain ones.
---@param flows table<string, number>  by belt letter
---@return bpgen.SideInserters
local function bare_counts(flows)
  local input = {}
  for letter in pairs(flows) do
    input[letter] = 1
  end
  return {input = input, input_tier = "plain", output = 1, output_tier = "plain"}
end

-- The figures the inserters of a machine are counted against: those of the busiest machine of the stage when this one is
-- only partly used (`partial`), else its own at full use.
---@param partial {share: number, rates: bpgen.MachineRates}|nil
---@param belts bpgen.Belts
---@param flows table<string, number>  of the machine at full speed
---@param output number  what it makes at full speed
---@return {flows: table<string, number>, output: number, share: number}
local function reference_of(partial, belts, flows, output)
  if not partial then
    return {flows = flows, output = output, share = 1}
  end
  return {flows = inserter_flow.flows_of(partial.rates.inputs, belts), output = partial.rates.output, share = partial.share}
end

-- How much of its full speed a machine runs at for the inserters it may have (`allotted` on its input side, at most
-- `limits.max_output` on its output side, none when it has no output side), the inserters being counted against `reference`.
---@param flows table<string, number>  of the machine at full speed
---@param output number  what it makes at full speed
---@param reference {flows: table<string, number>, output: number, share: number}
---@param allotted bpgen.InputInserters
---@param limits bpgen.InserterLimits
---@return number
local function served_fraction(flows, output, reference, allotted, limits)
  local movable = trimmed_counts(allotted, reference.flows, limits, reference.share)
  local fed = inserter_flow.input_fraction(flows, movable, limits)
  if not inserter_flow.has_output_side(limits) then
    return fed
  end
  local needed, tier = side_inserters(reference.share * reference.output, limits)
  return math.min(fed, side_fraction(output, math.min(limits.max_output, needed) * rate_of(tier, limits)))
end

-- The sum of the inserters of all the belts.
---@param counts table<string, integer>  by belt letter
---@return integer
local function total_of(counts)
  local total = 0
  for _, inserters in pairs(counts) do
    total = total + inserters
  end
  return total
end

-- How many of the input inserters are long-handed: those of belt b when the belts are not woven. (With no limits every
-- inserter is a plain one, one on each belt.)
---@param counts table<string, integer>  by belt letter
---@param limits bpgen.InserterLimits|nil
---@return integer
local function long_count(counts, limits)
  if limits and counts.b and is_long_handed("b", limits) then
    return counts.b
  end
  return 0
end

-- What one machine does when it runs at `fraction` of its full speed, with the inserters in `counts`.
---@param inputs bpgen.PlanInput[]  what it eats at full speed
---@param output number  what it makes at full speed
---@param fraction number
---@param counts bpgen.SideInserters
---@param limits bpgen.InserterLimits|nil
---@return bpgen.MachineRates
local function machine_rates(inputs, output, fraction, counts, limits)
  for _, input in ipairs(inputs) do
    input.per_minute = input.per_minute * fraction
  end
  local long = long_count(counts.input, limits)
  return {
    output = output * fraction,
    inputs = inputs,
    input_inserters = total_of(counts.input) - long,
    input_tier = counts.input_tier,
    long_inserters = long,
    belt_inserters = counts.input.b and long == 0 and counts.input or nil,
    output_inserters = counts.output,
    output_tier = counts.output_tier,
  }
end

-- What ONE machine does each minute. When the inserters cannot keep up with it at
-- full speed, it simply waits for items, so every number shrinks by the same
-- fraction, and the inserters are counted for what it really moves. `share` is how
-- much of its full speed the busiest machine of the stage is used at. A machine that
-- is only partly used (`partial`: its share, and what it does at full use) gets only
-- the inserters that share needs. Returns nil when the machine has too few input slots
-- for its belts.
---@param request bpgen.StageRequest
---@param belts bpgen.Belts
---@param partial? {share: number, rates: bpgen.MachineRates}
---@return bpgen.MachineRates|nil
function inserter_flow.rates_per_machine(request, belts, partial)
  local inputs, output = inserter_flow.full_speed(request)
  local limits = request.inserters
  local flows = inserter_flow.flows_of(inputs, belts)
  ---@type number
  local fraction = 1
  local counts = bare_counts(flows)
  if limits then
    local allotted = inserter_flow.allotted_counts(flows, limits)
    if not allotted then
      return nil
    end
    fraction = served_fraction(flows, output, reference_of(partial, belts, flows, output), allotted, limits)
    counts = inserters_for(flows, output, fraction, limits)
  end
  return machine_rates(inputs, output, fraction, counts, limits)
end


return inserter_flow
