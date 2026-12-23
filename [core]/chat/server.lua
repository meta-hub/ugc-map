-- Default chat. Nothing in the core knows about chat: this resource is the
-- whole feature, so servers can edit it, replace it, or leave it out.

local MAX_LENGTH = 256

-- Clients may send chat lines: one string, at most 5 per second.
Net.expose("chat:message", { args = { "string" }, rate = "5/s" })

Events.on("chat:message", function(ctx, text)
    text = text:gsub("%c", ""):sub(1, MAX_LENGTH)
    if text == "" then
        return
    end
    if text:sub(1, 1) == "/" then
        Commands.execute(ctx.source, text:sub(2))
        return
    end
    Net.broadcast("chat:add", { author = ("player %d"):format(ctx.source), text = text })
end)

-- What staff write to one player from the server launcher, and what the server
-- tells everyone, such as that it restarts.
Events.on("player:message", function(_, player, text, kind)
    local authors = { warning = "Warning from staff", announcement = "Server" }
    Net.toClient(player, "chat:add", { author = authors[kind] or "Message from staff", text = text })
end)

-- A command typed here that didn't run: say why to whoever typed it.
Events.on("command:failed", function(_, player, name, why, usage)
    if player == 0 then
        return
    end
    local said = {
        unknown = ("There is no command /%s."):format(name),
        denied = ("You aren't allowed to use /%s."):format(name),
        usage = ("Use it as %s"):format(usage),
    }
    Net.toClient(player, "chat:add", { author = "Server", text = said[why] })
end)

-- For other server resources: Events.emit("chat:send", target, author, text),
-- where target is a player id or -1 for everyone.
Events.on("chat:send", function(_, target, author, text)
    local msg = { author = tostring(author), text = tostring(text) }
    if target == -1 then
        Net.broadcast("chat:add", msg)
    else
        Net.toClient(target, "chat:add", msg)
    end
end)
