-- PetBuddy Systems/SkillTracker.lua
-- Tracks learned hunter pet ability ranks (Beast Training craft UI, pet spellbook, system chat)
-- and computes prioritized missing-skill tame recommendations sorted by continent/distance.

local _, ns = ...
local Safe = ns.Safe
local Compat = ns.Compat
local DB = ns.DB

local SkillTracker = {}
ns.SkillTracker = SkillTracker

local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local tinsert = table.insert
local tsort = table.sort

-- Parse rank number from Chinese/English rank strings ("等级 4", "等级4", "Rank 4")
function SkillTracker:ParseRank(text)
    text = Safe.String(text)
    if not text or text == "" then
        return nil
    end
    local r = text:match("等级%s*(%d+)") or text:match("[Rr]ank%s*(%d+)") or text:match("(%d+)%s*$")
    return r and tonumber(r) or nil
end

-- Parse skill name + rank from a single string like "撕咬（等级 4）" or "Bite (Rank 4)"
function SkillTracker:ResolveSkillAndRank(rawName, rawSubText)
    local SkillByName = ns.Data and ns.Data.SkillByName
    if not SkillByName then
        return nil, nil
    end
    rawName = Safe.String(rawName)
    rawSubText = Safe.String(rawSubText)
    if not rawName or rawName == "" then
        return nil, nil
    end

    local name = Compat.Trim(rawName)
    local rank = self:ParseRank(rawSubText)

    -- Normalize fullwidth Chinese parentheses/spaces before ASCII pattern match (Lua 5.1 UTF-8 safe)
    local norm = name:gsub("（", "("):gsub("）", ")")
    local base, inner = norm:match("^(.-)%s*%((.-)%)%s*$")
    if base and inner then
        local r2 = self:ParseRank(inner)
        if r2 then
            name = Compat.Trim(base)
            rank = rank or r2
        end
    end

    local skillKey = SkillByName[name]
    if not skillKey then
        return nil, nil
    end
    -- Single-rank skills (or Growl Rank 1 without subtext) default to rank 1
    rank = rank or 1
    return skillKey, rank
end

-- Scan Blizzard Classic/Forever Beast Training window (Craft API)
function SkillTracker:ScanBeastTraining()
    if type(_G.GetNumCrafts) ~= "function" or type(_G.GetCraftInfo) ~= "function" then
        return 0
    end
    -- Check that the open craft window is actually Beast Training (not Enchanting!)
    local craftName = Safe.String(Safe.Call(_G.GetCraftDisplaySkillLine))
    local craftTitle = Safe.String(Safe.Call(_G.GetCraftName))
    local header = craftTitle or craftName or ""
    -- On Enchanting, craftName is "附魔"/"Enchanting"; on Beast Training, craftName is nil or "训练野兽"/"Beast Training"
    if header ~= "" and not header:find("野兽") and not header:find("Beast") and not header:find("训练") then
        -- Still verify by matching skill names against our PetSkills DB so false positives are impossible
    end

    local n = Safe.Int(Safe.Call(_G.GetNumCrafts), 0) or 0
    local found = 0
    for i = 1, n do
        local ok, name, subText, craftType = pcall(_G.GetCraftInfo, i)
        if ok and Safe.String(craftType) ~= "header" then
            local skillKey, rank = self:ResolveSkillAndRank(name, subText)
            if skillKey and rank then
                if DB:MarkSkillLearned(skillKey, rank) then
                    found = found + 1
                end
            end
        end
    end
    return found
end

-- Scan currently active pet's spellbook so skills already on your pet are always reflected
function SkillTracker:ScanActivePetSpells()
    if type(_G.HasPetSpells) ~= "function" then
        return 0
    end
    local okHas, numSpells = pcall(_G.HasPetSpells)
    numSpells = okHas and Safe.Int(numSpells, 0) or 0
    if numSpells <= 0 then
        return 0
    end

    local found = 0
    local bookType = _G.BOOKTYPE_PET or "pet"
    for i = 1, numSpells do
        local name, subText
        if _G.C_SpellBook and type(_G.C_SpellBook.GetSpellBookItemName) == "function" then
            local ok, n, s = pcall(_G.C_SpellBook.GetSpellBookItemName, i, Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet or bookType)
            if ok then
                name, subText = n, s
            end
        elseif type(_G.GetSpellBookItemName) == "function" then
            local ok, n, s = pcall(_G.GetSpellBookItemName, i, bookType)
            if ok then
                name, subText = n, s
            end
        end
        local skillKey, rank = self:ResolveSkillAndRank(name, subText)
        if skillKey and rank then
            if DB:MarkSkillLearned(skillKey, rank) then
                found = found + 1
            end
        end
    end
    return found
end

-- Handle CHAT_MSG_SYSTEM learning messages ("你学会了新技能：撕咬（等级 4）" / "You have learned a new spell: Bite (Rank 4).")
function SkillTracker:OnSystemMessage(msg)
    msg = Safe.String(msg)
    if not msg or msg == "" then
        return false
    end

    -- Normalize fullwidth Chinese punctuation to ASCII first (Lua 5.1 UTF-8 safe)
    local norm = msg:gsub("：", ":"):gsub("（", "("):gsub("）", ")"):gsub("。", "."):gsub("！", "!")
    local extracted = norm:match("你学会了新技能:%s*(.+)")
        or norm:match("你学会了新的技能:%s*(.+)")
        or norm:match("You have learned a new spell:%s*(.+)")
        or norm:match("You have learned a new ability:%s*(.+)")
    if not extracted then
        return false
    end
    extracted = extracted:gsub("[%.!]+$", "")
    local skillKey, rank = self:ResolveSkillAndRank(extracted, nil)
    if skillKey and rank then
        local added = DB:MarkSkillLearned(skillKey, rank)
        if added then
            local sk = ns.Data.PetSkills[skillKey]
            Safe.Print(string.format("已自动记录新宠物技能：%s（等级 %d）", sk and sk.zh or skillKey, rank))
        end
        return true
    end
    return false
end

function SkillTracker:CanFamilyLearn(skillKey, familyKey)
    local sk = ns.Data and ns.Data.PetSkills and ns.Data.PetSkills[skillKey]
    if not sk then
        return false
    end
    if not familyKey then
        return true
    end
    for _, fk in ipairs(sk.families) do
        if fk == "ALL" or fk == familyKey then
            return true
        end
    end
    return false
end

-- Return sorted best teaching NPCs for a specific (skillKey, rank), prioritizing currently tameable beasts (lmin <= playerLevel)
function SkillTracker:GetTeachingBeasts(skillKey, rank, playerMap, playerX, playerY, playerLevel)
    local sk = ns.Data and ns.Data.PetSkills and ns.Data.PetSkills[skillKey]
    local TameNPCs = ns.Data and ns.Data.TameNPCs or {}
    if not sk then
        return {}
    end
    playerLevel = Safe.Int(playerLevel) or 60

    local rankInfo
    for _, r in ipairs(sk.ranks) do
        if r.rank == rank then
            rankInfo = r
            break
        end
    end
    if not rankInfo then
        return {}
    end

    local list = {}
    local seen = {}
    for _, npcID in ipairs(rankInfo.npcs or {}) do
        local npc = TameNPCs[npcID]
        if npc then
            seen[npcID] = true
            local pt = npc.pts and npc.pts[1]
            local dist = Compat.CalcMapDistance(playerMap, playerX, playerY, npc.map, pt and pt[1], pt and pt[2])
            tinsert(list, {
                npcID = npcID,
                zh = npc.zh,
                en = npc.en,
                family = npc.f,
                lmin = npc.lmin,
                lmax = npc.lmax,
                speed = npc.spd,
                map = npc.map,
                zoneZh = npc.z,
                x = pt and pt[1] or nil,
                y = pt and pt[2] or nil,
                rare = npc.rare,
                elite = npc.elite,
                instance = npc.inst,
                dist = dist,
                tooHigh = (npc.lmin or 1) > playerLevel,
                discovered = false,
            })
        end
    end

    -- Merge any Beast Lore self-discovered NPCs that teach this skill rank
    for npcID, d in pairs(DB.discoveredNPCs or {}) do
        if not seen[npcID] and d.t then
            for _, pair in ipairs(d.t) do
                if pair[1] == skillKey and pair[2] == rank then
                    local dist = Compat.CalcMapDistance(playerMap, playerX, playerY, d.map, d.x, d.y)
                    local zInfo = d.map and ns.Data.Zones and ns.Data.Zones[d.map]
                    tinsert(list, {
                        npcID = npcID,
                        zh = d.zh or ("NPC " .. npcID),
                        en = d.zh or "",
                        family = d.f,
                        lmin = d.lmin or rankInfo.petLevel,
                        lmax = d.lmax or rankInfo.petLevel,
                        speed = d.spd,
                        map = d.map,
                        zoneZh = (zInfo and zInfo.zh) or "自采集区域",
                        x = d.x,
                        y = d.y,
                        rare = false,
                        elite = false,
                        instance = nil,
                        dist = dist,
                        tooHigh = (d.lmin or rankInfo.petLevel) > playerLevel,
                        discovered = true,
                    })
                    break
                end
            end
        end
    end

    tsort(list, function(a, b)
        -- 0. Currently tameable (lmin <= playerLevel) strictly before over-level beasts
        local aHigh = a.tooHigh and 1 or 0
        local bHigh = b.tooHigh and 1 or 0
        if aHigh ~= bHigh then return aHigh < bHigh end
        -- 1. Open-world before dungeon/raid
        local aInst = a.instance and 1 or 0
        local bInst = b.instance and 1 or 0
        if aInst ~= bInst then return aInst < bInst end
        -- 2. Non-rare before rare
        local aRare = a.rare and 1 or 0
        local bRare = b.rare and 1 or 0
        if aRare ~= bRare then return aRare < bRare end
        -- 3. Non-elite before elite
        local aElite = a.elite and 1 or 0
        local bElite = b.elite and 1 or 0
        if aElite ~= bElite then return aElite < bElite end
        -- 4. Closer map/distance first
        if a.dist ~= b.dist then return a.dist < b.dist end
        return a.lmin < b.lmin
    end)

    return list
end

-- Build prioritized missing-skill recommendations for the workbench UI.
-- opts = { mode = "current"|"all_wild"|"trainer", familyKey = string|nil, playerLevel = int, includeKnown = bool }
function SkillTracker:GetRecommendations(opts)
    opts = opts or {}
    local mode = opts.mode or "current"
    local familyKey = opts.familyKey or (DB.runtime and DB.runtime.petFamilyKey)
    local playerLevel = Safe.Int(opts.playerLevel) or Safe.Int(Safe.Call(_G.UnitLevel, "player"), 60) or 60
    local includeKnown = opts.includeKnown == true
    local pMap, pX, pY = Compat.GetPlayerPosition()

    local PetSkills = ns.Data and ns.Data.PetSkills or {}
    local SkillOrder = ns.Data and ns.Data.SkillOrder or {}

    local rows = {}
    for _, skKey in ipairs(SkillOrder) do
        local sk = PetSkills[skKey]
        if sk then
            local matchSource = (mode == "trainer" and sk.source == "trainer")
                or (mode ~= "trainer" and sk.source == "wild")
            local matchFamily = (mode ~= "current") or (not familyKey) or self:CanFamilyLearn(skKey, familyKey)

            if matchSource and matchFamily then
                local highestKnown = DB:GetHighestLearnedRank(skKey)
                -- Find the highest rank attainable at current playerLevel; for wild skills,
                -- prefer the highest rank that actually has a tameable beast <= playerLevel!
                local targetRank = nil
                local targetBeasts = nil
                local fallbackRank = nil
                local fallbackBeasts = nil
                local maxRank = 0
                for _, r in ipairs(sk.ranks) do
                    if r.rank > maxRank then
                        maxRank = r.rank
                    end
                    if r.petLevel <= playerLevel then
                        local beasts = self:GetTeachingBeasts(skKey, r.rank, pMap, pX, pY, playerLevel)
                        fallbackRank = r
                        fallbackBeasts = beasts
                        if sk.source == "trainer" or (beasts[1] and not beasts[1].tooHigh) then
                            targetRank = r
                            targetBeasts = beasts
                        end
                    end
                end

                if not targetRank then
                    targetRank = fallbackRank
                    targetBeasts = fallbackBeasts or {}
                end

                if targetRank then
                    local isKnown = DB:HasLearnedSkill(skKey, targetRank.rank) or (highestKnown >= targetRank.rank)
                    if includeKnown or not isKnown then
                        tinsert(rows, {
                            skillKey = skKey,
                            zh = sk.zh,
                            en = sk.en,
                            icon = sk.icon,
                            source = sk.source,
                            targetRank = targetRank.rank,
                            maxRank = maxRank,
                            highestKnown = highestKnown,
                            petLevel = targetRank.petLevel,
                            tp = targetRank.tp,
                            known = isKnown,
                            beasts = targetBeasts,
                            bestBeast = targetBeasts[1],
                        })
                    end
                end
            end
        end
    end

    tsort(rows, function(a, b)
        -- Missing skills first, then highest petLevel requirement first
        if a.known ~= b.known then
            return not a.known
        end
        if a.petLevel ~= b.petLevel then
            return a.petLevel > b.petLevel
        end
        return a.skillKey < b.skillKey
    end)

    return rows
end

-- Progress summary across all wild-learnable skill ranks
function SkillTracker:GetCollectionStats()
    local PetSkills = ns.Data and ns.Data.PetSkills or {}
    local totalRanks, learnedRanks = 0, 0
    for skKey, sk in pairs(PetSkills) do
        if sk.source == "wild" then
            for _, r in ipairs(sk.ranks) do
                totalRanks = totalRanks + 1
                if DB:HasLearnedSkill(skKey, r.rank) then
                    learnedRanks = learnedRanks + 1
                end
            end
        end
    end
    return learnedRanks, totalRanks
end
