-------------------------------------------------------------------------------
--  Dropsy / Secret.lua
--  Showing the right text for a unit whose name is SECRET (WoW Forever: in
--  combat, and always inside instances) without Lua ever learning the name.
--
--  The client's string helpers accept secret values and return secret values,
--  so a selection can be computed without a single Lua branch on the secret:
--    1. C_Intl.CompareStrings(secretName, candidate) -> 0 when equal
--    2. TruncateWhenZero turns 0 into "" (anything else into digits); wrapped
--       in a decomposed "e" + combining acute it becomes a mismatch marker
--       that is empty exactly when the names matched
--    3. C_Intl.IsNormalized(marker, NFC) -> true only for the empty marker
--    4. C_CurveUtil.EvaluateColorValueFromBoolean(match, 1, 0) -> 1 / 0
--    5. TruncateWhenZero(gate) -> "1" / "", WrapString("1", "|c0000000",
--       "|r" .. text) -> an invisible colour code plus the text, or nothing
--  Concatenating every candidate's fragment leaves only the matching
--  candidate's text visible. The result may be secret: it may only be handed
--  to FontString/tooltip setters, never compared, measured or branched on.
--  (Same idea as Questie's Forever tooltips; this is Dropsy's own code.)
--
--    Sx.CanSelect() -> bool
--    Sx.Select(name, candidates, fallback) -> text | nil
--      candidates = { { name = "Scarlet Sorcerer", text = "..." }, ... }
-------------------------------------------------------------------------------
local _, ns = ...
local D = ns.D

local Sx = {}
D.Secret = Sx

local type, pcall = type, pcall

local MARK = "e\204\129"   -- "e" + U+0301 COMBINING ACUTE ACCENT (not NFC)
local HIDE = "|c0000000"   -- + "1" = |c00000001, an invisible colour code

local available
function Sx.CanSelect()
    if available ~= nil then return available end
    available = (Enum and Enum.CollationStrength and Enum.CollationStrength.Identical ~= nil
        and Enum.NormalizationForm and Enum.NormalizationForm.Nfc ~= nil
        and C_Intl and type(C_Intl.CompareStrings) == "function" and type(C_Intl.IsNormalized) == "function"
        and C_StringUtil and type(C_StringUtil.TruncateWhenZero) == "function" and type(C_StringUtil.WrapString) == "function"
        and C_CurveUtil and type(C_CurveUtil.EvaluateColorValueFromBoolean) == "function") and true or false
    return available
end

local function Mismatch(text, public)
    local cmp = C_Intl.CompareStrings(text, public, Enum.CollationStrength.Identical)
    return C_StringUtil.WrapString(C_StringUtil.TruncateWhenZero(cmp), MARK, "")
end

local function Matched(marker)
    return C_Intl.IsNormalized(marker, Enum.NormalizationForm.Nfc)
end

local function Fragment(gate, text)
    return C_StringUtil.WrapString(C_StringUtil.TruncateWhenZero(gate), HIDE, "|r" .. text)
end

local function SelectRaw(name, candidates, fallback)
    local out, unmatched = "", 1
    local Eval = C_CurveUtil.EvaluateColorValueFromBoolean
    for i = 1, #candidates do
        local c = candidates[i]
        local match = Matched(Mismatch(name, c.name))
        if fallback then unmatched = Eval(match, 0, unmatched) end
        out = out .. Fragment(Eval(match, 1, 0), c.text)
    end
    if fallback then out = out .. Fragment(unmatched, fallback) end
    return out
end

function Sx.Select(name, candidates, fallback)
    if not Sx.CanSelect() or type(candidates) ~= "table" or #candidates == 0 then return nil end
    local ok, text = pcall(SelectRaw, name, candidates, fallback)
    if ok then return text end
    D.Error("hidden names", text)
    return nil
end
