-------------------------------------------------------------------------------
--  Dropsy / MinimapButton.lua
--  The Dropsy button on the minimap, plus an addon-compartment entry.
--
--    Left-click   open or close the window
--    Right-click  settings
--    Drag         move it around the minimap's edge (square minimaps too)
--
--  A plain Button named Dropsy_MinimapButton, child of Minimap, with the
--  standard tracking-border ring, so minimap button collectors (EllesmereUI
--  Minimap's button bar) pick it up. Once a collector has moved it, it is
--  theirs to place. Default angle 45 (top right) keeps clear of EasyPvP (135)
--  and Polestar / LibDBIcon (225).
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local T = D.Theme

local MB = {}
D.MinimapButton = MB

local abs, max, sqrt, cos, sin, rad, deg, atan2, floor =
    math.abs, math.max, math.sqrt, math.cos, math.sin, math.rad, math.deg, math.atan2, math.floor

MB.ICON = "Interface\\AddOns\\Dropsy\\Media\\Minimap"
MB.ICON_SQUARE = "Interface\\AddOns\\Dropsy\\Media\\Icon"
local EDGE = 5

local button, spot

local function Cfg() return D.P.minimap end

-- The button hangs on `spot`, a bare frame that rides the minimap's edge; only
-- the spot is ever moved. A collector that takes the button hangs it on
-- something else, and from then on the spot has no say over it.
local function OnSpot()
    local _, anchor = button:GetPoint(1)
    return button:GetParent() == Minimap and (anchor == nil or anchor == spot)
end

-- Sends the spot to the edge in the direction (dx, dy) from the centre. How far
-- that is depends on the shape: a square's edge is where the longer side runs out.
local function Aim(dx, dy)
    local square = GetMinimapShape and GetMinimapShape() == "SQUARE"
    local reach = square and max(abs(dx), abs(dy)) or sqrt(dx * dx + dy * dy)
    if reach == 0 then return end
    spot:SetPoint("CENTER", Minimap, "CENTER",
        dx / reach * (Minimap:GetWidth() / 2 + EDGE), dy / reach * (Minimap:GetHeight() / 2 + EDGE))
end

local function AimSaved()
    local a = rad(Cfg().angle or 45)
    Aim(cos(a), sin(a))
end

-- From the minimap's centre to the mouse
local function ToMouse()
    local x, y = GetCursorPosition()
    local zoom, midX, midY = Minimap:GetEffectiveScale(), Minimap:GetCenter()
    return x / zoom - midX, y / zoom - midY
end

function MB.Click(which)
    if which == "RightButton" then D.Fire("TOGGLE_OPTIONS") else D.Fire("TOGGLE_BROWSER") end
end

function MB.Tooltip(owner, withDrag)
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    GameTooltip:AddLine(T.Color("accent", "Drop") .. "sy")
    local list, zone = D.Detector.ZoneResults()
    local best = list and list[1]
    if best then
        GameTooltip:AddDoubleLine(T.Color("dim", "Best in " .. (zone or "zone")), T.Color("text", best.name), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine(" ", D.Money(best.value) .. T.Color("dim", "/kill"), 1, 1, 1, 1, 1, 1)
    end
    local st = D.Index.State()
    if st == "building" then GameTooltip:AddLine(T.Color("dim", "Reading the drop data...")) end
    if st == "nosource" then GameTooltip:AddLine(T.Color("red", "No drop data: install ForeverDB")) end
    GameTooltip:AddLine("Click: open Dropsy", 1, 1, 1)
    GameTooltip:AddLine("Right-click: settings", 1, 1, 1)
    if withDrag then GameTooltip:AddLine("Drag: move it around the minimap", 0.7, 0.7, 0.7) end
    GameTooltip:Show()
end

local function Create()
    if button or not Minimap then return end
    button = CreateFrame("Button", "Dropsy_MinimapButton", Minimap)
    button:SetSize(31, 31)
    spot = CreateFrame("Frame", nil, Minimap)
    spot:SetSize(1, 1)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER")
    button.Background = bg

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MB.ICON)
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER")
    button.Icon = icon

    local ring = button:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetSize(53, 53)
    ring:SetPoint("TOPLEFT")
    button.Border = ring

    button:SetScript("OnClick", function(_, which) MB.Click(which) end)
    button:SetScript("OnEnter", function(self) MB.Tooltip(self, OnSpot()) end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnDragStart", function(self)
        if OnSpot() then self:SetScript("OnUpdate", function() Aim(ToMouse()) end) end
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        if not OnSpot() then return end
        local dx, dy = ToMouse()
        Cfg().angle = floor(deg(atan2(dy, dx)) + 0.5) % 360
        AimSaved()
    end)
    Minimap:HookScript("OnSizeChanged", AimSaved)
end

function MB.Refresh()
    if not D.P then return end
    if Cfg().show then
        Create()
        if not button then return end
        button:Show()
        AimSaved()
        if OnSpot() then button:SetPoint("CENTER", spot, "CENTER") end
    elseif button then
        button:Hide()
    end
end

local function RegisterCompartment()
    local acf = _G.AddonCompartmentFrame
    if type(acf) ~= "table" or type(acf.RegisterAddon) ~= "function" then return end
    pcall(acf.RegisterAddon, acf, {
        text = "Dropsy",
        icon = MB.ICON_SQUARE,
        notCheckable = true,
        registerForAnyClick = true,
        func = function(_, inputData, menu)
            local which = type(inputData) == "table" and inputData.buttonName or inputData
            MB.Click(which == "RightButton" and "RightButton" or "LeftButton")
            if menu and menu.Close then pcall(menu.Close, menu) end
        end,
        funcOnEnter = function(owner) if owner then MB.Tooltip(owner, false) end end,
        funcOnLeave = function() GameTooltip:Hide() end,
    })
end

D.On("LOGIN", function()
    MB.Refresh()
    RegisterCompartment()
end)
D.On("OPTIONS_CHANGED", MB.Refresh)
