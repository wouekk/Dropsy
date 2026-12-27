-- Dropsy beside EllesmereUI: accent, background and font. Run: python3 tests/run.py
local W = dofile("tests/wowstub.lua")
local failures, passes = 0, 0
local function ok(label, cond, extra)
    if cond then passes = passes + 1 else failures = failures + 1; print("FAIL: " .. label .. (extra ~= nil and ("  [" .. tostring(extra) .. "]") or "")) end
end
local function near(a, b) return type(a) == "number" and math.abs(a - b) < 1e-6 end
local function isColor(o, r, g, b) local c = rawget(o, "_color"); return c and near(c[1], r) and near(c[2], g) and near(c[3], b) end
local function font(o) return rawget(o, "_font") or {} end

-- EllesmereUI as its docs describe it, with this install's settings
local acc = { r = 0.047, g = 0.824, b = 0.616 }
local cfg = { font = "Fonts\\SYSTEM.TTF", outline = "", shadow = true }
local calls, looks, accents, hides, skins = {}, {}, {}, {}, {}
EllesmereUI = {
    GetAccentColor = function() return acc.r, acc.g, acc.b end,
    GetFontPath = function(key) if key == "nameplates" and cfg.npFont then return cfg.npFont end return cfg.font end,
    GetFontOutlineFlag = function() return cfg.outline end,
    GetFontUseShadow = function() return cfg.shadow end,
    RegAccent = function(e) accents[#accents + 1] = e.fn end,
    RegisterOnHide = function(self, fn) assert(self == EllesmereUI); hides[#hides + 1] = fn end,
    RegisterSkin = function(name, fn) skins[name] = fn; return true end,
    PP = { borders = {}, CreateBorder = function(f, r, g, b, a) EllesmereUI.PP.borders[f] = { r, g, b, a } end,
        SetBorderColor = function(f, r, g, b, a) EllesmereUI.PP.borders[f] = { r, g, b, a } end },
}
local style, on = "eui", true
local S = { apiVersion = 4, Shell = function(f, o) calls[f] = o end, IsEnabled = function() return on end, GetStyle = function() return style end,
    OnLooksChanged = function(fn) looks[#looks + 1] = fn end }

W.items = { [873] = { name = "Staff of Jordan", q = 4, c = 2 } }
W.addons.ForeverDB = { Version = "v1", onLoad = function() ForeverDB = { meta = {}, drop = { [873] = { 1001, 8 } }, npc = { [1001] = { "Some Mob", "", 34, 35, 1 } }, item = { [873] = { "Staff of Jordan", 4, 0, 0, 2, 10 } } } end }
local ns = {}
for line in io.lines("Dropsy.toc") do
    line = line:gsub("\r", "")
    if line ~= "" and not line:match("^##") then assert(loadfile((line:gsub("\\", "/"))))("Dropsy", ns) end
end
local D = Dropsy
local T = D.Theme
W.fire("ADDON_LOADED", "Dropsy")
ok("registered with EUI's skinning API", type(skins.Dropsy) == "function")
W.fire("PLAYER_LOGIN")
skins.Dropsy(S)
W.flush()
D.Index.BuildNow()
W.flush()
ok("accent is EUI's", T.HEX.accent == "ff0cd29d", T.HEX.accent)
ok("chat prefix in the accent", D.PREFIX:find("|cff0cd29d", 1, true), D.PREFIX)

D.Fire("TEST", "")
W.flush()
D.Fire("TOGGLE_BROWSER"); D.Fire("BROWSER_SHOW_MOB", -9001); D.Fire("TEST", "alert")
local win, toast = Dropsy_Browser, Dropsy_Toast
ok("our own metal on EUI's background", win.metal:IsShown() and not win.shell:IsShown() and calls[win.shell] == nil)
ok("our own font unless switched on", font(win.title)[1]:find("Inter-SemiBold", 1, true) and font(win.title)[3] == "", font(win.title)[1])
ok("time left in the accent", isColor(toast.time, acc.r, acc.g, acc.b))

-- a Custom Color background, chosen while the window is open
style = "modern"
hides[1]()
ok("Custom Color: EUI paints an empty frame of the window", win.shell:IsShown() and not win.metal:IsShown() and calls[win.shell].noTopBar and calls[win.shell].noBorder)
ok("the popup too", toast.shell:IsShown() and calls[toast.shell] ~= nil)
ok("never the window itself", calls[win] == nil and calls[toast] == nil)
local knob = win.search.back[1]
ok("surfaces turn see-through", isColor(knob, 0, 0, 0) and near(knob:GetAlpha(), 0.4), knob:GetAlpha())
on = false
looks[1]()
ok("skinning turned off: our metal again", win.metal:IsShown() and not win.shell:IsShown() and near(knob:GetAlpha(), 0.85))
on, style = true, "eui"

-- nameplates and the font switch
cfg.npFont = "Fonts\\PLATES.TTF"
W.units.nameplate1 = { name = "Dropsy Test Sorcerer", level = 34 }
D.Plates.Update("nameplate1")
local function badge() for _, f in ipairs(W.frames) do local n = rawget(f, "_name"); if n and n:find("^Dropsy_PlateBadge") and rawget(f, "_parent") == W.plates.nameplate1 then return f end end end
ok("badge in our font with an outline", badge() and font(badge().text)[1]:find("Inter", 1, true) and font(badge().text)[3] == "OUTLINE")
D.P.euiFont = true
cfg.font, cfg.outline, cfg.shadow = "Fonts\\OTHER.TTF", "OUTLINE, SLUG", false
hides[1]()
ok("EUI's font, outline and shadow", font(win.title)[1] == cfg.font and font(win.title)[3] == "OUTLINE, SLUG")
ok("no shadow when EUI has none", rawget(win.title, "_shadow") == 0, rawget(win.title, "_shadow"))
win.title:SetText("\208\152\208\178\208\176\208\189")
ok("a Cyrillic name leaves EUI's font for the game's", font(win.title)[1] == "Fonts\\FRIZQT___CYR.TTF", font(win.title)[1])
D.Plates.Update("nameplate1")
ok("badge in EUI's nameplate font", font(badge().text)[1] == cfg.npFont, font(badge().text)[1])

-- live accent
looks[1]()
local fired = 0
D.On("LOOKS_CHANGED", function() fired = fired + 1 end)
looks[1]()
ok("lists not rebuilt when nothing changed", fired == 0)
acc.r, acc.g, acc.b = 1, 0.5, 0
accents[1]()
ok("new accent reaches open windows", isColor(toast.time, 1, 0.5, 0) and T.HEX.accent == "ffff8000" and fired == 1, T.HEX.accent)
ok("words on the accent: dark on light, light on dark", T.OnFill(1, 0.8, 0.2) == "ink" and T.OnFill(0.1, 0.2, 0.6) == "text" and T.OnFill(0.05, 0.82, 0.62) == "ink")

-- settings saved by 0.4.x
DropsyDB = { version = 1, profile = { look = "halo", windowAlpha = 0.7, value = { jackpot = 5 } }, follow = { x = { name = "X", t = 1 } } }
D.InitDB()
ok("old settings kept, old look dropped", D.P.look == nil and D.P.windowAlpha == 0.96 and D.P.value.jackpot == 5 and DropsyDB.follow.x and DropsyDB.version == 3)
print(string.format("EllesmereUI: %d passed, %d failed", passes, failures))
if failures > 0 then os.exit(1) end
