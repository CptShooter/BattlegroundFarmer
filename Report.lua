-- Battleground Farmer - summary, report export, slash commands
local ADDON, ns = ...

local Say, Num, Str = ns.Say, ns.Num, ns.Str
local BG_NAMES = ns.BG_NAMES

local RESULT_TEXT = { W = "win", L = "loss", D = "draw", left = "left early", ["?"] = "unknown" }

local Clock = ns.Clock

local function N(v)
    if v == nil then return "-" end
    if type(v) == "number" then return tostring(math.floor(v + 0.5)) end
    return tostring(v)
end

local function BGKey(m)
    if m.bg and m.bg ~= "?" then return m.bg end
    return m.bgName or "?"
end

local function BGLabel(m)
    return BG_NAMES[m.bg] or m.bgName or m.bg or "?"
end

local function EndHonor(m)
    return (m.hEnd or 0) + (m.hAfter or 0)
end

-- ---------- one match in chat ----------

function ns.PrintMatch(m)
    local res = m.result or "?"
    local color = res == "W" and "|cff55ff55" or (res == "L" and "|cffff5555" or "|cffaaaaaa")
    local parts = { BGLabel(m) .. (m.cta and " |cffffc740(Call to Arms)|r" or ""), color .. (RESULT_TEXT[res] or res) .. "|r", Clock(m.matchSec or m.inBgSec) }
    if m.sb then
        parts[#parts + 1] = string.format("KB %s, HK %s, deaths %s", N(m.sb.kb), N(m.sb.hk), N(m.sb.d))
    end
    local total = ns.Total(m)
    if total then
        parts[#parts + 1] = string.format("honor |cffffd100+%s|r (during %s, end %s)", N(total), N(m.hDuring), N(EndHonor(m)))
    elseif m.sb and m.sb.h then
        parts[#parts + 1] = "scoreboard honor " .. N(m.sb.h)
    end
    local marks = ns.MarksText(m)
    if marks then parts[#parts + 1] = "marks " .. marks end
    if m.queueSec then parts[#parts + 1] = "queue " .. Clock(m.queueSec) end
    Say(table.concat(parts, "  |  "))
end

-- ---------- statistics ----------

local function NewStats()
    return { n = 0, W = 0, L = 0, D = 0, left = 0, other = 0,
        hN = 0, h = 0, during = 0, endh = 0, hW = 0, nW = 0, hL = 0, nL = 0,
        bgHonor = 0, bgSec = 0,          -- matches with measured honor and a known time in the battleground
        qHonor = 0, qSec = 0,            -- ... and also a known queue time
        sbN = 0, sb = 0, sbW = 0, sbNW = 0, sbL = 0, sbNL = 0,
        bothN = 0, bothMeasured = 0, bothSb = 0,
        matchN = 0, matchSec = 0, inN = 0, inSec = 0, queueN = 0, queueSec = 0,
        kb = 0, hk = 0, deaths = 0, sbLines = 0,
        -- best honor per match (measured, else scoreboard): what the window shows
        bN = 0, b = 0, bSbN = 0, bW = 0, bNW = 0, bL = 0, bNL = 0, bTimeHonor = 0, bSec = 0 }
end

local function AddToStats(s, m)
    s.n = s.n + 1
    local r = m.result
    if r == "W" or r == "L" or r == "D" or r == "left" then s[r] = s[r] + 1 else s.other = s.other + 1 end
    local h = ns.Total(m)
    if h then
        s.hN, s.h = s.hN + 1, s.h + h
        s.during, s.endh = s.during + (m.hDuring or 0), s.endh + EndHonor(m)
        if r == "W" then s.hW, s.nW = s.hW + h, s.nW + 1 elseif r == "L" then s.hL, s.nL = s.hL + h, s.nL + 1 end
        if m.inBgSec then
            s.bgHonor, s.bgSec = s.bgHonor + h, s.bgSec + m.inBgSec
            if m.queueSec then s.qHonor, s.qSec = s.qHonor + h, s.qSec + m.inBgSec + m.queueSec end
        end
    end
    local sbh = m.sb and m.sb.h
    if sbh then
        s.sbN, s.sb = s.sbN + 1, s.sb + sbh
        if r == "W" then s.sbW, s.sbNW = s.sbW + sbh, s.sbNW + 1 elseif r == "L" then s.sbL, s.sbNL = s.sbL + sbh, s.sbNL + 1 end
        if h then s.bothN, s.bothMeasured, s.bothSb = s.bothN + 1, s.bothMeasured + h, s.bothSb + sbh end
    end
    local best, measured = ns.BestHonor(m)
    if best then
        s.bN, s.b = s.bN + 1, s.b + best
        if not measured then s.bSbN = s.bSbN + 1 end
        if r == "W" then s.bW, s.bNW = s.bW + best, s.bNW + 1 elseif r == "L" then s.bL, s.bNL = s.bL + best, s.bNL + 1 end
        local sec = m.inBgSec or m.matchSec
        if sec then s.bTimeHonor, s.bSec = s.bTimeHonor + best, s.bSec + sec end
    end
    if m.matchSec then s.matchN, s.matchSec = s.matchN + 1, s.matchSec + m.matchSec end
    if m.inBgSec then s.inN, s.inSec = s.inN + 1, s.inSec + m.inBgSec end
    if m.queueSec then s.queueN, s.queueSec = s.queueN + 1, s.queueSec + m.queueSec end
    if m.sb then
        s.sbLines = s.sbLines + 1
        s.kb = s.kb + (m.sb.kb or 0)
        s.hk = s.hk + (m.sb.hk or 0)
        s.deaths = s.deaths + (m.sb.d or 0)
    end
end

local function Avg(sum, n)
    if not n or n == 0 then return nil end
    return sum / n
end

local function PerHour(honor, sec)
    if not sec or sec <= 0 then return nil end
    return honor / sec * 3600
end

local function Collect()
    local all, per, order = NewStats(), {}, {}
    for _, m in ipairs(ns.DB.matches) do
        if not m.excluded then
            AddToStats(all, m)
            local key = BGKey(m)
            if not per[key] then per[key] = NewStats(); order[#order + 1] = key end
            AddToStats(per[key], m)
        end
    end
    table.sort(order)
    return all, per, order
end
ns.Collect = Collect
ns.Avg, ns.PerHour = Avg, PerHour

-- marks a match gave, e.g. "3 WSG" (from the result)
function ns.MarksText(m)
    local bg, n = ns.MatchMarks(m)
    return (n and n > 0) and (n .. " " .. bg) or nil
end

-- ---------- chat summary ----------

function ns.PrintSummary()
    local all = Collect()
    local honor = ns.ReadHonor()
    if all.n == 0 then
        Say("no battlegrounds logged yet. Current honor: " .. N(honor) .. ".")
        return
    end
    Say(string.format("%d battlegrounds: %d won, %d lost%s. Current honor: %s.",
        all.n, all.W, all.L, all.left > 0 and (", " .. all.left .. " left early") or "", N(honor)))
    if all.hN > 0 then
        Say(string.format("measured honor: %s in %d matches, avg %s (win %s, loss %s), %s per hour in battlegrounds%s.",
            N(all.h), all.hN, N(Avg(all.h, all.hN)), N(Avg(all.hW, all.nW)), N(Avg(all.hL, all.nL)),
            N(PerHour(all.bgHonor, all.bgSec)),
            all.qSec > 0 and (", " .. N(PerHour(all.qHonor, all.qSec)) .. " with queue time") or ""))
    end
    if all.sbN > all.hN then
        Say(string.format("scoreboard honor (incl. imported): avg %s over %d matches.", N(Avg(all.sb, all.sbN)), all.sbN))
    end
    Say("|cffaaaaaa/bgf report|r for the full report to copy.")
end

-- ---------- the report ----------

local function Csv(v)
    if v == nil then return "" end
    v = tostring(v)
    if string.find(v, '[,"\n]') then v = '"' .. string.gsub(v, '"', '""') .. '"' end
    return v
end

local function Round(v)
    if v == nil then return nil end
    return math.floor(v + 0.5)
end

local function Pct(a, b)
    if not b or b == 0 then return nil end
    return Round(a * 100 / b)
end

function ns.BuildReport(full)
    local DB = ns.DB
    local out = {}
    local function line(s) out[#out + 1] = s or "" end
    -- n = the header's column count: empty values keep their commas
    local function row(t, n)
        local cells = {}
        for i = 1, n or #t do cells[i] = Csv(t[i]) end
        line(table.concat(cells, ","))
    end

    local all, per, order = Collect()
    local honor, how = ns.ReadHonor()
    local _, classToken = UnitClass("player")
    local realm = GetRealmName and Str(GetRealmName()) or nil

    line("# Battleground Farmer - report")
    line(string.format("character: %s%s (%s, %s, level %s)", N(Str(UnitName("player"))), realm and ("-" .. realm) or "",
        N(Str(UnitFactionGroup("player"))), N(Str(classToken)), N(Num(UnitLevel("player")))))
    line("exported: " .. date("%Y-%m-%d %H:%M"))
    line("addon: Battleground Farmer " .. ns.VERSION)
    line(string.format("current honor: %s (read from: %s)", N(honor), how or "not readable"))
    line("logging since: " .. date("%Y-%m-%d %H:%M", DB.since or time()))
    line("")
    line("## How to read this")
    line("- honor_total: honor measured from the honor currency while in the battleground and up to 60 s after leaving. Empty when it was not measured (imported rows).")
    line("- honor_during: gained before the match ended (kills, objectives). honor_end: at the end of the match (win/loss bonus). honor_after_leave: within 60 s after leaving. honor_total = during + end + after_leave.")
    line("- honor_scoreboard: the scoreboard's Honor column for you (what the game shows at the end).")
    line("- queue_sec: from joining the queue (or leaving the last battleground, when that was later) to entering this one. in_bg_sec: from entering to leaving. match_sec: the match length the server reports.")
    line("- late_join: you entered a match that was already running (instance older than 150 s on entry).")
    line("- result: W win, L loss, D draw, left = left before the end.")
    line("- source BMF: imported from Battleground Map Forever's match history (scoreboard numbers only, no measured honor, no queue time).")
    line("- marks: marks of honor that came in during the match or within 60 s after it, per battleground (empty: not counted).")
    line("- call_to_arms: the battleground was that week's Call to Arms battleground (bonus honor). Matches logged before addon 1.1.0 are marked from the known rotation.")
    line("- excluded: you took the match out of the statistics in the addon (still listed here, not counted above).")
    line("")

    line("## Summary")
    line(string.format("matches: %d (win %d, loss %d, draw %d, left early %d, unknown %d)", all.n, all.W, all.L, all.D, all.left, all.other))
    line(string.format("winrate: %s%% (of finished matches)", N(Pct(all.W, all.W + all.L + all.D))))
    line(string.format("measured honor: %s over %d matches, avg %s per match (win %s, loss %s)",
        N(all.h), all.hN, N(Avg(all.h, all.hN)), N(Avg(all.hW, all.nW)), N(Avg(all.hL, all.nL))))
    line(string.format("measured honor split: during matches %s, at the end / after leaving %s", N(all.during), N(all.endh)))
    line(string.format("scoreboard honor: avg %s over %d matches (win %s, loss %s)",
        N(Avg(all.sb, all.sbN)), all.sbN, N(Avg(all.sbW, all.sbNW)), N(Avg(all.sbL, all.sbNL))))
    if all.bothN > 0 then
        line(string.format("measured vs scoreboard: %d matches with both, measured / scoreboard = %.2f",
            all.bothN, all.bothSb > 0 and all.bothMeasured / all.bothSb or 0))
    end
    line(string.format("avg match length: %s, avg time in battleground: %s, avg queue: %s (%d matches with a known queue)",
        Clock(Avg(all.matchSec, all.matchN)), Clock(Avg(all.inSec, all.inN)), Clock(Avg(all.queueSec, all.queueN)), all.queueN))
    line(string.format("total time in battlegrounds: %s, total known queue time: %s", Clock(all.inSec), Clock(all.queueSec)))
    line(string.format("honor per hour in battlegrounds: %s; including queue time: %s",
        N(PerHour(all.bgHonor, all.bgSec)), N(PerHour(all.qHonor, all.qSec))))
    if all.sbLines > 0 then
        line(string.format("your averages: KB %.1f, HK %.1f, deaths %.1f (%d matches)",
            all.kb / all.sbLines, all.hk / all.sbLines, all.deaths / all.sbLines, all.sbLines))
    end
    local o = DB.outside
    line(string.format("honor outside battlegrounds since logging began: gained %s, spent %s", N(o.gained), N(o.spent)))
    line("")

    line("## Per battleground (CSV)")
    local bgHead = { "bg", "matches", "wins", "losses", "left_early", "winrate_pct", "avg_honor", "avg_honor_win", "avg_honor_loss",
        "avg_scoreboard_honor", "avg_match_sec", "avg_in_bg_sec", "avg_queue_sec", "honor_per_hour_in_bg", "honor_per_hour_with_queue" }
    row(bgHead)
    for _, key in ipairs(order) do
        local s = per[key]
        row({ BG_NAMES[key] or key, s.n, s.W, s.L, s.left, Pct(s.W, s.W + s.L + s.D),
            Round(Avg(s.h, s.hN)), Round(Avg(s.hW, s.nW)), Round(Avg(s.hL, s.nL)), Round(Avg(s.sb, s.sbN)),
            Round(Avg(s.matchSec, s.matchN)), Round(Avg(s.inSec, s.inN)), Round(Avg(s.queueSec, s.queueN)),
            Round(PerHour(s.bgHonor, s.bgSec)), Round(PerHour(s.qHonor, s.qSec)) }, #bgHead)
    end
    line("")

    line("## Matches (CSV, oldest first)")
    local maxStats = 0
    for _, m in ipairs(DB.matches) do
        if m.sb and m.sb.stats and #m.sb.stats > maxStats then maxStats = #m.sb.stats end
    end
    maxStats = math.min(maxStats, 4)
    local head = { "n", "date", "bg", "result", "winner", "side", "late_join", "queue_sec", "match_sec", "in_bg_sec",
        "honor_total", "honor_during", "honor_end", "honor_after_leave", "honor_scoreboard", "honor_chat",
        "kb", "hk", "deaths", "damage", "healing" }
    for i = 1, maxStats do head[#head + 1] = "stat" .. i; head[#head + 1] = "stat" .. i .. "_value" end
    head[#head + 1] = "team_size"
    head[#head + 1] = "enemy_size"
    head[#head + 1] = "marks"
    head[#head + 1] = "excluded"
    head[#head + 1] = "source"
    head[#head + 1] = "call_to_arms"
    row(head)
    for i, m in ipairs(DB.matches) do
        local measured = ns.Total(m) ~= nil
        local sb = m.sb or {}
        local cells = { i, date("%Y-%m-%d %H:%M", m.t or 0), BGLabel(m), m.result or "?", m.winner, m.side or m.faction,
            (m.runAtEntry and m.runAtEntry > 150) and "yes" or (m.runAtEntry and "no" or nil),
            m.queueSec, m.matchSec, m.inBgSec,
            ns.Total(m), measured and m.hDuring or nil, measured and m.hEnd or nil, measured and m.hAfter or nil,
            sb.h, (m.hChatN or 0) > 0 and m.hChat or nil,
            sb.kb, sb.hk, sb.d, sb.dmg, sb.heal }
        for s = 1, maxStats do
            local st = sb.stats and sb.stats[s]
            local base = 21 + (s - 1) * 2
            cells[base + 1] = st and st.n or nil
            cells[base + 2] = st and st.v or nil
        end
        local tail = 21 + maxStats * 2
        cells[tail + 1] = m.team
        cells[tail + 2] = m.enemy
        cells[tail + 3] = ns.MarksText(m)
        cells[tail + 4] = m.excluded and "yes" or nil
        cells[tail + 5] = m.imported or m.src or "?"
        cells[tail + 6] = m.cta and "yes" or nil
        row(cells, #head)
    end

    -- the model behind the estimates: per battleground and result, and at every win rate
    local okM, M = pcall(ns.Model)
    if okM and type(M) == "table" then
        local F1 = function(v) return v and string.format("%.1f", v) or nil end
        line("")
        line("## Battlegrounds by result (model, CSV)")
        line("- own_*: your own matches with that result; est_*: what the estimates use (own numbers, leaning on your other matches while they are few, prior weight " .. M.prior .. " matches).")
        line("- est_time_sec = est_len_sec + time inside before/after the match (" .. N(M.over) .. " s" .. (M.overKnown and "" or ", assumed") ..
            ") + queue (" .. (M.queueAll and (N(M.queueAll) .. " s avg") or "not known, 0") .. ").")
        local head = { "bg", "result", "own_matches", "own_avg_honor", "own_avg_len_sec", "own_measured", "est_honor", "est_len_sec", "est_time_sec", "est_honor_per_hour" }
        line(table.concat(head, ","))
        for _, bg in ipairs({ "AB", "WSG", "AV", "DS", "all" }) do
            for _, r in ipairs({ "W", "L" }) do
                local c = bg == "all" and M.byR[r] or M.cell[bg][r]
                local e = M.est[bg][r]
                row({ bg, r, c.n, c.hN > 0 and N(c.hSum / c.hN) or nil, c.lenN > 0 and N(c.lenSum / c.lenN) or nil, c.measuredN,
                    N(e.honor), N(e.len), N(e.time), N(e.honor / math.max(60, e.time) * 3600) }, #head)
            end
        end
        line("")
        line("## Battlegrounds at a win rate (CSV)")
        line("- win_rate: share of matches won (own = your own win rate per battleground, leaning on your overall one). Per match values include the queue.")
        local head2 = { "scenario", "bg", "win_rate", "honor_per_match", "time_per_match_sec", "honor_per_hour", "marks_per_match", "marks_per_hour" }
        line(table.concat(head2, ","))
        for _, sc in ipairs(ns.SCENARIOS) do
            for _, bg in ipairs({ "AB", "WSG", "AV", "DS", "all" }) do
                local mix = M.Mix(bg, sc.p)
                row({ sc.key, bg, string.format("%.2f", mix.p), N(mix.honor), N(mix.time), N(mix.perHour), F1(mix.marks), F1(mix.marksPerHour) }, #head2)
            end
        end
    end

    line("")
    line("## Farm plan (from the addon's planner tab)")
    local okPlan, planLines = pcall(ns.PlanLines)
    if okPlan and type(planLines) == "table" then
        for _, l in ipairs(planLines) do line("- " .. l) end
    else
        line("- (the planner could not be computed: " .. tostring(planLines) .. ")")
    end

    if full then
        line("")
        line("## Honor timeline per match (seconds after entering: +honor, M during / E end / A after leaving)")
        for i, m in ipairs(DB.matches) do
            if type(m.log) == "table" and #m.log > 0 then
                local parts = {}
                for _, e in ipairs(m.log) do parts[#parts + 1] = string.format("%s:%+d%s", N(e[1]), e[2] or 0, e[3] or "") end
                line(string.format("%d %s: %s", i, BGLabel(m), table.concat(parts, " ")))
            end
        end
        line("")
        line("## Honor outside battlegrounds (last entries: date, change)")
        for _, e in ipairs(o.log) do
            line(string.format("%s %+d", date("%Y-%m-%d %H:%M", e[1] or 0), e[2] or 0))
        end
    end
    return table.concat(out, "\n")
end

-- ---------- export window ----------

local exportFrame
local function ExportWindow()
    if exportFrame then return exportFrame end
    local f = CreateFrame("Frame", "BattlegroundFarmerExport", UIParent, "BackdropTemplate")
    f:SetSize(780, 520)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        f:SetBackdropColor(0.05, 0.05, 0.06, 0.96)
        f:SetBackdropBorderColor(0.4, 0.4, 0.45, 1)
    end
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Battleground Farmer - report")
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPRIGHT", -40, -12)
    hint:SetText("Ctrl+A selects all, Ctrl+C copies")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)

    local ok, sf = pcall(CreateFrame, "ScrollFrame", "BattlegroundFarmerExportScroll", f, "UIPanelScrollFrameTemplate")
    if not ok or not sf then sf = CreateFrame("ScrollFrame", "BattlegroundFarmerExportScroll2", f) end
    sf:SetPoint("TOPLEFT", 10, -32)
    sf:SetPoint("BOTTOMRIGHT", -30, 10)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(730)
    pcall(eb.SetMaxLetters, eb, 0)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    -- read only: typing puts the report back
    eb:SetScript("OnTextChanged", function(self, user)
        if user and f.text then self:SetText(f.text); self:HighlightText() end
    end)
    sf:SetScrollChild(eb)
    if not ok then
        sf:EnableMouseWheel(true)
        sf:SetScript("OnMouseWheel", function(self, delta)
            local max = math.max(0, eb:GetHeight() - self:GetHeight())
            self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
        end)
    end
    f.edit = eb
    f:Hide()
    table.insert(UISpecialFrames, "BattlegroundFarmerExport")
    exportFrame = f
    return f
end

function ns.ShowReport(full)
    local f = ExportWindow()
    f.text = ns.BuildReport(full)
    f.edit:SetText(f.text)
    f:Show()
    f.edit:SetFocus()
    f.edit:HighlightText()
end

-- ---------- import from Battleground Map Forever ----------

-- already logged by us: a match of ours that was running at that time
local function Covered(t, bg)
    local DB = ns.DB
    local a = DB.active
    if a and t >= (a.t or 0) - 60 then return true end
    for _, m in ipairs(DB.matches) do
        if not m.imported and (m.bg == bg or m.bg == "?") and t >= (m.t or 0) - 60 and t <= (m.leftAt or m.t or 0) + 60 then
            return true
        end
    end
    return false
end

function ns.ImportBMF(silent)
    local src = BattlegroundMapForeverDB
    if type(src) ~= "table" or type(src.matches) ~= "table" then
        if not silent then Say("no Battleground Map Forever match history found.") end
        return 0
    end
    local DB = ns.DB
    if type(DB.importedBMF) ~= "table" then DB.importedBMF = {} end
    local added = 0
    for _, rec in ipairs(src.matches) do
        local t = tonumber(rec.t)
        if t and type(rec.bg) == "string" and not DB.importedBMF[t] and not Covered(t, rec.bg) then
            local own
            for _, p in ipairs(type(rec.p) == "table" and rec.p or {}) do
                if p.me then own = p; break end
            end
            if not own and rec.me then
                for _, p in ipairs(type(rec.p) == "table" and rec.p or {}) do
                    if ns.FirstWord(p.n) == rec.me then own = p; break end
                end
            end
            local dur = tonumber(rec.dur)
            local m = { t = t - (dur or 0), endedAt = t, bg = rec.bg, bgName = BG_NAMES[rec.bg] or rec.bg,
                faction = rec.faction, winner = rec.winner, matchSec = dur, imported = "BMF", log = {} }
            if own then
                local stats = {}
                for i, name in ipairs(type(rec.cols) == "table" and rec.cols or {}) do
                    stats[i] = { n = name, v = type(own.s) == "table" and own.s[i] or nil }
                end
                m.sb = { kb = own.kb, hk = own.hk, d = own.d, h = own.h, dmg = own.dmg, heal = own.heal, stats = stats }
                if own.f == 0 then m.side = "Horde" elseif own.f == 1 then m.side = "Alliance" end
                local team, enemy = 0, 0
                for _, p in ipairs(rec.p) do
                    if p.f == own.f then team = team + 1 elseif p.f ~= nil then enemy = enemy + 1 end
                end
                m.team, m.enemy = team, enemy
            end
            ns.TagCTA(m)
            local side = m.side or m.faction
            if m.winner == "Draw" then m.result = "D"
            elseif m.winner and side then m.result = (m.winner == side) and "W" or "L"
            else m.result = "?" end
            DB.matches[#DB.matches + 1] = m
            DB.importedBMF[t] = true
            added = added + 1
        end
    end
    if added > 0 then
        table.sort(DB.matches, function(a, b) return (a.t or 0) < (b.t or 0) end)
        Say(string.format("imported %d match(es) from Battleground Map Forever (scoreboard numbers only).", added))
    elseif not silent then
        Say("nothing new to import from Battleground Map Forever.")
    end
    return added
end

-- ---------- diagnostics ----------

local function Debug()
    local DB = ns.DB
    local honor, how = ns.ReadHonor()
    Say(string.format("honor now: %s (read from: %s), saved currency ID: %s", N(honor), how or "nothing", N(DB.honorID)))
    for _, id in ipairs({ 1792, 1901 }) do
        local q, name = ns.CurrencyAmount(id)
        Say(string.format("  currency %d: %s = %s", id, name or "-", N(q)))
    end
    if GetHonorCurrency then
        local ok, v = pcall(GetHonorCurrency)
        Say("  GetHonorCurrency(): " .. (ok and N(Num(v)) or "error"))
    else
        Say("  GetHonorCurrency(): not in this client")
    end
    local C = C_CurrencyInfo
    if C and C.GetCurrencyListSize and C.GetCurrencyListInfo then
        local ok, n = pcall(C.GetCurrencyListSize)
        n = ok and Num(n) or 0
        local found = 0
        for i = 1, n do
            local okI, info = pcall(C.GetCurrencyListInfo, i)
            local name = okI and type(info) == "table" and Str(info.name) or nil
            if name and string.find(string.lower(name), "honor", 1, true) then
                found = found + 1
                Say(string.format("  currency tab: %s = %s", name, N(Num(info.quantity))))
            end
        end
        if found == 0 then Say("  currency tab: no entry named honor (" .. n .. " entries)") end
    end
    local key, name, iid = ns.BGInfo()
    Say(string.format("in a battleground: %s (%s, %s, instance %s)", tostring(ns.InPvPInstance()), key, name, N(iid)))
    local m = DB.active
    if m then
        Say(string.format("logging now: %s, %s in, honor so far +%s (during %s, end %s), scoreboard line: %s",
            BG_NAMES[m.bg] or m.bgName or "?", Clock(time() - (m.t or time())),
            N((m.hDuring or 0) + (m.hEnd or 0)), N(m.hDuring), N(m.hEnd), m.sb and "yes" or "not yet"))
    end
    Say(ns.CTADebug())
    -- queues: what the client says and what the addon keeps
    if GetBattlefieldStatus then
        local max, reported = ns.QueueSlots()
        local parts = {}
        for i = 1, max do
            local okS, status, mapName = pcall(GetBattlefieldStatus, i)
            local waited = "-"
            if GetBattlefieldTimeWaited then
                local okW, ms = pcall(GetBattlefieldTimeWaited, i)
                ms = okW and Num(ms) or nil
                if ms then waited = Clock(ms / 1000) end
            end
            parts[#parts + 1] = string.format("%d=%s %s waited %s", i, okS and (Str(status) or "?") or "error",
                okS and Str(mapName) or "", waited)
        end
        Say(string.format("queues (%d slots read, client says %s): %s", max, N(reported), #parts > 0 and table.concat(parts, "; ") or "none"))
    end
    for i, q in pairs(DB.queues or {}) do
        Say(string.format("  kept %s: %s %s, since %s%s%s", tostring(i), tostring(q.status), q.map or "", q.since and date("%H:%M:%S", q.since) or "-",
            q.confirmAt and (", popped " .. date("%H:%M:%S", q.confirmAt)) or "", ""))
    end
    local w = DB.wait
    Say("waiting: " .. ((w and w.since) and string.format("since %s, last seen %s", date("%H:%M:%S", w.since), date("%H:%M:%S", w.at)) or "never seen"))
    local log = DB.qlog or {}
    if #log > 0 then
        Say("queue log:")
        for i = math.max(1, #log - 14), #log do
            local e = log[i]
            Say(string.format("  %s slot %s: %s%s%s%s", date("%H:%M:%S", e.t), tostring(e.slot), tostring(e.status),
                e.map and (" " .. e.map) or "", e.waited and (" " .. Clock(e.waited)) or "", e.note and (" (" .. e.note .. ")") or ""))
        end
    end
    Say(string.format("%d matches logged; outside battlegrounds: +%s / -%s", #DB.matches, N(DB.outside.gained), N(DB.outside.spent)))
end

local function PrintLast()
    local DB = ns.DB
    local m = DB.matches[#DB.matches]
    if not m then Say("no battleground logged yet."); return end
    ns.PrintMatch(m)
    if type(m.log) == "table" and #m.log > 0 then
        local parts = {}
        for _, e in ipairs(m.log) do parts[#parts + 1] = string.format("%s +%s %s", Clock(e[1]), N(e[2]), e[3] or "") end
        Say("honor timeline: " .. table.concat(parts, ", "))
    end
end

-- ---------- slash commands ----------

local resetArmed = 0

-- deletes every logged match (the planner settings stay)
function ns.ResetAll()
    local n = #ns.DB.matches
    ns.DB.matches, ns.DB.active, ns.DB.importedBMF = {}, nil, {}
    ns.DB.outside = { gained = 0, spent = 0, log = {} }
    ns.DB.since = time()
    Say(string.format("deleted %d logged matches.", n))
    if ns.RefreshUI then ns.RefreshUI() end
end

SLASH_BATTLEGROUNDFARMER1 = "/bgf"
SLASH_BATTLEGROUNDFARMER2 = "/bgfarmer"
SLASH_BATTLEGROUNDFARMER3 = "/bgh"   -- the old name's command still works
SlashCmdList.BATTLEGROUNDFARMER = function(msg)
    if not ns.DB then return end
    local cmd, rest = string.match(string.lower(msg or ""), "^%s*(%S*)%s*(.-)%s*$")
    if cmd == "" or cmd == "show" then
        if ns.ToggleWindow then ns.ToggleWindow() else ns.PrintSummary() end
    elseif cmd == "plan" then
        if ns.ShowWindow then ns.ShowWindow("plan") end
    elseif cmd == "bgs" or cmd == "stats" then
        if ns.ShowWindow then ns.ShowWindow("bgs") end
    elseif cmd == "summary" then
        ns.PrintSummary()
    elseif cmd == "report" or cmd == "export" then
        ns.ShowReport(rest == "full")
    elseif cmd == "last" then
        PrintLast()
    elseif cmd == "import" then
        ns.ImportBMF(false)
        if ns.RefreshUI then ns.RefreshUI() end
    elseif cmd == "debug" then
        Debug()
    elseif cmd == "reset" then
        if rest == "yes" and GetTime() - resetArmed < 30 then
            ns.ResetAll()
        else
            resetArmed = GetTime()
            Say(string.format("this deletes all %d logged matches. Type |cffffd100/bgf reset yes|r within 30 s to do it.", #ns.DB.matches))
        end
    else
        Say("commands:")
        Say("  /bgf - open or close the window (matches, battlegrounds, farm planner, settings)")
        Say("  /bgf bgs - battlegrounds compared: honor and marks per hour by win rate")
        Say("  /bgf plan - the farm planner")
        Say("  /bgf summary - summary in chat")
        Say("  /bgf report - the full report to copy (/bgf report full adds honor timelines)")
        Say("  /bgf last - the last battleground with its honor timeline")
        Say("  /bgf import - take over matches from Battleground Map Forever's history")
        Say("  /bgf debug - where the honor is read from, what is logged right now")
        Say("  /bgf reset - delete everything logged")
    end
end
