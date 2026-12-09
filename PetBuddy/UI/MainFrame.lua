-- PetBuddy UI/MainFrame.lua
-- Flagship Obsidian Forge Master-Detail Workbench (820 x 520):
--   * Unified 44px top chrome with integrated underline tabs, active pet pill & settings popover
--   * Custom 4px smooth scrollbars everywhere (zero 2004 grey scrollbar chrome)
--   * Tab 1 (技能导航): Master-detail skill list + full sortable teaching beast table with 1-click nav
--   * Tab 2 (兽栏加点): Visual offline stable slot cards + interactive TP budget simulator
--   * Tab 3 (家族图鉴): 19-family master-detail codex with stat bars, skill chips & notable wild beasts
--   * Tab 4 (属性与宏): Spell 415429 KPI stat tile dashboard + 8 icon-framed 1-click Hunter macros

local _, ns = ...
local Safe = ns.Safe
local Compat = ns.Compat
local DB = ns.DB
local Theme = ns.Theme

local MainFrame = {}
ns.MainFrame = MainFrame

local ipairs = ipairs
local pairs = pairs
local format = string.format
local max = math.max
local min = math.min
local floor = math.floor
local tinsert = table.insert
local tsort = table.sort

MainFrame.frame = nil
MainFrame.activeTab = 1
MainFrame.skillMode = "current"
MainFrame.showKnownSkills = false
MainFrame.selectedSkillKey = nil
MainFrame.familyFilter = "ALL"
MainFrame.selectedFamilyKey = "Cat"
MainFrame.tpSimLevel = 60
MainFrame.tpSimLoyalty = 6
MainFrame.tpSimFamily = "Cat"

local TABS = {
    { id = 1, label = "技能导航" },
    { id = 2, label = "兽栏加点" },
    { id = 3, label = "家族图鉴" },
    { id = 4, label = "属性与宏" },
}

local function saveMainPosition(f)
    if not f or not DB.settings then return end
    local ok, p, _, rp, x, y = pcall(f.GetPoint, f, 1)
    if ok and p then
        DB.settings.mainPos = {
            point = Safe.String(p, "CENTER"),
            relPoint = Safe.String(rp, "CENTER"),
            x = Safe.Number(x, 0) or 0,
            y = Safe.Number(y, 40) or 40,
        }
    end
end

local function hidePool(pool)
    for _, obj in ipairs(pool) do
        obj:Hide()
    end
end

local function signedPctText(v)
    v = Safe.Int(v, 0) or 0
    if v > 0 then return "+" .. v .. "%", Theme.Colors.green end
    if v < 0 then return v .. "%", Theme.Colors.red end
    return "0%", Theme.Colors.textSub
end

-- Query top notable tameable beasts of a given family (fastest attack speed / rare / open-world)
local function getNotableFamilyBeasts(familyKey, limit)
    local TameNPCs = ns.Data and ns.Data.TameNPCs or {}
    local out = {}
    for npcID, n in pairs(TameNPCs) do
        if n.f == familyKey and n.map and n.pts and n.pts[1] then
            tinsert(out, {
                npcID = npcID,
                zh = n.zh,
                lmin = n.lmin,
                lmax = n.lmax,
                spd = n.spd or 2.0,
                rare = n.rare,
                elite = n.elite,
                map = n.map,
                z = n.z,
                x = n.pts[1][1],
                y = n.pts[1][2],
                teachesCount = n.t and #n.t or 0,
            })
        end
    end
    tsort(out, function(a, b)
        if a.spd ~= b.spd then return a.spd < b.spd end
        if a.rare ~= b.rare then return a.rare end
        if a.teachesCount ~= b.teachesCount then return a.teachesCount > b.teachesCount end
        return a.lmin < b.lmin
    end)
    local trimmed = {}
    for i = 1, min(#out, limit or 4) do
        trimmed[i] = out[i]
    end
    return trimmed
end

-- ---------------------------------------------------------------------------
-- Tab 1: 技能导航 (Master-Detail Split)
-- ---------------------------------------------------------------------------

function MainFrame:BuildTabSkills(parent)
    local pane = _G.CreateFrame("Frame", nil, parent)
    pane:SetAllPoints(parent)

    -- Slim Filter Toolbar (28px)
    local bar = _G.CreateFrame("Frame", nil, pane)
    bar:SetHeight(28)
    bar:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", pane, "TOPRIGHT", 0, 0)

    local modes = {
        { key = "current", label = "当前宠", w = 64 },
        { key = "all_wild", label = "全部野外", w = 74 },
        { key = "trainer", label = "训练师", w = 64 },
    }
    pane.modeBtns = {}
    local xOff = 0
    for _, m in ipairs(modes) do
        local b = Theme.CreateButton(bar, m.w, 24, m.label, "ghost")
        b:SetPoint("LEFT", bar, "LEFT", xOff, 0)
        b:SetScript("OnClick", function()
            self.skillMode = m.key
            self.selectedSkillKey = nil
            self:RefreshTabSkills()
        end)
        pane.modeBtns[m.key] = b
        xOff = xOff + m.w + 5
    end

    local knownBtn = Theme.CreateButton(bar, 64, 24, "含已学", "ghost")
    knownBtn:SetPoint("LEFT", bar, "LEFT", xOff + 6, 0)
    knownBtn:SetScript("OnClick", function()
        self.showKnownSkills = not self.showKnownSkills
        self:RefreshTabSkills()
    end)
    pane.knownBtn = knownBtn

    local syncBtn = Theme.CreateButton(bar, 54, 24, "同步", "jade")
    syncBtn:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
    syncBtn:SetScript("OnClick", function()
        local c1 = ns.SkillTracker and ns.SkillTracker:ScanBeastTraining() or 0
        local c2 = ns.SkillTracker and ns.SkillTracker:ScanActivePetSpells() or 0
        Safe.Print(format("技能扫描完成，新增记录 %d 项。", c1 + c2))
        self:RefreshTabSkills()
    end)

    local progFS = Theme.CreateText(bar, 11, Theme.Colors.textSub, "RIGHT")
    progFS:SetPoint("RIGHT", syncBtn, "LEFT", -10, 0)
    progFS:SetWidth(92)
    pane.progFS = progFS

    local progBar = Theme.CreateProgressBar(bar, 92, 6)
    progBar:SetPoint("RIGHT", progFS, "LEFT", -8, 0)
    pane.progBar = progBar

    -- Left Master Pane (286px)
    local leftPane = _G.CreateFrame("Frame", nil, pane)
    leftPane:SetWidth(286)
    leftPane:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
    leftPane:SetPoint("BOTTOMLEFT", pane, "BOTTOMLEFT", 0, 0)
    Theme.StylePanel(leftPane, Theme.Colors.bgPanel, Theme.Colors.border)

    local lScroll, lContent = Theme.CreateSmoothScroll(leftPane)
    lScroll:SetPoint("TOPLEFT", leftPane, "TOPLEFT", 6, -6)
    lScroll:SetPoint("BOTTOMRIGHT", leftPane, "BOTTOMRIGHT", -6, 6)
    pane.lScroll = lScroll
    pane.lContent = lContent
    pane.skillPool = {}

    -- Right Detail Pane (remaining ~500px)
    local rightPane = _G.CreateFrame("Frame", nil, pane)
    rightPane:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", 10, 0)
    rightPane:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", 0, 0)
    Theme.StylePanel(rightPane, Theme.Colors.bgPanel, Theme.Colors.border)
    pane.rightPane = rightPane

    -- Detail Hero
    local hero = _G.CreateFrame("Frame", nil, rightPane)
    hero:SetHeight(64)
    hero:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 1, -1)
    hero:SetPoint("TOPRIGHT", rightPane, "TOPRIGHT", -1, -1)
    Theme.StylePanel(hero, Theme.Colors.bgHeader, Theme.Colors.divider, { accentBar = true })
    pane.hero = hero

    local hIcon = Theme.CreateSquareIcon(hero, 40, 132185, Theme.Colors.borderAccent)
    hIcon:SetPoint("LEFT", hero, "LEFT", 12, 0)
    pane.hIcon = hIcon

    local hTitle = Theme.CreateText(hero, 14, Theme.Colors.text, "LEFT")
    hTitle:SetPoint("TOPLEFT", hero, "TOPLEFT", 62, -12)
    hTitle:SetPoint("TOPRIGHT", hero, "TOPRIGHT", -96, -12)
    pane.hTitle = hTitle

    local hSub = Theme.CreateText(hero, 11, Theme.Colors.textSub, "LEFT")
    hSub:SetPoint("BOTTOMLEFT", hero, "BOTTOMLEFT", 62, 12)
    hSub:SetPoint("BOTTOMRIGHT", hero, "BOTTOMRIGHT", -96, 12)
    pane.hSub = hSub

    local markBtn = Theme.CreateButton(hero, 74, 26, "标记已学", "ghost")
    markBtn:SetPoint("RIGHT", hero, "RIGHT", -12, 0)
    pane.markBtn = markBtn

    -- Table Column Header
    local colBar = _G.CreateFrame("Frame", nil, rightPane)
    colBar:SetHeight(24)
    colBar:SetPoint("TOPLEFT", hero, "BOTTOMLEFT", 10, -6)
    colBar:SetPoint("TOPRIGHT", hero, "BOTTOMRIGHT", -10, -6)

    local c1 = Theme.CreateText(colBar, 10, Theme.Colors.textDim, "LEFT")
    c1:SetPoint("LEFT", colBar, "LEFT", 6, 0)
    c1:SetWidth(155)
    c1:SetText("教学野兽")

    local c2 = Theme.CreateText(colBar, 10, Theme.Colors.textDim, "CENTER")
    c2:SetPoint("LEFT", colBar, "LEFT", 164, 0)
    c2:SetWidth(48)
    c2:SetText("等级")

    local c3 = Theme.CreateText(colBar, 10, Theme.Colors.textDim, "CENTER")
    c3:SetPoint("LEFT", colBar, "LEFT", 214, 0)
    c3:SetWidth(38)
    c3:SetText("攻速")

    local c4 = Theme.CreateText(colBar, 10, Theme.Colors.textDim, "LEFT")
    c4:SetPoint("LEFT", colBar, "LEFT", 256, 0)
    c4:SetPoint("RIGHT", colBar, "RIGHT", -60, 0)
    c4:SetText("地图与坐标")
    pane.colBar = colBar

    local div = Theme.CreateDivider(rightPane)
    div:SetPoint("TOPLEFT", colBar, "BOTTOMLEFT", 0, -1)
    div:SetPoint("TOPRIGHT", colBar, "BOTTOMRIGHT", 0, -1)

    local rScroll, rContent = Theme.CreateSmoothScroll(rightPane)
    rScroll:SetPoint("TOPLEFT", colBar, "BOTTOMLEFT", 0, -5)
    rScroll:SetPoint("BOTTOMRIGHT", rightPane, "BOTTOMRIGHT", -8, 8)
    pane.rScroll = rScroll
    pane.rContent = rContent
    pane.beastPool = {}

    local rEmpty = Theme.CreateText(rightPane, 12, Theme.Colors.textDim, "CENTER")
    rEmpty:SetPoint("LEFT", rightPane, "LEFT", 24, 0)
    rEmpty:SetPoint("RIGHT", rightPane, "RIGHT", -24, 0)
    rEmpty:Hide()
    pane.rEmpty = rEmpty

    return pane
end

function MainFrame:RefreshSkillDetail(row)
    local pane = self.panes and self.panes[1]
    if not pane then return end

    hidePool(pane.beastPool)
    if not row then
        pane.hIcon:SetIcon(132185)
        pane.hTitle:SetText("无待学技能")
        pane.hSub:SetText("当前筛选条件下技能已全部掌握")
        pane.markBtn:Hide()
        pane.colBar:Hide()
        pane.rEmpty:SetText("勾选上方「含已学」可浏览全部技能溯源")
        pane.rEmpty:Show()
        pane.rScroll:SetContentHeight(1, true)
        return
    end

    pane.hIcon:SetIcon(row.icon and row.icon > 0 and row.icon or 132185)
    Theme.SetAccentBar(pane.hero, row.known and Theme.Colors.green or Theme.Colors.amber)
    pane.hTitle:SetText(format("%s  %s等级 %d / %d%s", row.zh, Theme.Hex.amber, row.targetRank, row.maxRank, Theme.Hex.endc))
    local countStr = (row.source == "trainer") and "宠物训练师" or format("%d 只教学怪", #(row.beasts or {}))
    pane.hSub:SetText(format("需宠 %d 级  ·  消耗 %d TP  ·  %s", row.petLevel, row.tp, countStr))

    pane.markBtn:Show()
    pane.markBtn.label:SetText(row.known and "已掌握" or "标记已学")
    pane.markBtn:SetActive(row.known)
    pane.markBtn:SetScript("OnClick", function()
        if not row.known then
            DB:MarkSkillLearned(row.skillKey, row.targetRank)
            self:RefreshTabSkills()
        end
    end)

    if row.source == "trainer" then
        pane.colBar:Hide()
        pane.rEmpty:SetText("前往任意主城宠物训练师直接学习")
        pane.rEmpty:Show()
        pane.rScroll:SetContentHeight(1, true)
        return
    end

    local beasts = row.beasts or {}
    if #beasts == 0 then
        pane.colBar:Hide()
        pane.rEmpty:SetText("暂无记录野生来源（施放【野兽知识】可自动采集）")
        pane.rEmpty:Show()
        pane.rScroll:SetContentHeight(1, true)
        return
    end

    pane.colBar:Show()
    pane.rEmpty:Hide()

    local rowH, gap = 36, 3
    for i, b in ipairs(beasts) do
        local item = pane.beastPool[i]
        if not item then
            item = _G.CreateFrame("Frame", nil, pane.rContent)
            item:SetHeight(rowH)
            Theme.StylePanel(item, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)

            local nameFS = Theme.CreateText(item, 11, Theme.Colors.text, "LEFT")
            nameFS:SetPoint("LEFT", item, "LEFT", 8, 0)
            nameFS:SetWidth(154)
            item.nameFS = nameFS

            local lvFS = Theme.CreateText(item, 11, Theme.Colors.textSub, "CENTER")
            lvFS:SetPoint("LEFT", item, "LEFT", 164, 0)
            lvFS:SetWidth(48)
            item.lvFS = lvFS

            local spdFS = Theme.CreateText(item, 11, Theme.Colors.textSub, "CENTER")
            spdFS:SetPoint("LEFT", item, "LEFT", 214, 0)
            spdFS:SetWidth(38)
            item.spdFS = spdFS

            local locFS = Theme.CreateText(item, 11, Theme.Colors.textSub, "LEFT")
            locFS:SetPoint("LEFT", item, "LEFT", 256, 0)
            locFS:SetPoint("RIGHT", item, "RIGHT", -58, 0)
            item.locFS = locFS

            local navBtn = Theme.CreateButton(item, 48, 22, "导航", "jade")
            navBtn:SetPoint("RIGHT", item, "RIGHT", -6, 0)
            item.navBtn = navBtn

            pane.beastPool[i] = item
        end

        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", pane.rContent, "TOPLEFT", 0, -((i - 1) * (rowH + gap)))
        item:SetPoint("TOPRIGHT", pane.rContent, "TOPRIGHT", 0, -((i - 1) * (rowH + gap)))

        local tag = ""
        if b.tooHigh then
            tag = " " .. Theme.Hex.red .. "[超等级]" .. Theme.Hex.endc
        elseif b.rare then
            tag = " " .. Theme.Hex.amber .. "[稀有]" .. Theme.Hex.endc
        elseif b.elite then
            tag = " " .. Theme.Hex.orange .. "[精英]" .. Theme.Hex.endc
        elseif b.instance then
            tag = " " .. Theme.Hex.dim .. "[副本]" .. Theme.Hex.endc
        end
        item.nameFS:SetText(b.zh .. tag)

        local lvTxt = (b.lmin == b.lmax) and tostring(b.lmin) or format("%d-%d", b.lmin, b.lmax)
        item.lvFS:SetText(lvTxt)
        item.lvFS:SetTextColor(Theme.Unpack(b.tooHigh and Theme.Colors.red or Theme.Colors.textSub))

        if b.speed then
            item.spdFS:SetText(format("%.1f", b.speed))
            item.spdFS:SetTextColor(Theme.Unpack(b.speed <= 1.2 and Theme.Colors.amberBright or Theme.Colors.textSub))
        else
            item.spdFS:SetText("--")
            item.spdFS:SetTextColor(Theme.Unpack(Theme.Colors.textDim))
        end

        local coordTxt = (b.x and b.y) and format(" (%.1f, %.1f)", b.x, b.y) or ""
        item.locFS:SetText((b.zoneZh or "未知") .. Theme.Hex.dim .. coordTxt .. Theme.Hex.endc)

        if b.map and b.x and b.y then
            item.navBtn:Show()
            item.navBtn:SetScript("OnClick", function()
                Compat.SetWaypoint(b.map, b.x, b.y, format("%s · %s(%d级)", b.zh, row.zh, row.targetRank))
            end)
        else
            item.navBtn:Hide()
        end

        item:Show()
    end

    pane.rScroll:SetContentHeight(#beasts * (rowH + gap) + 6, true)
end

function MainFrame:RefreshTabSkills()
    local pane = self.panes and self.panes[1]
    if not pane or not ns.SkillTracker then return end

    for k, b in pairs(pane.modeBtns) do
        b:SetActive(k == self.skillMode)
    end
    pane.knownBtn:SetActive(self.showKnownSkills)

    local learned, total = ns.SkillTracker:GetCollectionStats()
    pane.progFS:SetText(format("收集 %d/%d", learned, total))
    pane.progBar:SetProgress(total > 0 and (learned / total) or 0, Theme.Colors.amber)

    local rt = DB.runtime or {}
    local rows = ns.SkillTracker:GetRecommendations({
        mode = self.skillMode,
        familyKey = rt.petFamilyKey,
        includeKnown = self.showKnownSkills,
    })

    -- Pick valid selection
    local selectedRow = nil
    for _, r in ipairs(rows) do
        if r.skillKey == self.selectedSkillKey then
            selectedRow = r
            break
        end
    end
    if not selectedRow and rows[1] then
        selectedRow = rows[1]
        self.selectedSkillKey = selectedRow.skillKey
    end

    hidePool(pane.skillPool)
    local rowH, gap = 46, 4
    for i, r in ipairs(rows) do
        local item = pane.skillPool[i]
        if not item then
            item = _G.CreateFrame("Button", nil, pane.lContent)
            item:SetHeight(rowH)
            Theme.StylePanel(item, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)

            local icon = Theme.CreateSquareIcon(item, 28, 132185)
            icon:SetPoint("LEFT", item, "LEFT", 8, 0)
            item.icon = icon

            local l1 = Theme.CreateText(item, 12, Theme.Colors.text, "LEFT")
            l1:SetPoint("TOPLEFT", item, "TOPLEFT", 44, -7)
            l1:SetPoint("TOPRIGHT", item, "TOPRIGHT", -52, -7)
            item.l1 = l1

            local badge = Theme.CreateBadge(item, "1/8", Theme.Colors.amberSoft, Theme.Colors.amberBright)
            badge:SetPoint("TOPRIGHT", item, "TOPRIGHT", -6, -6)
            item.badge = badge

            local l2 = Theme.CreateText(item, 10, Theme.Colors.textDim, "LEFT")
            l2:SetPoint("BOTTOMLEFT", item, "BOTTOMLEFT", 44, 7)
            l2:SetPoint("BOTTOMRIGHT", item, "BOTTOMRIGHT", -8, 7)
            item.l2 = l2

            pane.skillPool[i] = item
        end

        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", pane.lContent, "TOPLEFT", 0, -((i - 1) * (rowH + gap)))
        item:SetPoint("TOPRIGHT", pane.lContent, "TOPRIGHT", 0, -((i - 1) * (rowH + gap)))

        local isSel = (r.skillKey == self.selectedSkillKey)
        Theme.StylePanel(item, isSel and Theme.Colors.bgActive or Theme.Colors.bgSubCard,
            isSel and Theme.Colors.borderAccent or Theme.Colors.borderSoft,
            { accentBar = isSel, accentColor = r.known and Theme.Colors.green or Theme.Colors.amber })
        if not isSel and item._pbAccent then item._pbAccent:Hide() end

        item.icon:SetIcon(r.icon and r.icon > 0 and r.icon or 132185)
        item.l1:SetText(r.zh)
        if r.known then
            item.badge:SetBadge("已学", Theme.Colors.greenBg, Theme.Colors.green)
        else
            item.badge:SetBadge(format("%d/%d", r.targetRank, r.maxRank), Theme.Colors.amberSoft, Theme.Colors.amberBright)
        end

        local zoneHint = (r.source == "trainer") and "训练师" or (r.bestBeast and r.bestBeast.zoneZh or "待采集")
        item.l2:SetText(format("%d级 · %dTP · %s", r.petLevel, r.tp, zoneHint))

        item:SetScript("OnClick", function()
            self.selectedSkillKey = r.skillKey
            self:RefreshTabSkills()
        end)
        item:Show()
    end

    pane.lScroll:SetContentHeight(#rows * (rowH + gap) + 6, false)
    self:RefreshSkillDetail(selectedRow)
end

-- ---------------------------------------------------------------------------
-- Tab 2: 兽栏加点 (2-Column Split: Stable Cards | TP Planner)
-- ---------------------------------------------------------------------------

function MainFrame:BuildTabStable(parent)
    local pane = _G.CreateFrame("Frame", nil, parent)
    pane:SetAllPoints(parent)

    -- Left Pane: Offline Stable (254px)
    local leftPane = _G.CreateFrame("Frame", nil, pane)
    leftPane:SetWidth(254)
    leftPane:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 0)
    leftPane:SetPoint("BOTTOMLEFT", pane, "BOTTOMLEFT", 0, 0)
    Theme.StylePanel(leftPane, Theme.Colors.bgPanel, Theme.Colors.border)

    local sHeader = _G.CreateFrame("Frame", nil, leftPane)
    sHeader:SetHeight(34)
    sHeader:SetPoint("TOPLEFT", leftPane, "TOPLEFT", 1, -1)
    sHeader:SetPoint("TOPRIGHT", leftPane, "TOPRIGHT", -1, -1)
    Theme.StylePanel(sHeader, Theme.Colors.bgHeader, Theme.Colors.divider, { accentBar = true })

    local sTitle = Theme.CreateText(sHeader, 12, Theme.Colors.text, "LEFT")
    sTitle:SetPoint("LEFT", sHeader, "LEFT", 12, 0)
    sTitle:SetWidth(90)
    sTitle:SetText("离线兽栏")

    local slotBadge = Theme.CreateBadge(sHeader, "空 2/2", Theme.Colors.greenBg, Theme.Colors.green)
    slotBadge:SetPoint("RIGHT", sHeader, "RIGHT", -10, 0)
    pane.slotBadge = slotBadge

    local sScroll, sContent = Theme.CreateSmoothScroll(leftPane)
    sScroll:SetPoint("TOPLEFT", sHeader, "BOTTOMLEFT", 8, -8)
    sScroll:SetPoint("BOTTOMRIGHT", leftPane, "BOTTOMRIGHT", -8, 26)
    pane.sScroll = sScroll
    pane.sContent = sContent
    pane.slotPool = {}

    local sEmpty = Theme.CreateText(leftPane, 11, Theme.Colors.textDim, "CENTER")
    sEmpty:SetPoint("LEFT", leftPane, "LEFT", 18, 0)
    sEmpty:SetPoint("RIGHT", leftPane, "RIGHT", -18, 0)
    sEmpty:SetText("与主城兽栏管理员对话\n即自动同步离线档案")
    pane.sEmpty = sEmpty

    local sFoot = Theme.CreateText(leftPane, 10, Theme.Colors.textDim, "LEFT")
    sFoot:SetPoint("BOTTOMLEFT", leftPane, "BOTTOMLEFT", 10, 7)
    sFoot:SetPoint("BOTTOMRIGHT", leftPane, "BOTTOMRIGHT", -10, 7)
    pane.sFoot = sFoot

    -- Right Pane: TP Budget Planner
    local rightPane = _G.CreateFrame("Frame", nil, pane)
    rightPane:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", 10, 0)
    rightPane:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", 0, 0)
    Theme.StylePanel(rightPane, Theme.Colors.bgPanel, Theme.Colors.border)

    local ctrlBar = _G.CreateFrame("Frame", nil, rightPane)
    ctrlBar:SetHeight(36)
    ctrlBar:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 1, -1)
    ctrlBar:SetPoint("TOPRIGHT", rightPane, "TOPRIGHT", -1, -1)
    Theme.StylePanel(ctrlBar, Theme.Colors.bgHeader, Theme.Colors.divider, { accentBar = true, accentColor = Theme.Colors.jade })

    local famBtn = Theme.CreateButton(ctrlBar, 84, 24, "家族: 豹", "ghost")
    famBtn:SetPoint("LEFT", ctrlBar, "LEFT", 10, 0)
    famBtn:SetScript("OnClick", function()
        local order = ns.Data and ns.Data.FamilyOrder or {}
        if #order > 0 then
            local curIdx = 1
            for idx, k in ipairs(order) do
                if k == self.tpSimFamily then curIdx = idx break end
            end
            self.tpSimFamily = order[(curIdx % #order) + 1]
            self._simFamLocked = true
            self:RefreshTabStable()
        end
    end)
    pane.famBtn = famBtn

    local lvDec = Theme.CreateIconButton(ctrlBar, 22, "minus", Theme.Colors.textSub, "降低等级 (-5)")
    lvDec:SetPoint("LEFT", famBtn, "RIGHT", 10, 0)
    lvDec:SetScript("OnClick", function()
        self.tpSimLevel = max(10, self.tpSimLevel - 5)
        self:RefreshTabStable()
    end)

    local lvFS = Theme.CreateText(ctrlBar, 11, Theme.Colors.text, "CENTER")
    lvFS:SetPoint("LEFT", lvDec, "RIGHT", 2, 0)
    lvFS:SetWidth(42)
    pane.lvFS = lvFS

    local lvInc = Theme.CreateIconButton(ctrlBar, 22, "plus", Theme.Colors.textSub, "提高等级 (+5)")
    lvInc:SetPoint("LEFT", lvFS, "RIGHT", 2, 0)
    lvInc:SetScript("OnClick", function()
        self.tpSimLevel = min(60, self.tpSimLevel + 5)
        self:RefreshTabStable()
    end)

    local loyBtn = Theme.CreateButton(ctrlBar, 60, 24, "忠诚 6", "ghost")
    loyBtn:SetPoint("LEFT", lvInc, "RIGHT", 10, 0)
    loyBtn:SetScript("OnClick", function()
        self.tpSimLoyalty = (self.tpSimLoyalty % 6) + 1
        self:RefreshTabStable()
    end)
    pane.loyBtn = loyBtn

    local clearBtn = Theme.CreateButton(ctrlBar, 48, 24, "清空", "ghost")
    clearBtn:SetPoint("RIGHT", ctrlBar, "RIGHT", -10, 0)
    clearBtn:SetScript("OnClick", function()
        DB.char.tpSimDraft = {}
        self:RefreshTabStable()
    end)

    local syncBtn = Theme.CreateButton(ctrlBar, 52, 24, "同步", "jade")
    syncBtn:SetPoint("RIGHT", clearBtn, "LEFT", -6, 0)
    syncBtn:SetScript("OnClick", function()
        local rt = DB.runtime or {}
        if rt.hasPet then
            self.tpSimLevel = max(1, rt.petLevel or 60)
            self.tpSimLoyalty = max(1, min(6, rt.loyaltyLevel or 6))
            self.tpSimFamily = rt.petFamilyKey or self.tpSimFamily
            self._simFamLocked = false
        end
        self:RefreshTabStable()
    end)

    -- Budget Summary + Progress Bar
    local budgetWrap = _G.CreateFrame("Frame", nil, rightPane)
    budgetWrap:SetHeight(34)
    budgetWrap:SetPoint("TOPLEFT", ctrlBar, "BOTTOMLEFT", 12, -6)
    budgetWrap:SetPoint("TOPRIGHT", ctrlBar, "BOTTOMRIGHT", -12, -6)

    local bLeft = Theme.CreateText(budgetWrap, 11, Theme.Colors.textSub, "LEFT")
    bLeft:SetPoint("TOPLEFT", budgetWrap, "TOPLEFT", 0, -2)
    bLeft:SetWidth(240)
    pane.bLeft = bLeft

    local bRight = Theme.CreateText(budgetWrap, 11, Theme.Colors.green, "RIGHT")
    bRight:SetPoint("TOPRIGHT", budgetWrap, "TOPRIGHT", 0, -2)
    bRight:SetWidth(160)
    pane.bRight = bRight

    local tpBar = Theme.CreateProgressBar(budgetWrap, 480, 6)
    tpBar:SetPoint("BOTTOMLEFT", budgetWrap, "BOTTOMLEFT", 0, 4)
    tpBar:SetPoint("BOTTOMRIGHT", budgetWrap, "BOTTOMRIGHT", 0, 4)
    pane.tpBar = tpBar

    local pScroll, pContent = Theme.CreateSmoothScroll(rightPane)
    pScroll:SetPoint("TOPLEFT", budgetWrap, "BOTTOMLEFT", 0, -6)
    pScroll:SetPoint("BOTTOMRIGHT", rightPane, "BOTTOMRIGHT", -8, 8)
    pane.pScroll = pScroll
    pane.pContent = pContent
    pane.simPool = {}

    return pane
end

function MainFrame:RefreshTabStable()
    local pane = self.panes and self.panes[2]
    if not pane or not ns.StableCache then return end

    -- 1. Left Offline Stable Cards
    local sum = ns.StableCache:GetStableSummary()
    if sum.canParkForTaming then
        pane.slotBadge:SetBadge(format("空 %d/%d", sum.freeSlots, sum.capacity), Theme.Colors.greenBg, Theme.Colors.green)
    else
        pane.slotBadge:SetBadge("已满", Theme.Colors.redBg, Theme.Colors.red)
    end
    pane.sFoot:SetText(sum.updatedAt > 0 and ("同步: " .. Compat.FormatDateTime(sum.updatedAt)) or "尚未同步兽栏")

    hidePool(pane.slotPool)
    local displayPets = sum.pets
    if #displayPets == 0 and DB.char and DB.char.activePet then
        local ap = DB.char.activePet
        local fam = ap.familyKey and ns.Data.Families[ap.familyKey]
        displayPets = { {
            slot = 0, active = true, icon = fam and fam.icon or 132185,
            name = ap.name, familyZh = ap.familyZh, level = ap.level, loyaltyLevel = ap.loyaltyLevel,
        } }
    end

    if #displayPets == 0 then
        pane.sEmpty:Show()
        pane.sScroll:SetContentHeight(1, true)
    else
        pane.sEmpty:Hide()
        local rowH, gap = 54, 5
        for i, p in ipairs(displayPets) do
            local card = pane.slotPool[i]
            if not card then
                card = _G.CreateFrame("Frame", nil, pane.sContent)
                card:SetHeight(rowH)
                Theme.StylePanel(card, Theme.Colors.bgCard, Theme.Colors.borderSoft, { accentBar = true })

                local ic = Theme.CreateSquareIcon(card, 34, 132185)
                ic:SetPoint("LEFT", card, "LEFT", 8, 0)
                card.ic = ic

                local nFS = Theme.CreateText(card, 12, Theme.Colors.text, "LEFT")
                nFS:SetPoint("TOPLEFT", card, "TOPLEFT", 50, -9)
                nFS:SetPoint("TOPRIGHT", card, "TOPRIGHT", -52, -9)
                card.nFS = nFS

                local tag = Theme.CreateBadge(card, "出战", Theme.Colors.jadeBg, Theme.Colors.jade)
                tag:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -8)
                card.tag = tag

                local mFS = Theme.CreateText(card, 10, Theme.Colors.textSub, "LEFT")
                mFS:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 50, 9)
                mFS:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 9)
                card.mFS = mFS

                pane.slotPool[i] = card
            end
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", pane.sContent, "TOPLEFT", 0, -((i - 1) * (rowH + gap)))
            card:SetPoint("TOPRIGHT", pane.sContent, "TOPRIGHT", 0, -((i - 1) * (rowH + gap)))
            Theme.SetAccentBar(card, p.active and Theme.Colors.jade or Theme.Colors.amber)
            card.ic:SetIcon(p.icon or 132185)
            card.nFS:SetText(p.name or "宠物")
            if p.active then
                card.tag:SetBadge("出战", Theme.Colors.jadeBg, Theme.Colors.jade)
            else
                card.tag:SetBadge("槽 " .. tostring(p.slot), Theme.Colors.amberSoft, Theme.Colors.amberBright)
            end
            card.mFS:SetText(format("%s · %d级 · 忠诚%d", p.familyZh or "野兽", p.level or 1, p.loyaltyLevel or 1))
            card:Show()
        end
        pane.sScroll:SetContentHeight(#displayPets * (rowH + gap) + 4, false)
    end

    -- 2. Right TP Simulator
    local rt = DB.runtime or {}
    if rt.petFamilyKey and not self._simFamLocked then
        self.tpSimFamily = rt.petFamilyKey
    end
    local draft = DB.char.tpSimDraft or {}
    DB.char.tpSimDraft = draft

    local fam = ns.Data.Families[self.tpSimFamily]
    local sim = ns.StableCache:SimulateTP(self.tpSimFamily, self.tpSimLevel, self.tpSimLoyalty, draft)

    pane.famBtn.label:SetText("家族: " .. (fam and fam.zh or self.tpSimFamily))
    pane.lvFS:SetText(format("%d级", self.tpSimLevel))
    pane.loyBtn.label:SetText("忠诚 " .. self.tpSimLoyalty)

    pane.bLeft:SetText(format("已分配 %s%d%s / %d TP", Theme.Hex.white, sim.spentTP, Theme.Hex.endc, sim.maxTP))
    if sim.overBudget then
        pane.bRight:SetText(format("超支 %d TP", -sim.remainTP))
        pane.bRight:SetTextColor(Theme.Unpack(Theme.Colors.red))
    else
        pane.bRight:SetText(format("剩余 %d TP", sim.remainTP))
        pane.bRight:SetTextColor(Theme.Unpack(Theme.Colors.green))
    end
    local frac = sim.maxTP > 0 and (sim.spentTP / sim.maxTP) or 0
    pane.tpBar:SetProgress(frac, sim.overBudget and Theme.Colors.red or Theme.Colors.jade)

    local candidates = {}
    local seen = {}
    local function pushSkill(skKey)
        if not seen[skKey] and ns.Data.PetSkills[skKey] then
            seen[skKey] = true
            tinsert(candidates, ns.Data.PetSkills[skKey])
        end
    end
    if fam then
        for _, a in ipairs(fam.abilities) do pushSkill(a) end
    end
    for _, passKey in ipairs({ "Growl", "GreatStamina", "NaturalArmor", "ArcaneResistance", "FireResistance", "FrostResistance", "NatureResistance", "ShadowResistance" }) do
        pushSkill(passKey)
    end

    hidePool(pane.simPool)
    local rowH, gap = 32, 3
    for i, sk in ipairs(candidates) do
        local row = pane.simPool[i]
        if not row then
            row = _G.CreateFrame("Frame", nil, pane.pContent)
            row:SetHeight(rowH)
            Theme.StylePanel(row, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)

            local ic = Theme.CreateSquareIcon(row, 22, 132185)
            ic:SetPoint("LEFT", row, "LEFT", 6, 0)
            row.ic = ic

            local nameFS = Theme.CreateText(row, 11, Theme.Colors.text, "LEFT")
            nameFS:SetPoint("LEFT", row, "LEFT", 36, 0)
            nameFS:SetPoint("RIGHT", row, "RIGHT", -168, 0)
            row.nameFS = nameFS

            local tpFS = Theme.CreateText(row, 10, Theme.Colors.textSub, "RIGHT")
            tpFS:SetPoint("RIGHT", row, "RIGHT", -104, 0)
            tpFS:SetWidth(60)
            row.tpFS = tpFS

            local decBtn = Theme.CreateIconButton(row, 22, "minus", Theme.Colors.textSub)
            decBtn:SetPoint("RIGHT", row, "RIGHT", -76, 0)
            row.decBtn = decBtn

            local rankFS = Theme.CreateText(row, 11, Theme.Colors.amberBright, "CENTER")
            rankFS:SetPoint("RIGHT", row, "RIGHT", -32, 0)
            rankFS:SetWidth(42)
            row.rankFS = rankFS

            local incBtn = Theme.CreateIconButton(row, 22, "plus", Theme.Colors.textSub)
            incBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            row.incBtn = incBtn

            pane.simPool[i] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", pane.pContent, "TOPLEFT", 0, -((i - 1) * (rowH + gap)))
        row:SetPoint("TOPRIGHT", pane.pContent, "TOPRIGHT", 0, -((i - 1) * (rowH + gap)))

        row.ic:SetIcon(sk.icon and sk.icon > 0 and sk.icon or 132185)

        local curRank = draft[sk.key] or 0
        local maxRank = #sk.ranks
        local curTP, curReqLv = 0, 0
        for _, rk in ipairs(sk.ranks) do
            if rk.rank == curRank then curTP, curReqLv = rk.tp, rk.petLevel break end
        end

        local warnStr = (curRank > 0 and curReqLv > self.tpSimLevel)
            and (" " .. Theme.Hex.red .. format("[需%d级]", curReqLv) .. Theme.Hex.endc) or ""
        row.nameFS:SetText(sk.zh .. warnStr)
        row.tpFS:SetText(curRank > 0 and format("%d TP", curTP) or "")
        row.rankFS:SetText(format("%d / %d", curRank, maxRank))
        row.rankFS:SetTextColor(Theme.Unpack(curRank > 0 and Theme.Colors.amberBright or Theme.Colors.textDim))

        row.decBtn:SetScript("OnClick", function()
            local nv = max(0, curRank - 1)
            draft[sk.key] = (nv > 0) and nv or nil
            self:RefreshTabStable()
        end)
        row.incBtn:SetScript("OnClick", function()
            draft[sk.key] = min(maxRank, curRank + 1)
            self:RefreshTabStable()
        end)
        row:Show()
    end

    pane.pScroll:SetContentHeight(#candidates * (rowH + gap) + 6, false)
end

-- ---------------------------------------------------------------------------
-- Tab 3: 家族图鉴 (19-Family Master-Detail Showcase)
-- ---------------------------------------------------------------------------

function MainFrame:BuildTabFamilies(parent)
    local pane = _G.CreateFrame("Frame", nil, parent)
    pane:SetAllPoints(parent)

    -- Filter Bar (28px)
    local bar = _G.CreateFrame("Frame", nil, pane)
    bar:SetHeight(28)
    bar:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", pane, "TOPRIGHT", 0, 0)

    local filters = { "ALL", "输出", "坦克", "团本", "PVP", "无限新增" }
    pane.filterBtns = {}
    local xOff = 0
    for _, flt in ipairs(filters) do
        local label = (flt == "ALL") and "全部 19" or flt
        local w = (flt == "ALL" or flt == "无限新增") and 72 or 56
        local b = Theme.CreateButton(bar, w, 24, label, "ghost")
        b:SetPoint("LEFT", bar, "LEFT", xOff, 0)
        b:SetScript("OnClick", function()
            self.familyFilter = flt
            self:RefreshTabFamilies()
        end)
        pane.filterBtns[flt] = b
        xOff = xOff + w + 5
    end

    -- Left Roster (224px)
    local leftPane = _G.CreateFrame("Frame", nil, pane)
    leftPane:SetWidth(224)
    leftPane:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
    leftPane:SetPoint("BOTTOMLEFT", pane, "BOTTOMLEFT", 0, 0)
    Theme.StylePanel(leftPane, Theme.Colors.bgPanel, Theme.Colors.border)

    local lScroll, lContent = Theme.CreateSmoothScroll(leftPane)
    lScroll:SetPoint("TOPLEFT", leftPane, "TOPLEFT", 6, -6)
    lScroll:SetPoint("BOTTOMRIGHT", leftPane, "BOTTOMRIGHT", -6, 6)
    pane.lScroll = lScroll
    pane.lContent = lContent
    pane.rosterPool = {}

    -- Right Showcase Panel (~562px)
    local rightPane = _G.CreateFrame("Frame", nil, pane)
    rightPane:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", 10, 0)
    rightPane:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", 0, 0)
    Theme.StylePanel(rightPane, Theme.Colors.bgPanel, Theme.Colors.border)

    -- Hero
    local hero = _G.CreateFrame("Frame", nil, rightPane)
    hero:SetHeight(66)
    hero:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 1, -1)
    hero:SetPoint("TOPRIGHT", rightPane, "TOPRIGHT", -1, -1)
    Theme.StylePanel(hero, Theme.Colors.bgHeader, Theme.Colors.divider, { accentBar = true })
    pane.hero = hero

    local hIcon = Theme.CreateSquareIcon(hero, 44, 132185, Theme.Colors.borderAccent)
    hIcon:SetPoint("LEFT", hero, "LEFT", 12, 0)
    pane.hIcon = hIcon

    local hTitle = Theme.CreateText(hero, 15, Theme.Colors.amberBright, "LEFT")
    hTitle:SetPoint("TOPLEFT", hero, "TOPLEFT", 66, -12)
    hTitle:SetPoint("TOPRIGHT", hero, "TOPRIGHT", -12, -12)
    pane.hTitle = hTitle

    local hRoles = Theme.CreateText(hero, 11, Theme.Colors.textSub, "LEFT")
    hRoles:SetPoint("BOTTOMLEFT", hero, "BOTTOMLEFT", 66, 12)
    hRoles:SetPoint("BOTTOMRIGHT", hero, "BOTTOMRIGHT", -12, 12)
    pane.hRoles = hRoles

    -- 3 Stat Modifier Tiles (Damage, Armor, Health)
    local statRow = _G.CreateFrame("Frame", nil, rightPane)
    statRow:SetHeight(58)
    statRow:SetPoint("TOPLEFT", hero, "BOTTOMLEFT", 12, -10)
    statRow:SetPoint("TOPRIGHT", hero, "BOTTOMRIGHT", -12, -10)

    pane.statTiles = {}
    local statLabels = { "伤害修正", "护甲修正", "生命修正" }
    for idx = 1, 3 do
        local tile = Theme.CreateStatTile(statRow, statLabels[idx])
        tile:SetSize(172, 58)
        tile:SetPoint("LEFT", statRow, "LEFT", (idx - 1) * 182, 0)
        local barObj = Theme.CreateProgressBar(tile, 152, 4)
        barObj:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 10, 8)
        barObj:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -10, 8)
        tile.bar = barObj
        tile.subFS:Hide()
        pane.statTiles[idx] = tile
    end

    -- Diets & Skills Chips Card
    local chipCard = _G.CreateFrame("Frame", nil, rightPane)
    chipCard:SetHeight(66)
    chipCard:SetPoint("TOPLEFT", statRow, "BOTTOMLEFT", 0, -10)
    chipCard:SetPoint("TOPRIGHT", statRow, "BOTTOMRIGHT", 0, -10)
    Theme.StylePanel(chipCard, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)

    local dietLbl = Theme.CreateText(chipCard, 10, Theme.Colors.textDim, "LEFT")
    dietLbl:SetPoint("TOPLEFT", chipCard, "TOPLEFT", 10, -10)
    dietLbl:SetWidth(54)
    dietLbl:SetText("宠物食性")
    pane.dietChips = {}

    local skillLbl = Theme.CreateText(chipCard, 10, Theme.Colors.textDim, "LEFT")
    skillLbl:SetPoint("TOPLEFT", chipCard, "TOPLEFT", 10, -39)
    skillLbl:SetWidth(54)
    skillLbl:SetText("主动技能")
    pane.skillChips = {}
    pane.chipCard = chipCard

    -- Raid Synergy Callout
    local noteCard = _G.CreateFrame("Frame", nil, rightPane)
    noteCard:SetHeight(48)
    noteCard:SetPoint("TOPLEFT", chipCard, "BOTTOMLEFT", 0, -8)
    noteCard:SetPoint("TOPRIGHT", chipCard, "BOTTOMRIGHT", 0, -8)
    Theme.StylePanel(noteCard, Theme.Colors.bgSubCard, Theme.Colors.borderSoft, { accentBar = true, accentColor = Theme.Colors.jade })

    local noteFS = Theme.CreateText(noteCard, 11, Theme.Colors.textSub, "LEFT")
    noteFS:SetPoint("TOPLEFT", noteCard, "TOPLEFT", 10, -8)
    noteFS:SetPoint("BOTTOMRIGHT", noteCard, "BOTTOMRIGHT", -10, 6)
    noteFS:SetJustifyV("TOP")
    pane.noteFS = noteFS

    -- Notable Wild Beasts of this Family
    local nbHead = Theme.CreateText(rightPane, 11, Theme.Colors.amber, "LEFT")
    nbHead:SetPoint("TOPLEFT", noteCard, "BOTTOMLEFT", 2, -10)
    nbHead:SetPoint("TOPRIGHT", noteCard, "BOTTOMRIGHT", -2, -10)
    nbHead:SetText("代表极速 / 稀有野生个体")

    pane.notablePool = {}
    for idx = 1, 3 do
        local row = _G.CreateFrame("Frame", nil, rightPane)
        row:SetHeight(32)
        row:SetPoint("TOPLEFT", nbHead, "BOTTOMLEFT", -2, -6 - ((idx - 1) * 36))
        row:SetPoint("TOPRIGHT", nbHead, "BOTTOMRIGHT", 2, -6 - ((idx - 1) * 36))
        Theme.StylePanel(row, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)

        local nFS = Theme.CreateText(row, 11, Theme.Colors.text, "LEFT")
        nFS:SetPoint("LEFT", row, "LEFT", 8, 0)
        nFS:SetWidth(160)
        row.nFS = nFS

        local sFS = Theme.CreateText(row, 11, Theme.Colors.amberBright, "CENTER")
        sFS:SetPoint("LEFT", row, "LEFT", 172, 0)
        sFS:SetWidth(58)
        row.sFS = sFS

        local zFS = Theme.CreateText(row, 11, Theme.Colors.textSub, "LEFT")
        zFS:SetPoint("LEFT", row, "LEFT", 234, 0)
        zFS:SetPoint("RIGHT", row, "RIGHT", -58, 0)
        row.zFS = zFS

        local nav = Theme.CreateButton(row, 48, 22, "导航", "jade")
        nav:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.nav = nav

        row:Hide()
        pane.notablePool[idx] = row
    end

    return pane
end

function MainFrame:RefreshFamilyDetail(f)
    local pane = self.panes and self.panes[3]
    if not pane or not f then return end

    local isActive = (DB.runtime and DB.runtime.petFamilyKey == f.key)
    Theme.SetAccentBar(pane.hero, isActive and Theme.Colors.jade or Theme.Colors.amber)
    pane.hIcon:SetIcon(f.icon and f.icon > 0 and f.icon or 132185)

    local activeTag = isActive and ("  " .. Theme.Hex.jade .. "[当前出战]" .. Theme.Hex.endc) or ""
    pane.hTitle:SetText(format("%s  %s%s%s%s", f.zh, Theme.Hex.dim, f.en, Theme.Hex.endc, activeTag))
    pane.hRoles:SetText("定位: " .. table.concat(f.roles or {}, " · "))

    local mods = { f.dmgMod or 0, f.armorMod or 0, f.hpMod or 0 }
    for idx = 1, 3 do
        local tile = pane.statTiles[idx]
        local txt, col = signedPctText(mods[idx])
        tile.valFS:SetText(txt)
        tile.valFS:SetTextColor(Theme.Unpack(col))
        local frac = max(0.08, min(1.0, (mods[idx] + 15) / 30))
        tile.bar:SetProgress(frac, col)
    end

    -- Diet pills
    hidePool(pane.dietChips)
    local FoodTypes = ns.Data and ns.Data.FoodTypes or {}
    local shownDiet = {}
    local dx = 70
    local dIdx = 0
    for fid = 1, 8 do
        if Compat.BitHas(f.foodMask, fid - 1) and not (fid == 7 and shownDiet[1]) and not (fid == 8 and shownDiet[2]) then
            local ft = FoodTypes[fid]
            if ft then
                shownDiet[fid] = true
                dIdx = dIdx + 1
                local chip = pane.dietChips[dIdx]
                if not chip then
                    chip = Theme.CreateBadge(pane.chipCard, ft.zh, Theme.Colors.bgCard, Theme.Colors.text)
                    pane.dietChips[dIdx] = chip
                end
                chip:ClearAllPoints()
                chip:SetPoint("TOPLEFT", pane.chipCard, "TOPLEFT", dx, -8)
                chip:SetBadge(ft.zh, Theme.Colors.bgCard, Theme.Colors.text)
                chip:Show()
                dx = dx + chip:GetWidth() + 6
            end
        end
    end

    -- Active skill pills (each family has only 3-5!)
    hidePool(pane.skillChips)
    local PetSkills = ns.Data and ns.Data.PetSkills or {}
    local sx = 70
    for i, ak in ipairs(f.abilities or {}) do
        local sk = PetSkills[ak]
        local label = sk and sk.zh or ak
        local isSig = (ak == f.signature)
        local chip = pane.skillChips[i]
        if not chip then
            chip = Theme.CreateBadge(pane.chipCard, label, Theme.Colors.amberSoft, Theme.Colors.amberBright)
            pane.skillChips[i] = chip
        end
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", pane.chipCard, "TOPLEFT", sx, -37)
        if isSig then
            chip:SetBadge(label, Theme.Colors.amberSoft, Theme.Colors.amberBright)
        else
            chip:SetBadge(label, Theme.Colors.bgCard, Theme.Colors.textSub)
        end
        chip:Show()
        sx = sx + chip:GetWidth() + 6
    end

    pane.noteFS:SetText(f.note or "")

    -- Notable wild beasts
    local beasts = getNotableFamilyBeasts(f.key, 3)
    for idx = 1, 3 do
        local row = pane.notablePool[idx]
        local b = beasts[idx]
        if b then
            local rTag = b.rare and (" " .. Theme.Hex.amber .. "[稀有]" .. Theme.Hex.endc) or ""
            row.nFS:SetText(b.zh .. rTag)
            row.sFS:SetText(format("攻速 %.1f", b.spd))
            row.sFS:SetTextColor(Theme.Unpack(b.spd <= 1.2 and Theme.Colors.amberBright or Theme.Colors.textSub))
            local lvStr = (b.lmin == b.lmax) and format("%d级", b.lmin) or format("%d-%d级", b.lmin, b.lmax)
            row.zFS:SetText(format("%s · %s (%.1f, %.1f)", lvStr, b.z or "", b.x, b.y))
            row.nav:SetScript("OnClick", function()
                Compat.SetWaypoint(b.map, b.x, b.y, format("%s · %s (攻速%.1f)", b.zh, f.zh, b.spd))
            end)
            row:Show()
        else
            row:Hide()
        end
    end
end

function MainFrame:RefreshTabFamilies()
    local pane = self.panes and self.panes[3]
    if not pane then return end

    for k, b in pairs(pane.filterBtns) do
        b:SetActive(k == self.familyFilter)
    end

    local Families = ns.Data.Families or {}
    local FamilyOrder = ns.Data.FamilyOrder or {}
    local list = {}
    for _, fk in ipairs(FamilyOrder) do
        local f = Families[fk]
        if f then
            local ok = (self.familyFilter == "ALL")
            if not ok then
                for _, r in ipairs(f.roles or {}) do
                    if r == self.familyFilter then ok = true break end
                end
            end
            if ok then tinsert(list, f) end
        end
    end

    local selectedFam = nil
    for _, f in ipairs(list) do
        if f.key == self.selectedFamilyKey then selectedFam = f break end
    end
    if not selectedFam and list[1] then
        selectedFam = list[1]
        self.selectedFamilyKey = selectedFam.key
    end

    hidePool(pane.rosterPool)
    local rowH, gap = 36, 3
    for i, f in ipairs(list) do
        local row = pane.rosterPool[i]
        if not row then
            row = _G.CreateFrame("Button", nil, pane.lContent)
            row:SetHeight(rowH)
            Theme.StylePanel(row, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)

            local ic = Theme.CreateSquareIcon(row, 24, 132185)
            ic:SetPoint("LEFT", row, "LEFT", 6, 0)
            row.ic = ic

            local nFS = Theme.CreateText(row, 11, Theme.Colors.text, "LEFT")
            nFS:SetPoint("LEFT", row, "LEFT", 36, 0)
            nFS:SetWidth(76)
            row.nFS = nFS

            local rFS = Theme.CreateText(row, 10, Theme.Colors.textDim, "LEFT")
            rFS:SetPoint("LEFT", row, "LEFT", 112, 0)
            rFS:SetWidth(46)
            row.rFS = rFS

            local dFS = Theme.CreateText(row, 11, Theme.Colors.textSub, "RIGHT")
            dFS:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            dFS:SetWidth(42)
            row.dFS = dFS

            pane.rosterPool[i] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", pane.lContent, "TOPLEFT", 0, -((i - 1) * (rowH + gap)))
        row:SetPoint("TOPRIGHT", pane.lContent, "TOPRIGHT", 0, -((i - 1) * (rowH + gap)))

        local isSel = (f.key == self.selectedFamilyKey)
        Theme.StylePanel(row, isSel and Theme.Colors.bgActive or Theme.Colors.bgSubCard,
            isSel and Theme.Colors.borderAccent or Theme.Colors.borderSoft,
            { accentBar = isSel, accentColor = Theme.Colors.amber })
        if not isSel and row._pbAccent then row._pbAccent:Hide() end

        row.ic:SetIcon(f.icon and f.icon > 0 and f.icon or 132185)
        row.nFS:SetText(f.zh)
        row.rFS:SetText(f.roles and f.roles[1] or "")
        local dTxt, dCol = signedPctText(f.dmgMod)
        row.dFS:SetText(dTxt)
        row.dFS:SetTextColor(Theme.Unpack(dCol))

        row:SetScript("OnClick", function()
            self.selectedFamilyKey = f.key
            self:RefreshTabFamilies()
        end)
        row:Show()
    end

    pane.lScroll:SetContentHeight(#list * (rowH + gap) + 6, false)
    self:RefreshFamilyDetail(selectedFam)
end

-- ---------------------------------------------------------------------------
-- Tab 4: 属性与宏 (KPI Stat Grid + 8 Clean Macro Cards, Zero Settings Bloat)
-- ---------------------------------------------------------------------------

function MainFrame:BuildTabScalingAndMacros(parent)
    local pane = _G.CreateFrame("Frame", nil, parent)
    pane:SetAllPoints(parent)

    -- Left Pane: KPI Scaling Dashboard (314px)
    local leftPane = _G.CreateFrame("Frame", nil, pane)
    leftPane:SetWidth(314)
    leftPane:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 0)
    leftPane:SetPoint("BOTTOMLEFT", pane, "BOTTOMLEFT", 0, 0)
    Theme.StylePanel(leftPane, Theme.Colors.bgPanel, Theme.Colors.border)

    local lHead = _G.CreateFrame("Frame", nil, leftPane)
    lHead:SetHeight(34)
    lHead:SetPoint("TOPLEFT", leftPane, "TOPLEFT", 1, -1)
    lHead:SetPoint("TOPRIGHT", leftPane, "TOPRIGHT", -1, -1)
    Theme.StylePanel(lHead, Theme.Colors.bgHeader, Theme.Colors.divider, { accentBar = true, accentColor = Theme.Colors.jade })

    local lTitle = Theme.CreateText(lHead, 12, Theme.Colors.text, "LEFT")
    lTitle:SetPoint("LEFT", lHead, "LEFT", 12, 0)
    lTitle:SetWidth(150)
    lTitle:SetText("属性继承 · 415429")

    local multBadge = Theme.CreateBadge(lHead, "乘区 125%", Theme.Colors.greenBg, Theme.Colors.green)
    multBadge:SetPoint("RIGHT", lHead, "RIGHT", -10, 0)
    pane.multBadge = multBadge

    -- 2 x 3 KPI Grid (tile = 141 x 68, gap = 8)
    local grid = _G.CreateFrame("Frame", nil, leftPane)
    grid:SetHeight(220)
    grid:SetPoint("TOPLEFT", lHead, "BOTTOMLEFT", 12, -10)
    grid:SetPoint("TOPRIGHT", lHead, "BOTTOMRIGHT", -12, -10)

    local tileDefs = {
        { key = "health", label = "生命继承" },
        { key = "armor",  label = "护甲继承" },
        { key = "ap",     label = "攻强继承" },
        { key = "crit",   label = "暴击继承" },
        { key = "hit",    label = "物理命中" },
        { key = "exp",    label = "精准继承" },
    }
    pane.kpi = {}
    for i, def in ipairs(tileDefs) do
        local col = (i - 1) % 2
        local row = floor((i - 1) / 2)
        local tile = Theme.CreateStatTile(grid, def.label)
        tile:SetSize(141, 68)
        tile:SetPoint("TOPLEFT", grid, "TOPLEFT", col * 149, -(row * 76))
        pane.kpi[def.key] = tile
    end

    -- Hit Cap Progress Card
    local capCard = _G.CreateFrame("Frame", nil, leftPane)
    capCard:SetHeight(98)
    capCard:SetPoint("TOPLEFT", grid, "BOTTOMLEFT", 0, -10)
    capCard:SetPoint("TOPRIGHT", grid, "BOTTOMRIGHT", 0, -10)
    Theme.StylePanel(capCard, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)

    local pLbl = Theme.CreateText(capCard, 10, Theme.Colors.textSub, "LEFT")
    pLbl:SetPoint("TOPLEFT", capCard, "TOPLEFT", 10, -10)
    pLbl:SetPoint("TOPRIGHT", capCard, "TOPRIGHT", -10, -10)
    pane.pHitLbl = pLbl

    local pBar = Theme.CreateProgressBar(capCard, 270, 6)
    pBar:SetPoint("TOPLEFT", capCard, "TOPLEFT", 10, -26)
    pBar:SetPoint("TOPRIGHT", capCard, "TOPRIGHT", -10, -26)
    pane.pHitBar = pBar

    local sLbl = Theme.CreateText(capCard, 10, Theme.Colors.textSub, "LEFT")
    sLbl:SetPoint("TOPLEFT", capCard, "TOPLEFT", 10, -48)
    sLbl:SetPoint("TOPRIGHT", capCard, "TOPRIGHT", -10, -48)
    pane.sHitLbl = sLbl

    local sBar = Theme.CreateProgressBar(capCard, 270, 6)
    sBar:SetPoint("TOPLEFT", capCard, "TOPLEFT", 10, -64)
    sBar:SetPoint("TOPRIGHT", capCard, "TOPRIGHT", -10, -64)
    pane.sHitBar = sBar

    local footNote = Theme.CreateText(leftPane, 10, Theme.Colors.textDim, "LEFT")
    footNote:SetPoint("TOPLEFT", capCard, "BOTTOMLEFT", 2, -10)
    footNote:SetPoint("TOPRIGHT", capCard, "BOTTOMRIGHT", -2, -10)
    footNote:SetText("召唤快照 · 行动 2s ICD 刷新\n仅豹科保留攻速被动（总伤归一化，高攻速利好狂乱）")

    -- Right Pane: 8 Clean Hunter Pet Macros
    local rightPane = _G.CreateFrame("Frame", nil, pane)
    rightPane:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", 10, 0)
    rightPane:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", 0, 0)
    Theme.StylePanel(rightPane, Theme.Colors.bgPanel, Theme.Colors.border)

    local rHead = _G.CreateFrame("Frame", nil, rightPane)
    rHead:SetHeight(34)
    rHead:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 1, -1)
    rHead:SetPoint("TOPRIGHT", rightPane, "TOPRIGHT", -1, -1)
    Theme.StylePanel(rHead, Theme.Colors.bgHeader, Theme.Colors.divider, { accentBar = true })

    local rTitle = Theme.CreateText(rHead, 12, Theme.Colors.text, "LEFT")
    rTitle:SetPoint("LEFT", rHead, "LEFT", 12, 0)
    rTitle:SetWidth(160)
    rTitle:SetText("猎人宠物合规宏")

    local rHint = Theme.CreateText(rHead, 10, Theme.Colors.textDim, "RIGHT")
    rHint:SetPoint("RIGHT", rHead, "RIGHT", -12, 0)
    rHint:SetWidth(160)
    rHint:SetText("悬停预览 · 脱战一键写入")

    local mScroll, mContent = Theme.CreateSmoothScroll(rightPane)
    mScroll:SetPoint("TOPLEFT", rHead, "BOTTOMLEFT", 8, -8)
    mScroll:SetPoint("BOTTOMRIGHT", rightPane, "BOTTOMRIGHT", -8, 8)
    pane.mScroll = mScroll
    pane.mContent = mContent
    pane.macroPool = {}

    return pane
end

function MainFrame:RefreshTabScalingAndMacros()
    local pane = self.panes and self.panes[4]
    if not pane then return end

    if ns.ScalingCalc then
        local s = ns.ScalingCalc:GetLiveSnapshot()
        pane.multBadge:SetBadge(format("%s · %.0f%%", s.familyZh, s.effectiveDmgMult * 100),
            Theme.Colors.greenBg, Theme.Colors.green)

        pane.kpi.health.valFS:SetText("+" .. tostring(s.inherited.health))
        pane.kpi.health.valFS:SetTextColor(Theme.Unpack(Theme.Colors.green))
        pane.kpi.health.subFS:SetText(format("2x 耐力 %d", s.owner.stamina))

        pane.kpi.armor.valFS:SetText("+" .. tostring(s.inherited.armor))
        pane.kpi.armor.valFS:SetTextColor(Theme.Unpack(Theme.Colors.text))
        pane.kpi.armor.subFS:SetText(format("30%% 护甲 %d", s.owner.armor))

        pane.kpi.ap.valFS:SetText(format("+%.1f", s.inherited.attackPower))
        pane.kpi.ap.valFS:SetTextColor(Theme.Unpack(Theme.Colors.amberBright))
        pane.kpi.ap.subFS:SetText(format("10%% 攻强 %d", s.owner.maxAP))

        pane.kpi.crit.valFS:SetText(format("%.2f%%", s.inherited.crit))
        pane.kpi.crit.valFS:SetTextColor(Theme.Unpack(Theme.Colors.amberBright))
        pane.kpi.crit.subFS:SetText("取近/远较高项")

        pane.kpi.hit.valFS:SetText(format("%.1f%%", s.inherited.physHit))
        pane.kpi.hit.valFS:SetTextColor(Theme.Unpack(s.caps.physHitCapped and Theme.Colors.green or Theme.Colors.orange))
        pane.kpi.hit.subFS:SetText(s.caps.physHitCapped and "8% 团本满命" or format("距 8%% 差 %.1f%%", s.caps.physHitGap))

        pane.kpi.exp.valFS:SetText(format("%.2f%%", s.inherited.expertise))
        pane.kpi.exp.valFS:SetTextColor(Theme.Unpack(Theme.Colors.jade))
        pane.kpi.exp.subFS:SetText("100% 同步主人")

        pane.pHitLbl:SetText(format("物理命中进度  %.1f%% / 8.0%%", s.inherited.physHit))
        pane.pHitBar:SetProgress(s.inherited.physHit / 8.0, s.caps.physHitCapped and Theme.Colors.green or Theme.Colors.amber)

        pane.sHitLbl:SetText(format("法术吐息命中 (x17/8)  %.1f%% / 16.0%%", s.inherited.spellHit))
        pane.sHitBar:SetProgress(s.inherited.spellHit / 16.0, s.caps.spellHitCapped and Theme.Colors.green or Theme.Colors.jade)
    end

    local presets = ns.MacroPresets and ns.MacroPresets:GetPresets() or {}
    hidePool(pane.macroPool)
    local cardH, gap = 50, 5
    for i, m in ipairs(presets) do
        local card = pane.macroPool[i]
        if not card then
            card = _G.CreateFrame("Frame", nil, pane.mContent)
            card:SetHeight(cardH)
            Theme.StylePanel(card, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)

            local ic = Theme.CreateSquareIcon(card, 30, 132185)
            ic:SetPoint("LEFT", card, "LEFT", 8, 0)
            card.ic = ic

            local l1 = Theme.CreateText(card, 12, Theme.Colors.text, "LEFT")
            l1:SetPoint("TOPLEFT", card, "TOPLEFT", 46, -8)
            l1:SetPoint("TOPRIGHT", card, "TOPRIGHT", -74, -8)
            card.l1 = l1

            local l2 = Theme.CreateText(card, 10, Theme.Colors.textDim, "LEFT")
            l2:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 46, 8)
            l2:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -74, 8)
            card.l2 = l2

            local btn = Theme.CreatePrimaryButton(card, 56, 24, "写入", "amber")
            btn:SetPoint("RIGHT", card, "RIGHT", -8, 0)
            card.btn = btn

            card:EnableMouse(true)
            pane.macroPool[i] = card
        end

        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", pane.mContent, "TOPLEFT", 0, -((i - 1) * (cardH + gap)))
        card:SetPoint("TOPRIGHT", pane.mContent, "TOPRIGHT", 0, -((i - 1) * (cardH + gap)))

        card.ic:SetIcon(m.icon or 132185)
        card.l1:SetText(m.title)
        card.l2:SetText(m.desc)
        card.btn:SetScript("OnClick", function()
            local ok, msg = ns.MacroPresets:InstallMacro(m)
            if not ok and msg then Safe.Print(msg) end
        end)
        card:SetScript("OnEnter", function(selfC)
            Theme.StylePanel(selfC, Theme.Colors.bgHover, Theme.Colors.borderAccent)
            if not _G.GameTooltip then return end
            _G.GameTooltip:SetOwner(selfC, "ANCHOR_LEFT")
            _G.GameTooltip:AddLine(m.name, 0.88, 0.56, 0.27)
            _G.GameTooltip:AddLine(m.body, 0.86, 0.90, 0.88, true)
            _G.GameTooltip:Show()
        end)
        card:SetScript("OnLeave", function(selfC)
            Theme.StylePanel(selfC, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)
            if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
        end)
        card:Show()
    end

    pane.mScroll:SetContentHeight(#presets * (cardH + gap) + 6, false)
end

-- ---------------------------------------------------------------------------
-- Floating Settings Popover (Clean On-Demand Drawer, Zero Page Clutter)
-- ---------------------------------------------------------------------------

function MainFrame:BuildSettingsPopover(parent)
    local pop = _G.CreateFrame("Frame", "PetBuddySettingsPopover", parent)
    pop:SetSize(256, 262)
    pop:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -10, -48)
    pop:SetFrameLevel((parent:GetFrameLevel() or 10) + 20)
    Theme.StylePanel(pop, Theme.Colors.bgHeader, Theme.Colors.borderAccent, { topSheen = true })

    local title = Theme.CreateText(pop, 12, Theme.Colors.amberBright, "LEFT")
    title:SetPoint("TOPLEFT", pop, "TOPLEFT", 12, -10)
    title:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -12, -10)
    title:SetText("偏好设置")

    local div = Theme.CreateDivider(pop)
    div:SetPoint("TOPLEFT", pop, "TOPLEFT", 10, -28)
    div:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -10, -28)

    local items = {
        { key = "showDock",           label = "显示 PetDock 随行条" },
        { key = "lockDock",           label = "锁定随行条位置" },
        { key = "hideDockInCombat",   label = "战斗中隐藏随行条" },
        { key = "protectBuffFood",    label = "保护增益烹饪不被误喂" },
        { key = "preferConjuredFood", label = "优先消耗法师魔法食物" },
        { key = "warnGrowlInInstance",label = "副本低吼开启警示" },
        { key = "enhanceTooltip",     label = "野兽鼠标提示与自采集" },
    }
    pop.switches = {}
    for i, it in ipairs(items) do
        local sw = Theme.CreateSwitchRow(pop, it.label, function()
            DB.settings[it.key] = not DB.settings[it.key]
            DB:Fire("SETTINGS_CHANGED")
            if ns.GuardWatcher then ns.GuardWatcher:Refresh() end
            self:RefreshSettingsPopover()
        end)
        sw:SetPoint("TOPLEFT", pop, "TOPLEFT", 8, -34 - ((i - 1) * 27))
        sw:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -8, -34 - ((i - 1) * 27))
        sw._key = it.key
        pop.switches[i] = sw
    end

    local resetBtn = Theme.CreateButton(pop, 236, 24, "重置窗口与随行条位置", "ghost")
    resetBtn:SetPoint("BOTTOM", pop, "BOTTOM", 0, 10)
    resetBtn:SetScript("OnClick", function()
        DB:ResetPositions()
        pop:Hide()
    end)

    pop:Hide()
    self.settingsPop = pop
    return pop
end

function MainFrame:RefreshSettingsPopover()
    if not self.settingsPop then return end
    for _, sw in ipairs(self.settingsPop.switches) do
        sw:SetChecked(DB.settings[sw._key] == true)
    end
end

-- ---------------------------------------------------------------------------
-- Unified Chrome, Header Tabs & Lifecycle
-- ---------------------------------------------------------------------------

function MainFrame:RefreshHeaderState()
    if not self.frame then return end
    local rt = DB.runtime or {}
    if rt.hasPet then
        local txt = format("%s · %s%d", rt.petName ~= "" and rt.petName or "宠物", rt.petFamilyZh or "", rt.petLevel or 0)
        self.petBadge:SetBadge(txt, Theme.Colors.jadeBg, Theme.Colors.jade)
    else
        self.petBadge:SetBadge("未出战", Theme.Colors.bgCard, Theme.Colors.textDim)
    end

    local dockOn = DB.settings and DB.settings.showDock == true
    self.dockBtn:SetActive(dockOn)
end

function MainFrame:SelectTab(tabID)
    if Safe.InCombat() then
        Safe.Print("战斗中无法切换 PetBuddy 标签页，请脱战后再操作。")
        return
    end
    self.activeTab = tabID
    if self.settingsPop then self.settingsPop:Hide() end

    for id, tab in pairs(self.tabBtns) do
        local active = (id == tabID)
        tab._active = active
        if active then
            tab._underline:Show()
            tab.label:SetTextColor(Theme.Unpack(Theme.Colors.amberBright))
        else
            tab._underline:Hide()
            tab.label:SetTextColor(Theme.Unpack(Theme.Colors.textSub))
        end
    end
    for id, pane in pairs(self.panes) do
        if id == tabID then pane:Show() else pane:Hide() end
    end
    self:RefreshActiveTab()
end

function MainFrame:RefreshActiveTab()
    if not self.frame or not self.frame:IsShown() then return end
    self:RefreshHeaderState()
    if self.activeTab == 1 then
        self:RefreshTabSkills()
    elseif self.activeTab == 2 then
        self:RefreshTabStable()
    elseif self.activeTab == 3 then
        self:RefreshTabFamilies()
    elseif self.activeTab == 4 then
        self:RefreshTabScalingAndMacros()
    end
end

function MainFrame:ApplyPosition()
    if not self.frame or Safe.InCombat() then return end
    local pos = DB.settings and DB.settings.mainPos
    self.frame:ClearAllPoints()
    if pos then
        self.frame:SetPoint(pos.point or "CENTER", _G.UIParent, pos.relPoint or "CENTER", pos.x or 0, pos.y or 40)
    else
        self.frame:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 40)
    end
end

function MainFrame:Init()
    if self.frame or type(_G.CreateFrame) ~= "function" then
        return self.frame
    end

    local f = _G.CreateFrame("Frame", "PetBuddyMainFrame", _G.UIParent)
    f:SetSize(820, 520)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    Theme.StylePanel(f, Theme.Colors.bg, Theme.Colors.borderAccent, { topSheen = true })

    f:SetScript("OnDragStart", function(selfF)
        if not Safe.InCombat() then
            selfF:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(selfF)
        if not Safe.InCombat() then
            selfF:StopMovingOrSizing()
            saveMainPosition(selfF)
        end
    end)

    -- CRITICAL (WoW 12.x / Forever 16001):
    -- Intentionally DO NOT insert PetBuddyMainFrame into global UISpecialFrames!
    -- Mutating Blizzard's global UISpecialFrames table can taint CloseSpecialWindows()
    -- and trigger ADDON_ACTION_FORBIDDEN. Close via the header button, minimap icon, or /pb.

    -- Unified 44px Top Header (Brand + Integrated Underline Tabs + Minimal Utility Icons)
    local header = _G.CreateFrame("Frame", nil, f)
    header:SetHeight(44)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    Theme.StylePanel(header, Theme.Colors.bgHeader, Theme.Colors.divider, { accentBar = true })

    local emblem = Theme.CreateSquareIcon(header, 24, 132185, Theme.Colors.borderAccent)
    emblem:SetPoint("LEFT", header, "LEFT", 12, 0)

    local brand = Theme.CreateText(header, 14, Theme.Colors.amberBright, "LEFT")
    brand:SetPoint("LEFT", emblem, "RIGHT", 8, 0)
    brand:SetWidth(68)
    brand:SetText("PetBuddy")

    local petBadge = Theme.CreateBadge(header, "未出战", Theme.Colors.bgCard, Theme.Colors.textDim)
    petBadge:SetPoint("LEFT", brand, "RIGHT", 4, 0)
    self.petBadge = petBadge

    -- Integrated Underline Tabs (clean & modern)
    self.tabBtns = {}
    local tabStartX = 264
    for i, t in ipairs(TABS) do
        local tb = _G.CreateFrame("Button", nil, header)
        tb:SetSize(88, 42)
        tb:SetPoint("LEFT", header, "LEFT", tabStartX + ((i - 1) * 92), 0)

        local lbl = Theme.CreateText(tb, 12, Theme.Colors.textSub, "CENTER")
        lbl:SetPoint("LEFT", tb, "LEFT", 2, 0)
        lbl:SetPoint("RIGHT", tb, "RIGHT", -2, 0)
        lbl:SetText(t.label)
        tb.label = lbl

        local uline = tb:CreateTexture(nil, "OVERLAY")
        uline:SetTexture(Theme.WHITE)
        uline:SetHeight(2)
        uline:SetPoint("BOTTOMLEFT", tb, "BOTTOMLEFT", 10, 0)
        uline:SetPoint("BOTTOMRIGHT", tb, "BOTTOMRIGHT", -10, 0)
        uline:SetVertexColor(Theme.Unpack(Theme.Colors.amber))
        uline:Hide()
        tb._underline = uline

        tb:SetScript("OnEnter", function(s)
            if not s._active then s.label:SetTextColor(Theme.Unpack(Theme.Colors.text)) end
        end)
        tb:SetScript("OnLeave", function(s)
            if not s._active then s.label:SetTextColor(Theme.Unpack(Theme.Colors.textSub)) end
        end)
        tb:SetScript("OnClick", function() self:SelectTab(t.id) end)
        self.tabBtns[t.id] = tb
    end

    -- Minimal Right Toolbar (Dock pill + Settings icon + Vector Close)
    local closeBtn = Theme.CreateIconButton(header, 24, "close", Theme.Colors.textSub, "关闭 (/pb 可重新打开)")
    closeBtn:SetPoint("RIGHT", header, "RIGHT", -10, 0)
    closeBtn:SetScript("OnClick", function()
        if Safe.InCombat() then
            Safe.Print("战斗中无法关闭面板，请脱战后再操作。")
            return
        end
        f:Hide()
    end)

    local cfgBtn = Theme.CreateIconButton(header, 24, "sliders", Theme.Colors.textSub, "偏好设置")
    cfgBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    cfgBtn:SetScript("OnClick", function()
        if Safe.InCombat() then
            Safe.Print("战斗中无法打开偏好设置，请脱战后再操作。")
            return
        end
        if self.settingsPop:IsShown() then
            self.settingsPop:Hide()
        else
            self:RefreshSettingsPopover()
            self.settingsPop:Show()
        end
    end)

    local dockBtn = Theme.CreateButton(header, 56, 24, "随行条", "ghost")
    dockBtn:SetPoint("RIGHT", cfgBtn, "LEFT", -6, 0)
    dockBtn:SetScript("OnClick", function()
        if Safe.InCombat() then
            Safe.Print("战斗中无法切换随行条显隐，请脱战后再操作。")
            return
        end
        DB.settings.showDock = not DB.settings.showDock
        DB:Fire("SETTINGS_CHANGED")
        self:RefreshHeaderState()
    end)
    self.dockBtn = dockBtn

    -- Body Container (796 x 454)
    local body = _G.CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 11, -10)
    body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 12)

    self.panes = {
        [1] = self:BuildTabSkills(body),
        [2] = self:BuildTabStable(body),
        [3] = self:BuildTabFamilies(body),
        [4] = self:BuildTabScalingAndMacros(body),
    }

    self:BuildSettingsPopover(f)
    self.frame = f
    self:ApplyPosition()
    self:SelectTab(1)
    f:Hide()

    DB:On("STATUS_UPDATED", function() self:RefreshActiveTab() end)
    DB:On("SKILLS_UPDATED", function() self:RefreshActiveTab() end)
    DB:On("STABLE_UPDATED", function() self:RefreshActiveTab() end)
    DB:On("DISCOVERY_UPDATED", function() self:RefreshActiveTab() end)
    DB:On("SETTINGS_CHANGED", function() self:RefreshHeaderState() end)
    DB:On("LAYOUT_RESET", function() self:ApplyPosition() end)

    return f
end

function MainFrame:Toggle()
    if Safe.InCombat() then
        Safe.Print("战斗中无法开关 PetBuddy 面板，请脱战后再操作。")
        return
    end
    if not self.frame then self:Init() end
    if not self.frame then return end
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        self.frame:Show()
        self:RefreshActiveTab()
    end
end
