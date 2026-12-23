-- Vehicle names for other server resources:
--   Exports.vehicles.resolve("sanchez")  -> "0x...", or false and a message
--   Exports.vehicles.info("0x...")       -> { model, name, label, brand, type }, or false
-- Keys travel as text. Failures are false, not nil: a nil would reach the
-- caller as a null, which counts as true.

-- A model key is the first half of MurmurHash3 (x64, 128-bit, seed 0) of the
-- lowercase model name.
local C1, C2 = 0x87c37b91114253d5, 0x4cf5ad432745937f

local function rotl(x, r)
    return (x << r) | (x >> (64 - r))
end

local function mix(k)
    k = (k ~ (k >> 33)) * 0xff51afd7ed558ccd
    k = (k ~ (k >> 33)) * 0xc4ceb9fe1a85ec53
    return k ~ (k >> 33)
end

local function modelKey(name)
    name = name:lower()
    local h1, h2 = 0, 0
    local whole = #name - #name % 16
    for i = 1, whole, 16 do
        local k1, k2 = ("<i8i8"):unpack(name, i)
        h1 = h1 ~ rotl(k1 * C1, 31) * C2
        h1 = (rotl(h1, 27) + h2) * 5 + 0x52dce729
        h2 = h2 ~ rotl(k2 * C2, 33) * C1
        h2 = (rotl(h2, 31) + h1) * 5 + 0x38495ab5
    end
    local k1, k2 = ("<i8i8"):unpack(name:sub(whole + 1) .. ("\0"):rep(16))
    h1 = h1 ~ rotl(k1 * C1, 31) * C2 ~ #name
    h2 = h2 ~ rotl(k2 * C2, 33) * C1 ~ #name
    h1 = h1 + h2
    h2 = h2 + h1
    return mix(h1) + mix(h2)
end

local byKey, byName, byLabel = {}, {}, {}
for _, row in ipairs(NAMES) do
    local key = ("0x%016X"):format(modelKey(row[1]))
    byKey[key] = { model = key, name = row[1], label = row[2], brand = row[3], type = row[4] }
    byName[row[1]:lower()] = key
    if row[2] then
        local label = row[2]:lower()
        byLabel[label] = byLabel[label] == nil and key or false -- false: several share it
    end
end

-- Takes a 0x key, a model name or a label, in any case.
Resource.export("resolve", function(_, text)
    text = tostring(text):lower():match("^%s*(.-)%s*$")
    if text:match("^0x%x+$") and #text <= 18 then
        return text
    end
    local key = byName[text] or byLabel[text]
    if key then
        return key
    end
    if byLabel[text] == false then
        return false, ("several vehicles are called '%s'; use the model name"):format(text)
    end
    return false, ("no vehicle called '%s'"):format(text)
end)

Resource.export("info", function(_, key)
    return byKey["0x" .. tostring(key):sub(3):upper()] or false
end)
