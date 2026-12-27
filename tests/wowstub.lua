-- Minimal WoW API stubs for running Dropsy's Lua outside the game (Lua 5.4).
-- Only behaviour Dropsy relies on is modelled; everything else is a no-op.
local W = {}
_G.__W = W

-- secret values: strings starting with "\1S:" count as secret
W.SECRET_PREFIX = "\1S:"
function W.secret(s) return W.SECRET_PREFIX .. s end
local function unsecret(s)
    if type(s) == "string" and s:sub(1, #W.SECRET_PREFIX) == W.SECRET_PREFIX then return s:sub(#W.SECRET_PREFIX + 1) end
    return s
end
issecretvalue = function(v) return type(v) == "string" and v:sub(1, #W.SECRET_PREFIX) == W.SECRET_PREFIX end

time = os.time
local clock = 0
GetTime = function() return clock end
W.advance = function(s) clock = clock + s end
debugprofilestop = function() return os.clock() * 1000 end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
strsplit = function(sep, s)
    local out = {}
    for piece in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
    return table.unpack(out)
end
GetBuildInfo = function() return "1.60.1", "70888", "Dec 2026", 16001 end
InCombatLockdown = function() return W.combat or false end
IsShiftKeyDown = function() return false end
IsModifiedClick = function() return false end
GetLocale = function() return "enUS" end
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
YES, NO = "Yes", "No"
UISpecialFrames = {}
SlashCmdList = {}
StaticPopupDialogs = {}
StaticPopup_Show = function() end
PlaySound = function(id) W.sound = id end
SOUNDKIT = { RAID_WARNING = 8959 }
ITEM_QUALITY_COLORS = {}
for q, hex in pairs({ [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd", [4] = "ffa335ee", [5] = "ffff8000" }) do
    ITEM_QUALITY_COLORS[q] = { r = 1, g = 1, b = 1, hex = "|c" .. hex }
end
W.chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) W.chat[#W.chat + 1] = m end }

Enum = {
    CollationStrength = { Identical = 3 },
    NormalizationForm = { Nfc = 1 },
    UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4 },
    TooltipDataType = { Unit = 2, Item = 0 },
}

-- secret-safe helpers, modelled on their documented behaviour
C_Intl = {
    CompareStrings = function(a, b) a, b = unsecret(a), unsecret(b); if a == b then return 0 elseif a < b then return -1 else return 1 end end,
    IsNormalized = function(s) return not s:find("e\204\129", 1, true) end,
}
C_StringUtil = {
    TruncateWhenZero = function(n) if n == 0 then return "" end return tostring(n) end,
    WrapString = function(s, pre, suf) if s == "" then return "" end return pre .. s .. suf end,
}
C_CurveUtil = { EvaluateColorValueFromBoolean = function(b, t, f) if b then return t end return f end }

-- timers run when W.flush() is called
W.timers = {}
C_Timer = {
    After = function(_, fn) W.timers[#W.timers + 1] = fn end,
    NewTicker = function() return { Cancel = function() end } end,
}
function W.flush()
    for _ = 1, 20 do
        if #W.timers == 0 then return end
        local q = W.timers
        W.timers = {}
        for _, fn in ipairs(q) do fn() end
    end
end

-- the engine's font families: one member per string, chosen by its letters; a plain SetFont pins the text
FAM = { made = 0, pinned = {}, failfirst = {} }
local ORDER = { "roman", "russian", "korean", "simplifiedchinese", "traditionalchinese" }
function FAM.alphabet(t)
  t = tostring(t or "")
  for a, b, c in t:gmatch("([\227-\237])([\128-\191])([\128-\191])") do
    local cp = (a:byte() - 224) * 4096 + (b:byte() - 128) * 64 + c:byte() - 128
    if cp >= 0xAC00 and cp <= 0xD7A3 then return "korean" elseif cp >= 0x4E00 and cp <= 0x9FFF then return "simplifiedchinese" end
  end
  if t:find("[\208-\211][\128-\191]") then return "russian" end
  return "roman"
end
local function obj(file, size, flags)
  return { file = file, size = size, flags = flags, a = 0, SetFont = function(o, f, s, fl)
    if FAM.failfirst[f] and FAM.failfirst[f] > 0 then FAM.failfirst[f] = FAM.failfirst[f] - 1; return false end
    o.file, o.size, o.flags = f, s, fl; return true end,
    SetShadowOffset = function(o, x) o.x = x end, SetShadowColor = function(o, _, _, _, a) o.a = a end }
end
function CreateFontFamily(name, members)
  assert(not _G[name], "font name used twice: " .. name)
  FAM.made = FAM.made + 1
  local f = obj(); f.m = {}; _G[name] = f
  for _, m in ipairs(members) do assert(type(m.file) == "string" and m.height > 0 and type(m.flags) == "string"); f.m[m.alphabet] = obj(m.file, m.height, m.flags) end
  for _, a in ipairs(ORDER) do assert(f.m[a], a) end
  f.GetFontObjectForAlphabet = function(_, a) return f.m[a] end
  return f
end

-- frames: a permissive object model
local Frame = {}
local function new(kind, name, parent)
    local f = setmetatable({ _kind = kind, _name = name, _parent = parent, _scripts = {}, _shown = kind ~= "Frame" or true, _text = "" }, Frame)
    if name then _G[name] = f end
    return f
end
W.frames = {}
local methods = {
    SetScript = function(self, k, fn) self._scripts[k] = fn end,
    GetScript = function(self, k) return self._scripts[k] end,
    HookScript = function(self, k, fn) local old = self._scripts[k]; self._scripts[k] = function(...) if old then old(...) end fn(...) end end,
    RegisterEvent = function(self, e) W.events = W.events or {}; W.events[e] = W.events[e] or {}; table.insert(W.events[e], self) end,
    Show = function(self) local was = self._shown; self._shown = true; if not was and self._scripts.OnShow then self._scripts.OnShow(self) end end,
    Hide = function(self) local was = self._shown; self._shown = false; if was and self._scripts.OnHide then self._scripts.OnHide(self) end end,
    SetShown = function(self, v) if v then self:Show() else self:Hide() end end,
    IsShown = function(self) return self._shown end,
    IsVisible = function(self) return self._shown end,
    SetText = function(self, t) self._text = t; if self._object and self._object.m then self:SetFontObject(self._object) end end,
    GetText = function(self) return self._text or "" end,
    -- like the client: a plain SetFont pins a text's font, no family can change it later
    SetFont = function(self, path, size, flags) self._font = { path, size, flags }; self._pinned = true; return true end,
    SetFontObject = function(self, o) self._object = o; if o.m and not self._pinned then local r = o.m[FAM.alphabet(self._text)]; self._font = { r.file, r.size, r.flags }; self._shadow = r.a end end,
    GetFont = function(self) if self._font then return self._font[1], self._font[2], self._font[3] end return "Fonts\\FRIZQT__.TTF", 12, "" end,
    SetTextColor = function(self, r, g, b, a) self._color = { r, g, b, a or 1 } end,
    GetTextColor = function(self) local c = self._color or { 1, 1, 1, 1 }; return c[1], c[2], c[3], c[4] end,
    -- like the client: a texture's alpha IS its vertex colour's alpha
    SetVertexColor = function(self, r, g, b, a) self._color = { r, g, b, a or 1 }; self._alpha = a or 1 end,
    SetColorTexture = function(self, r, g, b, a) self._solid = { r, g, b, a or 1 } end,
    SetAlpha = function(self, a) self._alpha = a end,
    GetAlpha = function(self) return self._alpha or 1 end,
    GetRegions = function(self) return table.unpack(self._regions or {}) end,
    GetChildren = function(self) return table.unpack(self._children or {}) end,
    IsObjectType = function(self, t) return self._kind == t end,
    GetSize = function() return 300, 300 end,
    IsEnabled = function(self) return self._disabled ~= true end,
    GetParent = function(self) return self._parent end,
    SetParent = function(self, p) self._parent = p end,
    CreateFontString = function(self) local r = new("FontString", nil, self); self._regions = self._regions or {}; table.insert(self._regions, r); return r end,
    CreateTexture = function(self) local r = new("Texture", nil, self); self._regions = self._regions or {}; table.insert(self._regions, r); return r end,
    CreateAnimationGroup = function(self) return new("AnimationGroup", nil, self) end,
    CreateAnimation = function(self) return new("Animation", nil, self) end,
    GetThumbTexture = function(self) self._thumb = self._thumb or new("Texture", nil, self); return self._thumb end,
    GetStringWidth = function() return 50 end,
    GetStringHeight = function() return 12 end,
    GetHeight = function() return 300 end,
    GetWidth = function() return 300 end,
    GetCenter = function() return 0, 0 end,
    GetEffectiveScale = function() return 1 end,
    GetFrameLevel = function() return 1 end,
    GetFrameStrata = function() return "MEDIUM" end,
    GetValue = function(self) return self._value or 0 end,
    SetValue = function(self, v) self._value = v; if self._scripts.OnValueChanged then self._scripts.OnValueChanged(self, v) end end,
    GetChecked = function(self) return self._checked end,
    SetChecked = function(self, v) self._checked = v end,
    HasFocus = function() return false end,
    IsForbidden = function() return false end,
    GetPoint = function() return nil end,
    GetOwner = function(self) return self._owner end,
    SetOwner = function(self, o) self._owner = o; self._lines = {} end,
    Play = function(self) self._playing = true end,
    Stop = function(self) self._playing = false end,
    GetObjectType = function(self) return self._kind end,
}
local VERBS = { Raise = 2, Lower = 2, Click = 2, Enable = 2, Disable = 2 }   -- 2: a whole method name
for v in ("Set Get Is Enable Register Unregister Clear Create Start Stop Add Remove Hook Can Has Disable Lock Unlock Highlight Insert Num"):gmatch("%a+") do
    VERBS[v] = VERBS[v] or 1
end
Frame.__index = function(self, k)
    local m = methods[k]
    if m then return m end
    -- fields (rows, NineSlice, Icon...): nil, like real frames; only method-like names answer
    local verb = type(k) == "string" and k:match("^%u%l+")
    if not verb or k == verb or not VERBS[verb] then if not (verb and k == verb and VERBS[verb] == 2) then return nil end end
    if k:sub(1, 3) == "Get" or k:sub(1, 2) == "Is" then return function() return nil end end
    return function(self2) return self2 end
end
CreateFrame = function(kind, name, parent)
    local f = new(kind or "Frame", name, parent)
    W.frames[#W.frames + 1] = f
    if parent then parent._children = parent._children or {}; table.insert(parent._children, f) end
    return f
end
function W.fire(event, ...)
    for _, f in ipairs((W.events or {})[event] or {}) do
        if f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
    end
end

UIParent = new("Frame", "UIParent")
Minimap = new("Frame", "Minimap")
GetMinimapShape = function() return "ROUND" end
GetCursorPosition = function() return 0, 0 end
ChatFontNormal = {}

-- tooltip that records lines
GameTooltip = new("GameTooltip", "GameTooltip")
GameTooltip._lines = {}
function GameTooltip:AddLine(t) self._lines[#self._lines + 1] = t end
function GameTooltip:AddDoubleLine(l, r) self._lines[#self._lines + 1] = l .. " || " .. r end
function GameTooltip:SetText(t) self._lines = { t } end

W.tooltipCalls = {}
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) W.tooltipCalls[kind] = fn end }
W.displayed = {}
TooltipUtil = { GetDisplayedUnit = function() return W.displayed.name, W.displayed.unit, W.displayed.guid end }

-- units
W.units = {}
local function U(unit) return W.units[unit] or {} end
UnitExists = function(u) return W.units[u] ~= nil end
UnitName = function(u) return U(u).name end
UnitGUID = function(u) return U(u).guid end
UnitLevel = function(u) return U(u).level end
UnitIsPlayer = function(u) return U(u).player or false end
UnitCanAttack = function(_, u) local v = U(u).attack; if v == nil then return true end return v end
UnitIsDead = function() return false end
UnitFullName = function() return "Tester", "PvP" end
IsInInstance = function() return W.instance ~= nil end
GetInstanceInfo = function() return "Test Dungeon", "party", 1, "", 5, 0, false, W.instance end
GetZoneText = function() return "Westfall" end
GetRealZoneText = function() return "Test Dungeon" end

C_NamePlate = { GetNamePlateForUnit = function(u) if W.units[u] then W.plates = W.plates or {}; W.plates[u] = W.plates[u] or new("Frame", nil, UIParent); return W.plates[u] end end }

C_Map = {
    GetBestMapForUnit = function() return W.map or 1436 end,
    GetMapInfo = function(id) return W.mapInfo and W.mapInfo[id] or { name = "Map " .. id, mapType = 3, parentMapID = 1415 } end,
    GetPlayerMapPosition = function() return nil end,
}

-- items
W.items = {}
C_Item = {
    GetItemInfoInstant = function(id) local it = W.items[id]; if not it then return nil end return id, "", "", "", it.icon or 134400, it.c, it.s or 0 end,
    GetItemInfo = function(id)
        local it = W.items[id]; if not it then return nil end
        return it.name, "|cff|Hitem:" .. id .. "|h[" .. it.name .. "]|h|r", it.q, 1, 1, "", "", 1, "", it.icon or 134400, it.sell or 0, it.c, it.s or 0, it.bind or 0
    end,
    RequestLoadItemDataByID = function() end,
    GetItemQualityByID = function(id) return W.items[id] and W.items[id].q end,
}

-- addons
W.addons = {}
C_AddOns = {
    GetAddOnMetadata = function(name, key) local a = W.addons[name]; return a and a[key] end,
    GetAddOnInfo = function(name) local a = W.addons[name]; if not a then return name, nil, nil, false, "MISSING" end return name, name, "", true, nil end,
    IsAddOnLoaded = function(name) local a = W.addons[name]; return a and a.loaded or false end,
    LoadAddOn = function(name) local a = W.addons[name]; if not a then return false, "MISSING" end a.loaded = true; if a.onLoad then a.onLoad() end return true end,
}
C_EventUtils = { IsEventValid = function() return true end }

return W
