-------------------------------------------------------------------------------
--  Dropsy / Theme.lua
--  The look, and the widgets every window is built from. The rules are in
--  Marcin's VISUAL_IDENTITY.md; the widgets are the ones Handyman uses.
--    * dark surfaces, a thin line and small corners, in one of four themes (THEMES);
--    * gold means money or the one thing to press next;
--    * the accent (EllesmereUI's own, live) means chosen or switched on;
--    * red means a problem. Everything else is cream on dark, in three tones.
--  With EllesmereUI's Custom Color background, its shell paints the window and
--  our surfaces turn see-through (TONES). EllesmereUI is only read, through its
--  public functions; none of its frames or settings are touched.
--
--    T.Tint(region, "token" [, alpha])   colours a texture or a text
--    T.Color("token", text)              the same as an inline |c code
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D

local T = {}
D.Theme = T

local type, ipairs, pairs, pcall, floor, max, min, format = type, ipairs, pairs, pcall, math.floor, math.max, math.min, string.format
local unpack = unpack or table.unpack   -- luacheck: ignore

local MEDIA = "Interface\\AddOns\\Dropsy\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
T.MEDIA = MEDIA

-------------------------------------------------------------------------------
--  Tokens
-------------------------------------------------------------------------------
local function hex(h)
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
end

-- The four themes a player can pick from in the settings. Only surfaces, lines
-- and plain text differ; gold, red and the accent are the same in all of them.
local THEMES = {
    gray  = { top = "1F1F20", bottom = "161617", side = "0E0E0F", card = "28282A", raised = "37373A", well = "0B0B0C",
              line = "96969C", corner = "B4B4BA", text = "F3F3F4", dim = "B6B6BA", faint = "919196" },
    black = { top = "0E0E0F", bottom = "080809", side = "030303", card = "171718", raised = "262628", well = "000000",
              line = "85858B", corner = "A2A2A8", text = "F3F3F4", dim = "B0B0B4", faint = "87878C" },
    brown = { top = "1D1813", bottom = "110E0B", side = "0C0A08", card = "261F18", raised = "342B21", well = "0B0907",
              line = "B08A55", corner = "F0C869", text = "F4EFE6", dim = "B9AE9E", faint = "8E8474" },
    blue  = { top = "1A2133", bottom = "121826", side = "0B101B", card = "212A40", raised = "303B57", well = "080C15",
              line = "8491B0", corner = "AEBAD6", text = "F1F4FB", dim = "B3BCD1", faint = "8D98B2" },
}
T.THEMES = { { "brown", "Brown" }, { "gray", "Gray" }, { "black", "Black" }, { "blue", "Blue" } }

-- top, bottom: the window. side: the side column. raised: plain buttons, a switch
-- that is off. well: text fields. line: lines and edges. corner: window corners.
T.C = {
    ink     = hex("1C1408"),  -- words on gold
    gold    = hex("F0C869"),
    red     = hex("F27A6E"),
    accent  = hex("5CC8B4"),  -- only without EllesmereUI
}
for name, h in pairs(THEMES.brown) do T.C[name] = hex(h) end

-- name = { size, weight }
local STYLE = {
    hero = { 34, "SemiBold" }, title = { 22, "SemiBold" }, head = { 15, "SemiBold" },
    body = { 13, "Medium" }, strong = { 13, "SemiBold" }, sub = { 12, "Regular" }, cap = { 11, "Regular" },
}

local ICON = {}
for i, n in ipairs({ "zone", "nearby", "follow", "search", "gear", "close", "check", "choose",
    "pin", "data", "inbox", "route" }) do
    ICON[n] = { ((i - 1) % 8) / 8, floor((i - 1) / 8) / 8 }
end

-- On a Custom Color background: { colour, strength there, strength on our own }
local WHITE_TONE, BLACK_TONE = { 1, 1, 1 }, { 0, 0, 0 }
local TONES = {
    side = { BLACK_TONE, 0.25, 0.62 }, card = { WHITE_TONE, 0.04, 0.92 }, raised = { WHITE_TONE, 0.10, 1 },
    well = { BLACK_TONE, 0.40, 0.85 }, line = { WHITE_TONE, 0.10, 0.34 },
}

T.PAD = 24
local CORNER = 8               -- the piece of a rounded shape that never stretches

local strings, accentHooks, windows, fitted = {}, {}, {}, {}
local painted = {}             -- [texture, text or shape] = { colour, strength }: what a theme or Custom Color changes
                               -- (strong keys: a shape may have no other)
local custom = false           -- EllesmereUI's Custom Color background is on

-------------------------------------------------------------------------------
--  EllesmereUI: accent and font
-------------------------------------------------------------------------------
function T.HasEUI()
    return type(EllesmereUI) == "table" and not EUI_CLIENT_BLOCKED
end

function T.GetAccent()
    if T.HasEUI() and EllesmereUI.GetAccentColor then
        local ok, r, g, b = pcall(EllesmereUI.GetAccentColor)
        if ok and type(r) == "number" then return r, g, b end
    end
    if T.skin and T.skin.GetAccentColor then
        local ok, r, g, b = pcall(T.skin.GetAccentColor)
        if ok and type(r) == "number" then return r, g, b end
    end
    local a = T.C.accent
    return a[1], a[2], a[3]
end

-- Words on an accent fill: ink or cream, whichever reads better
function T.OnFill(r, g, b)
    local function lin(v) return v <= 0.04 and v / 12.9 or ((v + 0.055) / 1.055) ^ 2.4 end
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b) > 0.187 and "ink" or "text"
end

function T.OnAccent(fn)
    accentHooks[#accentHooks + 1] = fn
    fn(T.GetAccent())
end

-- Inter has no Chinese or Korean letters; those clients keep the game's font.
-- Names in another alphabet than the client's: see the font families below.
local LOCALE = D.SafeCall(GetLocale) or "enUS"
local GAMEFONT = LOCALE == "koKR" or LOCALE == "zhCN" or LOCALE == "zhTW"

-- -> path or nil, outline, shadow
local function fontFor(weight, key)
    if D.P and D.P.euiFont and T.HasEUI() and EllesmereUI.GetFontPath then
        local ok, path = pcall(EllesmereUI.GetFontPath, key)
        if ok and type(path) == "string" and path ~= "" then
            local ok2, flag = pcall(EllesmereUI.GetFontOutlineFlag, key)
            local ok3, shadow = pcall(EllesmereUI.GetFontUseShadow, key)
            return path, ok2 and type(flag) == "string" and flag or "", not ok3 or shadow and true or false
        end
    end
    return not GAMEFONT and MEDIA .. "Fonts\\Inter-" .. weight .. ".ttf" or nil, "", true
end

-- A text takes a font FAMILY: the game looks at the letters in it and picks the
-- member font for that alphabet, also when the text is secret. That way a Korean,
-- Chinese or Russian name shows on every client. Two rules of this engine:
-- a plain SetFont on a text pins its font for good, so texts only ever get
-- SetFontObject; and a shadow only draws when the font object carries it.
local ALPHABETS = { "roman", "russian", "korean", "simplifiedchinese", "traditionalchinese" }
local GAME_FILES = {
    russian = "Fonts\\FRIZQT___CYR.TTF", korean = "Fonts\\2002.TTF",
    simplifiedchinese = "Fonts\\ARKai_T.ttf", traditionalchinese = "Fonts\\blei00d.TTF",
}
-- the alphabet this client's own language is written in
local OWN = ({ ruRU = "russian", koKR = "korean", zhCN = "simplifiedchinese", zhTW = "traditionalchinese" })[LOCALE]
local families, familyCount = {}, 0

-- Our file over the game's. SetFont can answer false for a file the game has not
-- read yet (fresh start), so T.RefreshFonts asks again until it says yes.
local function dress(f)
    if not f.path or f.loaded then return end
    f.loaded = true
    for _, member in ipairs(f.ours) do
        local ok, answer = pcall(member.SetFont, member, f.path, f.size, f.flags)
        if not ok or answer == false then f.loaded = false end
    end
end

-- own: a number for a text field, which gets a family of its own
local function family(path, size, flags, shadow, own)
    local key = table.concat({ path or "", size, flags, shadow and 1 or 0, own or "" }, "|")
    local f = families[key]
    if f then dress(f) end
    if f ~= nil then return f end
    families[key] = false
    if not CreateFontFamily then return false end
    local inter = path and path:find(MEDIA, 1, true) == 1       -- Inter has Cyrillic letters too
    local members, takes = {}, {}
    for i, a in ipairs(ALPHABETS) do
        takes[a] = a == "roman" or a == OWN or (a == "russian" and inter)
        members[i] = { alphabet = a, height = size, flags = flags,
            file = (a == "roman" or a == OWN) and (STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF") or GAME_FILES[a] }
    end
    familyCount = familyCount + 1
    local ok, object = pcall(CreateFontFamily, "Dropsy_Font" .. familyCount, members)
    if not (ok and object) then return false end
    f = { object = object, path = path, size = size, flags = flags, ours = {} }
    local function shade(o)
        o:SetShadowOffset(shadow and 1 or 0, shadow and -1 or 0)
        o:SetShadowColor(0, 0, 0, shadow and 0.5 or 0)
    end
    shade(object)
    for _, a in ipairs(ALPHABETS) do
        local member = object:GetFontObjectForAlphabet(a)
        if member then
            shade(member)
            if takes[a] then f.ours[#f.ours + 1] = member end
        end
    end
    dress(f)
    families[key] = f
    return f
end

local function setFont(fs, path, size, flags, shadow, own)
    local f = family(path, size, flags, shadow, own)
    if not f then                                -- no families: one font for everything
        fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, flags)
        if path then pcall(fs.SetFont, fs, path, size, flags) end
        fs:SetShadowOffset(shadow and 1 or 0, shadow and -1 or 0)
        fs:SetShadowColor(0, 0, 0, shadow and 0.5 or 0)
        return
    end
    -- colour and side stay the text's own; a colour can be secret, so it is only passed on
    local r, g, b, a = fs:GetTextColor()
    local side = fs:GetJustifyH()
    fs:SetFontObject(f.object)
    if side then fs:SetJustifyH(side) end
    if r ~= nil then pcall(fs.SetTextColor, fs, r, g, b, a) end
end

local function applyFont(fs)
    local path, flag, shadow = fontFor(fs._dsWeight)
    setFont(fs, path, fs._dsSize, flag, shadow and not fs._dsFlat, fs._dsField)
end

-- Text over the game world (nameplate badges) keeps an outline
function T.PlateFont(fs, size)
    local path, flag, shadow = fontFor("SemiBold", "nameplates")
    if not (D.P and D.P.euiFont and T.HasEUI()) then flag, shadow = "OUTLINE", false end
    setFont(fs, path, size, flag, shadow)
end

local function track(fs, style)
    local s = STYLE[style] or STYLE.body
    fs._dsSize, fs._dsWeight = s[1], s[2]
    applyFont(fs)
    strings[#strings + 1] = fs
end

-- The colour and strength of a surface, on our background or a Custom Color one
local function tone(name, alpha)
    local t = custom and TONES[name]
    if t then return t[1], min(1, alpha / t[3] * t[2]) end
    return T.C[name], alpha
end

local function remember(obj, name, alpha)
    if THEMES.brown[name] then
        local p = painted[obj] or {}
        p[1], p[2] = name, alpha
        painted[obj] = p
    else
        painted[obj] = nil
    end
end

function T.Tint(region, name, alpha)
    alpha = alpha or 1
    remember(region, name, alpha)
    if region:GetObjectType() == "Texture" then
        local c, a = tone(name, alpha)
        region:SetVertexColor(c[1], c[2], c[3], a)
    else
        local c = T.C[name]
        region:SetTextColor(c[1], c[2], c[3], alpha)
    end
    return region
end

-- Inline colour codes, for tooltips, chat and texts of two tones
local function code(r, g, b)
    return format("ff%02x%02x%02x", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
end
T.HEX = {}
local INLINE = { text = "text", dim = "dim", muted = "faint", gold = "gold", red = "red" }
for key, name in pairs(INLINE) do T.HEX[key] = code(unpack(T.C[name])) end
T.HEX.jackpot = "ffff8052"        -- the "!" of a jackpot, Dropsy's own mark
function T.Color(key, s) return "|c" .. (T.HEX[key] or T.HEX.text) .. tostring(s) .. "|r" end

-- Copper as plain words ("12g 34s"), for texts that are gold already
function T.Money(c) return (D.Money(c):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- Item quality colour (r, g, b, hex)
function T.Quality(q)
    q = tonumber(q) or 1
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b, c.hex end
    if C_Item and C_Item.GetItemQualityColor then
        local ok, r, g, b, h = pcall(C_Item.GetItemQualityColor, q)
        if ok and r then return r, g, b, "|c" .. (h or "ffffffff") end
    end
    return 1, 1, 1, "|cffffffff"
end

-------------------------------------------------------------------------------
--  Small movements: one driver, asleep when nothing moves
-------------------------------------------------------------------------------
local moves, driver = {}, CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self, dt)
    local busy
    for key, m in pairs(moves) do
        m.t = m.t + dt
        local p = min(1, m.t / m.dur)
        if p >= 1 then moves[key] = nil else busy = true end
        m.fn(1 - (1 - p) ^ 3)
    end
    if not busy and not next(moves) then self:Hide() end
end)
function T.Move(key, dur, fn)
    moves[key] = { t = 0, dur = dur, fn = fn }
    driver:Show()
end

-- Fades a texture (or slice) to an alpha
local function fade(obj, to, dur)
    local from = obj._dsA or 0
    if from == to then return end
    T.Move(obj, dur or 0.12, function(p)
        obj._dsA = from + (to - from) * p
        obj:SetAlpha(obj._dsA)
    end)
end

-------------------------------------------------------------------------------
--  Shapes
-------------------------------------------------------------------------------
function T.Fill(parent, layer, name, alpha, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    t:SetTexture(WHITE)
    return T.Tint(t, name or "well", alpha)
end

function T.Art(parent, file, w, h, layer, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    t:SetTexture(MEDIA .. file)
    if w then t:SetSize(w, h) end
    return t
end

-- c1 is left or top
local function gradient(t, dir, c1, a1, c2, a2)
    remember(t)
    if t.SetGradient and CreateColor then
        local from, to = CreateColor(c1[1], c1[2], c1[3], a1), CreateColor(c2[1], c2[2], c2[3], a2)
        if dir == "VERTICAL" then from, to = to, from end
        if pcall(t.SetGradient, t, dir, from, to) then return end
    end
    t:SetVertexColor(c1[1], c1[2], c1[3], (a1 + a2) / 2)
end
T.Gradient = gradient

local Slice = {}
Slice.__index = Slice
function Slice:SetColor(name, alpha)
    local c, a = name, alpha or 1
    if type(name) == "table" then remember(self) else remember(self, name, a); c, a = tone(name, a) end
    for _, t in ipairs(self) do t:SetVertexColor(c[1], c[2], c[3], a) end
    if self._dsA then self:SetAlpha(self._dsA) end      -- a new colour also resets the alpha
    return self
end
function Slice:SetAlpha(a)
    self._dsA = a
    for _, t in ipairs(self) do t:SetAlpha(a) end
end
function Slice:SetShown(v) for _, t in ipairs(self) do t:SetShown(v) end end

-- Nine pieces of a square picture, so its corners keep their size.
-- cut: the corner in the picture (0 to 0.5), px: on screen, out: beyond the frame
function T.Slice(frame, file, px, cut, layer, sub, out)
    local s, o = setmetatable({}, Slice), out or 0
    local at = { 0, cut, 1 - cut, 1 }
    local grid = {}
    for row = 1, 3 do
        for col = 1, 3 do
            local t = T.Art(frame, file, nil, nil, layer or "BACKGROUND", sub)
            t:SetTexCoord(at[col], at[col + 1], at[row], at[row + 1])
            s[#s + 1], grid[row * 10 + col] = t, t
        end
    end
    local function corner(id, point, x, y)
        grid[id]:SetSize(px, px)
        grid[id]:SetPoint(point, frame, point, x, y)
    end
    corner(11, "TOPLEFT", -o, o); corner(13, "TOPRIGHT", o, o)
    corner(31, "BOTTOMLEFT", -o, -o); corner(33, "BOTTOMRIGHT", o, -o)
    local function between(id, a, pa, b, pb)
        grid[id]:SetPoint("TOPLEFT", grid[a], pa)
        grid[id]:SetPoint("BOTTOMRIGHT", grid[b], pb)
    end
    between(12, 11, "TOPRIGHT", 13, "BOTTOMLEFT")
    between(32, 31, "TOPRIGHT", 33, "BOTTOMLEFT")
    between(21, 11, "BOTTOMLEFT", 31, "TOPRIGHT")
    between(23, 13, "BOTTOMLEFT", 33, "TOPRIGHT")
    between(22, 11, "BOTTOMRIGHT", 33, "TOPLEFT")
    return s
end

local function round(frame, name, alpha, sub, layer)
    return T.Slice(frame, "round", CORNER, 0.25, layer, sub):SetColor(name, alpha)
end
local function edge(frame, name, alpha, sub, layer)
    return T.Slice(frame, "edge", CORNER, 0.25, layer or "BORDER", sub):SetColor(name, alpha)
end

-- A capsule for things up to 24 high
local function pill(frame, h, name, layer, sub)
    local s = setmetatable({}, Slice)
    local l, m, r = T.Art(frame, "pill", h / 2, h, layer, sub), T.Art(frame, "pill", nil, nil, layer, sub), T.Art(frame, "pill", h / 2, h, layer, sub)
    l:SetTexCoord(0, 0.25, 0, 1); m:SetTexCoord(0.25, 0.75, 0, 1); r:SetTexCoord(0.75, 1, 0, 1)
    l:SetPoint("LEFT"); r:SetPoint("RIGHT")
    m:SetPoint("TOPLEFT", l, "TOPRIGHT"); m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
    s[1], s[2], s[3] = l, m, r
    return s:SetColor(name)
end

function T.Glyph(parent, name, size, colour, layer)
    local t = T.Art(parent, "icons", size, size, layer or "ARTWORK", 2)
    function t:SetGlyph(n)
        local c = ICON[n]
        self:SetTexCoord(c[1], c[1] + 0.125, c[2], c[2] + 0.125)
    end
    t:SetGlyph(name)
    return T.Tint(t, colour or "dim")
end

-- A game icon in a thin frame
function T.Icon(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    T.Fill(f, "BACKGROUND", "line", 0.75):SetAllPoints()
    local dark = T.Fill(f, "BORDER", "well", 1)
    dark:SetPoint("TOPLEFT", 1, -1); dark:SetPoint("BOTTOMRIGHT", -1, 1)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetPoint("TOPLEFT", 2, -2); f.tex:SetPoint("BOTTOMRIGHT", -2, 2)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    function f:SetTexture(p) self.tex:SetTexture(p) end
    return f
end

function T.Text(parent, style, colour, justify, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    track(fs, style)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return T.Tint(fs, colour or "text")
end

-- Several lines at most, then the game cuts it
function T.Wrap(fs, width, lines)
    fs:SetWidth(width)
    fs:SetWordWrap(true)
    fs:SetJustifyV("TOP")
    fs:SetSpacing(3)
    if fs.SetMaxLines then fs:SetMaxLines(lines) end
    return fs
end

function T.Line(parent, alpha, layer)
    local t = T.Fill(parent, layer or "BORDER", "line", alpha or 0.18)
    t:SetHeight(1)
    return t
end

function T.Card(parent, colour)
    local f = CreateFrame("Frame", nil, parent)
    f.fill = round(f, colour or "card", 0.92, -2)
    f.edge = edge(f, "line", 0.24, 0)
    return f
end

function T.Tip(frame, fn)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        fn(self, GameTooltip)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The whole of the texts that are cut off on screen, in a tooltip. The first one
-- is its title, cut or not. Nothing is cut: no tooltip.
-- under: the tooltip hangs below the cut text, for frames much wider than their words
local function showFull(frame, under, texts)
    local first, title = nil, texts[1]
    for _, fs in ipairs(texts) do
        if fs:IsVisible() and fs:IsTruncated() then
            if not first then
                first = fs
                GameTooltip:SetOwner(frame, under and "ANCHOR_NONE" or "ANCHOR_RIGHT")
                if under then
                    GameTooltip:ClearAllPoints()
                    GameTooltip:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -6)
                end
                GameTooltip:AddLine(title:GetText(), 1, 1, 1, true)
            end
            local c = T.C.dim
            if fs ~= title then GameTooltip:AddLine(fs:GetText(), c[1], c[2], c[3], true) end
        end
    end
    if first then GameTooltip:Show()
    elseif GameTooltip:GetOwner() == frame then GameTooltip:Hide() end
end
T.ShowFull = showFull

function T.Full(frame, under, texts)
    frame:HookScript("OnEnter", function(self) showFull(self, under, texts) end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
    -- a plain frame only watches the mouse: clicks and drags still reach the window
    if frame:GetObjectType() == "Frame" then
        frame:SetMouseMotionEnabled(true)
        frame:SetMouseClickEnabled(false)
    end
end

local function click()
    if SOUNDKIT then D.SafeCall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
end

-------------------------------------------------------------------------------
--  Buttons
--  gold: the one thing to do next. plain: the rest. quiet: no box until hover.
-------------------------------------------------------------------------------
local LOOK = {
    gold  = { fill = "gold", a = 1, words = "ink", line = 0, hover = 0.22 },
    plain = { fill = "raised", a = 1, words = "text", line = 0.30, hover = 0.08 },
    quiet = { fill = "raised", a = 0, words = "dim", line = 0, hover = 0.08 },
}

-- Dresses any button frame, also one made elsewhere
function T.Dress(b, text, kind, glyph)
    b.fill = round(b, "raised", 1, 0)
    b.edge = edge(b, "line", 0.3, 0)
    b.glow = round(b, "text", 1, 1, "ARTWORK")
    b.glow:SetAlpha(0)
    b.down = round(b, "well", 1, 2, "ARTWORK")
    b.down:SetAlpha(0)
    b.text = T.Text(b, "strong", "text", "CENTER")
    if glyph then
        b.glyph = T.Glyph(b, glyph, 16, "text", "OVERLAY")
        b.glyph:SetPoint("RIGHT", b.text, "LEFT", -6, 0)
    end
    b.text:SetPoint("CENTER", glyph and 11 or 0, 0)
    b.text:SetText(text or "")
    function b:Paint()
        local k = LOOK[self.kind]
        local dead = self.dead
        self.fill:SetColor(dead and "raised" or k.fill, dead and k.a * 0.45 or k.a)
        self.edge:SetColor("line", dead and k.line * 0.5 or k.line)
        T.Tint(self.text, dead and "faint" or k.words)
        if self.glyph then T.Tint(self.glyph, dead and "faint" or k.words) end
        local flat = self.kind == "gold" and not dead
        if self.text._dsFlat ~= flat then self.text._dsFlat = flat; applyFont(self.text) end
    end
    function b:SetKind(v) if self.kind ~= v then self.kind = v; self:Paint() end end
    function b:SetDead(v) self.dead = v and true or nil; self:Paint() end
    b.kind = kind or "plain"
    b:Paint()
    b:HookScript("OnEnter", function(self) if not self.dead then fade(self.glow, LOOK[self.kind].hover) end end)
    b:HookScript("OnLeave", function(self) fade(self.glow, 0); self.down:SetAlpha(0) end)
    b:HookScript("OnMouseDown", function(self) if not self.dead then self.down:SetAlpha(0.25) end end)
    b:HookScript("OnMouseUp", function(self) self.down:SetAlpha(0) end)
    return b
end

-- width nil: as wide as its words
function T.Button(parent, text, width, height, onClick, kind, glyph)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 60, height or 28)
    T.Dress(b, text, kind, glyph)
    local function fit(self)
        if not width then self:SetWidth(floor(self.text:GetStringWidth() + 0.5) + (glyph and 46 or 26)) end
    end
    function b:SetLabel(s) if self.text:GetText() ~= s then self.text:SetText(s); fit(self) end end
    b.Fit = fit
    fit(b)
    if not width then fitted[#fitted + 1] = b end
    b:SetScript("OnClick", function(self, ...) click(); if onClick then onClick(self, ...) end end)
    b:SetScript("OnEnable", function(self) self:SetDead(false) end)
    b:SetScript("OnDisable", function(self) self:SetDead(true) end)
    return b
end

-- A button that opens a menu to pick one from. rows() gives { label, note, tip, on, dead, click }.
-- One menu is open at a time; a click anywhere else closes it.
local menu
local ROW_H = 30
local function buildMenu()
    menu = CreateFrame("Button", nil, UIParent)
    menu:SetAllPoints(UIParent)
    menu:SetFrameStrata("FULLSCREEN")
    menu:RegisterForClicks("AnyDown")
    menu:SetScript("OnClick", function() menu:Hide() end)
    menu:SetScript("OnHide", function() menu:Hide(); menu.owner = nil end)
    menu.panel = CreateFrame("Frame", nil, menu)
    menu.panel:EnableMouse(true)
    menu.panel:SetClampedToScreen(true)
    T.Slice(menu.panel, "shadow", 26, 0.47, "BACKGROUND", -8, 14):SetColor({ 0, 0, 0 }, 0.7)
    round(menu.panel, "bottom", 1, -2)     -- solid on every background
    round(menu.panel, "card", 1, -1)
    edge(menu.panel, "line", 0.6, 0)
    menu.rows = {}
end

local function menuRow(i)
    local r = CreateFrame("Button", nil, menu.panel)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_H); r:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * ROW_H)
    r.box = CreateFrame("Frame", nil, r)
    r.box:SetSize(16, 16)
    r.box:SetPoint("LEFT", 10, 0)
    round(r.box, "well", 1, 0)
    r.box.on = round(r.box, "accent", 1, 1)
    edge(r.box, "line", 0.5, 2)
    r.tick = T.Glyph(r.box, "check", 14, "ink", "OVERLAY")
    r.tick:SetPoint("CENTER")
    T.OnAccent(function(cr, cg, cb)
        r.box.on:SetColor({ cr, cg, cb }, 1)
        T.Tint(r.tick, T.OnFill(cr, cg, cb))
    end)
    r.name = T.Text(r, "body")
    r.name:SetPoint("LEFT", 36, 0)
    r.note = T.Text(r, "cap", "faint", "RIGHT")
    r.note:SetPoint("RIGHT", -10, 0)
    T.Hover(r)
    r:SetScript("OnClick", function(self)
        if self.item.dead then return end
        click()
        self.item.click()
        menu:Hide()
    end)
    r:HookScript("OnEnter", function(self)
        if not self.item.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.item.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    r:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

function T.Drop(parent, height, rows)
    local b
    b = T.Button(parent, "", nil, height, function()
        if not menu then buildMenu() end
        function menu:Fill()
            local list, wide = rows(), 150
            for i = 1, max(#list, #self.rows) do
                local it = list[i]
                self.rows[i] = self.rows[i] or menuRow(i)
                local r = self.rows[i]
                r:SetShown(it ~= nil)
                if it then
                    r.item = it
                    r.name:SetText(it.label)
                    r.note:SetText(it.note or "")
                    T.Tint(r.name, it.dead and "faint" or "text")
                    r.box:SetAlpha(it.dead and 0.35 or 1)
                    r.box.on:SetShown(it.on)
                    r.tick:SetShown(it.on)
                    wide = max(wide, r.name:GetStringWidth() + r.note:GetStringWidth() + 80)
                end
            end
            self.panel:SetSize(wide, max(1, #list) * ROW_H + 8)
        end
        menu:SetParent(b)          -- closes with its window, and has its scale
        menu:SetFrameStrata("FULLSCREEN")
        menu.panel:ClearAllPoints()
        menu.panel:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -4)
        menu.owner = b
        menu:Fill()
        menu:Show()
    end, "plain", "choose")
    return b
end

function T.IconButton(parent, glyph, size, onClick, tip, hot)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.back = round(b, "text", 1, 0)
    b.back:SetAlpha(0)
    b.glyph = T.Glyph(b, glyph, 16, "dim")
    b.glyph:SetPoint("CENTER")
    b:SetScript("OnEnter", function(self) fade(self.back, 0.09); T.Tint(self.glyph, hot or "text") end)
    b:SetScript("OnLeave", function(self) fade(self.back, 0); T.Tint(self.glyph, "dim") end)
    b:SetScript("OnClick", function(self, ...) click(); onClick(self, ...) end)
    if tip then T.Tip(b, function(_, t) t:AddLine(type(tip) == "function" and tip() or tip, 1, 1, 1, true) end) end
    return b
end

-- The knob of a switch that is on: dark on a very light accent, or it disappears
local function knobColour()
    local r, g, b = T.GetAccent()
    return 0.2126 * r ^ 2.2 + 0.7152 * g ^ 2.2 + 0.0722 * b ^ 2.2 > 0.6 and "well" or "text"
end

function T.Switch(parent, getter, setter)
    local c = CreateFrame("CheckButton", nil, parent)
    c:SetSize(38, 20)
    c.off = pill(c, 20, "raised", "BACKGROUND", 0)
    c.on = pill(c, 20, "raised", "BACKGROUND", 1)
    T.OnAccent(function(r, g, b) c.on:SetColor({ r, g, b }, 0.9) end)
    c.knob = T.Art(c, "circle", 14, 14, "ARTWORK", 1)
    local function paint()
        local a, z, p = T.C.faint, T.C[knobColour()], c._dsP
        c.knob:SetVertexColor(a[1] + (z[1] - a[1]) * p, a[2] + (z[2] - a[2]) * p, a[3] + (z[3] - a[3]) * p, 1)
    end
    local function place(p)
        c._dsP = p
        c.on:SetAlpha(p)
        c.knob:ClearAllPoints()
        c.knob:SetPoint("LEFT", 3 + 18 * p, 0)
        paint()
    end
    function c:Refresh()
        local v = getter() and true or false
        self:SetChecked(v)
        local to, from = v and 1 or 0, self._dsP
        if from == nil or not self:IsVisible() then place(to)
        elseif from ~= to and self._dsTo ~= to then T.Move(self, 0.16, function(p) place(from + (to - from) * p) end) end
        self._dsTo = to
    end
    c:SetScript("OnClick", function(self)
        click()
        setter(self:GetChecked() and true or false)
        self:Refresh()
    end)
    c:Refresh()
    T.OnAccent(paint)          -- also runs after a change of theme
    return c
end

-- One of a few: values = { { value, label }, ... }
function T.Choice(parent, values, cell, getter, setter)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(cell * #values + 4, 28)
    round(f, "well", 0.9, -1)
    edge(f, "line", 0.24, 0)
    f.cells = {}
    for i, v in ipairs(values) do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(cell, 24)
        b:SetPoint("LEFT", 2 + (i - 1) * cell, 0)
        b.back = round(b, "accent", 1, 0)
        b.text = T.Text(b, "body", "dim", "CENTER")
        b.text:SetPoint("CENTER")
        b.text:SetText(v[2])
        b:SetScript("OnClick", function() click(); setter(v[1]); f:Refresh() end)
        f.cells[i] = b
    end
    function f:Refresh()
        for i, v in ipairs(values) do
            local on = getter() == v[1]
            self.cells[i].back:SetShown(on)
            local text, words = self.cells[i].text, on and T.OnFill(T.GetAccent()) or "dim"
            T.Tint(text, words)
            local flat = words == "ink"          -- no shadow under dark words
            if (text._dsFlat or false) ~= flat then text._dsFlat = flat; applyFont(text) end
        end
    end
    T.OnAccent(function(r, g, b)
        for _, c in ipairs(f.cells) do c.back:SetColor({ r, g, b }, 0.9) end
        f:Refresh()
    end)
    return f
end

function T.Slider(parent, width, minV, maxV, step, getter, setter, fmt)
    local s = CreateFrame("Slider", nil, parent)
    s:SetSize(width, 20)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    pill(s, 6, "raised", "BACKGROUND", 0)
    s:SetThumbTexture(MEDIA .. "circle")
    local thumb = s:GetThumbTexture()
    thumb:SetSize(16, 16)
    T.Tint(thumb, "text")
    local fill = T.Fill(s, "BORDER", "accent", 1)
    fill:SetHeight(4)
    fill:SetPoint("LEFT", 2, 0); fill:SetPoint("RIGHT", thumb, "CENTER")
    T.OnAccent(function(r, g, b) fill:SetVertexColor(r, g, b, 0.9) end)
    s.value = T.Text(s, "strong", "text", "RIGHT")
    s.value:SetPoint("RIGHT", s, "LEFT", -12, 0)
    s:SetScript("OnValueChanged", function(self, v)
        v = floor(v * 100 + 0.5) / 100
        self.value:SetText(fmt(v))
        if self.ready then setter(v) end
    end)
    function s:Refresh()
        self.ready = nil
        self:SetValue(getter())
        self.value:SetText(fmt(getter()))
        self.ready = true
    end
    s:Refresh()
    return s
end

-- A text field. bare: its box only shows under the mouse or while typing.
local fieldFont = 0
function T.Field(parent, width, height, hint, bare, name)
    local eb = CreateFrame("EditBox", name, parent)
    eb:SetSize(width, height)
    eb:SetAutoFocus(false)
    fieldFont = fieldFont + 1    -- a box never shares its font object
    eb._dsField = fieldFont
    track(eb, bare and "sub" or "body")
    T.Tint(eb, bare and "dim" or "text")
    eb:SetTextInsets(bare and 6 or 10, bare and 6 or 10, 0, 0)
    eb.back = round(eb, "well", 0.85, -1)
    eb.edge = edge(eb, "line", 0.30, 0)
    eb.lit = edge(eb, "accent", 1, 1)
    eb.lit:SetAlpha(0)
    T.OnAccent(function(r, g, b) eb.lit:SetColor({ r, g, b }, 0.9) end)
    if bare then eb.back:SetShown(false); eb.edge:SetShown(false) end
    local function box(self, over)
        if not bare then return end
        local on = over or self:HasFocus() or false
        self.back:SetShown(on); self.edge:SetShown(on)
    end
    eb.hint = T.Text(eb, bare and "sub" or "body", "faint")
    -- one side and a width: text held on both sides and written before its
    -- window shows can stay blank
    eb.hint:SetPoint("LEFT", bare and 6 or 10, 0)
    eb.hint:SetWidth(width - (bare and 12 or 20))
    eb.hint:SetText(hint or "")
    local function empty(self) self.hint:SetShown(self:GetText() == "" and not self:HasFocus()) end
    eb:SetScript("OnEnter", function(self) box(self, true) end)
    eb:SetScript("OnLeave", function(self) box(self) end)
    T.Full(eb, false, { eb.hint })
    eb:SetScript("OnEditFocusGained", function(self) fade(self.lit, 1); box(self); empty(self) end)
    eb:SetScript("OnTextChanged", empty)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    -- save(text) runs when the writing is done
    function eb:OnDone(save)
        self:SetScript("OnEditFocusLost", function(s) save(s:GetText()); fade(s.lit, 0); box(s); empty(s) end)
    end
    eb:OnDone(function() end)
    empty(eb)
    return eb
end

-------------------------------------------------------------------------------
--  Lists and pages that scroll
-------------------------------------------------------------------------------
local function scrollBar(parent)
    local sb = CreateFrame("Slider", nil, parent)
    sb:SetOrientation("VERTICAL")
    sb:SetWidth(8)
    sb:SetMinMaxValues(0, 0)
    sb:SetValue(0)
    sb:SetThumbTexture(WHITE)
    local t = sb:GetThumbTexture()
    t:SetSize(3, 36)
    T.Tint(t, "line", 0.55)
    return sb
end

-- Rows in one card. rowHeight: a number, or a function of the item.
-- make(parent) -> row; fill(row, item)
function T.List(parent, rowHeight, make, fill)
    local list = T.Card(parent)
    list.rows, list.items, list.offset = {}, {}, 0
    local sb = scrollBar(list)
    sb:SetValueStep(1)
    if sb.SetObeyStepOnDrag then sb:SetObeyStepOnDrag(true) end
    sb:SetPoint("TOPRIGHT", -2, -8)
    sb:SetPoint("BOTTOMRIGHT", -2, 8)

    local function tall(item) return type(rowHeight) == "function" and rowHeight(item) or rowHeight end

    -- how much room all rows need
    function list:Need()
        local h = 4
        for _, item in ipairs(self.items) do h = h + tall(item) end
        return h
    end

    function list:Refresh()
        local room, items = self:GetHeight() - 4, self.items
        -- the last row that can be the first one on screen
        local last, h = #items, 0
        while last > 0 and (last == #items or h + tall(items[last]) <= room) do
            h, last = h + tall(items[last]), last - 1
        end
        self.offset = min(self.offset, last)
        sb.busy = true
        sb:SetMinMaxValues(0, last)
        sb:SetValue(self.offset)
        sb.busy = nil
        sb:SetShown(last > 0)
        local y, i = 0, 1
        while true do
            local item = items[i + self.offset]
            local rh = item and tall(item)
            if not item or i > 1 and y + rh > room then break end
            local row = self.rows[i]
            if not row then
                row = make(self)
                row.rule = T.Line(row, 0.16)
                row.rule:SetPoint("BOTTOMLEFT", row.inset or 14, 0)
                row.rule:SetPoint("BOTTOMRIGHT", -14, 0)
                row:SetPoint("RIGHT", self, "RIGHT", -1, 0)
                self.rows[i] = row
            end
            row:SetHeight(rh)
            row:SetPoint("TOPLEFT", 1, -2 - y)
            row:Show()
            local under = items[i + self.offset + 1]
            y, i = y + rh, i + 1
            row.rule:SetShown(under ~= nil and y + tall(under) <= room)
            fill(row, item)
        end
        for n = i, #self.rows do self.rows[n]:Hide() end
    end
    function list:SetItems(items) self.items = items; self:Refresh() end
    sb:SetScript("OnValueChanged", function(_, v)
        if sb.busy then return end
        list.offset = floor(v + 0.5)
        list:Refresh()
    end)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, d) self.offset = max(0, self.offset - d); self:Refresh() end)
    list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
    return list
end

-- The light behind a row under the mouse; also counts its buttons
function T.Hover(row, ...)
    row.light = T.Fill(row, "BACKGROUND", "text", 1, 1)
    row.light:SetAllPoints()
    row.light:SetAlpha(0)
    row.light._dsA = 0
    for _, f in ipairs({ row, ... }) do
        f:HookScript("OnEnter", function() fade(row.light, 0.045) end)
        f:HookScript("OnLeave", function() fade(row.light, 0) end)
    end
end

-- A page taller than its window. Build in .body, then call SetTall(height)
function T.Scroll(parent)
    local sf = CreateFrame("ScrollFrame", nil, parent)
    sf.body = CreateFrame("Frame", nil, sf)
    sf.body:SetSize(100, 100)
    sf:SetScrollChild(sf.body)
    local sb = scrollBar(parent)
    sb:SetPoint("TOPLEFT", sf, "TOPRIGHT", 6, 0)
    sb:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 6, 0)
    sb:SetScript("OnValueChanged", function(_, v) sf:SetVerticalScroll(v) end)
    function sf:SetTall(h)
        self.body:SetSize(self:GetWidth(), h)
        if self.UpdateScrollChildRect then self:UpdateScrollChildRect() end
        self:SetOver(h - self:GetHeight())
    end
    function sf:SetOver(over)              -- how much of it is out of sight
        over = max(0, over)
        sb:SetMinMaxValues(0, over)
        sb:SetShown(over > 0)
        self.over = over
    end
    function sf:To(v) sb:SetValue(max(0, min(self.over or 0, v))) end
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(_, d)
        local from = sb:GetValue()
        local to = max(0, min(sf.over or 0, (sf.to or from) - d * 60))
        sf.to = to
        T.Move(sf, 0.18, function(p) sb:SetValue(from + (to - from) * p); if p >= 1 then sf.to = nil end end)
    end)
    return sf
end

-------------------------------------------------------------------------------
--  Windows
-------------------------------------------------------------------------------
function T.SavePosition(frame, store)
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if not point then return end
    store.pos = { point = point, relPoint = relPoint, x = floor(x + 0.5), y = floor(y + 0.5) }
end

function T.ApplyPosition(frame, store, defPoint, defX, defY)
    frame:ClearAllPoints()
    local p = store.pos
    if p and p.point then
        frame:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
    else
        frame:SetPoint(defPoint or "CENTER", UIParent, defPoint or "CENTER", defX or 0, defY or 0)
    end
end

local function unlockMode()
    if not (T.HasEUI() and EllesmereUI.IsUnlockModeActive) then return false end
    local ok, active = pcall(EllesmereUI.IsUnlockModeActive, EllesmereUI)
    return ok and active
end

local function paintWindow(w)
    if custom and not w.shelled then
        w.shelled = pcall(T.skin.Shell, w.shell, { noTopBar = true, noBorder = true })
    end
    local theirs = custom and w.shelled or false
    w.shell:SetShown(theirs)
    w.metal:SetShown(not theirs)
    gradient(w.back, "VERTICAL", T.C.top, D.P.windowAlpha, T.C.bottom, D.P.windowAlpha)
end

-- opts: name, width, height, store (.pos), strata, defPoint/defX/defY, corner
-- (size of the corner pieces), escape, kind ("Button" for one that takes clicks).
-- Everything in the window goes on its .body
function T.Window(opts)
    local w = CreateFrame(opts.kind or "Frame", opts.name, UIParent)
    w:SetSize(opts.width, opts.height)
    w:SetFrameStrata(opts.strata or "MEDIUM")
    w:SetToplevel(true)
    w:SetClampedToScreen(true)
    w:EnableMouse(true)
    w:SetScale(D.P.scale or 1)
    w:Hide()

    -- From the bottom up, each on a level of its own so nothing covers the words:
    -- the shadow; EllesmereUI's background (an empty frame, because its shell
    -- fades whatever sits on the frame it gets) or our own metal; the content.
    T.Slice(w, "shadow", 26, 0.47, "BACKGROUND", -8, 18):SetColor({ 0, 0, 0 }, 0.7)
    local function layer(above)
        local f = CreateFrame("Frame", nil, w)
        f:SetAllPoints()
        f:SetFrameLevel(w:GetFrameLevel() + above)
        return f
    end
    w.shell, w.metal, w.body = layer(1), layer(1), layer(2)
    w.shell:Hide()
    w.back = w.metal:CreateTexture(nil, "BACKGROUND", nil, -7)
    w.back:SetTexture(WHITE)
    w.back:SetAllPoints()
    w.grain = w.metal:CreateTexture(nil, "BACKGROUND", nil, -6)
    w.grain:SetTexture(MEDIA .. "grain", "REPEAT", "REPEAT")
    w.grain:SetHorizTile(true); w.grain:SetVertTile(true)
    w.grain:SetAllPoints()
    T.Tint(w.grain, "line", 0.045)

    -- a dark line, a light line, and the corners
    local top = CreateFrame("Frame", nil, w)
    top:SetAllPoints()
    top:SetFrameLevel(w:GetFrameLevel() + 8)
    for _, l in ipairs({ { 1, "well", 1 }, { 0, "line", 0.55 } }) do
        local o = l[1]
        local function side(a, b, vertical)
            local t = T.Fill(top, "BORDER", l[2], l[3], o)
            local function pin(p)
                t:SetPoint(p, w, p, p:find("LEFT") and -o or o, p:find("TOP") and o or -o)
            end
            pin(a); pin(b)
            if vertical then t:SetWidth(1) else t:SetHeight(1) end
        end
        side("TOPLEFT", "TOPRIGHT"); side("BOTTOMLEFT", "BOTTOMRIGHT")
        side("TOPLEFT", "BOTTOMLEFT", true); side("TOPRIGHT", "BOTTOMRIGHT", true)
    end
    local cs = opts.corner or 28
    for p, c in pairs({ TOPLEFT = { 0, 1, 0, 1 }, TOPRIGHT = { 1, 0, 0, 1 }, BOTTOMLEFT = { 0, 1, 1, 0 }, BOTTOMRIGHT = { 1, 0, 1, 0 } }) do
        local t = T.Art(top, "corner", cs, cs, "ARTWORK", 1)
        t:SetTexCoord(c[1], c[2], c[3], c[4])
        t:SetPoint(p)
        T.Tint(t, "corner", 0.8)
    end

    w:SetMovable(true)
    function w.Drag(handle)
        handle:EnableMouse(true)
        handle:RegisterForDrag("LeftButton")
        handle:SetScript("OnDragStart", function()
            if unlockMode() then return end
            w.moving = true
            w:StartMoving()
        end)
        handle:SetScript("OnDragStop", function()
            if not w.moving then return end
            w.moving = nil
            w:StopMovingOrSizing()
            T.SavePosition(w, opts.store)
        end)
    end
    w.Drag(w)
    function w.Place() T.ApplyPosition(w, opts.store, opts.defPoint, opts.defX, opts.defY) end
    w.Place()

    if opts.escape then
        if not (T.HasEUI() and EllesmereUI.RegisterEscapeClose and pcall(EllesmereUI.RegisterEscapeClose, w)) then
            tinsert(UISpecialFrames, opts.name)
        end
    end
    windows[#windows + 1] = w
    paintWindow(w)
    return w
end

-- The accent's light lying on a line
function T.Glow(parent, line, width, x)
    local g = T.Art(parent, "glow", width, 34, "BACKGROUND", 3)
    g:SetPoint("BOTTOM", line, "TOPLEFT", x, 0)
    local bright = T.Art(parent, "glow", width, 2, "ARTWORK", 3)
    bright:SetPoint("CENTER", line, "LEFT", x, 0)
    T.OnAccent(function(r, gg, b)
        g:SetVertexColor(r, gg, b, 0.20)
        bright:SetVertexColor(r, gg, b, 0.95)
    end)
end

-- Does EllesmereUI paint our windows? Only with a Custom Color background.
local function customColour()
    local S = T.skin
    if not (S and T.HasEUI() and S.Shell and S.GetStyle) then return false end
    local ok, on = pcall(S.IsEnabled)
    local ok2, style = pcall(S.GetStyle)
    return ok and on and ok2 and style == "modern" or false
end

-- Another theme: new values in the same tables, then everything painted with one
-- of them is painted again. What is faded in or out stays so.
local themed = "brown"
local function useTheme()
    local name = THEMES[D.P.theme] and D.P.theme or "brown"
    if name == themed then return false end
    themed = name
    for key, h in pairs(THEMES[name]) do
        local c, new = T.C[key], hex(h)
        c[1], c[2], c[3] = new[1], new[2], new[3]
    end
    for key, colour in pairs(INLINE) do T.HEX[key] = code(unpack(T.C[colour])) end
    for obj, p in pairs(painted) do
        if obj.SetColor then obj:SetColor(p[1], p[2])
        else
            T.Tint(obj, p[1], p[2])
            if obj._dsA then obj:SetAlpha(obj._dsA) end    -- a new colour also resets the alpha
        end
    end
    return true
end

local last
function T.RefreshLooks()
    if not D.P then return end
    local r, g, b = T.GetAccent()
    T.HEX.accent = code(r, g, b)
    D.PREFIX = T.Color("accent", "Drop") .. "sy: "
    local was = custom
    custom = customColour()
    if custom ~= was then
        for obj, p in pairs(painted) do
            if TONES[p[1]] then (obj.SetColor or T.Tint)(obj, p[1], p[2]) end
        end
    end
    useTheme()
    for _, fn in ipairs(accentHooks) do
        local ok, err = pcall(fn, r, g, b)
        if not ok then D.Error("colours", err) end
    end
    for _, w in ipairs(windows) do paintWindow(w) end
    -- texts with inline colour codes are written again by their owners
    local path, flag, shadow = fontFor("SemiBold", "nameplates")
    local now = table.concat({ themed, T.HEX.accent, tostring(path), flag, tostring(shadow) }, "|")
    if last and last ~= now then D.Fire("LOOKS_CHANGED") end
    last = now
end

-- Fonts load a little after login, and until then text can stay blank or be
-- measured wrong: set them again, words included.
function T.RefreshFonts()
    for _, fs in ipairs(strings) do
        applyFont(fs)
        if fs.GetText and not fs.HasFocus then
            local t = fs:GetText()
            if t and t ~= "" then fs:SetText(""); fs:SetText(t) end
        end
    end
    for _, b in ipairs(fitted) do b:Fit() end
end

-- Every window back to its saved place, or its first one after a reset
function T.Replace()
    for _, w in ipairs(windows) do w.Place() end
end

function T.Rescale()
    for _, w in ipairs(windows) do w:SetScale(D.P.scale or 1) end
end

-------------------------------------------------------------------------------
--  A question before something that can't be taken back
-------------------------------------------------------------------------------
local ask
function T.Ask(head, line, yes, onYes, no)
    if not ask then
        ask = T.Window({ name = "Dropsy_Ask", width = 372, height = 138, store = {}, defPoint = "CENTER", defY = 80,
            strata = "FULLSCREEN_DIALOG", corner = 22, escape = true })
        ask.head = T.Text(ask.body, "head")
        ask.head:SetPoint("TOPLEFT", 20, -18)
        ask.head:SetWidth(332)
        ask.line = T.Wrap(T.Text(ask.body, "sub", "dim"), 332, 2)
        ask.line:SetPoint("TOPLEFT", 20, -41)
        ask.yes = T.Button(ask.body, "", nil, 30, function() ask:Hide(); ask.onYes() end, "gold")
        ask.yes:SetPoint("BOTTOMLEFT", 20, 16)
        ask.no = T.Button(ask.body, "", nil, 30, function() ask:Hide() end, "quiet")
        ask.no:SetPoint("LEFT", ask.yes, "RIGHT", 6, 0)
    end
    ask.head:SetText(head)
    ask.line:SetText(line)
    ask.yes:SetLabel(yes)
    ask.no:SetLabel(no or "Cancel")
    ask.onYes = onYes
    ask:Show()
    ask:Raise()
    T.Move(ask, 0.2, function(p) ask:SetAlpha(p) end)
end

T.HEX.accent = code(T.GetAccent())

D.On("DB_READY", function()
    T.RefreshLooks()
    if not (T.HasEUI() and EllesmereUI.RegisterSkin) then return end
    -- runs at login, unless Dropsy is off under EllesmereUI's Third-Party Addons
    pcall(EllesmereUI.RegisterSkin, "Dropsy", function(S)
        T.skin = S
        if S.OnLooksChanged then pcall(S.OnLooksChanged, T.RefreshLooks) end
        T.RefreshLooks()
    end)
end)

D.On("LOGIN", function()
    if T.HasEUI() then
        if EllesmereUI.RegAccent then
            pcall(EllesmereUI.RegAccent, { type = "callback", fn = function() T.RefreshLooks() end })
        end
        -- the accent and font can change in its options window
        if EllesmereUI.RegisterOnHide then
            pcall(EllesmereUI.RegisterOnHide, EllesmereUI, function() T.RefreshLooks(); T.RefreshFonts() end)
        end
    end
    for _, s in ipairs({ 1, 4, 12 }) do
        C_Timer.After(s, function() T.RefreshLooks(); T.RefreshFonts() end)
    end
end)
