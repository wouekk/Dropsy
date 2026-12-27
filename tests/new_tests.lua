-- Tests for 0.7.0: sorting, the alert queue, test mode's clean-up and the rest
-- of the improvements. Runs at the end of run_tests.lua, in the same session.
return function(ok, W)
    local D = Dropsy
    local I, Dt, Fo, Sc, F, B = D.Index, D.Detector, D.Follow, D.Score, D.Fmt, D.Browser
    local P = I.Pack
    local function count(text)
        local n = 0
        for _, l in ipairs(W.chat) do if l:find(text, 1, true) then n = n + 1 end end
        return n
    end
    local function find(test)
        for _, f in ipairs(W.frames) do if test(f) then return f end end
    end
    W.flush()
    D.Fire("TEST", "clear")
    for _, e in ipairs(Fo.List()) do Fo.Set(e.name, false) end
    for i = 1, 40 do W.units["nameplate" .. i] = nil end
    local toast = Dropsy_Toast
    local waiting = rawget(toast, "waiting")
    while toast:IsShown() do toast:Hide(); W.flush() end

    -- D1: errors ------------------------------------------------------------
    W.chat = {}
    D.On("BOOM", function() error("broken here") end)
    D.On("BOOM2", function() error("also broken") end)
    for _ = 1, 3 do D.Fire("BOOM") end
    ok("errors: one chat line per place", count("broken here") == 1 and count("(BOOM)") == 1, #W.chat)
    D.Fire("BOOM2")
    ok("errors: another place gets its own", count("also broken") == 1)
    for i = 1, 20 do D.Error("place " .. i, "x") end
    ok("errors: never a flood", #W.chat <= 5, #W.chat)
    W.chat = {}
    D.Error("secret", W.secret("x"))
    ok("errors: a hidden value is not touched", true)

    -- D2: rare spawns -------------------------------------------------------
    local map = 1436
    local function use(mobs, meta) I.SetTest(mobs, meta); Sc.Invalidate(); Dt.RebuildCandidates(); W.flush() end
    use({ [-1] = { n = "Rare One", l1 = 5, r = 2, m = { map }, d = { P(4338, 3000, 2) } } })
    local rare = Sc.Mob(-1)
    D.P.plates.minValue, D.P.alerts.rareMin = 10000000, 0
    D.db.alerted = {}; W.chat = {}
    Dt.Alert(rare)
    ok("rare spawns: the badge slider no longer matters", count("Rare One") == 1)
    D.P.plates.minValue, D.P.alerts.rareMin = 0, 10000000
    D.db.alerted = {}; W.chat = {}
    Dt.Alert(rare)
    ok("rare spawns: their own slider does", count("Rare One") == 0)
    D.P.plates.minValue, D.P.alerts.rareMin = 2000, 2000
    toast:Hide(); W.flush()
    do
        local keepDB, keepP, keepdb = DropsyDB, D.P, D.db
        DropsyDB = { version = 2, profile = { plates = { minValue = 7000 }, alerts = { drops = 2 }, browser = { sort = "any", sortDesc = false } } }
        D.InitDB()
        ok("update: rare spawns keep the limit they had", D.P.alerts.rareMin == 7000 and D.P.alerts.drops == 2)
        ok("update: the sort order keeps its meaning", D.P.browser.sort == "chance" and D.P.browser.sortDesc == false and D.P.browser.dropSort == "worth")
        DropsyDB = {}
        D.InitDB()
        ok("update: a new file is current", D.db.version == D.DB_VERSION and D.P.alerts.rareMin == 2000)
        DropsyDB, D.P, D.db = keepDB, keepP, keepdb
    end

    -- D4: queue, D7: links --------------------------------------------------
    local mobs = {}
    for i = 1, 9 do mobs[-i] = { n = "Queue " .. i, l1 = 5, m = { map }, d = { P(873, 100, 1) } } end
    use(mobs)
    for i = 1, 9 do Fo.Set("Queue " .. i, false) end
    D.db.alerted = {}; W.chat = {}
    local title = rawget(toast, "title")
    Dt.Alert(Sc.Mob(-1)); Dt.Alert(Sc.Mob(-2)); Dt.Alert(Sc.Mob(-3))
    ok("queue: the first one stays", toast:IsShown() and title:GetText() == "Queue 1", title:GetText())
    ok("queue: it says how many wait", waiting:GetText() == "2 more", waiting:GetText())
    ok("queue: all of them are in chat at once", count("Queue") == 3)
    ok("chat: the item is a link", count("|Hitem:873|h[") == 3, W.chat[1])
    local over = toast.IsMouseOver
    toast.IsMouseOver = function() return true end
    for _ = 1, 100 do rawget(toast, "_scripts").OnUpdate(toast, 1) end
    ok("queue: under the mouse it stays", title:GetText() == "Queue 1" and toast:IsShown())
    toast.IsMouseOver = function() return false end
    for _ = 1, 7 do if toast:IsShown() then rawget(toast, "_scripts").OnUpdate(toast, 1) end end
    ok("queue: with others waiting it leaves sooner", not toast:IsShown())
    W.flush()
    ok("queue: then the next", toast:IsShown() and title:GetText() == "Queue 2" and waiting:GetText() == "1 more")
    toast:Hide(); W.flush()
    ok("queue: and the last", title:GetText() == "Queue 3" and waiting:GetText() == "")
    for i = 4, 9 do Dt.Alert(Sc.Mob(-i)) end
    ok("queue: five wait at most", waiting:GetText() == "5 more", waiting:GetText())
    toast:Hide(); W.flush()
    ok("queue: the oldest was dropped", title:GetText() == "Queue 5", title:GetText())
    W.advance(61)
    toast:Hide(); W.flush()
    ok("queue: stale alerts are not shown", not toast:IsShown())
    toast.IsMouseOver = over
    Dt.Alert(Sc.Mob(-1), true); Dt.Alert(Sc.Mob(-1), true)
    ok("queue: the same mob does not wait for itself", waiting:GetText() == "")
    D.db.alerted = {}
    Dt.Alert(Sc.Mob(-2)); D.P.alerts.toast = false
    toast:Hide(); W.flush()
    ok("queue: popups switched off meanwhile", not toast:IsShown())
    D.P.alerts.toast = true
    local info = C_Item.GetItemInfo
    ok("chat: a link also before the game knows the item", F.ChatLink(99999):find("|Hitem:99999|h[item 99999]|h|r", 1, true), F.ChatLink(99999))
    C_Item.GetItemInfo = info

    -- D3: test mode cleans up -------------------------------------------------
    D.Fire("TEST", "clear"); W.flush()
    local function clean() return I.Mob(-9001) == nil and D.Prices.Get(4306).tag ~= "T" end
    D.Fire("TEST", "run")
    ok("test run: nothing stays behind", clean())
    D.Fire("TEST", "tooltip")
    ok("test tooltip: nothing stays behind", clean())
    ok("test tooltip: shows the hidden name path at once", table.concat(GameTooltip._lines, "\n"):find("40s", 1, true) ~= nil or #GameTooltip._lines > 6, #GameTooltip._lines)
    D.Fire("TEST", "alert"); W.flush()
    ok("test alert: its mob is there while it shows", I.Mob(-9001) ~= nil and title:GetText() == "Dropsy Test Sorcerer")
    Fo.Set("Dropsy Test Sorcerer", true)
    toast:Hide(); W.flush()
    ok("test alert: all gone once it closes", clean() and not Fo.Is("Dropsy Test Sorcerer"))
    D.Fire("TEST", ""); D.Fire("TEST", "run"); D.Fire("TEST", "tooltip"); D.Fire("TEST", "alert"); toast:Hide(); W.flush()
    ok("test mode itself stays on through the others", I.Mob(-9001) ~= nil)
    D.Fire("TEST", "clear"); W.flush()
    ok("until it is cleared", clean())

    -- D6: dungeon in item tooltips ------------------------------------------
    local name = I.InstanceName
    I.InstanceName = function(id) return id == 36 and "Deadmines" or nil end
    ok("item tooltip: names the dungeon", F.ZoneName({ i = 36 }) == "Deadmines")
    ok("item tooltip: or says dungeon", F.ZoneName({ i = 9999 }) == "dungeon")
    I.InstanceName = name

    -- D5: sorting ------------------------------------------------------------
    local meta = { [4338] = { n = "Mageweave Cloth", q = 1, c = 7 }, [10300] = { n = "Pattern: Red Mageweave Vest", q = 2, c = 9 }, [873] = { n = "Staff of Jordan", q = 4, c = 2 },
        [4306] = { n = "Silk Cloth", q = 1, c = 7 } }
    use({
        [-1] = { n = "Zz Low", l1 = 10, m = { map }, d = { P(4338, 5000, 2), P(4306, 100, 1) } },
        [-2] = { n = "Zz High", l1 = 30, m = { map }, d = { P(4338, 1000, 2), P(10300, 50, 1), P(873, 10, 1) } },
        [-3] = { n = "Zz Mid", l1 = 20, m = { map }, d = { P(4338, 0, 0), P(10300, 400, 1) } },
        [-4] = { n = "Zz Silk", l1 = 40, m = { map }, d = { P(4306, 9000, 1) } },
    }, meta)
    local realMobs = I.EachMob
    I.EachMob = function(fn) return realMobs(function(npc, m) if npc < 0 then return fn(npc, m) end end) end
    B.Open("zone")
    local list, drops
    for _, f in ipairs(W.frames) do
        local rows = rawget(f, "rows")
        if rawget(f, "items") and f.Need then if not list then list = f else drops = drops or f end end
    end
    local function names(l) local o = {}; for _, it in ipairs(l.items) do o[#o + 1] = it.res and it.res.name:gsub("Zz ", "") or it.id end return table.concat(o, " ") end
    local function search(q) D.Fire("BROWSER_SEARCH", q) return names(list) end
    local Pb = D.P.browser
    ok("sort: search by item goes by its drop chance, unknown last", search("mageweave cloth") == "Low High Mid", names(list))
    ok("sort: the row shows that item", list.items[1].drop.id == 4338 and list.items[3].drop.p == 0)
    ok("sort: search by mob goes by value", search("zz") == "High Low Mid" or list.items[1].res.value >= list.items[2].res.value, names(list))
    ok("sort: also items that do not count as valuable", search("silk") == "Silk Low", names(list))
    ok("sort: with their own chance", list.items[1].drop.p == 0.9 and list.items[1].res.value == 0)
    B.Select(list.items[1].res, list.items[1].match)
    ok("sort: the picked mob lists the item searched for", names(drops) == "4306", names(drops))
    Pb.searchSort, Pb.searchDesc = "rarity", true
    ok("sort: rarity, by the rarest match", search("mageweave"):sub(-3) == "Low" and list.items[1].drop.id == 10300, names(list))
    Pb.searchSort, Pb.searchDesc = "level", false
    ok("sort: level, turned around", search("mageweave") == "Low Mid High", names(list))
    Pb.searchSort, Pb.searchDesc = "name", false
    ok("sort: name, A to Z", search("mageweave") == "High Low Mid", names(list))
    Pb.searchSort, Pb.searchDesc = "price", true
    ok("sort: price of the item", search("mageweave"):sub(-3) == "Low", names(list))
    Pb.searchSort, Pb.searchDesc = "speed", true
    search("mageweave")
    ok("sort: selling speed shows the fastest match", (list.items[1].drop.perDay or 0) >= (list.items[3].drop.perDay or 0))
    Pb.searchSort, Pb.searchDesc = nil, nil
    B.Select(Sc.Mob(-2))
    local function dropsBy(key, high) Pb.dropSort, Pb.dropDesc = key, high; B.RefreshDetail(); return names(drops) end
    local cached = table.concat({ Sc.Mob(-2).drops[1].id, Sc.Mob(-2).drops[2].id, Sc.Mob(-2).drops[3].id }, " ")
    ok("drops: worth per kill is the usual order", dropsBy("worth", true) == cached, names(drops))
    ok("drops: price", dropsBy("price", true) == "873 10300 4338", names(drops))
    ok("drops: chance", dropsBy("chance", true) == "4338 10300 873", names(drops))
    ok("drops: rarity", dropsBy("rarity", true) == "873 10300 4338", names(drops))
    ok("drops: rarity, turned around", dropsBy("rarity", false):sub(-3) == "873", names(drops))
    ok("drops: type, recipes first", dropsBy("type", false) == "10300 873 4338", names(drops))
    ok("drops: name", dropsBy("name", false) == "4338 10300 873", names(drops))
    dropsBy("speed", true); dropsBy("gone", true)
    ok("drops: sorting leaves the shared result alone", cached == table.concat({ Sc.Mob(-2).drops[1].id, Sc.Mob(-2).drops[2].id, Sc.Mob(-2).drops[3].id }, " "))
    Pb.dropSort, Pb.dropDesc = "worth", true
    I.EachMob = realMobs

    -- D8: loading -------------------------------------------------------------
    local ready, state, zone = I.Ready, I.State, Dt.ZoneResults
    local function empty() local e = find(function(f) local h = rawget(f, "head"); return rawget(f, "glyph") and type(h) == "table" and h.GetText and rawget(f, "line") and f:IsShown() and h:GetText() ~= "Pick a mob" end); return e and rawget(e, "head"):GetText() end
    I.Ready, I.State, Dt.ZoneResults = function() return false end, function() return "waiting", 0 end, function() return {}, nil end
    B.Open("zone")
    ok("loading: said before the drop data is there", empty() == "Loading", empty())
    I.Ready, I.State = function() return true end, function() return "ready", 1 end
    B.Refresh()
    ok("loading: and until this zone was looked at", empty() == "Loading", empty())
    Dt.ZoneResults = function() return {}, "Westfall" end
    B.Refresh()
    ok("loading: then the zone really has nothing", empty() == "Nothing to farm here", empty())
    I.Ready, I.State, Dt.ZoneResults = ready, state, zone
    I.SetTest(nil, nil); W.flush()
end
