-------------------------------------------------------------------------------
--  Dropsy / UI_Browser.lua
--  The window. A side column (pages, alerts on or off, the best mob here) and
--  five pages: this zone's worthwhile mobs, the ones on your screen right now,
--  the ones you follow, a search by mob or item name, and Settings
--  (UI_Options.lua). The first four share one page: mobs on the left, the
--  picked mob's valuable drops on the right.
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local T, I, Sc, F, Pr, S, Dt, Fo, V = D.Theme, D.Index, D.Score, D.Fmt, D.Prices, D.Sources, D.Detector, D.Follow, D.Value

local B = {}
D.Browser = B

local pairs, ipairs, type, format, lower, floor = pairs, ipairs, type, string.format, D.Lower, math.floor

local W, H, SIDE, HEAD, PAD = 920, 580, 184, 78, T.PAD
local INNER = W - SIDE - PAD * 2
local LIST_W, GAP = 332, 16
local DETAIL_W = INNER - LIST_W - GAP

local win, side, page = nil, {}, {}
local selected, items = nil, {}
local selectedMatch            -- the drops searched for, when it was picked from such a search
local current                  -- the page on screen; D.P.browser.tab keeps the last list page

-- "Boss", "Rare", "Elite" or nothing
local function RankText(r)
    r = r or 0
    if r >= S.BOSS and (r % 8) >= S.BOSS then return "Boss" end
    if (r % 4) >= S.RARE then return "Rare" end
    if (r % 2) == 1 then return "Elite" end
    return ""
end

-- "34-35 elite"
function B.LevelText(res)
    local rank = lower(RankText(res.rank))
    local level = res.l1 and ((res.l2 and res.l2 ~= res.l1) and (res.l1 .. "-" .. res.l2) or tostring(res.l1)) or ""
    return level .. (level ~= "" and rank ~= "" and " " or "") .. rank
end

-------------------------------------------------------------------------------
--  Mobs per page
-------------------------------------------------------------------------------
-- A way to sort: key, label, the two directions in words (the usual one first,
-- the other after a second click), value of an entry (nil always goes last), and
-- true when the usual one starts at the low end.
local function above0(p) return p > 0 and p or nil end
local TYPE = {}
for i, cat in ipairs(V.ORDER) do TYPE[cat] = i end

-- of a drop
local DROP_SORTS = {
    { "worth", "Worth per kill", "highest first", "lowest first", function(d) return above0(d.ev) end },
    { "price", "Price", "highest first", "lowest first", function(d) return d.value end },
    { "chance", "Drop chance", "highest first", "lowest first", function(d) return above0(d.p) end },
    { "rarity", "Rarity", "epics first", "commons first", function(d) return d.q end },
    { "speed", "Selling speed", "fastest first", "slowest first", function(d) return d.perDay end },
    { "type", "Type", "recipes first", "greens first", function(d) return TYPE[d.cat or ""] end, true },
    { "name", "Name", "A to Z", "Z to A", function(d) return lower(d.name) end, true },
}
-- The last field: only in Sweat and Mixed.
-- of a mob on the list: { res, match = the drops searched for, drop = the one its row shows }
local MOB_SORTS = {
    { "hour", "Gold per hour", "highest first", "lowest first", function(it) return above0(it.res.hour or 0) end, false, true },
    { "value", "Value per kill", "highest first", "lowest first", function(it) return above0(it.res.value) end },
    { "chance", "Drop chance", "highest first", "lowest first", function(it)
        if it.match then return above0(it.drop.p) end
        return above0(it.res.anyP)
    end },
    { "price", "Best item's price", "highest first", "lowest first", function(it) return it.drop and it.drop.value end },
    { "rarity", "Best item's rarity", "epics first", "commons first", function(it) return it.drop and it.drop.q end },
    { "speed", "Selling speed", "fastest first", "slowest first", function(it) return it.drop and it.drop.perDay end },
    { "level", "Level", "highest first", "lowest first", function(it) return it.res.l1 end },
    { "name", "Mob name", "A to Z", "Z to A", function(it) return lower(it.res.name) end, true },
}

local function sortOf(list, key)
    for _, s in ipairs(list) do if s[1] == key then return s end end
    return list[1]
end

-- high: the high end first. tie(a, b) decides between equals.
local function sortBy(list, value, high, tie)
    local v = {}
    for _, e in ipairs(list) do v[e] = value(e); D.Step() end
    D.Sort(list, function(a, b)
        local x, y = v[a], v[b]
        if x == y then return tie(a, b) end
        if x == nil or y == nil then return y == nil end
        if high then return x > y end
        return x < y
    end)
end

local function dropTie(a, b)
    if a.ev ~= b.ev then return a.ev > b.ev end
    if (a.value or 0) ~= (b.value or 0) then return (a.value or 0) > (b.value or 0) end
    return a.id < b.id
end
local function mobTie(a, b)
    if a.res.value ~= b.res.value then return a.res.value > b.res.value end
    if a.res.name ~= b.res.name then return a.res.name < b.res.name end
    return a.res.npc < b.res.npc
end

-- The mob list's sorting. A search has its own, and until you pick one it goes
-- by what you searched for.
local SearchSort
local foundByItem = false      -- the search on screen found items only
local function MobSort()
    local P = D.P.browser
    if current ~= "search" then
        if not D.Steady() then return P.sort, P.sortDesc end
        if P.steadySort then return P.steadySort, P.steadyDesc end
        return "hour", true
    end
    return SearchSort(foundByItem)
end
function SearchSort(byItem)
    local P = D.P.browser
    if P.searchSort and (P.searchSort ~= "hour" or D.Steady()) then return P.searchSort, P.searchDesc end
    return byItem and "chance" or D.Steady() and "hour" or "value", true
end
local function SetMobSort(key, high)
    local P = D.P.browser
    if current == "search" then P.searchSort, P.searchDesc = key, high
    elseif D.Steady() then P.steadySort, P.steadyDesc = key, high
    else P.sort, P.sortDesc = key, high end
    page.list.offset = 0
end

-- The drop a row shows: the best one of those searched for, else the jackpot or
-- the most valuable. Sorted by an item's price, rarity or speed, the best at that.
local OF_DROP = { price = "price", rarity = "rarity", speed = "speed" }
local function ShownDrop(it, key)
    local list = it.match or it.res.drops
    local s = OF_DROP[key] or it.match and "chance"
    if not s then return it.res.jackpot or list[1] end
    local value, best, bestV = sortOf(DROP_SORTS, s)[5], nil, nil
    for _, d in ipairs(list) do
        local v = value(d) or -1
        if not best or v > bestV or (v == bestV and dropTie(d, best)) then best, bestV = d, v end
    end
    return best
end

-- A mob that drops what you searched for, but nothing that counts as valuable
local function Plain(npc, m)
    return { npc = npc, name = m.n, l1 = m.l1, l2 = m.l2 or m.l1, rank = m.r or 0, value = 0, raw = 0, anyP = 0, drops = {}, unknown = 0 }
end

-------------------------------------------------------------------------------
--  Searching. "cloth" is on thousands of mobs with a price for each of their
--  drops, half a second of work and more. So it is a job of many small steps,
--  and the list on screen stays until the new one is complete. A finished
--  search is kept: drawing the page again, another zone or other settings that
--  change no price cost nothing. When the game has the details of some items,
--  only the mobs that wait for them are looked at again.
-------------------------------------------------------------------------------
-- find = { want = what it is for, as Wanted() wrote it, q, done = the list is complete,
-- hits = every mob it is about, at = the same by id, todo = those whose entry has to be
-- made (again) }. A hit: { npc, m, named = by its name, drops = packed drops searched
-- for, waits = is in todo, it = its entry on the list or nil }.
local find, foundFor
local found = {}

local function Wanted()
    local q = win.search:GetText()
    if not q or #q < 2 or not I.Ready() then return nil end
    return lower(q) .. "\n" .. I.Serial() .. "\n" .. Sc.Epoch(), lower(q)
end

local function FindHits(s)
    local wanted, any, q = {}, false, s.q
    local hits, at, n = {}, {}, 0
    I.EachItem(function(id, it)
        if it.n and lower(it.n):find(q, 1, true) then wanted[id], any = true, true end
        n = n + 1
        if n % 20 == 0 then D.Step() end
    end)
    I.EachMob(function(npc, m)
        local named, drops = m.n and lower(m.n):find(q, 1, true) ~= nil, nil
        if any then
            I.EachDrop(m, function(v)
                if wanted[floor(v / 65536)] then drops = drops or {}; drops[#drops + 1] = v end
            end)
        end
        if named or drops then
            local h = { npc = npc, m = m, named = named, drops = drops }
            hits[#hits + 1], at[npc] = h, h
        end
        n = n + 1
        if n % 5 == 0 then D.Step() end
    end)
    local todo = {}
    for i, h in ipairs(hits) do todo[i], h.waits = h, true end
    s.any, s.at, s.todo, s.hits = any, at, todo, hits
end

local function MakeEntry(h)
    Sc.Warm(h.npc)
    for _, v in ipairs(h.drops or {}) do Pr.Get(floor(v / 65536)); D.Step() end
    h.waits = nil
    local res = Sc.Mob(h.npc)
    if h.named and res then h.it = { res = res, named = true }
    elseif h.drops then
        local match = {}
        for i, v in ipairs(h.drops) do match[i] = Sc.Drop(v) end
        h.it = { res = res or Plain(h.npc, h.m), match = match }
    else h.it = nil end
end

-- Everything that is still to do for this search
local function Search(s)
    if not s.hits then FindHits(s) end
    repeat
        local todo = s.todo
        while todo[1] do
            s.left = #todo / #s.hits
            MakeEntry(table.remove(todo))
            D.Step()
        end
        local list, named = {}, false
        for _, h in ipairs(s.hits) do
            if h.it then list[#list + 1] = h.it; named = named or h.it.named end
        end
        local byItem = not named and s.any
        local key, high = SearchSort(byItem)
        s.sort = key .. tostring(high)
        for _, it in ipairs(list) do it.drop = ShownDrop(it, key); D.Step() end
        sortBy(list, sortOf(MOB_SORTS, key)[5], high, mobTie)
        s.list, s.byItem = list, byItem
    until not s.todo[1]                  -- details of items came in meanwhile
    return s
end

local starting = false
local function Found(s)
    if s ~= find then return end
    s.done = true
    found, foundByItem, foundFor = s.list, s.byItem, s.want
    if current == "search" and not starting then B.Refresh() end
end

-- Is the list for what is in the field still being made?
local function Searching() return find ~= nil and find.want ~= foundFor end

-- Starts or goes on with the search in the field when its list is not up to date
local function UpdateSearch()
    if starting then return end
    local want, q = Wanted()
    if not want then
        D.StopJob("search")
        find, found, foundByItem, foundFor = nil, {}, false, nil
        return
    end
    if not find or find.want ~= want then
        find = { want = want, q = q }
    elseif not find.done then
        if D.Busy("search") then return end
    elseif not find.todo[1] then
        local key, high = SearchSort(find.byItem)
        if find.sort == key .. tostring(high) then return end
    end
    find.done = nil
    -- a small search is done at once, and drawn by who asked
    starting = true
    local s = find
    D.Job("search", function() return Search(s) end, Found)
    starting = false
end

local function BuildItems()
    local tab, list = current, {}
    if tab == "zone" then
        for _, res in ipairs((Dt.ZoneResults())) do list[#list + 1] = { res = res } end
    elseif tab == "nearby" then
        for _, res in ipairs(Dt.Nearby()) do list[#list + 1] = { res = res } end
    elseif tab == "follow" then
        for _, e in ipairs(Fo.List()) do
            list[#list + 1] = { res = Sc.ForName(e.name) or Dt.Stub(e.name) }
        end
    else
        UpdateSearch()
        items = found
        return
    end
    local key, high = MobSort()
    for _, it in ipairs(list) do it.drop = ShownDrop(it, key) end
    sortBy(list, sortOf(MOB_SORTS, key)[5], high, mobTie)
    items = list
end

-- The picked mob's drops in the order you chose, with the item you searched for
local function SortedDrops()
    local list, has = {}, {}
    local function add(d)
        local key = d.skin and -d.id or d.id        -- leather can drop and be skinned
        if has[key] then return end
        has[key] = true
        local _, name = F.ItemName(d.id)
        d.name = name
        list[#list + 1] = d
    end
    for _, d in ipairs(selected.drops) do add(d) end
    for _, d in ipairs(selectedMatch or {}) do add(Sc.Drop(I.Pack(d.id, floor(d.p * 10000 + 0.5), d.trust))) end
    local P = D.P.browser
    if selected.coin then
        list[#list + 1] = { id = 0, coin = true, name = "Coin", p = 1, q = 1, trust = S.TRUST_FOREVER, price = selected.coin, value = selected.coin, ev = selected.coin }
    end
    sortBy(list, sortOf(DROP_SORTS, P.dropSort)[5], P.dropDesc, dropTie)
    return list
end

-- The button that picks one of the ways to sort. get() -> key, high; set(key, high)
local function SortButton(parent, sorts, get, set)
    local b = T.Drop(parent, 28, function()
        local out, key, high = {}, get()
        for _, s in ipairs(sorts) do
            local on, low = s[1] == key, s[6] or false
            if D.Steady() or not s[7] then out[#out + 1] = {
                label = s[2], on = on, note = on and (high ~= low and s[3] or s[4]) or nil,
                click = function()
                    if on then set(s[1], not high) else set(s[1], not low) end
                    B.Refresh()
                end,
            } end
        end
        return out
    end)
    function b:Refresh() self:SetLabel("Sort: " .. sortOf(sorts, (get()))[2]) end
    T.Tip(b, function(_, t) t:AddLine("Pick the same one again to turn the order around.", 1, 1, 1, true) end)
    return b
end

-------------------------------------------------------------------------------
--  Rows
-------------------------------------------------------------------------------
-- The accent behind a chosen row
local function wash(r)
    r.wash = T.Fill(r, "BACKGROUND", "accent", 1, 0)
    r.wash:SetPoint("TOPLEFT", 3, -2); r.wash:SetPoint("BOTTOMRIGHT", -3, 2)
    r.mark = T.Fill(r, "ARTWORK", "accent", 1)
    r.mark:SetPoint("TOPLEFT", 3, -2); r.mark:SetPoint("BOTTOMLEFT", 3, 2)
    r.mark:SetWidth(2)
    T.OnAccent(function(cr, cg, cb)
        T.Gradient(r.wash, "HORIZONTAL", { cr, cg, cb }, 0.16, { cr, cg, cb }, 0)
        r.mark:SetVertexColor(cr, cg, cb, 1)
    end)
end

-- Name and second line on the left, gold and a small line on the right
local function twoLines(r, icon, y1, y2, left, right)
    r.inset = left
    r.icon = T.Icon(r, icon)
    r.icon:SetPoint("LEFT", 14, 0)
    r.gold = T.Text(r, "strong", "gold", "RIGHT")
    r.gold:SetPoint("TOPRIGHT", -14, y1)
    r.note = T.Text(r, "cap", "faint", "RIGHT")
    r.note:SetPoint("TOPRIGHT", -14, y2)
    r.name = T.Text(r, "strong")
    r.name:SetPoint("TOPLEFT", left, y1)
    r.name:SetPoint("TOPRIGHT", -78, y1)
    r.sub = T.Text(r, "sub", "dim")
    r.sub:SetPoint("TOPLEFT", left, y2 + 1)
    r.sub:SetPoint("TOPRIGHT", -right, y2 + 1)
end

local function MobRow(parent)
    local r = CreateFrame("Button", nil, parent)
    wash(r)
    twoLines(r, 34, -10, -29, 60, 88)
    T.Hover(r)
    T.Full(r, false, { r.name, r.sub })
    r:SetScript("OnClick", function(self)
        if self.item then B.Select(self.item.res, self.item.match) end
    end)
    return r
end

local function MobRowUpdate(r, it)
    r.item = it
    local res, best = it.res, it.drop
    local on = selected ~= nil and selected.npc == res.npc and selected.name == res.name
    r.wash:SetShown(on); r.mark:SetShown(on)
    r.icon:SetTexture(best and F.IconFile(best.id) or F.GEM)
    r.name:SetText((Fo.Is(res.name) and (Fo.Icon(14) .. " ") or "") .. res.name)
    local level = B.LevelText(res)
    r.sub:SetText((level ~= "" and (T.Color("muted", level) .. "  ") or "") .. (best and F.ItemName(best.id) or res.coin and "Only coin" or "No valuable drops"))
    -- the numbers it is sorted by
    local key = MobSort()
    if key == "price" then r.gold:SetText(best and T.Money(best.value) or "")
    elseif res.hour then r.gold:SetText(res.hour > 0 and T.Money(res.hour) or "")
    else r.gold:SetText(res.value > 0 and T.Money(res.value) or "") end
    local chance = res.anyP
    if best and (it.match or key == "price") then chance = best.p end
    if key == "speed" and best then r.note:SetText(lower(Pr.TIER_LABEL[best.tier or "unknown"] or "vendor price"))
    elseif res.hour and res.hour > 0 and not it.match and key ~= "price" and key ~= "chance" then r.note:SetText(T.Money(res.value) .. " a kill")
    else r.note:SetText(chance > 0 and (it.match and D.Chance or D.OneIn)(chance) or best and "rate unknown" or "") end
    -- the list moved under the mouse
    if GameTooltip:GetOwner() == r then T.ShowFull(r, false, { r.name, r.sub }) end
end

local TRUST = { [2] = "seen on Forever", [1] = "estimate" }

local function DropRow(parent)
    local r = CreateFrame("Button", nil, parent)
    twoLines(r, 28, -7, -25, 54, 100)
    T.Hover(r)
    r:SetScript("OnClick", function(self)
        if self.drop and not self.drop.coin and IsModifiedClick("CHATLINK") then
            local link = F.Link(self.drop.id)
            -- Forever has the first one, older clients the second
            local insert = ChatFrameUtil and ChatFrameUtil.InsertLink or ChatEdit_InsertLink
            if not link then D.Print("the game has not loaded this item yet. Try again in a moment.")
            elseif not insert then D.Print("this client has no way to link items from an addon.")
            else insert(link) end
        end
    end)
    r:HookScript("OnEnter", function(self)
        local d = self.drop
        if not d then return end
        if d.coin then T.ShowFull(self, false, { self.name, self.sub }) return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GameTooltip.SetItemByID then GameTooltip:SetItemByID(d.id) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(T.Color("accent", "Dropsy"))
        local function line(l, v) GameTooltip:AddDoubleLine(T.Color("dim", l), v, 1, 1, 1, 1, 1, 1) end
        line("Chance", d.p > 0 and (D.Chance(d.p) .. "  (" .. D.OneIn(d.p) .. ")") or "unknown")
        line("Rate", F.TRUST_LABEL[d.trust or 1])
        line("Price", D.Money(d.price) .. T.Color("muted", "  " .. (Pr.TAG_LABEL[d.tag or ""] or "")))
        if d.tier ~= "vendor" then
            line("Sells", Pr.TIER_LABEL[d.tier or "unknown"])
            if d.perDay then line("Sold per day (region)", format("%.1f", d.perDay)) end
            if d.rate then line("Sale rate", format("%d%%", floor(d.rate * 100 + 0.5))) end
            line("Counted at", D.Money(d.value) .. T.Color("muted", format("  (x%.2f)", (d.value or 0) / math.max(1, d.price or 1))))
        end
        line("Worth per kill", D.Money(d.ev))
        GameTooltip:AddLine(T.Color("muted", "Shift-click: link in chat"))
        GameTooltip:Show()
    end)
    r:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

local function DropRowUpdate(r, d)
    r.drop = d
    if d.coin then
        r.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
        r.name:SetText(d.name)
        r.sub:SetText("Average per kill, seen on Forever")
        r.gold:SetText(T.Money(d.value))
        r.note:SetText("")
        return
    end
    r.icon:SetTexture(F.IconFile(d.id))
    r.name:SetText(F.ItemName(d.id) .. (d.jackpot and T.Color("jackpot", " !") or ""))
    r.sub:SetText(d.p > 0 and (D.Chance(d.p) .. ", " .. (d.skin and "from skinning" or TRUST[d.trust or 1] or "estimate")) or "Drops here, rate unknown")
    r.gold:SetText(T.Money(d.value))
    r.note:SetText(d.tier == "vendor" and "vendor price" or (F.Speed(d) .. " " .. lower(Pr.TIER_LABEL[d.tier or "unknown"])))
end

-------------------------------------------------------------------------------
--  The picked mob
-------------------------------------------------------------------------------
local function ZonesText(m)
    if not m then return nil end
    if m.i then return F.InstanceName(m.i) or "Dungeon" end
    local names, seen = {}, {}
    for _, map in ipairs(m.m or {}) do
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
        if info and info.name and not seen[info.name] then
            seen[info.name] = true
            names[#names + 1] = info.name
            if #names >= 3 then break end
        end
    end
    return #names > 0 and table.concat(names, ", ") or nil
end

function B.RefreshDetail()
    if not win then return end
    local d, res = page.detail, selected
    d.none:SetShown(res == nil)
    d.top:SetShown(res ~= nil); d.list:SetShown(res ~= nil); d.head:SetShown(res ~= nil); d.count:SetShown(res ~= nil); d.sort:SetShown(res ~= nil)
    if not res then return end
    d.name:SetText(res.name)
    local parts, level = {}, B.LevelText(res)
    if level ~= "" then parts[1] = (res.l1 and "Level " or "") .. level end
    parts[#parts + 1] = ZonesText(I.Mob(res.npc))
    local variants = I.ByName(res.name)
    if variants and #variants > 1 then parts[#parts + 1] = #variants .. " kinds" end
    d.sub:SetText(table.concat(parts, ", "))
    local known = res.value > 0
    d.kill.value:SetText(known and T.Money(res.value) or "Unknown")
    -- Sweat: gold per hour in the place of the jackpot; Mixed: of the chance
    local mode = D.P.mode
    d.any.value:SetText(mode == "mixed" and T.Money(res.hour or 0) or known and (mode == "sweat" and D.Chance or D.OneIn)(res.anyP) or "Unknown")
    d.any.caption:SetText(mode == "mixed" and "per hour" or "any drop")
    T.Tint(d.any.value, mode == "mixed" and known and "gold" or "text")
    d.best.caption:SetText(mode == "sweat" and "per hour" or "jackpot")
    d.head:SetText(mode == "luxury" and "Valuable drops" or mode == "sweat" and "Steady drops" or "Drops")
    if mode == "sweat" then d.best.value:SetText(known and T.Money(res.hour or 0) or "Unknown")
    else d.best.value:SetText(res.jackpot and T.Money(res.jackpot.value) or "None") end
    T.Tint(d.kill.value, known and "gold" or "dim")
    T.Tint(d.best.value, (mode == "sweat" and known or mode ~= "sweat" and res.jackpot) and "gold" or "dim")
    local drops = SortedDrops()
    d.count:SetText(#drops > 0 and #drops or "")
    d.sort:Refresh()
    d.list:SetItems(drops)
    d.noDrops:SetShown(#drops == 0)
    d.way:SetEnabled(res.npc > 0)
    d.follow:SetLabel(Fo.Is(res.name) and "Unfollow" or "Follow")
end

-- match: the drops that were searched for
function B.Select(res, match)
    selected, selectedMatch = res, match
    if not win then return end
    page.detail.list.offset = 0
    page.list:Refresh()
    B.RefreshDetail()
end

-------------------------------------------------------------------------------
--  Waypoint to the nearest known spawn (TomTom, else the map's own pin)
-------------------------------------------------------------------------------
-- uiMap, 0..1, 0..1 -> continent, x, y in yards | nil
local function World(map, x, y)
    if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if not ok or not continent or not pos then return nil end
    return continent, pos:GetXY()
end

-- The nearest spawn. Compared in this order: on this continent by its distance,
-- on this map without a known distance, anywhere else (the first one listed).
-- -> spawn | nil, true when it really is the nearest
local function Nearest(spawns)
    local here = C_Map.GetBestMapForUnit("player")
    local pos = here and C_Map.GetPlayerMapPosition(here, "player")
    local px, py
    if pos then px, py = pos:GetXY() end
    local continent, wx, wy
    if px then continent, wx, wy = World(here, px, py) end
    local best, bestTier, bestD
    for _, sp in ipairs(spawns) do
        if type(sp.map) == "number" and type(sp.x) == "number" and type(sp.y) == "number" then
            local tier, d = 3, 0
            local c, sx, sy
            if continent then c, sx, sy = World(sp.map, sp.x / 100, sp.y / 100) end
            if c and c == continent then
                tier, d = 1, (sx - wx) ^ 2 + (sy - wy) ^ 2
            elseif sp.map == here and px and not continent then
                tier, d = 1, (sp.x / 100 - px) ^ 2 + (sp.y / 100 - py) ^ 2
            elseif sp.map == here then
                tier = 2
            end
            if not best or tier < bestTier or (tier == bestTier and d < bestD) then best, bestTier, bestD = sp, tier, d end
        end
    end
    return best, bestTier == 1
end

-- -> true when a waypoint was really set
local function SetPin(map, x, y, title)
    if TomTom and TomTom.AddWaypoint then
        local ok, uid = pcall(TomTom.AddWaypoint, TomTom, map, x, y, { title = title, from = "Dropsy", persistent = false })
        if ok and uid then return true end
    end
    if not (C_Map.SetUserWaypoint and UiMapPoint) then return false end
    if C_Map.CanSetUserWaypointOnMap then
        local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, map)
        if ok and not can then return false end
    end
    if not pcall(function() C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, x, y)) end) then return false end
    if C_Map.HasUserWaypoint then
        local ok, has = pcall(C_Map.HasUserWaypoint)
        if ok and not has then return false end
        -- an older pin that was there before is not this one
        local ok2, point = pcall(C_Map.GetUserWaypoint)
        if ok2 and type(point) == "table" and point.uiMapID and point.uiMapID ~= map then return false end
    end
    -- the arrow on screen; refused on maps that hide the player's position
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
    return true
end

local function Waypoint(res)
    if not res or res.npc <= 0 then return end
    if not S.Codex.Installed() then D.Print("spawn points need Polestar's Codex.") return end
    if InCombatLockdown() then D.Print("waypoints are set after combat.") return end
    if not S.Codex.Load() then D.Print("Polestar's Codex could not be loaded, so there are no spawn points.") return end
    local ok, rec = pcall(S.Codex.API().Npc, res.npc)
    local best, near = nil, false
    if ok and type(rec) == "table" and type(rec.spawns) == "table" then best, near = Nearest(rec.spawns) end
    if not best then D.Print("no spawn points known for %s.", res.name) return end
    local info = C_Map.GetMapInfo(best.map)
    local place = format("%.1f, %.1f%s", best.x, best.y, info and info.name and (" (" .. info.name .. ")") or "")
    if SetPin(best.map, best.x / 100, best.y / 100, "Dropsy: " .. res.name) then
        D.Print("waypoint: %s at %s%s", res.name, place, near and "" or ", one of its places")
    else
        D.Print("no waypoint could be set on that map. %s is at %s.", res.name, place)
    end
end
B.Waypoint = Waypoint

-------------------------------------------------------------------------------
--  Building the pages
-------------------------------------------------------------------------------
local function fact(parent, x, caption)
    local f = { value = T.Text(parent, "strong"), caption = T.Text(parent, "cap", "faint") }
    f.value:SetPoint("TOPLEFT", x, -72); f.value:SetWidth(98)
    f.caption:SetPoint("TOPLEFT", x, -90)
    f.caption:SetText(caption)
    return f
end

-- A glyph (nil: the gem), a short title and what to do
local function emptyState(parent, glyph, width)
    local e = CreateFrame("Frame", nil, parent)
    e:SetSize(width, 120)
    e:SetPoint("CENTER", 0, 4)
    if glyph then
        e.glyph = T.Glyph(e, glyph, 32, "line")
    else                             -- Dropsy's own gem
        e.glyph = T.Art(e, "Gem", 40, 40)
    end
    e.glyph:SetPoint("TOP")
    e.head = T.Text(e, "head", "text", "CENTER")
    e.head:SetPoint("TOP", 0, -44)
    e.line = T.Wrap(T.Text(e, "sub", "dim", "CENTER"), width, 4)
    e.line:SetPoint("TOP", 0, -66)
    return e
end

local function BuildList(f)
    page.sort = SortButton(f, MOB_SORTS, MobSort, SetMobSort)
    page.sort:SetPoint("TOPLEFT")
    page.count = T.Text(f, "sub", "faint", "RIGHT")
    page.count:SetPoint("TOPLEFT", LIST_W - 82, -7)
    page.count:SetWidth(80)
    page.list = T.List(f, 54, MobRow, MobRowUpdate)
    page.list:SetPoint("TOPLEFT", 0, -38)
    page.list:SetPoint("BOTTOMLEFT")
    page.list:SetWidth(LIST_W)
    page.empty = emptyState(page.list, "inbox", 270)

    local d = CreateFrame("Frame", nil, f)
    d:SetPoint("TOPRIGHT"); d:SetPoint("BOTTOMRIGHT")
    d:SetWidth(DETAIL_W)
    page.detail = d
    d.none = T.Card(d)
    d.none:SetAllPoints()
    local e = emptyState(d.none, nil, 270)
    e.head:SetText("Pick a mob")
    e.line:SetText("Its valuable drops show up here, with their chance, price and how fast they sell.")

    d.top = T.Card(d)
    d.top:SetPoint("TOPLEFT"); d.top:SetPoint("TOPRIGHT")
    d.top:SetHeight(164)
    d.name = T.Text(d.top, "title")
    d.name:SetPoint("TOPLEFT", 16, -13); d.name:SetPoint("TOPRIGHT", -14, -13)
    d.sub = T.Text(d.top, "sub", "dim")
    d.sub:SetPoint("TOPLEFT", 16, -42); d.sub:SetPoint("TOPRIGHT", -14, -42)
    T.Full(d.top, true, { d.name, d.sub })
    d.kill = fact(d.top, 16, "per kill")
    d.any = fact(d.top, 120, "any drop")
    d.best = fact(d.top, 224, "jackpot")
    d.way = T.Button(d.top, "Set waypoint", nil, 30, function() Waypoint(selected) end, "gold", "pin")
    d.way:SetPoint("BOTTOMLEFT", 16, 14)
    d.follow = T.Button(d.top, "Follow", 92, 30, function()
        if selected then Fo.Toggle(selected.name) end
    end)
    d.follow:SetPoint("LEFT", d.way, "RIGHT", 6, 0)
    T.Tip(d.follow, function(_, t)
        t:AddLine("A followed mob gets a circle on its nameplate and alerts you whenever it shows up.", 1, 1, 1, true)
    end)
    d.track = T.IconButton(d.top, "route", 30, function() D.Fire("TRACKER_OPEN") end,
        "Show followed mobs in Polestar. Its arrow leads to each one, nearest first.")
    d.track:SetPoint("BOTTOMRIGHT", -12, 14)
    d.track:SetShown(D.Tracker.Available())

    d.head = T.Text(d, "head")
    d.head:SetPoint("TOPLEFT", 2, -184)
    d.head:SetText("Valuable drops")
    d.count = T.Text(d, "sub", "faint")
    d.count:SetPoint("LEFT", d.head, "RIGHT", 8, 0)
    d.sort = SortButton(d, DROP_SORTS, function() return D.P.browser.dropSort, D.P.browser.dropDesc end, function(key, high)
        D.P.browser.dropSort, D.P.browser.dropDesc = key, high
        d.list.offset = 0
    end)
    d.sort:SetPoint("TOPRIGHT", 0, -176)
    d.list = T.List(d, 46, DropRow, DropRowUpdate)
    d.list:SetPoint("TOPLEFT", 0, -211)
    d.list:SetPoint("BOTTOMRIGHT")
    d.noDrops = T.Text(d.list, "sub", "dim", "CENTER")
    d.noDrops:SetPoint("CENTER")
    d.noDrops:SetText("Nothing valuable is known to drop.")
end

local PAGES = {
    { "zone", "This zone", "zone" },
    { "nearby", "Nearby", "nearby" },
    { "follow", "Following", "follow" },
    { "search", "Search", "search" },
    { "settings", "Settings", "gear" },
}

local function navButton(parent, d, y)
    local b = CreateFrame("Button", nil, parent)
    b:SetPoint("TOPLEFT", 1, y); b:SetPoint("TOPRIGHT", -1, y)
    b:SetHeight(40)
    b.wash = T.Fill(b, "BACKGROUND", "accent", 1, 1)
    b.wash:SetAllPoints()
    b.bar = T.Fill(b, "ARTWORK", "accent", 1)
    b.bar:SetPoint("TOPLEFT"); b.bar:SetPoint("BOTTOMLEFT")
    b.bar:SetWidth(3)
    b.glyph = T.Glyph(b, d[3], 18, "dim")
    b.glyph:SetPoint("LEFT", 22, 0)
    b.text = T.Text(b, "body", "dim")
    b.text:SetPoint("LEFT", 52, 0)
    b.text:SetText(d[2])
    b.badge = T.Text(b, "strong", "text", "RIGHT")
    b.badge:SetPoint("RIGHT", -18, 0)
    T.Hover(b)
    function b:Paint()
        local on = current == d[1]
        self.wash:SetShown(on); self.bar:SetShown(on)
        T.Tint(self.text, on and "text" or "dim")
        if on then self.glyph:SetVertexColor(T.GetAccent()) else T.Tint(self.glyph, "dim") end
    end
    T.OnAccent(function(r, g, bb)
        T.Gradient(b.wash, "HORIZONTAL", { r, g, bb }, 0.20, { r, g, bb }, 0)
        b.bar:SetVertexColor(r, g, bb, 1)
        b:Paint()
    end)
    b:SetScript("OnClick", function()
        B.Show(d[1])
        if d[1] == "search" then win.search:SetFocus() end
    end)
    return b
end

local function BuildSide()
    local f = CreateFrame("Frame", nil, win.body)
    f:SetPoint("TOPLEFT"); f:SetPoint("BOTTOMLEFT")
    f:SetWidth(SIDE)
    T.Fill(f, "BACKGROUND", "side", 0.62, -2):SetAllPoints()
    local line = T.Fill(f, "BORDER", "line", 0.28)
    line:SetWidth(1)
    line:SetPoint("TOPRIGHT"); line:SetPoint("BOTTOMRIGHT")
    -- Dropsy's own icon, and its name the way the addon list shows it
    local logo = T.Art(f, "Icon", 34, 34)
    logo:SetPoint("TOPLEFT", 18, -22)
    local word = T.Text(f, "title")
    word:SetPoint("LEFT", logo, "RIGHT", 11, 0)
    word:SetText("|cffffd100Drop|rsy")
    side.nav = {}
    for i, d in ipairs(PAGES) do side.nav[d[1]] = navButton(f, d, -HEAD - 14 - (i - 1) * 42) end

    local what = T.Text(f, "sub", "faint")
    what:SetPoint("BOTTOMLEFT", 20, 142)
    what:SetText("Mode")
    side.mode = T.Choice(f, { { "luxury", "Luxury" }, { "sweat", "Sweat" }, { "mixed", "Mixed" } }, 53,
        function() return D.P.mode end, D.SetMode)
    side.mode:SetPoint("BOTTOMLEFT", 10, 106)
    for i, text in ipairs({ "Rare drops worth a lot, however seldom they fall.",
        "Drops that fall all the time, vendor trash and coin. Sorted by gold per hour.",
        "Both: the big drops and the steady gold." }) do
        T.Tip(side.mode.cells[i], function(_, t) t:AddLine(text, 1, 1, 1, true) end)
    end

    local rule = T.Line(f, 0.22)
    rule:SetPoint("BOTTOMLEFT", 16, 92); rule:SetPoint("BOTTOMRIGHT", -16, 92)
    side.state = T.Text(f, "strong")
    side.state:SetPoint("BOTTOMLEFT", 20, 62)
    side.switch = T.Switch(f, function() return D.P.alerts.enabled end, function(v)
        D.P.alerts.enabled = v
        D.Fire("OPTIONS_CHANGED")
    end)
    side.switch:SetPoint("BOTTOMRIGHT", -18, 59)
    T.Tip(side.switch, function(_, t) t:AddLine("Alerts for jackpot mobs, rare spawns and mobs you follow.", 1, 1, 1, true) end)
    local l = T.Text(f, "sub", "faint")
    l:SetPoint("BOTTOMLEFT", 20, 28)
    side.bestLabel = l
    side.best = T.Text(f, "strong", "gold", "RIGHT")
    side.best:SetPoint("BOTTOMRIGHT", -18, 28)
end

local function count(n) return n > 0 and n or "" end

local function RefreshSide()
    side.nav.nearby.badge:SetText(count(#Dt.Nearby()))
    side.nav.follow.badge:SetText(count(Fo.Count()))
    side.state:SetText(D.P.alerts.enabled and "Alerts on" or "Alerts off")
    T.Tint(side.state, D.P.alerts.enabled and "text" or "dim")
    side.switch:Refresh()
    side.mode:Refresh()
    local best = Dt.ZoneResults()[1]
    side.bestLabel:SetText(D.Steady() and "Per hour" or "Best here")
    side.best:SetText(best and best.value > 0 and T.Money(best.hour or best.value) or T.Color("muted", B.Loading() and "loading" or "nothing"))
end

-- The first seconds after login: nothing was looked up yet. In a fight at login
-- it lasts until the fight is over.
function B.Loading()
    local st = I.State()
    if st == "nosource" or st == "error" and not I.Ready() then return false end
    local _, zone = Dt.ZoneResults()
    return not I.Ready() or zone == nil
end

-- One line under the title: what the page is for, or what is in the way
local function RefreshSub()
    local st, prog = I.State()
    local text
    if current == "settings" then text = "Changes are saved right away."
    elseif st == "building" then text = format("Reading the drop data, %d%% done.", floor((prog or 0) * 100))
    elseif current ~= "follow" and B.Loading() then text = "Loading the drop data."
    elseif st == "nosource" then text = "No drop data installed yet."
    elseif st == "error" then text = T.Color("red", "The drop data could not be read. Type /dropsy rebuild.")
    elseif current == "nearby" then text = "Worthwhile mobs on your screen right now."
    elseif current == "follow" then text = "Mobs you want to find again."
    elseif current == "search" and Searching() then text = format("Searching, %d%% done.", floor((1 - (find.left or 1)) * 100))
    elseif current == "search" then text = "Mobs by their name, or by what they drop."
    else
        local _, zone = Dt.ZoneResults()
        text = format("%s, %s worth farming.", zone or "Here", #items == 1 and "1 mob" or (#items .. " mobs"))
        if not Pr.HasTSM() then text = text .. " Vendor prices only, TSM is not loaded."
        elseif not Pr.HasRegionData() then text = text .. " TSM has no region data yet." end
    end
    win.sub:SetText(text)
end

local EMPTY = {
    zone = { "zone", "Nothing to farm here", "No mob in this zone drops something valuable with your settings." },
    nearby = { "nearby", "No worthwhile mobs in sight", "They show up here as soon as you can see their nameplates." },
    follow = { "follow", "You follow no mobs yet", "Click a mob's alert, press Follow on its page, or target it and type /dropsy follow." },
    search = { "search", "Search all drops", "Type at least two letters of a mob or an item." },
    searching = { "search", "Searching", "Looking up what every drop is worth." },
    miss = { "search", "Nothing found", "Try fewer letters, or check your settings for what counts as valuable." },
    loading = { "data", "Loading", "The drop data will be here in a moment." },
    building = { "data", "Reading the drop data", "This runs in the background and takes a moment after an update." },
    error = { "data", "The drop data could not be read", "Type /dropsy rebuild to try again." },
    nosource = { "data", "No drop data yet", "Install ForeverDB from CurseForge, then type /reload. Keep Polestar for zones and waypoints." },
}

local function RefreshList()
    BuildItems()
    page.sort:Refresh()
    page.count:SetText(#items > 0 and (#items == 1 and "1 mob" or #items .. " mobs") or "")
    page.list:SetItems(items)
    local st = I.State()
    local e = #items == 0 and ((st ~= "error" or not I.Ready()) and EMPTY[st] or current ~= "follow" and B.Loading() and EMPTY.loading or current == "search" and #win.search:GetText() >= 2 and (Searching() and EMPTY.searching or EMPTY.miss) or EMPTY[current])
    page.empty:SetShown(e and true or false)
    if e then
        page.empty.glyph:SetGlyph(e[1])
        page.empty.head:SetText(e[2])
        page.empty.line:SetText(e[3])
    end
    if selected then selected = Sc.Mob(selected.npc) or selected end
    B.RefreshDetail()
end

function B.Refresh()
    if not (win and current and win:IsShown()) then return end
    if current == "settings" then D.Options.Refresh() else RefreshList() end
    RefreshSide()
    RefreshSub()
end

function B.Show(name)
    local moved = current ~= name
    current = name
    if name ~= "settings" then D.P.browser.tab = name end
    win.lists:SetShown(name ~= "settings")
    win.settings:SetShown(name == "settings")
    win.search:SetShown(name ~= "settings")
    for _, d in ipairs(PAGES) do
        side.nav[d[1]]:Paint()
        if d[1] == name then win.title:SetText(d[2]) end
    end
    if moved then
        page.list.offset = 0
        local f = name == "settings" and win.settings or win.lists
        T.Move("page", 0.16, function(a) f:SetAlpha(a) end)
    end
    B.Refresh()
end

local function Build()
    if win then return end
    win = T.Window({ name = "Dropsy_Browser", width = W, height = H, store = D.P.browser, defY = 40, escape = true })
    BuildSide()
    local head = CreateFrame("Frame", nil, win.body)
    head:SetPoint("TOPLEFT", SIDE, 0); head:SetPoint("TOPRIGHT")
    head:SetHeight(HEAD)
    win.title = T.Text(head, "title")
    win.title:SetPoint("TOPLEFT", PAD, -17)
    win.sub = T.Text(head, "sub", "dim")
    win.sub:SetPoint("TOPLEFT", PAD, -46)
    win.sub:SetPoint("TOPRIGHT", -290, -46)
    local over = CreateFrame("Frame", nil, head)
    over:SetAllPoints(win.sub)
    T.Full(over, true, { win.title, win.sub })
    local line = T.Line(head, 0.34)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
    T.Glow(head, line, 300, 120)
    win.close = T.IconButton(head, "close", 30, function() win:Hide() end, nil, "red")
    win.close:SetPoint("TOPRIGHT", -16, -20)
    win.search = T.Field(head, 216, 30, "Search mobs or items", nil, "Dropsy_BrowserSearch")
    win.search:SetPoint("RIGHT", win.close, "LEFT", -8, 0)
    win.search:HookScript("OnTextChanged", function(self, user)
        if not user then return end
        -- an item-name search walks every drop: wait until typing pauses
        win.serial = (win.serial or 0) + 1
        local serial = win.serial
        C_Timer.After(0.25, function()
            if serial ~= win.serial then return end
            if #self:GetText() >= 2 and current ~= "search" then B.Show("search") else B.Refresh() end
        end)
    end)
    for _, key in ipairs({ "lists", "settings" }) do
        local f = CreateFrame("Frame", nil, win.body)
        f:SetPoint("TOPLEFT", SIDE + PAD, -HEAD - 20)
        f:SetPoint("BOTTOMRIGHT", -PAD, PAD)
        win[key] = f
    end
    BuildList(win.lists)
    D.Options.Build(win.settings, INNER)
    win:SetScript("OnShow", function() B.Refresh() end)
    -- live progress while the index builds or a long search runs
    local acc = 0
    win:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        local busy = current == "search" and Searching()
        if acc < (busy and 0.2 or 1) then return end
        acc = 0
        if busy or I.State() == "building" then RefreshSub() end
    end)
    win:HookScript("OnHide", function()
        if find and not find.done then D.StopJob("search"); find = nil end
    end)
end

-- name: a page; nil: the last list page
function B.Open(name)
    Build()
    name = name or D.P.browser.tab
    if not side.nav[name] then name = "zone" end
    win:Show()
    B.Show(name)
end

-- The page on screen, nil while the window is closed
function B.Page() return win and win:IsShown() and current or nil end
function B.Hide() if win then win:Hide() end end

function B.Toggle()
    if B.Page() then B.Hide() else B.Open() end
end

D.On("TOGGLE_BROWSER", B.Toggle)
D.On("BROWSER_SEARCH", function(text)
    Build()
    win.search:SetText(text or "")
    B.Open("search")
end)
D.On("BROWSER_TAB", B.Open)
D.On("BROWSER_SHOW_MOB", function(npc)
    B.Open()
    local res = Sc.Mob(npc)
    if res then B.Select(res) end
end)
for _, msg in ipairs({ "INDEX_READY", "INDEX_BUILDING", "CANDIDATES_READY", "OPTIONS_CHANGED", "LOOKS_CHANGED", "FOLLOW_CHANGED" }) do
    D.On(msg, function() B.Refresh() end)
end
-- The game has the details of some items now: only these mobs have another value
D.On("SCORES_CHANGED", function(npcs)
    local hit = selected ~= nil and npcs[selected.npc] or false
    if find and find.at then
        for npc in pairs(npcs) do
            local h = find.at[npc]
            if h then
                hit = true
                if not h.waits then h.waits = true; find.todo[#find.todo + 1] = h end
            end
        end
    end
    if hit and B.Page() and current ~= "settings" then B.Refresh() end
end)
-- Mobs come and go all the time: only their own page is drawn again for it
D.On("NEARBY_CHANGED", function()
    if B.Page() == "nearby" then B.Refresh() elseif B.Page() then RefreshSide() end
end)
