-- Staff commands. Each needs its own permission (command.kick, ...), and this
-- resource needs "players" from the server's owner.

-- 30m, 12h, 7d, 2w in minutes
local UNITS = { m = 1, h = 60, d = 24 * 60, w = 7 * 24 * 60 }
local LONGEST = 10 * 365 * 24 * 60

local function tell(player, text)
    if player == 0 then
        Log.info(text)
    else
        Events.emit("chat:send", player, "Staff", text)
    end
end

--- Minutes, or nil for good. The second result is false if it's neither.
local function length(text)
    text = text:lower()
    if text == "forever" or text == "perm" then
        return nil, true
    end
    local n, unit = text:match("^(%d+)([mhdw])$")
    n = tonumber(n)
    if not n or n < 1 or n * UNITS[unit] > LONGEST then
        return nil, false
    end
    return math.tointeger(n * UNITS[unit]), true
end

Commands.register {
    name = "warn",
    help = "Warn a player",
    restricted = true,
    params = { { name = "player", type = "player" }, { name = "reason", type = "rest" } },
    run = function(ctx, args)
        Players.warn(args.player, args.reason, { by = ctx.source })
    end,
}

Commands.register {
    name = "kick",
    help = "Kick a player; they can join again",
    restricted = true,
    params = { { name = "player", type = "player" }, { name = "reason", type = "rest", optional = true } },
    run = function(ctx, args)
        Players.kick(args.player, args.reason, { by = ctx.source })
    end,
}

Commands.register {
    name = "ban",
    help = "Ban a player for 30m, 12h, 7d, 2w or forever",
    restricted = true,
    params = {
        { name = "player", type = "player" },
        { name = "length", type = "string" },
        { name = "reason", type = "rest" },
    },
    run = function(ctx, args)
        local minutes, ok = length(args.length)
        if not ok then
            return tell(ctx.source, "How long? Write 30m, 12h, 7d, 2w or forever, then the reason.")
        end
        Players.ban(args.player, args.reason, { minutes = minutes, by = ctx.source })
    end,
}

Commands.register {
    name = "unban",
    help = "Lift a ban, by name or identity",
    restricted = true,
    params = { { name = "player", type = "rest" } },
    run = function(ctx, args)
        Players.unban(args.player, { by = ctx.source })
    end,
}

local DONE = { warn = "Warned %s", kick = "Kicked %s", ban = "Banned %s", unban = "Lifted the ban of %s" }

-- How it went. `by` is missing when another script did it by itself.
Events.on("player:moderated", function(_, it)
    if not it.by then
        return
    end
    if it.error then
        return tell(it.by, ("Could not %s %s: %s"):format(it.action, it.name, it.error))
    end
    local text = DONE[it.action]:format(it.name)
    tell(it.by, it.reason ~= "" and ("%s: %s"):format(text, it.reason) or text)
end)
