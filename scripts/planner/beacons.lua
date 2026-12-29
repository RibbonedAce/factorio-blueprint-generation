-- scripts/planner/beacons.lua
-- A column of machines with beacons. A stage whose machines a beacon may reach (`bpgen.StageRequest.boosted_speed`) that needs more than three
-- machines without beacons is worked out again at the speed a beacon gives them, and is built so when that takes fewer machines (or, when the beacons
-- hold efficiency modules and use less energy than they save, `bpgen.StageRequest.energy_beacon`, with the same number of machines). A beacon
-- stands between the two machines of each pair (the first and the second, the third and the fourth, ...), so each machine of a pair has one
-- beacon and gets all its effect. The last machine of an odd number has no partner and so no beacon: it is counted at its plain speed. The
-- most a blueprint makes is not changed, since the belts set it (owner, 2026-12-19). The columns of centrifuges count their machines with the
-- same rules (`beacons.in_pairs`, `beacons.between_pairs`, `beacons.fewest`), and so do the pairs of the Kovarex process, which have a beacon
-- between one pair and the next only. Whichever way the layout draws the belts of a column (woven input belts, a second input belt, two belts in
-- from the column before, an output belt that winds in twos) it takes the beacons the same way, with one difference in where they stand: a column
-- whose product leaves on two belts has its pairs of machines side by side, so its beacons stand between one pair and the next
-- (`beacons.beside_pairs`). That column takes none when it also has woven input belts, which the layout does not draw together with them. Part of
-- the planner (scripts/planner.lua).

local constants = require("scripts.core.constants")
local belt_lanes = require("scripts.planner.belts.belt_lanes")
local lone_machine = require("scripts.planner.lone_machine")

local beacons = {}

-- A column of this many machines or fewer, counted without beacons, is built without them.
local MOST_WITHOUT = 3
beacons.MOST_WITHOUT = MOST_WITHOUT

-- How many of the `machines` machines of a column with a beacon between the two machines of each pair a beacon reaches, and how many it does
-- not: all but the last machine of an odd number.
---@param machines integer
---@return integer reached
---@return integer others
function beacons.in_pairs(machines)
  local reached = 2 * math.floor(machines / 2)
  return reached, machines - reached
end

-- How many of the `machines` machines of a column whose product leaves on two belts a beacon reaches, and how many it does not: the pairs of machines
-- stand side by side, with a beacon between one pair and the next, which reaches the second machine of the one and the first of the other (see
-- `belt_lanes.unreached`).
---@param machines integer
---@return integer reached
---@return integer others
function beacons.beside_pairs(machines)
  local others = belt_lanes.unreached(machines, true)
  return machines - others, others
end

-- How many beacons a column of `machines` machines has, each of which reaches two of them, in a column whose product leaves on two belts (`split`) or not.
---@param machines integer
---@param split boolean
---@return integer
function beacons.count(machines, split)
  local reached = (split and beacons.beside_pairs or beacons.in_pairs)(machines)
  return math.floor(reached / 2) -- the machines a beacon reaches come in pairs
end

-- How many of `count` pairs of machines with a beacon between one pair and the next only have both machines reached, and how many do not: the
-- first machine of the first pair and the last of the last have no beacon beside them, and the two machines of a pair hand each other everything
-- they make, so a pair runs at the speed of its slower machine and those two pairs run at the plain speed.
---@param count integer
---@return integer reached
---@return integer others
function beacons.between_pairs(count)
  local reached = math.max(0, count - 2)
  return reached, count - reached
end

-- What `count` machines do in all when `split` says how many of them a beacon reaches (see `beacons.in_pairs`): those make `better` each, the
-- others `plain` each.
---@param count integer
---@param split fun(count: integer): integer, integer
---@param plain number
---@param better number
---@return number
function beacons.capacity(count, split, plain, better)
  local reached, others = split(count)
  return reached * better + others * plain
end

-- The fewest machines, below the `without` it takes without beacons, of which `enough` says they do what is asked, or nil when none is below. When the
-- beacons are for the energy (`energy`: they use less energy than they save, see `bpgen.StageRequest.energy_beacon`) they take no machine from the column,
-- so it keeps its `without` machines, with beacons.
---@param without integer
---@param enough fun(count: integer): boolean
---@param energy? boolean
---@return integer|nil
function beacons.fewest(without, enough, energy)
  for count = 1, without - 1 do
    if enough(count) then
      return count
    end
  end
  return energy and without or nil
end

-- The fewest machines of a column of `without` machines (what it needs without beacons) that, with a beacon between the two machines of each
-- pair, make `wanted` a minute when a machine a beacon reaches makes `better` and one it does not `plain`; nil for a column of three machines or
-- fewer, or when no number below `without` does. For the columns that fluids pass, which no belt limits but the length of their pipes: no more
-- than `most` machines stand with beacons in that length.
---@param without integer
---@param wanted number
---@param plain number
---@param better number
---@param most integer
---@param energy? boolean  whether the beacons are for the energy: the column then keeps its machines if they fit with beacons in that length
---@return integer|nil
function beacons.fewest_for(without, wanted, plain, better, most, energy)
  if without <= MOST_WITHOUT then
    return nil
  end
  return beacons.fewest(without, function(count)
    return count <= most and beacons.capacity(count, beacons.in_pairs, plain, better) + constants.EPSILON >= wanted
  end, energy and without <= most)
end

-- How many machines of `size` tiles stand one under the other, with a beacon's width between the two machines of each pair, in `length` tiles.
---@param length number
---@param size integer
---@return integer
function beacons.most_in(length, size)
  local pair = 2 * size + constants.BEACON_SIZE
  local whole = math.floor(length / pair)
  return 2 * whole + (length - whole * pair >= size and 1 or 0)
end

-- Whether the layout draws the column of the stage with beacons: not with two belts of output and woven input belts too, and not with a fourth
-- input belt, whose rows between the machines are those where a beacon would stand.
---@param stage bpgen.StageContext
---@return boolean
local function fits_beacons(stage)
  local belts = stage.per_machine.belt_inserters
  return not (stage.split and belts) and not (belts and belts.d)
end

-- The stage worked out for machines a beacon reaches: its context at the boosted speed, with how much of its work a machine no beacon reaches does.
-- A stage that takes from two belts of one ingredient (four lanes) has an inserter on each, as it had.
---@param stage bpgen.StageContext
---@return bpgen.StageContext
local function boosted(stage)
  local context = lone_machine.context_at(stage, assert(stage.request.boosted_speed, "planner: a stage that beacons reach has a boosted speed"))
  if #stage.lanes == 4 then
    context.per_machine = belt_lanes.with_second_inserter(context.per_machine)
  end
  context.plain_share = stage.per_machine.output / context.per_machine.output
  return context
end

-- Gives a stage that needs more than three machines, and fewer with beacons, the context of its machines at the boosted speed, and its load and its
-- machines in `sizes` for it. A stage that is not so is left as it is.
---@param stage bpgen.StageContext  with its load and its machines in `sizes`, worked out without beacons
---@param wanted number  of its product a minute
---@param sizes bpgen.Sizes
function beacons.add(stage, wanted, sizes)
  if not stage.request.boosted_speed or sizes.machines[stage] <= MOST_WITHOUT or not fits_beacons(stage) then
    return
  end
  local with = boosted(stage)
  local load = wanted / with.per_machine.output
  local machines = belt_lanes.machines_for(with, load)
  if machines >= sizes.machines[stage] and not stage.request.energy_beacon then
    return
  end
  stage.request, stage.per_machine, stage.machines_worth, stage.plain_share = with.request, with.per_machine, with.machines_worth, with.plain_share
  sizes.loads[stage], sizes.machines[stage] = load, machines
end

return beacons
