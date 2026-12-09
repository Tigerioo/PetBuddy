-- PetBuddy Core/Compat.lua
-- Interface 16001 (WoW: Forever / 12.x) API adapters, zero-_G.os time helpers,
-- bitmask helpers, and optional waypoint/navigation bridge (Polestar_Nav / TomTom / Native Waypoint).

local _, ns = ...
local Safe = ns.Safe

local Compat = {}
ns.Compat = Compat

local floor = math.floor
local max = math.max
local min = math.min
local sqrt = math.sqrt
local format = string.format
local gsub = string.gsub
local pcall = pcall
local type = type
local tonumber = tonumber
local ipairs = ipairs
local pairs = pairs

-- ---------------------------------------------------------------------------
-- Pure-Lua Bitmask Helpers (no external bit lib needed)
-- ---------------------------------------------------------------------------

function Compat.BitHas(mask, bitIndex)
    mask = Safe.Number(mask, 0) or 0
    local bitVal = 2 ^ bitIndex
    return floor(mask / bitVal) % 2 == 1
end

function Compat.BitTest(mask, bitMask)
    mask = Safe.Number(mask, 0) or 0
    bitMask = Safe.Number(bitMask, 0) or 0
    if bitMask <= 0 then
        return false
    end
    local idx = 0
    local m = bitMask
    while m >= 1 do
        if m % 2 == 1 and Compat.BitHas(mask, idx) then
            return true
        end
        m = floor(m / 2)
        idx = idx + 1
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Time Helpers (Zero `_G.os` usage for 16001 sandbox safety)
-- ---------------------------------------------------------------------------

function Compat.NowEpoch()
    local t = Safe.Call(_G.GetServerTime)
    t = Safe.Number(t)
    if t and t > 0 then
        return floor(t)
    end
    t = Safe.Call(_G.time)
    t = Safe.Number(t)
    if t and t > 0 then
        return floor(t)
    end
    return 0
end

function Compat.NowMono()
    local t = Safe.Call(_G.GetTime)
    return Safe.Number(t, 0) or 0
end

function Compat.FormatDateTime(epoch)
    local ts = Safe.Number(epoch) or Compat.NowEpoch()
    if ts <= 0 then
        return "--"
    end
    if type(_G.date) == "function" then
        local ok, s = pcall(_G.date, "%m-%d %H:%M", ts)
        s = ok and Safe.String(s)
        if s and s ~= "" then
            return s
        end
    end
    return tostring(ts)
end

function Compat.Trim(s)
    s = Safe.String(s, "")
    return (gsub(s, "^%s*(.-)%s*$", "%1"))
end

-- ---------------------------------------------------------------------------
-- Bag & Container API Compatibility (C_Container vs Legacy)
-- ---------------------------------------------------------------------------

function Compat.GetContainerNumSlots(bag)
    if _G.C_Container and type(_G.C_Container.GetContainerNumSlots) == "function" then
        return Safe.Int(Safe.Call(_G.C_Container.GetContainerNumSlots, bag), 0)
    end
    if type(_G.GetContainerNumSlots) == "function" then
        return Safe.Int(Safe.Call(_G.GetContainerNumSlots, bag), 0)
    end
    return 0
end

function Compat.GetContainerItemInfo(bag, slot)
    if _G.C_Container and type(_G.C_Container.GetContainerItemInfo) == "function" then
        local ok, info = pcall(_G.C_Container.GetContainerItemInfo, bag, slot)
        if ok and info and Safe.Readable(info) and type(info) == "table" then
            local itemID = Safe.Int(info.itemID)
            local stackCount = Safe.Int(info.stackCount, 1)
            local iconFileID = Safe.Int(info.iconFileID)
            local hyperlink = Safe.String(info.hyperlink)
            local isLocked = Safe.Boolean(info.isLocked, false)
            return itemID, stackCount, iconFileID, hyperlink, isLocked
        end
        return nil
    end
    if type(_G.GetContainerItemInfo) == "function" then
        local ok, texture, count, locked, _, _, _, link, _, _, itemID = pcall(_G.GetContainerItemInfo, bag, slot)
        if ok then
            itemID = Safe.Int(itemID)
            if not itemID and Safe.String(link) then
                itemID = tonumber(link:match("item:(%d+)"))
            end
            return itemID, Safe.Int(count, 1), Safe.Int(texture), Safe.String(link), Safe.Boolean(locked, false)
        end
    end
    return nil
end

function Compat.GetItemInfo(itemID)
    local fn = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
    if type(fn) ~= "function" then
        return nil
    end
    local ok, name, link, quality, ilvl, reqLv, _, _, _, _, icon, sellPrice = pcall(fn, itemID)
    if not ok then
        return nil
    end
    return Safe.String(name), Safe.String(link), Safe.Int(quality), Safe.Int(ilvl), Safe.Int(reqLv), Safe.Int(icon), Safe.Int(sellPrice)
end

function Compat.GetSpellName(spellID)
    if _G.C_Spell and type(_G.C_Spell.GetSpellName) == "function" then
        return Safe.String(Safe.Call(_G.C_Spell.GetSpellName, spellID))
    end
    if type(_G.GetSpellInfo) == "function" then
        local ok, name = pcall(_G.GetSpellInfo, spellID)
        if ok then
            return Safe.String(name)
        end
    end
    return nil
end

function Compat.IsSpellKnown(spellID)
    if type(_G.IsPlayerSpell) == "function" then
        local ok, known = pcall(_G.IsPlayerSpell, spellID)
        if ok and Safe.Boolean(known, false) then
            return true
        end
    end
    if type(_G.IsSpellKnown) == "function" then
        local ok, known = pcall(_G.IsSpellKnown, spellID)
        if ok and Safe.Boolean(known, false) then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Unit / Creature GUID Parsing (Safe against Secret Values)
-- ---------------------------------------------------------------------------

function Compat.ExtractNpcID(unit)
    local guid = Safe.String(Safe.Call(_G.UnitGUID, unit))
    if not guid or guid == "" then
        return nil
    end
    -- Format: Creature-0-xxxx-xxxx-xxxx-<npcID>-<spawnUID>
    local unitType, _, _, _, _, npcIdStr = guid:match("^([^%-]+)%-([^%-]+)%-([^%-]+)%-([^%-]+)%-([^%-]+)%-(%d+)")
    if (unitType == "Creature" or unitType == "Pet" or unitType == "Vehicle") and npcIdStr then
        return tonumber(npcIdStr)
    end
    return nil
end

function Compat.GetPlayerPosition()
    if not (_G.C_Map and type(_G.C_Map.GetBestMapForUnit) == "function") then
        return nil, nil, nil
    end
    local mapID = Safe.Int(Safe.Call(_G.C_Map.GetBestMapForUnit, "player"))
    if not mapID then
        return nil, nil, nil
    end
    if type(_G.C_Map.GetPlayerMapPosition) ~= "function" then
        return mapID, nil, nil
    end
    local ok, pos = pcall(_G.C_Map.GetPlayerMapPosition, mapID, "player")
    if ok and pos and Safe.Readable(pos) and type(pos.GetXY) == "function" then
        local ok2, x, y = pcall(pos.GetXY, pos)
        x = ok2 and Safe.Number(x)
        y = ok2 and Safe.Number(y)
        if x and y then
            return mapID, x * 100, y * 100
        end
    end
    return mapID, nil, nil
end

function Compat.CalcMapDistance(mapA, xA, yA, mapB, xB, yB)
    if not mapA or not mapB then
        return 999999
    end
    if mapA == mapB and xA and yA and xB and yB then
        local dx = xA - xB
        local dy = yA - yB
        return sqrt(dx * dx + dy * dy)
    end
    local Zones = ns.Data and ns.Data.Zones
    local zA = Zones and Zones[mapA]
    local zB = Zones and Zones[mapB]
    if zA and zB and zA.c == zB.c and zA.c >= 0 then
        return 500 -- same continent, different zone
    end
    return 2000 -- different continent
end

-- ---------------------------------------------------------------------------
-- Optional Waypoint & Navigation Bridge (Native Waypoint + TomTom + Polestar)
-- ---------------------------------------------------------------------------

function Compat.SetWaypoint(mapID, x, y, title)
    mapID = Safe.Int(mapID)
    x = Safe.Number(x)
    y = Safe.Number(y)
    title = Safe.String(title, "PetBuddy 目标")
    if not mapID or not x or not y then
        Safe.Print("该目标暂无野外坐标（可能位于副本或待【野兽知识】扫描补全）。")
        return false
    end

    local setAny = false

    -- 1. Blizzard Native User Waypoint (16001 / 12.x engine supports C_Map.SetUserWaypoint)
    if _G.C_Map and type(_G.C_Map.CanSetUserWaypointOnMap) == "function"
        and type(_G.C_Map.SetUserWaypoint) == "function"
        and _G.UiMapPoint and type(_G.UiMapPoint.CreateFromCoordinates) == "function" then
        local okCan, canSet = pcall(_G.C_Map.CanSetUserWaypointOnMap, mapID)
        if okCan and Safe.Boolean(canSet, false) then
            local okPt, pt = pcall(_G.UiMapPoint.CreateFromCoordinates, mapID, x / 100, y / 100)
            if okPt and pt then
                pcall(_G.C_Map.SetUserWaypoint, pt)
                if _G.C_SuperTrack and type(_G.C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
                    pcall(_G.C_SuperTrack.SetSuperTrackedUserWaypoint, true)
                end
                setAny = true
            end
        end
    end

    -- 2. Optional TomTom bridge
    if _G.TomTom and type(_G.TomTom.AddWaypoint) == "function" then
        local ok = pcall(_G.TomTom.AddWaypoint, _G.TomTom, mapID, x / 100, y / 100, {
            title = title,
            persistent = false,
            minimap = true,
            world = true,
        })
        if ok then
            setAny = true
        end
    end

    -- 3. Optional Polestar waypoint / arrow bridge (if exposed)
    if _G.Polestar and type(_G.Polestar.SetWaypoint) == "function" then
        local ok = pcall(_G.Polestar.SetWaypoint, mapID, x, y, title)
        if ok then
            setAny = true
        end
    end

    -- Open map to target zone when Shift isn't held? No, just print crisp feedback with coordinates.
    local Zones = ns.Data and ns.Data.Zones
    local zName = (Zones and Zones[mapID] and Zones[mapID].zh) or ("Map " .. tostring(mapID))
    Safe.Print(format("已设置抓宠导航：%s — %s (%.1f, %.1f)%s",
        title, zName, x, y, setAny and "" or " [请打开地图查看坐标]"))
    return setAny
end

-- ---------------------------------------------------------------------------
-- Instance & Group Helpers
-- ---------------------------------------------------------------------------

function Compat.IsInDungeonOrRaid()
    if type(_G.IsInInstance) == "function" then
        local ok, inInst, instType = pcall(_G.IsInInstance)
        if ok and Safe.Boolean(inInst, false) then
            instType = Safe.String(instType)
            if instType == "party" or instType == "raid" then
                return true, instType
            end
        end
    end
    return false, nil
end

function Compat.IsInGroup()
    if type(_G.IsInRaid) == "function" and Safe.Boolean(Safe.Call(_G.IsInRaid), false) then
        return true, "raid"
    end
    if type(_G.IsInGroup) == "function" and Safe.Boolean(Safe.Call(_G.IsInGroup), false) then
        return true, "party"
    end
    return false, nil
end
