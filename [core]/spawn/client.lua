-- Client half of choosing a character and a spawn point. The page
-- (ui/select.html) covers the game while it loads, then offers the choice with
-- last time's already made, and covers the trip to the place picked. Without
-- the page host (a headless client) last time's choice is made again; a new
-- player keeps the server's spawn model and place.

local RESTORE_MS = 20000 -- longest the cover stays after arriving
local PAGE_MS = 10000    -- longest to wait for the page to load
local SETTLE_MS = 500    -- for a new body to find its feet
-- A PC short of memory can take minutes after the loading screen to bring in
-- the world, and characters can't be made until it has (N186).
local WORLD_MS = 300000  -- longest to wait for the world around them
local STEADY_MS = 2500   -- settle the core player handover before restoring a saved character

-- Finding the ground at a spawn point without a height, as /tpw does: it only
-- loads for a player near it, so they come down in steps until it is there.
local HEIGHTS = { 300.0, 200.0, 120.0, 60.0, 30.0, 10.0 } -- server.lua allows this many
local PROBE = 1000.0     -- where the search for the ground starts
local STAND = 1.0        -- a player's middle above their feet
local SEARCH_MS = 2000   -- how long to search from each height
local LAST_MS = 5000     -- and from the lowest
local ARRIVE_MS = 5000   -- longest to wait for the last move
local STEP_MS = 100

local pageReady = false
local choosing           -- the open selection, or nil
local travelling = false -- on the way to the place picked, behind the cover
local waiting = false    -- for the world, behind the cover

-- This resource owns the player's character while it is running.
local storyWheel = Hash.joaat("INPUT_CHARACTER_WHEEL")
local storySwitch = Hash.joaat("INPUT_SWITCH_CHARACTER")
Thread.spawn(function()
    while true do
        -- The switch itself can be blocked while the related wheel action
        -- still opens. Include the related actions in the block.
        PAD.DisableControlAction(0, storyWheel, true)
        PAD.DisableControlAction(0, storySwitch, true)
        Thread.sleep(0)
    end
end)

-- A model's key from its name or "0x...".
local function keyOf(model)
    if model:match("^0[xX]%x+$") then
        return math.tointeger(tonumber(model))
    end
    return Hash.modelKey(model)
end

-- What the player wears, or nil.
local function wearing()
    local ok, outfit = pcall(function()
        return Peds.outfit(PLAYER.PlayerPedId())
    end)
    return ok and outfit or nil
end

-- The outfits a model comes in. Without them (an older ViceHook) there is
-- none to choose: the game dresses the player.
local function outfitsOf(model)
    local ok, list = pcall(function()
        return Peds.outfits(keyOf(model))
    end)
    if ok then
        return list
    end
    Log.warn(("the outfits of %s: %s"):format(model, tostring(list)))
    return {}
end

local function cover(on)
    UI.send({ type = "cover", on = on })
end

local function say(text)
    Events.emit("chat:add", { author = "server", text = text })
end

-- Whether the world around the player has loaded. A check the game can't
-- answer counts as loaded, so it never keeps them waiting.
local function worldThere()
    local ok, there = pcall(function()
        local ped = PLAYER.PlayerPedId()
        return ENTITY.HasCollisionLoadedAroundEntity(ped)
    end)
    if ok and not there then
        return false
    end
    local known, stuck = pcall(function()
        return ENTITY.IsEntityWaitingForWorldCollision(PLAYER.PlayerPedId())
    end)
    return not (known and stuck)
end

-- The selection ------------------------------------------------------------

-- In front of where they stood when it opened. Turning turns them, not the
-- camera, so nothing around them gets in between.
local function aim(c)
    local at = c.at
    CAM.SetCamCoord(c.cam, {
        x = at.x - c.distance * math.sin(c.front),
        y = at.y + c.distance * math.cos(c.front),
        z = at.z + 0.15 * c.distance,
    }, false)
    CAM.PointCamAtCoord(c.cam, at)
end

-- Keeps the player still and safe while they choose.
local function hold(on)
    local ped = PLAYER.PlayerPedId()
    ENTITY.FreezeEntityPosition(ped, on)
    ENTITY.SetEntityInvincible(ped, on)
end

-- Ends the choice. On the way to a spawn point the page stays up, covering
-- the trip, and the player is held still until `reveal`.
local function finish(leaving)
    local c = choosing
    choosing = nil
    if not c then
        return
    end
    pcall(LocalPlayer.previewAppearance, false)
    travelling = leaving == true
    UI.focus(false)
    UI.send({ type = travelling and "travel" or "hide" })
    if c.cam then
        CAM.RenderScriptCams(false, false, 0, false, false, 0)
        CAM.DestroyCam(c.cam, false)
    end
    if not travelling then
        hold(false)
    end
end

-- They are where they chose to be: show them.
local function reveal()
    travelling = false
    pcall(hold, false)
    UI.send({ type = "hide" })
    cover(false)
end

local function shown(c)
    UI.send({ type = "shown", model = c.model, outfit = c.outfit, outfits = c.outfits })
end

-- Becomes the last look asked for, one at a time; those asked for in between
-- are skipped. Without an outfit it is any of the model's.
local function change(c, model, outfit)
    c.wanted = { model = model, outfit = outfit }
    if c.busy then
        return
    end
    if model == c.model and (not outfit or outfit == c.outfit) then
        c.wanted = nil
        return shown(c)
    end
    c.busy = true
    while choosing == c and c.wanted do
        local now = c.wanted
        c.wanted = nil
        local ok, err = pcall(function()
            LocalPlayer.setModel(keyOf(now.model), now.outfit)
        end)
        if ok and choosing == c then
            -- Bodies differ in height: left free, this one is put on the
            -- ground, and the camera follows its middle.
            Thread.sleep(SETTLE_MS)
        end
        if choosing ~= c then
            break
        end
        pcall(hold, true)
        if ok then
            if c.model ~= now.model then
                c.model, c.outfits = now.model, outfitsOf(now.model)
            end
            c.outfit = wearing()
            if c.cam and c.at then
                c.at.z = ENTITY.GetEntityCoords(PLAYER.PlayerPedId(), true).z
                aim(c)
            end
            shown(c)
        else
            UI.send({
                type = "failed",
                model = now.model,
                outfit = now.outfit,
                error = tostring(err),
                loading = not worldThere(),
            })
        end
    end
    c.busy = false
end

-- Waits until `done` returns true, or too long.
local function within(longest, done)
    local waited = 0
    while not done() do
        if waited >= longest then
            return false
        end
        Thread.sleep(STEP_MS)
        waited = waited + STEP_MS
    end
    return true
end

local function onFoot()
    local ped = PLAYER.PlayerPedId()
    return not ENTITY.IsEntityDead(ped) and not PED.IsPedInAnyVehicle(ped, false, false, false)
end

-- Becomes who they were last time: in other clothes rather than as someone
-- else. Whether it worked.
local function become(model, outfit)
    local ok, err = pcall(function()
        LocalPlayer.setModel(keyOf(model), outfit)
    end)
    if not ok and outfit then
        Log.warn(("can't be %s again in the same outfit: %s"):format(model, tostring(err)))
        return become(model, nil)
    end
    if not ok then
        Log.warn(("can't be %s again: %s"):format(model, tostring(err)))
    end
    return ok
end

-- Waits behind the cover, saying so, until the world has been there a moment.
local function awaitWorld(c)
    -- Even if collision is already loaded, the core has just handed the
    -- player to its initial ped. Give the engine time to retire that handover.
    waiting = true
    cover(true)
    UI.send({ type = "loading" })
    local waited, steady = 0, 0
    while choosing == c and steady < STEADY_MS and waited < WORLD_MS do
        Thread.sleep(STEP_MS)
        waited = waited + STEP_MS
        steady = worldThere() and steady + STEP_MS or 0
    end
    waiting = false
    if steady < STEADY_MS then
        Log.warn(("the world hadn't loaded after %d s: choosing anyway"):format(waited // 1000))
    else
        Log.info(("the world loaded %.1f s after arriving"):format(waited / 1000))
    end
end

-- `ask` is what server.lua's `ask` sends: what they chose last, and from what.
-- While `arriving` they must choose, and pick a spawn point too.
local function choose(ask)
    if choosing then
        return
    end
    local c = { arriving = ask.arriving, outfits = {}, distance = 3.2 }
    choosing = c
    -- Keep the last published appearance until the choice is confirmed.
    pcall(LocalPlayer.previewAppearance, true)
    if c.arriving then
        awaitWorld(c)
        if choosing ~= c then
            return
        end
    end
    -- A story save can start them in a car, which the core takes them out of.
    if not within(c.arriving and RESTORE_MS or 0, onFoot) then
        choosing = nil
        pcall(LocalPlayer.previewAppearance, false)
        return say(c.arriving and "Get on foot, then use /character to choose who you are and where to start."
            or "You can only change character on foot.")
    end
    if not within(PAGE_MS, function() return pageReady end) then
        choosing = nil
        Log.warn("the character page didn't load: making last time's choice again")
        if c.arriving and ask.model and ask.spot and become(ask.model, ask.outfit) then
            Net.toServer("spawn:chosen", ask.model, wearing() or ask.outfit, ask.spot)
        end
        pcall(LocalPlayer.previewAppearance, false)
        return
    end
    if ask.model and (not c.arriving or become(ask.model, ask.outfit)) then
        c.model, c.outfit, c.outfits = ask.model, wearing(), outfitsOf(ask.model)
    end
    if c.arriving and c.model then
        Thread.sleep(SETTLE_MS)
    end
    if choosing ~= c then
        return
    end
    if not c.arriving then
        c.before, c.outfitBefore = c.model, c.outfit
    end
    local ok, err = pcall(function()
        hold(true)
        local ped = PLAYER.PlayerPedId()
        c.at = ENTITY.GetEntityCoords(ped, true)
        c.front = ENTITY.GetEntityHeading(ped)
        c.cam = CAM.CreateCamera(Hash.joaat("DEFAULT_SCRIPTED_CAMERA"), true)
        CAM.SetCamFov(c.cam, 45.0)
        aim(c)
        CAM.RenderScriptCams(true, false, 0, false, false, 0)
    end)
    if not ok then
        -- Choosing works without the camera.
        Log.warn("the character camera: " .. tostring(err))
    end
    UI.send({
        type = "choose",
        arriving = c.arriving,
        current = c.model,
        outfit = c.outfit,
        outfits = c.outfits,
        spot = ask.spot,
        last = ask.last,
        spots = ask.spots,
    })
    UI.focus(true)
    cover(false)
end

local pageDid = {}

function pageDid.ready()
    pageReady = true
end

function pageDid.preview(data)
    if choosing and type(data.model) == "string" then
        local outfit = data.outfit
        change(choosing, data.model, math.type(outfit) == "integer" and outfit or nil)
    end
end

function pageDid.turn(data)
    local c = choosing
    if c and c.cam and c.at and math.type(data.angle) and math.type(data.zoom) then
        local me = PLAYER.PlayerPedId()
        ENTITY.SetEntityHeading(me, ENTITY.GetEntityHeading(me) + data.angle)
        c.distance = math.min(8.0, math.max(1.2, c.distance * data.zoom))
        aim(c)
    end
end

function pageDid.play(data)
    local c = choosing
    if not c or c.busy or not c.model or c.model ~= data.model then
        return
    end
    if not c.arriving then
        finish()
        Net.toServer("spawn:chosen", c.model, c.outfit)
    elseif type(data.spot) == "string" then
        finish(true)
        Net.toServer("spawn:chosen", c.model, c.outfit, data.spot)
    end
end

-- Only someone who already has a character can leave without one.
function pageDid.cancel()
    local c = choosing
    if not c or not c.before then
        return
    end
    if c.busy or c.model ~= c.before or c.outfit ~= c.outfitBefore then
        change(c, c.before, c.outfitBefore)
        while choosing == c and c.busy do
            Thread.sleep(50)
        end
    end
    if choosing == c and c.model == c.before and (not c.outfitBefore or c.outfit == c.outfitBefore) then
        finish()
    end
end

Events.on("ui:message", function(_, data)
    local act = type(data) == "table" and pageDid[data.type]
    if act then
        act(data)
    end
end)

Events.on("player:died", function()
    finish()
end)
Events.on("resource:stopping", function()
    finish()
    pcall(LocalPlayer.previewAppearance, false)
    pcall(hold, false)
end)

-- Arriving -----------------------------------------------------------------

UI.open("ui/select.html")
-- Started while the game loads, so the cover is there before the world is.
local known, loading = pcall(DLC.GetIsLoadingScreenActive)
if known and loading then
    cover(true)
end

Events.on("player:spawned", function()
    Net.toServer("spawn:ready")
    Thread.sleep(RESTORE_MS)
    if not travelling and not waiting then
        cover(false)
    end
end)

Events.on("spawn:choose", function(_, ask)
    choose(ask)
    if not choosing then
        cover(false)
    end
end)

-- Whether they are within 5 m of `to`, whatever the height if it has none.
local function near(to)
    local at = ENTITY.GetEntityCoords(PLAYER.PlayerPedId(), true)
    return (at.x - to.x) ^ 2 + (at.y - to.y) ^ 2 + (to.z and (at.z - to.z) ^ 2 or 0) < 25
end

-- The server has sent them to their place; a far one holds them until the
-- ground there has loaded.
Events.on("spawn:placed", function(_, pos)
    pcall(within, RESTORE_MS, function()
        return near({ x = pos.x, y = pos.y })
    end)
    Thread.sleep(2000)
    reveal()
end)

-- The ground's height below `height`, or nil if none is found.
local function ground(x, y, height)
    local found, z = MISC.GetGroundZAndNormalFor3dCoord({ x = x, y = y, z = height })
    return found and z or nil
end

local function findGround(x, y)
    for i, height in ipairs(HEIGHTS) do
        Net.toServer("spawn:height", height)
        local z
        within(i < #HEIGHTS and SEARCH_MS or LAST_MS, function()
            -- The core lets go of a player once it thinks they have landed.
            ENTITY.FreezeEntityPosition(PLAYER.PlayerPedId(), true)
            STREAMING.RequestCollisionAtCoord({ x = x, y = y, z = height })
            -- Not from afar: what is loaded there may not be the ground.
            -- From the top first: they may be below the ground by now.
            z = near({ x = x, y = y }) and (ground(x, y, PROBE) or ground(x, y, height)) or nil
            return z ~= nil
        end)
        if z then
            return z
        end
    end
end

-- The place they picked has no height: find the ground there.
Events.on("spawn:land", function(_, x, y)
    local ok, z = pcall(findGround, x, y)
    if not ok then
        Log.warn("finding the ground: " .. tostring(z))
    end
    z = ok and z or nil
    if z then
        Net.toServer("spawn:height", z + STAND)
        pcall(within, ARRIVE_MS, function()
            ENTITY.FreezeEntityPosition(PLAYER.PlayerPedId(), true)
            return near({ x = x, y = y, z = z + STAND })
        end)
    else
        say("That spawn point couldn't be loaded.")
    end
    Net.toServer("spawn:landed", z ~= nil)
    Thread.sleep(1000)
    reveal()
end)
