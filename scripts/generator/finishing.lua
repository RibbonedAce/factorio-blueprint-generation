-- scripts/generator/finishing.lua
-- The finishing touches of a blueprint that is laid out: the display panels beside what comes in at the top left corner and the lamps, when the
-- job asks for them (see scripts/layout/finishing/labels.lua and scripts/layout/finishing/lights.lua). Pure, like scripts/generator/accounting.lua: it reads the names and the wishes of the
-- job and moves nothing.

local belt_names = require("scripts.generator.belts.names")
local constants = require("scripts.core.constants")
local inputs = require("scripts.layout.inputs.inputs")
local labels = require("scripts.layout.finishing.labels")
local lights = require("scripts.layout.finishing.lights")
local planner = require("scripts.planner")
local product_chest = require("scripts.generator.output.product_chest")
local product_tank = require("scripts.generator.output.product_tank")
local shared_names = require("scripts.core.shared_names")

local finishing = {}

-- The inserters that can take the product off a belt into the chest, the slowest first, each with what one moves a minute from a belt of the blueprint: the plain
-- inserter, then the fast and the bulk one when the force has them and each moves more than the one before it.
---@param job bpgen.Job
---@return {name: string, per_minute: number}[]
local function chest_inserters(job)
  local found = {}
  ---@type number
  local slowest = 0
  for _, entry in ipairs({{job.names.inserter, job.inserter}, {job.names.fast_inserter, job.fast_inserter}, {job.names.bulk_inserter, job.bulk_inserter}}) do
    local name, inserter = entry[1], entry[2]
    local per_minute = name and inserter and planner.inserter_items_per_minute(inserter.rotation_speed, inserter.stack_size, job.belt_speed)
    if per_minute and per_minute > slowest then
      found[#found + 1] = {name = name, per_minute = per_minute}
      slowest = per_minute
    end
  end
  return found
end

-- Puts the product into the chest the player picked, when the job has one (see scripts/generator/output/product_chest.lua): in place of the open end of the belt of
-- product, which is why it comes before the labels and the lamps, which keep clear of what stands there. When the inserters at the chest move less than the
-- blueprint makes, the job's chest says so (`bpgen.Job.output_chest`), for the generator to warn of.
---@param job bpgen.Job
---@param entities bpgen.Entity[]
---@param sizes table<string, integer|bpgen.MachineTiles>  the tiles on a side of each machine, by name
---@param rate number  of the product a minute
function finishing.add_product_chest(job, entities, sizes, rate)
  local chest = job.output_chest
  if not chest then
    return
  end
  local added = product_chest.add(entities, {
    chest = chest.name, names = job.names, rate = rate, inserters = chest_inserters(job),
    pole = job.names.pole, pole_wire_distance = job.names.pole_wire_distance,
    size_of = function(entity) return inputs.footprint(entity, job.names, sizes) end,
  })
  if added and added.capacity and added.capacity < rate - constants.EPSILON then
    chest.capacity = added.capacity
  end
end

-- Puts the fluid the blueprint makes into the storage tank the player picked, when the job has one (see scripts/generator/output/product_tank.lua): at the open end of the
-- pipe the fluid leaves by, before the labels and the lamps, which keep clear of what stands there.
---@param job bpgen.Job
---@param entities bpgen.Entity[]
---@param sizes table<string, integer|bpgen.MachineTiles>  the tiles on a side of each machine, by name
function finishing.add_product_tank(job, entities, sizes)
  local tank = job.output_tank
  if not tank then
    return
  end
  product_tank.add(entities, {
    tank = tank.name, size = tank.size, connections = tank.connections, pipe = shared_names.required(job.names, "pipe"),
    size_of = function(entity) return inputs.footprint(entity, job.names, sizes) end,
  })
end

-- Adds the sizes of the machines of a block made apart.
---@param sizes table<string, integer>
---@param block_sizes table<string, integer>
local function add_sizes(sizes, block_sizes)
  for machine, size in pairs(block_sizes) do
    sizes[machine] = size
  end
end

-- The tiles on a side of the machine of each column of the layout, by machine name: the names the entities carry.
---@param stage bpgen.StageLayout
---@param sizes table<string, integer>
---@return table<string, integer>
function finishing.machine_sizes_of(stage, sizes)
  sizes[stage.machine] = stage.shape.machine_size
  if stage.shape.beacon then -- the beacons between its machines cover tiles that no lamp or label may take
    sizes[stage.shape.beacon.name] = constants.BEACON_SIZE
  end
  if stage.fluid_supplier then -- the part that makes its fluid has machines of its own
    add_sizes(sizes, stage.fluid_supplier.sizes)
  end
  for _, supplier in ipairs(stage.suppliers or {}) do
    if supplier.plants then -- a block made apart has machines of its own, which it gives the sizes of
      add_sizes(sizes, supplier.plants.sizes)
    elseif supplier.machine then -- a raw item has no machines
      finishing.machine_sizes_of(supplier, sizes)
    end
  end
  return sizes
end

-- Puts the display panels on the blueprint when the job asks for them (see scripts/layout/finishing/labels.lua).
---@param job bpgen.Job
---@param entities bpgen.Entity[]
---@param root bpgen.StageLayout  what the blueprint was laid out from
---@param supplies bpgen.Supply[]  the belts the player brings in and the pipes of the blocks made apart (their `type` is "fluid")
function finishing.add_labels(job, entities, root, supplies)
  local wanted = {}
  for _, supply in ipairs(supplies) do
    if not supply.unlabelled and (supply.type == "fluid" and job.row_labels or supply.type ~= "fluid" and job.labels) then
      wanted[#wanted + 1] = supply
    end
  end
  if #wanted == 0 then
    return
  end
  local sizes = finishing.machine_sizes_of(root, {})
  labels.add(entities, wanted, {
    panel = shared_names.required(job.names, "panel"),
    belts = belt_names.belts_and_undergrounds(job.names),
    inlets = {job.names.pump},
    size_of = function(entity) return inputs.footprint(entity, job.names, sizes) end,
  })
end

-- Puts the lamps on the blueprint when the job asks for them (see scripts/layout/finishing/lights.lua).
---@param job bpgen.Job
---@param entities bpgen.Entity[]
---@param root bpgen.StageLayout  what the blueprint was laid out from
---@param supplies bpgen.Supply[]  the belts the player brings in and the pipes of the blocks made apart: the tile west of each pipe stays free
function finishing.add_lights(job, entities, root, supplies)
  if not job.lamp_supply_distance then
    return
  end
  local sizes, free = finishing.machine_sizes_of(root, {}), {}
  for _, supply in ipairs(supplies) do
    if supply.type == "fluid" and not supply.unlabelled then
      free[#free + 1] = {x = supply.x - 1, y = supply.y}
    end
  end
  lights.add(entities, {
    lamp = shared_names.required(job.names, "lamp"), pole = job.names.pole, supply_distance = job.lamp_supply_distance,
    belts = belt_names.belts_and_undergrounds(job.names), free_tiles = free,
    inlets = {job.names.pump}, -- the tile behind the pump is where the water comes in
    size_of = function(entity) return inputs.footprint(entity, job.names, sizes) end,
  })
end

-- Puts the lamps on a row of machines, or on plants with the machines that make their fluid, or on a chain of blocks, when the job asks for
-- them (see scripts/layout/finishing/lights.lua). The tile a belt runs on to stays free, and so does the tile west of each entry of a pipe or a belt, where the
-- player joins it.
---@param job bpgen.Job
---@param entities bpgen.Entity[]
---@param inlets {key: string, x: integer, y: integer}[]  the entries of what comes in
---@param sizes table<string, integer|bpgen.MachineTiles>  the tiles on a side of each machine, by name
function finishing.add_row_lights(job, entities, inlets, sizes)
  if not job.lamp_supply_distance then
    return
  end
  local free = {}
  for _, inlet in ipairs(inlets) do
    free[#free + 1] = {x = inlet.x - 1, y = inlet.y}
  end
  lights.add(entities, {
    lamp = shared_names.required(job.names, "lamp"), pole = job.names.pole, supply_distance = job.lamp_supply_distance, belts = belt_names.belts_and_undergrounds(job.names),
    free_tiles = free, size_of = function(entity) return inputs.footprint(entity, job.names, sizes) end,
  })
end

-- Puts a display panel beside each entry of a pipe or a belt that comes in at the top left corner, showing the fluid or the item, once
-- the force has unlocked the display panel (see scripts/layout/finishing/labels.lua). An entry that `things` has nothing for goes without.
---@param job bpgen.Job
---@param entities bpgen.Entity[]
---@param inlets {key: string, x: integer, y: integer}[]  the entries; the one with the key "items" is a belt, the others are pipes
---@param things table<string, {name: string, type: "item"|"fluid"}>  what each entry brings, by its key
---@param sizes table<string, integer|bpgen.MachineTiles>  the tiles on a side of each machine, by name
---@return bpgen.Supply[] supplies  what comes in at each entry that `things` has something for, labelled or not (a blueprint says it in `bpgen.Generated.inputs`)
function finishing.add_inlet_labels(job, entities, inlets, things, sizes)
  local supplies = {}
  for _, inlet in ipairs(inlets) do
    local thing = things[inlet.key]
    if thing then
      supplies[#supplies + 1] = {x = inlet.x, y = inlet.y, item = thing.name, type = thing.type}
    end
  end
  if job.row_labels then
    labels.add(entities, supplies, {
      panel = shared_names.required(job.names, "panel"), belts = belt_names.belts_and_undergrounds(job.names),
      size_of = function(entity) return inputs.footprint(entity, job.names, sizes) end,
    })
  end
  return supplies
end

return finishing
