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

function G.localPC()
    for _, pc in ipairs(FindAllOf("SurvivalPlayerController") or {}) do
        if U.valid(pc) and pc:IsLocalController() then return pc end
    end
    return nil
end

function G.isHost()
    local pc = G.localPC()
    if not pc then return false end
    local ok, auth = pcall(function() return pc:HasAuthority() end)
    return ok and auth == true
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

local LABELS = { god = "God mode", food = "No hunger or thirst", stamina = "Infinite stamina", frozen = "Freeze" }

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

-- Re-applies switches. Called on the game thread several times a second.
function G.tick()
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
