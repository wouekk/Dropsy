-------------------------------------------------------------------------------
--  Dropsy / Follow.lua
--  Followed mobs: a list of mob NAMES you want to find again. A followed mob
--  gets a circle (the raid "Circle" marker's art) on its nameplate, in its
--  tooltip and in the browser, and alerts you whenever its nameplate shows up,
--  valuable or not. Real raid markers can't be set by addons on this engine
--  (SetRaidTarget is protected), so the circle is Dropsy's own badge.
--
--  Follow / unfollow: click the alert toast, the browser's Follow button,
--  the key binding (Key Bindings > AddOns > Dropsy) or /dropsy follow [name].
--  Stored account-wide in DropsyDB.follow[nameKey] = { name, t, spots }. The
--  name is spelled the way the game spells it: a hidden name (combat, dungeons)
--  is matched exactly. spots: where it stands, see Tracker.lua.
--
--    Fo.Is(name) ; Fo.Toggle(name) -> followed ; Fo.List() -> { {name, t}, ... }
--    Fo.Icon(size) -> texture escape of the circle
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D

local Fo = {}
D.Follow = Fo

local pairs, format, tsort, time = pairs, string.format, table.sort, time

Fo.CIRCLE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_2"

local function Store()
    if not D.db then return {} end
    D.db.follow = D.db.follow or {}
    return D.db.follow
end

function Fo.Icon(size)
    size = size or 14
    return format("|T%s:%d:%d|t", Fo.CIRCLE, size, size)
end

function Fo.Is(name)
    local k = D.NameKey(name)
    return k ~= nil and Store()[k] ~= nil
end

-- "scarlet sorcerer" -> "Scarlet Sorcerer", when the index knows the mob
local function Spelled(name)
    local list = D.Index.ByName(name)
    local m = list and D.Index.Mob(list[1])
    return m and m.n or name
end

-- A followed mob's stored name
function Fo.Spelling(name)
    local e = Store()[D.NameKey(name) or ""]
    return e and e.name or name
end

-- The game's own spelling, from a mob on screen
function Fo.Learn(name)
    local e = Store()[D.NameKey(name) or ""]
    if not e then return end
    e.game = true                -- the index's spelling no longer matters
    if e.name == name then return end
    e.name = name
    D.Fire("FOLLOW_CHANGED", name)
end

-- A mob without a known name got its real one (Index.lua)
function Fo.Renamed(old, name)
    local s = Store()
    local k, new = D.NameKey(old), D.NameKey(name)
    if not (k and new and s[k]) then return end
    local e = s[k]
    s[k] = nil
    e.name = name
    s[new] = s[new] or e
end

function Fo.Set(name, on)
    local k = D.NameKey(name)
    if not k then return false end
    name = Spelled(name)
    local s = Store()
    if on then
        if not s[k] then s[k] = { name = name, t = time() } end
    else
        s[k] = nil
    end
    -- a freshly followed mob alerts again at once
    if D.db and D.db.alerted then D.db.alerted[k] = nil end
    D.Fire("FOLLOW_CHANGED", name, on and true or false)
    return on and true or false
end

function Fo.Toggle(name)
    name = Spelled(name)
    local on = not Fo.Is(name)
    Fo.Set(name, on)
    D.Print("%s %s", on and (Fo.Icon(14) .. " following") or "stopped following", name)
    return on
end

function Fo.List()
    local out = {}
    for _, e in pairs(Store()) do out[#out + 1] = e end
    tsort(out, function(a, b) return a.name < b.name end)
    return out
end

function Fo.Count()
    local n = 0
    for _ in pairs(Store()) do n = n + 1 end
    return n
end

-- Key binding / slash: the target's (else the mouseover's) name
function Fo.ToggleTarget()
    for _, unit in ipairs({ "target", "mouseover" }) do
        if UnitExists(unit) and not D.PlainBool(UnitIsPlayer(unit)) then
            local name = D.PlainString(UnitName(unit))
            if name then return Fo.Toggle(name) end
            D.Print("this mob's name is hidden right now (combat or dungeon): follow it from its alert or the browser.")
            return nil
        end
    end
    D.Print("target a mob to follow it.")
    return nil
end

-- Lists from before 0.8.1 kept capitals outside A to Z in their keys
D.On("DB_READY", function()
    local s, moved = Store(), {}
    for k, e in pairs(s) do
        local new = D.NameKey(e.name)
        if new and new ~= k and new == D.NameKey(k) then moved[k] = new end
    end
    for k, new in pairs(moved) do s[k], s[new] = nil, s[new] or s[k] end
end)

-- Names stored as they were typed (before 0.6.1, or before the index was there)
D.On("INDEX_READY", function()
    if not D.Index.Ready() then return end
    for _, e in pairs(Store()) do if not e.game then e.name = Spelled(e.name) end end
end)

-- Key Bindings > AddOns > Dropsy (Bindings.xml)
BINDING_HEADER_DROPSY = "Dropsy"
BINDING_NAME_DROPSY_FOLLOW_TARGET = "Follow / unfollow target"
BINDING_NAME_DROPSY_BROWSER = "Open the window"
