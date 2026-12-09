-- PetBuddy Core/DB.lua
-- SavedVariables persistence (account + per-character), lightweight event bus,
-- and Beast Lore self-discovery database.

local _, ns = ...
local Safe = ns.Safe
local Compat = ns.Compat

local DB = {}
ns.DB = DB

local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local type = type
local tinsert = table.insert

local DEFAULT_ACCOUNT = {
    schemaVersion = 2,
    settings = {
        showDock = true,
        lockDock = false,
        hideDockInCombat = false,
        dockScale = 1.0,
        dockPos = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -20, y = 110 },
        mainPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 },
        showMinimapButton = true,
        minimapAngle = 225,
        minimapFreePos = nil,
        protectBuffFood = true,
        preferConjuredFood = true,
        lowFoodThreshold = 5,
        warnGrowlInInstance = true,
        warnLowHappiness = true,
        warnMissingPet = true,
        enhanceTooltip = true,
        soundAlerts = false,
        foodBlacklist = {}, -- [itemID] = true
    },
    -- Community / Beast Lore self-discovered wild beasts (auto-captured via Beast Lore & hovering)
    discoveredNPCs = {}, -- [npcID] = { zh, family, lmin, lmax, map, x, y, speed, diets, teaches, ts }
    -- Diagnostic ring buffer for ADDON_ACTION_FORBIDDEN / ADDON_ACTION_BLOCKED (last 20)
    diagnostics = {},
}

local DEFAULT_CHAR = {
    schemaVersion = 1,
    -- Learned pet abilities: [skillKey] = { [rank] = true }
    learnedSkills = {},
    -- Cached stable snapshot: [slotIndex] = { name, family, level, icon, loyalty, loyaltyNum, tp, abilities }
    stablePets = {},
    stableUpdatedAt = 0,
    -- Active pet last known snapshot
    activePet = nil,
    -- Training point simulator draft: [skillKey] = rank
    tpSimDraft = {},
}

local callbacks = {}

local function copyDefaults(dst, src)
    if type(dst) ~= "table" then
        dst = {}
    end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = copyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

function DB:Init()
    _G.PetBuddyDB = copyDefaults(_G.PetBuddyDB, DEFAULT_ACCOUNT)
    _G.PetBuddyCharDB = copyDefaults(_G.PetBuddyCharDB, DEFAULT_CHAR)

    self.account = _G.PetBuddyDB
    self.settings = self.account.settings
    self.discoveredNPCs = self.account.discoveredNPCs
    self.char = _G.PetBuddyCharDB

    -- Migrate v1 center default dockPos -> v2 bottom-right corner default
    if (self.account.schemaVersion or 1) < 2 then
        local dp = self.settings.dockPos
        if dp and dp.point == "CENTER" and (dp.x == 0 or dp.x == nil) and dp.y == -210 then
            self.settings.dockPos = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -20, y = 110 }
        end
        self.account.schemaVersion = 2
    end

    -- Transient live state (never persisted)
    self.runtime = {
        isHunter = Safe.IsHunter(),
        inCombat = Safe.InCombat(),
        hasPet = false,
        petDead = false,
        petName = "",
        petFamilyKey = nil,
        petFamilyZh = "",
        petLevel = 0,
        happiness = 0,     -- 1=unhappy, 2=content, 3=happy
        dmgPct = 100,
        loyaltyText = "",
        loyaltyLevel = 1,
        tpTotal = 0,
        tpSpent = 0,
        tpAvail = 0,
        diets = {},        -- list of ItemPetFoodID numbers
        dietMask = 0,
        growlAutoOn = false,
        bestFood = nil,
        totalFoodCount = 0,
        alerts = {},       -- ordered list of active guard alerts
        dirtyFeedBind = false,
    }
end

function DB:On(eventName, fn)
    if not eventName or type(fn) ~= "function" then
        return
    end
    callbacks[eventName] = callbacks[eventName] or {}
    tinsert(callbacks[eventName], fn)
end

function DB:Fire(eventName, ...)
    local list = callbacks[eventName]
    if not list then
        return
    end
    for _, fn in ipairs(list) do
        pcall(fn, ...)
    end
end

function DB:MarkSkillLearned(skillKey, rank)
    if not skillKey or not rank or rank <= 0 then
        return false
    end
    local tbl = self.char.learnedSkills[skillKey]
    if not tbl then
        tbl = {}
        self.char.learnedSkills[skillKey] = tbl
    end
    if not tbl[rank] then
        tbl[rank] = true
        self:Fire("SKILLS_UPDATED", skillKey, rank)
        return true
    end
    return false
end

function DB:HasLearnedSkill(skillKey, rank)
    local tbl = self.char and self.char.learnedSkills and self.char.learnedSkills[skillKey]
    if not tbl then
        return false
    end
    return tbl[rank] == true
end

function DB:GetHighestLearnedRank(skillKey)
    local tbl = self.char and self.char.learnedSkills and self.char.learnedSkills[skillKey]
    if not tbl then
        return 0
    end
    local best = 0
    for rk, known in pairs(tbl) do
        if known and rk > best then
            best = rk
        end
    end
    return best
end

function DB:RecordDiscoveredNPC(npcID, info)
    npcID = Safe.Int(npcID)
    if not npcID or type(info) ~= "table" then
        return false
    end
    local prev = self.discoveredNPCs[npcID] or {}
    prev.zh = info.zh or prev.zh
    prev.f = info.f or prev.f
    prev.lmin = info.lmin or prev.lmin
    prev.lmax = info.lmax or prev.lmax
    prev.map = info.map or prev.map
    prev.x = info.x or prev.x
    prev.y = info.y or prev.y
    prev.spd = info.spd or prev.spd
    prev.diets = info.diets or prev.diets
    if info.teaches and #info.teaches > 0 then
        prev.t = info.teaches
    end
    prev.ts = Compat.NowEpoch()
    self.discoveredNPCs[npcID] = prev
    self:Fire("DISCOVERY_UPDATED", npcID, prev)
    return true
end

function DB:ToggleFoodBlacklist(itemID)
    itemID = Safe.Int(itemID)
    if not itemID then
        return
    end
    local bl = self.settings.foodBlacklist
    if bl[itemID] then
        bl[itemID] = nil
    else
        bl[itemID] = true
    end
    self:Fire("FOOD_UPDATED")
end

function DB:ResetPositions()
    self.settings.dockPos = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -20, y = 110 }
    self.settings.mainPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 }
    self.settings.minimapAngle = 225
    self.settings.minimapFreePos = nil
    self:Fire("LAYOUT_RESET")
end

function DB:RecordDiagnostic(eventName, addonName, funcName)
    if not self.account then
        return nil
    end
    self.account.diagnostics = self.account.diagnostics or {}
    local list = self.account.diagnostics
    local stack = ""
    if type(_G.debugstack) == "function" then
        local ok, st = pcall(_G.debugstack, 2, 8, 4)
        if ok then
            stack = Safe.CleanText(st, "")
        end
    end
    local entry = {
        ts = Compat.NowEpoch(),
        event = Safe.String(eventName, "UNKNOWN"),
        addon = Safe.String(addonName, "UNKNOWN"),
        func = Safe.String(funcName, "UNKNOWN"),
        stack = stack,
    }
    tinsert(list, entry)
    while #list > 20 do
        table.remove(list, 1)
    end
    return entry
end

function DB:ClearDiagnostics()
    if self.account then
        self.account.diagnostics = {}
    end
end
