-------------------------------------------------------------------------------
--  Dropsy / Tracker.lua
--  Followed mobs in Polestar's guide window, as a tab of their own
--  ("Dropsy: followed mobs"), so Polestar's arrow, target button, map pins
--  and step list lead to them.
--
--  Built only on Polestar's public extension points:
--    Polestar.Lookup.RegisterPlanner(kind, build)  a guide kind other addons
--        build: build(id) -> { title, steps }; Polestar registers it unsaved
--        as "lookup/<kind>/<id>" and opens it in a tab (Lookup.Guide)
--    Polestar.API.ReplaceSteps(guideId, steps)     new steps in place, the
--        player's place, done steps and skips kept (API.version 1)
--    Polestar.RegisterGuide(def) / Lookup.BuildGuide(kind, id)
--        to bring the tab back after /reload: Polestar rebuilds saved
--        Lookup tabs at its own ADDON_LOADED, before Dropsy is loaded, so
--        Dropsy registers its guide itself at its ADDON_LOADED, before the
--        Engine reopens saved tabs at login. Which tabs are saved is read
--        from PolestarCharDB (read only, never written).
--  Nothing of Polestar's frames or settings is touched.
--
--  One step per followed mob, the nearest first:
--    goto     the nearest known spawn (Codex spawns), or the dungeon's way in
--    kill     the mob: a kill without a quest is a MANUAL goal in Polestar,
--             so it never completes on its own - the mob stays tracked until
--             you unfollow it (or tick it to move on to the next one)
--    collect  its best drop (jackpot first), optional, so the target button
--             shows what you are farming for
--    note     value per kill and the top drops with chance and price
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local I, Sc, Fo, S = D.Index, D.Score, D.Follow, D.Sources

local Tk = {}
D.Tracker = Tk

local type, pairs, ipairs, pcall, tostring, format, floor, tsort = type, pairs, ipairs, pcall, tostring, string.format, math.floor, table.sort

Tk.KIND, Tk.ID = "dropsy", "follow"
Tk.GUIDE_ID = "lookup/" .. Tk.KIND .. "/" .. Tk.ID
Tk.TITLE = "Dropsy: followed mobs"

local function PS()
    local P = _G.Polestar
    if type(P) == "table" and type(P.Lookup) == "table" and type(P.Lookup.RegisterPlanner) == "function"
        and type(P.Lookup.Guide) == "function" then
        return P
    end
    return nil
end

function Tk.Available() return PS() ~= nil end
local function Enabled() return D.P and D.P.tracker and D.P.tracker.enabled and Tk.Available() end

-------------------------------------------------------------------------------
--  Plain text (Polestar escapes colour codes in guide text)
-------------------------------------------------------------------------------
local function MoneyPlain(c)
    if type(c) ~= "number" then return "?" end
    c = floor(c + 0.5)
    local g, s = floor(c / 10000), floor(c / 100) % 100
    if g >= 100 then return format("%dg", g) end
    if g > 0 then return s > 0 and format("%dg %ds", g, s) or format("%dg", g) end
    if s > 0 then return format("%ds", s) end
    return format("%dc", c % 100)
end
Tk.MoneyPlain = MoneyPlain

local function ItemNamePlain(id)
    local m = I.Item(id)
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if GetInfo then
        local ok, n = pcall(GetInfo, id)
        if ok and n then return n end
    end
    return (m and m.n) or ("item " .. id)
end

local function NoteFor(res)
    if not res then return "No valuable drops known." end
    local parts = {}
    if res.value > 0 then
        parts[#parts + 1] = MoneyPlain(res.value) .. " per kill, any valuable drop " .. D.OneIn(res.anyP)
    end
    local drops = {}
    for _, d in ipairs(Sc.Top(res, D.P.alerts.drops or 3)) do
        drops[#drops + 1] = format("%s %s (%s)", ItemNamePlain(d.id), d.p > 0 and D.Chance(d.p) or "rate ?", MoneyPlain(d.value))
    end
    if #drops > 0 then parts[#parts + 1] = "Drops: " .. table.concat(drops, ", ") end
    return #parts > 0 and table.concat(parts, ". ") .. "." or "No valuable drops known."
end

-------------------------------------------------------------------------------
--  Where a mob is: its nearest Codex spawn, else its dungeon's way in
-------------------------------------------------------------------------------
local function Codex()
    local P = PS()
    local C = P and P.Codex
    if type(C) == "table" and type(C.Npc) == "function" then return C end
    return nil
end

local function PlayerSpot()
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not map then return nil end
    local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return map end
    local x, y = pos:GetXY()
    return map, x * 100, y * 100
end

-- Where a followed mob stands: { v, npc, spots = { { npc, map, x, y, f }, ... },
-- entrance = { npc, map, x, y, f, name } }. Kept with the followed mob, so a tab
-- that comes back at login does not have to load the whole Codex.
-- load: the Codex may be loaded when a followed mob is new or the data changed
local MAX_SPOTS = 150
local function Places(e, load)
    -- the Codex's version too: its source can be off while the tab still uses it
    local key = tostring(I.CacheKey()) .. "|" .. tostring(S.Codex.VersionKey())
    if type(e.spots) == "table" and e.spots.v == key then return e.spots end
    local C, list = Codex(), I.ByName(e.name)
    if not (C and list and S.Codex.Installed()) then return e.spots end
    if type(C.IsLoaded) == "function" and not C.IsLoaded() and not (load and S.Codex.Load()) then return e.spots end
    local out = { v = key, npc = list[1], spots = {} }
    for _, npc in ipairs(list) do
        local ok, rec = pcall(C.Npc, npc)
        if ok and type(rec) == "table" then
            for _, sp in ipairs(rec.spawns or {}) do
                if #out.spots < MAX_SPOTS and type(sp) == "table" and type(sp.map) == "number" and type(sp.x) == "number" and type(sp.y) == "number" then
                    out.spots[#out.spots + 1] = { npc = npc, map = sp.map, x = sp.x, y = sp.y, f = sp.f }
                end
            end
            if not out.entrance and type(rec.instance) == "string" and type(C.Instance) == "function" then
                local ok2, inst = pcall(C.Instance, rec.instance)
                local way = ok2 and type(inst) == "table" and inst.entrance
                if type(way) == "table" then
                    out.entrance = { npc = npc, map = way.map, x = way.x, y = way.y, f = way.f, name = inst.name }
                end
            end
        end
    end
    -- not from an old index, and not test mode's mobs
    if I.State() == "ready" and not I.IsTest(list[1]) then e.spots = out end
    return out
end

-- followed mob -> npcID, spot { map, x, y, f } | nil, distance rank (lower = nearer)
local function Locate(e, here, hx, hy, load)
    local p = Places(e, load)
    if type(p) ~= "table" then
        local list = I.ByName(e.name)
        return list and list[1], nil, 3
    end
    local best, bestD
    for _, sp in ipairs(p.spots) do
        local d
        if sp.map == here and hx then
            d = ((sp.x - hx) ^ 2 + (sp.y - hy) ^ 2) ^ 0.5          -- same map: 0..142
        elseif sp.map == here then
            d = 150
        else
            d = 1000
        end
        if not bestD or d < bestD then best, bestD = sp, d end
    end
    if best then return best.npc, best, bestD < 1000 and 1 or 2, nil, bestD end
    if p.entrance then return p.entrance.npc, p.entrance, 2, p.entrance.name end
    return p.npc, nil, 3
end

local function At(goal, sp)
    if sp and type(sp.map) == "number" and type(sp.x) == "number" and type(sp.y) == "number"
        and sp.x >= 0 and sp.x <= 100 and sp.y >= 0 and sp.y <= 100 then
        goal.map, goal.x, goal.y = sp.map, sp.x, sp.y
        if sp.f == "e" then goal.f = "e" end
    end
    return goal
end

-------------------------------------------------------------------------------
--  Steps
-------------------------------------------------------------------------------
-- load: see Places
function Tk.Steps(load)
    local here, hx, hy = PlayerSpot()
    local rows = {}
    for _, e in ipairs(Fo.List()) do
        local res = Sc.ForName(e.name)
        local npc, spot, rank, instName, dist = Locate(e, here, hx, hy, load)
        rows[#rows + 1] = { name = e.name, res = res, npc = npc, spot = spot, rank = rank, inst = instName, dist = dist or 0 }
    end
    -- this map's mobs first (nearest first), then the rest by value
    tsort(rows, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.rank == 1 and a.dist ~= b.dist then return a.dist < b.dist end
        local va, vb = a.res and a.res.value or 0, b.res and b.res.value or 0
        if va ~= vb then return va > vb end
        return a.name < b.name
    end)
    local steps = {}
    for _, r in ipairs(rows) do
        local goals = {}
        if r.spot then
            goals[#goals + 1] = At({ t = "goto", text = r.inst or r.name, entrance = r.inst and true or nil }, r.spot)
        end
        local kill = { t = "kill", target = r.name, npc = type(r.npc) == "number" and r.npc > 0 and r.npc or nil }
        goals[#goals + 1] = r.inst and kill or At(kill, r.spot)
        local best = r.res and (r.res.jackpot or Sc.Top(r.res, 1)[1])
        if best then
            local collect = { t = "collect", item = best.id, itemName = ItemNamePlain(best.id), count = 1, fresh = true, optional = true, npc = kill.npc }
            goals[#goals + 1] = r.inst and collect or At(collect, r.spot)
        end
        steps[#steps + 1] = { title = r.name, goals = goals, note = NoteFor(r.res) }
    end
    if #steps == 0 then
        steps[1] = { title = "Nothing followed", goals = { { t = "note", text = "Follow a mob in Dropsy (click its alert, the browser's Follow button or /dropsy follow) and it shows up here." } } }
    end
    return steps
end

function Tk.Build(id)
    if id ~= Tk.ID then return nil, "unknown" end
    return { title = Tk.TITLE, category = "Dropsy", steps = Tk.Steps() }
end

-------------------------------------------------------------------------------
--  Open / refresh
-------------------------------------------------------------------------------
local REASONS = {
    tabs = "Polestar has six tabs open: close one to add Dropsy's.",
    combat = "Polestar can't load its data in combat: try again after the fight.",
    missing = "Polestar's Codex (Polestar_Codex) is not installed.",
}

local function TabIndex()
    local P = PS()
    local E = P and P.Engine
    if not (E and type(E.GetTabs) == "function") then return nil end
    local ok, tabs = pcall(E.GetTabs)
    if not ok or type(tabs) ~= "table" then return nil end
    for i, t in ipairs(tabs) do
        if type(t) == "table" and t.guideId == Tk.GUIDE_ID then return i end
    end
    return nil
end

function Tk.IsOpen() return TabIndex() ~= nil end

-- Quietly: the tab is Dropsy's own, so Polestar need not offer it for reopening
local function Close()
    local i = TabIndex()
    local E = i and PS().Engine
    if E and type(E.CloseTab) == "function" then pcall(E.CloseTab, i, true) end
end

function Tk.Open(quiet)
    local P = PS()
    if not P then
        if not quiet then D.Print("Polestar is not loaded.") end
        return false
    end
    if InCombatLockdown() then
        D.RunOutOfCombat(function() if Enabled() then Tk.Open(quiet) end end, "tracker open")
        return false
    end
    local ok, gid, reason = pcall(P.Lookup.Guide, Tk.KIND, Tk.ID)
    if ok and gid then return true end
    if not quiet then D.Print("could not open the Polestar tab: %s", REASONS[reason or ""] or tostring(reason or gid)) end
    return false
end

local pending = false
function Tk.Refresh()
    if not Enabled() or not Tk.IsOpen() then return end
    if pending then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = false
        D.RunOutOfCombat(function()
            if not Enabled() or not Tk.IsOpen() then return end
            local P = PS()
            local api = P and P.API
            if not (api and type(api.ReplaceSteps) == "function") then return end
            local ok, done, reason = pcall(api.ReplaceSteps, Tk.GUIDE_ID, Tk.Steps(true))
            if ok and done == false and reason == "busy" then
                C_Timer.After(0.5, Tk.Refresh)
            elseif not ok then
                D.Error("Polestar tab", done)
            end
        end, "tracker refresh")
    end)
end

-- Following a mob opens the tab (option), any change refreshes it
D.On("FOLLOW_CHANGED", function(_, on)
    if not Enabled() then return end
    if Tk.IsOpen() then
        Tk.Refresh()
    elseif on and D.P.tracker.autoOpen then
        C_Timer.After(0.2, function() Tk.Open(true) end)
    end
end)
-- New prices, a new zone (nearest first), the index arriving: refresh
D.On("CANDIDATES_READY", Tk.Refresh)
D.On("TRACKER_OPEN", function()
    if D.P.tracker.enabled then
        Tk.Open(false)
    else
        D.Print("this is switched off. Turn on \"Followed mobs in Polestar's guide window\" in the settings.")
    end
end)

-- The setting: off closes the tab, on brings it back
local was
D.On("OPTIONS_CHANGED", function()
    local on = D.P.tracker.enabled
    if on == was then return end
    was = on
    if not on then
        D.RunOutOfCombat(function() if not D.P.tracker.enabled then Close() end end, "tracker close")
    elseif D.P.tracker.autoOpen and Fo.Count() > 0 then
        Tk.Open(true)
    end
end)

-------------------------------------------------------------------------------
--  Registration
-------------------------------------------------------------------------------
do
    local P = PS()
    if P then
        local ok, err = pcall(P.Lookup.RegisterPlanner, Tk.KIND, Tk.Build)
        if not ok then D.Error("Polestar", err) end
    end
end

-- A saved Dropsy tab comes back after /reload: Polestar rebuilt its saved
-- Lookup tabs before Dropsy loaded, so register the guide now, before the
-- Engine reopens the tabs at login.
local function SavedTab()
    local s = _G.PolestarCharDB
    if type(s) ~= "table" then return false end
    if s.guide == Tk.GUIDE_ID then return true end
    if type(s.tabs) == "table" then
        for _, gid in pairs(s.tabs) do if gid == Tk.GUIDE_ID then return true end end
    end
    return false
end

D.On("DB_READY", function()
    was = D.P.tracker.enabled
    local P = PS()
    if not (P and D.P.tracker.enabled and SavedTab()) then return end
    if type(P.Lookup.BuildGuide) ~= "function" or type(P.RegisterGuide) ~= "function" then return end
    local ok, def = pcall(P.Lookup.BuildGuide, Tk.KIND, Tk.ID)
    local err = def
    if ok and type(def) == "table" then ok, err = pcall(P.RegisterGuide, def) end
    if not ok then D.Error("Polestar tab", err) end
end)
