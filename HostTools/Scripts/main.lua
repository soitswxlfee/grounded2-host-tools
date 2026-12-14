-- HIVEMIND: a premium host menu for Grounded 2 (UE4SS Lua mod).
--
-- F7 opens/closes. Q/E switch sections. Up/Down select, Left/Right change values,
-- Enter runs, Backspace goes back, Esc closes, F favourites an item or buff.
-- Mouse: hover to select, click to run. Page Up / Page Down scroll long lists.
local U = require("util")
local S = require("store")
local G = require("game")
local D = require("data")
local UI = require("ui")
local P = require("cvar")
local A = require("assets")

local VERSION = "2.1.0"

------------------------------------------------------------------------
-- State
------------------------------------------------------------------------

local open = false
local tab = 1
local stack = {}            -- pages in the current section: { page, args, sel, query, typing }
local capture = nil         -- hotkey action id waiting for a key press
local view = { first = 1, top = nil }

local V = {                 -- values the number rows step through
    qty = 1, mode = "Give", spawnCount = 1, tier = 1, hour = 12, timeSpeed = 1, slomo = 1,
    speed = 1, month = 6, day = 15, arach = 0, omni = 1, enh = 1, clean = 1000, heat = 100,
    upgrade = 10, science = 1000,
    editMode = 0, animRate = 1, globalValue = 1, perkTier = 1, burgle = 5, radius = 1000,
    jump = 1, gravity = 1, size = 1, perkSlots = 6, ngPlus = 1, gameMode = 4, creatureVar = 0, survey = 10,
    difficulty = 1, death = 1, travel = "Just me",
    tts = false, revives = 3, rest = 1, theme = 0, day = 1,
}
local LISTS = {
    qty = { 1, 5, 10, 25, 50, 100, 250, 999 },
    spawnCount = { 1, 2, 3, 5, 10 },
    tier = { 1, 2, 3 },
    timeSpeed = { 0, 0.25, 0.5, 1, 2, 5, 10, 30, 60 },
    slomo = { 0.1, 0.25, 0.5, 0.75, 1, 1.5, 2, 3 },
    speed = { 0.5, 1, 1.5, 2, 3, 5 },
    arach = { 0, 1, 2, 3 },
    omni = { 1, 2, 3, 4, 5 },
    enh = { 0, 1, 2, 3, 4, 5 },
    clean = { 500, 1000, 2500, 5000 },
    heat = { 25, 50, 100, 250, 500 },
    upgrade = { 1, 5, 10, 50 },
    science = { 100, 500, 1000, 5000, 25000 },
    scale = { 0.8, 0.9, 1.0, 1.1, 1.2, 1.35, 1.5 },
    editMode = { 0, 1, 2 },
    animRate = { 0.25, 0.5, 1, 1.5, 2, 4 },
    globalValue = { 0, 1, 2, 3, 4, 5, 10, 25, 50, 100 },
    perkTier = { 1, 2, 3 },
    burgle = { 0, 1, 5, 10, 25 },
    radius = { 500, 1000, 2500, 5000 },
    jump = { 1, 1.5, 2, 3, 5 },
    gravity = { 0.25, 0.5, 0.75, 1, 1.5 },
    size = { 0.25, 0.5, 0.75, 1, 1.5, 2, 3 },
    perkSlots = { 3, 4, 5, 6, 8, 10, 15, 20 },
    ngPlus = { 0, 1, 2, 3, 4, 5 },
    gameMode = { 1, 2, 3, 4, 5, 6, 7 },
    creatureVar = { 0, 0.1, 0.25, 0.5 },
    survey = { 5, 10, 20, 50 },
    difficulty = { 0, 1, 2 },
    death = { 0, 1, 2, 3 },
    mult = { 0, 0.1, 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 5, 10 },
    revives = { 0, 1, 2, 3, 5, 10, 99 },
    rest = { 0.5, 1, 2, 5, 10 },
    theme = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9 },
}
local EDIT_MODES = { [0] = "Off", [1] = "Preview", [2] = "Edit" }
local meFlags = {}          -- cheat-manager switches on me: fly, ghost, spectator, ...
local remembered = nil      -- pawn address the remembered switches were applied to
local releaseAt = {}        -- extra input releases after closing (the game can re-apply its own)
local lastPC = nil          -- local controller address, to spot map changes

local function toast(ok, msg) UI.toast(tostring(msg or ""), ok ~= false) end

local invalidate -- set below

local function run(fn)
    if invalidate then invalidate() end
    local ok, a, b = pcall(fn)
    if not ok then
        local msg = tostring(a):gsub("^.-:%d+: ", "")
        toast(false, msg)
        U.log("%s", tostring(a))
        return
    end
    if a ~= nil then toast(a, b) end
end

------------------------------------------------------------------------
-- Row builders. Kinds: heading, action, page, toggle, number, info, search.
------------------------------------------------------------------------

local function H(label) return { kind = "heading", label = label } end
local function info(label, value) return { kind = "info", label = label, value = value } end

local function host(item)
    if not G.isHost() then item.disabled = true end
    return item
end

local function act(label, fn, opts)
    local it = { kind = "action", label = label, run = fn }
    if opts then for k, v in pairs(opts) do it[k] = v end end
    return host(it)
end

local function cheat(label, name, ...)
    local a = { ... }
    return act(label, function() return G.cheat(name, table.unpack(a)) end)
end

local function page(label, fn, args, value)
    return { kind = "page", label = label, page = fn, args = args or {}, value = value }
end

-- Number row bound to V[key], stepping through LISTS[key] (or a custom step).
local function num(label, key, fmt, step)
    return { kind = "number", label = label,
        get = function() return string.format(fmt or "%s", tostring(V[key])) end,
        step = step or function(d) V[key] = U.cycle(LISTS[key], V[key], d) end }
end

local function toggle(label, get, set)
    return host({ kind = "toggle", label = label, get = get, set = set })
end

local function search(top)
    return { kind = "search", label = "Search", value = top and top.query or "", typing = top and top.typing }
end

------------------------------------------------------------------------
-- Player switch helpers
------------------------------------------------------------------------

local function me() return G.localPC() end
local function myName() local pc = me(); return pc and G.playerName(pc) or "" end

local function rememberMine()
    if not S.get("remember") then return end
    local n = myName()
    S.data.me = {
        god = G.flag(n, "god"), food = G.flag(n, "food"), stamina = G.flag(n, "stamina"),
    }
    S.save()
end

local function playerFlag(name, label, key)
    return toggle(label, function() return G.flag(name, key) end, function(v)
        local p = G.findPlayer(name)
        if not p then return false, "Player left" end
        local ok, msg = G.setFlag(p.pc, key, v)
        if p.isLocal then rememberMine() end
        return ok, msg
    end)
end

local function meCheatToggle(label, key, onFn, offFn, onArgs, offArgs)
    return toggle(label, function() return meFlags[key] == true end, function(v)
        meFlags[key] = v
        if v then return G.cheat(onFn, table.unpack(onArgs or {})) end
        return G.cheat(offFn, table.unpack(offArgs or {}))
    end)
end

-- A switch backed by one of the game's hidden console variables.
local function cvarToggle(label, name, note)
    local it = toggle(label, function() return P.flag(name) == true end, function(v) return P.setFlag(name, v, label) end)
    it.note = note
    if P.flag(name) == nil then
        it.disabled = true
        it.reason = "This game version doesn't have " .. name
    end
    return it
end

-- A choice row that applies as soon as it changes.
local function liveChoice(label, key, fmt, apply, note)
    return host({ kind = "number", label = label, note = note,
        get = function() return string.format(fmt or "%s", tostring(V[key])) end,
        step = function(d) V[key] = U.cycle(LISTS[key], V[key], d); run(function() return apply(V[key]) end) end })
end

------------------------------------------------------------------------
-- Pages
------------------------------------------------------------------------

local Pages = {}

-- Players --------------------------------------------------------------

function Pages.players()
    local items = { H("Everyone"), page("Actions for everyone in the game", Pages.party), H("In this game") }
    for _, p in ipairs(G.players()) do
        local tags = {}
        for _, k in ipairs({ "god", "frozen", "food", "stamina" }) do
            if G.flag(p.name, k) then tags[#tags + 1] = k end
        end
        items[#items + 1] = page(p.name .. (p.isLocal and "  (you)" or ""), Pages.player, { p.name },
            #tags > 0 and table.concat(tags, "  ") or nil)
    end
    if #items == 3 then items[4] = info("No players yet. Load into a world first.") end
    return { title = "Players", items = items }
end

function Pages.player(name)
    local p = G.findPlayer(name)
    if not p then return { title = name, items = { info("That player has left the game.") } } end
    local function with(fn, ...)
        local a = { ... }
        return function()
            local q = G.findPlayer(name)
            if not q then return false, "Player left" end
            return fn(q.pc, table.unpack(a))
        end
    end
    local items = {
        H("Protect"),
        playerFlag(name, "God mode", "god"),
        playerFlag(name, "No hunger or thirst", "food"),
        playerFlag(name, "Infinite stamina", "stamina"),
        playerFlag(name, "Infinite breath underwater", "breath"),
        act("Heal fully", with(G.heal)),
        act("Revive", with(G.revive)),
        act("Remove all status effects", with(G.cleanse)),
        H("Perks"),
        num("Perk slots", "perkSlots"),
        act("Apply perk slots", function()
            local q = G.findPlayer(name)
            if not q then return false, "Player left" end
            return G.setPerkSlots(q.pc, V.perkSlots)
        end),
        H("Comfort"),
        num("Self-revives", "revives"),
        act("Apply self-revives", with(function(pc) return G.setAutoRevives(pc, V.revives) end)),
        act("Food never spoils in their pockets", with(function(pc) return G.setBackpackSpoil(pc, true) end)),
        liveChoice("Rest speed", "rest", "x%s", function(v)
            local q = G.findPlayer(name); if not q then return false, "Player left" end
            return G.setRestRate(q.pc, v + 0.0)
        end),
        H("Give"),
        host(page("Give items", Pages.items, { name })),
        host(page("Give effects", Pages.buffs, { name })),
    }
    if not p.isLocal then
        for _, it in ipairs({
            H("Move"),
            { kind = "action", label = "Teleport to them", run = with(G.teleportTo), verb = "GO" },
            act("Bring them to me", with(G.bring), { verb = "GO" }),
            playerFlag(name, "Freeze in place", "frozen"),
            act("Launch into the air", with(G.launch)),
            H("Troll"),
            act("Hurt (25%)", with(G.hurt, 0.25)),
            act("Starve and dehydrate", with(G.starve)),
            act("Clear inventory", with(G.clearInventory), { danger = true }),
            act("Kill", with(G.kill), { danger = true }),
            act("Kick from game", with(G.kick), { danger = true, verb = "KICK" }),
        }) do items[#items + 1] = it end
    end
    return { title = name, items = items }
end

-- Me -------------------------------------------------------------------

function Pages.me()
    local n = myName()
    return { title = "My character", items = {
        H("Survival"),
        playerFlag(n, "God mode", "god"),
        playerFlag(n, "No hunger or thirst", "food"),
        playerFlag(n, "Infinite stamina", "stamina"),
        cheat("Full restore", "FullRestore"),
        meCheatToggle("Hunger and thirst can't kill", "noStarveKill", "SetHungerThirstKill", "SetHungerThirstKill", { false }, { true }),
        meCheatToggle("Ignore body temperature", "noTemp", "ChangeBodyTemperatureUpdate", "ChangeBodyTemperatureUpdate", { false }, { true }),
        meCheatToggle("Wide interaction range", "wide", "SetWideInteraction", "SetWideInteraction", { true }, { false }),
        playerFlag(n, "Infinite breath underwater", "breath"),
        act("Remove all status effects", function() return G.cleanse(me()) end),
        H("Body"),
        liveChoice("Jump height", "jump", "x%s", function(v) return G.setPhys(me(), "jump", v) end),
        liveChoice("Gravity", "gravity", "x%s", function(v) return G.setPhys(me(), "gravity", v) end),
        liveChoice("Size", "size", "x%s", function(v) return G.cheat("ChangeSize", v + 0.0) end,
            "Unreal's own resize cheat. Very small or large sizes can get you stuck."),
        num("Perk slots", "perkSlots"),
        act("Apply perk slots", function() return G.setPerkSlots(me(), V.perkSlots) end),
        num("Resource survey slots", "survey"),
        act("Apply survey slots", function()
            G.cheat("SetMaxSurveyedResourcesMarkers", V.survey)
            return G.cheat("SetMaxSurveyedResources", V.survey)
        end),
        H("Comfort"),
        num("Self-revives", "revives"),
        act("Apply self-revives", function() return G.setAutoRevives(me(), V.revives) end,
            { note = "How many times you get back up on your own after going down." }),
        toggle("Food never spoils in my pockets", function()
            local pawn = G.myPawn(); return pawn ~= nil and U.valid(pawn.InventoryComponent) and pawn.InventoryComponent.bSuspendItemSpoiling == true
        end, function(v) return G.setBackpackSpoil(me(), v) end),
        liveChoice("Rest speed", "rest", "x%s", function(v) return G.setRestRate(me(), v + 0.0) end, "How fast sleeping and resting restore you."),
        num("UI colour theme", "theme"),
        act("Apply as day theme", function() return G.setTheme(me(), V.theme, false) end),
        act("Apply as night theme", function() return G.setTheme(me(), V.theme, true) end),
        H("Movement"),
        meCheatToggle("Fly", "fly", "Fly", "Walk"),
        meCheatToggle("Ghost (through walls)", "ghost", "Ghost", "Walk"),
        num("Move speed", "speed", "x%s"),
        act("Apply move speed", function() return G.cheat("SetMaxGroundSpeedModifier", V.speed + 0.0) end),
        page("Saved spots", Pages.spots, {}, tostring(#S.get("spots"))),
        H("Gear and combat"),
        cheat("One-hit kills (switch)", "InfiniteDamage"),
        num("Omni-tool tier", "omni"),
        act("Apply omni-tool tier", function() return G.cheat("SetOmniToolTier", V.omni) end),
        num("Gear enhancement level", "enh"),
        act("Apply enhancement level", function() return G.cheat("SetBaseEnhancementLevel", V.enh) end),
        cheat("Tame nearest creature", "TameNearest"),
        H("Camera"),
        meCheatToggle("Free camera (spectator)", "spectator", "TogglePlayerSpectatorMode", "TogglePlayerSpectatorMode"),
        meCheatToggle("Hide game HUD", "hud", "ToggleHUD", "ToggleHUD"),
        meCheatToggle("No camera shake", "shake", "ToggleCameraShake", "ToggleCameraShake"),
    } }
end

function Pages.spots()
    local items = {
        H("Positions"),
        act("Save where I'm standing", function()
            local l = G.myLocation()
            if not l then return false, "No character" end
            local spots = S.get("spots")
            local name = string.format("Spot %d", #spots + 1)
            spots[#spots + 1] = { name = name, X = l.X, Y = l.Y, Z = l.Z }
            S.save()
            return true, "Saved " .. name
        end, { verb = "SAVE" }),
    }
    for i, s in ipairs(S.get("spots")) do
        items[#items + 1] = page(s.name, Pages.spot, { i }, string.format("%.0f, %.0f", s.X / 100, s.Y / 100))
    end
    return { title = "Saved spots", items = items }
end

function Pages.spot(i)
    local s = S.get("spots")[i]
    if not s then return { title = "Spot", items = { info("This spot was deleted.") } } end
    return { title = s.name, items = {
        H("Spot"),
        act("Teleport here", function() return G.teleportMe(s) end, { verb = "GO" }),
        act("Teleport everyone here", function()
            local n = 0
            for _, p in ipairs(G.players()) do
                local pawn = G.pawn(p.pc)
                if pawn then pawn:K2_TeleportTo({ X = s.X, Y = s.Y, Z = s.Z }, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }); n = n + 1 end
            end
            return true, string.format("Moved %d players", n)
        end, { verb = "GO" }),
        act("Delete spot", function()
            table.remove(S.get("spots"), i)
            S.save()
            stack[#stack] = nil
            return true, "Deleted " .. s.name
        end, { danger = true, verb = "DELETE" }),
    } }
end

-- Party ----------------------------------------------------------------

function Pages.party()
    local function all(fn, verb)
        return function()
            local n = 0
            for _, p in ipairs(G.players()) do
                if pcall(fn, p.pc) then n = n + 1 end
            end
            return true, string.format("%s %d players", verb, n)
        end
    end
    return { title = "Everyone in the game", items = {
        H("Everyone"),
        cheat("Teleport everyone to me", "TeleportPartyToMe"),
        act("Heal everyone", all(G.heal, "Healed")),
        act("Revive everyone", all(G.revive, "Revived")),
        act("God mode on for everyone", all(function(pc) return G.setFlag(pc, "god", true) end, "God mode on for")),
        act("God mode off for everyone", all(function(pc) return G.setFlag(pc, "god", false) end, "God mode off for")),
        act("Unfreeze everyone", all(function(pc) return G.setFlag(pc, "frozen", false) end, "Unfroze")),
        page("Send a party chat message", Pages.chat),
        act("Stop food spoiling in every container", function() return G.setAllStorageSpoil(true) end),
        act("Let food spoil again everywhere", function() return G.setAllStorageSpoil(false) end),
        H("Progress"),
        cheat("Recover dropped backpacks", "RecoverBackpacks"),
        cheat("Complete active party quests", "CompleteActivePartyQuests", false),
        num("Party upgrade points", "upgrade", "+%s"),
        act("Add party upgrade points", function() return G.cheat("AddPartyUpgradePoints", V.upgrade) end),
        cheat("Repair all items", "RepairAllItems"),
    } }
end

-- Spawn ----------------------------------------------------------------

local MOUNTS = {
    { "Red soldier ant", "SpawnAndMountRedSoldierAnt" },
    { "Black soldier ant", "SpawnAndMountBlackSoldierAnt" },
    { "Ladybug", "SpawnAndMountLadybug" },
    { "Orb weaver", "SpawnAndMountOrbweaver" },
    { "Diving bell spider", "SpawnAndMountDivingBellSpider" },
    { "Potato bug", "SpawnAndMountPotatoBug" },
    { "Toe biter", "SpawnAndMountToeBiter" },
}

function Pages.spawn()
    local items = {
        H("Creatures"),
        num("How many", "spawnCount"),
        page("Creatures loaded nearby", Pages.creatures),
        cheat("Spawn a bird", "SpawnBird", true),
        H("Ride"),
        num("Mount tier", "tier"),
    }
    for _, m in ipairs(MOUNTS) do
        items[#items + 1] = act("Spawn and ride " .. m[1], function() return G.cheat(m[2], V.tier) end, { verb = "RIDE" })
    end
    for _, it in ipairs({
        H("Mounts and buggies"),
        page("Pets", Pages.pets),
        cheat("Revive my mount", "ReviveMount"),
        cheat("Refill mount ammo", "FullRefillMountAmmoHolder"),
        meCheatToggle("Buggy god mode", "buggyGod", "ToggleBuggyGod", "ToggleBuggyGod"),
        num("Buggy upgrade points", "upgrade", "+%s"),
        act("Add buggy upgrade points", function() return G.cheat("AddBuggyUpgradePoints", V.upgrade) end),
        H("Raids"),
        cvarToggle("Raids can happen", "Wave.PlayerWavesEnabled", "The game's own switch for creature raids on your base."),
        cheat("Warn of an incoming raid", "ForceTriggerPlayerWaveWarning", 2),
        cheat("Clear raid cooldown", "ClearWaveCooldown"),
        num("Threat to add", "heat", "+%s"),
        act("Add party threat", function() return G.cheat("AddPartyHeat", V.heat + 0.0, 0) end),
        cheat("Reset party threat", "ResetPartyHeat"),
        cheat("End current raid", "ForceEndWave"),
        H("Clear out"),
        cheat("Kill all spawned creatures", "KillAllSpawnedCreatures"),
        cheat("Remove half of all creatures", "DestroyCreaturesHalf"),
    }) do items[#items + 1] = it end
    return { title = "Creatures, mounts and raids", items = items }
end

function Pages.creatures()
    local top = stack[#stack]
    local q = top and top.query or ""
    local items = { search(top), num("How many", "spawnCount"), H("Loaded creatures") }
    local list = D.creatureClasses()
    local n = 0
    for _, c in ipairs(list) do
        if U.matches(c.name, q) then
            items[#items + 1] = act(c.name, function() return G.spawnCreature(c, V.spawnCount) end, { verb = "SPAWN" })
            n = n + 1
        end
    end
    if n == 0 then items[#items + 1] = info(#list == 0 and "No creature types loaded yet. Explore a bit, then come back." or "No matches.") end
    return { title = "Creatures", items = items }
end

-- Items and buffs -------------------------------------------------------

local function favKey(kind, cat, row) return kind .. ":" .. cat.name .. ":" .. row end
local function isFav(kind, cat, row) return S.get("favourites")[favKey(kind, cat, row)] == true end

local function targetPC(target)
    if target == "__me" or target == nil then return me() end
    local p = G.findPlayer(target)
    return p and p.pc
end

local function itemRow(target, cat, row, showCat)
    local it = act(D.name(cat, row), function()
        local pc = targetPC(target)
        if not pc then return false, "Player not found" end
        if V.mode == "Drop" then return G.dropItem(pc, cat, row, V.qty) end
        return G.giveItem(pc, cat, row, V.qty)
    end, { verb = V.mode == "Drop" and "DROP" or "GIVE" })
    it.fav = isFav("item", cat, row)
    it.favKey = favKey("item", cat, row)
    if showCat then it.value = cat.name end
    return it
end

-- A tile in the item grid: real name and icon from the game.
local function itemTile(target, cat, row, showCat)
    local fk = favKey("item", cat, row)
    return {
        kind = "tile", cat = cat, row = row, favKey = fk, fav = isFav("item", cat, row),
        label = D.name(cat, row), showCat = showCat,
        run = function()
            local pc = targetPC(target)
            if not pc then return false, "Player not found" end
            if V.mode == "Drop" then return G.dropItem(pc, cat, row, V.qty) end
            return G.giveItem(pc, cat, row, V.qty)
        end,
    }
end

local function buffRow(target, cat, row, showCat)
    local it = act(U.pretty(row), function()
        local pc = targetPC(target)
        if not pc then return false, "Player not found" end
        return G.buff(pc, cat, row)
    end, { verb = "APPLY" })
    it.fav = isFav("buff", cat, row)
    it.favKey = favKey("buff", cat, row)
    if showCat then it.value = cat.name end
    return it
end

local function favourites(kind, cats, rowFn, target)
    local out = {}
    for key in pairs(S.get("favourites")) do
        local k, catName, row = key:match("^(%a+):(.-):(.+)$")
        if k == kind then
            local cat = D.findCat(cats, catName)
            if cat then out[#out + 1] = rowFn(target, cat, row, true) end
        end
    end
    table.sort(out, function(a, b) return a.label < b.label end)
    return out
end

function Pages.items(target)
    target = target or "__me"
    local top = stack[#stack]
    local q = top and top.query or ""
    local cats = D.items()
    local who = target == "__me" and "you" or target
    local items = {
        search(top),
        num("Quantity", "qty"),
        { kind = "number", label = "Mode", get = function() return V.mode end,
            step = function() V.mode = V.mode == "Give" and "Drop" or "Give" end },
    }
    if q ~= "" then
        local res = D.searchItems(q, 150)
        if #res == 0 then
            items[#items + 1] = info("No items match \"" .. q .. "\"")
            return { title = "Items", crumb = "Giving to " .. who, items = items }
        end
        local grid = {}
        for _, r in ipairs(res) do grid[#grid + 1] = itemTile(target, r.cat, r.row, true) end
        return { title = "Items", crumb = "Giving to " .. who, items = items, grid = grid }
    else
        local favs = favourites("item", cats, itemRow, target)
        if #favs > 0 then
            items[#items + 1] = H("Favourites")
            for _, f in ipairs(favs) do items[#items + 1] = f end
        end
        items[#items + 1] = H("Categories")
        for gi, g in ipairs(D.itemGroups()) do
            items[#items + 1] = page(g.name, Pages.itemGroup, { target, gi }, tostring(#g.entries))
        end
    end
    return { title = "Items", crumb = "Giving to " .. who, items = items }
end

function Pages.itemGroup(target, gi)
    local g = D.itemGroups()[gi]
    if not g then return { title = "Items", items = { info("This category is gone.") } } end
    local items = {
        num("Quantity", "qty"),
        { kind = "number", label = "Mode", get = function() return V.mode end,
            step = function() V.mode = V.mode == "Give" and "Drop" or "Give" end },
    }
    local grid = {}
    for _, e in ipairs(D.groupEntries(g)) do grid[#grid + 1] = itemTile(target, e.cat, e.row) end
    return { title = g.name, items = items, grid = grid }
end

function Pages.itemCat(target, cat)
    local items = {
        num("Quantity", "qty"),
        { kind = "number", label = "Mode", get = function() return V.mode end,
            step = function() V.mode = V.mode == "Give" and "Drop" or "Give" end },
    }
    local grid = {}
    for _, row in ipairs(cat.rows) do grid[#grid + 1] = itemTile(target, cat, row) end
    return { title = cat.name, items = items, grid = grid }
end

function Pages.buffs(target)
    target = target or "__me"
    local top = stack[#stack]
    local q = top and top.query or ""
    local cats = D.buffs()
    local who = target == "__me" and "you" or target
    local items = { search(top) }
    if target == "__me" then items[#items + 1] = page("Apply to another player", Pages.buffTarget) end
    if q ~= "" then
        items[#items + 1] = H("Results")
        local res = D.search(cats, q, 150)
        for _, r in ipairs(res) do items[#items + 1] = buffRow(target, r.cat, r.row, true) end
        if #res == 0 then items[#items + 1] = info("No effects match \"" .. q .. "\"") end
    else
        local favs = favourites("buff", cats, buffRow, target)
        if #favs > 0 then
            items[#items + 1] = H("Favourites")
            for _, f in ipairs(favs) do items[#items + 1] = f end
        end
        items[#items + 1] = H("Effect groups")
        for _, cat in ipairs(cats) do
            items[#items + 1] = page(cat.name, Pages.buffCat, { target, cat }, tostring(#cat.rows))
        end
    end
    return { title = "Effects", crumb = "Applying to " .. who .. ". Smoothies, mutations, trinket effects and more: search for any of them.", items = items }
end

function Pages.buffTarget()
    local items = { H("Choose a player") }
    for _, p in ipairs(G.players()) do
        items[#items + 1] = page(p.name .. (p.isLocal and "  (you)" or ""), Pages.buffs, { p.isLocal and "__me" or p.name })
    end
    return { title = "Apply buffs to", items = items }
end

function Pages.buffCat(target, cat)
    local items = { H(cat.name) }
    for _, row in ipairs(cat.rows) do items[#items + 1] = buffRow(target, cat, row) end
    return { title = cat.name, items = items }
end

-- World ----------------------------------------------------------------

function Pages.world()
    return { title = "World", items = {
        H("Time"),
        num("Hour", "hour", "%s:00", function(d) V.hour = (V.hour + d) % 24 end),
        act("Set the time", function() return G.cheat("SetTime", V.hour, false) end),
        act("Set and lock the time", function() return G.cheat("SetTime", V.hour, true) end),
        num("Time speed", "timeSpeed", "x%s"),
        act("Apply time speed", function() return G.cheat("TimeSpeed", V.timeSpeed + 0.0) end),
        cheat("Skip 6 hours", "AdvanceTimeByHours", 6),
        { kind = "number", label = "Day", get = function() return tostring(V.day) end,
            step = function(d) V.day = math.max(1, V.day + d) end },
        act("Jump to that day and hour", function() return G.forceTime(V.day, V.hour) end,
            { note = "Uses the calendar's own ForceSetTimeOfDay. Day counts from the start of the world." }),
        num("Slow motion", "slomo", "x%s"),
        act("Apply slow motion", function() return G.cheat("Slomo", V.slomo + 0.0) end),
        H("Calendar"),
        num("Month", "month", "%s", function(d) V.month = ((V.month - 1 + d) % 12) + 1 end),
        act("Set month (seasonal content)", function() return G.cheat("SetMonthOfYearOverride", V.month) end),
        num("Day", "day", "%s", function(d) V.day = ((V.day - 1 + d) % 31) + 1 end),
        act("Set day (holiday content)", function() return G.cheat("SetDayOfMonthOverride", V.day) end),
        H("Landscape"),
        cheat("Respawn foliage and resources", "ForceRespawnFoliage"),
        num("Clean-up radius", "clean", "%s cm"),
        act("Clear grass and debris around me", function() return G.cheat("Clean", V.clean + 0.0) end),
        cheat("Reveal the whole map", "RevealMapFogOfWar"),
        H("Rules and map"),
        page("World rules (custom game settings)", Pages.rules),
        toggle("Map fog", function() return G.mapFog() end, function(v) return G.setMapFog(v) end),
        toggle("Show every chip on the map", function() return G.stateFlag("bShouldShowAllChipsOnMap") end,
            function(v) return G.setStateFlag("bShouldShowAllChipsOnMap", v, "All chips on map") end),
        toggle("Show every receiver on the map", function() return G.stateFlag("bShouldShowAllReceiversOnMap") end,
            function(v) return G.setStateFlag("bShouldShowAllReceiversOnMap", v, "All receivers on map") end),
        toggle("Respawn at any outpost", function() return G.stateFlag("bCanRespawnToAnyOutpostCondition") end,
            function(v) return G.setStateFlag("bCanRespawnToAnyOutpostCondition", v, "Respawn at any outpost") end),
        toggle("Alternate repair mode", function() return G.stateFlag("bHasUnlockedAlternateRepairMode") end,
            function(v) return G.setStateFlag("bHasUnlockedAlternateRepairMode", v, "Alternate repair mode") end),
        toggle("Diving deck can be unlocked", function() return G.stateFlag("bCanUnlockDivingDeck") end,
            function(v) return G.setStateFlag("bCanUnlockDivingDeck", v, "Diving deck unlock") end),
        H("Comfort"),
        num("Arachnophobia safe mode", "arach", "level %s"),
        act("Apply arachnophobia level", function() return G.cheat("SetArachnophobiaSafeMode", V.arach) end),
    } }
end

-- Quests ---------------------------------------------------------------

function Pages.quests()
    local top = stack[#stack]
    local q = top and top.query or ""
    local items = {
        search(top),
        H("Active quests"),
        cheat("Complete active party quests", "CompleteActivePartyQuests", false),
        cheat("Complete my active quests", "CompleteActiveClientQuests", false),
        cheat("End all conversations", "EndAllConversations"),
        cheat("Reset conversations", "ResetConversations"),
        H("Story"),
        page("Story and world flags", Pages.globals, {}, nil),
        H("All quests"),
    }
    local n = 0
    for _, name in ipairs(D.quests()) do
        if U.matches(name, q) or U.matches(U.pretty(name), q) then
            items[#items + 1] = page(U.pretty(name), Pages.quest, { name })
            n = n + 1
        end
    end
    if n == 0 then items[#items + 1] = info("No quests match.") end
    return { title = "Story and quests", items = items }
end

function Pages.quest(name)
    return { title = U.pretty(name), crumb = name, items = {
        H("Quest"),
        act("Start this quest", function() return G.cheat("StartQuest", name) end, { verb = "START" }),
        act("Complete this quest", function() return G.cheat("CompleteQuest", name) end, { verb = "DONE" }),
        act("Reset this quest", function()
            return P.exec("oei.ResetQuest " .. name), "Reset " .. U.pretty(name)
        end, { verb = "RESET", danger = true, note = "Uses the developers' oei.ResetQuest command." }),
    } }
end

-- Unlocks --------------------------------------------------------------

function Pages.unlocks()
    return { title = "Unlocks", items = {
        H("Crafting"),
        cheat("Unlock all recipes", "UnlockAllRecipes", 0),
        cheat("Unlock all tech trees", "UnlockAllTechTrees"),
        cheat("Unlock all tech tree recipes", "UnlockAllTechTreeRecipes"),
        cheat("Research all items", "ResearchAllItems"),
        H("Progress"),
        cheat("Unlock all perks", "UnlockAllPerks"),
        cheat("Unlock all key items", "UnlockAllKeyItems"),
        cheat("Discover all points of interest", "UnlockAllPOIs"),
        cheat("Unlock the abyss map", "UnlockAbyssMap"),
        cheat("Unlock map markers", "UnlockMapMarkersUI"),
        cheat("Unlock all colour themes", "UnlockAllColorThemes"),
        num("Science", "science", "+%s"),
        act("Add science", function() return G.cheat("AddScience", V.science) end),
        num("Personal upgrade points", "upgrade", "+%s"),
        act("Add personal upgrade points", function() return G.cheat("AddPersonalUpgradePoints", V.upgrade) end),
        H("Base"),
        cheat("Build all placed blueprints", "BuildAllBuildings"),
        H("Locked content"),
        cheat("Unlock test-server (PTS) content", "UnlockAllPTS"),
        cheat("Unlock monthly tech trees", "UnlockMonthlyTechTrees"),
        cheat("Unlock every menu screen", "UnlockMenuUI"),
        cheat("Unlock the SCAB", "UnlockSCAB"),
        cheat("Turn on SCAB customisation", "ActiveVisualCustomizationSCAB"),
        cheat("Turn on omni-tool customisation", "ActiveVisualCustomizationOmnitool"),
        page("Perks by tier", Pages.perks),
        page("Player upgrades", Pages.upgrades),
    } }
end

local function listPage(title, crumb, names, rowFn, empty)
    local top = stack[#stack]
    local q = top and top.query or ""
    local items = { search(top) }
    local n = 0
    for _, name in ipairs(names) do
        if U.matches(name, q) or U.matches(U.pretty(name), q) then
            items[#items + 1] = rowFn(name)
            n = n + 1
            if n >= 200 then items[#items + 1] = info("Showing the first 200. Search to narrow it down."); break end
        end
    end
    if n == 0 then items[#items + 1] = info(#names == 0 and empty or "No matches.") end
    return { title = title, crumb = crumb, items = items }
end

function Pages.perks()
    local pg = listPage("Perks by tier", "Pick a tier, then the perk to unlock at that tier.", D.perks(),
        function(name)
            return act(U.pretty(name), function() return G.cheat("UnlockPerkTier", name, V.perkTier) end, { verb = "UNLOCK" })
        end, "No perk table loaded yet. Load into a world first.")
    table.insert(pg.items, 2, num("Tier", "perkTier"))
    return pg
end

function Pages.upgrades()
    return listPage("Player upgrades", nil, D.playerUpgrades(),
        function(name)
            return act(U.pretty(name), function() return G.cheat("UnlockPlayerUpgrade", name) end, { verb = "UNLOCK" })
        end, "No upgrade table loaded yet. Load into a world first.")
end

-- Story and world flags -------------------------------------------------

function Pages.globals()
    local top = stack[#stack]
    local q = top and top.query or ""
    local list = D.globals()
    local items = { search(top) }
    local n = 0
    for _, g in ipairs(list) do
        if U.matches(g.tag, q) then
            items[#items + 1] = page(g.tag, Pages.global, { g })
            n = n + 1
            if n >= 200 then items[#items + 1] = info("Showing the first 200 of " .. #list .. ". Search to narrow it down."); break end
        end
    end
    if n == 0 then items[#items + 1] = info(#list == 0 and "No flag bundles loaded yet. Load into a world first." or "No matches.") end
    return { title = "Story and world flags", items = items,
        crumb = #list .. " flags the story, quests and events read. Changing them can skip or break story steps: keep a backup save." }
end

function Pages.global(g)
    local cur = D.globalValue(g)
    return { title = g.tag, crumb = string.format("Now %s, default %s", cur ~= nil and tostring(cur) or "unknown", tostring(g.default)), items = {
        H("Flag"),
        info("Current value", cur ~= nil and tostring(cur) or "unknown"),
        info("Default value", tostring(g.default)),
        num("New value", "globalValue"),
        act("Set it", function() return G.cheat("SetGlobalValue", g.tag, V.globalValue) end, { verb = "SET" }),
        act("Reset to default", function() return G.cheat("SetGlobalValue", g.tag, g.default) end, { verb = "RESET" }),
    } }
end

-- World rules -------------------------------------------------------------

local function ruleMult(key)
    local r = G.rules()
    return r and tonumber(r[key]) or nil
end

function Pages.rules()
    local r = G.rules()
    if not r then return { title = "World rules", items = { info("Load into a world first.") } } end
    local mode = G.gameMode()
    local ng = G.ngPlus()
    local items = {
        H("Game mode"),
        info("Current mode", G.GAME_MODES[mode or -1] or tostring(mode)),
        { kind = "number", label = "Switch to", get = function() return G.GAME_MODES[V.gameMode] end,
            step = function(d) V.gameMode = U.cycle(LISTS.gameMode, V.gameMode, d) end,
            note = "Creative, Creative with creatures and Inventor are modes in the game's code. Changing mode is saved with the world: back up first." },
        act("Switch game mode", function() return G.setGameMode(V.gameMode) end, { danger = true, verb = "SWITCH" }),
        info("New Game+ level", ng and tostring(ng) or "unknown"),
        num("New Game+ level", "ngPlus"),
        act("Set New Game+ level", function() return G.setNgPlus(V.ngPlus) end, { danger = true, verb = "SET",
            note = "Raises creature health and damage and adds infused creatures, like a real New Game+." }),
        H("Difficulty"),
        liveChoice("Difficulty", "difficulty", "%s", function(v) return G.setRule("GameDifficulty", v) end),
        liveChoice("On death", "death", "%s", function(v) return G.setRule("DeathBehavior", v) end),
        H("Rules"),
    }
    V.difficulty = tonumber(r.GameDifficulty) or V.difficulty
    V.death = tonumber(r.DeathBehavior) or V.death
    items[#items - 2].get = function() return G.DIFFICULTY[V.difficulty] or tostring(V.difficulty) end
    items[#items - 1].get = function() return G.DEATH[V.death] or tostring(V.death) end
    for _, b in ipairs(G.RULE_BOOLS) do
        items[#items + 1] = toggle(b[2], function() local t = G.rules(); return t and t[b[1]] == true end,
            function(v) return G.setRule(b[1], v) end)
    end
    items[#items + 1] = H("Rates")
    for _, f in ipairs(G.RULE_FLOATS) do
        items[#items + 1] = host({ kind = "number", label = f[2],
            get = function() local v = ruleMult(f[1]); return v and string.format("x%g", v) or "?" end,
            step = function(d)
                local cur = ruleMult(f[1]) or 1
                local nxt = U.cycle(LISTS.mult, cur, d)
                run(function() return G.setRule(f[1], nxt + 0.0) end)
            end })
    end
    return { title = "World rules", items = items,
        crumb = "The game's own custom-game settings, changed live. Changes are saved with the world." }
end

-- Build ------------------------------------------------------------------

function Pages.build()
    return { title = "Building", crumb = "Building switches the developers left in the game.", items = {
        H("Cheats"),
        cvarToggle("Build without resources", "Building.AllowBuildingWithoutAvailableRessources",
            "Place and finish blueprints with nothing in your pockets."),
        cvarToggle("Blueprints finish instantly", "Building.AutoComplete", "Placed pieces build themselves straight away."),
        toggle("Structural integrity", function() local t = G.rules(); return t == nil or t.bBuildingIntegrityEnabled == true end,
            function(v) return G.setRule("bBuildingIntegrityEnabled", v) end),
        cheat("Build all placed blueprints", "BuildAllBuildings"),
        H("Placement"),
        cvarToggle("Snap to the building grid", "BuildingPlacement.GridPlacementMode"),
        cvarToggle("Show weak spots (fragility outline)", "Building.FragilityOutline"),
        cvarToggle("Zooping (drag to place rows)", "Feature.Zooping"),
        cvarToggle("Building grid overlay", "Feature.UIBuildingGrid"),
        { kind = "number", label = "Builder mode", get = function() return EDIT_MODES[V.editMode] end,
            step = function(d) V.editMode = U.cycle(LISTS.editMode, V.editMode, d) end },
        act("Apply builder mode", function() return G.cheat("SetEditMode", V.editMode) end),
        H("Hidden building features"),
        cvarToggle("Meta buildings", "Feature.MetaBuildings", "A building system flagged as a feature in the game's code."),
        cvarToggle("Building customisation", "Feature.BuildingCustomization"),
        cvarToggle("Crenellated walls (prototype)", "Building.Crenellated"),
        cvarToggle("Short roofs (prototype)", "Building.ShortRoof"),
        H("Debug views"),
        cvarToggle("Show attachment points", "Building.AttachmentDebug"),
        cvarToggle("Show placement scoring", "BuildingPlacement.ScoringDebug"),
        cvarToggle("Show zoop debug", "BuildingPlacement.ZoopDebug"),
    } }
end

-- Hidden features ----------------------------------------------------------

local FEATURES = {
    { "Feature.Coziness", "Coziness", "Base coziness progression." },
    { "Feature.Dodge", "Dodging" },
    { "Feature.Taming", "Taming" },
    { "Feature.OmniTool", "Omni-tool" },
    { "Feature.SpyGlass", "Spyglass" },
    { "Feature.AugustaSpyGlass", "Grounded 2 spyglass" },
    { "Feature.BuildMode", "Build mode" },
    { "Feature.Waves", "Raid waves system" },
    { "Feature.TriggerActors", "Trigger actors" },
    { "Feature.TakeAwayControlWhenStunned", "Lose control when stunned" },
    { "Feature.AimAdhesion", "Aim assist: adhesion", "Controller aim assist. Turn off for raw aim." },
    { "Feature.AimAdhesionInMelee", "Aim assist: adhesion in melee" },
    { "Feature.AimFriction", "Aim assist: friction" },
    { "Feature.UIPlayerVitals", "Player vitals HUD" },
    { "Feature.UIProtoInventoryPreDefined", "Prototype inventory (predefined)", "An unfinished inventory screen left in the game." },
    { "Feature.UIProtoInventoryUserDefined", "Prototype inventory (user defined)", "An unfinished inventory screen left in the game." },
    { "Feature.UIProtoMutationGrid", "Prototype mutation grid", "An unfinished mutations screen left in the game." },
    { "Feature.UIProtoOmniToolUpgrades", "Prototype omni-tool upgrades", "An unfinished omni-tool upgrade screen." },
}

function Pages.features()
    local items = { H("Feature switches") }
    for _, f in ipairs(FEATURES) do items[#items + 1] = cvarToggle(f[2], f[1], f[3] or f[1]) end
    return { title = "Hidden features", items = items,
        crumb = "The game's Feature.* switches. Some only take effect after reloading the save." }
end

function Pages.devWorlds()
    local items = {
        info("Save first. Progress in these worlds isn't saved, and some may not load cleanly."),
        { kind = "number", label = "How to travel", get = function() return V.travel end,
            step = function() V.travel = V.travel == "Just me" and "Bring the party" or "Just me" end,
            note = "\"Just me\" opens the map on its own. \"Bring the party\" moves everyone in your game with you." },
        H("Maps in the game files"),
    }
    for _, m in ipairs(G.DEV_MAPS) do
        local it = act(m[2], function()
            local cmd = (V.travel == "Bring the party" and "servertravel " or "open ") .. m[1]
            return P.exec(cmd), "Travelling to " .. m[2]
        end, { verb = "GO", note = m[3] .. "  " .. m[1] })
        items[#items + 1] = it
    end
    return { title = "Dev worlds", items = items, crumb = "Levels found in the game's package index." }
end

function Pages.devAssets()
    local items = { H("Spawn in front of me") }
    for _, a in ipairs(G.DEV_ACTORS) do
        items[#items + 1] = act(a[2], function() return G.spawnDevActor(a) end, { verb = "SPAWN", note = a[3] })
    end
    items[#items + 1] = H("Developer screens")
    for _, w in ipairs(G.DEV_WIDGETS) do
        items[#items + 1] = act(w[2], function() return G.toggleDevWidget(w) end, { verb = "OPEN", note = w[3] .. " Close it here again." })
    end
    items[#items + 1] = info("Tip: search the Items tab for \"debug\" to find debug items with their own rows.")
    return { title = "Dev assets", items = items, crumb = "Test and debug assets found in the game's package index." }
end

-- Asset browser ------------------------------------------------------------

local function assetRow(folder, name, cat)
    local it = act(U.pretty(name), function() return G.useAsset(folder, name, V.spawnCount) end,
        { verb = "USE", note = folder .. "/" .. name })
    if cat then it.value = cat end
    return it
end

function Pages.assets()
    local top = stack[#stack]
    local q = top and top.query or ""
    local items = { search(top), num("How many (creatures)", "spawnCount") }
    if q ~= "" then
        items[#items + 1] = H("Results")
        local n = 0
        for _, c in ipairs(A.blueprints) do
            for _, f in ipairs(c[2]) do
                for _, name in ipairs(f[2]) do
                    if U.matches(name, q) or U.matches(U.pretty(name), q) then
                        items[#items + 1] = assetRow(f[1], name, c[1])
                        n = n + 1
                        if n >= 150 then break end
                    end
                end
                if n >= 150 then break end
            end
            if n >= 150 then break end
        end
        if n == 0 then items[#items + 1] = info("Nothing matches.") end
    else
        items[#items + 1] = H("Folders")
        for i, c in ipairs(A.blueprints) do
            local count = 0
            for _, f in ipairs(c[2]) do count = count + #f[2] end
            items[#items + 1] = page(c[1], Pages.assetCat, { i }, tostring(count))
        end
    end
    return { title = "Asset browser", items = items,
        crumb = "Every Blueprint in the game files. Creatures spawn as creatures, screens open, other actors are placed in front of you." }
end

function Pages.assetCat(i)
    local c = A.blueprints[i]
    local items = { num("How many (creatures)", "spawnCount") }
    for _, f in ipairs(c[2]) do
        items[#items + 1] = H((f[1]:gsub("^/Game/", "")))
        for _, name in ipairs(f[2]) do items[#items + 1] = assetRow(f[1], name) end
    end
    return { title = c[1], items = items }
end

-- Data table browser ---------------------------------------------------------

function Pages.tables()
    local top = stack[#stack]
    local q = top and top.query or ""
    local items = { search(top) }
    local n = 0
    for _, c in ipairs(A.tables) do
        local header = false
        for _, f in ipairs(c[2]) do
            for _, name in ipairs(f[2]) do
                if q == "" or U.matches(name, q) or U.matches(c[1], q) then
                    if not header then items[#items + 1] = H(c[1]); header = true end
                    items[#items + 1] = page(U.pretty(name), Pages.dataTable, { f[1], name })
                    n = n + 1
                end
            end
        end
    end
    if n == 0 then items[#items + 1] = info("Nothing matches.") end
    return { title = "Data tables", items = items,
        crumb = "Every data table in the game files, including the developers' early \"FP\" tables. Open one to use its rows." }
end

local function tableAction(struct, dt, row)
    local cat = { table = dt }
    if struct == "BaseItemData" then return "GIVE", function() return G.giveItem(me(), cat, row, V.qty) end end
    if struct == "StatusEffectData" then return "APPLY", function() return G.buff(me(), cat, row) end end
    if struct == "QuestData" then return "START", function() return G.cheat("StartQuest", row) end end
    if struct == "PerkData" then return "UNLOCK", function() return G.cheat("UnlockPerkTier", row, V.perkTier) end end
    if struct == "PlayerUpgradeData" then return "UNLOCK", function() return G.cheat("UnlockPlayerUpgrade", row) end end
    if struct == "TutorialData" then return "SHOW", function() return G.cheat("ViewTutorial", row) end end
    if struct:find("Recipe") then return "UNLOCK", function() return G.cheat("UnlockRecipe", row) end end
    return nil
end

local tableCache = {}
function Pages.dataTable(folder, name)
    local key = folder .. "/" .. name
    -- Loaded tables aren't kept alive by the game, so re-check each time.
    if tableCache[key] and not U.valid(tableCache[key].dt) then tableCache[key] = nil end
    if not tableCache[key] then
        local dt, rows, struct = G.loadTable(folder, name)
        tableCache[key] = { dt = dt, rows = rows or {}, struct = struct or "" }
        D.reset() -- newly loaded item and buff tables show up in the Items and Buffs tabs too
    end
    local t = tableCache[key]
    if not t.dt then return { title = U.pretty(name), items = { info("This table couldn't be loaded.") } } end
    local top = stack[#stack]
    local q = top and top.query or ""
    local items = { search(top) }
    if t.struct == "BaseItemData" then items[#items + 1] = num("Quantity", "qty") end
    if t.struct == "PerkData" then items[#items + 1] = num("Tier", "perkTier") end
    items[#items + 1] = H(#t.rows .. " rows")
    local n = 0
    for _, row in ipairs(t.rows) do
        if U.matches(row, q) or U.matches(U.pretty(row), q) then
            local verb, fn = tableAction(t.struct, t.dt, row)
            if fn then items[#items + 1] = act(U.pretty(row), fn, { verb = verb, note = row })
            else items[#items + 1] = info(row) end
            n = n + 1
            if n >= 300 then items[#items + 1] = info("Showing the first 300. Search to narrow it down."); break end
        end
    end
    return { title = U.pretty(name), items = items, crumb = "Row type: " .. (t.struct ~= "" and t.struct or "unknown") }
end

-- Pets -------------------------------------------------------------------------

function Pages.pets()
    local items = {
        H("Active pet"),
        cheat("Tame the nearest creature", "TameNearest"),
        act("Call my pet over", function() return G.petCall("ServerWhistle"), "Whistled" end),
        act("Switch follow / roam", function() return G.petCall("ServerCycleActivePetBehavior"), "Pet behaviour switched" end),
        act("Send my pet home", function() return G.petCall("ServerTrySendPetHome"), "Sent home" end),
        cheat("Knock out my pet", "IncapacitateCurrentPet"),
        H("All tamed creatures in this world"),
    }
    local list = G.pets()
    for i, p in ipairs(list) do
        items[#items + 1] = page(p.name, Pages.pet, { i }, string.format("happiness %d", math.floor((p.happiness or 0) + 0.5)))
    end
    if #list == 0 then items[#items + 1] = info("No tamed creatures yet.") end
    return { title = "Pets", items = items }
end

function Pages.pet(i)
    local p = G.pets()[i]
    if not p then return { title = "Pet", items = { info("That pet is gone.") } } end
    local d = p.data
    return { title = p.name, items = {
        H("Pet"),
        info("Happiness", string.format("%.0f of %.0f", p.happiness or 0, G.maxHappiness())),
        act("Summon to me", function() return G.petCall("ServerSummonPet", d), "Summoning " .. p.name end, { verb = "SUMMON" }),
        act("Max happiness", function() d.RawHappinessValue = G.maxHappiness(); return true, p.name .. " is as happy as can be" end),
        toggle("Rideable", function() return d.bIsPetMountable == true end,
            function(v) d.bIsPetMountable = v; return true, p.name .. (v and " can be ridden" or " can't be ridden") end),
        page("Rename", Pages.typed, { "Rename to", "Type the new name.", "__petrename:" .. i, "RENAME" }),
    } }
end

-- Chat -------------------------------------------------------------------------

function Pages.chat()
    local top = stack[#stack]
    local q = top and top.query or ""
    local items = { search(top),
        toggle("Read it out loud (text to speech)", function() return V.tts == true end, function(v) V.tts = v; return true, v and "Text to speech on" or "Text to speech off" end),
        H("Send") }
    if q == "" then items[#items + 1] = info("Press Enter on the box above and type your message.")
    else items[#items + 1] = act("Send \"" .. q .. "\"", function() return G.chat(q, V.tts) end, { verb = "SEND" }) end
    return { title = "Party chat", items = items }
end

function Pages.devCommands()
    local function cmd(label, c, note)
        return act(label, function() return P.exec(c), label end, { note = note or c })
    end
    return { title = "Developer commands", items = {
        H("Text"),
        cmd("Show string IDs on all text", "oei.ShowStringIDs 1", "The localisation team's view: each line shows its string ID."),
        cmd("Hide string IDs", "oei.ShowStringIDs 0"),
        cmd("Text review mode on", "oei.ShowTextReview 1"),
        cmd("Text review mode off", "oei.ShowTextReview 0"),
        H("Voice"),
        page("Play a chatter line on me", Pages.typed, { "Chatter", "Plays a chatter event (voice bark) by name.", "__oei.ChatterSelf", "PLAY" }),
        cmd("Start chatter debugging", "oei.StartChatterDebugging"),
        cmd("Stop chatter debugging", "oei.StopChatterDebugging"),
    } }
end
function Pages.typed(title, crumb, fnName, verb)
    local top = stack[#stack]
    local q = top and top.query or ""
    local items = { search(top), H("Run") }
    if q == "" then
        items[#items + 1] = info("Press Enter on the box above and type the name.")
    else
        items[#items + 1] = act(string.format("%s \"%s\"", title, q), function()
            local petIndex = fnName:match("^__petrename:(%d+)$")
            if petIndex then
                local p = G.pets()[tonumber(petIndex)]
                if not p then return false, "That pet is gone" end
                G.petCall("ServerRenamePetData", p.data, FText(q))
                return true, "Renamed to " .. q
            end
            if fnName:sub(1, 2) == "__" then return P.exec(fnName:sub(3) .. " " .. q), title .. " " .. q end
            return G.cheat(fnName, q)
        end, { verb = verb or "RUN" })
    end
    return { title = title, crumb = crumb, items = items }
end

-- Dev ------------------------------------------------------------------

function Pages.dev()
    return { title = "Developer", crumb = "Developer tools left in the game. Some debug views may draw nothing in the retail build.", items = {
        H("Debug views"),
        toggle("Developer fly camera", function() return G.debugCameraOn() end, function(v) return G.setDebugCamera(v) end),
        meCheatToggle("Freeze everything but players", "playersOnly", "PlayersOnly", "PlayersOnly"),
        meCheatToggle("Show creature spawn points", "spawnDebug", "ToggleSpawnPointDebug", "ToggleSpawnPointDebug"),
        cheat("Show actor placement", "ShowActorPlacement"),
        cheat("Show raid wave stats", "ShowWaveStats"),
        cheat("Switch to third-person camera", "SetCameraDisplayModeThirdPerson"),
        cvarToggle("Show creature numbers", "UI.DebugDrawDebugCreatureNumbers", "A debug readout of how many creatures are loaded."),
        H("Hidden"),
        page("Spawn anything in the game files", Pages.assets),
        page("Browse the game's data tables", Pages.tables),
        page("Travel to hidden levels", Pages.devWorlds),
        page("Test and debug objects", Pages.devAssets),
        page("Hidden feature switches", Pages.features),
        page("Developer console commands", Pages.devCommands),
        H("Simulation"),
        liveChoice("Creature size variety", "creatureVar", "+/-%s", function(v) return P.set("Creature.Scale.RandomDeviation", v), "Size variety " .. v end,
            "Random size spread for newly spawned creatures. 0 means every creature of a kind is the same size."),
        meCheatToggle("Sizzle (heat test)", "sizzle", "ToggleSizzle", "ToggleSizzle"),
        meCheatToggle("Chill (cold test)", "chill", "ToggleChill", "ToggleChill"),
        meCheatToggle("Alternate recipe mode", "altRecipes", "ToggleAlternateRecipeMode", "ToggleAlternateRecipeMode"),
        meCheatToggle("Can't swim", "noSwim", "SetCanSwim", "SetCanSwim", { false }, { true }),
        num("World animation speed", "animRate", "x%s"),
        act("Apply animation speed", function() return G.cheat("SetGlobalAnimRateScale", V.animRate + 0.0) end),
        num("Radius", "radius", "%s cm"),
        act("Swap nearby plants for new ones", function() return G.cheat("SwapNearbyFoliage", V.radius + 0.0) end),
        H("Encounters and bosses"),
        page("Spawn an encounter by name", Pages.typed, { "Spawn encounter", "Encounter names come from the game's encounter tables.", "SpawnEncounter", "SPAWN" }),
        cheat("Advance the boss to its next phase", "AdvanceBossScriptedPhase"),
        cheat("Win the active defence point", "CompleteActiveDefensePoint"),
        cheat("New burgle quests", "ForceRegenerateBurgleQuests"),
        num("Burgle quests done", "burgle"),
        act("Set burgle quests done", function() return G.cheat("SetCompletedBurgleQuestCount", V.burgle) end),
        H("Characters"),
        cheat("Make Wendell follow me", "WendellFollow"),
        cheat("Knock out my pet", "IncapacitateCurrentPet"),
        cheat("Teleport to the host", "TeleportToHost"),
        page("Teleport to a named place", Pages.typed, { "Teleport to", "Uses the map's named locations.", "TeleportToNamedLocation", "GO" }),
        H("Testing"),
        cheat("Catch a fish", "Fish"),
        act("Almost break all my gear", function() return G.cheat("AlmostBreakAllItems") end, { danger = true }),
        act("Break all my gear", function() return G.cheat("BreakAllItems") end, { danger = true }),
        page("Show a tutorial", Pages.tutorials),
    } }
end

function Pages.tutorials()
    return listPage("Tutorials", nil, D.tutorials(),
        function(name) return act(U.pretty(name), function() return G.cheat("ViewTutorial", name) end, { verb = "SHOW" }) end,
        "No tutorial table loaded yet.")
end


-- Settings -------------------------------------------------------------

local HOTKEY_ACTIONS -- defined below (needs Pages)

function Pages.settings()
    return { title = "Settings", items = {
        H("Appearance"),
        { kind = "number", label = "Accent colour", get = function() return S.get("theme") end,
            step = function(d)
                S.set("theme", U.cycle(UI.THEMES, S.get("theme"), d))
                UI.applyTheme(S.get("theme"))
                UI.destroy(); UI.show(true, me())
            end },
        { kind = "number", label = "Background opacity", note = "How much of the game shows through behind the menu.",
            get = function() return string.format("%d%%", math.floor((S.get("menuOpacity") or 0.94) * 100 + 0.5)) end,
            step = function(d)
                S.set("menuOpacity", U.cycle({ 0.6, 0.7, 0.8, 0.9, 0.94, 0.97, 1.0 }, S.get("menuOpacity") or 0.94, d))
                UI.destroy(); UI.show(true, me())
            end },
        { kind = "number", label = "Menu size", get = function() return string.format("%d%%", math.floor(S.get("scale") * 100 + 0.5)) end,
            step = function(d) S.set("scale", U.cycle(LISTS.scale, S.get("scale"), d)); UI.setScale() end },
        { kind = "toggle", label = "Animations", get = function() return S.get("animations") end,
            set = function(v) S.set("animations", v); return true, "Animations " .. (v and "on" or "off") end },
        H("Player ESP"),
        { kind = "toggle", label = "Show other players through walls", get = function() return S.get("esp") end,
            set = function(v) S.set("esp", v); if not v then UI.hideESP() end; return true, "ESP " .. (v and "on" or "off") end },
        { kind = "toggle", label = "Show distance", get = function() return S.get("espDistance") end,
            set = function(v) S.set("espDistance", v) end },
        { kind = "toggle", label = "Show health bar", get = function() return S.get("espHealth") end,
            set = function(v) S.set("espHealth", v) end },
        H("Shortcuts"),
        page("Hotkeys", Pages.hotkeys),
        page("Profiles", Pages.profiles, {}, tostring((function() local n = 0; for _ in pairs(S.get("profiles")) do n = n + 1 end; return n end)())),
        { kind = "toggle", label = "Remember my switches after a restart", get = function() return S.get("remember") end,
            set = function(v) S.set("remember", v); if v then rememberMine() end end },
        H("About"),
        info("HIVEMIND", "v" .. VERSION),
        info("Settings file", "HostTools/settings.lua"),
        { kind = "action", label = "Reset all settings", danger = true, verb = "RESET",
            run = function() S.reset(); UI.applyTheme(S.get("theme")); UI.destroy(); UI.show(true, me()); return true, "Settings reset" end },
    } }
end

function Pages.hotkeys()
    local items = { H(capture and "Press a key now (Esc cancels, Backspace clears)" or "Select an action, press Enter, then press a key") }
    for _, a in ipairs(HOTKEY_ACTIONS) do
        local key = S.get("hotkeys")[a.id]
        local value = capture == a.id and "PRESS A KEY" or (key and key:gsub("_", " ") or "none")
        items[#items + 1] = { kind = "action", label = a.label, value = value, verb = capture == a.id and "PRESS A KEY" or "BIND",
            run = function() capture = a.id end, hotkeyId = a.id }
    end
    return { title = "Hotkeys", crumb = "Hotkeys work while the menu is closed.", items = items }
end

local function profileSnapshot()
    local n = myName()
    return {
        god = G.flag(n, "god"), food = G.flag(n, "food"), stamina = G.flag(n, "stamina"),
        fly = meFlags.fly, ghost = meFlags.ghost, speed = V.speed, esp = S.get("esp"),
    }
end

local function applyProfile(p)
    local pc = me()
    if not pc then return false, "No player" end
    for _, k in ipairs({ "god", "food", "stamina" }) do G.setFlag(pc, k, p[k] == true) end
    if (p.fly == true) ~= (meFlags.fly == true) then meFlags.fly = p.fly; G.cheat(p.fly and "Fly" or "Walk") end
    if (p.ghost == true) ~= (meFlags.ghost == true) then meFlags.ghost = p.ghost; G.cheat(p.ghost and "Ghost" or "Walk") end
    if p.speed then V.speed = p.speed; G.cheat("SetMaxGroundSpeedModifier", V.speed + 0.0) end
    S.set("esp", p.esp == true)
    rememberMine()
    return true, "Profile loaded"
end

function Pages.profiles()
    local profs = S.get("profiles")
    local items = {
        H("Profiles"),
        act("Save my current switches as a new profile", function()
            local n = 1
            while profs["Profile " .. n] do n = n + 1 end
            profs["Profile " .. n] = profileSnapshot()
            S.save()
            return true, "Saved Profile " .. n
        end, { verb = "SAVE" }),
        H("Saved"),
    }
    local names = {}
    for k in pairs(profs) do names[#names + 1] = k end
    table.sort(names)
    for _, k in ipairs(names) do items[#items + 1] = page(k, Pages.profile, { k }) end
    if #names == 0 then items[#items + 1] = info("No profiles yet.") end
    return { title = "Profiles", items = items }
end

function Pages.profile(name)
    local p = S.get("profiles")[name]
    if not p then return { title = name, items = { info("Deleted.") } } end
    local on = {}
    for _, k in ipairs({ "god", "food", "stamina", "fly", "ghost", "esp" }) do if p[k] then on[#on + 1] = k end end
    return { title = name, crumb = #on > 0 and ("On: " .. table.concat(on, ", ")) or "Everything off", items = {
        H("Profile"),
        act("Load", function() return applyProfile(p) end, { verb = "LOAD" }),
        act("Overwrite with my current switches", function() S.get("profiles")[name] = profileSnapshot(); S.save(); return true, "Updated " .. name end, { verb = "SAVE" }),
        act("Delete", function() S.get("profiles")[name] = nil; S.save(); stack[#stack] = nil; return true, "Deleted " .. name end, { danger = true, verb = "DELETE" }),
    } }
end

-- Hotkey actions -------------------------------------------------------

local function flipMine(key)
    local pc = me()
    if not pc then return false, "No player" end
    local ok, msg = G.setFlag(pc, key, not G.flag(myName(), key))
    rememberMine()
    return ok, msg
end

local function flipCheat(key, onFn, offFn)
    meFlags[key] = not meFlags[key]
    return G.cheat(meFlags[key] and onFn or offFn)
end

HOTKEY_ACTIONS = {
    { id = "god", label = "God mode (me)", run = function() return flipMine("god") end },
    { id = "food", label = "No hunger or thirst (me)", run = function() return flipMine("food") end },
    { id = "stamina", label = "Infinite stamina (me)", run = function() return flipMine("stamina") end },
    { id = "breath", label = "Infinite breath (me)", run = function() return flipMine("breath") end },
    { id = "freebuild", label = "Build without resources", run = function()
        local n = "Building.AllowBuildingWithoutAvailableRessources"
        return P.setFlag(n, not P.flag(n), "Build without resources")
    end },
    { id = "debugcam", label = "Developer fly camera", run = function() return G.setDebugCamera(not G.debugCameraOn()) end },
    { id = "fly", label = "Fly", run = function() return flipCheat("fly", "Fly", "Walk") end },
    { id = "ghost", label = "Ghost", run = function() return flipCheat("ghost", "Ghost", "Walk") end },
    { id = "restore", label = "Full restore", run = function() return G.cheat("FullRestore") end },
    { id = "onehit", label = "One-hit kills", run = function() return G.cheat("InfiniteDamage") end },
    { id = "tpall", label = "Teleport everyone to me", run = function() return G.cheat("TeleportPartyToMe") end },
    { id = "healall", label = "Heal everyone", run = function() for _, p in ipairs(G.players()) do pcall(G.heal, p.pc) end; return true, "Healed everyone" end },
    { id = "esp", label = "Player ESP", run = function() S.set("esp", not S.get("esp")); if not S.get("esp") then UI.hideESP() end; return true, "ESP " .. (S.get("esp") and "on" or "off") end },
    { id = "spectator", label = "Free camera", run = function() return flipCheat("spectator", "TogglePlayerSpectatorMode", "TogglePlayerSpectatorMode") end },
    { id = "hud", label = "Hide game HUD", run = function() return flipCheat("hud", "ToggleHUD", "ToggleHUD") end },
    { id = "spot1", label = "Teleport to saved spot 1", run = function()
        local s = S.get("spots")[1]
        if not s then return false, "No saved spots" end
        return G.teleportMe(s)
    end },
}

------------------------------------------------------------------------
-- Sections
------------------------------------------------------------------------

-- Global search: every action, switch and value row in every section, one
-- page deep. Long data lists (items, buffs, assets, tables, quests) are left
-- out; they have their own search boxes.
local TABS
local SEARCH_SKIP = {}
local searchIndex, searchAt = nil, -100

local function buildSearchIndex()
    local out = {}
    local function add(items, path, depth)
        for _, it in ipairs(items or {}) do
            if it.kind == "page" then
                if depth < 2 and not SEARCH_SKIP[it.page] then
                    local ok, pg = pcall(it.page, table.unpack(it.args or {}))
                    if ok and pg then add(pg.items, path .. "  /  " .. it.label, depth + 1) end
                end
                out[#out + 1] = { item = it, path = path }
            elseif it.kind == "action" or it.kind == "toggle" or it.kind == "number" then
                out[#out + 1] = { item = it, path = path }
            end
        end
    end
    for _, t in ipairs(TABS) do
        -- Combined sections name the pages worth indexing (not item grids or quest lists).
        for _, pf in ipairs(t.searchPages or { t.page }) do
            if not SEARCH_SKIP[pf] then
                local ok, pg = pcall(pf, table.unpack(t.args or {}))
                if ok and pg then add(pg.items, t.name, 1) end
            end
        end
    end
    return out
end

function Pages.search()
    local top = stack[#stack]
    local q = top and top.query or ""
    if not searchIndex or U.now() - searchAt > 5 then searchIndex, searchAt = buildSearchIndex(), U.now() end
    local items = { search(top) }
    if q == "" then
        items[#items + 1] = info("Type to search every section. Long lists like items and assets have their own search.")
    else
        local n = 0
        for _, e in ipairs(searchIndex) do
            if U.matches(e.item.label or "", q) then
                local copy = {}
                for k, v in pairs(e.item) do copy[k] = v end
                copy.note = e.path .. ((e.item.note and ("  -  " .. e.item.note)) or "")
                if copy.kind ~= "number" then copy.value = e.path end
                items[#items + 1] = copy
                n = n + 1
                if n >= 120 then break end
            end
        end
        if n == 0 then items[#items + 1] = info("Nothing matches \"" .. q .. "\".") end
    end
    return { title = "Search everything", items = items }
end

-- A section that holds several pages, with a "Show" row at the top to pick one.
local viewIndex = {}
local function views(id, list)
    return function()
        local idx = viewIndex[id] or 1
        local v = list[idx]
        local ok, pg = pcall(v[2], table.unpack(v[3] or {}))
        if not ok then pg = { title = v[1], items = { info(tostring(pg)) } } end
        local chooser = { kind = "number", label = "Show",
            note = "Left and Right switch between the pages in this section.",
            get = function() return list[viewIndex[id] or 1][1] end,
            step = function(d)
                viewIndex[id] = (((viewIndex[id] or 1) - 1 + d) % #list) + 1
                local top = stack[#stack]
                if top then top.query, top.typing, top.sel = "", false, 1 end
            end }
        table.insert(pg.items, 1, chooser)
        return pg
    end
end

-- Sidebar order and groups. `group` starts a new heading in the sidebar.
TABS = {
    { group = "You", name = "My character", icon = "me", page = Pages.me },
    { name = "Players", icon = "players", page = Pages.players },
    { group = "Give", name = "Give", icon = "items", page = views("give", {
        { "Items", Pages.items, { "__me" } }, { "Effects", Pages.buffs, { "__me" } } }), searchPages = {} },
    { group = "World", name = "Creatures", icon = "spawn", page = Pages.spawn },
    { name = "Building", icon = "build", page = Pages.build },
    { name = "World", icon = "world", page = Pages.world },
    { group = "Progress", name = "Progress", icon = "quests", page = views("progress", {
        { "Story and quests", Pages.quests }, { "Unlocks", Pages.unlocks } }), searchPages = { Pages.unlocks } },
    { group = "More", name = "Developer", icon = "dev", page = Pages.dev },
    { name = "Settings", icon = "settings", page = Pages.settings },
}

------------------------------------------------------------------------
-- Navigation
------------------------------------------------------------------------

UI.NAV = #TABS
UI.NAV_GROUPS = 0
for _, t in ipairs(TABS) do if t.group then UI.NAV_GROUPS = UI.NAV_GROUPS + 1 end end

for _, p in ipairs({ Pages.itemGroup, Pages.party, Pages.items, Pages.itemCat, Pages.buffs, Pages.buffCat, Pages.buffTarget, Pages.quest,
    Pages.quests, Pages.assets, Pages.assetCat, Pages.tables, Pages.dataTable, Pages.globals, Pages.global,
    Pages.creatures, Pages.player, Pages.typed, Pages.perks, Pages.upgrades, Pages.tutorials, Pages.pet,
    Pages.spot, Pages.profile, Pages.hotkeys, Pages.search, Pages.chat }) do
    if p then SEARCH_SKIP[p] = true end
end

local function selectable(it) return it ~= nil and it.kind ~= "heading" end

-- On grid pages, top.sel counts the list rows first, then the tiles.
local function gridCount(pg) return pg.grid and #pg.grid or 0 end
local function selected(pg, top)
    local n = #pg.items
    if top.sel > n and pg.grid then return pg.grid[top.sel - n] end
    return pg.items[top.sel]
end

-- Pages are rebuilt at most a few times a second, or straight after the
-- player changes something (pageGen bumps). Rebuilding on every redraw made
-- the menu lag: pages query the game for every switch they show.
local pageGen = 0
invalidate = function() pageGen = pageGen + 1 end

local function current()
    local top = stack[#stack]
    if not top then return nil, nil end
    local pg
    if top.pg and top.pgGen == pageGen and top.pgQuery == top.query and U.now() - top.pgAt < 0.5 then
        pg = top.pg
    else
        local ok, built = pcall(top.page, table.unpack(top.args or {}))
        if not ok then
            U.log("page error: %s", tostring(built))
            built = { title = "Something went wrong", items = { info(tostring(built)) } }
        end
        pg = built
        top.pg, top.pgGen, top.pgQuery, top.pgAt = pg, pageGen, top.query, U.now()
    end
    local n = #pg.items
    top.sel = U.clamp(top.sel or 1, 1, math.max(1, n + gridCount(pg)))
    if top.sel <= n and not selectable(pg.items[top.sel]) then
        for i = top.sel, n do if selectable(pg.items[i]) then top.sel = i; break end end
    end
    return top, pg
end

local function push(p, args) stack[#stack + 1] = { page = p, args = args or {}, sel = 1, query = "" } end

local function openTab(i)
    tab = ((i - 1) % #TABS) + 1
    capture = nil
    stack = {}
    push(TABS[tab].page, TABS[tab].args)
end

local function move(d)
    local top, pg = current()
    if not top then return end
    if pg.grid then
        -- Up/Down: by a row of tiles; from the top row, back to the list rows.
        local nI, nT, cols = #pg.items, #pg.grid, UI.GRID_COLS
        local s = top.sel
        local step = (math.abs(d) >= 10) and cols * UI.GRID_ROWS or cols
        local dir = d > 0 and 1 or -1
        if s <= nI then
            if dir > 0 and s >= nI and nT > 0 then top.sel = nI + 1; return end
            local nxt = s + dir
            while nxt >= 1 and nxt <= nI and not selectable(pg.items[nxt]) do nxt = nxt + dir end
            if nxt >= 1 and nxt <= nI then top.sel = nxt end
            return
        end
        local t = s - nI + dir * step
        if t < 1 then
            if s - nI <= cols then top.sel = nI else top.sel = nI + 1 end
        else
            top.sel = nI + math.min(t, nT)
        end
        return
    end
    local n = #pg.items
    if n == 0 then return end
    local dir = d > 0 and 1 or -1
    local s = top.sel
    for _ = 1, math.abs(d) do
        local nxt = s + dir
        while nxt >= 1 and nxt <= n and not selectable(pg.items[nxt]) do nxt = nxt + dir end
        if nxt < 1 or nxt > n then
            if math.abs(d) == 1 then
                nxt = dir > 0 and 1 or n
                while nxt >= 1 and nxt <= n and not selectable(pg.items[nxt]) do nxt = nxt + dir end
                if nxt >= 1 and nxt <= n then s = nxt end
            end
            break
        end
        s = nxt
    end
    top.sel = s
end

local function activateItem(it)
    invalidate()
    if not it or it.kind == "heading" or it.kind == "info" then return end
    if it.disabled then toast(false, it.reason or "Only the host can do that"); return end
    local top = stack[#stack]
    if it.kind == "page" then
        push(it.page, it.args)
    elseif it.kind == "search" then
        if top then top.typing = not top.typing end
    elseif it.kind == "action" then
        run(it.run)
    elseif it.kind == "toggle" then
        run(function() return it.set(not it.get()) end)
    elseif it.kind == "number" then
        it.step(1)
    end
end

local function activate()
    local top, pg = current()
    if not top then return end
    local it = selected(pg, top)
    if it and it.kind == "tile" then invalidate(); run(it.run) else activateItem(it) end
end

local function change(d)
    invalidate()
    local top, pg = current()
    if not top then return end
    if pg.grid and top.sel > #pg.items then
        top.sel = U.clamp(top.sel + d, #pg.items + 1, #pg.items + #pg.grid)
        return
    end
    local it = pg.items[top.sel]
    if it and it.kind == "number" and it.disabled then toast(false, it.reason or "Only the host can do that")
    elseif it and it.kind == "number" then it.step(d)
    elseif it and it.kind == "toggle" and it.disabled then toast(false, it.reason or "Only the host can do that")
    elseif it and it.kind == "toggle" then
        if it.get() ~= (d > 0) then run(function() return it.set(d > 0) end) end
    else move(d * 10) end
end

local function back()
    invalidate()
    if #stack > 1 then stack[#stack] = nil end
end

local function typing()
    local top = stack[#stack]
    return open and top ~= nil and top.typing == true
end

------------------------------------------------------------------------
-- Render
------------------------------------------------------------------------

local function render()
    if not open then return end
    local top, pg = current()
    if not top then return end
    local n, visible = #pg.items, UI.ROWS
    if pg.grid then visible = n end -- grid pages: the few control rows always show
    local first = (view.top == top) and view.first or 1
    if top.sel < first then first = top.sel end
    if top.sel > first + visible - 1 and top.sel <= n then first = top.sel - visible + 1 end
    if first > 1 and first == top.sel and pg.items[first - 1] and pg.items[first - 1].kind == "heading" then first = first - 1 end
    first = U.clamp(first, 1, math.max(1, n - visible + 1))
    view.first, view.top = first, top

    local rows = {}
    for i = first, math.min(n, first + visible - 1) do
        local it = pg.items[i]
        local value = it.value
        if it.kind == "number" then value = "<  " .. it.get() .. "  >" end
        rows[#rows + 1] = {
            kind = it.kind, label = it.label, value = value, verb = it.verb,
            on = it.kind == "toggle" and it.get() == true,
            selected = i == top.sel, disabled = it.disabled, danger = it.danger, idx = i,
            fav = it.fav, typing = it.kind == "search" and top.typing,
        }
    end

    local navItems = {}
    for i, t in ipairs(TABS) do navItems[i] = { name = t.name, icon = t.icon, group = t.group } end

    local role = "OFFLINE"
    if me() then role = G.isHost() and "HOST" or "GUEST" end

    top.title = pg.title
    local crumbs = { TABS[tab].name }
    for i = 2, #stack do crumbs[#crumbs + 1] = stack[i].title or "..." end
    -- Icon grid: keep the selected tile's row on screen.
    local gridModel
    if pg.grid then
        local cols, grows = UI.GRID_COLS, UI.GRID_ROWS
        local totalRows = math.max(1, math.ceil(#pg.grid / cols))
        local gfirst = (view.gtop == top) and view.gfirst or 1
        if top.sel > n then
            local r = math.ceil((top.sel - n) / cols)
            if r < gfirst then gfirst = r end
            if r > gfirst + grows - 1 then gfirst = r - grows + 1 end
        end
        gfirst = U.clamp(gfirst, 1, math.max(1, totalRows - grows + 1))
        view.gfirst, view.gtop = gfirst, top
        local tilesModel = {}
        local base = (gfirst - 1) * cols
        D.clearIconQueue()
        for k = 1, cols * grows do
            local e = pg.grid[base + k]
            if not e then break end
            local icon, known = D.peekIcon(e.cat, e.row)
            tilesModel[k] = {
                label = e.label, fav = e.fav, selected = (n + base + k) == top.sel,
                icon = icon, iconKey = e.favKey .. (known and ":1" or ":0"),
            }
        end
        gridModel = { tiles = tilesModel, firstRow = gfirst, totalRows = totalRows }
    end

    local sel = selected(pg, top)
    if sel and sel.kind == "tile" and not sel.note then
        local d = D.desc(sel.cat, sel.row)
        sel.note = (d ~= "" and d or sel.label) .. "      " .. sel.cat.name .. "  /  " .. sel.row
    end
    local count = #G.players()
    local crumb = table.concat(crumbs, "  /  ") .. string.format("      %d player%s", count, count == 1 and "" or "s")
    local desc = (sel and sel.note) or pg.crumb or ""
    if sel and sel.disabled and sel.reason then desc = sel.reason end

    UI.render({
        role = role, version = "v" .. VERSION, nav = navItems, tab = tab, section = TABS[tab].name,
        title = pg.title, crumb = crumb, desc = desc, key = tostring(tab) .. "/" .. #stack .. "/" .. tostring(top),
        rows = rows, above = first - 1, below = math.max(0, n - (first + visible - 1)), total = n,
        grid = gridModel,
    })
end

------------------------------------------------------------------------
-- Open / close
------------------------------------------------------------------------

local function setOpen(on)
    if on == open then return end
    open = on
    if on then
        -- Only one HIVEMIND menu at a time: HIVEMIND Graphics closes itself.
        U.setShared("HivemindActiveMenu", "main")
        if #stack == 0 then openTab(tab) end
        G.setMenuOpen(true)
        UI.show(true, me())
        render()
    else
        local top = stack[#stack]
        if top then top.typing = false end
        capture = nil
        G.setMenuOpen(false)
        UI.show(false, me())
        releaseAt = { U.now() + 0.25, U.now() + 0.75, U.now() + 1.5, U.now() + 3.0 }
    end
end

------------------------------------------------------------------------
-- Input
------------------------------------------------------------------------

-- Every key a hotkey may use, and what each one types into a search box.
-- These go through UE4SS keybinds only: hooking the game's widget key events
-- crashes UE4SS v4 in Grounded 2, so the menu never does that.
local HOTKEY_KEYS, TYPE_CHAR = {}, { SPACE = " " }
for c in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ"):gmatch(".") do
    HOTKEY_KEYS[#HOTKEY_KEYS + 1] = c
    TYPE_CHAR[c] = c:lower()
end
for n = 1, 12 do if n ~= 7 then HOTKEY_KEYS[#HOTKEY_KEYS + 1] = "F" .. n end end
local UPPER = { "ZERO", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN", "EIGHT", "NINE" }
for i, d in ipairs(UPPER) do
    HOTKEY_KEYS[#HOTKEY_KEYS + 1] = d
    HOTKEY_KEYS[#HOTKEY_KEYS + 1] = "NUM_" .. d
    TYPE_CHAR[d] = tostring(i - 1)
    TYPE_CHAR["NUM_" .. d] = tostring(i - 1)
end
for _, k in ipairs({ "INS", "DEL", "HOME", "END" }) do HOTKEY_KEYS[#HOTKEY_KEYS + 1] = k end
-- Typing only (not offered as hotkeys): names often contain _ and dots.
local TYPE_ONLY = { OEM_MINUS = "_", OEM_PERIOD = "." }
for k, ch in pairs(TYPE_ONLY) do TYPE_CHAR[k] = ch end

-- One handler per key: capture a hotkey, type into search, or run a hotkey.
local function onKey(name)
    if open then
        if capture then
            if name ~= "SPACE" then
                S.get("hotkeys")[capture] = name
                S.save()
                toast(true, "Bound to " .. name:gsub("_", " "))
                capture = nil
            end
            return
        end
        if typing() then
            local ch = TYPE_CHAR[name]
            if ch then
                local top = stack[#stack]
                top.query = (top.query or "") .. ch
                top.sel = 1
            end
        end
        return
    end
    for _, a in ipairs(HOTKEY_ACTIONS) do
        if S.get("hotkeys")[a.id] == name then run(a.run) end
    end
end

do
    local all = { "SPACE" }
    for _, k in ipairs(HOTKEY_KEYS) do all[#all + 1] = k end
    for k in pairs(TYPE_ONLY) do all[#all + 1] = k end
    for _, name in ipairs(all) do
        if Key[name] then
            RegisterKeyBind(Key[name], function()
                U.game(function()
                    onKey(name)
                    if open then render() end
                end)
            end)
        end
    end
end

local function bind(key, fn, opts)
    opts = opts or {}
    RegisterKeyBind(key, function()
        U.game(function()
            if opts.needsOpen and not open then return end
            if opts.notTyping and (typing() or capture) then return end
            fn()
            render()
        end)
    end)
end

bind(Key.F7, function() setOpen(not open) end)
bind(Key.TAB, function()
    if typing() or capture then return end
    push(Pages.search)
    stack[#stack].typing = true
end, { needsOpen = true })
bind(Key.ESCAPE, function()
    if capture then capture = nil; return end
    if typing() then stack[#stack].typing = false; return end
    setOpen(false)
end, { needsOpen = true })
bind(Key.Q, function() openTab(tab - 1) end, { needsOpen = true, notTyping = true })
bind(Key.E, function() openTab(tab + 1) end, { needsOpen = true, notTyping = true })
bind(Key.UP_ARROW, function() move(-1) end, { needsOpen = true })
bind(Key.DOWN_ARROW, function() move(1) end, { needsOpen = true })
bind(Key.NUM_EIGHT, function() move(-1) end, { needsOpen = true, notTyping = true })
bind(Key.NUM_TWO, function() move(1) end, { needsOpen = true, notTyping = true })
bind(Key.LEFT_ARROW, function() change(-1) end, { needsOpen = true })
bind(Key.RIGHT_ARROW, function() change(1) end, { needsOpen = true })
bind(Key.NUM_FOUR, function() change(-1) end, { needsOpen = true, notTyping = true })
bind(Key.NUM_SIX, function() change(1) end, { needsOpen = true, notTyping = true })
bind(Key.PAGE_UP, function() move(-10) end, { needsOpen = true })
bind(Key.PAGE_DOWN, function() move(10) end, { needsOpen = true })
bind(Key.RETURN, function()
    if typing() then stack[#stack].typing = false; return end
    activate()
end, { needsOpen = true })
bind(Key.NUM_FIVE, activate, { needsOpen = true, notTyping = true })
bind(Key.BACKSPACE, function()
    if capture then
        S.get("hotkeys")[capture] = nil; S.save(); capture = nil
        toast(true, "Hotkey cleared")
        return
    end
    local top = stack[#stack]
    if typing() then top.query = top.query:sub(1, -2); top.sel = 1; return end
    back()
end, { needsOpen = true })
bind(Key.F, function()
    local top, pg = current()
    local it = top and selected(pg, top)
    if not it or not it.favKey then return end
    local favs = S.get("favourites")
    favs[it.favKey] = (not favs[it.favKey]) or nil
    S.save()
    invalidate()
    toast(true, favs[it.favKey] and ("Favourited " .. it.label) or ("Removed " .. it.label))
end, { needsOpen = true, notTyping = true })

-- Left click on whatever the mouse is over (fallback: button press polling in UI.step).
local lmbSeen = false
bind(Key.LEFT_MOUSE_BUTTON, function()
    lmbSeen = true
    local kind, idx = UI.hovered()
    if kind == "nav" then openTab(idx)
    elseif kind == "row" then
        local top, pg = current()
        local i = view.first + idx - 1
        if top and selectable(pg.items[i]) then top.sel = i; activateItem(pg.items[i]) end
    elseif kind == "tile" then
        local top, pg = current()
        if top and pg.grid then
            local i = ((view.gfirst or 1) - 1) * UI.GRID_COLS + idx
            if pg.grid[i] then top.sel = #pg.items + i; invalidate(); run(pg.grid[i].run) end
        end
    end
end, { needsOpen = true })

------------------------------------------------------------------------
-- Loops
------------------------------------------------------------------------

-- ~60 fps while open or animating: tweens, mouse, ESP.
local espTick = 0
-- Every loop runs on the game thread. Touching menu state from UE4SS's async
-- thread raced the game thread, corrupted the Lua state and crashed UE4SS.
local function gameLoop(ms, fn)
    local body = function()
        local ok, err = pcall(fn)
        if not ok then U.log("loop error: %s", tostring(err)) end
        return false
    end
    if LoopInGameThreadWithDelay then
        LoopInGameThreadWithDelay(ms, body)
    else
        LoopAsync(ms, function() ExecuteInGameThread(body); return false end)
    end
end

gameLoop(16, function()
    if not open and not S.get("esp") and not UI.busy() then return end
    do
        UI.step()
        if open then
            local e = UI.takeEvents()
            local changed = e.hoverNav ~= nil
            if e.clickNav and not lmbSeen then openTab(e.clickNav); changed = true end
            local top, pg = current()
            if top and pg.grid and (e.scrollFirst or e.hoverTile or e.clickTile) then
                local n, cols = #pg.items, UI.GRID_COLS
                local totalRows = math.max(1, math.ceil(#pg.grid / cols))
                if e.scrollFirst then
                    view.gfirst = U.clamp(e.scrollFirst, 1, math.max(1, totalRows - UI.GRID_ROWS + 1))
                    view.gtop = top
                    if top.sel > n then
                        local r = math.ceil((top.sel - n) / cols)
                        local lastRow = view.gfirst + UI.GRID_ROWS - 1
                        if r < view.gfirst then top.sel = n + (view.gfirst - 1) * cols + 1 end
                        if r > lastRow then top.sel = n + math.min(#pg.grid, (lastRow - 1) * cols + 1) end
                    end
                end
                local k = e.clickTile or e.hoverTile
                if k then
                    local idx = ((view.gfirst or 1) - 1) * cols + k
                    if idx <= #pg.grid then
                        top.sel = n + idx
                        if e.clickTile and not lmbSeen then invalidate(); run(pg.grid[idx].run) end
                    end
                end
                e.scrollFirst = nil
                changed = true
            end
            if top and e.scrollFirst then
                -- Wheel scrolled the list: move the view, keep the selection inside it.
                local n = #pg.items
                local first = U.clamp(e.scrollFirst, 1, math.max(1, n - UI.ROWS + 1))
                view.first, view.top = first, top
                local last = math.min(n, first + UI.ROWS - 1)
                if top.sel < first or top.sel > last then
                    local pick = top.sel < first and first or last
                    local dir = top.sel < first and 1 or -1
                    while pick >= first and pick <= last and not selectable(pg.items[pick]) do pick = pick + dir end
                    if pick >= first and pick <= last then top.sel = pick end
                end
                changed = true
            end
            if top and e.hoverRow then
                local i = view.first + e.hoverRow - 1
                if selectable(pg.items[i]) and top.sel ~= i then top.sel = i; changed = true end
            end
            if top and e.clickRow and not lmbSeen then
                local i = view.first + e.clickRow - 1
                if selectable(pg.items[i]) then top.sel = i; activateItem(pg.items[i]); changed = true end
            end
            -- Load a few queued tile icons per frame; redraw when some arrive.
            if D.pumpIcons(3) then changed = true end
            if changed then render() end
        end
        espTick = espTick + 1
        if S.get("esp") and espTick % 2 == 0 then
            local pc = me()
            if pc then
                local lib = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
                local ok, scale = pcall(function() return lib:GetViewportScale(pc) end)
                UI.updateESP(G.espTargets(), S.get("espDistance"), S.get("espHealth"), ok and scale or 1.0)
            end
        end
    end
end)

-- Switches re-apply 4x a second; remembered switches apply once per character.
local function onMapChange()
    UI.destroy()
    UI.destroyESP()
    D.reset()
    G.frozenAt = {}
    G.devWidget = nil
    open = false
    stack = {}
    remembered = nil
    releaseAt = {}
end

gameLoop(250, function()
    do
        -- New local controller = new map/session: drop stale state.
        local pc = me()
        local addr = pc and pc:GetAddress() or nil
        if addr ~= lastPC then
            if lastPC ~= nil then onMapChange() end
            lastPC = addr
        end
        -- Belt and braces: hand the mouse back again shortly after closing.
        if not open and #releaseAt > 0 and U.now() >= releaseAt[1] then
            table.remove(releaseAt, 1)
            if pc then
                UI.releaseInput(pc)
                if #releaseAt == 0 then
                    -- Diagnostics: what still holds input after the last hand-back.
                    local function q(f) local ok, v = pcall(f); return ok and tostring(v) or "?" end
                    U.log("input after close: lookIgnored=%s moveIgnored=%s cursor=%s pawn=%s",
                        q(function() return pc:IsLookInputIgnored() end), q(function() return pc:IsMoveInputIgnored() end),
                        q(function() return pc.bShowMouseCursor end), q(function() return U.valid(pc.Pawn) end))
                end
            end
        end
        G.tick()
        if S.get("remember") then
            local pawn = G.myPawn()
            if pawn then
                local addr = pawn:GetAddress()
                if remembered ~= addr then
                    remembered = addr
                    local saved = S.get("me") or {}
                    local pc = me()
                    for _, k in ipairs({ "god", "food", "stamina" }) do
                        if saved[k] then G.setFlag(pc, k, true) end
                    end
                end
            end
        end
        if open and U.getShared("HivemindActiveMenu") == "gfx" then setOpen(false) end
        if open then
            UI.keepFocus(me())
            render()
        end
    end
end)

-- Widgets die on map change. The controller check in the 250 ms loop catches it;
-- the LoadMap hook (when UE4SS can install it) catches it sooner.
pcall(function()
    RegisterLoadMapPostHook(function() U.game(onMapChange) end)
end)

-- A hot reload starts a fresh copy of the mod, but the old copy's widgets stay
-- on screen and nothing answers their F7 any more. Remove them on load.
U.game(function()
    local n = 0
    for _, w in ipairs(FindAllOf("UserWidget") or {}) do
        local ok, name = pcall(function() return U.str(w:GetFName()) end)
        if ok and (name:find("^HivemindMenu") or name:find("^HivemindESP")) then
            pcall(function() w:RemoveFromParent() end)
            n = n + 1
        end
    end
    if n > 0 then
        local pc = me()
        if pc then UI.releaseInput(pc) end
        U.log("removed %d menu widgets left by an earlier load", n)
    end
end)

U.log("HIVEMIND %s loaded. Press F7 in game.", VERSION)
