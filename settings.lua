-- settings.lua
-- The mod settings of the player (Settings > Mod settings > Per player), read each time the window asks the generator for something (see scripts/gui.lua and
-- `options.setting_policies` in scripts/options.lua). A setting is the choice of one player and is kept by the game; the choices of the window are kept by the mod
-- (`storage.option_choices`). The words of each are in the locale file, under [mod-setting-name] and [mod-setting-description].

data:extend({
  -- Whether a part counts as unlocked only once the player's force has made one (crafted or built it), and not once it has researched it.
  {
    type = "bool-setting",
    name = "blueprint-generation-unlock-by-making",
    setting_type = "runtime-per-user",
    default_value = false,
    order = "a",
  },
})
