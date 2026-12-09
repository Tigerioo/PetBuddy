-- PetBuddy Systems/ScalingCalc.lua
-- Exact WoW: Forever Hunter Pet Scaling (Spell 415429) stat inheritance calculator,
-- derived directly from verified wowsims-forever/sim/hunter/pets.go formulas:
--   * Health:       Owner Stamina * 2 (snapshotted on summon, refreshed on pet action / 2s ICD)
--   * Armor:        Owner Armor * 0.3
--   * Attack Power: max(Melee AP, Ranged AP) * 0.1
--   * Crit:         max(0, Melee Crit, Ranged Crit)
--   * Physical Hit: max(0, Ranged Hit)
--   * Spell Hit:    Physical Hit * 17 / 8
--   * Expertise:    Owner Expertise (100%)
--   * Family passive: dmgMod%, armorMod%, hpMod% from Blizzard 1.60.1.71309 SpellEffect DB2

local _, ns = ...
local Safe = ns.Safe
local DB = ns.DB

local ScalingCalc = {}
ns.ScalingCalc = ScalingCalc

local max = math.max
local floor = math.floor

-- Pure calculation function (unit-testable with arbitrary owner stats)
function ScalingCalc:Compute(owner, familyKey, happiness)
    owner = owner or {}
    local stam = Safe.Number(owner.stamina, 0) or 0
    local armor = Safe.Number(owner.armor, 0) or 0
    local meleeAP = Safe.Number(owner.meleeAP, 0) or 0
    local rangedAP = Safe.Number(owner.rangedAP, 0) or 0
    local meleeCrit = Safe.Number(owner.meleeCrit, 0) or 0
    local rangedCrit = Safe.Number(owner.rangedCrit, 0) or 0
    local physHit = max(0, Safe.Number(owner.rangedHit, 0) or 0)
    local expertise = max(0, Safe.Number(owner.expertisePct, 0) or 0)

    local Families = ns.Data and ns.Data.Families or {}
    local fam = familyKey and Families[familyKey] or nil
    local dmgMod = fam and fam.dmgMod or 0
    local armorMod = fam and fam.armorMod or 0
    local hpMod = fam and fam.hpMod or 0

    local hapMult = 1.25
    if happiness == 2 then
        hapMult = 1.00
    elseif happiness == 1 then
        hapMult = 0.75
    end

    local petHealthBonus = floor(stam * 2 * (1 + hpMod / 100))
    local petArmorBonus = floor(armor * 0.3 * (1 + armorMod / 100))
    local petAPBonus = floor(max(meleeAP, rangedAP) * 0.1 * 10 + 0.5) / 10
    local petCrit = max(0, meleeCrit, rangedCrit)
    local petSpellHit = physHit * 17 / 8
    local effectiveDmgMult = (1 + dmgMod / 100) * hapMult

    -- Hit cap notes vs Lv63 Raid Boss (8% phys / 16% spell)
    local physHitGap = max(0, 8.0 - physHit)
    local spellHitGap = max(0, 16.0 - petSpellHit)

    return {
        familyKey = familyKey,
        familyZh = fam and fam.zh or "未召唤",
        dmgMod = dmgMod,
        armorMod = armorMod,
        hpMod = hpMod,
        hapMult = hapMult,
        effectiveDmgMult = effectiveDmgMult,
        owner = {
            stamina = stam,
            armor = armor,
            maxAP = max(meleeAP, rangedAP),
            meleeCrit = meleeCrit,
            rangedCrit = rangedCrit,
            rangedHit = physHit,
            expertise = expertise,
        },
        inherited = {
            health = petHealthBonus,
            armor = petArmorBonus,
            attackPower = petAPBonus,
            crit = petCrit,
            physHit = physHit,
            spellHit = petSpellHit,
            expertise = expertise,
        },
        caps = {
            physHitCapped = physHitGap <= 0.01,
            physHitGap = physHitGap,
            spellHitCapped = spellHitGap <= 0.01,
            spellHitGap = spellHitGap,
        },
    }
end

-- Safely read live player character-sheet stats in WoW Forever 16001
function ScalingCalc:ReadLiveOwnerStats()
    local owner = {
        stamina = 0,
        armor = 0,
        meleeAP = 0,
        rangedAP = 0,
        meleeCrit = 0,
        rangedCrit = 0,
        rangedHit = 0,
        expertisePct = 0,
    }

    -- Stamina (stat index 3)
    if type(_G.UnitStat) == "function" then
        local ok, _, eff = pcall(_G.UnitStat, "player", 3)
        if ok then
            owner.stamina = Safe.Number(eff, 0) or 0
        end
    end

    -- Armor
    if type(_G.UnitArmor) == "function" then
        local ok, _, eff = pcall(_G.UnitArmor, "player")
        if ok then
            owner.armor = Safe.Number(eff, 0) or 0
        end
    end

    -- Melee Attack Power
    if type(_G.UnitAttackPower) == "function" then
        local ok, base, pos, neg = pcall(_G.UnitAttackPower, "player")
        if ok then
            owner.meleeAP = (Safe.Number(base, 0) or 0) + (Safe.Number(pos, 0) or 0) + (Safe.Number(neg, 0) or 0)
        end
    end

    -- Ranged Attack Power
    if type(_G.UnitRangedAttackPower) == "function" then
        local ok, base, pos, neg = pcall(_G.UnitRangedAttackPower, "player")
        if ok then
            owner.rangedAP = (Safe.Number(base, 0) or 0) + (Safe.Number(pos, 0) or 0) + (Safe.Number(neg, 0) or 0)
        end
    end

    -- Crit
    if type(_G.GetCritChance) == "function" then
        owner.meleeCrit = Safe.Number(Safe.Call(_G.GetCritChance), 0) or 0
    end
    if type(_G.GetRangedCritChance) == "function" then
        owner.rangedCrit = Safe.Number(Safe.Call(_G.GetRangedCritChance), 0) or 0
    end

    -- Hit (Classic/Forever GetHitModifier or GetCombatRatingBonus)
    if type(_G.GetHitModifier) == "function" then
        owner.rangedHit = Safe.Number(Safe.Call(_G.GetHitModifier), 0) or 0
    end
    if owner.rangedHit == 0 and type(_G.GetCombatRatingBonus) == "function" and _G.CR_HIT_RANGED then
        owner.rangedHit = Safe.Number(Safe.Call(_G.GetCombatRatingBonus, _G.CR_HIT_RANGED), 0) or 0
    end

    -- Expertise
    if type(_G.GetExpertisePercent) == "function" then
        local ok, mh = pcall(_G.GetExpertisePercent)
        if ok then
            owner.expertisePct = Safe.Number(mh, 0) or 0
        end
    elseif type(_G.GetExpertise) == "function" then
        local ok, exp = pcall(_G.GetExpertise)
        if ok then
            owner.expertisePct = (Safe.Number(exp, 0) or 0) * 0.25
        end
    end

    return owner
end

function ScalingCalc:GetLiveSnapshot()
    local rt = DB.runtime or {}
    local owner = self:ReadLiveOwnerStats()
    local hap = (rt.happiness and rt.happiness > 0) and rt.happiness or 3
    return self:Compute(owner, rt.petFamilyKey, hap)
end
