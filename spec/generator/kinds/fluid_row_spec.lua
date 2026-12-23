-- spec/generator/kinds/fluid_row_spec.lua
-- A fluid made from a fluid (scripts/generator/kinds/fluid_row.lua).
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local validator = require("spec.support.blueprint_validator")
local grid = require("scripts.grid")

local fake_prototypes = builders.fake_prototypes
local a_recipe = builders.a_recipe
local a_machine = builders.a_machine
local fake_force = builders.fake_force
local amount_of = builders.amount_of
local fluid_of = builders.fluid_of
local count_named = builders.count_named

describe("generator", function()
  describe("a fluid made from a fluid, in a row of oil refineries", function()
    -- 100 crude oil make 45 petroleum gas in 5 s: a refinery of speed 1 makes 540 a minute and takes 1,200 crude oil. The refinery is
    -- 5 x 5. The game gives each pipe connection as the tile of the machine it is on, at its edge, and the way it points: the two
    -- that take a fluid are on the bottom row (one tile either side of the middle) and point south, the three that give one are on
    -- the top row and point north. The pipes stand on the tiles outside, under it and above it.
    local north, south, west = defines.direction.north, defines.direction.south, defines.direction.west
    local east = defines.direction.east
    local basic = a_recipe{energy = 5, ingredients = {fluid_of(100, "crude-oil")}, products = {fluid_of(45, "petroleum-gas")}, category = "oil-processing"}
    local advanced = a_recipe{
      energy = 5, ingredients = {fluid_of(100, "crude-oil"), fluid_of(50, "water")},
      products = {fluid_of(25, "heavy-oil"), fluid_of(45, "light-oil"), fluid_of(55, "petroleum-gas")}, category = "oil-processing",
    }
    local two_fluids = a_recipe{
      energy = 5, ingredients = {fluid_of(100, "crude-oil"), fluid_of(50, "water")}, products = {fluid_of(45, "petroleum-gas")}, category = "oil-processing",
    }
    local PIPES = {
      {production_type = "input", position = {x = -1, y = 2}, direction = south}, {production_type = "input", position = {x = 1, y = 2}, direction = south},
      {production_type = "output", position = {x = -2, y = -2}, direction = north}, {production_type = "output", position = {x = 0, y = -2}, direction = north},
      {production_type = "output", position = {x = 2, y = -2}, direction = north},
    }

    local AMPLE_PUMP = 100 -- a tick: more than the crude oil of any row here, so that the length of its pipes is what limits it

    local function refinery(changes)
      return a_machine(builders.merged({crafting_speed = 1, size = 5, pipe_boxes = PIPES}, changes))
    end

    local function oil_game(changes)
      return fake_prototypes(builders.merged({
        machines = {["oil-refinery"] = refinery()},
        recipes = {["basic-oil-processing"] = basic},
      }, changes))
    end

    local function catalog()
      local entries = builders.a_catalog{}
      entries["oil-refinery"] = {
        kind = "machine", width = 5, height = 5, needs_power = true,
        fluid_connections = {input = {{x = 1, y = 5}, {x = 3, y = 5}}, output = {{x = 0, y = -1}, {x = 2, y = -1}, {x = 4, y = -1}}},
      }
      return entries
    end

    it("builds as many refineries as the rate needs, which make a little more than asked", function()
      _G.prototypes = oil_game()

      local result = generator.generate("basic-oil-processing", 1000)

      assert.are.equal(2, count_named(result.entities, "oil-refinery")) -- 1000 / 540 = 1.85
    end)

    it("sets the recipe on every refinery", function()
      _G.prototypes = oil_game()

      local result = generator.generate("basic-oil-processing", 1000)

      local recipes = {}
      for _, refinery_entity in ipairs(builders.entities_named(result.entities, "oil-refinery")) do
        recipes[#recipes + 1] = refinery_entity.recipe
      end
      assert.are.same({"basic-oil-processing", "basic-oil-processing"}, recipes)
    end)

    it("says what the refineries make and what they take a minute", function()
      _G.prototypes = oil_game()

      local result = generator.generate("basic-oil-processing", 1000)

      -- 2 refineries make 1,080, in 24 crafts a minute of 100 crude oil
      assert.are.same({"blueprint-generation.generated", "1080", {"fluid-name.petroleum-gas"},
        {"", {"blueprint-generation.raw-amount", "2400", {"fluid-name.crude-oil"}}}}, result.message)
    end)

    it("describes the blueprint with its refineries", function()
      _G.prototypes = oil_game()

      local result = generator.generate("basic-oil-processing", 1000)

      assert.are.equal("petroleum-gas: 1080 per minute from 2 x oil-refinery", result.description)
    end)

    it("builds a blueprint that passes the validator: powered, wired, and two networks of pipes, each with an open end", function()
      _G.prototypes = oil_game()

      local result = generator.generate("basic-oil-processing", 1000)

      assert.are.same({}, validator.validate(result.entities, catalog()))
    end)

    it("builds from the recipe the config names when another recipe makes the fluid too", function()
      _G.prototypes = oil_game{recipes = {["basic-oil-processing"] = basic, ["advanced-oil-processing"] = advanced}}

      local result = generator.generate("basic-oil-processing", 1000)

      assert.are.equal(2, count_named(result.entities, "oil-refinery"))
    end)

    it("names the most a row makes, which is as many refineries as stand in 320 tiles, the length a run of pipes may have", function()
      _G.prototypes = oil_game{pumping_speed = AMPLE_PUMP}

      -- 64 refineries of 5 tiles, and 64 x 540 petroleum gas
      assert.are.same({"blueprint-generation.max-rate", "34560"}, generator.max_rate_message("basic-oil-processing"))
    end)

    it("names fewer for a larger refinery", function()
      -- a refinery of 21 tiles: 15 in 320, and its connections as the game gives them for that size
      local big = {
        {production_type = "input", position = {x = -1, y = 10}, direction = south}, {production_type = "input", position = {x = 1, y = 10}, direction = south},
        {production_type = "output", position = {x = -2, y = -10}, direction = north}, {production_type = "output", position = {x = 0, y = -10}, direction = north},
        {production_type = "output", position = {x = 2, y = -10}, direction = north},
      }
      _G.prototypes = oil_game{small_pole_wire_distance = 21, machines = {["oil-refinery"] = refinery{size = 21, pipe_boxes = big}}}

      assert.are.same({"blueprint-generation.max-rate", "8100"}, generator.max_rate_message("basic-oil-processing")) -- 15 x 540
    end)

    it("allows the most a row makes", function()
      _G.prototypes = oil_game{pumping_speed = AMPLE_PUMP}

      local result = generator.generate("basic-oil-processing", 34560)

      assert.are.equal(64, count_named(result.entities, "oil-refinery"))
    end)

    it("reads where the pipes connect from the game, as tiles from the top-left of the machine", function()
      -- a refinery that takes its fluid at the west end of its bottom side and gives its own at the east of its top side. The game
      -- gives the positions from the centre: -2 and 1 across are the tiles 0 and 3 (floor(2.5 - 2), floor(2.5 + 1)), 2 and -2 down
      -- the rows 4 and 0, the bottom and the top row of the machine, so that the pipes are on the rows 5 and -1 beside them
      local lopsided = {
        {production_type = "input", position = {x = -2, y = 2}, direction = south}, {production_type = "output", position = {x = 1, y = -2}, direction = north},
      }
      _G.prototypes = oil_game{machines = {["oil-refinery"] = refinery{pipe_boxes = lopsided}}}
      local entries = catalog()
      entries["oil-refinery"].fluid_connections = {input = {{x = 0, y = 5}}, output = {{x = 3, y = -1}}}

      local result = generator.generate("basic-oil-processing", 1000)

      -- two refineries, 5 tiles apart, in a row that is turned: the pipe that takes the fluid out is in the column 7, from the tile of
      -- the first connection to that of the last refinery (3 to 8); the pipe that brings it in is in the column 1, from the north end
      -- to the tile of the connection of the last refinery (0 to 5)
      local out_column, in_column = builders.body_rows_in_column(result.entities, "pipe", 7), builders.body_rows_in_column(result.entities, "pipe", 1)
      assert.are.same({builders.range(3, 8), builders.range(0, 5)}, {out_column, in_column})
      assert.are.same({}, validator.validate(result.entities, entries))
    end)

    it("stacks the refineries from north to south, turned to face east, the fluid coming in at the north end", function()
      _G.prototypes = oil_game()

      local result = generator.generate("basic-oil-processing", 1000)

      local refineries = builders.entities_named(result.entities, "oil-refinery")
      local tiles = {}
      for _, refinery_entity in ipairs(refineries) do
        local tile = grid.top_left_tile(refinery_entity.position, 5, 5)
        tiles[#tiles + 1] = {tile.x, tile.y, refinery_entity.direction}
      end
      table.sort(tiles, function(a, b) return a[2] < b[2] end)
      -- the crude oil pipe is the column 1 on their west, from the north end of the blueprint, and the petroleum gas pipe the column 7
      assert.are.same({{2, 0, east}, {2, 5, east}}, tiles)
      assert.are.same({builders.range(0, 8), builders.range(0, 9)}, {builders.body_rows_in_column(result.entities, "pipe", 1), builders.body_rows_in_column(result.entities, "pipe", 7)})
    end)

    it("takes the start of the crude oil pipe to the top left corner, up above the blueprint and west to the edge, as the belts start there", function()
      _G.prototypes = oil_game()

      local result = generator.generate("basic-oil-processing", 1000)

      -- the pipe goes up from the tile (1, 0) to the row -1 and west along it: the tiles (0, -1) and (1, -1), the end open to the west
      local above = {}
      for _, pipe in ipairs(builders.entities_named(result.entities, "pipe")) do
        local tile = grid.top_left_tile(pipe.position)
        if tile.y < 0 then
          above[#above + 1] = {tile.x, tile.y}
        end
      end
      table.sort(above, function(a, b) return a[1] < b[1] end)
      assert.are.same({{0, -1}, {1, -1}}, above)
    end)

    it("keeps the tile west of the entry of the crude oil pipe free of lamps, where the player joins it", function()
      _G.prototypes = oil_game()
      local lights = require("scripts.lights")
      local add, told = lights.add, nil
      lights.add = function(entities, options) told = options return add(entities, options) end

      generator.generate("basic-oil-processing", 1000, fake_force{})
      lights.add = add

      assert.are.same({{x = -3, y = -1}}, told.free_tiles)
    end)

    it("puts a display panel with the crude oil beside the entry at the top left corner, above it, once the force has unlocked it", function()
      _G.prototypes = oil_game()

      local result = generator.generate("basic-oil-processing", 1000, fake_force{})

      local panels = {}
      for _, panel in ipairs(builders.entities_named(result.entities, "display-panel")) do
        local tile = grid.top_left_tile(panel.position)
        panels[#panels + 1] = {tile.x, tile.y, panel.icon.type, panel.icon.name}
      end
      table.sort(panels, function(a, b) return a[1] < b[1] end)
      assert.are.same({{-2, -2, "fluid", "crude-oil"}}, panels)
    end)

    it("has no panels without the force's display panel, nor without a force", function()
      _G.prototypes = oil_game()

      local locked = generator.generate("basic-oil-processing", 1000, fake_force{locked = {"display-panel"}})
      local none = generator.generate("basic-oil-processing", 1000)

      assert.are.same({0, 0}, {count_named(locked.entities, "display-panel"), count_named(none.entities, "display-panel")})
    end)

    it("builds with a wire exactly as long as a machine is wide, which reaches from the pole of one machine to the next", function()
      _G.prototypes = oil_game{small_pole_wire_distance = 5}

      local result = generator.generate("basic-oil-processing", 1000)

      assert.are.equal(2, count_named(result.entities, "oil-refinery"))
    end)

    it("gives the planner the crafting speed of the refinery from the game", function()
      -- a refinery of speed 2 makes 1,080 gas a minute: 64 of them in 320 tiles
      _G.prototypes = oil_game{pumping_speed = AMPLE_PUMP, machines = {["oil-refinery"] = refinery{crafting_speed = 2}}}

      local result = generator.generate("basic-oil-processing", 1000)

      assert.are.same({"petroleum-gas: 1080 per minute from 1 x oil-refinery", {"blueprint-generation.max-rate", "69120"}},
        {result.description, generator.max_rate_message("basic-oil-processing")})
    end)

    it("keeps the lamps off the machines and the pipes", function()
      _G.prototypes = oil_game()
      local lit = generator.generate("basic-oil-processing", 1000, fake_force{})

      local problems = validator.validate(lit.entities, catalog())

      assert.is_true(count_named(lit.entities, "small-lamp") > 0)
      assert.are.same({}, problems)
    end)

    it("refuses a rate that needs more refineries than stand in the length of a run of pipes, naming the most", function()
      _G.prototypes = oil_game{pumping_speed = AMPLE_PUMP}

      local result, error_message = generator.generate("basic-oil-processing", 34561)

      assert.are.same({nil, {"blueprint-generation.error-rate-too-high", "34560"}}, {result, error_message})
    end)

    it("refuses a fluid whose recipe the force has not unlocked, naming the fluid", function()
      _G.prototypes = oil_game()

      local result, error_message = generator.generate("basic-oil-processing", 1000, fake_force{locked = {"basic-oil-processing"}})

      assert.are.same({nil, {"blueprint-generation.error-locked", {"fluid-name.petroleum-gas"}}}, {result, error_message})
    end)

    it("builds with the medium pole once the force has unlocked it", function()
      _G.prototypes = oil_game()

      local result = generator.generate("basic-oil-processing", 1000, fake_force{})

      assert.are.same({3, 0}, {count_named(result.entities, "medium-electric-pole"), count_named(result.entities, "small-electric-pole")})
    end)

    it("puts lamps on the blueprint once the force has unlocked the small lamp", function()
      _G.prototypes = oil_game()

      local lit = generator.generate("basic-oil-processing", 1000, fake_force{})
      local dark = generator.generate("basic-oil-processing", 1000, fake_force{locked = {"small-lamp"}})

      assert.is_true(count_named(lit.entities, "small-lamp") > 0)
      assert.are.equal(0, count_named(dark.entities, "small-lamp"))
    end)

    -- The game with the refinery's fluid boxes as given.
    local function with_boxes(boxes)
      return {machines = {["oil-refinery"] = refinery{pipe_boxes = boxes}}}
    end

    local refused = {
      {label = "the pipe connections of what it takes and of what it gives are on the same side of the machine", message = "error-fluid-row-pipes",
        game = with_boxes{{production_type = "input", position = {x = 1, y = 2}, direction = south},
          {production_type = "output", position = {x = -1, y = 2}, direction = south}}},
      {label = "the pipe connections of what it takes are in two rows, one on each side of the machine", message = "error-fluid-row-pipes",
        game = with_boxes{{production_type = "input", position = {x = 1, y = 2}, direction = south},
          {production_type = "input", position = {x = 1, y = -2}, direction = north}, {production_type = "output", position = {x = 0, y = -2}, direction = north}}},
      {label = "a pipe connection is at a side of the machine", message = "error-fluid-row-pipes",
        game = with_boxes{{production_type = "input", position = {x = -2, y = 0}, direction = west},
          {production_type = "output", position = {x = 0, y = -2}, direction = north}}},
      {label = "the machine gives no fluid", message = "error-fluid-row-pipes",
        game = with_boxes{{production_type = "input", position = {x = 1, y = 2}, direction = south}}},
      {label = "its recipe takes two fluids", message = "error-fluid-row-recipe", game = {recipes = {["basic-oil-processing"] = two_fluids}}},
      {label = "its recipe takes an item as well", message = "error-fluid-row-recipe", game = {recipes = {["basic-oil-processing"] = a_recipe{
        energy = 5, ingredients = {fluid_of(100, "crude-oil"), amount_of(1, "iron-plate")}, products = {fluid_of(45, "petroleum-gas")}, category = "oil-processing"}}}},
      {label = "its recipe makes two products", message = "error-fluid-row-recipe", game = {recipes = {["basic-oil-processing"] = a_recipe{
        energy = 5, ingredients = {fluid_of(100, "crude-oil")}, products = {fluid_of(45, "petroleum-gas"), fluid_of(5, "light-oil")}, category = "oil-processing"}}}},
      {label = "the pole of the blueprint reaches one tile only, which does not power a machine from beyond its pipes", message = "error-fluid-row-poles",
        game = {small_pole_supply_distance = 1.5}},
      {label = "the wire of the pole is shorter than a machine is wide", message = "error-fluid-row-poles", game = {small_pole_wire_distance = 4}},
    }

    for _, case in ipairs(refused) do
      it("refuses the fluid, saying which part cannot be laid out, when " .. case.label, function()
        _G.prototypes = oil_game(case.game)

        local result, error_message = generator.generate("basic-oil-processing", 1000)

        assert.are.same({nil, {"blueprint-generation." .. case.message, {"fluid-name.petroleum-gas"}}}, {result, error_message})
      end)
    end

    it("leaves out a pipe connection that is not an ordinary one, which an underground pipe's is not", function()
      local boxes = {table.unpack(PIPES)}
      boxes[#boxes + 1] = {production_type = "input", position = {x = -2, y = 0}, direction = west, connection_type = "underground"}
      _G.prototypes = oil_game(with_boxes(boxes))

      local result = generator.generate("basic-oil-processing", 1000)

      assert.are.equal(2, count_named(result.entities, "oil-refinery"))
    end)

    describe("a pipe connection the game gives in a way that is not understood stops the generator with a message", function()
      local function generate_with(box)
        _G.prototypes = oil_game(with_boxes{box})
        return function() generator.generate("basic-oil-processing", 1000) end
      end

      it("when it gives no position", function()
        local generate = generate_with{production_type = "input", direction = south, no_position = true}

        assert.has_error(generate, "generator: the game does not give the position of a pipe connection of the machine")
      end)

      it("when it points in a direction that is not north, east, south or west", function()
        local generate = generate_with{production_type = "input", position = {x = 1, y = 2}, direction = "northeast"}

        assert.has_error(generate, "generator: the game gives a pipe connection of the machine a direction other than north, east, south or west")
      end)

      it("when its position is the tile of the pipe outside the machine, not the tile of the machine at its edge", function()
        -- {x = 1, y = 3} is the tile 3,5, under the machine, and south of it 3,6: neither is a tile at the edge of the machine
        local generate = generate_with{production_type = "input", position = {x = 1, y = 3}, direction = south}

        assert.has_error(generate, "generator: a pipe connection of the machine is on the tile 3,5 and points to the tile 3,6, which is not from a tile at the edge of the machine to one outside it (5 tiles on a side)")
      end)

      it("when its position is the tile past the east edge of the machine", function()
        -- {x = 3, y = 2} is the tile 5,4, one column past the machine of 5 tiles, and south of it 5,5: not a tile of the machine
        local generate = generate_with{production_type = "input", position = {x = 3, y = 2}, direction = south}

        assert.has_error(generate, "generator: a pipe connection of the machine is on the tile 5,4 and points to the tile 5,5, which is not from a tile at the edge of the machine to one outside it (5 tiles on a side)")
      end)

      it("when it points into the machine", function()
        -- {x = 1, y = -2} is the tile 3,0, on the top row, and pointing south it goes to the tile 3,1, inside the machine
        local generate = generate_with{production_type = "input", position = {x = 1, y = -2}, direction = south}

        assert.has_error(generate, "generator: a pipe connection of the machine is on the tile 3,0 and points to the tile 3,1, which is not from a tile at the edge of the machine to one outside it (5 tiles on a side)")
      end)
    end)

    it("refuses a refinery that is not square", function()
      _G.prototypes = oil_game{machines = {["oil-refinery"] = refinery{height = 4}}}

      local result, error_message = generator.generate("basic-oil-processing", 1000)

      assert.are.same({nil, {"blueprint-generation.error-unsupported-machine"}}, {result, error_message})
    end)

    it("refuses a refinery that burns fuel, which a row of poles does not power", function()
      _G.prototypes = oil_game{machines = {["oil-refinery"] = refinery{burns = {"chemical"}}}}

      local result, error_message = generator.generate("basic-oil-processing", 1000)

      assert.are.same({nil, {"blueprint-generation.error-unsupported-energy"}}, {result, error_message})
    end)

    it("refuses the fluid when the game has no pipe", function()
      _G.prototypes = oil_game{missing_entities = {"pipe"}}

      local result, error_message = generator.generate("basic-oil-processing", 1000)

      assert.are.same({nil, {"blueprint-generation.error-missing-prototype"}}, {result, error_message})
    end)

    it("refuses a fluid that is not a recipe of the game, naming it", function()
      _G.prototypes = oil_game()

      local result, error_message = generator.generate("crude-oil", 1000)

      assert.are.same({nil, {"blueprint-generation.error-no-recipe", {"fluid-name.crude-oil"}}}, {result, error_message})
    end)
  end)
end)
