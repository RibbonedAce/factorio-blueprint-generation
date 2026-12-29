-- scripts/generator/game/steam_data.lua
-- What the game says of the boiler that makes the steam a recipe takes (coal liquefaction): which boiler the force builds (found in the game, see
-- scripts/generator/parts/boilers.lua), what it burns, how much steam it makes a minute and how much fuel that takes, the fluid it takes in, and
-- whether its size and pipe connections are those scripts/layout/oil/liquefaction.lua draws. Part of the generator (scripts/generator.lua).

local liquefaction = require("scripts.layout.oil.liquefaction")
local fluid_boxes = require("scripts.generator.game.fluid_boxes")
local game_data = require("scripts.generator.game.game_data")
local parts = require("scripts.generator.parts")
local part_boilers = require("scripts.generator.parts.boilers")
local part_fuels = require("scripts.generator.parts.fuels")
local messages = require("scripts.messages")

local steam_data = {}

local TICKS_PER_MINUTE = 60 * 60

-- The boiler that makes a fluid a recipe takes, as the game says.
---@class bpgen.BoilerData
---@field machine string  prototype name of the boiler
---@field fluid string  what it makes (steam)
---@field water string  what it takes: the fluid its first fluid box is for
---@field fuel string  the item it burns: the best raw fuel of its fuel categories
---@field per_minute number  how much steam one boiler makes a minute at full load
---@field fuel_per_unit number  how many of `fuel` a boiler burns for each unit of steam it makes
---@field fits boolean  whether its size and pipe connections are those the layout draws

-- The fluid a boiler takes in: the one its first fluid box lets in, as the game says. The prototype of the fluid, which has the
-- temperature the boiler heats it from.
---@param boiler LuaEntityPrototype
---@return LuaFluidPrototype
local function water_of(boiler)
  local box = boiler.fluidbox_prototypes[1]
  return (assert(box and box.filter, "generator: the game does not give the fluid that the first fluid box of " .. boiler.name .. " takes"))
end

-- How many units of steam a boiler makes in a minute at full load: its energy use, in joules a tick, heats that many units of steam from the
-- temperature of the water to the boiler's own, a unit of steam taking its heat capacity for each degree. A boiler makes one unit of steam
-- for each unit of water it takes.
---@param boiler LuaEntityPrototype
---@param steam LuaFluidPrototype
---@param water LuaFluidPrototype
---@return number
local function steam_per_minute(boiler, steam, water)
  local name = boiler.name
  local usage = assert(boiler.get_max_energy_usage(), "generator: the game does not give the energy use of " .. name)
  local target = assert(boiler.target_temperature, "generator: the game does not give the target temperature of " .. name)
  local degrees = target - assert(water.default_temperature, "generator: the game does not give the temperature of " .. water.name)
  local capacity = assert(steam.heat_capacity, "generator: the game does not give the heat capacity of " .. steam.name)
  assert(degrees > 0 and capacity > 0, "generator: the boiler " .. name .. " does not heat " .. water.name .. " into " .. steam.name)
  return TICKS_PER_MINUTE * usage / (capacity * degrees)
end

-- Whether the boiler is the size and has the pipe connections the layout draws, and its second box is for the steam.
---@param boiler LuaEntityPrototype
---@param fluid_name string  the steam
---@return boolean
local function fits(boiler, fluid_name)
  local output = boiler.fluidbox_prototypes[2]
  local makes_steam = output ~= nil and output.filter ~= nil and output.filter.name == fluid_name
  return makes_steam and liquefaction.fits(boiler.tile_width, boiler.tile_height, fluid_boxes.read(boiler, boiler.tile_width, boiler.tile_height))
end

-- What a recipe allows of the temperature of a fluid it takes, as `part_boilers.making` asks for it.
---@param fluid bpgen.RecipeItem  an ingredient of a recipe that is a fluid
---@return bpgen.TemperatureLimits
function steam_data.limits_of(fluid)
  return {minimum = fluid.minimum_temperature, maximum = fluid.maximum_temperature}
end

-- The boiler that makes `fluid_name`, the best one the force has unlocked of those that make it at a temperature the recipe allows (else the
-- weakest). Nil and the message for the player when the game lacks the boiler or the fluid, or the boiler burns no raw item.
---@param fluid_name string  a fluid of a recipe that boilers make
---@param force LuaForce|nil
---@param limits bpgen.TemperatureLimits  what the recipe allows of the fluid's temperature
---@return bpgen.BoilerData|nil
---@return LocalisedString|nil error_message
function steam_data.read(fluid_name, force, limits)
  local machine = assert(parts.chosen_or_weakest("boiler", force, part_boilers.making(fluid_name, limits), {fluid_name = fluid_name}), "generator: no boiler makes " .. fluid_name)
  local boiler, steam = prototypes.entity[machine], prototypes.fluid[fluid_name]
  if not (boiler and steam) then
    return nil, messages.missing_prototype()
  end
  local source = game_data.read_energy_source(boiler)
  local fuel = source and part_fuels.best_raw(source.fuel_categories)
  if not fuel then
    return nil, messages.fuel_mismatch(boiler.localised_name)
  end
  local water = water_of(boiler)
  local per_minute = steam_per_minute(boiler, steam, water)
  local fuel_use = assert(game_data.read_fuel_use(boiler, fuel), "generator: the game does not say how much " .. fuel .. " the boiler " .. machine .. " burns")
  return {
    machine = machine, fluid = fluid_name, water = water.name, fuel = fuel, per_minute = per_minute, fuel_per_unit = fuel_use / per_minute,
    fits = fits(boiler, fluid_name),
  }
end

return steam_data
