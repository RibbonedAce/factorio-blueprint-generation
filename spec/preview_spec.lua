-- spec/preview_spec.lua
-- The parts of the preview (scripts/preview.lua) that need no game: how far apart the entities of a blueprint are, and where a camera has to look and how far it has to
-- zoom to show a box. What the game does with them, the entities built on a surface of their own, is checked in the real game (tests/preview_test.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local preview = require("scripts.preview")

describe("the preview", function()
  describe("the extent of a blueprint", function()
    it("is the box of the least and the most of the positions of its entities", function()
      local entities = {{position = {x = 3, y = -4}}, {position = {x = -2.5, y = 6}}, {position = {x = 0, y = 0}}}

      assert.are.same({left = -2.5, top = -4, right = 3, bottom = 6}, preview.extent_of(entities))
    end)

    it("is a point for one entity", function()
      assert.are.same({left = 1, top = 2, right = 1, bottom = 2}, preview.extent_of({{position = {x = 1, y = 2}}}))
    end)

    it("is refused for a blueprint with no entity, which has nothing to show", function()
      assert.has.errors(function() preview.extent_of({}) end)
    end)
  end)

  describe("what a camera shows", function()
    it("looks at the middle of the box", function()
      local position = preview.fit({left = -10, top = 4, right = 30, bottom = 8}, 400)

      assert.are.same({x = 10, y = 6}, position)
    end)

    it("zooms so that the longer side of the box, with two tiles of margin on each side, fills the view: 32 pixels of a tile at a zoom of 1", function()
      -- 20 tiles wide and 10 high, so 24 with the margin: 400 / (24 * 32)
      local _, zoom = preview.fit({left = 0, top = 0, right = 20, bottom = 10}, 400)

      assert.is_true(math.abs(400 / (24 * 32) - zoom) < 1e-9)
    end)

    it("uses the longer side whichever it is", function()
      local _, wide = preview.fit({left = 0, top = 0, right = 20, bottom = 10}, 400)
      local _, high = preview.fit({left = 0, top = 0, right = 10, bottom = 20}, 400)

      assert.are.equal(wide, high)
    end)

    it("zooms in no further than 2 for a small box", function()
      local _, zoom = preview.fit({left = 0, top = 0, right = 1, bottom = 1}, 400)

      assert.are.equal(2, zoom)
    end)

    it("zooms out no further than 0.05 for a huge box", function()
      local _, zoom = preview.fit({left = 0, top = 0, right = 1000, bottom = 1000}, 400)

      assert.are.equal(0.05, zoom)
    end)

    it("zooms by the size of the view: a view twice as wide takes twice the zoom", function()
      local _, small = preview.fit({left = 0, top = 0, right = 100, bottom = 100}, 200)
      local _, large = preview.fit({left = 0, top = 0, right = 100, bottom = 100}, 400)

      assert.is_true(math.abs(large - 2 * small) < 1e-9)
    end)
  end)
end)
