-- HIVEMIND in-game UI, built from plain UMG widgets at runtime (no .pak needed).
--
-- A side panel docked on the left, so the game stays visible:
--
--  +---------------------------------------------+
--  | [mark] HIVEMIND                 HOST  v1.5  |   header
--  | [P][M][P][S][B][I][B][W][Q][U][D][F][S]     |   section dock
--  | Page title                                  |
--  | Section / Sub page                          |   breadcrumb
--  |---------------------------------------------|
--  |  HEADING                                    |
--  | |Row label ......................... value  |#  16 rows + scrollbar
--  |  ...                                        |#
--  |---------------------------------------------|
--  | Description of the selected row             |   description strip
--  | F7 Close  Q/E Section  Enter Run  Tab Search|   key hints
--  +---------------------------------------------+
--                                    [toast] top right of the screen
--
-- Everything animates through a small tween engine driven by UI.step(),
-- which must only ever run on the game thread.
local U = require("util")
local S = require("store")

-- Each build gets a unique object name. The outer (GameInstance) lives for the
-- whole session, so reusing a name would make Unreal "replace" a live widget.
local buildSerial = 0
local function uniqueName(base)
    buildSerial = buildSerial + 1
    return FName(string.format("%s_%d_%d", base, buildSerial, math.floor(os.time() % 100000)))
end

-- Counts (ROWS, GRID_COLS, GRID_ROWS, NAV_H) are worked out from the screen
-- size when the menu is built; these are only starting values.
local UI = { ROWS = 14, NAV = 13, ROW_H = 42.0, NAV_H = 44.0,
    GRID_COLS = 8, GRID_ROWS = 3, TILE_W = 150.0, TILE_H = 168.0, TILE_GAP = 10.0, ICON = 92.0 }

------------------------------------------------------------------------
-- Colours
------------------------------------------------------------------------

-- sRGB hex -> linear colour (UMG colours are linear).
local function hex(h, a)
    local function ch(i)
        local v = tonumber(h:sub(i, i + 1), 16) / 255
        return v <= 0.04045 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4
    end
    return { R = ch(1), G = ch(3), B = ch(5), A = a or 1.0 }
end
local function tint(c, a) return { R = c.R, G = c.G, B = c.B, A = a } end

UI.THEMES = { "Amber", "Emerald", "Violet", "Ice", "Rose" }
local THEME_HEX = { Amber = "F5A524", Emerald = "3DDC97", Violet = "A78BFA", Ice = "5CC8FF", Rose = "F472B6" }

local C = {
    panel    = hex("0B0E13", 1.0),
    header   = hex("10141B", 1.0),
    row      = hex("141922", 0.0),
    rowHover = hex("1B212B"),
    strip    = hex("121720"),
    track    = hex("2E3542"),
    good     = hex("3DDC97"),
    bad      = hex("F05D5E"),
    text     = hex("E9ECF1"),
    muted    = hex("8C95A3"),
    dim      = hex("4E5663"),
    line     = hex("FFFFFF", 0.07),
    white    = hex("FFFFFF"),
    shadow   = hex("000000", 0.45),
    none     = { R = 0, G = 0, B = 0, A = 0 },
}
UI.C = C

-- Per-mod look: HIVEMIND docks left, HIVEMIND Graphics docks right.
UI.cfg = {
    prefix = "Hivemind", side = "left", wordmark = "logo_wordmark.png", name = "HIVEMIND",
    hints = "F7 Close   Q/E Section   Enter Run   Bksp Back   Tab Search",
}
function UI.configure(t) for k, v in pairs(t) do UI.cfg[k] = v end end

function UI.applyTheme(name)
    C.accent = hex(THEME_HEX[name] or THEME_HEX.Amber)
    C.accentSoft = tint(C.accent, 0.14)
    C.accentLine = tint(C.accent, 0.55)
end
UI.applyTheme(S.get("theme"))

------------------------------------------------------------------------
-- Tween engine (game thread only)
------------------------------------------------------------------------

local tweens = {}

local function tween(key, dur, from, to, apply, done)
    if not S.get("animations") then dur = 0 end
    if dur <= 0 then
        tweens[key] = nil
        apply(to)
        if done then done() end
        return
    end
    tweens[key] = { t0 = U.now(), dur = dur, from = from, to = to, apply = apply, done = done }
    apply(from)
end

------------------------------------------------------------------------
-- Widget helpers
------------------------------------------------------------------------

local widget, tree, worldCtx
local refs = {}
local rows, nav, tiles = {}, {}, {}
local state = { contentKey = nil, tab = nil, toastUntil = 0, open = false, pop = 1.0 }

local function new(path, name)
    return StaticConstructObject(StaticFindObject(path), tree, FName(name))
end

local function slate(c) return { SpecifiedColor = c, ColorUseRule = 0 } end

local function round(border, r)
    pcall(function()
        local b = border.Background
        b.DrawAs = 4 -- RoundedBox
        b.OutlineSettings.RoundingType = 0
        b.OutlineSettings.CornerRadii = { X = r, Y = r, Z = r, W = r }
    end)
end

local function box(name, color, radius, l, t, r, b)
    local bd = new("/Script/UMG.Border", name)
    round(bd, radius or 0)
    bd:SetBrushColor(color)
    bd:SetPadding({ Left = l or 0, Top = t or 0, Right = r or l or 0, Bottom = b or t or 0 })
    return bd
end

local function text(name, size, weight, color)
    local tb = new("/Script/UMG.TextBlock", name)
    pcall(function()
        tb.Font.Size = size
        tb.Font.TypefaceFontName = FName(weight or "Regular")
    end)
    tb:SetText(FText(" "))
    if color then tb:SetColorAndOpacity(slate(color)) end
    return tb
end

-- Every call into Unreal costs time, so each setter remembers what it last
-- wrote to a widget and skips the call when nothing changed.
local last = setmetatable({}, { __mode = "k" })
local function ck(c) return c and string.format("%.3f,%.3f,%.3f,%.3f", c.R, c.G, c.B, c.A) or "" end
local function changed(w, field, value)
    local l = last[w]
    if not l then l = {}; last[w] = l end
    if l[field] == value then return false end
    l[field] = value
    return true
end

local function setText(tb, s, color)
    if tb == nil then return end
    s = (s and s ~= "") and s or " "
    if changed(tb, "text", s) then pcall(function() tb:SetText(FText(s)) end) end
    if color and changed(tb, "color", ck(color)) then pcall(function() tb:SetColorAndOpacity(slate(color)) end) end
end

local function setFont(tb, size, weight)
    if not changed(tb, "font", size .. weight) then return end
    pcall(function()
        tb.Font.Size = size
        tb.Font.TypefaceFontName = FName(weight)
    end)
end

local function brush(bd, color)
    if bd ~= nil and changed(bd, "brush", ck(color)) then pcall(function() bd:SetBrushColor(color) end) end
end

local function tintImg(img, color)
    if img ~= nil and changed(img, "tint", ck(color)) then pcall(function() img:SetColorAndOpacity(color) end) end
end

local function sized(name, w, h, child)
    local s = new("/Script/UMG.SizeBox", name)
    if w then s:SetWidthOverride(w) end
    if h then s:SetHeightOverride(h) end
    if child then s:SetContent(child) end
    return s
end

local textures = {}
local function texture(file)
    if textures[file] ~= nil then return textures[file] or nil end
    local lib = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    local path = U.dir .. "/Assets/" .. file
    local ok, tex = pcall(function() return lib:ImportFileAsTexture2D(worldCtx, path) end)
    if ok and U.valid(tex) then
        textures[file] = tex
        return tex
    end
    U.log("could not load %s", path)
    textures[file] = false
    return nil
end

-- Images are wrapped in a SizeBox: the brush otherwise draws at 32x32.
local function image(name, file, w, h, color)
    local img = new("/Script/UMG.Image", name)
    local tex = texture(file)
    if tex then pcall(function() img:SetBrushFromTexture(tex, false) end) end
    pcall(function() img:SetBrushSize({ X = w, Y = h }) end)
    pcall(function() img:SetDesiredSizeOverride({ X = w, Y = h }) end)
    if color then pcall(function() img:SetColorAndOpacity(color) end) end
    return img, tex ~= nil, sized(name .. "S", w, h, img)
end

local function setIcon(img, file)
    local tex = texture(file)
    if tex then pcall(function() img:SetBrushFromTexture(tex, false) end) end
end

-- Transparent button used only for mouse hover / click detection.
local function hitButton(name, child)
    local btn = new("/Script/UMG.Button", name)
    pcall(function() btn:SetBackgroundColor(C.none) end)
    pcall(function() btn.IsFocusable = false end)
    local slot = btn:SetContent(child)
    -- Buttons centre their content by default; make it fill.
    pcall(function()
        slot:SetHorizontalAlignment(0)
        slot:SetVerticalAlignment(0)
        slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
    end)
    return btn
end

local function pad(slot, l, t, r, b)
    pcall(function() slot:SetPadding({ Left = l or 0, Top = t or 0, Right = r or 0, Bottom = b or 0 }) end)
end
local function fill(slot, weight) pcall(function() slot:SetSize({ SizeRule = 1, Value = weight or 1.0 }) end) end
local function vcenter(slot) pcall(function() slot:SetVerticalAlignment(2) end) end
local function hcenter(slot) pcall(function() slot:SetHorizontalAlignment(2) end) end

local function vis(w, on) if w ~= nil and changed(w, "vis", on and 3 or 1) then pcall(function() w:SetVisibility(on and 3 or 1) end) end end
local function visBtn(w, on) if w ~= nil and changed(w, "vis", on and 0 or 1) then pcall(function() w:SetVisibility(on and 0 or 1) end) end end
local function padC(slot, l, t, r, b)
    if slot ~= nil and changed(slot, "pad", l .. "," .. t .. "," .. r .. "," .. b) then pad(slot, l, t, r, b) end
end
local function opacity(w, a) if U.valid(w) then w:SetRenderOpacity(a) end end
local function translate(w, x, y) if U.valid(w) then w:SetRenderTranslation({ X = x, Y = y }) end end

local function divider(parent, name, t, b)
    local d = box(name, C.line, 0)
    pad(parent:AddChildToVerticalBox(sized(name .. "S", nil, 1.0, d)), 0, t or 0, 0, b or 0)
end

------------------------------------------------------------------------
-- Build
------------------------------------------------------------------------

function UI.valid() return U.valid(widget) end

local function buildRow(i, parent)
    local tile = box("HMRow" .. i, C.none, 6, 10, 0)
    local tileS = sized("HMRowS" .. i, nil, UI.ROW_H, tile)
    local h = new("/Script/UMG.HorizontalBox", "HMRowH" .. i)
    tile:SetContent(h)

    local bar = box("HMRowBar" .. i, C.accent, 2)
    local barS = sized("HMRowBarS" .. i, 3.0, 20.0, bar)
    vcenter(h:AddChildToHorizontalBox(barS))

    local _, _, favS = image("HMRowFav" .. i, "icon_dot.png", 8, 8, C.accent)
    local favSlot = h:AddChildToHorizontalBox(favS)
    vcenter(favSlot); pad(favSlot, 8, 0, 0, 0)

    local knob = box("HMKnob" .. i, C.white, 6)
    local knobS = sized("HMKnobS" .. i, 12.0, 12.0, knob)
    local track = box("HMTrack" .. i, C.track, 8, 2, 2)
    pcall(function() track:SetHorizontalAlignment(1) end)
    pcall(function() track:SetVerticalAlignment(2) end)
    track:SetContent(knobS)
    local trackS = sized("HMTrackS" .. i, 30.0, 16.0, track)
    local ts = h:AddChildToHorizontalBox(trackS)
    vcenter(ts); pad(ts, 8, 0, 0, 0)

    local label = text("HMLabel" .. i, 17, "Regular", C.text)
    local ls = h:AddChildToHorizontalBox(label)
    fill(ls); vcenter(ls); pad(ls, 10, 0, 0, 0)

    local val = box("HMVal" .. i, C.none, 5, 7, 1)
    local valText = text("HMValText" .. i, 14, "Bold", C.accent)
    val:SetContent(valText)
    local vs = h:AddChildToHorizontalBox(val)
    vcenter(vs); pad(vs, 8, 0, 0, 0)

    local btn = hitButton("HMRowBtn" .. i, tileS)
    pad(parent:AddChildToVerticalBox(btn), 0, 1, 0, 0)
    return {
        btn = btn, tile = tile, tileS = tileS, bar = barS, fav = favS, track = track, trackS = trackS,
        knob = knobS, label = label, ls = ls, val = val, valText = valText,
        selT = 0, onT = 0, hoverT = 0, kind = nil, hovered = false, pressed = false,
    }
end

local function buildNavItem(i, parent)
    -- Group heading above the item (hidden unless this item starts a group).
    local cap = text("HMNavGroup" .. i, 11, "Bold", C.dim)
    local capSlot = parent:AddChildToVerticalBox(cap)
    pad(capSlot, 12, i > 1 and 14 or 0, 0, 6)
    vis(cap, false)
    local bg = box("HMNav" .. i, C.none, 10, 12, 0)
    local h = new("/Script/UMG.HorizontalBox", "HMNavH" .. i)
    bg:SetContent(h)
    local img, _, imgS = image("HMNavIcon" .. i, "icon_dot.png", 22, 22, C.muted)
    vcenter(h:AddChildToHorizontalBox(imgS))
    local label = text("HMNavText" .. i, 16, "Regular", C.muted)
    local ls = h:AddChildToHorizontalBox(label)
    vcenter(ls); pad(ls, 14, 0, 0, 0)
    local btn = hitButton("HMNavBtn" .. i, sized("HMNavS" .. i, nil, UI.NAV_H, bg))
    pad(parent:AddChildToVerticalBox(btn), 0, i > 1 and 3 or 0, 0, 0)
    return { btn = btn, bg = bg, icon = img, label = label, cap = cap, iconFile = nil, hovered = false, pressed = false }
end

local function buildTile(k, parent)
    local bg = box("HMTile" .. k, tint(C.white, 0.035), 10, 8, 12, 8, 8)
    local v = new("/Script/UMG.VerticalBox", "HMTileV" .. k)
    bg:SetContent(v)
    local img, _, imgS = image("HMTileIcon" .. k, "icon_dot.png", UI.ICON, UI.ICON)
    hcenter(v:AddChildToVerticalBox(imgS))
    local name = text("HMTileName" .. k, 13, "Regular", C.text)
    pcall(function() name:SetAutoWrapText(true) end)
    pcall(function() name:SetJustification(1) end) -- centre
    local ns = v:AddChildToVerticalBox(sized("HMTileNameS" .. k, nil, 38.0, name))
    pad(ns, 0, 8, 0, 0)
    local _, _, favS = image("HMTileFav" .. k, "icon_dot.png", 9, 9, C.accent)
    local cell = new("/Script/UMG.Overlay", "HMTileOv" .. k)
    cell:AddChildToOverlay(bg)
    local fs = cell:AddChildToOverlay(favS)
    pcall(function() fs:SetHorizontalAlignment(3); fs:SetVerticalAlignment(1); fs:SetPadding({ Left = 0, Top = 8, Right = 8, Bottom = 0 }) end)
    local btn = hitButton("HMTileBtn" .. k, sized("HMTileS" .. k, UI.TILE_W, UI.TILE_H, cell))
    pad(parent:AddChildToHorizontalBox(btn), 0, 0, UI.TILE_GAP, 0)
    return { btn = btn, bg = bg, img = img, name = name, fav = favS, hovered = false, pressed = false, iconKey = nil }
end

-- Sizes everything from the screen: the menu fills the viewport (in Slate
-- units, so it follows the game's UI scaling) and the number of list rows,
-- grid columns and grid rows is whatever fits.
local function layout(ctx)
    local W, H = 1920.0, 1080.0
    local lib = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    pcall(function()
        local size = lib:GetViewportSize(ctx)
        local scale = lib:GetViewportScale(ctx)
        if size and size.X and size.X > 0 and scale and scale > 0 then W, H = size.X / scale, size.Y / scale end
    end)
    local M, SIDEBAR, GAP, PADC = 32.0, 270.0, 18.0, 28.0
    local contentW = W - 2 * M - SIDEBAR - GAP - 2 * PADC - 16
    local headerH, descH = 104.0, 96.0
    local listH = H - 2 * M - 2 * PADC - headerH - descH - 12
    UI.M, UI.SIDEBAR, UI.GAP, UI.PADC = M, SIDEBAR, GAP, PADC
    UI.ROWS = math.max(6, math.floor(listH / (UI.ROW_H + 1)))
    UI.GRID_COLS = math.max(3, math.floor((contentW + UI.TILE_GAP) / (UI.TILE_W + UI.TILE_GAP)))
    local controls = 4 * (UI.ROW_H + 1) + 10 -- Show, Search, Quantity, Mode
    UI.GRID_ROWS = math.max(1, math.floor((listH - controls) / (UI.TILE_H + UI.TILE_GAP)))
    local groupsH = (UI.NAV_GROUPS or 0) * 34
    UI.NAV_H = math.max(28, math.min(44, math.floor((H - 2 * M - 2 * 22 - 150 - groupsH) / math.max(1, UI.NAV) - 3)))
    UI.LIST_H = listH
    U.log("menu layout %dx%d: %d rows, %dx%d tiles", math.floor(W), math.floor(H), UI.ROWS, UI.GRID_COLS, UI.GRID_ROWS)
end

function UI.build(ctx)
    if U.valid(widget) then return true end
    worldCtx = ctx
    refs, rows, nav, textures = {}, {}, {}, {}
    local gi = FindFirstOf("GameInstance")
    if not U.valid(gi) then return false end
    layout(ctx)

    widget = StaticConstructObject(StaticFindObject("/Script/UMG.UserWidget"), gi, uniqueName(UI.cfg.prefix .. "Menu"))
    pcall(function() widget.bIsFocusable = true end)
    tree = StaticConstructObject(StaticFindObject("/Script/UMG.WidgetTree"), widget, uniqueName(UI.cfg.prefix .. "Tree"))
    widget.WidgetTree = tree

    local canvas = new("/Script/UMG.CanvasPanel", "HMCanvas")
    tree.RootWidget = canvas

    local function fullScreen(w, inset)
        local s = canvas:AddChildToCanvas(w)
        pcall(function() s:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } }) end)
        pcall(function() s:SetOffsets({ Left = inset, Top = inset, Right = inset, Bottom = inset }) end)
        return s
    end

    -- Opaque backdrop over the whole screen.
    local alpha = S.get("menuOpacity") or 0.94
    refs.shadow = box("HMBackdrop", hex("06080B", alpha), 0)
    fullScreen(refs.shadow, 0)

    -- Sidebar + content, filling the screen inside a margin.
    local frame = new("/Script/UMG.HorizontalBox", "HMFrame")
    fullScreen(frame, UI.M)
    refs.frame = frame

    ---------------------------------------------------------------- sidebar
    local side = box("HMSide", C.header, 14, 18, 22, 18, 18)
    frame:AddChildToHorizontalBox(sized("HMSideS", UI.SIDEBAR, nil, side))
    local sv0 = new("/Script/UMG.VerticalBox", "HMSideV")
    side:SetContent(sv0)

    local brand = new("/Script/UMG.HorizontalBox", "HMBrand")
    sv0:AddChildToVerticalBox(brand)
    local markOv = new("/Script/UMG.Overlay", "HMMarkOv")
    local glow, _, glowS = image("HMGlow", "glow.png", 58, 58, tint(C.accent, 0.5))
    local gs = markOv:AddChildToOverlay(glowS); hcenter(gs); vcenter(gs)
    local _, _, markS = image("HMMark", "logo_mark.png", 38, 38)
    local ms = markOv:AddChildToOverlay(markS); hcenter(ms); vcenter(ms)
    vcenter(brand:AddChildToHorizontalBox(sized("HMMarkBox", 46.0, 46.0, markOv)))
    refs.glow = glow
    local _, okWord, wordS = image("HMWord", UI.cfg.wordmark, 160, 34)
    local wsl = brand:AddChildToHorizontalBox(wordS)
    vcenter(wsl); pad(wsl, 8, 0, 0, 0)
    if not okWord then
        vis(wordS, false)
        local wt = text("HMWordText", 18, "Bold", C.text)
        setText(wt, UI.cfg.name)
        local wts = brand:AddChildToHorizontalBox(wt)
        vcenter(wts); pad(wts, 8, 0, 0, 0)
    end

    local navList = new("/Script/UMG.VerticalBox", "HMNavList")
    pad(sv0:AddChildToVerticalBox(navList), 0, 24, 0, 0)
    for i = 1, UI.NAV do nav[i] = buildNavItem(i, navList) end

    fill(sv0:AddChildToVerticalBox(box("HMSideSpacer", C.none, 0)))
    local foot = new("/Script/UMG.HorizontalBox", "HMSideFoot")
    sv0:AddChildToVerticalBox(foot)
    local pill = box("HMPill", tint(C.good, 0.16), 9, 9, 3)
    local pillH = new("/Script/UMG.HorizontalBox", "HMPillH")
    pill:SetContent(pillH)
    local dot, _, dotS = image("HMPillDot", "icon_dot.png", 8, 8, C.good)
    vcenter(pillH:AddChildToHorizontalBox(dotS))
    local pillText = text("HMPillText", 12, "Bold", C.good)
    local pts = pillH:AddChildToHorizontalBox(pillText)
    vcenter(pts); pad(pts, 6, 0, 0, 0)
    vcenter(foot:AddChildToHorizontalBox(pill))
    local ver = text("HMVersion", 12, "Regular", C.dim)
    local vsl = foot:AddChildToHorizontalBox(ver)
    vcenter(vsl); pad(vsl, 10, 0, 0, 0)
    refs.pill, refs.pillDot, refs.pillText, refs.version = pill, dot, pillText, ver

    ---------------------------------------------------------------- content
    local content = box("HMContent", C.panel, 14, UI.PADC, 22, UI.PADC, 18)
    local cs = frame:AddChildToHorizontalBox(content)
    fill(cs); pad(cs, UI.GAP, 0, 0, 0)
    local v = new("/Script/UMG.VerticalBox", "HMContentV")
    content:SetContent(v)

    local tv = new("/Script/UMG.VerticalBox", "HMTitles")
    v:AddChildToVerticalBox(tv)
    refs.section = text("HMSection", 13, "Bold", C.accent)
    tv:AddChildToVerticalBox(refs.section)
    refs.title = text("HMTitle", 30, "Bold", C.text)
    pad(tv:AddChildToVerticalBox(refs.title), 0, 2, 0, 0)
    refs.crumb = text("HMCrumb", 14, "Regular", C.muted)
    pad(tv:AddChildToVerticalBox(refs.crumb), 0, 2, 0, 0)
    divider(tv, "HMDivTop", 14, 4)

    ---------------------------------------------------------------- list / grid + scrollbar
    local listBox = box("HMListBox", C.none, 0, 0, 4, 0, 4)
    pcall(function() listBox:SetClipping(1) end)
    fill(v:AddChildToVerticalBox(listBox))
    local lh = new("/Script/UMG.HorizontalBox", "HMListH")
    listBox:SetContent(lh)
    -- Mouse wheel: a native ScrollBox sized to the whole list scrolls by itself
    -- (no widget input hooks, which crash UE4SS). Only the visible row and tile
    -- widgets exist; spacers above and below keep them where the offset is.
    refs.scrollBox = new("/Script/UMG.ScrollBox", "HMScrollBox")
    pcall(function() refs.scrollBox:SetScrollBarVisibility(1) end)
    pcall(function() refs.scrollBox:SetWheelScrollMultiplier(1.0) end)
    -- No rubber-band past either end.
    pcall(function() refs.scrollBox:SetAllowOverScroll(false) end) -- the engine spells it OverScroll
    pcall(function() refs.scrollBox.AllowOverscroll = false end)
    fill(lh:AddChildToHorizontalBox(refs.scrollBox))
    local sv = new("/Script/UMG.VerticalBox", "HMScrollContent")
    refs.scrollBox:AddChild(sv)
    refs.spaceTop = sized("HMSpaceTop", nil, 0.0)
    sv:AddChildToVerticalBox(refs.spaceTop)
    refs.body = new("/Script/UMG.VerticalBox", "HMBodyV")
    sv:AddChildToVerticalBox(refs.body)
    refs.grid = new("/Script/UMG.VerticalBox", "HMGrid")
    pad(sv:AddChildToVerticalBox(refs.grid), 0, 8, 0, 0)
    tiles = {}
    for r = 1, UI.GRID_ROWS do
        local hb = new("/Script/UMG.HorizontalBox", "HMGridRow" .. r)
        pad(refs.grid:AddChildToVerticalBox(hb), 0, r > 1 and UI.TILE_GAP or 0, 0, 0)
        for c = 1, UI.GRID_COLS do
            local k = (r - 1) * UI.GRID_COLS + c
            tiles[k] = buildTile(k, hb)
        end
    end
    vis(refs.grid, false)
    refs.spaceBot = sized("HMSpaceBot", nil, 0.0)
    sv:AddChildToVerticalBox(refs.spaceBot)
    for i = 1, UI.ROWS do rows[i] = buildRow(i, refs.body) end

    local sbTrack = box("HMScrollTrack", tint(C.white, 0.04), 2, 0, 0)
    local sbV = new("/Script/UMG.VerticalBox", "HMScrollV")
    sbTrack:SetContent(sbV)
    refs.sbTopSlot = sbV:AddChildToVerticalBox(box("HMScrollTop", C.none, 0))
    refs.sbThumb = box("HMScrollThumb", tint(C.white, 0.28), 2)
    refs.sbThumbSlot = sbV:AddChildToVerticalBox(refs.sbThumb)
    refs.sbBotSlot = sbV:AddChildToVerticalBox(box("HMScrollBot", C.none, 0))
    refs.scroll = sized("HMScrollS", 5.0, UI.LIST_H, sbTrack)
    pad(lh:AddChildToHorizontalBox(refs.scroll), 10, 2, 0, 0)

    ---------------------------------------------------------------- description + hints
    local descBox = box("HMDesc", C.strip, 10, 18, 12, 18, 12)
    pad(v:AddChildToVerticalBox(descBox), 0, 10, 0, 0)
    local dv = new("/Script/UMG.VerticalBox", "HMDescV")
    descBox:SetContent(dv)
    refs.desc = text("HMDescText", 15, "Regular", C.muted)
    pcall(function() refs.desc:SetAutoWrapText(true) end)
    dv:AddChildToVerticalBox(sized("HMDescS", nil, 44.0, refs.desc))
    refs.hints = text("HMHints", 13, "Regular", C.dim)
    setText(refs.hints, UI.cfg.hints)
    pad(dv:AddChildToVerticalBox(refs.hints), 0, 8, 0, 0)

    ---------------------------------------------------------------- toast (top right)
    local toast = box("HMToast", hex("0B0E13", 0.97), 10, 16, 10)
    local toastH = new("/Script/UMG.HorizontalBox", "HMToastH")
    toast:SetContent(toastH)
    local tbar = box("HMToastBar", C.good, 2)
    refs.toastBar = tbar
    vcenter(toastH:AddChildToHorizontalBox(sized("HMToastBarS", 3.0, 20.0, tbar)))
    refs.toastText = text("HMToastText", 16, "Bold", C.text)
    local tts = toastH:AddChildToHorizontalBox(refs.toastText)
    vcenter(tts); pad(tts, 10, 0, 0, 0)
    local tslot = canvas:AddChildToCanvas(toast)
    pcall(function() tslot:SetAnchors({ Minimum = { X = 1, Y = 0 }, Maximum = { X = 1, Y = 0 } }) end)
    pcall(function() tslot:SetAlignment({ X = 1, Y = 0 }) end)
    tslot:SetAutoSize(true)
    tslot:SetPosition({ X = -(UI.M + 20), Y = UI.M + 20 })
    refs.toast = toast
    opacity(toast, 0)

    widget:AddToViewport(10000)
    widget:SetVisibility(1)
    U.log("menu built (textures: %s)", textures["logo_mark.png"] and "ok" or "missing")
    return true
end

------------------------------------------------------------------------
-- Input capture
------------------------------------------------------------------------

local function widgetLib() return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end

-- Keyboard focus only. Safe to call repeatedly: it never touches the
-- move/look ignore flags, which in Unreal are counters, not booleans.
local function focusMenu(pc)
    pcall(function() widgetLib():SetInputMode_UIOnlyEx(pc, widget, 0, false) end)
    pcall(function() widget:SetKeyboardFocus() end)
    pcall(function() pc.bShowMouseCursor = true end)
end

-- Fully hands mouse and keyboard back to the game.
local function releaseInput(pc)
    if not U.valid(pc) then return end
    for _ = 1, 64 do
        local ok, ignored = pcall(function() return pc:IsLookInputIgnored() end)
        if not ok or not ignored then break end
        pcall(function() pc:SetIgnoreLookInput(false) end)
    end
    for _ = 1, 64 do
        local ok, ignored = pcall(function() return pc:IsMoveInputIgnored() end)
        if not ok or not ignored then break end
        pcall(function() pc:SetIgnoreMoveInput(false) end)
    end
    pcall(function() pc:ResetIgnoreInputFlags() end)
    -- Put input back the way it was when the menu opened. On a menu screen
    -- (title screen, game menus) the game needs its cursor; forcing
    -- gameplay-only input there left the mouse dead, even in the world after.
    -- Menu screens (no character: title screen, lobby) always need the cursor,
    -- whatever state we found them in; in the world, restore what was there.
    local okP, hasPawn = pcall(function() return U.valid(pc.Pawn) end)
    local menuScreen = okP and not hasPawn
    if state.prevCursor or menuScreen then
        pcall(function() widgetLib():SetInputMode_GameAndUIEx(pc, nil, 0, false) end)
        pcall(function() pc.bShowMouseCursor = true end)
    else
        pcall(function() widgetLib():SetInputMode_GameOnly(pc, true) end)
        pcall(function() widgetLib():SetFocusToGameViewport() end)
        pcall(function() pc.bShowMouseCursor = false end)
    end
end
UI.releaseInput = releaseInput

local blocked = false
local function blockInput(pc, on)
    if not U.valid(pc) then return end
    if on then
        if not blocked then
            -- Remember whether the game was showing its cursor (a menu screen).
            local ok, cur = pcall(function() return pc.bShowMouseCursor end)
            state.prevCursor = ok and cur == true
        end
        focusMenu(pc)
        if not blocked then
            blocked = true
            pcall(function() pc:SetIgnoreMoveInput(true) end)
            pcall(function() pc:SetIgnoreLookInput(true) end)
        end
    else
        blocked = false
        releaseInput(pc)
    end
end

function UI.isOurs(obj)
    if not U.valid(widget) or obj == nil then return false end
    local ok, same = pcall(function() return obj:GetAddress() == widget:GetAddress() end)
    return ok and same
end

local function applyScale()
    local s = (S.get("scale") or 1.0) * state.pop
    for _, w in ipairs({ refs.frame }) do
        if U.valid(w) then
            pcall(function() w:SetRenderTransformPivot({ X = 0.5, Y = 0.5 }) end)
            w:SetRenderScale({ X = s, Y = s })
        end
    end
end

function UI.show(on, pc)
    if not U.valid(widget) and not UI.build(pc) then return end
    state.open = on
    if on then
        -- SelfHitTestInvisible: the full-screen root never takes the mouse,
        -- only the panel's own buttons and scroll box do.
        widget:SetVisibility(4)
        blockInput(pc, true)
        tween("win", 0.2, 0, 1, function(t)
            opacity(refs.frame, t); opacity(refs.shadow, t)
            translate(refs.frame, 0, (1 - t) * 18)
            state.pop = 0.98 + 0.02 * t
            applyScale()
        end)
    else
        -- Stop taking any input straight away, before the fade-out runs.
        widget:SetVisibility(3)
        blockInput(pc, false)
        tween("win", 0.12, 1, 0, function(t)
            opacity(refs.frame, t); opacity(refs.shadow, t)
            translate(refs.frame, 0, (1 - t) * 10)
        end, function() if not state.open and U.valid(widget) then widget:SetVisibility(1) end end)
    end
end

function UI.keepFocus(pc)
    if not U.valid(widget) or not state.open then return end
    local ok, has = pcall(function() return widget:HasKeyboardFocus() or widget:HasFocusedDescendants() end)
    if ok and has then return end
    blockInput(pc, true)
end

------------------------------------------------------------------------
-- Mouse: hover + click edges, polled every frame by UI.step()
------------------------------------------------------------------------

local events = {}

local function poll(e)
    local okH, hov = pcall(function() return e.btn:IsHovered() end)
    local okP, prs = pcall(function() return e.btn:IsPressed() end)
    hov, prs = okH and hov or false, okP and prs or false
    local entered = hov and not e.hovered
    local released = e.pressed and not prs and hov
    e.hovered, e.pressed = hov, prs
    return entered, released
end

function UI.takeEvents()
    local e = events
    events = {}
    return e
end

function UI.hovered()
    for i, n in ipairs(nav) do if n.hovered then return "nav", i end end
    for k, t in ipairs(tiles) do if t.hovered then return "tile", k end end
    for i, r in ipairs(rows) do if r.hovered then return "row", i end end
    return nil
end

------------------------------------------------------------------------
-- Row visuals (driven by tweened selT / onT / hoverT)
------------------------------------------------------------------------

local function applyRow(r)
    if r.kind == "heading" then return end
    local hoverCol = U.lerpColor(tint(C.rowHover, 0), C.rowHover, r.hoverT)
    brush(r.tile, U.lerpColor(hoverCol, C.accentSoft, r.selT))
    opacity(r.bar, r.selT)
    if U.valid(r.bar) then r.bar:SetRenderScale({ X = 1, Y = 0.4 + 0.6 * r.selT }) end
    if r.kind == "toggle" then
        brush(r.track, U.lerpColor(C.track, C.accent, r.onT))
        translate(r.knob, 14 * r.onT, 0)
    end
end

local function rowTween(i, field, target, dur)
    local r = rows[i]
    if math.abs((r[field] or 0) - target) < 0.001 then return end
    tween("row" .. i .. field, dur, r[field], target, function(v) r[field] = v; applyRow(r) end)
end

local RH = UI.ROW_H + 1 -- row height plus its 1px gap
local wheel = { offset = 0, set = 0, unit = -1 } -- unit set on first sync (also sets the wheel speed)

-- Keeps the ScrollBox in step with what main.lua chose to show. The unit is
-- a list row, or a row of tiles on grid pages.
local function syncScrollBox(first, total, visibleMax, unit)
    if not U.valid(refs.scrollBox) then return end
    unit = unit or RH
    if wheel.unit ~= unit then
        wheel.unit = unit
        wheel.offset = -1
        -- Slate scrolls 32 px per wheel notch times this multiplier. Make one
        -- notch exactly 3 list rows, or 1 row of tiles in the item grid.
        local perNotch = (unit == RH) and 3 * RH or unit
        pcall(function() refs.scrollBox:SetWheelScrollMultiplier(perNotch / 32.0) end)
    end
    local RH = unit
    local visible = math.min(visibleMax or UI.ROWS, total)
    local topH = math.max(0, first - 1) * RH
    local botH = math.max(0, total - (first - 1) - visible) * RH
    -- The box can scroll until its content's bottom meets the viewport. Nudge
    -- the bottom spacer so that end is exactly the last whole row: no more
    -- scrolling past the end and snapping back.
    local key = tostring(unit) .. "/" .. tostring(total)
    if wheel.fixKey ~= key then wheel.fixKey, wheel.botFix = key, 0 end
    local wantEnd = math.max(0, total - visible) * RH
    wheel.maxOffset = wantEnd
    local okE, endO = pcall(function() return refs.scrollBox:GetScrollOffsetOfEnd() end)
    -- The end offset only updates after Unreal lays out the next frame, so
    -- correct at most every 150 ms to avoid overshooting.
    if okE and type(endO) == "number" and math.abs(endO - wantEnd) > 1 and U.now() - (wheel.fixAt or 0) > 0.15 then
        wheel.botFix = (wheel.botFix or 0) + (wantEnd - endO)
        wheel.fixAt = U.now()
    end
    botH = math.max(0, botH + (wheel.botFix or 0))
    if changed(refs.spaceTop, "h", topH) then pcall(function() refs.spaceTop:SetHeightOverride(topH) end) end
    if changed(refs.spaceBot, "h", botH) then pcall(function() refs.spaceBot:SetHeightOverride(botH) end) end
    local want = math.max(0, first - 1) * RH
    -- Always snap to whole rows, so nothing is ever drawn half cut off.
    if math.abs(want - wheel.offset) > 0.5 then
        pcall(function() refs.scrollBox:SetScrollOffset(want) end)
        wheel.offset, wheel.set = want, want
    end
end

local function setScroll(first, visible, total)
    if not U.valid(refs.scroll) then return end
    if total <= visible then vis(refs.scroll, false); return end
    vis(refs.scroll, true)
    local before = first - 1
    local after = math.max(0, total - (first - 1) - visible)
    if not changed(refs.scroll, "weights", before .. "/" .. visible .. "/" .. after) then return end
    fill(refs.sbTopSlot, math.max(0.0001, before))
    fill(refs.sbThumbSlot, math.max(1, visible))
    fill(refs.sbBotSlot, math.max(0.0001, after))
end

------------------------------------------------------------------------
-- Render
-- model = {
--   role, version, nav = { { name, icon } }, tab, section, title, crumb, desc, key,
--   rows = { { kind, label, value, on, selected, disabled, danger, fav, typing } },
--   above, below, total }
------------------------------------------------------------------------

function UI.render(m)
    if not U.valid(widget) then return end

    -- Role pill.
    local rc = m.role == "HOST" and C.good or (m.role == "GUEST" and C.accent or C.muted)
    brush(refs.pill, tint(rc, 0.16))
    tintImg(refs.pillDot, rc)
    setText(refs.pillText, m.role, rc)
    setText(refs.version, m.version, C.dim)

    -- Section dock.
    for i, n in ipairs(nav) do
        local item = m.nav[i]
        if item then
            visBtn(n.btn, true)
            if n.iconFile ~= item.icon then
                n.iconFile = item.icon
                setIcon(n.icon, "icon_" .. item.icon .. ".png")
            end
            local sel = i == m.tab
            tintImg(n.icon, sel and C.accent or (n.hovered and C.text or C.muted))
            setText(n.label, item.name, sel and C.text or (n.hovered and C.text or C.muted))
            if item.group then
                vis(n.cap, true)
                setText(n.cap, string.upper(item.group), C.dim)
            else
                vis(n.cap, false)
            end
            setFont(n.label, 16, sel and "Bold" or "Regular")
            brush(n.bg, sel and C.accentSoft or (n.hovered and tint(C.white, 0.06) or C.none))
        else
            visBtn(n.btn, false)
        end
    end

    -- Titles. Hovering a dock icon previews its section name.
    setText(refs.section, string.upper(m.section or ""), C.accent)
    setText(refs.title, m.title, C.text)
    setText(refs.crumb, m.crumb, C.muted)
    setText(refs.desc, m.desc or "", C.muted)

    local pageChanged = state.contentKey ~= m.key
    if pageChanged then
        state.contentKey = m.key
        tween("content", 0.16, 0, 1, function(t)
            opacity(refs.body, t); translate(refs.body, 0, (1 - t) * 8)
        end)
    end
    local g = m.grid
    vis(refs.grid, g ~= nil)
    if g then
        local unit = UI.TILE_H + UI.TILE_GAP
        setScroll(g.firstRow, UI.GRID_ROWS, g.totalRows)
        syncScrollBox(g.firstRow, g.totalRows, UI.GRID_ROWS, unit)
        for k, t in ipairs(tiles) do
            local e = g.tiles[k]
            if not e then
                visBtn(t.btn, false)
                t.entry = nil
            else
                visBtn(t.btn, true)
                t.entry = true
                setText(t.name, e.label or "", e.disabled and C.dim or C.text)
                setFont(t.name, 13, e.selected and "Bold" or "Regular")
                vis(t.fav, e.fav == true)
                local key = e.iconKey or ""
                if t.iconKey ~= key then
                    t.iconKey = key
                    if e.icon then
                        pcall(function() t.img:SetBrushResourceObject(e.icon) end)
                        pcall(function() t.img:SetBrushSize({ X = UI.ICON, Y = UI.ICON }) end)
                        tintImg(t.img, C.white)
                    else
                        setIcon(t.img, "icon_dot.png")
                        tintImg(t.img, C.dim)
                    end
                end
                local bgc = e.selected and C.accentSoft or (t.hovered and C.rowHover or tint(C.white, 0.03))
                brush(t.bg, bgc)
            end
        end
    else
        setScroll((m.above or 0) + 1, UI.ROWS, m.total or 0)
        syncScrollBox((m.above or 0) + 1, m.total or 0)
    end

    for i, r in ipairs(rows) do
        local row = m.rows[i]
        if not row then
            visBtn(r.btn, false)
            r.kind = nil
        elseif row.kind == "heading" then
            visBtn(r.btn, true)
            r.kind, r.idx = "heading", row.idx
            brush(r.tile, C.none)
            vis(r.bar, false); vis(r.trackS, false); vis(r.val, false); vis(r.fav, false)
            padC(r.ls, 0, 8, 0, 0)
            setFont(r.label, 12, "Bold")
            setText(r.label, string.upper(row.label or ""), C.dim)
        else
            visBtn(r.btn, true)
            local wasKind, wasIdx = r.kind, r.idx
            r.kind, r.idx = row.kind, row.idx
            vis(r.bar, true)
            vis(r.fav, row.fav == true)
            setFont(r.label, 17, row.selected and "Bold" or "Regular")
            local lc = row.disabled and C.dim or (row.danger and C.bad or C.text)
            if row.kind == "info" then lc = C.muted end
            setText(r.label, row.label or "", lc)
            padC(r.ls, (row.kind == "toggle" or row.fav) and 8 or 10, 0, 0, 0)
            vis(r.trackS, row.kind == "toggle")

            -- Right-hand value.
            local v, vc, vb = row.value, C.muted, C.none
            if row.kind == "action" then
                if row.selected and not row.disabled then
                    v = row.verb or "RUN"
                    vc = row.danger and C.bad or C.accent
                    vb = tint(vc, 0.16)
                else
                    v = nil
                end
            elseif row.kind == "page" then
                v = v and (v .. "   >") or ">"
            elseif row.kind == "number" then
                vc, vb = C.accent, row.selected and tint(C.accent, 0.14) or C.none
            elseif row.kind == "search" then
                local q = row.value or ""
                if row.typing then
                    v = q .. ((math.floor(U.now() * 2) % 2 == 0) and "|" or " ")
                    vc, vb = C.text, tint(C.accent, 0.16)
                else
                    v = q ~= "" and q or "Enter to type"
                    vc, vb = q ~= "" and C.text or C.dim, tint(C.white, 0.05)
                end
            elseif row.kind == "toggle" then
                v = nil
            end
            if row.disabled then vc, vb = C.dim, C.none end
            if v and v ~= "" then
                vis(r.val, true)
                brush(r.val, vb)
                setText(r.valText, v, vc)
            else
                vis(r.val, false)
            end

            local selTarget = row.selected and 1 or 0
            local onTarget = row.on and 1 or 0
            local hoverTarget = r.hovered and 1 or 0
            if pageChanged or wasKind ~= row.kind or wasIdx ~= row.idx then
                tweens["row" .. i .. "selT"], tweens["row" .. i .. "onT"] = nil, nil
                r.selT, r.onT, r.hoverT = selTarget, onTarget, hoverTarget
                applyRow(r)
            else
                rowTween(i, "selT", selTarget, 0.10)
                rowTween(i, "onT", onTarget, 0.14)
                applyRow(r)
            end
        end
    end
end

-- Toast in the top right of the screen. good = true (green) / false (red).
function UI.toast(msg, good)
    if not U.valid(widget) then return end
    local c = good and C.good or C.bad
    refs.toastBar:SetBrushColor(c)
    setText(refs.toastText, msg, C.text)
    state.toastUntil = U.now() + 3.0
    state.toastShown = true
    local tdx = 24
    tween("toast", 0.18, 0, 1, function(t)
        opacity(refs.toast, t); translate(refs.toast, (1 - t) * tdx, 0)
    end)
end

------------------------------------------------------------------------
-- Per-frame step (game thread only)
------------------------------------------------------------------------

function UI.busy() return next(tweens) ~= nil end

function UI.step()
    if not U.valid(widget) then return end
    local now = U.now()
    local finished = {}
    for k, tw in pairs(tweens) do
        local t = U.clamp((now - tw.t0) / tw.dur, 0, 1)
        tw.apply(U.lerp(tw.from, tw.to, U.ease(t)))
        if t >= 1 then finished[#finished + 1] = k end
    end
    for _, k in ipairs(finished) do
        local tw = tweens[k]
        tweens[k] = nil
        if tw and tw.done then tw.done() end
    end

    if state.toastShown and now > state.toastUntil then
        state.toastShown = false
        tween("toast", 0.25, 1, 0, function(t) opacity(refs.toast, t) end)
    end

    if not state.open then return end

    if S.get("animations") then
        local p = 0.5 + 0.5 * math.sin(now * 2.4)
        opacity(refs.glow, 0.3 + 0.4 * p)
        opacity(refs.pillDot, 0.55 + 0.45 * p)
    end

    -- Mouse wheel: report which row should now be first.
    if U.valid(refs.scrollBox) then
        local ok, o = pcall(function() return refs.scrollBox:GetScrollOffset() end)
        -- Hard stop at the last row, on the same frame, before anything draws past it.
        if ok and type(o) == "number" and wheel.maxOffset and o > wheel.maxOffset + 0.5 then
            pcall(function() refs.scrollBox:SetScrollOffset(wheel.maxOffset) end)
            o = wheel.maxOffset
        end
        if ok and type(o) == "number" and wheel.unit > 0 and math.abs(o - wheel.offset) > 0.5 then
            wheel.offset = o
            events.scrollFirst = math.floor(o / wheel.unit + 0.5) + 1
        end
    end

    -- Hover polling is two calls per button: only do it when the mouse moved,
    -- or while a button is being pressed (so clicks still register).
    local lib = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    local okM, mp = pcall(function() return lib:GetMousePositionOnViewport(worldCtx) end)
    local mkey = (okM and mp and mp.X) and string.format("%.0f,%.0f", mp.X, mp.Y) or "?"
    local anyPressed = false
    for _, n in ipairs(nav) do if n.pressed then anyPressed = true end end
    for _, r in ipairs(rows) do if r.pressed then anyPressed = true end end
    for _, t in ipairs(tiles) do if t.pressed then anyPressed = true end end
    if mkey == state.mouseKey and not anyPressed and not state.mouseDown then return end
    state.mouseKey = mkey

    for i, n in ipairs(nav) do
        local entered, released = poll(n)
        if entered then events.hoverNav = i end
        if released then events.clickNav = i end
    end
    for k, t in ipairs(tiles) do
        if t.entry then
            local entered, released = poll(t)
            if entered then events.hoverTile = k end
            if released then events.clickTile = k end
        else
            t.hovered, t.pressed = false, false
        end
    end
    for i, r in ipairs(rows) do
        if r.kind and r.kind ~= "heading" then
            local wasHover = r.hovered
            local entered, released = poll(r)
            if entered then events.hoverRow = i end
            if released then events.clickRow = i end
            if wasHover ~= r.hovered then rowTween(i, "hoverT", r.hovered and 1 or 0, 0.10) end
        else
            r.hovered, r.pressed = false, false
        end
    end
end

function UI.setScale() applyScale() end

-- main.lua tells the UI when the left button goes down so a click without
-- moving the mouse is still polled.
function UI.mouseDown(on) state.mouseDown = on end

function UI.destroy()
    if U.valid(widget) then pcall(function() widget:RemoveFromParent() end) end
    widget, tree = nil, nil
    blocked = false
    rows, nav, refs, tweens, tiles = {}, {}, {}, {}, {}
    last = setmetatable({}, { __mode = "k" })
    wheel.offset, wheel.set = 0, 0
    state.contentKey, state.tab, state.open = nil, nil, false
end

------------------------------------------------------------------------
-- ESP overlay (separate always-on widget, never takes input)
------------------------------------------------------------------------

local esp, espTree, espEntries = nil, nil, {}
local ESP_MAX = 8

local function espNew(path, name) return StaticConstructObject(StaticFindObject(path), espTree, FName(name)) end

function UI.buildESP()
    if U.valid(esp) then return true end
    local gi = FindFirstOf("GameInstance")
    if not U.valid(gi) then return false end
    esp = StaticConstructObject(StaticFindObject("/Script/UMG.UserWidget"), gi, uniqueName(UI.cfg.prefix .. "ESP"))
    espTree = StaticConstructObject(StaticFindObject("/Script/UMG.WidgetTree"), esp, uniqueName("HivemindESPTree"))
    esp.WidgetTree = espTree
    local canvas = espNew("/Script/UMG.CanvasPanel", "HMEspCanvas")
    espTree.RootWidget = canvas
    espEntries = {}
    for i = 1, ESP_MAX do
        local bg = espNew("/Script/UMG.Border", "HMEsp" .. i)
        round(bg, 8)
        bg:SetBrushColor(hex("0A0C10", 0.72))
        bg:SetPadding({ Left = 9, Top = 4, Right = 9, Bottom = 5 })
        local v = espNew("/Script/UMG.VerticalBox", "HMEspV" .. i)
        bg:SetContent(v)
        local name = espNew("/Script/UMG.TextBlock", "HMEspName" .. i)
        pcall(function() name.Font.Size = 13; name.Font.TypefaceFontName = FName("Bold") end)
        name:SetColorAndOpacity(slate(C.text))
        v:AddChildToVerticalBox(name)
        local info = espNew("/Script/UMG.TextBlock", "HMEspInfo" .. i)
        pcall(function() info.Font.Size = 11 end)
        info:SetColorAndOpacity(slate(C.muted))
        v:AddChildToVerticalBox(info)
        local barBg = espNew("/Script/UMG.Border", "HMEspBarBg" .. i)
        round(barBg, 2)
        barBg:SetBrushColor(C.track)
        barBg:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
        pcall(function() barBg:SetHorizontalAlignment(1) end)
        local barFill = espNew("/Script/UMG.Border", "HMEspBar" .. i)
        round(barFill, 2)
        barFill:SetBrushColor(C.good)
        local fillS = espNew("/Script/UMG.SizeBox", "HMEspBarS" .. i)
        fillS:SetWidthOverride(90.0); fillS:SetHeightOverride(4.0)
        fillS:SetContent(barFill)
        barBg:SetContent(fillS)
        local trackS = espNew("/Script/UMG.SizeBox", "HMEspTrackS" .. i)
        trackS:SetWidthOverride(90.0); trackS:SetHeightOverride(4.0)
        trackS:SetContent(barBg)
        local bs = v:AddChildToVerticalBox(trackS)
        pcall(function() bs:SetPadding({ Left = 0, Top = 4, Right = 0, Bottom = 0 }) end)
        local slot = canvas:AddChildToCanvas(bg)
        slot:SetAutoSize(true)
        pcall(function() slot:SetAlignment({ X = 0.5, Y = 1.0 }) end)
        bg:SetVisibility(1)
        espEntries[i] = { bg = bg, slot = slot, name = name, info = info, bar = fillS, barFill = barFill, barRow = trackS }
    end
    esp:AddToViewport(9000)
    esp:SetVisibility(3) -- HitTestInvisible
    return true
end

-- targets = { { name, x, y, dist, hp } } in screen pixels.
function UI.updateESP(targets, showDist, showHealth, viewportScale)
    if not U.valid(esp) and not UI.buildESP() then return end
    local scale = (viewportScale and viewportScale > 0) and viewportScale or 1.0
    for i, e in ipairs(espEntries) do
        local t = targets[i]
        if t then
            e.bg:SetVisibility(3)
            e.slot:SetPosition({ X = t.x / scale, Y = t.y / scale })
            e.name:SetText(FText(t.name))
            if showDist then
                e.info:SetVisibility(3)
                e.info:SetText(FText(string.format("%.0f m", t.dist)))
            else
                e.info:SetVisibility(1)
            end
            if showHealth then
                e.barRow:SetVisibility(3)
                e.bar:SetWidthOverride(math.max(2, 90.0 * t.hp))
                e.barFill:SetBrushColor(t.hp > 0.5 and C.good or (t.hp > 0.25 and C.accent or C.bad))
            else
                e.barRow:SetVisibility(1)
            end
        else
            e.bg:SetVisibility(1)
        end
    end
end

function UI.hideESP()
    if U.valid(esp) then esp:SetVisibility(1) end
end

function UI.showESP()
    if U.valid(esp) then esp:SetVisibility(3) end
end

function UI.destroyESP()
    if U.valid(esp) then pcall(function() esp:RemoveFromParent() end) end
    esp, espTree, espEntries = nil, nil, {}
end

return UI
