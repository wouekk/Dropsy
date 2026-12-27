-- Tests for 0.8.0: the modes Luxury, Sweat and Mixed. Runs at the end of
-- run_tests.lua, in the same session.
return function(ok, W)
    local D = Dropsy
    local I, Dt, Sc, F, B, V, Pr, S = D.Index, D.Detector, D.Score, D.Fmt, D.Browser, D.Value, D.Prices, D.Sources
    local P = I.Pack
    local map, keepMap = 1499, W.map
    W.map = map
    local function near(a, b) return a and math.abs(a - b) < 0.01 end
    local function has(res, id, skin)
        for _, d in ipairs(res and res.drops or {}) do if d.id == id and (d.skin or false) == (skin or false) then return d end end
    end
    W.flush(); D.Fire("TEST", "clear"); W.flush()
    ok("mode: Dropsy starts in Luxury", D.DEFAULTS.mode == "luxury" and D.P.mode == "luxury")

    -- items: grey trash, a white odd with a vendor price, a dear grey, leather
    W.items[70001] = { name = "Bat Fang", q = 0, c = 15, sell = 1600 }
    W.items[70002] = { name = "Bat Eye", q = 1, c = 12, sell = 2000 }
    W.items[70003] = { name = "Cheap Ear", q = 0, c = 15, sell = 300 }
    W.items[70004] = { name = "Leather", q = 1, c = 7, sell = 500 }
    local function set(k, v) rawset(_G, k, v) end
    local keepTSM = TSM_API
    set("TSM_API", nil)
    D.Fire("PRICES_CHANGED")
    local meta = { [70001] = { n = "Bat Fang", q = 0, c = 15, w = true }, [70002] = { n = "Bat Eye", q = 1, c = 12, w = true },
        [70003] = { n = "Cheap Ear", q = 0, c = 15, w = true }, [70004] = { n = "Leather", q = 1, c = 7 }, [873] = { n = "Staff of Jordan", q = 4, c = 2 } }
    W.items[873] = W.items[873] or { name = "Staff of Jordan", q = 4, c = 2, sell = 0 }
    local sell = W.items[873].sell
    W.items[873].sell = 300000
    local mobs = {
        [-1] = { n = "Bat", l1 = 55, m = { map }, d = { P(873, 10, 1) }, w = { P(70001, 2500, 1), P(70002, 3000, 1), P(70003, 9000, 1) }, s = { P(70004, 5000, 1) }, g = 100, k = 50 },
        [-2] = { n = "Only Trash", l1 = 55, m = { map }, d = {}, w = { P(70001, 2000, 1) }, k = 2 },
        [-3] = { n = "Rich Ogre", l1 = 55, m = { map }, d = {}, g = 900, k = 100 },
        [-4] = { n = "Poor Ogre", l1 = 55, m = { map }, d = {}, g = 90, k = 100 },
        [-5] = { n = "Rare Bat", l1 = 55, r = 2, m = { map }, d = {}, w = { P(70001, 5000, 1) }, k = 9 },
        [-6] = { n = "Nowhere", l1 = 55, m = { map }, d = {}, w = { P(70001, 5000, 1) } },
        [-7] = { n = "Cave Bat", l1 = 55, i = 33, d = {}, w = { P(70001, 5000, 1) }, k = 10 },
    }
    I.SetTest(mobs, meta); Sc.Invalidate(); Dt.RebuildCandidates(); W.flush()

    -- Luxury ----------------------------------------------------------------
    local r = Sc.Mob(-1)
    ok("luxury: only the valuable drop", r and #r.drops == 1 and has(r, 873) and near(r.value, 0.001 * 300000), r and r.value)
    ok("luxury: no gold per hour, no coin", r.hour == nil and r.coin == nil)
    ok("luxury: a mob with only trash does not exist", I.ByName("Only Trash") == nil and Sc.Mob(-2) == nil)
    ok("luxury: trash is no known item", I.Item(70001) == nil and I.Item(873) ~= nil and #I.ItemSources(70001) == 0)
    local list = Dt.ZoneResults()
    ok("luxury: one mob in the zone", #list == 1, #list)

    -- Sweat -----------------------------------------------------------------
    D.SetMode("sweat"); W.flush()
    r = Sc.Mob(-1)
    ok("sweat: common drops from 5s, nothing rare or cheap", #r.drops == 2 and has(r, 70001) and has(r, 70002), #r.drops)
    ok("sweat: value = drops and coin", near(r.value, 0.25 * 1600 + 0.3 * 2000 + 100), r.value)
    ok("sweat: per hour = value x kills", r.kills == 120 and near(r.hour, r.value * 120), r.kills)
    ok("sweat: no jackpot from a lucky drop", r.jackpot == nil)
    ok("sweat: trash can be found", I.Item(70001) ~= nil and #I.ItemSources(70001) >= 5 and I.ByName("Only Trash") ~= nil)
    ok("sweat: too few mobs, fewer kills", Sc.Mob(-2).kills == 24, Sc.Mob(-2).kills)
    ok("sweat: coin alone counts from the price of a drop", Sc.Mob(-3) and Sc.Mob(-3).coin == 900 and Sc.Mob(-4) == nil)
    ok("sweat: a rare spawn is one kill an hour", Sc.Mob(-5).kills == 1)
    ok("sweat: a mob without a known place counts as one", Sc.Mob(-6).kills == 12)
    ok("sweat: a dungeon has five resets an hour", Sc.Mob(-7).kills == 50)
    list = Dt.ZoneResults()
    local sorted = true
    for i = 2, #list do sorted = sorted and list[i - 1].hour >= list[i].hour end
    ok("sweat: the zone goes by gold per hour", #list == 5 and sorted, #list)
    ok("sweat: badge from its own limit", Sc.Badge(r) and not Sc.Badge(Sc.Mob(-2)))
    ok("sweat: tooltip shows gold per hour", F.Header(r):find("/hour", 1, true) and not F.Header(r):find("any valuable", 1, true))

    D.P.steady.chance = 28; D.Fire("OPTIONS_CHANGED")
    ok("sweat: chance slider", #Sc.Mob(-1).drops == 1)
    D.P.steady.chance = 5; D.P.steady.min = 0; D.Fire("OPTIONS_CHANGED")
    ok("sweat: price slider", #Sc.Mob(-1).drops == 3)
    D.P.steady.min = 500; D.P.steady.kills = 200; D.Fire("OPTIONS_CHANGED")
    ok("sweat: kills slider", Sc.Mob(-1).kills == 200)
    D.P.steady.kills = 120; D.P.steady.coin = false; D.Fire("OPTIONS_CHANGED")
    ok("sweat: coin switch", Sc.Mob(-1).coin == nil and Sc.Mob(-3) == nil)
    D.P.steady.coin = true

    -- skins
    ok("skins: not without Skinning", not has(Sc.Mob(-1), 70004, true))
    set("GetProfessions", function() return nil, 4 end)
    set("GetProfessionInfo", function(i) return "Skinning", 1, i == 4 and 300 or 0, 300, 0, 0, 393 end)
    Sc.CheckSkinning(); W.flush()
    ok("skins: with Skinning they count", has(Sc.Mob(-1), 70004, true) and near(Sc.Mob(-1).value, 1100 + 250), Sc.Mob(-1).value)
    D.P.steady.skin = false; D.Fire("OPTIONS_CHANGED")
    ok("skins: switch", not has(Sc.Mob(-1), 70004, true))
    D.P.steady.skin = true; set("GetProfessions", nil); set("GetProfessionInfo", nil)
    Sc.CheckSkinning(); W.flush()

    -- Mixed -----------------------------------------------------------------
    D.SetMode("mixed"); W.flush()
    r = Sc.Mob(-1)
    ok("mixed: both kinds", #r.drops == 3 and has(r, 873) and has(r, 70001) and r.jackpot and r.jackpot.id == 873, #r.drops)
    ok("mixed: value is the sum", near(r.value, 300 + 1100) and near(r.luxury, 300) and near(r.steady, 1100), r.value)

    -- prices of odds and ends -----------------------------------------------
    set("TSM_API", { GetCustomPriceValue = function(s, i)
        if s == "DBMarket" and (i == "i:70001" or i == "i:70002") then return 90000 end
        if s == "DBRegionSoldPerDay * 1000" and i == "i:70002" and W.sells then return 9000 end
    end, IsCustomPriceValid = function() return true end })
    D.Fire("OPTIONS_CHANGED")
    ok("prices: a grey is worth its vendor price", Pr.Get(70001).value == 1600, Pr.Get(70001).value)
    ok("prices: so is a white one without sales", Pr.Get(70002).value == 2000, Pr.Get(70002).value)
    W.sells = true; D.Fire("OPTIONS_CHANGED")
    ok("prices: a white one that sells has its market price", Pr.Get(70002).value == 90000, Pr.Get(70002).value)
    W.sells = nil

    -- the window --------------------------------------------------------------
    for _, mode in ipairs({ "sweat", "mixed", "luxury" }) do
        D.SetMode(mode); W.flush()
        W.chat = {}
        B.Open("zone"); B.Select(Sc.Mob(-1)); B.Refresh()
        B.Open("settings"); B.Open("zone")
        D.Fire("BROWSER_SEARCH", "bat")
        Dt.Alert(Sc.Mob(-1), true); W.flush()
        local bad = 0
        for _, l in ipairs(W.chat) do if l:find("went wrong", 1, true) then bad = bad + 1 end end
        ok("window and alert in " .. mode, bad == 0, W.chat[1])
    end
    D.P.browser.sort, D.P.browser.sortDesc = "name", true
    D.SetMode("sweat"); D.SetMode("luxury")
    ok("luxury: keeps its own sorting", D.P.browser.sort == "name")
    D.P.browser.sort = "value"

    -- commands, reset, self-check ---------------------------------------------
    SlashCmdList.DROPSY("mode Sweat")
    ok("command: mode", D.P.mode == "sweat")
    SlashCmdList.DROPSY("mode nonsense")
    ok("command: an unknown mode changes nothing", D.P.mode == "sweat")
    W.chat = {}
    D.Fire("TEST", "run"); W.flush()
    local fails = 0
    for _, l in ipairs(W.chat) do if l:find("FAIL", 1, true) then fails = fails + 1 end end
    ok("self-check: works in Sweat and gives the mode back", fails == 0 and D.P.mode == "sweat", fails)
    I.SetTest(mobs, meta)
    D.ResetSettings(); W.flush()
    ok("reset: Luxury again, trash hidden", D.P.mode == "luxury" and I.ByName("Only Trash") == nil)
    I.SetTest(nil, nil)

    -- the index ----------------------------------------------------------------
    local keepDB, keepCache = ForeverDB, D.db.cache
    local a = W.addons.ForeverDB
    local loaded, codex = a.loaded, D.P.sources.codex
    a.loaded = true
    D.P.sources.codex = false
    ForeverDB = {
        drop = { [70001] = { 5001, 2500, 5002, 50 }, [70002] = { 5001, 3000 }, [4338] = { 5001, 3000 } },
        item = { [70001] = { "Bat Fang", 0, 0, 0, 15, 0 }, [70002] = { "Bat Eye", 1, 0, 0, 12, 0 }, [4338] = { "Mageweave Cloth", 1, 0, 0, 7, 5 }, [70004] = { "Leather", 1, 0, 0, 7, 6 } },
        npc = { [5001] = { "Bat", "", 55, 56, 0 }, [5002] = { "Rat", "", 5, 5, 0 }, [5003] = { "Ogre", "", 40, 40, 0 } },
        spw = { c5001 = { { 0, 1, 1, 2, 2, 3, 3 }, { 0, 4, 4 } } }, spm = { c5003 = { [1436] = { 1, 1, 2, 2 } } },
        skin = { [70004] = { 5001, 4300 } }, gold = { [5003] = { 700.6, 1, 2, 9 }, [5001] = { 50, 1, 2, 2 } },
    }
    I.BuildNow()
    local m = D.db.cache.mobs[5001]
    ok("index: common drops apart from the valuable ones", m and #m.d == 1 and #m.w == 2)
    ok("index: skins, coin and spawn points", m.s and #m.s == 1 and m.k == 4 and m.g == nil and D.db.cache.mobs[5003].g == 700 and D.db.cache.mobs[5003].k == 2)
    ok("index: a drop under 1% is no steady income", D.db.cache.mobs[5002] == nil)
    ok("index: Luxury counts one mob, Sweat two", I.Count() == 1)
    D.SetMode("sweat"); ok("index: no new build for another mode", I.Count() == 2 and I.ByName("Ogre") ~= nil)
    D.SetMode("luxury")
    ForeverDB, D.db.cache, a.loaded, D.P.sources.codex = keepDB, keepCache, loaded, codex
    set("TSM_API", keepTSM)
    W.items[873].sell = sell
    W.map = keepMap
    W.flush()
end
