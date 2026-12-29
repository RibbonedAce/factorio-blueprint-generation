-- scripts/generator/game/game_data.lua
-- What the game says of the buildings a blueprint uses: which belts, inserters, poles and machines exist and which the force has unlocked, their
-- speeds, what powers them and where their pipes connect. Part of the generator (scripts/generator.lua).

local config = require("scripts.core.config")
local constants = require("scripts.core.constants")
local planner = require("scripts.planner")
local inputs = require("scripts.layout.inputs.inputs")
local fluid_boxes = require("scripts.generator.game.fluid_boxes")
local parts = require("scripts.generator.parts")
local part_inserters = require("scripts.generator.parts.inserters")
local policies = require("scripts.generator.parts.policies")
local messages = require("scripts.messages")
local messages_outputs = require("scripts.messages.outputs")

local game_data = {}

-- Whether the force can build a building: the game has it, an item places it and the force has unlocked a recipe that makes that item (their names
-- need not be alike). Without a force (nothing is known to be researched) or without a name, nothing can be built.
local can_build = parts.can_build

game_data.can_build = can_build

-- The tier of belts a blueprint is built with: the one the policy of the belts chooses (the best, by default) among the game's tiers (see
-- `parts.belt_tiers`) whose belt, splitter and underground belt the force has all unlocked (the game unlocks them together, which the blueprints
-- assume), and the first, which every blueprint can count on. Nothing is known without a force, which gets the first. A tier is not held to the size
-- or the reach of the first: what a better one needs of the layout is for the planner and the layouts to read from the game. Nil when the game has no
-- tier. `context` says what the blueprint is for (the recipe and the rate asked), for a policy that chooses by it.
---@param force LuaForce|nil
---@return bpgen.BeltTier[]  slowest first
local function usable_belt_tiers(force)
  local tiers = parts.belt_tiers()
  local candidates = {tiers[1]}
  for index = 2, #tiers do
    local tier = tiers[index]
    if can_build(force, tier.belt) and can_build(force, tier.splitter) and can_build(force, tier.underground) then
      candidates[#candidates + 1] = tier
    end
  end
  return candidates
end

-- The tier the policy of the belts chooses among some, which every policy that ranks parts can do (it is optional on `bpgen.Policy`, which the rest share).
---@param candidates bpgen.BeltTier[]
---@param context? table
---@return bpgen.BeltTier|nil
local function choose_belt(candidates, context)
  local choose = assert(policies.of("belt").choose, "generator: the policy of the belts has no choice to make")
  return #candidates > 0 and choose(candidates, context) or nil
end

---@param force LuaForce|nil
---@param context? {recipe_name: string, rate_per_minute: number}
---@return bpgen.BeltTier|nil
local function chosen_belt_tier(force, context)
  return choose_belt(usable_belt_tiers(force), context)
end

-- The tier of belts the policy of the belts chooses for one place of a blueprint that carries `flow` items a minute on one lane: among the tiers the force
-- has whose lane carries that and that are not faster than the blueprint's (a place is never given better belts than the blueprint has), the best by
-- default. Nil when none carries it, and the place keeps the blueprint's. `context` says what the place is for.
---@param job bpgen.Job
---@param flow number  items a minute on the busiest lane
---@param context table  the recipe and rate of the blueprint, the item of the place and where it is
---@return bpgen.BeltTier|nil
function game_data.belt_tier_for(job, flow, context)
  local candidates = {}
  for _, tier in ipairs(usable_belt_tiers(job.force)) do
    if tier.speed <= job.belt_speed and planner.lane_items_per_minute(tier.speed) >= flow - constants.EPSILON then
      candidates[#candidates + 1] = tier
    end
  end
  return choose_belt(candidates, context)
end

-- The name of a part, or nil when the game has none.
---@param part {name: string}|nil
---@return string|nil
local function name_of(part)
  return part and part.name
end

-- The building blocks every column of the blueprint shares, but for the numbers of the pole (see `add_pole_distances`). Each is the one the policy of its
-- area chooses (the best the force has unlocked, by default; see scripts/generator/parts/policies.lua).
---@param force LuaForce|nil  whose research decides the pole and the belts
---@param context? {recipe_name: string, rate_per_minute: number}  what the blueprint is for
---@return bpgen.SharedNames
local function shared_names(force, context)
  local belts, inserters = chosen_belt_tier(force, context) or {}, part_inserters.read(context)
  return {
    belt = belts.belt, inserter = name_of(inserters.plain),
    long_inserter = name_of(inserters.long or inserters.plain), fast_inserter = name_of(inserters.fast), -- a game without a long-handed inserter gets the plain one
    bulk_inserter = name_of(inserters.bulk),
    pole = parts.chosen_or_weakest("pole", force, parts.poles()),
    lamp = parts.chosen("lamp", force, parts.lamps()), panel = parts.chosen("panel", force, parts.panels()),
    pipe = parts.chosen_or_weakest("pipe", force, parts.pipes("pipe")),
    pipe_to_ground = parts.chosen_or_weakest("pipe_to_ground", force, parts.pipes("pipe-to-ground")),
    pump = parts.chosen_or_weakest("pump", force, parts.pumps()),
    pipeline_tiles = config.fluid_pipeline_tiles,
    splitter = belts.splitter, underground = belts.underground,
  } --[[@as bpgen.SharedNames]] -- a game without a belt, an inserter or a pole is refused later, with a message (`all_entities_exist`)
end

-- Tells the names how far their pole powers and how long a wire it holds, as the game says. A game that does not say is
-- a bug, not a case to fall back from: it stops with a message.
---@param names bpgen.SharedNames  whose pole exists
local function add_pole_distances(names)
  local prototype = prototypes.entity[names.pole]
  names.pole_supply_distance = assert(prototype.get_supply_area_distance(), "generator: the game does not give the supply area distance of " .. names.pole)
  local wire_distance = prototype.get_max_wire_distance()
  assert(wire_distance and wire_distance > 0, "generator: the game does not give the wire distance of " .. names.pole) -- 0 for an entity that holds no wire
  names.pole_wire_distance = wire_distance
end

-- Tells the names how far apart the two ends of their underground pipe may be (10 for the base game's, a gap of 9 tiles between), as the game says.
---@param names bpgen.SharedNames  whose underground pipe exists
local function add_pipe_reach(names)
  local reach = prototypes.entity[names.pipe_to_ground].max_underground_distance
  names.pipe_to_ground_reach = assert(reach, "generator: the game does not give how far the underground pipe " .. names.pipe_to_ground .. " reaches")
end

-- Whether the buildings that every blueprint needs exist. The long-handed inserter is
-- not one of them: only recipes with three or more ingredients use it, and a game
-- without one is not refused (it gets the plain inserter for it, speed and stack size). Nor are the fast and the bulk inserter, the
-- splitter and the underground belt: a blueprint takes them only when the force has them. Whether the
-- player has UNLOCKED these recipes is a separate question (see `locked_item` in scripts/generator.lua).
---@param entity_names string[]
---@return boolean
function game_data.all_exist(entity_names)
  for _, entity_name in ipairs(entity_names) do
    if not prototypes.entity[entity_name] then
      return false
    end
  end
  return true
end

---@param names bpgen.SharedNames
---@return boolean
local function all_entities_exist(names)
  local found = names.belt and names.inserter and names.pole and names.pipe and names.pipe_to_ground and names.pump -- the game has such a part, or `parts` found none
  return found and game_data.all_exist({names.belt, names.inserter, names.pole}) or false
end

-- The machine's size in tiles, when it is square (the layout only handles square machines).
---@param machine LuaEntityPrototype
---@return integer|nil
function game_data.square_size(machine)
  if machine.tile_width == machine.tile_height then
    return machine.tile_width
  end
  return nil
end

-- Whether the machine takes a fluid in: one of its fluid boxes is for input. (The layout assumes the connection is in the middle of
-- the side the machine faces, as the assembling machine 2's is.)
---@param machine LuaEntityPrototype
---@return boolean
function game_data.takes_fluid(machine)
  for _, box in ipairs(machine.fluidbox_prototypes) do
    if box.production_type == "input" or box.production_type == "input-output" then
      return true
    end
  end
  return false
end

---@class bpgen.EnergySource  what a machine runs on
---@field kind "electric"|"burner"
---@field fuel_categories string[]  the fuel categories a burner machine accepts, sorted; empty for an electric one

-- What the machine runs on, as plain data, or nil for a source this mod does not
-- handle yet (heat, fluid). A machine has at most one of the two sources the
-- game's prototype exposes here.
---@param machine LuaEntityPrototype
---@return bpgen.EnergySource|nil
function game_data.read_energy_source(machine)
  if machine.electric_energy_source_prototype then
    return {kind = "electric", fuel_categories = {}}
  end
  local burner = machine.burner_prototype
  if burner then
    local categories = {}
    for category in pairs(burner.fuel_categories) do
      categories[#categories + 1] = category
    end
    table.sort(categories)
    return {kind = "burner", fuel_categories = categories}
  end
  return nil
end

-- The names of the items a machine can burn, as a set: the items in any of the
-- fuel categories it accepts. An electric machine, or one with an energy source
-- this mod does not handle, burns nothing. No categories also means no fuel (an
-- empty list of filters would match every item).
---@param energy_source bpgen.EnergySource|nil
---@return table<string, true>
function game_data.burnable_by(energy_source)
  local fuels = {}
  if not energy_source or #energy_source.fuel_categories == 0 then
    return fuels
  end
  local filters = {}
  for _, category in ipairs(energy_source.fuel_categories) do
    filters[#filters + 1] = {filter = "fuel-category", ["fuel-category"] = category}
  end
  for name in pairs(prototypes.get_item_filtered(filters)) do
    fuels[name] = true
  end
  return fuels
end

-- How many of `fuel` a machine burns in a minute of crafting: its energy use divided by what
-- the fuel gives (the burner's effectivity counts too). nil for a machine that burns nothing or
-- when the game does not say. The game gives the energy use in joules per tick (ASSUMED, not
-- checked in game: a stone furnace, 90 kW, burns 1.35 coal a minute).
---@param machine LuaEntityPrototype
---@param fuel string|nil
---@return number|nil
function game_data.read_fuel_use(machine, fuel)
  local burner = machine.burner_prototype
  local item = fuel and prototypes.item[fuel]
  local usage = machine.get_max_energy_usage()
  if not (burner and item and usage and item.fuel_value > 0 and burner.effectivity > 0) then
    return nil
  end
  return 60 * 60 * usage / (item.fuel_value * burner.effectivity)
end

-- What the planner counts of one kind of inserter: how fast it swings and how many items one swing moves, and what the layout counts of it:
-- whether it can be set to take some items only.
---@class bpgen.InserterData
---@field rotation_speed number  the turns it makes a tick
---@field stack_size integer  the items its hand holds: one, the bonus built into the inserter and the force's inserter capacity bonus
---@field filters integer  how many items it can be set to take (5 for every inserter of the base game and Space Age; 0 would be an inserter that takes whatever it finds)

-- The capacity bonus of the force that counts for an inserter: the force keeps one for the bulk inserters (the prototypes
-- that say they are) and another for the rest.
---@param name string  the inserter's prototype name
---@param prototype LuaEntityPrototype
---@param force LuaForce
---@return number
local function force_capacity_bonus(name, prototype, force)
  local bulk = prototype.bulk
  assert(bulk ~= nil, "generator: the game does not say whether " .. name .. " is a bulk inserter")
  if bulk then
    return (assert(force.bulk_inserter_capacity_bonus, "generator: the game does not give the bulk inserter capacity bonus of the force"))
  end
  return (assert(force.inserter_stack_size_bonus, "generator: the game does not give the inserter capacity bonus of the force"))
end

-- How many items the force's research adds to what one swing of an inserter moves: its capacity bonus for that kind of
-- inserter, which the inserter takes unless its prototype leaves it out. Nothing is researched without a force. The game
-- may give the bonus as a number that has a fraction, and a swing moves whole items.
---@param name string  the inserter's prototype name
---@param prototype LuaEntityPrototype
---@param force LuaForce|nil
---@return integer
local function researched_stack_bonus(name, prototype, force)
  local takes_research = prototype.uses_inserter_stack_size_bonus
  assert(takes_research ~= nil, "generator: the game does not say whether " .. name .. " takes the inserter capacity bonus")
  if not (force and takes_research) then
    return 0
  end
  return math.floor(force_capacity_bonus(name, prototype, force))
end

-- What the planner counts of an inserter, or nil when the game does not say how fast it swings (it is no inserter). One swing
-- moves one item, the bonus built into the prototype, and the research of the force (see `researched_stack_bonus`).
---@param name string  the inserter's prototype name
---@param force LuaForce|nil
---@return bpgen.InserterData|nil
local function read_inserter(name, force)
  local prototype = prototypes.entity[name]
  local rotation_speed = prototype.get_inserter_rotation_speed()
  if not rotation_speed then
    return nil
  end
  local built_in = assert(prototype.inserter_stack_size_bonus, "generator: the game does not give the stack size bonus of " .. name)
  local filters = assert(prototype.filter_count, "generator: the game does not give the number of filters of " .. name)
  return {rotation_speed = rotation_speed, stack_size = 1 + built_in + researched_stack_bonus(name, prototype, force), filters = filters}
end

-- A faster inserter (the fast or the bulk one) when the blueprint may use it: the force has unlocked its recipe (nothing is
-- known without a force) and the game has the building and says how fast it swings. Nil otherwise: the blueprint then does
-- without it.
---@param name string|nil  its prototype name
---@param force LuaForce|nil
---@return bpgen.InserterData|nil
local function read_unlocked_inserter(name, force)
  if not can_build(force, name) then
    return nil
  end
  return read_inserter(name --[[@as string]], force)
end

-- How far the pole powers (2.5 tiles for a small pole) if the blueprint gets lamps: the force has unlocked the small
-- lamp (nothing is known without a force) and the game has it. Nil otherwise: the blueprint then has no lamps, as it
-- never had.
---@param names bpgen.SharedNames  with the numbers of its pole
---@param force LuaForce|nil
---@return number|nil
local function lamp_distance(names, force)
  if not can_build(force, names.lamp) then
    return nil
  end
  return names.pole_supply_distance
end

-- Whether the belts the player brings in get a display panel with their item: the blueprint has such belts (the design that
-- brings in one belt of each material), the force has unlocked the display panel (nothing is known without a force) and the
-- game has it. Otherwise the blueprint has no panels, as it never had.
---@param names bpgen.SharedNames
---@param force LuaForce|nil
---@param input_design boolean  the blueprint takes the design that brings in one belt of each material
---@return boolean
local function wants_labels(names, force, input_design)
  return input_design and can_build(force, names.panel)
end

-- What the design that brings in one belt of each material is asked for, or nil when the blueprint is
-- to take the original design, which needs neither building: the force has to have researched the splitter
-- and the underground belt (nothing is known without a force), and the underground belt has to span
-- enough tiles for the hops under the belts of the design.
---@param names bpgen.SharedNames
---@param belt_speed number
---@param force LuaForce|nil
---@return bpgen.InputOptions|nil
local function input_options(names, belt_speed, force)
  if not (can_build(force, names.splitter) and can_build(force, names.underground)) then
    return nil
  end
  local reach = prototypes.entity[names.underground].max_underground_distance
  if not (reach and reach >= inputs.MIN_REACH) then
    return nil
  end
  return {lane_items_per_minute = planner.lane_items_per_minute(belt_speed), underground_reach = reach}
end

-- The speed of the belt and the inserters the layout uses, or nil when the belt or the plain
-- inserter is missing from the game. `belt_speed` is nil unless the entity really is a transport
-- belt, and the inserters are nil unless they really are inserters. A game without a long-handed
-- inserter gets the plain inserter for it.
---@param names bpgen.SharedNames
---@param force LuaForce|nil  whose research decides how many items an inserter moves in a swing
---@return number|nil belt_speed
---@return bpgen.InserterData|nil inserter
---@return bpgen.InserterData|nil long_inserter
local function read_speeds(names, force)
  if not all_entities_exist(names) then
    return nil
  end
  local inserter = read_inserter(names.inserter, force)
  local long_name = names.long_inserter
  local long = long_name and prototypes.entity[long_name] and read_inserter(long_name, force)
  return prototypes.entity[names.belt].belt_speed, inserter, long or inserter
end

---@class bpgen.RowContext  what a policy is told of the row of the tree a part is chosen for
---@field item_name? string  the item the row makes
---@field recipe_name? string  the recipe of the row
---@field machine? string  the machine of the row
---@field leftover? boolean  whether the row's machines take no productivity modules (they make only a leftover)
---@field depth integer  how far the row is from the final product: 0 for the step of the recipe picked, 1 for the steps that make what it takes, and so on down (see `module_tiers`)

-- What the policies are told of a row of the tree: the item it makes, its recipe and machine, whether its machines take no productivity modules, and how far
-- it is from the final product.
---@param row {item: string, recipe: {name?: string}, machine: string}  the step of the row
---@param leftover boolean|nil
---@param depth integer
---@return bpgen.RowContext
function game_data.row_context(row, leftover, depth)
  return {item_name = row.item, recipe_name = row.recipe.name, machine = row.machine, leftover = leftover, depth = depth}
end

---@class bpgen.RowInserters  the inserters of one row of the tree, which the policy of the inserters chose for that row
---@field names {inserter: string, long_inserter: string, fast_inserter: string|nil, bulk_inserter: string|nil}
---@field plain bpgen.InserterData
---@field long bpgen.InserterData  the plain inserter's when the game has no long-handed one
---@field fast? bpgen.InserterData  nil when the force has not unlocked a fast inserter
---@field bulk? bpgen.InserterData  nil when the force has not unlocked a bulk inserter

-- The inserters the policy of the inserters chooses for a row of the tree, with what the force's research makes of each (the same as `read_speeds` and
-- `add_unlocked` read for the whole blueprint). Nil when the game has no plain inserter: the row then takes the blueprint's, which `read_buildings`
-- refuses with its message.
---@param force LuaForce|nil
---@param context bpgen.RowContext  the row
---@return bpgen.RowInserters|nil
function game_data.row_inserters(force, context)
  local roles = part_inserters.read(context)
  local names = {
    inserter = name_of(roles.plain), long_inserter = name_of(roles.long or roles.plain), fast_inserter = name_of(roles.fast), bulk_inserter = name_of(roles.bulk),
  }
  local plain = names.inserter and read_inserter(names.inserter, force)
  if not plain then
    return nil
  end
  local long = read_inserter(names.long_inserter --[[@as string]], force)
  return {
    names = names, plain = plain, long = long or plain,
    fast = read_unlocked_inserter(names.fast_inserter, force), bulk = read_unlocked_inserter(names.bulk_inserter, force),
  } --[[@as bpgen.RowInserters]] -- the names of the plain and the long inserter exist: the plain one was read, and the long one falls back to it
end

-- The chest (see `parts.chests`) that the policy of the chests chooses for an item that goes into chests among those the force has unlocked and the game
-- has (the best, by default), or nil: none without a force, or none the policy chooses for that item. The policy is told the item that goes in, and the
-- product and the rate of the blueprint.
---@param job bpgen.Job
---@param item_name string  what goes into the chest: the barrels of a recipe that empties one, what an oil blueprint leaves over, the excess of the centrifuges
---@return string|nil
function game_data.chest_for(job, item_name)
  local context = {item_name = item_name, product_name = job.item_name, rate_per_minute = job.rate_per_minute}
  return parts.chosen("chest", job.force, parts.chests(), context)
end

-- Whether a blueprint of the job has an item on a belt of product at its end: a recipe that makes an item, in machines that give it to inserters (not the rocket
-- silo, which keeps what it makes) and that makes no fluid besides it.
---@param job bpgen.Job
---@return boolean
local function has_belt_of_product(job)
  return job.kind ~= "fluid_row" and job.root.fixed_recipe == nil and job.root.output_item == nil and prototypes.item[job.item_name] ~= nil
end

-- The chest the player picked for the product (see `policies.product_chest`), as the name of the entity its item places, for a blueprint that has a belt of
-- product to end in it; nil and no message when the player picked none or the blueprint has none (a fluid is no item, and the rocket silo keeps what it makes).
-- Nil and the message for the player when the item is not a chest the force can build, or one of more than a tile.
---@param job bpgen.Job  with the force it is for
---@return string|nil entity_name
---@return LocalisedString|nil problem
function game_data.product_chest_of(job)
  local item = policies.of("product_chest").item
  if not item or not has_belt_of_product(job) then
    return nil, nil
  end
  local entity = assert(prototypes.item[item], "generator: the game has no item " .. item .. ", which the player picked for the chest").place_result
  if not entity or entity.tile_width ~= 1 or entity.tile_height ~= 1 then
    return nil, messages_outputs.product_chest_size(item)
  end
  if not can_build(job.force, entity.name) then
    return nil, messages_outputs.product_chest_locked(item)
  end
  return entity.name, nil
end

-- Whether the product of a blueprint of the job is a fluid, which leaves by a pipe: the recipe makes a fluid (the oils, the acid, the lubricant, the gas) or gives
-- one back besides the barrels it empties.
---@param job bpgen.Job
---@return boolean
local function has_pipe_of_product(job)
  return prototypes.item[job.item_name] == nil and prototypes.fluid[job.item_name] ~= nil
end

-- The entity as a tank the layout can put at the end of a pipe: a square one with one fluid box, whose connections are outside its body. Nil for any other.
---@param entity LuaEntityPrototype
---@return bpgen.OutputTank|nil
local function tank_of(entity)
  local size = game_data.square_size(entity)
  if not size or #entity.fluidbox_prototypes ~= 1 then
    return nil
  end
  local box = assert(fluid_boxes.read(entity, size)[1], "generator: the storage tank " .. entity.name .. " has no fluid box")
  return {name = entity.name, size = size, connections = box.tiles}
end

-- The storage tank the player picked for the fluid (see `policies.product_tank`): what its entity is, the tiles on a side it covers and the tiles of its pipe
-- connections as it faces north, for a blueprint whose product leaves by a pipe. Nil and no message when the player picked none or the product is no fluid; nil
-- and the message for the player when the item places no square entity with the connections of a storage tank, or the force cannot build it.
---@param job bpgen.Job  with the force it is for
---@return bpgen.OutputTank|nil
---@return LocalisedString|nil problem
function game_data.product_tank_of(job)
  local item = policies.of("product_tank").item
  if not item or not has_pipe_of_product(job) then
    return nil, nil
  end
  local entity = assert(prototypes.item[item], "generator: the game has no item " .. item .. ", which the player picked for the tank").place_result
  local tank = entity and tank_of(entity)
  if not (entity and tank) then
    return nil, messages_outputs.product_tank_shape(item)
  end
  if not can_build(job.force, entity.name) then
    return nil, messages_outputs.product_tank_locked(item)
  end
  return tank, nil
end

-- Adds to a job what the force has unlocked: the fast and the bulk inserter, the lamp, the design with one belt of each
-- material and the display panel for its belts, and whether it can build the splitter and the underground belt. The job keeps the force, which the chest
-- for an item is chosen from (`game_data.chest_for`).
---@param job bpgen.Job  with what the game says
---@param force LuaForce|nil
---@return bpgen.Job
function game_data.add_unlocked(job, force)
  local names = job.names
  job.fast_inserter = read_unlocked_inserter(names.fast_inserter, force)
  job.bulk_inserter = read_unlocked_inserter(names.bulk_inserter, force)
  job.can_split_belts = can_build(force, names.splitter) and can_build(force, names.underground)
  job.force = force
  job.lamp_supply_distance = lamp_distance(names, force)
  job.input_options = input_options(names, job.belt_speed, force)
  job.labels = wants_labels(names, force, job.input_options ~= nil)
  job.row_labels = wants_labels(names, force, true)
  return job
end

-- The names of the buildings and the speeds of the belt and the inserters that every blueprint uses (the start of a job), or nil and
-- the message for the player when the game lacks one.
---@param force LuaForce|nil
---@param context? {recipe_name: string, rate_per_minute: number}  what the blueprint is for, which a policy may choose the parts by
---@return table|nil job_part
---@return LocalisedString|nil error_message
function game_data.read_buildings(force, context)
  local names = shared_names(force, context)
  local belt_speed, inserter, long_inserter = read_speeds(names, force)
  if not (belt_speed and inserter and long_inserter) then
    return nil, messages.missing_prototype()
  end
  add_pole_distances(names)
  add_pipe_reach(names)
  return {names = names, belt_speed = belt_speed, inserter = inserter, long_inserter = long_inserter}
end

-- What one inserter of each tier the force has moves a minute, from the belts it takes from and drops on.
---@param inserters table<bpgen.InserterTier, bpgen.InserterData|nil>
---@param belt_speed number
---@return bpgen.InserterRates
function game_data.rates_of(inserters, belt_speed)
  local rates = {}
  for tier, inserter in pairs(inserters) do
    rates[tier] = planner.inserter_items_per_minute(inserter.rotation_speed, inserter.stack_size, belt_speed)
  end
  return rates
end

-- The inserter of those the force has that moves the most items a minute, by its tier and what it moves (the plain inserter is always there).
---@param job bpgen.Job
---@return {tier: bpgen.InserterTier, rate: number}
function game_data.best_inserter_of(job)
  local inserters = {plain = job.inserter, fast = job.fast_inserter, bulk = job.bulk_inserter}
  ---@type {tier: bpgen.InserterTier, rate: number}|nil
  local best
  for _, tier in ipairs({"plain", "fast", "bulk"}) do
    local inserter = inserters[tier]
    if inserter then
      local rate = planner.inserter_items_per_minute(inserter.rotation_speed, inserter.stack_size, job.belt_speed)
      if not best or rate > best.rate then
        best = {tier = tier, rate = rate}
      end
    end
  end
  return (assert(best, "generator: the game has no inserter"))
end

-- The inserter that takes an item off the end of a belt into a chest: the best one the force has. Nil without a chest for the item: the belt then ends
-- open.
---@param job bpgen.Job
---@param item_name string  what goes into the chest
---@return {tier: bpgen.InserterTier, rate: number}|nil
function game_data.unloader_of(job, item_name)
  if not game_data.chest_for(job, item_name) then
    return nil
  end
  return game_data.best_inserter_of(job)
end

-- The pipe connections of the machine of a step, as the game gives them (see scripts/generator/game/fluid_boxes.lua).
---@param stage bpgen.StageData  its machine is square
---@return bpgen.FluidBox[]
function game_data.fluid_boxes_of(stage)
  return fluid_boxes.read(prototypes.entity[stage.machine], stage.machine_size --[[@as integer]])
end

return game_data
