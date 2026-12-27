-------------------------------------------------------------------------------
--  Dropsy / Score.lua
--  Turns a mob's drop list into what you see: only the valuable drops, their
--  liquidity-weighted value, the value per kill and the chance that a kill
--  drops anything valuable at all.
--
--    value per kill  = sum over valuable drops with a known rate of
--                      chance x price x liquidity factor
--    any valuable    = 1 - prod(1 - chance)
--    jackpot         = the most valuable drop at or above the jackpot price
--
--  Quantity per drop is taken as 1 (the databases give chances, not stack
--  sizes), so cloth and other stacked mats read a little low.
--
--    Sc.Mob(npcID) -> result | nil
--    Sc.Drop(packed) -> drop
--    Sc.ForName(name, level) -> result | nil, variants   (best matching variant)
--    Sc.Top(result, n) -> { drop, ... }  (best by value, the jackpot always in)
--  result = { npc, name, l1, l2, rank, value, raw, anyP, drops, jackpot, unknown }
--  drop   = { id, p, trust, cat, jackpot, price, value, tag, tier, rate, perDay, ev, q }
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local I, V, Pr = D.Index, D.Value, D.Prices

local Sc = {}
D.Score = Sc

local type, ipairs, pairs, tsort = type, ipairs, pairs, table.sort

local cache, cacheEpoch = {}, -1
local localEpoch = 0

local function Epoch() return Pr.Epoch() * 1000 + localEpoch end

local function SortDrops(a, b)
    if a.ev ~= b.ev then return a.ev > b.ev end
    return (a.value or 0) > (b.value or 0)
end

-- One packed drop with its price. cat is nil when it is not valuable.
function Sc.Drop(v)
    local id, p, trust = I.Unpack(v)
    local e = Pr.Get(id)
    local cat, jackpot = V.Judge(id, e.value)
    return {
        id = id, p = p, trust = trust, cat = cat, jackpot = jackpot, q = V.Quality(id),
        price = e.price, value = e.value, tag = e.tag, tier = e.tier,
        rate = e.rate, perDay = e.perDay, ev = p * (e.value or 0),
    }
end

function Sc.Mob(npc)
    local ep = Epoch()
    if cacheEpoch ~= ep then cache = {}; cacheEpoch = ep end
    local hit = cache[npc]
    if hit ~= nil then return hit or nil end

    local m = I.Mob(npc)
    if not (m and type(m.d) == "table") then cache[npc] = false; return nil end
    local showUnknown = D.P.value.showUnknown
    local res = {
        npc = npc, name = m.n, l1 = m.l1, l2 = m.l2 or m.l1, rank = m.r or 0,
        value = 0, raw = 0, anyP = 0, drops = {}, jackpot = nil, unknown = 0,
    }
    local none = 1
    for _, v in ipairs(m.d) do
        local d = Sc.Drop(v)
        local p = d.p
        if d.cat and (p > 0 or showUnknown) then
            res.drops[#res.drops + 1] = d
            if p > 0 then
                res.value = res.value + d.ev
                res.raw = res.raw + p * (d.price or 0)
                none = none * (1 - p)
            else
                res.unknown = res.unknown + 1
            end
            if d.jackpot and (not res.jackpot or (d.value or 0) > (res.jackpot.value or 0)) then res.jackpot = d end
        end
    end
    res.anyP = 1 - none
    tsort(res.drops, SortDrops)
    if #res.drops == 0 then cache[npc] = false; return nil end
    cache[npc] = res
    return res
end

-- Variants share a name; prefer the ones whose level range holds the unit's
-- level, then the most valuable.
function Sc.ForName(name, level)
    local list = I.ByName(name)
    if not list then return nil, 0 end
    local best, bestFit = nil, false
    for _, npc in ipairs(list) do
        local r = Sc.Mob(npc)
        if r then
            local fit = type(level) == "number" and level > 0 and r.l1 and level >= r.l1 and level <= (r.l2 or r.l1) or false
            if not best or (fit and not bestFit) or (fit == bestFit and r.value > best.value) then
                best, bestFit = r, fit
            end
        end
    end
    return best, #list
end

function Sc.Top(res, n)
    local out = {}
    if not res then return out end
    for _, d in ipairs(res.drops) do
        if #out >= n then break end
        if d.p > 0 then out[#out + 1] = d end
    end
    local j = res.jackpot
    if j then
        local present = false
        for _, d in ipairs(out) do if d == j then present = true; break end end
        if not present then
            if #out >= n and n > 0 then out[n] = j else out[#out + 1] = j end
        end
    end
    return out
end

-- Worth showing at all? (badge / candidate threshold)
function Sc.Worth(res, minValue)
    if not res then return false end
    return res.jackpot ~= nil or res.value >= (minValue or 0)
end

function Sc.Invalidate() localEpoch = localEpoch + 1 end

D.On("INDEX_READY", Sc.Invalidate)
D.On("ITEM_INFO_ARRIVED", Sc.Invalidate)
