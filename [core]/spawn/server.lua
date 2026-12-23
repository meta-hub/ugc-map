-- Who each player is and where they start. The server's [spawn] puts them in
-- the world; then they choose a character and one of SPAWNS (spawns.lua), or
-- the place they left. One record per player identity keeps the choice, to
-- offer it again on the next visit.

local LAST = "last"        -- the spawn choice that means where they left
local MOVES = 7            -- client.lua's six heights, then to the ground
local LANDING_MS = 60000   -- longest a search for the ground may take

-- player id -> { identity, model, outfit, spot, pos, active, landing, stood }.
-- `active` once they are at the place they chose: before that, where they
-- stand isn't theirs. `landing` while their game looks for the ground there;
-- `stood` is where they were while choosing.
local sessions = {}

local function spawnAt(id)
    for _, spot in ipairs(SPAWNS) do
        if spot.id == id then
            return spot
        end
    end
end

-- A model's name, or its key as "0x...".
local function isModel(model)
    return type(model) == "string" and #model <= 64
        and (model:match("^0[xX]%x+$") and #model <= 18 or model:match("^[%a_][%w_]*$")) ~= nil
end

-- An outfit's hash, as the game gives it.
local function isOutfit(outfit)
    return math.type(outfit) == "integer" and outfit > 0 and outfit <= 0xFFFFFFFF
end

local function load(identity)
    local ok, record = pcall(function()
        local text = Storage.get(identity)
        return text and Json.decode(text)
    end)
    if not ok then
        Log.warn("a character can't be read: " .. tostring(record))
    elseif type(record) == "table" and isModel(record.model) then
        local p = record.pos
        local placed = type(p) == "table" and math.type(p.x) and math.type(p.y) and math.type(p.z)
        return {
            model = record.model,
            outfit = isOutfit(record.outfit) and record.outfit or nil,
            spot = type(record.spot) == "string" and record.spot or nil,
            pos = placed and { x = p.x, y = p.y, z = p.z } or nil,
        }
    end
end

local function save(session)
    if not session.identity then
        return
    end
    local ok, err = pcall(function()
        Storage.set(session.identity, Json.encode({
            model = session.model,
            outfit = session.outfit,
            spot = session.spot,
            pos = session.pos,
        }))
    end)
    if not ok then
        Log.warn("a character can't be saved: " .. tostring(err))
    end
end

local function begin(player)
    local identity = Players.identity(player)
    local record = identity and load(identity) or {}
    local session = {
        identity = identity,
        model = record.model,
        outfit = record.outfit,
        spot = record.spot,
        pos = record.pos,
        active = false,
    }
    sessions[player] = session
    return session
end

-- Opens the selection. A player who is already where they chose to be changes
-- only their character.
local function ask(player, session)
    local spot = session.spot
    if not (spot and spawnAt(spot)) then
        -- Also for records from before spawn points were chosen.
        spot = session.pos and LAST or nil
    end
    Net.toClient(player, "spawn:choose", {
        arriving = not session.active,
        model = session.model,
        outfit = session.outfit,
        spot = spot,
        last = session.pos,
        spots = SPAWNS,
    })
end

local function arrived(player, session)
    session.landing, session.stood, session.active = nil, nil, true
    Events.emit("spawn:playerSpawned", player, session.model)
end

Net.expose("spawn:ready", { args = {}, rate = "1/s" })
Net.expose("spawn:chosen", { args = { "string", "integer?", "string?" }, rate = "2/s" })
Net.expose("spawn:height", { args = { "number" }, rate = "4/s" })
Net.expose("spawn:landed", { args = { "boolean" }, rate = "1/s" })

Events.on("player:joining", function(_, player)
    begin(player)
end)

-- Their game is in the world and this resource runs there.
Events.on("spawn:ready", function(ctx)
    local session = sessions[ctx.source] or begin(ctx.source)
    if not session.active and not session.landing then
        ask(ctx.source, session)
    end
end)

Events.on("spawn:chosen", function(ctx, model, outfit, choice)
    local session = sessions[ctx.source]
    if not session or session.landing or not isModel(model) then
        return
    end
    local spot = choice and spawnAt(choice)
    local to = spot or (choice == LAST and session.pos) or nil
    if not session.active and not to then
        -- Only a page that is out of date with spawns.lua gets here.
        return ask(ctx.source, session)
    end
    session.model, session.outfit = model, isOutfit(outfit) and outfit or nil
    if session.active then
        return save(session)
    end
    session.spot = choice
    save(session)
    if to.z then
        Players.teleport(ctx.source, { x = to.x, y = to.y, z = to.z, heading = to.heading })
        Net.toClient(ctx.source, "spawn:placed", { x = to.x, y = to.y, z = to.z })
        arrived(ctx.source, session)
    else
        session.landing = { spot = spot, moves = MOVES, expires = Timer.now() + LANDING_MS }
        Net.toClient(ctx.source, "spawn:land", to.x, to.y)
    end
end)

-- Only the player's game knows the ground's height, and only the server may
-- move them: it picks the height, never the place.
Events.on("spawn:height", function(ctx, z)
    local session = sessions[ctx.source]
    local landing = session and session.landing
    if not landing or landing.moves == 0 or not (z > -500 and z < 2000) then
        return
    end
    landing.moves = landing.moves - 1
    local spot = landing.spot
    Players.teleport(ctx.source, { x = spot.x, y = spot.y, z = z, heading = spot.heading })
end)

Events.on("spawn:landed", function(ctx, found)
    local session = sessions[ctx.source]
    if not session or not session.landing then
        return
    end
    if not found then
        Log.warn(("no ground found at the spawn point %q"):format(session.landing.spot.id))
        local back = session.stood or session.pos
        if back then
            Players.teleport(ctx.source, back)
        end
    end
    arrived(ctx.source, session)
end)

Commands.register {
    name = "character",
    help = "Pick another character",
    run = function(ctx)
        local session = sessions[ctx.source]
        if ctx.source ~= 0 and session and not session.landing then
            ask(ctx.source, session)
        end
    end,
}

Events.on("player:checkpoint", function(_, player, pos)
    local session = sessions[player]
    if not session then
        -- This resource was restarted while they played: carry on.
        session = begin(player)
        session.active = session.model ~= nil
    end
    if session.landing and Timer.now() > session.landing.expires then
        -- Their game never said it had landed.
        arrived(player, session)
    end
    if session.active then
        session.pos = pos
        save(session)
    elseif not session.landing then
        session.stood = pos
    end
end)

Events.on("player:dropped", function(_, player, _, pos)
    local session = sessions[player]
    sessions[player] = nil
    if session and session.active and pos then
        session.pos = pos
        save(session)
    end
end)
