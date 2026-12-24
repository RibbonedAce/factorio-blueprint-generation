-- tests/hash_test.lua
-- Writes a hash of the blueprint of each case of tests/cases.lua to script-output/cover-hashes.txt in the Factorio Test data folder, one line a case:
-- the case and a hash of the blueprint as a set of entities (no entity numbers, the wires by the entities they join), or "refused". Run the suite in
-- two trees (the working tree and a checkout of the commit before, `git worktree add <dir> HEAD`, with the `factorio-test` mod in its
-- `factorio-test-data-dir/mods`) and compare the two files with diff: no difference is the proof that a change left the blueprints of the cases as
-- they were (see .agents/verification.md).
---@diagnostic disable: undefined-global  -- describe, test ... are the globals of Factorio Test

local generator = require("scripts.generator")
local unlock = require("tests.support.unlock")

local cases = require("tests.cases")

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

describe("the hashes of the cover", function()
  test("are written for every case", function()
    local force = game.forces.player
    local lines, current_state = {}, nil
    for _, case in ipairs(cases) do
      if current_state ~= case.state then
        unlock.apply(force, unlock.STATES[case.state])
        current_state = case.state
      end
      local ok, result = pcall(generator.generate, case.recipe, case.rate, force)
      local what = ok and (result and hash(canonical(result.entities)) or "refused") or "error"
      lines[#lines + 1] = string.format("%s %s %s %s\n", case.state, case.recipe, tostring(case.rate), what)
    end
    helpers.write_file("cover-hashes.txt", table.concat(lines))
  end)
end)
