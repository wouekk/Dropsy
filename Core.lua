-------------------------------------------------------------------------------
--  Dropsy / Core.lua
--  Namespace, secret-value helpers, event bus, saved variables, formatting
--  and slash commands.
--
--  Every global this addon creates lives under the single `Dropsy` table,
--  plus the saved variable `DropsyDB` and the SLASH_DROPSY* strings. Frame names all start with "Dropsy_".
-------------------------------------------------------------------------------
local ADDON, ns = ...

local D = {}
_G.Dropsy = D
ns.D = D

D.ADDON = ADDON
D.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "0.1.0"

local type, pairs, ipairs, pcall, tostring, select = type, pairs, ipairs, pcall, tostring, select
local format, floor, lower = string.format, math.floor, string.lower

-------------------------------------------------------------------------------
--  Client flags
-------------------------------------------------------------------------------
local iface = select(4, GetBuildInfo())
D.INTERFACE = iface
-- WoW Forever reports a 1.60+ toc (16001) on the 12.1 engine (same test as
-- EllesmereUI_ClientGate.lua and EasyPvP).
D.IS_FOREVER = type(iface) == "number" and iface >= 16000 and iface < 20000

-------------------------------------------------------------------------------
--  Secret-value guards (12.x engine): test secrecy BEFORE comparing,
--  indexing, concatenating or doing math with anything the game hands us.
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue

function D.IsSecret(v)
    return v ~= nil and issecretvalue ~= nil and issecretvalue(v) and true or false
end
local IsSecret = D.IsSecret

function D.Plain(v)
    if v == nil or IsSecret(v) then return nil end
    return v
end

function D.PlainString(v)
    if type(v) == "string" and not IsSecret(v) and v ~= "" then return v end
    return nil
end

function D.PlainNumber(v)
    if type(v) == "number" and not IsSecret(v) then return v end
    return nil
end

-- true / false, or nil when the value is secret
function D.PlainBool(v)
    if v == nil then return false end
    if IsSecret(v) then return nil end
    return v and true or false
end

-- Calls an API; returns its results only when the call worked and the FIRST
-- result is readable.
function D.SafeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if not ok or IsSecret(a) then return nil end
    return a, b, c, d, e, f, g
end

-------------------------------------------------------------------------------
--  Printing
-------------------------------------------------------------------------------
D.PREFIX = "|cffffd100Drop|rsy: "      -- Theme.lua recolours it to the accent
function D.Print(msg, ...)
    if select("#", ...) > 0 then msg = format(msg, ...) end
    DEFAULT_CHAT_FRAME:AddMessage(D.PREFIX .. tostring(msg))
end

function D.Debug(msg, ...)
    if not D.debug then return end
    if select("#", ...) > 0 then msg = format(msg, ...) end
    DEFAULT_CHAT_FRAME:AddMessage("|cff8e8474Dropsy debug:|r " .. tostring(msg))
end

-- Something failed: one chat line per place, so it does not go unnoticed. The
-- rest only with /dropsy debug, and never more than MAX_TOLD places a session.
local MAX_TOLD, told, nTold = 5, {}, 0
function D.Error(where, err)
    err = IsSecret(err) and "hidden by the game" or tostring(err)
    if told[where] or nTold >= MAX_TOLD then D.Debug("|cffff5555error|r in %s: %s", where, err) return end
    told[where], nTold = true, nTold + 1
    D.Print("|cffff8052something went wrong|r (%s): %s", where, err)
end

-------------------------------------------------------------------------------
--  Event bus
--  D.RegisterEvent(event, fn)          WoW events, many handlers per event
--  D.On(message, fn) / D.Fire(msg, ...) internal messages
-------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame", "Dropsy_EventFrame")
local handlers, listeners = {}, {}

local function IsEventValid(event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        local ok, valid = pcall(C_EventUtils.IsEventValid, event)
        if ok then return valid and true or false end
    end
    return true
end

function D.RegisterEvent(event, fn)
    if not IsEventValid(event) then return false end
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
        local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
        if not ok then handlers[event] = nil; return false end
    end
    list[#list + 1] = fn
    return true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], event, ...)
        if not ok then D.Error(event, err) end
    end
end)

function D.On(msg, fn)
    local list = listeners[msg]
    if not list then list = {}; listeners[msg] = list end
    list[#list + 1] = fn
end

function D.Fire(msg, ...)
    local list = listeners[msg]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then D.Error(msg, err) end
    end
end

-------------------------------------------------------------------------------
--  Work in small slices, so that nothing big ever sits in one frame.
--  D.Job(key, fn, done)  runs fn and then done(what fn returned). Whatever fits
--                        into this frame runs at once, the rest in the next ones.
--                        A new job with the same key takes the old one's place.
--  D.StopJob(key) ; D.Busy(key)
--  D.Step()              called often inside fn: the place where it can pause.
--                        Outside a job it does nothing, so the same functions
--                        also run in one go. Never call it inside a pcall or
--                        D.Fire: Lua can't pause there.
-------------------------------------------------------------------------------
D.SLICE, D.SLICE_COMBAT = 4, 1.5         -- milliseconds per frame, all jobs together
local jobs, running = {}, nil            -- { key, co, done }
local frameAt, spent, sliceEnd = nil, 0, 0
local worker = CreateFrame("Frame")
worker:Hide()

local function Clock() return debugprofilestop and debugprofilestop() or GetTime() * 1000 end

function D.Step()
    if running and coroutine.running() == running and Clock() >= sliceEnd then coroutine.yield() end
end

local function JobAt(key)
    for i, j in ipairs(jobs) do if j.key == key then return i, j end end
end
function D.Busy(key) return JobAt(key) ~= nil end
function D.StopJob(key)
    local i = JobAt(key)
    if i then table.remove(jobs, i) end
end

-- One slice of a job
local function Slice(job, budget)
    local start = Clock()
    sliceEnd = start + budget - spent
    running = job.co
    local ok, a, b, c = coroutine.resume(job.co)
    running = nil
    spent = spent + Clock() - start
    if ok and coroutine.status(job.co) ~= "dead" then return end
    local i, now = JobAt(job.key)
    if now ~= job then return end                  -- stopped or replaced from inside
    table.remove(jobs, i)
    if not ok then D.Error(job.key, a) return end
    if job.done then
        ok, a = pcall(job.done, a, b, c)
        if not ok then D.Error(job.key, a) end
    end
end

local function Budget() return InCombatLockdown() and D.SLICE_COMBAT or D.SLICE end

worker:SetScript("OnUpdate", function()
    frameAt, spent = GetTime(), 0
    local budget = Budget()
    while jobs[1] and spent < budget do Slice(jobs[1], budget) end
    if not jobs[1] then worker:Hide() end
end)

function D.Job(key, fn, done)
    D.StopJob(key)
    local job = { key = key, co = coroutine.create(fn), done = done }
    jobs[#jobs + 1] = job
    if frameAt ~= GetTime() then frameAt, spent = GetTime(), 0 end
    local budget = Budget()
    if not running and jobs[1] == job and spent < budget then Slice(job, budget) end
    if jobs[1] then worker:Show() end
end

-- table.sort can't pause. The same result: a merge sort, less(a, b) as there.
function D.Sort(list, less)
    local n, from, to, width = #list, list, {}, 1
    while width < n do
        for lo = 1, n, width * 2 do
            local mid, hi = lo + width, lo + width * 2
            local a, b = lo, mid
            local aEnd, bEnd = mid <= n and mid or n + 1, hi <= n and hi or n + 1
            for k = lo, bEnd - 1 do
                if a < aEnd and (b >= bEnd or not less(from[b], from[a])) then to[k] = from[a]; a = a + 1
                else to[k] = from[b]; b = b + 1 end
                if k % 64 == 0 then D.Step() end
            end
        end
        from, to, width = to, from, width * 2
    end
    if from ~= list then for i = 1, n do list[i] = from[i] end end
    return list
end

-------------------------------------------------------------------------------
--  Combat lockdown helper: loading data addons (LoadAddOn) and the index
--  build are never started in combat. The same job asked for several times in
--  one fight runs once after it (key: names a job whose fn is a new closure).
-------------------------------------------------------------------------------
local afterCombat, waiting = {}, {}
function D.RunOutOfCombat(fn, key)
    if InCombatLockdown() then
        key = key or fn
        if not waiting[key] then
            waiting[key] = true
            afterCombat[#afterCombat + 1] = fn
        end
        return false
    end
    fn()
    return true
end

-------------------------------------------------------------------------------
--  Defaults (all money values are copper)
-------------------------------------------------------------------------------
local DEFAULTS = {
    mode = "luxury",            -- "luxury": valuable drops, however rare. "sweat": common
                                -- drops, coin and skins, by gold per hour. "mixed": both
    steady = {                  -- what Sweat and Mixed count
        min = 500,              -- a common drop counts from this price (5s)
        chance = 5,             -- and from this chance, in percent
        kills = 120,            -- kills per hour, for gold per hour
        badge = 1000,           -- a badge from this steady income per kill (10s)
        coin = true,            -- the coin a mob carries
        skin = true,            -- skins, when this character has Skinning
    },
    price = {
        source = "DBMarket",    -- TSM price source key, or "custom"
        custom = "",            -- TSM custom price string when source == "custom"
        realistic = true,       -- never above what it actually sells for (DBRegionSaleAvg)
        bopVendor = true,       -- bind-on-pickup items are worth their vendor price
    },
    liquidity = {
        mode = "strict",        -- "off" | "light" | "strict": how hard slow sellers are discounted
    },
    value = {
        recipe = true, epic = true, rare = true, mat = true, green = false,
        minValue = 10000,       -- an item below this is not "valuable" (1g)
        matMin = 1500,          -- a crafting mat counts from this unit price (15s)
        greenMin = 50000,       -- a BoE green counts from this price (5g)
        jackpot = 250000,       -- a drop worth this much is always shown (25g)
        showUnknown = true,     -- list drops whose rate is unknown (not counted in value)
    },
    tooltip = {
        enabled = true,
        lines = 3,
        compact = false,
        secret = true,          -- lines on secret units (combat, dungeons)
        itemLine = true,        -- "best farm" line on item tooltips
    },
    plates = {
        enabled = true,
        minValue = 2000,        -- badge from this value per kill (20s)
        size = 14,
        y = 2,
        secret = true,
        pulse = true,
    },
    alerts = {
        enabled = true,
        chat = true,
        sound = true,
        toast = true,
        throttle = 300,         -- seconds per mob name
        followed = true,        -- alert whenever a followed mob shows up
        followThrottle = 60,    -- seconds per followed mob name
        drops = 3,              -- loot lines in the alert toast
        rareMin = 2000,         -- a rare spawn alerts from this value per kill (20s)
    },
    sources = {
        foreverdb = true,
        codex = true,
        full = false,           -- ForeverDBFull: uncapped source lists (more memory)
    },
    tracker = {
        enabled = true,         -- followed mobs as a tab in Polestar's guide window
        autoOpen = true,        -- following a mob opens that tab
    },
    browser = {
        pos = nil, tab = "zone", sort = "value", sortDesc = true,
        -- searchSort, searchDesc: only once you picked one. Until then a search
        -- by item goes by its drop chance, one by mob name by value.
        dropSort = "worth", dropDesc = true,
    },
    toast = { pos = nil },
    minimap = { show = true, angle = 45 },   -- EasyPvP sits at 135, Polestar at 225
    theme = "brown",            -- brown, gray, black or blue (Theme.lua)
    windowAlpha = 0.96,         -- the background only, never the words
    scale = 1,                  -- window size: 0.85, 1 or 1.15
    euiFont = false,            -- EllesmereUI's font instead of Inter
    debug = false,
}
D.DEFAULTS = DEFAULTS

local function DeepCopy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = DeepCopy(v) end
    return c
end
D.DeepCopy = DeepCopy

local function MergeDefaults(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil then
            dst[k] = DeepCopy(v)
        elseif type(v) == "table" and type(dst[k]) == "table" then
            MergeDefaults(dst[k], v)
        end
    end
end

-------------------------------------------------------------------------------
--  Database
--    profile   account-wide settings (merged with DEFAULTS)
--    cache     the built drop index, keyed by the data sources' versions
--    alerted   [nameKey] = time of the last alert; old ones go at login (Detector.lua)
--    follow    followed mobs, see Follow.lua
-------------------------------------------------------------------------------
D.DB_VERSION = 3

function D.InitDB()
    local db = _G.DropsyDB
    if type(db) ~= "table" then db = {}; _G.DropsyDB = db end
    -- A file without a version is older than versions; only a new one is current
    if type(db.version) ~= "number" then db.version = next(db) == nil and D.DB_VERSION or 1 end
    db.profile = db.profile or {}
    db.alerted = db.alerted or {}
    db.follow = db.follow or {}           -- followed mobs: [nameKey] = { name, t }
    if type(db.cache) ~= "table" then db.cache = nil end
    -- Future schema changes: another step like this one
    if db.version < 2 then      -- 0.5.0: one look, settings are a page of the window
        db.profile.look, db.profile.options, db.profile.windowAlpha = nil, nil, nil
        db.version = 2
    end
    if db.version < 3 then      -- 0.7.0: rare spawns have their own limit; more ways to sort
        local plates, alerts, browser = db.profile.plates, db.profile.alerts, db.profile.browser
        if type(plates) == "table" and type(alerts) == "table" and alerts.rareMin == nil then alerts.rareMin = plates.minValue end
        if type(browser) == "table" and browser.sort == "any" then browser.sort = "chance" end
        db.version = 3
    end
    MergeDefaults(db.profile, DEFAULTS)
    if not D.MODES[db.profile.mode] then db.profile.mode = "luxury" end
    D.db = db
    D.P = db.profile
    D.debug = db.profile.debug
end

-- Back to the defaults IN PLACE: windows keep a reference to their part of the
-- profile (where they save their position), so no table may be replaced.
local function Restore(dst, src)
    for k, v in pairs(dst) do
        if type(v) == "table" and type(src[k]) == "table" then Restore(v, src[k]) else dst[k] = nil end
    end
    MergeDefaults(dst, src)
end

-- The mode decides which mobs and drops exist at all, so everything listens
D.MODES = { luxury = "Luxury", sweat = "Sweat", mixed = "Mixed" }
function D.Steady() return D.P.mode ~= "luxury" end      -- do common drops count?
function D.SetMode(mode)
    if not D.MODES[mode] or D.P.mode == mode then return end
    D.P.mode = mode
    D.Fire("OPTIONS_CHANGED")
end

function D.ResetSettings()
    local sources = D.Index.CacheKey()
    Restore(D.db.profile, DEFAULTS)
    D.debug = D.P.debug
    D.Theme.Replace()
    D.Fire("OPTIONS_CHANGED")
    if D.Index.CacheKey() ~= sources then D.Fire("REBUILD_INDEX") end
end

-------------------------------------------------------------------------------
--  Formatting
-------------------------------------------------------------------------------
local GOLD, SILVER, COPPER = "|cffffd100g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"

-- copper -> "12g 34s" (compact drops the smallest unit once gold is reached)
function D.Money(c, full)
    if type(c) ~= "number" or IsSecret(c) then return "-" end
    c = floor(c + 0.5)
    local g, s, cc = floor(c / 10000), floor(c / 100) % 100, c % 100
    if g >= 1000 and not full then
        return format("%.1fk%s", g / 1000, GOLD)
    elseif g > 0 then
        if full then return format("%d%s %d%s %d%s", g, GOLD, s, SILVER, cc, COPPER) end
        if s > 0 and g < 100 then return format("%d%s %d%s", g, GOLD, s, SILVER) end
        return format("%d%s", g, GOLD)
    elseif s > 0 then
        if cc > 0 then return format("%d%s %d%s", s, SILVER, cc, COPPER) end
        return format("%d%s", s, SILVER)
    end
    return format("%d%s", cc, COPPER)
end

-- probability (0..1) -> "31%" / "4.5%" / "1 in 120"
function D.Chance(p)
    if type(p) ~= "number" or p <= 0 then return "?" end
    if p >= 0.995 then return "100%" end
    if p >= 0.095 then return format("%d%%", floor(p * 100 + 0.5)) end
    if p >= 0.0195 then return format("%.1f%%", p * 100) end
    local n = 1 / p
    if n >= 100 then n = floor(n / 10 + 0.5) * 10 else n = floor(n + 0.5) end
    return format("1 in %d", n)
end

-- probability -> "1 in N" always (used next to percentages)
function D.OneIn(p)
    if type(p) ~= "number" or p <= 0 then return "?" end
    local n = 1 / p
    if n < 1.05 then return "every kill" end
    if n >= 100 then n = floor(n / 10 + 0.5) * 10 else n = floor(n + 0.5) end
    return format("1 in %d", n)
end

function D.FormatAgo(t)
    if not t then return "never" end
    local d = time() - t
    if d < 60 then return "just now" end
    if d < 3600 then return format("%dm ago", floor(d / 60)) end
    if d < 86400 then return format("%dh ago", floor(d / 3600)) end
    return format("%dd ago", floor(d / 86400))
end

-- string.lower only knows A to Z. This also does Cyrillic and accented Latin
-- letters, so a search in small letters finds those names too. Korean and
-- Chinese have no capitals.
local SMALL = {}
do
    local function utf8(c) return string.char(192 + floor(c / 64), 128 + c % 64) end
    local function pair(big, small) SMALL[utf8(big)] = utf8(small) end
    for c = 0x410, 0x42F do pair(c, c + 32) end                          -- Cyrillic
    for c = 0x400, 0x40F do pair(c, c + 80) end
    pair(0x490, 0x491)                                                    -- Ukrainian G
    for c = 0xC0, 0xDE do if c ~= 0xD7 then pair(c, c + 32) end end       -- accented Latin
end

function D.Lower(s)
    s = s:lower()
    if s:find("[\195\208\210]") then s = s:gsub("[\195\208\210][\128-\191]", SMALL) end
    return s
end

-- Mob names are matched case-insensitively with collapsed whitespace. Spaces are
-- spelled out: on some systems %s also matches byte 160, half of a letter in
-- Cyrillic, Korean and Chinese.
function D.NameKey(name)
    if type(name) ~= "string" or IsSecret(name) then return nil end
    name = D.Lower(name):gsub("[ \t\r\n]+", " "):gsub("^ ", ""):gsub(" $", "")
    if name == "" then return nil end
    return name
end

-------------------------------------------------------------------------------
--  Slash commands
-------------------------------------------------------------------------------
local HELP = {
    "  /dropsy  (or /dsy)      open the window",
    "  /dropsy options         settings",
    "  /dropsy find <name>     look up a mob or an item",
    "  /dropsy mode <name>     luxury, sweat or mixed",
    "  /dropsy status          data sources, index and TSM state",
    "  /dropsy follow [name]   follow / unfollow a mob (default: your target)",
    "  /dropsy following       list followed mobs in the browser",
    "  /dropsy track           followed mobs as a tab in Polestar's tracker",
    "  /dropsy rebuild         rebuild the drop index",
    "  /dropsy probe           what is readable right now (name, GUID, secret helpers)",
    "  /dropsy test [tooltip|plates|alert|run|clear]   test mode",
    "  /dropsy debug           toggle debug messages",
}

local function SlashHandler(msg)
    msg = msg or ""
    local cmd, rest = msg:match("^ *([^ ]*) *(.-) *$")
    cmd = lower(cmd or "")
    if cmd == "" or cmd == "browser" or cmd == "show" then
        D.Fire("TOGGLE_BROWSER")
    elseif cmd == "options" or cmd == "config" or cmd == "opt" then
        D.Fire("TOGGLE_OPTIONS")
    elseif cmd == "find" or cmd == "search" then
        D.Fire("BROWSER_SEARCH", rest)
    elseif cmd == "follow" or cmd == "unfollow" then
        if rest ~= "" then D.Follow.Toggle(rest) else D.Follow.ToggleTarget() end
    elseif cmd == "track" or cmd == "tracker" then
        D.Fire("TRACKER_OPEN")
    elseif cmd == "following" then
        D.Fire("BROWSER_TAB", "follow")
    elseif cmd == "mode" then
        rest = lower(rest)
        if D.MODES[rest] then D.SetMode(rest) end
        D.Print("mode: %s%s", D.MODES[D.P.mode], D.MODES[rest] and "" or ". Pick one with /dropsy mode luxury, sweat or mixed.")
    elseif cmd == "status" then
        D.Fire("PRINT_STATUS")
    elseif cmd == "rebuild" then
        D.Fire("REBUILD_INDEX")
    elseif cmd == "probe" then
        D.Fire("PROBE")
    elseif cmd == "test" then
        D.Fire("TEST", lower(rest or ""))
    elseif cmd == "debug" then
        D.P.debug = not D.P.debug
        D.debug = D.P.debug
        D.Print("debug %s", D.debug and "on" or "off")
    else
        DEFAULT_CHAT_FRAME:AddMessage(D.Theme.Color("accent", "Dropsy") .. " commands:")
        for _, line in ipairs(HELP) do DEFAULT_CHAT_FRAME:AddMessage(line) end
    end
end

SLASH_DROPSY1 = "/dropsy"
SLASH_DROPSY2 = "/dsy"
SlashCmdList.DROPSY = SlashHandler

-------------------------------------------------------------------------------
--  Lifecycle: DB_READY at ADDON_LOADED, LOGIN at PLAYER_LOGIN
-------------------------------------------------------------------------------
D.RegisterEvent("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    D.InitDB()
    D.Fire("DB_READY")
end)

D.RegisterEvent("PLAYER_LOGIN", function()
    D.Fire("LOGIN")
end)

D.RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if #afterCombat == 0 then return end
    local queue = afterCombat
    afterCombat, waiting = {}, {}
    for i = 1, #queue do
        local ok, err = pcall(queue[i])
        if not ok then D.Error("after combat", err) end
    end
end)
