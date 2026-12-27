-------------------------------------------------------------------------------
--  Dropsy / Data/Index.lua
--  The drop index: every mob that can drop something worth money, looked up
--  by NAME (all NPC ids sharing a name are its variants), by zone (uiMap) and
--  by instance map.
--
--  Built once per data version in a coroutine (a few ms per frame) from
--  ForeverDB and Polestar Codex, merged per (mob, item), then kept in
--  DropsyDB.cache. The cache key is the data addons' Version metadata, which
--  is readable without loading them: an unchanged install loads the cache and
--  never touches the big data addons. A ForeverDB update (twice a day on
--  CurseForge) triggers a background rebuild on the next login.
--
--  Each drop is ONE number: itemID * 65536 + basisPoints * 4 + trust
--  (basis points = chance * 10000, 0 = unknown; trust 0..2, see Sources.lua),
--  which keeps ~190k drops at a few megabytes.
--
--  Small samples: ForeverDB turns "seen once on one corpse" into 100%. A
--  recording counts as Forever-confirmed only from 5 drops on 20 corpses. With
--  less, it only corrects an older estimate (the Codex rate for that mob, else
--  the item's median over its other mobs):
--      chance = (1 + drops) / (1 / estimate + corpses)
--  With no estimate the raw rate stands from 20 corpses, below that the drop is
--  listed with an unknown rate.
--
--  Impossible totals: when a mob's estimated gear chances add up to more than
--  MAX_GEAR pieces per kill, those rates are wrong and become unknown.
--
--  An old index stays in use while a new one is built. One that was built
--  without a source that should be there (its addon did not load) is saved as
--  incomplete, never replaces a complete one, and is built again at next login.
--
--  Common drops (grey and white items that are no material) are kept apart from
--  the valuable ones, with coin, skins and the number of spawn points. Only the
--  modes Sweat and Mixed see them: in Luxury a mob that has nothing else does
--  not exist, so switching the mode needs no new index.
--
--    I.Ready() -> there is an index to look things up in (maybe an old one)
--    I.State() -> "ready" | "building" | "waiting" | "nosource" | "error", progress, note
--    I.ByName(name) -> { npcID, ... } | nil     (plain names only)
--    I.Mob(npcID) -> { n, l1, l2, r, i, m, d, w, s, g, k } | nil
--        d = valuable drops, w = common drops, s = skins (all packed),
--        g = coin per kill, k = spawn points
--    I.EachDrop(mob, fn(packed))   d, and w in Sweat and Mixed
--    I.MapMobs(uiMap) / I.InstanceMobs(instanceMapID) -> { npcID, ... }
--    I.Item(itemID) -> { n, q, c, s } | nil
--    I.Unpack(v) -> itemID, chance (0..1, 0 = unknown), trust
--    I.ItemSources(itemID) -> { { npc, p, trust }, ... }   (looked up on first use)
--    I.BestSource(itemID) -> npcID, chance, how many mobs drop it | nil
--    I.Serial() -> changes with every change of what is in the index
--    I.InstanceName(instanceMapID) -> name | nil
--    I.EachMob(fn(npcID, mob)), I.EachItem(fn(itemID, item))
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local S = D.Sources

local I = {}
D.Index = I

local type, pairs, ipairs, next, pcall, tonumber, tostring = type, pairs, ipairs, next, pcall, tonumber, tostring
local floor, abs, wipe, tsort = math.floor, math.abs, wipe or function(t) for k in pairs(t) do t[k] = nil end return t end, table.sort

I.VERSION = 5            -- bump when the index layout or filter changes
local SURE_DROPS, SURE_CORPSES = 5, 20
local MAX_GEAR = 15      -- pieces per kill; Onyxia, the richest real one, adds up to 11
local BUDGET_MS = 4      -- per frame out of combat
local BUDGET_COMBAT_MS = 2

-- live tables (from the cache or a fresh build)
local mobs, items = nil, nil
local byName, byMap, byInst = {}, {}, {}
local testMobs, testItems = {}, {}
local itemSources = {}
local instNames = {}     -- [instance map id] = name
local state, progress, stateNote = "waiting", 0, nil

-------------------------------------------------------------------------------
--  Packing
-------------------------------------------------------------------------------
local function Pack(itemID, bp, trust)
    return itemID * 65536 + bp * 4 + trust
end
I.Pack = Pack

local function Unpack(v)
    local itemID = floor(v / 65536)
    local rem = v - itemID * 65536
    local bp = floor(rem / 4)
    return itemID, bp / 10000, rem - bp * 4
end
I.Unpack = Unpack

-------------------------------------------------------------------------------
--  Which items are worth indexing (the price filter runs later, in Score):
--  recipes (class 9), trade goods (class 7) and reagents (class 5) of any
--  quality but poor, everything uncommon and better, and items whose quality
--  no database knows (Value.lua asks the game later); never quest items (12).
-------------------------------------------------------------------------------
local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

local function ItemClass(itemID)
    if not GetInstant then return nil end
    local ok, id, _, _, _, _, classID, subID = pcall(GetInstant, itemID)
    if ok and id then return classID, subID end
    return nil
end
I.ItemClass = ItemClass

local function Indexable(quality, classID)
    if classID == 12 then return false end
    if quality == 0 then return false end
    if classID == 9 or classID == 7 or classID == 5 then return true end
    if quality == nil then return classID ~= nil end
    return type(quality) == "number" and quality >= 2
end
I.Indexable = Indexable

-- A common drop: grey or white and nothing of the above. Quest items too, the
-- few that a vendor buys are ordinary loot (Evil Bat Eye).
local LOW_BP = 100       -- under 1% it is no steady income
local function Common(quality, classID)
    return (quality == 0 or quality == 1) and not Indexable(quality, classID)
end

-- The game's own answer, nil when it does not know the item (yet)
local function GameQuality(itemID)
    if not (C_Item and C_Item.GetItemQualityByID) then return nil end
    local ok, q = pcall(C_Item.GetItemQualityByID, itemID)
    return ok and type(q) == "number" and q or nil
end
I.GameQuality = GameQuality

-------------------------------------------------------------------------------
--  Derived lookups
-------------------------------------------------------------------------------
local function AddTo(map, key, npc)
    local l = map[key]
    if not l then l = {}; map[key] = l end
    l[#l + 1] = npc
end

local derivedFor             -- were the common drops visible?
local serial = 0
local bestNpc, bestP, bestN  -- [itemID] = its best mob, that chance, how many mobs; nil until known

-- For item tooltips: once through all drops, a few milliseconds per frame
local function FindBest()
    local npcOf, pOf, nOf = {}, {}, {}
    local all = D.Steady()
    local function look(npc, d)
        if type(d) ~= "table" then return end
        for i = 1, #d do
            local id, p = Unpack(d[i])
            local was = npcOf[id]
            nOf[id] = (nOf[id] or 0) + 1
            if not was or p > pOf[id] or p == pOf[id] and npc < was then npcOf[id], pOf[id] = npc, p end
        end
    end
    for _, set in ipairs({ testMobs, mobs or {} }) do
        for npc, m in pairs(set) do
            look(npc, m.d)
            if all then look(npc, m.w) end
            D.Step()
        end
    end
    return npcOf, pOf, nOf
end
local function Visible(m)
    return D.Steady() or not (m.w or m.s or m.g) or #m.d > 0
end

-- Kept, as every name is asked for again each time (the build does it in small steps)
local keys = {}
local function KeyOf(name)
    if name == nil then return nil end
    local k = keys[name]
    if k == nil then k = D.NameKey(name) or false; keys[name] = k end
    return k or nil
end

local function DeriveOne(npc, m)
    if not Visible(m) then return end
    local k = KeyOf(m.n)
    if k then AddTo(byName, k, npc) end
    if type(m.m) == "table" then
        for _, map in ipairs(m.m) do AddTo(byMap, map, npc) end
    end
    if m.i then AddTo(byInst, m.i, npc) end
end

local function Derive()
    derivedFor, serial = D.Steady(), serial + 1
    wipe(byName); wipe(byMap); wipe(byInst); wipe(itemSources)
    if mobs then for npc, m in pairs(mobs) do DeriveOne(npc, m) end end
    for npc, m in pairs(testMobs) do DeriveOne(npc, m) end
    bestNpc, bestP, bestN = nil, nil, nil
    D.Job("item sources", FindBest, function(npcs, chances, counts) bestNpc, bestP, bestN = npcs, chances, counts end)
end

-- The mode was switched: other mobs exist now
D.On("OPTIONS_CHANGED", function()
    if derivedFor ~= nil and derivedFor ~= D.Steady() then Derive() end
end)

-------------------------------------------------------------------------------
--  Queries
-------------------------------------------------------------------------------
function I.Ready() return mobs ~= nil or next(testMobs) ~= nil end
function I.Serial() return serial end
function I.State() return state, progress, stateNote end

function I.Mob(npc) return testMobs[npc] or (mobs and mobs[npc]) end
function I.Item(itemID)
    local it = testItems[itemID] or (items and items[itemID])
    if it and it.w and not D.Steady() then return nil end
    return it
end

function I.EachDrop(m, fn)
    if type(m.d) == "table" then for _, v in ipairs(m.d) do fn(v) end end
    if D.Steady() and type(m.w) == "table" then for _, v in ipairs(m.w) do fn(v) end end
end

function I.ByName(name)
    local k = D.NameKey(name)
    return k and byName[k] or nil
end

function I.MapMobs(map) return byMap[map] end
function I.InstanceMobs(id) return byInst[id] end
function I.InstanceName(id) return instNames[id] end
function I.IsTest(npc) return testMobs[npc] ~= nil end

function I.EachMob(fn)
    for npc, m in pairs(testMobs) do if fn(npc, m) == false then return end end
    if not mobs then return end
    for npc, m in pairs(mobs) do if Visible(m) and fn(npc, m) == false then return end end
end

function I.EachItem(fn)
    local all = D.Steady()
    for id, it in pairs(testItems) do if all or not it.w then fn(id, it) end end
    if items then for id, it in pairs(items) do if (all or not it.w) and not testItems[id] then fn(id, it) end end end
end

function I.Count()
    local n = 0
    if mobs then for _, m in pairs(mobs) do if Visible(m) then n = n + 1 end end end
    return n
end

-- One item at a time: a drop is a number that starts with its item, so this is
-- one comparison per drop, and no second copy of the index is kept.
function I.ItemSources(itemID)
    local list = itemSources[itemID]
    if list then return list end
    list = {}
    local from, to = itemID * 65536, (itemID + 1) * 65536
    local all = D.Steady()
    local function look(npc, d)
        if type(d) ~= "table" then return end
        for i = 1, #d do
            local v = d[i]
            if v >= from and v < to then
                local _, p, trust = Unpack(v)
                list[#list + 1] = { npc = npc, p = p, trust = trust }
                return                              -- an item is listed once per mob
            end
        end
    end
    local function walk(set)
        for npc, m in pairs(set) do
            look(npc, m.d)
            if all then look(npc, m.w) end
        end
    end
    walk(testMobs)
    if mobs then walk(mobs) end
    tsort(list, function(a, b)
        if a.p ~= b.p then return a.p > b.p end
        return a.npc < b.npc
    end)
    itemSources[itemID] = list
    return list
end

-- The most likely mob; of equals, or without any known rate, the lowest id
function I.BestSource(itemID)
    if bestNpc then return bestNpc[itemID], bestP[itemID], bestN[itemID] end
    local s = I.ItemSources(itemID)
    if s[1] then return s[1].npc, s[1].p, #s end
end

-------------------------------------------------------------------------------
--  Mobs no database has a name for (new Forever bosses): they are indexed under
--  a stand-in name, and the game is asked for the real one.
-------------------------------------------------------------------------------
local function GameName(npc)
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, "unit:Creature-0-0-0-0-" .. npc .. "-0000000000")
    local line = ok and type(data) == "table" and type(data.lines) == "table" and data.lines[1]
    local name = type(line) == "table" and D.PlainString(line.leftText) or nil
    if name and (name == RETRIEVING_DATA or name == RETRIEVING_ITEM_INFO or name == UNKNOWN or name == UNKNOWNOBJECT) then return nil end
    return name
end

local function Rename(npc, name)
    local m = mobs and mobs[npc]
    if not (m and m.u) or m.n == name then return false end
    local old = m.n
    m.n, m.u = name, nil
    if D.Follow and D.Follow.Renamed then D.Follow.Renamed(old, name) end
    return true
end

-- A mob seen with its name and its id
function I.Learn(npc, name)
    if Rename(npc, name) then
        Derive()
        D.Fire("INDEX_READY")
    end
end

local nameSerial = 0
local function AskNames()
    nameSerial = nameSerial + 1
    local serial = nameSerial
    local function ask()
        local names = {}
        for npc, m in pairs(mobs) do
            if m.u then names[npc] = GameName(npc); D.Step() end
        end
        return names
    end
    local function learn(names)
        local found = false
        for npc, name in pairs(names) do if Rename(npc, name) then found = true end end
        if not found then return end
        Derive()
        D.Fire("INDEX_READY")
    end
    local function try()
        if serial == nameSerial and mobs then D.Job("mob names", ask, learn) end
    end
    -- the first question makes the client fetch the name, a later one gets it
    for _, s in ipairs({ 1, 5, 20 }) do C_Timer.After(s, try) end
end

-- Test mode: mobs/items that live only in memory (never written to the cache)
function I.SetTest(mobsT, itemsT)
    testMobs = mobsT or {}
    testItems = itemsT or {}
    Derive()
    D.Fire("INDEX_READY")
end

-------------------------------------------------------------------------------
--  Build
-------------------------------------------------------------------------------
local function CacheKey()
    local P = D.P.sources
    local parts = { "v" .. I.VERSION }
    if P.foreverdb and S.FDB.Installed() then parts[#parts + 1] = "fdb:" .. tostring(S.FDB.VersionKey() or "?") end
    if P.codex and S.Codex.Installed() then parts[#parts + 1] = "cx:" .. tostring(S.Codex.VersionKey() or "?") end
    if #parts == 1 then return nil end
    return table.concat(parts, "|")
end
I.CacheKey = CacheKey

-- The same sources, whatever their version ("fdb+full,cx")
local function SourceSet(key)
    return (key:gsub("^v%d+|", ""):gsub("fdb:[^|]*%+full[^|]*", "fdb+full"):gsub("fdb:[^|]*", "fdb"):gsub("cx:[^|]*", "cx"))
end

local driver = CreateFrame("Frame")
driver:Hide()
local co, frameStart
local job                  -- what the running build was started with: { key, fdb, codex, full }

local function Clock() return debugprofilestop and debugprofilestop() or (GetTime() * 1000) end

local function Step()
    local budget = InCombatLockdown() and BUDGET_COMBAT_MS or BUDGET_MS
    if Clock() - frameStart > budget then coroutine.yield() end
end

local function Rank(e)
    -- e is packed; preference: Forever-confirmed > known rate > unknown
    local _, p, trust = Unpack(e)
    if trust == 2 then return 3 end
    if p > 0 then return 2 end
    return 1
end

local function PairKey(npc, itemID) return npc * 10000000 + itemID end

-- Rates in basis points. prior nil = no older estimate for this drop.
local function WeakRate(drops, corpses, raw, prior)
    if prior and prior > 0 then
        local bp = floor((1 + drops) / (10000 / prior + corpses) * 10000 + 0.5)
        return bp < 1 and 1 or (bp > 10000 and 10000 or bp), S.TRUST_ESTIMATE
    end
    if corpses >= SURE_CORPSES then return raw, S.TRUST_ESTIMATE end
    return 0, S.TRUST_UNKNOWN
end
I.WeakRate = WeakRate

local function Median(l)
    if not l or #l == 0 then return nil end
    tsort(l)
    return l[floor((#l + 1) / 2)]
end

local function NewJob()
    local P = D.P.sources
    local fdb = P.foreverdb and S.FDB.Installed() or false
    return {
        key = CacheKey(), fdb = fdb, codex = P.codex and S.Codex.Installed() or false,
        full = fdb and P.full and S.FDB.FullInstalled() or false, missing = {},
    }
end

-- Data addons can't be loaded in combat: wait for its end
local function LoadSource(label, load)
    while co and InCombatLockdown() do coroutine.yield() end
    stateNote = label
    local ok, reason = load()
    if not ok then
        job.missing[#job.missing + 1] = label
        D.Error(label, "it did not load, " .. tostring(reason))
    end
    if co then coroutine.yield() end        -- a big addon was just read: let a frame pass
    return ok
end

local function Build()
    local useFDB = job.fdb and LoadSource("ForeverDB", S.FDB.Load)
    local useFull = useFDB and job.full and LoadSource("ForeverDB_Full", S.FDB.LoadFull)
    local useCX = job.codex and LoadSource("Polestar Codex", S.Codex.Load)
    if not (useFDB or useCX) then error(table.concat(job.missing, " and ") .. " could not be loaded", 0) end
    local tmp = {}           -- tmp[npc][itemID] = packed
    local meta = {}          -- meta[itemID] = { n, q, c, s }
    local nPairs = 0
    local weak = {}          -- weak[PairKey] = { npc, item, drops, corpses, raw, prior }
    local rates = {}         -- rates[itemID] = { bp, ... } older estimates, for the median

    local function Put(npc, itemID, bp, trust)
        local row = tmp[npc]
        if not row then row = {}; tmp[npc] = row end
        local v = Pack(itemID, bp, trust)
        local e = row[itemID]
        if not e then
            row[itemID] = v
            nPairs = nPairs + 1
        elseif Rank(v) > Rank(e) then
            row[itemID] = v
        end
    end

    -- Item facts, asked once. Quality: the game's, else ForeverDB's, else the
    -- Codex's (the databases disagree on a few items).
    local function Meta(itemID, name, quality)
        local m = meta[itemID]
        if not m then
            m = {}
            if useFDB then m.n, m.q, m.c, m.s = S.FDB.Item(itemID) end
            if not m.c then m.c, m.s = ItemClass(itemID) end
            m.q = GameQuality(itemID) or m.q
            meta[itemID] = m
        end
        m.n = m.n or name
        m.q = m.q or quality
        return m
    end

    -- 1) ForeverDB: per-item flat rows { npc, chance/10000, ... }
    if useFDB then
        stateNote = "ForeverDB"
        local function AddRow(itemID, row, known)
            for k = 1, #row - 1, 2 do
                local npc, ch = tonumber(row[k]), tonumber(row[k + 1]) or 0
                -- the full lists add mobs, but not the many without any rate
                if npc and npc > 0 and not (known and (known[npc] or ch <= 0)) then
                    if ch > 10000 then ch = 10000 elseif ch < 0 then ch = 0 end
                    ch = floor(ch)
                    local drops, corpses = S.FDB.Sample(npc, itemID)
                    local seen = drops and drops / corpses * 10000
                    if ch == 0 then
                        Put(npc, itemID, 0, S.TRUST_UNKNOWN)
                    elseif drops and drops >= SURE_DROPS and corpses >= SURE_CORPSES then
                        Put(npc, itemID, ch, S.TRUST_FOREVER)
                    elseif drops and (corpses >= SURE_CORPSES or abs(ch - seen) <= 0.15 * seen) then
                        weak[PairKey(npc, itemID)] = { npc, itemID, drops, corpses, ch }
                    else
                        Put(npc, itemID, ch, S.TRUST_ESTIMATE)
                        local r = rates[itemID]
                        if not r then r = {}; rates[itemID] = r end
                        r[#r + 1] = ch
                    end
                end
            end
        end
        local function AddAll(full, from, share)
            local rows = {}
            S.FDB.EachDropRow(function(itemID) rows[#rows + 1] = itemID end, full)
            local base = S.FDB.Drops()
            for i, itemID in ipairs(rows) do
                local m = Meta(itemID)
                if Indexable(m.q, m.c) or Common(m.q, m.c) then
                    local known
                    if full then
                        known = {}
                        local b = base[itemID]
                        if type(b) == "table" then for k = 1, #b - 1, 2 do known[b[k]] = true end end
                    end
                    AddRow(itemID, S.FDB.Drops(full)[itemID], known)
                end
                if i % 10 == 0 then progress = from + share * i / #rows; Step() end
            end
        end
        AddAll(false, 0, useFull and 0.2 or 0.4)
        if useFull then AddAll(true, 0.2, 0.2) end
    end

    -- 2) Polestar Codex: extra drops, and a second opinion on small recordings.
    --    Its "recorded on Forever" tag comes without the number of corpses, so
    --    it only counts as confirmed when ForeverDB knows a big enough sample.
    if useCX then
        stateNote = "Polestar Codex"
        local ids = {}
        S.Codex.EachItem(function(itemID, name, quality)
            ids[#ids + 1] = { itemID, name, quality }
        end)
        for i, it in ipairs(ids) do
            local itemID = it[1]
            local m = Meta(itemID, it[2], it[3])
            if Indexable(m.q, m.c) or Common(m.q, m.c) then
                S.Codex.EachItemDrop(itemID, function(npc, bp, trust)
                    local w = weak[PairKey(npc, itemID)]
                    if w then
                        -- its own recordings are the same few corpses: only an older rate helps
                        if trust == S.TRUST_ESTIMATE then w[6] = bp end
                        return
                    end
                    if trust == S.TRUST_FOREVER then
                        local drops, corpses
                        if useFDB then drops, corpses = S.FDB.Sample(npc, itemID) end
                        if not drops or drops < SURE_DROPS or corpses < SURE_CORPSES then trust = S.TRUST_ESTIMATE end
                    end
                    Put(npc, itemID, bp, trust)
                end)
            end
            if i % 10 == 0 then progress = 0.4 + 0.4 * i / #ids; Step() end
        end
    end

    -- 3) Small recordings, now that the older estimates are known
    local median, nWeak = {}, 0
    for _, w in pairs(weak) do
        local itemID = w[2]
        local prior = w[6]
        if not prior then
            if median[itemID] == nil then median[itemID] = Median(rates[itemID]) or false end
            prior = median[itemID] or nil
        end
        Put(w[1], itemID, WeakRate(w[3], w[4], w[5], prior))
        nWeak = nWeak + 1
        if nWeak % 200 == 0 then Step() end
    end

    -- 4) Dungeons and raids. The Codex lacks the newest ones, ForeverDB lists
    --    them with their bosses, the bosses' loot and the rares.
    stateNote = "mobs"
    local instMaps, names = {}, {}
    if useCX then instMaps, names = S.Codex.InstanceMaps() end
    local instOf, bossOf = {}, {}
    if useFDB then
        S.FDB.EachInstance(function(id, name, bosses, rares)
            names[id] = names[id] or name
            for b, boss in ipairs(bosses) do
                for _, npc in ipairs(type(boss) == "table" and type(boss.n) == "table" and boss.n or {}) do
                    instOf[npc] = instOf[npc] or id
                    bossOf[npc] = b
                    for _, itemID in ipairs(type(boss.i) == "table" and boss.i or {}) do
                        local m = Meta(itemID)
                        if Indexable(m.q, m.c) then Put(npc, itemID, 0, S.TRUST_UNKNOWN) end
                    end
                end
            end
            for _, npc in ipairs(rares) do instOf[npc] = instOf[npc] or id end
            Step()
        end)
    end

    -- Skins and coin; a mob can have nothing but these
    local skins, coin = {}, {}
    if useFDB then
        local n = 0
        S.FDB.EachSkin(function(itemID, npc, bp)
            n = n + 1
            if n % 200 == 0 then Step() end
            if bp < LOW_BP then return end
            local m = Meta(itemID)
            if m.q == 0 or m.c == 12 then return end
            local l = skins[npc]
            if not l then l = {}; skins[npc] = l end
            l[#l + 1] = Pack(itemID, bp, S.TRUST_ESTIMATE)
            tmp[npc] = tmp[npc] or {}
        end)
        S.FDB.EachCoin(function(npc, copper)
            n = n + 1
            if n % 200 == 0 then Step() end
            coin[npc] = copper
            tmp[npc] = tmp[npc] or {}
        end)
    end

    -- 5) Mob facts: name and levels (ForeverDB, else Codex), rank and zones
    --    (what either knows), instance (Codex, else ForeverDB); then the records
    local outMobs, outItems = {}, {}
    local total, done, unnamed = 0, 0, 0
    for _ in pairs(tmp) do total = total + 1 end
    Step()
    for npc, row in pairs(tmp) do
        done = done + 1
        local name, l1, l2, rank = nil, nil, nil, 0
        if useFDB then name, l1, l2, rank = S.FDB.Npc(npc) end
        local cx = useCX and S.Codex.Npc(npc) or nil
        if cx then
            name = name or cx.name
            l1, l2 = l1 or cx.minLv, l2 or cx.maxLv
            rank = S.MergeRank(rank, cx.rank)
        end
        -- ForeverDB also lists a boss's helpers: the Codex goes first when it knows the mob
        if bossOf[npc] and not cx then rank = S.MergeRank(rank, S.BOSS) end
        local inst = cx and cx.instance and instMaps[cx.instance] or instOf[npc]
        local maps, onMap = {}, {}
        local function AddMap(map)
            if map and not onMap[map] then onMap[map] = true; maps[#maps + 1] = map end
        end
        if cx and cx.maps then for map in pairs(cx.maps) do AddMap(map) end end
        if useFDB and not inst then
            S.FDB.EachPlace(npc, function(map, mapID)
                if map then AddMap(map) elseif #maps == 0 then inst = inst or mapID end
            end)
        end

        -- gear chances that can't be true together
        local gear = 0
        local function Gear(itemID, p, trust)
            local m = meta[itemID]
            return trust < S.TRUST_FOREVER and p > 0 and m and (m.q or 0) >= 2 and m.c ~= 9 and m.c ~= 7
        end
        for itemID, v in pairs(row) do
            local _, p, trust = Unpack(v)
            if Gear(itemID, p, trust) then gear = gear + p end
        end
        local d, w = {}, {}
        for itemID, v in pairs(row) do
            local m = meta[itemID]
            local low = m and Common(m.q, m.c)
            if gear > MAX_GEAR then
                local _, p, trust = Unpack(v)
                if Gear(itemID, p, trust) then v = Pack(itemID, 0, S.TRUST_UNKNOWN) end
            end
            local _, p = Unpack(v)
            if not low then d[#d + 1] = v elseif p * 10000 >= LOW_BP then w[#w + 1] = v end
            if m and not outItems[itemID] and (not low or p * 10000 >= LOW_BP) then
                outItems[itemID] = { n = m.n, q = m.q, c = m.c, s = m.s, w = low or nil }
            end
        end
        local spots = useFDB and S.FDB.Spots(npc) or 0
        if spots == 0 and cx then spots = cx.spots or 0 end
        local mob = {
            n = name, l1 = l1, l2 = l2 ~= l1 and l2 or nil, r = (rank and rank > 0) and rank or nil,
            i = inst, m = #maps > 0 and maps or nil, d = d,
            w = #w > 0 and w or nil, s = skins[npc], g = coin[npc], k = spots > 0 and spots or nil,
        }
        if not name then                     -- I.Learn and AskNames find the real one
            unnamed = unnamed + 1
            mob.u = true
            mob.n = inst and bossOf[npc] and ("Boss " .. bossOf[npc] .. ", " .. (names[inst] or "raid")) or ("Mob " .. npc)
        end
        KeyOf(mob.n)
        -- neither valuable nor steady, or only coin on a mob nobody can name or place
        if #d > 0 or w[1] or name and (skins[npc] or coin[npc]) then outMobs[npc] = mob end
        if done % 10 == 0 then progress = 0.8 + 0.2 * done / total; Step() end
    end
    D.Debug("%d mobs without a name", unnamed)
    return outMobs, outItems, nPairs, names
end

local function Start()
    job = NewJob()
    state, progress, stateNote = "building", 0, nil
    co = coroutine.create(Build)
    driver:Show()
    D.Fire("INDEX_BUILDING")
end

local function NoSource()
    driver:Hide()
    co = nil
    mobs, items = nil, nil
    Derive()
    state, progress, stateNote = "nosource", 0, nil
    D.Fire("INDEX_READY")
end

local function Finish(ok, outMobs, outItems, nPairs, names)
    driver:Hide()
    co = nil
    if not ok then
        state, stateNote = "error", tostring(outMobs)
        D.Print("|cffff8052the drop index could not be built:|r %s", tostring(outMobs))
        D.Fire("INDEX_READY")
        return
    end
    local missing = #job.missing > 0 and table.concat(job.missing, " and ") or nil
    local set = SourceSet(job.key)
    local old = D.db.cache
    if missing and type(old) == "table" and type(old.mobs) == "table" and old.v == I.VERSION and old.set == set and not old.missing then
        mobs, items, instNames = old.mobs, old.items or {}, old.inst or {}
        D.Debug("kept the older complete index")
    else
        mobs, items, instNames = outMobs, outItems, names or {}
        D.db.cache = {
            key = missing and job.key .. "|incomplete" or job.key, set = set, missing = missing, v = I.VERSION, built = time(),
            mobs = mobs, items = items, inst = instNames, pairs = nPairs,
        }
    end
    Derive()
    state, progress, stateNote = "ready", 1, missing and (missing .. " did not load") or nil
    D.Debug("index built: %d mobs, %d drops", I.Count(), nPairs or 0)
    D.Fire("INDEX_READY")
    AskNames()
end

driver:SetScript("OnUpdate", function()
    if not co then driver:Hide(); return end
    -- a source was switched meanwhile: this result would be the wrong one
    if CacheKey() ~= job.key then I.Rebuild() return end
    frameStart = Clock()
    local ok, a, b, c, d = coroutine.resume(co)
    if not ok then Finish(false, a) return end
    if coroutine.status(co) == "dead" then Finish(true, a, b, c, d) end
end)

function I.Rebuild()
    local key = CacheKey()
    if not key then NoSource() return end
    if co and job.key == key then return end
    -- Loading the data addons is not allowed in combat: start after it.
    D.RunOutOfCombat(function()
        if CacheKey() then Start() else NoSource() end
    end, "index")
end

-- Synchronous build for tests (no frames involved)
function I.BuildNow()
    co, job, frameStart = nil, NewJob(), math.huge
    Finish(pcall(Build))
end

local hinted = false
local function SourceHint()
    if hinted then return end
    hinted = true
    if not S.FDB.Installed() then
        if S.Codex.Installed() then
            D.Print("ForeverDB is not installed: using Polestar's Codex only. Install %s from CurseForge for the freshest Forever drop rates.", D.Theme.Color("accent", "forever-db"))
        else
            D.Print("|cffff8052no drop database found.|r Install %s from CurseForge, then /reload.", D.Theme.Color("accent", "forever-db"))
        end
    end
end

function I.Load()
    SourceHint()
    local key = CacheKey()
    if not key then NoSource() return end
    local c = D.db.cache
    if type(c) == "table" and c.v == I.VERSION and type(c.mobs) == "table" then
        mobs, items, instNames = c.mobs, c.items or {}, c.inst or {}
        Derive()
        if c.key == key then
            state, progress = "ready", 1
            D.Fire("INDEX_READY")
            AskNames()
            return
        end
        -- Another version: keep using the old index while the new one builds.
        state = "waiting"
        D.Fire("INDEX_READY")
    end
    -- Reading ForeverDB takes half a second in one go. The loading screen still
    -- covers that now, a moment later it would stop the game. In combat the
    -- game loads no addons, then the build does it afterwards.
    if not InCombatLockdown() then
        local want = NewJob()
        if want.fdb then S.FDB.Load() end
        if want.full then S.FDB.LoadFull() end
    end
    C_Timer.After(4, I.Rebuild)
end

D.On("LOGIN", function() I.Load() end)
D.On("REBUILD_INDEX", function()
    -- the old index stays in use; without its key it is built again next time,
    -- should this build not finish
    if type(D.db.cache) == "table" then D.db.cache.key = nil end
    if CacheKey() then D.Print("rebuilding the drop index in the background...") end
    I.Rebuild()
end)
