-- spec/gui_spec.lua
-- The window (scripts/gui.lua), with stand-ins for its elements and the player (spec/support/fake_gui.lua) and the game of
-- spec/support/oil_game.lua: the picker of the product that a recipe that makes several things has, and what it changes. The player's
-- picks are made as the game does it: the value of the picker changes, and the handler of the change is called.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` and `_G.game = ...` are how a spec fakes the game's globals

local builders = require("spec.support.builders")
local fake_gui = require("spec.support.fake_gui")
local generator = require("scripts.generator")
local gui = require("scripts.gui")
local oil_game = require("spec.support.oil_game")
local options = require("scripts.core.options")
local preview = require("scripts.gui.surface")

local a_recipe, fluid_of = builders.a_recipe, builders.fluid_of

local ADVANCED = "advanced-oil-processing"

describe("the window", function()
  local advanced = a_recipe{
    energy = 5, ingredients = {fluid_of(50, "water"), fluid_of(100, "crude-oil")},
    products = {fluid_of(25, "heavy-oil"), fluid_of(45, "light-oil"), fluid_of(55, "petroleum-gas")}, category = "oil-processing",
  }
  local player, frame
  local unlock_by_making = false -- the value of the mod setting of the player that asks for what the force has made; a spec sets it before it opens the window
  local print_log = true -- the value of the mod setting that asks for the message after a blueprint is made, which is on to start with, as the game gives it

  -- The preview (scripts/gui/surface.lua) builds entities on a surface of the game, which the stand-in game has none of: the window is given stand-ins for what it calls, which
  -- keep what they are asked for, and give the box that a preview of ten tiles by five has. tests/preview_test.lua builds real ones in the game.
  local real_clear, real_empty, real_build = preview.clear, preview.empty, preview.build
  local cleared, emptied, built, builds -- the keys of the players whose preview was cleared for good and the ones whose entities were taken off, in order; what the last preview was built for: {key, entities}; how many previews were built
  local BOX -- the box the stand-in gives for what it builds: a spec that needs another sets it
  local multiplayer -- what the stand-in game says of whether it is a multiplayer game
  local FURTHEST = 0.12 -- the furthest out the preview's camera zooms: further out the view of the game's camera is black (scripts/gui/surface.lua)

  before_each(function()
    cleared, emptied, built, builds = {}, {}, nil, 0
    BOX = {left = -5, top = -2.5, right = 5, bottom = 2.5}
    preview.clear = function(key) cleared[#cleared + 1] = key end
    preview.empty = function(key) emptied[#emptied + 1] = key end
    preview.build = function(key, entities)
      built, builds = {key = key, entities = entities}, builds + 1
      return {surface_index = 7, box = BOX, count = #entities}
    end
    unlock_by_making = false
    print_log = true
    -- With the crackings: they make the gas the product to start with.
    _G.prototypes = oil_game.the_game{
      recipes = builders.merged(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES), {[ADVANCED] = advanced}), module_tiers = 3,
    }
    player = fake_gui.player(builders.fake_force{})
    multiplayer = false
    _G.game = {get_player = function() return player end, is_multiplayer = function() return multiplayer end}
    _G.storage = {}
    _G.settings = {get_player_settings = function()
      return {[options.UNLOCK_SETTING] = {value = unlock_by_making}, [options.LOG_SETTING] = {value = print_log}}
    end}
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
    frame = player.gui.screen["blueprint-generation-frame"]
  end)

  after_each(function()
    preview.clear, preview.empty, preview.build = real_clear, real_empty, real_build
    _G.game = nil
    _G.storage = nil
    _G.settings = nil
  end)

  -- The element of that name anywhere under the window, looking through the children of each (the elements of the window are in rows).
  local function find(element, name)
    if rawget(element, "name") == name then
      return element
    end
    for _, child in ipairs(element.children) do
      local found = find(child, name)
      if found then
        return found
      end
    end
    return nil
  end

  local function product_row()
    return find(frame, "blueprint-generation-product-row")
  end

  local function product_picker()
    return find(product_row(), "blueprint-generation-product")
  end

  local function picks(picker, value)
    picker.elem_value = value
    gui.on_elem_changed({element = picker, player_index = 1})
  end

  local function picks_recipe(name)
    picks(find(frame, "blueprint-generation-recipe"), name)
  end

  local function clicks_generate()
    gui.on_click({element = {name = "blueprint-generation-generate"}, player_index = 1})
  end

  -- What the window says of the most a blueprint can make: the words at the right of the rate field, or, when the recipe cannot be made, the line under it that
  -- says why.
  local function max_rate_line()
    local status = find(frame, "blueprint-generation-status")
    return status.visible and status.caption or find(frame, "blueprint-generation-max-rate").caption
  end

  it("does not open for a force that cannot build a basic part yet, and says which, in the second before the game greys the shortcut out", function()
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes the window the spec opened
    player.force = builders.fake_force{locked = {"inserter"}}

    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})

    assert.is_nil(player.gui.screen["blueprint-generation-frame"])
    assert.are.same({require("scripts.messages").basics_missing({"inserter"})}, player.printed)
  end)

  -- The window closed and opened again, as the shortcut does it, for the recipe, the rate and the rest to be kept in between.
  local function reopens_window()
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes it
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
    frame = player.gui.screen["blueprint-generation-frame"]
  end

  local function recipe_picker()
    return find(frame, "blueprint-generation-recipe")
  end

  local function rate_field()
    return find(frame, "blueprint-generation-rate")
  end

  it("starts with the recipe the mod is set to start with and a rate of 60 the first time", function()
    assert.are.same({require("scripts.core.config").default_recipe, "60"}, {recipe_picker().elem_value, rate_field().text})
  end)

  it("shows the recipe, the product and the rate it was closed with when it is opened again", function()
    picks_recipe(ADVANCED)
    picks(product_picker(), "light-oil")
    rate_field().text = "125"

    reopens_window()

    assert.are.same({ADVANCED, "light-oil", "125"}, {recipe_picker().elem_value, product_picker().elem_value, rate_field().text})
  end)

  it("shows no recipe when it was closed with none, and no product when it was closed with none", function()
    picks_recipe(ADVANCED)
    picks(product_picker(), nil)
    reopens_window()
    assert.are.same({ADVANCED, nil}, {recipe_picker().elem_value, product_picker().elem_value})

    picks_recipe(nil)
    reopens_window()
    assert.are.same({nil, false}, {recipe_picker().elem_value, product_row().visible})
  end)

  it("keeps a rate that was cleared as it was, empty", function()
    rate_field().text = ""

    reopens_window()

    assert.are.equal("", rate_field().text)
  end)

  it("shows the recipe, the product and the rate after a blueprint is made, which closes the window", function()
    picks_recipe(ADVANCED)
    picks(product_picker(), "heavy-oil")
    rate_field().text = "30"

    clicks_generate()
    assert.is_nil(player.gui.screen["blueprint-generation-frame"])
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
    frame = player.gui.screen["blueprint-generation-frame"]

    assert.are.same({ADVANCED, "heavy-oil", "30"}, {recipe_picker().elem_value, product_picker().elem_value, rate_field().text})
  end)

  it("keeps what it shows when it is closed with the Esc or the E key, as when the shortcut closes it", function()
    picks_recipe(ADVANCED)
    rate_field().text = "7"

    gui.on_closed({element = frame, player_index = 1})
    assert.is_nil(player.gui.screen["blueprint-generation-frame"])
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
    frame = player.gui.screen["blueprint-generation-frame"]

    assert.are.same({ADVANCED, "7"}, {recipe_picker().elem_value, rate_field().text})
  end)

  it("does not show a recipe it was closed with that the picker no longer offers, but an empty picker", function()
    picks_recipe(ADVANCED)
    local without = {}
    for name, recipe in pairs(builders.merged(oil_game.RECIPES, oil_game.CRACKING_RECIPES)) do
      without[name] = name ~= ADVANCED and recipe or nil
    end
    _G.prototypes = oil_game.the_game{recipes = without, module_tiers = 3}

    reopens_window()

    assert.are.same({nil, false}, {recipe_picker().elem_value, product_row().visible})
  end)

  it("keeps it for each player apart", function()
    picks_recipe(ADVANCED)
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes it, keeping it for player 1
    player.index = 2
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 2})
    frame = player.gui.screen["blueprint-generation-frame"]

    assert.are.same({require("scripts.core.config").default_recipe, "60"}, {recipe_picker().elem_value, rate_field().text})
  end)

  local function clicks_refresh()
    gui.on_click({element = {name = "blueprint-generation-refresh"}, player_index = 1})
  end

  local function preview_panel()
    return find(frame, "blueprint-generation-preview-panel")
  end

  local function preview_camera()
    return find(frame, "blueprint-generation-preview-camera")
  end

  local function preview_message()
    return find(frame, "blueprint-generation-preview-message")
  end

  it("has the preview panel at the right of the main panel, in the same window, as long as the window is open", function()
    assert.are.same({"horizontal", "blueprint-generation-main", "blueprint-generation-preview-panel"}, {frame.direction, frame.children[1].name, frame.children[2].name})
    assert.are.equal(2, #frame.children)
  end)

  it("has the Refresh button at the bottom right of the preview panel, apart from the Generate button, which is in the main panel", function()
    local bottom = preview_panel().children[#preview_panel().children]
    local button, box, space = bottom.children[#bottom.children], bottom.children[#bottom.children - 1], bottom.children[#bottom.children - 2]

    assert.are.same({"empty-widget", true}, {space.type, space.style.horizontally_stretchable})
    assert.are.equal("blueprint-generation-preview-auto", box.name) -- the box of the automatic refresh is the one at the left of Refresh
    assert.are.same({"button", "blueprint-generation-refresh", {"blueprint-generation.preview-refresh"}}, {button.type, button.name, button.caption})
    assert.is_nil(find(frame.children[1], "blueprint-generation-refresh"))
    assert.is_nil(find(preview_panel(), "blueprint-generation-generate"))
    assert.is_not_nil(find(frame.children[1], "blueprint-generation-generate"))
  end)

  it("says to press Refresh, with the camera out of sight, until the first Refresh", function()
    local hint = find(frame, "blueprint-generation-preview-hint")

    assert.are.same({{"blueprint-generation.preview-hint"}, true, false, false}, {hint.caption, hint.visible, preview_camera().visible, preview_message().visible})
    assert.is_nil(built)
  end)

  it("builds the blueprint for what the main panel says when Refresh is pressed, and shows it in the camera, fitted to it", function()
    find(frame, "blueprint-generation-rate").text = "30"

    clicks_refresh()

    local expected = generator.generate("iron-plate", 30, player.force)
    assert.are.same({1, #expected.entities}, {built.key, #built.entities})
    local camera, position, zoom = preview_camera(), preview.fit(BOX, preview.view_for(player.display_resolution, player.display_scale))
    assert.are.same({true, 7, {x = 0, y = 0}, zoom}, {camera.visible, camera.surface_index, camera.position, camera.zoom})
    assert.are.same({false, false}, {find(frame, "blueprint-generation-preview-hint").visible, preview_message().visible})
    assert.are.same({x = 0, y = 0}, position)
  end)

  -- The buttons that move the camera.
  local function control(id)
    return find(frame, "blueprint-generation-preview-control-" .. id)
  end

  local function presses(id)
    gui.on_click({element = control(id), player_index = 1})
  end

  local CONTROLS = {"zoom-in", "zoom-out", "fit", "left", "up", "down", "right"}

  it("has the buttons that move the camera in a row under the view, at the left of the Refresh button, out of use until a blueprint is shown", function()
    local bottom = preview_panel().children[#preview_panel().children]
    local names, enabled = {}, {}
    for index, id in ipairs(CONTROLS) do
      local button = bottom.children[index]
      names[index], enabled[index] = button.name, button.enabled
      assert.are.same({"button", {"blueprint-generation.preview-" .. id}, {"blueprint-generation.preview-" .. id .. "-tip"}}, {button.type, button.caption, button.tooltip})
    end

    local expected = {}
    for index, id in ipairs(CONTROLS) do
      expected[index] = "blueprint-generation-preview-control-" .. id
    end
    assert.are.same(expected, names)
    assert.are.same({false, false, false, false, false, false, false}, enabled)
  end)

  it("makes the view as big as the screen allows: 0.6 of its height, or 0.45 of its width, between 400 and 800 wide, and three quarters of that high", function()
    local function view_after(width, height, scale)
      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes the window
      player.display_resolution, player.display_scale = {width = width, height = height}, scale
      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
      frame = player.gui.screen["blueprint-generation-frame"]
      local holder = find(frame, "blueprint-generation-preview-view")
      return {holder.style.width, holder.style.height, preview_camera().style.width, preview_camera().style.height}
    end

    assert.are.same({648, 486, 648, 486}, view_after(1920, 1080, 1))   -- 0.6 of the height
    assert.are.same({432, 324, 432, 324}, view_after(1280, 720, 1))
    assert.are.same({400, 300, 400, 300}, view_after(800, 600, 1))     -- the least
    assert.are.same({800, 600, 800, 600}, view_after(3840, 2160, 1))   -- the most
    assert.are.same({648, 486, 648, 486}, view_after(3840, 2160, 2))   -- the same screen at a GUI scale of 200%
  end)

  it("lets the buttons of the camera be pressed once a blueprint is shown, and not when the preview says why there is none", function()
    clicks_refresh()
    for _, id in ipairs(CONTROLS) do
      assert.is_true(control(id).enabled, id)
    end

    picks_recipe(nil)
    clicks_refresh()
    for _, id in ipairs(CONTROLS) do
      assert.is_false(control(id).enabled, id)
    end
  end)

  it("zooms the camera in and out from where it is, by the step of the module, and not past the most the game takes", function()
    clicks_refresh()
    local start = preview_camera().zoom

    presses("zoom-in")
    assert.are.equal(preview.zoomed(start, 1), preview_camera().zoom)
    presses("zoom-out")
    presses("zoom-out")
    assert.are.equal(preview.zoomed(preview.zoomed(preview.zoomed(start, 1), -1), -1), preview_camera().zoom)
    for _ = 1, 30 do
      presses("zoom-in")
    end
    assert.are.equal(2, preview_camera().zoom)
  end)

  it("stops zooming out at the furthest the engine renders the world at, past which the view turns black, and comes in again from there", function()
    clicks_refresh()
    for _ = 1, 30 do
      presses("zoom-in")
    end
    for _ = 1, 8 do
      presses("zoom-out")
    end
    assert.are.equal(FURTHEST, preview_camera().zoom)

    presses("zoom-out")
    assert.are.equal(FURTHEST, preview_camera().zoom)
    presses("zoom-in")
    assert.are.equal(preview.zoomed(FURTHEST, 1), preview_camera().zoom)
  end)

  it("fits a blueprint too big for that at the furthest the engine renders the world at, from its middle, and Fit goes back to that", function()
    BOX = {left = -400, top = -200, right = 400, bottom = 200}
    clicks_refresh()
    presses("zoom-in")
    presses("right")

    presses("fit")

    assert.are.same({{x = 0, y = 0}, FURTHEST}, {preview_camera().position, preview_camera().zoom})
  end)

  it("does nothing, and does not fail, when the row of buttons or another element of the panel that is not a button of the camera is clicked", function()
    clicks_refresh()
    local camera = preview_camera()
    local position, zoom = camera.position, camera.zoom

    for _, name in ipairs({"blueprint-generation-preview-bottom", "blueprint-generation-preview-view", "blueprint-generation-preview-panel", "blueprint-generation-preview-camera"}) do
      assert.has_no.errors(function() gui.on_click({element = find(frame, name), player_index = 1}) end, name)
    end

    assert.are.same({position, zoom}, {camera.position, camera.zoom})
  end)

  it("moves the camera across and up and down, a quarter of what it shows, and leaves the zoom", function()
    clicks_refresh()
    local camera = preview_camera()
    local position, zoom, view = camera.position, camera.zoom, preview.view_for(player.display_resolution, player.display_scale)

    presses("right")
    assert.are.same({preview.panned(position, zoom, view, 1, 0), zoom}, {camera.position, camera.zoom})
    presses("down")
    presses("left")
    presses("left")
    presses("up")
    presses("up")
    local expected = preview.panned(preview.panned(preview.panned(preview.panned(preview.panned(preview.panned(position, zoom, view, 1, 0), zoom, view, 0, 1),
      zoom, view, -1, 0), zoom, view, -1, 0), zoom, view, 0, -1), zoom, view, 0, -1)
    assert.are.same({expected, zoom}, {camera.position, camera.zoom})
    assert.is_true(camera.position.x < position.x and camera.position.y < position.y)
  end)

  it("goes back to the fit of the blueprint, where the camera was and how far it was zoomed, when Fit is pressed after zooming and moving", function()
    clicks_refresh()
    local camera = preview_camera()
    local position, zoom = camera.position, camera.zoom
    presses("zoom-in")
    presses("right")
    presses("up")

    presses("fit")

    assert.are.same({position, zoom}, {camera.position, camera.zoom})
  end)

  it("keeps the fit of the new blueprint, not the old one, for Fit after Refresh is pressed again", function()
    clicks_refresh()
    presses("zoom-in")
    BOX = {left = -20, top = -10, right = 20, bottom = 10} -- the next blueprint is bigger
    clicks_refresh()
    local _, zoom = preview.fit(BOX, preview.view_for(player.display_resolution, player.display_scale))
    presses("zoom-out")
    presses("fit")

    assert.are.equal(zoom, preview_camera().zoom)
  end)

  it("does nothing when a button of the camera is pressed with the camera out of sight", function()
    local camera = preview_camera()
    local position, zoom = camera.position, camera.zoom

    assert.has_no.errors(function() presses("zoom-in") presses("left") presses("fit") end)

    assert.are.same({position, zoom}, {camera.position, camera.zoom})
  end)

  it("leaves the window open and the cursor alone when Refresh is pressed, as it only shows the blueprint", function()
    clicks_refresh()

    assert.is_not_nil(player.gui.screen["blueprint-generation-frame"])
    assert.is_nil(player.cursor_stack.entities)
    assert.are.same({}, player.printed)
  end)

  it("builds the preview with the options of the main panel, the same blueprint as Generate makes", function()
    local belts = find(frame, "blueprint-generation-option-belts")
    belts.selected_index = 2
    gui.on_selection_changed({element = belts, player_index = 1})

    clicks_refresh()

    local policies = require("scripts.generator.parts.policies")
    local expected = generator.generate("iron-plate", 60, player.force, nil, {policies = {belt = policies.shipped.belt.slowest}})
    assert.are.same(expected.entities, built.entities)
  end)

  it("says why in the preview panel, and takes the entities that were in it away, when what the main panel asks for cannot be made", function()
    picks_recipe(nil)

    clicks_refresh()

    assert.are.same({{"blueprint-generation.error-no-pick"}, true, false, {1}, {}},
      {preview_message().caption, preview_message().visible, preview_camera().visible, emptied, cleared})
    assert.is_nil(built)
    assert.are.same({}, player.printed)
  end)

  it("says the generator's own message in the preview panel when the recipe cannot be made", function()
    player.force = builders.fake_force{locked = {"iron-plate"}}

    clicks_refresh()

    local _, problem = generator.generate("iron-plate", 60, player.force)
    assert.are.same({problem, true, false}, {preview_message().caption, preview_message().visible, preview_camera().visible})
  end)

  it("takes the message away and shows the camera again when Refresh is pressed once what was asked for can be made", function()
    picks_recipe(nil)
    clicks_refresh()
    picks_recipe("iron-plate")

    clicks_refresh()

    assert.are.same({false, true}, {preview_message().visible, preview_camera().visible})
  end)

  it("empties the preview when the window is closed, by whichever way: the shortcut, Close, Esc or a blueprint made", function()
    local function closes_by(close)
      cleared = {}
      close()
      assert.are.same({1}, cleared)
      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- opens it again
      frame = player.gui.screen["blueprint-generation-frame"]
    end

    closes_by(function() gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) end)
    closes_by(function() gui.on_click({element = {name = "blueprint-generation-close"}, player_index = 1}) end)
    closes_by(function() gui.on_closed({element = frame, player_index = 1}) end)
    closes_by(function() clicks_generate() end)
  end)

  it("does nothing when Refresh is pressed with no window open", function()
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes it
    cleared = {}

    assert.has_no.errors(clicks_refresh)

    assert.are.same({{}, {}}, {cleared, emptied})
    assert.is_nil(built)
  end)

  -- The box of the automatic refresh, and the changes the preview follows when it is checked.
  local function auto_box()
    return find(frame, "blueprint-generation-preview-auto")
  end

  local function belts_option()
    return find(frame, "blueprint-generation-option-belts")
  end

  local function checks_auto(on)
    auto_box().state = on
    gui.on_checked_state_changed({element = auto_box(), player_index = 1})
  end

  local function types_rate(text)
    rate_field().text = text
    gui.on_text_changed({element = rate_field(), player_index = 1})
  end

  local function confirms_rate()
    gui.on_confirmed({element = rate_field(), player_index = 1})
  end

  -- A click on a part of the window that does nothing of its own: the line under the rate field.
  local function clicks_away()
    gui.on_click({element = find(frame, "blueprint-generation-status"), player_index = 1})
  end

  -- The box checked, with the preview that checking it makes forgotten, so that a spec counts the previews that what it does makes.
  local function auto_on()
    checks_auto(true)
    builds = 0
  end

  it("has the box of the automatic refresh immediately left of the Refresh button, unchecked to start with, with a word and a tooltip", function()
    local box = auto_box()
    local bottom = box.parent

    assert.are.same({"checkbox", false, {"blueprint-generation.preview-auto"}, {"blueprint-generation.preview-auto-tip"}}, {box.type, box.state, box.caption, box.tooltip})
    assert.are.equal("blueprint-generation-refresh", bottom.children[#bottom.children].name)
    assert.are.equal(box, bottom.children[#bottom.children - 1])
  end)

  it("makes the preview when the box is checked, and not when it is unchecked", function()
    checks_auto(true)
    assert.are.same({1, 7}, {builds, preview_camera().surface_index})
    assert.is_true(preview_camera().visible)

    checks_auto(false)
    assert.are.equal(1, builds)
  end)

  it("makes the preview with what the main panel says when the box is checked, and says why when it cannot be made", function()
    picks_recipe(nil)

    checks_auto(true)

    assert.are.same({0, {"blueprint-generation.error-no-pick"}, true}, {builds, preview_message().caption, preview_message().visible})
  end)

  it("makes no preview by itself for a change while the box is not checked", function()
    picks_recipe("iron-gear-wheel")
    types_rate("90")
    confirms_rate()
    clicks_away()
    belts_option().selected_index = 2
    gui.on_selection_changed({element = belts_option(), player_index = 1})

    assert.are.equal(0, builds)
  end)

  it("makes the preview again after the recipe is changed, once for each change", function()
    auto_on()

    picks_recipe("iron-gear-wheel")
    assert.are.equal(1, builds)
    picks_recipe("iron-plate")
    assert.are.equal(2, builds)
  end)

  it("makes the preview again after the product is changed", function()
    picks_recipe(ADVANCED)
    auto_on()

    picks(product_picker(), "light-oil")

    assert.are.equal(1, builds)
  end)

  it("makes the preview again after an option is changed: a choice in a drop-down, and a thing of a list moved", function()
    auto_on()

    belts_option().selected_index = 2
    gui.on_selection_changed({element = belts_option(), player_index = 1})
    assert.are.equal(1, builds)

    gui.on_click({element = find(frame, "blueprint-generation-rank-modules/speed/up"), player_index = 1})
    assert.are.equal(2, builds)
  end)

  it("does not make the preview for each key typed in the rate field", function()
    auto_on()

    types_rate("1")
    types_rate("12")
    types_rate("125")

    assert.are.equal(0, builds)
  end)

  it("makes the preview once when Enter is pressed in the rate field after typing in it, with the rate typed", function()
    auto_on()
    types_rate("125")

    confirms_rate()

    assert.are.same({1, "125"}, {builds, rate_field().text})
    assert.are.same(generator.generate("iron-plate", 125, player.force).entities, built.entities)
  end)

  it("makes the preview once when something else in the window is clicked after typing in the rate field", function()
    auto_on()
    types_rate("125")

    clicks_away()

    assert.are.equal(1, builds)
    clicks_away()
    assert.are.equal(1, builds) -- nothing was typed since
  end)

  it("makes the preview once, not twice, when Enter and a click away follow each other, and when Refresh is pressed after typing", function()
    auto_on()
    types_rate("125")
    confirms_rate()
    clicks_away()
    assert.are.equal(1, builds)

    types_rate("130")
    clicks_refresh()
    clicks_away()
    assert.are.equal(2, builds)
  end)

  it("makes no preview for a click away when nothing was typed, or for Enter in the field with nothing typed", function()
    auto_on()

    clicks_away()
    confirms_rate()
    gui.on_click({element = rate_field(), player_index = 1})

    assert.are.equal(0, builds)
  end)

  it("does not make the preview for a click on the rate field itself, which is the player getting into it", function()
    auto_on()
    types_rate("12")

    gui.on_click({element = rate_field(), player_index = 1})

    assert.are.equal(0, builds)
  end)

  it("forgets what was typed without making the preview when the box is not checked, so that checking it later makes it once and not again", function()
    types_rate("125")
    clicks_away()
    assert.are.equal(0, builds)

    checks_auto(true)
    assert.are.equal(1, builds)
    clicks_away()
    assert.are.equal(1, builds)
  end)

  it("does not make the preview again for a click on Generate or Close after typing, which have no use for it", function()
    auto_on()
    types_rate("125")

    clicks_generate()

    assert.are.equal(0, builds)
  end)

  it("keeps the box as it was left for the next time the window opens, and makes the preview when it opens with the box checked", function()
    checks_auto(true)
    builds = 0

    reopens_window()
    frame = player.gui.screen["blueprint-generation-frame"]

    assert.are.same({true, 1}, {auto_box().state, builds})
    assert.is_true(preview_camera().visible)
  end)

  it("opens with the box unchecked, and no preview made, when it was left unchecked or kept before there was a box", function()
    reopens_window()
    frame = player.gui.screen["blueprint-generation-frame"]
    assert.are.same({false, 0}, {auto_box().state, builds})

    storage.window_state[1].auto = nil
    reopens_window()
    frame = player.gui.screen["blueprint-generation-frame"]
    assert.are.same({false, 0}, {auto_box().state, builds})
  end)

  it("leaves the typing in the rate field of a window an older version left open alone", function()
    local old = player.gui.screen.add{type = "frame", name = "blueprint-generation-frame", direction = "vertical"} -- with no layout number, as an older build made it
    local field = old.add{type = "textfield", name = "blueprint-generation-rate"}

    assert.has_no.errors(function()
      gui.on_text_changed({element = field, player_index = 1})
      gui.on_confirmed({element = field, player_index = 1})
    end)

    assert.are.equal(0, builds)
  end)

  -- A window as the version before the preview built it, which a saved game can still have open: its rows are in the frame itself, with no main panel and no preview
  -- panel. It takes the place of the window the spec opened.
  local function opens_an_old_window()
    if player.gui.screen["blueprint-generation-frame"] then
      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes the new one
    end
    local old = player.gui.screen.add{type = "frame", name = "blueprint-generation-frame", direction = "vertical"}
    old.add{type = "flow", name = "blueprint-generation-recipe-row"}.add{type = "choose-elem-button", name = "blueprint-generation-recipe"}
    local buttons = old.add{type = "flow"}
    buttons.add{type = "button", name = "blueprint-generation-close"}
    buttons.add{type = "button", name = "blueprint-generation-generate"}
    cleared, emptied = {}, {}
    return old
  end

  -- A window as the build before the checkbox of the automatic refresh built it: it has the main panel and the preview panel, but its row under the view has another name
  -- and no checkbox, and it carries no layout number. It takes the place of the window the spec opened.
  local function opens_the_window_of_the_build_before()
    if player.gui.screen["blueprint-generation-frame"] then
      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes the new one
    end
    local old = player.gui.screen.add{type = "frame", name = "blueprint-generation-frame", direction = "horizontal"}
    old.add{type = "flow", name = "blueprint-generation-main"}
    local panel = old.add{type = "frame", name = "blueprint-generation-preview-panel"}
    panel.add{type = "flow", name = "blueprint-generation-preview-control-row"}
    cleared, emptied = {}, {}
    return old
  end

  it("builds the window with the layout number that tells it from one an older build left open", function()
    assert.are.equal(require("scripts.gui.window").LAYOUT, frame.tags.layout)
  end)

  it("takes the window of the build before down when it is closed with Esc or E, though it has both panels: it has no row under the view as this version builds it", function()
    local old = opens_the_window_of_the_build_before()

    assert.has_no.errors(function() gui.on_closed({element = old, player_index = 1}) end)

    assert.are.same({true, {}}, {player.gui.screen["blueprint-generation-frame"] == nil, cleared})
  end)

  it("opens a new window in place of the window of the build before when the shortcut is pressed, and acts on none of its buttons", function()
    local old = opens_the_window_of_the_build_before()
    for _, name in ipairs({"blueprint-generation-refresh", "blueprint-generation-generate", "blueprint-generation-close"}) do
      assert.has_no.errors(function() gui.on_click({element = {name = name, parent = old}, player_index = 1}) end, name)
      assert.is_nil(player.gui.screen["blueprint-generation-frame"], name)
      old = opens_the_window_of_the_build_before()
    end

    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})

    local new = player.gui.screen["blueprint-generation-frame"]
    assert.are.same({true, require("scripts.gui.window").LAYOUT, 0}, {new ~= old, new.tags.layout, builds})
  end)

  it("takes a window an older version left open down when it is closed with Esc or E, without an error, and keeps nothing of it", function()
    local old = opens_an_old_window() -- closing the new window for it keeps what that one showed
    local kept = storage.window_state[1]

    assert.has_no.errors(function() gui.on_closed({element = old, player_index = 1}) end)

    assert.are.same({true, {}}, {player.gui.screen["blueprint-generation-frame"] == nil, cleared})
    assert.are.equal(kept, storage.window_state[1])
  end)

  it("opens a new window in place of one an older version left open, when the shortcut is pressed", function()
    local old = opens_an_old_window()

    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})

    local new = player.gui.screen["blueprint-generation-frame"]
    assert.are.same({true, "blueprint-generation-main", "blueprint-generation-preview-panel"}, {new ~= old, new.children[1].name, new.children[2].name})
  end)

  it("takes a window an older version left open down when Generate, Close or Refresh is pressed in it, with no error and no blueprint", function()
    for _, name in ipairs({"blueprint-generation-generate", "blueprint-generation-close", "blueprint-generation-refresh"}) do
      opens_an_old_window()

      assert.has_no.errors(function() gui.on_click({element = {name = name}, player_index = 1}) end, name)

      assert.is_nil(player.gui.screen["blueprint-generation-frame"], name)
      assert.are.same({nil, {}}, {player.cursor_stack.entities, player.printed}, name)
    end
  end)

  it("leaves what is chosen or pressed in a window of an older version alone, which the new code does not know its way about in", function()
    local old = opens_an_old_window()
    local picker = old["blueprint-generation-recipe-row"]["blueprint-generation-recipe"]
    local inside = {name = "blueprint-generation-toggle-modules", parent = old}
    local rank = {name = "blueprint-generation-rank-modules/speed/up", parent = old}
    local box = {name = "blueprint-generation-check-module-tiers/1", parent = old}

    assert.has_no.errors(function()
      gui.on_elem_changed({element = picker, player_index = 1})
      gui.on_click({element = inside, player_index = 1})
      gui.on_click({element = rank, player_index = 1})
      gui.on_checked_state_changed({element = box, player_index = 1})
      gui.on_selection_changed({element = {name = "blueprint-generation-option-belts", parent = old}, player_index = 1})
    end)

    assert.is_not_nil(player.gui.screen["blueprint-generation-frame"])
  end)

  it("takes the window the save was made with down on the first tick after a single player save is loaded, and shows what it showed when it is opened again", function()
    _G.game.players = {[1] = player}
    picks_recipe("iron-gear-wheel")
    rate_field().text = "90"

    gui.on_loaded()

    assert.are.same({true, {1}}, {player.gui.screen["blueprint-generation-frame"] == nil, cleared})
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
    frame = player.gui.screen["blueprint-generation-frame"]
    assert.are.same({"iron-gear-wheel", "90"}, {recipe_picker().elem_value, rate_field().text})
  end)

  it("takes the window of an older build down on the first tick after a single player save is loaded, with nothing read from it", function()
    _G.game.players = {[1] = player}
    local old = player.gui.screen.add{type = "frame", name = "blueprint-generation-frame", direction = "vertical"} -- with no layout number
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes the current one

    gui.on_loaded()

    assert.is_false(old.valid)
    assert.is_nil(player.gui.screen["blueprint-generation-frame"])
  end)

  it("leaves the window alone when a save is loaded in multiplayer, where a player who joins runs the first tick alone and a change would put the game out of step", function()
    _G.game.players = {[1] = player}
    multiplayer = true

    gui.on_loaded()

    assert.are.same({true, {}}, {player.gui.screen["blueprint-generation-frame"] ~= nil, cleared})
  end)

  it("empties the preview of a player who has no window when a single player save is loaded, and fails for none", function()
    _G.game.players = {[1] = player}
    gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes the window the spec opened
    cleared = {}

    assert.has_no.errors(function() gui.on_loaded() end)

    assert.are.same({1}, cleared)
  end)

  it("takes the window down, an older one too, and empties the preview of each player, when the configuration of the game or of the mods changes", function()
    _G.game.players = {[1] = player}
    gui.on_configuration_changed()
    assert.are.same({true, {1}}, {player.gui.screen["blueprint-generation-frame"] == nil, cleared})

    opens_an_old_window()
    gui.on_configuration_changed()
    assert.are.same({true, {1}}, {player.gui.screen["blueprint-generation-frame"] == nil, cleared})
  end)

  it("puts the words, the picker of the recipe and the place of the picker of the product in one row, the product next to the recipe", function()
    local row = find(frame, "blueprint-generation-recipe-row")

    assert.are.same({"label", "choose-elem-button", "flow"}, {row.children[1].type, row.children[2].type, row.children[3].type})
    assert.are.same({"blueprint-generation-recipe", "blueprint-generation-product-row"}, {row.children[2].name, row.children[3].name})
    assert.are.same({"blueprint-generation.recipe-label"}, row.children[1].caption)
  end)

  it("puts the picker of the product next to the one of the recipe with no words of its own", function()
    picks_recipe(ADVANCED)

    assert.are.equal(1, #product_row().children)
    assert.are.same({"choose-elem-button"}, {product_row().children[1].type})
    assert.are.equal(find(frame, "blueprint-generation-recipe-row"), product_row().parent)
  end)

  it("puts the words, the field, the most it can be and the information icon of the rate in one row", function()
    local row = find(frame, "blueprint-generation-rate-row")

    assert.are.same({"label", "textfield", "label", "sprite"}, {row.children[1].type, row.children[2].type, row.children[3].type, row.children[4].type})
    assert.are.same({"blueprint-generation-rate", "blueprint-generation-max-rate", "blueprint-generation-info-rate"},
      {row.children[2].name, row.children[3].name, row.children[4].name})
    assert.are.same({"info", {"blueprint-generation.tooltip-rate"}}, {row.children[4].sprite, row.children[4].tooltip})
  end)

  it("shows the most at the right of the rate field, and no line under the row, for a recipe that can be made", function()
    local status = find(frame, "blueprint-generation-status")

    assert.are.same({false, generator.max_rate_message("iron-plate", player.force)}, {status.visible, find(frame, "blueprint-generation-max-rate").caption})
  end)

  it("says none at the right of the rate field and why in the line under the row, for a recipe that cannot be made", function()
    player.force = builders.fake_force{locked = {"iron-plate"}}

    picks_recipe("iron-plate")

    local status = find(frame, "blueprint-generation-status")
    assert.are.same({true, {"blueprint-generation.max-rate-none"}, generator.max_rate_message("iron-plate", player.force)},
      {status.visible, find(frame, "blueprint-generation-max-rate").caption, status.caption})
  end)

  it("lets the line under the row wrap, so that a long message does not stretch the window", function()
    local style = find(frame, "blueprint-generation-status").style

    assert.are.same({false, true}, {style.single_line, style.maximal_width ~= nil})
  end)

  it("has no picker of a product for the recipe it starts with, which makes one thing", function()
    assert.are.same({false, nil}, {product_row().visible, product_picker()})
  end)

  it("offers the products of a recipe that makes several, with the one the crackings turn the others into picked", function()
    picks_recipe(ADVANCED)

    local picker = product_picker()
    assert.are.same(
      {true, "fluid", {{filter = "name", name = {"heavy-oil", "light-oil", "petroleum-gas"}}}, "petroleum-gas"},
      {product_row().visible, picker.elem_type, picker.elem_filters, picker.elem_value})
  end)

  it("shows the most of the product picked", function()
    picks_recipe(ADVANCED)

    picks(product_picker(), "light-oil")

    assert.are.same(generator.max_rate_message(ADVANCED, player.force, "light-oil"), max_rate_line())
  end)

  it("asks for a product once the picker is emptied, and generates nothing without one", function()
    picks_recipe(ADVANCED)

    picks(product_picker(), nil)
    clicks_generate()

    assert.are.same({{"blueprint-generation.max-rate-no-product"}, {{"blueprint-generation.error-no-product"}}}, {max_rate_line(), player.printed})
  end)

  it("generates the product picked", function()
    picks_recipe(ADVANCED)
    picks(product_picker(), "heavy-oil")

    clicks_generate()

    local message = player.printed[1]
    assert.are.same({"blueprint-generation.generated-with-leftover", {"fluid-name.heavy-oil"}}, {message[1], message[3]})
  end)

  it("prints nothing after a blueprint is made while the mod setting that asks for the log is off, and still puts the blueprint on the cursor", function()
    print_log = false -- read when the blueprint is made, and not when the window opened

    clicks_generate()

    assert.are.same({}, player.printed)
    assert.is_true(#player.cursor_stack.entities > 0)
  end)

  it("prints the refusals whatever the mod setting of the log says", function()
    print_log = false
    picks_recipe(ADVANCED)

    picks(product_picker(), nil)
    clicks_generate()

    assert.are.same({{"blueprint-generation.error-no-product"}}, player.printed)
  end)

  it("empties the row again when a recipe that makes one thing is picked", function()
    picks_recipe(ADVANCED)

    picks_recipe("iron-plate")

    assert.are.same({false, nil}, {product_row().visible, product_picker()})
  end)

  it("puts a blueprint on the cursor for a recipe with no picker of a product", function()
    clicks_generate()

    assert.is_true(#player.cursor_stack.entities > 0)
  end)

  describe("its options", function()
    local belts_dropdown = function()
      return find(frame, "blueprint-generation-option-belts")
    end

    -- The player picks a choice in the drop-down of the belts, as the game does it: the selected index changes, and the handler of the change is called.
    local function chooses_belts(index)
      belts_dropdown().selected_index = index
      gui.on_selection_changed({element = belts_dropdown(), player_index = 1})
    end

    -- The options the window gives the generator for the next blueprint.
    local function options_given_on_generate()
      local real, seen = generator.generate, {}
      generator.generate = function(recipe_name, rate, force, product, options)
        seen.options = options
        return real(recipe_name, rate, force, product, options)
      end
      clicks_generate()
      generator.generate = real
      return seen.options
    end

    -- The row of an option, which holds its words, its element and its (i).
    local function row_of(id)
      return find(frame, "blueprint-generation-row-" .. id)
    end

    it("puts the words, the element and the information icon of an option that is not a list in one row, side by side", function()
      for _, id in ipairs({"belts", "module-tiers", "product-chest", "product-tank"}) do
        local row, icon = row_of(id), row_of(id).children[#row_of(id).children]
        assert.are.equal("horizontal", row.direction, id)
        assert.are.same({"label", "sprite", "info"}, {row.children[1].type, icon.type, icon.sprite}, id)
        assert.are.same({"blueprint-generation.option-" .. id}, row.children[1].caption, id)
        assert.are.same({"blueprint-generation.tooltip-" .. id}, icon.tooltip, id)
        assert.are.equal("blueprint-generation-option-" .. id, row.children[2].name, id)
      end
    end)

    it("puts the words and the information icon of the list of the effects of a module in a row of their own, with the list under them", function()
      local row = row_of("modules")

      assert.are.equal("vertical", row.direction)
      assert.are.same({"flow", "flow"}, {row.children[1].type, row.children[2].type})
      assert.are.same({"label", "sprite"}, {row.children[1].children[1].type, row.children[1].children[2].type})
      assert.are.same({"blueprint-generation.tooltip-modules"}, row.children[1].children[2].tooltip)
      assert.are.equal("blueprint-generation-option-modules", row.children[2].name)
    end)

    it("has a drop-down for each option, with the default choice selected", function()
      assert.are.same({"drop-down", 2, 1}, {belts_dropdown().type, #belts_dropdown().items, belts_dropdown().selected_index})
    end)

    it("gives the generator no policy of its own while every option has its default", function()
      assert.is_nil(options_given_on_generate().policies)
    end)

    it("gives the generator the policy of the choice made", function()
      chooses_belts(2)

      assert.are.equal(require("scripts.generator.parts.policies").shipped.belt.slowest, options_given_on_generate().policies.belt)
    end)

    it("shows the most the choice made gives", function()
      chooses_belts(2)

      local options = {policies = {belt = require("scripts.generator.parts.policies").shipped.belt.slowest}}
      assert.are.same(generator.max_rate_message("iron-plate", player.force, nil, options), max_rate_line())
    end)

    it("keeps the choice for the next time the window is opened", function()
      chooses_belts(2)

      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes it
      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
      frame = player.gui.screen["blueprint-generation-frame"]

      assert.are.equal(2, belts_dropdown().selected_index)
    end)

    local function modules_flow()
      return find(frame, "blueprint-generation-option-modules")
    end

    local function module_button(thing, way)
      return find(frame, "blueprint-generation-rank-modules/" .. thing .. "/" .. way)
    end

    -- The player presses the button that moves a thing of the list of the modules, as the game does it: the handler of the click is called with the button.
    local function presses(thing, way)
      gui.on_click({element = module_button(thing, way), player_index = 1})
    end

    local function module_order()
      return modules_flow().tags.order
    end

    -- The cells of the table of the list, three for each effect: its words, its Up button and its Down button, so that each kind stands in a column of its own.
    local function cells()
      local rows = modules_flow().children[1]
      assert.are.equal("table", rows.type)
      assert.are.equal(3, rows.column_count)
      return rows.children
    end

    it("has a list of the effects of a module in the default order, the first with nothing above it and the last with nothing below it", function()
      assert.are.same({"productivity", "speed", "energy", "pollution"}, module_order())
      assert.are.equal(12, #cells())
      assert.is_false(module_button("productivity", "up").enabled)
      assert.is_true(module_button("productivity", "down").enabled)
      assert.is_true(module_button("pollution", "up").enabled)
      assert.is_false(module_button("pollution", "down").enabled)
    end)

    it("moves the effects of a module with small buttons that show a sign, each in the row of its effect", function()
      local up, down = module_button("speed", "up"), module_button("speed", "down")

      assert.are.same({{"blueprint-generation.option-move-up"}, {"blueprint-generation.option-move-down"}}, {up.caption, down.caption})
      assert.are.same({28, 24}, {up.style.width, up.style.height})
      assert.are.equal(up.parent, down.parent) -- the table that holds the rows of the list
    end)

    it("shows each effect with its place in the list", function()
      assert.are.same({"", "2. ", {"blueprint-generation.option-modules-speed"}}, cells()[4].caption)
    end)

    it("keeps the words, the Up buttons and the Down buttons in the same three columns whatever the order, so that they do not move when one is pressed", function()
      local function kinds()
        local found = {}
        for _, cell in ipairs(cells()) do
          found[#found + 1] = cell.type
        end
        return found
      end
      local before = kinds()

      presses("productivity", "down")

      assert.are.same(before, kinds())
      assert.are.same({"label", "button", "button", "label", "button", "button", "label", "button", "button", "label", "button", "button"}, kinds())
    end)

    it("moves an effect down one place, and shows the list again in the new order with the buttons of each place", function()
      presses("productivity", "down")

      assert.are.same({"speed", "productivity", "energy", "pollution"}, module_order())
      assert.are.equal(12, #cells())
      assert.is_false(module_button("speed", "up").enabled)
      assert.is_true(module_button("productivity", "up").enabled)
    end)

    it("moves an effect up one place", function()
      presses("energy", "up")

      assert.are.same({"productivity", "energy", "speed", "pollution"}, module_order())
    end)

    it("gives the generator the policy of the modules of the order the player has put the effects in", function()
      presses("productivity", "down")

      local policy = options_given_on_generate().policies.module
      assert.are.same({"speed", "productivity", "efficiency"}, policy.kind_order)
    end)

    it("shows the most the order gives under the rate field", function()
      presses("productivity", "down")

      local options = {policies = {module = require("scripts.generator.parts.policies").module_ranking({"speed", "productivity", "energy", "pollution"})}}
      assert.are.same(generator.max_rate_message("iron-plate", player.force, nil, options), max_rate_line())
    end)

    it("keeps the order for the next time the window is opened", function()
      presses("pollution", "up")

      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes it
      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
      frame = player.gui.screen["blueprint-generation-frame"]

      assert.are.same({"productivity", "speed", "pollution", "energy"}, module_order())
    end)

    it("leaves the buttons of other mods alone", function()
      local other = {name = "some-other-button", parent = frame}

      assert.has_no.errors(function() gui.on_click({element = other, player_index = 1}) end)
      assert.are.same({"productivity", "speed", "energy", "pollution"}, module_order())
    end)

    it("leaves the drop-downs of other mods alone", function()
      chooses_belts(2)
      local other = {name = "some-other-dropdown", parent = frame}

      assert.has_no.errors(function() gui.on_selection_changed({element = other, player_index = 1}) end)
    end)

    -- The section of the modules: its button, and the flow that holds the options of the modules.
    local function modules_button()
      return find(frame, "blueprint-generation-toggle-modules")
    end

    local function modules_section()
      return find(frame, "blueprint-generation-section-modules")
    end

    local function presses_modules_button()
      gui.on_click({element = modules_button(), player_index = 1})
    end

    -- The checkbox of a tier of module, which stands in the row of the option.
    local function tier_checkbox(tier)
      return find(frame, "blueprint-generation-check-module-tiers/" .. tier)
    end

    -- The player checks or unchecks a tier, as the game does it: the state of the checkbox changes, and the handler of the change is called.
    local function sets_tier(tier, state)
      local box = tier_checkbox(tier)
      box.state = state
      gui.on_checked_state_changed({element = box, player_index = 1})
    end

    local function tier_states()
      return {tier_checkbox("1").state, tier_checkbox("2").state, tier_checkbox("3").state}
    end

    local function reopens()
      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1}) -- closes it
      gui.on_shortcut({prototype_name = "blueprint-generation-open", player_index = 1})
      frame = player.gui.screen["blueprint-generation-frame"]
    end

    it("puts the options of the modules in a section of their own, closed to start with, with a button that says so", function()
      assert.are.same({"button", {"blueprint-generation.section-toggle-closed", {"blueprint-generation.section-modules"}}},
        {modules_button().type, modules_button().caption})
      assert.are.same({"flow", false}, {modules_section().type, modules_section().visible})
      assert.are.equal(modules_flow(), find(modules_section(), "blueprint-generation-option-modules"))
      assert.are.equal(find(frame, "blueprint-generation-option-module-tiers"), find(modules_section(), "blueprint-generation-option-module-tiers"))
    end)

    it("leaves the other options in the window itself, outside the section", function()
      assert.is_not_nil(belts_dropdown())
      assert.is_nil(find(modules_section(), "blueprint-generation-option-belts"))
    end)

    it("shows the options of the modules when its button is pressed, and hides them when it is pressed again, with the sign on the button to match", function()
      presses_modules_button()
      assert.are.same({true, {"blueprint-generation.section-toggle-open", {"blueprint-generation.section-modules"}}},
        {modules_section().visible, modules_button().caption})

      presses_modules_button()
      assert.are.same({false, {"blueprint-generation.section-toggle-closed", {"blueprint-generation.section-modules"}}},
        {modules_section().visible, modules_button().caption})
    end)

    it("keeps what is chosen in a closed section, and gives it to the generator, as it does when the section is open", function()
      presses_modules_button()
      sets_tier("2", false)
      presses_modules_button() -- closes it again

      local policies = options_given_on_generate().policies
      assert.are.same({3, 1, 1}, {policies.module_tier.tier_for(3), policies.module_tier.tier_for(2), policies.module_tier.tier_for(1)})
    end)

    it("is open again when the window is opened again after it was left open, with the choices as they were left", function()
      presses_modules_button()
      sets_tier("2", false)

      reopens()

      assert.are.same({true, {"blueprint-generation.section-toggle-open", {"blueprint-generation.section-modules"}}},
        {modules_section().visible, modules_button().caption})
      assert.are.same({true, false, true}, tier_states())
    end)

    it("is closed again when the window is opened again after it was left closed", function()
      presses_modules_button()
      presses_modules_button()

      reopens()

      assert.are.equal(false, modules_section().visible)
    end)

    it("stays closed, though it was left open, while the force has unlocked no module, as its button is out of sight", function()
      presses_modules_button()
      local locked = {}
      for _, kind in ipairs({"speed", "efficiency", "productivity"}) do
        for tier = 1, 3 do
          locked[#locked + 1] = builders.module_name(kind, tier)
        end
      end
      player.force = builders.fake_force{locked = locked}

      reopens()

      assert.are.same({false, false}, {modules_button().visible, modules_section().visible})
    end)

    it("leaves the buttons of other mods alone", function()
      local other = {name = "blueprint-generation-toggle-modules", parent = {name = "some-other-frame"}}

      assert.has_no.errors(function() gui.on_click({element = other, player_index = 1}) end)
      assert.are.equal(false, modules_section().visible)
    end)

    -- The names of the modules of the tiers (of each kind), for `fake_force{locked = ...}`.
    local function modules_of_tiers(tiers)
      local names = {}
      for _, kind in ipairs({"speed", "efficiency", "productivity"}) do
        for _, tier in ipairs(tiers) do
          names[#names + 1] = builders.module_name(kind, tier)
        end
      end
      return names
    end

    -- The window opened again for another force of the player.
    local function reopens_for(force)
      player.force = force
      reopens()
    end

    local function tier_boxes_shown()
      return {tier_checkbox("1").visible, tier_checkbox("2").visible, tier_checkbox("3").visible}
    end

    it("shows the section and the checkbox of every tier of module the force has unlocked", function()
      assert.are.same({true, true, true, true}, {modules_button().visible, table.unpack(tier_boxes_shown())})
    end)

    it("shows only the checkboxes of the tiers of module the force has unlocked", function()
      reopens_for(builders.fake_force{locked = modules_of_tiers({3})})

      assert.are.same({true, true, true, false}, {modules_button().visible, table.unpack(tier_boxes_shown())})
    end)

    it("leaves the section out of sight while the force has unlocked no module, and gives the generator no policy of the tiers", function()
      reopens_for(builders.fake_force{locked = modules_of_tiers({1, 2, 3})})

      assert.are.same({false, false, false, false}, {modules_button().visible, table.unpack(tier_boxes_shown())})
      assert.is_nil(options_given_on_generate().policies)
    end)

    it("does not count a tier the force has not unlocked as allowed: unchecking the tiers it has leaves none", function()
      reopens_for(builders.fake_force{locked = modules_of_tiers({3})})

      sets_tier("1", false)
      sets_tier("2", false)

      local policy = options_given_on_generate().policies.module_tier
      assert.are.same({0, 0, 0}, {policy.tier_for(3), policy.tier_for(2), policy.tier_for(1)})
    end)

    it("keeps a tier that is not shown as it was left, so that one unlocked later is checked as the others were", function()
      reopens_for(builders.fake_force{locked = modules_of_tiers({3})})
      sets_tier("2", false)

      reopens_for(builders.fake_force{})

      assert.are.same({true, false, true}, tier_states())
      assert.are.same({true, true, true}, tier_boxes_shown())
    end)

    it("takes what the force has made as unlocked, with the mod setting that asks for it", function()
      unlock_by_making = true
      _G.game.surfaces = {nauvis = {}}
      local made = {"transport-belt", "inserter", "small-electric-pole", builders.module_name("speed", 1)}

      reopens_for(builders.fake_force{made = {items = made}})

      assert.are.same({true, true, false, false}, {modules_button().visible, table.unpack(tier_boxes_shown())})
    end)

    it("has a checkbox for each tier of module, all of them checked, in a row of their own", function()
      local row = find(frame, "blueprint-generation-option-module-tiers")

      assert.are.same({"flow", "horizontal", 3}, {row.type, row.direction, #row.children})
      assert.are.same({true, true, true}, tier_states())
      assert.are.same({"checkbox", {"blueprint-generation.option-module-tiers-2"}}, {tier_checkbox("2").type, tier_checkbox("2").caption})
    end)

    it("gives the generator no policy of the tiers while all three are checked", function()
      assert.is_nil(options_given_on_generate().policies)
    end)

    it("gives the generator the policy of the tiers that are checked: the 2s become 1s when the second is not", function()
      sets_tier("2", false)

      local policies = options_given_on_generate().policies
      assert.are.same({3, 1, 1}, {policies.module_tier.tier_for(3), policies.module_tier.tier_for(2), policies.module_tier.tier_for(1)})
      assert.is_nil(policies.module)
    end)

    it("gives the generator a policy of no tier at all when none is checked", function()
      sets_tier("1", false)
      sets_tier("2", false)
      sets_tier("3", false)

      assert.are.equal(0, options_given_on_generate().policies.module_tier.tier_for(3))
    end)

    it("shows the most the tiers checked give under the rate field", function()
      sets_tier("2", false)

      local options = {policies = {module_tier = require("scripts.generator.parts.policies").module_tiers({1, 3})}}
      assert.are.same(generator.max_rate_message("iron-plate", player.force, nil, options), max_rate_line())
    end)

    it("keeps what is checked for the next time the window is opened, even when none is", function()
      sets_tier("3", false)
      reopens()
      assert.are.same({true, true, false}, tier_states())

      sets_tier("1", false)
      sets_tier("2", false)
      reopens()
      assert.are.same({false, false, false}, tier_states())
    end)

    it("keeps the order of the effects of a module and the tiers checked together, each for its own option", function()
      presses("productivity", "down")
      sets_tier("1", false)
      reopens()

      assert.are.same({"speed", "productivity", "energy", "pollution"}, module_order())
      assert.are.same({false, true, true}, tier_states())
      local policies = options_given_on_generate().policies
      assert.is_not_nil(policies.module)
      assert.is_not_nil(policies.module_tier)
    end)

    it("leaves the checkboxes of other mods alone", function()
      local other = {name = "some-other-checkbox", parent = frame}

      assert.has_no.errors(function() gui.on_checked_state_changed({element = other, player_index = 1}) end)
      assert.are.same({true, true, true}, tier_states())
    end)

    -- The button that picks the chest of the product.
    local function chest_button()
      return find(frame, "blueprint-generation-option-product-chest")
    end

    -- An item of the game that places an entity of `width` x `width` tiles, as the fake game takes it.
    local function placing(name, width)
      _G.prototypes.item[name] = {name = name, fuel_categories = {}, place_result = {name = name, tile_width = width, tile_height = width}}
    end

    -- The option of the list with the id.
    local function option_of(id)
      for _, option in ipairs(options.list) do
        if option.id == id then
          return option
        end
      end
      error("no option " .. id)
    end

    it("has a button that picks a chest, empty to start with, which offers the storage items", function()
      local button = chest_button()

      assert.are.same({"choose-elem-button", "item", nil}, {button.type, button.elem_type, button.elem_value})
      assert.are.same(option_of("product-chest").elem_filters, button.elem_filters)
    end)

    -- The button that picks the tank of the fluid product.
    local function tank_button()
      return find(frame, "blueprint-generation-option-product-tank")
    end

    it("has a button that picks a tank, empty to start with, which offers the storage tanks", function()
      local button = tank_button()

      assert.are.same({"choose-elem-button", "item", nil}, {button.type, button.elem_type, button.elem_value})
      assert.are.same(option_of("product-tank").elem_filters, button.elem_filters)
    end)

    it("gives the generator the policy of the tank once one is picked, and the chest none", function()
      placing("storage-tank", 3)

      picks(tank_button(), "storage-tank")

      local policies = options_given_on_generate().policies
      assert.are.equal("storage-tank", policies.product_tank.item)
      assert.is_nil(policies.product_chest)
    end)

    it("keeps the tank picked for the next time the window is opened, apart from the chest, and forgets it when the button is emptied", function()
      placing("storage-tank", 3)
      placing("iron-chest", 1)
      picks(tank_button(), "storage-tank")
      picks(chest_button(), "iron-chest")
      reopens()
      assert.are.same({"storage-tank", "iron-chest"}, {tank_button().elem_value, chest_button().elem_value})

      picks(tank_button(), nil)
      reopens()
      assert.are.same({nil, "iron-chest"}, {tank_button().elem_value, chest_button().elem_value})
    end)

    it("gives the generator no policy for the chest while the button is empty", function()
      assert.is_nil(options_given_on_generate().policies)
    end)

    it("gives the generator the policy of the chest once one is picked", function()
      placing("iron-chest", 1)

      picks(chest_button(), "iron-chest")

      assert.are.equal("iron-chest", options_given_on_generate().policies.product_chest.item)
    end)

    it("keeps the chest picked for the next time the window is opened, and forgets it when the button is emptied", function()
      placing("iron-chest", 1)
      picks(chest_button(), "iron-chest")
      reopens()
      assert.are.equal("iron-chest", chest_button().elem_value)

      picks(chest_button(), nil)
      reopens()
      assert.is_nil(chest_button().elem_value)
    end)

    it("shows the refusal under the rate field when the item picked places more than one tile", function()
      placing("warehouse", 3)

      picks(chest_button(), "warehouse")

      assert.are.same(require("scripts.messages.outputs").product_chest_size("warehouse"), max_rate_line())
    end)

    it("gives the generator no policy of what is unlocked while the mod setting of the player is off, which is its default", function()
      assert.is_nil(options_given_on_generate().policies)
    end)

    it("gives the generator the policy of what is made while the mod setting is on, read when the blueprint is asked for and not when the window opened", function()
      unlock_by_making = true -- the window opened with it off
      _G.game.surfaces = {nauvis = {}} -- what the statistics of the force are counted over

      local policies = options_given_on_generate().policies

      assert.is_true(policies.unlock.made)
    end)

    it("shows the most the blueprint makes with the setting on, for the force that has made nothing", function()
      unlock_by_making = true
      _G.game.surfaces = {nauvis = {}}
      picks_recipe("iron-plate")

      local policies = require("scripts.generator.parts.policies")
      local expected = generator.max_rate_message("iron-plate", player.force, nil, {policies = {unlock = policies.unlock_when_made(true)}})

      assert.are.same(expected, max_rate_line())
    end)

    -- Whether the row of an option, with its words and its element, is shown, for each of the ids.
    local function shown(...)
      local states = {}
      for _, id in ipairs({...}) do
        states[#states + 1] = find(frame, "blueprint-generation-row-" .. id).visible
      end
      return states
    end

    it("shows the chest and not the tank for a recipe that makes an item, as the one it starts with does", function()
      assert.are.same({true, false}, shown("product-chest", "product-tank"))
    end)

    it("shows the tank and not the chest once a recipe that makes a fluid is picked", function()
      picks_recipe(ADVANCED)

      assert.are.same({false, true}, shown("product-chest", "product-tank"))
    end)

    it("shows the chest again when a recipe that makes an item is picked after it", function()
      picks_recipe(ADVANCED)
      picks_recipe("iron-plate")

      assert.are.same({true, false}, shown("product-chest", "product-tank"))
    end)

    it("shows neither while no recipe is picked, and always the options that are for every product", function()
      picks_recipe(nil)

      assert.are.same({false, false, true, true, true}, shown("product-chest", "product-tank", "belts", "modules", "module-tiers"))
    end)

    it("keeps what a hidden button holds, and a hidden chest asks nothing of a blueprint of a fluid", function()
      placing("warehouse", 3)
      picks(chest_button(), "warehouse") -- a chest of three tiles, which a blueprint with a belt of product refuses
      picks_recipe(ADVANCED)

      assert.are.equal("warehouse", chest_button().elem_value)
      assert.are.same(generator.max_rate_message(ADVANCED, player.force, "petroleum-gas"), max_rate_line())
    end)

    it("leaves the buttons of other mods alone", function()
      local other = {name = "some-other-button", parent = frame}

      assert.has_no.errors(function() gui.on_elem_changed({element = other, player_index = 1}) end)
      assert.is_nil(chest_button().elem_value)
    end)
  end)
end)
