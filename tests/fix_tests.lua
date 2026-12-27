-- Tests for the findings of the 0.6.0 code scan (fixed in 0.6.1), by their ID.
-- Runs at the end of run_tests.lua, in the same session.
return function(ok, near, W, PS, TSMV)
    local D = Dropsy
    local I, Dt, Fo, Pr, Sc, F, S, Tk = D.Index, D.Detector, D.Follow, D.Prices, D.Score, D.Fmt, D.Sources, D.Tracker
    local driver
    for _, f in ipairs(W.frames) do
        local s = rawget(f, "_scripts").OnUpdate
        if s and debug.getinfo(s, "S").source:find("Index.lua", 1, true) then driver = s end
    end
    local function build(max)
        for i = 1, max or 5000 do
            if I.State() ~= "building" then return i end
            driver()
        end
    end
    local function drop(npc, id)
        for _, v in ipairs((I.Mob(npc) or { d = {} }).d) do
            local i, p, t = I.Unpack(v)
            if i == id then return p, t end
        end
    end
    local function chat(text)
        for _, l in ipairs(W.chat) do if l:find(text, 1, true) then return true end end
        return false
    end
    local function plates(t)
        for i = 1, 40 do W.units["nameplate" .. i] = nil end
        for i, u in ipairs(t) do W.units["nameplate" .. i] = u end
    end
    W.flush()
    for _, e in ipairs(Fo.List()) do Fo.Set(e.name, false) end
    plates({})
    if not ForeverDB then W.addons.ForeverDB.onLoad() end
    W.addons.ForeverDB.loaded = true
    local FDB = ForeverDB
    I.BuildNow(); W.flush()
    local base = D.db.cache

    -- B1 -------------------------------------------------------------------
    W.addons.ForeverDB.Version = "v9"
    I.Load()
    ok("B1: an old index is in use before the rebuild", I.Ready() and I.State() == "waiting" and Sc.Mob(1001) ~= nil)
    I.Rebuild()
    ok("B1: and during it", I.State() == "building" and I.Ready() and I.Mob(1001) ~= nil)
    build()
    ok("B1: then the new one", I.State() == "ready" and D.db.cache ~= base and D.db.cache.key:find("v9", 1, true))
    D.Fire("REBUILD_INDEX")
    ok("B1: Read again keeps the old index too", I.State() == "building" and I.Ready())
    build(); W.flush()

    -- B2, B6 ---------------------------------------------------------------
    D.db.alerted = {}
    W.chat = {}
    plates({ { name = "Scarlet Sorcerer", guid = "Creature-0-1-2-3-1001-0000", level = 34 },
        { name = "Scarlet Sorcerer", guid = "Creature-0-1-2-3-1001-0001", level = 34 } })
    D.Fire("INDEX_READY"); W.flush()
    ok("B2: plates that were already up reach Nearby and alert", #Dt.Nearby() == 1 and chat("Scarlet Sorcerer"), #Dt.Nearby())
    W.chat = {}
    D.db.alerted = {}
    D.Fire("INDEX_READY"); W.flush()
    ok("B2: a mob already known does not alert again", not chat("nearby"))
    W.fire("NAME_PLATE_UNIT_ADDED", "nameplate1"); W.flush()
    local before = Dt.Nearby()[1].value
    TSMV[4338].DBMarket = 7000; TSMV[4338].DBRegionSaleAvg = 7000
    Pr.Invalidate()
    W.fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
    ok("B6: one row per mob, with the present prices", #Dt.Nearby() == 1 and Dt.Nearby()[1].value > before)
    TSMV[4338].DBMarket = 3500; TSMV[4338].DBRegionSaleAvg = 4000
    Pr.Invalidate()
    W.units.nameplate1.name, W.units.nameplate1.guid = W.secret("x"), W.secret("y")
    W.units.nameplate2 = nil
    Dt.Rescan()
    ok("B2: a name that got hidden stays in Nearby", #Dt.Nearby() == 1)

    -- B3 -------------------------------------------------------------------
    W.units.x = { name = "Scarlet Sorcerer", guid = "Creature-0-1-2-3-7777-0000", level = 34 }
    ok("B3: an unknown id does not borrow a namesake's drops", F.ScoreUnit("x") == nil)
    W.units.x.guid = "Creature-0-1-2-3-1002-0000"
    D.P.value.showUnknown = false; D.Fire("OPTIONS_CHANGED")
    ok("B3: neither does a known one without valuable drops", F.ScoreUnit("x") == nil and select(3, F.ScoreUnit("x")) == true)
    D.P.value.showUnknown = true; D.Fire("OPTIONS_CHANGED")
    W.units.x.guid = nil
    ok("B3: without an id the name still works", F.ScoreUnit("x") ~= nil)
    plates({ { name = "Some Boar", guid = "Creature-0-1-2-3-4242-0000" } })
    D.Fire("TEST", "plates")
    ok("B3: test mode still gives fake drops to real mobs", F.ScoreUnit("nameplate1") ~= nil)
    W.chat = {}
    D.Fire("INDEX_READY"); W.flush()
    ok("B2: test drops set off no alerts", not chat("Some Boar"))
    D.Fire("TEST", "clear")
    plates({}); W.flush()

    -- B4 -------------------------------------------------------------------
    W.map = 1420
    Fo.Toggle("scarlet sorcerer")
    ok("B4: stored the way the game spells it", Fo.List()[1].name == "Scarlet Sorcerer")
    D.db.follow["scarlet sorcerer"].name = "SCARLET sorcerer"
    D.Fire("INDEX_READY"); W.flush()
    ok("B4: names typed before are corrected", Fo.List()[1].name == "Scarlet Sorcerer")
    Dt.RebuildCandidates()
    local n = 0
    for _, c in ipairs(Dt.PlateCandidates()) do if D.NameKey(c.name) == "scarlet sorcerer" then n = n + 1 end end
    ok("B4: one candidate, not two", n == 1, n)
    D.db.alerted = { ["scarlet sorcerer"] = time() }
    Fo.Toggle("SCARLET SORCERER")
    ok("B4: unfollowing clears the alert time", next(D.db.alerted) == nil and Fo.Count() == 0)
    Fo.Set("unknown thing", true)
    plates({ { name = "Unknown Thing", guid = "Creature-0-1-2-3-4243-0000" } })
    Dt.Rescan()
    ok("B4: a mob no database knows is learned when seen", Fo.List()[1].name == "Unknown Thing")
    Fo.Set("Unknown Thing", false)
    plates({}); W.flush()

    -- B5 -------------------------------------------------------------------
    W.items[6001] = { name = "Slow Axe", q = 2, c = 2, sell = 9000 }
    TSMV[6001] = { DBMarket = 10000, ["DBRegionSaleRate * 1000"] = 100, ["DBRegionSoldPerDay * 1000"] = 100 }
    ok("B5: the discount stops at the vendor price", Pr.Get(6001).value == 9000 and Pr.Get(6001).price == 10000, Pr.Get(6001).value)

    -- B7, S7 ---------------------------------------------------------------
    W.addons.ForeverDB_Full = { Version = "f1", onLoad = function()
        rawset(_G, "ForeverDBFull", { drop = { [10300] = { 1001, 83, 1002, 0, 1003, 0, 3001, 40, 3002, 0 } } })
    end }
    FDB.npc[3001] = { "Full Only Ogre", "", 40, 41, 0 }
    FDB.npc[3002] = { "Full Unknown Ogre", "", 40, 41, 0 }
    D.P.sources.full = true
    D.Fire("REBUILD_INDEX"); build()
    ok("B7: the full lists load although ForeverDB was loaded", near(drop(3001, 10300) or 0, 0.004) and D.db.cache.key:find("+full", 1, true))
    ok("S7: they add no mobs without a known chance", I.Mob(3002) == nil and drop(1002, 10300) == 0)
    rawset(_G, "ForeverDBFull", nil)
    W.addons.ForeverDB_Full = { Version = "f2" }
    D.Fire("REBUILD_INDEX"); build()
    ok("B7: full lists that did not load are not saved as if they had", I.Mob(3001) ~= nil and D.db.cache.key == nil)
    W.addons.ForeverDB_Full = nil
    D.P.sources.full = false
    D.Fire("REBUILD_INDEX"); build()

    -- B8, B9, A3 -----------------------------------------------------------
    local pins, tracked = {}, 0
    rawset(_G, "CreateVector2D", function(x, y) return { GetXY = function() return x, y end } end)
    C_Map.GetPlayerMapPosition = function() return CreateVector2D(0.5, 0.5) end
    -- map 1 is the player's; 2 touches it; 3 is far away; 9 is another continent
    C_Map.GetWorldPosFromMapPos = function(map, v)
        local x, y = v:GetXY()
        return map == 9 and 1 or 0, CreateVector2D(({ 0, 1000, 9000, [9] = 0 })[map] + x * 1000, y * 1000)
    end
    rawset(_G, "UiMapPoint", { CreateFromCoordinates = function(m, x, y) return { m, x, y } end })
    C_Map.SetUserWaypoint = function(p) pins[#pins + 1] = p end
    C_Map.HasUserWaypoint = function() return #pins > 0 end
    C_Map.CanSetUserWaypointOnMap = function(m) return m ~= 3 end
    rawset(_G, "C_SuperTrack", { SetSuperTrackedUserWaypoint = function() tracked = tracked + 1; error("restricted") end })
    W.map = 1
    local npc = Polestar.Codex.Npc(1001)
    local keep = npc.spawns
    npc.spawns = { { map = 9, x = 50, y = 50 }, { map = 3, x = 1, y = 50 }, { map = 2, x = 10, y = 50 } }
    W.chat = {}
    D.Browser.Waypoint({ npc = 1001, name = "Scarlet Sorcerer" })
    ok("B9: the nearest spawn on another map, not the first listed", pins[1] and pins[1][1] == 2, pins[1] and pins[1][1])
    ok("A3: a refused tracking call raises nothing", tracked == 1 and chat("waypoint: "))
    npc.spawns = { { map = 3, x = 1, y = 50 } }
    pins, W.chat = {}, {}
    D.Browser.Waypoint({ npc = 1001, name = "Scarlet Sorcerer" })
    ok("B8: no success message on a map without pins", #pins == 0 and chat("no waypoint could be set") and not chat("waypoint: "))
    npc.spawns = { { map = 2, x = 10, y = 50 } }
    rawset(_G, "TomTom", { AddWaypoint = function() error("broken") end })
    pins, W.chat = {}, {}
    D.Browser.Waypoint({ npc = 1001, name = "Scarlet Sorcerer" })
    ok("B8: a failing TomTom falls back to the map's pin", #pins == 1)
    rawset(_G, "TomTom", { AddWaypoint = function() return { 1 } end })
    pins = {}
    D.Browser.Waypoint({ npc = 1001, name = "Scarlet Sorcerer" })
    ok("B8: a working TomTom is enough", #pins == 0)
    C_Map.GetPlayerMapPosition = function() return nil end
    npc.spawns = { { map = 2, x = 10, y = 50 }, { map = 1, x = 10, y = 50 } }
    rawset(_G, "TomTom", nil)
    W.chat = {}
    D.Browser.Waypoint({ npc = 1001, name = "Scarlet Sorcerer" })
    ok("B9: without a position this map goes before others, and it says so", pins[1] and pins[1][1] == 1 and chat("one of its places"))
    npc.spawns = keep
    W.map = 1420

    -- B10, P5 --------------------------------------------------------------
    for i = #PS.tabs, 1, -1 do PS.tabs[i] = nil end
    Fo.Set("Scarlet Sorcerer", true); W.flush()
    ok("B10: the tab opens", Tk.IsOpen())
    D.P.tracker.enabled = false; D.Fire("OPTIONS_CHANGED"); W.flush()
    ok("B10: switching the setting off closes it", not Tk.IsOpen())
    W.chat = {}
    D.Fire("TRACKER_OPEN")
    ok("B10: the button says why nothing opens", not Tk.IsOpen() and chat("switched off"))
    D.P.tracker.enabled = true; D.Fire("OPTIONS_CHANGED"); W.flush()
    ok("B10: switching it on brings it back", Tk.IsOpen())
    D.Fire("CANDIDATES_READY"); W.flush()
    local loads, load, loaded = 0, Polestar.Codex.Load, Polestar.Codex.IsLoaded
    Polestar.Codex.Load = function() loads = loads + 1; return true end
    Polestar.Codex.IsLoaded = function() return false end
    PolestarCharDB = { tabs = { Tk.GUIDE_ID } }
    PS.registered = {}
    D.Fire("DB_READY"); D.Fire("CANDIDATES_READY"); W.flush()
    local g = PS.registered[1] and PS.registered[1].steps[1].goals[1]
    ok("P5: a saved tab comes back with its place, without loading the Codex", loads == 0 and g and g.t == "goto" and g.x == 50, loads)
    Polestar.Codex.Load, Polestar.Codex.IsLoaded = load, loaded
    PolestarCharDB = nil
    Fo.Set("Scarlet Sorcerer", false); W.flush()

    -- D1, D4 to D8, A4 -----------------------------------------------------
    local kd, ks, ki = FDB.drop, FDB.seen, FDB.item
    FDB.drop, FDB.seen, FDB.item = {}, {}, setmetatable({}, { __index = ki })
    for i = 1, 20 do
        FDB.item[8000 + i] = { "Green " .. i, 2, 0, 0, 4, 1 }
        FDB.drop[8000 + i] = { 1003, 10000, 1001, i <= 5 and 10000 or 0 }
    end
    FDB.drop[4306] = { 1003, 2000 }
    FDB.item[8100] = { "New Forever Sword", nil, 0, 0, 2, 7 }
    FDB.item[8101] = { "Common Reagent", 1, 0, 0, 5, 0 }
    FDB.item[8102] = { "Disputed Ring", 1, 0, 0, 4, 0 }
    FDB.item[8103] = { "Boss Helm", 4, 0, 0, 4, 1 }
    W.items[8102] = { name = "Disputed Ring", q = 3, c = 4 }
    FDB.drop[8100], FDB.drop[8101], FDB.drop[8102] = { 1001, 100 }, { 1001, 200 }, { 1001, 300 }
    FDB.npc[4001] = { "Barrow Boss", "", 60, 60, 1 }
    FDB.npc[4004] = { "World Walker", "", 30, 30, 0 }
    FDB.drop[8103] = { 4003, 500, 4004, 500 }
    FDB.inst = { [3052] = { n = "The Barrow Deeps", b = { { n = { 4001 }, i = { 8103 } }, { n = { 4002 }, i = { 8103 } } } } }
    FDB.spm = { c1003 = { [1411] = { 500, 500 } }, c1001 = { [1420] = { 1, 1 }, [1421] = { 1, 1 } } }
    FDB.spw = { c4004 = { { 229, 10, 10 } } }
    I.BuildNow()
    ok("D1: twenty certain pieces per kill are no known rate", drop(1003, 8001) == 0 and near(drop(1003, 4306), 0.2))
    ok("D1: five are left alone", drop(1001, 8001) == 1)
    ok("D4: an item without a quality is indexed", drop(1001, 8100) ~= nil and D.Value.Category(8100) == nil)
    W.items[8100] = { name = "New Forever Sword", q = 4, c = 2 }
    ok("D4: and counts once the game knows it", D.Value.Category(8100) == "epic")
    ok("D7: common reagents are materials in both places", drop(1001, 8101) ~= nil and D.Value.Category(8101) == "mat")
    ok("D8: the game's quality goes first", I.Item(8102) and I.Item(8102).q == 3 and D.Value.Category(8102) == "rare")
    ok("D5: ForeverDB's place when the Codex has none", I.Mob(1003).m and I.Mob(1003).m[1] == 1411)
    ok("D5: and its extra maps", #I.Mob(1001).m == 2)
    ok("D5: a place inside a dungeon", I.Mob(4004).i == 229)
    ok("D6: a dungeon only ForeverDB has, with its boss and loot", I.Mob(4001).i == 3052 and I.Mob(4001).r == S.ELITE + S.BOSS and drop(4001, 8103) == 0)
    ok("D6: a boss without a name gets a stand-in", I.Mob(4002).n == "Boss 2, The Barrow Deeps")
    ok("A4: the dungeon's name comes from the data", I.InstanceName(3052) == "The Barrow Deeps" and I.InstanceName(189) == "Scarlet Monastery")
    rawset(_G, "C_TooltipInfo", { GetHyperlink = function(l) if l:find("-4002-", 1, true) then return { lines = { { leftText = "Real Boss" } } } end end })
    Fo.Set("Boss 2, The Barrow Deeps", true)
    I.Load(); W.flush()
    ok("D6: until the game says its real one", I.Mob(4002).n == "Real Boss" and I.ByName("real boss")[1] == 4002 and Fo.Is("Real Boss"))
    Fo.Set("Real Boss", false)
    rawset(_G, "C_TooltipInfo", nil)
    FDB.drop, FDB.seen, FDB.item, FDB.inst, FDB.spm, FDB.spw = kd, ks, ki, nil, nil, nil
    -- D2
    ok("D2: ranks are merged", S.MergeRank(1, 5) == 5 and S.MergeRank(1, 2) == 3 and S.MergeRank(nil, 4) == 4 and S.MergeRank(3, 3) == 3)
    local cx = Polestar.Codex.Npc(1001)
    cx.boss = true
    I.BuildNow()
    ok("D2: elite in one database, boss in the other", I.Mob(1001).r == S.ELITE + S.BOSS)
    cx.boss = nil
    I.BuildNow(); W.flush()

    -- S1, S2 ---------------------------------------------------------------
    local keepLoad, complete = W.addons.ForeverDB.onLoad, D.db.cache
    ForeverDB = nil
    W.addons.ForeverDB = { Version = "v10" }                -- there, but it brings no data
    I.Load(); I.Rebuild(); build()
    ok("S1: a failed load keeps the complete index", D.db.cache == complete and I.Mob(1003) ~= nil and select(3, I.State()) == "ForeverDB did not load")
    D.db.cache = nil
    I.Rebuild(); build()
    ok("S1: without one, the partial index is marked", D.db.cache.key:find("incomplete", 1, true) and I.Mob(1001) ~= nil)
    I.Load()
    ok("S1: and tried again at the next login", I.State() == "waiting")
    W.flush(); build()
    ForeverDB = FDB
    local info = C_AddOns.GetAddOnInfo
    ForeverDB = nil
    W.addons.ForeverDB.loaded = nil
    C_AddOns.GetAddOnInfo = function(a) if a == "ForeverDB" then return a, a, "", false, "DISABLED" end return info(a) end
    ok("S1: a switched off addon does not count as installed", not S.FDB.Installed() and S.FDB.Disabled() and not I.CacheKey():find("fdb", 1, true))
    C_AddOns.GetAddOnInfo = info
    ForeverDB = FDB
    W.addons.ForeverDB = { Version = "v2026.12.12.209", onLoad = keepLoad, loaded = true }
    I.Rebuild(); driver()
    D.P.sources.codex = false
    D.Fire("REBUILD_INDEX"); build()
    ok("S2: a source switched during the build counts", D.db.cache.key == I.CacheKey() and I.Mob(2001) == nil)
    I.BuildNow()
    D.Fire("REBUILD_INDEX"); driver()
    D.P.sources.codex = true                                -- without any message
    build()
    ok("S2: even when nobody says so", D.db.cache.key == I.CacheKey() and I.Mob(2001) ~= nil)
    W.combat = true
    D.Fire("REBUILD_INDEX"); D.Fire("REBUILD_INDEX")
    ok("the build waits for the end of combat", I.State() == "ready")
    W.combat = false; W.fire("PLAYER_REGEN_ENABLED"); build(); W.flush()
    ok("and then runs", I.State() == "ready" and D.db.cache.key == I.CacheKey())

    -- S1: all sources off and on again, with ForeverDB failing the second time
    I.BuildNow(); W.flush()
    local full = D.db.cache
    D.P.sources.codex, D.P.sources.foreverdb = false, false
    D.Fire("REBUILD_INDEX")
    D.P.sources.codex, D.P.sources.foreverdb = true, true
    ForeverDB = nil
    local addon = W.addons.ForeverDB
    W.addons.ForeverDB = { Version = "v2026.12.12.209" }
    D.Fire("REBUILD_INDEX"); build(); W.flush()
    ok("S1: the complete index survives all sources being off for a while", D.db.cache == full and I.Mob(1003) ~= nil)
    ForeverDB, W.addons.ForeverDB = FDB, addon
    local vest = Polestar.Codex.Item(10300).sources
    vest[#vest + 1] = { type = "drop", npc = 1003, from = { "questie" } }
    I.BuildNow(); W.flush()
    ok("D4: Questie's lists without a rate add no drops", drop(1003, 10300) == nil)
    vest[#vest] = nil

    -- S3 to S6 -------------------------------------------------------------
    local profile, browser, toast = D.db.profile, D.P.browser, D.P.toast
    D.P.browser.pos = { point = "CENTER", x = 5, y = 5 }
    D.P.value.jackpot, D.P.junk, D.P.sources.codex = 1, 1, false
    I.BuildNow()
    D.ResetSettings()
    ok("S3: a reset keeps the tables the windows write to", D.db.profile == profile and D.P.browser == browser and D.P.toast == toast)
    ok("S3: with the defaults in them", browser.pos == nil and D.P.value.jackpot == 250000 and D.P.junk == nil)
    ok("S4: a source it switched on is read", I.State() == "building")
    build(); W.flush()
    ok("S4: into the index", I.Mob(2001) ~= nil)
    D.db.alerted = { ["Old Mob"] = time() - 90000, ["Fresh Mob"] = time() - 10, ["From Tomorrow"] = time() + 90000 }
    W.fire("PLAYER_LOGIN"); W.flush()
    ok("S5: old alert times go at login", D.db.alerted["fresh mob"] and not D.db.alerted["old mob"] and not D.db.alerted["Old Mob"] and not D.db.alerted["from tomorrow"])
    local db = DropsyDB
    DropsyDB = { profile = { look = "halo" } }
    D.InitDB()
    ok("S6: a file without a version is upgraded", DropsyDB.version == D.DB_VERSION and DropsyDB.profile.look == nil)
    DropsyDB = nil
    D.InitDB()
    ok("S6: a new one is current", DropsyDB.version == D.DB_VERSION)
    DropsyDB = db
    D.InitDB()

    -- A1 -------------------------------------------------------------------
    local linked
    rawset(_G, "ChatFrameUtil", { InsertLink = function(l) linked = l end })
    IsModifiedClick = function() return true end
    D.Fire("BROWSER_SHOW_MOB", 1001); W.flush()
    for _, f in ipairs(W.frames) do
        if rawget(f, "drop") then rawget(f, "_scripts").OnClick(f, "LeftButton"); break end
    end
    IsModifiedClick = function() return false end
    ok("A1: Shift-click uses ChatFrameUtil.InsertLink", linked and linked:find("Hitem", 1, true))
    rawset(_G, "ChatFrameUtil", nil)

    -- found by the independent check of 0.6.1 --------------------------------
    D.db.alerted = {}
    W.chat = {}
    plates({ { name = W.secret("Scarlet Sorcerer"), guid = W.secret("g") } })
    W.combat = true
    D.Fire("INDEX_READY"); W.flush()
    ok("B2: nothing to alert for while the name is hidden", not chat("nearby"))
    W.combat = false
    plates({ { name = "Scarlet Sorcerer", guid = "Creature-0-1-2-3-1001-0000", level = 34 } })
    W.fire("PLAYER_REGEN_ENABLED"); W.flush()
    ok("B2: the alert comes after the fight", chat("Scarlet Sorcerer") and #Dt.Nearby() == 1)
    local get = C_NamePlate.GetNamePlateForUnit
    C_NamePlate.GetNamePlateForUnit = function() error("once") end
    D.Plates.RefreshAll(); W.flush()
    C_NamePlate.GetNamePlateForUnit = get
    local asked = 0
    C_NamePlate.GetNamePlateForUnit = function(u) asked = asked + 1; return get(u) end
    D.Plates.RefreshAll(); W.flush()
    C_NamePlate.GetNamePlateForUnit = get
    ok("P2: an error in one badge does not stop the others", asked > 0)
    plates({})
    Fo.Set("Scarlet Sorcerer", true)
    Fo.Learn("Scarlet SORCERER")
    D.Fire("INDEX_READY"); W.flush()
    ok("B4: the game's own spelling goes before the database's", Dt.PlateCandidates()[1].name == "Scarlet SORCERER" and #Dt.PlateCandidates() == 1)
    Fo.Set("Scarlet Sorcerer", false)
    plates({}); W.flush()

    -- P1 to P4 -------------------------------------------------------------
    local l = I.ItemSources(10300)
    ok("P1: an item's mobs, best first", #l >= 3 and l[1].npc == 2001 and l[1].p >= l[2].p and I.ItemSources(10300) == l)
    local calls, cmp = 0, C_Intl.CompareStrings
    C_Intl.CompareStrings = function(...) calls = calls + 1; return cmp(...) end
    local t = {}
    for i = 1, 20 do t[i] = { name = W.secret("Scarlet Sorcerer") } end
    plates(t)
    D.Plates.RefreshAll(); W.flush()
    local first = calls
    D.Plates.RefreshAll(); W.flush()
    ok("P2: unchanged badges are not chosen again", first > 0 and calls == first, first .. "/" .. calls)
    D.P.plates.size = 20; D.Fire("OPTIONS_CHANGED"); W.flush()
    ok("P2: changed ones are", calls > first)
    D.P.plates.size = 14; D.Fire("OPTIONS_CHANGED"); W.flush()
    calls = 0
    D.Fire("LOOKS_CHANGED"); W.flush()
    calls = 0
    for i = 1, 20 do W.fire("NAME_PLATE_UNIT_REMOVED", "nameplate" .. i) end
    D.Plates.RefreshAll()
    ok("P2: nothing is chosen in the frame of the refresh itself", calls == 0)
    C_Intl.CompareStrings = cmp
    plates({}); W.flush()

    local fired, prices = 0, 0
    D.On("OPTIONS_CHANGED", function() fired = fired + 1 end)
    D.On("PRICES_CHANGED", function() prices = prices + 1 end)
    D.Fire("TOGGLE_OPTIONS")
    local slider
    for _, f in ipairs(W.frames) do
        if rawget(f, "_kind") == "Slider" and rawget(f, "ready") and rawget(f, "_value") == 25 then slider = f end
    end
    for v = 30, 100, 5 do slider:SetValue(v) end
    ok("P3: the setting follows the slider at once", D.P.value.jackpot == 1000000 and fired == 0)
    W.flush()
    ok("P3: one message when it stops", fired == 1 and prices == 0, fired)
    D.ResetSettings(); W.flush()

    local runs = 0
    local function job() runs = runs + 1 end
    W.combat = true
    for _ = 1, 5 do D.RunOutOfCombat(job); D.RunOutOfCombat(function() runs = runs + 10 end, "same") end
    W.combat = false
    W.fire("PLAYER_REGEN_ENABLED")
    ok("P4: each job once after the fight", runs == 11, runs)
    W.combat = true; D.RunOutOfCombat(job); W.combat = false; W.fire("PLAYER_REGEN_ENABLED")
    ok("P4: and again after the next one", runs == 12)
end
