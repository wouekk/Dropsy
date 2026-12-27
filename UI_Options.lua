-------------------------------------------------------------------------------
--  Dropsy / UI_Options.lua
--  The Settings page of the window: prices, what counts as valuable, alerts,
--  tooltip, nameplate badges, Polestar, drop data and the look.
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local T, Pr, I, S = D.Theme, D.Prices, D.Index, D.Sources

local O = {}
D.Options = O

local ipairs, format, floor = ipairs, string.format, math.floor
local set = {}                 -- everything with a :Refresh()

local function Changed() D.Fire("OPTIONS_CHANGED") end       -- new prices too, see Prices.lua
-- While a slider moves: once, when it has stopped
local serial = 0
local function ChangedSoon()
    serial = serial + 1
    local mine = serial
    C_Timer.After(0.2, function() if mine == serial then Changed() end end)
end
local function SourcesChanged() D.Fire("REBUILD_INDEX") end

local function percent(v) return floor(v * 100 + 0.5) .. "%" end
local function whole(v) return tostring(floor(v + 0.5)) end
local function gold(v) return v == 0 and "any" or T.Money(v * 10000) end
local function silver(v) return v == 0 and "any" or T.Money(v * 100) end

function O.Build(page, INNER)
    local sf = T.Scroll(page)
    sf:SetPoint("TOPLEFT"); sf:SetPoint("BOTTOMRIGHT")
    set.scroll = sf
    local y, card, cy = 0, nil, 0

    local function finish()
        if not card then return end
        card.last:Hide()
        card:SetHeight(cy + 2)
        y = y + cy + 2 + 22
    end
    local function group(title)
        finish()
        local h = T.Text(sf.body, "head")
        h:SetPoint("TOPLEFT", 2, -y)
        h:SetText(title)
        y = y + 26
        card = T.Card(sf.body)
        card:SetPoint("TOPLEFT", 0, -y)
        card:SetWidth(INNER)
        cy = 1
    end
    local function row(label, help)
        local r = CreateFrame("Frame", nil, card)
        local h = help and 54 or 44
        r:SetPoint("TOPLEFT", 1, -cy)
        r:SetSize(INNER - 2, h)
        r.name = T.Text(r, "strong")
        r.name:SetWidth(400)
        r.name:SetText(label)
        if help then r.name:SetPoint("TOPLEFT", 16, -10) else r.name:SetPoint("LEFT", 16, 0) end
        if help then
            r.help = T.Text(r, "cap", "faint")
            r.help:SetPoint("TOPLEFT", 16, -29)
            r.help:SetWidth(400)
            r.help:SetText(help)
        end
        T.Full(r, true, { r.name, r.help })
        card.last = T.Line(r, 0.16)
        card.last:SetPoint("BOTTOMLEFT", 16, 0); card.last:SetPoint("BOTTOMRIGHT", -14, 0)
        cy = cy + h
        return r
    end
    local function keep(w, r)
        w:SetPoint("RIGHT", -16, 0)
        set[#set + 1] = w
        r.control = w
        return r
    end
    -- g: a group of settings in D.P, key: the setting; both are read live
    local function switch(label, help, g, key, after)
        local r = row(label, help)
        r.name:SetWidth(580)
        if help then r.help:SetWidth(580) end
        return keep(T.Switch(r, function() return D.P[g][key] end, function(v)
            D.P[g][key] = v
            ;(after or Changed)()
        end), r)
    end
    -- unit: what one step on the slider is worth in the setting
    local function slider(label, help, g, key, minV, maxV, step, unit, words)
        local r = row(label, help)
        return keep(T.Slider(r, 176, minV, maxV, step, function() return D.P[g][key] / unit end, function(v)
            v = floor(v * unit + 0.5)
            if D.P[g][key] == v then return end
            D.P[g][key] = v
            ChangedSoon()
        end, words), r)
    end

    group("Mode")
    local mode = row("What Dropsy looks for", "Luxury: rare drops worth a lot. Sweat: steady gold per hour. Mixed: both.")
    keep(T.Choice(mode, { { "luxury", "Luxury" }, { "sweat", "Sweat" }, { "mixed", "Mixed" } }, 72,
        function() return D.P.mode end, D.SetMode), mode)

    group("Steady drops, for Sweat and Mixed")
    slider("Drops worth at least", nil, "steady", "min", 0, 100, 1, 100, silver)
    slider("Drop chance from", "Only what drops this often counts as steady.", "steady", "chance", 1, 50, 1, 1, function(v) return whole(v) .. "%" end)
    slider("Kills per hour", "For gold per hour. Dropsy counts fewer when too few of a mob are around.", "steady", "kills", 20, 600, 10, 1, whole)
    slider("Minimum yield per kill to show the badge", nil, "steady", "badge", 0, 100, 1, 100, silver)
    switch("Count coin", "The coin a mob carries, where players have recorded it.", "steady", "coin")
    switch("Count skins", "When this character has Skinning.", "steady", "skin")

    group("Prices")
    local source = row("Price source", "Prices come from TradeSkillMaster. Without it, the vendor price counts.")
    set.source = T.Drop(source, 28, function()
        local out = {}
        for _, c in ipairs(Pr.SourceChoices()) do
            out[#out + 1] = { label = c[2], on = D.P.price.source == c[1], click = function()
                D.P.price.source = c[1]
                Changed()
            end }
        end
        return out
    end)
    set.source:SetPoint("RIGHT", -16, 0)
    local own = row("Custom price", "A TSM price string. It counts when the source is Custom string.")
    set.custom = T.Field(own, 240, 28, "min(DBMarket, DBRegionSaleAvg)", nil, "Dropsy_OptionsCustom")
    set.custom:SetPoint("RIGHT", -16, 0)
    set.custom:OnDone(function(s)
        if s == (D.P.price.custom or "") then return end
        if s == "" or Pr.IsCustomValid(s) then
            D.P.price.custom = s
            Changed()
        else
            D.Print("%s %s", T.Color("red", "TSM can't read this price:"), s)
            set.custom:SetText(D.P.price.custom or "")
        end
    end)
    switch("Realistic prices", "Never counts more than an item really sold for in your region.", "price", "realistic")
    switch("Soulbound items at vendor price", "They can't be sold at the auction house.", "price", "bopVendor")
    local slow = row("Slow sellers", "Strict counts an item that rarely sells at a quarter or less.")
    keep(T.Choice(slow, { { "off", "Full price" }, { "light", "A bit less" }, { "strict", "Strict" } }, 84,
        function() return D.P.liquidity.mode end, function(v) D.P.liquidity.mode = v; Changed() end), slow)

    group("Valuable drops, for Luxury and Mixed")
    switch("Recipes, patterns and plans", nil, "value", "recipe")
    switch("Epics", nil, "value", "epic")
    switch("Rares", nil, "value", "rare")
    slider("Recipes, epics and rares from", nil, "value", "minValue", 0, 50, 0.5, 10000, gold)
    switch("Crafting materials", nil, "value", "mat")
    slider("Materials from, each", nil, "value", "matMin", 0, 200, 5, 100, silver)
    switch("Green items you can sell", nil, "value", "green")
    slider("Green items from", nil, "value", "greenMin", 1, 50, 1, 10000, gold)
    slider("Jackpot from", "A drop worth this much always shows and sets off an alert.", "value", "jackpot", 5, 500, 5, 10000, gold)
    switch("Show drops with an unknown rate", "Listed, but never counted in the value per kill.", "value", "showUnknown")

    group("Alerts")
    switch("Show alerts", "For jackpot mobs, rare spawns and mobs you follow. In dungeons only the badges show.", "alerts", "enabled")
    switch("Popup with the best loot", "Click it to follow the mob, right-click to close it. More alerts wait their turn.", "alerts", "toast")
    slider("Drops in the popup", nil, "alerts", "drops", 1, 6, 1, 1, whole)
    switch("Line in chat", nil, "alerts", "chat")
    switch("Play a sound", nil, "alerts", "sound")
    slider("Rare spawns from, per kill", "A rare spawn worth less than this sets off no alert.", "alerts", "rareMin", 0, 500, 5, 100, silver)
    switch("Alert for followed mobs", "Every time one shows up, at most once a minute each.", "alerts", "followed")
    slider("Same mob again after", nil, "alerts", "throttle", 1, 60, 1, 60, function(v) return whole(v) .. " min" end)

    group("Tooltip")
    switch("Drops in mob tooltips", nil, "tooltip", "enabled")
    slider("Drops shown", "Hold Shift to see all.", "tooltip", "lines", 1, 6, 1, 1, whole)
    switch("One line only", nil, "tooltip", "compact")
    switch("In combat and dungeons", "Mob names are hidden from addons there. The game picks the matching line itself.", "tooltip", "secret")
    switch("Best place to farm in item tooltips", nil, "tooltip", "itemLine")

    group("Nameplate badges")
    switch("Badges on worthwhile mobs", nil, "plates", "enabled")
    slider("Minimum yield per kill to show the badge", nil, "plates", "minValue", 0, 500, 5, 100, silver)
    slider("Size", nil, "plates", "size", 10, 24, 1, 1, whole)
    slider("Height above the nameplate", nil, "plates", "y", -20, 40, 1, 1, whole)
    switch("In combat and dungeons", nil, "plates", "secret")
    switch("Pulse when a jackpot can drop", nil, "plates", "pulse")

    group("Polestar")
    switch("Followed mobs in Polestar's guide window", "Its arrow leads to each followed mob, nearest first.", "tracker", "enabled")
    switch("Open it when you follow a mob", nil, "tracker", "autoOpen")

    group("Drop data")
    set.fdb = switch("ForeverDB", " ", "sources", "foreverdb", SourcesChanged)
    set.codex = switch("Polestar Codex", " ", "sources", "codex", SourcesChanged)
    set.full = switch("ForeverDB's full lists", " ", "sources", "full", SourcesChanged)
    set.tsm = row("TradeSkillMaster", " ")
    set.index = row("Drop list", " ")
    set.rebuild = T.Button(set.index, "Read again", 104, 28, SourcesChanged)
    set.rebuild:SetPoint("RIGHT", -16, 0)

    group("Look")
    local size = row("Window size")
    keep(T.Choice(size, { { 0.85, "Small" }, { 1, "Normal" }, { 1.15, "Large" } }, 72, function() return D.P.scale end, function(v)
        D.P.scale = v
        T.Rescale()
    end), size)
    local theme = row("Theme", "EllesmereUI's Custom Color goes first.")
    keep(T.Choice(theme, T.THEMES, 60, function() return D.P.theme end, function(v)
        D.P.theme = v
        T.RefreshLooks()
    end), theme)
    local see = row("Window background", "EllesmereUI's Custom Color has its own setting for this.")
    keep(T.Slider(see, 176, 0.4, 1, 0.01, function() return D.P.windowAlpha end, function(v)
        D.P.windowAlpha = v
        T.RefreshLooks()
    end, percent), see)
    if T.HasEUI() then
        local font = row("Use EllesmereUI's font", "The accent colour always follows EllesmereUI.")
        keep(T.Switch(font, function() return D.P.euiFont end, function(v)
            D.P.euiFont = v
            T.RefreshFonts()
            T.RefreshLooks()
        end), font)
    end
    switch("Minimap button", nil, "minimap", "show")
    local reset = row("Start over", "Puts every setting back to how it was at first.")
    T.Button(reset, "Reset", 104, 28, function()
        T.Ask("Reset all settings?", "Every Dropsy setting goes back to its default. The mobs you follow stay.", "Reset", function()
            D.ResetSettings()
            T.Rescale(); T.RefreshFonts(); T.RefreshLooks()
            D.Browser.Refresh()
        end, "Keep them")
    end):SetPoint("RIGHT", -16, 0)
    finish()
    set.tall = y - 20
end

local function say(r, text, bad)
    r.help:SetText(text)
    T.Tint(r.help, bad and "red" or "faint")
end

function O.Refresh()
    set.scroll:SetTall(set.tall)
    for _, w in ipairs(set) do w:Refresh() end
    for _, c in ipairs(Pr.SourceChoices()) do
        if c[1] == D.P.price.source then set.source:SetLabel(c[2]) end
    end
    if not set.custom:HasFocus() then set.custom:SetText(D.P.price.custom or "") end

    local st = S.Status()
    say(set.fdb, st.fdb.installed and ("Version " .. (st.fdb.version or "unknown") .. ". The main source of drops.")
        or st.fdb.disabled and "Switched off in the game's addon list."
        or "Not installed. Get ForeverDB from CurseForge.", not st.fdb.installed)
    say(set.codex, st.codex.installed and ("Version " .. (st.codex.version or "unknown") .. ". Zones, dungeons and waypoints.")
        or st.codex.disabled and "Switched off in the game's addon list."
        or "Not installed. Zones and waypoints need Polestar.", not st.codex.installed)
    local full = S.FDB.FullInstalled()
    say(set.full, full and "Every mob with a known chance. The saved file grows from about 5 to 13 MB, and it uses more memory."
        or "Not installed. It is the addon ForeverDB_Full.", not full and D.P.sources.full)
    say(set.tsm, not Pr.HasTSM() and "Not loaded, so only vendor prices count."
        or Pr.HasRegionData() and "Prices and region sales are ready." or "No region data yet. Open the TSM desktop app.", not (Pr.HasTSM() and Pr.HasRegionData()))
    local idx, prog, note = I.State()
    say(set.index, idx == "ready" and (format("%d mobs in it.", I.Count()) .. (note and " " .. note .. ". Dropsy tries again at the next login." or ""))
        or idx == "building" and format("Reading, %d%% done.", floor((prog or 0) * 100))
        or idx == "waiting" and "It will be read in a moment."
        or idx == "nosource" and "Nothing to read yet." or "It could not be read. Try again.", note and idx == "ready" or idx ~= "ready" and idx ~= "building" and idx ~= "waiting")
end

function O.Toggle()
    if D.Browser.Page() == "settings" then D.Browser.Hide() else D.Browser.Open("settings") end
end

D.On("TOGGLE_OPTIONS", O.Toggle)
