-- Client half of the default chat. The chat box is a page of this resource
-- (ui/chat.html), drawn over the game by the browser host; T opens the
-- input, Enter sends, Escape closes. Without the host (a headless client,
-- or no cef folder beside the plugin) messages still reach the log.

local typing = false

local function release()
    if typing then
        typing = false
        UI.focus(false)
        UI.send({ type = "blur" })
    end
end

UI.open("ui/chat.html")

Events.on("chat:add", function(_, msg)
    Log.info(("[%s] %s"):format(msg.author, msg.text))
    UI.send({ type = "add", author = msg.author, text = msg.text })
end)

Events.on("ui:message", function(_, data)
    if data.type == "send" then
        release()
        if type(data.text) == "string" and data.text:find("%S") then
            Net.toServer("chat:message", data.text:sub(1, 256))
        end
    elseif data.type == "close" then
        release()
    end
end)

Commands.register {
    name = "chat",
    key = "T",
    help = "Open the chat box",
    run = function()
        if not typing then
            typing = true
            UI.focus(true)
            UI.send({ type = "focus" })
        end
    end,
}
