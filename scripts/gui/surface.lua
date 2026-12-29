-- scripts/gui/surface.lua
-- The preview of a blueprint in the window: its entities are built for real, as the game would, on a surface of its own for each player that nothing else uses, with a
-- floor of lab tiles and in daylight, and a camera in the window looks at them (scripts/gui/preview.lua). The surface is cleared when the window closes, so that the
-- entities are not kept in the saved game. They belong to a force of their own, whose research is all done, so that the blueprint's entities can be built and what
-- the player's force has made or built (the statistics that the unlock policy of what is made reads) is not changed by a preview. Everything that needs the game
-- runs in event handlers, never while control.lua is first loading; `preview.extent_of`, `preview.view_for`, `preview.fit`, `preview.zoomed` and `preview.panned` need none.

local preview = {}

local FORCE_NAME = "blueprint-generation-preview"
local SURFACE_PREFIX = "blueprint-generation-preview-" -- and the key of the player
local PIXELS_PER_TILE = 32 -- what the camera shows of a tile at a zoom of 1
local MARGIN = 2 -- tiles left round what is shown
local CHUNK = 32 -- tiles
local CHUNK_MARGIN = 10 -- tiles that are generated beyond the entities, for the size of the biggest of them (the rocket silo is 9 x 9)
-- The zooms the preview allows. Further out than the least the engine draws the chart (map) view instead of the world (the furthest game view of
-- `LuaPlayer.zoom_limits`, which can be set as a fixed zoom or from the shape of the window, or not at all), which is black for the surface of a preview, which nobody
-- has charted: the view went black at a zoom of 0.078 and not at 0.117, so the least is a little above the last.
local MIN_ZOOM, MAX_ZOOM = 0.12, 2
local ZOOM_STEP = 1.5 -- times, for each press of a zoom button
local PAN_STEP = 0.25 -- of what the view shows, for each press of an arrow
local MIN_VIEW, MAX_VIEW = 400, 800 -- pixels, the width of the view
local VIEW_OF_HEIGHT, VIEW_OF_WIDTH = 0.6, 0.45 -- of the screen
local VIEW_RATIO = 0.75 -- the height of the view, of its width

---@class bpgen.PreviewBox
---@field left number
---@field top number
---@field right number
---@field bottom number

---@class bpgen.PreviewBuilt
---@field surface_index integer  of the surface the entities are on, for the camera
---@field box bpgen.PreviewBox  of all the entities, in the tiles of that surface
---@field count integer  of entities built

-- How far apart the entities of a blueprint are: the least and the most of their positions, as a box, and its width and height.
---@param entities table[]  blueprint entities, each with a `position`
---@return bpgen.PreviewBox
function preview.extent_of(entities)
  assert(#entities > 0, "preview: a blueprint with no entity has nothing to show")
  local box = {left = math.huge, top = math.huge, right = -math.huge, bottom = -math.huge}
  for _, entity in ipairs(entities) do
    local x, y = entity.position.x, entity.position.y
    box.left, box.right = math.min(box.left, x), math.max(box.right, x)
    box.top, box.bottom = math.min(box.top, y), math.max(box.bottom, y)
  end
  return box
end

---@class bpgen.PreviewView
---@field width integer  the pixels across
---@field height integer  the pixels down

-- How big the view of the preview is, from the screen of the player: the width is the smaller of 0.6 of the height and 0.45 of the width of the screen, in the pixels
-- the game's GUI uses (the screen less its scale), between 400 and 800, and the height is 0.75 of it: a blueprint is more often wide than high, and the main panel
-- is beside it. The screen is `LuaPlayer.display_resolution` and `LuaPlayer.display_scale`.
---@param resolution {width: number, height: number}  of the screen, in pixels
---@param scale number  of the game's GUI, 1 for 100%
---@return bpgen.PreviewView
function preview.view_for(resolution, scale)
  local wanted = math.min(resolution.height * VIEW_OF_HEIGHT, resolution.width * VIEW_OF_WIDTH) / scale
  local width = math.floor(math.min(math.max(wanted, MIN_VIEW), MAX_VIEW))
  return {width = width, height = math.floor(width * VIEW_RATIO)}
end

-- Where a camera with a view of that size has to look, and how far it has to zoom, for a box to fill it with a little round it: the middle of the box and the zoom at
-- which both the width and the height of the box fit, within the zooms the preview allows (a box too big for the furthest is shown from its middle, and the arrows
-- reach the rest). The camera shows 32 pixels of a tile at a zoom of 1.
---@param box bpgen.PreviewBox  the box, counted in tiles
---@param view bpgen.PreviewView
---@return MapPosition position
---@return number zoom
function preview.fit(box, view)
  local wide, high = box.right - box.left + 2 * MARGIN, box.bottom - box.top + 2 * MARGIN
  local zoom = math.min(view.width / wide, view.height / high) / PIXELS_PER_TILE
  return {x = (box.left + box.right) / 2, y = (box.top + box.bottom) / 2}, math.min(math.max(zoom, MIN_ZOOM), MAX_ZOOM)
end

-- The zoom after one press of a zoom button: 1.5 times as much to come in, or a third less to go out, within the zooms the preview allows.
---@param zoom number
---@param way integer  1 to come in, -1 to go out
---@return number
function preview.zoomed(zoom, way)
  return math.min(math.max(zoom * ZOOM_STEP ^ way, MIN_ZOOM), MAX_ZOOM)
end

-- Where the camera looks after one press of an arrow: a quarter of what the view shows at that zoom, to the side or up or down.
---@param position MapPosition  where it looks, in tiles
---@param zoom number
---@param view bpgen.PreviewView
---@param across integer  -1 to the left, 1 to the right, 0 neither
---@param down integer  -1 up, 1 down, 0 neither
---@return MapPosition
function preview.panned(position, zoom, view, across, down)
  local scale = PAN_STEP / (PIXELS_PER_TILE * zoom)
  local at = position --[[@as {x: number, y: number}]] -- the camera's position is kept as a table with `x` and `y`
  return {x = at.x + across * view.width * scale, y = at.y + down * view.height * scale}
end

-- The force the entities of the previews belong to: made the first time it is asked for, with every technology researched.
---@return LuaForce
local function preview_force()
  local force = game.forces[FORCE_NAME]
  if not force then
    force = game.create_force(FORCE_NAME)
    force.research_all_technologies()
  end
  return force
end

-- Destroy every entity on a surface, at once: a blueprint cannot be built over entities that are there, and `LuaSurface.clear` takes its entities and chunks only at the end
-- of the tick.
---@param surface LuaSurface
local function destroy_entities(surface)
  for _, entity in ipairs(surface.find_entities_filtered{}) do
    entity.destroy()
  end
end

-- The surface of a player's preview: made the first time, with a floor of lab tiles and no night (set before any chunk is made, so that the chunks come with the lab floor),
-- and with no entity on it.
---@param key integer  the index of the player
---@return LuaSurface
local function preview_surface(key)
  local name = SURFACE_PREFIX .. key
  local surface = game.surfaces[name]
  if not surface then
    surface = game.create_surface(name)
    surface.generate_with_lab_tiles = true
    surface.always_day = true
    surface.show_clouds = false
  end
  destroy_entities(surface)
  return surface
end

-- Take the entities off the surface of a player's preview, if there is one, and keep the chunks, which the next preview is built on.
---@param key integer  the index of the player
function preview.empty(key)
  local surface = game.surfaces[SURFACE_PREFIX .. key]
  if surface then
    destroy_entities(surface)
  end
end

-- Clear the surface of a player's preview, if there is one, for good: the entities go at once, and the chunks at the end of the tick, so that the saved game keeps
-- none of it. Not for a preview that is built in the same tick, whose chunks would go with it: use `preview.empty` for that.
---@param key integer  the index of the player
function preview.clear(key)
  local surface = game.surfaces[SURFACE_PREFIX .. key]
  if surface then
    destroy_entities(surface)
    surface.clear()
  end
end

-- Make the chunks that the entities will stand in, which the game makes at once when asked to.
---@param surface LuaSurface
---@param entities table[]
local function generate_chunks(surface, entities)
  local box = preview.extent_of(entities)
  local half = math.max(box.right - box.left, box.bottom - box.top) / 2
  surface.request_to_generate_chunks({0, 0}, math.ceil((half + CHUNK_MARGIN) / CHUNK))
  surface.force_generate_chunk_requests()
end

-- Put the box of an entity into the box of those before it.
---@param box bpgen.PreviewBox|nil
---@param entity LuaEntity
---@return bpgen.PreviewBox
local function grown(box, entity)
  local taken = entity.bounding_box
  local corner_a, corner_b = taken.left_top --[[@as {x: number, y: number}]], taken.right_bottom --[[@as {x: number, y: number}]]
  local left, top, right, bottom = corner_a.x, corner_a.y, corner_b.x, corner_b.y
  if not box then
    return {left = left, top = top, right = right, bottom = bottom}
  end
  box.left, box.top, box.right, box.bottom = math.min(box.left, left), math.min(box.top, top), math.max(box.right, right), math.max(box.bottom, bottom)
  return box
end

-- Put the modules a ghost asked for into the entity it was brought to life as: reviving leaves them as a request that nothing would fill on a surface with no robots.
---@param entity LuaEntity  the machine or the beacon
---@param plans BlueprintInsertPlan[]  the insert plan of its ghost
local function put_in_modules(entity, plans)
  for _, plan in ipairs(plans) do
    local count = 0
    for _, position in ipairs(plan.items.in_inventory or {}) do
      count = count + (position.count or 1)
    end
    local inventory = assert(entity.get_module_inventory(), "preview: " .. entity.name .. " has no slots for modules")
    local inserted = inventory.insert{name = plan.id.name, quality = plan.id.quality, count = count}
    assert(inserted == count, string.format("preview: %s took %d of %d %s", entity.name, inserted, count, plan.id.name))
  end
end

-- Take away the requests for modules that reviving left on the surface, which are filled in already (`put_in_modules`) and would show as icons over the machines.
---@param surface LuaSurface
local function drop_requests(surface)
  for _, proxy in ipairs(surface.find_entities_filtered{type = "item-request-proxy"}) do
    proxy.destroy()
  end
end

-- Build the entities of a blueprint on the surface of a player's preview, as the game builds a blueprint: ghosts, each brought to life, so that every entity has
-- what its ghost had (the recipe, the direction, the type of an underground belt, the modules). What was in the preview is gone first. The blueprint is built with
-- its middle at the origin of the surface.
---@param key integer  the index of the player
---@param entities table[]  blueprint entities, as the generator makes them
---@return bpgen.PreviewBuilt
function preview.build(key, entities)
  local surface = preview_surface(key)
  generate_chunks(surface, entities)

  local inventory = game.create_inventory(1) -- a blueprint to build from, which nobody holds
  ---@diagnostic disable-next-line: undefined-field  -- a `LuaInventory` is indexed by the slot, which the API allows and the editor's declaration leaves out
  local stack = inventory[1]
  assert(stack.set_stack("blueprint"), "preview: the game gave no blueprint to build from")
  stack.set_blueprint_entities(entities)
  local ghosts = stack.build_blueprint{surface = surface, force = preview_force(), position = {0, 0}, skip_fog_of_war = true, raise_built = false}
  inventory.destroy()
  assert(#ghosts > 0, "preview: the blueprint built nothing")

  ---@type bpgen.PreviewBox|nil
  local box
  for _, ghost in ipairs(ghosts) do
    local plans = ghost.insert_plan -- read first: the ghost is gone once it is revived
    local _, entity = ghost.revive{raise_revive = false}
    assert(entity, "preview: an entity of the blueprint could not be brought to life")
    put_in_modules(entity, plans)
    box = grown(box, entity)
  end
  drop_requests(surface)
  return {surface_index = surface.index, box = (assert(box, "preview: no entity of the blueprint has a box")), count = #ghosts}
end

return preview
