-- PetBuddy Systems/StableCache.lua
-- Caches stable master slots for offline viewing in the wild, tracks free slots for skill taming,
-- and provides a WoW: Forever Training Point (TP) budget simulator.

local _, ns = ...
local Safe = ns.Safe
local Compat = ns.Compat
local DB = ns.DB

local StableCache = {}
ns.StableCache = StableCache

local ipairs = ipairs
local pairs = pairs
local max = math.max
local tinsert = table.insert

StableCache.LOYALTY_LABELS = {
    [1] = "1级 · 叛逆",
    [2] = "2级 · 桀骜",
    [3] = "3级 · 服从",
    [4] = "4级 · 信赖",
    [5] = "5级 · 忠诚",
    [6] = "6级 · 挚友",
}

function StableCache:ParseLoyaltyLevel(text)
    text = Safe.String(text)
    if not text or text == "" then
        return 1
    end
    local n = text:match("等级%s*(%d+)") or text:match("[Ll]evel%s*(%d+)") or text:match("(%d+)")
    n = n and tonumber(n)
    if n and n >= 1 and n <= 6 then
        return n
    end
    if text:find("挚友") or text:find("Best Friend") then return 6 end
    if text:find("忠诚") or text:find("Faithful") then return 5 end
    if text:find("信赖") or text:find("Dependable") then return 4 end
    if text:find("服从") or text:find("Obedient") then return 3 end
    if text:find("桀骜") or text:find("Unruly") then return 2 end
    return 1
end

function StableCache:ResolveFamilyKey(localizedName)
    localizedName = Safe.String(localizedName)
    if not localizedName then
        return nil
    end
    local map = ns.Data and ns.Data.FamilyByLocalized
    return map and map[localizedName] or nil
end

-- Snapshot all stable slots whenever the Stable Master frame opens/updates
function StableCache:SnapshotStable()
    if type(_G.GetStablePetInfo) ~= "function" then
        return 0
    end

    local numSlots = 2
    if type(_G.GetNumStableSlots) == "function" then
        numSlots = Safe.Int(Safe.Call(_G.GetNumStableSlots), 2) or 2
    elseif _G.NUM_PET_STABLE_SLOTS then
        numSlots = Safe.Int(_G.NUM_PET_STABLE_SLOTS, 2) or 2
    end
    if numSlots < 2 then
        numSlots = 2
    end

    local pets = {}
    -- Slot 0 is active pet, 1..numSlots are stabled pets
    for slot = 0, numSlots do
        local ok, icon, name, level, family, loyalty = pcall(_G.GetStablePetInfo, slot)
        if ok then
            name = Safe.String(name)
            if name and name ~= "" then
                local famZh = Safe.String(family, "")
                local famKey = self:ResolveFamilyKey(famZh)
                pets[slot] = {
                    slot = slot,
                    active = (slot == 0),
                    icon = Safe.Int(icon, 132185),
                    name = name,
                    level = Safe.Int(level, 1) or 1,
                    familyZh = famZh,
                    familyKey = famKey,
                    loyaltyText = Safe.String(loyalty, ""),
                    loyaltyLevel = self:ParseLoyaltyLevel(loyalty),
                }
            end
        end
    end

    DB.char.stablePets = pets
    DB.char.stableCapacity = numSlots
    DB.char.stableUpdatedAt = Compat.NowEpoch()
    DB:Fire("STABLE_UPDATED")
    return numSlots
end

function StableCache:GetStableSummary()
    local pets = (DB.char and DB.char.stablePets) or {}
    local cap = (DB.char and DB.char.stableCapacity) or 2
    local stabledCount = 0
    local list = {}

    for slot = 0, cap do
        local p = pets[slot]
        if p then
            tinsert(list, p)
            if slot > 0 then
                stabledCount = stabledCount + 1
            end
        end
    end

    local freeSlots = max(0, cap - stabledCount)
    return {
        pets = list,
        capacity = cap,
        stabledCount = stabledCount,
        freeSlots = freeSlots,
        canParkForTaming = freeSlots >= 1,
        updatedAt = (DB.char and DB.char.stableUpdatedAt) or 0,
    }
end

-- WoW Classic / Forever Training Points budget simulator:
-- Total Training Points = PetLevel * (LoyaltyLevel - 1)
-- draftRanks = { [skillKey] = rankNumber }
function StableCache:SimulateTP(familyKey, petLevel, loyaltyLevel, draftRanks)
    petLevel = Safe.Int(petLevel, 60) or 60
    loyaltyLevel = Safe.Int(loyaltyLevel, 6) or 6
    if loyaltyLevel < 1 then loyaltyLevel = 1 end
    if loyaltyLevel > 6 then loyaltyLevel = 6 end

    local maxTP = max(0, petLevel * (loyaltyLevel - 1))
    local spentTP = 0
    local breakdown = {}
    local errors = {}

    local PetSkills = ns.Data and ns.Data.PetSkills or {}
    for skillKey, targetRank in pairs(draftRanks or {}) do
        targetRank = Safe.Int(targetRank, 0) or 0
        if targetRank > 0 then
            local sk = PetSkills[skillKey]
            if sk then
                local allowed = false
                for _, fk in ipairs(sk.families) do
                    if fk == "ALL" or fk == familyKey then
                        allowed = true
                        break
                    end
                end
                if not allowed and familyKey then
                    tinsert(errors, sk.zh .. " 不可被当前家族学习")
                else
                    local rankObj
                    for _, r in ipairs(sk.ranks) do
                        if r.rank == targetRank then
                            rankObj = r
                            break
                        end
                    end
                    if rankObj then
                        if rankObj.petLevel > petLevel then
                            tinsert(errors, string.format("%s(等级%d) 需要宠物 %d 级", sk.zh, targetRank, rankObj.petLevel))
                        end
                        spentTP = spentTP + (rankObj.tp or 0)
                        tinsert(breakdown, {
                            skillKey = skillKey,
                            zh = sk.zh,
                            rank = targetRank,
                            tp = rankObj.tp or 0,
                            petLevel = rankObj.petLevel,
                        })
                    end
                end
            end
        end
    end

    local remainTP = maxTP - spentTP
    return {
        maxTP = maxTP,
        spentTP = spentTP,
        remainTP = remainTP,
        overBudget = remainTP < 0,
        breakdown = breakdown,
        errors = errors,
    }
end
