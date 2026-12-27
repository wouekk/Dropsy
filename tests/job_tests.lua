-- Tests for 0.8.4: work in small slices, searches that wait, item details that
-- arrive late. Runs at the end of run_tests.lua, in the same session.
return function(ok, W)
    local D = Dropsy
    local I, Dt, Sc, Pr, B = D.Index, D.Detector, D.Score, D.Prices, D.Browser
    local P = I.Pack
    local slice, clock, getTime = D.SLICE, debugprofilestop, GetTime
    -- a clock that moves one millisecond every time somebody looks at it
    local ms, now = 0, 5000
    debugprofilestop = function() ms = ms + 1; return ms end
    GetTime = function() return now end
    local worker
    local function frames()                 -- frames until all is quiet
        local n = 0
        while worker:IsShown() and n < 10000 do
            now, n = now + 0.016, n + 1
            rawget(worker, "_scripts").OnUpdate(worker, 0.016)
        end
        return n
    end
    W.flush()
    D.Fire("TEST", "clear")
    D.SLICE = math.huge
    for _, f in ipairs(W.frames) do             -- whatever was still waiting goes first
        local s = rawget(f, "_scripts").OnUpdate
        if s and f:IsShown() and not rawget(f, "_name") then pcall(s, f, 0.016) end
    end
    D.SLICE = 5

    -- jobs ----------------------------------------------------------------------
    local got, order = nil, {}
    now = now + 1
    local was = {}
    for _, f in ipairs(W.frames) do was[f] = f:IsShown() end
    D.Job("a", function() for i = 1, 40 do order[#order + 1] = i; D.Step() end return "x", 2 end, function(a, b) got = a .. b end)
    for _, f in ipairs(W.frames) do if rawget(f, "_scripts").OnUpdate and f:IsShown() and not was[f] then worker = f end end
    ok("jobs: the first slice runs at once", #order > 0 and #order < 40 and got == nil and D.Busy("a"), #order)
    local n = frames()
    ok("jobs: the rest follows in later frames", got == "x2" and #order == 40 and n >= 5 and not D.Busy("a"), n)
    now, got = now + 1, nil
    D.Job("a", function() for _ = 1, 40 do D.Step() end return "old" end, function(a) got = a end)
    D.Job("a", function() return "new" end, function(a) got = a end)
    frames()
    ok("jobs: a new one takes the place of the old one", got == "new", got)
    now, got = now + 1, nil
    D.Job("a", function() for _ = 1, 40 do D.Step() end return "late" end, function(a) got = a end)
    D.StopJob("a")
    frames()
    ok("jobs: stopped means stopped", got == nil and not D.Busy("a"))
    local told, tell = {}, D.Error
    D.Error = function(where, err) told[#told + 1] = where .. " " .. tostring(err) end
    now = now + 1
    D.Job("a", function() for _ = 1, 40 do D.Step() end error("oops") end, function() got = "done" end)
    frames()
    D.Error = tell
    ok("jobs: an error is told and ends it", got == nil and #told == 1 and told[1]:find("oops", 1, true) and not D.Busy("a"), told[1])
    ok("jobs: Step outside a job does nothing", pcall(D.Step))

    local same = true
    for size = 0, 70 do
        local a, b = {}, {}
        for i = 1, size do local v = { (i * 7919) % 13, i }; a[i], b[i] = v, v end
        local function less(x, y) if x[1] ~= y[1] then return x[1] < y[1] end return x[2] < y[2] end
        D.Sort(a, less); table.sort(b, less)
        for i = 1, size do same = same and a[i] == b[i] end
    end
    ok("jobs: D.Sort sorts like table.sort", same)

    -- searching -------------------------------------------------------------------
    local mobs = {}
    for i = 1, 60 do mobs[-i] = { n = "Clothy " .. i, l1 = i, m = { 1436 }, d = { P(4338, 10 * i, 2), P(10300, 5, 2) } } end
    I.SetTest(mobs)
    frames()
    Sc.Invalidate()
    D.SLICE = math.huge
    D.P.browser.searchSort = nil
    B.Open("zone")
    local list
    for _, f in ipairs(W.frames) do if not list and f.Need and rawget(f, "items") and rawget(f, "rows") then list = f end end
    local function all() local o = {}; for _, it in ipairs(list.items) do o[#o + 1] = it.res.npc .. ":" .. it.res.value end return table.concat(o, " ") end
    now = now + 1
    D.Fire("BROWSER_SEARCH", "clothy")
    local want = all()
    ok("search: in one go when there is time", #list.items == 60, #list.items)
    D.Fire("BROWSER_SEARCH", "zzzz")
    ok("search: nothing found", #list.items == 0)
    Sc.Invalidate(); Pr.Invalidate()
    D.SLICE, now = 5, now + 1
    D.Fire("BROWSER_SEARCH", "clothy")
    ok("search: a long one does not hold the frame", D.Busy("search") and #list.items == 0)
    n = frames()
    ok("search: the same list in the end", all() == want and n > 10, n)
    local calls, mob = 0, Sc.Mob
    Sc.Mob = function(...) calls = calls + 1; return mob(...) end
    B.Refresh()
    ok("search: drawing it again looks nothing up", not D.Busy("search") and calls <= 1, calls)
    D.Fire("CANDIDATES_READY")
    ok("search: nor does another zone", not D.Busy("search"))
    Sc.Mob = mob
    Sc.Invalidate()
    now = now + 1
    B.Refresh()
    B.Hide()
    ok("search: closing the window ends it", not D.Busy("search"))
    B.Open("search")
    frames()
    ok("search: and opening it goes on", all() == want)

    -- item details that arrive late --------------------------------------------------
    D.SLICE = math.huge
    local item, load, asked = W.items[4338], C_Item.RequestLoadItemDataByID, 0
    W.items[4338] = nil
    C_Item.RequestLoadItemDataByID = function(id) if id == 4338 then asked = asked + 1 end end
    Sc.Invalidate(); Pr.Invalidate()
    now = now + 1
    B.Refresh()
    ok("late: asked once for each item", asked == 1 and Pr.Get(4338).open == true, asked)
    ok("late: a known one is complete", not Pr.Get(10300).open)
    local epoch, npcs = Sc.Epoch(), nil
    D.On("SCORES_CHANGED", function(t) npcs = t end)
    W.fire("GET_ITEM_INFO_RECEIVED", 10300, true)
    W.flush()
    ok("late: what was known already changes nothing", npcs == nil)
    W.items[4338] = item
    W.fire("GET_ITEM_INFO_RECEIVED", 4338, true)
    W.flush()
    local k = 0
    for _ in pairs(npcs or {}) do k = k + 1 end
    ok("late: only the mobs that waited are scored again", k == 60 and Sc.Epoch() == epoch, k)
    ok("late: and the search has their new values", all() == want)
    npcs = nil
    W.fire("GET_ITEM_INFO_RECEIVED", 4338, true)
    W.flush()
    ok("late: once is enough", npcs == nil)
    C_Item.RequestLoadItemDataByID = load

    -- the zone, and an item's best mob ------------------------------------------------
    Dt.RebuildCandidates()
    local zone = #Dt.ZoneResults()
    Sc.Invalidate(); Pr.Invalidate()
    D.SLICE, now = 5, now + 1
    W.map = 1436
    W.fire("ZONE_CHANGED"); W.flush()
    ok("zone: the old list stays while the new one is made", D.Busy("zone") and #Dt.ZoneResults() == zone, zone)
    n = frames()
    ok("zone: then it is there", not D.Busy("zone") and #Dt.ZoneResults() >= 60 and n > 5, #Dt.ZoneResults())

    now = now + 1
    I.SetTest(mobs)
    ok("items: the best mob is known before the work is done", D.Busy("item sources") and I.BestSource(4338) ~= nil)
    local a, b, c = I.BestSource(4338)
    frames()
    local x, y, z = I.BestSource(4338)
    ok("items: and it is the same one after it", not D.Busy("item sources") and a == x and b == y and c == z and z >= 60, x)
    ok("items: unknown stays unknown", I.BestSource(999999) == nil)

    B.Hide()
    debugprofilestop, GetTime, D.SLICE = clock, getTime, slice
    D.Fire("TEST", "clear")
    W.flush()
end
