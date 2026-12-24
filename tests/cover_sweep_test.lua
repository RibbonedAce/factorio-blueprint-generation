-- tests/cover_sweep_test.lua
-- A dev tool, not a check: finds a small set of cases (an unlock state, a recipe, a rate) that shows every feature of the generator's blueprints and
-- every pair of an unlock level and a feature, by building many candidates, noting the features of each and picking cases greedily, the one that
-- shows the most pairs not yet shown first. The features of a blueprint are what its entities are, how many machines each stage has (the counts
-- 1 to 6 as they are, the bigger ones by parity), what modules go in which machine, what comes in, what the message says, and why it was refused. The unlock
-- levels are the words of `unlock.describe`. It writes the picked cases to script-output/cover-cases.lua in the Factorio Test data folder;
-- tests/cases.lua is that file, copied.
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local recipes = require("scripts.recipes")
local unlock = require("tests.support.unlock")

-- The states swept, and the shares of a recipe's most that are tried (and the most just above, which is refused, and rate 1).
local STATES = {"start", "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "everything"}
local SHARES = {0.03, 0.15, 0.4, 1}

-- A number as the cases write it: three significant digits.
local function rounded(value)
  return tonumber(string.format("%.3g", value))
end

-- The count of machines in classes: 1 to 6 as they are, the bigger ones by parity (a column of an odd number has its last machine alone).
local function bucket(count)
  if count <= 6 then
    return tostring(count)
  end
  return count % 2 == 1 and "odd>6" or "even>6"
end

-- A count of something that is not a stage, in coarse classes.
local function coarse(count)
  if count == 0 then
    return "0"
  elseif count == 1 then
    return "1"
  elseif count <= 3 then
    return "2-3"
  elseif count <= 7 then
    return "4-7"
  end
  return "8+"
end

-- The names of the messages in a localised string, however deep.
local function message_keys(message, found)
  if type(message) == "table" then
    if type(message[1]) == "string" and message[1]:find("^blueprint%-generation%.") then
      found[#found + 1] = message[1]
    end
    for _, part in ipairs(message) do
      message_keys(part, found)
    end
  end
  return found
end

-- The structure of a blueprint, as a set of words.
---@return string[]
local function structure_of(result)
  local features, stages, counted = {}, {}, {}
  local stage_count = 0
  for _, entity in ipairs(result.entities) do
    local prototype = prototypes.entity[entity.name]
    features["has " .. entity.name] = true
    counted[entity.name] = (counted[entity.name] or 0) + 1
    if prototype.crafting_categories or prototype.type == "beacon" then
      local key = entity.name .. "|" .. tostring(entity.recipe)
      if not stages[key] then
        stages[key] = {name = entity.name, count = 0}
        stage_count = stage_count + 1
      end
      stages[key].count = stages[key].count + 1
    end
    for _, request in ipairs(entity.items or {}) do
      features["module " .. request.id.name .. " in " .. entity.name] = true
    end
    if entity.mirror then
      features["mirrored machine"] = true
    end
  end
  for _, stage in pairs(stages) do
    features["stage " .. stage.name .. " " .. bucket(stage.count)] = true
  end
  features["stages " .. math.min(stage_count, 6)] = true
  for name, count in pairs(counted) do
    local type = prototypes.entity[name].type
    if type == "splitter" or type == "underground-belt" or type == "pipe-to-ground" or type == "pump" or type == "inserter" or type == "container" or
      type == "logistic-container" then
      features["count " .. name .. " " .. coarse(count)] = true
    end
  end
  if result.inputs then
    local belts, fluids = 0, 0
    for _, input in ipairs(result.inputs) do
      if input.type == "fluid" then
        fluids = fluids + 1
      else
        belts = belts + 1
      end
    end
    features["inputs belts " .. math.min(belts, 8)] = true
    features["inputs fluids " .. math.min(fluids, 3)] = true
  else
    features["no inputs listed"] = true
  end
  for _, key in ipairs(message_keys(result.message, {})) do
    features["message " .. key] = true
  end
  local list = {}
  for feature in pairs(features) do
    list[#list + 1] = feature
  end
  table.sort(list)
  return list
end

describe("the cover of the generator's blueprints", function()
  test("finds the cases that show every pair of an unlock level and a feature", function()
    local force = game.forces.player
    local ids, names = {}, {}
    local function id_of(word)
      local id = ids[word]
      if not id then
        id = #names + 1
        ids[word], names[id] = id, word
      end
      return id
    end
    local candidates, by_key = {}, {}
    local started = helpers.create_profiler()
    for _, state_name in ipairs(STATES) do
      local state = unlock.STATES[state_name]
      unlock.apply(force, state)
      local levels = unlock.describe(state)
      local built, refused = 0, 0
      for _, recipe in ipairs(recipes.unlocked(force)) do
        -- The recipes of the group "unsorted" are the placeholders of blueprint parameters (`parameter-0` ...), which no picker offers.
        if prototypes.recipe[recipe].group.name == "unsorted" then
          goto next_recipe
        end
        local message = generator.max_rate_message(recipe, force)
        local most = type(message) == "table" and message[1] == "blueprint-generation.max-rate" and tonumber(message[2])
        local rates = {}
        if most then
          for _, share in ipairs(SHARES) do
            rates[#rates + 1] = {rate = rounded(most * share), share = share}
          end
          rates[#rates + 1] = {rate = rounded(most * 1.05), share = 1.05}
          if most >= 1 then
            rates[#rates + 1] = {rate = 1, share = 0}
          end
        else
          rates[1] = {rate = 1, share = 0} -- a recipe with no most (it is refused at any rate), once, for the message
        end
        for _, entry in ipairs(rates) do
          local ok, result, problem = pcall(generator.generate, recipe, entry.rate, force)
          assert(ok, string.format("%s %s at %s: the generator stopped: %s", state_name, recipe, entry.rate, tostring(result)))
          local structure, cost
          if result then
            built = built + 1
            structure, cost = structure_of(result), #result.entities
          else
            refused = refused + 1
            structure, cost = {}, 1
            for _, key in ipairs(message_keys(problem, {})) do
              structure[#structure + 1] = "refused " .. key
            end
          end
          structure[#structure + 1] = "share " .. entry.share
          local list, seen = {}, {}
          local function add(word)
            local id = id_of(word)
            if not seen[id] then
              seen[id] = true
              list[#list + 1] = id
            end
          end
          for _, level in ipairs(levels) do
            add("level " .. level)
          end
          for _, feature in ipairs(structure) do
            add(feature)
            for _, level in ipairs(levels) do
              add(level .. " + " .. feature)
            end
          end
          table.sort(list)
          local key = table.concat(list, ",")
          local known = by_key[key]
          if not known then
            known = {state = state_name, recipe = recipe, rate = entry.rate, features = list, cost = cost, built = result ~= nil, bound = #list}
            by_key[key] = known
            candidates[#candidates + 1] = known
          elseif cost < known.cost then
            known.state, known.recipe, known.rate, known.cost = state_name, recipe, entry.rate, cost
          end
        end
        ::next_recipe::
      end
      log(string.format("state %s: %d built, %d refused; %d different candidates so far, %d features", state_name, built, refused, #candidates, #names))
    end
    started.stop()
    log({"", "swept: ", started})

    -- Greedy cover, taking the candidate that shows the most features not shown yet (the cheaper one when equal). A candidate's gain only falls
    -- as features are shown, so the last gain worked out is an upper bound that lets most candidates be skipped.
    local shown, chosen, remaining = {}, {}, #names
    while remaining > 0 do
      local best, best_gain = nil, 0
      for _, candidate in ipairs(candidates) do
        if candidate.bound >= best_gain and candidate.bound > 0 then
          local gain = 0
          for _, id in ipairs(candidate.features) do
            if not shown[id] then
              gain = gain + 1
            end
          end
          candidate.bound = gain
          if gain > best_gain or (gain == best_gain and gain > 0 and candidate.cost < best.cost) then
            best, best_gain = candidate, gain
          end
        end
      end
      assert(best, "the greedy cover found no candidate for the features left")
      for _, id in ipairs(best.features) do
        if not shown[id] then
          shown[id] = true
          remaining = remaining - 1
        end
      end
      best.gain = best_gain
      chosen[#chosen + 1] = best
    end
    local per_state = {}
    for _, case in ipairs(chosen) do
      per_state[case.state] = (per_state[case.state] or 0) + 1
    end
    log(string.format("cover: %d cases show %d features and pairs; by state %s", #chosen, #names, serpent.line(per_state, {comment = false})))

    table.sort(chosen, function(first, second)
      if first.state ~= second.state then
        return first.state < second.state
      end
      if first.recipe ~= second.recipe then
        return first.recipe < second.recipe
      end
      return first.rate < second.rate
    end)
    local lines = {"-- tests/cases.lua\n-- The cases of tests/cover_sweep_test.lua: an unlock state (tests/support/unlock.lua), a recipe, a rate, and whether it is built.\nreturn {\n"}
    for _, case in ipairs(chosen) do
      lines[#lines + 1] = string.format("  {state = %q, recipe = %q, rate = %s, built = %s},\n", case.state, case.recipe, case.rate, tostring(case.built))
    end
    lines[#lines + 1] = "}\n"
    helpers.write_file("cover-cases.lua", table.concat(lines))
  end)
end)
