-- Tests for 0.8.1: names in Cyrillic, Korean and Chinese. Runs at the end of
-- run_tests.lua, in the same session.
return function(ok, W)
    local D = Dropsy
    local T = D.Theme
    local fs = T.Text(CreateFrame("Frame"), "strong", "gold", "RIGHT")
    local function file(text) fs:SetText(text); return rawget(fs, "_font")[1] end
    ok("names: Latin in Inter", file("Hogger"):find("Inter%-SemiBold"))
    ok("names: Cyrillic in Inter", file("Дробитель"):find("Inter%-SemiBold"))
    ok("names: Korean in the game's Korean font", file("서리늑대") == "Fonts\\2002.TTF")
    ok("names: Chinese in the game's Chinese font", file("霜狼") == "Fonts\\ARKai_T.ttf")
    ok("names: same size in every alphabet", rawget(fs, "_font")[2] == 13)
    ok("names: shadow carried along", rawget(fs, "_shadow") == 0.5)
    local c = rawget(fs, "_color")
    T.RefreshFonts()
    ok("names: a new font keeps the colour", rawget(fs, "_color")[1] == c[1] and rawget(fs, "_color")[3] == c[3])
    local pinned = 0
    for _, f in ipairs(W.frames) do
        for _, r in ipairs(rawget(f, "_regions") or {}) do if rawget(r, "_kind") == "FontString" and rawget(r, "_pinned") then pinned = pinned + 1 end end
        if rawget(f, "_kind") == "EditBox" and rawget(f, "_pinned") then pinned = pinned + 1 end
    end
    ok("names: no text is pinned to one font", pinned == 0, pinned)

    -- a font file the game has not read yet at the first try
    local inter = "Interface\\AddOns\\Dropsy\\Media\\Fonts\\Inter-SemiBold.ttf"
    FAM.failfirst[inter] = 2
    local late = CreateFrame("Frame"):CreateFontString()
    T.PlateFont(late, 41)
    ok("names: a font that is not there yet shows the game's", rawget(late, "_font")[1] == STANDARD_TEXT_FONT, rawget(late, "_font")[1])
    T.PlateFont(late, 41)
    ok("names: and ours once it is", rawget(late, "_font")[1] == inter and rawget(late, "_font")[3] == "OUTLINE")
    FAM.failfirst = {}

    ok("names: small letters", D.Lower("ДРОБИТЕЛЬ Ёж ÉÀ Ґ ABC") == "дробитель ёж éà ґ abc", D.Lower("ДРОБИТЕЛЬ Ёж ÉÀ Ґ ABC"))
    ok("names: Korean and Chinese untouched", D.Lower("서리늑대 霜狼") == "서리늑대 霜狼")
    ok("names: one key for any capitals", D.NameKey(" Старый  Рыцарь ") == "старый рыцарь" and D.NameKey("СТАРЫЙ РЫЦАРЬ") == "старый рыцарь")

    -- followed mobs saved by 0.8.0 kept the capital in the key
    local keep = D.db.follow
    D.db.follow = { ["Старый рыцарь"] = { name = "Старый Рыцарь", t = 1 }, ["scarlet sorcerer"] = { name = "Scarlet Sorcerer", t = 1 } }
    D.Fire("DB_READY")
    ok("names: followed mobs survive the update", D.Follow.Is("Старый Рыцарь") and D.Follow.Is("Scarlet Sorcerer") and D.Follow.Count() == 2)
    D.db.follow = keep
end
