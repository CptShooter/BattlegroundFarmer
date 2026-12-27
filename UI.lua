-- Battleground Farmer - window: Matches, Farm planner, Settings; minimap button
local ADDON, ns = ...

local Fmt, Clock, Str, Num = ns.Fmt, ns.Clock, ns.Str, ns.Num
local BG_NAMES, BG_MARK = ns.BG_NAMES, ns.BG_MARK
local FLAT = "Interface\\Buttons\\WHITE8x8"

local C = {
    bg = { 0.05, 0.05, 0.06, 1 },
    header = { 0.075, 0.075, 0.09, 1 },
    panel = { 0.085, 0.085, 0.1, 1 },
    well = { 0.03, 0.03, 0.04, 1 },
    border = { 0.2, 0.2, 0.24, 1 },
    btn = { 0.12, 0.12, 0.145, 1 },
    btnOn = { 0.22, 0.17, 0.06, 1 },
    primary = { 0.26, 0.19, 0.05, 1 },
    danger = { 0.3, 0.08, 0.07, 1 },
    accent = { 1, 0.78, 0.25 },
    text = { 0.92, 0.92, 0.94 },
    muted = { 0.58, 0.58, 0.64 },
    win = { 0.36, 0.86, 0.42 },
    loss = { 0.96, 0.4, 0.34 },
    warn = { 1, 0.62, 0.22 },
    rare = { 0.3, 0.6, 1 },
    epic = { 0.74, 0.45, 1 },
}
local BG_SHORT = { AB = "Arathi", WSG = "Warsong", AV = "Alterac", DS = "Darkspear" }
local RESULT = { W = "Win", L = "Loss", D = "Draw", left = "Left", ["?"] = "?" }

local WIN_W, WIN_H = 980, 660
local CW = WIN_W - 28         -- width of a page
local W                       -- the window, built on first open
local pages, tabs = {}, {}
local current = "matches"
local Refresh                 -- refreshes the shown page

-- ---------- small helpers ----------

local function Hex(c)
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

local function Flat(f, bg, edge)
    f:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
    f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    f:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] or 1)
end

local function Text(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local file, _, flags = fs:GetFont()
    fs:SetFont(file or STANDARD_TEXT_FONT, size or 12, flags or "")
    color = color or C.text
    fs:SetTextColor(color[1], color[2], color[3], color[4] or 1)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Tip(owner, title, body)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    if body then GameTooltip:AddLine(body, 0.8, 0.8, 0.8, true) end
    GameTooltip:Show()
end
local function HideTip() GameTooltip:Hide() end

local function ItemIcon(id)
    if not id then return 134400 end
    if C_Item and C_Item.GetItemIconByID then
        local ok, t = pcall(C_Item.GetItemIconByID, id)
        if ok and t then return t end
    end
    if GetItemIcon then
        local ok, t = pcall(GetItemIcon, id)
        if ok and t then return t end
    end
    return 134400
end

-- seconds -> "12 h 05 min" or "45 min"
local function Duration(sec)
    if not sec then return "-" end
    local min = math.floor(sec / 60 + 0.5)
    if min >= 60 then return string.format("%d h %02d min", math.floor(min / 60), min % 60) end
    return min .. " min"
end

local function Icon(tex, size)
    size = size or 14
    return "|T" .. tostring(tex) .. ":" .. size .. ":" .. size .. ":0:0|t"
end

local function MarkIcon(bg, size)
    return BG_MARK[bg] and Icon(ItemIcon(BG_MARK[bg]), size) or ""
end

local function HonorIcon()
    local id = ns.DB and ns.DB.honorID
    if id and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
        local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, id)
        if ok and type(info) == "table" and Num(info.iconFileID) then return info.iconFileID end
    end
    if Str(UnitFactionGroup("player")) == "Alliance" then return "Interface\\Icons\\PVPCurrency-Honor-Alliance" end
    return "Interface\\Icons\\PVPCurrency-Honor-Horde"
end

-- flat button; style nil, "primary" or "danger"; b.tip = { title, body }
local function Button(parent, label, w, h, onClick, style)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, h or 22)
    b.style = style
    local bg = style == "primary" and C.primary or (style == "danger" and C.danger or C.btn)
    Flat(b, bg, C.border)
    b.text = Text(b, 12, style == "primary" and C.accent or (style == "danger" and { 1, 0.6, 0.55 } or C.text), "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
        if self.tip then Tip(self, self.tip[1], self.tip[2]) end
    end)
    b:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(C.border[1], C.border[2], C.border[3], 1)
        HideTip()
    end)
    b:SetScript("OnMouseDown", function(self) self.text:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function(self) self.text:SetPoint("CENTER", 0, 0) end)
    b:SetScript("OnClick", onClick)
    return b
end

-- row of toggle buttons: options = { { value, label, width }, ... }
local function Segmented(parent, options, get, set, width, height)
    local seg = CreateFrame("Frame", nil, parent)
    seg.buttons = {}
    local x = 0
    for i, o in ipairs(options) do
        local b = Button(seg, o[2], o[3] or width or 80, height or 22, function()
            set(o[1])
            seg:Refresh()
        end)
        b:SetPoint("LEFT", x, 0)
        b.value = o[1]
        x = x + b:GetWidth() - 1
        seg.buttons[i] = b
    end
    seg:SetSize(x + 1, height or 22)
    function seg:Refresh()
        local cur = get()
        for _, b in ipairs(self.buttons) do
            local on = b.value == cur
            local bg = on and C.btnOn or C.btn
            b:SetBackdropColor(bg[1], bg[2], bg[3], 1)
            local tc = on and C.accent or C.muted
            b.text:SetTextColor(tc[1], tc[2], tc[3])
        end
    end
    seg:Refresh()
    return seg
end

local function Check(parent, label, get, set)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(16, 16)
    Flat(b, C.well, C.border)
    local mark = b:CreateTexture(nil, "OVERLAY")
    mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    mark:SetPoint("TOPLEFT", -4, 4)
    mark:SetPoint("BOTTOMRIGHT", 4, -4)
    if label then
        b.label = Text(b, 12, C.text)
        b.label:SetPoint("LEFT", b, "RIGHT", 8, 0)
        b.label:SetText(label)
        b:SetHitRectInsets(0, -(b.label:GetStringWidth() + 12), 0, 0)
    end
    function b:Refresh() mark:SetShown(get() and true or false) end
    b:SetScript("OnClick", function(self)
        set(not get())
        self:Refresh()
    end)
    b:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
        if self.tip then Tip(self, self.tip[1], self.tip[2]) end
    end)
    b:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(C.border[1], C.border[2], C.border[3], 1)
        HideTip()
    end)
    b:Refresh()
    return b
end

local function NumberBox(parent, w, get, set)
    local e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    e:SetSize(w, 22)
    Flat(e, C.well, C.border)
    e:SetFontObject(ChatFontNormal)
    e:SetTextInsets(6, 6, 0, 0)
    e:SetAutoFocus(false)
    e:SetNumeric(true)
    e:SetMaxLetters(6)
    local function Load() e:SetText(tostring(get())) end
    local function Save()
        local v = tonumber(e:GetText())
        if v then set(v) end
        Load()
    end
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) Load(); self:ClearFocus() end)
    e:SetScript("OnEditFocusLost", Save)
    e.Load = Load
    Load()
    return e
end

local function Section(parent, title, x, y, w)
    local t = Text(parent, 13, C.accent)
    t:SetPoint("TOPLEFT", x, y)
    t:SetText(title)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", x, y - 20)
    line:SetWidth(w)
    line:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
    return t
end

-- list with its own rows and a slim scroll bar: list.build(list, i) makes a row,
-- list.fill(row, item, index) shows an item
local function List(parent, rowH, build, fill)
    local L = CreateFrame("Frame", nil, parent)
    L.rows, L.data, L.offset, L.rowH, L.build, L.fill = {}, {}, 0, rowH, build, fill
    local bar = CreateFrame("Slider", nil, L)
    bar:SetOrientation("VERTICAL")
    bar:EnableMouse(true)
    bar:SetWidth(6)
    bar:SetPoint("TOPRIGHT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", 0, 0)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.04)
    local thumb = bar:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.55)
    thumb:SetSize(6, 36)
    bar:SetThumbTexture(thumb)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    pcall(bar.SetObeyStepOnDrag, bar, true)
    bar:SetValue(0)
    bar:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v + 0.5)
        if v ~= L.offset then
            L.offset = v
            L:Render()
        end
    end)
    L.bar = bar
    L:EnableMouseWheel(true)
    L:SetScript("OnMouseWheel", function(_, delta)
        local _, max = bar:GetMinMaxValues()
        bar:SetValue(math.max(0, math.min(max, L.offset - delta * 3)))
    end)
    function L:Visible() return math.max(1, math.floor(self:GetHeight() / self.rowH)) end
    function L:SetData(data)
        self.data = data
        self:Render()
    end
    function L:Render()
        local vis = self:Visible()
        local max = math.max(0, #self.data - vis)
        if self.offset > max then self.offset = max end
        bar:SetMinMaxValues(0, max)
        bar:SetValue(self.offset)
        bar:SetShown(max > 0)
        for i = 1, vis do
            local r = self.rows[i]
            if not r then
                r = self.build(self, i)
                r:SetHeight(self.rowH)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * self.rowH)
                r:SetPoint("RIGHT", bar, "LEFT", -4, 0)
                self.rows[i] = r
            end
            local item = self.data[self.offset + i]
            r.item = item
            if item then
                self.fill(r, item, self.offset + i)
                r:Show()
            else
                r:Hide()
            end
        end
        for i = vis + 1, #self.rows do self.rows[i]:Hide() end
    end
    L:SetScript("OnSizeChanged", function(self) self:Render() end)
    return L
end

-- ---------- context menu and confirm dialog ----------

local menu
local function ShowMenu(items)
    if not menu then
        menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        Flat(menu, C.header, C.border)
        menu.buttons = {}
        menu.catcher = CreateFrame("Button", nil, UIParent)
        menu.catcher:SetAllPoints(UIParent)
        menu.catcher:SetFrameStrata("FULLSCREEN")
        menu.catcher:EnableMouse(true)
        menu.catcher:RegisterForClicks("AnyUp")
        menu.catcher:SetScript("OnClick", function() menu:Hide() end)
        menu.catcher:Hide()
        menu:SetScript("OnHide", function() menu.catcher:Hide() end)
        menu:Hide()
    end
    for i, it in ipairs(items) do
        local b = menu.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, menu)
            b:SetHeight(20)
            b:SetPoint("TOPLEFT", 1, -(4 + (i - 1) * 20))
            b:SetPoint("RIGHT", -1, 0)
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 1, 1, 0.07)
            b.t = Text(b, 12, C.text)
            b.t:SetPoint("LEFT", 10, 0)
            menu.buttons[i] = b
        end
        local c = it[3] or C.text
        b.t:SetText(it[1])
        b.t:SetTextColor(c[1], c[2], c[3])
        b:SetScript("OnClick", function()
            menu:Hide()
            it[2]()
        end)
        b:Show()
    end
    for i = #items + 1, #menu.buttons do menu.buttons[i]:Hide() end
    menu:SetSize(230, 8 + #items * 20)
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s + 4, y / s - 4)
    menu.catcher:Show()
    menu:Show()
end

local function Confirm(text, onYes)
    local d = W.confirm
    if not d then
        d = CreateFrame("Frame", nil, W)
        d:SetAllPoints()
        d:SetFrameLevel(W:GetFrameLevel() + 60)
        d:EnableMouse(true)
        local shade = d:CreateTexture(nil, "BACKGROUND")
        shade:SetAllPoints()
        shade:SetColorTexture(0, 0, 0, 0.65)
        local box = CreateFrame("Frame", nil, d, "BackdropTemplate")
        box:SetSize(400, 140)
        box:SetPoint("CENTER")
        Flat(box, C.header, C.accent)
        d.text = Text(box, 13, C.text, "CENTER")
        d.text:SetPoint("TOPLEFT", 18, -20)
        d.text:SetPoint("TOPRIGHT", -18, -20)
        d.text:SetWordWrap(true)
        local yes = Button(box, "Yes, do it", 120, 24, function()
            d:Hide()
            if d.onYes then d.onYes() end
        end, "danger")
        yes:SetPoint("BOTTOMRIGHT", box, "BOTTOM", -6, 18)
        local no = Button(box, "Cancel", 120, 24, function() d:Hide() end)
        no:SetPoint("BOTTOMLEFT", box, "BOTTOM", 6, 18)
        W.confirm = d
    end
    d.text:SetText(text)
    d.onYes = onYes
    d:Show()
end

-- ======================================================================
-- Matches page
-- ======================================================================

local MCOLS = {
    { "Date", 10, 72, "LEFT" }, { "Battleground", 84, 150, "LEFT" }, { "Result", 236, 50, "LEFT" },
    { "Length", 290, 52, "RIGHT" }, { "KB", 348, 34, "RIGHT" }, { "HK", 386, 34, "RIGHT" }, { "Deaths", 424, 46, "RIGHT" },
    { "Honor", 476, 64, "RIGHT" }, { "Honor / h", 546, 64, "RIGHT" }, { "During / end", 616, 96, "RIGHT" },
    { "Marks", 718, 90, "RIGHT" }, { "Queue", 814, 60, "RIGHT" },
}

-- the mark of a Call to Arms match: a war horn (icon border cut off)
local CTA_ICON = "|TInterface\\Icons\\INV_Misc_Horn_01:14:14:0:0:64:64:5:59:5:59|t"

local function MatchHonorText(m)
    local total = ns.Total(m)
    if total then return Hex(C.accent) .. Fmt(total) .. "|r" end
    if m.sb and m.sb.h then return Hex(C.muted) .. "~" .. Fmt(m.sb.h) .. "|r" end
    return "-"
end

local function MarksIcons(m)
    local bg, n = ns.MatchMarks(m)
    return (n and n > 0) and (n .. " " .. MarkIcon(bg, 12)) or ""
end

local function MatchTooltip(self)
    local m = self.item
    if not m then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(BG_NAMES[m.bg] or m.bgName or "?", C.accent[1], C.accent[2], C.accent[3])
    local res = m.result or "?"
    local rc = res == "W" and C.win or (res == "L" and C.loss or C.muted)
    GameTooltip:AddDoubleLine(date("%Y-%m-%d %H:%M", m.t or 0), (RESULT[res] or res) .. (m.winner and ("  (" .. m.winner .. " won)") or ""),
        0.8, 0.8, 0.8, rc[1], rc[2], rc[3])
    local function Row(l, r)
        if r ~= nil and r ~= "" and r ~= "-" then GameTooltip:AddDoubleLine(l, r, 0.62, 0.62, 0.68, 1, 1, 1) end
    end
    if m.cta then GameTooltip:AddLine(CTA_ICON .. " Call to Arms: honor raised by the weekly bonus", C.accent[1], C.accent[2], C.accent[3]) end
    Row("Match length", m.matchSec and Clock(m.matchSec))
    Row("Time in the battleground", m.inBgSec and Clock(m.inBgSec))
    Row("Queue", m.queueSec and Clock(m.queueSec))
    local sb = m.sb
    if sb then
        GameTooltip:AddLine(" ")
        Row("Killing blows", sb.kb and tostring(sb.kb))
        Row("Honorable kills", sb.hk and tostring(sb.hk))
        Row("Deaths", sb.d and tostring(sb.d))
        Row("Damage", sb.dmg and Fmt(sb.dmg))
        Row("Healing", sb.heal and Fmt(sb.heal))
        for _, st in ipairs(sb.stats or {}) do Row(st.n or "?", st.v and tostring(st.v)) end
    end
    GameTooltip:AddLine(" ")
    local total = ns.Total(m)
    if total then
        Row("Honor gained", Hex(C.accent) .. Fmt(total) .. "|r")
        Row("   during the match", Fmt(m.hDuring or 0))
        Row("   at the end", Fmt(m.hEnd or 0))
        if (m.hAfter or 0) > 0 then Row("   after leaving", Fmt(m.hAfter)) end
    end
    Row("Scoreboard honor", sb and sb.h and Fmt(sb.h))
    Row("Marks", ns.MarksText(m))
    if m.runAtEntry and m.runAtEntry > 150 then GameTooltip:AddLine("Joined a match already running", C.warn[1], C.warn[2], C.warn[3]) end
    if m.excluded then GameTooltip:AddLine("Left out of the statistics", C.warn[1], C.warn[2], C.warn[3]) end
    if m.imported then GameTooltip:AddLine("Imported from Battleground Map Forever (scoreboard numbers only)", 0.6, 0.6, 0.66, true) end
    GameTooltip:AddLine("Click for options", 0.5, 0.5, 0.56)
    GameTooltip:Show()
end

local function RemoveMatch(m)
    for i, x in ipairs(ns.DB.matches) do
        if x == m then
            table.remove(ns.DB.matches, i)
            return
        end
    end
end

local function MatchMenu(m)
    local items = {}
    items[#items + 1] = { m.excluded and "Count in the statistics again" or "Leave out of the statistics", function()
        m.excluded = (not m.excluded) or nil
        Refresh()
    end }
    if m.result ~= "W" then items[#items + 1] = { "Set result: win", function() m.result = "W"; m.edited = true; Refresh() end } end
    if m.result ~= "L" then items[#items + 1] = { "Set result: loss", function() m.result = "L"; m.edited = true; Refresh() end } end
    items[#items + 1] = { m.cta and "Not a Call to Arms match" or "Mark as Call to Arms", function()
        m.cta = (not m.cta) or nil
        Refresh()
    end }
    items[#items + 1] = { "Delete this match", function()
        Confirm(string.format("Delete the %s match of %s?\nThis cannot be undone.", BG_NAMES[m.bg] or m.bgName or "?",
            date("%d.%m %H:%M", m.t or 0)), function()
            RemoveMatch(m)
            Refresh()
        end)
    end, C.loss }
    ShowMenu(items)
end

local function BuildMatches(page)
    -- tiles
    local tiles = {}
    local TW = (CW - 4 * 10) / 5
    for i = 1, 5 do
        local t = CreateFrame("Frame", nil, page, "BackdropTemplate")
        t:SetSize(TW, 62)
        t:SetPoint("TOPLEFT", (i - 1) * (TW + 10), 0)
        Flat(t, C.panel, C.border)
        t.label = Text(t, 10, C.muted)
        t.label:SetPoint("TOPLEFT", 12, -9)
        t.value = Text(t, 20, C.text)
        t.value:SetPoint("TOPLEFT", 12, -23)
        t.sub = Text(t, 10, C.muted)
        t.sub:SetPoint("BOTTOMLEFT", 12, 8)
        t:EnableMouse(true)
        t:SetScript("OnEnter", function(self) if self.tip then Tip(self, self.tip[1], self.tip[2]) end end)
        t:SetScript("OnLeave", HideTip)
        tiles[i] = t
    end
    page.tiles = tiles

    page.filter = "all"
    local opts = { { "all", "All", 60 } }
    for _, bg in ipairs(ns.BG_ORDER) do opts[#opts + 1] = { bg, BG_SHORT[bg], 84 } end
    local seg = Segmented(page, opts, function() return page.filter end, function(v)
        page.filter = v
        page.list.offset = 0
        Refresh()
    end)
    seg:SetPoint("TOPLEFT", 0, -76)

    local copy = Button(page, "Copy report", 124, 22, function() ns.ShowReport(false) end, "primary")
    copy:SetPoint("TOPRIGHT", 0, -76)
    copy.tip = { "Copy report", "Opens the whole report as text, already selected. Press Ctrl+C, then paste it anywhere (for example into your PvP page session)." }
    local full = Button(page, "Full report", 100, 22, function() ns.ShowReport(true) end)
    full:SetPoint("RIGHT", copy, "LEFT", -8, 0)
    full.tip = { "Full report", "The report plus the honor timeline of every match." }

    local headY = -110
    for _, c in ipairs(MCOLS) do
        local fs = Text(page, 10, C.muted, c[4])
        fs:SetPoint("TOPLEFT", c[2], headY)
        fs:SetWidth(c[3])
        fs:SetText(c[1])
    end
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 0, headY - 15)
    line:SetPoint("TOPRIGHT", 0, headY - 15)
    line:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)

    page.list = List(page, 20, function(list)
        local r = CreateFrame("Button", nil, list)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints()
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.06)
        r.stripe = r:CreateTexture(nil, "ARTWORK")
        r.stripe:SetWidth(3)
        r.stripe:SetPoint("TOPLEFT", 0, -2)
        r.stripe:SetPoint("BOTTOMLEFT", 0, 2)
        r.cells = {}
        for ci, c in ipairs(MCOLS) do
            local fs = Text(r, 11, C.text, c[4])
            fs:SetPoint("LEFT", c[2], 0)
            fs:SetWidth(c[3])
            r.cells[ci] = fs
        end
        r:SetScript("OnEnter", MatchTooltip)
        r:SetScript("OnLeave", HideTip)
        r:SetScript("OnClick", function(self)
            HideTip()
            if self.item then MatchMenu(self.item) end
        end)
        return r
    end, function(r, m, index)
        local res = m.result or "?"
        local rc = res == "W" and C.win or (res == "L" and C.loss or C.muted)
        if m.cta then
            r.bg:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.07)
        else
            r.bg:SetColorTexture(1, 1, 1, index % 2 == 0 and 0.025 or 0)
        end
        r.stripe:SetColorTexture(rc[1], rc[2], rc[3], 0.9)
        local sb = m.sb or {}
        local c = r.cells
        c[1]:SetText(date("%d.%m %H:%M", m.t or 0))
        c[2]:SetText((BG_NAMES[m.bg] or m.bgName or "?") .. (m.cta and ("  " .. CTA_ICON) or ""))
        c[3]:SetText(RESULT[res] or res)
        c[3]:SetTextColor(rc[1], rc[2], rc[3])
        c[4]:SetText(Clock(m.matchSec or m.inBgSec))
        c[5]:SetText(sb.kb and tostring(sb.kb) or "-")
        c[6]:SetText(sb.hk and tostring(sb.hk) or "-")
        c[7]:SetText(sb.d and tostring(sb.d) or "-")
        c[8]:SetText(MatchHonorText(m))
        local total = ns.Total(m)
        local best, measured = ns.BestHonor(m)
        local sec = m.inBgSec or m.matchSec
        local perHour = best and sec and sec >= 60 and Fmt(best / sec * 3600)
        c[9]:SetText(perHour and (measured and perHour or (Hex(C.muted) .. "~" .. perHour .. "|r")) or "-")
        c[10]:SetText(total and (Hex(C.muted) .. Fmt(m.hDuring or 0) .. " / " .. Fmt((m.hEnd or 0) + (m.hAfter or 0)) .. "|r") or "")
        c[11]:SetText(MarksIcons(m))
        c[12]:SetText(m.queueSec and Clock(m.queueSec) or "")
        r:SetAlpha(m.excluded and 0.4 or 1)
    end)
    page.list:SetPoint("TOPLEFT", 0, headY - 18)
    page.list:SetPoint("BOTTOMRIGHT", 0, 22)

    page.empty = Text(page, 13, C.muted, "CENTER")
    page.empty:SetPoint("CENTER", page.list, "CENTER", 0, 20)
    page.empty:SetWordWrap(true)
    page.empty:SetWidth(500)

    page.footer = Text(page, 10, C.muted)
    page.footer:SetPoint("BOTTOMLEFT", 2, 2)
end

local function SetTile(t, label, value, sub)
    t.label:SetText(label)
    t.value:SetText(value)
    t.sub:SetText(sub or "")
end

local function RefreshMatches(page)
    local all, per = ns.Collect()
    local s = page.filter == "all" and all or per[page.filter]
    local t = page.tiles
    if s and s.n > 0 then
        local fin = s.W + s.L + s.D
        SetTile(t[1], "MATCHES", tostring(s.n), Hex(C.win) .. s.W .. " won|r  " .. Hex(C.loss) .. s.L .. " lost|r")
        SetTile(t[2], "WIN RATE", fin > 0 and (math.floor(s.W * 100 / fin + 0.5) .. "%") or "-",
            s.left > 0 and (s.left .. " left early") or (fin .. " finished"))
        local avg = ns.Avg(s.b, s.bN)
        SetTile(t[3], "HONOR / MATCH", avg and (Hex(C.accent) .. Fmt(avg) .. "|r") or "-",
            avg and ("win " .. Fmt(ns.Avg(s.bW, s.bNW)) .. "  ·  loss " .. Fmt(ns.Avg(s.bL, s.bNL))) or "")
        t[3].tip = { "Honor per match", string.format("%d matches measured from your honor, %d from the scoreboard only (~ in the list). Both count here.",
            s.bN - s.bSbN, s.bSbN) }
        SetTile(t[4], "HONOR / HOUR", Fmt(ns.PerHour(s.bTimeHonor, s.bSec)),
            s.qSec > 0 and ("with queue " .. Fmt(ns.PerHour(s.qHonor, s.qSec))) or "in the battleground")
        SetTile(t[5], "TIME / MATCH", Clock(ns.Avg(s.inSec, s.inN) or ns.Avg(s.matchSec, s.matchN)),
            "queue " .. Clock(ns.Avg(s.queueSec, s.queueN)))
    else
        SetTile(t[1], "MATCHES", "0", "")
        SetTile(t[2], "WIN RATE", "-", "")
        SetTile(t[3], "HONOR / MATCH", "-", "")
        SetTile(t[4], "HONOR / HOUR", "-", "")
        SetTile(t[5], "TIME / MATCH", "-", "")
    end
    -- newest first
    local data = {}
    local list = ns.DB.matches
    for i = #list, 1, -1 do
        local m = list[i]
        if page.filter == "all" or m.bg == page.filter then data[#data + 1] = m end
    end
    page.list:SetData(data)
    page.empty:SetText(#data == 0 and "No battlegrounds logged yet.\nEvery battleground you play from now on shows up here." or "")
    local excluded = 0
    for _, m in ipairs(data) do if m.excluded then excluded = excluded + 1 end end
    page.footer:SetText(string.format("%d matches%s  ·  logging since %s  ·  %s = Call to Arms, raised honor  ·  click a match for options",
        #data, excluded > 0 and (" (" .. excluded .. " left out)") or "", date("%d.%m.%Y", ns.DB.since or time()), CTA_ICON))
end

-- ======================================================================
-- Farm planner page
-- ======================================================================

local lastPlan

local function SetInclude(g, v)
    ns.DB.plan.include[g.key] = v
    Refresh()
end

local function GoalTooltip(self)
    local g = self.item
    if not g then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local shown = false
    if g.item then shown = pcall(GameTooltip.SetItemByID, GameTooltip, g.item) end
    if not shown then GameTooltip:SetText(g.label, 1, 1, 1) end
    GameTooltip:AddLine(" ")
    local cost = Fmt(g.honor) .. " honor"
    if g.marks and g.markBG then cost = cost .. " + " .. g.marks .. " " .. MarkIcon(g.markBG, 12) .. " " .. (BG_NAMES[g.markBG] or g.markBG) end
    GameTooltip:AddDoubleLine("Cost", cost, 0.62, 0.62, 0.68, 1, 1, 1)
    if g.rank and g.rank > 1 then
        local rank = lastPlan and lastPlan.rank
        local low = rank and rank < g.rank
        GameTooltip:AddDoubleLine("Rank needed", tostring(g.rank) .. (rank and ("  (you: " .. rank .. ")") or ""),
            0.62, 0.62, 0.68, low and C.warn[1] or 1, low and C.warn[2] or 1, low and C.warn[3] or 1)
    end
    if g.kind == "seal" then
        GameTooltip:AddLine("The seal and the rare piece together make the epic piece.", 0.7, 0.7, 0.75, true)
    end
    local status = g.owned and ("owned" .. (g.manual and " (set by hand)" or " (found on you, in bags or bank)"))
        or (g.manual and "not owned (set by hand)" or "not owned")
    GameTooltip:AddDoubleLine("Status", status, 0.62, 0.62, 0.68, g.owned and C.win[1] or 1, g.owned and C.win[2] or 1, g.owned and C.win[3] or 1)
    if not g.owned then
        GameTooltip:AddDoubleLine("On its own", "about " .. g.matchesAlone .. " matches", 0.62, 0.62, 0.68, 1, 1, 1)
    end
    GameTooltip:AddLine("Click for options", 0.5, 0.5, 0.56)
    GameTooltip:Show()
end

local function GoalMenu(g)
    local P = ns.DB.plan
    local items = {}
    if g.owned then
        items[#items + 1] = { "Mark as not owned", function() P.owned[g.key] = false; Refresh() end }
    else
        items[#items + 1] = { "Mark as owned", function() P.owned[g.key] = true; Refresh() end }
    end
    if g.manual then
        items[#items + 1] = { "Detect automatically again", function() P.owned[g.key] = nil; Refresh() end }
    end
    items[#items + 1] = { g.selected and "Leave out of the goal" or "Add to the goal", function() SetInclude(g, not g.selected) end }
    ShowMenu(items)
end

local IW = 348            -- inner width of the planner's summary panel
local LW = 560            -- width of the planner's item list

local function KV(panel)
    local l = Text(panel, 12, C.muted)
    local v = Text(panel, 12, C.text, "RIGHT")
    v:SetWidth(200)
    v:SetPoint("TOPRIGHT", l, "TOPLEFT", IW, 0)
    return { l = l, v = v }
end

local function Pct(x)
    return x and (math.floor(x * 100 + 0.5) .. "%") or "-"
end

-- 3 -> "3", 2.46 -> "2.5"
local function Dec(v)
    return tostring(math.floor(v * 10 + 0.5) / 10)
end

-- "All wins (100%)", "Your win rate (47%)"
local function ScenarioLabel(sc, M)
    local p = sc.p or (M and M.wrAll) or 0.5
    return string.format("%s (%s)", sc.label, Pct(p))
end

local function SetScenario(key)
    ns.DB.settings.scenario = key
    Refresh()
end

local function BuildPlanner(page)
    -- target and set
    local label = Text(page, 12, C.muted)
    label:SetPoint("TOPLEFT", 0, -5)
    label:SetText("Target")
    page.tier = Segmented(page, { { "blue", "Rare set (blue)", 130 }, { "epic", "Epic set (purple)", 130 } },
        function() return ns.DB.plan.tier end,
        function(v)
            local P = ns.DB.plan
            P.tier = v
            for key in pairs(P.include) do
                if string.sub(key, 1, 4) == "seal" then P.include[key] = nil end
            end
            Refresh()
        end)
    page.tier:SetPoint("TOPLEFT", 50, 0)
    page.setBtn = Button(page, "Set", 160, 22, function()
        local sets = ns.ClassSets()
        if #sets < 2 then return end
        local cur = ns.CurrentSet()
        local idx = 1
        for i, s in ipairs(sets) do if s == cur then idx = i end end
        ns.DB.plan.set = sets[idx % #sets + 1][1]
        Refresh()
    end)
    page.setBtn:SetPoint("LEFT", page.tier, "RIGHT", 12, 0)

    local headY = -34
    local PCOLS = { { "Item", 54, 200, "LEFT" }, { "Status", 258, 76, "LEFT" }, { "Honor", 338, 70, "RIGHT" },
        { "Marks", 412, 62, "RIGHT" }, { "Matches", 478, 66, "RIGHT" } }
    for _, c in ipairs(PCOLS) do
        local fs = Text(page, 10, C.muted, c[4])
        fs:SetPoint("TOPLEFT", c[2], headY)
        fs:SetWidth(c[3])
        fs:SetText(c[1])
    end
    local estHead = CreateFrame("Frame", nil, page)
    estHead:SetSize(66, 14)
    estHead:SetPoint("TOPLEFT", 478, headY + 2)
    estHead:EnableMouse(true)
    estHead:SetScript("OnEnter", function(self) Tip(self, "Matches", "About how many matches this item takes on its own at the chosen win rate: its honor where honor comes fastest, or its marks in its battleground, whichever takes more.") end)
    estHead:SetScript("OnLeave", HideTip)
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 0, headY - 15)
    line:SetWidth(LW)
    line:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)

    page.list = List(page, 24, function(list)
        local r = CreateFrame("Button", nil, list)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints()
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.06)
        r.check = Check(r, nil, function() return r.item and r.item.selected end, function(v)
            if r.item then SetInclude(r.item, v) end
        end)
        r.check:SetPoint("LEFT", 6, 0)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(20, 20)
        r.icon:SetPoint("LEFT", 30, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Text(r, 12, C.text)
        r.name:SetPoint("LEFT", 54, 0)
        r.name:SetWidth(200)
        r.status = Text(r, 11, C.muted)
        r.status:SetPoint("LEFT", 258, 0)
        r.status:SetWidth(76)
        r.honor = Text(r, 12, C.text, "RIGHT")
        r.honor:SetPoint("LEFT", 338, 0)
        r.honor:SetWidth(70)
        r.marks = Text(r, 12, C.text, "RIGHT")
        r.marks:SetPoint("LEFT", 412, 0)
        r.marks:SetWidth(62)
        r.est = Text(r, 12, C.muted, "RIGHT")
        r.est:SetPoint("LEFT", 478, 0)
        r.est:SetWidth(66)
        r:SetScript("OnEnter", GoalTooltip)
        r:SetScript("OnLeave", HideTip)
        r:SetScript("OnClick", function(self)
            HideTip()
            if self.item then GoalMenu(self.item) end
        end)
        return r
    end, function(r, g, index)
        r.bg:SetColorTexture(1, 1, 1, index % 2 == 0 and 0.025 or 0)
        r.check:Refresh()
        r.icon:SetTexture(ItemIcon(g.item))
        local qc = (g.kind == "seal" or g.kind == "weapon") and C.epic or C.rare
        local rankText = ""
        local low = g.rank and lastPlan and lastPlan.rank and lastPlan.rank < g.rank
        if g.rank and (g.rank >= 5 or low) then
            rankText = "  " .. Hex(low and C.warn or C.muted) .. "R" .. g.rank .. "|r"
        end
        r.name:SetText(g.label .. rankText)
        -- owned: greyed out (name, icon, cost), only the green "owned" stays bright
        local nc = g.owned and C.muted or qc
        r.name:SetTextColor(nc[1], nc[2], nc[3])
        r.icon:SetDesaturated(g.owned and true or false)
        r.icon:SetAlpha(g.owned and 0.6 or 1)
        local vc = g.owned and C.muted or C.text
        r.honor:SetTextColor(vc[1], vc[2], vc[3])
        r.marks:SetTextColor(vc[1], vc[2], vc[3])
        if g.owned then
            r.status:SetText(Hex(C.win) .. "owned|r" .. (g.manual and " *" or ""))
        elseif g.selected then
            r.status:SetText("to buy" .. (g.manual and " *" or ""))
        else
            r.status:SetText("left out")
        end
        r.honor:SetText(Fmt(g.honor))
        r.marks:SetText(g.marks and g.markBG and (g.marks .. " " .. MarkIcon(g.markBG, 13)) or "")
        r.est:SetText(g.owned and "-" or tostring(g.matchesAlone))
        r:SetAlpha(g.selected and 1 or 0.45)
    end)
    page.list:SetPoint("TOPLEFT", 0, headY - 18)
    page.list:SetPoint("BOTTOMLEFT", 0, 22)
    page.list:SetWidth(LW)

    page.footer = Text(page, 10, C.muted)
    page.footer:SetPoint("BOTTOMLEFT", 2, 2)
    page.footer:SetText("Tick what you want to farm.  Click a row to set it owned or not by hand.  * = set by hand")

    -- summary on the right
    local P = CreateFrame("Frame", nil, page, "BackdropTemplate")
    P:SetPoint("TOPLEFT", LW + 16, 0)
    P:SetPoint("BOTTOMRIGHT", 0, 0)
    Flat(P, C.panel, C.border)
    page.sum = P
    local s = {}
    page.s = s
    s.title = Text(P, 10, C.muted)
    s.title:SetPoint("TOPLEFT", 14, -12)
    s.title:SetText("GOAL")
    s.target = Text(P, 13, C.text)
    s.target:SetPoint("TOPLEFT", s.title, "BOTTOMLEFT", 0, -4)
    s.target:SetWidth(IW)
    s.barBg = CreateFrame("Frame", nil, P, "BackdropTemplate")
    s.barBg:SetSize(IW, 10)
    s.barBg:SetPoint("TOPLEFT", s.target, "BOTTOMLEFT", 0, -10)
    Flat(s.barBg, C.well, C.border)
    s.bar = s.barBg:CreateTexture(nil, "ARTWORK")
    s.bar:SetPoint("TOPLEFT", 1, -1)
    s.bar:SetPoint("BOTTOMLEFT", 1, 1)
    s.bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.85)
    s.barText = Text(P, 10, C.muted)
    s.barText:SetPoint("TOPLEFT", s.barBg, "BOTTOMLEFT", 0, -4)
    s.kv = {}
    for i = 1, 3 do s.kv[i] = KV(P) end
    s.toEarnL = Text(P, 12, C.text)
    s.toEarnV = Text(P, 18, C.accent, "RIGHT")
    s.toEarnV:SetPoint("BOTTOMRIGHT", s.toEarnL, "BOTTOMLEFT", IW, -2)
    s.marksTitle = Text(P, 10, C.muted)
    s.marksTitle:SetText("MARKS  (have / need)")
    s.marks = {}
    for i = 1, 4 do s.marks[i] = KV(P) end
    s.estTitle = Text(P, 10, C.muted)
    s.how = CreateFrame("Frame", nil, P)
    s.how:SetSize(160, 14)
    s.how:SetPoint("TOPRIGHT", s.estTitle, "TOPLEFT", IW, 2)
    s.how.t = Text(s.how, 10, C.accent, "RIGHT")
    s.how.t:SetAllPoints()
    s.how.t:SetText("How is this estimated?")
    s.how:EnableMouse(true)
    s.how:SetScript("OnEnter", function(self) if self.tip then Tip(self, "How the estimate is made", self.tip) end end)
    s.how:SetScript("OnLeave", HideTip)
    s.estBig = Text(P, 20, C.accent)
    s.estLines = Text(P, 11, C.text)
    s.estLines:SetWidth(IW)
    s.estLines:SetWordWrap(true)
    s.scTitle = Text(P, 10, C.muted)
    s.scTitle:SetText("BY WIN RATE  (click one to plan with it)")
    s.sc = {}
    for i, sc in ipairs(ns.SCENARIOS) do
        local b = CreateFrame("Button", nil, P)
        b:SetSize(IW, 18)
        b.on = b:CreateTexture(nil, "BACKGROUND")
        b.on:SetAllPoints()
        b.on:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.12)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.06)
        b.l = Text(b, 11, C.text)
        b.l:SetPoint("LEFT", 6, 0)
        b.m = Text(b, 11, C.text, "RIGHT")
        b.m:SetPoint("RIGHT", -100, 0)
        b.m:SetWidth(100)
        b.h = Text(b, 11, C.text, "RIGHT")
        b.h:SetPoint("RIGHT", -6, 0)
        b.h:SetWidth(92)
        b.key = sc.key
        b:SetScript("OnClick", function(self) SetScenario(self.key) end)
        s.sc[i] = b
    end
    s.warn = Text(P, 10, C.warn)
    s.warn:SetWidth(IW)
    s.warn:SetWordWrap(true)
end

-- puts the summary pieces one below the other, skipping hidden ones
local function Chain(first, items)
    local prev = first
    for _, it in ipairs(items) do
        local el, gap = it[1], it[2] or 6
        if el:IsShown() then
            el:ClearAllPoints()
            el:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -gap)
            prev = el
        end
    end
end

-- "Arathi Basin  21   21 for marks" lines of a farm
local function FarmLines(f)
    local lines = {}
    for _, bg in ipairs(ns.BG_ORDER) do
        local r = f.rows[bg]
        if r then
            local why = {}
            if r.forMarks > 0 then why[#why + 1] = r.forMarks .. " for marks" end
            if r.forHonor > 0 then why[#why + 1] = r.forHonor .. " for honor" end
            lines[#lines + 1] = string.format("%s%s|r  %d   %s%s|r", Hex(C.text), BG_NAMES[bg] or bg, r.matches,
                Hex(C.muted), table.concat(why, ", "))
        end
    end
    return table.concat(lines, "\n")
end

local function HowText(p)
    local M = p.model
    return string.format("From your %d won or lost matches (%d with honor measured by the addon). Honor depends on the battleground, the result and how long the match runs: the Battlegrounds tab shows each one.\n\nMarks come first: each battleground gives only its own (%s per win, %s per loss, %s). The honor of those matches counts; the rest is farmed in %s, where honor comes fastest at this win rate (or the one set in Settings).\n\nTimes include %s inside before and after each match and %s.",
        M.n, M.all.measuredN, Dec(M.marksR.W), Dec(M.marksR.L), "set in Settings",
        BG_NAMES[p.fill] or p.fill, Clock(M.over),
        M.queueAll and ("your average queue of " .. Clock(M.queueAll)) or "no queue (not known yet)")
end

local function RefreshPlanner(page)
    local ok, p = pcall(ns.Plan)
    if not ok then
        page.s.target:SetText("The planner hit an error: " .. tostring(p))
        return
    end
    lastPlan = p
    local M = p.model
    page.tier:Refresh()
    local sets = ns.ClassSets()
    if p.set then
        page.setBtn.text:SetText("Set: " .. p.set[1] .. (#sets > 1 and "  >" or ""))
        page.setBtn.tip = #sets > 1 and { "Set", "Your class has more than one set. Click to switch." } or nil
        page.setBtn:Show()
    else
        page.setBtn:Hide()
    end
    -- the rare set: upgrade rows only when ticked by hand
    local rows = {}
    for _, g in ipairs(p.goals) do
        if not (g.kind == "seal" and ns.DB.plan.tier ~= "epic" and not g.selected) then rows[#rows + 1] = g end
    end
    page.list:SetData(rows)

    local s = page.s
    local _, className = UnitClass("player")
    s.target:SetText(string.format("%s%s|r  ·  %s",
        Hex(ns.DB.plan.tier == "epic" and C.epic or C.rare),
        ns.DB.plan.tier == "epic" and "Epic set" or "Rare set",
        (p.set and p.set[1] or Str(className) or "?") .. string.format("  ·  %d/%d owned", p.itemsOwned, p.items)))
    local progress = p.cost > 0 and math.min(1, (p.ownedValue + math.min(p.honorNow, p.remaining)) / p.cost) or 1
    s.bar:SetWidth(math.max(1, (IW - 2) * progress))
    s.barText:SetText(string.format("%d%% of the honor (owned items + honor you hold)", math.floor(progress * 100 + 0.5)))

    local kvRows = {
        { "Goal costs", Fmt(p.cost) },
        { "Already owned", Hex(C.win) .. Fmt(p.ownedValue) .. "|r" },
        { "Still to buy", Fmt(p.remaining) },
    }
    for i, r in ipairs(kvRows) do
        s.kv[i].l:SetText(r[1])
        s.kv[i].v:SetText(r[2])
    end
    s.toEarnL:SetText("Honor to earn  " .. Hex(C.muted) .. "(minus the " .. Fmt(p.honorNow) .. " you hold)|r")
    s.toEarnV:SetText(Fmt(p.honorToEarn))

    local shown = 0
    for _, bg in ipairs(ns.BG_ORDER) do
        local need = p.marksNeed[bg] or 0
        if need > 0 then
            shown = shown + 1
            local row = s.marks[shown]
            local have = p.marksHave[bg] or 0
            local okMarks = have >= need
            row.l:SetText(MarkIcon(bg, 14) .. "  " .. (BG_NAMES[bg] or bg))
            row.v:SetText(Hex(okMarks and C.win or C.text) .. have .. "|r / " .. need ..
                (okMarks and "" or ("  " .. Hex(C.loss) .. "-" .. (need - have) .. "|r")))
            row.l:Show()
            row.v:Show()
        end
    end
    for i = shown + 1, 4 do
        s.marks[i].l:Hide()
        s.marks[i].v:Hide()
    end
    s.marksTitle:SetShown(shown > 0)

    s.estTitle:SetText("ESTIMATE  ·  " .. string.upper(ScenarioLabel(p.scenario, M)))
    s.how.tip = HowText(p)
    if p.matches > 0 then
        s.estBig:SetText(string.format("~%d matches  ·  %s", p.matches, Duration(p.sec)))
        s.estLines:SetText(FarmLines(p.farm))
    elseif p.items > 0 and p.remaining == 0 then
        s.estBig:SetText("All owned")
        s.estLines:SetText("Everything in the goal is yours.")
    elseif p.items > 0 then
        s.estBig:SetText("Ready to buy")
        s.estLines:SetText("You hold the honor and marks for the rest of the goal.")
    else
        s.estBig:SetText("-")
        s.estLines:SetText("Tick the items you want to farm.")
    end
    for i, f in ipairs(p.scenarios) do
        local b = s.sc[i]
        local on = f.scenario == p.scenario
        b.on:SetShown(on)
        local tc = on and C.accent or C.text
        b.l:SetText(ScenarioLabel(f.scenario, M))
        b.l:SetTextColor(tc[1], tc[2], tc[3])
        b.m:SetText(f.matches > 0 and (f.matches .. " matches") or "-")
        b.h:SetText(f.matches > 0 and Duration(f.sec) or "")
    end

    local warn = {}
    if M.n < 5 then warn[#warn + 1] = "Few matches logged yet: the estimate gets better with every battleground." end
    if p.rankNeed > 0 and (not p.rank or p.rank < p.rankNeed) then
        warn[#warn + 1] = string.format("Some chosen items need rank %d%s.", p.rankNeed, p.rank and (" (you: " .. p.rank .. ")") or "")
    end
    if p.remaining > ns.HONOR_CAP then
        warn[#warn + 1] = "More than the 25,000 honor cap: buy pieces along the way, honor above the cap is lost."
    end
    s.warn:SetText(table.concat(warn, "\n"))
    s.warn:SetShown(#warn > 0)

    local chain = {}
    for i = 1, 3 do chain[#chain + 1] = { s.kv[i].l, i == 1 and 14 or 5 } end
    chain[#chain + 1] = { s.toEarnL, 10 }
    chain[#chain + 1] = { s.marksTitle, 18 }
    for i = 1, 4 do chain[#chain + 1] = { s.marks[i].l, i == 1 and 6 or 4 } end
    chain[#chain + 1] = { s.estTitle, 16 }
    chain[#chain + 1] = { s.estBig, 5 }
    chain[#chain + 1] = { s.estLines, 6 }
    chain[#chain + 1] = { s.scTitle, 14 }
    for i = 1, #s.sc do chain[#chain + 1] = { s.sc[i], i == 1 and 4 or 1 } end
    chain[#chain + 1] = { s.warn, 10 }
    Chain(s.barText, chain)
end

-- ======================================================================
-- Battlegrounds page
-- ======================================================================

local BCOLS = {
    { "Battleground", 32, 140, "LEFT" }, { "Played", 176, 64, "RIGHT" }, { "Win rate", 246, 58, "RIGHT" },
    { "Win: honor · length", 310, 118, "RIGHT" }, { "Loss: honor · length", 434, 118, "RIGHT" },
    { "Honor", 558, 72, "RIGHT" }, { "Time", 636, 62, "RIGHT" }, { "Honor / h", 704, 76, "RIGHT" },
    { "Marks / h", 786, 58, "RIGHT" },
}
local BAR_X, BAR_W = 858, 90
local BG_ROWS = { "AB", "WSG", "AV", "DS", "all" }

-- a battleground's estimate for wins or losses: "475 · 9:43 (2)", "~300 · 8:05" without own matches
local function EstCell(e)
    local t = Fmt(e.honor) .. "  ·  " .. Clock(e.len)
    if e.n == 0 then return Hex(C.muted) .. "~" .. t .. "|r" end
    return t .. Hex(C.muted) .. "  (" .. e.n .. ")|r"
end

local function BGTooltip(self)
    local p = lastPlan
    if not p then return end
    local M, key = p.model, self.key
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(key == "all" and "All battlegrounds" or (BG_NAMES[key] or key), C.accent[1], C.accent[2], C.accent[3])
    local function Line(l, r) GameTooltip:AddDoubleLine(l, r, 0.62, 0.62, 0.68, 1, 1, 1) end
    for _, res in ipairs({ "W", "L" }) do
        local c = key == "all" and M.byR[res] or M.cell[key][res]
        local e = M.est[key][res]
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine((res == "W" and "Wins" or "Losses") .. ": " .. c.n .. " of your own", 1, 0.82, 0.3)
        if c.hN > 0 then
            Line("  your average", Fmt(c.hSum / c.hN) .. " honor" .. (c.lenN > 0 and ("  ·  " .. Clock(c.lenSum / c.lenN)) or ""))
        end
        Line("  used for the estimates", Fmt(e.honor) .. " honor  ·  " .. Clock(e.len))
        if c.splitN > 0 then
            Line("  measured: during / at the end", string.format("%s per minute  /  %s", Dec(c.duringSum / c.splitLen * 60), Fmt(c.endSum / c.splitN)))
        end
    end
    GameTooltip:AddLine(" ")
    Line("Win rate for \"Your win rate\"", Pct(M.wrB[key] or M.wrAll))
    if key ~= "all" then Line("Honor against your other matches", "x" .. string.format("%.2f", M.factor[key])) end
    local acc = key == "all" and M.all or M.byB[key]
    if acc.sbN > 0 then Line("Average KB / HK", string.format("%.1f / %.1f", acc.kbSum / acc.sbN, acc.hkSum / acc.sbN)) end
    local q = key == "all" and M.queueAll or M.queueB[key]
    Line("Queue", q and Clock(q) or "not known yet")
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("(n) = your own matches behind a number; ~ = none yet, estimated from your other matches.", 0.5, 0.5, 0.56, true)
    GameTooltip:Show()
end

local function BuildBattlegrounds(page)
    local label = Text(page, 12, C.muted)
    label:SetPoint("TOPLEFT", 0, -5)
    label:SetText("Win rate")
    local opts = {}
    for _, sc in ipairs(ns.SCENARIOS) do opts[#opts + 1] = { sc.key, sc.label, sc.key == "half" and 104 or 144 } end
    page.seg = Segmented(page, opts, function() return ns.DB.settings.scenario end, SetScenario)
    page.seg:SetPoint("TOPLEFT", 62, 0)
    page.best = Text(page, 12, C.accent, "RIGHT")
    page.best:SetPoint("TOPRIGHT", 0, -5)
    page.best:SetWidth(330)

    local grp = Text(page, 10, C.accent, "CENTER")
    grp:SetPoint("TOPLEFT", 558, -32)
    grp:SetWidth(390)
    grp:SetText("AT THIS WIN RATE, PER MATCH  (time includes the queue)")
    local headY = -46
    for _, c in ipairs(BCOLS) do
        local fs = Text(page, 10, C.muted, c[4])
        fs:SetPoint("TOPLEFT", c[2], headY)
        fs:SetWidth(c[3])
        fs:SetText(c[1])
    end
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 0, headY - 15)
    line:SetPoint("TOPRIGHT", 0, headY - 15)
    line:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)

    page.rows = {}
    for i, key in ipairs(BG_ROWS) do
        local r = CreateFrame("Button", nil, page)
        r:SetHeight(34)
        local y = headY - 18 - (i - 1) * 34 - (key == "all" and 8 or 0)
        r:SetPoint("TOPLEFT", 0, y)
        r:SetPoint("TOPRIGHT", 0, y)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints()
        r.bg:SetColorTexture(1, 1, 1, key == "all" and 0.04 or (i % 2 == 0 and 0.025 or 0))
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.05)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(22, 22)
        r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.cells = {}
        for ci, c in ipairs(BCOLS) do
            local fs = Text(r, ci == 1 and 13 or 12, C.text, c[4])
            fs:SetPoint("LEFT", c[2], 0)
            fs:SetWidth(c[3])
            r.cells[ci] = fs
        end
        r.barBg = r:CreateTexture(nil, "ARTWORK")
        r.barBg:SetPoint("LEFT", BAR_X, 0)
        r.barBg:SetSize(BAR_W, 8)
        r.barBg:SetColorTexture(1, 1, 1, 0.05)
        r.bar = r:CreateTexture(nil, "OVERLAY")
        r.bar:SetPoint("LEFT", BAR_X, 0)
        r.bar:SetSize(1, 8)
        r.key = key
        r:SetScript("OnEnter", BGTooltip)
        r:SetScript("OnLeave", HideTip)
        page.rows[i] = r
    end

    local cy = -256
    Section(page, "Time to your farm-planner goal", 0, cy, CW)
    page.goalSub = Text(page, 11, C.muted)
    page.goalSub:SetPoint("TOPLEFT", 0, cy - 28)
    page.goalSub:SetWidth(CW)
    page.cards = {}
    local cw = (CW - 30) / 4
    for i, sc in ipairs(ns.SCENARIOS) do
        local c = CreateFrame("Button", nil, page, "BackdropTemplate")
        c:SetSize(cw, 96)
        c:SetPoint("TOPLEFT", (i - 1) * (cw + 10), cy - 46)
        Flat(c, C.panel, C.border)
        c.title = Text(c, 10, C.muted)
        c.title:SetPoint("TOPLEFT", 12, -10)
        c.big = Text(c, 20, C.text)
        c.big:SetPoint("TOPLEFT", 12, -24)
        c.time = Text(c, 12, C.text)
        c.time:SetPoint("TOPLEFT", 12, -48)
        c.parts = Text(c, 10, C.muted)
        c.parts:SetPoint("TOPLEFT", 12, -66)
        c.parts:SetWidth(cw - 24)
        c.parts:SetWordWrap(true)
        c.key = sc.key
        c:SetScript("OnClick", function(self) SetScenario(self.key) end)
        c:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1) end)
        c:SetScript("OnLeave", function(self)
            local e = self.isOn and C.accent or C.border
            self:SetBackdropBorderColor(e[1], e[2], e[3], 1)
        end)
        page.cards[i] = c
    end

    Section(page, "How the numbers are made", 0, cy - 158, CW)
    page.how = Text(page, 11, C.muted)
    page.how:SetPoint("TOPLEFT", 0, cy - 184)
    page.how:SetWidth(CW)
    page.how:SetWordWrap(true)
    page.how:SetSpacing(3)
end

local function RefreshBattlegrounds(page)
    local ok, p = pcall(ns.Plan)
    if not ok then
        page.best:SetText("error: " .. tostring(p))
        return
    end
    lastPlan = p
    local M, sc = p.model, p.scenario
    for _, b in ipairs(page.seg.buttons) do b.text:SetText(ScenarioLabel(ns.Scenario(b.value), M)) end
    page.seg:Refresh()

    local best, bestRate = M.Best(sc.p)
    page.best:SetText(string.format("Most honor per hour: %s  (%s / h)", BG_NAMES[best] or best, Fmt(bestRate)))
    for _, r in ipairs(page.rows) do
        local key = r.key
        local mix = M.Mix(key, sc.p)
        local c = key == "all" and M.byR or M.cell[key]
        local wins, losses = c.W.n, c.L.n
        local isBest = key == best
        r.icon:SetTexture(key == "all" and HonorIcon() or ItemIcon(BG_MARK[key]))
        r.cells[1]:SetText(key == "all" and "All battlegrounds" or (BG_NAMES[key] or key))
        local nc = isBest and C.accent or C.text
        r.cells[1]:SetTextColor(nc[1], nc[2], nc[3])
        r.cells[2]:SetText(wins + losses > 0 and (Hex(C.win) .. wins .. "W|r  " .. Hex(C.loss) .. losses .. "L|r") or (Hex(C.muted) .. "none|r"))
        r.cells[3]:SetText(wins + losses > 0 and Pct(wins / (wins + losses)) or (Hex(C.muted) .. "-|r"))
        r.cells[4]:SetText(EstCell(M.est[key].W))
        r.cells[5]:SetText(EstCell(M.est[key].L))
        r.cells[6]:SetText(Fmt(mix.honor))
        r.cells[7]:SetText(Clock(mix.time))
        r.cells[8]:SetText((isBest and Hex(C.accent) or "") .. Fmt(mix.perHour) .. (isBest and "|r" or ""))
        r.cells[9]:SetText(Dec(mix.marksPerHour))
        local frac = bestRate and bestRate > 0 and math.min(1, mix.perHour / bestRate) or 0
        r.bar:SetWidth(math.max(1, BAR_W * frac))
        local bc = isBest and C.accent or (key == "all" and C.muted or C.rare)
        r.bar:SetColorTexture(bc[1], bc[2], bc[3], isBest and 0.9 or 0.55)
    end

    -- the planner's goal at every win rate
    local missing = {}
    for _, bg in ipairs(ns.BG_ORDER) do
        if (p.marksMissing[bg] or 0) > 0 then missing[#missing + 1] = p.marksMissing[bg] .. " " .. bg end
    end
    page.goalSub:SetText(string.format("%s%s: %s honor to earn%s.   Click a card to plan with its win rate.",
        ns.DB.plan.tier == "epic" and "Epic set" or "Rare set", p.set and (" " .. p.set[1]) or "", Fmt(p.honorToEarn),
        #missing > 0 and (", marks missing: " .. table.concat(missing, ", ")) or ""))
    for i, f in ipairs(p.scenarios) do
        local c = page.cards[i]
        c.isOn = f.scenario == sc
        local e = c.isOn and C.accent or C.border
        c:SetBackdropBorderColor(e[1], e[2], e[3], 1)
        c.title:SetText(string.upper(ScenarioLabel(f.scenario, M)))
        local tc = c.isOn and C.accent or C.text
        c.big:SetTextColor(tc[1], tc[2], tc[3])
        if f.matches > 0 then
            c.big:SetText("~" .. f.matches .. " matches")
            c.time:SetText(Duration(f.sec) .. " of play")
            local parts = {}
            for _, bg in ipairs(ns.BG_ORDER) do
                local r = f.rows[bg]
                if r then parts[#parts + 1] = bg .. " " .. r.matches end
            end
            c.parts:SetText(table.concat(parts, "  ·  ") .. string.format("\nabout %d won, %d lost", math.floor(f.wins + 0.5),
                f.matches - math.floor(f.wins + 0.5)))
        else
            c.big:SetText(p.items > 0 and "Nothing to farm" or "-")
            c.time:SetText(p.items > 0 and "" or "Pick items in the Farm planner.")
            c.parts:SetText("")
        end
    end

    -- the model in words
    local W_, L_ = M.byR.W, M.byR.L
    local lines = {}
    lines[#lines + 1] = string.format("From your %d won or lost matches: %d with honor measured by the addon, %d with the scoreboard's honor only (imported or older).",
        M.n, M.all.measuredN, M.all.hN - M.all.measuredN)
    lines[#lines + 1] = string.format("Your honor per minute of match: wins %s, losses %s. Each battleground keeps its own honor and length for wins and losses; with few matches it leans on these rates and its usual length (with 2 matches of its own: half its own numbers, with 6: three quarters).",
        W_.rateLen > 0 and Dec(W_.rateH / W_.rateLen * 60) or ("~" .. Dec(M.rateR.W * 60)),
        L_.rateLen > 0 and Dec(L_.rateH / L_.rateLen * 60) or ("~" .. Dec(M.rateR.L * 60)))
    lines[#lines + 1] = string.format("Time per match = match length + %s inside before and after it%s + %s.  Marks: %s per win, %s per loss (%s).",
        Clock(M.over), M.overKnown and "" or " (assumed)",
        M.queueAll and ("your average queue " .. Clock(M.queueAll)) or "queue (not known yet, counted as 0)",
        Dec(M.marksR.W), Dec(M.marksR.L), "set in Settings")
    if M.all.splitN > 0 then
        local a = M.all
        lines[#lines + 1] = string.format("Measured matches split their honor: %s per minute during the match (kills, objectives); at the end %s for a win, %s for a loss.",
            Dec(a.duringSum / a.splitLen * 60),
            W_.splitN > 0 and Fmt(W_.endSum / W_.splitN) or "not seen yet", L_.splitN > 0 and Fmt(L_.endSum / L_.splitN) or "not seen yet")
    end
    lines[#lines + 1] = "Hover a battleground for its own numbers.  (n) = your matches behind a number, ~ = none yet."
    page.how:SetText(table.concat(lines, "\n"))
end

-- ======================================================================
-- Settings page
-- ======================================================================

local function BuildSettings(page)
    local S = function() return ns.DB.settings end
    page.widgets = {}
    local function Keep(w) page.widgets[#page.widgets + 1] = w; return w end

    Section(page, "Logging", 0, 0, 390)
    local c1 = Keep(Check(page, "Print a line in chat after each battleground",
        function() return S().chatLine end, function(v) S().chatLine = v end))
    c1:SetPoint("TOPLEFT", 0, -34)
    local c2 = Keep(Check(page, "Minimap button",
        function() return S().minimap end, function(v) S().minimap = v; if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end end))
    c2:SetPoint("TOPLEFT", 0, -60)

    Section(page, "Estimates", 0, -100, 390)
    local function NumRow(y, label, key, w, tip)
        local t = Text(page, 12, C.text)
        t:SetPoint("TOPLEFT", 0, y - 4)
        t:SetText(label)
        local e = Keep(NumberBox(page, w or 54, function() return S()[key] end, function(v)
            S()[key] = math.max(0, v)
            Refresh()
        end))
        e:SetPoint("TOPLEFT", 300, y)
        if tip then
            e:SetScript("OnEnter", function(self) Tip(self, label, tip) end)
            e:SetScript("OnLeave", HideTip)
        end
        return e
    end
    NumRow(-132, "Marks for a win", "marksWin", nil, "Marks of honor a won match gives (WoW Forever: 3).")
    NumRow(-160, "Marks for a loss", "marksLoss", nil, "Marks of honor a lost match gives (WoW Forever: 1).")
    NumRow(-188, "Honor per match while nothing is logged", "defaultHonor", 70, "Used only until your own matches give a real number.")
    local fillLabel = Text(page, 12, C.text)
    fillLabel:SetPoint("TOPLEFT", 0, -222)
    fillLabel:SetText("Farm the rest of the honor in")
    local opts = { { "auto", "Auto", 62 } }
    for _, bg in ipairs(ns.BG_ORDER) do opts[#opts + 1] = { bg, BG_SHORT[bg], 82 } end
    local seg = Keep(Segmented(page, opts, function() return S().fillBG end, function(v) S().fillBG = v; Refresh() end))
    seg:SetPoint("TOPLEFT", 0, -244)
    local help = Text(page, 10, C.muted)
    help:SetPoint("TOPLEFT", 0, -276)
    help:SetWidth(390)
    help:SetWordWrap(true)
    help:SetText("Auto: the battleground with the most honor per hour at the chosen win rate (see the Battlegrounds tab). Marks always come from the battleground that gives them, so those matches are planned first. The marks per win / loss above are used for every match, the logged ones too.")

    Section(page, "Data", 440, 0, 392)
    local b1 = Button(page, "Import from Battleground Map Forever", 300, 24, function()
        ns.ImportBMF(false)
        Refresh()
    end)
    b1:SetPoint("TOPLEFT", 440, -34)
    b1.tip = { "Import", "Takes over the matches Battleground Map Forever saved that are not logged here yet (its scoreboard numbers, no measured honor)." }
    local b2 = Button(page, "Clear planner choices", 300, 24, function()
        Confirm("Clear the planner's choices?\nTicked items, items set owned by hand and the chosen set go back to automatic.", function()
            local P = ns.DB.plan
            P.include, P.owned, P.set = {}, {}, nil
            Refresh()
        end)
    end)
    b2:SetPoint("TOPLEFT", 440, -64)
    local b3 = Button(page, "Delete all logged matches", 300, 24, function()
        Confirm(string.format("Delete all %d logged matches?\nThis cannot be undone. The planner choices stay.", #ns.DB.matches), function()
            ns.ResetAll()
        end)
    end, "danger")
    b3:SetPoint("TOPLEFT", 440, -94)
    page.info = Text(page, 10, C.muted)
    page.info:SetPoint("TOPLEFT", 440, -132)
    page.info:SetWidth(392)
    page.info:SetWordWrap(true)

    Section(page, "About", 440, -200, 392)
    local about = Text(page, 11, C.text)
    about:SetPoint("TOPLEFT", 440, -232)
    about:SetWidth(392)
    about:SetWordWrap(true)
    about:SetText("Battleground Farmer " .. ns.VERSION .. "\n\n" ..
        Hex(C.accent) .. "/bgf|r  open or close this window\n" ..
        Hex(C.accent) .. "/bgf report|r  the report to copy\n" ..
        Hex(C.accent) .. "/bgf summary|r  summary in chat\n" ..
        Hex(C.accent) .. "/bgf debug|r  where the honor is read from\n\n" ..
        Hex(C.muted) .. "Gear prices: WoW Forever build 1.60.1 (same as pvp.cptshooter.pl).|r")
end

local function RefreshSettings(page)
    for _, w in ipairs(page.widgets) do
        if w.Refresh then w:Refresh() end
        if w.Load and not w:HasFocus() then w:Load() end
    end
    local _, how = ns.ReadHonor()
    page.info:SetText(string.format("%d matches logged since %s.\nHonor read from: %s.\nSaved per character in WTF\\Account\\...\\SavedVariables\\BattlegroundFarmer.lua",
        #ns.DB.matches, date("%d.%m.%Y", ns.DB.since or time()), how or "nothing yet"))
end

-- ======================================================================
-- the window
-- ======================================================================

local PAGES = {
    { key = "matches", label = "Matches", build = BuildMatches, refresh = RefreshMatches },
    { key = "bgs", label = "Battlegrounds", build = BuildBattlegrounds, refresh = RefreshBattlegrounds },
    { key = "plan", label = "Farm planner", build = BuildPlanner, refresh = RefreshPlanner },
    { key = "settings", label = "Settings", build = BuildSettings, refresh = RefreshSettings },
}

local function RefreshHeader()
    local honor = ns.ReadHonor()
    W.honor:SetText(Fmt(honor))
    W.honorSub:SetText("honor  ·  cap " .. Fmt(ns.HONOR_CAP))
    W.honorIcon:SetTexture(HonorIcon())
    local _, className = UnitClass("player")
    local cta = ns.CurrentCTA()
    W.sub:SetText(string.format("%s  ·  %s %s%s", Str(UnitName("player")) or "?", Str(UnitFactionGroup("player")) or "",
        Str(className) or "", cta and ("  ·  " .. CTA_ICON .. " " .. Hex(C.accent) .. "Call to Arms: " .. (BG_NAMES[cta] or cta) .. "|r") or ""))
end

function Refresh()
    if not (W and W:IsShown()) then return end
    RefreshHeader()
    for _, pdef in ipairs(PAGES) do
        if pdef.key == current and pages[pdef.key] then
            local ok, err = pcall(pdef.refresh, pages[pdef.key])
            if not ok then ns.Say("window error: " .. tostring(err)) end
        end
    end
end

local function ShowPage(key)
    current = key
    for _, pdef in ipairs(PAGES) do
        local page = pages[pdef.key]
        if pdef.key == key and not page then
            page = CreateFrame("Frame", nil, W)
            page:SetPoint("TOPLEFT", 14, -92)
            page:SetPoint("BOTTOMRIGHT", -14, 12)
            pdef.build(page)
            pages[pdef.key] = page
        end
        if page then page:SetShown(pdef.key == key) end
        local t = tabs[pdef.key]
        local on = pdef.key == key
        local tc = on and C.accent or C.muted
        t.text:SetTextColor(tc[1], tc[2], tc[3])
        t.bar:SetShown(on)
    end
    Refresh()
end

local function Build()
    W = CreateFrame("Frame", "BattlegroundFarmerFrame", UIParent, "BackdropTemplate")
    W:SetSize(WIN_W, WIN_H)
    W:SetPoint("CENTER")
    W:SetFrameStrata("HIGH")
    W:SetToplevel(true)
    W:SetClampedToScreen(true)
    W:SetMovable(true)
    W:EnableMouse(true)
    Flat(W, C.bg, C.border)
    W:Hide()
    table.insert(UISpecialFrames, "BattlegroundFarmerFrame")

    local head = CreateFrame("Frame", nil, W)
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", -1, -1)
    head:SetHeight(50)
    local hbg = head:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints()
    hbg:SetColorTexture(C.header[1], C.header[2], C.header[3], 1)
    head:EnableMouse(true)
    head:RegisterForDrag("LeftButton")
    head:SetScript("OnDragStart", function() W:StartMoving() end)
    head:SetScript("OnDragStop", function() W:StopMovingOrSizing() end)
    W.logo = head:CreateTexture(nil, "ARTWORK")
    W.logo:SetSize(32, 32)
    W.logo:SetPoint("LEFT", 12, 0)
    W.logo:SetTexture("Interface\\AddOns\\" .. ADDON .. "\\Media\\icon")
    local title = Text(head, 15, C.accent)
    title:SetPoint("TOPLEFT", W.logo, "TOPRIGHT", 10, -1)
    title:SetText("Battleground Farmer")
    W.sub = Text(head, 11, C.muted)
    W.sub:SetPoint("BOTTOMLEFT", W.logo, "BOTTOMRIGHT", 10, 1)

    local close = CreateFrame("Button", nil, head)
    close:SetSize(26, 26)
    close:SetPoint("RIGHT", -10, 0)
    close.t = Text(close, 16, C.muted, "CENTER")
    close.t:SetPoint("CENTER")
    close.t:SetText("x")
    close:SetScript("OnEnter", function(self) self.t:SetTextColor(C.accent[1], C.accent[2], C.accent[3]) end)
    close:SetScript("OnLeave", function(self) self.t:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end)
    close:SetScript("OnClick", function() W:Hide() end)

    local box = CreateFrame("Frame", nil, head)
    box:SetSize(170, 36)
    box:SetPoint("RIGHT", close, "LEFT", -12, 0)
    W.honor = Text(box, 17, C.text, "RIGHT")
    W.honor:SetPoint("TOPRIGHT", 0, -1)
    W.honorSub = Text(box, 10, C.muted, "RIGHT")
    W.honorSub:SetPoint("BOTTOMRIGHT", 0, 1)
    W.honorIcon = box:CreateTexture(nil, "ARTWORK")
    W.honorIcon:SetSize(28, 28)
    W.honorIcon:SetPoint("RIGHT", box, "RIGHT", -112, 0)
    W.honorIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local x = 10
    for _, pdef in ipairs(PAGES) do
        local b = CreateFrame("Button", nil, W)
        b:SetSize(132, 30)
        b:SetPoint("TOPLEFT", x, -52)
        b.text = Text(b, 13, C.muted, "CENTER")
        b.text:SetPoint("CENTER", 0, 1)
        b.text:SetText(pdef.label)
        b.bar = b:CreateTexture(nil, "ARTWORK")
        b.bar:SetHeight(2)
        b.bar:SetPoint("BOTTOMLEFT", 14, 0)
        b.bar:SetPoint("BOTTOMRIGHT", -14, 0)
        b.bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
        b:SetScript("OnClick", function() ShowPage(pdef.key) end)
        b:SetScript("OnEnter", function(self) if current ~= pdef.key then self.text:SetTextColor(C.text[1], C.text[2], C.text[3]) end end)
        b:SetScript("OnLeave", function(self) if current ~= pdef.key then self.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end end)
        tabs[pdef.key] = b
        x = x + 134
    end
    local tabLine = W:CreateTexture(nil, "ARTWORK")
    tabLine:SetHeight(1)
    tabLine:SetPoint("TOPLEFT", 1, -82)
    tabLine:SetPoint("TOPRIGHT", -1, -82)
    tabLine:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)

    W:SetScript("OnShow", function() Refresh() end)
    W:SetScript("OnHide", function() if menu then menu:Hide() end end)
end

function ns.ShowWindow(key)
    if not ns.DB then return end
    if not W then Build() end
    W:Show()
    ShowPage(key or current)
end

function ns.ToggleWindow()
    if W and W:IsShown() then W:Hide() else ns.ShowWindow() end
end

function ns.RefreshUI()
    Refresh()
end

-- the header's honor while the window is open; the planner after bag or gear changes
local pending
local function Soon()
    if pending or not (W and W:IsShown()) then return end
    pending = true
    C_Timer.After(0.5, function()
        pending = nil
        Refresh()
    end)
end

function ns.OnTick()
    if W and W:IsShown() then RefreshHeader() end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "CURRENCY_DISPLAY_UPDATE", "PLAYER_LOGIN" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
        return
    end
    if current ~= "matches" then Soon() end
end)

-- ======================================================================
-- minimap button
-- ======================================================================

local mm
local function PlaceMinimapButton()
    local angle = math.rad(ns.DB.settings.minimapAngle or 215)
    local r = (Minimap:GetWidth() / 2) + 6
    mm:ClearAllPoints()
    mm:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

function ns.UpdateMinimapButton()
    if not ns.DB or not Minimap then return end
    if not ns.DB.settings.minimap then
        if mm then mm:Hide() end
        return
    end
    if not mm then
        mm = CreateFrame("Button", "BattlegroundFarmerMinimapButton", Minimap)
        mm:SetSize(31, 31)
        mm:SetFrameStrata("MEDIUM")
        mm:SetFrameLevel(8)
        mm:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        mm:RegisterForDrag("LeftButton")
        -- the addon's own icon, round with transparent corners (Media/minimap.tga)
        local icon = mm:CreateTexture(nil, "BACKGROUND")
        icon:SetSize(21, 21)
        icon:SetPoint("CENTER", 0, 1)
        icon:SetTexture("Interface\\AddOns\\" .. ADDON .. "\\Media\\minimap")
        mm.icon = icon
        local border = mm:CreateTexture(nil, "OVERLAY")
        border:SetSize(53, 53)
        border:SetPoint("TOPLEFT")
        border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        mm:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        mm:SetScript("OnClick", function(_, button)
            if button == "RightButton" then ns.ShowWindow("plan") else ns.ToggleWindow() end
        end)
        mm:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Battleground Farmer", C.accent[1], C.accent[2], C.accent[3])
            GameTooltip:AddDoubleLine("Honor", Fmt(ns.ReadHonor()), 0.7, 0.7, 0.75, 1, 1, 1)
            GameTooltip:AddLine("Left-click: matches   Right-click: farm planner", 0.6, 0.6, 0.66)
            GameTooltip:AddLine("Drag to move", 0.5, 0.5, 0.56)
            GameTooltip:Show()
        end)
        mm:SetScript("OnLeave", HideTip)
        local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
        mm:SetScript("OnDragStart", function(self)
            self:SetScript("OnUpdate", function()
                local mx, my = Minimap:GetCenter()
                local px, py = GetCursorPosition()
                local scale = Minimap:GetEffectiveScale()
                ns.DB.settings.minimapAngle = math.deg(atan2(py / scale - my, px / scale - mx))
                PlaceMinimapButton()
            end)
        end)
        mm:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    end
    PlaceMinimapButton()
    mm:Show()
end
