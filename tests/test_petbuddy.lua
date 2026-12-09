-- Offline LuaJIT regression suite for PetBuddy (WoW: Forever Interface 16001)
-- Verifies zero _G.os dependency, Secret Value resilience, authoritative ETL data integrity,
-- and all 7 core gameplay systems.

local passed, failed = 0, 0
local function check(cond, msg)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
    end
end

local function approx(a, b, eps)
    eps = eps or 0.01
    return math.abs((a or 0) - (b or 0)) <= eps
end

-- ---------------------------------------------------------------------------
-- 1. Simulate WoW Forever 16001 Sandbox (NO _G.os + Secret Values!)
-- ---------------------------------------------------------------------------
local saved_os = _G.os
local nowEpoch = 1796630400 -- 2026-12-07
_G.os = nil
_G.GetServerTime = function() return nowEpoch end
_G.time = function() return nowEpoch end
_G.GetTime = function() return 1234.5 end
_G.date = function() return "12-07 17:30" end

local SECRET_TOKEN = { __secret = true }
_G.issecretvalue = function(v)
    return v == SECRET_TOKEN
end

local inCombat = false
_G.InCombatLockdown = function() return inCombat end
_G.UnitClass = function() return "猎人", "HUNTER" end
_G.UnitName = function(u)
    if u == "player" then return "陌上猛虎" end
    if u == "pet" then return "断牙" end
    return "TestUnit"
end
_G.GetRealmName = function() return "无限一服" end
_G.UnitLevel = function(u)
    if u == "player" then return 60 end
    if u == "pet" then return 60 end
    return 60
end
_G.UnitExists = function(u) return u == "pet" end
_G.UnitIsDeadOrGhost = function() return false end
_G.UnitCreatureFamily = function(u)
    if u == "pet" then return "豹" end
    return nil
end
_G.GetPetHappiness = function() return 3, 125 end
_G.GetPetLoyalty = function() return "忠诚等级 6 - 挚友" end
_G.GetPetTrainingPoints = function() return 300, 180 end
_G.GetPetFoodTypes = function() return "肉", "鱼" end
_G.GetSpellInfo = function(id)
    local names = {
        [6991] = "喂养宠物",
        [2649] = "低吼",
        [1130] = "猎人印记",
        [5384] = "假死",
        [883] = "召唤宠物",
        [982] = "复活宠物",
        [136] = "治疗宠物",
        [2641] = "解散野兽",
        [1462] = "野兽知识",
        [1499] = "冰冻陷阱",
        [1515] = "驯服野兽",
        [19577] = "胁迫",
        [23099] = "突进",
    }
    return names[id]
end

local mockInInstance = false
local mockInstType = "none"
_G.IsInInstance = function() return mockInInstance, mockInstType end

local mockGrowlAuto = false
_G.GetSpellAutocast = function(name)
    if name == "低吼" then return true, mockGrowlAuto end
    return false, false
end

local mockBags = { [0] = {}, [1] = {}, [2] = {}, [3] = {}, [4] = {} }
_G.C_Container = {
    GetContainerNumSlots = function(b) return #(mockBags[b] or {}) end,
    GetContainerItemInfo = function(b, s)
        local row = mockBags[b] and mockBags[b][s]
        if not row then return nil end
        return { itemID = row.id, stackCount = row.count, iconFileID = row.icon or 134000 }
    end,
}

_G.C_Map = {
    GetBestMapForUnit = function() return 1418 end, -- Badlands
    GetPlayerMapPosition = function()
        return { GetXY = function() return 0.55, 0.30 end }
    end,
}

-- ---------------------------------------------------------------------------
-- 2. Load PetBuddy Core, Data, and Systems in TOC order
-- ---------------------------------------------------------------------------
local ns = {}
local root = "/Users/tigerio/Workspaces/wowaddons/PetBuddy/PetBuddy/"
local files = {
    "Core/Safe.lua",
    "Core/Compat.lua",
    "Core/DB.lua",
    "Data/Families.lua",
    "Data/PetSkills.lua",
    "Data/TameSources.lua",
    "Data/FoodDB.lua",
    "Systems/FoodAdvisor.lua",
    "Systems/SkillTracker.lua",
    "Systems/StableCache.lua",
    "Systems/GuardWatcher.lua",
    "Systems/TooltipScanner.lua",
    "Systems/ScalingCalc.lua",
    "Systems/MacroPresets.lua",
}

for _, rel in ipairs(files) do
    local chunk, err = loadfile(root .. rel)
    assert(chunk, "Failed to load " .. rel .. ": " .. tostring(err))
    chunk("PetBuddy", ns)
end

ns.DB:Init()

-- ---------------------------------------------------------------------------
-- 3. Test Suite
-- ---------------------------------------------------------------------------

-- T1: Safe & Secret Values + Zero _G.os
check(_G.os == nil, "_G.os must remain nil during execution")
check(ns.Safe.Readable("ok") == true, "normal string is readable")
check(ns.Safe.Readable(SECRET_TOKEN) == false, "secret token detected")
check(ns.Safe.String(SECRET_TOKEN, "fallback") == "fallback", "Safe.String guards secret token")
check(ns.Safe.Number(SECRET_TOKEN, 42) == 42, "Safe.Number guards secret token")
check(ns.Compat.NowEpoch() == nowEpoch, "Compat.NowEpoch works without _G.os")
check(ns.Compat.FormatDateTime(nowEpoch) == "12-07 17:30", "Compat.FormatDateTime works without _G.os")

-- T2: Authoritative Data Integrity
check(#ns.Data.FamilyOrder == 19, "Families.lua must contain all 19 WoW Forever families")
check(ns.Data.Families.Cat.dmgMod == 10 and ns.Data.Families.Cat.hpMod == -2, "Cat passive matches 1.60.1.71309 DB2 (+10% dmg, -2% hp)")
check(ns.Data.Families.Bear.dmgMod == -9 and ns.Data.Families.Bear.hpMod == 8, "Bear passive matches 1.60.1.71309 DB2 (-9% dmg, +8% hp)")
check(ns.Data.Families.Fox.id == 319 and ns.Data.Families.Fox.zh == "狐狸", "Fox (319) exists with official zhCN")
check(ns.Data.Families.CoreHound.id == 312 and ns.Data.Families.CoreHound.zh == "熔岩犬", "CoreHound (312) exists with official zhCN")
check(#ns.Data.SkillOrder == 32, "PetSkills.lua contains all 32 Forever pet skills")
check(ns.Data.PetSkills.TrickstersDance.zh == "欺诈者之舞", "Trickster's Dance zhCN verified")
check(ns.Data.PetSkills.Mine.zh == "归我了！", "Mine! zhCN verified")
check(ns.Data.TameNPCs[2850] and ns.Data.TameNPCs[2850].zh == "断牙" and ns.Data.TameNPCs[2850].spd == 1.0, "Broken Tooth (2850) verified")
check(ns.Data.TameNPCs[250873] and ns.Data.TameNPCs[250873].map == 2521 and ns.Data.TameNPCs[250873].z == "泽风岛", "Forever Zephras Isle Fox verified")
check(ns.Data.TameNPCs[268231] and ns.Data.TameNPCs[268231].map == 2482 and ns.Data.TameNPCs[268231].spd == 1.0, "Forever Mount Hyjal 1.0 Cat Ta'shkal verified")
check(ns.Data.TameNPCs[11368] and ns.Data.TameNPCs[11368].z == "祖尔格拉布 (团本)", "Zul'Gurub dungeon zone localized cleanly")

-- Strict family-ability isolation regression check (prevent ALL-fallback regression!)
check(#ns.Data.Families.Cat.abilities == 5, "Cat has exactly 5 active abilities (Bite/Claw/Dash/Prowl/Cower)")
check(#ns.Data.Families.Boar.abilities == 4, "Boar has exactly 4 active abilities (Bite/Charge/Dash/Cower)")
check(#ns.Data.Families.Fox.abilities == 4, "Fox has exactly 4 active abilities (Bite/Dash/TrickstersDance/Cower)")
check(not ns.SkillTracker:CanFamilyLearn("Charge", "Cat"), "Cat must NOT be able to learn Boar Charge")
check(ns.SkillTracker:CanFamilyLearn("Charge", "Boar"), "Boar can learn Charge")
check(not ns.SkillTracker:CanFamilyLearn("Swipe", "Cat"), "Cat must NOT be able to learn Bear Swipe")
check(ns.SkillTracker:CanFamilyLearn("Swipe", "Bear"), "Bear can learn Swipe")
check(ns.SkillTracker:CanFamilyLearn("TrickstersDance", "Fox"), "Fox can learn Trickster's Dance")

-- Level-aware tame recommendation regression check (Lv35 hunter must NOT be sent to Lv60 Marsh Owl for Mine!)
local lv35Recs = ns.SkillTracker:GetRecommendations({ mode = "all_wild", playerLevel = 35, includeKnown = true })
local mineRec
for _, r in ipairs(lv35Recs) do
    if r.skillKey == "Mine" then mineRec = r break end
end
check(mineRec ~= nil and mineRec.bestBeast ~= nil and not mineRec.bestBeast.tooHigh and mineRec.bestBeast.lmin <= 35,
    "Lv35 hunter gets currently tameable Mine! teaching beast instead of Lv60 Marsh Owl")

-- T3: FoodAdvisor (Buff protection, level delta refusal, diet matching, macro build)
-- Find one high-level buff meat and one high-level plain meat in FoodDB
local plainMeat60, buffMeat60, lowMeat5
for iid, it in pairs(ns.Data.FoodItems) do
    if it.f == 1 and it.ilvl >= 50 and not it.b and not plainMeat60 then
        plainMeat60 = iid
    elseif it.f == 1 and it.ilvl >= 45 and it.b and not buffMeat60 then
        buffMeat60 = iid
    elseif it.f == 1 and it.ilvl <= 10 and not lowMeat5 then
        lowMeat5 = iid
    end
end
check(plainMeat60 ~= nil and buffMeat60 ~= nil and lowMeat5 ~= nil, "Found real Lv50+ plain meat, buff meat, and low meat in FoodDB")

mockBags[0] = {
    { id = buffMeat60, count = 10 },  -- Should be protected!
    { id = lowMeat5, count = 20 },    -- Too low for Lv60 pet (>30 diff), must be rejected!
    { id = plainMeat60, count = 7 },  -- Safe Lv50+ plain meat -> MUST BE CHOSEN!
}
ns.GuardWatcher:Refresh()
check(ns.DB.runtime.bestFood and ns.DB.runtime.bestFood.itemID == plainMeat60, "FoodAdvisor picks Lv50+ plain meat and skips buff meat & too-low meat")
check(ns.DB.runtime.totalFoodCount == 7, "Total safe food count excludes buff meat and unusable low meat")
check(#ns.DB.runtime.protectedFoods == 1 and ns.DB.runtime.protectedFoods[1].itemID == buffMeat60, "Buff meat tracked in protectedFoods")
local macro = ns.FoodAdvisor:BuildFeedMacro(plainMeat60)
check(macro == ("/cast 喂养宠物\n/use item:" .. plainMeat60), "Smart feed macro formatted accurately")

-- T4: SkillTracker (Chat learning + Secret chat resilience + Missing recommendations)
check(ns.SkillTracker:OnSystemMessage(SECRET_TOKEN) == false, "SkillTracker ignores secret chat text without error")
check(ns.SkillTracker:OnSystemMessage("你学会了新技能：撕咬（等级 8）") == true, "Learned Bite Rank 8 from zhCN system message")
check(ns.DB:HasLearnedSkill("Bite", 8) == true, "Bite Rank 8 persisted in learnedSkills")
check(ns.SkillTracker:OnSystemMessage("You have learned a new spell: Dash (Rank 3).") == true, "Learned Dash Rank 3 from enUS system message")
check(ns.DB:HasLearnedSkill("Dash", 3) == true, "Dash Rank 3 persisted in learnedSkills")

local recs = ns.SkillTracker:GetRecommendations({ mode = "current", familyKey = "Cat", playerLevel = 60, includeKnown = false })
local hasBiteInMissing, hasClawInMissing = false, false
for _, r in ipairs(recs) do
    if r.skillKey == "Bite" then hasBiteInMissing = true end
    if r.skillKey == "Claw" then hasClawInMissing = true end
end
check(not hasBiteInMissing, "Learned Bite Rank 8 no longer appears in missing recommendations")
check(hasClawInMissing, "Unlearned Claw appears in missing recommendations for Cat")

-- T5: StableCache & TP Simulator
local simOk = ns.StableCache:SimulateTP("Cat", 60, 6, { Bite = 8, Claw = 8, Dash = 3, GreatStamina = 9 })
check(simOk.maxTP == 300, "Lv60 Loyalty 6 max TP = 300")
check(simOk.spentTP > 0 and not simOk.overBudget, "Standard Lv60 Cat build fits within 300 TP")
local simBad = ns.StableCache:SimulateTP("Cat", 20, 2, { Bite = 8, GreatStamina = 9, NaturalArmor = 9 })
check(simBad.overBudget == true and #simBad.errors > 0, "Over-level / over-budget TP draft flagged cleanly")

-- T6: GuardWatcher (Dungeon Growl Alert + Combat Lockdown protection)
mockInInstance = true
mockInstType = "party"
mockGrowlAuto = true
ns.GuardWatcher:Refresh()
check(ns.DB.runtime.alerts[1] and ns.DB.runtime.alerts[1].id == "GROWL_IN_INSTANCE", "Dungeon Growl alert fires with top priority")
inCombat = true
check(ns.GuardWatcher:DisableGrowlOutOfCombat() == false, "Refuses to toggle Growl during combat lockdown")
inCombat = false
mockInInstance = false
mockGrowlAuto = false
ns.GuardWatcher:Refresh()

-- T7: ScalingCalc (Exact Forever Spell 415429 math)
local sc = ns.ScalingCalc:Compute({
    stamina = 300,
    armor = 2000,
    meleeAP = 600,
    rangedAP = 1200,
    meleeCrit = 18.5,
    rangedCrit = 24.0,
    rangedHit = 8.0,
    expertisePct = 4.5,
}, "Cat", 3)
check(sc.inherited.health == math.floor(300 * 2 * 0.98), "Cat inherited health = 2*Stam * 0.98")
check(sc.inherited.armor == 600, "Cat inherited armor = 0.3 * 2000")
check(approx(sc.inherited.attackPower, 120.0), "Inherited AP = 0.1 * max(600, 1200)")
check(approx(sc.inherited.crit, 24.0), "Inherited Crit = max(melee, ranged)")
check(approx(sc.inherited.spellHit, 17.0), "Inherited Spell Hit = 8 * 17 / 8 = 17%")
check(approx(sc.inherited.expertise, 4.5), "Inherited Expertise = 100% owner expertise")
check(sc.caps.physHitCapped and sc.caps.spellHitCapped, "8% ranged hit caps both 8% phys and 16% spell hit")

-- T8: TooltipScanner & MacroPresets
local tipInfo = ns.TooltipScanner:BuildNpcTooltipInfo(2850) -- Broken Tooth
check(tipInfo and tipInfo.familyKey == "Cat" and tipInfo.speed == 1.0, "TooltipScanner resolves Broken Tooth 1.0 Cat")
check(ns.DB:RecordDiscoveredNPC(999001, { zh = "河林测试狐", f = "Fox", lmin = 42, lmax = 42, map = 2548, x = 44.2, y = 51.8, teaches = { { "TrickstersDance", 2 } } }), "Beast Lore discovery persists")
local discTip = ns.TooltipScanner:BuildNpcTooltipInfo(999001)
check(discTip and discTip.fromDiscovery and discTip.hasMissing, "TooltipScanner merges discovered Forever beast")

local presets = ns.MacroPresets:GetPresets()
check(#presets == 8, "MacroPresets exposes 8 curated Hunter Pet macros")
inCombat = true
local mOk = ns.MacroPresets:InstallMacro(presets[1])
check(mOk == false, "MacroPresets blocks macro edits in combat")
inCombat = false

-- T9: 16001 Taint Prevention & Diagnostics Ring Buffer
_G.debugstack = function() return "Init.lua:42: in function 'TestStack'" end
local diag1 = ns.DB:RecordDiagnostic("ADDON_ACTION_FORBIDDEN", "PetBuddy", "SetRaidTarget()")
check(diag1 and diag1.event == "ADDON_ACTION_FORBIDDEN" and diag1.func == "SetRaidTarget()" and diag1.stack:find("TestStack"),
    "Diagnostic logger captures forbidden event, func, and stack")
for i = 1, 25 do
    ns.DB:RecordDiagnostic("ADDON_ACTION_BLOCKED", "PetBuddy", "Func" .. i)
end
check(#ns.DB.account.diagnostics == 20, "Diagnostic ring buffer capped at 20 entries")
ns.DB:ClearDiagnostics()
check(#ns.DB.account.diagnostics == 0, "ClearDiagnostics empties ring buffer")

-- Load Init.lua with _G.SlashCmdList == nil to verify it NEVER creates or overwrites global SlashCmdList
_G.SlashCmdList = nil
local initChunk, initErr = loadfile(root .. "Init.lua")
assert(initChunk, "Failed to load Init.lua: " .. tostring(initErr))
initChunk("PetBuddy", ns)
check(_G.SlashCmdList == nil, "Init.lua MUST NOT assign or create _G.SlashCmdList when nil")

-- Load Init.lua with an existing Blizzard SlashCmdList table and verify identity is preserved (no reassignment)
local blizzSlash = {}
_G.SlashCmdList = blizzSlash
initChunk("PetBuddy", ns)
check(_G.SlashCmdList == blizzSlash, "Init.lua preserves exact Blizzard SlashCmdList table reference")
check(type(blizzSlash["PETBUDDY"]) == "function", "Init.lua registers SlashCmdList['PETBUDDY'] cleanly")

-- Restore _G.os and report
_G.os = saved_os
print(string.format("PetBuddy Test Suite: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
