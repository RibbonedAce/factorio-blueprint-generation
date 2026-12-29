-- scripts/planner.lua
-- Pure maths: how many machines does a product rate need? It never touches the game (no `game`, no `prototypes`), so it can be tested outside
-- Factorio. The caller passes in plain tables with the numbers. These are the planner's public functions; the work is in the modules of
-- scripts/planner/: throughput (belts, inserters, machine counts), inserter_flow (the inserters of a machine), belt_lanes (the lanes of a stage's
-- belts) with belt_splits (which ingredients ride which belt), fluid_blocks and item_fluid_blocks (the recipes with fluids; fluid_shared has what
-- both use), cracking (the products of a recipe cracked into one), centrifuges (the machines that split one item into two by chance), stage_tree
-- (the plans of a tree of stages on belts, with double_lanes: the stages that take their heavier ingredient on both lanes), chain_requests
-- (a chain or one stage asked of it) and modules (the modules of the machines).

local throughput = require("scripts.planner.throughput")
local belt_lanes = require("scripts.planner.belts.belt_lanes")
local fluid_blocks = require("scripts.planner.fluids.fluid_blocks")
local item_fluid_blocks = require("scripts.planner.fluids.item_fluid_blocks")
local cracking = require("scripts.planner.fluids.cracking")
local centrifuges = require("scripts.planner.uranium.centrifuges")
local stage_tree = require("scripts.planner.stage_tree")
local chain_requests = require("scripts.planner.chain_requests")
local modules = require("scripts.planner.modules")
local beacons = require("scripts.planner.beacons")

local planner = {}

planner.fill_modules = modules.fill
planner.machines_that_fit_with_beacons = beacons.most_in
planner.beacons_in_column = beacons.count

planner.amount_made = throughput.amount_made
planner.taken_per_product = throughput.taken_per_product
planner.most_from = throughput.most_from
planner.lane_items_per_minute = throughput.lane_items_per_minute
planner.item_interval_ticks = throughput.item_interval_ticks
planner.inserter_items_per_minute = throughput.inserter_items_per_minute
planner.inserter_ticks_for = throughput.inserter_ticks_for

planner.belt_of = belt_lanes.belt_of
planner.second_belt_of = belt_lanes.second_belt_of

planner.is_fluid_recipe = fluid_blocks.is_fluid_recipe
planner.is_plant_recipe = fluid_blocks.is_plant_recipe
planner.max_fluid_row_rate = fluid_blocks.max_fluid_row_rate
planner.plan_fluid_row = fluid_blocks.plan_fluid_row
planner.max_fluid_plant_rate = fluid_blocks.max_fluid_plant_rate
planner.plan_fluid_plant = fluid_blocks.plan_fluid_plant
planner.is_item_fluid_recipe = item_fluid_blocks.is_item_fluid_recipe
planner.max_item_fluid_plants_rate = item_fluid_blocks.max_item_fluid_plants_rate
planner.plan_item_fluid_plants = item_fluid_blocks.plan_item_fluid_plants
planner.held_to = item_fluid_blocks.held_to
planner.max_cracking_rate = cracking.max_cracking_rate
planner.plan_cracking = cracking.plan_cracking
planner.is_centrifuge_recipe = centrifuges.is_centrifuge_recipe
planner.max_centrifuge_rate = centrifuges.max_centrifuge_rate
planner.plan_centrifuges = centrifuges.plan_centrifuges

planner.plan_tree = stage_tree.plan_tree
planner.max_tree_rate = stage_tree.max_tree_rate
planner.plan_chain = chain_requests.plan_chain
planner.max_rate = chain_requests.max_rate
planner.plan = chain_requests.plan

return planner
