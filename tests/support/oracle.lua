-- tests/support/oracle.lua
-- What the real game says about a placed blueprint (see tests/support/world.lua), where the specs of busted use a model of the game: whether each
-- inserter has something to take from and somewhere to drop, whether what needs power is on the network that is powered, whether each fluid box of
-- a machine is joined to a pipe, and whether each underground belt has its other end. The game answers all of it from what is placed, so no
-- catalog of sizes and reaches has to be written.

local world = require("tests.support.world")

local oracle = {}

-- A readable place for a problem: the entity and where it stands in the blueprint.
local function where(entity)
  return string.format("%s at %g,%g", entity.name, entity.position.x - world.ORIGIN, entity.position.y - world.ORIGIN)
end

-- The problems of a placed blueprint, as a list of text (empty when none).
---@param built bpgen.World
---@return string[]
function oracle.problems(built)
  local problems = {}
  local network = assert(built.network, "the blueprint was built with no powered network")
  for _, entity in pairs(built.placed) do
    local prototype = entity.prototype
    if entity.type == "inserter" then
      if not entity.pickup_target then
        problems[#problems + 1] = where(entity) .. ": has nothing to take from"
      end
      if not entity.drop_target then
        problems[#problems + 1] = where(entity) .. ": has nothing to drop on"
      end
    elseif entity.type == "underground-belt" and not entity.underground_belt_neighbour then
      problems[#problems + 1] = where(entity) .. ": has no other end"
    end
    if prototype.electric_energy_source_prototype and entity.electric_network_id ~= network then
      problems[#problems + 1] = where(entity) .. ": is not on the powered network"
    end
    if entity.type ~= "furnace" and prototype.crafting_categories and entity.get_recipe() then
      local recipe = entity.get_recipe()
      local fluids = 0
      for _, list in ipairs({recipe.ingredients, recipe.products}) do
        for _, part in ipairs(list) do
          if part.type == "fluid" then
            fluids = fluids + 1
          end
        end
      end
      if fluids > 0 then
        for index = 1, entity.fluids_count do
          local neighbours = entity.get_fluid_box_neighbours(index)
          if not neighbours or #neighbours == 0 then
            problems[#problems + 1] = string.format("%s: its fluid box %d (%s) is joined to no pipe", where(entity), index, recipe.name)
          end
        end
      end
    end
  end
  table.sort(problems)
  return problems
end

return oracle
