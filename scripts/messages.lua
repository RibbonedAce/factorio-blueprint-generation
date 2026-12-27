-- scripts/messages.lua
-- Everything the player reads that this mod words itself: the refusals, the line under
-- the rate field, the message after a blueprint is made, the captions of the window and
-- the text in the blueprint's description. The modules that decide things (generator.lua,
-- gui.lua) pass in the facts, and this file says how they are told.
--
-- Most functions return a LocalisedString: a list whose first entry is
-- "blueprint-generation.<key>", a key of locale/en/blueprint-generation.cfg, followed by
-- the values for __1__, __2__ ... in that text. The wording itself lives in the locale
-- file; this file picks the key and the values. Items and machines are named by the
-- game's own localised names, so call these only from event handlers: `prototypes` does
-- not exist while control.lua is first loading.

local constants = require("scripts.constants")

local messages = {}

-- A LocalisedString for a key of the [blueprint-generation] section of the locale file.
---@param key string
---@param ... LocalisedString|number|string  values for __1__, __2__ ... in the text
---@return LocalisedString
local function text(key, ...)
  return {"blueprint-generation." .. key, ...} --[[@as LocalisedString]]
end

-- Turn a number into short text for messages: 56.25 -> "56.25", 60 -> "60", 0.0063 -> "0.0063".
-- (`string.format` rounds to 2 decimals, or to 4 for a number under 0.01, which two decimals would show as 0: the atomic bomb takes 100
-- uranium-235, so its rates are that small; the gsub then trims trailing zeros. The extra parentheses keep only gsub's first result, the text.)
---@param value number
---@return string
function messages.number(value)
  local format = (value > 0 and value < 0.01) and "%.4f" or "%.2f"
  return (string.format(format, value):gsub("%.?0+$", ""))
end

-- A most a minute as short text: cut to two decimals (four under 0.01), not rounded, so that the player can ask for what it says (5/3 is "1.66",
-- since a rate of 1.67 is refused). One that came out a hair under a number of two decimals, as sums of fractions do, is that number.
---@param value number
---@return string
local function most_text(value)
  local scale = value + constants.EPSILON < 0.01 and 10000 or 100
  return messages.number(math.floor((value + constants.EPSILON) * scale) / scale)
end

-- The localised name of an item, or of a fluid (water is a raw "item" of a recipe that takes it). One the game does not have
-- (another mod could have removed one the generator looks for) is shown by its plain name.
---@param item_name string
---@return LocalisedString
function messages.item(item_name)
  local prototype = prototypes.item[item_name] or prototypes.fluid[item_name]
  return prototype and prototype.localised_name or item_name
end

-- The window ---------------------------------------------------------------

---@return LocalisedString
function messages.window_title()
  return text("window-title")
end

---@return LocalisedString
function messages.recipe_label()
  return text("recipe-label")
end

---@return LocalisedString
function messages.rate_label()
  return text("rate-label")
end

-- Above the picker of the product of a recipe that makes several.
---@return LocalisedString
function messages.product_label()
  return text("product-label")
end

-- Above the drop-down of an option (see scripts/options.lua); its words are `option-<id>` in the locale.
---@param option_id string
---@return LocalisedString
function messages.option_label(option_id)
  return text("option-" .. option_id)
end

-- One thing of a list the player puts in order (see scripts/options.lua), with its place in it: "2. Most speed"; its words are those of `messages.option_choice`.
---@param option_id string
---@param thing_id string
---@param place integer
---@return LocalisedString
function messages.option_place(option_id, thing_id, place)
  return {"", place .. ". ", text("option-" .. option_id .. "-" .. thing_id)} --[[@as LocalisedString]]
end

-- The buttons that move a thing of a list the player puts in order (see scripts/options.lua) up and down.
---@return LocalisedString
function messages.option_move_up()
  return text("option-move-up")
end

---@return LocalisedString
function messages.option_move_down()
  return text("option-move-down")
end

-- One choice in the drop-down of an option, or one thing of its list; its words are `option-<id>-<choice>` in the locale.
---@param option_id string
---@param choice_id string
---@return LocalisedString
function messages.option_choice(option_id, choice_id)
  return text("option-" .. option_id .. "-" .. choice_id)
end

---@return LocalisedString
function messages.close()
  return text("close")
end

---@return LocalisedString
function messages.generate()
  return text("generate")
end

-- The line under the rate field when no item is picked.
---@return LocalisedString
function messages.max_rate_no_pick()
  return text("max-rate-no-pick")
end

-- The line under the rate field when the recipe makes several things and no product is picked.
---@return LocalisedString
function messages.max_rate_no_product()
  return text("max-rate-no-product")
end

-- The line under the rate field: the most one blueprint can make a minute.
---@param max_rate number
---@return LocalisedString
function messages.max_rate(max_rate)
  return text("max-rate", most_text(max_rate))
end

-- What the player did wrong in the window --------------------------------------

---@return LocalisedString
function messages.no_pick()
  return text("error-no-pick")
end

---@return LocalisedString
function messages.no_product()
  return text("error-no-product")
end

---@return LocalisedString
function messages.bad_rate()
  return text("error-bad-rate")
end

---@return LocalisedString
function messages.no_cursor()
  return text("error-no-cursor")
end

---@return LocalisedString
function messages.cursor_full()
  return text("error-cursor-full")
end

-- Why a blueprint cannot be made --------------------------------------------------

---@return LocalisedString
function messages.unsupported_recipe()
  return text("error-unsupported-recipe")
end

-- Something the blueprint needs (a recipe or a building) is not in the game.
---@return LocalisedString
function messages.missing_prototype()
  return text("error-missing-prototype")
end

---@return LocalisedString
function messages.unsupported_machine()
  return text("error-unsupported-machine")
end

---@return LocalisedString
function messages.unsupported_energy()
  return text("error-unsupported-energy")
end

-- A step after the first is made in a machine that burns fuel.
---@param item_name string  the item the step makes
---@return LocalisedString
function messages.chain_fuel(item_name)
  return text("error-chain-fuel", messages.item(item_name))
end

-- The fuel the config sets for a machine does not suit it.
---@param machine_name LocalisedString  the localised name of the machine
---@return LocalisedString
function messages.fuel_mismatch(machine_name)
  return text("error-fuel-mismatch", machine_name)
end

-- The player has not unlocked the recipe of the item.
---@param item_name string
---@return LocalisedString
function messages.locked(item_name)
  return text("error-locked", messages.item(item_name))
end

-- Why a step in the middle of a chain that burns fuel (steel plate) cannot be made: only the design that brings in one
-- belt of each material can bring it the fuel.
---@param item_name string  the item the step makes
---@return LocalisedString
function messages.fuel_needs_inputs(item_name)
  return text("error-fuel-needs-inputs", messages.item(item_name))
end

-- Why a step with more ingredients than two belts carry cannot be made: its machines take them from three woven belts, which
-- need the splitters and underground belts of the blueprint that brings in one belt of each material, and a pole that reaches
-- the inserters beside three belts (the medium electric pole).
---@param item_name string  the item the step makes
---@return LocalisedString
function messages.belts_need_weave(item_name)
  return text("error-belts-need-weave", messages.item(item_name))
end

-- Why a step that takes a fluid cannot be made where it stands: the pipes come to a column that takes at least one ingredient from
-- another step, which has room for them beside its belt (a step fed raw items only has none).
---@param item_name string  the item the step makes
---@return LocalisedString
function messages.fluid_single_input(item_name)
  return text("error-fluid-single-input", messages.item(item_name))
end

-- Why a step that takes a fluid that machines make cannot be made: the recipe chosen for the fluid is not laid out as machines the
-- blueprint can join to the pipes of the step.
---@param item_name string  the item the step makes
---@param fluid_name string  the fluid that machines make
---@return LocalisedString
function messages.made_fluid(item_name, fluid_name)
  return text("error-made-fluid", messages.item(item_name), messages.item(fluid_name))
end

-- Why a step that takes a fluid of an oil blueprint cannot be made yet: what that blueprint leaves over goes into chests, and the
-- force has none it can build.
---@param item_name string  the item the step makes
---@param fluid_name string  the fluid of the oil blueprint
---@return LocalisedString
function messages.made_fluid_chest(item_name, fluid_name)
  return text("error-made-fluid-chest", messages.item(item_name), messages.item(fluid_name))
end

-- Why a product that cracking makes cannot be built: a machine that makes or cracks it, or the fluids a recipe takes and gives and the
-- boxes it puts them in, are not as in the base game, which the layout draws its pipes for.
---@param item_name string  the product
---@return LocalisedString
function messages.cracking_shapes(item_name)
  return text("error-cracking-shapes", messages.item(item_name))
end

-- Why a product of coal liquefaction cannot be built: its coal comes in on a belt that a splitter divides between the boilers and the
-- refineries and that goes under the pipes of steam, so the force needs the splitter and an underground belt that spans as far as the layout
-- has it go.
---@param item_name string  the product
---@return LocalisedString
function messages.liquefaction_belts(item_name)
  return text("error-liquefaction-belts", messages.item(item_name))
end

-- Why a step that takes a fluid cannot be made with the machine it has: its recipe takes more than one fluid or more than four
-- items, or the machine is not a 3 x 3 machine with a fluid input.
---@param item_name string  the item the step makes
---@return LocalisedString
function messages.fluid_unsupported(item_name)
  return text("error-fluid-unsupported", messages.item(item_name))
end

-- Why a step that gives a fluid besides an item (the recipe that empties a barrel) cannot be made with the machine it has: the machine is not a 3 x 3
-- machine with the connection of what it gives in one row of the side opposite to the one that takes.
---@param item_name string  the fluid the step makes
---@return LocalisedString
function messages.fluid_output_unsupported(item_name)
  return text("error-fluid-output-unsupported", messages.item(item_name))
end

-- Why the same cannot be built: the item it makes besides the fluid goes into chests, and the force has none it can build.
---@param item_name string  the fluid the step makes
---@return LocalisedString
function messages.fluid_output_chest(item_name)
  return text("error-fluid-output-chest", messages.item(item_name))
end

-- Why a step that takes a fluid and more than two items cannot be made: its machines take the items from two woven belts,
-- which need the splitters and underground belts of the blueprint that brings in one belt of each material.
---@param item_name string  the item the step makes
---@return LocalisedString
function messages.fluid_needs_weave(item_name)
  return text("error-fluid-needs-weave", messages.item(item_name))
end

-- Why a fluid cannot be made as a row of machines, by the part that does not fit. The recipe takes one fluid and nothing else and
-- makes the fluid only.
---@param item_name string  the fluid
---@return LocalisedString
function messages.fluid_row_recipe(item_name)
  return text("error-fluid-row-recipe", messages.item(item_name))
end

-- The machine has the pipe connections of what it takes in one row along one side and those of what it gives in one row along the
-- opposite side.
---@param item_name string  the fluid
---@return LocalisedString
function messages.fluid_row_pipes(item_name)
  return text("error-fluid-row-pipes", messages.item(item_name))
end

-- The pole reaches two tiles, to power a machine from beyond its pipes, and its wire reaches the width of a machine.
---@param item_name string  the fluid
---@return LocalisedString
function messages.fluid_row_poles(item_name)
  return text("error-fluid-row-poles", messages.item(item_name))
end

-- Why an item that machines make two of cannot be built: those machines tell the two items apart with inserters that take one item each, and
-- no inserter of the game can be set to an item (every inserter of the base game and Space Age can).
---@param item_name string  the item the rate is of
---@return LocalisedString
function messages.centrifuge_inserters(item_name)
  return text("error-centrifuge-inserters", messages.item(item_name))
end

-- Why the same cannot be built: its machines put what they make too much of into chests.
---@param item_name string
---@return LocalisedString
function messages.centrifuge_chest(item_name)
  return text("error-centrifuge-chest", messages.item(item_name))
end

-- Why the same cannot be built: the pole of the blueprint cannot power the inserters on both sides of the machines.
---@param item_name string
---@return LocalisedString
function messages.centrifuge_poles(item_name)
  return text("error-centrifuge-poles", messages.item(item_name))
end

-- Why a column with pairs of machines that enrich the excess cannot be built: the two machines of a pair hand each other all they make, and no
-- inserter the force has moves it as fast as they make it.
---@return LocalisedString
function messages.pair_inserters()
  return text("error-pair-inserters")
end

---@param max_rate number  the most one blueprint can make a minute
---@return LocalisedString
function messages.rate_too_high(max_rate)
  return text("error-rate-too-high", most_text(max_rate))
end

-- The rate takes more of a fluid than the pump it comes in by moves.
---@param max_rate number  the most the pumps allow a minute
---@return LocalisedString
function messages.rate_over_pump(max_rate)
  return text("error-rate-over-pump", most_text(max_rate))
end

-- Why the recipe tree could not be made.
---@param reason bpgen.ChainReason
---@param item_name string  the item the reason is about
---@return LocalisedString
function messages.chain_problem(reason, item_name)
  if reason == "no-recipe" or reason == "no-maker" then
    return text("error-no-recipe", messages.item(item_name))
  end
  if reason == "ambiguous" then
    return text("error-ambiguous-recipe", messages.item(item_name))
  end
  if reason == "several-crafted" or reason == "extra-ingredient" or reason == "fork-in-chain" then
    return text("error-chain-too-complex", messages.item(item_name))
  end
  return messages.unsupported_recipe()
end

-- Why the planner said no.
---@param reason bpgen.PlanReason
---@param max_rate number|nil  given with "rate-too-high"
---@return LocalisedString
function messages.plan_problem(reason, max_rate)
  if reason == "rate-too-high" then
    ---@cast max_rate number -- the planner always gives it with this reason
    return messages.rate_too_high(max_rate)
  end
  if reason == "pair-inserters" then
    return messages.pair_inserters()
  end
  return messages.unsupported_recipe()
end

-- A blueprint that is ready ---------------------------------------------------------

-- The entries one after another with a comma between them, as one LocalisedString.
---@param entries LocalisedString[]
---@return LocalisedString
local function comma_list(entries)
  ---@type LocalisedString
  local list = {""}
  for index, entry in ipairs(entries) do
    if index > 1 then
      list[#list + 1] = ", "
    end
    list[#list + 1] = entry
  end
  return list
end

-- The amounts of the raw items, each with its name, with a comma between them.
---@param raws bpgen.RawAmount[]
---@return LocalisedString
local function amounts_list(raws)
  local amounts = {}
  for index, raw in ipairs(raws) do
    amounts[index] = text("raw-amount", messages.number(raw.amount), messages.item(raw.name))
  end
  return comma_list(amounts)
end

-- The message after a blueprint is made: how much of the product it makes a minute and
-- how much of each raw item it uses a minute. For the design that brings in one belt of each
-- material it also names the items of those belts, from the top of the blueprint down, so the
-- player knows which belt goes to which row.
---@param made number  what the machines really make a minute of `product`
---@param product string
---@param raws bpgen.RawAmount[]  in the order they are listed
---@param belts? string[]  items of the belts that come in, from the top down; nil for the original design
---@return LocalisedString
function messages.ready(made, product, raws, belts)
  if not belts or #belts == 0 then -- everything can come in by pipe (rocket fuel)
    return text("generated", messages.number(made), messages.item(product), amounts_list(raws))
  end
  local items = {}
  for index, name in ipairs(belts) do
    items[index] = messages.item(name)
  end
  return text("generated-with-belts", messages.number(made), messages.item(product), amounts_list(raws), comma_list(items))
end

-- The message of a blueprint that is ready, with a line that its product leaves on two belts (scripts/split_belts.lua).
---@param message LocalisedString
---@return LocalisedString
function messages.on_two_belts(message)
  return {"", message, "\n", text("product-on-two-belts")}
end

-- The message of a blueprint that is ready, with a line for what its parts made apart make besides their items, which goes into their chests
-- when nothing takes it (the uranium-238 of the column of centrifuges that makes the uranium-235 of the fuel cells). The message as it is when
-- there is nothing of the kind.
---@param message LocalisedString
---@param excesses bpgen.RawAmount[]  the items made besides, a minute
---@return LocalisedString
function messages.with_excess(message, excesses)
  if #excesses == 0 then
    return message
  end
  return {"", message, "\n", text("excess-into-chests", amounts_list(excesses))}
end

-- The message of a blueprint that is ready, with a line for the item its machines make besides their fluid, all of which goes into chests (the empty
-- barrels of the recipes that empty a barrel).
---@param message LocalisedString
---@param kept bpgen.RawAmount  the item and how much a minute
---@return LocalisedString
function messages.with_kept(message, kept)
  return {"", message, "\n", text("kept-into-chests", amounts_list({kept}))}
end

-- Why the chest the player picked for the product cannot be used: what it places is larger than one tile, which the blueprint draws no chest for.
---@param item_name string  the item of the chest
---@return LocalisedString
function messages.product_chest_size(item_name)
  return text("error-product-chest-size", messages.item(item_name))
end

-- Why the same cannot be used: the force has not unlocked it.
---@param item_name string  the item of the chest
---@return LocalisedString
function messages.product_chest_locked(item_name)
  return text("error-product-chest-locked", messages.item(item_name))
end

-- Why the storage tank the player picked for the fluid cannot be used: it is not a square one with its pipe connections at the edge of its body, as the base game's is.
---@param item_name string  the item of the tank
---@return LocalisedString
function messages.product_tank_shape(item_name)
  return text("error-product-tank-shape", messages.item(item_name))
end

-- Why the same cannot be used: the force has not unlocked it.
---@param item_name string  the item of the tank
---@return LocalisedString
function messages.product_tank_locked(item_name)
  return text("error-product-tank-locked", messages.item(item_name))
end

-- The message of a blueprint that is ready, with a warning that the inserters at its chest move less than the blueprint makes, so that its belt backs up
-- (four inserters, one for each side of the chest, are the most the ring has).
---@param message LocalisedString
---@param takes number  what the inserters move a minute
---@param makes number  what the blueprint makes a minute
---@return LocalisedString
function messages.with_chest_shortfall(message, takes, makes)
  return {"", message, "\n", text("chest-too-slow", messages.number(takes), messages.number(makes))}
end

-- The message after a blueprint is made that makes an item besides its product, from what is left of the fluids (solid fuel besides
-- heavy oil): both amounts a minute, and the raw items.
---@param made number
---@param product string
---@param raws bpgen.RawAmount[]
---@param leftover bpgen.RawAmount  the item made besides, a minute
---@return LocalisedString
function messages.ready_with_leftover(made, product, raws, leftover)
  return text("generated-with-leftover", messages.number(made), messages.item(product), messages.number(leftover.amount),
    messages.item(leftover.name), amounts_list(raws))
end

-- The message after a blueprint is made whose machines make two items from one and put what is not taken from the belt of the second into chests
-- (the uranium-235 of the uranium processing, and the uranium-238 that is left): both amounts a minute, and the raw item.
---@param made number  of the item the rate is of
---@param product string
---@param raws bpgen.RawAmount[]
---@param excess bpgen.RawAmount  the other item, which all the machines make a minute
---@return LocalisedString
function messages.ready_with_excess(made, product, raws, excess)
  return text("generated-with-excess", messages.number(made), messages.item(product), messages.number(excess.amount),
    messages.item(excess.name), amounts_list(raws))
end

-- The message after a blueprint is made whose pairs of machines enrich the excess (the uranium-235 of uranium processing made of its uranium-238):
-- what it makes a minute, the raw item, and what the player puts in by hand before the pairs make any: the least for each machine of a pair, which
-- starts both at once, and what starts the pair at full speed (the stock it keeps), split between its two machines (a hand puts 148 at most into
-- the input of a machine, so one machine cannot take it all). None of the excess is put aside, so there is no line for it.
---@param made number  of the product
---@param product string
---@param raws bpgen.RawAmount[]
---@param pairs_count integer
---@param seed number  the least to put into each machine of each pair
---@param stock number  to put in each pair to start it at full speed, split between its two machines
---@return LocalisedString
function messages.ready_enriched(made, product, raws, pairs_count, seed, stock)
  return text("generated-enriched", messages.number(made), messages.item(product), amounts_list(raws), tostring(pairs_count),
    messages.number(seed), messages.number(stock))
end

-- The message of a blueprint that is ready, with a line for each part whose pairs of machines the player starts by hand (the uranium-235 the
-- pairs of the fuel cell's centrifuges make more of): how many pairs there are and what to put into them, as `ready_enriched` says it for a blueprint
-- of the pairs alone. The message as it is when there are none.
---@param message LocalisedString
---@param seeded bpgen.PairsToSeed[]
---@return LocalisedString
function messages.with_seed(message, seeded)
  if #seeded == 0 then
    return message
  end
  local lines = {"", message}
  for _, found in ipairs(seeded) do
    lines[#lines + 1] = "\n"
    lines[#lines + 1] = text("pairs-to-seed", tostring(found.pairs), messages.item(found.item), messages.number(found.seed), messages.number(found.stock))
  end
  return lines
end

-- The message of a blueprint that is ready, with a line for the heavy oil that starts the refineries of coal liquefaction: they take it
-- too, and make more of it than they take, which goes round to them, so the player brings it only to start them.
---@param message LocalisedString
---@param fluid string  the heavy oil
---@param units number  how much of it starts all the refineries: what one craft of each takes
---@return LocalisedString
function messages.with_oil_seed(message, fluid, units)
  return {"", message, "\n", text("oil-seed", messages.item(fluid), messages.number(units))}
end

-- The text for the blueprint's description field: the machines, step by step. A plain
-- string, not a LocalisedString: a blueprint's description is stored as written.
---@param item_name string
---@param made number  what the machines really make a minute
---@param stages bpgen.StageSummary[]  from the first stage to the last
---@return string
function messages.description(item_name, made, stages)
  local machines = {}
  for _, stage in ipairs(stages) do
    machines[#machines + 1] = string.format("%d x %s", stage.machines, stage.machine)
  end
  return string.format("%s: %s per minute from %s", item_name, messages.number(made), table.concat(machines, ", "))
end

return messages
