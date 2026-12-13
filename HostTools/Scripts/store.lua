-- Persistent settings, saved as a Lua table next to the mod (HostTools/settings.lua).
local U = require("util")

local S = {}
local PATH = U.dir .. "/settings.lua"

local DEFAULTS = {
    theme = "Amber",
    scale = 1.0,
    animations = true,
    remember = true,
    esp = false,
    espDistance = true,
    espHealth = true,
    hotkeys = {},   -- action id -> UE4SS Key name (e.g. "F2", "NUM_ONE")
    favourites = {},-- "item:<cat>:<row>" / "buff:<cat>:<row>" -> true
    profiles = {},  -- name -> { flags }
    spots = {},     -- list of { name, X, Y, Z }
    me = {},        -- remembered switches for the local player
    perf = {},      -- performance tweak id -> true | chosen value
    perfAuto = true,-- re-apply performance tweaks after every load
}

local function copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
end

S.data = copy(DEFAULTS)

function S.load()
    local f = io.open(PATH, "r")
    if not f then return end
    local txt = f:read("*a")
    f:close()
    local chunk = load("return " .. txt, "settings", "t", {})
    if not chunk then U.log("settings file unreadable, using defaults"); return end
    local ok, t = pcall(chunk)
    if not ok or type(t) ~= "table" then return end
    for k, v in pairs(DEFAULTS) do
        if t[k] == nil then t[k] = copy(v) end
    end
    S.data = t
end

function S.save()
    local f = io.open(PATH, "w")
    if not f then U.log("could not write %s", PATH); return end
    f:write(U.serialize(S.data))
    f:close()
end

function S.get(k) return S.data[k] end

function S.set(k, v)
    S.data[k] = v
    S.save()
end

function S.reset()
    S.data = copy(DEFAULTS)
    S.save()
end

S.load()
return S
