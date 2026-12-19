-- spec/support/kovarex_pair_model.lua
-- A model of what one pair of centrifuges that make uranium-235 of the uranium-238 (scripts/kovarex.lua) does over time, a tick at a time. Test
-- tooling only: the game never loads this folder. The owner has seen a pair work in the game (2026-12-18, seeded with 40 and with 160), but not
-- the whole of what is listed in .agents/unverified.md: this is what the rules the owner read off the game say it does, which
-- spec/kovarex_pair_model_spec.lua checks the generated pair against.
--
--     local pair = model.read_pair(entities, {machine = "centrifuge", inserters = {["inserter"] = {swing = 71.4, hand = 1}}})
--     local result = model.run(pair, {minutes = 60, seed = {upper = 80, lower = 80}})
--     model.rate(result, 20, 60)   --> {crafts = ..., exported = ...} a minute
--
-- `read_pair` reads the pair off the entities: which machine each inserter takes from and drops on (by the tile it picks up from and the tile it
-- drops on: a tile that no machine covers is the belt of the excess to the west, `feed`, or the belt of the product to the east, `product`), the
-- item it is set to, the condition on a circuit wire it has, and which machines report to the wire network it is on. The rules, as the owner read
-- them in the game (2026-12-17, 2026-12-18) and as the data has them:
--   * the recipe: 40 uranium-235 and 5 uranium-238, 60 seconds at speed 1, give 41 and 2; a productivity bonus adds to the 41 only (a bar that fills;
--     one more when it is full);
--   * a hand puts at most 148 of an item into the input of a machine (measured in the game): the model refuses a seed above that, so a pair that
--     needs more (160) is seeded in both machines. An inserter stops at the ingredients of two crafts, 80 uranium-235 and 10 uranium-238 (both
--     measured), and one that holds several can go over it by what it holds: a stack inserter of 12 puts them all in at 79, which makes 91;
--   * the output of a machine holds up to twice what a craft makes of each (82 uranium-235, 4 uranium-238), and a craft that does not fit waits;
--   * a machine whose output is at that most takes nothing from an inserter, even with an empty input, and takes again once one item is gone (82
--     and 81 uranium-235, measured). `options.refuse_output_at` gives a run another level, for the question of what a pair would do if a machine
--     refused with less in its output: it can stop for good (see the doc comment of `model.run`);
--   * an inserter with no item set takes the uranium-238 out of a machine before any uranium-235;
--   * a machine that is set to read its contents reports what is in its input and output, and with `include_in_crafting` the ingredients of the
--     craft it is making as well; the circuits have no delay;
--   * an inserter swings in `swing` ticks (half to the drop, half back), moves up to `hand` items a swing, and looks at its condition only when
--     it is idle and about to pick something up; what it holds in its hand is in no machine.
-- The belt of the excess is taken to hold uranium-238 only, as much as is wanted, and to take what is put on it; the belt of the product takes
-- all that is put on it unless `options.blocked` says it is full.

local grid = require("scripts.grid")

local model = {}

local direction = defines.direction
local VECTOR = {
  [direction.north] = {x = 0, y = -1}, [direction.east] = {x = 1, y = 0},
  [direction.south] = {x = 0, y = 1}, [direction.west] = {x = -1, y = 0},
}

local GAINED, OTHER = "uranium-235", "uranium-238"
local INPUT = {[GAINED] = "in235", [OTHER] = "in238"}
local OUTPUT = {[GAINED] = "out235", [OTHER] = "out238"}
local TAKES_GAINED, TAKES_OTHER, GIVES_GAINED, GIVES_OTHER = 40, 5, 41, 2
-- What the owner measured in the game (2026-12-18): a hand puts at most 148 of an item into the input of a machine, inserters stop at the ingredients
-- of two crafts (80 uranium-235), the output of a machine holds twice what a craft makes of each, and a machine whose output holds that takes
-- nothing in (and does again when it holds one less).
local HAND_LIMIT = 148
local INSERTER_LIMIT = {[GAINED] = 2 * TAKES_GAINED, [OTHER] = 2 * TAKES_OTHER}
local OUTPUT_CRAFTS = 2
local FULL_OUTPUT = {[GAINED] = OUTPUT_CRAFTS * GIVES_GAINED, [OTHER] = OUTPUT_CRAFTS * GIVES_OTHER}

-- What the output of a machine holds at the most, of each item: where a machine refuses an inserter unless a run says otherwise.
model.full_output = FULL_OUTPUT
local MACHINE_SIZE = 3
local TICKS_PER_MINUTE = 3600

--------------------------------------------------------------------------------
-- Reading a pair off its entities
--------------------------------------------------------------------------------

-- Gives the number of the group of entities that the green wires join, for the number of one of them.
---@param entities table[]
---@return fun(number: integer): integer
local function wire_groups(entities)
  local parent = {}
  local function find(number)
    parent[number] = parent[number] or number
    while parent[number] ~= number do
      number = parent[number]
    end
    return number
  end
  for _, entity in ipairs(entities) do
    for _, wire in ipairs(entity.wires or {}) do
      if wire[2] == defines.wire_connector_id.circuit_green then
        parent[find(wire[1])] = find(wire[3])
      end
    end
  end
  return find
end

---@param machines table[]  with their `tile` and `name`
---@param tile {x: integer, y: integer}
---@return string  the name of the machine that covers the tile, or `feed` (west of the machines) or `product` (east of them)
local function name_at(machines, tile)
  for _, machine in ipairs(machines) do
    local inside_across = tile.x >= machine.tile.x and tile.x < machine.tile.x + MACHINE_SIZE
    if inside_across and tile.y >= machine.tile.y and tile.y < machine.tile.y + MACHINE_SIZE then
      return machine.name
    end
  end
  return tile.x < machines[1].tile.x and "feed" or "product"
end

---@param entity table  an inserter
---@param tier {swing: number, hand: integer}
---@param machines table[]
---@param group_of fun(number: integer): integer
---@return table
local function inserter_of(entity, tier, machines, group_of)
  local tile, step = grid.top_left_tile(entity.position), VECTOR[entity.direction]
  local inserter = {
    from = name_at(machines, {x = tile.x + step.x, y = tile.y + step.y}), to = name_at(machines, {x = tile.x - step.x, y = tile.y - step.y}),
    filter = entity.use_filters and entity.filters[1].name or nil, swing = tier.swing, hand = tier.hand,
    state = "idle", timer = 0, held = 0,
  }
  local behaviour = entity.control_behavior
  if behaviour and behaviour.circuit_enabled then
    local condition = behaviour.circuit_condition
    assert(condition.first_signal.name == GAINED and condition.comparator == ">", "the model reads a condition of the form: uranium-235 > a number")
    inserter.condition = {constant = condition.constant, group = group_of(entity.entity_number)}
  end
  return inserter
end

-- The stock the exports of a pair wait for: the number in their conditions, which is the same in all of them.
---@param inserters table[]
---@return integer|nil  nil when no inserter has a condition
local function threshold_of(inserters)
  local threshold
  for _, inserter in ipairs(inserters) do
    if inserter.condition then
      assert(threshold == nil or threshold == inserter.condition.constant, "the exports of a pair wait for the same stock")
      threshold = inserter.condition.constant
    end
  end
  return threshold
end

-- The pair as the model works with it, from the entities of one pair (what `kovarex.add` makes) and what the inserters of each name do.
-- `threshold` is the stock its exports wait for.
---@param entities table[]
---@param options {machine: string, inserters: table<string, {swing: number, hand: integer}>}
---@return {machines: table[], inserters: table[], threshold: integer|nil}
function model.read_pair(entities, options)
  local group_of, machines, inserters = wire_groups(entities), {}, {}
  for _, entity in ipairs(entities) do
    if entity.name == options.machine then
      local behaviour = entity.control_behavior or {}
      machines[#machines + 1] = {
        tile = grid.top_left_tile(entity.position, MACHINE_SIZE, MACHINE_SIZE), group = group_of(entity.entity_number),
        reads = behaviour.read_contents == true, counts_crafting = behaviour.include_in_crafting == true,
      }
    end
  end
  assert(#machines == 2, "the model is of a pair: two machines")
  table.sort(machines, function(first, second) return first.tile.y < second.tile.y end)
  machines[1].name, machines[2].name = "upper", "lower"
  for _, entity in ipairs(entities) do
    if options.inserters[entity.name] then
      inserters[#inserters + 1] = inserter_of(entity, options.inserters[entity.name], machines, group_of)
    end
  end
  return {machines = machines, inserters = inserters, threshold = threshold_of(inserters)}
end

--------------------------------------------------------------------------------
-- The machines
--------------------------------------------------------------------------------

-- What the machines of one wire network report together: the uranium-235 in their inputs and outputs, and in the craft that is running when they
-- count it.
---@param world table
---@param group integer
---@return integer
local function reading(world, group)
  local total = 0
  for _, machine in ipairs(world.machines) do
    if machine.reads and machine.group == group then
      total = total + machine.in235 + machine.out235 + ((machine.crafting and machine.counts_crafting) and TAKES_GAINED or 0)
    end
  end
  return total
end

-- Ends the craft of a machine that has run its time, unless its output has no room for what it makes (then it waits).
---@param machine table
---@param productivity number
---@return boolean  whether the craft ended
local function finish(machine, productivity)
  local extra = (machine.bar + productivity >= 1 - 1e-9) and 1 or 0
  if machine.out235 + GIVES_GAINED + extra > FULL_OUTPUT[GAINED] or machine.out238 + GIVES_OTHER > FULL_OUTPUT[OTHER] then
    return false
  end
  machine.bar = machine.bar + productivity - extra
  machine.out235, machine.out238 = machine.out235 + GIVES_GAINED + extra, machine.out238 + GIVES_OTHER
  machine.crafting, machine.crafts = false, machine.crafts + 1
  return true
end

---@param machine table
---@param craft_ticks integer
---@return boolean  whether a craft began
local function start(machine, craft_ticks)
  if machine.crafting or machine.in235 < TAKES_GAINED or machine.in238 < TAKES_OTHER then
    return false
  end
  machine.in235, machine.in238 = machine.in235 - TAKES_GAINED, machine.in238 - TAKES_OTHER
  machine.crafting, machine.left = true, craft_ticks
  return true
end

--------------------------------------------------------------------------------
-- The inserters
--------------------------------------------------------------------------------

-- How many of an item an inserter's source has.
---@param inserter table
---@param item string
---@return number
local function available(inserter, item)
  if inserter.from == "feed" then
    return item == OTHER and math.huge or 0
  end
  assert(type(inserter.from) == "table", "an inserter takes from the belt of the product: the model has nothing there")
  return inserter.from[OUTPUT[item]]
end

-- Whether a machine takes nothing in, because the output holds as much as `options.refuse_output_at` says of an item (the owner saw a machine
-- with the most in its output take nothing in even with an empty input, and take again with one item less, 2026-12-18).
---@param world table
---@param machine table
---@return boolean
local function refuses(world, machine)
  local at = world.refuse_output_at
  return machine.out235 >= at[GAINED] or machine.out238 >= at[OTHER]
end

-- Whether an inserter's target takes more of an item now. A belt does while it is not full; a machine does while its input holds less than the
-- inserters' limit and its output is not at the most. An inserter that holds several puts all of them in at the last place below the limit.
---@param world table
---@param inserter table
---@param item string
---@return boolean
local function accepts(world, inserter, item)
  if inserter.to == "product" then
    return not world.blocked
  elseif inserter.to == "feed" then
    return true
  end
  return not refuses(world, inserter.to) and inserter.to[INPUT[item]] < INSERTER_LIMIT[item]
end

-- The item and the number of it that an idle inserter takes up now, if any: the item it is set to, else the uranium-238 before the uranium-235.
---@param world table
---@param inserter table
---@return string|nil item
---@return integer count
local function pick(world, inserter)
  for _, item in ipairs(inserter.filter and {inserter.filter} or {OTHER, GAINED}) do
    local count = math.min(inserter.hand, available(inserter, item))
    if count >= 1 and accepts(world, inserter, item) then
      return item, count
    end
  end
  return nil, 0
end

-- Whether the circuit lets an inserter pick something up.
---@param world table
---@param inserter table
---@return boolean
local function enabled(world, inserter)
  return inserter.condition == nil or reading(world, inserter.condition.group) > inserter.condition.constant
end

-- Takes up an item, when the inserter is idle and may.
---@param world table
---@param inserter table
local function begin_swing(world, inserter)
  if not enabled(world, inserter) then
    return
  end
  local item, count = pick(world, inserter)
  if item then
    if type(inserter.from) == "table" then
      inserter.from[OUTPUT[item]] = inserter.from[OUTPUT[item]] - count
    end
    inserter.item, inserter.held, inserter.state, inserter.timer = item, count, "go", inserter.swing / 2
    world.changes = world.changes + 1
  end
end

-- Puts all that the inserter holds down, if the target takes any more; else it waits holding it.
---@param world table
---@param inserter table
local function put_down(world, inserter)
  if accepts(world, inserter, inserter.item) then
    if inserter.to == "product" then
      world.exported = world.exported + inserter.held
    elseif type(inserter.to) == "table" then
      inserter.to[INPUT[inserter.item]] = inserter.to[INPUT[inserter.item]] + inserter.held
    end
    inserter.held = 0
    world.changes = world.changes + 1
  end
  if inserter.held == 0 then
    inserter.state, inserter.timer = "back", inserter.swing / 2
  end
end

-- Moves an inserter on by a tick. A swing that ends, and a pick-up or a drop, count as a change in the world.
---@param world table
---@param inserter table
local function step(world, inserter)
  if inserter.state == "idle" then
    begin_swing(world, inserter)
  elseif inserter.state == "go" or inserter.state == "back" then
    inserter.timer = inserter.timer - 1
    if inserter.timer <= 0 then
      inserter.state = inserter.state == "go" and "drop" or "idle"
      world.changes = world.changes + 1
    end
  end
  if inserter.state == "drop" then
    put_down(world, inserter)
  end
end

--------------------------------------------------------------------------------
-- Running
--------------------------------------------------------------------------------

-- What the player put into the input of the machine called `name` by hand (`options.seed`, by `upper` and `lower`). A hand puts 148 at most.
---@param options table
---@param name string
---@return integer
local function seed_of(options, name)
  local seed = (options.seed or {})[name] or 0
  assert(seed <= HAND_LIMIT, string.format("the model: a hand puts %d at most into the input of a machine, so the %s machine cannot be seeded with %d", HAND_LIMIT, name, seed))
  return seed
end

-- Notes the most uranium-235 that an input and an output have held in a run, so that a spec can see what the limits let through.
---@param world table
local function note_peaks(world)
  for _, machine in ipairs(world.machines) do
    world.peak.in235 = math.max(world.peak.in235, machine.in235)
    world.peak.out235 = math.max(world.peak.out235, machine.out235)
  end
end

-- The model's world: the pair's machines with what the player put into them, its inserters tied to the machines.
---@param pair table
---@param options table
---@return table
local function new_world(pair, options)
  local world, by_name = {
    machines = {}, inserters = pair.inserters, exported = 0, blocked = false, changes = 0, peak = {in235 = 0, out235 = 0},
    refuse_output_at = options.refuse_output_at or FULL_OUTPUT,
  }, {}
  for _, template in ipairs(pair.machines) do
    local machine = {
      reads = template.reads, counts_crafting = template.counts_crafting, group = template.group, in235 = seed_of(options, template.name),
      in238 = 0, out235 = 0, out238 = 0, crafting = false, left = 0, bar = 0, crafts = 0,
    }
    by_name[template.name], world.machines[#world.machines + 1] = machine, machine
  end
  for _, inserter in ipairs(world.inserters) do
    inserter.from, inserter.to = by_name[inserter.from] or inserter.from, by_name[inserter.to] or inserter.to
  end
  note_peaks(world)
  return world
end

---@param world table
---@return integer
local function total_crafts(world)
  local crafts = 0
  for _, machine in ipairs(world.machines) do
    crafts = crafts + machine.crafts
  end
  return crafts
end

-- Everything in the world that is uranium-235: what the machines hold, the craft that is running, and what the inserters hold in their hands.
---@param world table
---@return integer
function model.uranium_235_held(world)
  local total = 0
  for _, machine in ipairs(world.machines) do
    total = total + machine.in235 + machine.out235 + (machine.crafting and TAKES_GAINED or 0)
  end
  for _, inserter in ipairs(world.inserters) do
    total = total + (inserter.item == GAINED and inserter.held or 0)
  end
  return total
end

-- One tick: the crafts that end, the crafts that begin, and every inserter by a tick, in that order.
---@param world table
---@param options table
---@param tick integer
---@param craft_ticks integer
local function advance(world, options, tick, craft_ticks)
  local blocked = options.blocked
  world.blocked = blocked ~= nil and tick >= blocked.from * TICKS_PER_MINUTE and tick < blocked.to * TICKS_PER_MINUTE
  for _, machine in ipairs(world.machines) do
    if machine.crafting then
      machine.left = machine.left - 1
      if machine.left <= 0 and finish(machine, options.productivity or 0) then
        world.changes = world.changes + 1
      end
    end
  end
  for _, machine in ipairs(world.machines) do
    if start(machine, craft_ticks) then
      world.changes = world.changes + 1
    end
  end
  for _, inserter in ipairs(world.inserters) do
    step(world, inserter)
  end
  note_peaks(world)
end

-- The first tick after `tick` that the run has to play out whole: the end of the minute, which it records, and the ticks at which the belt of the
-- product becomes full or free.
---@param tick integer
---@param options table
---@return integer
local function next_fixed_tick(tick, options)
  local fixed = (math.floor(tick / TICKS_PER_MINUTE) + 1) * TICKS_PER_MINUTE
  for _, minute in ipairs(options.blocked and {options.blocked.from, options.blocked.to} or {}) do
    if minute * TICKS_PER_MINUTE > tick then
      fixed = math.min(fixed, minute * TICKS_PER_MINUTE)
    end
  end
  return fixed
end

-- How many ticks after a tick in which nothing changed are the same: all of them until the first timer runs out (an inserter on its way, a
-- craft that ends), since an inserter that is idle or has nowhere to put what it holds is waiting for a change, and nothing else moves. Moves
-- every timer on by that many ticks.
---@param world table
---@param tick integer
---@param options table
---@return integer  the ticks that were skipped
local function skip_quiet_ticks(world, tick, options)
  local wait = next_fixed_tick(tick, options) - tick - 1
  for _, machine in ipairs(world.machines) do
    if machine.crafting and machine.left > 0 then
      wait = math.min(wait, machine.left - 1)
    end
  end
  for _, inserter in ipairs(world.inserters) do
    if inserter.state == "go" or inserter.state == "back" then
      wait = math.min(wait, math.ceil(inserter.timer) - 1)
    end
  end
  if wait <= 0 then
    return 0
  end
  for _, machine in ipairs(world.machines) do
    machine.left = machine.crafting and machine.left > 0 and machine.left - wait or machine.left
  end
  for _, inserter in ipairs(world.inserters) do
    inserter.timer = (inserter.state == "go" or inserter.state == "back") and inserter.timer - wait or inserter.timer
  end
  return wait
end

-- Whether anything in the world is on its way: an inserter swinging, a craft running.
---@param world table
---@return boolean
local function has_timers(world)
  for _, machine in ipairs(world.machines) do
    if machine.crafting and machine.left > 0 then
      return true
    end
  end
  for _, inserter in ipairs(world.inserters) do
    if inserter.state == "go" or inserter.state == "back" then
      return true
    end
  end
  return false
end

-- Runs a pair for `options.minutes`. Options: `speed` of the machines (1), `productivity` they have (0), `seed` (what the player put into the
-- input of each machine by hand, 148 at most: `{upper = 40}`), `blocked` (`{from = minute, to = minute}` while which the belt of the product takes
-- nothing), `refuse_output_at` (`{["uranium-235"] = n, ["uranium-238"] = n}`: a machine whose output holds that much of an item takes nothing in;
-- by default the most an output holds, 82 and 4, which is what the owner measured).
-- The model plays out every tick in which something changes and jumps over the ticks in between, which gives what playing out every tick gives
-- (`every_tick = true` does that, which takes much longer). A world in which nothing changes and nothing is on its way is stuck for good, unless
-- the belt of the product is full: the minute it was found is `frozen`. Two machines that both refuse because their outputs are full wait for each
-- other, and only the exports (which need more than the stock in the pair) can open that, so the pair cannot stop for good unless the outputs of
-- the two together hold no more than the stock: with outputs of 82 each, the 164 the two hold are above the stock of 160, by 4. `peak` is the most
-- uranium-235 an input and an output held in the run.
---@param pair table  from `model.read_pair`
---@param options {minutes: integer, speed?: number, productivity?: number, seed?: table<string, integer>, blocked?: {from: number, to: number}, refuse_output_at?: table<string, integer>, every_tick?: boolean}
---@return {series: {crafts: integer, exported: integer}[], first_export: number|nil, frozen: number|nil, peak: {in235: integer, out235: integer}, world: table}
function model.run(pair, options)
  local world = new_world(pair, options)
  local craft_ticks = math.floor(TICKS_PER_MINUTE / (options.speed or 1) + 0.5)
  local series, first_export, frozen, tick, last_tick = {{crafts = 0, exported = 0}}, nil, nil, 0, options.minutes * TICKS_PER_MINUTE
  while tick < last_tick do
    tick = tick + 1
    local changes = world.changes
    advance(world, options, tick, craft_ticks)
    first_export = first_export or (world.exported > 0 and tick / TICKS_PER_MINUTE or nil)
    if tick % TICKS_PER_MINUTE == 0 then
      series[#series + 1] = {crafts = total_crafts(world), exported = world.exported}
    end
    if world.changes == changes and not world.blocked and not has_timers(world) then
      frozen = frozen or tick / TICKS_PER_MINUTE
    end
    if world.changes == changes and not options.every_tick then
      tick = tick + skip_quiet_ticks(world, tick, options)
    end
  end
  return {series = series, first_export = first_export, frozen = frozen, peak = world.peak, world = world}
end

-- What the pair crafted and exported a minute, on average, from the end of minute `from` to the end of minute `to` of a run.
---@param result {series: {crafts: integer, exported: integer}[]}
---@param from integer
---@param to integer
---@return {crafts: number, exported: number}
function model.rate(result, from, to)
  local first, last = result.series[from + 1], result.series[to + 1]
  return {crafts = (last.crafts - first.crafts) / (to - from), exported = (last.exported - first.exported) / (to - from)}
end

return model
