-- spec/messages_spec.lua
-- The words of the mod. Most of what matters here is that the keys the messages use are
-- the keys of the locale file and that each message gives the text as many values as it
-- has places for them (a typo shows up in the game as "Unknown key", and a missing value
-- as an empty gap); the rest checks the few things this file works out itself.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local messages = require("scripts.messages")
local messages_options = require("scripts.messages.options")
local messages_outputs = require("scripts.messages.outputs")
local options = require("scripts.core.options")

local PREFIX = "blueprint-generation."
local LOCALE_FILE = "locale/en/blueprint-generation.cfg"

-- The text of the locale file by key, within one section ("blueprint-generation" is the words of the mod's messages; the sections "mod-setting-name" and
-- "mod-setting-description" are the words of its settings), read as the game reads it.
---@param section? string  default "blueprint-generation"
---@return table<string, string>
local function locale_texts(section)
  local texts, current = {}, nil
  for line in io.lines(LOCALE_FILE) do
    current = line:match("^%[([%w%-]+)%]$") or current
    local key, text = line:match("^([%w%-]+)=(.*)$")
    if key and current == (section or "blueprint-generation") then
      texts[key] = text
    end
  end
  return texts
end

-- Every message of the mod, once for each key it can use.
---@return table<string, LocalisedString>
local function every_message()
  local all = {
    window_title = messages.window_title(),
    recipe_label = messages.recipe_label(),
    rate_label = messages.rate_label(),
    preview_refresh = messages.preview_refresh(),
    preview_hint = messages.preview_hint(),
    preview_auto = messages.preview_auto(),
    preview_auto_tip = messages.preview_auto_tip(),
    tooltip_rate = messages_options.tooltip("rate"),
    max_rate_none = messages.max_rate_none(),
    max_rate_no_product = messages.max_rate_no_product(),
    no_product = messages.no_product(),
    close = messages.close(),
    generate = messages.generate(),
    max_rate_no_pick = messages.max_rate_no_pick(),
    max_rate = messages.max_rate(450),
    no_pick = messages.no_pick(),
    bad_rate = messages.bad_rate(),
    no_cursor = messages.no_cursor(),
    cursor_full = messages.cursor_full(),
    unsupported_recipe = messages.unsupported_recipe(),
    missing_prototype = messages.missing_prototype(),
    unsupported_machine = messages.unsupported_machine(),
    unsupported_energy = messages.unsupported_energy(),
    chain_fuel = messages.chain_fuel("iron-plate"),
    fuel_needs_inputs = messages.fuel_needs_inputs("steel-plate"),
    belts_need_weave = messages.belts_need_weave("inserter"),
    fluid_single_input = messages.fluid_single_input("concrete"),
    made_fluid = messages.made_fluid("petroleum-gas-barrel", "petroleum-gas"),
    fluid_unsupported = messages.fluid_unsupported("concrete"),
    cracking_shapes = messages.cracking_shapes("petroleum-gas"),
    liquefaction_belts = messages.liquefaction_belts("petroleum-gas"),
    made_fluid_chest = messages.made_fluid_chest("lubricant-barrel", "lubricant"),
    fluid_needs_weave = messages.fluid_needs_weave("concrete"),
    fluid_output_unsupported = messages.fluid_output_unsupported("water"),
    fluid_output_chest = messages.fluid_output_chest("water"),
    fluid_row_recipe = messages.fluid_row_recipe("petroleum-gas"),
    fluid_row_pipes = messages.fluid_row_pipes("petroleum-gas"),
    fluid_row_poles = messages.fluid_row_poles("petroleum-gas"),
    centrifuge_inserters = messages.centrifuge_inserters("uranium-235"),
    centrifuge_chest = messages.centrifuge_chest("uranium-235"),
    centrifuge_poles = messages.centrifuge_poles("uranium-235"),
    pair_inserters = messages.pair_inserters(),
    fuel_mismatch = messages.fuel_mismatch({"entity-name.stone-furnace"}),
    locked = messages.locked("iron-plate"),
    rate_too_high = messages.rate_too_high(450),
    rate_over_pump = messages.rate_over_pump(450),
    no_recipe = messages.chain_problem("no-recipe", "iron-plate"),
    ambiguous = messages.chain_problem("ambiguous", "iron-plate"),
    too_complex = messages.chain_problem("several-crafted", "iron-plate"),
    ready = messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}, {name = "coal", amount = 1}}),
    ready_with_belts = messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}, {name = "coal", amount = 1}}, {"coal", "iron-ore"}),
    ready_with_leftover = messages.ready_with_leftover(10, "heavy-oil", {{name = "water", amount = 10}}, {name = "solid-fuel", amount = 1}),
    ready_with_excess = messages.ready_with_excess(0.7, "uranium-235", {{name = "uranium-ore", amount = 100}}, {name = "uranium-238", amount = 99}),
    ready_enriched = messages.ready_enriched(28.63, "uranium-235", {{name = "uranium-ore", amount = 900}}, 14, 40, 160),
    ready_with_excess_of_parts = messages.with_excess(messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}}), {{name = "uranium-238", amount = 14}}),
    ready_with_pairs_of_parts = messages.with_seed(messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}}), {{pairs = 2, item = "uranium-235", seed = 40, stock = 160}}),
    ready_with_kept = messages.with_kept(messages.ready(10, "water", {{name = "iron-ore", amount = 10}}), {name = "barrel", amount = 0.2}),
    on_two_belts = messages.on_two_belts(messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}})),
    ready_with_oil_seed = messages.with_oil_seed(messages.ready(10, "petroleum-gas", {{name = "coal", amount = 10}}), "heavy-oil", 75),
    product_chest_size = messages_outputs.product_chest_size("iron-chest"),
    product_chest_locked = messages_outputs.product_chest_locked("steel-chest"),
    product_tank_shape = messages_outputs.product_tank_shape("storage-tank"),
    product_tank_locked = messages_outputs.product_tank_locked("storage-tank"),
    ready_with_chest_shortfall = messages_outputs.with_chest_shortfall(messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}}), 1120, 3000),
    basics_missing = messages.basics_missing({"transport-belt", "inserter"}),
    machine_locked = messages.machine_locked("assembling-machine-1"),
  }
  all.option_move_up, all.option_move_down = messages_options.option_move_up(), messages_options.option_move_down()
  for _, id in ipairs(messages.PREVIEW_CONTROLS) do -- the buttons of the camera of the preview, and the tooltip of each
    all["preview_" .. id] = messages.preview_control(id)
    all["preview_" .. id .. "_tip"] = messages.preview_control_tip(id)
  end
  for _, option in ipairs(options.list) do -- the words of each option and of each of its choices or things (scripts/core/options.lua)
    if option.section then
      all["section_" .. option.section .. "_closed"] = messages_options.section_toggle(option.section, false)
      all["section_" .. option.section .. "_open"] = messages_options.section_toggle(option.section, true)
    end
    all["option_" .. option.id] = messages_options.option_label(option.id)
    all["tooltip_" .. option.id] = messages_options.tooltip(option.id)
    for _, choice in ipairs(option.choices or {}) do
      all["option_" .. option.id .. "_" .. choice.id] = messages_options.option_choice(option.id, choice.id)
    end
    for place, thing in ipairs(option.ranking or {}) do
      all["option_" .. option.id .. "_" .. thing] = messages_options.option_place(option.id, thing, place)
    end
    for _, thing in ipairs(option.checks or {}) do
      all["option_" .. option.id .. "_" .. thing] = messages_options.option_choice(option.id, thing)
    end
  end
  return all
end

-- Every message of the mod inside a LocalisedString: {key, values...}, with the messages
-- of other keys nested among the values.
---@param localised any
---@param found table[]  receives each {key, value count}
local function collect_keys(localised, found)
  if type(localised) ~= "table" then
    return
  end
  local key = localised[1]
  if type(key) == "string" and key:sub(1, #PREFIX) == PREFIX then
    found[#found + 1] = {key = key:sub(#PREFIX + 1), values = #localised - 1}
  end
  for index = 2, #localised do
    collect_keys(localised[index], found)
  end
end

describe("messages", function()
  before_each(function()
    _G.prototypes = builders.fake_prototypes{items = {"iron-plate", "iron-ore", "coal"}}
  end)

  describe("the locale file", function()
    it("has every key the messages use, with a place in the text for each value they give", function()
      local texts = locale_texts()
      local found = {}
      for _, message in pairs(every_message()) do
        collect_keys(message, found)
      end

      local problems = {}
      for _, use in ipairs(found) do
        local text = texts[use.key]
        local places = 0
        for place in (text or ""):gmatch("__(%d+)__") do
          places = math.max(places, tonumber(place))
        end
        if not text then
          problems[#problems + 1] = "no text for the key " .. use.key
        elseif places ~= use.values then
          problems[#problems + 1] = string.format("%s is given %d values and has %d places in its text", use.key, use.values, places)
        end
      end

      assert.are.same({}, problems)
    end)

    it("has no key that the messages do not use, besides the name of the shortcut", function()
      local found = {}
      for _, message in pairs(every_message()) do
        collect_keys(message, found)
      end
      collect_keys(messages.plan_problem("rate-too-high", 450), found)
      collect_keys(messages.plan_problem("anything else"), found)
      local used = {["shortcut-name"] = true, ["shortcut-description"] = true} -- data.lua uses these
      for _, use in ipairs(found) do
        used[use.key] = true
      end

      local unused = {}
      for key in pairs(locale_texts()) do
        if not used[key] then
          unused[#unused + 1] = key
        end
      end
      table.sort(unused)

      assert.are.same({}, unused)
    end)

    -- The text the window shows in its rows and on its buttons is a few words (the longer explanation is in the tooltip of each row's information icon): at most three. The
    -- messages that say why a blueprint cannot be made, the tooltips and the name of the mod's shortcut are not among them. A place for a value is one word.
    local WINDOW_TEXT_KEYS = {
      "window-title", "recipe-label", "rate-label", "generate", "preview-refresh", "preview-hint", "preview-auto", "close", "max-rate", "max-rate-none", "max-rate-no-pick", "max-rate-no-product",
      "section-toggle-closed", "section-toggle-open", "option-move-up", "option-move-down",
      "preview-zoom-in", "preview-zoom-out", "preview-fit", "preview-left", "preview-up", "preview-down", "preview-right",
    }

    it("keeps the words of the window to three or fewer: its rows, its buttons, and each choice and thing of its options", function()
      local texts, keys = locale_texts(), {}
      for _, key in ipairs(WINDOW_TEXT_KEYS) do
        keys[#keys + 1] = key
      end
      for key in pairs(texts) do
        if key:match("^option%-") or key:match("^section%-%a+$") then
          keys[#keys + 1] = key
        end
      end

      local too_long = {}
      for _, key in ipairs(keys) do
        local _, words = (texts[key] or ""):gsub("%S+", "")
        if words > 3 then
          too_long[#too_long + 1] = string.format("%s has %d words", key, words)
        end
      end
      table.sort(too_long)

      assert.are.same({}, too_long)
    end)

    it("has a tooltip for the rate and for each option, which say more than the row does", function()
      local texts, ids, missing = locale_texts(), {"rate"}, {}
      for _, option in ipairs(options.list) do
        ids[#ids + 1] = option.id
      end
      for _, id in ipairs(ids) do
        if not texts["tooltip-" .. id] then
          missing[#missing + 1] = id
        end
      end

      assert.are.same({}, missing)
    end)
  end)

  describe("number", function()
    it("keeps up to two decimals and drops the zeros that follow", function()
      assert.are.equal("56.25", messages.number(56.25))
      assert.are.equal("60", messages.number(60))
      assert.are.equal("4.05", messages.number(4.05))
      assert.are.equal("4.5", messages.number(4.5))
      assert.are.equal("14.52", messages.number(14.5152))
    end)

    it("does not shorten a whole number that ends in zeros", function()
      assert.are.equal("100", messages.number(100))
      assert.are.equal("1000", messages.number(1000))
    end)

    it("keeps four decimals under 0.01, which two would show as 0: the rates of a recipe that takes 100 uranium-235", function()
      assert.are.equal("0.0063", messages.number(0.0063))
      assert.are.equal("0.005", messages.number(0.005))
      assert.are.equal("0.01", messages.number(0.01))
      assert.are.equal("0", messages.number(0))
    end)
  end)

  describe("item", function()
    it("gives the item's localised name", function()
      assert.are.same({"item-name.iron-plate"}, messages.item("iron-plate"))
    end)

    it("gives the plain name of an item the game does not have", function()
      assert.are.equal("mystery-item", messages.item("mystery-item"))
    end)

    it("gives the localised name of a fluid, which is no item", function()
      _G.prototypes = builders.fake_prototypes{
        recipes = {concrete = builders.a_recipe{energy = 10, ingredients = {builders.fluid_of(100, "water")}, products = {builders.amount_of(10, "concrete")}}},
      }

      assert.are.same({"fluid-name.water"}, messages.item("water"))
    end)
  end)

  describe("why the recipe tree could not be made", function()
    it("names the item when nothing makes it", function()
      assert.are.same({PREFIX .. "error-no-recipe", {"item-name.iron-plate"}}, messages.chain_problem("no-recipe", "iron-plate"))
    end)

    it("names the item when several recipes make it", function()
      assert.are.same({PREFIX .. "error-ambiguous-recipe", {"item-name.iron-plate"}}, messages.chain_problem("ambiguous", "iron-plate"))
    end)

    for _, reason in ipairs({"several-crafted", "extra-ingredient", "fork-in-chain"}) do
      it("names the item when a step is too complex because of " .. reason, function()
        assert.are.same({PREFIX .. "error-chain-too-complex", {"item-name.iron-plate"}}, messages.chain_problem(reason, "iron-plate"))
      end)
    end

    for _, reason in ipairs({"unsupported", "cycle"}) do
      it("says the recipe is not what the generator expects when the reason is " .. reason, function()
        assert.are.same({PREFIX .. "error-unsupported-recipe"}, messages.chain_problem(reason, "iron-plate"))
      end)
    end
  end)

  describe("why the planner said no", function()
    it("names the most that can be made when the rate is too high", function()
      assert.are.same({PREFIX .. "error-rate-too-high", "112.5"}, messages.plan_problem("rate-too-high", 112.5))
    end)

    it("says the recipe is not what the generator expects for any other reason", function()
      assert.are.same({PREFIX .. "error-unsupported-recipe"}, messages.plan_problem("unsupported-recipe"))
    end)

    it("says no inserter moves what the machines of a pair hand each other when the pairs have none that does", function()
      assert.are.same({PREFIX .. "error-pair-inserters"}, messages.plan_problem("pair-inserters"))
    end)
  end)

  describe("a blueprint that is ready", function()
    it("names the product and its rate, and each raw item with its rate, a comma between them", function()
      local message = messages.ready(56.25, "iron-plate", {{name = "iron-ore", amount = 56.25}, {name = "coal", amount = 4.05}})

      assert.are.same({
        PREFIX .. "generated",
        "56.25",
        {"item-name.iron-plate"},
        {"",
          {PREFIX .. "raw-amount", "56.25", {"item-name.iron-ore"}},
          ", ",
          {PREFIX .. "raw-amount", "4.05", {"item-name.coal"}},
        },
      }, message)
    end)

    it("puts no comma before a single raw item", function()
      local message = messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}})

      assert.are.same({"", {PREFIX .. "raw-amount", "10", {"item-name.iron-ore"}}}, message[4])
    end)

    it("lists no raw item when there is none", function()
      local message = messages.ready(10, "iron-plate", {})

      assert.are.same({""}, message[4])
    end)

    it("names the items of the belts that come in, from the top down, after the raw items", function()
      local message = messages.ready(56.25, "iron-plate", {{name = "iron-ore", amount = 56.25}}, {"coal", "iron-ore", "iron-ore"})

      assert.are.same({
        PREFIX .. "generated-with-belts",
        "56.25",
        {"item-name.iron-plate"},
        {"", {PREFIX .. "raw-amount", "56.25", {"item-name.iron-ore"}}},
        {"", {"item-name.coal"}, ", ", {"item-name.iron-ore"}, ", ", {"item-name.iron-ore"}},
      }, message)
    end)

    it("words the message the original way when it is given no belts", function()
      local message = messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}})

      assert.are.equal(PREFIX .. "generated", message[1])
    end)

    it("says nothing of belts when none come in", function()
      local message = messages.ready(10, "rocket-fuel", {{name = "crude-oil", amount = 10}}, {})

      assert.are.equal(PREFIX .. "generated", message[1])
    end)

    it("adds no line when no part makes anything besides its item", function()
      local ready = messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}})

      assert.are.equal(ready, messages.with_excess(ready, {}))
    end)

    it("adds a line with what a part makes besides its item, which goes into chests when nothing takes it", function()
      local ready = messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}})

      local message = messages.with_excess(ready, {{name = "coal", amount = 14.25}})

      assert.are.same({"", ready, "\n", {PREFIX .. "excess-into-chests", {"", {PREFIX .. "raw-amount", "14.25", {"item-name.coal"}}}}}, message)
    end)

    it("names what pairs of machines make, the raw item, how many pairs there are and what to put into each by hand: the least, and what starts it", function()
      local message = messages.ready_enriched(28.63, "iron-plate", {{name = "iron-ore", amount = 900}}, 14, 40, 160)

      assert.are.same({
        PREFIX .. "generated-enriched", "28.63", {"item-name.iron-plate"}, {"", {PREFIX .. "raw-amount", "900", {"item-name.iron-ore"}}}, "14", "40", "160",
      }, message)
    end)

    it("adds no line when no part has pairs of machines to start by hand", function()
      local ready = messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}})

      assert.are.equal(ready, messages.with_seed(ready, {}))
    end)

    it("adds a line for the pairs of a part: how many, what goes into them, the least for one machine of each and what starts a pair at full speed", function()
      local ready = messages.ready(10, "iron-plate", {{name = "iron-ore", amount = 10}})

      local message = messages.with_seed(ready, {{pairs = 2, item = "coal", seed = 40, stock = 160}})

      assert.are.same({"", ready, "\n", {PREFIX .. "pairs-to-seed", "2", {"item-name.coal"}, "40", "160"}}, message)
    end)
  end)

  describe("the description of a blueprint", function()
    it("gives the rate and the machines of every step, in order", function()
      local description = messages.description("iron-gear-wheel", 100.8, {
        {machines = 11, machine = "stone-furnace"},
        {machines = 2, machine = "assembling-machine-1"},
      })

      assert.are.equal("iron-gear-wheel: 100.8 per minute from 11 x stone-furnace, 2 x assembling-machine-1", description)
    end)

    it("rounds the rate to two decimals", function()
      local description = messages.description("iron-plate", 56.256, {{machines = 3, machine = "stone-furnace"}})

      assert.are.equal("iron-plate: 56.26 per minute from 3 x stone-furnace", description)
    end)
  end)

  describe("the line under the rate field", function()
    it("gives the most one blueprint can make", function()
      assert.are.same({PREFIX .. "max-rate", "450"}, messages.max_rate(450))
    end)

    it("cuts the most to two decimals, so that the rate it says is not refused", function()
      assert.are.same({{PREFIX .. "max-rate", "1.66"}, {PREFIX .. "error-rate-too-high", "1.66"}}, {messages.max_rate(5 / 3), messages.rate_too_high(5 / 3)})
    end)

    it("says a most that came out a hair under a number of two decimals as that number", function()
      assert.are.same({PREFIX .. "max-rate", "7.2"}, messages.max_rate(21.599999999999998 / 3))
    end)
  end)
end)
