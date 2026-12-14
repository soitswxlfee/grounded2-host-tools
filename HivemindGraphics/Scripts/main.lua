-- HIVEMIND Graphics: frame generation, beyond-max graphics, ray tracing and
-- smoothness tweaks for Grounded 2, in its own UE4SS mod.
--
-- F8 opens/closes. Q/E switch sections. Up/Down select, Left/Right change,
-- Enter runs, Backspace goes back, Esc closes. Mouse: hover, click, wheel.
-- Runs on its own and doesn't need HIVEMIND (F7); only one of the two menus
-- is open at a time.
local U = require("util")
local S = require("store")
local UI = require("ui")
local P = require("tweaks")

local VERSION = "1.0.0"

UI.configure({
    prefix = "HivemindGfx", side = "right", wordmark = "graphics_wordmark.png", name = "HIVEMIND GRAPHICS",
    hints = "F8 Close   Q/E Section   Enter Run   Left/Right Change   Bksp Back",
})
UI.NAV = 7

------------------------------------------------------------------------
-- First run: bring over tweaks saved by HIVEMIND before the split.
------------------------------------------------------------------------

if S.get("migrated") ~= true then
    local f = io.open(U.dir .. "/../HostTools/settings.lua", "r")
    if f then
        local txt = f:read("*a")
        f:close()
        local chunk = load("return " .. txt, "hivemind settings", "t", {})
        local ok, t = pcall(chunk or function() end)
        if ok and type(t) == "table" and type(t.perf) == "table" then
            S.data.perf = t.perf
            if t.perfAuto ~= nil then S.data.perfAuto = t.perfAuto end
            U.log("brought over %d saved tweaks from HIVEMIND", (function() local n = 0; for _ in pairs(t.perf) do n = n + 1 end; return n end)())
        end
    end
    S.data.migrated = true
    S.save()
end

------------------------------------------------------------------------
-- State
------------------------------------------------------------------------

local open = false
local tab = 1
local stack = {}
local view = { first = 1, top = nil }
local releaseAt = {}
local lastPC = nil
local applyAt = {}
local LISTS = { scale = { 0.8, 0.9, 1.0, 1.1, 1.2, 1.35, 1.5 } }

local function me() return P.localPC() end
local function toast(ok, msg) UI.toast(tostring(msg or ""), ok ~= false) end

local pageGen = 0
local function invalidate() pageGen = pageGen + 1 end

local function run(fn)
    invalidate()
    local ok, a, b = pcall(fn)
    if not ok then
        toast(false, (tostring(a):gsub("^.-:%d+: ", "")))
        U.log("%s", tostring(a))
        return
    end
    if a ~= nil then toast(a, b) end
end

------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------

local function H(label) return { kind = "heading", label = label } end
local function info(label, value, note) return { kind = "info", label = label, value = value, note = note } end
local function act(label, fn, opts)
    local it = { kind = "action", label = label, run = fn }
    for k, v in pairs(opts or {}) do it[k] = v end
    return it
end
local function page(label, fn, args, value) return { kind = "page", label = label, page = fn, args = args or {}, value = value } end

-- One row per tweak in a group.
local function tweakRows(items, groupId)
    for _, t in ipairs(P.TWEAKS) do
        if t.group == groupId then
            local it
            if t.kind == "switch" then
                it = { kind = "toggle", label = t.label, get = function() return P.isOn(t) end,
                    set = function(v) return P.setSwitch(t, v) end }
            else
                it = { kind = "number", label = t.label, get = function() return P.choiceLabel(t) end,
                    step = function(d) P.stepChoice(t, d) end }
            end
            it.note = t.note
            if not P.available(t) then
                it.disabled = true
                it.reason = t.requiresRT
                    and "The game didn't start with ray tracing support, so its RT shaders aren't loaded. Turning it on anyway could crash the game."
                    or "This game version doesn't have that setting."
                it.label = it.label .. (t.requiresRT and " (no RT in this build)" or " (not in this build)")
            end
            items[#items + 1] = it
        end
    end
    return items
end

------------------------------------------------------------------------
-- Pages
------------------------------------------------------------------------

local Pages = {}

function Pages.overview()
    local fps = P.fps()
    return { title = "Overview", items = {
        H("Now"),
        info("Frame rate", fps and string.format("%d FPS", math.floor(fps + 0.5)) or "measuring",
            "Real rendered frames. Generated frames from frame generation aren't counted."),
        info("DLSS Frame Generation", P.frameGenStatus()),
        info("Hardware ray tracing", P.rtStatus()),
        H("One click"),
        act("Ultra+ graphics", function() return P.applyUltraPlus() end, { verb = "APPLY",
            note = "Pushes view distance, grass, shadows, detail, lighting and fog past the game's own maximum and turns depth of field off. Costs FPS: pair it with frame generation." }),
        act("Smoothness tweaks", function() return P.applyRecommended() end, { verb = "APPLY",
            note = "Frame pacing and stutter tweaks that don't change how the game looks." }),
        act("Put the game's own settings back", function() return P.restoreAll() end, { verb = "RESTORE", danger = true,
            note = "Undoes every tweak from this mod and restores the values the game had." }),
        { kind = "toggle", label = "Apply my tweaks every time the game loads", get = function() return S.get("perfAuto") ~= false end,
            set = function(v) S.set("perfAuto", v); return true, v and "Tweaks will apply on load" or "Tweaks won't apply on load" end,
            note = "The game re-applies its own graphics settings while loading, so the mod applies yours again a few seconds later." },
        H("Best results"),
        info("In the game's settings: quality High or Epic", nil, "The game's own settings come first. Ultra+ builds on top of them."),
        info("Global illumination: On", nil, "The biggest single visual upgrade in the game's own menu."),
        info("Upscaler DLSS, Quality or Balanced", nil, "Then turn on frame generation here to pay for it."),
    } }
end

function Pages.upscaling()
    local items = { H("Frame generation (hidden by the game)") }
    tweakRows(items, "frame")
    items[#items + 1] = H("Sharper image")
    tweakRows(items, "image")
    return { title = "Upscaling and frame generation", items = items }
end

function Pages.ultra()
    local items = {
        act("Apply Ultra+ to everything below", function() return P.applyUltraPlus() end, { verb = "APPLY" }),
        H("Beyond the game's max (costs FPS)"),
    }
    tweakRows(items, "beyond")
    return { title = "Ultra+", items = items }
end

function Pages.rt()
    local items = { info("Status", P.rtStatus(), "Ray tracing only unlocks if the game started with it. It can't be switched on later."), H("Ray tracing (RTX)") }
    tweakRows(items, "rt")
    return { title = "Hardware ray tracing", items = items }
end

function Pages.smooth()
    local items = {
        act("Turn all of these on", function() return P.applyRecommended() end, { verb = "APPLY" }),
        H("Smoother frames (no visual change)"),
    }
    tweakRows(items, "cpu")
    return { title = "Smoothness", items = items }
end

function Pages.pacing()
    local items = { H("Frame pacing") }
    tweakRows(items, "pace")
    return { title = "Frame pacing", items = items }
end

function Pages.settings()
    return { title = "Settings", items = {
        H("Appearance"),
        { kind = "number", label = "Accent colour", get = function() return S.get("theme") end,
            step = function(d)
                S.set("theme", U.cycle(UI.THEMES, S.get("theme"), d))
                UI.applyTheme(S.get("theme"))
                UI.destroy(); UI.show(true, me())
            end },
        { kind = "number", label = "Menu size", get = function() return string.format("%d%%", math.floor(S.get("scale") * 100 + 0.5)) end,
            step = function(d) S.set("scale", U.cycle(LISTS.scale, S.get("scale"), d)); UI.setScale() end },
        { kind = "toggle", label = "Animations", get = function() return S.get("animations") end,
            set = function(v) S.set("animations", v); return true, "Animations " .. (v and "on" or "off") end },
        H("About"),
        info("HIVEMIND Graphics", "v" .. VERSION),
        info("Open and close", "F8"),
        info("Settings file", "HivemindGraphics/settings.lua"),
    } }
end

local TABS = {
    { name = "Overview", icon = "perf", page = Pages.overview },
    { name = "Upscaling", icon = "fg", page = Pages.upscaling },
    { name = "Ultra+", icon = "ultra", page = Pages.ultra },
    { name = "Ray tracing", icon = "rt", page = Pages.rt },
    { name = "Smoothness", icon = "smooth", page = Pages.smooth },
    { name = "Pacing", icon = "pace", page = Pages.pacing },
    { name = "Settings", icon = "settings", page = Pages.settings },
}

------------------------------------------------------------------------
-- Navigation
------------------------------------------------------------------------

local function selectable(it) return it ~= nil and it.kind ~= "heading" end

local function current()
    local top = stack[#stack]
    if not top then return nil, nil end
    local pg
    if top.pg and top.pgGen == pageGen and U.now() - top.pgAt < 0.5 then
        pg = top.pg
    else
        local ok, built = pcall(top.page, table.unpack(top.args or {}))
        if not ok then
            U.log("page error: %s", tostring(built))
            built = { title = "Something went wrong", items = { info(tostring(built)) } }
        end
        pg = built
        top.pg, top.pgGen, top.pgAt = pg, pageGen, U.now()
    end
    local n = #pg.items
    top.sel = U.clamp(top.sel or 1, 1, math.max(1, n))
    if not selectable(pg.items[top.sel]) then
        for i = top.sel, n do if selectable(pg.items[i]) then top.sel = i; break end end
    end
    return top, pg
end

local function push(p, args) stack[#stack + 1] = { page = p, args = args or {}, sel = 1 } end

local function openTab(i)
    invalidate()
    tab = ((i - 1) % #TABS) + 1
    stack = {}
    push(TABS[tab].page, TABS[tab].args)
end

local function move(d)
    local top, pg = current()
    if not top then return end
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
    if it.disabled then toast(false, it.reason or "Not available"); return end
    if it.kind == "page" then push(it.page, it.args)
    elseif it.kind == "action" then run(it.run)
    elseif it.kind == "toggle" then run(function() return it.set(not it.get()) end)
    elseif it.kind == "number" then run(function() it.step(1) end)
    end
end

local function activate()
    local top, pg = current()
    if top then activateItem(pg.items[top.sel]) end
end

local function change(d)
    invalidate()
    local top, pg = current()
    if not top then return end
    local it = pg.items[top.sel]
    if it and (it.kind == "number" or it.kind == "toggle") and it.disabled then
        toast(false, it.reason or "Not available")
    elseif it and it.kind == "number" then run(function() it.step(d) end)
    elseif it and it.kind == "toggle" then
        if it.get() ~= (d > 0) then run(function() return it.set(d > 0) end) end
    else move(d * 10) end
end

local function back()
    invalidate()
    if #stack > 1 then stack[#stack] = nil end
end

------------------------------------------------------------------------
-- Render
------------------------------------------------------------------------

local function render()
    if not open then return end
    local top, pg = current()
    if not top then return end
    local n, visible = #pg.items, UI.ROWS
    local first = (view.top == top) and view.first or 1
    if top.sel < first then first = top.sel end
    if top.sel > first + visible - 1 then first = top.sel - visible + 1 end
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
        }
    end

    local navItems = {}
    for i, t in ipairs(TABS) do navItems[i] = { name = t.name, icon = t.icon } end
    top.title = pg.title
    local crumbs = { TABS[tab].name }
    for i = 2, #stack do crumbs[#crumbs + 1] = stack[i].title or "..." end
    local sel = pg.items[top.sel]
    local desc = (sel and sel.note) or pg.crumb or ""
    if sel and sel.disabled and sel.reason then desc = sel.reason end
    local fps = P.fps()

    UI.render({
        role = fps and string.format("%d FPS", math.floor(fps + 0.5)) or "GRAPHICS", version = "v" .. VERSION,
        nav = navItems, tab = tab, section = TABS[tab].name, title = pg.title,
        crumb = table.concat(crumbs, "  /  "), desc = desc, key = tostring(tab) .. "/" .. #stack .. "/" .. tostring(top),
        rows = rows, above = first - 1, below = math.max(0, n - (first + visible - 1)), total = n,
    })
end

------------------------------------------------------------------------
-- Open / close
------------------------------------------------------------------------

local function setOpen(on)
    if on == open then return end
    open = on
    if on then
        U.setShared("HivemindActiveMenu", "gfx") -- HIVEMIND closes itself
        if #stack == 0 then openTab(tab) end
        UI.show(true, me())
        render()
    else
        UI.show(false, me())
        releaseAt = { U.now() + 0.25, U.now() + 0.75, U.now() + 1.5, U.now() + 3.0 }
    end
end

------------------------------------------------------------------------
-- Input (UE4SS keybinds only; widget key hooks crash UE4SS in this game)
------------------------------------------------------------------------

local function bind(key, fn, opts)
    if not key then return end
    opts = opts or {}
    RegisterKeyBind(key, function()
        U.game(function()
            if opts.needsOpen and not open then return end
            fn()
            render()
        end)
    end)
end

bind(Key.F8, function() setOpen(not open) end)
bind(Key.ESCAPE, function() setOpen(false) end, { needsOpen = true })
bind(Key.Q, function() openTab(tab - 1) end, { needsOpen = true })
bind(Key.E, function() openTab(tab + 1) end, { needsOpen = true })
bind(Key.UP_ARROW, function() move(-1) end, { needsOpen = true })
bind(Key.DOWN_ARROW, function() move(1) end, { needsOpen = true })
bind(Key.LEFT_ARROW, function() change(-1) end, { needsOpen = true })
bind(Key.RIGHT_ARROW, function() change(1) end, { needsOpen = true })
bind(Key.PAGE_UP, function() move(-10) end, { needsOpen = true })
bind(Key.PAGE_DOWN, function() move(10) end, { needsOpen = true })
bind(Key.RETURN, activate, { needsOpen = true })
bind(Key.BACKSPACE, back, { needsOpen = true })

local lmbSeen = false
bind(Key.LEFT_MOUSE_BUTTON, function()
    lmbSeen = true
    local kind, idx = UI.hovered()
    if kind == "nav" then openTab(idx)
    elseif kind == "row" then
        local top, pg = current()
        local i = view.first + idx - 1
        if top and selectable(pg.items[i]) then top.sel = i; activateItem(pg.items[i]) end
    end
end, { needsOpen = true })

------------------------------------------------------------------------
-- Loops (game thread only)
------------------------------------------------------------------------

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
    if not open and not UI.busy() then return end
    UI.step()
    if not open then return end
    local e = UI.takeEvents()
    local changed = e.hoverNav ~= nil
    if e.clickNav and not lmbSeen then openTab(e.clickNav); changed = true end
    local top, pg = current()
    if top and e.scrollFirst then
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
    if changed then render() end
end)

local function onMapChange()
    UI.destroy()
    open = false
    stack = {}
    releaseAt = {}
end

gameLoop(250, function()
    local pc = me()
    local addr = pc and pc:GetAddress() or nil
    if addr ~= lastPC then
        if lastPC ~= nil then onMapChange() end
        lastPC = addr
        -- The game re-applies its own graphics settings while loading.
        if addr and S.get("perfAuto") ~= false then applyAt = { U.now() + 3, U.now() + 12 } end
    end
    if #applyAt > 0 and U.now() >= applyAt[1] then
        table.remove(applyAt, 1)
        local ok, n = pcall(P.applySaved)
        if ok and n > 0 and #applyAt == 0 then U.log("applied %d graphics tweaks", n) end
    end
    if not open and #releaseAt > 0 and U.now() >= releaseAt[1] then
        table.remove(releaseAt, 1)
        if pc then UI.releaseInput(pc) end
    end
    pcall(P.sampleFps)
    if open and U.getShared("HivemindActiveMenu") == "main" then setOpen(false) end
    if open then
        UI.keepFocus(pc)
        render()
    end
end)

pcall(function() RegisterLoadMapPostHook(function() U.game(onMapChange) end) end)

-- A hot reload leaves the old copy's widgets on screen: remove them.
U.game(function()
    local n = 0
    for _, w in ipairs(FindAllOf("UserWidget") or {}) do
        local ok, name = pcall(function() return U.str(w:GetFName()) end)
        if ok and name:find("^HivemindGfx") then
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

U.log("HIVEMIND Graphics %s loaded. Press F8 in game.", VERSION)
