-------------------------------------------------------------------------------
--  Dropsy / Prices.lua
--  What an item is worth, and how fast it actually sells.
--
--  Prices come from TradeSkillMaster's in-game API (TSM_API), fed by the TSM
--  desktop app (TradeSkillMaster_AppHelper: realm AuctionDB data and the
--  WoW Forever region data). Without TSM, the vendor price.
--
--    price chain   chosen source (default DBMarket) or a custom TSM string
--                  -> DBRegionMarketAvg -> DBMinBuyout -> DBRegionSaleAvg
--                  -> DBHistorical -> vendor
--    realistic     never above DBRegionSaleAvg (what it really sold for)
--    odds and ends grey items are worth their vendor price; so are white ones
--                  that are no material, unless they are known to sell
--    soulbound     bind-on-pickup items are worth their vendor price
--
--  Liquidity (how fast it moves), from the region sale data:
--    DBRegionSoldPerDay  average sold per day across the region
--    DBRegionSaleRate    share of auctions that actually sold (0..1)
--  TSM rounds custom price values to whole numbers, so both are read as
--  "<source> * 1000" and divided back (TSM's own tooltip does the same).
--
--      speed      sold/day   light   strict
--      fast         >= 5      1.00    1.00
--      normal       >= 1      0.95    0.85
--      slow         >= 0.2    0.75    0.55
--      very slow    <  0.2    0.50    0.25
--      unknown       -        0.90    0.70
--  and a sale rate under 5% multiplies again (light 0.8, strict 0.6).
--  Effective value = price x factor, but never below the vendor price;
--  vendor-valued items are always 1.0.
--
--    Pr.Get(itemID) -> entry { price, tag, value, factor, tier, rate, perDay, bop, open = facts missing }
--    Pr.HasTSM() ; Pr.HasRegionData() ; Pr.SourceChoices()
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D

local Pr = {}
D.Prices = Pr

local type, pcall, tonumber, floor, min, GetTime = type, pcall, tonumber, math.floor, math.min, GetTime

local TTL = 300
local cache = {}
local epoch = 0
local testPrices = nil

Pr.TIER_LABEL = { fast = "Fast seller", normal = "Sells steadily", slow = "Slow seller", veryslow = "Rarely sells", unknown = "No sale data" }
Pr.TIER_ICON = {
    fast = "Interface\\COMMON\\Indicator-Green",
    normal = "Interface\\COMMON\\Indicator-Green",
    slow = "Interface\\COMMON\\Indicator-Yellow",
    veryslow = "Interface\\COMMON\\Indicator-Red",
    unknown = "Interface\\COMMON\\Indicator-Gray",
}
Pr.TAG_LABEL = {
    M = "TSM market (realm)", R = "TSM region market", B = "TSM min buyout", S = "TSM region sale avg",
    H = "TSM historical", C = "TSM custom price", V = "vendor", T = "test price",
}

local FACTORS = {
    off    = { fast = 1, normal = 1,    slow = 1,    veryslow = 1,    unknown = 1,   lowRate = 1 },
    light  = { fast = 1, normal = 0.95, slow = 0.75, veryslow = 0.5,  unknown = 0.9, lowRate = 0.8 },
    strict = { fast = 1, normal = 0.85, slow = 0.55, veryslow = 0.25, unknown = 0.7, lowRate = 0.6 },
}
Pr.FACTORS = FACTORS

-------------------------------------------------------------------------------
--  TSM
-------------------------------------------------------------------------------
local function TSM()
    local api = _G.TSM_API
    if type(api) == "table" and type(api.GetCustomPriceValue) == "function" then return api end
    return nil
end

function Pr.HasTSM() return TSM() ~= nil end

local function TSMValue(str, itemID)
    local api = TSM()
    if not api then return nil end
    local ok, v = pcall(api.GetCustomPriceValue, str, "i:" .. itemID)
    if ok and type(v) == "number" and v == v and v > 0 then return v end
    return nil
end
Pr.TSMValue = TSMValue

-- Region data present? (the TSM app synced AuctionDB for this region)
local regionChecked, regionOK
function Pr.HasRegionData()
    if not TSM() then return false end
    if regionChecked then return regionOK end
    regionChecked = true
    -- Linen, Silk, Mageweave, Runecloth: always on the auction house somewhere
    for _, id in ipairs({ 2589, 4306, 4338, 14047 }) do
        if TSMValue("DBRegionMarketAvg", id) then regionOK = true; return true end
    end
    regionOK = false
    return false
end

function Pr.IsCustomValid(str)
    local api = TSM()
    if not (api and api.IsCustomPriceValid) or type(str) ~= "string" or str == "" then return false end
    local ok, valid = pcall(api.IsCustomPriceValid, str)
    return ok and valid and true or false
end

local SOURCE_TAG = {
    DBMarket = "M", DBRegionMarketAvg = "R", DBMinBuyout = "B", DBRegionSaleAvg = "S",
    DBHistorical = "H", DBRecent = "M", DBRegionHistorical = "H",
}
local FALLBACK = { "DBRegionMarketAvg", "DBMinBuyout", "DBRegionSaleAvg", "DBHistorical" }

function Pr.SourceChoices()
    local list = {
        { "DBMarket", "Realm market" },
        { "DBRegionMarketAvg", "Region market" },
        { "DBRegionSaleAvg", "Region sale avg" },
        { "DBMinBuyout", "Min buyout" },
        { "DBHistorical", "Historical" },
        { "DBRecent", "Recent" },
        { "custom", "Custom string" },
    }
    return list
end

-------------------------------------------------------------------------------
--  Item facts: vendor price and binding (client item cache; may arrive late)
-------------------------------------------------------------------------------
local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local function ItemFacts(itemID)
    if not GetInfo then return nil, nil end
    local ok, name, _, _, _, _, _, _, _, _, _, sellPrice, _, _, bindType = pcall(GetInfo, itemID)
    if not ok or not name then
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
        return nil, nil, false
    end
    return tonumber(sellPrice), tonumber(bindType), true
end

local function VendorPrice(itemID, sell)
    local v = TSMValue("VendorSell", itemID)
    if v then return v end
    return sell and sell > 0 and sell or nil
end

-------------------------------------------------------------------------------
--  Price + liquidity
-------------------------------------------------------------------------------
local function Tier(perDay, rate)
    if type(perDay) == "number" then
        if perDay >= 5 then return "fast" end
        if perDay >= 1 then return "normal" end
        if perDay >= 0.2 then return "slow" end
        return "veryslow"
    end
    if type(rate) == "number" then
        if rate >= 0.3 then return "normal" end
        if rate >= 0.1 then return "slow" end
        return "veryslow"
    end
    return "unknown"
end
Pr.Tier = Tier

function Pr.Factor(tier, rate, mode)
    local f = FACTORS[mode or (D.P and D.P.liquidity.mode) or "strict"] or FACTORS.strict
    local x = f[tier] or f.unknown
    if type(rate) == "number" and rate < 0.05 then x = x * f.lowRate end
    return x
end

local function Compute(itemID)
    local P = D.P.price
    local e = { t = GetTime(), epoch = epoch }

    if testPrices and testPrices[itemID] then
        local tp = testPrices[itemID]
        e.price, e.tag, e.rate, e.perDay = tp.price, "T", tp.rate, tp.perDay
    elseif TSM() then
        local src = P.source
        if src == "custom" then
            if Pr.IsCustomValid(P.custom) then
                e.price = TSMValue(P.custom, itemID)
                e.tag = "C"
            end
        elseif type(src) == "string" then
            e.price = TSMValue(src, itemID)
            e.tag = SOURCE_TAG[src] or "M"
        end
        if not e.price then
            for _, s in ipairs(FALLBACK) do
                local v = TSMValue(s, itemID)
                if v then e.price, e.tag = v, SOURCE_TAG[s]; break end
            end
        end
        if e.price and P.realistic then
            local sale = TSMValue("DBRegionSaleAvg", itemID)
            if sale and sale < e.price then e.price, e.tag = sale, "S" end
        end
        local rate = TSMValue("DBRegionSaleRate * 1000", itemID)
        local perDay = TSMValue("DBRegionSoldPerDay * 1000", itemID)
        e.rate = rate and rate / 1000 or nil
        e.perDay = perDay and perDay / 1000 or nil
    end

    local sell, bind, loaded = ItemFacts(itemID)
    e.bop = bind == 1
    e.open = loaded == false or nil             -- worked out again when the game has it
    local vendor = VendorPrice(itemID, sell)
    -- Somebody always lists a grey sword for 10g
    local q = e.tag ~= "T" and D.Value.Quality(itemID)
    local junk = q == 0
    if q == 1 and e.price and not D.Value.Category(itemID) then
        local tier = Tier(e.perDay, e.rate)
        junk = tier == "unknown" or tier == "veryslow"
    end
    if (e.bop and P.bopVendor) or junk then
        e.price, e.tag, e.rate, e.perDay = vendor, "V", nil, nil
    elseif not e.price or (vendor and e.price < vendor) then
        -- the auction house can never be worth less than the vendor
        if vendor then e.price, e.tag = vendor, "V" end
    end

    if e.tag == "V" then
        e.tier, e.factor = "vendor", 1
    else
        e.tier = Tier(e.perDay, e.rate)
        e.factor = Pr.Factor(e.tier, e.rate)
    end
    e.value = e.price and floor(e.price * e.factor + 0.5) or nil
    -- however slowly it sells, the vendor always pays
    if e.value and vendor and e.value < vendor then e.value = vendor end
    return e
end

function Pr.Get(itemID)
    local e = cache[itemID]
    if e and e.epoch == epoch and GetTime() - e.t < TTL then return e end
    e = Compute(itemID)
    cache[itemID] = e
    return e
end

function Pr.Epoch() return epoch end

function Pr.Invalidate()
    epoch = epoch + 1
    regionChecked = nil
end

function Pr.SetTest(map)
    testPrices = map
    Pr.Invalidate()
end

-- Item info that arrives late (binding, vendor price) changes values: batch it.
-- Only for prices that waited for it. ITEM_INFO_ARRIVED({ [itemID] = true }), with
-- MAX_BATCH items at most: after a big search thousands can come in one second.
local MAX_BATCH = 300
local arrived, nArrived = {}, 0         -- { set, set, ... }, items in the last one
local function Hand()
    local ids = table.remove(arrived, 1)
    if arrived[1] then C_Timer.After(0.05, Hand) end
    D.Fire("ITEM_INFO_ARRIVED", ids)
end
D.RegisterEvent("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
    if not success then return end
    itemID = tonumber(itemID)
    if not (itemID and cache[itemID] and cache[itemID].open) then return end
    cache[itemID] = nil
    if not arrived[1] then C_Timer.After(1, Hand) end
    if not arrived[1] or nArrived >= MAX_BATCH then arrived[#arrived + 1], nArrived = {}, 0 end
    arrived[#arrived][itemID], nArrived = true, nArrived + 1
end)

D.On("OPTIONS_CHANGED", Pr.Invalidate)
D.On("PRICES_CHANGED", Pr.Invalidate)
