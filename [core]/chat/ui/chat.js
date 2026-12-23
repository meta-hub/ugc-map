// The chat box's page. `ugc` is put on the window by the host before this
// runs: ugc.onMessage for what Lua sends, ugc.send for replies.
const MAX_LINES = 40
const FADE_AFTER_MS = 12000

const lines = document.getElementById("lines")
const compose = document.getElementById("compose")
const text = document.getElementById("text")

function add(author, body, server) {
    const li = document.createElement("li")
    const who = document.createElement("span")
    who.className = server ? "author server" : "author"
    who.textContent = author
    li.append(who, document.createTextNode(body))
    lines.append(li)
    while (lines.children.length > MAX_LINES) lines.firstElementChild.remove()
    setTimeout(() => li.classList.add("faded"), FADE_AFTER_MS)
}

function open() {
    document.body.classList.add("open")
    compose.hidden = false
    text.value = ""
    text.focus()
}

function close() {
    document.body.classList.remove("open")
    compose.hidden = true
    text.blur()
}

ugc.onMessage(message => {
    switch (message.type) {
        case "add": add(String(message.author), String(message.text), message.author === "server"); break
        case "focus": open(); break
        case "blur": close(); break
    }
})

compose.addEventListener("submit", event => {
    event.preventDefault()
    const line = text.value.trim()
    close()
    ugc.send(line ? { type: "send", text: line } : { type: "close" })
})

// Escape closes on the way up: closing gives the game the keyboard back, and it
// would take one still held down as its own and pause. One that only cancels
// what an input method is composing closes nothing.
let escaping = false
text.addEventListener("keydown", event => {
    if (event.key !== "Escape" || event.isComposing || event.keyCode === 229) return
    escaping = true
    event.preventDefault()
})
text.addEventListener("keyup", event => {
    if (event.key !== "Escape" || !escaping) return
    escaping = false
    close()
    ugc.send({ type: "close" })
})
