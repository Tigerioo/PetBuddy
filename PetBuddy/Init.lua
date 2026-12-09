-- PetBuddy Init.lua
-- Addon bootstrapper, Hunter-only fast-exit guard, 16001 taint-free slash registration,
-- ADDON_ACTION_FORBIDDEN / ADDON_ACTION_BLOCKED diagnostics, and /pb commands.

local ADDON_NAME, ns = ...
local Safe = ns.Safe
local Compat = ns.Compat
local DB = ns.DB

ns.VERSION = "0.1.0"

-- Bindings.xml localized labels (addon-owned globals)
_G.BINDING_HEADER_PETBUDDY = "PetBuddy · 猎宠管家"
_G["BINDING_NAME_CLICK PetBuddyFeedButton:LeftButton"] = "智能一键喂食宠物"
_G.BINDING_NAME_PETBUDDY_TOGGLE_MAIN = "打开 / 隐藏 PetBuddy 工坊面板"

function ns:ToggleMainUI()
    if Safe.InCombat() then
        Safe.Print("战斗中无法开关或切换 PetBuddy 面板，请脱战后再操作。")
        return
    end
    if ns.MainFrame then
        ns.MainFrame:Toggle()
    end
end

local eventFrame = nil
local initializedHunter = false

local function handleDiagnosticEvent(event, addonArg, funcArg)
    local addon = Safe.String(addonArg, "")
    local func = Safe.String(funcArg, "")
    if addon == ADDON_NAME or addon == "PetBuddy" then
        local entry = DB and DB:RecordDiagnostic(event, addon, func)
        Safe.Print(string.format("诊断捕获 %s: %s（输入 /pb diag 查看堆栈）", event, entry and entry.func or func))
    end
end

local function onHunterEvent(_, event, arg1, arg2)
    if event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
        handleDiagnosticEvent(event, arg1, arg2)
        return
    end

    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        if ns.GuardWatcher then ns.GuardWatcher:Refresh() end
        if ns.SkillTracker then ns.SkillTracker:ScanActivePetSpells() end
        if event == "PLAYER_ENTERING_WORLD" and ns.MinimapButton and not Safe.InCombat() then
            ns.MinimapButton:UpdatePosition()
        end
    elseif event == "UNIT_PET" then
        if Safe.String(arg1) == "player" then
            if ns.GuardWatcher then ns.GuardWatcher:Refresh() end
            if ns.SkillTracker then ns.SkillTracker:ScanActivePetSpells() end
        end
    elseif event == "PET_BAR_UPDATE" or event == "UNIT_HAPPINESS" or event == "UNIT_LEVEL" or event == "UNIT_STATS" or event == "PLAYER_EQUIPMENT_CHANGED" then
        if ns.GuardWatcher then ns.GuardWatcher:Refresh() end
    elseif event == "BAG_UPDATE_DELAYED" or event == "BAG_UPDATE" then
        if ns.FoodAdvisor then ns.FoodAdvisor:Refresh() end
        if ns.GuardWatcher then
            ns.GuardWatcher:EvaluateAlerts()
            DB:Fire("STATUS_UPDATED")
        end
    elseif event == "CRAFT_SHOW" or event == "CRAFT_UPDATE" then
        if ns.SkillTracker then ns.SkillTracker:ScanBeastTraining() end
    elseif event == "PET_STABLE_SHOW" or event == "PET_STABLE_UPDATE" or event == "PET_STABLE_CLOSED" then
        if ns.StableCache then ns.StableCache:SnapshotStable() end
    elseif event == "CHAT_MSG_SYSTEM" then
        if ns.SkillTracker then ns.SkillTracker:OnSystemMessage(arg1) end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if DB.runtime then DB.runtime.inCombat = true end
        DB:Fire("STATUS_UPDATED")
    elseif event == "PLAYER_REGEN_ENABLED" then
        if DB.runtime then DB.runtime.inCombat = false end
        DB:Fire("COMBAT_ENDED")
        if ns.GuardWatcher then ns.GuardWatcher:Refresh() end
    end
end

local function activateHunterRuntime()
    if initializedHunter then
        return
    end
    initializedHunter = true

    if ns.TooltipScanner then ns.TooltipScanner:Init() end
    if ns.PetDock then ns.PetDock:Init() end
    if ns.MainFrame then ns.MainFrame:Init() end
    if ns.MinimapButton then ns.MinimapButton:Init() end

    local events = {
        "PLAYER_ENTERING_WORLD",
        "ZONE_CHANGED_NEW_AREA",
        "UNIT_PET",
        "PET_BAR_UPDATE",
        "UNIT_HAPPINESS",
        "UNIT_LEVEL",
        "UNIT_STATS",
        "PLAYER_EQUIPMENT_CHANGED",
        "BAG_UPDATE_DELAYED",
        "CRAFT_SHOW",
        "CRAFT_UPDATE",
        "PET_STABLE_SHOW",
        "PET_STABLE_UPDATE",
        "PET_STABLE_CLOSED",
        "CHAT_MSG_SYSTEM",
        "PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED",
        "ADDON_ACTION_FORBIDDEN",
        "ADDON_ACTION_BLOCKED",
    }
    for _, ev in ipairs(events) do
        pcall(eventFrame.RegisterEvent, eventFrame, ev)
    end
    eventFrame:SetScript("OnEvent", onHunterEvent)

    if ns.GuardWatcher then ns.GuardWatcher:Refresh() end
    if ns.SkillTracker then ns.SkillTracker:ScanActivePetSpells() end
end

local function printDiagnostics(sub)
    if sub == "clear" then
        DB:ClearDiagnostics()
        Safe.Print("已清空诊断记录。")
        return
    end
    local list = (DB.account and DB.account.diagnostics) or {}
    if #list == 0 then
        Safe.Print("诊断记录：目前无任何 ADDON_ACTION_FORBIDDEN / BLOCKED 记录。")
        return
    end
    Safe.Print(string.format("最近 %d 条 PetBuddy 拦截/阻塞诊断记录（/pb diag clear 清空）：", #list))
    local startIdx = math.max(1, #list - 4)
    for i = startIdx, #list do
        local e = list[i]
        Safe.Print(string.format("  [%s] %s -> %s", Compat.FormatDateTime(e.ts), e.event or "?", e.func or "?"))
        if e.stack and e.stack ~= "" then
            Safe.Print("    " .. e.stack:sub(1, 220))
        end
    end
end

function ns:HandleSlashCommand(raw)
    local cmd = Compat.Trim(raw):lower()
    if cmd == "" or cmd == "open" or cmd == "toggle" then
        if Safe.InCombat() then
            Safe.Print("战斗中无法打开 PetBuddy 面板，请脱战后再操作。")
            return
        end
        if not Safe.IsHunter() and not initializedHunter then
            Safe.Print("当前角色非猎人，已为你以只读图鉴模式打开 19 家族与抓宠工作台。")
            if ns.MainFrame then
                ns.MainFrame:Init()
                ns.MainFrame:SelectTab(3)
                if ns.MainFrame.frame then
                    ns.MainFrame.frame:Show()
                end
            end
            return
        end
        ns:ToggleMainUI()
    elseif cmd == "dock" then
        if Safe.InCombat() then
            Safe.Print("战斗中无法切换随行条显隐，请脱战后再操作。")
            return
        end
        DB.settings.showDock = not DB.settings.showDock
        DB:Fire("SETTINGS_CHANGED")
        Safe.Print("PetDock 随行条已" .. (DB.settings.showDock and "显示" or "隐藏") .. "。")
    elseif cmd == "lock" then
        DB.settings.lockDock = not DB.settings.lockDock
        DB:Fire("SETTINGS_CHANGED")
        Safe.Print("PetDock 随行条已" .. (DB.settings.lockDock and "锁定" or "解锁") .. "。")
    elseif cmd == "reset" then
        if Safe.InCombat() then
            Safe.Print("战斗中无法重置窗口位置，请脱战后再操作。")
            return
        end
        DB:ResetPositions()
        Safe.Print("已重置随行条与工坊窗口位置。")
    elseif cmd == "growl" then
        if ns.GuardWatcher then
            ns.GuardWatcher:DisableGrowlOutOfCombat()
        end
    elseif cmd == "scan" then
        local c1 = ns.SkillTracker and ns.SkillTracker:ScanBeastTraining() or 0
        local c2 = ns.SkillTracker and ns.SkillTracker:ScanActivePetSpells() or 0
        if ns.GuardWatcher then ns.GuardWatcher:Refresh() end
        Safe.Print(string.format("已完成刷新与技能扫描（新增记录 %d 项）。", c1 + c2))
    elseif cmd == "diag" or cmd == "diag clear" then
        printDiagnostics(cmd == "diag clear" and "clear" or nil)
    else
        Safe.Print("命令帮助：/pb (开关工坊) | /pb dock (开关随行条) | /pb lock (锁定) | /pb growl (脱战关低吼) | /pb scan (扫技能) | /pb reset (重置位置) | /pb diag (诊断记录)")
    end
end

-- CRITICAL (WoW 12.x / Forever 16001):
-- NEVER re-assign `_G.SlashCmdList = _G.SlashCmdList or {}`!
-- Re-assigning the global SlashCmdList reference taints Blizzard's secure SlashCmdList lookup,
-- causing secure slash commands (such as /tm -> SetRaidTarget from Polestar or macros)
-- to fail with ADDON_ACTION_FORBIDDEN blaming PetBuddy!
_G.SLASH_PETBUDDY1 = "/pb"
_G.SLASH_PETBUDDY2 = "/petbuddy"
if type(_G.SlashCmdList) == "table" then
    _G.SlashCmdList["PETBUDDY"] = function(raw)
        ns:HandleSlashCommand(raw)
    end
end

if type(_G.CreateFrame) == "function" then
    eventFrame = _G.CreateFrame("Frame", "PetBuddyEventFrame")
    eventFrame:RegisterEvent("ADDON_LOADED")
    eventFrame:RegisterEvent("PLAYER_LOGIN")
    eventFrame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    eventFrame:RegisterEvent("ADDON_ACTION_BLOCKED")
    eventFrame:SetScript("OnEvent", function(selfF, event, arg1, arg2)
        if event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
            handleDiagnosticEvent(event, arg1, arg2)
        elseif event == "ADDON_LOADED" and arg1 == ADDON_NAME then
            DB:Init()
        elseif event == "PLAYER_LOGIN" then
            if not DB.account then
                DB:Init()
            end
            if Safe.IsHunter() then
                activateHunterRuntime()
            else
                -- Non-hunter zero-overhead exit: keep only passive diagnostic listeners
                selfF:UnregisterEvent("ADDON_LOADED")
                selfF:UnregisterEvent("PLAYER_LOGIN")
            end
        end
    end)
end
