-- PetBuddy Systems/FoodAdvisor.lua
-- Smart pet food scanner & scoring engine backed by Blizzard 1.60.1.71309 ItemPetFoodID DB2.
-- Protects high-value buff cooking foods, honors pet level delta rules, prefers conjured/cheap foods,
-- and prepares safe out-of-combat SecureActionButton feed macros.

local _, ns = ...
local Safe = ns.Safe
local Compat = ns.Compat
local DB = ns.DB

local FoodAdvisor = {}
ns.FoodAdvisor = FoodAdvisor

local ipairs = ipairs
local pairs = pairs
local tinsert = table.insert
local tsort = table.sort
local format = string.format

-- Feed Pet SpellID (Classic / Forever)
FoodAdvisor.FEED_PET_SPELL_ID = 6991

-- Returns bitmask of accepted ItemPetFoodIDs for the active pet (plus raw meat/fish compatibility)
function FoodAdvisor:GetPetDietMask(familyKey)
    local Data = ns.Data
    local mask = 0
    local dietIds = {}
    local seen = {}

    local function addDietId(fid)
        if not fid or seen[fid] then
            return
        end
        seen[fid] = true
        tinsert(dietIds, fid)
        mask = mask + (2 ^ (fid - 1))
        -- Classic/Forever: Meat (1) eaters also eat Raw Meat (7); Fish (2) eaters also eat Raw Fish (8)
        if fid == 1 and not seen[7] then
            seen[7] = true
            tinsert(dietIds, 7)
            mask = mask + (2 ^ 6)
        elseif fid == 2 and not seen[8] then
            seen[8] = true
            tinsert(dietIds, 8)
            mask = mask + (2 ^ 7)
        end
    end

    -- 1. Try live GetPetFoodTypes()
    if type(_G.GetPetFoodTypes) == "function" then
        local ok, f1, f2, f3, f4, f5, f6, f7, f8 = pcall(_G.GetPetFoodTypes)
        if ok then
            local rawList = { f1, f2, f3, f4, f5, f6, f7, f8 }
            local byName = Data and Data.FoodTypeByName or {}
            for _, fname in ipairs(rawList) do
                fname = Safe.String(fname)
                if fname and fname ~= "" then
                    local fid = byName[fname]
                    if fid then
                        addDietId(fid)
                    end
                end
            end
        end
    end

    -- 2. Fallback to authoritative CreatureFamily.PetFoodMask
    if mask == 0 and familyKey and Data and Data.Families and Data.Families[familyKey] then
        local fmask = Data.Families[familyKey].foodMask or 0
        for fid = 1, 8 do
            if Compat.BitHas(fmask, fid - 1) then
                addDietId(fid)
            end
        end
    end

    return mask, dietIds
end

-- Classic/Forever happiness tick tier by item level vs pet level:
--   petLevel - ilvl <= 10 -> Tier 3 (+35 happiness/tick)
--   petLevel - ilvl <= 20 -> Tier 2 (+17 happiness/tick)
--   petLevel - ilvl <= 30 -> Tier 1 (+8 happiness/tick)
--   petLevel - ilvl > 30  -> Tier 0 (pet refuses to eat)
function FoodAdvisor:GetFoodTier(foodIlvl, petLevel)
    petLevel = Safe.Int(petLevel, 1) or 1
    foodIlvl = Safe.Int(foodIlvl, 1) or 1
    local diff = petLevel - foodIlvl
    if diff <= 10 then
        return 3, 35
    elseif diff <= 20 then
        return 2, 17
    elseif diff <= 30 then
        return 1, 8
    end
    return 0, 0
end

function FoodAdvisor:FormatDietSummary(dietIds)
    local FoodTypes = ns.Data and ns.Data.FoodTypes
    if not FoodTypes or not dietIds or #dietIds == 0 then
        return "未知"
    end
    local parts = {}
    local shown = {}
    for _, fid in ipairs(dietIds) do
        -- Avoid cluttering display with Raw Meat/Fish when Meat/Fish is already shown
        if not (fid == 7 and shown[1]) and not (fid == 8 and shown[2]) then
            local ft = FoodTypes[fid]
            if ft then
                shown[fid] = true
                tinsert(parts, ft.zh)
            end
        end
    end
    return table.concat(parts, " / ")
end

-- Scan bags 0..4 and return ranked safe food candidates plus protected buff foods found
function FoodAdvisor:ScanBagFoods(dietMask, petLevel)
    local FoodItems = ns.Data and ns.Data.FoodItems or {}
    local settings = DB.settings or {}
    local protectBuff = settings.protectBuffFood ~= false
    local preferConjured = settings.preferConjuredFood ~= false
    local blacklist = settings.foodBlacklist or {}

    petLevel = Safe.Int(petLevel, 1) or 1
    dietMask = Safe.Int(dietMask, 0) or 0

    local byItem = {}
    for bag = 0, 4 do
        local slots = Compat.GetContainerNumSlots(bag)
        for slot = 1, slots do
            local itemID, count, icon = Compat.GetContainerItemInfo(bag, slot)
            if itemID and count and count > 0 then
                local meta = FoodItems[itemID]
                if meta and dietMask > 0 and Compat.BitHas(dietMask, meta.f - 1) then
                    local tier, tickGain = self:GetFoodTier(meta.ilvl, petLevel)
                    if tier > 0 then
                        local entry = byItem[itemID]
                        if not entry then
                            entry = {
                                itemID = itemID,
                                name = meta.n,
                                foodType = meta.f,
                                ilvl = meta.ilvl,
                                rlvl = meta.rlvl,
                                quality = meta.q,
                                price = meta.p or 0,
                                isBuff = meta.b == true,
                                isConjured = meta.c == true,
                                isBlacklisted = blacklist[itemID] == true,
                                tier = tier,
                                tickGain = tickGain,
                                count = 0,
                                minStack = count,
                                icon = icon,
                            }
                            byItem[itemID] = entry
                        end
                        entry.count = entry.count + count
                        if count < entry.minStack then
                            entry.minStack = count
                        end
                    end
                end
            end
        end
    end

    local safeList = {}
    local protectedList = {}
    local totalSafeCount = 0

    for _, entry in pairs(byItem) do
        if entry.isBlacklisted then
            tinsert(protectedList, entry)
        elseif protectBuff and entry.isBuff then
            tinsert(protectedList, entry)
        else
            tinsert(safeList, entry)
            totalSafeCount = totalSafeCount + entry.count
        end
    end

    -- Score candidate foods (higher score = chosen first)
    local function scoreFood(e)
        local score = e.tier * 100000
        -- Prefer conjured food (free!)
        if preferConjured and e.isConjured then
            score = score + 25000
        end
        -- Avoid wasting high-ilvl food when a lower-ilvl food still hits the same tier
        score = score - (e.ilvl * 40)
        -- Prefer cheaper vendor value (keep valuable meats if cheaper alternative exists)
        score = score - math.min(e.price, 20000)
        -- Prefer non-buff over buff if buff protection is disabled
        if e.isBuff then
            score = score - 50000
        end
        -- Prefer smaller partial stacks to free bag slots
        score = score - (e.minStack * 15)
        return score
    end

    tsort(safeList, function(a, b)
        local sa, sb = scoreFood(a), scoreFood(b)
        if sa ~= sb then
            return sa > sb
        end
        return a.itemID < b.itemID
    end)

    tsort(protectedList, function(a, b)
        return a.itemID < b.itemID
    end)

    return safeList, protectedList, totalSafeCount
end

function FoodAdvisor:BuildFeedMacro(itemID)
    itemID = Safe.Int(itemID)
    if not itemID then
        return ""
    end
    local spellName = Compat.GetSpellName(self.FEED_PET_SPELL_ID) or "喂养宠物"
    return format("/cast %s\n/use item:%d", spellName, itemID)
end

function FoodAdvisor:Refresh()
    local rt = DB.runtime
    if not rt then
        return nil
    end
    local mask, dietIds = self:GetPetDietMask(rt.petFamilyKey)
    rt.dietMask = mask
    rt.diets = dietIds

    if not rt.hasPet or mask == 0 then
        rt.bestFood = nil
        rt.safeFoods = {}
        rt.protectedFoods = {}
        rt.totalFoodCount = 0
        DB:Fire("FOOD_UPDATED")
        return nil
    end

    local safeList, protectedList, totalCount = self:ScanBagFoods(mask, rt.petLevel)
    rt.safeFoods = safeList
    rt.protectedFoods = protectedList
    rt.totalFoodCount = totalCount
    rt.bestFood = safeList[1]
    DB:Fire("FOOD_UPDATED")
    return rt.bestFood
end
