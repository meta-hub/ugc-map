-- The game's map as a save shows it (N260), for a Base world (the story script
-- on a new game, its scripts blocked): the places, the robbery targets' blips,
-- the story's blip types and the fog. With the story's own scripts running (a
-- save, or a new game unblocked) they set the places and the robbery blips, so
-- only the blip types and the fog; in an empty world (the default script)
-- nothing.
--
-- The engine draws the shop and activity blips itself once their places are set
-- as a save has them (Progress.enablePlaces). It never makes the robbery
-- targets' blips on a new game, so this resource places copies of those: blips
-- at coordinates with the save's style and sprite (shops.lua, read from a save's
-- blip pool on 2026-12-22), which Progress.nameRobberyTargets then names after
-- the robbery location under each.

local setLabelKey = _UNNAMED.SetBlipLabelKey -- _SET_BLIP_LABEL_KEY (0xDDBB343E2839E45E)

-- The map's fog: on a new game only the start is revealed. Revealed as the
-- story does, points on the fog layer 0x36548962, a grid over the whole map;
-- the map shows it from its next opening.
local FOG = 0x36548962
local STEP = 150
local AREA = { x0 = -11000, x1 = 5000, y0 = -11000, y1 = 11000 } -- past every edge of the map, coasts and ocean too

-- Blip types the story switches with _SET_BLIP_TYPE_ENABLED (all its calls but
-- wanted and restrictedarea). On: the train, ferry and charging blips came back.
local TYPES = { 0x62EA6EBE, 0x3A0FA456, 0xDCABF580, 0xDECFFC24, 0x690F16DB, 0x2E4CB7E0, 0x72D011ED, 0xED829087 }

-- The robbery targets' styles: pawn shops 50E51B78, jewel stores and banks
-- DE6E2C29, 7FA1D5F3 (seen with them), cash loan shops 64C69E0D. The rest of
-- shops.lua is left to the engine.
local ROBBERY = { [0x50E51B78] = true, [0xDE6E2C29] = true, [0x7FA1D5F3] = true, [0x64C69E0D] = true }

-- A parameter typed Hash takes the hash as it is (unsigned); one typed int takes
-- it as a signed 32-bit int: 0xFF09764C must go as -16152500.
local function signed(h)
    return h >= 0x80000000 and h - 0x100000000 or h
end

local placed = {}

local function clear()
    for _, b in ipairs(placed) do pcall(MAP.ClearBlip, b) end
    placed = {}
end

local function placeRobberyTargets()
    clear()
    local failed, firstErr = 0, nil
    local labels = {}
    for _, s in ipairs(Imports.shops) do
        local style, location, sprite = s[1], s[2], s[3]
        if ROBBERY[style] then
            local placedOk, b = pcall(MAP.BlipAddForCoords, style, { x = s[5], y = s[6], z = s[7] })
            if placedOk and b and b ~= 0 then
                table.insert(placed, b)
                -- false: with true the setter also queues the sprite's own label, which can land after ours and
                -- leave no text. The save's modifiers are left off: they are its store state, and a server starts
                -- every store fresh (full green).
                pcall(HUD.SetBlipSprite, b, sprite, false)
                table.insert(labels, { b, location })
            else
                failed = failed + 1
                firstErr = firstErr or tostring(b)
            end
        end
    end
    if failed > 0 then
        Log.warn(("%d robbery target blips placed, %d failed (first: %s)"):format(#placed, failed, firstErr))
    end
    -- Labels a frame later: on a blip the game hasn't readied yet the setter only queues the label, and the text came
    -- late or not at all. Once more a second later for any blip not ready by then. Then each gets the name of the
    -- robbery location under it.
    Thread.spawn(function()
        Thread.sleep(0)
        Thread.sleep(0)
        for _, l in ipairs(labels) do pcall(setLabelKey, l[1], signed(l[2])) end
        Thread.sleep(1000)
        for _, l in ipairs(labels) do pcall(setLabelKey, l[1], signed(l[2])) end
        Thread.sleep(1500)
        local named, n = pcall(Progress.nameRobberyTargets)
        if named then
            Log.info(("%d robbery target blips, %d named after their location"):format(#placed, n))
        else
            Log.warn("robbery target names: " .. tostring(n))
        end
    end)
    return #placed
end

local typeWarned = false
local function enableTypes()
    for _, t in ipairs(TYPES) do
        -- _SET_BLIP_TYPE_ENABLED; our table names it _SET_BLIP_CATEGORY_FLAG_BY_KEY
        local done, err = pcall(_UNNAMED.SetBlipCategoryFlagByKey, t, true)
        if not done and not typeWarned then
            typeWarned = true
            Log.warn("could not switch a blip type on: " .. tostring(err))
        end
    end
end

local function revealFog()
    pcall(MAP.SetMinimapFowShouldUpdate, true, FOG)
    -- Twice: the second grid sits between the first's points, where small patches stayed dark.
    for _, off in ipairs({ 0, STEP // 2 }) do
        for x = AREA.x0 + off, AREA.x1, STEP do
            for y = AREA.y0 + off, AREA.y1, STEP do
                pcall(HUD.SetMinimapFowRevealCoordinate, { x = x, y = y, z = 0.0 }, FOG)
            end
            Thread.sleep(0) -- one column per tick
        end
    end
end

local function enablePlaces(which)
    local done, n = pcall(Progress.enablePlaces, which or "all")
    if not done then
        Log.warn("enablePlaces: " .. tostring(n))
        return 0
    end
    return n
end

-- For other client resources: Exports.map.revealFog() and so on.
Resource.export("revealFog", function() Thread.spawn(revealFog) end)
Resource.export("showRobberyTargets", function() return placeRobberyTargets() end)
Resource.export("enablePlaces", function(_, which) return enablePlaces(which) end)

-- Game.start() raises until the game has picked its start: asked again until it answers.
local function gameStart()
    while true do
        local ok, start = pcall(Game.start)
        if ok then return start end
        Thread.sleep(250)
    end
end

Thread.spawn(function()
    local start = gameStart()
    if start.script ~= "story" then
        Log.info("an empty world: nothing to do")
        return
    end
    local base = start.save == "new" and start.block_scripts

    -- The places straight away: the story sets a new game's places up in its first steps, and puts some back after,
    -- so they are set again every 2 s for a minute (mod shops popped in late in the tests).
    if base and CONFIG.places then
        Thread.spawn(function()
            local total = 0
            for _ = 1, 30 do
                total = total + enablePlaces("all")
                Thread.sleep(2000)
            end
            Log.info(("%d places set as a save has them"):format(total))
        end)
    end

    -- The rest once the player is in the world: blips made before that may not take.
    while true do
        local inWorld, ped = pcall(PLAYER.PlayerPedId)
        if inWorld and ped and ped ~= 0 then break end
        Thread.sleep(0) -- every frame: the blips go in as soon as the player is there
    end
    if base and CONFIG.robberyTargets then placeRobberyTargets() end
    if CONFIG.blipTypes then
        enableTypes()
        Thread.spawn(function()
            while true do
                Thread.sleep(2000)
                enableTypes()
            end
        end)
    end
    if CONFIG.revealFog then revealFog() end
end)

Events.on("resource:stopping", clear)
