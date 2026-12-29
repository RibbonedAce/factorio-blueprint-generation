-- scripts/planner/belts/belt_splits.lua
-- Which input belt each ingredient of a stage rides when it takes more than the two a belt carries: the ways to split the ingredients between two
-- belts, or three when the belts are woven, and the one that lets a machine run fastest. The items that one supplier makes together (the two uranium
-- items of a column of centrifuges) stay on one belt. Part of the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local throughput = require("scripts.planner.throughput")
local inserter_flow = require("scripts.planner.belts.inserter_flow")

local belt_splits = {}

local EPSILON = constants.EPSILON

-- The input belt of a stage has two lanes, so no more than this many ingredients ride one.
local LANES_PER_BELT = constants.LANES_PER_BELT

-- How many belts a stage takes from when its limits say nothing: three, woven together (see `bpgen.Belts` and scripts/layout/weave.lua).
local MOST_BELTS = 3

-- The most belts a stage takes from: three, unless the limits say fewer (the pole of the blueprint does not reach the
-- inserters of three woven belts, or the belts are not woven and a long-handed inserter reaches one belt over belt a).
---@param stage bpgen.StageRequest
---@return integer
function belt_splits.most_belts(stage)
  return stage.inserters and stage.inserters.most_belts or MOST_BELTS
end

-- The ways to put `count` ingredients on two belts, as the letter of the belt of each ingredient: those whose bit is set in
-- the number, from 1 up, go on belt b.
---@param count integer
---@return string[][]
local function two_belt_splits(count)
  local splits = {}
  for mask = 1, 2 ^ count - 1 do
    local letters = {}
    for index = 1, count do
      letters[index] = math.floor(mask / 2 ^ (index - 1)) % 2 == 1 and "b" or "a"
    end
    splits[#splits + 1] = letters
  end
  return splits
end

-- The belt of each of `count` ingredients that the digits of `number` in base three say (belt a is 0, b 1 and c 2, the first
-- ingredient being the lowest digit), and the place of the first ingredient on each belt.
---@param number integer
---@param count integer
---@return string[] letters
---@return table<string, integer> first
local function letters_of_number(number, count)
  local letters, first = {}, {}
  for index = 1, count do
    local letter = throughput.BELT_LETTERS[math.floor(number / 3 ^ (index - 1)) % 3 + 1]
    letters[index] = letter
    first[letter] = first[letter] or index
  end
  return letters, first
end

-- The ways to put `count` ingredients on three belts, all of them used. A split with belt c before belt b is another with the
-- two letters swapped, and is left out.
---@param count integer
---@return string[][]
local function three_belt_splits(count)
  local splits = {}
  for number = 0, 3 ^ count - 1 do
    local letters, first = letters_of_number(number, count)
    if first.a and first.b and first.c and first.b < first.c then
      splits[#splits + 1] = letters
    end
  end
  return splits
end

-- The ways to put `count` ingredients on four belts, all of them used and no more than a belt has lanes on any (so only for more than six ingredients,
-- which three belts cannot carry). A split with belt c before belt b is another with the two letters swapped, as for three belts, and is left out.
---@param count integer
---@return string[][]
local function four_belt_splits(count)
  local splits, letters, used, first = {}, {}, {a = 0, b = 0, c = 0, d = 0}, {}
  local function place(index)
    if index > count then
      if first.d and first.b < first.c then -- belts a, b and c have a first place when d has, since all four get some
        splits[#splits + 1] = {table.unpack(letters)}
      end
      return
    end
    for _, letter in ipairs(throughput.BELT_LETTERS) do
      if used[letter] < LANES_PER_BELT then
        local was_first = first[letter]
        used[letter], letters[index], first[letter] = used[letter] + 1, letter, was_first or index
        place(index + 1)
        used[letter], first[letter] = used[letter] - 1, was_first
      end
    end
  end
  place(1)
  return splits
end

-- The ways to put `count` ingredients on belts, as the letter of the belt of each ingredient, for up to `belts` belts: first
-- those that use two belts, then those that use three, then, for more ingredients than three belts carry, those that use four.
---@param count integer
---@param belts integer  the most belts
---@return string[][]
local function splits_of(count, belts)
  if count > 3 * LANES_PER_BELT then -- more than three belts carry: only four belts will do
    return belts >= 4 and four_belt_splits(count) or {}
  end
  local splits = two_belt_splits(count)
  if belts >= 3 then
    for _, letters in ipairs(three_belt_splits(count)) do
      splits[#splits + 1] = letters
    end
  end
  return splits
end

-- Whether no belt has more ingredients than it has lanes.
---@param belts bpgen.Belts
---@return boolean
local function fits_lanes(belts)
  for _, letter in ipairs(throughput.BELT_LETTERS) do
    if belts[letter] and #belts[letter] > LANES_PER_BELT then
      return false
    end
  end
  return true
end

-- Whether the items of every group that one supplier makes together go on one belt, for one way of splitting the ingredients.
---@param lanes string[]
---@param letters string[]  the belt of each ingredient
---@param together string[][]
---@return boolean
local function keeps_together(lanes, letters, together)
  local letter_of = {}
  for index, name in ipairs(lanes) do
    letter_of[name] = letters[index]
  end
  for _, group in ipairs(together) do
    for _, name in ipairs(group) do
      if letter_of[name] ~= letter_of[group[1]] then
        return false
      end
    end
  end
  return true
end

-- The ingredients on the belts for one way of splitting them (see `splits_of`). Nil when a belt would have more than two, when
-- a raw ingredient would go on belt b or c (a belt of raw items fills both lanes, so it can only be side-loaded onto belt a), or when
-- the items that one supplier makes together do not ride one belt.
-- Also gives how late in the recipe the ingredients of belt b and of belt c are, as the sums of their places.
---@param lanes string[]
---@param letters string[]  the belt of each ingredient
---@param raw table<string, true>
---@param together string[][]
---@return bpgen.Belts|nil
---@return {b: integer, c: integer, d: integer}|nil later
local function split_ingredients(lanes, letters, raw, together)
  if not keeps_together(lanes, letters, together) then
    return nil
  end
  local belts, later = {a = {}, b = {}}, {b = 0, c = 0, d = 0}
  for index, name in ipairs(lanes) do
    local letter = letters[index]
    if letter ~= "a" and raw[name] then
      return nil
    end
    belts[letter] = belts[letter] or {}
    belts[letter][#belts[letter] + 1] = name
    later[letter] = (later[letter] or 0) + index
  end
  if not fits_lanes(belts) then
    return nil
  end
  return belts, later
end

-- How much of its full speed a machine can use for this split, or nil when its slots
-- cannot serve all the belts. Without an inserter limit every split is as good.
---@param inputs bpgen.PlanInput[]
---@param belts bpgen.Belts
---@param limits bpgen.InserterLimits|nil
---@return number|nil
local function split_fraction(inputs, belts, limits)
  if not limits then
    return 1
  end
  local flows = inserter_flow.flows_of(inputs, belts)
  local counts = inserter_flow.allotted_counts(flows, limits)
  return counts and inserter_flow.input_fraction(flows, counts, limits)
end

-- What decides between two splits that run the machine equally fast, in order, the smaller number winning: how many
-- ingredients are on belt c (none when there are two belts, so fewer belts win) and on belt b, and how early in the recipe
-- the ingredients of belt c and then of belt b are (so the ingredients go on the belts in the recipe's order where nothing
-- else decides).
---@param split {belts: bpgen.Belts, later: {b: integer, c: integer, d: integer}}
---@return integer[]
local function tie_breaks(split)
  return {#(split.belts.c or {}), #split.belts.b, -split.later.c, -split.later.b, -split.later.d}
end

-- Whether a split beats the best so far: it runs the machine faster, or equally fast with a smaller number in the first
-- place that `tie_breaks` differs.
---@param candidate {fraction: number, belts: bpgen.Belts, later: {b: integer, c: integer, d: integer}}
---@param best {fraction: number, belts: bpgen.Belts, later: {b: integer, c: integer, d: integer}}|nil
---@return boolean
local function is_better(candidate, best)
  if not best then
    return true
  end
  if math.abs(candidate.fraction - best.fraction) > EPSILON then
    return candidate.fraction > best.fraction
  end
  local here, there = tie_breaks(candidate), tie_breaks(best)
  for index = 1, #here do
    if here[index] ~= there[index] then
      return here[index] < there[index]
    end
  end
  return false
end

-- Which ingredients ride which belt. A stage with up to two ingredients keeps them all on
-- belt a. With more, the split that lets a machine run fastest (see
-- `is_better`): it depends only on what one machine eats, not on the rate. Nil when no
-- split fits.
---@param stage bpgen.StageRequest
---@param lanes string[]
---@param raw table<string, true>
---@param together string[][]  the groups of ingredients that one supplier makes, which ride one belt
---@return bpgen.Belts|nil
function belt_splits.choose_belts(stage, lanes, raw, together)
  if #lanes <= LANES_PER_BELT then
    return {a = lanes, b = {}}
  end
  local inputs = inserter_flow.full_speed(stage)
  ---@type {fraction: number, belts: bpgen.Belts, later: {b: integer, c: integer, d: integer}}|nil
  local best
  for _, letters in ipairs(splits_of(#lanes, belt_splits.most_belts(stage))) do
    local belts, later = split_ingredients(lanes, letters, raw, together)
    local fraction = belts and split_fraction(inputs, belts, stage.inserters)
    if belts and fraction then
      local candidate = {fraction = fraction, belts = belts, later = assert(later, "belt_splits: a split that gives belts says where the later ingredients are")}
      if is_better(candidate, best) then
        best = candidate
      end
    end
  end
  return best and best.belts
end

return belt_splits
