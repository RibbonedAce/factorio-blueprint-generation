-- scripts/generator/stage_checks.lua
-- Why a step of a recipe on belts cannot be built, and how many belts and inserters a step can take: its fuel, its items and its fluid against what
-- the buildings and the force allow. Part of the generator (scripts/generator.lua).

local constants = require("scripts.core.constants")
local chain = require("scripts.planner.chain")
local layout = require("scripts.layout")
local split_belts = require("scripts.layout.split_belts")
local input_side = require("scripts.layout.input_side")
local messages = require("scripts.messages")
local game_data = require("scripts.generator.game.game_data")
local recipe_choices = require("scripts.generator.recipes.choices")

local stage_checks = {}

-- How many ingredients one input belt carries: two, one on each lane. A step with more takes them from more belts: two
-- reached by long-handed inserters, or two or three woven.
local LANES_PER_BELT = constants.LANES_PER_BELT

-- How many belts a step whose machines take a fluid takes from, at most: the two woven belts that have room beside the pipe of its
-- machines (see scripts/layout.lua), so four items.
local FLUID_BELTS = 2
local MOST_FLUID_ITEMS = FLUID_BELTS * LANES_PER_BELT

-- Whether the fuel the config sets for a machine suits it: an electric
-- machine takes none, and a burner machine needs one it can burn.
---@param fuel string|nil
---@param energy_source bpgen.EnergySource
---@param burnable table<string, true>  the items the machine can burn
---@return boolean
local function suits_machine(fuel, energy_source, burnable)
  if energy_source.kind == "electric" then
    return fuel == nil
  end
  return fuel ~= nil and burnable[fuel] == true
end

-- The reason a step that is fed by other steps cannot burn fuel, as a message for the player, or nil. Its fuel rides the
-- lane the product of the step before it leaves free, so it can eat only that one product; and only the design that
-- brings in one belt of each material brings the fuel.
---@param stage bpgen.StageData
---@param has_inputs boolean  whether that design is available
---@return LocalisedString|nil
local function fuel_problem(stage, has_inputs)
  if #stage.suppliers == 0 or not stage.fuel then
    return nil
  end
  if #stage.suppliers ~= 1 or #stage.recipe.ingredients ~= 1 or chain.input_count(stage.suppliers[1]) > 1 then
    return messages.chain_fuel(stage.item)
  end
  if not has_inputs then
    return messages.fuel_needs_inputs(stage.item)
  end
  return nil
end

-- Whether the blueprint can weave input belts for a step that takes from more than one belt (see scripts/layout/weave.lua): it is
-- of the design that brings in one belt of each material, whose splitters and underground belts the weave is made of, the
-- underground belt spans the longest hop of the weave, and the pole of the blueprint reaches the inserters beside two belts.
-- Without that a step takes its second belt with long-handed inserters, which every game has from the start.
---@param job bpgen.Job
---@return boolean
function stage_checks.can_weave(job)
  return job.input_options ~= nil and job.input_options.underground_reach >= layout.WEAVE_REACH
    and layout.most_woven_belts(layout.pole_reach(job.names.pole_supply_distance)) >= 2
end

-- Whether the layout can draw the product of a step's machines on two belts (scripts/layout/split_belts.lua): the design with one belt of each
-- material, whose underground belt the two need, machines of 3 x 3, a pole that reaches three rows, and a product that leaves the
-- blueprint, which the item of a part does not (`bpgen.Job.one_product_belt`).
---@param job bpgen.Job
---@param machine_size integer
---@return boolean
function stage_checks.can_split_output(job, machine_size)
  local options = job.input_options
  if options == nil or job.one_product_belt or machine_size ~= constants.WINDING_MACHINE_SIZE then
    return false
  end
  return options.underground_reach >= split_belts.UNDERGROUND_REACH and layout.pole_reach(job.names.pole_supply_distance) >= split_belts.POLE_REACH
end

-- How many input belts a step of the blueprint takes from, at most: woven belts where the blueprint can weave them, as many
-- as its pole serves (see `layout.most_input_belts`: three need the medium pole, and with it a fourth belt between the machines, which only a
-- step of more than six ingredients takes), else two, the second reached by long-handed inserters over the first.
---@param job bpgen.Job
---@return integer
function stage_checks.most_input_belts(job)
  if stage_checks.can_weave(job) then
    return layout.most_input_belts(layout.pole_reach(job.names.pole_supply_distance))
  end
  return layout.LONG_HANDED_BELTS
end

-- The reason a step with more ingredients than `belts` belts carry (two each, one on each lane) cannot be built, as a message
-- for the player, or nil: it needs woven belts, which the blueprint has to be able to weave.
---@param stage bpgen.StageData
---@param belts integer  the most belts the blueprint takes from (see `most_input_belts`)
---@return LocalisedString|nil
local function belts_problem(stage, belts)
  if #stage.suppliers == 0 or #stage.recipe.ingredients <= belts * LANES_PER_BELT then
    return nil
  end
  return messages.belts_need_weave(stage.item)
end

-- The rows of the connections of what a machine takes, as it faces west (see `input_side.connection_rows`), or nil for a machine that takes
-- no fluid or has them where the layout draws no pipes.
---@param stage bpgen.StageData
---@return integer[]|nil
function stage_checks.fluid_connections_of(stage)
  local size = stage.machine_size
  if not (stage.fluid_input and size) then
    return nil
  end
  return input_side.connection_rows(game_data.fluid_boxes_of(stage), size)
end

-- How many input belts a step that takes a fluid has, at most, and how many inserters its machines get on them: the rows its pipe
-- connections leave, from one belt, or, with the weave, one on each of two belts (a machine with one free row has one belt). Nil for a
-- machine the pipes are not drawn for.
---@param stage bpgen.StageData
---@param weaves boolean  whether the blueprint weaves belts (see `can_weave`)
---@return integer|nil slots
---@return integer|nil most_woven
---@return integer|nil most_belts
function stage_checks.fluid_slots(stage, weaves)
  local connections = stage_checks.fluid_connections_of(stage)
  local slots = connections and layout.max_fluid_inserters(stage.machine_size --[[@as integer]], connections)
  if not slots then
    return nil
  end
  local two_belts = weaves and slots >= FLUID_BELTS
  return slots, two_belts and slots or nil, two_belts and FLUID_BELTS or 1
end

-- Whether the machine and the recipe of a step that takes a fluid are what the layout draws pipes for: one fluid, a machine with a fluid
-- input of the size it draws them for, whose connections it can place, and no more items than its belts carry (four on two woven belts, two
-- on one: a machine whose connections leave one free row has one belt).
---@param stage bpgen.StageData
---@return boolean
local function is_built_with_fluid(stage)
  local slots, _, most_belts = stage_checks.fluid_slots(stage, true)
  return #stage.recipe.fluids == 1 and slots ~= nil and #stage.recipe.ingredients <= (most_belts --[[@as integer]]) * LANES_PER_BELT
end

-- The reason the belts and the pipes of a step that takes a fluid cannot be built, as a message for the player, or nil: more
-- than two items need woven belts, which the blueprint has to be able to weave, and the pipes need the game's pipes and pump.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return LocalisedString|nil
local function fluid_buildings_problem(job, stage)
  if #stage.recipe.ingredients > LANES_PER_BELT and not stage_checks.can_weave(job) then
    return messages.fluid_needs_weave(stage.item)
  end
  if not game_data.all_exist({job.names.pipe, job.names.pipe_to_ground, job.names.pump}) then
    return messages.missing_prototype()
  end
  return nil
end

-- The reason a step that takes a fluid cannot be built, as a message for the player, or nil. The pipes come to a column of their own (a
-- step that takes a fluid and something from another step starts a final column, with room for the pipes beside its belt; the column of a
-- step fed raw items only is the first of a chain, whose pipes have no pump to come from); the step needs a machine, and a recipe, that
-- the pipes are drawn for (see `is_built_with_fluid`).
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return LocalisedString|nil
local function fluid_problem(job, stage)
  if #stage.recipe.fluids == 0 then
    return nil
  end
  local unmade = recipe_choices.unobtainable_fluid(stage.recipe.fluids)
  if unmade then
    return messages.chain_problem("no-recipe", unmade)
  end
  if chain.input_count(stage) < 1 then
    return messages.fluid_single_input(stage.item)
  end
  if not is_built_with_fluid(stage) then
    return messages.fluid_unsupported(stage.item)
  end
  return fluid_buildings_problem(job, stage)
end

-- The tiles of the connections of what a machine gives, from the top-left tile of the machine as it faces north.
---@param stage bpgen.StageData
---@return {x: integer, y: integer}[]
local function output_tiles(stage)
  local tiles = {}
  for _, box in ipairs(game_data.fluid_boxes_of(stage)) do
    if box.production_type == "output" then
      for _, tile in ipairs(box.tiles) do
        tiles[#tiles + 1] = tile
      end
    end
  end
  return tiles
end

-- The row from the top of a machine of `size` tiles of a connection tile when the machine faces west, or nil when the tile is not below the machine as it
-- faces north (which is the east side of it when it faces west).
---@param tile {x: integer, y: integer}
---@param size integer
---@return integer|nil
local function east_row_of(tile, size)
  if tile.y ~= size or tile.x < 0 or tile.x >= size then
    return nil
  end
  return size - 1 - tile.x
end

-- The rows from the top of a machine of the connections of what it gives, as it faces west, when the step has a fluid for a product (see
-- `bpgen.StageData.output_item`): the connections of its fluid boxes that give, which have to be on the side that is opposite to the one that takes
-- (the south side as it faces north), once each, from the top. Nil when the machine has none, or has one elsewhere.
---@param stage bpgen.StageData
---@return integer[]|nil
function stage_checks.fluid_output_rows_of(stage)
  local size = assert(stage.machine_size, "generator: the machine of a step that gives a fluid has a size")
  local seen, rows = {}, {}
  for _, tile in ipairs(output_tiles(stage)) do
    local row = east_row_of(tile, size)
    if not row then
      return nil
    end
    if not seen[row] then
      seen[row], rows[#rows + 1] = true, row
    end
  end
  table.sort(rows)
  return #rows > 0 and rows or nil
end

-- The reason a step that gives a fluid besides an item on its belt (see `bpgen.StageData.output_item`) cannot be built, as a message for the player,
-- or nil: its machine is a 3 x 3 machine whose connections of what it gives the layout draws pipes for, the game has the pipes, and the force has a
-- chest for the item.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return LocalisedString|nil
local function fluid_output_problem(job, stage)
  if not stage.output_item then
    return nil
  end
  if stage.machine_size ~= constants.WINDING_MACHINE_SIZE or not stage_checks.fluid_output_rows_of(stage) then
    return messages.fluid_output_unsupported(stage.item)
  end
  if not game_data.all_exist({job.names.pipe, job.names.pipe_to_ground}) then
    return messages.missing_prototype()
  end
  return not game_data.chest_for(job, stage.output_item) and messages.fluid_output_chest(stage.item) or nil
end

-- How many output inserters the machines of a step get, at most: the layout's most for their size, none for machines that keep what they make (the
-- rocket silo, whose rocket parts go into the rocket: a machine that makes only one recipe, `bpgen.StageData.fixed_recipe`), which have no output side and no product belt, and one for machines
-- that give a fluid besides the item (the middle row of their output side is the pipe's, so the one inserter stands in the top or the bottom row).
---@param stage bpgen.StageData
---@param machine_size integer
---@param job? bpgen.Job  whose poles the machines' inserters can be wired by (see `stage_checks.pole_reach_of`)
---@return integer
function stage_checks.max_output_inserters(stage, machine_size, job)
  if stage.fixed_recipe then
    return 0
  end
  return stage.output_item and 1 or layout.max_output_inserters(machine_size, job and stage_checks.pole_reach_of(job))
end

-- What the poles of the blueprint reach, for the layout's most inserters to a side (`layout.max_input_inserters`): nil when the game gives no wire distance.
---@param job bpgen.Job
---@return bpgen.PoleReach|nil
function stage_checks.pole_reach_of(job)
  local wire = job.names.pole_wire_distance
  return wire and {reach = layout.pole_reach(job.names.pole_supply_distance), wire = wire} or nil
end

-- The reason the recipe of a step cannot be built with what the blueprint has, as a message for the player, or nil: the fuel it
-- burns, the fluid it takes and the belts that carry its ingredients.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return LocalisedString|nil
local function recipe_problem(job, stage)
  return fuel_problem(stage, job.input_options ~= nil) or fluid_problem(job, stage) or belts_problem(stage, stage_checks.most_input_belts(job))
end

-- The reason this step's machine cannot be built with, as a message for the player, or nil.
---@param job bpgen.Job
---@param stage bpgen.StageData
---@return LocalisedString|nil
function stage_checks.stage_problem(job, stage)
  local size = stage.machine_size
  if not size or not layout.supports_machine_size(size) then
    return messages.unsupported_machine()
  end
  local energy_source = stage.energy_source
  if not energy_source then
    return messages.unsupported_energy()
  end
  local problem = recipe_problem(job, stage) or fluid_output_problem(job, stage)
  if problem then
    return problem
  end
  if not suits_machine(stage.fuel, energy_source, stage.fuels) then
    return messages.fuel_mismatch(prototypes.entity[stage.machine].localised_name)
  end
  return nil
end

return stage_checks
