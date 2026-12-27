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
--  Sweat and Mixed add steady income: common drops, the coin a mob carries and,
--  for a skinner, its skin. They also estimate gold per hour:
--    per hour        = value per kill x kills per hour (a setting), but never
--                      more kills than there are mobs: RESPAWNS times its spawn
--                      points (1 when unknown) outside, RESETS times those in
--                      a dungeon, and one an hour for a rare spawn or a boss
--
--    Sc.Mob(npcID) -> result | nil
--    Sc.Drop(packed) -> drop
--    Sc.Warm(npcID)      its prices first, with pauses, inside a D.Job
--    Sc.Epoch()          changes when every result is out of date
--    SCORES_CHANGED({ [npcID] = true })   fired when only these are
--    Sc.ForName(name, level) -> result | nil, variants   (best matching variant)
--    Sc.Top(result, n) -> { drop, ... }  (best by value, the jackpot always in)
--    Sc.Badge(result) -> is it worth a nameplate badge?
--  result = { npc, name, l1, l2, rank, value, raw, anyP, drops, jackpot, unknown,
--             steady, luxury = what each kind is worth (a drop can be both), coin, kills, hour (these three
--             only in Sweat and Mixed) }
--  drop   = { skin = true for a skin, id, p, trust, cat, jackpot, price, value, tag, tier, rate, perDay, ev, q }
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D
local I, V, Pr = D.Index, D.Value, D.Prices

local Sc = {}
D.Score = Sc

local type, ipairs, pairs, tsort, floor = type, ipairs, pairs, table.sort, math.floor

local cache, cacheEpoch = {}, -1
local users = {}             -- [itemID] = { [npcID] = true }: scored before the game knew the item
local localEpoch = 0

local function Epoch() return Pr.Epoch() * 1000 + localEpoch end

local function SortDrops(a, b)
    if a.ev ~= b.ev then return a.ev > b.ev end
    return (a.value or 0) > (b.value or 0)
end

function Sc.Epoch() return Epoch() end

-- One packed drop with its price. cat is nil when it is not valuable.
function Sc.Drop(v, skin)
    local id, p, trust = I.Unpack(v)
    local e = Pr.Get(id)
    local cat, jackpot, steady, valuable = V.Judge(id, e.value, p)
    if skin and not steady then cat = nil end       -- a skin is never a lucky drop
    return {
        skin = skin, steady = steady, valuable = valuable,
        id = id, p = p, trust = trust, cat = cat, jackpot = jackpot, q = V.Quality(id),
        price = e.price, value = e.value, tag = e.tag, tier = e.tier,
        rate = e.rate, perDay = e.perDay, ev = p * (e.value or 0), open = e.open,
    }
end

-------------------------------------------------------------------------------
--  Gold per hour
-------------------------------------------------------------------------------
local RESPAWNS, RESETS = 12, 5       -- an hour: a mob is back after about 5 minutes; 5 dungeons an hour
local function Kills(m)
    local r, n = m.r or 0, D.P.steady.kills
    if (r % 4) >= D.Sources.RARE or (r % 8) >= D.Sources.BOSS then return 1 end
    -- a mob without a known place counts as a single one
    return math.min(n, (m.k or 1) * (m.i and RESETS or RESPAWNS))
end

-- Has this character learned Skinning? (skill line 393)
local SKINNING = 393
local skinner = false
local function KnowsSkinning()
    local list = { D.SafeCall(GetProfessions) }      -- with gaps for what is not learned
    for i = 1, 6 do
        local rank, line, _
        if list[i] then _, _, rank, _, _, _, line = D.SafeCall(GetProfessionInfo, list[i]) end
        if D.PlainNumber(line) == SKINNING and (D.PlainNumber(rank) or 0) > 0 then return true end
    end
    local info = C_SkillInfo and D.SafeCall(C_SkillInfo.GetSkillLineInfoByID, SKINNING)
    return type(info) == "table" and (D.PlainNumber(info.rank) or 0) > 0
end
function Sc.IsSkinner() return skinner end
function Sc.CheckSkinning()
    local now = KnowsSkinning()
    if now == skinner then return end
    skinner = now
    if D.Steady() and D.P.steady.skin then D.Fire("OPTIONS_CHANGED") end
end

-- A price costs far more than all the rest of a result
function Sc.Warm(npc)
    local m = I.Mob(npc)
    if not m or cacheEpoch == Epoch() and cache[npc] ~= nil then return end
    local function warm(v)
        Pr.Get(floor(v / 65536))
        D.Step()
    end
    I.EachDrop(m, warm)
    if D.Steady() and skinner and D.P.steady.skin and type(m.s) == "table" then for _, v in ipairs(m.s) do warm(v) end end
end

function Sc.Mob(npc)
    local ep = Epoch()
    if cacheEpoch ~= ep then cache, users, cacheEpoch = {}, {}, ep end
    local hit = cache[npc]
    if hit ~= nil then return hit or nil end

    local m = I.Mob(npc)
    if not (m and type(m.d) == "table") then cache[npc] = false; return nil end
    local showUnknown = D.P.value.showUnknown
    local res = {
        npc = npc, name = m.n, l1 = m.l1, l2 = m.l2 or m.l1, rank = m.r or 0,
        value = 0, raw = 0, anyP = 0, drops = {}, jackpot = nil, unknown = 0, steady = 0, luxury = 0,
    }
    local none = 1
    local function add(v, skin)
        local d = Sc.Drop(v, skin)
        local p = d.p
        if d.open then
            local u = users[d.id]
            if not u then u = {}; users[d.id] = u end
            u[npc] = true
        end
        if d.cat and (p > 0 or showUnknown) then
            res.drops[#res.drops + 1] = d
            if p > 0 then
                res.value = res.value + d.ev
                if d.steady then res.steady = res.steady + d.ev end
                if d.valuable and not skin then res.luxury = res.luxury + d.ev end
                res.raw = res.raw + p * (d.price or 0)
                none = none * (1 - p)
            else
                res.unknown = res.unknown + 1
            end
            if d.jackpot and (not res.jackpot or (d.value or 0) > (res.jackpot.value or 0)) then res.jackpot = d end
        end
    end
    I.EachDrop(m, add)
    if D.Steady() then
        local P = D.P.steady
        if P.skin and skinner and type(m.s) == "table" then for _, v in ipairs(m.s) do add(v, true) end end
        -- coin alone makes a mob worth listing only when a drop of that price would
        if P.coin and m.g and (#res.drops > 0 or m.g >= P.min) then
            res.coin = m.g
            res.value, res.raw, res.steady = res.value + m.g, res.raw + m.g, res.steady + m.g
        end
        res.kills = Kills(m)
        res.hour = res.value * res.kills
    end
    res.anyP = 1 - none
    tsort(res.drops, SortDrops)
    if #res.drops == 0 and not res.coin then cache[npc] = false; return nil end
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

-- In Mixed one reason is enough: valuable, or steady
function Sc.Badge(res)
    if not res then return false end
    local P, mode = D.P, D.P.mode
    if mode ~= "sweat" and Sc.Worth(mode == "mixed" and { jackpot = res.jackpot, value = res.luxury } or res, P.plates.minValue) then return true end
    return mode ~= "luxury" and res.steady >= P.steady.badge
end

function Sc.Invalidate() localEpoch = localEpoch + 1 end

D.On("INDEX_READY", Sc.Invalidate)
-- Only the mobs that drop one of these, and only if they were scored without it
D.On("ITEM_INFO_ARRIVED", function(ids)
    local npcs = {}
    for id in pairs(ids or {}) do
        for npc in pairs(users[id] or {}) do npcs[npc] = true; cache[npc] = nil end
        users[id] = nil
    end
    if next(npcs) then D.Fire("SCORES_CHANGED", npcs) end
end)
D.On("LOGIN", Sc.CheckSkinning)
D.RegisterEvent("SKILL_LINES_CHANGED", Sc.CheckSkinning)
