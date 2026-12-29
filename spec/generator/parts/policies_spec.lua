-- spec/generator/parts/policies_spec.lua
-- The policies of the generator (scripts/generator/parts/policies.lua): what each area prefers by default, how a call of the generator runs with others in
-- place of the default ones, and that a policy given to `generator.generate` changes what is built, and the next call without it does not feel it.
---@diagnostic disable: undefined-field  -- luassert's `assert` has fields (`assert.are`, `assert.is_nil`, ...) the editor cannot see
---@diagnostic disable: need-check-nil  -- the assertion before each use fails the test first if the result is nil
---@diagnostic disable: global-in-non-module  -- `_G.prototypes = ...` is how a spec fakes the game's global (see spec/support/generator_helpers.lua)

local builders = require("spec.support.builders")
local generator = require("scripts.generator")
local planner = require("scripts.planner")
local policies = require("scripts.generator.parts.policies")
local uranium_game = require("spec.support.uranium_game")

local a_recipe, a_machine, amount_of, fake_force = builders.a_recipe, builders.a_machine, builders.amount_of, builders.fake_force
local count_named, entities_named = builders.count_named, builders.entities_named

local AREAS = {
  "belt", "pole", "chest", "beacon", "lamp", "panel", "pipe", "pipe_to_ground", "pump", "inserter", "machine", "fuel", "boiler", "module", "module_tier", "maker",
  "leftover", "energy_source",
}

-- The first of the candidates: a policy that prefers the weakest.
local function weakest(candidates)
  return candidates[1]
end

describe("policies", function()
  describe("the shipped policies", function()
    local slowest = policies.shipped.belt.slowest
    local TIERS = {{speed = 1}, {speed = 2}, {speed = 3}} -- weakest first, as the candidates come

    it("have an id of their own, which the default of their area has not, so that a call can take one", function()
      assert.are_not.equal(policies.defaults.belt.id, slowest.id)
    end)

    it("take the weakest tier of those that carry the flow for a place of a recipe on belts, and the best for the rest of the blueprint", function()
      assert.are.equal(TIERS[1], slowest.choose(TIERS, {place = "output"}))
      assert.are.equal(TIERS[1], slowest.choose(TIERS, {place = "band"}))
      assert.are.equal(TIERS[3], slowest.choose(TIERS, {}))
      assert.are.equal(TIERS[3], slowest.choose(TIERS))
    end)
  end)

  describe("the defaults", function()
    it("have a policy for every area, which is what the generator does when the player picks none", function()
      for _, area in ipairs(AREAS) do
        assert.are.equal(policies.defaults[area], policies.of(area), area)
        assert.are.equal("best", policies.of(area).id, area)
      end
    end)

    it("name no area that is not one of the eighteen, or the chest and the tank of the product, or what is unlocked", function()
      local count = 0
      for _ in pairs(policies.defaults) do
        count = count + 1
      end

      assert.are.equal(#AREAS + 3, count)
      assert.has_error(function() policies.of("rocket") end)
    end)

    it("put the product in no chest, which leaves the belt of product open", function()
      assert.are.equal(policies.defaults.product_chest, policies.of("product_chest"))
      assert.is_false(policies.of("product_chest").item)
    end)

    it("count a part as unlocked when it is researched, and only with the policy of what is made, when the force has made one", function()
      assert.are.equal(policies.defaults.unlock, policies.of("unlock"))
      assert.is_false(policies.of("unlock").made)
      assert.is_nil(policies.unlock_when_made(false))
      assert.is_nil(policies.unlock_when_made(nil))
      assert.is_true(assert(policies.unlock_when_made(true)).made)
      assert.are_not.equal(policies.defaults.unlock.id, policies.unlock_when_made(true).id)
    end)

    it("put the fluid in no tank, which leaves the pipe of the product open", function()
      assert.are.equal(policies.defaults.product_tank, policies.of("product_tank"))
      assert.is_false(policies.of("product_tank").item)
    end)

    it("use the best of the candidates, which come from the weakest to the best, and none for none", function()
      local candidates = {{name = "first"}, {name = "second"}, {name = "third"}}

      assert.are.equal("third", policies.of("pole").choose(candidates).name)
      assert.is_nil(policies.of("pole").choose({}))
    end)

    it("take the weakest inserter for the plain role, and the best for the others", function()
      local candidates = {{name = "slow"}, {name = "medium"}, {name = "fast"}}
      local choose = policies.of("inserter").choose

      assert.are.equal("slow", choose(candidates, {role = "plain"}).name)
      assert.are.equal("fast", choose(candidates, {role = "fast"}).name)
      assert.are.equal("fast", choose(candidates, {role = "bulk"}).name)
    end)

    it("rank a module by productivity, then speed, then lower consumption, then lower pollution, and reverse productivity for a leftover", function()
      local keys = policies.of("module").keys
      local module = {productivity = 0.1, speed = -0.05, consumption = 0.4, pollution = 0.1}

      assert.are.same({0.1, -0.05, -0.4, -0.1}, keys(module))
      assert.are.same({-0.1, -0.05, -0.4, -0.1}, keys(module, {leftover = true}))
    end)

    it("take the kinds of module in the order productivity, speed, efficiency by default", function()
      assert.are.same({"productivity", "speed", "efficiency"}, policies.of("module").kind_order)
    end)

    it("rank a module by the effects in the order the player gives, and take the kinds in the order of the first effect of each", function()
      local ranked = assert(policies.module_ranking({"energy", "speed", "pollution", "productivity"}))
      local module = {productivity = 0.1, speed = -0.05, consumption = 0.4, pollution = 0.2}

      assert.are.same({-0.4, -0.05, -0.2, 0.1}, ranked.keys(module))
      assert.are.same({-0.4, -0.05, -0.2, -0.1}, ranked.keys(module, {leftover = true})) -- productivity is still reversed for a leftover
      assert.are.same({"efficiency", "speed", "productivity"}, ranked.kind_order)
    end)

    it("takes one kind for the effects of energy and of pollution, at the first of them", function()
      assert.are.same({"speed", "efficiency", "productivity"}, policies.module_ranking({"speed", "pollution", "productivity", "energy"}).kind_order)
    end)

    it("gives no policy for the default order, and an id of its own for each other order", function()
      local first = policies.module_ranking({"speed", "productivity", "energy", "pollution"})
      local second = policies.module_ranking({"speed", "energy", "productivity", "pollution"})

      assert.is_nil(policies.module_ranking({"productivity", "speed", "energy", "pollution"}))
      assert.are_not.equal(first.id, second.id)
      assert.are_not.equal(policies.defaults.module.id, first.id)
    end)

    it("refuses an order that is not every effect once", function()
      assert.has_error(function() policies.module_ranking({"productivity", "speed", "energy"}) end)
      assert.has_error(function() policies.module_ranking({"productivity", "speed", "energy", "energy"}) end)
      assert.has_error(function() policies.module_ranking({"productivity", "speed", "energy", "quality"}) end)
    end)

    it("use the tier a row's place in the tree gives it, unchanged, by default", function()
      local tier_for = policies.of("module_tier").tier_for

      assert.are.same({3, 2, 1, 4}, {tier_for(3), tier_for(2), tier_for(1), tier_for(4)})
    end)

    -- The tier its place gives a row (3 for the final step, 2 for its ingredients, 1 for the rest) is put on an allowed tier: the same, else the next lowest that
    -- is allowed, else, when none is lower, the next highest.
    it("allow the tiers that are checked: the tier a row gets is the next lowest allowed when it is not, and the next highest when none is lower", function()
      local function tiers_for(checked)
        local policy = assert(policies.module_tiers(checked))
        return {policy.tier_for(3), policy.tier_for(2), policy.tier_for(1)}
      end

      assert.are.same({3, 1, 1}, tiers_for({1, 3})) -- the 2s become 1s
      assert.are.same({2, 2, 1}, tiers_for({1, 2})) -- the 3s become 2s
      assert.are.same({3, 2, 2}, tiers_for({2, 3})) -- the 1s become 2s
    end)

    it("gives every row the one tier that is allowed when only one is, whichever tier its place gives it", function()
      for _, only in ipairs({1, 2, 3}) do
        local policy = assert(policies.module_tiers({only}))
        assert.are.same({only, only, only}, {policy.tier_for(3), policy.tier_for(2), policy.tier_for(1)})
      end
    end)

    it("gives no tier at all when none is allowed", function()
      local policy = assert(policies.module_tiers({}))

      assert.are.same({0, 0, 0}, {policy.tier_for(3), policy.tier_for(2), policy.tier_for(1)})
    end)

    it("puts a tier beyond the third (a game with more of them) on the next lowest that is allowed", function()
      local policy = assert(policies.module_tiers({1, 2}))

      assert.are.same({2, 2}, {policy.tier_for(4), policy.tier_for(5)})
    end)

    it("gives no policy when every tier is allowed, and an id of its own for each other set, whatever order it is given in", function()
      assert.is_nil(policies.module_tiers({1, 2, 3}))
      assert.is_nil(policies.module_tiers({3, 1, 2}))
      assert.are.equal(policies.module_tiers({3, 1}).id, policies.module_tiers({1, 3}).id)
      assert.are_not.equal(policies.module_tiers({1, 3}).id, policies.module_tiers({1, 2}).id)
      assert.are_not.equal(policies.defaults.module_tier.id, policies.module_tiers({}).id)
    end)

    it("refuses a tier that cannot be allowed, or one allowed twice", function()
      assert.has_error(function() policies.module_tiers({1, 4}) end)
      assert.has_error(function() policies.module_tiers({1, 1}) end)
    end)

    it("name the item of the chest the product goes into, and none for none", function()
      local policy = assert(policies.product_chest("iron-chest"))

      assert.are.equal("iron-chest", policy.item)
      assert.is_nil(policies.product_chest(nil))
      assert.are_not.equal(policies.defaults.product_chest.id, policy.id)
      assert.are_not.equal(policies.product_chest("steel-chest").id, policy.id)
    end)

    it("name the item of the tank the fluid goes into, and none for none", function()
      local policy = assert(policies.product_tank("storage-tank"))

      assert.are.equal("storage-tank", policy.item)
      assert.is_nil(policies.product_tank(nil))
      assert.are_not.equal(policies.defaults.product_tank.id, policy.id)
      assert.are_not.equal(policies.product_tank("tank-of-another-kind").id, policy.id)
      assert.are_not.equal(policies.product_chest("storage-tank").id, policy.id)
    end)

    it("runs a call with the chest in effect, and the default again after it", function()
      local inside = policies.run({product_chest = policies.product_chest("iron-chest")}, function() return policies.of("product_chest").item end)

      assert.are.equal("iron-chest", inside)
      assert.is_false(policies.of("product_chest").item)
    end)

    it("offer every kind of module, but the productivity module for a machine that makes only a leftover", function()
      local offered = policies.of("module").offered
      local available = {productivity = "p", speed = "s", efficiency = "e"}

      assert.are.same(available, offered(available, {}))
      assert.are.same({speed = "s", efficiency = "e"}, offered(available, {leftover = true}))
    end)

    it("prefer a maker of the funnel rank, then one that needs less of the scarce raws, then the first name", function()
      local better = policies.of("maker").better
      local function maker(name, rank, cost)
        return {recipe = {name = name}, rank = rank, cost = cost}
      end

      assert.is_true(better(maker("b", 1, {}), maker("a", 0, {})))
      assert.is_true(better(maker("b", 1, {coal = 1}), maker("a", 1, {coal = 2})))
      assert.is_false(better(maker("a", 1, {coal = 2}), maker("b", 1, {coal = 1})))
      assert.is_true(better(maker("a", 1, {coal = 1, wood = 2}), maker("b", 1, {coal = 2, wood = 1}))) -- neither needs less: the first name
      assert.is_false(better(maker("b", 1, {coal = 1, wood = 2}), maker("a", 1, {coal = 2, wood = 1})))
    end)

    it("prefer the recipe for the leftovers that makes fewer stacks, then takes fewer raw items, then comes first by name", function()
      local better = policies.of("leftover").better

      assert.is_true(better({recipe = "b", stacks = 1, raw_items = 1}, {recipe = "a", stacks = 2, raw_items = 0}))
      assert.is_true(better({recipe = "b", stacks = 1, raw_items = 0}, {recipe = "a", stacks = 1 + 1e-12, raw_items = 1})) -- a tie of stacks
      assert.is_true(better({recipe = "a", stacks = 1, raw_items = 0}, {recipe = "b", stacks = 1, raw_items = 0}))
    end)

    it("rank the energy source electric before burner before heat before none, and lead with nothing, so the speed of a machine comes first", function()
      local energy = policies.of("energy_source")

      assert.are.same({3, 2, 1, 0}, {energy.rank("electric"), energy.rank("burner"), energy.rank("heat"), energy.rank("none")})
      assert.are.same({}, energy.lead({}))
    end)

    it("rank a machine by what it can do before its energy source, which breaks a tie", function()
      local keys = policies.of("machine").keys
      local electric = {productivity_allowed = false, module_slots = 0, crafting_speed = 2, source_kind = "electric", usage = 5}
      local burner = {productivity_allowed = false, module_slots = 0, crafting_speed = 2, source_kind = "burner", usage = 5}
      local faster_burner = {productivity_allowed = false, module_slots = 0, crafting_speed = 3, source_kind = "burner", usage = 5}

      assert.are.same({0, 0, 2, 3, -5}, keys(electric))
      assert.are.same({0, 0, 2, 2, -5}, keys(burner))
      assert.are.same({0, 0, 3, 2, -5}, keys(faster_burner))
    end)
  end)

  describe("the energy source", function()
    local burner_first = {
      id = "burner",
      lead = function(entry) return {entry.source_kind == "burner" and 1 or 0} end,
    }

    it("puts the criteria of lead before those of a machine, and before those of a boiler", function()
      local machine = {productivity_allowed = true, module_slots = 4, crafting_speed = 9, source_kind = "burner", usage = 1}
      local boiler = {target = 165, source_kind = "burner", usage = 1}

      local keys = policies.run({energy_source = burner_first}, function()
        return {policies.of("machine").keys(machine), policies.of("boiler").keys(boiler)}
      end)

      assert.are.same({1, 1, 4, 9, 2, -1}, keys[1])
      assert.are.same({1, -165, 2, -1}, keys[2])
    end)

    it("changes the rank of a kind where it breaks a tie, and leaves what the layouts draw as it was", function()
      local heat_first = {id = "heat", rank = function(kind) return kind == "heat" and 9 or 0 end}
      local lamp = {source_kind = "heat", usage = 2}

      local keys = policies.run({energy_source = heat_first}, function() return policies.of("lamp").keys(lamp) end)

      assert.are.same({9, -2}, keys)
      assert.are.equal(3, policies.drawn_rank("electric"))
      assert.are.equal(1, policies.drawn_rank("heat"))
    end)
  end)

  describe("what a policy is told of the place it chooses for", function()
    local recipes = {
      ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"},
      ["iron-gear-wheel"] = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}},
    }
    local function game()
      _G.prototypes = builders.fake_prototypes{
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = recipes,
      }
    end

    it("gives the policy of the machines the recipe, the item the row makes and the crafting category, for every row of the tree", function()
      game()
      local told = {}

      generator.generate("iron-gear-wheel", 30, fake_force{}, nil, {policies = {machine = {id = "asks", choose = function(candidates, context)
        told[#told + 1] = context.item_name .. " by " .. context.recipe_name .. " in " .. context.category
        return candidates[#candidates]
      end}}})

      table.sort(told)
      assert.are.same({"iron-gear-wheel by iron-gear-wheel in crafting", "iron-plate by iron-plate in smelting"}, told)
    end)

    it("gives the policy of the chests the item that goes into the chest, and the product and the rate of the blueprint", function()
      _G.prototypes = uranium_game.prototypes({recipes = uranium_game.recipes(), kovarex = true})
      local told

      generator.generate("uranium-processing", 0.07, fake_force{locked = {"kovarex-enrichment-process"}}, nil, {policies = {chest = {id = "asks", choose = function(candidates, context)
        told = context
        return candidates[#candidates]
      end}}})

      assert.are.same({item_name = "uranium-238", product_name = "uranium-235", rate_per_minute = 0.07}, told)
    end)

    it("asks the policy of the chests nothing for a blueprint that puts nothing into chests", function()
      game()
      local asked = false

      generator.generate("iron-gear-wheel", 30, fake_force{}, nil, {policies = {chest = {id = "asks", choose = function(candidates)
        asked = true
        return candidates[#candidates]
      end}}})

      assert.is_false(asked)
    end)

    it("refuses with a message, and does not stop, when the policy of the chests gives none for the item that has to go into one", function()
      _G.prototypes = uranium_game.prototypes({recipes = uranium_game.recipes(), kovarex = true})

      local result, message = generator.generate("uranium-processing", 0.07, fake_force{locked = {"kovarex-enrichment-process"}}, nil, {policies = {
        chest = {id = "none", choose = function() return nil end},
      }})

      assert.is_nil(result)
      assert.is_not_nil(message)
    end)
  end)

  describe("running a call with other policies", function()
    it("puts them in effect over the defaults in the call, and the defaults back after it", function()
      local mine = {id = "weakest", choose = weakest}

      local inside = policies.run({pole = mine}, function() return policies.of("pole") end)

      assert.are.equal("weakest", inside.id)
      assert.are.equal(policies.defaults.pole, policies.of("pole"))
      assert.are.equal("default", policies.signature())
    end)

    it("leaves the other areas as they are", function()
      local inside = policies.run({pole = {id = "weakest", choose = weakest}}, function() return policies.of("chest") end)

      assert.are.equal(policies.defaults.chest, inside)
    end)

    it("names the set by the areas that are not default, with the id of each, in order", function()
      local signature = policies.run({pole = {id = "weakest", choose = weakest}, belt = {id = "slowest", choose = weakest}}, policies.signature)

      assert.are.equal("belt=slowest;pole=weakest", signature)
    end)

    it("fills in what a policy leaves out from the default of its area", function()
      local inside = policies.run({pole = {id = "weakest", choose = weakest}}, function() return policies.of("pole") end)

      assert.are.equal(policies.defaults.pole.keys, inside.keys)
      assert.are.equal(weakest, inside.choose)
    end)

    it("gives what the call gives, all of it", function()
      local first, second, third = policies.run({pole = {id = "weakest", choose = weakest}}, function() return 1, nil, 3 end)

      assert.are.same({1, nil, 3}, {first, second, third})
    end)

    it("adds a nested set to the one in effect, and gives the outer one back", function()
      local seen = {}

      policies.run({pole = {id = "weakest", choose = weakest}}, function()
        policies.run({belt = {id = "slowest", choose = weakest}}, function() seen.inner = policies.signature() end)
        seen.outer = policies.signature()
      end)

      assert.are.same({inner = "belt=slowest;pole=weakest", outer = "pole=weakest"}, seen)
    end)

    it("keeps the set in effect for a call given none", function()
      local signature = policies.run({pole = {id = "weakest", choose = weakest}}, function()
        return policies.run(nil, policies.signature)
      end)

      assert.are.equal("pole=weakest", signature)
    end)

    it("puts the defaults back when the call stops with an error, and raises that error", function()
      local ok, message = pcall(policies.run, {pole = {id = "weakest", choose = weakest}}, function() error("a stop of the call", 0) end)

      assert.is_false(ok)
      assert.are.equal("a stop of the call", message)
      assert.are.equal("default", policies.signature())
    end)

    it("refuses an area that does not exist, a policy with no id of its own, and a function the area has no use for", function()
      assert.has_error(function() policies.run({rocket = {id = "x"}}, function() end) end)
      assert.has_error(function() policies.run({pole = {choose = weakest}}, function() end) end)
      assert.has_error(function() policies.run({pole = {id = "best", choose = weakest}}, function() end) end)
      assert.has_error(function() policies.run({pole = {id = "x", better = function() return true end}}, function() end) end)
      assert.are.equal("default", policies.signature())
    end)
  end)

  describe("a policy given to the generator", function()
    -- A game with the three tiers of belts, an assembling machine 1 (no slots) and an assembling machine 2 (two slots), and the first tier of modules.
    local recipes = {
      ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting", productivity = true},
      ["iron-gear-wheel"] = a_recipe{energy = 0.5, ingredients = {amount_of(2, "iron-plate")}, products = {amount_of(1, "iron-gear-wheel")}, productivity = true},
      ["pipe"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate")}, products = {amount_of(1, "pipe")}},
    }
    local function game()
      _G.prototypes = builders.fake_prototypes{
        fast_belts = true, express_belts = true, module_tiers = 1,
        machines = {
          ["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3},
          ["assembling-machine-2"] = a_machine{crafting_speed = 0.75, size = 3, module_slots = 2},
        },
        recipes = recipes,
      }
    end

    -- The names of the modules the entity asks for, one for each slot it fills.
    local function modules_of(entity)
      local names = {}
      for _, request in ipairs(entity.items or {}) do
        for _ in ipairs(request.items.in_inventory) do
          names[#names + 1] = request.id.name
        end
      end
      return names
    end

    it("builds with the best belts by default and with the slowest when the policy of the belts takes the first of the tiers", function()
      game()

      local default = generator.generate("pipe", 100, fake_force{})
      local slowest = generator.generate("pipe", 100, fake_force{}, nil, {policies = {belt = {id = "slowest", choose = weakest}}})

      assert.is_true(count_named(default.entities, "express-transport-belt") > 0)
      assert.are.equal(0, count_named(slowest.entities, "express-transport-belt"))
      assert.is_true(count_named(slowest.entities, "transport-belt") > 0)
    end)

    it("is told what the blueprint is for, the recipe and the rate, so that a policy of the belts can choose by them", function()
      game()
      local told = {}

      generator.generate("pipe", 100, fake_force{}, nil, {policies = {belt = {id = "asks", choose = function(candidates, context)
        told[#told + 1] = context
        return candidates[#candidates]
      end}}})

      assert.are.same({recipe_name = "pipe", rate_per_minute = 100}, told[1]) -- the tier of the blueprint
    end)

    it("is told, for the output belt of each step, which step it is and how much its belt has to carry, so that a policy can choose a tier by the flow", function()
      game()
      local told = {}

      generator.generate("pipe", 100, fake_force{}, nil, {policies = {belt = {id = "asks", choose = function(candidates, context)
        told[#told + 1] = context
        return candidates[#candidates]
      end}}})

      local place
      for _, context in ipairs(told) do
        place = place or (context.place == "output" and context.item_name == "pipe" and context or nil)
      end
      assert.are.equal("output", place.place)
      assert.are.equal("pipe", place.item_name)
      assert.are.equal("pipe", place.recipe_name)
      assert.is_true(place.expected_rate >= 100 and place.expected_rate < 120) -- what the whole machines make, a little over the rate asked
    end)

    it("is told, for each belt of the band that brings in the raw items, the item it carries and how much its busiest lane carries", function()
      game()
      local asked = {}

      generator.generate("pipe", 100, fake_force{}, nil, {policies = {belt = {id = "asks", choose = function(candidates, context)
        if context.place == "band" then
          asked[#asked + 1] = context
        end
        return candidates[#candidates]
      end}}})

      assert.is_true(#asked > 0)
      for _, context in ipairs(asked) do
        assert.is_true(context.item_name == "iron-ore" or context.item_name == "coal") -- what the furnaces take: the ore, and the fuel on the other lane
        assert.is_true(context.expected_rate > 0)
      end
    end)

    -- The best belts for the blueprint, and the slowest that carries what a place has to carry for the belts of the places.
    local slowest_that_carries = policies.shipped.belt.slowest.choose

    it("draws the output belt of a step with the tier the policy chooses for that place, and the rest of the blueprint with the best", function()
      game()

      local default = generator.generate("pipe", 100, fake_force{})
      local by_place = generator.generate("pipe", 100, fake_force{}, nil, {policies = {belt = {id = "by place", choose = slowest_that_carries}}})

      assert.are.equal(0, count_named(default.entities, "transport-belt"))
      assert.is_true(count_named(by_place.entities, "transport-belt") > 0) -- the belt of plates between the furnaces and the machines, and the band
      assert.is_true(count_named(by_place.entities, "express-transport-belt") < count_named(default.entities, "express-transport-belt"))
      assert.are.equal(#default.entities, #by_place.entities) -- nothing moved or came or went: only belts were renamed
    end)

    it("offers the policy for a place only the tiers whose lane carries what the place has to carry", function()
      game()
      local offered = {}

      generator.generate("pipe", 100, fake_force{}, nil, {policies = {belt = {id = "asks", choose = function(candidates, context)
        if context.place then
          offered[#offered + 1] = {candidates = candidates, flow = context.expected_rate}
        end
        return candidates[#candidates]
      end}}})

      assert.is_true(#offered > 0)
      for _, ask in ipairs(offered) do
        for _, tier in ipairs(ask.candidates) do
          assert.is_true(planner.lane_items_per_minute(tier.speed) >= ask.flow)
        end
      end
    end)

    it("gives the belt of plates a slower tier the less it carries: basic under what a lane of it carries, fast under what a lane of that carries, else the best", function()
      game()
      local policy = {policies = {belt = {id = "by place", choose = slowest_that_carries}}}

      local low = generator.generate("pipe", 100, fake_force{}, nil, policy)
      local middle = generator.generate("pipe", 700, fake_force{}, nil, policy)
      local high = generator.generate("pipe", 1200, fake_force{}, nil, policy)

      assert.is_true(count_named(low.entities, "transport-belt") > 0)
      assert.are.equal(0, count_named(low.entities, "fast-transport-belt")) -- nothing at 100 a minute needs more than the basic belt
      assert.is_true(count_named(middle.entities, "fast-transport-belt") > 0)
      assert.is_true(count_named(middle.entities, "transport-belt") > 0) -- the coal, which carries little
      assert.are.equal(0, count_named(middle.entities, "express-transport-belt"))
      assert.is_true(count_named(high.entities, "express-transport-belt") > count_named(middle.entities, "express-transport-belt"))
    end)

    it("draws each belt of the band with a tier by what it carries: the belt of coal, which carries little, is basic where the belts of ore are fast", function()
      game()

      local result = generator.generate("pipe", 700, fake_force{}, nil, {policies = {belt = {id = "by place", choose = slowest_that_carries}}})

      assert.is_true(count_named(result.entities, "transport-belt") > 0) -- the coal
      assert.is_true(count_named(result.entities, "fast-transport-belt") > 0) -- the ore and the plates
      assert.are.equal(0, count_named(result.entities, "express-transport-belt")) -- nothing carries more than a fast belt does
    end)

    it("draws the belts between the columns of a step that eats two things other columns make with the tiers of what they carry, and moves nothing", function()
      _G.prototypes = builders.fake_prototypes{
        fast_belts = true, express_belts = true,
        machines = {["assembling-machine-1"] = a_machine{crafting_speed = 0.5, size = 3}},
        recipes = {
          ["iron-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "iron-ore")}, products = {amount_of(1, "iron-plate")}, category = "smelting"},
          ["copper-plate"] = a_recipe{energy = 3.2, ingredients = {amount_of(1, "copper-ore")}, products = {amount_of(1, "copper-plate")}, category = "smelting"},
          ["copper-cable"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "copper-plate")}, products = {amount_of(2, "copper-cable")}},
          ["circuit"] = a_recipe{energy = 0.5, ingredients = {amount_of(1, "iron-plate"), amount_of(3, "copper-cable")}, products = {amount_of(1, "circuit")}},
        },
      }

      local default = generator.generate("circuit", 100, fake_force{})
      local by_place = generator.generate("circuit", 100, fake_force{}, nil, {policies = {belt = {id = "by place", choose = slowest_that_carries}}})

      assert.are.equal(0, count_named(default.entities, "transport-belt"))
      assert.is_true(count_named(by_place.entities, "transport-belt") > 0)
      assert.are.equal(#default.entities, #by_place.entities)
    end)

    it("draws the underground belts and splitters of a place with its tier too, so that a belt never runs into one of another tier by name", function()
      game()

      local by_place = generator.generate("pipe", 100, fake_force{}, nil, {policies = {belt = {id = "by place", choose = slowest_that_carries}}})

      assert.are.equal(0, count_named(by_place.entities, "underground-belt") * count_named(by_place.entities, "fast-underground-belt"))
    end)

    it("builds the machines of a step with the weakest the policy of the machines takes, and the best by default", function()
      game()

      local default = generator.generate("pipe", 50, fake_force{})
      local weakest_machine = generator.generate("pipe", 50, fake_force{}, nil, {policies = {machine = {id = "weakest", choose = weakest}}})

      assert.is_true(count_named(default.entities, "assembling-machine-2") > 0)
      assert.are.equal(0, count_named(weakest_machine.entities, "assembling-machine-2"))
      assert.is_true(count_named(weakest_machine.entities, "assembling-machine-1") > 0)
    end)

    it("fills the slots with the efficiency modules when the policy of the modules offers no other kind, where productivity modules would go", function()
      game()
      local efficiency_only = {id = "efficiency", offered = function(available) return {efficiency = available.efficiency} end}

      local default = generator.generate("iron-gear-wheel", 30, fake_force{})
      local changed = generator.generate("iron-gear-wheel", 30, fake_force{}, nil, {policies = {module = efficiency_only}})

      assert.are.same({"productivity-module", "productivity-module"}, modules_of(entities_named(default.entities, "assembling-machine-2")[1]))
      assert.are.same({"efficiency-module", "efficiency-module"}, modules_of(entities_named(changed.entities, "assembling-machine-2")[1]))
    end)

    it("fills the slots with speed modules, where productivity modules would go, when the player ranks speed before productivity", function()
      game()
      local speed_first = policies.module_ranking({"speed", "productivity", "energy", "pollution"})

      local default = generator.generate("iron-gear-wheel", 300, fake_force{})
      local changed = generator.generate("iron-gear-wheel", 300, fake_force{}, nil, {policies = {module = speed_first}})

      assert.are.same({"productivity-module", "productivity-module"}, modules_of(entities_named(default.entities, "assembling-machine-2")[1]))
      assert.are.same({"speed-module", "speed-module"}, modules_of(entities_named(changed.entities, "assembling-machine-2")[1]))
    end)

    it("fills every slot of every machine with efficiency modules when the player ranks energy before speed and productivity, and no speed module goes in", function()
      game()
      local energy_first = policies.module_ranking({"energy", "speed", "productivity", "pollution"})

      local changed = generator.generate("iron-gear-wheel", 300, fake_force{}, nil, {policies = {module = energy_first}})

      local machines = entities_named(changed.entities, "assembling-machine-2")
      assert.is_true(#machines > 1)
      for _, machine in ipairs(machines) do
        assert.are.same({"efficiency-module", "efficiency-module"}, modules_of(machine))
      end
    end)

    it("does not leave its policy behind: the call after it, with none, builds as it did before", function()
      game()
      local before = generator.generate("pipe", 100, fake_force{})

      generator.generate("pipe", 100, fake_force{}, nil, {policies = {belt = {id = "slowest", choose = weakest}, machine = {id = "weakest", choose = weakest}}})
      local after = generator.generate("pipe", 100, fake_force{})

      assert.are.same(before.entities, after.entities)
      assert.are.equal(before.description, after.description)
    end)

    it("tells the policies of the inserters, the modules and the beacons which row of the tree they choose for, and the blueprint where it is for the whole of it", function()
      game()
      local rows = {inserter = {}, module = {}, whole = {}}
      local function asks(into)
        return function(candidates, context)
          local seen = context.item_name and rows[into] or rows.whole
          seen[context.item_name or context.recipe_name] = true
          return candidates[#candidates]
        end
      end

      generator.generate("pipe", 100, fake_force{}, nil, {policies = {
        inserter = {id = "asks-inserter", choose = asks("inserter")}, module = {id = "asks-module", choose = asks("module")},
      }})

      assert.are.same({pipe = true, ["iron-plate"] = true}, rows.inserter)
      assert.are.same({pipe = true, ["iron-plate"] = true}, rows.module)
      assert.is_true(rows.whole.pipe) -- the job: a call with the recipe and the rate and no row
    end)

    it("is given to the line under the rate field too, which says how much the blueprint makes", function()
      game()

      local default = generator.max_rate_message("pipe", fake_force{})
      local slowest = generator.max_rate_message("pipe", fake_force{}, nil, {policies = {belt = {id = "slowest", choose = weakest}}})

      assert.are_not.same(default, slowest) -- a basic belt carries less than an express one
    end)
  end)
end)
