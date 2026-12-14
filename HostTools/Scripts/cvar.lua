-- Console variables: read, set, remember the original value, restore.
-- Shared by HIVEMIND (F7) and HIVEMIND Graphics (F8). Values are set with
-- console priority, which beats ini and game-setting values.
local U = require("util")
local S = require("store")

local P = {}

local cvCache = {} -- name -> { value, at }; pages read the same variables every redraw

local KSL = nil
local function ksl()
    if not U.valid(KSL) then KSL = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end
    return KSL
end

-- Cached for half a second: FindAllOf walks every controller object.
local pcCache, pcAt = nil, -100
local function localPC()
    local now = U.now()
    if now - pcAt < 0.5 and (pcCache == nil or U.valid(pcCache)) then return pcCache end
    pcCache, pcAt = nil, now
    for _, pc in ipairs(FindAllOf("PlayerController") or {}) do
        if U.valid(pc) and pc:IsLocalController() then pcCache = pc; break end
    end
    return pcCache
end
P.localPC = localPC

function P.exec(cmd)
    cvCache = {}
    local pc = localPC()
    local ctx = pc or FindFirstOf("GameInstance")
    if not U.valid(ctx) then return false end
    local ok = pcall(function() ksl():ExecuteConsoleCommand(ctx, cmd, pc) end)
    return ok
end

-- Current value as a string, or nil if the game has no such variable.
function P.get(name)
    local c = cvCache[name]
    if c and U.now() - c.at < 1.0 then return c.value end
    local ok, v = pcall(function() return ksl():GetConsoleVariableStringValue(name) end)
    local s = ok and U.str(v) or ""
    if s == "" then s = nil end
    cvCache[name] = { value = s, at = U.now() }
    return s
end

P.orig = {}   -- name -> value before HIVEMIND changed it

function P.set(name, value)
    if P.orig[name] == nil then
        local cur = P.get(name)
        if cur == nil then return false end
        P.orig[name] = cur
    end
    return P.exec(name .. " " .. tostring(value))
end

function P.restore(name)
    local o = P.orig[name]
    if o == nil then return end
    P.exec(name .. " " .. o)
    P.orig[name] = nil
end

-- On/off console variables (the game's hidden switches). nil if missing.
function P.flag(name)
    local v = P.get(name)
    if v == nil then return nil end
    local n = tonumber(v)
    if n ~= nil then return n ~= 0 end
    return v:lower() == "true"
end

function P.setFlag(name, on, label)
    if P.get(name) == nil then return false, (label or name) .. " isn't in this version of the game" end
    P.set(name, on and 1 or 0)
    return true, string.format("%s %s", label or name, on and "on" or "off")
end

return P
