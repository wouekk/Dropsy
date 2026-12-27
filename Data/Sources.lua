-------------------------------------------------------------------------------
--  Dropsy / Data/Sources.lua
--  Adapters over the drop databases Dropsy reads. Addons can't go online, so
--  "online" data reaches the game as data addons that update themselves:
--
--    ForeverDB (CurseForge "forever-db", github.com/foreverfraddons/forever-db)
--      Rebuilt twice a day from WoW Forever's own tables, VMaNGOS, cMaNGOS,
--      pfQuest, Drop Tables and players' Forever recordings (a recorded rate
--      replaces the estimate once an item was looted 20+ times). Drop rates are
--      the median of the sources. Load on demand; global ForeverDB:
--        drop[itemID] = { npcID, chance, npcID, chance, ... }  chance per 10000, 0 = unknown
--        npc[npcID]   = { name, sub, minLv, maxLv, rank }
--        item[itemID] = { name, quality, reqLevel, itemLevel, class, subclass, invType, icon, ... }
--        seen["c"..npcID][itemID] = { drops, corpses }   players' recordings behind a rate
--        spm["c"..npcID] = { [uiMap] = { x, y, ... } }        where it stands
--        spw["c"..npcID] = { { mapID, x, y, ... }, ... }       the same in world coordinates
--        inst[mapID]  = { n = name, b = { { n = { npcID, ... }, i = { itemID, ... } }, ... }, r = { npcID, ... } }
--                       dungeons and raids: bosses with their loot, rares
--        skin[itemID] = { npcID, chance, ... }   what skinning gives, chance per 10000
--        gold[npcID]  = { average copper per kill, smallest, largest, kills }
--        meta         = build date, hash, counts
--      ForeverDB_Full (global ForeverDBFull, optional): larger extra tables
--
--    Polestar Codex (Polestar_Codex, read through Polestar.Codex's documented
--      lookups only: Load, Meta, Each, Item, Npc, Instance). Every drop carries
--      its provenance (Forever server sniffs, Polestar's player recordings,
--      pfQuest, AtlasLoot, web), its chance in percent, and every NPC its
--      spawn maps (uiMap ids) or its instance. Used for trust, for zones and
--      as a second opinion.
--
--  Trust codes (stored with every drop): 2 = confirmed on Forever (a recording
--  of at least 5 drops on 20 corpses in ForeverDB), 1 = estimate (mostly Classic
--  1.12 rates, or recordings without a known sample), 0 = rate unknown.
--  Everything is read defensively: a field that isn't the expected type is
--  skipped, never trusted.
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D

local S = {}
D.Sources = S

local type, pairs, ipairs, pcall, tonumber, tostring, floor = type, pairs, ipairs, pcall, tonumber, tostring, math.floor
local lower, find = string.lower, string.find

S.TRUST_UNKNOWN, S.TRUST_ESTIMATE, S.TRUST_FOREVER = 0, 1, 2

-- Rank flags (bit values): elite 1, rare 2, boss 4
S.ELITE, S.RARE, S.BOSS = 1, 2, 4

local function AddonVersion(name)
    if not (C_AddOns and C_AddOns.GetAddOnMetadata) then return nil end
    local ok, v = pcall(C_AddOns.GetAddOnMetadata, name, "Version")
    if ok and type(v) == "string" and v ~= "" then return v end
    return nil
end

local function IsLoaded(name)
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return false end
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
    return ok and loaded and true or false
end

-- -> can it be used, is it only switched off in the addon list
local function AddonExists(name)
    if IsLoaded(name) then return true, false end
    if not (C_AddOns and C_AddOns.GetAddOnInfo) then return false, false end
    local ok, n, _, _, _, reason = pcall(C_AddOns.GetAddOnInfo, name)
    if not ok or not n or reason == "MISSING" then return false, false end
    if reason == "DISABLED" then return false, true end
    return true, false
end

local function LoadAddon(name)
    if IsLoaded(name) then return true end
    if InCombatLockdown() then return false, "combat" end
    if not (C_AddOns and C_AddOns.LoadAddOn) then return false, "unavailable" end
    local ok, loaded, reason = pcall(C_AddOns.LoadAddOn, name)
    if not ok then return false, "error" end
    return loaded and true or false, reason
end

-------------------------------------------------------------------------------
--  ForeverDB
-------------------------------------------------------------------------------
local FDB = { key = "foreverdb", label = "ForeverDB" }
S.FDB = FDB

local FDB_FULL = { "ForeverDB_Full", "ForeverDBFull" }

local function FDBGlobal()
    local g = _G.ForeverDB
    if type(g) == "table" then return g end
    return nil
end

local function BaseDrops()
    local g = FDBGlobal()
    return g and type(g.drop) == "table" and g.drop or nil
end

-- ForeverDB_Full is a separate addon with its own global (ForeverDBFull).
local function FullDrops()
    local g = _G.ForeverDBFull
    return type(g) == "table" and type(g.drop) == "table" and g.drop or nil
end

-- full: the full lists, when they are loaded
function FDB.Drops(full)
    return full and FullDrops() or BaseDrops()
end

function FDB.Installed()
    return AddonExists("ForeverDB") or FDBGlobal() ~= nil
end

function FDB.Disabled()
    local _, off = AddonExists("ForeverDB")
    return off
end

-- The full lists' addon, nil when it can't be used
local function FullAddon()
    for _, n in ipairs(FDB_FULL) do if AddonExists(n) then return n end end
    return nil
end
function FDB.FullInstalled() return FullAddon() ~= nil end

-- Version without loading the data (addon metadata), for the index cache key.
function FDB.VersionKey()
    local v = AddonVersion("ForeverDB")
    local full = D.P and D.P.sources.full and FullAddon()
    if full then v = (v or "?") .. "+full" .. (AddonVersion(full) or "?") end
    return v
end

-- -> loaded, reason
function FDB.Load()
    if BaseDrops() then return true end
    local loaded, reason = LoadAddon("ForeverDB")
    if BaseDrops() then return true end
    return false, reason or (loaded and "empty" or "missing")
end

function FDB.LoadFull()
    if FullDrops() then return true end
    local name = FullAddon()
    if not name then return false, "missing" end
    local loaded, reason = LoadAddon(name)
    if FullDrops() then return true end
    return false, reason or (loaded and "empty" or "missing")
end

function FDB.Meta()
    local g = FDBGlobal()
    return g and type(g.meta) == "table" and g.meta or nil
end

-- Players' recording behind a rate -> drops seen, corpses looted | nil
function FDB.Sample(npc, itemID)
    local g = FDBGlobal()
    local t = g and type(g.seen) == "table" and g.seen["c" .. npc]
    local v = type(t) == "table" and t[itemID]
    if type(v) ~= "table" then return nil end
    local d, n = tonumber(v[1]), tonumber(v[2])
    if not d or not n or d < 1 or n < d then return nil end
    return d, n
end

-- fn(itemID, flatRow) for every drop row
function FDB.EachDropRow(fn, full)
    local t = FDB.Drops(full)
    if type(t) ~= "table" then return end
    for itemID, row in pairs(t) do
        itemID = tonumber(itemID)
        if itemID and type(row) == "table" then
            if fn(itemID, row) == false then return end
        end
    end
end

local CLASSIC_RANK = { [0] = 0, [1] = S.ELITE, [2] = S.ELITE + S.RARE, [3] = S.ELITE + S.BOSS, [4] = S.RARE }
local function RankFlags(rank)
    if type(rank) == "number" then return CLASSIC_RANK[rank] or 0 end
    if type(rank) == "string" then
        local r, f = lower(rank), 0
        if find(r, "elite", 1, true) then f = f + S.ELITE end
        if find(r, "rare", 1, true) then f = f + S.RARE end
        if find(r, "boss", 1, true) then f = f + S.BOSS end
        return f
    end
    return 0
end
S.RankFlags = RankFlags

-- What either database knows: "elite" in one and "boss" in the other is both
function S.MergeRank(a, b)
    a, b = a or 0, b or 0
    local r = 0
    for _, flag in ipairs({ S.ELITE, S.RARE, S.BOSS }) do
        if floor(a / flag) % 2 == 1 or floor(b / flag) % 2 == 1 then r = r + flag end
    end
    return r
end

-- -> name, minLv, maxLv, rankFlags | nil
function FDB.Npc(id)
    local g = FDBGlobal()
    local row = g and type(g.npc) == "table" and g.npc[id]
    if type(row) ~= "table" then return nil end
    local name = row[1]
    if type(name) ~= "string" or name == "" then return nil end
    local l1, l2 = tonumber(row[3]), tonumber(row[4])
    return name, l1, l2 or l1, RankFlags(row[5])
end

-- fn(uiMap) for every zone map it stands on; fn(nil, mapID) for a dungeon
function FDB.EachPlace(id, fn)
    local g = FDBGlobal()
    if not g then return end
    local key = "c" .. id
    local onMap = type(g.spm) == "table" and g.spm[key]
    if type(onMap) == "table" then
        for map in pairs(onMap) do
            map = tonumber(map)
            if map then fn(map) end
        end
        return
    end
    local world = type(g.spw) == "table" and g.spw[key]
    if type(world) ~= "table" then return end
    for _, spot in pairs(world) do
        local mapID, x, y = nil, nil, nil
        if type(spot) == "table" then mapID, x, y = tonumber(spot[1]), tonumber(spot[2]), tonumber(spot[3]) end
        if mapID and mapID > 1 then             -- 0 and 1 are the two continents
            fn(nil, mapID)
        elseif mapID and x and y and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
            local ok, uiMap = pcall(C_Map.GetMapPosFromWorldPos, mapID, CreateVector2D(x, y))
            local info = ok and type(uiMap) == "number" and C_Map.GetMapInfo(uiMap)
            if info and info.mapType == ((Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3) then fn(uiMap) end
        end
    end
end

-- How many places it stands at, 0 when nobody knows
function FDB.Spots(id)
    local g = FDBGlobal()
    local key, n = "c" .. id, 0
    local world = g and type(g.spw) == "table" and g.spw[key]
    if type(world) == "table" then
        for _, spot in pairs(world) do          -- { mapID, x, y, x, y, ... }
            if type(spot) == "table" then n = n + floor((#spot - 1) / 2) end
        end
    end
    local onMap = n == 0 and g and type(g.spm) == "table" and g.spm[key]
    if type(onMap) == "table" then
        for _, xy in pairs(onMap) do
            if type(xy) == "table" then n = n + floor(#xy / 2) end
        end
    end
    return n
end

-- fn(npcID, average copper per kill) from at least 5 looted corpses
function FDB.EachCoin(fn)
    local g = FDBGlobal()
    if not (g and type(g.gold) == "table") then return end
    for id, r in pairs(g.gold) do
        id = tonumber(id)
        local coin, kills = type(r) == "table" and tonumber(r[1]), type(r) == "table" and tonumber(r[4])
        if id and coin and coin >= 1 and kills and kills >= 5 then fn(id, floor(coin)) end
    end
end

-- fn(itemID, npcID, basis points) for every skin
function FDB.EachSkin(fn)
    local g = FDBGlobal()
    if not (g and type(g.skin) == "table") then return end
    for itemID, row in pairs(g.skin) do
        itemID = tonumber(itemID)
        if itemID and type(row) == "table" then
            for k = 1, #row - 1, 2 do
                local npc, bp = tonumber(row[k]), tonumber(row[k + 1])
                if npc and bp and bp >= 1 then fn(itemID, npc, floor(bp > 10000 and 10000 or bp)) end
            end
        end
    end
end

-- Dungeons and raids: fn(mapID, name, bosses, rares)
-- bosses = { { n = { npcID, ... }, i = { itemID, ... } }, ... }
function FDB.EachInstance(fn)
    local g = FDBGlobal()
    if not (g and type(g.inst) == "table") then return end
    for id, r in pairs(g.inst) do
        id = tonumber(id)
        if id and type(r) == "table" then
            fn(id, type(r.n) == "string" and r.n ~= "" and r.n or nil, type(r.b) == "table" and r.b or {}, type(r.r) == "table" and r.r or {})
        end
    end
end

-- -> name, quality, classID, subclassID, icon | nil
function FDB.Item(id)
    local g = FDBGlobal()
    local row = g and type(g.item) == "table" and g.item[id]
    if type(row) ~= "table" then return nil end
    return type(row[1]) == "string" and row[1] or nil, tonumber(row[2]), tonumber(row[5]), tonumber(row[6]), row[8]
end

-------------------------------------------------------------------------------
--  Polestar Codex
-------------------------------------------------------------------------------
local CX = { key = "codex", label = "Polestar Codex" }
S.Codex = CX

local function Codex()
    local P = _G.Polestar
    local c = type(P) == "table" and P.Codex
    if type(c) == "table" and type(c.Item) == "function" and type(c.Each) == "function" and type(c.Load) == "function" then
        return c
    end
    return nil
end
CX.API = Codex

function CX.Installed()
    return Codex() ~= nil and (AddonExists("Polestar_Codex"))
end

function CX.Disabled()
    local _, off = AddonExists("Polestar_Codex")
    return Codex() ~= nil and off
end

function CX.VersionKey()
    local v = AddonVersion("Polestar_Codex")
    return v
end

function CX.Load()
    local c = Codex()
    if not c then return false, "missing" end
    if c.IsLoaded and c.IsLoaded() then return true end
    if InCombatLockdown() then return false, "combat" end
    local ok, loaded, reason = pcall(c.Load)
    if ok and loaded then return true end
    return false, ok and reason or "error"
end

function CX.Meta()
    local c = Codex()
    if not (c and c.Meta) then return nil end
    local ok, m = pcall(c.Meta)
    return ok and type(m) == "table" and m or nil
end

-- fn(itemID, name, quality) over plain items and recipe items
function CX.EachItem(fn)
    local c = Codex()
    if not c then return end
    for _, kind in ipairs({ "item", "recipe" }) do
        pcall(c.Each, kind, function(id, name, quality)
            id = tonumber(id)
            if id then return fn(id, name, quality) end
        end)
    end
end

local function HasForeverProvenance(from)
    if type(from) ~= "table" then return false end
    for _, f in ipairs(from) do
        if f == "recordings" or f == "forever" then return true end
    end
    return false
end

-- Questie's lists alone, without a rate, put raid epics on boars: no evidence
local function OnlyQuestie(from)
    return type(from) == "table" and #from == 1 and from[1] == "questie"
end

-- fn(npcID, basisPoints, trust) for every NPC drop of the item
function CX.EachItemDrop(itemID, fn)
    local c = Codex()
    if not c then return end
    local ok, rec = pcall(c.Item, itemID)
    if not ok or type(rec) ~= "table" or type(rec.sources) ~= "table" then return end
    for _, src in ipairs(rec.sources) do
        if type(src) == "table" and src.type == "drop" and type(src.npc) == "number" then
            local pct = tonumber(src.chance)
            local bp = pct and pct > 0 and floor(pct * 100 + 0.5) or 0
            if bp > 10000 then bp = 10000 end
            local trust = bp == 0 and S.TRUST_UNKNOWN or (HasForeverProvenance(src.from) and S.TRUST_FOREVER or S.TRUST_ESTIMATE)
            if bp > 0 or not OnlyQuestie(src.from) then fn(src.npc, bp, trust) end
        end
    end
end

-- -> { name, minLv, maxLv, rank, instanceKey, maps = { uiMap = true } } | nil
function CX.Npc(id)
    local c = Codex()
    if not (c and c.Npc) then return nil end
    local ok, rec = pcall(c.Npc, id)
    if not ok or type(rec) ~= "table" or type(rec.name) ~= "string" then return nil end
    local flags = (rec.elite and S.ELITE or 0) + (rec.rare and S.RARE or 0) + (rec.boss and S.BOSS or 0)
    local maps
    local spots = 0
    if type(rec.spawns) == "table" then
        for _, sp in ipairs(rec.spawns) do
            if type(sp) == "table" and type(sp.map) == "number" then
                spots = spots + 1
                maps = maps or {}
                maps[sp.map] = true
            end
        end
    end
    return {
        name = rec.name, minLv = tonumber(rec.level), maxLv = tonumber(rec.levelMax) or tonumber(rec.level),
        rank = flags, instance = type(rec.instance) == "string" and rec.instance or nil, maps = maps, spots = spots,
    }
end

-- -> { [instance key] = instance map id (GetInstanceInfo's 8th return) }, { [map id] = name }
function CX.InstanceMaps()
    local c = Codex()
    local out, names = {}, {}
    if not (c and c.Instance) then return out, names end
    pcall(c.Each, "instance", function(key)
        local ok, inst = pcall(c.Instance, key)
        if ok and type(inst) == "table" and type(inst.map) == "number" then
            out[key] = inst.map
            if type(inst.name) == "string" and inst.name ~= "" then names[inst.map] = names[inst.map] or inst.name end
        end
    end)
    return out, names
end

-------------------------------------------------------------------------------
--  Status
-------------------------------------------------------------------------------
function S.Status()
    return {
        fdb = { installed = FDB.Installed(), disabled = FDB.Disabled(), version = AddonVersion("ForeverDB"), loaded = FDBGlobal() ~= nil },
        codex = { installed = CX.Installed(), disabled = CX.Disabled(), version = CX.VersionKey(), loaded = (Codex() and Codex().IsLoaded and Codex().IsLoaded()) or false },
    }
end
