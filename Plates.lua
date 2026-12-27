-------------------------------------------------------------------------------
--  Dropsy / Plates.lua
--  A small gold badge over hostile mobs worth farming: gem + value per kill,
--  plus the jackpot item's icon (pulsing) when one can drop. Followed mobs
--  (Follow.lua) get a circle in front, valuable or not.
--
--  Readable name: computed directly. Secret name (combat, dungeons): the
--  badge text is chosen by Secret.Select among this zone's candidates and set
--  with FontString:SetText, which accepts secret strings. The badge is a
--  single FontString without a backdrop, so nothing visible depends on the
--  secret except the text itself.
--
--  Choosing by a secret name costs about seven game calls per candidate. So a
--  badge whose candidates did not change is left alone, and a crowd of plates
--  is worked off a few per frame.
--
--  Only Dropsy's own frames are created and anchored to the base nameplate
--  (C_NamePlate.GetNamePlateForUnit); EllesmereUI's or Blizzard's plate
--  frames are never touched. Forbidden plates are skipped.
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local T, F, Sc, Sx = D.Theme, D.Fmt, D.Score, D.Secret

local NP = {}
D.Plates = NP

local pairs, pcall, type = pairs, pcall, type
local PlainString, PlainBool = D.PlainString, D.PlainBool

local holder = CreateFrame("Frame", "Dropsy_PlateHolder", UIParent)
holder:Hide()
local pool, active, count = {}, {}, 0

local function Create()
    count = count + 1
    local o = CreateFrame("Frame", "Dropsy_PlateBadge" .. count, holder)
    o:SetSize(1, 1)
    o:EnableMouse(false)
    o.text = o:CreateFontString(nil, "OVERLAY")
    o.text:SetPoint("BOTTOM", o, "BOTTOM", 0, 0)
    o.anim = o:CreateAnimationGroup()
    o.anim:SetLooping("BOUNCE")
    local a = o.anim:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(0.45); a:SetDuration(0.6)
    return o
end

local function Acquire()
    local o = table.remove(pool)
    return o or Create()
end

local function Release(unit)
    local o = active[unit]
    if not o then return end
    active[unit] = nil
    o.sig = nil
    o.anim:Stop()
    o:SetAlpha(1)
    o:Hide()
    o:ClearAllPoints()
    o:SetParent(holder)
    pool[#pool + 1] = o
end

local function Place(o, plate)
    local P = D.P.plates
    o:SetParent(plate)
    o:SetFrameStrata(plate:GetFrameStrata() or "BACKGROUND")
    o:SetFrameLevel((plate:GetFrameLevel() or 0) + 20)
    o:ClearAllPoints()
    o:SetPoint("BOTTOM", plate, "TOP", 0, P.y or 2)
    o:SetSize(1, 1)
    T.PlateFont(o.text, (P.size or 14) - 2)
    o:Show()
end

-- res may be nil for a followed mob with nothing valuable: circle only
function NP.BadgeText(res, followed)
    local size = (D.P.plates.size or 14)
    local s = followed and D.Follow.Icon(size + 8) or ""
    if res and (res.value > 0 or res.jackpot) then
        if s ~= "" then s = s .. " " end
        s = s .. string.format("|T%s:%d:%d|t", F.GEM, size, size)
        if res.value > 0 then s = s .. " " .. D.Money(res.value) end
        if res.jackpot then s = s .. " " .. F.Icon(res.jackpot.id, size) end
    end
    return s
end

local function Update(unit)
    local P = D.P and D.P.plates
    if not (P and P.enabled) or not D.Index.Ready() then Release(unit) return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then Release(unit) return end
    if PlainBool(UnitIsPlayer(unit)) then Release(unit) return end
    if PlainBool(UnitCanAttack("player", unit)) == false then Release(unit) return end

    local name = UnitName(unit)
    if PlainString(name) then
        local res = F.ScoreUnit(unit, nil, name)
        local followed = D.Follow.Is(name)
        if not followed and not Sc.Worth(res, P.minValue) then Release(unit) return end
        local o = active[unit] or Acquire()
        active[unit] = o
        o.sig = nil
        Place(o, plate)
        o.text:SetText(NP.BadgeText(res, followed))
        o.text:SetTextColor(1, 1, 1)
        if res and res.jackpot and P.pulse then o.anim:Play() else o.anim:Stop(); o:SetAlpha(1) end
        return
    end
    -- secret name
    if not P.secret or not D.Detector then Release(unit) return end
    local cands, sig = D.Detector.PlateCandidates()
    if not cands or #cands == 0 then Release(unit) return end
    local o = active[unit]
    local look = (P.size or 14) .. ":" .. (P.y or 2)
    if o and o.sig == sig and o.look == look then return end
    local text = Sx.Select(name, cands, nil)
    if not text then Release(unit) return true end
    o = o or Acquire()
    active[unit] = o
    o.sig, o.look = sig, look
    Place(o, plate)
    o.anim:Stop(); o:SetAlpha(1)
    o.text:SetText(text)
    return true
end
NP.Update = Update           -- -> true when it chose by a secret name

-- Plates waiting for their badge, a few hidden names per frame
local PER_FRAME = 4
local queue, queued, running = {}, {}, false
local function Work()
    local costly = 0
    while queue[1] and costly < PER_FRAME do
        local unit = table.remove(queue, 1)
        queued[unit] = nil
        -- one plate that fails must not stop the rest
        local ok, chose = pcall(function()
            if UnitExists(unit) then return Update(unit) end
            Release(unit)
        end)
        if not ok then D.Error("badge", chose) end
        if chose then costly = costly + 1 end
    end
    running = queue[1] ~= nil
    if running then C_Timer.After(0, Work) end
end

local function Enqueue(unit)
    if not queued[unit] then queued[unit] = true; queue[#queue + 1] = unit end
    if not running then running = true; C_Timer.After(0, Work) end
end

function NP.RefreshAll()
    if not (D.P and D.P.plates.enabled) then
        for unit in pairs(active) do Release(unit) end
        return
    end
    for unit in pairs(active) do if not UnitExists(unit) then Release(unit) end end
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if UnitExists(unit) then Enqueue(unit) end
    end
end

D.RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, unit)
    if type(unit) ~= "string" then return end
    Enqueue(unit)       -- worked off a frame later, when the plate's unit data has settled
end)
D.RegisterEvent("NAME_PLATE_UNIT_REMOVED", function(_, unit) Release(unit) end)
D.RegisterEvent("UNIT_NAME_UPDATE", function(_, unit)
    if type(unit) ~= "string" or not (active[unit] or unit:find("^nameplate")) then return end
    if active[unit] then active[unit].sig = nil end
    Enqueue(unit)
end)
D.On("OPTIONS_CHANGED", NP.RefreshAll)
D.On("CANDIDATES_READY", NP.RefreshAll)
D.On("FOLLOW_CHANGED", NP.RefreshAll)
