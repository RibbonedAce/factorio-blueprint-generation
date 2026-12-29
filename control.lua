-- control.lua
-- Runs every time a save is created or loaded. At the top level of this file we
-- may ONLY register things (event handlers); the game world is not available
-- yet. All real work happens inside the handler functions, which the game calls
-- later. They live in scripts/gui.lua (the window), which uses scripts/generator.lua
-- (the blueprint) and scripts/messages.lua (the words).

-- `require` loads another file of this mod (scripts/gui.lua, written with a
-- dot instead of a slash) and gives back whatever that file `return`s. It may
-- only be called here at the top of the file, never inside a handler.
local gui = require("scripts.gui")
local shortcut = require("scripts.gui.shortcut")

-- The shortcut-bar button was clicked.
script.on_event(defines.events.on_lua_shortcut, gui.on_shortcut)

-- Whether the shortcut is available to a player depends on what their force can build (scripts/gui/shortcut.lua): asked again every second, which the statistics
-- of what a force has made need since they raise no event, and when a player is created or comes in or changes their mod setting.
script.on_nth_tick(60, shortcut.on_second)
script.on_event(defines.events.on_player_created, shortcut.on_player)
script.on_event(defines.events.on_player_joined_game, shortcut.on_player)
script.on_event(defines.events.on_runtime_mod_setting_changed, shortcut.on_setting_changed)

-- Any GUI button anywhere was clicked.
script.on_event(defines.events.on_gui_click, gui.on_click)

-- The player picked another item, or cleared it.
script.on_event(defines.events.on_gui_elem_changed, gui.on_elem_changed)

-- The player chose another choice in a drop-down (the options of the window).
script.on_event(defines.events.on_gui_selection_state_changed, gui.on_selection_changed)

-- The player checked or unchecked a checkbox (the options of the window).
script.on_event(defines.events.on_gui_checked_state_changed, gui.on_checked_state_changed)

-- The player typed in the rate field, and pressed Enter in it. The preview of a window that makes it again after each change waits for the second (or a click away).
script.on_event(defines.events.on_gui_text_changed, gui.on_text_changed)
script.on_event(defines.events.on_gui_confirmed, gui.on_confirmed)

-- The player pressed Esc or E while our window was open.
script.on_event(defines.events.on_gui_closed, gui.on_closed)

-- The mod's version, or the game's or another mod's, changed since the save was made: a window an older version left open is taken down.
script.on_configuration_changed(gui.on_configuration_changed)

-- A save was loaded: the window it was saved with is taken down (in single player), so that none of an older build is left to be pressed. `on_load` may not touch the
-- game, so it only has the first tick after it do that, once.
script.on_load(function()
  script.on_nth_tick(1, function()
    script.on_nth_tick(1, nil)
    gui.on_loaded()
  end)
end)

-- The tests that run in the game itself (see factorio-test.json and "Tests in the game" in DEVELOPMENT.md): they load only when the Factorio Test mod is
-- active and this mod is the one selected for testing, never in a normal game. The list holds the module names of the test files (a file in tests/ is
-- named "tests.the_file"). `tests.cover_sweep_test` and `tests.recipe_sweep_test` are not in the list: they make the cases of tests/cases.lua and tests/recipe_cases.lua again (see .agents/verification.md).
-- The tests of a fixture (tests/fixtures/, a mod that changes the game's prototypes) are listed only when that fixture is active: the base game's run
-- would find a file with no tests, and the cases of the golden file are those of the base game. Each fixture has the tests that say what it shows, and
-- the sweep of every recipe (tests/fixture_sweep_test.lua) is listed when any of them is.
if script.active_mods["factorio-test"] then
  local test_files = {"tests.smoke_test", "tests.oracle_test", "tests.generation_test", "tests.flow_test", "tests.picker_test", "tests.parts_test", "tests.recipe_graph_test", "tests.recipe_roles_test", "tests.recipe_makers_test", "tests.recipe_choices_test", "tests.policies_test", "tests.belt_tiers_test", "tests.product_chest_test", "tests.product_tank_test", "tests.made_unlock_test", "tests.basics_test", "tests.module_tiers_shown_test", "tests.preview_test"}
  local fixture_tests = {
    ["bpgen-fixture-big-furnace"] = "tests.big_furnace_test", ["bpgen-fixture-big-assembler"] = "tests.big_assembler_test",
    ["bpgen-fixture-no-long-inserter"] = false, ["bpgen-fixture-no-oil"] = false, ["bpgen-fixture-no-uranium"] = false,
    ["bpgen-fixture-no-barrels"] = false, ["bpgen-fixture-short-underground"] = false,
  }
  local fixture_active = false
  for fixture, test_file in pairs(fixture_tests) do
    if script.active_mods[fixture] then
      fixture_active = true
      if test_file then
        test_files[#test_files + 1] = test_file
      end
    end
  end
  if fixture_active then
    test_files[#test_files + 1] = "tests.fixture_sweep_test"
  end
  ---@diagnostic disable-next-line: unresolved-require  -- the `factorio-test` mod is a dependency of a test run alone, so the editor has no module of that name
  require("__factorio-test__/init")(test_files)
end
