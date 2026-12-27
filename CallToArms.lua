-- Battleground Farmer - Call to Arms, the battleground of the week
--
-- One battleground a week (Tuesday 08:00 realm time, in turn) pays more honor.
-- Which one it is comes from the client (battleground list, then calendar); the
-- known rotation is the fallback, and the only source for matches already played.
--
-- Matches played there are only marked (m.cta): their honor stays as measured and the
-- estimates don't correct for it. Blizzard names no size for the bonus. Seen on
-- Darkspear Islands (7 and 8 December 2026): honor for resources doubled (27 -> 54),
-- win bonus and flags stayed; no visible bonus in Warsong Gulch.
local ADDON, ns = ...

local Num, Str, Plain = ns.Num, ns.Str, ns.Plain
local BG_NAMES = ns.BG_NAMES

-- ---------- the rotation ----------

local ROTATION = { "DS", "AB", "WSG" }
local WEEK = 7 * 86400

-- the client's Holidays table (events 1840 DS, 1841 AB, 1842 WSG): 7 days on, 14 off
-- battleground of the week at a time() value, nil before the weeks we know
function ns.ScheduledCTA(t)
    -- the week of Darkspear Islands that began on Tuesday, 8 December 2026
    local start = time({ year = 2026, month = 12, day = 8, hour = 8, min = 0, sec = 0 })
    local week = math.floor(((t or time()) - start) / WEEK)
    if week < -4 then return nil end   -- known since 10 November 2026
    return ROTATION[week % 3 + 1]
end

-- ---------- what the client says ----------

local function KeyOf(name, mapID)
    if mapID and ns.BG_BY_INSTANCE[mapID] then return ns.BG_BY_INSTANCE[mapID] end
    return name and ns.BG_BY_NAME[string.lower(name)] or nil
end

-- the battleground list's holiday flag; nil unless exactly one battleground has it
local function FromList()
    local found
    local n = 20
    if GetNumBattlegroundTypes then
        local ok, v = pcall(GetNumBattlegroundTypes)
        n = ok and Num(v) or n
    end
    for i = 1, n do
        local name, mapID, holiday, random
        if C_PvP and C_PvP.GetBattlegroundInfo then
            local ok, info = pcall(C_PvP.GetBattlegroundInfo, i)
            if ok and type(info) == "table" then
                name, mapID, holiday, random = Str(info.name), Num(info.mapID), info.isHoliday, info.isRandom
            end
        elseif GetBattlegroundInfo then
            local ok, nm, _, hol, rnd, _, _, inst = pcall(GetBattlegroundInfo, i)
            if ok then name, mapID, holiday, random = Str(nm), Num(inst), hol, rnd end
        end
        if Plain(holiday) and holiday == true and not (Plain(random) and random == true) then
            local key = KeyOf(name, mapID)
            if key and found and key ~= found then return nil end
            found = key or found
        end
    end
    return found
end

local function Minutes(ct)
    if type(ct) ~= "table" then return nil end
    local h, m = Num(ct.hour), Num(ct.minute)
    return h and h * 60 + (m or 0) or nil
end

-- today's "Call to Arms: <battleground>" in the calendar
local function FromCalendar()
    local C = C_Calendar
    if not (C and C.GetNumDayEvents and C.GetDayEvent and C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime) then return nil end
    local ok, now = pcall(C_DateAndTime.GetCurrentCalendarTime)
    if not ok or type(now) ~= "table" then return nil end
    local day, month, year = Num(now.monthDay), Num(now.month), Num(now.year)
    if not (day and month and year) then return nil end
    -- offsets count from the month the calendar shows, which the player may have changed
    local offset = 0
    if C.GetMonthInfo then
        local okM, shown = pcall(C.GetMonthInfo, 0)
        local sm = okM and type(shown) == "table" and Num(shown.month)
        local sy = okM and type(shown) == "table" and Num(shown.year)
        if sm and sy then offset = (year - sy) * 12 + month - sm end
    end
    local okN, n = pcall(C.GetNumDayEvents, offset, day)
    local clock = Minutes(now) or 0
    for i = 1, okN and Num(n) or 0 do
        local okE, e = pcall(C.GetDayEvent, offset, day, i)
        local title = okE and type(e) == "table" and Str(e.title)
        if title and Str(e.calendarType) == "HOLIDAY" and string.find(string.lower(title), "call to arms", 1, true) then
            local seq = Str(e.sequenceType)
            local from, to = Minutes(e.startTime), Minutes(e.endTime)
            local on = not (seq == "START" and from and clock < from) and not (seq == "END" and to and clock >= to)
            if on then
                for name, key in pairs(ns.BG_BY_NAME) do
                    if string.find(string.lower(title), name, 1, true) then return key end
                end
            end
        end
    end
    return nil
end

local cached, cachedFrom, cachedAt

-- this week's battleground and where that came from
function ns.CurrentCTA()
    if not cachedAt or GetTime() - cachedAt > 60 then
        cachedAt = GetTime()
        local key, from = FromList(), "battleground list"
        if not key then key, from = FromCalendar(), "calendar" end
        if not key then key, from = ns.ScheduledCTA(), "known rotation" end
        cached, cachedFrom = key, from
    end
    return cached, cachedFrom
end

function ns.CTADebug()
    return string.format("Call to Arms: battleground list %s, calendar %s, known rotation %s",
        FromList() or "-", FromCalendar() or "-", ns.ScheduledCTA() or "-")
end

-- ---------- the mark on a match ----------

-- live: the match starts now; else by its date
function ns.TagCTA(m, live)
    local key
    if live then key = ns.CurrentCTA() else key = ns.ScheduledCTA(m.t) end
    m.cta = (key ~= nil and key == m.bg) or nil
end

-- the calendar arrives only after it was asked for, and not while loading
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "CALENDAR_UPDATE_EVENT_LIST" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        C_Timer.After(5, function()
            if C_Calendar and C_Calendar.OpenCalendar then pcall(C_Calendar.OpenCalendar) end
        end)
    else
        cachedAt = nil
    end
end)
