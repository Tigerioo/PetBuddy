-- PetBuddy Systems/GuardWatcher.lua
-- Monitors live pet status (happiness, loyalty, TP, alive/missing), dungeon Growl autocast safety,
-- and food reserves. Fully compliant with 16001 Secret Values & InCombatLockdown.

local _, ns = ...
local Safe = ns.Safe
local Compat = ns.Compat
local DB = ns.DB

local GuardWatcher = {}
ns.GuardWatcher = GuardWatcher

local tinsert = table.insert
local format = string.format

GuardWatcher.GROWL_SPELL_ID = 2649

-- Inspect pet action bar slots (1..10) to check if Growl autocast is active
function GuardWatcher:IsGrowlAutocastOn()
    local growlName = Compat.GetSpellName(self.GROWL_SPELL_ID) or "低吼"

    if type(_G.GetSpellAutocast) == "function" then
        local ok, allowed, enabled = pcall(_G.GetSpellAutocast, growlName, _G.BOOKTYPE_PET or "pet")
        if ok and Safe.Boolean(allowed, false) then
            return Safe.Boolean(enabled, false), nil
        end
    end

    if type(_G.GetPetActionInfo) == "function" then
        local maxSlots = Safe.Int(_G.NUM_PET_ACTION_SLOTS, 10) or 10
        for i = 1, maxSlots do
            local ok, name, _, _, _, _, autoCastAllowed, autoCastEnabled = pcall(_G.GetPetActionInfo, i)
            if ok then
                name = Safe.String(name)
                if name and (name == growlName or name == "低吼" or name == "Growl") then
                    if Safe.Boolean(autoCastAllowed, false) then
                        return Safe.Boolean(autoCastEnabled, false), i
                    end
                end
            end
        end
    end

    return false, nil
end

-- Out-of-combat user-triggered action to disable Growl autocast
function GuardWatcher:DisableGrowlOutOfCombat()
    if Safe.InCombat() then
        Safe.Print("战斗中无法切换宠物低吼自动施放，请脱战后再点击。")
        return false
    end
    local on, slot = self:IsGrowlAutocastOn()
    if not on then
        return true
    end
    if slot and type(_G.TogglePetAutocast) == "function" then
        pcall(_G.TogglePetAutocast, slot)
        self:Refresh()
        Safe.Print("已关闭宠物【低吼】自动施放。")
        return true
    end
    if type(_G.ToggleSpellAutocast) == "function" then
        local growlName = Compat.GetSpellName(self.GROWL_SPELL_ID) or "低吼"
        pcall(_G.ToggleSpellAutocast, growlName, _G.BOOKTYPE_PET or "pet")
        self:Refresh()
        Safe.Print("已关闭宠物【低吼】自动施放。")
        return true
    end
    return false
end

function GuardWatcher:RefreshPetState()
    local rt = DB.runtime
    if not rt then
        return
    end

    rt.inCombat = Safe.InCombat()

    local exists = Safe.Boolean(Safe.Call(_G.UnitExists, "pet"), false)
    rt.hasPet = exists
    if exists then
        rt.petDead = Safe.Boolean(Safe.Call(_G.UnitIsDeadOrGhost, "pet"), false)
        rt.petName = Safe.String(Safe.Call(_G.UnitName, "pet"), "")
        rt.petLevel = Safe.Int(Safe.Call(_G.UnitLevel, "pet"), 0) or 0

        local famZh = Safe.String(Safe.Call(_G.UnitCreatureFamily, "pet"), "")
        rt.petFamilyZh = famZh
        rt.petFamilyKey = ns.StableCache and ns.StableCache:ResolveFamilyKey(famZh) or nil

        -- Happiness (Classic/Forever: 1=unhappy 75%, 2=content 100%, 3=happy 125%)
        if type(_G.GetPetHappiness) == "function" then
            local ok, hap, dmgPct = pcall(_G.GetPetHappiness)
            if ok then
                rt.happiness = Safe.Int(hap, 0) or 0
                rt.dmgPct = Safe.Int(dmgPct, 100) or 100
            end
        end

        -- Loyalty
        if type(_G.GetPetLoyalty) == "function" then
            local loy = Safe.String(Safe.Call(_G.GetPetLoyalty), "")
            rt.loyaltyText = loy
            rt.loyaltyLevel = ns.StableCache and ns.StableCache:ParseLoyaltyLevel(loy) or 1
        end

        -- Training points
        if type(_G.GetPetTrainingPoints) == "function" then
            local ok, total, spent = pcall(_G.GetPetTrainingPoints)
            if ok then
                rt.tpTotal = Safe.Int(total, 0) or 0
                rt.tpSpent = Safe.Int(spent, 0) or 0
                rt.tpAvail = rt.tpTotal - rt.tpSpent
            end
        end

        local growlOn, growlSlot = self:IsGrowlAutocastOn()
        rt.growlAutoOn = growlOn
        rt.growlSlot = growlSlot

        -- Persist last known active pet snapshot for offline reference
        if rt.petName ~= "" then
            DB.char.activePet = {
                name = rt.petName,
                level = rt.petLevel,
                familyKey = rt.petFamilyKey,
                familyZh = rt.petFamilyZh,
                loyaltyLevel = rt.loyaltyLevel,
                tpTotal = rt.tpTotal,
                tpSpent = rt.tpSpent,
            }
        end
    else
        rt.petDead = false
        rt.petName = ""
        rt.happiness = 0
        rt.dmgPct = 100
        rt.growlAutoOn = false
        rt.growlSlot = nil
    end
end

function GuardWatcher:EvaluateAlerts()
    local rt = DB.runtime
    local settings = DB.settings or {}
    local alerts = {}

    if not rt then
        return alerts
    end

    local inInst, instType = Compat.IsInDungeonOrRaid()

    -- 1. Growl left ON inside dungeon or raid (highest priority!)
    if settings.warnGrowlInInstance ~= false and inInst and rt.hasPet and not rt.petDead and rt.growlAutoOn then
        tinsert(alerts, {
            id = "GROWL_IN_INSTANCE",
            severity = "high",
            text = instType == "raid" and "团本低吼开启" or "副本低吼开启",
            detail = "当前处于副本中且宠物【低吼】为自动施放，点击此处可脱战一键关闭。",
            action = "DISABLE_GROWL",
        })
    end

    -- 2. Pet dead
    if rt.hasPet and rt.petDead then
        tinsert(alerts, {
            id = "PET_DEAD",
            severity = "high",
            text = "宠物已阵亡",
            detail = "请及时使用【复活宠物】。",
        })
    end

    -- 3. Missing pet
    if settings.warnMissingPet ~= false and not rt.hasPet then
        tinsert(alerts, {
            id = "PET_MISSING",
            severity = "warn",
            text = "未召唤宠物",
            detail = "当前无出战宠物，请使用【召唤宠物】。",
        })
    end

    -- 4. Happiness drop
    if settings.warnLowHappiness ~= false and rt.hasPet and not rt.petDead and rt.happiness > 0 and rt.happiness < 3 then
        if rt.happiness == 1 then
            tinsert(alerts, {
                id = "HAPPINESS_RED",
                severity = "high",
                text = "极度饥饿 75%",
                detail = "宠物处于红脸状态（伤害仅 75% 且可能逃跑），请立即点击喂食！",
            })
        else
            tinsert(alerts, {
                id = "HAPPINESS_YELLOW",
                severity = "warn",
                text = "待喂食 100%",
                detail = "喂食至绿脸可维持 125% 伤害加成。",
            })
        end
    end

    -- 5. Low food reserve
    local thresh = Safe.Int(settings.lowFoodThreshold, 5) or 5
    if rt.hasPet and thresh > 0 and (rt.totalFoodCount or 0) < thresh then
        local protCount = rt.protectedFoods and #rt.protectedFoods or 0
        local suffix = protCount > 0 and format("（已跳过 %d 种保护烹饪）", protCount) or ""
        tinsert(alerts, {
            id = "FOOD_LOW",
            severity = (rt.totalFoodCount or 0) == 0 and "high" or "warn",
            text = (rt.totalFoodCount or 0) == 0 and "宠物粮耗尽" or format("余粮不足(%d)", rt.totalFoodCount or 0),
            detail = "背包匹配食性的可用普通口粮偏少" .. suffix .. "，记得补货。",
        })
    end

    rt.alerts = alerts
    return alerts
end

function GuardWatcher:Refresh()
    self:RefreshPetState()
    if ns.FoodAdvisor then
        ns.FoodAdvisor:Refresh()
    end
    self:EvaluateAlerts()
    DB:Fire("STATUS_UPDATED")
end
