-- tests/support/flow.lua
-- Runs a placed blueprint (tests/support/world.lua) with ticks until its product has been made once, which shows that every ingredient reaches the
-- machines that need it, and not what rate it makes. When the game time runs out first, it fails with what every recipe made and what the machines
-- of each were doing, which says which stage is starved or blocked. Used inside an `async` test of Factorio Test.
---@diagnostic disable: undefined-global  -- on_tick, done ... are the globals of Factorio Test

local world = require("tests.support.world")

local flow = {}

local TICKS_A_MINUTE = 3600

-- What a machine makes, for the log: the recipe it is set to, or for a furnace the one it smelts (or smelted last), as "furnace <recipe>", and
-- "(mirrored)" for a mirrored machine.
local function label_of(machine)
  if machine.type ~= "furnace" then
    return machine.get_recipe().name .. (machine.mirroring and " (mirrored)" or "")
  end
  local recipe = machine.get_recipe() or machine.previous_recipe
  local name = recipe and (type(recipe.name) == "string" and recipe.name or recipe.name.name) or "(nothing yet)"
  return "furnace " .. name
end

-- How many crafts each recipe has finished, over all the machines.
local function crafts_of(machines)
  local crafts = {}
  for _, machine in ipairs(machines) do
    local label = label_of(machine)
    crafts[label] = (crafts[label] or 0) + machine.products_finished
  end
  return crafts
end

-- Whether the recipe of a machine has a fluid among its ingredients or products (the game gives the fluids of a machine only then).
local function uses_fluid(machine)
  local recipe = machine.type ~= "furnace" and machine.get_recipe()
  for _, list in ipairs({recipe and recipe.ingredients or {}, recipe and recipe.products or {}}) do
    for _, part in ipairs(list) do
      if part.type == "fluid" then
        return true
      end
    end
  end
  return false
end

-- What the machines of each recipe are doing (their status, counted) and what the first of them holds, to tell a machine that waits for an
-- ingredient from one that cannot put its product out.
---@return string[] lines
local function states_of(machines)
  local status_names = {}
  for name, value in pairs(defines.entity_status) do
    status_names[value] = name
  end
  local by_recipe, order = {}, {}
  for _, machine in ipairs(machines) do
    local label = label_of(machine)
    if not by_recipe[label] then
      by_recipe[label] = {statuses = {}, first = machine}
      order[#order + 1] = label
    end
    local status = status_names[machine.status] or tostring(machine.status)
    by_recipe[label].statuses[status] = (by_recipe[label].statuses[status] or 0) + 1
  end
  table.sort(order)
  local lines = {}
  for _, label in ipairs(order) do
    local first = by_recipe[label].first
    local fluids = {}
    if uses_fluid(first) then
      for name, amount in pairs(first.get_fluid_contents()) do
        fluids[#fluids + 1] = string.format("%s=%.0f", name, amount)
      end
    end
    lines[#lines + 1] = string.format("  %s: %s; the first at %d,%d holds in %s, out %s, fluids %s", label, serpent.line(by_recipe[label].statuses, {comment = false}),
      first.position.x - world.ORIGIN, first.position.y - world.ORIGIN,
      serpent.line(first.get_inventory(defines.inventory.crafter_input).get_contents(), {comment = false}),
      serpent.line(first.get_inventory(defines.inventory.crafter_output).get_contents(), {comment = false}), table.concat(fluids, " "))
  end
  return lines
end

-- The report of a run: what each recipe made and what its machines are doing, as lines.
---@param built bpgen.World
---@return string[]
function flow.report(built)
  local lines = {}
  local crafts = crafts_of(built.machines)
  local names = {}
  for name in pairs(crafts) do
    names[#names + 1] = name
  end
  table.sort(names)
  for _, name in ipairs(names) do
    lines[#lines + 1] = string.format("  %s: %d crafts", name, crafts[name])
  end
  for _, line in ipairs(states_of(built.machines)) do
    lines[#lines + 1] = line
  end
  return lines
end

-- Starts the run: the belts of what comes in are kept full and the product is taken off the ends of the belts every tick, and the test ends (`done`)
-- at the first product. When `minutes` of game time have passed first, the blueprint is cleared and the test fails with the report.
---@param built bpgen.World
---@param product string  the item or the fluid the blueprint makes
---@param is_fluid boolean
---@param minutes integer
function flow.until_product(built, product, is_fluid, minutes)
  local statistics = is_fluid and built.force.get_fluid_production_statistics(built.surface) or built.force.get_item_production_statistics(built.surface)
  local started = game.tick
  on_tick(function()
    world.keep_flowing(built, product)
    local elapsed = game.tick - started
    if elapsed > 0 and elapsed % (10 * TICKS_A_MINUTE) == 0 then -- Factorio Test stops a run that prints nothing for 300 seconds
      log(string.format("%s: %d minutes of game time, no %s yet", product, elapsed / TICKS_A_MINUTE, product))
    end
    if statistics.get_input_count(product) >= 1 then
      log(string.format("the first %s came out after %.1f minutes of game time", product, elapsed / TICKS_A_MINUTE))
      world.clear(built)
      done()
    elseif elapsed >= TICKS_A_MINUTE * minutes then
      local report = table.concat(flow.report(built), "\n")
      -- The blueprint is left standing, so that a run in a window (`factorio-test run -g`) can look at it: the next blueprint clears the ground it needs.
      error(string.format("no %s came out in %d minutes of game time (the blueprint stands from tile %d,%d):\n%s", product, minutes, world.ORIGIN, world.ORIGIN, report))
    end
  end)
end

return flow
