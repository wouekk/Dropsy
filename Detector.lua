-------------------------------------------------------------------------------
--  Dropsy / Detector.lua
--  The real-time part:
--    * candidates: this zone's (or instance's) worthwhile mobs, rebuilt on
--      every zone change. The secret-name tooltip and badges choose among them.
--    * nearby: readable hostile mobs on nameplates right now, best first. Plates
--      that are already up are looked at again when the index or the candidates
--      are ready.
--    * alerts: a jackpot mob, a rare spawn worth farming or a followed mob
--      appears - chat, sound and a popup with its best loot, throttled per
--      mob name. Alerts need a readable name:
--      Lua can't branch on a secret match, so in dungeons the badges show the
--      jackpot but no alert fires.
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local T, I, Sc, F, S, Fo = D.Theme, D.Index, D.Score, D.Fmt, D.Sources, D.Follow

local Dt = {}
D.Detector = Dt

local pairs, ipairs, type, tsort, time = pairs, ipairs, type, table.sort, time
local PlainString, PlainBool, NameKey = D.PlainString, D.PlainBool, D.NameKey

-- A hidden name is compared with every candidate (Secret.lua): the best ones only
local MAX_TIPS, MAX_BADGES = 150, 100
local tipCands, plateCands = {}, {}
local plateSig, looks = "", 0
local zoneList = {}          -- results for the browser's zone tab
local zoneLabel = nil        -- nil until this zone was looked at once
local nearby = {}            -- [unit] = { npc, name }
local watched = {}           -- [npc] = true: this zone's, the followed and the ones on plates

function Dt.TooltipCandidates() return tipCands end
-- also a text that changes whenever a badge chosen from them would look different
function Dt.PlateCandidates() return plateCands, plateSig end
function Dt.ZoneResults() return zoneList, zoneLabel end

-------------------------------------------------------------------------------
--  Current zone's mobs
-------------------------------------------------------------------------------
local ZONE_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3

function Dt.CurrentMobs()
    local out, seen = {}, {}
    local function add(list)
        if not list then return end
        for _, npc in ipairs(list) do
            if not seen[npc] then seen[npc] = true; out[#out + 1] = npc end
        end
    end
    local inInstance = IsInInstance()
    if inInstance then
        local name, _, _, _, _, _, _, instID = GetInstanceInfo()
        add(I.InstanceMobs(instID))
        return out, name or "Instance", true
    end
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local label
    local guard = 0
    while map and guard < 6 do
        guard = guard + 1
        add(I.MapMobs(map))
        local info = C_Map.GetMapInfo(map)
        if not info then break end
        if not label or info.mapType == ZONE_TYPE then label = info.name end
        if info.mapType and info.mapType <= (ZONE_TYPE - 1) then break end
        if info.mapType == ZONE_TYPE then break end
        map = info.parentMapID
    end
    return out, label or (GetZoneText and GetZoneText()) or "Zone", false
end

-- Works it out without touching what is in use: as a job it takes many frames
local function Collect()
    local tipCands, plateCands, zoneList, watched = {}, {}, {}, {}
    if not I.Ready() then return { tips = tipCands, plates = plateCands, zone = zoneList, watched = watched } end
    local P = D.P
    local list, label = Dt.CurrentMobs()
    local best = {}
    for _, npc in ipairs(list) do
        watched[npc] = true
        Sc.Warm(npc)
        local res = Sc.Mob(npc)
        if res and Sc.Worth(res, 0) then
            local cur = best[res.name]
            if not cur or res.value > cur.value then best[res.name] = res end
        end
    end
    for _, res in pairs(best) do zoneList[#zoneList + 1] = res end
    tsort(zoneList, function(a, b)
        if a.hour and b.hour and a.hour ~= b.hour then return a.hour > b.hour end
        if (a.jackpot ~= nil) ~= (b.jackpot ~= nil) and a.value == b.value then return a.jackpot ~= nil end
        return a.value > b.value
    end)
    -- followed mobs first, then jackpots, then by value
    local function add(res, followed, name)
        name = name or res.name
        D.Step()
        if #tipCands < MAX_TIPS then
            tipCands[#tipCands + 1] = { name = name, text = F.Block(res, P.tooltip.lines or 3) }
        end
        if followed or (#plateCands < MAX_BADGES and Sc.Badge(res)) then
            plateCands[#plateCands + 1] = { name = name, text = D.Plates.BadgeText(res, followed) }
        end
    end
    local done = {}
    for _, res in ipairs(zoneList) do
        if Fo.Is(res.name) then done[NameKey(res.name)] = true; add(res, true, Fo.Spelling(res.name)) end
    end
    -- followed mobs from anywhere: their circle works in dungeons and combat too
    for _, e in ipairs(Fo.List()) do
        for _, npc in ipairs(I.ByName(e.name) or {}) do watched[npc] = true; Sc.Warm(npc) end
        if not done[NameKey(e.name)] then
            local res = Sc.ForName(e.name)
            if res then add(res, true, e.name)
            else plateCands[#plateCands + 1] = { name = e.name, text = D.Plates.BadgeText(nil, true) } end
        end
    end
    for _, jackpot in ipairs({ true, false }) do
        for _, res in ipairs(zoneList) do
            if (res.jackpot ~= nil) == jackpot and not Fo.Is(res.name) then add(res, false) end
        end
    end
    local sig = { looks }
    for _, c in ipairs(plateCands) do sig[#sig + 1] = c.name; sig[#sig + 1] = c.text end
    return { tips = tipCands, plates = plateCands, zone = zoneList, watched = watched, label = label, sig = table.concat(sig, "\n") }
end

local function Publish(c)
    tipCands, plateCands, zoneList, watched = c.tips, c.plates, c.zone, c.watched
    if not c.label then return end              -- no index yet
    zoneLabel, plateSig = c.label, c.sig
    D.Fire("CANDIDATES_READY")
end

-- At once, in one go
function Dt.RebuildCandidates()
    D.StopJob("zone")
    Publish(Collect())
end

local pending = false
local function StartRebuild() D.Job("zone", Collect, Publish) end
local function Schedule()
    if pending then return end
    pending = true
    C_Timer.After(0.5, function()
        pending = false
        D.RunOutOfCombat(StartRebuild)
    end)
end
Dt.Schedule = Schedule

-------------------------------------------------------------------------------
--  Alerts
--  The popup is readable at a glance, no interaction needed:
--      [i]  (o) Scarlet Sorcerer                          x
--           34-35 elite, 1g 85s per kill, any drop 1 in 9
--      ------------------------------------------------
--      [i]  Pattern: Red Mageweave Vest    1 in 110     38g
--      [i]  Mageweave Cloth                     31%     35s
--      [i]  Staff of Jordan !             1 in 1250     45g
--           [ Follow ]  See all drops
--      ===== time left
--  A click anywhere on it follows / unfollows the mob (circle on its nameplate)
--  too, Shift-click opens its page, right-click closes. The time left stops
--  while the mouse is over it.
--  One at a time: the next alert waits until this one is closed or its time is
--  up, which goes faster while others wait ("2 more" at the bottom).
-------------------------------------------------------------------------------
local TOAST_W, ROW_H, LEFT = 408, 24, 68
local STAY, FADE = 11.5, 1.5
local QUICK = 6              -- seconds at most while others wait
local MAX_QUEUE, OLD = 5, 60 -- alerts that wait; one that waited this long is dropped
local toast
local queue = {}             -- { res, t = time it came, force }

local function ToastTitle()
    local follow = toast.name ~= nil and Fo.Is(toast.name)
    toast.circle:SetShown(follow)
    local x = follow and LEFT + 23 or LEFT
    toast.title:SetPoint("TOPLEFT", x, -15)
    toast.title:SetWidth(TOAST_W - x - 42)
    toast.follow:SetLabel(follow and "Unfollow" or "Follow")
    toast.follow:SetKind(follow and "plain" or "gold")
end

local function ToggleFollow()
    if toast.name then Fo.Toggle(toast.name) end
    ToastTitle()
    toast.left = STAY
end

local function OpenMob()
    if toast.npc and toast.npc ~= 0 then D.Fire("BROWSER_SHOW_MOB", toast.npc) else D.Fire("BROWSER_TAB", "follow") end
    toast:Hide()
end

local function QueueText()
    toast.waiting:SetText(#queue > 0 and #queue .. " more" or "")
end

-- Out of the queue without being shown
local function Forget(i)
    local e = table.remove(queue, i)
    D.Fire("ALERT_CLOSED", e.res.npc)
end

local Show
local function Next()
    if toast:IsShown() then return end
    local P = D.P.alerts
    while queue[1] do
        local e = queue[1]
        if GetTime() - e.t > OLD or not (e.force or P.enabled and P.toast) then
            Forget(1)
        else
            table.remove(queue, 1)
            Show(e.res)
            return
        end
    end
end

local function CreateToast()
    toast = T.Window({ name = "Dropsy_Toast", kind = "Button", width = TOAST_W, height = 120, store = D.P.toast,
        defPoint = "TOP", defY = -140, strata = "FULLSCREEN_DIALOG", corner = 22 })
    local body = toast.body
    toast.icon = T.Icon(body, 40)
    toast.icon:SetPoint("TOPLEFT", 16, -16)
    toast.circle = body:CreateTexture(nil, "ARTWORK")
    toast.circle:SetTexture(Fo.CIRCLE)
    toast.circle:SetSize(18, 18)
    toast.circle:SetPoint("TOPLEFT", LEFT, -14)
    toast.title = T.Text(body, "head")
    toast.sub = T.Text(body, "sub", "dim")
    toast.sub:SetPoint("TOPLEFT", LEFT, -37)
    toast.sub:SetWidth(TOAST_W - LEFT - 16)
    toast.close = T.IconButton(body, "close", 24, function() toast:Hide() end)
    toast.close:SetPoint("TOPRIGHT", -10, -10)
    toast.rule = T.Line(body, 0.22)
    toast.rule:SetPoint("TOPLEFT", 16, -66); toast.rule:SetPoint("TOPRIGHT", -16, -66)
    toast.rows = {}
    for i = 1, 6 do
        local r, y = {}, -72 - (i - 1) * ROW_H
        r.icon = T.Icon(body, 20)
        r.icon:SetPoint("TOPLEFT", 26, y - 2)
        r.name = T.Text(body, "sub")
        r.name:SetPoint("TOPLEFT", LEFT, y - 6)
        r.name:SetWidth(TOAST_W - LEFT - 150)
        r.chance = T.Text(body, "sub", "dim", "RIGHT")
        r.chance:SetPoint("TOPRIGHT", -84, y - 6)
        r.chance:SetWidth(64)
        r.price = T.Text(body, "strong", "gold", "RIGHT")
        r.price:SetPoint("TOPRIGHT", -16, y - 5)
        r.price:SetWidth(66)
        toast.rows[i] = r
    end
    local texts = { toast.title, toast.sub }
    for i, r in ipairs(toast.rows) do texts[i + 2] = r.name end
    T.Full(toast, false, texts)
    toast.follow = T.Button(body, "Follow", 92, 30, ToggleFollow, "gold")
    toast.follow:SetPoint("BOTTOMLEFT", LEFT, 14)
    toast.more = T.Button(body, "See all drops", nil, 30, OpenMob, "quiet")
    toast.more:SetPoint("LEFT", toast.follow, "RIGHT", 6, 0)
    toast.waiting = T.Text(body, "cap", "faint", "RIGHT")
    toast.waiting:SetPoint("BOTTOMRIGHT", -16, 23)
    -- the time left
    toast.time = T.Fill(body, "ARTWORK", "accent", 1)
    toast.time:SetHeight(2)
    toast.time:SetPoint("BOTTOMLEFT", 0, 0)
    T.OnAccent(function(r, g, b) toast.time:SetVertexColor(r, g, b, 0.9) end)

    toast:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    toast:SetScript("OnClick", function(self, button)
        if button == "RightButton" then self:Hide()
        elseif IsShiftKeyDown() then OpenMob()
        else ToggleFollow() end
    end)
    toast:SetScript("OnUpdate", function(self, dt)
        self.age = self.age + dt
        self.left = self:IsMouseOver() and STAY or (#queue > 0 and math.min(self.left, QUICK) or self.left) - dt
        if self.left <= 0 then self:Hide() return end
        self.time:SetWidth(math.max(1, self:GetWidth() * self.left / STAY))
        self:SetAlpha(math.min(1, self.age / 0.2, self.left / FADE))
    end)
    toast:HookScript("OnHide", function(self)
        if self:IsShown() then return end       -- only the whole screen was hidden
        D.Fire("ALERT_CLOSED", self.npc)
        C_Timer.After(0.2, Next)
    end)
end

function Show(res)
    toast.npc, toast.name = res.npc, res.name
    toast.title:SetText(res.name)
    local parts, level = {}, D.Browser.LevelText(res)
    if level ~= "" then parts[1] = level end
    if res.value and res.value > 0 then
        parts[#parts + 1] = T.Color("gold", T.Money(res.value)) .. " per kill"
        parts[#parts + 1] = "any drop " .. D.OneIn(res.anyP)
    else
        parts[#parts + 1] = res.drops and #res.drops > 0 and "Drop rates unknown" or res.coin and "Only coin" or "No valuable drops known"
    end
    toast.sub:SetText(table.concat(parts, ", "))
    local top = res.drops and Sc.Top(res, D.P.alerts.drops or 3) or {}
    local best = res.jackpot or top[1]
    toast.icon:SetTexture(best and F.IconFile(best.id) or F.GEM)
    for i, r in ipairs(toast.rows) do
        local d = top[i]
        if d then
            r.icon:SetTexture(F.IconFile(d.id))
            r.name:SetText(F.ItemName(d.id) .. (d.jackpot and T.Color("jackpot", " !") or ""))
            r.chance:SetText(d.p > 0 and D.Chance(d.p) or "rate ?")
            r.price:SetText(T.Money(d.value))
        end
        for _, part in pairs(r) do part:SetShown(d ~= nil) end
    end
    toast.rule:SetShown(#top > 0)
    toast.more:SetShown(#top > 0)
    toast:SetHeight(#top > 0 and 72 + #top * ROW_H + 56 or 116)
    ToastTitle()
    QueueText()
    toast.left, toast.age = STAY, 0
    toast:Show()
    toast:Raise()
end

-- Shows the alert now, or lets it wait for the ones before it
local function Toast(res, force)
    if not toast then CreateToast() end
    if not toast:IsShown() and not queue[1] then Show(res) return end
    if toast:IsShown() and toast.name == res.name then Show(res) return end     -- the same mob again
    for _, e in ipairs(queue) do
        if e.res.name == res.name then e.res, e.t, e.force = res, GetTime(), force; return end
    end
    queue[#queue + 1] = { res = res, t = GetTime(), force = force }
    if #queue > MAX_QUEUE then Forget(1) end
    if toast:IsShown() then QueueText() end
end
Dt.Toast = Toast

-- A followed mob without anything valuable still gets a (minimal) result
local function Stub(name)
    return { npc = 0, name = name, value = 0, raw = 0, anyP = 0, drops = {}, unknown = 0, rank = 0 }
end
Dt.Stub = Stub

function Dt.Alert(res, force)
    local P = D.P.alerts
    if not (P.enabled or force) or not res then return end
    local followed = Fo.Is(res.name) and P.followed
    local isRare = res.rank and (res.rank % 4) >= S.RARE
    local worthy = res.jackpot ~= nil or (isRare and Sc.Worth(res, P.rareMin))
    if not (worthy or followed or force) then return end
    local now = time()
    local key = NameKey(res.name)
    local last = D.db.alerted[key]
    local wait = followed and (P.followThrottle or 60) or (P.throttle or 300)
    if not force and last and now - last < wait then return end
    D.db.alerted[key] = now
    local d = res.jackpot or res.drops[1]
    if P.chat or force then
        local what = d and (F.Icon(d.id) .. " " .. F.ChatLink(d.id) .. (d.jackpot and T.Color("jackpot", " !") or "") .. " " .. D.Money(d.value) .. ", " .. (d.p > 0 and D.OneIn(d.p) or "rate unknown")) or "no valuable drops known"
        D.Print("%s%s%s nearby: %s", followed and (Fo.Icon(12) .. " ") or "", res.name, isRare and T.Color("jackpot", " (rare)") or "", what)
    end
    if P.sound or force then PlaySound((SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master") end
    if P.toast or force then Toast(res, force) end
end

-------------------------------------------------------------------------------
--  Nearby (readable nameplates)
-------------------------------------------------------------------------------
local nearbyDirty = false
local function NearbyChanged()
    if nearbyDirty then return end
    nearbyDirty = true
    C_Timer.After(0.3, function()
        nearbyDirty = false
        D.Fire("NEARBY_CHANGED")
    end)
end

-- Scored now, so prices and settings are always the present ones
function Dt.Nearby()
    local out, seen = {}, {}
    for _, e in pairs(nearby) do
        local key = e.npc ~= 0 and e.npc or NameKey(e.name)
        if not seen[key] then
            seen[key] = true
            local res = e.npc ~= 0 and Sc.Mob(e.npc) or nil
            local followed = Fo.Is(e.name)
            if followed and not res then res = Stub(e.name) end
            if res and (followed or Sc.Worth(res, 0)) then out[#out + 1] = res end
        end
    end
    tsort(out, function(a, b) return a.value > b.value end)
    return out
end

-- quiet: no alert
local function Seen(unit, quiet)
    if not I.Ready() then return end
    if PlainBool(UnitIsPlayer(unit)) then return end
    if PlainBool(UnitCanAttack("player", unit)) == false then return end
    local name = PlainString(UnitName(unit))
    if not name then return end
    local npc = F.NpcFromGUID(UnitGUID(unit))
    if npc then watched[npc] = true
    else for _, id in ipairs(I.ByName(name) or {}) do watched[id] = true end end
    local res = F.ScoreUnit(unit, nil, name)
    local followed = Fo.Is(name)
    if followed then Fo.Learn(name) end
    if followed and not res then res = Stub(name) end
    if res and (followed or Sc.Worth(res, 0)) then
        nearby[unit] = { npc = res.npc, name = res.name }
        NearbyChanged()
        if not quiet then Dt.Alert(res) end
    elseif nearby[unit] then
        nearby[unit] = nil
        NearbyChanged()
    end
end

-- The plates that are up already. Once after the index got ready it alerts for
-- the mobs that were not known yet, but never for test mode's fake drops.
local alertDue = false
local function Rescan()
    local alert = alertDue
    -- names are hidden in combat: what is still due comes after it
    alertDue = alertDue and InCombatLockdown()
    local before = nearby
    nearby = {}
    NearbyChanged()
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if UnitExists(unit) then
            Seen(unit, true)
            local e, was = nearby[unit], before[unit]
            if alert and e and not I.IsTest(e.npc) and not (was and was.name == e.name) then
                Dt.Alert(e.npc ~= 0 and Sc.Mob(e.npc) or Stub(e.name))
            elseif not e and was and not PlainString(UnitName(unit)) then
                nearby[unit] = was          -- in combat its name is hidden, but it is still there
            end
        end
    end
end
Dt.Rescan = Rescan

D.RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, unit)
    if type(unit) ~= "string" then return end
    C_Timer.After(0, function() if UnitExists(unit) then Seen(unit) end end)
end)
D.RegisterEvent("NAME_PLATE_UNIT_REMOVED", function(_, unit)
    if nearby[unit] then nearby[unit] = nil; NearbyChanged() end
end)
D.RegisterEvent("PLAYER_TARGET_CHANGED", function()
    if UnitExists("target") then Seen("target"); nearby.target = nil end
end)

for _, ev in ipairs({ "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_ENTERING_WORLD" }) do
    D.RegisterEvent(ev, Schedule)
end
D.On("INDEX_READY", function()
    alertDue = true
    Schedule()
    C_Timer.After(0.1, Rescan)
end)
D.On("CANDIDATES_READY", Rescan)
-- the plates that came up in the fight can be read now
D.RegisterEvent("PLAYER_REGEN_ENABLED", function() C_Timer.After(0.5, Rescan) end)
D.On("OPTIONS_CHANGED", Schedule)
D.On("PRICES_CHANGED", Schedule)
-- Most item details belong to a search: they change nothing here
D.On("SCORES_CHANGED", function(npcs)
    for npc in pairs(npcs) do if watched[npc] then Schedule() return end end
end)
D.On("FOLLOW_CHANGED", Schedule)
D.On("LOOKS_CHANGED", function() looks = looks + 1; Schedule() end)

-- Alert times are only needed for as long as an alert can be held back
D.On("LOGIN", function()
    local now, keep = time(), {}
    for name, t in pairs(D.db.alerted) do
        local key = NameKey(name)
        if key and type(t) == "number" and t <= now and now - t < 3600 then keep[key] = t end
    end
    D.db.alerted = keep
end)
