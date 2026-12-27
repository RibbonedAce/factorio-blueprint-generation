-- scripts/generator/module_data.lua
-- What the game says of modules: those the force has researched, what the machines of a step may take of them and what that
-- changes in the numbers of the step, the request a blueprint makes for the modules of a machine, and the beacon that adds its speed to
-- the machines it reaches. Part of the generator (scripts/generator.lua).

local constants = require("scripts.constants")
local planner = require("scripts.planner")
local game_data = require("scripts.generator.game_data")
local parts = require("scripts.generator.parts")
local part_modules = require("scripts.generator.part_modules")
local policies = require("scripts.generator.policies")

local module_data = {}

-- The game lets no module effect take a machine below a fifth of its speed.
local LOWEST_SPEED = 0.2

-- The game counts a module effect to four decimals (a speed bonus of 0.2 can arrive as 0.20000000298).
local DECIMALS = 10000

---@class bpgen.Module  a module the force has researched
---@field name string
---@field category string
---@field speed? number  what a speed module adds to the speed of a machine, and what a productivity module takes (negative)
---@field productivity? number  what a productivity module adds to what a craft makes

---@class bpgen.AvailableModules  the best researched module of each kind there is one of
---@field speed? bpgen.Module
---@field efficiency? bpgen.Module
---@field productivity? bpgen.Module

---@class bpgen.BeaconData  the beacon a force can build, filled with the best speed module it has researched
---@field name string  the prototype name
---@field module string  the name of the speed module in every slot
---@field slots integer  how many modules it holds
---@field bonus number  the speed it adds to a machine that no other beacon reaches, as a share of the speed of the machine without modules (1.5 is +150 %): its effectivity times the speed of its modules

-- An effect of a module. A module that does not say what it is for is a bug, not a case to fall back from.
---@param prototype LuaItemPrototype
---@param name string
---@param effect "speed"|"productivity"
---@return number
local function effect_of(prototype, name, effect)
  local value = prototype.module_effects and prototype.module_effects[effect]
  assert(value, "generator: the game does not give the " .. effect .. " effect of " .. name)
  return math.floor(value * DECIMALS + 0.5) / DECIMALS
end

---@param kind "speed"|"efficiency"|"productivity"
---@param name string
---@return bpgen.Module
local function read_module(kind, name)
  local prototype = prototypes.item[name]
  local module = {name = name, category = assert(prototype.category, "generator: the game does not give the category of " .. name)}
  if kind ~= "efficiency" then
    module.speed = effect_of(prototype, name, "speed")
  end
  if kind == "productivity" then
    module.productivity = effect_of(prototype, name, "productivity")
  end
  return module
end

-- The modules of the list that the force has researched, in the same order.
---@param force LuaForce
---@param modules bpgen.ModulePart[]
---@return bpgen.ModulePart[]
local function researched_of(force, modules)
  local researched = {}
  for _, module in ipairs(modules) do
    if parts.item_unlocked(force, module.name) then
      researched[#researched + 1] = module
    end
  end
  return researched
end

-- What the policy of the modules is told: the row, and the kind of module it is choosing.
---@param context bpgen.RowContext|nil
---@param kind string
---@return table
local function told_with(context, kind)
  local told = {kind = kind}
  for key, value in pairs(context or {}) do
    told[key] = value
  end
  return told
end

-- The module of a kind that the policy of the modules chooses (the best, by default) among those the force has researched (see `part_modules.kinds`), or nil.
---@param force LuaForce
---@param modules bpgen.ModulePart[]  from the weakest to the best
---@param kind "productivity"|"speed"|"efficiency"
---@param context bpgen.RowContext|nil
---@return string|nil
local function chosen_researched(force, modules, kind, context)
  local researched = researched_of(force, modules)
  local chosen = #researched > 0 and policies.of("module").choose(researched, told_with(context, kind)) or nil
  return chosen and chosen.name or nil
end

-- The modules the force has researched, nil when none (nothing is known without a force), of the kinds the policy of the modules offers for the row
-- in `context`: all of them, by default; for a row with `leftover`, all but the productivity module, for machines that are not to take it.
---@param force LuaForce|nil
---@param context? bpgen.RowContext
---@return bpgen.AvailableModules|nil
function module_data.available(force, context)
  if not force then
    return nil
  end
  local available = {}
  for kind, modules in pairs(part_modules.kinds()) do
    local name = chosen_researched(force, modules, kind, context)
    available[kind] = name and read_module(kind, name) or nil
  end
  available = policies.of("module").offered(available, context or {})
  return next(available) and available or nil
end

-- Whether a machine or a recipe lets a module in: it allows the module's category (all without a list), and every effect of it that helps (see
-- `part_modules.takes`; a speed module also lowers quality, which a machine that does not take quality still allows).
---@param holder LuaEntityPrototype|LuaRecipePrototype
---@param module bpgen.Module
---@return boolean
local function allows(holder, module)
  return part_modules.takes(holder, prototypes.item[module.name])
end

-- The beacon the force can build, with the best speed module it has researched in every slot, or nil: without a force, without the beacon,
-- without a speed module (the beacons of a blueprint always hold them), or with a beacon that takes no speed module. The beacon has to be the
-- one the layout draws, 3 x 3 with an area that reaches 3 tiles past it, and a machine that one beacon reaches has to get all of its effect (the
-- first number of its profile is 1): a game that says otherwise is a bug, not a case to fall back from.
---@param force LuaForce|nil
---@param available bpgen.AvailableModules|nil
---@param context? bpgen.RowContext  the row the beacon is for, which the policy of the beacons is told
---@return bpgen.BeaconData|nil
function module_data.beacon(force, available, context)
  local speed = available and available.speed
  local name = speed and parts.chosen("beacon", force, parts.beacons(), context)
  if not name then
    return nil
  end
  local prototype = prototypes.entity[name]
  if not allows(prototype, speed) then
    return nil
  end
  local size, reach = constants.BEACON_SIZE, constants.BEACON_REACH
  assert(game_data.square_size(prototype) == size and prototype.get_supply_area_distance() == reach,
    "generator: the layout draws a beacon of " .. size .. " x " .. size .. " whose area reaches " .. reach .. " tiles, which " .. name .. " is not")
  assert(assert(prototype.profile, "generator: the game does not give the profile of " .. name)[1] == 1,
    "generator: a machine that one " .. name .. " reaches does not get all of its effect")
  local slots = assert(prototype.module_inventory_size, "generator: the game does not give the module slots of " .. name)
  local effectivity = assert(prototype.distribution_effectivity, "generator: the game does not give the distribution effectivity of " .. name)
  return {name = name, module = speed.name, slots = slots, bonus = effectivity * slots * speed.speed}
end

-- The modules the force has researched for a row of the tree, which change the numbers of the step that takes them, and the beacon the force can build,
-- which gives its machines more speed. Each row asks the policies of the modules and the beacons for its own, told which row it is.
---@param force LuaForce|nil
---@param row {item: string, recipe: {name: string}, machine: string}  the step of the row
---@param leftover boolean|nil  whether the machines take no productivity modules
---@return bpgen.AvailableModules|nil
---@return bpgen.BeaconData|nil
function module_data.for_row(force, row, leftover)
  local context = game_data.row_context(row, leftover)
  local available = module_data.available(force, context)
  return available, module_data.beacon(force, available, context)
end

---@param base number  the speed of the machine without modules
---@param count integer  modules that change it
---@param change number  what each adds (negative: takes)
---@return number
local function speed_with(base, count, change)
  return base * math.max(LOWEST_SPEED, 1 + count * change)
end

-- A product with what productivity adds to it: the bonus on the part of it that productivity does not leave out. It keeps
-- what a craft made before as its `batch`.
---@param product bpgen.RecipeItem
---@param ignored number  how much of it productivity leaves out
---@param bonus number
---@return bpgen.RecipeItem
local function boosted_product(product, ignored, bonus)
  local boosted = {}
  for key, value in pairs(product) do
    boosted[key] = value
  end
  boosted.batch = product.amount
  boosted.amount = product.amount + math.max(0, product.amount - ignored) * bonus
  return boosted
end

-- Fills every slot of the machines of a step with productivity modules: each craft makes more, up to the most the recipe
-- allows, and the machine is slower. The step gets a recipe of its own with those amounts, which everything after counts with.
---@param stage bpgen.StageData
---@param recipe LuaRecipePrototype
---@param slots integer
---@param module bpgen.Module
---@return number speed_change  what the modules add to the speed of a machine (negative: take), before the game's lowest speed
local function add_productivity(stage, recipe, slots, module)
  local most = assert(recipe.maximum_productivity, "generator: the game does not give the most productivity of " .. stage.recipe.name)
  local bonus = math.min(slots * module.productivity, most)
  local boosted = {}
  for key, value in pairs(stage.recipe) do
    boosted[key] = value
  end
  boosted.products = {}
  for index, product in ipairs(stage.recipe.products) do
    -- the game leaves the field out of a product it ignores nothing of
    boosted.products[index] = boosted_product(product, recipe.products[index].ignored_by_productivity or 0, bonus)
  end
  stage.recipe = boosted
  stage.machine_speed = speed_with(stage.machine_speed, slots, module.speed)
  stage.modules = {slots = slots, productivity = module.name}
  return slots * module.speed
end

-- Gives a step the speed of its machines with a speed module in every slot, and their speeds with fewer.
---@param stage bpgen.StageData
---@param slots integer
---@param module bpgen.Module
---@return number speed_change  what the modules add to the speed of a machine
local function add_speeds(stage, slots, module)
  local base, slower = stage.machine_speed, {}
  for count = 0, slots - 1 do
    slower[#slower + 1] = speed_with(base, count, module.speed)
  end
  stage.slower_speeds = slower
  stage.machine_speed = speed_with(base, slots, module.speed)
  return slots * module.speed
end

-- Gives a step that takes no productivity modules its speed and efficiency modules, those there are.
---@param stage bpgen.StageData
---@param slots integer
---@param speed bpgen.Module|nil
---@param efficiency bpgen.Module|nil
---@return number speed_change  what the modules add to the speed of a machine
local function add_speed_and_efficiency(stage, slots, speed, efficiency)
  local change = 0
  if speed then
    change = add_speeds(stage, slots, speed)
  end
  if speed or efficiency then
    stage.modules = {slots = slots, speed = speed and speed.name or nil, efficiency = efficiency and efficiency.name or nil}
  end
  return change
end

-- Gives a step an efficiency module in every slot, which changes no speed (the policy of the modules ranks the effects of energy and pollution before speed).
---@param stage bpgen.StageData
---@param slots integer
---@param efficiency bpgen.Module
---@return number speed_change  what the modules add to the speed of a machine: none
local function add_efficiency(stage, slots, efficiency)
  stage.modules = {slots = slots, efficiency = efficiency.name, efficiency_only = true}
  return 0
end

-- The kind of module the machines of a step take: the first kind, in the order the policy of the modules gives, that both the machine and the recipe let in.
---@param taken bpgen.AvailableModules
---@return "productivity"|"speed"|"efficiency"|nil
local function first_kind(taken)
  for _, kind in ipairs(policies.of("module").kind_order) do
    if taken[kind] then
      return kind
    end
  end
  return nil
end

-- Whether the policy of the modules takes efficiency modules before speed modules, which the default policy does not.
---@return boolean
local function efficiency_before_speed()
  for _, kind in ipairs(policies.of("module").kind_order) do
    if kind ~= "productivity" then
      return kind == "efficiency"
    end
  end
  return false
end

-- The researched module of each kind that both the machine and the recipe let in.
---@param available bpgen.AvailableModules
---@param machine LuaEntityPrototype
---@param recipe LuaRecipePrototype
---@return bpgen.AvailableModules
local function let_in(available, machine, recipe)
  local taken = {}
  for kind, module in pairs(available) do
    taken[kind] = allows(machine, module) and allows(recipe, module) and module or nil
  end
  return taken
end

-- Whether a machine or a recipe lets the speed effect in, which a beacon's modules have (no category of module to ask for).
---@param holder LuaEntityPrototype|LuaRecipePrototype
---@return boolean
local function allows_speed(holder)
  return holder.allowed_effects ~= nil and holder.allowed_effects.speed == true
end

-- Gives a step whose machines a beacon may reach the speed they then have: the speed effects of their own modules and of the beacon add up
-- (the productivity modules take from the beacon's), as one bonus on the speed of the machine without modules, which the game does not let
-- fall under a fifth. The machine and the recipe have to allow the speed effect.
---@param stage bpgen.StageData
---@param machine LuaEntityPrototype  with module slots
---@param recipe LuaRecipePrototype
---@param speeds {base: number, own: number}  the speed of a machine without modules, and what its own modules add to it
---@param beacon bpgen.BeaconData|nil
local function add_beacon(stage, machine, recipe, speeds, beacon)
  if not (beacon and allows_speed(machine) and allows_speed(recipe)) then
    return
  end
  stage.boosted_speed = speed_with(speeds.base, 1, speeds.own + beacon.bonus)
  stage.beacon = beacon
end

-- Gives a step the modules its machines may take, and what they change in its numbers: with productivity modules, what a
-- craft makes and the speed of the machines; with speed modules, that speed with all of them and with fewer. With a beacon (which only a
-- machine that takes modules is given), also the speed its machines have when one reaches them (`bpgen.StageData.boosted_speed`).
---@param stage bpgen.StageData  with the numbers of its recipe and machine without modules
---@param machine LuaEntityPrototype
---@param available bpgen.AvailableModules|nil
---@param beacon? bpgen.BeaconData|nil
function module_data.apply(stage, machine, available, beacon)
  local slots = machine.module_inventory_size or 0 -- the game gives none for a machine that holds no modules
  if not available or slots == 0 then
    return
  end
  local recipe = assert(prototypes.recipe[stage.recipe.name], "generator: the game has no recipe " .. tostring(stage.recipe.name))
  local taken = let_in(available, machine, recipe)
  local base, own, kind = stage.machine_speed, nil, first_kind(taken)
  if kind == "productivity" then
    own = add_productivity(stage, recipe, slots, taken.productivity)
  elseif kind == "efficiency" and efficiency_before_speed() then
    own = add_efficiency(stage, slots, taken.efficiency)
  else
    own = add_speed_and_efficiency(stage, slots, taken.speed, taken.efficiency)
  end
  add_beacon(stage, machine, recipe, {base = base, own = own}, beacon)
end

-- The request a blueprint entity makes for its modules, one in each slot of its module inventory from the first, or nil.
---@param filled bpgen.FilledModules[]|nil
---@return bpgen.InsertPlan[]|nil
function module_data.items(filled)
  if not filled then
    return nil
  end
  local items, stack = {}, 0
  for index, entry in ipairs(filled) do
    local positions = {}
    for slot = 1, entry.count do
      positions[slot] = {inventory = defines.inventory.crafter_modules, stack = stack}
      stack = stack + 1
    end
    items[index] = {id = {name = entry.name}, items = {in_inventory = positions}}
  end
  return items
end

-- The request a blueprint makes for the modules of a beacon: its speed module in every slot of its module inventory, from the first.
---@param beacon bpgen.BeaconData
---@return bpgen.InsertPlan[]
function module_data.beacon_items(beacon)
  local positions = {}
  for slot = 1, beacon.slots do
    positions[slot] = {inventory = defines.inventory.beacon_modules, stack = slot - 1}
  end
  return {{id = {name = beacon.module}, items = {in_inventory = positions}}}
end

-- What the layout is told of the beacons of a step: their prototype and what each asks for. Nil for a step that is built without them.
---@param stage bpgen.StageData
---@param beaconed boolean|nil  whether the plan builds the step with beacons
---@return bpgen.BeaconShape|nil
function module_data.beacon_shape(stage, beaconed)
  if not beaconed then
    return nil
  end
  local beacon = assert(stage.beacon, "generator: a step is planned with beacons, which the game does not give it")
  return {name = beacon.name, modules = module_data.beacon_items(beacon)}
end

-- What each of the `machines` machines of a step asks for (see `planner.fill_modules`), as a blueprint entity asks.
---@param stage bpgen.StageData
---@param machines integer
---@param speed_modules integer|nil  of a lone machine, as its plan says
---@return bpgen.InsertPlan[]|nil
function module_data.requests(stage, machines, speed_modules)
  return module_data.items(planner.fill_modules(stage.modules, machines, speed_modules))
end

return module_data
