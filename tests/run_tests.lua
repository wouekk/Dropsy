-- Dropsy unit/integration tests outside the game. Run: python3 tests/run.py
local W = dofile("tests/wowstub.lua")

local failures, passes = 0, 0
local function ok(label, cond, extra)
    if cond then passes = passes + 1 else failures = failures + 1; print("FAIL: " .. label .. (extra and ("  [" .. tostring(extra) .. "]") or "")) end
end
local function near(a, b, eps) return type(a) == "number" and math.abs(a - b) <= (eps or 1e-6) end

---------------------------------------------------------------------------
-- fake data addons
---------------------------------------------------------------------------
W.items = {
    [10300] = { name = "Pattern: Red Mageweave Vest", q = 2, c = 9, sell = 500 },
    [4338]  = { name = "Mageweave Cloth", q = 1, c = 7, sell = 25 },
    [873]   = { name = "Staff of Jordan", q = 4, c = 2, sell = 9000 },
    [4306]  = { name = "Silk Cloth", q = 1, c = 7, sell = 38 },
    [999]   = { name = "Quest Thing", q = 1, c = 12 },
    [2589]  = { name = "Linen Cloth", q = 1, c = 7, sell = 13 },
    [5555]  = { name = "Bound Recipe", q = 3, c = 9, sell = 20000, bind = 1 },
}

ForeverDB = nil
W.addons.ForeverDB = { Version = "v2026.12.12.209", onLoad = function()
    ForeverDB = {
        meta = { hash = "abc" },
        drop = {
            [10300] = { 1001, 83, 1002, 0 },
            [4338] = { 1001, 3100 },
            [873] = { 1001, 8 },
            [4306] = { 1003, 2000 },
            [999] = { 1001, 10000 },
            [5555] = { 1001, 500 },
        },
        npc = {
            [1001] = { "Scarlet Sorcerer", "", 34, 35, 1 },
            [1002] = { "Scarlet Sorcerer", "", 50, 52, 0 },
            [1003] = { "Plains Wolf", "", 10, 11, 0 },
        },
        item = {
            [10300] = { "Pattern: Red Mageweave Vest", 2, 0, 0, 9, 2 },
            [4338] = { "Mageweave Cloth", 1, 0, 0, 7, 5 },
            [873] = { "Staff of Jordan", 4, 0, 0, 2, 10 },
            [4306] = { "Silk Cloth", 1, 0, 0, 7, 5 },
            [999] = { "Quest Thing", 1, 0, 0, 12, 0 },
            [5555] = { "Bound Recipe", 3, 0, 0, 9, 1 },
        },
    }
end }

local codexLoaded = false
local CX_ITEMS = {
    [10300] = { name = "Pattern: Red Mageweave Vest", quality = 2, sources = {
        { type = "drop", npc = 1001, chance = 0.9, from = { "recordings", "pfquest" } },
        { type = "drop", npc = 2001, chance = 1.5, from = { "pfquest" } },
    } },
    [873] = { name = "Staff of Jordan", quality = 4, sources = { { type = "drop", npc = 1001, chance = 0.05, from = { "pfquest" } } } },
}
local CX_NPCS = {
    [1001] = { name = "Scarlet Sorcerer", level = 34, levelMax = 35, elite = true, spawns = { { map = 1420, x = 50, y = 50 } } },
    [1002] = { name = "Scarlet Sorcerer", level = 50, levelMax = 52, spawns = { { map = 1440, x = 10, y = 10 } } },
    [2001] = { name = "Codex Only Mage", level = 40, instance = "scarlet-monastery" },
}
W.addons.Polestar_Codex = { Version = "0.4.5.1" }
Polestar = { Codex = {
    Load = function() codexLoaded = true; return true end,
    IsLoaded = function() return codexLoaded end,
    Meta = function() return { builtAt = "x" } end,
    Each = function(kind, fn)
        if kind == "item" then for id, it in pairs(CX_ITEMS) do fn(id, it.name, it.quality) end
        elseif kind == "instance" then fn("scarlet-monastery", "Scarlet Monastery") end
    end,
    Item = function(id) return CX_ITEMS[id] end,
    Npc = function(id) return CX_NPCS[id] end,
    Instance = function(key) if key == "scarlet-monastery" then return { map = 189, name = "Scarlet Monastery", entrance = { map = 1420, x = 80, y = 20 } } end end,
} }
-- Polestar's public extension points (Lookup planners, API.ReplaceSteps, RegisterGuide)
local PS = { planners = {}, tabs = {}, replaced = {}, registered = {} }
Polestar.Lookup = {
    RegisterPlanner = function(kind, build) PS.planners[kind] = build end,
    BuildGuide = function(kind, id)
        local def = PS.planners[kind](id)
        def.id = "lookup/" .. kind .. "/" .. id
        return def
    end,
    Guide = function(kind, id)
        Polestar.Codex.Load()
        local def = Polestar.Lookup.BuildGuide(kind, id)
        PS.registered[#PS.registered + 1] = def
        for _, t in ipairs(PS.tabs) do if t.guideId == def.id then return def.id end end
        if #PS.tabs >= 6 then return nil, "tabs" end
        PS.tabs[#PS.tabs + 1] = { guideId = def.id }
        return def.id
    end,
}
Polestar.Engine = { GetTabs = function() return PS.tabs end, CloseTab = function(i) table.remove(PS.tabs, i) end }
Polestar.API = { version = 1, ReplaceSteps = function(gid, steps) PS.replaced[#PS.replaced + 1] = { gid = gid, steps = steps }; return true end }
Polestar.RegisterGuide = function(def) PS.registered[#PS.registered + 1] = def; return true end
-- Polestar's goal rules (Core/Guides.lua checkGoal, REQUIRED)
local function PolestarValid(steps)
    if type(steps) ~= "table" or #steps == 0 then return false, "no steps" end
    for s, step in ipairs(steps) do
        if type(step.goals) ~= "table" or #step.goals == 0 then return false, "step " .. s .. " has no goals" end
        for g, goal in ipairs(step.goals) do
            local t = goal.t
            if t == "kill" and type(goal.target) ~= "string" then return false, "kill needs target" end
            if t == "collect" and not (type(goal.item) == "number" and type(goal.itemName) == "string") then return false, "collect needs item" end
            if t == "note" and type(goal.text) ~= "string" then return false, "note needs text" end
            if t == "goto" and not (type(goal.map) == "number" and type(goal.x) == "number" and type(goal.y) == "number") then return false, "goto needs map, x, y" end
            if goal.x and (goal.x < 0 or goal.x > 100 or goal.y < 0 or goal.y > 100) then return false, "coordinates outside 0-100" end
            if goal.f ~= nil and goal.f ~= "e" then return false, "bad frame" end
            if not (t == "kill" or t == "collect" or t == "note" or t == "goto") then return false, "unexpected verb " .. tostring(t) end
            if type(step.note) == "string" and step.note:find("|c", 1, true) then return false, "colour codes in note" end
        end
    end
    return true
end

-- TSM
local TSMV = {
    [10300] = { DBMarket = 500000, DBRegionSaleAvg = 450000, ["DBRegionSaleRate * 1000"] = 300, ["DBRegionSoldPerDay * 1000"] = 1200 },
    [4338] = { DBMarket = 3500, DBRegionSaleAvg = 4000, ["DBRegionSaleRate * 1000"] = 620, ["DBRegionSoldPerDay * 1000"] = 85000 },
    [873] = { DBMarket = 4000000, DBRegionSaleAvg = 3000000, ["DBRegionSaleRate * 1000"] = 40, ["DBRegionSoldPerDay * 1000"] = 100 },
    [4306] = { DBMarket = 800 },
    [2589] = { DBRegionMarketAvg = 100 },
    [5555] = { DBMarket = 900000 },
}
TSM_API = {
    GetCustomPriceValue = function(str, itemString)
        local id = tonumber(itemString:match("^i:(%d+)$"))
        local t = TSMV[id]
        return t and t[str] or nil
    end,
    IsCustomPriceValid = function(s) return s == "DBMarket * 0.9" end,
}


-- strict globals: report accidental global writes and reads of undefined globals
__GLOBAL_READS = {}
setmetatable(_G, {
    __newindex = function(t, k, v)
        if not (k == "Dropsy" or k == "DropsyDB" or k == "SLASH_DROPSY1" or k == "SLASH_DROPSY2" or (type(k) == "string" and k:find("^Dropsy_"))
            or k == "ForeverDB" or k == "ForeverDBFull" or k == "PolestarCharDB" or k == "__GLOBAL_READS" or (type(k) == "string" and k:find("^BINDING_"))) then
            print("GLOBAL WRITE: " .. tostring(k))
        end
        rawset(t, k, v)
    end,
    __index = function(_, k) __GLOBAL_READS[k] = true; return nil end,
})
---------------------------------------------------------------------------
-- load the addon in toc order
---------------------------------------------------------------------------
local ns = {}
for line in io.lines("Dropsy.toc") do
    line = line:gsub("\r", "")
    if line ~= "" and not line:match("^##") then
        local path = line:gsub("\\", "/")
        local chunk, err = loadfile(path)
        assert(chunk, err)
        chunk("Dropsy", ns)
    end
end
local D = Dropsy
ok("global namespace", type(D) == "table" and D == ns.D)

W.fire("ADDON_LOADED", "Dropsy")
ok("db ready", type(DropsyDB) == "table" and D.P.price.source == "DBMarket")
W.fire("PLAYER_LOGIN")
local I = D.Index
ok("index waits for its timer", I.State() == "waiting")

-- build synchronously
I.BuildNow()
ok("index ready", I.Ready())
local m1 = I.Mob(1001)
ok("mob 1001 indexed", m1 and m1.n == "Scarlet Sorcerer")
local drops = {}
for _, v in ipairs(m1.d) do local id, p, t = I.Unpack(v); drops[id] = { p = p, t = t } end
ok("quest item never indexed", drops[999] == nil)
ok("D3: a Codex recording without a sample is an estimate, ForeverDB's rate stays", drops[10300] and near(drops[10300].p, 0.0083) and drops[10300].t == 1, drops[10300] and drops[10300].p)
ok("equal-trust: ForeverDB rate kept", drops[873] and near(drops[873].p, 0.0008) and drops[873].t == 1)
ok("mats indexed", drops[4338] and near(drops[4338].p, 0.31))
ok("rank flag elite", m1.r == 1)
ok("zone from Codex spawns", m1.m and m1.m[1] == 1420)
local m2001 = I.Mob(2001)
-- recordings: few corpses never become a rate of their own
do
    local keepDrop, keepSeen, keepItem = ForeverDB.drop, ForeverDB.seen, ForeverDB.item
    ForeverDB.item = setmetatable({ [7001] = { "Lone Blade", 3, 0, 0, 2, 7 }, [7002] = { "Common Blade", 3, 0, 0, 2, 7 }, [7003] = { "Sure Blade", 3, 0, 0, 2, 7 }, [7004] = { "Boss Blade", 3, 0, 0, 2, 7 } }, { __index = keepItem })
    ForeverDB.drop = {
        [7001] = { 1003, 10000 },                      -- 1 of 1, nothing else known
        [7002] = { 1003, 10000, 1001, 2, 1002, 2 },    -- 1 of 1, other mobs 0.02%
        [7003] = { 1003, 2500 },                       -- 10 of 40
        [7004] = { 1003, 870 },                        -- 2 of 23, nothing else known
        [873] = { 1001, 500 },                         -- 1 of 20, the Codex says 0.05%
    }
    ForeverDB.seen = { c1003 = { [7001] = { 1, 1 }, [7002] = { 1, 1 }, [7003] = { 10, 40 }, [7004] = { 2, 23 } }, c1001 = { [873] = { 1, 20 } } }
    I.BuildNow()
    local function get(npc, id) for _, v in ipairs(I.Mob(npc).d) do local i, p, t = I.Unpack(v); if i == id then return p, t end end end
    local p, t = get(1003, 7001); ok("1 of 1 alone: rate unknown", p == 0 and t == 0, p)
    p, t = get(1003, 7002); ok("1 of 1 with a 0.02% item median stays tiny", p > 0 and p < 0.001 and t == 1, p)
    p, t = get(1003, 7003); ok("10 of 40 is Forever-confirmed", near(p, 0.25) and t == 2, p)
    p, t = get(1003, 7004); ok("2 of 23 alone: raw rate, an estimate", near(p, 0.087) and t == 1, p)
    p, t = get(1001, 873); ok("1 of 20 is weighed against the Codex rate", p > 0.0005 and p < 0.002 and t == 1, p)
    ForeverDB.drop, ForeverDB.seen, ForeverDB.item = keepDrop, keepSeen, keepItem
    I.BuildNow()
end
ok("Codex-only mob with instance map", m2001 and m2001.i == 189 and m2001.n == "Codex Only Mage")
ok("unknown-rate drop kept", (function() local id, p, t = I.Unpack(I.Mob(1002).d[1]); return id == 10300 and p == 0 and t == 0 end)())
local byName = I.ByName("  SCARLET   sorcerer ")
ok("name lookup is case/space-insensitive, two variants", byName and #byName == 2)
ok("map lookup", I.MapMobs(1420) and I.MapMobs(1420)[1] == 1001)
ok("instance lookup", I.InstanceMobs(189) and I.InstanceMobs(189)[1] == 2001)
ok("cache written with key", DropsyDB.cache and DropsyDB.cache.key:find("fdb:v2026.12.12.209", 1, true) and DropsyDB.cache.key:find("cx:0.4.5.1", 1, true))

-- reload from cache without touching the data addons
ForeverDB = nil
codexLoaded = false
I.Load()
ok("cache adopted on next session", I.Ready() and I.Mob(1001) ~= nil and ForeverDB == nil and not codexLoaded)
-- a ForeverDB update invalidates the cache
W.addons.ForeverDB.Version = "v2026.12.13.1"
I.Load()
ok("new ForeverDB version keeps old data visible but schedules a rebuild", I.Mob(1001) ~= nil and #W.timers > 0)
for i = #W.timers, 1, -1 do if W.timers[i] == I.Rebuild then table.remove(W.timers, i) end end
W.addons.ForeverDB.Version = "v2026.12.12.209"
I.Load()

---------------------------------------------------------------------------
-- prices + liquidity
---------------------------------------------------------------------------
local Pr = D.Prices
local e = Pr.Get(10300)
ok("realistic: capped at region sale avg", e.price == 450000 and e.tag == "S", e.price)
ok("sale rate parsed from *1000", near(e.rate, 0.3) and near(e.perDay, 1.2))
ok("steady seller tier + strict factor", e.tier == "normal" and near(e.factor, 0.85) and e.value == 382500, e.value)
local s = Pr.Get(873)
ok("rarely sells + low sale rate: 0.25 x 0.6", s.tier == "veryslow" and near(s.factor, 0.15) and s.value == 450000, s.value)
local mw = Pr.Get(4338)
ok("market kept when sale avg is higher", mw.price == 3500 and mw.tier == "fast" and mw.value == 3500)
local bop = Pr.Get(5555)
ok("soulbound at vendor price", bop.bop and bop.tag == "V" and bop.price == 20000 and bop.factor == 1)
ok("region data detected", Pr.HasRegionData())
D.P.liquidity.mode = "off"; D.Fire("OPTIONS_CHANGED")
ok("liquidity off = full price", Pr.Get(873).value == 3000000)
D.P.liquidity.mode = "strict"; D.Fire("OPTIONS_CHANGED")

---------------------------------------------------------------------------
-- value + score
---------------------------------------------------------------------------
local Sc = D.Score
local res = Sc.Mob(1001)
ok("score exists", res ~= nil)
local expect = 0.0083 * 382500 + 0.31 * 3500 + 0.0008 * 450000 + 0.05 * 20000
ok("value per kill", near(res.value, expect, 0.01), res.value)
ok("any valuable", near(res.anyP, 1 - (1 - 0.0083) * (1 - 0.31) * (1 - 0.0008) * (1 - 0.05), 1e-9))
ok("jackpot = staff", res.jackpot and res.jackpot.id == 873)
ok("bound recipe below floor at vendor price excluded (2g >= 1g floor -> included)", (function()
    for _, d in ipairs(res.drops) do if d.id == 5555 then return d.value == 20000 end end
    return false
end)())
local top = Sc.Top(res, 2)
ok("top keeps jackpot", top[2].id == 873 or top[1].id == 873)
ok("variant by level", Sc.ForName("Scarlet Sorcerer", 51).npc == 1002 and Sc.ForName("Scarlet Sorcerer", 34).npc == 1001)
ok("silk below mat floor filtered: wolf has no score", Sc.Mob(1003) == nil)
D.P.value.mat = false; D.Fire("PRICES_CHANGED")
ok("mats off removes mageweave", (function() for _, d in ipairs(Sc.Mob(1001).drops) do if d.id == 4338 then return false end end return true end)())
D.P.value.mat = true; D.Fire("PRICES_CHANGED")

---------------------------------------------------------------------------
-- formatting
---------------------------------------------------------------------------
ok("money", D.Money(382500) == "38|cffffd100g|r 25|cffc7c7cfs|r", D.Money(382500))
ok("chance", D.Chance(0.009) == "1 in 110" and D.Chance(0.31) == "31%" and D.Chance(0.045) == "4.5%", D.Chance(0.009))

---------------------------------------------------------------------------
-- secret selection
---------------------------------------------------------------------------
local Sx = D.Secret
ok("secret helpers available", Sx.CanSelect())
local out = Sx.Select(W.secret("B"), { { name = "A", text = "AAA" }, { name = "B", text = "BBB" } }, "NONE")
ok("secret select", out == "|c00000001|rBBB", out)
ok("secret fallback", Sx.Select(W.secret("Q"), { { name = "A", text = "AAA" } }, "NONE") == "|c00000001|rNONE")

---------------------------------------------------------------------------
-- detector candidates, tooltip paths, plates
---------------------------------------------------------------------------
W.map = 1420
D.Detector.RebuildCandidates()
local cands = D.Detector.TooltipCandidates()
ok("zone candidates", #cands == 1 and cands[1].name == "Scarlet Sorcerer")
ok("plate candidates", #D.Detector.PlateCandidates() == 1)

local unitTip = W.tooltipCalls[Enum.TooltipDataType.Unit]
ok("unit tooltip hook registered", type(unitTip) == "function")
W.units.mouseover = { name = "Scarlet Sorcerer", guid = "Creature-0-1-2-3-1001-0000", level = 34 }
W.displayed = { name = "Scarlet Sorcerer", unit = "mouseover", guid = "Creature-0-1-2-3-1001-0000" }
GameTooltip._lines = {}
unitTip(GameTooltip, {})
local joined = table.concat(GameTooltip._lines, "\n")
ok("plain tooltip: header + drops", joined:find("Dropsy", 1, true) and joined:find("Pattern: Red Mageweave Vest", 1, true) and joined:find("Staff of Jordan", 1, true), joined)

W.units.mouseover = { name = W.secret("Scarlet Sorcerer"), guid = W.secret("x"), level = W.secret("34") }
W.displayed = { name = W.secret("Scarlet Sorcerer"), unit = "mouseover", guid = W.secret("x") }
GameTooltip._lines = {}
unitTip(GameTooltip, {})
ok("secret tooltip: exactly one line, the right block", #GameTooltip._lines == 1 and GameTooltip._lines[1]:find("Pattern: Red Mageweave Vest", 1, true) and GameTooltip._lines[1]:find("|c00000001|r", 1, true), GameTooltip._lines[1])
W.displayed = { name = W.secret("Some Critter"), unit = "mouseover", guid = W.secret("y") }
W.units.mouseover = { name = W.secret("Some Critter") }
GameTooltip._lines = {}
unitTip(GameTooltip, {})
ok("secret tooltip: unmatched name adds an empty line only", #GameTooltip._lines == 1 and GameTooltip._lines[1] == "")

local itemTip = W.tooltipCalls[Enum.TooltipDataType.Item]
GameTooltip._lines = {}
itemTip(GameTooltip, { id = 10300 })
ok("item tooltip best farm", GameTooltip._lines[1] and GameTooltip._lines[1]:find("Codex Only Mage", 1, true), GameTooltip._lines[1])

W.units.nameplate1 = { name = "Scarlet Sorcerer", level = 34 }
W.units.nameplate2 = { name = W.secret("Scarlet Sorcerer") }
D.Plates.Update("nameplate1")
D.Plates.Update("nameplate2")
local function badgeText(u)
    for _, f in ipairs(W.frames) do
        local n = rawget(f, "_name"); if n and n:find("^Dropsy_PlateBadge") and rawget(f, "_parent") == W.plates[u] then return rawget(rawget(f, "text"), "_text") end
    end
end
ok("plain badge shows value", (badgeText("nameplate1") or ""):find("56|cffc7c7cfs|r", 1, true), badgeText("nameplate1"))
ok("secret badge selected", (badgeText("nameplate2") or ""):find("|c00000001|r", 1, true), badgeText("nameplate2"))

---------------------------------------------------------------------------
-- alerts, UI construction, test mode
---------------------------------------------------------------------------
W.chat = {}
D.Detector.Alert(Sc.Mob(1001))
ok("jackpot alert in chat", W.chat[1] and W.chat[1]:find("Scarlet Sorcerer", 1, true))
W.chat = {}
D.Detector.Alert(Sc.Mob(1001))
ok("alert throttled", #W.chat == 0)

---------------------------------------------------------------------------
-- follow / unfollow, toast with loot lines
---------------------------------------------------------------------------
local Fo = D.Follow
ok("not followed yet", not Fo.Is("Scarlet Sorcerer"))
Fo.Toggle("Scarlet Sorcerer")
ok("follow toggles on (name key)", Fo.Is("scarlet sorcerer") and DropsyDB.follow["scarlet sorcerer"].name == "Scarlet Sorcerer")
Fo.Toggle("Plains Wolf")      -- nothing valuable: circle only
D.Detector.RebuildCandidates()
D.Plates.Update("nameplate1")
D.Plates.Update("nameplate2")
ok("plain badge has the circle", (badgeText("nameplate1") or ""):find("UI-RaidTargetingIcon_2", 1, true), badgeText("nameplate1"))
ok("secret badge has the circle", (badgeText("nameplate2") or ""):find("UI-RaidTargetingIcon_2", 1, true))
W.units.nameplate3 = { name = "Plains Wolf", level = 10 }
W.units.nameplate4 = { name = W.secret("Plains Wolf") }
D.Plates.Update("nameplate3")
D.Plates.Update("nameplate4")
local wolf = badgeText("nameplate3") or ""
ok("followed worthless mob: circle only", wolf:find("UI-RaidTargetingIcon_2", 1, true) and not wolf:find("Gem", 1, true), wolf)
ok("followed worthless mob, secret name: circle", (badgeText("nameplate4") or ""):find("UI-RaidTargetingIcon_2", 1, true))

W.units.mouseover = { name = "Plains Wolf", guid = "Creature-0-1-2-3-1003-0000", level = 10 }
W.displayed = { name = "Plains Wolf", unit = "mouseover", guid = "Creature-0-1-2-3-1003-0000" }
GameTooltip._lines = {}
unitTip(GameTooltip, {})
ok("tooltip marks a followed mob without drops", GameTooltip._lines[1] and GameTooltip._lines[1]:find("following", 1, true))

DropsyDB.alerted = {}
W.chat = {}
D.Detector.Alert(Sc.Mob(1001))
local toast = Dropsy_Toast
ok("toast shown", toast and toast:IsShown())
local function toastRow(i) local r = rawget(toast, "rows")[i]; return rawget(r.name, "_text"), rawget(r.chance, "_text"), rawget(r.price, "_text") end
local n1, c1, p1 = toastRow(1)
local n3 = toastRow(3)
ok("toast lists loot: name, chance, price", n1 and n1:find("Pattern: Red Mageweave Vest", 1, true) and c1:find("1 in 120", 1, true) and p1:find("38g", 1, true), tostring(n1) .. " / " .. tostring(c1))
ok("toast has 3 loot lines", n3 ~= nil and n3 ~= "")
ok("toast title shows the circle for a followed mob", rawget(toast, "circle"):IsShown())
ok("followed mob: chat line has the circle", W.chat[1] and W.chat[1]:find("UI-RaidTargetingIcon_2", 1, true))
rawget(toast, "_scripts").OnClick(toast, "LeftButton")
ok("clicking the toast unfollows", not Fo.Is("Scarlet Sorcerer"))
ok("the button says follow again, in gold", rawget(rawget(toast, "follow").text, "_text") == "Follow" and rawget(toast, "follow").kind == "gold")
rawget(toast, "_scripts").OnClick(toast, "LeftButton")
ok("clicking again follows", Fo.Is("Scarlet Sorcerer"))
rawget(toast, "_scripts").OnClick(toast, "RightButton")
ok("right-click closes", not toast:IsShown())

DropsyDB.alerted = {}
W.chat = {}
D.Detector.Alert(D.Detector.Stub("Plains Wolf"))
ok("followed mob with no drops still alerts", W.chat[1] and W.chat[1]:find("Plains Wolf", 1, true) and toast:IsShown())
ok("its toast says so", rawget(rawget(toast, "sub"), "_text"):find("No valuable drops", 1, true))
W.chat = {}
D.Detector.Alert(D.Detector.Stub("Plains Wolf"))
ok("followed alert throttled within a minute", #W.chat == 0)

W.units.target = { name = "Dropsy Slash Target" }
SlashCmdList.DROPSY("follow")
ok("/dropsy follow uses the target", Fo.Is("Dropsy Slash Target"))
SlashCmdList.DROPSY("follow Dropsy Slash Target")
ok("/dropsy follow <name> toggles", not Fo.Is("Dropsy Slash Target"))
W.units.target = nil
ok("binding names defined", BINDING_NAME_DROPSY_FOLLOW_TARGET ~= nil and BINDING_HEADER_DROPSY == "Dropsy")

---------------------------------------------------------------------------
-- Polestar tracker tab
---------------------------------------------------------------------------
local Tk = D.Tracker
ok("planner registered with Polestar", type(PS.planners.dropsy) == "function")
-- earlier follows opened the tab automatically (autoOpen)
W.flush()
ok("following opened the Polestar tab", Tk.IsOpen() and PS.tabs[1].guideId == "lookup/dropsy/follow")
local def = Polestar.Lookup.BuildGuide("dropsy", "follow")
local valid, why = PolestarValid(def.steps)
ok("steps pass Polestar's goal rules", valid, why)
ok("guide title", def.title == "Dropsy: followed mobs")
local function stepFor(steps, name) for _, st in ipairs(steps) do if st.title == name then return st end end end
local sorc = stepFor(def.steps, "Scarlet Sorcerer")
ok("followed mob step: goto nearest spawn", sorc and sorc.goals[1].t == "goto" and sorc.goals[1].map == 1420 and sorc.goals[1].x == 50)
ok("kill goal with npc (manual: never completes on its own)", sorc.goals[2].t == "kill" and sorc.goals[2].target == "Scarlet Sorcerer" and sorc.goals[2].npc == 1001 and not sorc.goals[2].quest)
ok("collect goal for the jackpot, optional", sorc.goals[3].t == "collect" and sorc.goals[3].item == 873 and sorc.goals[3].optional)
ok("note lists loot with chance and price", sorc.note:find("Staff of Jordan", 1, true) and sorc.note:find("per kill", 1, true), sorc.note)
local wolf = stepFor(def.steps, "Plains Wolf")
ok("followed mob without drops still tracked", wolf and wolf.goals[#wolf.goals].t == "kill" and wolf.note:find("No valuable drops", 1, true))
ok("this map's mobs first", def.steps[1].title == "Scarlet Sorcerer", def.steps[1].title)

PS.replaced = {}
Fo.Toggle("Plains Wolf")
W.flush()
ok("unfollow refreshes the tab in place (ReplaceSteps)", #PS.replaced >= 1 and PS.replaced[#PS.replaced].gid == "lookup/dropsy/follow"
    and stepFor(PS.replaced[#PS.replaced].steps, "Plains Wolf") == nil)
Fo.Toggle("Codex Only Mage")
W.flush()
local mage = stepFor(PS.replaced[#PS.replaced].steps, "Codex Only Mage")
ok("dungeon mob: goto the dungeon entrance", mage and mage.goals[1].t == "goto" and mage.goals[1].entrance and mage.goals[1].x == 80, mage and mage.goals[1].text)
ok("dungeon mob kill has no coordinates", mage.goals[2].t == "kill" and mage.goals[2].map == nil)
ok("refreshed steps valid", PolestarValid(PS.replaced[#PS.replaced].steps))
Fo.Toggle("Codex Only Mage")
W.flush()

-- after /reload: the saved tab's guide is registered before Polestar reopens tabs
PS.registered = {}
PolestarCharDB = { tabs = { "lookup/dropsy/follow" } }
D.Fire("DB_READY")
ok("saved Polestar tab restored at load", #PS.registered == 1 and PS.registered[1].id == "lookup/dropsy/follow")
PolestarCharDB = nil
local saved = #PS.tabs
SlashCmdList.DROPSY("track")
ok("/dropsy track opens (or keeps) the tab", Tk.IsOpen() and #PS.tabs == saved)

D.Fire("TOGGLE_BROWSER")
ok("browser built", Dropsy_Browser ~= nil and Dropsy_Browser:IsShown())
D.Fire("BROWSER_SEARCH", "mageweave")
D.Fire("BROWSER_SHOW_MOB", 1001)
D.Fire("BROWSER_TAB", "follow")
ok("following tab", D.P.browser.tab == "follow")
W.flush()
D.Fire("TOGGLE_OPTIONS")
ok("settings are a page of the window", D.Browser.Page() == "settings" and D.P.browser.tab == "follow")
D.Fire("TOGGLE_OPTIONS")
ok("a second press closes it", D.Browser.Page() == nil)
D.Fire("TOGGLE_BROWSER")
ok("the window comes back on the last list", D.Browser.Page() == "follow")
D.P.value.jackpot = 990000
D.ResetSettings()
D.Browser.Refresh()
ok("reset gives the defaults back", D.P.value.jackpot == 250000 and D.P.scale == 1 and D.P.euiFont == false)
D.Fire("PRINT_STATUS")
D.Fire("PROBE")

W.chat = {}
D.Fire("TEST", "run")
local last = W.chat[#W.chat] or ""
ok("in-game self-check passes", last:find("all good", 1, true), table.concat(W.chat, " | "))
D.Fire("TEST", "tooltip")
D.Fire("TEST", "alert")
D.Fire("TEST", "clear")
ok("test data cleared", I.Mob(-9001) == nil)

dofile("tests/fix_tests.lua")(ok, near, W, PS, TSMV)
dofile("tests/new_tests.lua")(ok, W)
dofile("tests/mode_tests.lua")(ok, W)
dofile("tests/name_tests.lua")(ok, W)
dofile("tests/full_text_tests.lua")(ok, W)
dofile("tests/job_tests.lua")(ok, W)

W.flush()
local reads = {}
for k in pairs(__GLOBAL_READS) do reads[#reads + 1] = tostring(k) end
table.sort(reads)
print("undefined globals read (optional APIs expected): " .. table.concat(reads, ", "))
print(string.format("%d passed, %d failed", passes, failures))
if failures > 0 then os.exit(1) end
