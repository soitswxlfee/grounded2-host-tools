-- Performance tweaks. Every tweak here is a console variable the game already
-- has. None of them lowers a graphics setting: they turn on features the game
-- ships but hides (frame generation, newer DLSS models), or change how work is
-- scheduled (threads, memory, garbage collection) so frames come out sooner and
-- more evenly.
--
-- Values are set with console priority, which beats ini and game-setting values.
-- The value each variable had before HIVEMIND first touched it is kept, so
-- "Restore" puts the game back exactly as it was.
local U = require("util")
local S = require("store")

local P = {}

local KSL = nil
local function ksl()
    if not U.valid(KSL) then KSL = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end
    return KSL
end

local function localPC()
    for _, pc in ipairs(FindAllOf("PlayerController") or {}) do
        if U.valid(pc) and pc:IsLocalController() then return pc end
    end
    return nil
end

function P.exec(cmd)
    cvCache = {}
    local pc = localPC()
    local ctx = pc or FindFirstOf("GameInstance")
    if not U.valid(ctx) then return false end
    local ok = pcall(function() ksl():ExecuteConsoleCommand(ctx, cmd, pc) end)
    return ok
end

-- Current value as a string, or nil if the game has no such variable.
local cvCache = {} -- name -> { value, at }; pages read the same variables every redraw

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

------------------------------------------------------------------------
-- Tweaks
------------------------------------------------------------------------

-- kind "switch": cvars set while on, restored when off.
-- kind "choice": one cvar, a list of { label, value }; the first entry means
-- "leave it to the game" and restores the original.
P.TWEAKS = {
    -- Hidden features ------------------------------------------------------
    { id = "dlssg", group = "frame", kind = "switch", label = "DLSS Frame Generation",
      cvars = { ["r.Streamline.DLSSG.Enable"] = 1 },
      note = "RTX 40 or 50 series. Set the game's upscaler to DLSS and turn V-Sync off. Adds one generated frame per real frame." },
    { id = "fsrfg", group = "frame", kind = "switch", label = "FSR Frame Generation (any GPU)",
      cvars = { ["r.FidelityFX.FI.Enabled"] = 1 },
      note = "Set the game's upscaler to FSR first. Don't use with DLSS Frame Generation." },
    { id = "dlssmodel", group = "image", kind = "choice", label = "DLSS model",
      cvar = "r.NGX.DLSS.Preset",
      choices = { { "Game default", nil }, { "Transformer (preset K)", 11 }, { "Transformer (preset J)", 10 }, { "CNN (preset E)", 5 } },
      note = "The game ships DLSS 310, which has the newer transformer model. It is much sharper, so you can drop one DLSS quality step and keep the same image." },

    -- Scheduling: no visual change ----------------------------------------
    { id = "anim", group = "cpu", kind = "switch", label = "Animate creatures on all CPU cores",
      cvars = { ["a.ParallelAnimUpdate"] = 1, ["a.ParallelAnimEvaluation"] = 1, ["a.ParallelAnimInterpolation"] = 1 },
      note = "Moves creature and player animation off the game thread. Helps most in big fights and raids." },
    { id = "gc", group = "cpu", kind = "switch", label = "Fewer clean-up hitches",
      cvars = { ["gc.TimeBetweenPurgingPendingKillObjects"] = 180, ["s.ForceGCAfterLevelStreamedOut"] = 0,
                ["s.ContinuouslyIncrementalGCWhileLevelsPendingPurge"] = 0 },
      note = "Runs Unreal's memory clean-up less often and not every time part of the yard unloads. Uses a little more RAM." },
    { id = "pool", group = "cpu", kind = "choice", label = "Texture streaming pool",
      cvar = "r.Streaming.PoolSize",
      choices = { { "Game default", nil }, { "3 GB", 3072 }, { "4 GB", 4096 }, { "6 GB", 6144 } },
      note = "More room for textures, so they don't stream out and back in as you turn. 4 GB suits a 12 GB card." },
    { id = "grass", group = "cpu", kind = "switch", label = "Build grass in the background",
      cvars = { ["grass.MaxAsyncTasks"] = 8, ["grass.GrassMap.UseAsyncFetch"] = 1 },
      note = "Lets the game build grass on more threads at once, so running through the yard stutters less." },

    { id = "markers", group = "cpu", kind = "switch", label = "Lighter quest-marker scanning",
      cvars = { ["hud.MarkerTagActorsPerUpdate"] = 600 },
      note = "Quest markers that point at the nearest of something check 4,000 actors per update by default. 600 does the same job over a few more frames." },

    -- Beyond the game's own maximum (these cost frames) -------------------
    { id = "viewdist", group = "beyond", kind = "choice", label = "View distance", cvar = "r.ViewDistanceScale",
      choices = { { "Game setting", nil }, { "x1.5", 1.5 }, { "x2", 2 }, { "x3", 3 } },
      note = "How far away objects and creatures stay drawn." },
    { id = "foliagedist", group = "beyond", kind = "choice", label = "Plant and grass draw distance",
      cvarList = { "foliage.LODDistanceScale", "grass.CullDistanceScale" },
      choices = { { "Game setting", nil }, { "x1.5", 1.5 }, { "x2", 2 }, { "x3", 3 } },
      note = "Pushes plant detail and grass out further, so the yard doesn't pop in as you walk." },
    { id = "grass", group = "beyond", kind = "choice", label = "Grass density", cvar = "grass.densityScale",
      choices = { { "Game setting", nil }, { "x1.25", 1.25 }, { "x1.5", 1.5 }, { "x2", 2 } },
      note = "Thicker grass. In a game set in a lawn, this is one of the biggest visual changes." },
    { id = "meshdetail", group = "beyond", kind = "choice", label = "Object detail at distance", cvar = "r.StaticMeshLODDistanceScale",
      choices = { { "Game setting", nil }, { "High", 0.75 }, { "Very high", 0.5 }, { "Maximum", 0.25 } },
      note = "Keeps the detailed version of rocks, plants and props further away." },
    { id = "creaturedetail", group = "beyond", kind = "choice", label = "Creature detail", cvar = "r.SkeletalMeshLODBias",
      choices = { { "Game setting", nil }, { "+1", -1 }, { "Maximum", -2 } },
      note = "Uses more detailed creature and character models." },
    { id = "nanite", group = "beyond", kind = "choice", label = "Nanite detail", cvar = "r.Nanite.MaxPixelsPerEdge",
      choices = { { "Game setting", nil }, { "Sharper", 0.75 }, { "Maximum", 0.5 } },
      note = "Finer geometry on Nanite meshes." },
    { id = "landscape", group = "beyond", kind = "choice", label = "Ground detail", cvar = "r.LandscapeLODDistributionScale",
      choices = { { "Game setting", nil }, { "x2", 2 }, { "x3", 3 } },
      note = "Keeps the ground surface detailed further out." },
    { id = "shadowres", group = "beyond", kind = "choice", label = "Shadow sharpness",
      cvarList = { "r.Shadow.Virtual.ResolutionLodBiasDirectional", "r.Shadow.Virtual.ResolutionLodBiasLocal" },
      choices = { { "Game setting", nil }, { "Sharper", -0.5 }, { "Very sharp", -1 }, { "Maximum", -1.5 } },
      note = "Higher resolution shadows from the sun and lamps." },
    { id = "shadowdist", group = "beyond", kind = "choice", label = "Shadow distance", cvar = "r.Shadow.DistanceScale",
      choices = { { "Game setting", nil }, { "x1.5", 1.5 }, { "x2", 2 } },
      note = "Shadows drawn further away." },
    { id = "lights", group = "beyond", kind = "choice", label = "Light draw distance", cvar = "r.LightMaxDrawDistanceScale",
      choices = { { "Game setting", nil }, { "x2", 2 }, { "x4", 4 } },
      note = "Lamps, fireflies and glowing things light the world from further away." },
    { id = "giquality", group = "beyond", kind = "choice", label = "Global illumination quality",
      cvar = "r.Lumen.ScreenProbeGather.DownsampleFactor",
      choices = { { "Game setting", nil }, { "High", 12 }, { "Very high", 8 } },
      note = "Denser bounce lighting. Turn on global illumination in the game's settings first, or this does nothing." },
    { id = "reflections", group = "beyond", kind = "choice", label = "Reflection resolution",
      cvar = "r.Lumen.Reflections.DownsampleFactor",
      choices = { { "Game setting", nil }, { "Full", 1 } },
      note = "Full-resolution reflections on water and shiny surfaces. Needs global illumination on." },
    { id = "fog", group = "beyond", kind = "choice", label = "Fog and light shaft detail",
      cvarList = { "r.VolumetricFog.GridPixelSize" },
      choices = { { "Game setting", nil }, { "High", 6 }, { "Maximum", 4 } },
      note = "Smoother volumetric fog and light shafts, without the blocky edges." },
    { id = "sky", group = "beyond", kind = "choice", label = "Sky quality", cvar = "r.SkyAtmosphere.SampleCountMax",
      choices = { { "Game setting", nil }, { "High", 32 }, { "Maximum", 64 } },
      note = "Smoother sky and sunset colours." },
    { id = "aniso", group = "beyond", kind = "choice", label = "Texture filtering", cvar = "r.MaxAnisotropy",
      choices = { { "Game setting", nil }, { "16x", 16 } },
      note = "Keeps ground textures sharp at an angle. Almost free on your card." },
    { id = "contact", group = "beyond", kind = "choice", label = "Contact shadows", cvar = "r.ContactShadows",
      choices = { { "Game setting", nil }, { "On", 1 } },
      note = "Small shadows where things touch the ground." },
    { id = "dof", group = "beyond", kind = "choice", label = "Depth of field", cvar = "r.DepthOfFieldQuality",
      choices = { { "Game setting", nil }, { "Off", 0 } },
      note = "Turns off the background blur everywhere, including scenes where the game's own setting doesn't reach." },
    { id = "sharpen", group = "beyond", kind = "choice", label = "Sharpening", cvar = "r.Tonemapper.Sharpen",
      choices = { { "Game setting", nil }, { "Light", 0.4 }, { "Medium", 0.8 }, { "Strong", 1.2 } },
      note = "Counters the softness of upscaling." },

    -- Hardware ray tracing. Only offered when the game started with ray
    -- tracing support (r.RayTracing=1, which also means its RT shaders were
    -- cooked). Turning RT on without them can crash, so it stays locked.
    { id = "hwrt", group = "rt", kind = "switch", label = "Hardware ray traced lighting", requiresRT = true,
      cvars = { ["r.RayTracing.Enable"] = 1, ["r.Lumen.HardwareRayTracing"] = 1 },
      note = "Lumen global illumination traced on your RTX cores instead of in software: more accurate bounce light and fewer light leaks. Needs global illumination on in the game's settings." },
    { id = "hwrtrefl", group = "rt", kind = "switch", label = "Ray traced reflections", requiresRT = true,
      cvars = { ["r.RayTracing.Enable"] = 1, ["r.Lumen.HardwareRayTracing"] = 1, ["r.Lumen.Reflections.HardwareRayTracing"] = 1 },
      note = "Reflections on water and shiny surfaces traced on the RTX cores." },
    { id = "hwrtlight", group = "rt", kind = "choice", label = "Ray traced reflection lighting", requiresRT = true,
      cvar = "r.Lumen.HardwareRayTracing.LightingMode",
      choices = { { "Game setting", nil }, { "Hit lighting (best)", 2 } },
      note = "Lights reflections properly instead of from the cached scene. Heavy: pair with frame generation." },
    { id = "rtshadows", group = "rt", kind = "switch", label = "Ray traced shadows", requiresRT = true,
      cvars = { ["r.RayTracing.Enable"] = 1, ["r.RayTracing.Shadows"] = 1 },
      note = "Physically soft shadows that widen with distance. Heavy." },

    -- Frame pacing ----------------------------------------------------------
    { id = "fpscap", group = "pace", kind = "choice", label = "Frame cap",
      cvar = "t.MaxFPS",
      choices = { { "Game setting", nil }, { "Off", 0 }, { "60", 60 }, { "90", 90 }, { "117 (120 Hz VRR)", 117 },
                  { "141 (144 Hz VRR)", 141 }, { "162 (165 Hz VRR)", 162 }, { "237 (240 Hz VRR)", 237 } },
      note = "On a G-Sync or FreeSync screen, a cap just under the refresh rate gives the smoothest frames." },
}

P.GROUPS = {
    { id = "frame", label = "Frame generation (hidden by the game)" },
    { id = "image", label = "Sharper image at the same FPS" },
    { id = "cpu", label = "Smoother frames (no visual change)" },
    { id = "beyond", label = "Beyond the game's max (costs FPS)" },
    { id = "rt", label = "Hardware ray tracing (RTX)" },
    { id = "pace", label = "Frame pacing" },
}

-- Which tweaks the "recommended" button turns on.
P.RECOMMENDED = { anim = true, gc = true, grass = true, markers = true, pool = 4096, dlssmodel = 11 }

function P.byId(id)
    for _, t in ipairs(P.TWEAKS) do if t.id == id then return t end end
    return nil
end

-- Saved state: S.data.perf = { [id] = true | value }
local function saved()
    local p = S.get("perf")
    if type(p) ~= "table" then p = {}; S.data.perf = p end
    return p
end

-- Does the running game have every variable this tweak needs?
-- Did the game start with ray tracing support? r.RayTracing is read-only
-- after startup, so this can't be switched on from here.
function P.rtSupported()
    local v = P.get("r.RayTracing")
    return v ~= nil and tonumber(v) ~= nil and tonumber(v) > 0
end

function P.rtStatus()
    local v = P.get("r.RayTracing")
    if v == nil then return "Unknown" end
    if P.rtSupported() then return "Supported in this build" end
    return "Not built into this game (r.RayTracing=" .. v .. ")"
end

function P.available(t)
    if t.requiresRT and not P.rtSupported() then return false end
    if t.kind == "choice" then
        for _, name in ipairs(t.cvarList or { t.cvar }) do
            if P.get(name) == nil then return false end
        end
        return true
    end
    for name in pairs(t.cvars) do
        if P.get(name) == nil then return false end
    end
    return true
end

local function applySwitch(t, on)
    for name, v in pairs(t.cvars) do
        if on then P.set(name, v) else P.restore(name) end
    end
end

local function applyChoice(t, value)
    for _, name in ipairs(t.cvarList or { t.cvar }) do
        if value == nil then P.restore(name) else P.set(name, value) end
    end
end

function P.isOn(t) return saved()[t.id] == true end

function P.choiceLabel(t)
    local v = saved()[t.id]
    for _, c in ipairs(t.choices) do
        if c[2] == v then return c[1] end
    end
    return t.choices[1][1]
end

function P.setSwitch(t, on)
    if not P.available(t) then return false, t.label .. " isn't in this version of the game" end
    applySwitch(t, on)
    saved()[t.id] = on or nil
    S.save()
    return true, string.format("%s %s", t.label, on and "on" or "off")
end

function P.stepChoice(t, d)
    local v = saved()[t.id]
    local idx = 1
    for i, c in ipairs(t.choices) do if c[2] == v then idx = i end end
    idx = ((idx - 1 + d) % #t.choices) + 1
    local value = t.choices[idx][2]
    if not P.available(t) then return end
    applyChoice(t, value)
    saved()[t.id] = value
    S.save()
end

-- Re-applies everything saved. Run after each map load, because the game
-- re-applies its own graphics settings then.
function P.applySaved()
    local n = 0
    for _, t in ipairs(P.TWEAKS) do
        local v = saved()[t.id]
        if v ~= nil and P.available(t) then
            if t.kind == "switch" and v == true then applySwitch(t, true); n = n + 1 end
            if t.kind == "choice" then applyChoice(t, v); n = n + 1 end
        end
    end
    return n
end

function P.applyRecommended()
    local p = saved()
    for id, v in pairs(P.RECOMMENDED) do
        local t = P.byId(id)
        if t and P.available(t) then
            if t.kind == "switch" then applySwitch(t, true); p[id] = true
            else applyChoice(t, v); p[id] = v end
        end
    end
    S.save()
    return true, "Recommended tweaks on"
end

-- "Ultra+": a strong set of beyond-max values that a 40-series card handles
-- with frame generation on.
P.ULTRA_PLUS = { viewdist = 2, foliagedist = 2, grass = 1.25, meshdetail = 0.5, creaturedetail = -1,
    nanite = 0.75, landscape = 2, shadowres = -1, shadowdist = 1.5, lights = 2, giquality = 12, fog = 6,
    sky = 32, aniso = 16, contact = 1, sharpen = 0.4, reflections = 1, dof = 0 }

function P.applyUltraPlus()
    local p = saved()
    local n = 0
    for id, v in pairs(P.ULTRA_PLUS) do
        local t = P.byId(id)
        if t and P.available(t) then applyChoice(t, v); p[id] = v; n = n + 1 end
    end
    S.save()
    return true, string.format("Ultra+ on (%d settings)", n)
end

function P.restoreAll()
    for name in pairs(P.orig) do P.restore(name) end
    S.data.perf = {}
    S.save()
    return true, "Game settings restored"
end

------------------------------------------------------------------------
-- Status
------------------------------------------------------------------------

-- Frame rate from the engine's own frame time, smoothed. Generated frames
-- are not counted: this is the real rendered rate.
local fpsAvg = nil
function P.sampleFps()
    local pc = localPC()
    if not pc then return end
    local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local ok, dt = pcall(function() return gs:GetWorldDeltaSeconds(pc) end)
    local ok2, dil = pcall(function() return gs:GetGlobalTimeDilation(pc) end)
    if not ok or not dt or dt <= 0 then return end
    if ok2 and dil and dil > 0 then dt = dt / dil end
    local f = 1.0 / dt
    fpsAvg = fpsAvg and (fpsAvg * 0.8 + f * 0.2) or f
end

function P.fps() return fpsAvg end

local SUPPORT = {
    [0] = "Supported", [1] = "Not supported", [2] = "Needs an RTX 40 or 50 series card",
    [3] = "Update your NVIDIA driver", [4] = "Update Windows", [5] = "Turn on hardware-accelerated GPU scheduling in Windows",
    [6] = "Needs DirectX 12", [7] = "Not built into this game", [8] = "A capture tool is blocking it",
}

function P.frameGenStatus()
    local lib = StaticFindObject("/Script/StreamlineBlueprint.Default__StreamlineLibrary")
    if not U.valid(lib) then return "Unknown" end
    local ok, s = pcall(function() return lib:QueryStreamlineFeatureSupport(0) end)
    if not ok or s == nil then return "Unknown" end
    return SUPPORT[tonumber(s)] or ("Code " .. tostring(s))
end

return P
