-------------------------------------------------------------------------------
--  Dropsy / TestMode.lua
--  /dropsy test           fake mobs in this zone + fake prices (no TSM needed):
--                         a name shared by two variants, a jackpot, a slow
--                         seller, a drop with unknown rate, a rare spawn, and
--                         mobs that are filtered out (cheap mats, BoE green)
--  /dropsy test tooltip   preview the tooltip block and the secret-name
--                         selection (run on plain text: same output)
--  /dropsy test plates    give the nameplates you can see fake drops
--  /dropsy test alert     fire a jackpot alert and toast
--  /dropsy test run       self-checks, printed as pass/fail
--  /dropsy test clear     remove all test data
--  Only the first and "plates" stay until you clear them. The others clean up
--  after themselves: at once, or when the test alert is closed.
--  /dropsy status, /dropsy probe   diagnostics
--  Test data lives in memory only (never in the saved index).
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local T, I, Pr, Sc, F, Sx, V, Dt, S, Fo = D.Theme, D.Index, D.Prices, D.Score, D.Fmt, D.Secret, D.Value, D.Detector, D.Sources, D.Follow

local TM = {}
D.TestMode = TM

local ipairs, pairs, format = ipairs, pairs, string.format
local P = I.Pack

-- itemID -> quality, class, price (copper), sale rate, sold per day
local ITEMS = {
    [10300] = { q = 2, c = 9,  price = 450000, rate = 0.30, perDay = 1.2 },   -- Pattern: Red Mageweave Vest
    [4338]  = { q = 1, c = 7,  price = 3500,   rate = 0.62, perDay = 85 },    -- Mageweave Cloth
    [13017] = { q = 3, c = 2,  price = 120000, rate = 0.04, perDay = 0.1 },   -- Hellslayer Battle Axe (rarely sells)
    [873]   = { q = 4, c = 2,  price = 3000000, rate = 0.12, perDay = 0.3 },  -- Staff of Jordan (jackpot)
    [14047] = { q = 1, c = 7,  price = 6000,   rate = 0.70, perDay = 140 },   -- Runecloth
    [7910]  = { q = 2, c = 7,  price = 30000,  rate = 0.45, perDay = 6 },     -- Star Ruby
    [7078]  = { q = 2, c = 7,  price = 40000,  rate = 0.55, perDay = 12 },    -- Essence of Fire
    [7076]  = { q = 2, c = 7,  price = 15000,  rate = 0.50, perDay = 9 },     -- Essence of Earth
    [13468] = { q = 2, c = 7,  price = 800000, rate = 0.80, perDay = 4 },     -- Black Lotus (rate unknown here)
    [4306]  = { q = 1, c = 7,  price = 800,    rate = 0.60, perDay = 90 },    -- Silk Cloth (below the mat floor)
    [4500]  = { q = 2, c = 1,  price = 40000,  rate = 0.40, perDay = 3 },     -- Traveler's Backpack (BoE green, off by default)
    [10301] = { q = 2, c = 9,  price = 20000,  rate = 0.15, perDay = 0.4 },   -- Pattern: White Bandit Mask (slow)
}

local function Mobs(map)
    local m = map and { map } or nil
    return {
        [-9001] = { n = "Dropsy Test Sorcerer", l1 = 34, l2 = 35, r = 1, m = m, d = {
            P(10300, 83, 2), P(4338, 3100, 2), P(13017, 160, 1), P(873, 8, 1) } },
        [-9002] = { n = "Dropsy Test Sorcerer", l1 = 50, l2 = 52, m = m, d = {
            P(14047, 4000, 2), P(7910, 300, 1) } },
        [-9003] = { n = "Dropsy Test Elemental", l1 = 52, l2 = 53, r = 2, m = m, d = {
            P(7078, 3000, 2), P(7076, 2000, 1), P(13468, 0, 0) } },
        [-9004] = { n = "Dropsy Test Wolf", l1 = 20, m = m, d = { P(4306, 2000, 1) } },
        [-9005] = { n = "Dropsy Test Bandit", l1 = 22, l2 = 23, m = m, d = { P(4500, 140, 1), P(10301, 100, 1) } },
    }
end

local function ItemMeta()
    local out, prices = {}, {}
    for id, it in pairs(ITEMS) do
        out[id] = { n = nil, q = it.q, c = it.c }
        prices[id] = { price = it.price, rate = it.rate, perDay = it.perDay }
    end
    return out, prices
end

local keep               -- the extra mobs of a test that stays on, nil when none does
local alerting           -- the test alert is on screen or waits

local function Inject(extra)
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local mobs = Mobs(map)
    if extra then for k, v in pairs(extra) do mobs[k] = v end end
    local meta, prices = ItemMeta()
    Pr.SetTest(prices)
    I.SetTest(mobs, meta)
    Sc.Invalidate()
    Dt.Schedule()
end

local function Remove()
    Pr.SetTest(nil)
    I.SetTest(nil, nil)
    for _, m in pairs(Mobs()) do
        if Fo.Is(m.n) then Fo.Set(m.n, false) end
        D.db.alerted[D.NameKey(m.n)] = nil
    end
    Sc.Invalidate()
    Dt.Schedule()
end

-- After a test that only needed the data for a moment
local function Done()
    if alerting then return end
    if keep then Inject(keep) else Remove() end
end

function TM.On()
    keep = keep or {}
    Inject(keep)
    D.Print("test mode: 5 fake mobs in this zone with fake prices. /dropsy to see them, /dropsy test tooltip|plates|alert|run, /dropsy test clear.")
end

function TM.Clear()
    keep, alerting = nil, nil
    Remove()
    D.Print("test data removed.")
end

-------------------------------------------------------------------------------
--  Previews
-------------------------------------------------------------------------------
function TM.Tooltip()
    Inject(keep)
    Dt.RebuildCandidates()
    local res, variants = Sc.ForName("Dropsy Test Sorcerer", 34)
    GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    GameTooltip:SetText("Dropsy Test Sorcerer", 1, 0.82, 0)
    GameTooltip:AddLine("Level 34 Elite (readable name)", 1, 1, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(F.Header(res, variants), 1, 1, 1)
    for _, d in ipairs(Sc.Top(res, D.P.tooltip.lines)) do
        local l, r = F.DropParts(d)
        GameTooltip:AddDoubleLine(l, r, 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T.Color("muted", "Secret-name path (as in combat or a dungeon):"), 1, 1, 1)
    local cands = Dt.TooltipCandidates()
    local text = Sx.Select("Dropsy Test Elemental", cands, nil)
    if text then
        GameTooltip:AddLine(text, 1, 1, 1, false)
    else
        GameTooltip:AddLine(T.Color("jackpot", Sx.CanSelect() and "nothing to choose from" or "secret helpers missing on this client"), 1, 1, 1)
    end
    GameTooltip:Show()
    Done()
    C_Timer.After(15, function() if GameTooltip:GetOwner() == UIParent then GameTooltip:Hide() end end)
end

function TM.Plates()
    local extra, names, k = {}, {}, 0
    local tmpl = Mobs(nil)
    local order = { -9001, -9003, -9005 }
    for i = 1, 40 do
        local unit = "nameplate" .. i
        local name = UnitExists(unit) and D.PlainString(UnitName(unit))
        if name and not D.PlainBool(UnitIsPlayer(unit)) and not names[name] then
            names[name] = true
            k = k + 1
            local src = tmpl[order[(k - 1) % #order + 1]]
            extra[-9100 - k] = { n = name, l1 = src.l1, l2 = src.l2, r = src.r, d = src.d }
        end
    end
    keep = extra
    Inject(extra)
    C_Timer.After(0.6, D.Plates.RefreshAll)
    D.Print("test drops on %d visible nameplate name(s). /dropsy test clear removes them.", k)
end

function TM.Alert()
    Inject(keep)
    alerting = true
    Dt.Alert(Sc.Mob(-9001), true)
end
D.On("ALERT_CLOSED", function(npc)
    if npc == -9001 and alerting then alerting = nil; Done() end
end)

-------------------------------------------------------------------------------
--  Self-checks
-------------------------------------------------------------------------------
local function Checks()
    local pass, fail = 0, 0
    local function check(label, ok)
        if ok then pass = pass + 1 else fail = fail + 1; D.Print("|cffff8052FAIL|r %s", label) end
    end
    local id, p, trust = I.Unpack(I.Pack(250485, 8333, 2))
    check("pack/unpack", id == 250485 and math.abs(p - 0.8333) < 1e-9 and trust == 2)
    check("chance %", D.Chance(0.31) == "31%")
    check("chance 1 in N", D.Chance(1 / 120) == "1 in 120")
    check("strict factor, rarely sells + low sale rate", math.abs(Pr.Factor("veryslow", 0.04, "strict") - 0.15) < 1e-9)
    check("light factor, fast", Pr.Factor("fast", 0.7, "light") == 1)
    check("mat under floor ignored", V.Judge(4306, 800) == nil)
    local cat, jack = V.Judge(873, Pr.Get(873).value)
    check("epic jackpot", cat == "epic" and jack == true)
    local res = Sc.Mob(-9001)
    local sum = 0
    for _, d in ipairs(res.drops) do if d.p > 0 then sum = sum + d.p * d.value end end
    check("value per kill = sum of chance x value", math.abs(res.value - sum) < 0.5)
    check("liquidity applied (axe rarely sells)", (function()
        for _, d in ipairs(res.drops) do if d.id == 13017 then return d.value < d.price end end
        return false
    end)())
    local v1 = Sc.ForName("Dropsy Test Sorcerer", 51)
    check("variant picked by level", v1 and v1.npc == -9002)
    check("filtered mob has no result", Sc.Mob(-9004) == nil)
    local top = Sc.Top(res, 1)
    check("jackpot always in top", top[1] and top[1].id == 873)
    if Sx.CanSelect() then
        local out = Sx.Select("B", { { name = "A", text = "AAA" }, { name = "B", text = "BBB" }, { name = "C", text = "CCC" } }, "NONE")
        local plain = D.PlainString(out)
        check("secret select picks the match", plain and plain:find("BBB", 1, true) and not plain:find("AAA", 1, true) and not plain:find("NONE", 1, true))
        local none = D.PlainString(Sx.Select("Z", { { name = "A", text = "AAA" } }, "NONE"))
        check("secret select falls back", none and none:find("NONE", 1, true) ~= nil)
    else
        D.Print("secret helpers missing on this client: secret-name tooltips are off")
    end
    D.Print("self-check: %d passed, %s", pass, fail == 0 and "|cff5fd068all good|r" or ("|cffff8052" .. fail .. " failed|r"))
end

function TM.Run()
    -- the checks are written for Luxury; the player's mode comes back after them
    local mode = D.P.mode
    D.P.mode = "luxury"
    Inject(keep)
    local ok, err = pcall(Checks)
    D.P.mode = mode
    Done()
    if not ok then D.Print("|cffff8052the self-check stopped:|r %s", tostring(err)) end
end

-------------------------------------------------------------------------------
--  Diagnostics
-------------------------------------------------------------------------------
local function YesNo(b) return b and "|cff5fd068yes|r" or "|cffff8052no|r" end

D.On("PRINT_STATUS", function()
    local st = S.Status()
    local idx, prog, note = I.State()
    D.Print("version %s, mode %s", D.VERSION, D.MODES[D.P.mode])
    D.Print("ForeverDB: %s%s", YesNo(st.fdb.installed), st.fdb.version and (" " .. st.fdb.version) or "")
    D.Print("Polestar Codex: %s%s", YesNo(st.codex.installed), st.codex.version and (" " .. st.codex.version) or "")
    D.Print("index: %s%s, %d mobs", idx, idx == "building" and format(" %d%% (%s)", math.floor((prog or 0) * 100), note or "") or note and (" (" .. note .. ")") or "", I.Count())
    D.Print("TSM: %s, region sale data: %s", YesNo(Pr.HasTSM()), YesNo(Pr.HasRegionData()))
    D.Print("zone candidates: %d tooltip, %d badges; secret helpers: %s", #Dt.TooltipCandidates(), #Dt.PlateCandidates(), YesNo(Sx.CanSelect()))
end)

D.On("PROBE", function()
    local unit = UnitExists("target") and "target" or (UnitExists("mouseover") and "mouseover" or nil)
    D.Print("in instance: %s, combat: %s, secret helpers: %s", YesNo(IsInInstance()), YesNo(InCombatLockdown()), YesNo(Sx.CanSelect()))
    if not unit then D.Print("target or mouse over a mob to probe it.") return end
    local name, guid = UnitName(unit), UnitGUID(unit)
    D.Print("%s: name %s, GUID %s, level %s", unit,
        D.IsSecret(name) and "|cffff9a3csecret|r" or tostring(name),
        D.IsSecret(guid) and "|cffff9a3csecret|r" or tostring(F.NpcFromGUID(guid) or guid),
        D.IsSecret(UnitLevel(unit)) and "secret" or tostring(UnitLevel(unit)))
    local res, variants, known = F.ScoreUnit(unit)
    if known then
        D.Print("lookup: %s", res and format("%s, %s/kill, %d drops, %d variant(s)", res.name, D.Money(res.value), #res.drops, variants) or "nothing valuable")
    else
        D.Print("lookup: name is secret; the tooltip and badge choose among %d zone candidates", #Dt.TooltipCandidates())
    end
end)

D.On("TEST", function(arg)
    if arg == "" or arg == "on" then TM.On()
    elseif arg == "tooltip" then TM.Tooltip()
    elseif arg == "plates" then TM.Plates()
    elseif arg == "alert" then TM.Alert()
    elseif arg == "run" then TM.Run()
    elseif arg == "clear" or arg == "off" then TM.Clear()
    else D.Print("/dropsy test [tooltip|plates|alert|run|clear]") end
end)
