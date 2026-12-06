-- Battleground Farmer - farm planner
--
-- What the chosen gear still costs (honor and marks), what you already own
-- (equipped, in bags or bank, or marked by hand), and how many matches of which
-- battleground that takes, from your own logged matches:
--   1. the marks: each battleground gives only its own marks, so the missing
--      marks of a battleground mean matches there (win and loss rate from your
--      history: marks per win / per loss, or the marks you really got);
--   2. those matches already bring honor; the rest of the honor is farmed in
--      the battleground with the best honor per hour (or the one you choose).
local ADDON, ns = ...

local Num, Str = ns.Num, ns.Str
local G = ns.GEAR
local MARK_BG, BG_MARK = ns.MARK_BG, ns.BG_MARK

ns.BG_ORDER = { "AB", "WSG", "AV", "DS" }
ns.HONOR_CAP = 25000
local SLOT_ORDER = { 1, 3, 5, 9, 10, 6, 7, 8 }
local SLOT_NAMES = { [1] = "Head", [3] = "Shoulders", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
    [9] = "Wrist", [10] = "Hands" }

-- ---------- what the character owns ----------

local function Equipped(id)
    local fn = (C_Item and C_Item.IsEquippedItem) or IsEquippedItem
    if not fn then return false end
    local ok, v = pcall(fn, id)
    return ok and ns.Plain(v) and v == true or false
end

local function Has(id)
    if not id then return false end
    if Equipped(id) then return true end
    local n = ns.ItemCount(id)
    return n ~= nil and n > 0
end
ns.HasItem = Has

-- PvP rank number (1..14), nil when the client doesn't say
function ns.PlayerRank()
    if not UnitPVPRank then return nil end
    local ok, id = pcall(UnitPVPRank, "player")
    id = ok and Num(id) or nil
    if not id or id <= 0 then return nil end
    if GetPVPRankInfo then
        local okI, _, number = pcall(GetPVPRankInfo, id)
        number = okI and Num(number) or nil
        if number and number > 0 then return number end
    end
    if id >= 5 then return id - 4 end
    return nil
end

-- ---------- the goals ----------

local function Faction()
    return Str(UnitFactionGroup("player")) or "Horde"
end

local function ClassSets()
    local _, class = UnitClass("player")
    local f = G.sets[Faction()]
    return (f and f[Str(class) or ""]) or {}
end
ns.ClassSets = ClassSets

local function SetPieces(set)
    local pieces = {}
    for i = 2, #set do
        local p = set[i]
        pieces[p[1]] = { rare = p[2], epic = p[3] }
    end
    return pieces
end

-- the set the plan follows: chosen by hand, else the one with most pieces owned
function ns.CurrentSet()
    local sets = ClassSets()
    if #sets == 0 then return nil end
    local P = ns.DB.plan
    for _, s in ipairs(sets) do
        if s[1] == P.set then return s end
    end
    local best, bestN = sets[1], -1
    for _, s in ipairs(sets) do
        local n = 0
        for i = 2, #s do
            if Has(s[i][2]) or Has(s[i][3]) then n = n + 1 end
        end
        if n > bestN then best, bestN = s, n end
    end
    return best
end

local WEAPON_GROUPS = { [22500] = "2h", [12000] = "1h", [10500] = "oh" }

-- the given item IDs without the missing ones (ipairs stops at a nil)
local function Ids(...)
    local t = {}
    for i = 1, select("#", ...) do
        local id = select(i, ...)
        if id then t[#t + 1] = id end
    end
    return t
end

-- kind: rare / seal / acc / weapon; ids: owned when any of them is there
function ns.BuildGoals()
    local goals = {}
    local set = ns.CurrentSet()
    local pieces = set and SetPieces(set) or {}
    for _, slot in ipairs(SLOT_ORDER) do
        local p = pieces[slot] or {}
        local cost = G.slotCost[slot]
        local seal = G.seals[slot]
        goals[#goals + 1] = { key = "rare" .. slot, kind = "rare", slot = slot, label = SLOT_NAMES[slot],
            honor = cost[1], markBG = MARK_BG[cost[2]], marks = cost[3], ids = Ids(p.rare, p.epic), item = p.rare }
        goals[#goals + 1] = { key = "seal" .. slot, kind = "seal", slot = slot, label = SLOT_NAMES[slot] .. " upgrade",
            honor = seal[3], rank = seal[2], ids = Ids(p.epic, seal[1]), item = p.epic or seal[1], seal = seal[1] }
    end
    local R = G.ranks[Faction()] or {}
    local function Acc(key, label, rank)
        local list = R[rank]
        if not list or not list[1] then return end
        local first = list[1]
        local ids = {}
        for _, e in ipairs(list) do ids[#ids + 1] = e[1] end
        goals[#goals + 1] = { key = key, kind = "acc", label = label, honor = first[2] or 0, rank = rank,
            markBG = first[3] and MARK_BG[first[3]] or nil, marks = first[4], ids = ids, item = first[1] }
    end
    Acc("trinket", "Trinket (Insignia)", 2)
    Acc("cloak", "Cloak", 3)
    Acc("neck", "Necklace", 4)
    -- weapons: one row per weapon you want; owned ones are counted per price group
    local groups = { ["2h"] = {}, ["1h"] = {}, oh = {} }
    local groupCost = {}
    for _, w in ipairs(G.weapons[Faction()] or {}) do
        local g = WEAPON_GROUPS[w[2]]
        if g then
            groups[g][#groups[g] + 1] = w[1]
            groupCost[g] = groupCost[g] or w
        end
    end
    local function Weapon(key, label, g)
        local c = groupCost[g]
        if not c then return end
        goals[#goals + 1] = { key = key, kind = "weapon", label = label, honor = c[2], markBG = MARK_BG[c[3]], marks = c[4],
            rank = 14, group = g, ids = groups[g], item = groups[g][1] }
    end
    Weapon("w2h", "Two-hand weapon", "2h")
    Weapon("w1h", "One-hand weapon", "1h")
    Weapon("w1h2", "Second one-hand weapon", "1h")
    Weapon("wrng", "Ranged weapon", "1h")
    Weapon("woh", "Shield or off-hand", "oh")

    -- owned, and in the goal or not
    local P = ns.DB.plan
    local groupOwned = {}
    for g, ids in pairs(groups) do
        local n = 0
        for _, id in ipairs(ids) do if Has(id) then n = n + 1 end end
        groupOwned[g] = n
    end
    for _, g in ipairs(goals) do
        if g.kind == "weapon" then
            g.selected = P.include[g.key] == true
        elseif g.kind == "seal" then
            if P.include[g.key] ~= nil then g.selected = P.include[g.key] else g.selected = P.tier == "epic" end
        else
            g.selected = P.include[g.key] ~= false
        end
        local auto = false
        if g.kind == "weapon" then
            -- owned weapons of a price group fill the chosen rows of that group in turn
            if g.selected and groupOwned[g.group] > 0 then
                auto = true
                groupOwned[g.group] = groupOwned[g.group] - 1
            end
        else
            for _, id in ipairs(g.ids) do
                if Has(id) then auto = true; break end
            end
        end
        g.autoOwned = auto
        if P.owned[g.key] ~= nil then g.owned, g.manual = P.owned[g.key], true else g.owned = auto end
    end
    return goals, set
end

-- ---------- the plan ----------

-- win-rate scenarios: p = share of matches won (nil: your own win rate, per battleground)
ns.SCENARIOS = {
    { key = "win", label = "All wins", p = 1 },
    { key = "own", label = "Your win rate" },
    { key = "half", label = "50 / 50", p = 0.5 },
    { key = "loss", label = "All losses", p = 0 },
}
function ns.Scenario(key)
    for _, s in ipairs(ns.SCENARIOS) do
        if s.key == key then return s end
    end
    return ns.SCENARIOS[3]
end

function ns.BGLabel(bg)
    return ns.BG_NAMES[bg] or bg
end

-- matches per battleground at win rate p: the missing marks first (each battleground
-- gives only its own), then the rest of the honor where it comes fastest
local function Farm(M, p, marksMissing, honorToEarn, fillBG)
    local rows, earned = {}, 0
    for _, bg in ipairs(ns.BG_ORDER) do
        local need = marksMissing[bg] or 0
        if need > 0 then
            local mix = M.Mix(bg, p)
            local n = math.ceil(need / math.max(0.1, mix.marks))
            rows[bg] = { forMarks = n, forHonor = 0 }
            earned = earned + n * mix.honor
        end
    end
    local fill = BG_MARK[fillBG] and fillBG or M.Best(p)
    local left = math.max(0, honorToEarn - earned)
    if left > 0 then
        rows[fill] = rows[fill] or { forMarks = 0, forHonor = 0 }
        rows[fill].forHonor = math.ceil(left / math.max(1, M.Mix(fill, p).honor))
    end
    local f = { rows = rows, fill = fill, honorFromMarks = earned, matches = 0, sec = 0, wins = 0 }
    for bg, r in pairs(rows) do
        local mix = M.Mix(bg, p)
        r.matches = r.forMarks + r.forHonor
        r.sec = r.matches * mix.time
        f.matches = f.matches + r.matches
        f.sec = f.sec + r.sec
        f.wins = f.wins + r.matches * mix.p
    end
    return f
end

function ns.Plan()
    local S = ns.DB.settings
    local goals, set = ns.BuildGoals()
    local M = ns.Model()
    local myRank = ns.PlayerRank()
    local plan = { goals = goals, set = set, model = M, scenario = ns.Scenario(S.scenario),
        cost = 0, ownedValue = 0, remaining = 0, marksNeed = {}, marksHave = {}, marksMissing = {},
        rankNeed = 0, items = 0, itemsOwned = 0 }
    for _, g in ipairs(goals) do
        if g.selected then
            plan.items = plan.items + 1
            plan.cost = plan.cost + g.honor
            if g.owned then
                plan.ownedValue = plan.ownedValue + g.honor
                plan.itemsOwned = plan.itemsOwned + 1
            else
                plan.remaining = plan.remaining + g.honor
                if g.markBG and g.marks then
                    plan.marksNeed[g.markBG] = (plan.marksNeed[g.markBG] or 0) + g.marks
                end
                -- trinket, cloak and necklace need a low rank: warn only when your rank is known and below it
                if g.rank and g.rank > plan.rankNeed and (g.kind ~= "acc" or (myRank and myRank < g.rank)) then
                    plan.rankNeed = g.rank
                end
            end
        end
    end
    plan.honorNow = ns.ReadHonor() or 0
    plan.honorToEarn = math.max(0, plan.remaining - plan.honorNow)
    for _, bg in ipairs(ns.BG_ORDER) do
        local have = ns.ItemCount(BG_MARK[bg]) or 0
        plan.marksHave[bg] = have
        plan.marksMissing[bg] = math.max(0, (plan.marksNeed[bg] or 0) - have)
    end

    -- every scenario; the chosen one is the plan
    plan.scenarios = {}
    for _, sc in ipairs(ns.SCENARIOS) do
        local f = Farm(M, sc.p, plan.marksMissing, plan.honorToEarn, S.fillBG)
        f.scenario = sc
        plan.scenarios[#plan.scenarios + 1] = f
        if sc == plan.scenario then plan.farm = f end
    end
    local f = plan.farm
    plan.rows, plan.fill, plan.matches, plan.sec = f.rows, f.fill, f.matches, f.sec

    -- each item on its own, in the chosen scenario: its honor where honor comes
    -- fastest, or its marks in its battleground, whichever takes more matches
    local p = plan.scenario.p
    local fillHonor = math.max(1, M.Mix(f.fill, p).honor)
    for _, g in ipairs(goals) do
        local n = g.honor / fillHonor
        if g.markBG and g.marks then n = math.max(n, g.marks / math.max(0.1, M.Mix(g.markBG, p).marks)) end
        g.matchesAlone = math.ceil(n)
    end
    plan.rank = myRank
    return plan
end

local function Hours(sec)
    return string.format("%.1f h", (sec or 0) / 3600)
end
ns.Hours = Hours

local function FarmParts(f)
    local parts = {}
    for _, bg in ipairs(ns.BG_ORDER) do
        local r = f.rows[bg]
        if r then
            parts[#parts + 1] = string.format("%s %d (%d for marks, %d for honor)", bg, r.matches, r.forMarks, r.forHonor)
        end
    end
    return #parts > 0 and table.concat(parts, ", ") or "nothing to farm"
end

-- the plan as text lines (report and chat)
function ns.PlanLines()
    local p = ns.Plan()
    local M = p.model
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    local Fmt = ns.Fmt
    add(string.format("target: %s set%s", ns.DB.plan.tier == "epic" and "epic (purple)" or "rare (blue)",
        p.set and (", " .. p.set[1]) or ""))
    local chosen, owned = {}, {}
    for _, g in ipairs(p.goals) do
        if g.selected then
            local s = g.label .. (g.markBG and string.format(" %s + %d %s", Fmt(g.honor), g.marks, g.markBG) or (" " .. Fmt(g.honor)))
            if g.owned then owned[#owned + 1] = g.label else chosen[#chosen + 1] = s end
        end
    end
    add("still to buy: " .. (#chosen > 0 and table.concat(chosen, "; ") or "nothing"))
    add("already owned: " .. (#owned > 0 and table.concat(owned, ", ") or "nothing") .. string.format(" (worth %s honor)", Fmt(p.ownedValue)))
    add(string.format("goal cost %s honor, still to buy %s, honor now %s, honor to earn %s",
        Fmt(p.cost), Fmt(p.remaining), Fmt(p.honorNow), Fmt(p.honorToEarn)))
    local mk = {}
    for _, bg in ipairs(ns.BG_ORDER) do
        if (p.marksNeed[bg] or 0) > 0 then
            mk[#mk + 1] = string.format("%s %d/%d (missing %d)", bg, p.marksHave[bg], p.marksNeed[bg], p.marksMissing[bg])
        end
    end
    add("marks have/need: " .. (#mk > 0 and table.concat(mk, ", ") or "none needed"))
    add(string.format("estimate (%s): about %d matches, %s including queues: %s", p.scenario.label, p.matches, Hours(p.sec), FarmParts(p.farm)))
    for _, f in ipairs(p.scenarios) do
        local sc = f.scenario
        add(string.format("  %s (%s): %d matches, %s; %s", sc.label,
            sc.p and (math.floor(sc.p * 100 + 0.5) .. "% won") or ("your rate, ~" .. math.floor(M.wrAll * 100 + 0.5) .. "%"),
            f.matches, Hours(f.sec), FarmParts(f)))
    end
    add(string.format("model: %d matches (%d honor measured), your win rate %s, marks %s per win / %s per loss (%s)",
        M.n, M.all.measuredN, M.wrRaw and (math.floor(M.wrRaw * 100 + 0.5) .. "%") or "none yet",
        string.format("%.1f", M.marksR.W), string.format("%.1f", M.marksR.L),
        M.marksSrc.W == "counted" and M.marksSrc.L == "counted" and "counted" or "from the settings until counted"))
    if p.rankNeed > 0 then
        add(string.format("rank needed for the chosen upgrades/weapons: %d (your rank: %s)", p.rankNeed, p.rank and tostring(p.rank) or "unknown"))
    end
    return lines, p
end
