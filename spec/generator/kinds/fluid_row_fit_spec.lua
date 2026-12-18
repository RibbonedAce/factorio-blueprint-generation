-- spec/generator/kinds/fluid_row_fit_spec.lua
-- How many machines stand one under the other in the length a run of pipes may have (`fluid_row_kind.machines_that_fit`).

local fluid_row_kind = require("scripts.generator.kinds.fluid_row")

describe("fluid_row_kind.machines_that_fit", function()
  it("gives as many machines as the 320 tiles of a pipeline hold, for a row of machines", function()
    assert.are.same({106, 64}, {fluid_row_kind.machines_that_fit({machine_size = 3}), fluid_row_kind.machines_that_fit({machine_size = 5})})
  end)

  it("leaves the tiles the run spans beside the machines: 103 plants of 3 tiles for the final plants of a chain", function()
    assert.are.equal(103, fluid_row_kind.machines_that_fit({machine_size = 3}, fluid_row_kind.CHAIN_RUN_SPARE_TILES))
  end)

  it("keeps the run of the plants at its most within the 320 tiles", function()
    local plants = fluid_row_kind.machines_that_fit({machine_size = 3}, fluid_row_kind.CHAIN_RUN_SPARE_TILES)

    assert.is_true(plants * 3 + fluid_row_kind.CHAIN_RUN_SPARE_TILES <= 320)
  end)
end)
