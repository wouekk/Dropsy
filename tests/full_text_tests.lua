-- Tests for 0.8.3: text that is cut off shows in full in a tooltip.
-- Runs at the end of run_tests.lua, in the same session.
return function(ok, W)
    local D = Dropsy
    local T = D.Theme
    local tip = GameTooltip
    local function lines() return table.concat(tip._lines, "\n") end
    local function cut(fs, v) rawset(fs, "IsTruncated", function() return v end) end
    local function enter(f) tip:Hide(); tip._lines = {}; f._scripts.OnEnter(f) end

    local f = CreateFrame("Frame", nil, UIParent)
    local a, b, c = T.Text(f, "strong"), T.Text(f, "cap"), T.Text(f, "cap")
    a:SetText("Title"); b:SetText("A long line"); c:SetText("Another")
    T.Full(f, true, { a, b, c })
    cut(a, false); cut(b, false); cut(c, false)
    enter(f); ok("full text: nothing cut, no tooltip", not tip:IsShown())
    cut(b, true)
    enter(f); ok("full text: title and only the cut line", tip:IsShown() and lines() == "Title\nA long line", lines())
    f._scripts.OnLeave(f); ok("full text: gone when the mouse leaves", not tip:IsShown())
    cut(a, true); cut(b, false)
    enter(f); ok("full text: a cut title comes once", lines() == "Title", lines())
    cut(a, false); T.ShowFull(f, true, { a, b, c })
    ok("full text: closes when the new text fits", not tip:IsShown())
    cut(b, true); b:Hide()
    enter(f); ok("full text: hidden text is left out", not tip:IsShown())

    -- the real settings page
    D.Browser.Open("settings")
    local row
    for _, r in ipairs(W.frames) do if type(rawget(r, "name")) == "table" and r.name:GetText() == "Kills per hour" then row = r end end
    ok("full text: the setting is there", row ~= nil)
    cut(row.name, false); cut(row.help, true)
    enter(row); ok("full text: Kills per hour", lines():find("too few of a mob are around.", 1, true) ~= nil, lines())
    tip:Hide()
end
