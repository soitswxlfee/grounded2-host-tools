-- Small helpers shared by the HIVEMIND scripts.
local U = {}

-- Absolute path of the mod folder (…\Mods\HostTools), from this file's own path.
do
    local src = debug.getinfo(1, "S").source or ""
    src = src:gsub("^@", ""):gsub("\\", "/")
    U.dir = src:match("^(.*)/[Ss]cripts/[^/]+$") or "Mods/HostTools"
end

function U.log(fmt, ...)
    local ok, msg = pcall(string.format, fmt, ...)
    print("[HIVEMIND] " .. (ok and msg or tostring(fmt)) .. "\n")
end

-- True when an Unreal object reference is usable.
function U.valid(o)
    if o == nil then return false end
    local ok, res = pcall(function() return o:IsValid() end)
    return ok and res == true
end

-- Converts FString / FText / FName / RemoteUnrealParam to a Lua string.
function U.str(v)
    if v == nil then return "" end
    local t = type(v)
    if t == "string" then return v end
    if t == "number" or t == "boolean" then return tostring(v) end
    local ok, r = pcall(function() return v:ToString() end)
    if ok and type(r) == "string" then return r end
    ok, r = pcall(function() return v:get():ToString() end)
    if ok and type(r) == "string" then return r end
    return tostring(v)
end

-- Runs fn on the game thread, logging (not throwing) any error.
function U.game(fn)
    ExecuteInGameThread(function()
        local ok, err = pcall(fn)
        if not ok then U.log("error: %s", tostring(err)) end
    end)
end

-- Values shared between UE4SS mods (each mod has its own Lua state).
function U.setShared(name, value)
    pcall(function() ModRef:SetSharedVariable(name, value) end)
end

function U.getShared(name)
    local ok, v = pcall(function() return ModRef:GetSharedVariable(name) end)
    return ok and v or nil
end

function U.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function U.lerp(a, b, t) return a + (b - a) * t end

function U.lerpColor(a, b, t)
    return { R = U.lerp(a.R, b.R, t), G = U.lerp(a.G, b.G, t), B = U.lerp(a.B, b.B, t), A = U.lerp(a.A, b.A, t) }
end

-- Ease-out cubic.
function U.ease(t) return 1 - (1 - t) ^ 3 end

-- Wall-clock seconds (clock() is wall time on Windows).
function U.now() return os.clock() end

-- Steps through a list of choices. Returns the next value.
function U.cycle(list, current, d)
    local idx = 1
    for i, v in ipairs(list) do if v == current then idx = i end end
    return list[U.clamp(idx + d, 1, #list)]
end

-- Serialises plain Lua data (tables, strings, numbers, booleans) to source.
function U.serialize(v, indent)
    indent = indent or ""
    local t = type(v)
    if t == "string" then return string.format("%q", v) end
    if t == "number" or t == "boolean" then return tostring(v) end
    if t ~= "table" then return "nil" end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local inner = indent .. "  "
    local parts = {}
    for _, k in ipairs(keys) do
        local key = type(k) == "number" and ("[" .. k .. "]") or ("[" .. string.format("%q", tostring(k)) .. "]")
        parts[#parts + 1] = inner .. key .. " = " .. U.serialize(v[k], inner)
    end
    if #parts == 0 then return "{}" end
    return "{\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "}"
end

-- Case-insensitive "contains".
function U.matches(text, query)
    if not query or query == "" then return true end
    return string.find(string.lower(text), string.lower(query), 1, true) ~= nil
end

-- "Ant_Soldier_Black" -> "Ant Soldier Black", "BowSpiderOrb" -> "Bow Spider Orb".
function U.pretty(name)
    local s = name:gsub("_C$", ""):gsub("^BP_", ""):gsub("_", " ")
    s = s:gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2")
    return (s:gsub("%s+", " "))
end

return U
