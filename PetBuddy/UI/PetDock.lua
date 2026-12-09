-- PetBuddy UI/PetDock.lua
-- Sleek, minimal floating hunter companion bar (268 x 46):
--   * Left 34x34 bevel-framed SecureActionButton quick-feed slot (combat-safe)
--   * Crisp 2-line pet telemetry (happiness tag, pet name, loyalty, TP, Growl pill)
--   * Minimal vector menu icon button on the right to open Workbench
--   * Contextual hairline Guard Alert pill docked cleanly above ONLY when triggered

local _, ns = ...
local Safe = ns.Safe
local DB = ns.DB
local Theme = ns.Theme

local PetDock = {}
ns.PetDock = PetDock

local format = string.format

PetDock.frame = nil
PetDock.feedBtn = nil

local function savePosition(frame)
    if not frame or not DB.settings then return end
    local ok, p, _, rp, x, y = pcall(frame.GetPoint, frame, 1)
    if ok and p then
        DB.settings.dockPos = {
            point = Safe.String(p, "BOTTOMRIGHT"),
            relPoint = Safe.String(rp, "BOTTOMRIGHT"),
            x = Safe.Number(x, -20) or -20,
            y = Safe.Number(y, 110) or 110,
        }
    end
end

function PetDock:ApplyPosition()
    if not self.frame or Safe.InCombat() then return end
    local pos = DB.settings and DB.settings.dockPos
    self.frame:ClearAllPoints()
    if pos then
        self.frame:SetPoint(pos.point or "BOTTOMRIGHT", _G.UIParent, pos.relPoint or "BOTTOMRIGHT", pos.x or -20, pos.y or 110)
    else
        self.frame:SetPoint("BOTTOMRIGHT", _G.UIParent, "BOTTOMRIGHT", -20, 110)
    end
    local scale = Safe.Number(DB.settings and DB.settings.dockScale, 1.0) or 1.0
    if scale < 0.7 then scale = 0.7 end
    if scale > 1.4 then scale = 1.4 end
    pcall(self.frame.SetScale, self.frame, scale)
end

function PetDock:BindFeedMacro()
    if not self.feedBtn then return end
    if Safe.InCombat() then
        DB.runtime.dirtyFeedBind = true
        return
    end
    DB.runtime.dirtyFeedBind = false
    local best = DB.runtime and DB.runtime.bestFood
    if best and ns.FoodAdvisor then
        local macro = ns.FoodAdvisor:BuildFeedMacro(best.itemID)
        pcall(self.feedBtn.SetAttribute, self.feedBtn, "type1", "macro")
        pcall(self.feedBtn.SetAttribute, self.feedBtn, "macrotext1", macro)
    else
        pcall(self.feedBtn.SetAttribute, self.feedBtn, "type1", nil)
        pcall(self.feedBtn.SetAttribute, self.feedBtn, "macrotext1", "")
    end
end

function PetDock:Init()
    if self.frame or type(_G.CreateFrame) ~= "function" then
        return self.frame
    end

    local f = _G.CreateFrame("Frame", "PetBuddyDockFrame", _G.UIParent)
    f:SetSize(280, 46)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")

    Theme.StylePanel(f, Theme.Colors.bg, Theme.Colors.borderAccent, { topSheen = true, accentBar = true })

    f:SetScript("OnDragStart", function(selfF)
        if not (DB.settings and DB.settings.lockDock) and not Safe.InCombat() then
            selfF:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(selfF)
        selfF:StopMovingOrSizing()
        savePosition(selfF)
    end)

    -- 1. Quick-Feed SecureActionButton (34x34)
    local feedBtn = _G.CreateFrame("Button", "PetBuddyFeedButton", f, "SecureActionButtonTemplate")
    feedBtn:SetSize(34, 34)
    feedBtn:SetPoint("LEFT", f, "LEFT", 8, 0)
    if feedBtn.RegisterForClicks then
        feedBtn:RegisterForClicks("AnyUp", "AnyDown")
    end
    Theme.StylePanel(feedBtn, Theme.Colors.bgInset, Theme.Colors.borderAccent)

    local feedIcon = feedBtn:CreateTexture(nil, "ARTWORK")
    feedIcon:SetPoint("TOPLEFT", feedBtn, "TOPLEFT", 2, -2)
    feedIcon:SetPoint("BOTTOMRIGHT", feedBtn, "BOTTOMRIGHT", -2, 2)
    feedIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    feedIcon:SetTexture(132165)
    feedBtn.icon = feedIcon

    local countBg = feedBtn:CreateTexture(nil, "OVERLAY", nil, 1)
    countBg:SetTexture(Theme.WHITE)
    countBg:SetVertexColor(0.05, 0.04, 0.04, 0.78)
    countBg:SetPoint("BOTTOMLEFT", feedBtn, "BOTTOMLEFT", 2, 2)
    countBg:SetPoint("BOTTOMRIGHT", feedBtn, "BOTTOMRIGHT", -2, 2)
    countBg:SetHeight(12)

    local countText = Theme.CreateText(feedBtn, 10, Theme.Colors.text, "RIGHT")
    countText:SetPoint("BOTTOMLEFT", feedBtn, "BOTTOMLEFT", 2, 2)
    countText:SetPoint("BOTTOMRIGHT", feedBtn, "BOTTOMRIGHT", -3, 2)
    feedBtn.countText = countText

    feedBtn:SetScript("OnEnter", function(btn)
        local tip = _G.GameTooltip
        if not tip or type(tip.SetOwner) ~= "function" then return end
        tip:SetOwner(btn, "ANCHOR_TOP")
        tip:AddLine("一键喂食", 0.88, 0.56, 0.27)
        local rt = DB.runtime or {}
        if rt.bestFood then
            local b = rt.bestFood
            tip:AddDoubleLine(b.name, format("+%d 快乐/跳", b.tickGain), 0.96, 0.94, 0.91, 0.35, 0.79, 0.56)
            tip:AddDoubleLine("可用余粮", format("%d 份", rt.totalFoodCount or 0), 0.69, 0.64, 0.60, 0.95, 0.85, 0.55)
        else
            tip:AddLine("暂无匹配食性的普通食物", 0.91, 0.39, 0.36)
        end
        local prot = rt.protectedFoods and #rt.protectedFoods or 0
        if prot > 0 then
            tip:AddDoubleLine("已保护增益烹饪", format("%d 种", prot), 0.69, 0.64, 0.60, 0.26, 0.83, 0.77)
        end
        tip:Show()
    end)
    feedBtn:SetScript("OnLeave", function()
        if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
    end)

    -- 2. Pet status text
    local titleFS = Theme.CreateText(f, 12, Theme.Colors.text, "LEFT")
    titleFS:SetPoint("TOPLEFT", f, "TOPLEFT", 50, -7)
    titleFS:SetPoint("TOPRIGHT", f, "TOPRIGHT", -60, -7)
    f.titleFS = titleFS

    local subFS = Theme.CreateText(f, 10, Theme.Colors.textSub, "LEFT")
    subFS:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 50, 7)
    subFS:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -60, 7)
    f.subFS = subFS

    -- 3. Minimal right vector buttons: Close Dock + Open Workbench
    local closeBtn = Theme.CreateIconButton(f, 22, "close", Theme.Colors.textDim, "隐藏随行条 (/pb dock 可重开)")
    closeBtn:SetPoint("RIGHT", f, "RIGHT", -7, 0)
    closeBtn:SetScript("OnClick", function()
        if Safe.InCombat() then
            Safe.Print("战斗中无法隐藏随行条，请脱战后再关闭。")
            return
        end
        DB.settings.showDock = false
        DB:Fire("SETTINGS_CHANGED")
    end)
    f.closeBtn = closeBtn

    local openBtn = Theme.CreateIconButton(f, 22, "bars", Theme.Colors.textSub, "打开 PetBuddy 工作台")
    openBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    openBtn:SetScript("OnClick", function()
        if ns.ToggleMainUI then ns:ToggleMainUI() end
    end)
    f.openBtn = openBtn

    -- 4. Contextual Guard Alert Pill (only visible on active high/warn alert)
    local alertBtn = _G.CreateFrame("Button", "PetBuddyAlertBanner", f)
    alertBtn:SetHeight(22)
    alertBtn:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 3)
    alertBtn:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", 0, 3)
    Theme.StylePanel(alertBtn, Theme.Colors.redBg, Theme.Colors.red, { accentBar = true, accentColor = Theme.Colors.red })

    local alertFS = Theme.CreateText(alertBtn, 10, Theme.Colors.text, "LEFT")
    alertFS:SetPoint("LEFT", alertBtn, "LEFT", 8, 0)
    alertFS:SetPoint("RIGHT", alertBtn, "RIGHT", -8, 0)
    alertBtn.textFS = alertFS
    alertBtn:Hide()

    alertBtn:SetScript("OnClick", function()
        local top = DB.runtime and DB.runtime.alerts and DB.runtime.alerts[1]
        if top and top.action == "DISABLE_GROWL" and ns.GuardWatcher then
            ns.GuardWatcher:DisableGrowlOutOfCombat()
        elseif ns.ToggleMainUI then
            ns:ToggleMainUI()
        end
    end)

    self.frame = f
    self.feedBtn = feedBtn
    self.alertBtn = alertBtn

    self:ApplyPosition()
    self:Refresh()

    DB:On("STATUS_UPDATED", function() self:Refresh() end)
    DB:On("FOOD_UPDATED", function()
        self:BindFeedMacro()
        self:Refresh()
    end)
    DB:On("COMBAT_ENDED", function()
        if DB.runtime and DB.runtime.dirtyFeedBind then self:BindFeedMacro() end
        self:Refresh()
    end)
    DB:On("SETTINGS_CHANGED", function()
        self:ApplyPosition()
        self:Refresh()
    end)
    DB:On("LAYOUT_RESET", function() self:ApplyPosition() end)

    return f
end

function PetDock:Refresh()
    if not self.frame then return end
    local settings = DB.settings or {}
    local rt = DB.runtime or {}

    if not settings.showDock or (settings.hideDockInCombat and rt.inCombat) then
        if not Safe.InCombat() then self.frame:Hide() end
        return
    else
        if not Safe.InCombat() then self.frame:Show() end
    end

    local accent = Theme.Colors.green
    if not rt.hasPet then
        accent = Theme.Colors.amber
    elseif rt.petDead or rt.happiness == 1 then
        accent = Theme.Colors.red
    elseif rt.happiness == 2 then
        accent = Theme.Colors.orange
    end
    Theme.SetAccentBar(self.frame, accent)

    if not rt.hasPet then
        self.frame.titleFS:SetText(Theme.Hex.amber .. "未出战宠物" .. Theme.Hex.endc)
        self.frame.subFS:SetText("召唤宠物后自动激活智能喂食")
    else
        local hapTag
        if rt.petDead then
            hapTag = Theme.Hex.red .. "阵亡" .. Theme.Hex.endc
        elseif rt.happiness == 3 then
            hapTag = Theme.Hex.green .. "125%" .. Theme.Hex.endc
        elseif rt.happiness == 2 then
            hapTag = Theme.Hex.orange .. "100%" .. Theme.Hex.endc
        elseif rt.happiness == 1 then
            hapTag = Theme.Hex.red .. "75%" .. Theme.Hex.endc
        else
            hapTag = Theme.Hex.sub .. "--" .. Theme.Hex.endc
        end
        local nameTxt = rt.petName ~= "" and rt.petName or (rt.petFamilyZh ~= "" and rt.petFamilyZh or "宠物")
        self.frame.titleFS:SetText(format("%s  %s%s %d%s  %s", nameTxt, Theme.Hex.dim, rt.petFamilyZh or "", rt.petLevel or 0, Theme.Hex.endc, hapTag))
        local growlTxt = rt.growlAutoOn and (Theme.Hex.amber .. "低吼开" .. Theme.Hex.endc) or (Theme.Hex.dim .. "低吼关" .. Theme.Hex.endc)
        self.frame.subFS:SetText(format("忠诚 %d  ·  余点 %d  ·  %s", rt.loyaltyLevel or 1, rt.tpAvail or 0, growlTxt))
    end

    local best = rt.bestFood
    if best then
        if type(self.feedBtn.icon.SetTexture) == "function" then
            self.feedBtn.icon:SetTexture(best.icon or 132165)
        end
        self.feedBtn.countText:SetText(tostring(rt.totalFoodCount or 0))
        self.feedBtn.countText:SetTextColor(Theme.Unpack((rt.totalFoodCount or 0) < (settings.lowFoodThreshold or 5) and Theme.Colors.red or Theme.Colors.text))
    else
        if type(self.feedBtn.icon.SetTexture) == "function" then
            self.feedBtn.icon:SetTexture(132165)
        end
        self.feedBtn.countText:SetText("0")
        self.feedBtn.countText:SetTextColor(Theme.Unpack(Theme.Colors.red))
    end

    local topAlert = rt.alerts and rt.alerts[1]
    if topAlert then
        local isHigh = (topAlert.severity == "high")
        Theme.StylePanel(self.alertBtn, isHigh and Theme.Colors.redBg or Theme.Colors.orangeBg,
            isHigh and Theme.Colors.red or Theme.Colors.orange,
            { accentBar = true, accentColor = isHigh and Theme.Colors.red or Theme.Colors.orange })
        local hint = (topAlert.action == "DISABLE_GROWL") and " · 点击关闭" or ""
        local extra = (#rt.alerts > 1) and format(" (+%d)", #rt.alerts - 1) or ""
        self.alertBtn.textFS:SetText(topAlert.text .. hint .. extra)
        self.alertBtn:Show()
    else
        self.alertBtn:Hide()
    end

    self:BindFeedMacro()
end
