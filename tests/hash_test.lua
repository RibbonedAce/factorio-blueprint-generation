-- tests/hash_test.lua
-- The golden check of the cover: each case of tests/cases.lua is generated, and what comes out is hashed in two parts, the blueprint as a set of
-- entities (no entity numbers, the wires by the entities they join) and its text (the description, the message to the player and what comes in; for a
-- refusal, the message that says why). The hashes are compared with tests/golden.lua, so a change to a blueprint, to a number in its description or to
-- any word the player reads fails here and names the cases.
-- When a change is meant, make the golden file again: the test also writes `cover-golden.lua` into the `script-output` folder of the Factorio Test
-- data folder (factorio-test-data-dir/script-output/); copy it over tests/golden.lua, and read the difference in git: that is the list of blueprints
-- the change made different (see .agents/verification.md).
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local unlock = require("tests.support.unlock")

local golden = require("tests.golden")

local all_cases = {}
for _, list in ipairs({require("tests.cases"), require("tests.recipe_cases")}) do
  for _, case in ipairs(list) do
    all_cases[#all_cases + 1] = case
  end
end

-- A value as text, keys in order, so that two equal values are the same text.
local function serialize(value)
  if type(value) ~= "table" then
    return type(value) == "string" and string.format("%q", value) or tostring(value)
  end
  local keys = {}
  for key in pairs(value) do
    keys[#keys + 1] = key
  end
  table.sort(keys, function(first, second) return tostring(first) < tostring(second) end)
  local parts = {}
  for _, key in ipairs(keys) do
    parts[#parts + 1] = tostring(key) .. "=" .. serialize(value[key])
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

-- The blueprint as a set: no entity numbers, the wires by the entities they join.
local function canonical(entities)
  local key_of = {}
  for _, entity in ipairs(entities) do
    key_of[entity.entity_number] = string.format("%s@%s,%s", entity.name, entity.position.x, entity.position.y)
  end
  local lines = {}
  for _, entity in ipairs(entities) do
    local copy = {}
    for key, value in pairs(entity) do
      if key ~= "entity_number" and key ~= "wires" then
        copy[key] = value
      end
    end
    local wires = {}
    for _, wire in ipairs(entity.wires or {}) do
      wires[#wires + 1] = key_of[wire[1]] .. ">" .. key_of[wire[3]]
    end
    table.sort(wires)
    copy.wires = wires
    lines[#lines + 1] = serialize(copy)
  end
  table.sort(lines)
  return table.concat(lines, "\n")
end

-- A simple 32-bit string hash, twice with different seeds, which is plenty to tell two blueprints apart.
local function hash(text)
  local first, second = 5381, 52711
  for index = 1, #text do
    local byte = text:byte(index)
    first = (first * 33 + byte) % 4294967296
    second = (second * 31 + byte * 7 + index) % 4294967296
  end
  return string.format("%08x%08x", first, second)
end

-- What a case gives, as two hashes ("entities text"), or "error <text>" when the generator stops, or "refused <text>" for a refusal.
---@param case table
---@param force LuaForce
---@return string
local function hashes_of(case, force)
  local ok, result, problem = pcall(generator.generate, case.recipe, case.rate, force)
  if not ok then
    return "error " .. hash(tostring(result))
  elseif not result then
    return "refused " .. hash(serialize(problem))
  end
  return hash(canonical(result.entities)) .. " " .. hash(serialize({result.description, result.message, result.inputs}))
end

describe("the hashes of the cover", function()
  test("are those of the golden file for every case", function()
    local force = game.forces.player
    local now, current_state = {}, nil
    local seen = {}
    for _, case in ipairs(all_cases) do
      local key = string.format("%s %s %s", case.state, case.recipe, tostring(case.rate))
      if current_state ~= case.state then
        unlock.apply(force, unlock.STATES[case.state])
        current_state = case.state
      end
      if not seen[key] then -- a case of a recipe may be in the cover too
        seen[key] = true
        now[#now + 1] = {key = key, value = hashes_of(case, force)}
        if #now % 50 == 0 then -- the test is long, and Factorio Test stops a run that prints nothing for 300 seconds
          log(string.format("hashed %d of %d cases", #now, #all_cases))
        end
      end
    end
    local lines, different = {"return {\n"}, {}
    for _, entry in ipairs(now) do
      lines[#lines + 1] = string.format("  [%q] = %q,\n", entry.key, entry.value)
      if golden[entry.key] ~= entry.value then
        different[#different + 1] = entry.key
      end
    end
    lines[#lines + 1] = "}\n"
    helpers.write_file("cover-golden.lua", table.concat(lines))
    assert(#different == 0, string.format("%d cases are not as the golden file has them, the first: %s", #different, table.concat(different, "; ", 1, math.min(#different, 8))))
  end)
end)
