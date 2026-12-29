-- spec/gui/surface_spec.lua
-- The parts of the preview (scripts/gui/surface.lua) that need no game: how far apart the entities of a blueprint are, how big the view is for a screen, where a camera has
-- to look and how far it has to zoom to show a box, and what the buttons that zoom and move it do. What the game does with them, the entities built on a surface of their
-- own, is checked in the real game (tests/preview_test.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see

local preview = require("scripts.gui.surface")

local SQUARE = {width = 400, height = 400}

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

  describe("the size of the view", function()
    it("is 0.6 of the height of the screen wide, and three quarters of that high, when the screen is wide enough", function()
      assert.are.same({width = 648, height = 486}, preview.view_for({width = 1920, height = 1080}, 1))
    end)

    it("is 0.45 of the width of the screen when that is less, as on a screen that is nearly square", function()
      assert.are.same({width = 450, height = 337}, preview.view_for({width = 1000, height = 1000}, 1))
    end)

    it("is for the pixels the game's GUI uses: the screen is divided by the scale of the GUI", function()
      assert.are.same(preview.view_for({width = 1920, height = 1080}, 1), preview.view_for({width = 3840, height = 2160}, 2))
    end)

    it("is 400 wide at the least, for a small screen", function()
      assert.are.same({width = 400, height = 300}, preview.view_for({width = 800, height = 600}, 1))
    end)

    it("is 800 wide at the most, for a big screen", function()
      assert.are.same({width = 800, height = 600}, preview.view_for({width = 5120, height = 2880}, 1))
    end)
  end)

  describe("what a camera shows", function()
    it("looks at the middle of the box", function()
      local position = preview.fit({left = -10, top = 4, right = 30, bottom = 8}, SQUARE)

      assert.are.same({x = 10, y = 6}, position)
    end)

    it("zooms so that the longer side of the box, with two tiles of margin on each side, fills a square view: 32 pixels of a tile at a zoom of 1", function()
      -- 20 tiles wide and 10 high, so 24 with the margin: 400 / (24 * 32)
      local _, zoom = preview.fit({left = 0, top = 0, right = 20, bottom = 10}, SQUARE)

      assert.is_true(math.abs(400 / (24 * 32) - zoom) < 1e-9)
    end)

    it("uses the longer side of a square view whichever it is", function()
      local _, wide = preview.fit({left = 0, top = 0, right = 20, bottom = 10}, SQUARE)
      local _, high = preview.fit({left = 0, top = 0, right = 10, bottom = 20}, SQUARE)

      assert.are.equal(wide, high)
    end)

    it("fits both the width and the height of the box in a view that is not square, the side that gives the smaller zoom", function()
      local view = {width = 640, height = 480}
      -- 36 wide and 14 high with the margin: the width gives 640 / 36, the height 480 / 14: the width is the one that fits
      local _, wide = preview.fit({left = 0, top = 0, right = 32, bottom = 10}, view)
      -- 12 wide and 44 high with the margin: the height is the one that fits
      local _, high = preview.fit({left = 0, top = 0, right = 8, bottom = 40}, view)

      assert.is_true(math.abs(640 / (36 * 32) - wide) < 1e-9)
      assert.is_true(math.abs(480 / (44 * 32) - high) < 1e-9)
    end)

    it("zooms in no further than 2 for a small box", function()
      local _, zoom = preview.fit({left = 0, top = 0, right = 1, bottom = 1}, SQUARE)

      assert.are.equal(2, zoom)
    end)

    it("zooms out no further than 0.12 for a huge box, past which the view of the camera goes black: it is shown from its middle", function()
      local position, zoom = preview.fit({left = 0, top = 0, right = 1000, bottom = 600}, SQUARE)

      assert.are.same({x = 500, y = 300}, position)
      assert.are.equal(0.12, zoom)
    end)

    it("zooms by the size of the view: a view twice as wide and high takes twice the zoom", function()
      local _, small = preview.fit({left = 0, top = 0, right = 20, bottom = 20}, {width = 200, height = 200})
      local _, large = preview.fit({left = 0, top = 0, right = 20, bottom = 20}, SQUARE)

      assert.is_true(math.abs(large - 2 * small) < 1e-9)
    end)
  end)

  describe("the buttons that zoom", function()
    it("come in by one and a half times and go out by as much", function()
      assert.is_true(math.abs(preview.zoomed(0.4, 1) - 0.6) < 1e-9)
      assert.is_true(math.abs(preview.zoomed(0.6, -1) - 0.4) < 1e-9)
    end)

    it("come in no further than 2 and go out no further than 0.12", function()
      assert.are.equal(2, preview.zoomed(1.8, 1))
      assert.are.equal(0.12, preview.zoomed(0.13, -1))
    end)

    it("stop going out at 0.12, past which the view of the camera went black: eight presses from the most in, which reached 0.078, stop there", function()
      local zoom = 2
      for _ = 1, 8 do
        zoom = preview.zoomed(zoom, -1)
      end

      assert.are.equal(0.12, zoom)
    end)

    it("come in again from the furthest out, as the camera was never taken past it", function()
      assert.is_true(math.abs(preview.zoomed(0.12, 1) - 0.18) < 1e-9)
    end)

    it("come back to the zoom they started at when one in and one out are pressed within the limits", function()
      assert.is_true(math.abs(preview.zoomed(preview.zoomed(0.5, 1), -1) - 0.5) < 1e-9)
    end)
  end)

  describe("the arrows that move the camera", function()
    it("move it a quarter of what the view shows across: at a zoom of 1 a view of 640 pixels shows 20 tiles", function()
      local moved = preview.panned({x = 10, y = 20}, 1, {width = 640, height = 480}, 1, 0)

      assert.are.same({x = 15, y = 20}, moved) -- a quarter of 20 tiles
    end)

    it("move it a quarter of what the view shows up and down, which is its height", function()
      local moved = preview.panned({x = 10, y = 20}, 1, {width = 640, height = 480}, 0, -1)

      assert.are.same({x = 10, y = 16.25}, moved) -- 480 pixels are 15 tiles, and a quarter of them is 3.75, up
    end)

    it("move it less when zoomed in, as the view shows less: at a zoom of 2 half as far", function()
      local view = {width = 640, height = 480}
      local near, far = preview.panned({x = 0, y = 0}, 2, view, 1, 0), preview.panned({x = 0, y = 0}, 1, view, 1, 0)

      assert.are.equal(far.x / 2, near.x)
    end)

    it("move it left and right, and up and down, by the same distance the other way", function()
      local view = {width = 640, height = 480}
      local there = preview.panned({x = 3, y = 4}, 0.5, view, 1, 1)

      assert.are.same({x = 3, y = 4}, preview.panned(there, 0.5, view, -1, -1))
    end)

    it("leave it where it is for no arrow", function()
      assert.are.same({x = 3, y = 4}, preview.panned({x = 3, y = 4}, 0.5, {width = 640, height = 480}, 0, 0))
    end)
  end)
end)
