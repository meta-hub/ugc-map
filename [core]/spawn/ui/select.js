// The character and spawn point page. Lua sends what to show (cover, loading,
// choose, shown, failed, travel, hide); the page answers with preview, turn, play and
// cancel.
const $ = id => document.getElementById(id)
const cover = $("cover"), stage = $("stage"), panel = $("panel"), search = $("search")
const list = $("list"), status = $("status"), map = $("map"), spotList = $("spots")

// Characters ---------------------------------------------------------------

// The first part of a model's name says what it is for.
const GROUPS = [
    ["All", null],
    ["People", ["a"]],
    ["Workers", ["s"]],
    ["Gangs", ["g"]],
    ["Story", ["cs", "csc", "css", "ie", "ig"]],
    ["Animals", ["crm", "crb", "crf", "crr"]],
    ["Other", []],
]
const SEXES = [["Any", null], ["Female", "f"], ["Male", "m"]]
// Where the word in a model's name doesn't say it well.
const WORDS = {
    activewear: "Jogger", alderneyjoes: "Alderney Joe's staff", beach: "Beachgoer", coastguardtacticallight: "Tactical coastguard",
    emt: "EMT", fap: "FAP member", fastfoodmarbles: "Marbles staff", finalchapter: "Final Chapter member", fitness: "Gym regular",
    frankswaffles: "Frank's Waffles staff", genpop: "Local resident", genpoppoorrural: "Rural resident", hiphop: "Hip hop fan",
    homeslice: "Homeslice staff", kingfishers: "Kingfishers staff", koltandassoc: "Kolt and Assoc. staff", local: "Beach local",
    medicalstaff: "Medical staff", mudpark: "Mud park regular", myways: "Myways staff", parkranger: "Park ranger", prison: "Prison guard",
    rydemedriver: "Rydeme driver", san4san: "San4San staff", scooterbros: "Scooter Bros staff", scubadiving: "Scuba diver",
    securityguard: "Security guard", shopping: "Shopper", tacobomb: "Taco Bomb staff", trailerpark: "Trailer park resident",
    urbanredneck: "Urban redneck", vicecityphony: "Vice City Phony staff", yoga: "Yoga regular",
}
const STYLES = { casual: "casual", sport: "sporty", swim: "swimwear", nightlife: "going out", xxl: "heavy build", heavy: "heavy build" }
const capital = text => text && text[0].toUpperCase() + text.slice(1)

// What a model's name tells: "a_m_y_aa_hiphop_casual_mixed_mid_00" is a
// "Hip hop fan", "Young man, casual".
function describe(id) {
    const at = id.indexOf("_")
    const prefix = id.slice(0, at)
    const group = GROUPS.find(([, prefixes]) => prefixes?.includes(prefix))?.[0] ?? "Other"
    const parts = id.slice(at + 1).split("_")
    const words = parts.filter(p => p !== "aa" && !/^([a-z]|\d+)$/.test(p))
    const sex = parts.find(p => p === "f" || p === "m") ?? null
    const number = Number(parts.findLast(p => /^\d+$/.test(p)) ?? 0)
    let name = id, about = []
    if (id.startsWith("0x") || !words.length) {
        // Nothing to go by.
    } else if (["People", "Workers", "Gangs"].includes(group)) {
        name = WORDS[words[0]] ?? capital(words[0])
        const age = { o: "older ", y: "young " }[parts[1]] ?? ""
        about = [age + { f: "woman", m: "man" }[sex ?? "m"], ...new Set(words.slice(1).map(w => STYLES[w]).filter(Boolean))]
    } else {
        const animal = group === "Animals"
        name = animal ? capital(words[0]) : words.map(capital).join(" ")
        about = [
            animal ? words.slice(1).filter(w => w !== words[0]).join(" ") : group === "Story" ? "story character" : "",
            { f: "female", m: "male" }[sex],
        ].filter(Boolean)
    }
    if (number > 0) about.push(`no. ${number + 1}`)
    const sub = capital(about.join(", "))
    return { id, group, sex, name, sub, text: `${id} ${name} ${sub}`.toLowerCase() }
}
const ALL = MODELS.map(describe).sort((a, b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id))
const KNOWN = new Map(ALL.map(m => [m.id, m]))
// A model nobody listed goes by its own name.
const about = id => KNOWN.get(id) ?? { name: id, sub: "" }
const isModel = text => /^(0x[0-9a-f]{1,16}|[a-z_][a-z0-9_]{0,63})$/i.test(text)

let arriving = false // whether a spawn point is chosen too
let step = "character"
let group = "All"
let sex = null
let shownList = []   // the models listed now
let picked = null    // the one asked for
let worn = null      // the one the player has on
let used = null      // the one they had when the page opened
let outfits = []     // those the worn model comes in, as hashes
let pickedOutfit = null // the one asked for; null for any
let wornOutfit = null
let timer = 0

function make(tag, className, ...children) {
    const element = document.createElement(tag)
    if (className) element.className = className
    element.append(...children)
    return element
}

function say(text, bad = false) {
    status.textContent = text
    status.classList.toggle("bad", bad)
}

function title(element, text) {
    element.textContent = text
    element.classList.toggle("is-long", text.length > 16)
}

// Whether the player looks as asked.
const settled = () => picked !== null && picked === worn && (pickedOutfit === null || pickedOutfit === wornOutfit)

function refresh() {
    const who = picked && about(picked)
    $("model-sub").textContent = who ? who.sub : "Nobody yet"
    title($("model-name"), who ? who.name : "Pick someone")
    $("model-id").textContent = who && who.name !== who.id ? who.id : ""

    const at = outfits.indexOf(pickedOutfit ?? wornOutfit)
    const one = outfits.length === 1 && at === 0
    const text = one ? "Only one" : at < 0 ? `${outfits.length} to choose` : `${at + 1} of ${outfits.length}`
    $("outfits").hidden = picked !== worn || !outfits.length
    $("outfit-row").hidden = one
    $("outfit-text").textContent = text
    $("outfit").max = Math.max(1, outfits.length)
    $("outfit").value = Math.max(0, at) + 1

    $("done").disabled = $("again").disabled = $("to-spawn").disabled = !settled()
    $("again").hidden = !arriving || !used || !usedSpot
    $("again").textContent = spot ? `Spawn at ${spot.id === "last" ? "your last location" : spot.name}` : ""
    $("as-name").textContent = who ? who.name : ""
    $("as-outfit").textContent = outfits.length ? text : "The game's choice"
}

function preview() {
    const ask = () => ugc.send({ type: "preview", model: picked, outfit: pickedOutfit ?? undefined })
    clearTimeout(timer)
    if (settled()) {
        say("")
        // Skips one still on its way.
        ask()
    } else {
        say("Changing…")
        // Holding an arrow key shouldn't load every look on the way.
        timer = setTimeout(ask, 180)
    }
    refresh()
}

function pick(model, scroll = true) {
    if (model !== picked) pickedOutfit = null
    picked = model
    for (const li of list.children) {
        const on = li.dataset.model === model
        li.classList.toggle("on", on)
        if (on && scroll) li.scrollIntoView({ block: "nearest" })
    }
    preview()
}

function wear(index) {
    if (picked !== worn || !outfits.length) return
    pickedOutfit = outfits[index]
    preview()
}

function changeOutfit(by) {
    const at = outfits.indexOf(pickedOutfit ?? wornOutfit)
    wear(at < 0 ? (by > 0 ? 0 : outfits.length - 1) : (at + by + outfits.length) % outfits.length)
}

function render() {
    const text = search.value.trim().toLowerCase()
    const words = text.split(/[\s_]+/).filter(Boolean)
    const found = ALL.filter(m => (group === "All" || m.group === group) && (!sex || m.sex === sex) && words.every(w => m.text.includes(w)))
    // Any model can be typed, listed or not.
    if (isModel(text) && (text.includes("_") || text.startsWith("0x")) && !KNOWN.has(text)) {
        found.push({ id: text, name: "Try this model", sub: text })
    }
    shownList = found.map(m => m.id)
    list.replaceChildren(...found.map(m => {
        const li = make("li", m.id === picked ? "on" : "", make("div", "name", make("b", "", m.name), make("span", "", m.sub || m.id)))
        li.dataset.model = m.id
        if (m.id === used) li.append(make("span", "chip", arriving ? "Last used" : "Now"))
        return li
    }))
    if (!found.length) list.append(make("li", "none", "Nobody by that name. Try a shorter word, or switch to All."))
    list.scrollTop = 0
    $("count").textContent = `${found.length} ${found.length === 1 ? "character" : "characters"}`
}

const centreList = () => list.querySelector(".on")?.scrollIntoView({ block: "center" })

// A row of buttons, one of them pressed.
function choices(parent, options, current, change) {
    for (const [name, value] of options) {
        const button = make("button", "", name)
        button.type = "button"
        button.setAttribute("aria-pressed", value === current)
        button.addEventListener("click", () => {
            change(value)
            for (const b of parent.children) b.setAttribute("aria-pressed", b === button)
            render()
            centreList()
            search.focus()
        })
        parent.append(button)
    }
}
choices($("groups"), GROUPS.map(([name]) => [name, name]), group, value => { group = value })
choices($("sexes"), SEXES, sex, value => { sex = value })

search.addEventListener("input", render)
list.addEventListener("click", event => {
    const li = event.target.closest("li[data-model]")
    if (li) pick(li.dataset.model, false)
    search.focus()
})
$("random").addEventListener("click", () => {
    if (shownList.length) pick(shownList[Math.floor(Math.random() * shownList.length)])
    search.focus()
})
for (const [id, by] of [["previous", -1], ["next", 1]]) {
    $(id).addEventListener("click", () => { changeOutfit(by); search.focus() })
}
$("outfit").addEventListener("input", event => wear(event.target.value - 1))
$("outfit").addEventListener("change", () => search.focus())

// Spawn points -------------------------------------------------------------

// The map picture (map.webp), as if it were 2200 x 2996 whatever its real
// size. One of those pixels is 6 units of the game's world, whose 0, 0 is at
// `x`, `y`.
const MAP = { width: 2200, height: 2996, x: 1700, y: 1615, scale: 6 }
const CLOCK = "M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18M12 7v5l3 2"
const DROP = "M22 51C16 41 7 33 7 21A15 15 0 0 1 37 21C37 33 28 41 22 51Z"
$("land").style.width = `${MAP.width}px`
$("land").style.height = `${MAP.height}px`

let spots = []      // { id, name, region, about, x, y, row, pin }, the last place first
let spot = null     // the one picked
let usedSpot = null // last time's
let view = { x: 0, y: 0, zoom: 1 }

function svg(path, size, className) {
    const picture = document.createElementNS("http://www.w3.org/2000/svg", "svg")
    picture.setAttribute("viewBox", size)
    picture.setAttribute("aria-hidden", "true")
    const line = document.createElementNS(picture.namespaceURI, "path")
    line.setAttribute("d", path)
    if (className) line.setAttribute("class", className)
    picture.append(line)
    return picture
}

function offer(message) {
    // An empty list comes from Lua as an object.
    const places = Array.isArray(message.spots) ? message.spots : []
    spots = places.map((place, at) => ({ ...place, mark: () => String(at + 1) }))
    if (message.last) {
        const { x, y } = message.last
        const far = place => Math.hypot(place.x - x, place.y - y)
        const near = spots.reduce((best, place) => (!best || far(place) < far(best) ? place : best), null)
        spots.unshift({
            id: "last", name: "Last location", region: near ? `Near ${near.name}` : "Where you left",
            about: "Carry on from where you left the server.", x, y, mark: () => svg(CLOCK, "0 0 24 24"),
        })
    }
    for (const place of spots) {
        place.row = make("li", "", make("span", "mark", place.mark()),
            make("div", "name", make("b", "", place.name), make("span", "", place.region ?? "")))
        if (place.id === message.spot) place.row.append(make("span", "chip", "Last used"))
        const button = make("button", "", svg(DROP, "0 0 44 54", "drop"), make("span", "mark", place.mark()), make("span", "tip", place.name))
        button.type = "button"
        button.tabIndex = -1 // the list has them all
        button.addEventListener("pointerdown", event => event.stopPropagation())
        place.pin = make("div", "pin", button)
        for (const element of [place.row, place.pin]) {
            element.addEventListener("click", () => { pickSpot(place); spotList.focus() })
            element.addEventListener("pointerenter", () => light(place, true))
            element.addEventListener("pointerleave", () => light(place, false))
        }
    }
    spotList.replaceChildren(...spots.map(place => place.row))
    $("pins").replaceChildren(...spots.map(place => place.pin))
    usedSpot = spots.find(place => place.id === message.spot) ?? null
    spot = usedSpot ?? spots[0] ?? null
    showSpot()
}

function light(place, on) {
    place.row.classList.toggle("lit", on)
    place.pin.classList.toggle("lit", on)
}

function showSpot() {
    for (const place of spots) {
        place.row.classList.toggle("on", place === spot)
        place.pin.classList.toggle("on", place === spot)
    }
    $("go").disabled = !spot
    $("spot-region").textContent = spot?.region ?? ""
    title($("spot-name"), spot?.name ?? "No spawn points")
    $("spot-about").textContent = spot?.about ?? ""
}

const onMap = place => ({ x: MAP.x + place.x / MAP.scale, y: MAP.y - place.y / MAP.scale })
// The middle of what the panels leave free.
const centre = () => ({ x: innerWidth * 0.525, y: innerHeight * 0.5 })

function move(to, smooth) {
    // Some of the map always stays in view.
    const keep = (at, size, room) => Math.min(room * 0.75, Math.max(room * 0.25 - size * to.zoom, at))
    view = { zoom: to.zoom, x: keep(to.x, MAP.width, innerWidth), y: keep(to.y, MAP.height, innerHeight) }
    map.classList.toggle("moving", smooth)
    $("land").style.transform = `translate(${view.x}px, ${view.y}px) scale(${view.zoom})`
    for (const place of spots) {
        const at = onMap(place)
        place.pin.style.transform = `translate(${view.x + at.x * view.zoom}px, ${view.y + at.y * view.zoom}px)`
    }
}

function whole(smooth) {
    const zoom = innerHeight * 0.95 / MAP.height
    const middle = centre()
    move({ zoom, x: middle.x - MAP.width / 2 * zoom, y: middle.y - MAP.height / 2 * zoom }, smooth)
}

function zoomBy(factor, at = centre(), smooth = true) {
    const zoom = Math.min(innerHeight / 560, Math.max(innerHeight * 0.8 / MAP.height, view.zoom * factor))
    const by = zoom / view.zoom
    move({ zoom, x: at.x - (at.x - view.x) * by, y: at.y - (at.y - view.y) * by }, smooth)
}

function pickSpot(place) {
    spot = place
    showSpot()
    place.row.scrollIntoView({ block: "nearest" })
    const at = onMap(place)
    const zoom = Math.max(view.zoom, 0.7 * innerHeight / 900)
    const middle = centre()
    move({ zoom, x: middle.x - at.x * zoom, y: middle.y - at.y * zoom }, true)
    refresh()
}

$("zoom-in").addEventListener("click", () => zoomBy(1.35))
$("zoom-out").addEventListener("click", () => zoomBy(1 / 1.35))
$("whole").addEventListener("click", () => whole(true))
map.addEventListener("wheel", event => {
    zoomBy(event.deltaY > 0 ? 1 / 1.15 : 1.15, { x: event.clientX, y: event.clientY }, false)
}, { passive: true })
map.addEventListener("pointerdown", event => {
    map.setPointerCapture(event.pointerId)
    map.classList.add("dragging")
    event.preventDefault()
})
map.addEventListener("pointermove", event => {
    if (map.classList.contains("dragging")) move({ zoom: view.zoom, x: view.x + event.movementX, y: view.y + event.movementY }, false)
})
for (const name of ["pointerup", "pointercancel"]) map.addEventListener(name, () => map.classList.remove("dragging"))
window.addEventListener("resize", () => {
    if (map.hidden) centreList()
    else whole(false)
})

// The steps ----------------------------------------------------------------

function go(to) {
    step = to
    const onSpots = to === "spawn"
    $("character").hidden = stage.hidden = onSpots
    $("spawn").hidden = map.hidden = !onSpots
    $("to-character").setAttribute("aria-pressed", !onSpots)
    $("to-spawn").setAttribute("aria-pressed", onSpots)
    $("heading").textContent = onSpots ? "Choose where to spawn"
        : !arriving ? "Change character" : used ? "Welcome back" : "Choose your character"
    if (onSpots) {
        whole(false)
        spotList.focus()
    } else {
        search.focus()
    }
}

// Ends the choice: with a spawn point, if they need one.
function play() {
    if (!settled() || (arriving && !spot)) return
    clearTimeout(timer)
    if (arriving) {
        $("trip-who").textContent = `Spawning as ${about(worn).name}`
        $("trip-where").textContent = spot.name
    }
    ugc.send({ type: "play", model: worn, spot: arriving ? spot.id : undefined })
}

function onward() {
    if (!settled()) return
    if (arriving) go("spawn")
    else play()
}

// Only someone who is already in the world can leave without choosing.
function leave() {
    if (arriving) return
    clearTimeout(timer)
    ugc.send({ type: "cancel" })
}

$("done").addEventListener("click", onward)
$("to-spawn").addEventListener("click", onward)
$("to-character").addEventListener("click", () => go("character"))
$("back").addEventListener("click", () => go("character"))
$("again").addEventListener("click", play)
$("go").addEventListener("click", play)
$("cancel").addEventListener("click", leave)

// Whether the key did something.
function characterKey(key) {
    const outfitStep = { ArrowRight: 1, ArrowLeft: -1 }[key]
    const by = { ArrowDown: 1, ArrowUp: -1, PageDown: 10, PageUp: -10 }[key]
    if (outfitStep) {
        changeOutfit(outfitStep)
    } else if (by && shownList.length) {
        const at = shownList.indexOf(picked)
        pick(shownList[at < 0 ? 0 : Math.min(shownList.length - 1, Math.max(0, at + by))])
    } else if (key === "Enter") {
        // A name typed in full is tried first, then played.
        if (shownList.length && !shownList.includes(picked)) pick(shownList[0])
        else onward()
    } else {
        return false
    }
    return true
}

function spawnKey(key) {
    const by = { ArrowDown: 1, ArrowUp: -1 }[key]
    if (by && spots.length) pickSpot(spots[Math.min(spots.length - 1, Math.max(0, spots.indexOf(spot) + by))])
    else if (key === "Enter") play()
    else return false
    return true
}

let escaping = false
window.addEventListener("keydown", event => {
    // An input method's own keys choose and cancel what it is composing.
    if (panel.hidden || event.isComposing || event.keyCode === 229) return
    if (event.key === "Enter" && !event.repeat && event.target.closest?.("button")) return // the button's own
    if (event.key === "Escape") escaping = true
    // Held down, Enter would go through both steps.
    else if (!(event.key === "Enter" && event.repeat) && !(step === "spawn" ? spawnKey : characterKey)(event.key)) return
    event.preventDefault()
})
// On the way up: the game gets the keyboard back, and would take an Escape
// still held down as its own and pause.
window.addEventListener("keyup", event => {
    if (event.key !== "Escape" || !escaping) return
    escaping = false
    if (panel.hidden) return
    if (step === "spawn") go("character")
    else leave()
})

// Turning and zooming, at most one message a frame.
let turn = { angle: 0, zoom: 1 }, queued = false
function look(angle, zoom) {
    turn.angle += angle
    turn.zoom *= zoom
    if (queued) return
    queued = true
    requestAnimationFrame(() => {
        ugc.send({ type: "turn", ...turn })
        turn = { angle: 0, zoom: 1 }
        queued = false
    })
}
stage.addEventListener("pointerdown", event => { stage.setPointerCapture(event.pointerId); event.preventDefault() })
stage.addEventListener("pointermove", event => { if (event.buttons & 1) look(event.movementX * 0.01, 1) })
stage.addEventListener("wheel", event => look(0, event.deltaY > 0 ? 1.1 : 0.9), { passive: true })

// What the player has on now.
function wears(model, message) {
    worn = model
    wornOutfit = message.outfit ?? null
    outfits = Array.isArray(message.outfits) ? message.outfits : []
}

function close() {
    clearTimeout(timer)
    panel.hidden = stage.hidden = map.hidden = true
    document.activeElement?.blur()
}

ugc.onMessage(message => {
    switch (message.type) {
        case "cover":
            cover.hidden = !message.on
            $("trip").hidden = true
            break
        case "choose":
            arriving = message.arriving === true
            wears(message.current ?? null, message)
            picked = used = worn
            pickedOutfit = null
            search.value = ""
            $("steps").hidden = !arriving
            $("cancel").hidden = arriving
            $("done").textContent = arriving ? "Choose spawn point" : "Done"
            $("enter").textContent = arriving ? "Next" : "Done"
            say("")
            offer(message)
            render()
            refresh()
            panel.hidden = false
            go("character")
            centreList()
            break
        case "shown":
            wears(message.model, message)
            if (settled()) say("")
            refresh()
            break
        case "loading":
            cover.hidden = $("trip").hidden = false
            $("trip-who").textContent = "Almost there"
            $("trip-where").textContent = "Loading the world"
            break
        case "failed":
            if (message.model === picked && (message.outfit ?? null) === pickedOutfit) {
                const what = pickedOutfit === null ? "character" : "outfit"
                say(message.loading
                    ? `The world is still loading: try that ${what} again in a moment.`
                    : `That ${what} can't be used.`, true)
            }
            console.warn(`${message.model}: ${message.error}`)
            break
        case "travel":
            close()
            cover.hidden = $("trip").hidden = false
            break
        case "hide":
            close()
            break
    }
})
ugc.send({ type: "ready" })
