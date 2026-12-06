-- Battleground Farmer - the numbers behind the estimates
--
-- The honor of a match depends mostly on how long it lasts and whether it was
-- won, and the battleground sets how long it usually lasts. So the model keeps,
-- for every battleground and result (win / loss):
--   length: your average match length there;
--   honor:  your average honor there.
-- While such matches are few, both lean on what the rest of your matches say:
--   length -> that battleground's average length (wins and losses), shifted by
--             how much longer your wins (losses) run overall -> overall average;
--   honor  -> your honor per minute in wins (losses), times that battleground's
--             factor (how much more or less it gave than your wins and losses
--             elsewhere predict), times the length above.
-- The leaning weighs as PRIOR (2) matches, so with every match of its own a
-- battleground's real numbers take over. Time per match = length + the time
-- inside before and after the match + the queue.
local ADDON, ns = ...

local PRIOR = 2
local DEFAULT_LEN = 900      -- 15 min while nothing is logged
local DEFAULT_OVER = 120     -- inside before the gates open and after the end
local RESULTS = { "W", "L" }
ns.MODEL_PRIOR = PRIOR

-- an average pulled toward prior, which weighs as k samples
local function Shrink(sum, n, prior, k)
    k = k or PRIOR
    return (sum + k * prior) / (n + k)
end

local function Acc()
    return { n = 0, hSum = 0, hN = 0, measuredN = 0, lenSum = 0, lenN = 0, rateH = 0, rateLen = 0,
        splitN = 0, duringSum = 0, endSum = 0, splitLen = 0,
        qSum = 0, qN = 0, kbSum = 0, hkSum = 0, sbN = 0 }
end

-- one usable match: a known battleground, won or lost, not left out
local function Sample(m)
    if m.excluded or not (m.result == "W" or m.result == "L") then return nil end
    if not ns.BG_MARK[m.bg] then return nil end
    local h, measured = ns.BestHonor(m)
    local len = m.matchSec or m.inBgSec
    if len and len < 60 then len = nil end
    return { bg = m.bg, r = m.result, h = h, measured = measured, len = len, m = m }
end

local function Add(a, s)
    local m = s.m
    a.n = a.n + 1
    if s.h then
        a.hSum, a.hN = a.hSum + s.h, a.hN + 1
        if s.measured then a.measuredN = a.measuredN + 1 end
    end
    if s.len then a.lenSum, a.lenN = a.lenSum + s.len, a.lenN + 1 end
    if s.h and s.len then a.rateH, a.rateLen = a.rateH + s.h, a.rateLen + s.len end
    -- measured matches split their honor: during the match (kills, objectives) and at the end
    if s.measured and m.matchSec and m.matchSec > 0 then
        a.splitN = a.splitN + 1
        a.duringSum = a.duringSum + (m.hDuring or 0)
        a.endSum = a.endSum + (m.hEnd or 0) + (m.hAfter or 0)
        a.splitLen = a.splitLen + m.matchSec
    end
    if m.queueSec then a.qSum, a.qN = a.qSum + m.queueSec, a.qN + 1 end
    if m.sb then
        a.sbN = a.sbN + 1
        a.kbSum, a.hkSum = a.kbSum + (m.sb.kb or 0), a.hkSum + (m.sb.hk or 0)
    end
end

function ns.Model()
    local S = ns.DB.settings
    local all, byR, byB, cell = Acc(), { W = Acc(), L = Acc() }, {}, {}
    for _, bg in ipairs(ns.BG_ORDER) do
        byB[bg] = Acc()
        cell[bg] = { W = Acc(), L = Acc() }
    end
    local samples = {}
    local overSum, overN = 0, 0
    local marks = { W = { sum = 0, n = 0 }, L = { sum = 0, n = 0 } }
    for _, m in ipairs(ns.DB.matches) do
        local s = Sample(m)
        if s then
            samples[#samples + 1] = s
            Add(all, s)
            Add(byR[s.r], s)
            Add(byB[s.bg], s)
            Add(cell[s.bg][s.r], s)
            if m.marksTracked then
                local got = type(m.marks) == "table" and m.marks[s.bg] or 0
                marks[s.r].sum, marks[s.r].n = marks[s.r].sum + got, marks[s.r].n + 1
            end
        end
        if not m.excluded and m.inBgSec and m.matchSec then
            local over = m.inBgSec - m.matchSec
            if over >= 0 and over <= 900 then overSum, overN = overSum + over, overN + 1 end
        end
    end

    local M = { samples = samples, all = all, byR = byR, byB = byB, cell = cell, n = #samples, prior = PRIOR }
    M.lenAll = all.lenN > 0 and all.lenSum / all.lenN or DEFAULT_LEN
    M.over, M.overKnown = overN > 0 and overSum / overN or DEFAULT_OVER, overN > 0
    M.rateAll = all.rateLen > 0 and all.rateH / all.rateLen or ((S.defaultHonor or 350) / M.lenAll)

    -- per result: honor per second and length
    M.rateR, M.lenR = {}, {}
    for _, r in ipairs(RESULTS) do
        local a = byR[r]
        M.rateR[r] = (a.rateH + PRIOR * M.rateAll * M.lenAll) / (a.rateLen + PRIOR * M.lenAll)
        M.lenR[r] = Shrink(a.lenSum, a.lenN, M.lenAll)
    end

    -- per battleground: length, and its honor against what your wins / losses predict
    local ebar = M.rateAll * M.lenAll
    M.factor, M.lenB, M.queueB = {}, {}, {}
    M.queueAll = all.qN > 0 and all.qSum / all.qN or nil
    for _, bg in ipairs(ns.BG_ORDER) do
        local O, E = 0, 0
        for _, s in ipairs(samples) do
            if s.bg == bg and s.h and s.len then
                O = O + s.h
                E = E + M.rateR[s.r] * s.len
            end
        end
        M.factor[bg] = (O + PRIOR * ebar) / (E + PRIOR * ebar)
        M.lenB[bg] = Shrink(byB[bg].lenSum, byB[bg].lenN, M.lenAll)
        M.queueB[bg] = M.queueAll and Shrink(byB[bg].qSum, byB[bg].qN, M.queueAll) or nil
    end

    -- win rate: overall leans on 50 %, a battleground's on your overall
    M.wins, M.fin = byR.W.n, byR.W.n + byR.L.n
    M.wrRaw = M.fin > 0 and M.wins / M.fin or nil
    M.wrAll = Shrink(M.wins, M.fin, 0.5)
    M.wrB = { all = M.wrAll }
    for _, bg in ipairs(ns.BG_ORDER) do
        local c = cell[bg]
        M.wrB[bg] = Shrink(c.W.n, c.W.n + c.L.n, M.wrAll)
    end

    -- marks per win / loss: counted ones after PRIOR matches, else the settings
    M.marksR, M.marksSrc, M.marksCounted = {}, {}, marks.W.n + marks.L.n
    for _, r in ipairs(RESULTS) do
        local k = marks[r]
        if k.n >= PRIOR then
            M.marksR[r], M.marksSrc[r] = k.sum / k.n, "counted"
        else
            M.marksR[r], M.marksSrc[r] = (r == "W" and S.marksWin or S.marksLoss), "settings"
        end
    end

    -- the estimate of every battleground and result; "all" = any battleground
    M.est = { all = {} }
    for _, r in ipairs(RESULTS) do
        local a = byR[r]
        local len = M.lenR[r]
        M.est.all[r] = { honor = Shrink(a.hSum, a.hN, M.rateR[r] * len), len = len,
            time = len + M.over + (M.queueAll or 0), n = a.n }
    end
    for _, bg in ipairs(ns.BG_ORDER) do
        M.est[bg] = {}
        for _, r in ipairs(RESULTS) do
            local c = cell[bg][r]
            local len = Shrink(c.lenSum, c.lenN, M.lenB[bg] * (M.lenR[r] / M.lenAll))
            local honor = Shrink(c.hSum, c.hN, M.rateR[r] * M.factor[bg] * len)
            M.est[bg][r] = { honor = honor, len = len, time = len + M.over + (M.queueB[bg] or 0), n = c.n }
        end
    end

    -- a battleground ("all" too) at win rate p; p nil: your own win rate there
    function M.Mix(bg, p)
        local e = M.est[bg]
        p = p or M.wrB[bg] or M.wrAll
        local w, l = e.W, e.L
        local honor = p * w.honor + (1 - p) * l.honor
        local time = p * w.time + (1 - p) * l.time
        local mk = p * M.marksR.W + (1 - p) * M.marksR.L
        return { p = p, honor = honor, time = time, len = p * w.len + (1 - p) * l.len, marks = mk,
            perHour = honor / math.max(60, time) * 3600, marksPerHour = mk / math.max(60, time) * 3600 }
    end

    -- the battleground with the most honor per hour at win rate p
    function M.Best(p)
        local best, bestRate
        for _, bg in ipairs(ns.BG_ORDER) do
            local rate = M.Mix(bg, p).perHour
            if not bestRate or rate > bestRate then best, bestRate = bg, rate end
        end
        return best, bestRate
    end

    return M
end
