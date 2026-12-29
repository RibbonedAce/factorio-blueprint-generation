-- scripts/core/shared_names.lua
-- The optional names of `bpgen.SharedNames` (the pipe, the pump, the lamp, the splitter and the rest), for the code that is only reached when the blueprint has
-- the part: a name the blueprint lacks there is a bug and stops with a message that says which, not a blueprint with a missing entity.

local shared_names = {}

---@alias bpgen.OptionalName "pipe"|"pipe_to_ground"|"pump"|"panel"|"lamp"|"splitter"|"underground"|"long_inserter"|"fast_inserter"|"bulk_inserter"

-- The name of a part that the code needs, or a stop when the names do not give it.
---@param names bpgen.SharedNames
---@param field bpgen.OptionalName
---@return string
function shared_names.required(names, field)
  return (assert(names[field], "the names of the blueprint give no " .. field .. ", which this part of it needs"))
end

return shared_names
