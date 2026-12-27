-------------------------------------------------------------------------------
--  Dropsy / Tooltip.lua
--  Unit tooltips: a mob's most valuable drops. Item tooltips: where an item
--  drops best. Plus the line formatting shared with the badges and browser.
--
--  Unit tooltip paths (TooltipDataProcessor post-call, as EUI and Questie
--  use on Forever):
--    readable GUID  -> that exact NPC id, and never a namesake's drops
--    readable name  -> the name's variants, the one matching the unit's level
--    secret name    -> one line whose visible text is chosen by the secret
--                      name among this zone's candidates (Secret.lua). Always
--                      exactly one AddLine, so nothing depends on the secret.
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local T, I, Pr, Sc, Sx = D.Theme, D.Index, D.Prices, D.Score, D.Secret

local F = {}
D.Fmt = F

local type, ipairs, tonumber, pcall, format, select, strsplit = type, ipairs, tonumber, pcall, string.format, select, strsplit
local IsSecret, PlainString, PlainNumber, PlainBool = D.IsSecret, D.PlainString, D.PlainNumber, D.PlainBool

F.GEM = "Interface\\AddOns\\Dropsy\\Media\\Gem"
local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-------------------------------------------------------------------------------
--  Formatting
-------------------------------------------------------------------------------
function F.IconFile(itemID)
    if not GetInstant then return nil end
    local ok, _, _, _, _, icon = pcall(GetInstant, itemID)
    return ok and icon or nil
end

function F.Icon(itemID, size)
    local icon = F.IconFile(itemID)
    if not icon then return "" end
    size = size or 14
    return format("|T%s:%d:%d:0:0:64:64:5:59:5:59|t", tostring(icon), size, size)
end

function F.ItemName(itemID)
    local name, q
    if GetInfo then
        local ok, n, _, qq = pcall(GetInfo, itemID)
        if ok and n then name, q = n, qq end
    end
    local m = I.Item(itemID)
    name = name or (m and m.n) or ("item " .. itemID)
    q = q or (m and m.q) or 1
    local _, _, _, hex = T.Quality(q)
    return (hex or "|cffffffff") .. name .. "|r", name, q
end

function F.Link(itemID)
    if GetInfo then
        local ok, _, link = pcall(GetInfo, itemID)
        if ok and link then return link end
    end
    return nil
end

-- For chat: always a link you can click, also before the game knows the item
function F.ChatLink(itemID)
    local link = F.Link(itemID)
    if link then return link end
    local _, name, q = F.ItemName(itemID)
    local _, _, _, hex = T.Quality(q)
    return (hex or "|cffffffff") .. "|Hitem:" .. itemID .. "|h[" .. name .. "]|h|r"
end

local TRUST_TEXT = { [2] = "|cff5fd068F|r", [1] = "|cffc2b9a9~|r", [0] = "|cff8f8778?|r" }
F.TRUST_TEXT = TRUST_TEXT
F.TRUST_LABEL = { [2] = "Rate confirmed on WoW Forever", [1] = "Estimate (mostly from Classic 1.12)", [0] = "Drops here, rate unknown" }

function F.Speed(d)
    if d.tier == "vendor" then return "|cff8f8778v|r" end
    local icon = Pr.TIER_ICON[d.tier or "unknown"] or Pr.TIER_ICON.unknown
    return format("|T%s:10:10|t", icon)
end

-- left, right halves of one drop line
function F.DropParts(d)
    local nameText = F.ItemName(d.id)
    local left = F.Icon(d.id) .. " " .. nameText
    if d.skin then left = left .. T.Color("muted", " (skin)") end
    if d.jackpot then left = left .. " " .. T.Color("jackpot", "!") end
    local chance = d.p > 0 and D.Chance(d.p) or "rate ?"
    local right = D.Money(d.value) .. " " .. F.Speed(d) .. "  " .. T.Color("text", chance) .. " " .. TRUST_TEXT[d.trust or 1]
    return left, right
end

function F.Header(res, variants)
    local gem = format("|T%s:12:12|t", F.GEM)
    local lead = (D.Follow and D.Follow.Is(res.name)) and (D.Follow.Icon(14) .. " " .. T.Color("accent", "following")) or (gem .. " " .. T.Color("accent", "Dropsy"))
    local parts = { lead }
    if res.value > 0 then
        -- in Sweat nearly every kill gives something, so the chance says nothing
        if D.P.mode ~= "sweat" then parts[#parts + 1] = T.Color("dim", "any valuable ") .. T.Color("text", D.OneIn(res.anyP)) end
        parts[#parts + 1] = T.Color("text", D.Money(res.value)) .. T.Color("dim", "/kill")
        if res.hour then parts[#parts + 1] = T.Color("text", D.Money(res.hour)) .. T.Color("dim", "/hour") end
    else
        parts[#parts + 1] = T.Color("dim", "rates unknown")
    end
    local s = table.concat(parts, T.Color("muted", "  ·  "))
    if variants and variants > 1 then s = s .. T.Color("muted", "  (" .. variants .. " variants)") end
    return s
end

-- One text block (header + lines) for the secret path and for previews
function F.Block(res, n, variants)
    local lines = { F.Header(res, variants) }
    for _, d in ipairs(Sc.Top(res, n)) do
        local l, r = F.DropParts(d)
        lines[#lines + 1] = "  " .. l .. "   " .. r
    end
    return table.concat(lines, "\n")
end

-------------------------------------------------------------------------------
--  Unit lookup shared by tooltip, plates and detector
-------------------------------------------------------------------------------
function F.NpcFromGUID(guid)
    if type(guid) ~= "string" or IsSecret(guid) then return nil end
    local kind, _, _, _, _, npc = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(npc)
end

-- unit -> result, variants, nameKnown   (nil when the name is secret)
function F.ScoreUnit(unit, guid, name)
    if guid == nil and unit then guid = UnitGUID(unit) end
    local npc = F.NpcFromGUID(guid)
    if name == nil and unit then name = UnitName(unit) end
    local plain = PlainString(name)
    if npc then
        local m = I.Mob(npc)
        if m and m.u and plain then I.Learn(npc, plain) end
        local res = Sc.Mob(npc)
        if res then return res, 1, true end
        -- An id is exact: another mob of that name says nothing about this one.
        -- Only test mode's fake drops are given to real mobs by name.
        local list = plain and I.ByName(plain)
        for _, id in ipairs(list or {}) do
            if I.IsTest(id) then return Sc.Mob(id), 1, true end
        end
        return nil, 0, true
    end
    if not plain then return nil, 0, false end
    local level = unit and PlainNumber(UnitLevel(unit)) or nil
    local res, variants = Sc.ForName(plain, level)
    return res, variants, true
end

-------------------------------------------------------------------------------
--  Unit tooltip
-------------------------------------------------------------------------------
local function OnUnitTooltip(tooltip, data)
    if tooltip ~= GameTooltip then return end
    if tooltip.IsForbidden and tooltip:IsForbidden() then return end
    local P = D.P and D.P.tooltip
    if not (P and P.enabled) or not I.Ready() then return end
    if not (TooltipUtil and TooltipUtil.GetDisplayedUnit) then return end
    local ok, name, unit, guid = pcall(TooltipUtil.GetDisplayedUnit, tooltip)
    if not ok then return end
    unit = PlainString(unit) and unit or "mouseover"
    -- players never carry drops
    if PlainBool(UnitIsPlayer(unit)) then return end
    if PlainBool(UnitCanAttack("player", unit)) == false and not PlainBool(UnitIsDead(unit)) then return end

    local res, variants, known = F.ScoreUnit(unit, guid, name)
    if known then
        if not res then
            local plain = PlainString(name) or (unit and PlainString(UnitName(unit)))
            if plain and D.Follow.Is(plain) then
                tooltip:AddLine(D.Follow.Icon(14) .. " " .. T.Color("accent", "following") .. T.Color("muted", "  ·  no valuable drops known"), 1, 1, 1)
                tooltip:Show()
            end
            return
        end
        local n = IsShiftKeyDown() and 12 or (P.lines or 3)
        if P.compact then
            tooltip:AddLine(F.Header(res, variants), 1, 1, 1)
        else
            tooltip:AddLine(" ")
            tooltip:AddLine(F.Header(res, variants), 1, 1, 1)
            for _, d in ipairs(Sc.Top(res, n)) do
                local l, r = F.DropParts(d)
                tooltip:AddDoubleLine(l, r, 1, 1, 1, 1, 1, 1)
            end
        end
        tooltip:Show()
        return
    end
    -- secret name: one line, chosen without reading the name
    if not P.secret or not D.Detector then return end
    local cands = D.Detector.TooltipCandidates()
    if not cands or #cands == 0 then return end
    local text = Sx.Select(name, cands, nil)
    if text then
        tooltip:AddLine(text, 1, 1, 1, false)
        tooltip:Show()
    end
end

-------------------------------------------------------------------------------
--  Item tooltip: where it drops best
-------------------------------------------------------------------------------
-- The databases' name. The game's own only when it can't be the current zone:
-- some clients answer GetRealZoneText(id) with that, whatever the id. nil: unknown
function F.InstanceName(id)
    local name = I.InstanceName(id)
    if name then return name end
    local here, _, _, _, _, _, _, hereID = GetInstanceInfo()
    if hereID == id and here and here ~= "" then return here end
    local ok, said = pcall(GetRealZoneText, id)
    if ok and type(said) == "string" and said ~= "" and said ~= GetRealZoneText() then return said end
    return nil
end

local function ZoneName(m)
    if m.i then return F.InstanceName(m.i) or "dungeon" end
    local map = m.m and m.m[1]
    if map and C_Map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(map)
        if info and info.name then return info.name end
    end
    return nil
end
F.ZoneName = ZoneName

local function OnItemTooltip(tooltip, data)
    if tooltip.IsForbidden and tooltip:IsForbidden() then return end
    local P = D.P and D.P.tooltip
    if not (P and P.enabled and P.itemLine) or not I.Ready() then return end
    local id = type(data) == "table" and PlainNumber(data.id)
    if not id or not I.Item(id) then return end
    local list = I.ItemSources(id)
    if not list or #list == 0 then return end
    local best
    for _, s in ipairs(list) do
        if s.p > 0 then best = s; break end
    end
    best = best or list[1]
    local m = I.Mob(best.npc)
    if not m then return end
    local zone = ZoneName(m)
    local text = T.Color("accent", "Dropsy: ") .. T.Color("text", best.p > 0 and D.Chance(best.p) or "rate ?")
        .. T.Color("dim", " from ") .. T.Color("text", m.n) .. (zone and T.Color("muted", " (" .. zone .. ")") or "")
    if #list > 1 then text = text .. T.Color("muted", "  +" .. (#list - 1) .. " more") end
    tooltip:AddLine(text, 1, 1, 1)
end

D.On("LOGIN", function()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt, data)
            local ok, err = pcall(OnUnitTooltip, tt, data)
            if not ok then D.Error("mob tooltip", err) end
        end)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
            local ok, err = pcall(OnItemTooltip, tt, data)
            if not ok then D.Error("item tooltip", err) end
        end)
    else
        D.Error("tooltips", "this client has no TooltipDataProcessor")
    end
end)
