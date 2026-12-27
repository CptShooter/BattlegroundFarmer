-- Battleground Farmer - tracking
--
-- Every battleground gets one record: which one, the result, your own
-- scoreboard line, queue and match time, and the honor you got. Honor is
-- measured from the honor currency itself (not the scoreboard), split into
--   during: before the match ended (kills, objectives),
--   end:    at the end of the match (win / loss bonus),
--   after:  within GRACE seconds after leaving (bonuses that land on the way out).
-- Honor gained outside battlegrounds is counted on its own.
local ADDON, ns = ...

-- the TOC's version once packaged (the packager writes it from the git tag);
-- "dev" when the addon runs straight from its git folder
local function AddonVersion()
    local fn = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not fn then return "dev" end
    local ok, v = pcall(fn, ADDON, "Version")
    if ok and type(v) == "string" and v ~= "" and not string.find(v, "^@") then return v end
    return "dev"
end
ns.VERSION = AddonVersion()
local GRACE = 60      -- seconds after leaving in which honor still counts for the match
local LOOKBACK = 5    -- honor this close before the end counts as end-of-match honor
local TICK = 2        -- seconds between honor checks
local SETTLE = 8      -- seconds after login / reload: currency data may still arrive, no gains counted

local DB              -- BattlegroundFarmerDB once loaded
local settleUntil = 0

-- ---------- safe reads: the client hides some values ("secret") ----------

local function Plain(v)
    return v ~= nil and not (issecretvalue and issecretvalue(v))
end
local function Num(v)
    if not Plain(v) then return nil end
    return tonumber(v)
end
local function Str(v)
    if not Plain(v) or type(v) ~= "string" then return nil end
    return v
end
ns.Plain, ns.Num, ns.Str = Plain, Num, Str

local function Say(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffb347BG Farmer:|r " .. msg)
end
ns.Say = Say

-- 12345 -> "12,345"
function ns.Fmt(n)
    if n == nil then return "-" end
    local s = tostring(math.floor(n + 0.5))
    local k
    repeat s, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
    return s
end

-- seconds -> "12:05" or "1:02:05"
function ns.Clock(sec)
    if not sec then return "-" end
    sec = math.floor(sec + 0.5)
    if sec >= 3600 then
        return string.format("%d:%02d:%02d", math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60)
    end
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function FirstWord(name)
    return type(name) == "string" and string.match(name, "^[^%s%-]+") or nil
end
ns.FirstWord = FirstWord

-- ---------- which battleground ----------

local BG_NAMES = {
    WSG = "Warsong Gulch", AB = "Arathi Basin", AV = "Alterac Valley",
    DS = "Darkspear Islands", EOTS = "Eye of the Storm",
}
local BG_BY_INSTANCE = {
    [489] = "WSG", [2106] = "WSG", [529] = "AB", [2107] = "AB", [30] = "AV",
    [2997] = "DS", [566] = "EOTS", [968] = "EOTS",
}
local BG_BY_NAME = {}
for key, name in pairs(BG_NAMES) do BG_BY_NAME[string.lower(name)] = key end
ns.BG_NAMES, ns.BG_BY_INSTANCE, ns.BG_BY_NAME = BG_NAMES, BG_BY_INSTANCE, BG_BY_NAME

local function InPvPInstance()
    local ok, inInst, kind = pcall(IsInInstance)
    return ok and Plain(inInst) and inInst and Str(kind) == "pvp" or false
end
ns.InPvPInstance = InPvPInstance

-- key ("WSG", ... or "?"), the client's name for it, instance ID
local function BGInfo()
    local name, iid
    if GetInstanceInfo then
        local ok, n, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
        if ok then name, iid = Str(n), Num(id) end
    end
    local key = (iid and BG_BY_INSTANCE[iid]) or (name and BG_BY_NAME[string.lower(name)])
    return key or "?", name or (key and BG_NAMES[key]) or "?", iid
end
ns.BGInfo = BGInfo

-- ---------- honor: which currency, how much ----------

local honorNames
local function IsHonorName(name)
    if type(name) ~= "string" then return false end
    if not honorNames then
        honorNames = { ["honor"] = true, ["honor points"] = true }
        for _, g in ipairs({ "HONOR", "HONOR_POINTS" }) do
            local s = Str(_G[g])
            if s then honorNames[string.lower(s)] = true end
        end
    end
    return honorNames[string.lower(name)] == true
end

local HONOR_CANDIDATES = { 1792, 1901 }

-- quantity, name of a currency (nil when the client doesn't know it)
local function CurrencyAmount(id)
    if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return nil end
    local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, id)
    if not ok or type(info) ~= "table" then return nil end
    return Num(info.quantity), Str(info.name)
end
ns.CurrencyAmount = CurrencyAmount

-- The honor currency as the character's currency tab lists it; else the known
-- IDs whose name says honor.
local function DetectHonorID()
    local C = C_CurrencyInfo
    if C and C.GetCurrencyListSize and C.GetCurrencyListInfo then
        local ok, n = pcall(C.GetCurrencyListSize)
        n = ok and Num(n) or 0
        for i = 1, n do
            local okI, info = pcall(C.GetCurrencyListInfo, i)
            if okI and type(info) == "table" and info.isHeader ~= true and IsHonorName(Str(info.name)) then
                local id = Num(info.currencyID)
                if not id and C.GetCurrencyListLink then
                    local okL, link = pcall(C.GetCurrencyListLink, i)
                    link = okL and Str(link) or nil
                    id = link and tonumber(string.match(link, "currency:(%d+)")) or nil
                end
                if id then return id end
            end
        end
    end
    local best, bestQ
    for _, id in ipairs(HONOR_CANDIDATES) do
        local q, name = CurrencyAmount(id)
        if q and IsHonorName(name) and (not bestQ or q > bestQ) then best, bestQ = id, q end
    end
    return best
end

local lastDetect = -100
local function HonorID()
    if DB.honorID then return DB.honorID end
    if GetTime() - lastDetect < 30 then return nil end
    lastDetect = GetTime()
    DB.honorID = DetectHonorID()
    return DB.honorID
end

-- total honor and where it was read ("currency 1792", "GetHonorCurrency"), or nil
local function ReadHonor()
    if not DB then return nil end
    local id = HonorID()
    if id then
        local q = CurrencyAmount(id)
        if q then return q, "currency " .. id end
    end
    if GetHonorCurrency then
        local ok, v = pcall(GetHonorCurrency)
        v = ok and Num(v) or nil
        if v then return v, "GetHonorCurrency" end
    end
    return nil, nil
end
ns.ReadHonor = ReadHonor

-- ---------- honor gains go to the match, the match just left, or outside ----------

local function Elapsed(m)
    return time() - (m.t or time())
end

local function AddHonor(delta, src)
    local now = time()
    local m = DB.active
    if m then
        local phase = m.endedAt and "E" or "M"
        if phase == "E" then m.hEnd = (m.hEnd or 0) + delta else m.hDuring = (m.hDuring or 0) + delta end
        m.log[#m.log + 1] = { Elapsed(m), delta, phase, src }
        return
    end
    local last = DB.matches[#DB.matches]
    if delta > 0 and last and last.leftAt and not last.imported and now - last.leftAt <= GRACE then
        last.hAfter = (last.hAfter or 0) + delta
        if type(last.log) ~= "table" then last.log = {} end
        last.log[#last.log + 1] = { now - (last.t or now), delta, "A", src }
        last.honorEnd = DB.lastHonor
        return
    end
    local o = DB.outside
    if delta > 0 then o.gained = o.gained + delta else o.spent = o.spent - delta end
    o.log[#o.log + 1] = { now, delta, src }
    while #o.log > 200 do table.remove(o.log, 1) end
end

local function CheckHonor(src)
    if not DB then return end
    local now, how = ReadHonor()
    if now == nil then return end
    ns.honorReadable = true
    -- a new source or the first read: a fresh start, nothing gained
    if how ~= DB.honorHow or DB.lastHonor == nil or GetTime() < settleUntil then
        DB.honorHow, DB.lastHonor = how, now
        return
    end
    local delta = now - DB.lastHonor
    DB.lastHonor = now
    if delta ~= 0 then AddHonor(delta, src) end
end
ns.CheckHonor = CheckHonor

-- "You have been awarded 433 honor points.", "... (Estimated Honor Points: 12)":
-- the honor is the last number. Counted as a cross-check; used as the honor
-- itself only when the client gives no honor total at all.
local function ChatHonor(msg)
    msg = Str(msg)
    if not msg or not DB then return end
    local last
    for num in string.gmatch(msg, "%d[%d,%.]*") do last = num end
    if not last then return end
    last = string.gsub(last, ",", "")
    last = string.gsub(last, "%.$", "")
    local amount = tonumber(last)
    if not amount or amount <= 0 then return end
    local m = DB.active
    if m then
        m.hChat = (m.hChat or 0) + amount
        m.hChatN = (m.hChatN or 0) + 1
    end
    if not ns.honorReadable then AddHonor(amount, "chat") end
end

-- ---------- marks of honor ----------
-- Fixed per result, from the settings (WoW Forever: a win gives 3 of the battleground's
-- mark, a loss 1). Item counts are read only for the marks you hold (farm planner).

local MARK_BG = { [20558] = "WSG", [20559] = "AB", [20560] = "AV", [274895] = "DS" }
local BG_MARK = { WSG = 20558, AB = 20559, AV = 20560, DS = 274895 }
ns.MARK_BG, ns.BG_MARK = MARK_BG, BG_MARK

-- items in bags and bank (nil when the client can't tell)
local function ItemCount(id)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not fn then return nil end
    local ok, n = pcall(fn, id, true)
    return ok and Num(n) or nil
end
ns.ItemCount = ItemCount

-- the battleground whose marks a match gives and how many (nil: none, e.g. left early)
function ns.MatchMarks(m)
    if not (BG_MARK[m.bg] and DB) then return nil end
    local S = DB.settings
    if m.result == "W" then return m.bg, S.marksWin end
    if m.result == "L" or m.result == "D" then return m.bg, S.marksLoss end
    return nil
end

-- ---------- queue time ----------
-- DB.queues[slot] = { map, status, since, confirmAt, activeAt } in time() seconds;
-- since = when you joined (the client's own wait time, read on every scan).
-- DB.wait = { since, at }: the earliest join among the queues still waiting, refreshed
-- on every scan and kept apart from the slots, so slots read as free on the way into
-- a battleground can't lose it. DB.qlog = the last queue states the client reported
-- and the queue each match got (/bgf debug).

local QLOG_MAX = 40

local function QLog(e)
    if type(DB.qlog) ~= "table" then DB.qlog = {} end
    e.t = time()
    DB.qlog[#DB.qlog + 1] = e
    while #DB.qlog > QLOG_MAX do table.remove(DB.qlog, 1) end
end

-- slots to read and what GetMaxBattlefieldID said: never fewer than 3, so a low
-- or unreadable count can't hide the queue that pops
local function QueueSlots()
    local n
    if GetMaxBattlefieldID then
        local ok, v = pcall(GetMaxBattlefieldID)
        n = ok and Num(v) or nil
    end
    return math.max(n or 0, 3), n
end
ns.QueueSlots = QueueSlots

local seenStatus = {}   -- slot -> what the client said last, for the log

local function ScanQueues()
    if not (DB and GetBattlefieldStatus) then return end
    local slots, reported = QueueSlots()
    local now = time()
    for i = 1, slots do
        local okS, rawStatus, rawMap = pcall(GetBattlefieldStatus, i)
        local status = okS and Str(rawStatus) or nil
        local map = okS and Str(rawMap) or nil
        local q = DB.queues[i]
        local waited
        if status == "queued" then
            if not q or q.status ~= "queued" or (q.map and map and q.map ~= map) then
                q = { since = now, map = map }
                DB.queues[i] = q
            end
            -- the client's own wait time, read on every scan, so a stale start can't linger
            if GetBattlefieldTimeWaited then
                local okW, ms = pcall(GetBattlefieldTimeWaited, i)
                ms = okW and Num(ms) or nil
                if ms and ms > 0 then
                    waited = math.floor(ms / 1000)
                    q.since = now - waited
                end
            end
            q.status, q.map = "queued", q.map or map
        elseif status == "confirm" or status == "active" then
            if not q then q = { map = map }; DB.queues[i] = q end
            if q.status ~= status then
                if status == "confirm" then q.confirmAt = now else q.activeAt = now end
            end
            q.status, q.map = status, q.map or map
        elseif status then
            DB.queues[i] = nil   -- "none", "error": the slot is free
        end
        -- (no readable status: keep what we know)
        local said = (not okS and "error") or status or (rawStatus == nil and "nil" or "hidden")
        if seenStatus[i] ~= said and not (seenStatus[i] == nil and said == "none") then
            QLog({ slot = i, status = said, map = map, waited = waited, max = reported })
        end
        seenStatus[i] = said
    end
    local earliest
    for i, q in pairs(DB.queues) do
        if type(i) ~= "number" or i > slots then
            DB.queues[i] = nil
        elseif (q.status == "queued" or q.status == "confirm") and q.since and (not earliest or q.since < earliest) then
            earliest = q.since
        end
    end
    if earliest then DB.wait = { since = earliest, at = now } end
end

-- When the wait for this battleground began: the earliest join among the queues
-- seen waiting (up to WAIT_FRESH seconds before entering), or leaving the last
-- battleground if that was later: time spent in a match is no queue.
local WAIT_FRESH = 600

local function QueueStart(m)
    ScanQueues()
    local w = DB.wait
    if not (w and w.since and m.t - w.at <= WAIT_FRESH) then return nil, "no wait seen" end
    local since, how = w.since, "waiting since " .. date("%H:%M:%S", w.since)
    local last = DB.matches[#DB.matches]
    local left = last and (last.leftAt or last.endedAt)
    if left and left > since and left <= m.t then since, how = left, how .. ", from leaving the last" end
    return since, how
end

-- ---------- match clock and winner ----------

local function ActiveMatchSec()
    if C_PvP and C_PvP.GetActiveMatchDuration then
        local ok, v = pcall(C_PvP.GetActiveMatchDuration)
        v = ok and Num(v) or nil
        if v and v > 0 then return math.floor(v) end
    end
    return nil
end

local function InstanceRunSec()
    if GetBattlefieldInstanceRunTime then
        local ok, v = pcall(GetBattlefieldInstanceRunTime)
        v = ok and Num(v) or nil
        if v and v > 0 then return math.floor(v / 1000) end
    end
    return nil
end

local function WinnerIndex()
    if GetBattlefieldWinner then
        local ok, v = pcall(GetBattlefieldWinner)
        if ok then return Num(v) end
    end
    return nil
end

local function WinnerName(i)
    if i == 0 then return "Horde" elseif i == 1 then return "Alliance" elseif i ~= nil then return "Draw" end
    return nil
end

-- While the match runs the winner is nil. A value already there on entry (left
-- over, or this client's "nobody yet") only counts once it has changed.
local function EndedWinner(m)
    local w = WinnerIndex()
    if w == nil then m.idleWinner = nil; return nil end
    if m.idleWinner ~= nil and w == m.idleWinner then return nil end
    return w
end

-- ---------- scoreboard: your own line ----------

local function StatNames()
    local names = {}
    if C_PvP and C_PvP.GetMatchPVPStatColumns then
        local ok, list = pcall(C_PvP.GetMatchPVPStatColumns)
        if ok and type(list) == "table" then
            for _, c in ipairs(list) do
                local id = Num(c.pvpStatID)
                if id then names[id] = { name = Str(c.name), order = Num(c.orderIndex) } end
            end
        end
    end
    return names
end

local function ReadRow(i, statNames)
    if C_PvP and C_PvP.GetScoreInfo then
        local ok, info = pcall(C_PvP.GetScoreInfo, i)
        if ok and type(info) == "table" then
            local p = { name = Str(info.name), guid = Str(info.guid), f = Num(info.faction),
                kb = Num(info.killingBlows), hk = Num(info.honorableKills), d = Num(info.deaths),
                h = Num(info.honorGained), dmg = Num(info.damageDone), heal = Num(info.healingDone), stats = {} }
            if type(info.stats) == "table" then
                local stats = {}
                for _, st in ipairs(info.stats) do
                    local id = Num(st.pvpStatID)
                    local col = id and statNames[id]
                    stats[#stats + 1] = {
                        n = (col and col.name) or Str(st.name) or ("stat " .. tostring(id or "?")),
                        v = Num(st.pvpStatValue),
                        o = (col and col.order) or Num(st.orderIndex) or #stats,
                    }
                end
                table.sort(stats, function(a, b) return a.o < b.o end)
                for _, s in ipairs(stats) do s.o = nil end
                p.stats = stats
            end
            return p
        end
    end
    if GetBattlefieldScore then
        local ok, n, kb, hk, d, h, f, _, _, _, _, dmg, heal = pcall(GetBattlefieldScore, i)
        if ok then
            local p = { name = Str(n), f = Num(f), kb = Num(kb), hk = Num(hk), d = Num(d), h = Num(h),
                dmg = Num(dmg), heal = Num(heal), stats = {} }
            if GetNumBattlefieldStats and GetBattlefieldStatInfo and GetBattlefieldStatData then
                local okN, cnt = pcall(GetNumBattlefieldStats)
                cnt = okN and Num(cnt) or 0
                for c = 1, cnt do
                    local okI, text = pcall(GetBattlefieldStatInfo, c)
                    local okD, v = pcall(GetBattlefieldStatData, i, c)
                    p.stats[#p.stats + 1] = { n = okI and Str(text) or ("stat " .. c), v = okD and Num(v) or nil }
                end
            end
            return p
        end
    end
    return nil
end

local function UpdateResult(m)
    if not m.winner then return end
    local side = m.side or m.faction
    if m.winner == "Draw" then m.result = "D"
    elseif side then m.result = (m.winner == side) and "W" or "L" end
end

local function ReadScoreboard(m)
    if not GetNumBattlefieldScores then return end
    local ok, n = pcall(GetNumBattlefieldScores)
    n = ok and Num(n) or 0
    if n == 0 then return end
    local statNames = StatNames()
    local myGuid = Str(UnitGUID("player"))
    local myName = Str(UnitName("player"))
    local own, counts = nil, {}
    for i = 1, n do
        local okR, p = pcall(ReadRow, i, statNames)
        if okR and p then
            if p.f then counts[p.f] = (counts[p.f] or 0) + 1 end
            if not own then
                if p.guid and myGuid then
                    if p.guid == myGuid then own = p end
                elseif myName and FirstWord(p.name) == myName then
                    own = p
                end
            end
        end
    end
    m.players = n
    if not own then return end
    m.sb = { kb = own.kb, hk = own.hk, d = own.d, h = own.h, dmg = own.dmg, heal = own.heal, stats = own.stats }
    if own.f == 0 then m.side = "Horde" elseif own.f == 1 then m.side = "Alliance" end
    if own.f then
        m.team = counts[own.f]
        m.enemy = counts[1 - own.f]
    end
    UpdateResult(m)
end

local lastScoreRead = 0
local function ScoreUpdated()
    local m = DB and DB.active
    if not m then return end
    if not m.endedAt and GetTime() - lastScoreRead < 3 then return end
    lastScoreRead = GetTime()
    pcall(ReadScoreboard, m)
end

local function RequestScore()
    if RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
end

-- ---------- match lifecycle ----------

local function MarkEnded(winnerIndex, duration)
    local m = DB.active
    if not m or m.endedAt then return end
    local w = WinnerName(winnerIndex) or WinnerName(WinnerIndex())
    if not w then return end
    CheckHonor()
    m.endedAt = time()
    m.winner = w
    m.matchSec = duration or ActiveMatchSec()
    m.runSec = InstanceRunSec()
    -- honor that landed a moment before the end is the end-of-match bonus
    local cut = Elapsed(m) - LOOKBACK
    for _, e in ipairs(m.log) do
        if e[3] == "M" and e[1] >= cut then
            e[3] = "E"
            m.hDuring = m.hDuring - e[2]
            m.hEnd = m.hEnd + e[2]
        end
    end
    UpdateResult(m)
    RequestScore()
    C_Timer.After(2, function()
        if DB.active == m then pcall(ReadScoreboard, m) end
    end)
end

local function StartMatch()
    CheckHonor()   -- anything before this belongs outside
    local key, name, iid = BGInfo()
    local _, classToken = UnitClass("player")
    local m = {
        t = time(), bg = key, bgName = name, iid = iid,
        faction = Str(UnitFactionGroup("player")), class = Str(classToken), level = Num(UnitLevel("player")),
        hDuring = 0, hEnd = 0, hAfter = 0, hChat = 0, hChatN = 0, log = {},
        honorStart = DB.lastHonor, runAtEntry = InstanceRunSec(), lastSeen = time(),
        idleWinner = WinnerIndex(),
    }
    -- queue: from joining (or leaving the last battleground) to entering this one
    local since, how = QueueStart(m)
    if since then m.queueSec = math.max(0, m.t - since) end
    QLog({ slot = "-", status = "entered", map = name, waited = m.queueSec, note = how })
    ns.TagCTA(m, true)
    DB.active = m
    RequestScore()
    Say("logging " .. (BG_NAMES[key] or name or "this battleground") .. (m.cta and " (Call to Arms)" or "") .. ".")
end

-- offline: logged out inside and back in elsewhere; the match ended when last seen
local function Finish(offline)
    local m = DB.active
    if not m then return end
    DB.active = nil
    local now = time()
    m.leftAt = offline and (m.lastSeen or now) or now
    m.inBgSec = math.max(0, m.leftAt - m.t)
    if not m.result then m.result = m.endedAt and "?" or "left" end
    m.honorEnd = DB.lastHonor
    m.src = ns.honorReadable and DB.honorHow or ((m.hChatN or 0) > 0 and "chat" or nil)
    m.lastSeen = nil
    DB.matches[#DB.matches + 1] = m
    if ns.RefreshUI then ns.RefreshUI() end
    -- after the first bonuses that land on the way out
    C_Timer.After(8, function()
        if not offline and DB.settings.chatLine and ns.PrintMatch then ns.PrintMatch(m) end
        if ns.RefreshUI then ns.RefreshUI() end
    end)
end

-- honor of one record: measured from the currency; nil when it wasn't measured
function ns.Total(m)
    if m.imported or not m.src then return nil end
    return (m.hDuring or 0) + (m.hEnd or 0) + (m.hAfter or 0)
end

-- the best honor number a record has: measured, else the scoreboard's; second value true when measured
function ns.BestHonor(m)
    local h = ns.Total(m)
    if h then return h, true end
    if m.sb and m.sb.h then return m.sb.h, false end
    return nil
end

local function OnEnteringWorld(isLogin, isReload)
    -- after a reload the currency data is there already: honor counts at once
    if isLogin then settleUntil = GetTime() + SETTLE elseif isReload then settleUntil = 0 end
    ScanQueues()
    local inBG = InPvPInstance()
    local m = DB.active
    if m then
        local resume = false
        if inBG then
            local _, _, iid = BGInfo()
            local same = iid == nil or m.iid == nil or iid == m.iid
            local quiet = time() - (m.lastSeen or m.t)
            if same and (isReload
                or (isLogin and quiet < 900)
                or (isLogin == nil and isReload == nil and quiet < 30)) then
                resume = true
            end
        end
        if resume then
            m.resumed = (m.resumed or 0) + 1
            m.lastSeen = time()
            return
        end
        CheckHonor()
        Finish(isLogin and true or false)
    end
    if inBG then StartMatch() end
end

local tickN = 0
local function Tick()
    if not DB then return end
    tickN = tickN + 1
    CheckHonor()
    if ns.OnTick then ns.OnTick() end
    ScanQueues()   -- queue pops even if a status event was missed
    local m = DB.active
    if not m then return end
    m.lastSeen = time()
    if m.bg == "?" then
        local key, name, iid = BGInfo()
        if key ~= "?" then
            m.bg, m.bgName, m.iid = key, name, iid
            ns.TagCTA(m, true)
        end
    end
    -- the instance clock may be unknown right on entry: how old it was then
    if m.runAtEntry == nil and not m.endedAt then
        local run = InstanceRunSec()
        if run then m.runAtEntry = math.max(0, run - Elapsed(m)) end
    end
    if not m.endedAt then
        local w = EndedWinner(m)
        if w ~= nil then
            MarkEnded(w)
        elseif tickN % 10 == 0 then
            RequestScore()   -- keeps your scoreboard line fresh, so leaving early still has it
        end
    end
end

-- ---------- events ----------

local function InitDB()
    if type(BattlegroundFarmerDB) ~= "table" then BattlegroundFarmerDB = {} end
    DB = BattlegroundFarmerDB
    if type(DB.matches) ~= "table" then DB.matches = {} end
    if (DB.version or 1) < 3 then
        -- 1.0.0 counted marks from bag deltas (and could count the whole bag); marks
        -- now follow the result, the old counts go
        for _, m in ipairs(DB.matches) do m.marks, m.marksTracked, m.markLog = nil, nil, nil end
        DB.lastMarks = nil
    end
    if (DB.version or 1) < 4 then
        -- Call to Arms is noted per match since version 4; older ones get it from the rotation
        for _, m in ipairs(DB.matches) do ns.TagCTA(m) end
        if DB.active then ns.TagCTA(DB.active) end
    end
    DB.version = 4
    if type(DB.queues) ~= "table" then DB.queues = {} end
    if type(DB.outside) ~= "table" then DB.outside = {} end
    local o = DB.outside
    o.gained, o.spent = o.gained or 0, o.spent or 0
    if type(o.log) ~= "table" then o.log = {} end
    DB.since = DB.since or time()
    -- options (Settings tab)
    if type(DB.settings) ~= "table" then DB.settings = {} end
    local S = DB.settings
    local SETTINGS = { chatLine = true, minimap = true, minimapAngle = 215, marksWin = 3, marksLoss = 1,
        defaultHonor = 350, fillBG = "auto", scenario = "half" }
    for k, v in pairs(SETTINGS) do if S[k] == nil then S[k] = v end end
    -- farm planner: tier "blue" (rare set) or "epic"; include / owned: per item, set by hand
    if type(DB.plan) ~= "table" then DB.plan = {} end
    local P = DB.plan
    P.tier = P.tier or "blue"
    if type(P.include) ~= "table" then P.include = {} end
    if type(P.owned) ~= "table" then P.owned = {} end
    ns.DB = DB
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT",
    "UPDATE_BATTLEFIELD_STATUS", "UPDATE_BATTLEFIELD_SCORE", "PVP_MATCH_COMPLETE",
    "CURRENCY_DISPLAY_UPDATE", "HONOR_CURRENCY_UPDATE", "CHAT_MSG_COMBAT_HONOR_GAIN",
    "PLAYER_PVP_KILLS_CHANGED" }) do
    pcall(ev.RegisterEvent, ev, e)
end

ev:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
    if event == "ADDON_LOADED" then
        if a1 == ADDON then
            InitDB()
            settleUntil = GetTime() + SETTLE   -- until PLAYER_ENTERING_WORLD says login or reload
        end
        return
    end
    if not DB then return end
    if event == "PLAYER_LOGIN" then
        C_Timer.NewTicker(TICK, Tick)
        -- once: the matches Battleground Map Forever already saved
        if not DB.bmfAutoImport then
            C_Timer.After(6, function()
                DB.bmfAutoImport = true
                if ns.ImportBMF then ns.ImportBMF(true) end
            end)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        OnEnteringWorld(a1, a2)
    elseif event == "PLAYER_LOGOUT" then
        if DB.active then DB.active.lastSeen = time() end
    elseif event == "UPDATE_BATTLEFIELD_STATUS" or event == "UPDATE_BATTLEFIELD_SCORE" then
        if event == "UPDATE_BATTLEFIELD_STATUS" then ScanQueues() end
        if DB.active and not DB.active.endedAt then
            local w = EndedWinner(DB.active)
            if w ~= nil then MarkEnded(w) end
        end
        if event == "UPDATE_BATTLEFIELD_SCORE" then ScoreUpdated() end
    elseif event == "PVP_MATCH_COMPLETE" then
        local d = Num(a2)
        MarkEnded(Num(a1), (d and d > 0) and math.floor(d) or nil)
    elseif event == "CURRENCY_DISPLAY_UPDATE" then
        local id = Num(a1)
        if id and not DB.honorID then
            local _, name = CurrencyAmount(id)
            if IsHonorName(name) then DB.honorID = id end
        end
        if id == nil or id == DB.honorID then CheckHonor(Num(a4)) end
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        ChatHonor(a1)
        CheckHonor()
    else   -- HONOR_CURRENCY_UPDATE, PLAYER_PVP_KILLS_CHANGED
        CheckHonor()
    end
end)
