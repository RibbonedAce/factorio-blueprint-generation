-- scripts/generator/dispatch.lua
-- Asks the kind of a job (`bpgen.Job.kind`, scripts/generator/kinds/) for what it can do. A blueprint can have parts of other kinds in it, so the kinds
-- ask for their parts here; scripts/generator.lua fills the table of the kinds, so that no file requires one that requires it. Part of the generator.

---@class bpgen.Kind  what one kind of job can do
---@field problem fun(job: bpgen.Job): LocalisedString|nil  why its machines cannot be built with, as a message for the player, or nil
---@field max_rate fun(job: bpgen.Job): number|nil, bpgen.PlanReason|nil  the most one blueprint of it makes a minute, or nil and why not
---@field generate fun(job: bpgen.Job): bpgen.Generated|nil, LocalisedString|nil  its blueprint, or nil and the message for the player
---@field plan_block? fun(job: bpgen.Job): bpgen.PlannedBlock|nil  plans it as a part of another blueprint; the belts are never a part. Nil only for a `tiered` job (belts of a tier of its own) whose machines cannot make what it is asked with those belts
---@field raws? fun(job: bpgen.Job): bpgen.RawAmount[]  what a kind that is never a part takes a minute at the rate of the job
---@field belt_flow? fun(job: bpgen.Job): number|nil  of a kind whose blueprint can have one tier of belts for all its belts: the most items a minute on a belt of a blueprint of the job, at its rate, or nil when the job cannot make it

-- The pairs of machines of a part that make more of its item from what else it makes (the Kovarex process), which the player starts by hand.
---@class bpgen.PairsToSeed
---@field pairs integer  how many pairs
---@field item string  what goes into them: the item of the part
---@field seed number  the least to put into each machine of each pair
---@field stock number  what starts a pair at full speed, split between its two machines

-- A part made in plants of a recipe, planned for the rate it is asked for.
---@class bpgen.PlannedBlock
---@field output number  what it makes a minute: at least the rate it is asked for
---@field raws bpgen.RawAmount[]  what it takes a minute
---@field fluids table<string, true>  the names of the fluids among `raws`; the others are raw items
---@field summaries bpgen.StageSummary[]  its machines, from the first step to the last
---@field excess? bpgen.RawAmount  of a part that makes an item besides its own (the uranium-238 of a column of centrifuges): what it makes of that a minute, which goes into its chests when nothing takes it; nil when it has no chests (the pairs of machines that make more of the item of the part take what is left, and the machines slow down when they do not)
---@field enriched? bpgen.PairsToSeed  of a part with such pairs: what the player puts into them by hand before they make any
---@field build fun(options?: {beside_rows?: integer}): bpgen.PlantsBlock  draws it; a block that makes a fluid by a pipe that other plants stand beside is told how many rows they take

local dispatch = {}

---@type table<string, bpgen.Kind>  by the kind of a job
dispatch.kinds = {}

-- The reason the machines of the job cannot be built with, as a message for the player, or nil.
---@param job bpgen.Job
---@return LocalisedString|nil
function dispatch.problem(job)
  return dispatch.kinds[job.kind].problem(job)
end

-- The most a blueprint of the job can make a minute, or nil and why not. Asked once for each job (the search for it plans the whole recipe over and over,
-- and the generator asks for it of the same job to say its most, to hold it against the pump and to check the machines): the answer is kept on the
-- job itself. A job made from another (`job_reader.part_of`) is another job: it has its own answer, and does not read the one of the job it comes from.
---@param job bpgen.Job
---@return number|nil max_rate
---@return bpgen.PlanReason|nil reason
function dispatch.max_rate_of(job)
  local known = rawget(job, "max_rate_known")
  if not known then
    local most, reason = dispatch.kinds[job.kind].max_rate(job)
    known = {most = most, reason = reason}
    job.max_rate_known = known
  end
  return known.most, known.reason
end

-- A part of a recipe on belts, planned for the rate of the job: the part made in plants (whichever of the three ways to make an item in plants it is, or
-- the column of centrifuges that makes two items from one) or the part that makes the fluid a step takes (a row of machines or a chain).
---@param job bpgen.Job
---@return bpgen.PlannedBlock|nil  nil only for a `tiered` job whose machines cannot make its rate with its belts
function dispatch.plan_block(job)
  local plan_block = dispatch.kinds[job.kind].plan_block
  assert(plan_block, "generator: a part of a recipe is neither a row, plants, a chain, a nested chain nor a column of centrifuges")
  return plan_block(job)
end

-- A part that has no belt of a tier of its own, planned for the rate of the job (see `dispatch.plan_block`).
---@param job bpgen.Job
---@return bpgen.PlannedBlock
function dispatch.plan_whole_block(job)
  return assert(dispatch.plan_block(job), "generator: a part with the blueprint's belts cannot make what it is asked, though the most it makes said it can")
end

-- The most items a minute that ride a belt of a part made in plants: what it makes, if that is an item, what it has in excess, and the items it takes in. Each is
-- taken as all on one lane of a belt, which no belt carries more than.
---@param block bpgen.PlannedBlock
---@return number
function dispatch.block_belt_flow(block)
  local most = block.excess and block.excess.amount or 0
  for _, raw in ipairs(block.raws) do
    if not block.fluids[raw.name] then
      most = math.max(most, raw.amount)
    end
  end
  return math.max(most, block.output)
end

-- The most items a minute on a belt of a blueprint of the job, or nil for a kind that has none that can have a tier of its own, or when the job cannot make it
-- (see `bpgen.Kind.belt_flow`).
---@param job bpgen.Job
---@return number|nil
function dispatch.belt_flow_of(job)
  local belt_flow = dispatch.kinds[job.kind].belt_flow
  return belt_flow and belt_flow(job) or nil
end

-- What a blueprint of the job takes a minute at the job's rate, which is no more than the most it makes: its raw items and fluids.
---@param job bpgen.Job
---@return bpgen.RawAmount[]
function dispatch.raws_of(job)
  local raws = dispatch.kinds[job.kind].raws
  if raws then
    return raws(job)
  end
  return dispatch.plan_whole_block(job).raws
end

return dispatch
