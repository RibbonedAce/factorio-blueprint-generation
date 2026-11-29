-- spec/planner/modules_spec.lua
-- What every machine of a step asks for, and how few speed modules a lone machine can do with (scripts/planner/modules.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local modules = require("scripts.planner.modules")

describe("modules", function()
  local step = {slots = 4, speed = "speed-module", efficiency = "efficiency-module"}
  local function speed(count) return {name = "speed-module", count = count} end
  local function efficiency(count) return {name = "efficiency-module", count = count} end

  describe("what every machine of a step asks for", function()
    it("fills every slot with productivity modules when the step takes them", function()
      local filled = modules.fill({slots = 4, productivity = "productivity-module"}, 1, nil)

      assert.are.same({{name = "productivity-module", count = 4}}, filled)
    end)

    it("fills every slot of several machines with speed modules", function()
      assert.are.same({speed(4)}, modules.fill(step, 3, nil))
    end)

    it("gives a lone machine the speed modules it needs and efficiency modules in the rest", function()
      assert.are.same({speed(1), efficiency(3)}, modules.fill(step, 1, 1))
    end)

    it("fills a lone machine that needs no speed module with efficiency modules", function()
      assert.are.same({efficiency(4)}, modules.fill(step, 1, 0))
    end)

    it("fills a lone machine that needs every slot for speed with speed modules", function()
      assert.are.same({speed(4)}, modules.fill(step, 1, nil))
    end)

    it("leaves the slots of several machines empty without speed modules", function()
      assert.is_nil(modules.fill({slots = 2, efficiency = "efficiency-module"}, 2, nil))
    end)

    it("fills a lone machine with efficiency modules without speed modules", function()
      assert.are.same({efficiency(2)}, modules.fill({slots = 2, efficiency = "efficiency-module"}, 1, nil))
    end)

    it("leaves the other slots of a lone machine empty without efficiency modules", function()
      assert.are.same({speed(1)}, modules.fill({slots = 2, speed = "speed-module"}, 1, 1))
    end)

    it("asks for nothing for a lone machine that needs no speed module without efficiency modules", function()
      assert.is_nil(modules.fill({slots = 2, speed = "speed-module"}, 1, 0))
    end)

    it("asks for nothing for a step that takes no modules", function()
      assert.is_nil(modules.fill(nil, 1, nil))
    end)
  end)

  describe("the speed modules a lone machine needs", function()
    local function makes(machine_speed) return 100 * machine_speed end
    local slower = {1, 1.2} -- the speeds with no speed module and with one, of two

    it("takes none when the machine makes enough without", function()
      assert.are.same({0, 1}, {modules.fewest_for_one(slower, makes, 100)})
    end)

    it("takes as few as make enough", function()
      assert.are.same({1, 1.2}, {modules.fewest_for_one(slower, makes, 110)})
    end)

    it("allows for the rounding of the numbers", function()
      assert.are.same({1, 1.2}, {modules.fewest_for_one(slower, makes, makes(1.2) + 1e-12)})
    end)

    it("says nothing when only a full set of speed modules makes enough", function()
      assert.is_nil(modules.fewest_for_one(slower, makes, 130))
    end)

    it("says nothing for a step without speed modules", function()
      assert.is_nil(modules.fewest_for_one(nil, makes, 1))
    end)
  end)
end)
