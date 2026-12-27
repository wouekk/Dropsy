-------------------------------------------------------------------------------
--  Dropsy / Value.lua
--  What counts as "valuable": recipes and scrolls, epics, rares, crafting
--  mats and (optionally) BoE greens, each above its own price floor; anything
--  at or above the jackpot price always counts. Grey items, coin and quest
--  items never do.
--
--  In the modes Sweat and Mixed a common drop counts as well: any item with at
--  least the chance and the price set there (steady income). Sweat counts only
--  those, Mixed counts both kinds.
--
--    V.Category(itemID) -> "recipe" | "epic" | "rare" | "mat" | "green" | nil
--    V.Quality(itemID) -> 0..5 | nil
--    V.Judge(itemID, price, chance) -> category | nil, isJackpot, is it steady income, is it valuable
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D

local V = {}
D.Value = V

V.ORDER = { "recipe", "epic", "rare", "mat", "green", "common" }
V.LABEL = { recipe = "Recipe", epic = "Epic", rare = "Rare", mat = "Mat", green = "BoE green", common = "Common" }
V.SHORT = { recipe = "R", epic = "E", rare = "B", mat = "M", green = "G", common = "C" }

local CLASS_RECIPE, CLASS_TRADEGOODS, CLASS_REAGENT, CLASS_QUEST = 9, 7, 5, 12

local known = {}         -- [itemID] = quality, once the game has said it

-- The game's quality goes first: the databases differ on a few items and lack
-- it for some new ones.
local function Meta(itemID)
    local m = D.Index and D.Index.Item(itemID)
    local c = m and m.c
    if not c and D.Index then c = D.Index.ItemClass(itemID) end
    local q = known[itemID] or D.Index and D.Index.GameQuality(itemID)
    known[itemID] = q
    return q or m and m.q, c
end

-- 0 (poor) to 5 (legendary), nil when nobody knows
function V.Quality(itemID) return (Meta(itemID)) end

function V.Category(itemID)
    local q, c = Meta(itemID)
    if c == CLASS_QUEST or q == 0 then return nil end
    if c == CLASS_RECIPE then return "recipe" end
    if type(q) == "number" and q >= 4 then return "epic" end
    if q == 3 then return "rare" end
    if c == CLASS_TRADEGOODS or c == CLASS_REAGENT then return "mat" end
    if q == 2 then return "green" end
    return nil
end

-- price: effective copper value (already liquidity-weighted) or nil
local function Valuable(itemID, price)
    local cat = V.Category(itemID)
    if not cat or type(price) ~= "number" then return nil, false end
    local P = D.P.value
    local jackpot = price >= (P.jackpot or 250000)
    if jackpot then return cat, true end
    if not P[cat] then return nil, false end
    local floorV
    if cat == "mat" then floorV = P.matMin or 0
    elseif cat == "green" then floorV = P.greenMin or 0
    else floorV = P.minValue or 0 end
    if price < floorV then return nil, false end
    return cat, false
end

-- Common enough and worth picking up
function V.IsSteady(price, p)
    local P = D.P.steady
    return D.Steady() and type(price) == "number" and price > 0 and price >= P.min and (p or 0) * 100 >= P.chance - 1e-6
end

function V.Judge(itemID, price, p)
    local steady = V.IsSteady(price, p)
    local cat, jackpot
    if D.P.mode ~= "sweat" then cat, jackpot = Valuable(itemID, price) end
    local valuable = cat ~= nil
    if steady and not cat then
        cat, jackpot = V.Category(itemID) or "common", price >= (D.P.value.jackpot or 250000)
    end
    return cat, jackpot or false, steady, valuable
end
