-- Everything that touches Grounded 2 game objects lives here.
-- All functions must be called on the game thread (see U.game).
local U = require("util")

local G = {}

-- Per-player switches, keyed by player name. Re-applied every tick by G.tick().
G.flags = {}       -- name -> { god, food, stamina, frozen }
G.savedHealth = {} -- name -> { bCanDieFromDamage, bCanDieEver }
G.frozenAt = {}    -- name -> location
G.menuOpen = false

local ZERO_ROT = { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }

local function statics() return StaticFindObject("/Script/Maine.Default__SurvivalGameplayStatics") end

------------------------------------------------------------------------
-- Players
------------------------------------------------------------------------

-- Cached for half a second: FindAllOf walks every object of the class, and
-- menu pages ask for the controller and the host check once per row.
local pcCache = { pc = nil, at = -100, host = false, hostAt = -100 }

function G.localPC()
    local now = U.now()
    if now - pcCache.at < 0.5 and (pcCache.pc == nil or U.valid(pcCache.pc)) then return pcCache.pc end
    pcCache.pc, pcCache.at = nil, now
    for _, pc in ipairs(FindAllOf("SurvivalPlayerController") or {}) do
        if U.valid(pc) and pc:IsLocalController() then pcCache.pc = pc; break end
    end
    return pcCache.pc
end

function G.isHost()
    local now = U.now()
    if now - pcCache.hostAt < 0.5 then return pcCache.host end
    pcCache.hostAt = now
    local pc = G.localPC()
    local ok, auth = false, false
    if pc then ok, auth = pcall(function() return pc:HasAuthority() end) end
    pcCache.host = ok and auth == true
    return pcCache.host
end

function G.playerName(pc)
    local ps = pc.PlayerState
    if U.valid(ps) then
        local name = U.str(ps:GetPlayerName())
        if name ~= "" then return name end
    end
    return "Player"
end

-- Sorted list of { pc, name, isLocal }. Local player first.
function G.players()
    local list = {}
    for _, pc in ipairs(FindAllOf("SurvivalPlayerController") or {}) do
        if U.valid(pc) then
            list[#list + 1] = { pc = pc, name = G.playerName(pc), isLocal = pc:IsLocalController() }
        end
    end
    table.sort(list, function(a, b)
        if a.isLocal ~= b.isLocal then return a.isLocal end
        return a.name < b.name
    end)
    return list
end

function G.findPlayer(name)
    for _, p in ipairs(G.players()) do
        if p.name == name then return p end
    end
    return nil
end

function G.pawn(pc)
    if not U.valid(pc) then return nil end
    local pawn = pc.Pawn
    if U.valid(pawn) then return pawn end
    return nil
end

function G.myPawn() return G.pawn(G.localPC()) end

function G.cheats()
    local pc = G.localPC()
    if not pc then return nil end
    local cm = pc.CheatManager
    if U.valid(cm) then return cm end
    local cls = pc.CheatClass
    if not U.valid(cls) then cls = StaticFindObject("/Script/Maine.SurvivalCheatManager") end
    if not U.valid(cls) then return nil end
    cm = StaticConstructObject(cls, pc)
    if U.valid(cm) then
        pc.CheatManager = cm
        return cm
    end
    return nil
end

-- Calls a cheat-manager function by name. Returns ok, message.
function G.cheat(fnName, ...)
    local cm = G.cheats()
    if not cm then return false, "Cheat manager unavailable" end
    local args = { ... }
    local ok, err = pcall(function() cm[fnName](cm, table.unpack(args)) end)
    if not ok then
        U.log("cheat %s failed: %s", fnName, tostring(err))
        return false, U.pretty(fnName) .. " failed"
    end
    return true, U.pretty(fnName)
end

------------------------------------------------------------------------
-- Developer fly camera. Unreal swaps the player onto a separate
-- DebugCameraController, so turning it off has to go through that one.
------------------------------------------------------------------------

local function debugCameraPC()
    for _, pc in ipairs(FindAllOf("DebugCameraController") or {}) do
        if U.valid(pc) and pc:IsLocalController() then return pc end
    end
    return nil
end

function G.debugCameraOn() return debugCameraPC() ~= nil end

function G.setDebugCamera(on)
    if on then
        if debugCameraPC() then return true, "Fly camera already on" end
        return G.cheat("EnableDebugCamera")
    end
    local dcc = debugCameraPC()
    if not dcc then return true, "Fly camera off" end
    local cm = dcc.CheatManager
    if not U.valid(cm) then
        local cls = StaticFindObject("/Script/Engine.CheatManager")
        cm = StaticConstructObject(cls, dcc)
        dcc.CheatManager = cm
    end
    cm:DisableDebugCamera()
    return true, "Fly camera off"
end

local function location(actor)
    local l = actor:K2_GetActorLocation()
    return { X = l.X, Y = l.Y, Z = l.Z }
end
G.location = location

-- A point `dist` units in front of the actor.
function G.inFront(actor, dist)
    local l = location(actor)
    local f = actor:GetActorForwardVector()
    return { X = l.X + f.X * dist, Y = l.Y + f.Y * dist, Z = l.Z + 30.0 }
end

------------------------------------------------------------------------
-- Per-player actions (host authority)
------------------------------------------------------------------------

local function healthOf(pawn) return pawn and pawn.HealthComponent end

local function need(pc)
    local pawn = G.pawn(pc)
    if not pawn then error("No character", 0) end
    return pawn
end

function G.heal(pc)
    local pawn = need(pc)
    local hc = healthOf(pawn)
    if U.valid(hc) then hc:Restore() end
    if U.valid(pawn.SurvivalComponent) then pawn.SurvivalComponent:RestoreAll() end
    if U.valid(pawn.StaminaComponent) then pawn.StaminaComponent:Restore() end
    return true, "Healed " .. G.playerName(pc)
end

function G.revive(pc)
    local pawn = need(pc)
    local hc = healthOf(pawn)
    if not U.valid(hc) then return false, "No health component" end
    hc:Revive(pawn)
    hc:Restore()
    return true, "Revived " .. G.playerName(pc)
end

function G.kill(pc)
    local hc = healthOf(need(pc))
    if not U.valid(hc) then return false, "No health component" end
    hc:ServerKill(false)
    return true, "Killed " .. G.playerName(pc)
end

function G.teleportTo(pc)
    local me, them = G.myPawn(), need(pc)
    if not me then return false, "No character" end
    local l = location(them)
    me:K2_TeleportTo({ X = l.X + 120.0, Y = l.Y, Z = l.Z + 40.0 }, ZERO_ROT)
    return true, "Teleported to " .. G.playerName(pc)
end

function G.bring(pc)
    local me, them = G.myPawn(), need(pc)
    if not me then return false, "No character" end
    local l = location(me)
    them:K2_TeleportTo({ X = l.X + 120.0, Y = l.Y, Z = l.Z + 40.0 }, ZERO_ROT)
    return true, "Brought " .. G.playerName(pc)
end

function G.kick(pc)
    if pc:IsLocalController() then return false, "You can't kick yourself" end
    local name = G.playerName(pc)
    pc:ClientReturnToMainMenuWithTextReason(FText("Removed from the game by the host"))
    return true, "Kicked " .. name
end

function G.launch(pc)
    need(pc):LaunchCharacter({ X = 0.0, Y = 0.0, Z = 2200.0 }, false, true)
    return true, "Launched " .. G.playerName(pc)
end

function G.hurt(pc, fraction)
    local hc = healthOf(need(pc))
    if not U.valid(hc) then return false, "No health component" end
    local max = hc.MaxHealth
    hc:SetCurrentDamage(math.min(max - 1, hc.CurrentDamage + max * fraction))
    return true, "Hurt " .. G.playerName(pc)
end

function G.starve(pc)
    local sc = need(pc).SurvivalComponent
    if not U.valid(sc) then return false, "No survival component" end
    sc:SetCurrentFood(0.0)
    sc:SetCurrentWater(0.0)
    return true, "Starved " .. G.playerName(pc)
end

function G.clearInventory(pc)
    local inv = need(pc).InventoryComponent
    if not U.valid(inv) then return false, "No inventory" end
    inv:ServerRemoveAllItems()
    return true, "Cleared inventory of " .. G.playerName(pc)
end

------------------------------------------------------------------------
-- Switches
------------------------------------------------------------------------

function G.flag(name, key)
    local f = G.flags[name]
    return f ~= nil and f[key] == true
end

local function setGodRaw(pawn, name, on)
    local hc = healthOf(pawn)
    if not U.valid(hc) then return end
    if on then
        if not G.savedHealth[name] then G.savedHealth[name] = { hc.bCanDieFromDamage, hc.bCanDieEver } end
        hc.bCanDieFromDamage = false
        hc.bCanDieEver = false
    else
        local s = G.savedHealth[name]
        hc.bCanDieFromDamage = (s == nil) or s[1]
        hc.bCanDieEver = (s == nil) or s[2]
        G.savedHealth[name] = nil
    end
end

local function setFoodRaw(pawn, on)
    local sc = pawn.SurvivalComponent
    if not U.valid(sc) then return end
    sc:SetAllowCurrentFoodDecrease(not on)
    sc:SetAllowCurrentWaterDecrease(not on)
end

local LABELS = { god = "God mode", food = "No hunger or thirst", stamina = "Infinite stamina", frozen = "Freeze",
    breath = "Infinite breath" }

function G.setFlag(pc, key, on)
    local name = G.playerName(pc)
    G.flags[name] = G.flags[name] or {}
    G.flags[name][key] = on
    local pawn = G.pawn(pc)
    if pawn then
        if key == "god" then setGodRaw(pawn, name, on) end
        if key == "food" then setFoodRaw(pawn, on) end
        if key == "frozen" then
            G.frozenAt[name] = on and location(pawn) or nil
        end
    end
    return true, string.format("%s %s for %s", LABELS[key] or key, on and "on" or "off", name)
end

-- While the menu is open the local player is always invulnerable.
-- On close, god mode stays only if it was switched on in the menu.
function G.setMenuOpen(on)
    G.menuOpen = on
    if on then return end
    local pc = G.localPC()
    local pawn = G.pawn(pc)
    if pawn then
        local name = G.playerName(pc)
        if not G.flag(name, "god") then setGodRaw(pawn, name, false) end
    end
end

local function holdFrozen(name, pawn)
    local at = G.frozenAt[name]
    if not at then return end
    local l = pawn:K2_GetActorLocation()
    local dx, dy, dz = l.X - at.X, l.Y - at.Y, l.Z - at.Z
    if dx * dx + dy * dy + dz * dz > 400 then pawn:K2_TeleportTo(at, ZERO_ROT) end
end

local applyPhysFn -- set below, once applyPhys exists

-- Re-applies switches. Called on the game thread several times a second.
function G.tick()
    if next(G.phys) ~= nil and applyPhysFn then
        for _, p in ipairs(G.players()) do
            if G.phys[p.name] then
                local pawn = G.pawn(p.pc)
                if pawn then pcall(applyPhysFn, pawn, p.name) end
            end
        end
    end
    if next(G.flags) == nil and not G.menuOpen then return end
    for _, p in ipairs(G.players()) do
        local f = G.flags[p.name] or {}
        if p.isLocal and G.menuOpen then
            f = { god = true, food = f.food, stamina = f.stamina, frozen = f.frozen }
        end
        if next(f) ~= nil then
            local pawn = G.pawn(p.pc)
            if pawn then
                if f.god then
                    setGodRaw(pawn, p.name, true)
                    local hc = healthOf(pawn)
                    if U.valid(hc) and hc.CurrentDamage > 0 then hc:Restore() end
                end
                if f.food then
                    local sc = pawn.SurvivalComponent
                    if U.valid(sc) then setFoodRaw(pawn, true); sc:RestoreAll() end
                end
                if f.stamina then
                    local st = pawn.StaminaComponent
                    if U.valid(st) and st.CurrentStamina < st.MaxStamina then st:Restore() end
                end
                if f.frozen then holdFrozen(p.name, pawn) end
                if f.breath then
                    local sc = pawn.SurvivalComponent
                    if U.valid(sc) then pcall(function() sc:RestoreFullBreath() end) end
                end
            end
        end
    end
end

------------------------------------------------------------------------
-- Items and buffs
------------------------------------------------------------------------

local function handle(cat, row) return { DataTable = cat.table, RowName = FName(row) } end

function G.giveItem(pc, cat, row, count)
    local pawn = need(pc)
    local inv = pawn.InventoryComponent
    if U.valid(inv) then
        local ok = pcall(function() inv:ServerCreateAndAddItem(handle(cat, row), count) end)
        if ok then return true, string.format("Gave %d x %s to %s", count, U.pretty(row), G.playerName(pc)) end
    end
    if pc:IsLocalController() and G.cheat("GiveItem", row, count) then
        return true, string.format("Gave %d x %s", count, U.pretty(row))
    end
    return false, "Could not give " .. U.pretty(row)
end

function G.dropItem(pc, cat, row, count)
    local pawn = need(pc)
    statics():CreateAndSpawnItemInWorld(pawn, handle(cat, row), G.inFront(pawn, 150.0), count)
    return true, string.format("Dropped %d x %s by %s", count, U.pretty(row), G.playerName(pc))
end

function G.buff(pc, cat, row)
    local pawn = need(pc)
    local sec = pawn.StatusEffectComponent
    if U.valid(sec) then
        local ok = pcall(function() sec:CreateAndAddEffect(handle(cat, row)) end)
        if ok then return true, string.format("Applied %s to %s", U.pretty(row), G.playerName(pc)) end
    end
    if pc:IsLocalController() and G.cheat("AddStatusEffect", row) then
        return true, "Applied " .. U.pretty(row)
    end
    return false, "Could not apply " .. U.pretty(row)
end

------------------------------------------------------------------------
-- Spawning
------------------------------------------------------------------------

function G.spawnCreature(entry, count)
    local me = G.myPawn()
    if not me then return false, "No character" end
    local n = 0
    for i = 1, count do
        local at = G.inFront(me, 450.0 + (i - 1) * 120.0)
        local xf = { Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 }, Translation = at, Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 } }
        local ok = pcall(function() statics():SpawnAI(me, entry.cls, xf, nil) end)
        if not ok then
            local path = (U.str(entry.cls:GetFullName()):gsub("^%S+%s+", ""))
            ok = G.cheat("Summon", path)
        end
        if ok then n = n + 1 end
    end
    if n == 0 then return false, "Could not spawn " .. entry.name end
    return true, string.format("Spawned %d x %s", n, entry.name)
end

------------------------------------------------------------------------
-- Saved spots
------------------------------------------------------------------------

function G.myLocation()
    local me = G.myPawn()
    if not me then return nil end
    return location(me)
end

function G.teleportMe(at)
    local me = G.myPawn()
    if not me then return false, "No character" end
    me:K2_TeleportTo({ X = at.X, Y = at.Y, Z = at.Z }, ZERO_ROT)
    return true, "Teleported"
end

------------------------------------------------------------------------
-- World rules: the game's own custom-game settings, editable mid-game.
-- They live on the SurvivalModeManagerComponent (host authority).
------------------------------------------------------------------------

function G.modeManager()
    local mm = FindFirstOf("SurvivalModeManagerComponent")
    if U.valid(mm) then return mm end
    return nil
end

G.RULE_BOOLS = {
    { "bAllRecipesUnlocked", "All recipes unlocked" },
    { "bAllRecipesFree", "Crafting and building are free" },
    { "bEncountersEnabled", "Encounters (bosses, events)" },
    { "bCreaturesIgnorePlayers", "Creatures ignore players" },
    { "bBuildingIntegrityEnabled", "Structural integrity" },
    { "bStaminaEnabled", "Stamina" },
    { "bFriendlyFireEnabled", "Friendly fire" },
    { "bDurabilityEnabled", "Gear durability" },
    { "bSpoilingEnabled", "Food spoils" },
    { "bQuestsEnabled", "Quests" },
    { "bDamageEnabled", "Players take damage" },
    { "bPetInvincible", "Pets can't die" },
    { "bBuggyPermadeath", "Buggies die for good" },
    { "bMenusPauseGame", "Menus pause the game" },
    { "bPerksUnlocked", "All perks unlocked" },
    { "bUpgradesUnlocked", "All upgrades unlocked" },
    { "bBuildModeAvailable", "Build mode available" },
    { "bEditModeAvailable", "Edit mode available" },
    { "bBuildingEnabled", "Building allowed" },
    { "bCraftingEnabled", "Crafting allowed" },
    { "bPhotoModeEnabled", "Photo mode" },
}
G.RULE_FLOATS = {
    { "TimeOfDaySpeedMultiplier", "Day length speed" },
    { "HungerMultiplier", "Hunger rate" },
    { "ThirstMultiplier", "Thirst rate" },
    { "ResourceRespawnMultiplier", "Resource respawn rate" },
    { "CreatureHealthMultiplier", "Creature health" },
    { "EnemyDamageMultiplier", "Creature damage" },
    { "FallDamageMultiplier", "Fall damage" },
}
G.DIFFICULTY = { [0] = "Relaxed", [1] = "Normal", [2] = "Hard" }
G.DEATH = { [0] = "Drop items", [1] = "Keep items", [2] = "Destroy items", [3] = "Drop flagged items" }
G.GAME_MODES = { [1] = "Normal", [2] = "Relaxed", [3] = "Hard", [4] = "Creative", [5] = "Creative with creatures",
    [6] = "Custom", [7] = "Inventor" }

local RULE_ALL = { "GameDifficulty", "DynamicMemoryLimitMode", "DeathBehavior" }
for _, r in ipairs(G.RULE_BOOLS) do RULE_ALL[#RULE_ALL + 1] = r[1] end
for _, r in ipairs(G.RULE_FLOATS) do RULE_ALL[#RULE_ALL + 1] = r[1] end

-- Current custom settings as a plain Lua table (nil if not in a world).
function G.rules()
    local mm = G.modeManager()
    if not mm then return nil end
    local ok, t = pcall(function()
        local cs = mm.CustomSettings
        local out = {}
        for _, k in ipairs(RULE_ALL) do out[k] = cs[k] end
        return out
    end)
    if ok then return t end
    return nil
end

function G.setRule(key, value)
    local mm = G.modeManager()
    if not mm then return false, "Load into a world first" end
    local t = G.rules()
    if not t then return false, "Couldn't read the world rules" end
    t[key] = value
    mm:UpdateCustomSettings(t)
    return true, "World rules updated"
end

function G.gameMode()
    local mm = G.modeManager()
    if not mm then return nil end
    local ok, v = pcall(function() return mm.CurrentGameMode end)
    return ok and tonumber(v) or nil
end

function G.setGameMode(m)
    local mm = G.modeManager()
    if not mm then return false, "Load into a world first" end
    mm:SetGameMode(m)
    return true, "Game mode set to " .. (G.GAME_MODES[m] or tostring(m))
end

function G.ngPlus()
    local mm = G.modeManager()
    if not mm then return nil end
    local ok, v = pcall(function() return mm.NewGamePlusLevel end)
    return ok and tonumber(v) or nil
end

function G.setNgPlus(n)
    local mm = G.modeManager()
    if not mm then return false, "Load into a world first" end
    mm:SetNewGamePlus(n)
    return true, "New Game+ level set to " .. n
end

------------------------------------------------------------------------
-- Game-state switches (map reveals and fog)
------------------------------------------------------------------------

function G.gameState()
    local gs = FindFirstOf("SurvivalGameState")
    if U.valid(gs) then return gs end
    return nil
end

function G.stateFlag(field)
    local gs = G.gameState()
    if not gs then return false end
    local ok, v = pcall(function() return gs[field] end)
    return ok and v == true
end

function G.setStateFlag(field, on, label)
    local gs = G.gameState()
    if not gs then return false, "Load into a world first" end
    gs[field] = on
    return true, string.format("%s %s", label, on and "on" or "off")
end

function G.mapFog()
    local gs = G.gameState()
    if not gs then return true end
    local ok, v = pcall(function() return gs.FogOfWarComponent.bIsFogOfWarEnabled end)
    return not ok or v == true
end

function G.setMapFog(on)
    local gs = G.gameState()
    if not gs then return false, "Load into a world first" end
    for _, f in ipairs({ "FogOfWarComponent", "AbyssFogOfWarComponent" }) do
        pcall(function() gs[f].bIsFogOfWarEnabled = on end)
    end
    return true, on and "Map fog on" or "Map fog off"
end

------------------------------------------------------------------------
-- Character tweaks
------------------------------------------------------------------------

-- Removes every timed status effect (poison, debuffs, buffs too).
function G.cleanse(pc)
    local sec = need(pc).StatusEffectComponent
    if not U.valid(sec) then return false, "No status effects" end
    local list = {}
    sec.StatusEffects:ForEach(function(_, e) list[#list + 1] = e:get() end)
    local n = 0
    for _, e in ipairs(list) do
        if pcall(function() sec:RemoveEffect(e, true) end) then n = n + 1 end
    end
    return true, string.format("Removed %d effects from %s", n, G.playerName(pc))
end

function G.perkSlots(pc)
    local ps = pc.PlayerState
    local ok, v = pcall(function() return ps.PerkComponent.MaxEquippedPerks end)
    return ok and tonumber(v) or nil
end

function G.setPerkSlots(pc, n)
    local ps = pc.PlayerState
    if not U.valid(ps) or not U.valid(ps.PerkComponent) then return false, "No perk component" end
    ps.PerkComponent.MaxEquippedPerks = n
    return true, string.format("%s can equip %d perks", G.playerName(pc), n)
end

-- Jump and gravity are multipliers on the character's own values, re-applied
-- after respawning. G.phys[name] = { jump = x, gravity = y }
G.phys = {}
local baseMove = {}  -- pawn address -> { jump, gravity }

local function applyPhys(pawn, name)
    local want = G.phys[name]
    if not want then return end
    local cm = pawn.CharacterMovement
    if not U.valid(cm) then return end
    local addr = pawn:GetAddress()
    local base = baseMove[addr]
    if not base then
        base = { jump = cm.JumpZVelocity, gravity = cm.GravityScale }
        baseMove[addr] = base
    end
    local j, g = base.jump * (want.jump or 1), base.gravity * (want.gravity or 1)
    if math.abs(cm.JumpZVelocity - j) > 0.01 then cm.JumpZVelocity = j end
    if math.abs(cm.GravityScale - g) > 0.001 then cm.GravityScale = g end
end

applyPhysFn = applyPhys

function G.setPhys(pc, key, mult)
    local name = G.playerName(pc)
    G.phys[name] = G.phys[name] or {}
    G.phys[name][key] = mult
    local pawn = G.pawn(pc)
    if pawn then applyPhys(pawn, name) end
    return true, string.format("%s x%s for %s", key == "jump" and "Jump height" or "Gravity", tostring(mult), name)
end

------------------------------------------------------------------------
-- Dev worlds and dev assets. Paths come from the game's IoStore index.
------------------------------------------------------------------------

G.DEV_MAPS = {
    { "/Game/Levels/Creative/ObservationTestYard", "Observation test yard", "A developer test level." },
    { "/Game/Levels/Creative/AR_00_UGC-Sandbox", "Creative: Sandbox", "One of the creative (user map) arenas." },
    { "/Game/Levels/Creative/AR_00_UGC-Grasslands", "Creative: Grasslands", "One of the creative (user map) arenas." },
    { "/Game/Levels/Creative/AR_00_UGC-Flatland", "Creative: Flatland", "One of the creative (user map) arenas." },
    { "/Game/Levels/Creative/AR_00_UGC-BlankSlate", "Creative: Blank slate", "One of the creative (user map) arenas." },
    { "/Game/Levels/MultiplayerLobby", "Multiplayer lobby", "The level behind the co-op lobby." },
    { "/Game/_Augusta/Levels/Augusta_Main/Augusta_Main", "The yard (main world)", "Loads the main world map directly, without your save." },
    { "/Game/_Augusta/Levels/MainMenu_Augusta", "Main menu", "Back to the title screen." },
}

G.DEV_ACTORS = {
    { "/Game/Blueprints/Testing/Helicopter/BP_Helicopter.BP_Helicopter_C", "Test helicopter", "A test vehicle from the developers' Testing folder." },
    { "/Game/Blueprints/Items/World/Debug/BP_World_Debug_Sword.BP_World_Debug_Sword_C", "Debug sword (world item)", "A debug weapon pickup." },
    { "/Game/Blueprints/Items/World/Debug/BP_World_Unknown.BP_World_Unknown_C", "Unknown item (world item)", "The placeholder pickup the game uses for missing items." },
    { "/Game/Blueprints/Testing/BSK/BP_TEST_TerrariumShutter.BP_TEST_TerrariumShutter_C", "Test terrarium shutter", "A test prop." },
}

G.DEV_WIDGETS = {
    { "/Game/_Dev/UI/Widgets/InGameMenu/Debug/WBP_DebugActions.WBP_DebugActions_C", "Debug actions menu", "The developers' in-game debug actions screen." },
    { "/Game/UI/UI_DebugItems.UI_DebugItems_C", "Debug items screen", "A developer item screen." },
    { "/Game/Blueprints/Testing/UI_BirdCeiling.UI_BirdCeiling_C", "Bird ceiling test screen", "A test widget." },
}

-- Loads a class by path (game thread only).
local function loadClass(path)
    local cls = StaticFindObject(path)
    if U.valid(cls) then return cls end
    pcall(function() LoadAsset(path) end)
    cls = StaticFindObject(path)
    if U.valid(cls) then return cls end
    return nil
end

function G.spawnDevActor(entry)
    local me = G.myPawn()
    if not me then return false, "No character" end
    local cls = loadClass(entry[1])
    if not cls then return false, "Couldn't load " .. entry[2] end
    local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local xf = { Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 }, Translation = G.inFront(me, 400.0), Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 } }
    local actor = gs:BeginDeferredActorSpawnFromClass(me, cls, xf, 1, nil, 0)
    if not U.valid(actor) then return false, "Couldn't spawn " .. entry[2] end
    gs:FinishSpawningActor(actor, xf, 0)
    return true, "Spawned " .. entry[2]
end

G.devWidget = nil
function G.toggleDevWidget(entry, preloaded)
    local pc = G.localPC()
    if not pc then return false, "No player" end
    if U.valid(G.devWidget) then
        pcall(function() G.devWidget:RemoveFromParent() end)
        G.devWidget = nil
        pcall(function() pc.bShowMouseCursor = false end)
        return true, "Closed the dev screen"
    end
    local cls = preloaded or loadClass(entry[1])
    if not cls then return false, "Couldn't load " .. entry[2] end
    local lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local w = lib:Create(pc, cls, pc)
    if not U.valid(w) then return false, "Couldn't open " .. entry[2] end
    w:AddToViewport(50)
    G.devWidget = w
    pcall(function() pc.bShowMouseCursor = true end)
    return true, "Opened " .. entry[2] .. ". Run it again to close."
end

------------------------------------------------------------------------
-- Asset browser: load any Blueprint from the game files and use it.
------------------------------------------------------------------------

local function isA(cls, scriptPath)
    local base = StaticFindObject(scriptPath)
    if not U.valid(base) then return false end
    local ok, r = pcall(function() return cls:GetCDO():IsA(base) end)
    return ok and r == true
end

-- What a loaded class can do: "creature", "widget", "actor" or nil.
function G.assetKind(cls)
    if isA(cls, "/Script/Maine.SurvivalCreature") then return "creature" end
    if isA(cls, "/Script/UMG.UserWidget") then return "widget" end
    if isA(cls, "/Script/Engine.Actor") then return "actor" end
    return nil
end

function G.useAsset(folder, name, count)
    local path = string.format("%s/%s.%s_C", folder, name, name)
    local cls = loadClass(path)
    if not cls then return false, "Couldn't load " .. name end
    local kind = G.assetKind(cls)
    local label = U.pretty(name)
    if kind == "creature" then
        return G.spawnCreature({ cls = cls, name = label }, count or 1)
    elseif kind == "widget" then
        return G.toggleDevWidget({ path, label }, cls)
    elseif kind == "actor" then
        return G.spawnDevActor({ path, label })
    end
    return false, label .. " is data, not something you can place"
end

-- Loads a data table by asset path. Returns the table and its row names.
function G.loadTable(folder, name)
    local path = string.format("%s/%s.%s", folder, name, name)
    local dt = StaticFindObject(path)
    if not U.valid(dt) then
        pcall(function() LoadAsset(path) end)
        dt = StaticFindObject(path)
    end
    if not U.valid(dt) then return nil end
    local rows = {}
    pcall(function()
        local out = {}
        StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary"):GetDataTableRowNames(dt, out)
        for i = 1, #out do rows[#rows + 1] = U.str(out[i]) end
    end)
    table.sort(rows)
    local struct = ""
    pcall(function() struct = U.str(dt.RowStruct:GetFName()) end)
    return dt, rows, struct
end

------------------------------------------------------------------------
-- Pets
------------------------------------------------------------------------

function G.petMaster()
    local me = G.myPawn()
    if not me then return nil end
    local pm = me.PetMasterComponent
    if U.valid(pm) then return pm end
    return nil
end

-- Every tamed creature in this world: { data, name, happiness, mountable }.
function G.pets()
    local out = {}
    for _, d in ipairs(FindAllOf("TamedCreatureData") or {}) do
        if U.valid(d) then
            local name = U.str(d.CustomPetName)
            if name == "" then name = U.str(d.DefaultPetName) end
            if name == "" then pcall(function() name = U.pretty(U.str(d.PetCharacterData.RowName)) end) end
            if name == "" then name = "Pet" end
            out[#out + 1] = { data = d, name = name, happiness = d.RawHappinessValue, mountable = d.bIsPetMountable }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function G.maxHappiness()
    local t = FindFirstOf("GlobalTamingData")
    local best = 0
    if U.valid(t) then
        pcall(function()
            t.HappinessSteps:ForEach(function(_, s)
                local m = s:get().MaxHappiness
                if m > best then best = m end
            end)
        end)
    end
    return best > 0 and best or 100.0
end

function G.petCall(fn, ...)
    local pm = G.petMaster()
    if not pm then return false, "No character" end
    local args = { ... }
    pm[fn](pm, table.unpack(args))
    return true
end

------------------------------------------------------------------------
-- Chat, comfort and other small switches
------------------------------------------------------------------------

function G.chat(text, tts)
    local pc = G.localPC()
    if not pc or not U.valid(pc.PlayerState) then return false, "No player" end
    pc.PlayerState:ServerSendChatMessage(text, tts == true)
    return true, "Sent: " .. text
end

function G.setAutoRevives(pc, n)
    local hc = need(pc).HealthComponent
    if not U.valid(hc) then return false, "No health component" end
    hc.AutoReviveMaxCount = n
    hc.AutoReviveCount = 0
    return true, string.format("%s gets %d self-revives", G.playerName(pc), n)
end

function G.setBackpackSpoil(pc, frozen)
    local inv = need(pc).InventoryComponent
    if not U.valid(inv) then return false, "No inventory" end
    inv.bSuspendItemSpoiling = frozen
    return true, (frozen and "Food won't spoil in " or "Food spoils normally in ") .. G.playerName(pc) .. "'s pockets"
end

-- Freezes spoiling in every storage container in the world.
function G.setAllStorageSpoil(frozen)
    local n = 0
    for _, inv in ipairs(FindAllOf("InventoryComponent") or {}) do
        if U.valid(inv) and pcall(function() inv.bSuspendItemSpoiling = frozen end) then n = n + 1 end
    end
    return true, string.format("%s spoiling in %d containers", frozen and "Stopped" or "Restored", n)
end

function G.setRestRate(pc, mult)
    local sc = need(pc).SurvivalComponent
    if not U.valid(sc) then return false, "No survival component" end
    sc.RestRateMultiplier = mult
    return true, string.format("Rest speed x%s for %s", tostring(mult), G.playerName(pc))
end

function G.setTheme(pc, index, night)
    local ps = pc.PlayerState
    if not U.valid(ps) then return false, "No player state" end
    if night then ps:ServerSetNightUIThemeByIndex(index) else ps:ServerSetUIThemeByIndex(index) end
    return true, string.format("%s theme %d for %s", night and "Night" or "Day", index, G.playerName(pc))
end

function G.forceTime(day, hour)
    local gs = G.gameState()
    if not gs or not U.valid(gs.CalendarComponent) then return false, "Load into a world first" end
    gs.CalendarComponent:ForceSetTimeOfDay(day, hour)
    return true, string.format("Day %d, %d:00", day, hour)
end

function G.currentDay()
    local gs = G.gameState()
    if not gs then return nil end
    local ok, d = pcall(function() return gs.CalendarComponent:GetDay() end)
    return ok and tonumber(d) or nil
end

------------------------------------------------------------------------
-- ESP: names, distance and health of other players on screen
------------------------------------------------------------------------

function G.espTargets()
    local pc = G.localPC()
    local me = G.pawn(pc)
    if not pc or not me then return {} end
    local my = location(me)
    local out = {}
    for _, p in ipairs(G.players()) do
        if not p.isLocal then
            local pawn = G.pawn(p.pc)
            if pawn then
                local l = location(pawn)
                local head = { X = l.X, Y = l.Y, Z = l.Z + 110.0 }
                local screen = {}
                local ok, visible = pcall(function() return pc:ProjectWorldLocationToScreen(head, screen, false) end)
                if ok and visible and screen.X then
                    local dx, dy, dz = l.X - my.X, l.Y - my.Y, l.Z - my.Z
                    local hp = 1.0
                    local hc = healthOf(pawn)
                    if U.valid(hc) and hc.MaxHealth > 0 then hp = U.clamp(1 - hc.CurrentDamage / hc.MaxHealth, 0, 1) end
                    out[#out + 1] = { name = p.name, x = screen.X, y = screen.Y,
                        dist = math.sqrt(dx * dx + dy * dy + dz * dz) / 100.0, hp = hp }
                end
            end
        end
    end
    return out
end

return G
