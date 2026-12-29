-- scripts/generator/game/module_data.lua
-- What the game says of modules: those the force has researched, what the machines of a step may take of them and what that
-- changes in the numbers of the step, the request a blueprint makes for the modules of a machine, and the beacon that adds its speed to
-- the machines it reaches (or, with efficiency modules, takes from their energy: see `add_energy_beacon`). Part of the generator (scripts/generator.lua).

local constants = require("scripts.core.constants")
local planner = require("scripts.planner")
local game_data = require("scripts.generator.game.game_data")
local parts = require("scripts.generator.parts")
local module_tiers = require("scripts.generator.game.module_tiers")
local part_modules = require("scripts.generator.parts.modules")
local policies = require("scripts.generator.parts.policies")

local module_data = {}

-- The game lets no module effect take a machine below a fifth of its speed.
local LOWEST_SPEED = 0.2

-- The game lets no module effect take the energy a machine uses below a fifth either.
local LOWEST_ENERGY = 0.2

-- The game counts a module effect to four decimals (a speed bonus of 0.2 can arrive as 0.20000000298).
local DECIMALS = 10000

---@class bpgen.Module  a module the force has researched
---@field name string
---@field category string
---@field speed? number  what a speed module adds to the speed of a machine, and what a productivity module takes (negative)
---@field productivity? number  what a productivity module adds to what a craft makes
---@field consumption? number  of an efficiency module: what it adds to the energy a machine uses (negative: takes)

---@class bpgen.AvailableModules  the best researched module of each kind there is one of
---@field speed? bpgen.Module
---@field efficiency? bpgen.Module
---@field productivity? bpgen.Module

---@class bpgen.BeaconData  the beacon a force can build, filled with the best speed module it has researched (or the best efficiency module, when the policy of the modules takes those before speed modules)
---@field name string  the prototype name
---@field kind "speed"|"efficiency"  which kind of module is in every slot
---@field module string  the name of the module in every slot
---@field slots integer  how many modules it holds
---@field bonus number  the speed it adds to a machine that no other beacon reaches, as a share of the speed of the machine without modules (1.5 is +150 %): its effectivity times the speed of its modules; 0 for a beacon of efficiency modules
---@field consumption number  what it adds to the energy a machine that no other beacon reaches uses, as a share of what the machine uses without modules (-0.5 is half): its effectivity times the consumption of its modules; 0 for a beacon of speed modules, which is not counted
---@field usage number  the energy the beacon itself uses, in the unit of `get_max_energy_usage` (which a machine's use is in too)

-- An effect of a module. A module that does not say what it is for is a bug, not a case to fall back from.
---@param prototype LuaItemPrototype
---@param name string
---@param effect "speed"|"productivity"|"consumption"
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
  else
    module.consumption = effect_of(prototype, name, "consumption")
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

-- The policy of the modules, which has the three parts that this file asks of it (they are optional on `bpgen.Policy`, which every area shares).
---@class bpgen.ModulePolicy : bpgen.Policy
---@field choose fun(candidates: table[], context?: table): table|nil
---@field offered fun(available: table<string, table>, context?: table): table<string, table>
---@field kind_order string[]

---@return bpgen.ModulePolicy
local function module_policy()
  local policy = policies.of("module")
  assert(policy.choose and policy.offered and policy.kind_order, "generator: the policy of the modules lacks its choice, its offer or its order of kinds")
  return policy --[[@as bpgen.ModulePolicy]]
end

-- The module of a kind that the policy of the modules chooses (the best, by default) among those the force has researched (see `part_modules.kinds`) and the row
-- takes by its place in the tree (`module_tiers`), or nil.
---@param force LuaForce
---@param modules bpgen.ModulePart[]  from the weakest to the best
---@param kind "productivity"|"speed"|"efficiency"
---@param context bpgen.RowContext
---@return string|nil
local function chosen_researched(force, modules, kind, context)
  local researched = module_tiers.allowed(researched_of(force, modules), modules, context.depth)
  local chosen = #researched > 0 and module_policy().choose(researched, told_with(context, kind)) or nil
  return chosen and chosen.name or nil
end

-- The modules the force has researched, nil when none (nothing is known without a force), of the kinds the policy of the modules offers for the row
-- in `context`: all of them, by default; for a row with `leftover`, all but the productivity module, for machines that are not to take it. Of each kind, the row
-- takes the tiers its depth in the tree allows (`module_tiers`).
---@param force LuaForce|nil
---@param context bpgen.RowContext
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
  available = module_policy().offered(available, context)
  return next(available) and (available --[[@as bpgen.AvailableModules]]) or nil
end

-- Whether a machine or a recipe lets a module in: it allows the module's category (all without a list), and every effect of it that helps (see
-- `part_modules.takes`; a speed module also lowers quality, which a machine that does not take quality still allows).
---@param holder LuaEntityPrototype|LuaRecipePrototype
---@param module bpgen.Module
---@return boolean
local function allows(holder, module)
  return part_modules.takes(holder, prototypes.item[module.name])
end

-- Whether the policy of the modules takes efficiency modules before speed modules, which the default policy does not.
---@return boolean
local function efficiency_before_speed()
  for _, kind in ipairs(module_policy().kind_order) do
    if kind ~= "productivity" then
      return kind == "efficiency"
    end
  end
  return false
end

-- The kind of module the beacons of a row hold and the module: the best efficiency module when the policy of the modules takes efficiency modules before
-- speed modules and the force has one, else the best speed module; nil when the force has neither.
---@param available bpgen.AvailableModules|nil
---@return "speed"|"efficiency"|nil kind
---@return bpgen.Module|nil module
local function beacon_module(available)
  if available and available.efficiency and efficiency_before_speed() then
    return "efficiency", available.efficiency
  end
  local speed = available and available.speed
  return speed and "speed" or nil, speed
end

-- What a beacon of this prototype does to a machine that no other beacon reaches with `module` in every slot, and what it uses itself. The beacon has to be
-- the one the layout draws, 3 x 3 with an area that reaches 3 tiles past it, and a machine that one beacon reaches has to get all of its effect (the first
-- number of its profile is 1): a game that says otherwise is a bug, not a case to fall back from.
---@param name string  of the beacon
---@param prototype LuaEntityPrototype
---@param kind "speed"|"efficiency"
---@param module bpgen.Module
---@return bpgen.BeaconData
local function beacon_data(name, prototype, kind, module)
  local size, reach = constants.BEACON_SIZE, constants.BEACON_REACH
  assert(game_data.square_size(prototype) == size and prototype.get_supply_area_distance() == reach,
    "generator: the layout draws a beacon of " .. size .. " x " .. size .. " whose area reaches " .. reach .. " tiles, which " .. name .. " is not")
  assert(assert(prototype.profile, "generator: the game does not give the profile of " .. name)[1] == 1,
    "generator: a machine that one " .. name .. " reaches does not get all of its effect")
  local slots = assert(prototype.module_inventory_size, "generator: the game does not give the module slots of " .. name)
  local effectivity = assert(prototype.distribution_effectivity, "generator: the game does not give the distribution effectivity of " .. name)
  local share = effectivity * slots
  return {
    name = name, kind = kind, module = module.name, slots = slots, usage = prototype.get_max_energy_usage(),
    bonus = kind == "speed" and share * assert(module.speed, "generator: the speed module " .. module.name .. " gives no speed") or 0,
    consumption = kind == "efficiency" and share * assert(module.consumption, "generator: the efficiency module " .. module.name .. " gives no energy effect") or 0,
  }
end

-- The beacon the force can build, with the best module of the kind the row's beacons hold (`beacon_module`) in every slot, or nil: without a force,
-- without the beacon, without such a module (the beacons of a blueprint always hold them), or with a beacon that takes no such module.
---@param force LuaForce|nil
---@param available bpgen.AvailableModules|nil
---@param context? bpgen.RowContext  the row the beacon is for, which the policy of the beacons is told
---@return bpgen.BeaconData|nil
function module_data.beacon(force, available, context)
  local kind, module = beacon_module(available)
  local name = module and parts.chosen("beacon", force, parts.beacons(), context)
  if not (name and kind and module) then
    return nil
  end
  local prototype = prototypes.entity[name]
  if not allows(prototype, module) then
    return nil
  end
  return beacon_data(name, prototype, kind, module)
end

-- The modules the force has researched for a row of the tree, which change the numbers of the step that takes them, and the beacon the force can build,
-- which gives its machines more speed. Each row asks the policies of the modules and the beacons for its own, told which row it is.
---@param force LuaForce|nil
---@param context bpgen.RowContext  the row: what it makes, its machine, whether its machines take no productivity modules, and how far it is from the final product
---@return bpgen.AvailableModules|nil
---@return bpgen.BeaconData|nil
function module_data.for_row(force, context)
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
  ---@type table<string, any>
  local boosted = {}
  for key, value in pairs(product) do
    boosted[key] = value
  end
  boosted.batch = product.amount
  boosted.amount = product.amount + math.max(0, product.amount - ignored) * bonus
  return boosted --[[@as bpgen.RecipeItem]]
end

-- Fills every slot of the machines of a step with productivity modules: each craft makes more, up to the most the recipe
-- allows, and the machine is slower. The step gets a recipe of its own with those amounts, which everything after counts with.
---@param stage bpgen.StageData
---@param recipe LuaRecipePrototype
---@param slots integer
---@param module bpgen.Module
---@return number speed_change  what the modules add to the speed of a machine (negative: take), before the game's lowest speed
local function add_productivity(stage, recipe, slots, module)
  local most = assert(recipe.maximum_productivity, "generator: the game does not give the most productivity of " .. stage.recipe.name) --[[@as number]]
  local productivity = assert(module.productivity, "generator: the productivity module " .. module.name .. " gives no productivity")
  local speed = assert(module.speed, "generator: the productivity module " .. module.name .. " gives no speed effect")
  local bonus = math.min(slots * productivity, most) --[[@as number]]
  ---@type table<string, any>
  local boosted = {}
  for key, value in pairs(stage.recipe) do
    boosted[key] = value
  end
  boosted.products = {}
  for index, product in ipairs(stage.recipe.products) do
    -- the game leaves the field out of a product it ignores nothing of
    local ignored = assert(recipe.products[index], "generator: the game gives a recipe fewer products than the step has").ignored_by_productivity or 0
    boosted.products[index] = boosted_product(product, ignored --[[@as number]], bonus)
  end
  stage.recipe = boosted --[[@as bpgen.Recipe]]
  stage.machine_speed = speed_with(stage.machine_speed, slots, speed)
  stage.modules = {slots = slots, productivity = module.name}
  return slots * speed
end

-- Gives a step the speed of its machines with a speed module in every slot, and their speeds with fewer.
---@param stage bpgen.StageData
---@param slots integer
---@param module bpgen.Module
---@return number speed_change  what the modules add to the speed of a machine
local function add_speeds(stage, slots, module)
  local base, slower = stage.machine_speed, {}
  local change = assert(module.speed, "generator: the speed module " .. module.name .. " gives no speed")
  for count = 0, slots - 1 do
    slower[#slower + 1] = speed_with(base, count, change)
  end
  stage.slower_speeds = slower
  stage.machine_speed = speed_with(base, slots, change)
  return slots * change
end

-- Gives a step that takes no productivity modules its speed and efficiency modules, those there are.
---@param stage bpgen.StageData
---@param slots integer
---@param speed bpgen.Module|nil
---@param efficiency bpgen.Module|nil
---@return number speed_change  what the modules add to the speed of a machine
local function add_speed_and_efficiency(stage, slots, speed, efficiency)
  ---@type number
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
  for _, kind in ipairs(module_policy().kind_order) do
    if taken[kind] then
      return kind --[[@as "productivity"|"speed"|"efficiency"]]
    end
  end
  return nil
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

-- Whether a machine or a recipe lets an effect in, which a beacon's modules have (no category of module to ask for).
---@param holder LuaEntityPrototype|LuaRecipePrototype
---@param effect "speed"|"consumption"
---@return boolean
local function allows_effect(holder, effect)
  return holder.allowed_effects ~= nil and holder.allowed_effects[effect] == true
end

-- What the modules of a step's machines add to the energy they use, as a share of what they use without modules (negative: take). A machine of a column of
-- several takes one kind of module in every slot: productivity modules, else the efficiency modules a policy that ranks energy before speed gives it, else
-- speed modules.
---@param stage bpgen.StageData
---@return number
local function own_consumption(stage)
  local modules = stage.modules
  local name = modules and (modules.productivity or modules.efficiency_only and modules.efficiency or modules.speed)
  if not (modules and name) then
    return 0
  end
  return modules.slots * effect_of(prototypes.item[name], name, "consumption")
end

-- What a machine uses with effects of `consumption` on its energy, as a share of what it uses without: the game does not let them take it under a fifth.
---@param consumption number
---@return number
local function energy_factor(consumption)
  return math.max(LOWEST_ENERGY, 1 + consumption)
end

-- Whether a beacon of efficiency modules between the two machines of a pair uses less energy together with them than the two machines use without it: the
-- beacon's own use and that of the two machines with its effect on them, against that of the two machines with their own modules only.
---@param stage bpgen.StageData
---@param machine LuaEntityPrototype
---@param beacon bpgen.BeaconData
---@return boolean
local function pays_by_energy(stage, machine, beacon)
  local own, power = own_consumption(stage), machine.get_max_energy_usage()
  local without = 2 * power * energy_factor(own)
  return beacon.usage + 2 * power * energy_factor(own + beacon.consumption) < without - constants.EPSILON
end

-- Gives a step whose machines a beacon of efficiency modules may reach, and whose beacons use less energy than they save, the beacon, at the speed its machines
-- have without it (an efficiency module gives none), and says its beacons are for the energy (`bpgen.StageData.energy_beacon`): the planner builds them in a
-- column of more than three machines, without changing how many there are. The machine and the recipe have to allow the consumption effect.
---@param stage bpgen.StageData
---@param machine LuaEntityPrototype  with module slots
---@param recipe LuaRecipePrototype
---@param speeds {base: number, own: number}
---@param beacon bpgen.BeaconData
local function add_energy_beacon(stage, machine, recipe, speeds, beacon)
  if not (allows_effect(machine, "consumption") and allows_effect(recipe, "consumption") and pays_by_energy(stage, machine, beacon)) then
    return
  end
  stage.boosted_speed = speed_with(speeds.base, 1, speeds.own)
  stage.beacon, stage.energy_beacon = beacon, true
end

-- Gives a step whose machines a beacon may reach the speed they then have: the speed effects of their own modules and of the beacon add up
-- (the productivity modules take from the beacon's), as one bonus on the speed of the machine without modules, which the game does not let
-- fall under a fifth. The machine and the recipe have to allow the speed effect. A beacon of efficiency modules is for the energy instead
-- (`add_energy_beacon`).
---@param stage bpgen.StageData
---@param machine LuaEntityPrototype  with module slots
---@param recipe LuaRecipePrototype
---@param speeds {base: number, own: number}  the speed of a machine without modules, and what its own modules add to it
---@param beacon bpgen.BeaconData|nil
local function add_beacon(stage, machine, recipe, speeds, beacon)
  if not beacon then
    return
  end
  if beacon.kind == "efficiency" then
    add_energy_beacon(stage, machine, recipe, speeds, beacon)
  elseif allows_effect(machine, "speed") and allows_effect(recipe, "speed") then
    stage.boosted_speed = speed_with(speeds.base, 1, speeds.own + beacon.bonus)
    stage.beacon = beacon
  end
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
    own = add_productivity(stage, recipe, slots, taken.productivity --[[@as bpgen.Module]]) -- `first_kind` found it
  elseif kind == "efficiency" and efficiency_before_speed() then
    own = add_efficiency(stage, slots, taken.efficiency --[[@as bpgen.Module]]) -- `first_kind` found it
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
