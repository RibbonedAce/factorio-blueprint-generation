-- tests/support/hashes.lua
-- What a generated blueprint comes to as two hashes, for the golden file (tests/golden.lua): the blueprint as a set of entities (no entity numbers, the
-- wires by the entities they join), and its text (the description, the message to the player and what comes in; for a refusal, the message that says
-- why). A change to a blueprint, to a number in its description or to any word the player reads changes the hash. Pure Lua: it needs no game, only the
-- result of the generator, so a spec can use it too.

local hashes = {}

-- A value as text, keys in order, so that two equal values are the same text.
---@param value any
---@return string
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
---@param entities bpgen.Entity[]
---@return string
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
---@param text string
---@return string
local function hash(text)
  local first, second = 5381, 52711
  for index = 1, #text do
    local byte = text:byte(index)
    first = (first * 33 + byte) % 4294967296
    second = (second * 31 + byte * 7 + index) % 4294967296
  end
  return string.format("%08x%08x", first, second)
end

-- What a case gives, as two hashes ("entities text") for a blueprint, or "refused <hash of the message>" for a refusal.
---@param result bpgen.Generated|nil
---@param problem LocalisedString|nil
---@return string
function hashes.of(result, problem)
  if not result then
    return "refused " .. hash(serialize(problem))
  end
  return hash(canonical(result.entities)) .. " " .. hash(serialize({result.description, result.message, result.inputs}))
end

-- The name of a case in the golden file: its state of research, its recipe and its rate.
---@param case {state: string, recipe: string, rate: number}
---@return string
function hashes.key_of(case)
  return string.format("%s %s %s", case.state, case.recipe, tostring(case.rate))
end

return hashes
