-- PetBuddy Core/Safe.lua
-- Single source of truth for Interface 16001 (WoW: Forever / 12.x engine)
-- secret-value, combat-lockdown, and protected-frame defensive primitives.

local ADDON_NAME, ns = ...
ns = ns or {}
_G.PetBuddy = ns
ns.ADDON_NAME = ADDON_NAME or "PetBuddy"

local Safe = {}
ns.Safe = Safe

local pcall = pcall
local type = type
local tostring = tostring
local math_floor = math.floor
local math_huge = math.huge

function Safe.Readable(value)
    local fn = _G.issecretvalue
    if type(fn) ~= "function" then
        return true
    end
    local ok, isSecret = pcall(fn, value)
    return ok and not isSecret
end

function Safe.IsSecret(value)
    return not Safe.Readable(value)
end

function Safe.String(value, default)
    if value == nil or not Safe.Readable(value) then
        return default
    end
    if type(value) ~= "string" then
        return default
    end
    return value
end

function Safe.CleanText(value, default)
    local s = Safe.String(value)
    if not s then
        return default or ""
    end
    local cleaned = s:gsub("|", "||"):gsub("[\r\n]", " ")
    if cleaned == "" and default ~= nil then
        return default
    end
    return cleaned
end

function Safe.Number(value, default)
    if value == nil or not Safe.Readable(value) then
        return default
    end
    if type(value) ~= "number" then
        return default
    end
    if value ~= value or value == math_huge or value == -math_huge then
        return default
    end
    return value
end

function Safe.Int(value, default)
    local n = Safe.Number(value)
    if not n then
        return default
    end
    return math_floor(n)
end

function Safe.Boolean(value, default)
    if value == nil or not Safe.Readable(value) then
        return default
    end
    if type(value) ~= "boolean" then
        return default
    end
    return value
end

function Safe.Call(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, r1 = pcall(fn, ...)
    if ok and Safe.Readable(r1) then
        return r1
    end
    return nil
end

function Safe.CallMulti(fn, ...)
    if type(fn) ~= "function" then
        return false
    end
    return pcall(fn, ...)
end

function Safe.InCombat()
    local fn = _G.InCombatLockdown
    if type(fn) ~= "function" then
        return false
    end
    local ok, locked = pcall(fn)
    if not ok or not Safe.Readable(locked) then
        return true -- fail-closed to prevent taint
    end
    return locked == true
end

function Safe.SafeFrame(obj)
    if not obj or not Safe.Readable(obj) then
        return false
    end
    if type(obj.IsForbidden) == "function" then
        local ok, forbidden = pcall(obj.IsForbidden, obj)
        if not ok or not Safe.Readable(forbidden) or forbidden then
            return false
        end
    end
    return true
end

function Safe.PlayerClass()
    local fn = _G.UnitClass
    if type(fn) ~= "function" then
        return nil, nil
    end
    local ok, localized, token = pcall(fn, "player")
    if not ok then
        return nil, nil
    end
    token = Safe.String(token)
    localized = Safe.String(localized)
    return token, localized
end

function Safe.IsHunter()
    local token = Safe.PlayerClass()
    return token == "HUNTER"
end

function Safe.PlayerKey()
    local name = Safe.Call(_G.UnitName, "player")
    local realm = Safe.Call(_G.GetRealmName)
    name = Safe.String(name)
    realm = Safe.String(realm)
    if name and name ~= "" then
        if realm and realm ~= "" then
            return name .. "-" .. realm
        end
        return name
    end
    return "Unknown"
end

function Safe.Print(msg)
    local text = "|cffE08E45[PetBuddy]|r " .. tostring(msg or "")
    if _G.DEFAULT_CHAT_FRAME and type(_G.DEFAULT_CHAT_FRAME.AddMessage) == "function" then
        pcall(_G.DEFAULT_CHAT_FRAME.AddMessage, _G.DEFAULT_CHAT_FRAME, text)
    elseif type(_G.print) == "function" then
        _G.print(text)
    end
end
