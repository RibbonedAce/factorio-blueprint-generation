-- spec/core/shared_names_spec.lua
-- The optional names of the blueprint (scripts/core/shared_names.lua).

local shared_names = require("scripts.core.shared_names")

describe("the optional names of a blueprint", function()
  local names = {belt = "belt", inserter = "inserter", pole = "pole", pipe = "pipe"}

  it("gives the name the blueprint has", function()
    assert.are.equal("pipe", shared_names.required(names, "pipe"))
  end)

  it("stops, naming the part, when the blueprint has none", function()
    assert.has_error(function() shared_names.required(names, "pump") end, "the names of the blueprint give no pump, which this part of it needs")
  end)
end)
