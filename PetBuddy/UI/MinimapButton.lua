-- PetBuddy UI/MinimapButton.lua
-- Adaptive outer-rim minimap button (supports modern 12.x large circular minimap,
-- classic minimap, square minimaps, AND Shift+Drag free placement outside the minimap)
-- + modern 16001 AddonCompartment entry.

local _, ns = ...
local Safe = ns.Safe
local DB = ns.DB

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local cos = math.cos
local sin = math.sin
local rad = math.rad
local deg = math.deg
local atan2 = math.atan2
local max = math.max
local min = math.min
local format = string.format

MinimapButton.ICON_TEXTURE = 132185 -- Official Cat Pet Family IconFileID
MinimapButton.RIM_OFFSET = 10        -- Sits cleanly outside the modern 12.x gold border
MinimapButton.button = nil

local function isSquareMinimap()
    if type(_G.GetMinimapShape) == "function" then
        local ok, shape = pcall(_G.GetMinimapShape)
        shape = ok and Safe.String(shape)
        if shape and shape:upper() == "SQUARE" then
            return true
        end
    end
    return false
end

function MinimapButton:GetOrbitOffset(angleDeg)
    local mm = _G.Minimap
    local w = (mm and type(mm.GetWidth) == "function" and Safe.Number(Safe.Call(mm.GetWidth, mm))) or 198
    local h = (mm and type(mm.GetHeight) == "function" and Safe.Number(Safe.Call(mm.GetHeight, mm))) or w
    if w < 100 then w = 140 end
    if h < 100 then h = w end

    local rx = (w * 0.5) + self.RIM_OFFSET
    local ry = (h * 0.5) + self.RIM_OFFSET
    local r = rad(angleDeg)
    local c, s = cos(r), sin(r)

    if isSquareMinimap() then
        local diagX = rx * 1.41421356
        local diagY = ry * 1.41421356
        local x = max(-rx, min(rx, c * diagX))
        local y = max(-ry, min(ry, s * diagY))
        return x, y
    end
    return c * rx, s * ry
end

function MinimapButton:Init()
    if self.button or type(_G.CreateFrame) ~= "function" then
        return self.button
    end
    local parent = _G.Minimap or _G.UIParent
    local btn = _G.CreateFrame("Button", "PetBuddyMinimapButton", parent)
    btn:SetSize(30, 30)
    btn:SetFrameStrata("MEDIUM")
    if btn.SetFrameLevel then
        btn:SetFrameLevel(8)
    end
    if btn.SetClampedToScreen then
        btn:SetClampedToScreen(true)
    end
    if btn.SetMovable then
        btn:SetMovable(true)
    end
    if btn.RegisterForClicks then
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    if btn.RegisterForDrag then
        btn:RegisterForDrag("LeftButton")
    end

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(btn)
    if bg.SetTexture then
        bg:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    end
    if bg.SetVertexColor then
        bg:SetVertexColor(0.09, 0.078, 0.071, 0.96)
    end

    local ring = btn:CreateTexture(nil, "BORDER")
    ring:SetAllPoints(btn)
    if ring.SetTexture then
        ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    end
    if ring.SetTexCoord then
        ring:SetTexCoord(0.05, 0.60, 0.05, 0.60)
    end
    if ring.SetVertexColor then
        ring:SetVertexColor(0.878, 0.557, 0.271, 1.0)
    end

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 5, -5)
    icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -5, 5)
    if icon.SetTexture then
        icon:SetTexture(self.ICON_TEXTURE)
    end
    if icon.SetTexCoord then
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end

    btn:SetScript("OnClick", function(_, mouseBtn)
        if mouseBtn == "RightButton" then
            if Safe.InCombat() then
                Safe.Print("战斗中无法切换随行条显隐，请脱战后再操作。")
                return
            end
            DB.settings.showDock = not DB.settings.showDock
            DB:Fire("SETTINGS_CHANGED")
        elseif ns.ToggleMainUI then
            ns:ToggleMainUI()
        end
    end)

    btn:SetScript("OnDragStart", function(selfBtn)
        if Safe.InCombat() then return end
        local shiftHeld = type(_G.IsShiftKeyDown) == "function" and Safe.Boolean(Safe.Call(_G.IsShiftKeyDown), false)
        if shiftHeld then
            -- Shift + Left Drag: freely drag icon anywhere outside the minimap
            selfBtn._freeDrag = true
            selfBtn._dragging = false
            selfBtn:StartMoving()
            return
        end

        -- Normal Left Drag: orbit cleanly around the outer rim of the minimap
        DB.settings.minimapFreePos = nil
        selfBtn._freeDrag = false
        selfBtn._dragging = true
        selfBtn:SetScript("OnUpdate", function()
            if not selfBtn._dragging or not _G.Minimap or type(_G.GetCursorPosition) ~= "function" then
                return
            end
            local cx, cy = _G.GetCursorPosition()
            local scale = (type(_G.Minimap.GetEffectiveScale) == "function" and _G.Minimap:GetEffectiveScale()) or 1
            local mx, my = 0, 0
            if type(_G.Minimap.GetCenter) == "function" then
                mx, my = _G.Minimap:GetCenter()
            end
            if mx and my then
                DB.settings.minimapAngle = deg(atan2((cy / scale) - my, (cx / scale) - mx))
                self:UpdatePosition()
            end
        end)
    end)

    btn:SetScript("OnDragStop", function(selfBtn)
        if selfBtn._freeDrag then
            selfBtn._freeDrag = false
            selfBtn:StopMovingOrSizing()
            local ok, p, _, rp, x, y = pcall(selfBtn.GetPoint, selfBtn, 1)
            if ok and p then
                DB.settings.minimapFreePos = {
                    point = Safe.String(p, "TOPRIGHT"),
                    relPoint = Safe.String(rp, "TOPRIGHT"),
                    x = Safe.Number(x, -210) or -210,
                    y = Safe.Number(y, -180) or -180,
                }
            end
            return
        end
        selfBtn._dragging = false
        selfBtn:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnEnter", function(selfBtn)
        self:ShowTooltip(selfBtn)
    end)
    btn:SetScript("OnLeave", function()
        if _G.GameTooltip and _G.GameTooltip.Hide then
            _G.GameTooltip:Hide()
        end
    end)

    self.button = btn
    self:UpdatePosition()
    self:ApplyVisibility()

    -- Re-seat cleanly if Minimap resizes after initial layout (e.g. Edit Mode / UI scale)
    if _G.Minimap and type(_G.Minimap.HookScript) == "function" then
        pcall(_G.Minimap.HookScript, _G.Minimap, "OnSizeChanged", function()
            if not (DB.settings and DB.settings.minimapFreePos) then
                self:UpdatePosition()
            end
        end)
    end

    DB:On("SETTINGS_CHANGED", function()
        self:ApplyVisibility()
    end)
    DB:On("LAYOUT_RESET", function()
        self:UpdatePosition()
    end)

    return btn
end

function MinimapButton:UpdatePosition()
    if not self.button then
        return
    end
    local free = DB.settings and DB.settings.minimapFreePos
    self.button:ClearAllPoints()
    if free and type(free) == "table" then
        self.button:SetPoint(free.point or "TOPRIGHT", _G.UIParent, free.relPoint or "TOPRIGHT", free.x or -210, free.y or -180)
        return
    end
    local angle = Safe.Number(DB.settings and DB.settings.minimapAngle, 225) or 225
    local x, y = self:GetOrbitOffset(angle)
    self.button:SetPoint("CENTER", _G.Minimap or _G.UIParent, "CENTER", x, y)
end

function MinimapButton:ApplyVisibility()
    if not self.button then
        return
    end
    if DB.settings and DB.settings.showMinimapButton then
        self.button:Show()
    else
        self.button:Hide()
    end
end

function MinimapButton:ShowTooltip(owner)
    local tip = _G.GameTooltip
    if not tip or type(tip.SetOwner) ~= "function" then
        return
    end
    tip:SetOwner(owner, "ANCHOR_LEFT")
    tip:AddLine("PetBuddy · 猎宠管家", 0.88, 0.56, 0.27)

    local rt = DB.runtime or {}
    if rt.hasPet then
        tip:AddDoubleLine("当前出战", format("%s (%s · %d级)", rt.petName or "", rt.petFamilyZh or "", rt.petLevel or 0),
            0.72, 0.67, 0.63, 0.96, 0.94, 0.91)
        tip:AddDoubleLine("安全余粮", format("%d 份", rt.totalFoodCount or 0),
            0.72, 0.67, 0.63, (rt.totalFoodCount or 0) > 0 and 0.35 or 0.91, (rt.totalFoodCount or 0) > 0 and 0.79 or 0.39, (rt.totalFoodCount or 0) > 0 and 0.56 or 0.36)
    else
        tip:AddDoubleLine("当前出战", "未召唤宠物", 0.72, 0.67, 0.63, 0.95, 0.71, 0.33)
    end

    if ns.SkillTracker then
        local learned, total = ns.SkillTracker:GetCollectionStats()
        tip:AddDoubleLine("野外技能收集", format("%d / %d 阶", learned, total), 0.72, 0.67, 0.63, 0.26, 0.83, 0.77)
    end

    tip:AddLine(" ")
    tip:AddLine("左键：打开 / 隐藏工作台", 0.70, 0.72, 0.78)
    tip:AddLine("右键：显示 / 隐藏随行条", 0.70, 0.72, 0.78)
    tip:AddLine("拖动：沿小地图外圈移动", 0.60, 0.62, 0.68)
    tip:AddLine("Shift + 拖动：自由拖到屏幕任意位置", 0.60, 0.62, 0.68)
    tip:Show()
end

-- Modern 16001 AddonCompartment global handler
_G.PetBuddy_OnAddonCompartmentClick = function(_, buttonName)
    if buttonName == "RightButton" then
        if Safe.InCombat() then
            Safe.Print("战斗中无法切换随行条显隐，请脱战后再操作。")
            return
        end
        if DB.settings then
            DB.settings.showDock = not DB.settings.showDock
            DB:Fire("SETTINGS_CHANGED")
        end
    elseif ns.ToggleMainUI then
        ns:ToggleMainUI()
    end
end
