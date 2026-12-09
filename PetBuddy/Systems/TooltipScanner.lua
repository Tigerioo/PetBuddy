-- PetBuddy Systems/TooltipScanner.lua
-- Enhances wild beast GameTooltips with Forever family, native attack speed, and learnable skill rank status
-- (known vs missing), plus automatic out-of-combat Beast Lore self-discovery into PetBuddyDB.discoveredNPCs.

local _, ns = ...
local Safe = ns.Safe
local Compat = ns.Compat
local DB = ns.DB

local TooltipScanner = {}
ns.TooltipScanner = TooltipScanner

local ipairs = ipairs
local format = string.format
local tinsert = table.insert
local pcall = pcall

TooltipScanner.hooked = false

-- Build structured tooltip lines for an NPC ID (pure logic, unit-testable)
function TooltipScanner:BuildNpcTooltipInfo(npcID)
    npcID = Safe.Int(npcID)
    if not npcID then
        return nil
    end

    local TameNPCs = ns.Data and ns.Data.TameNPCs or {}
    local Families = ns.Data and ns.Data.Families or {}
    local PetSkills = ns.Data and ns.Data.PetSkills or {}

    local staticNpc = TameNPCs[npcID]
    local discNpc = DB.discoveredNPCs and DB.discoveredNPCs[npcID]
    if not staticNpc and not discNpc then
        return nil
    end

    local famKey = (staticNpc and staticNpc.f) or (discNpc and discNpc.f)
    local famInfo = famKey and Families[famKey]
    local famZh = (famInfo and famInfo.zh) or famKey or "野兽"
    local spd = (staticNpc and staticNpc.spd) or (discNpc and discNpc.spd)
    local teaches = (staticNpc and staticNpc.t and #staticNpc.t > 0 and staticNpc.t) or (discNpc and discNpc.t) or {}

    local header = format("[PetBuddy] 可驯服 · %s", famZh)
    if spd then
        local speedTag = (famKey == "Cat" and spd <= 1.2) and " (极速狂乱)" or ""
        header = header .. format(" · 攻速 %.1f%s", spd, speedTag)
    end

    local skillLines = {}
    local hasMissing = false
    for _, pair in ipairs(teaches) do
        local skKey, rank = pair[1], pair[2]
        local sk = PetSkills[skKey]
        local skZh = (sk and sk.zh) or skKey
        local known = DB:HasLearnedSkill(skKey, rank)
        if not known then
            hasMissing = true
        end
        tinsert(skillLines, {
            skillKey = skKey,
            rank = rank,
            known = known,
            text = format("  可学技能: %s(等级%d) %s", skZh, rank, known and "[已学]" or "[未学]"),
        })
    end

    return {
        npcID = npcID,
        familyKey = famKey,
        familyZh = famZh,
        speed = spd,
        header = header,
        skillLines = skillLines,
        hasMissing = hasMissing,
        fromDiscovery = (staticNpc == nil),
    }
end

-- Out-of-combat Beast Lore tooltip scanner: if Blizzard's Beast Lore populated diet/abilities lines
-- on an unfamiliar Forever beast, capture its metadata into DB.discoveredNPCs automatically.
function TooltipScanner:CaptureBeastLore(tooltip, unit, npcID)
    if Safe.InCombat() or not npcID or not Safe.SafeFrame(tooltip) then
        return false
    end
    local tipName = Safe.String(Safe.Call(tooltip.GetName, tooltip))
    if not tipName then
        return false
    end
    local numLines = Safe.Int(Safe.Call(tooltip.NumLines, tooltip), 0) or 0
    if numLines <= 1 then
        return false
    end

    local isTameable = false
    local foundDiets = nil
    local foundTeaches = {}

    for i = 2, numLines do
        local leftObj = _G[tipName .. "TextLeft" .. i]
        if leftObj and Safe.SafeFrame(leftObj) then
            local txt = Safe.String(Safe.Call(leftObj.GetText, leftObj))
            if txt and txt ~= "" then
                if txt:find("可驯服") or txt:find("Tameable") then
                    isTameable = true
                end
                local norm = txt:gsub("：", ":"):gsub("，", ",")
                local dietStr = norm:match("食物:%s*(.+)") or norm:match("Diet:%s*(.+)")
                if dietStr then
                    foundDiets = Compat.Trim(dietStr)
                end
                local abStr = norm:match("野兽技能:%s*(.+)") or norm:match("Passive Abilities:%s*(.+)") or norm:match("Abilities:%s*(.+)")
                if abStr and ns.SkillTracker then
                    for token in abStr:gmatch("[^,]+") do
                        local skKey, rank = ns.SkillTracker:ResolveSkillAndRank(token, nil)
                        if skKey and rank then
                            tinsert(foundTeaches, { skKey, rank })
                        end
                    end
                end
            end
        end
    end

    if not isTameable and not foundDiets and #foundTeaches == 0 then
        return false
    end

    local name = Safe.String(Safe.Call(_G.UnitName, unit))
    local lv = Safe.Int(Safe.Call(_G.UnitLevel, unit))
    local famZh = Safe.String(Safe.Call(_G.UnitCreatureFamily, unit))
    local famKey = ns.StableCache and ns.StableCache:ResolveFamilyKey(famZh) or nil
    local pMap, pX, pY = Compat.GetPlayerPosition()

    return DB:RecordDiscoveredNPC(npcID, {
        zh = name,
        f = famKey,
        lmin = lv,
        lmax = lv,
        map = pMap,
        x = pX and math.floor(pX * 10 + 0.5) / 10 or nil,
        y = pY and math.floor(pY * 10 + 0.5) / 10 or nil,
        diets = foundDiets,
        teaches = foundTeaches,
    })
end

function TooltipScanner:ProcessUnitTooltip(tooltip)
    if not (DB.settings and DB.settings.enhanceTooltip ~= false) then
        return
    end
    if not Safe.SafeFrame(tooltip) then
        return
    end
    local _, unit = nil, nil
    if type(tooltip.GetUnit) == "function" then
        local ok, _, u = pcall(tooltip.GetUnit, tooltip)
        if ok then
            unit = Safe.String(u)
        end
    end
    if not unit or unit == "" then
        unit = "mouseover"
    end

    -- Skip players and friendly player pets
    if Safe.Boolean(Safe.Call(_G.UnitIsPlayer, unit), false) then
        return
    end

    local npcID = Compat.ExtractNpcID(unit)
    if not npcID then
        return
    end

    -- Capture Beast Lore data if visible out of combat
    self:CaptureBeastLore(tooltip, unit, npcID)

    local info = self:BuildNpcTooltipInfo(npcID)
    if not info then
        return
    end

    if type(tooltip.AddLine) == "function" then
        pcall(tooltip.AddLine, tooltip, info.header, 0.88, 0.56, 0.27)
        for _, sk in ipairs(info.skillLines) do
            if sk.known then
                pcall(tooltip.AddLine, tooltip, sk.text, 0.55, 0.52, 0.48)
            else
                pcall(tooltip.AddLine, tooltip, sk.text, 0.35, 0.85, 0.56)
            end
        end
    end
end

function TooltipScanner:Init()
    if self.hooked then
        return
    end
    self.hooked = true

    -- Modern 12.x / 16001 TooltipDataProcessor hook
    if _G.TooltipDataProcessor and type(_G.TooltipDataProcessor.AddTooltipPostCall) == "function"
        and _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Unit then
        pcall(_G.TooltipDataProcessor.AddTooltipPostCall, _G.Enum.TooltipDataType.Unit, function(tooltip)
            if tooltip == _G.GameTooltip then
                TooltipScanner:ProcessUnitTooltip(tooltip)
            end
        end)
        return
    end

    -- Classic fallback hook
    if _G.GameTooltip and type(_G.GameTooltip.HookScript) == "function" then
        pcall(_G.GameTooltip.HookScript, _G.GameTooltip, "OnTooltipSetUnit", function(tooltip)
            TooltipScanner:ProcessUnitTooltip(tooltip)
        end)
    end
end
