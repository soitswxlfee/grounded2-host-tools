-- HIVEMIND Graphics extras: colour and look (a post-process volume of our
-- own), field of view, photo mode limits, and situational profiles.
local U = require("util")
local S = require("store")
local P = require("tweaks")

local X = {}

local function pc() return P.localPC() end
local function pawn()
    local c = pc()
    if not c then return nil end
    local p = c.Pawn
    if U.valid(p) then return p end
    return nil
end

local function gameState()
    local gs = FindFirstOf("SurvivalGameState")
    if U.valid(gs) then return gs end
    return nil
end

-- The game's own cheat manager (host only), for HUD and time of day.
function X.cheat(fn, ...)
    local c = pc()
    if not c then return false, "No player" end
    local cm = c.CheatManager
    if not U.valid(cm) then
        local cls = StaticFindObject("/Script/Maine.SurvivalCheatManager")
        if U.valid(cls) then
            cm = StaticConstructObject(cls, c)
            if U.valid(cm) then c.CheatManager = cm end
        end
    end
    if not U.valid(cm) then return false, "Cheat manager unavailable" end
    local args = { ... }
    local ok, err = pcall(function() cm[fn](cm, table.unpack(args)) end)
    if not ok then U.log("cheat %s failed: %s", fn, tostring(err)); return false, "That didn't work here" end
    return true
end

------------------------------------------------------------------------
-- Look: colour grading through an unbound post-process volume that sits
-- on top of the game's own (higher priority). Values live in S.data.look.
------------------------------------------------------------------------

-- Each look setting: key, label, default (the engine's neutral value),
-- list of values, how to write it into FPostProcessSettings.
X.LOOK = {
    { key = "saturation", label = "Saturation", neutral = 1.0, list = { 0, 0.5, 0.75, 0.9, 1.0, 1.1, 1.2, 1.35, 1.5 },
      fmt = function(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end,
      apply = function(s, v) s.bOverride_ColorSaturation = true; s.ColorSaturation = { X = v, Y = v, Z = v, W = 1.0 } end,
      note = "Colour strength. 0 is black and white." },
    { key = "contrast", label = "Contrast", neutral = 1.0, list = { 0.8, 0.9, 1.0, 1.05, 1.1, 1.2, 1.3 },
      fmt = function(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end,
      apply = function(s, v) s.bOverride_ColorContrast = true; s.ColorContrast = { X = v, Y = v, Z = v, W = 1.0 } end,
      note = "Difference between dark and bright areas." },
    { key = "warmth", label = "Warmth", neutral = 6500, list = { 4500, 5500, 6000, 6500, 7000, 7500, 8500 },
      fmt = function(v) return v < 6500 and "Cooler" .. string.rep(" -", math.floor((6500 - v) / 500)) or (v > 6500 and "Warmer" .. string.rep(" +", math.floor((v - 6500) / 500)) or "Neutral") end,
      apply = function(s, v) s.bOverride_WhiteTemp = true; s.WhiteTemp = v end,
      note = "White balance. Lower is cooler and bluer, higher is warmer and golden." },
    { key = "brightness", label = "Brightness", neutral = 0.0, list = { -1, -0.5, -0.25, 0, 0.25, 0.5, 1 },
      fmt = function(v) return string.format("%+.2f", v) end,
      apply = function(s, v) s.bOverride_AutoExposureBias = true; s.AutoExposureBias = v end,
      note = "Exposure bias in stops." },
    { key = "vignette", label = "Vignette", neutral = 0.4, list = { 0, 0.2, 0.4, 0.6, 0.8 },
      fmt = function(v) return v == 0 and "Off" or string.format("%.1f", v) end,
      apply = function(s, v) s.bOverride_VignetteIntensity = true; s.VignetteIntensity = v end,
      note = "Darkened screen edges." },
    { key = "grain", label = "Film grain", neutral = 0.0, list = { 0, 0.1, 0.25, 0.5 },
      fmt = function(v) return v == 0 and "Off" or string.format("%.2f", v) end,
      apply = function(s, v) s.bOverride_FilmGrainIntensity = true; s.FilmGrainIntensity = v end,
      note = "Film grain noise." },
    { key = "fringe", label = "Chromatic aberration", neutral = 0.0, list = { 0, 0.25, 0.5, 1 },
      fmt = function(v) return v == 0 and "Off" or string.format("%.2f", v) end,
      apply = function(s, v) s.bOverride_SceneFringeIntensity = true; s.SceneFringeIntensity = v end,
      note = "Colour fringing at the screen edges." },
    { key = "bloom", label = "Bloom", neutral = 0.675, list = { 0, 0.3, 0.675, 1, 1.5 },
      fmt = function(v) return v == 0 and "Off" or string.format("%.2f", v) end,
      apply = function(s, v) s.bOverride_BloomIntensity = true; s.BloomIntensity = v end,
      note = "Glow around bright lights." },
}

X.LOOK_PRESETS = {
    { "Natural", {} },
    { "Vivid", { saturation = 1.2, contrast = 1.1, vignette = 0.2 } },
    { "Golden hour", { saturation = 1.1, warmth = 7500, contrast = 1.05, bloom = 1, vignette = 0.4 } },
    { "Cool morning", { saturation = 0.9, warmth = 5500, contrast = 1.05 } },
    { "Cinematic", { saturation = 0.9, contrast = 1.2, vignette = 0.6, grain = 0.1, warmth = 6000 } },
    { "Clean (no filters)", { vignette = 0, grain = 0, fringe = 0, bloom = 0.3 } },
    { "Noir", { saturation = 0, contrast = 1.3, vignette = 0.6, grain = 0.25 } },
}

local function looks()
    local l = S.get("look")
    if type(l) ~= "table" then l = {}; S.data.look = l end
    return l
end

function X.lookValue(item) local v = looks()[item.key]; if v == nil then return item.neutral end; return v end
function X.lookIsSet(item) return looks()[item.key] ~= nil end

local volume = nil
local function ensureVolume()
    if U.valid(volume) then return volume end
    local c = pc()
    if not c then return nil end
    local cls = StaticFindObject("/Script/Engine.PostProcessVolume")
    local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    if not U.valid(cls) or not U.valid(gs) then return nil end
    local xf = { Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 }, Translation = { X = 0.0, Y = 0.0, Z = 0.0 }, Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 } }
    local ok, v = pcall(function()
        local a = gs:BeginDeferredActorSpawnFromClass(c, cls, xf, 1, nil, 0)
        gs:FinishSpawningActor(a, xf, 0)
        return a
    end)
    if not ok or not U.valid(v) then U.log("could not create the look volume"); return nil end
    v.bUnbound = true
    v.Priority = 100000.0
    v.BlendWeight = 1.0
    volume = v
    return v
end

-- Writes every look value into our volume; untouched values stay off so the
-- game's own post-processing shows through.
function X.applyLook()
    local l = looks()
    local any = next(l) ~= nil
    if not any and not U.valid(volume) then return true end
    local v = ensureVolume()
    if not v then return false, "Load into a world first" end
    local ok, err = pcall(function()
        local s = v.Settings
        for _, item in ipairs(X.LOOK) do
            local val = l[item.key]
            if val ~= nil then item.apply(s, val)
            else pcall(function() s["bOverride_" .. ({ saturation = "ColorSaturation", contrast = "ColorContrast", warmth = "WhiteTemp",
                brightness = "AutoExposureBias", vignette = "VignetteIntensity", grain = "FilmGrainIntensity",
                fringe = "SceneFringeIntensity", bloom = "BloomIntensity" })[item.key]] = false end) end
        end
    end)
    if not ok then U.log("look: %s", tostring(err)); return false, "Couldn't apply the look" end
    return true
end

function X.stepLook(item, d)
    local cur = X.lookValue(item)
    local v = U.cycle(item.list, cur, d)
    looks()[item.key] = (math.abs(v - item.neutral) < 1e-6) and nil or v
    S.save()
    return X.applyLook()
end

function X.applyLookPreset(preset)
    S.data.look = {}
    for k, v in pairs(preset[2]) do S.data.look[k] = v end
    S.save()
    local ok, msg = X.applyLook()
    if ok then return true, "Look: " .. preset[1] end
    return ok, msg
end

function X.resetLook()
    S.data.look = {}
    S.save()
    X.applyLook()
    return true, "Look reset to the game's own"
end

------------------------------------------------------------------------
-- Field of view: the game's own FOV setting, pushed past the slider.
------------------------------------------------------------------------

X.FOV_LIST = { 70, 80, 90, 95, 100, 105, 110, 115, 120, 130 }

local function userSettings()
    local s = FindFirstOf("MaineGameUserSettings")
    if U.valid(s) then return s end
    return nil
end

function X.currentFov()
    local s = userSettings()
    if not s then return nil end
    local ok, v = pcall(function() return s.CustomFieldOfView end)
    return ok and tonumber(v) or nil
end

function X.applyFov()
    local want = S.get("fov")
    if want == nil then return true end
    local s = userSettings()
    if not s then return false, "Settings not ready" end
    local cur = X.currentFov()
    if cur and math.abs(cur - want) < 0.01 then return true end
    pcall(function() s.CustomFieldOfView = want + 0.0 end)
    pcall(function() s:ApplySettings(false) end)
    return true, string.format("Field of view %d", want)
end

function X.stepFov(d)
    local cur = S.get("fov") or math.floor((X.currentFov() or 90) + 0.5)
    local v = U.cycle(X.FOV_LIST, cur, d)
    S.set("fov", v)
    return X.applyFov()
end

function X.resetFov()
    S.set("fov", nil)
    return true, "Field of view back to the game's slider"
end

------------------------------------------------------------------------
-- Photo mode: lift the camera distance and speed limits.
------------------------------------------------------------------------

function X.applyPhoto()
    if not S.get("photoUnlimited") then return end
    for _, p in ipairs(FindAllOf("FreeCamPhotoPawn") or {}) do
        if U.valid(p) then pcall(function()
            if p.TetherDistance < 1e6 then p.TetherDistance = 1e7 end
            if p.MaxSpeedMultiplier < 20 then p.MaxSpeedMultiplier = 20.0 end
        end) end
    end
    for _, p in ipairs(FindAllOf("SpringArmPhotoPawn") or {}) do
        if U.valid(p) then pcall(function()
            if p.BoomMaxLength < 1e5 then p.BoomMaxLength = 1e5 end
        end) end
    end
end

------------------------------------------------------------------------
-- Situations and profiles. A profile is a saved copy of every tweak value
-- (and optionally a look); with auto-switch on, the matching profile is
-- applied whenever the situation changes.
------------------------------------------------------------------------

X.SITUATIONS = {
    { id = "explore", label = "Exploring", note = "The default: out in the yard." },
    { id = "raid", label = "Raid", note = "While creatures are raiding your base. Use lighter settings to keep fights smooth." },
    { id = "underwater", label = "Underwater", note = "While your character is under water." },
}

function X.situation()
    local p = pawn()
    if p then
        local ok, under = pcall(function() return p.CharacterMovement:IsUnderWater() end)
        if ok and under then return "underwater" end
    end
    local gs = gameState()
    if gs then
        local ok, active = pcall(function() return gs.WaveManagerComponent:IsWaveActive() end)
        if ok and active then return "raid" end
    end
    return "explore"
end

local function profiles()
    local p = S.get("profiles")
    if type(p) ~= "table" then p = {}; S.data.profiles = p end
    return p
end

function X.hasProfile(id) return profiles()[id] ~= nil end

function X.saveProfile(id)
    local copy = { perf = {}, look = {} }
    for k, v in pairs(S.get("perf") or {}) do copy.perf[k] = v end
    for k, v in pairs(S.get("look") or {}) do copy.look[k] = v end
    profiles()[id] = copy
    S.save()
    return true, "Saved current settings"
end

function X.loadProfile(id)
    local p = profiles()[id]
    if not p then return false, "Nothing saved for that yet" end
    P.applyValues(p.perf or {})
    S.data.look = {}
    for k, v in pairs(p.look or {}) do S.data.look[k] = v end
    S.save()
    X.applyLook()
    return true, "Profile loaded"
end

function X.deleteProfile(id)
    profiles()[id] = nil
    S.save()
    return true, "Profile deleted"
end

local lastSituation = nil
-- Called a few times a second. Returns the situation and whether it switched.
function X.autoSwitch()
    local now = X.situation()
    if now == lastSituation then return now, false end
    local prev = lastSituation
    lastSituation = now
    if prev == nil or not S.get("autoProfiles") then return now, false end
    if not X.hasProfile(now) then return now, false end
    X.loadProfile(now)
    return now, true
end

function X.situationLabel(id)
    for _, s in ipairs(X.SITUATIONS) do if s.id == id then return s.label end end
    return id
end

function X.onMapChange() volume = nil; lastSituation = nil end

return X
