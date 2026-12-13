-- HIVEMIND in-game UI, built from plain UMG widgets at runtime (no .pak needed).
--
--  +-----------+---------------------------------------------+
--  | [logo]    |  Title                              [toast] |
--  |           |  breadcrumb                                  |
--  | > Players |  ------------------------------------------- |
--  |   Me      |  SECTION                                     |
--  |   ...     |  [=] Row ..................... value         |
--  |           |                                              |
--  | (HOST) v1 |  [F7] Close  [Q E] Tabs ...                  |
--  +-----------+---------------------------------------------+
--
-- Everything animates through a small tween engine driven by UI.step().
local U = require("util")
local S = require("store")

-- Each build gets a unique object name. The outer (GameInstance) lives for the
-- whole session, so reusing a name would make Unreal "replace" a live widget.
local buildSerial = 0
local function uniqueName(base)
    buildSerial = buildSerial + 1
    return FName(string.format("%s_%d_%d", base, buildSerial, math.floor(os.time() % 100000)))
end

local UI = { ROWS = 12, NAV = 12, W = 980.0, H = 660.0, SIDEBAR = 240.0, NAV_H = 36.0, NAV_GAP = 3.0 }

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
    window   = hex("101318", 0.97),
    side     = hex("0A0C10", 1.0),
    card     = hex("1C2129"),
    cardHi   = hex("272E39"),
    control  = hex("2A313C"),
    track    = hex("3B4350"),
    good     = hex("3DDC97"),
    bad      = hex("F05D5E"),
    text     = hex("E8EAED"),
    muted    = hex("98A0AB"),
    dim      = hex("545B66"),
    line     = hex("FFFFFF", 0.06),
    white    = hex("FFFFFF"),
    shadow   = hex("000000", 0.55),
    none     = { R = 0, G = 0, B = 0, A = 0 },
}
UI.C = C

function UI.applyTheme(name)
    C.accent = hex(THEME_HEX[name] or THEME_HEX.Amber)
    C.accentSoft = tint(C.accent, 0.16)
    C.onAccent = hex("101318")
end
UI.applyTheme(S.get("theme"))

------------------------------------------------------------------------
-- Tween engine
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
local refs = {}       -- named widgets
local rows, nav = {}, {}
local state = { contentKey = nil, tab = nil, navY = 0, toastId = 0, toastUntil = 0, open = false }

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

local function setText(tb, s, color)
    if not U.valid(tb) then return end
    tb:SetText(FText((s and s ~= "") and s or " "))
    if color then tb:SetColorAndOpacity(slate(color)) end
end

local function setFont(tb, size, weight)
    pcall(function()
        tb.Font.Size = size
        tb.Font.TypefaceFontName = FName(weight)
    end)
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

local function image(name, file, w, h, color)
    local img = new("/Script/UMG.Image", name)
    local tex = texture(file)
    if tex then pcall(function() img:SetBrushFromTexture(tex, false) end) end
    pcall(function() img:SetDesiredSizeOverride({ X = w, Y = h }) end)
    if color then pcall(function() img:SetColorAndOpacity(color) end) end
    return img, tex ~= nil
end

-- Transparent button used only for mouse hover / click detection.
local function hitButton(name, child)
    local btn = new("/Script/UMG.Button", name)
    pcall(function() btn:SetBackgroundColor(C.none) end)
    pcall(function() btn.IsFocusable = false end)
    btn:SetContent(child)
    return btn
end

local function pad(slot, l, t, r, b)
    pcall(function() slot:SetPadding({ Left = l or 0, Top = t or 0, Right = r or 0, Bottom = b or 0 }) end)
end
local function fill(slot) pcall(function() slot:SetSize({ SizeRule = 1, Value = 1.0 }) end) end
local function vcenter(slot) pcall(function() slot:SetVerticalAlignment(2) end) end
local function hcenter(slot) pcall(function() slot:SetHorizontalAlignment(2) end) end

local function vis(w, on) if U.valid(w) then w:SetVisibility(on and 3 or 1) end end
-- Clickable wrappers must be fully Visible (0): HitTestInvisible lets the mouse pass through.
local function visBtn(w, on) if U.valid(w) then w:SetVisibility(on and 0 or 1) end end
local function opacity(w, a) if U.valid(w) then w:SetRenderOpacity(a) end end
local function translate(w, x, y) if U.valid(w) then w:SetRenderTranslation({ X = x, Y = y }) end end

------------------------------------------------------------------------
-- Build
------------------------------------------------------------------------

function UI.valid() return U.valid(widget) end

local function buildRow(i, parent)
    local tile = box("HMRow" .. i, C.card, 10, 12, 0)
    local tileS = sized("HMRowS" .. i, nil, 36.0, tile)
    local h = new("/Script/UMG.HorizontalBox", "HMRowH" .. i)
    tile:SetContent(h)

    local bar = box("HMRowBar" .. i, C.accent, 2)
    local barS = sized("HMRowBarS" .. i, 3.0, 18.0, bar)
    vcenter(h:AddChildToHorizontalBox(barS))

    local fav = image("HMRowFav" .. i, "icon_dot.png", 8, 8, C.accent)
    local favSlot = h:AddChildToHorizontalBox(fav)
    vcenter(favSlot); pad(favSlot, 8, 0, 0, 0)

    local knob = box("HMKnob" .. i, C.white, 7)
    local knobS = sized("HMKnobS" .. i, 14.0, 14.0, knob)
    local track = box("HMTrack" .. i, C.track, 10, 3, 3)
    pcall(function() track:SetHorizontalAlignment(1) end)
    pcall(function() track:SetVerticalAlignment(2) end)
    track:SetContent(knobS)
    local trackS = sized("HMTrackS" .. i, 38.0, 20.0, track)
    local ts = h:AddChildToHorizontalBox(trackS)
    vcenter(ts); pad(ts, 8, 0, 0, 0)

    local label = text("HMLabel" .. i, 14, "Regular", C.text)
    local ls = h:AddChildToHorizontalBox(label)
    fill(ls); vcenter(ls); pad(ls, 10, 0, 0, 0)

    local val = box("HMVal" .. i, C.none, 8, 9, 2)
    local valText = text("HMValText" .. i, 12, "Bold", C.accent)
    val:SetContent(valText)
    local vs = h:AddChildToHorizontalBox(val)
    vcenter(vs); pad(vs, 8, 0, 0, 0)

    local btn = hitButton("HMRowBtn" .. i, tileS)
    pad(parent:AddChildToVerticalBox(btn), 0, 4, 0, 0)
    return {
        btn = btn, tile = tile, tileS = tileS, bar = barS, fav = fav, track = track, trackS = trackS,
        knob = knobS, label = label, ls = ls, val = val, valText = valText,
        selT = 0, onT = 0, hoverT = 0, kind = nil, hovered = false, pressed = false,
    }
end

local function buildNav(i, parent)
    local inner = new("/Script/UMG.HorizontalBox", "HMNavH" .. i)
    local bg = box("HMNav" .. i, C.none, 10, 14, 0)
    bg:SetContent(inner)
    local icon = image("HMNavIcon" .. i, "icon_dot.png", 18, 18, C.muted)
    vcenter(inner:AddChildToHorizontalBox(icon))
    local label = text("HMNavText" .. i, 14, "Regular", C.muted)
    local ls = inner:AddChildToHorizontalBox(label)
    vcenter(ls); pad(ls, 12, 0, 0, 0)
    local s = sized("HMNavS" .. i, nil, UI.NAV_H, bg)
    local btn = hitButton("HMNavBtn" .. i, s)
    pad(parent:AddChildToVerticalBox(btn), 0, i > 1 and UI.NAV_GAP or 0, 0, 0)
    return { btn = btn, bg = bg, icon = icon, label = label, iconFile = nil, hovered = false, pressed = false, hoverT = 0 }
end

local function chip(parent, key, label, idx)
    local k = box("HMChip" .. idx, C.control, 6, 7, 2)
    local kt = text("HMChipK" .. idx, 11, "Bold", C.text)
    setText(kt, key)
    k:SetContent(kt)
    local s1 = parent:AddChildToHorizontalBox(k)
    vcenter(s1); pad(s1, idx > 1 and 14 or 0, 0, 0, 0)
    local lt = text("HMChipL" .. idx, 11, "Regular", C.muted)
    setText(lt, label)
    local s2 = parent:AddChildToHorizontalBox(lt)
    vcenter(s2); pad(s2, 6, 0, 0, 0)
end

function UI.build(ctx)
    if U.valid(widget) then return true end
    worldCtx = ctx
    refs, rows, nav, textures = {}, {}, {}, {}
    local gi = FindFirstOf("GameInstance")
    if not U.valid(gi) then return false end

    widget = StaticConstructObject(StaticFindObject("/Script/UMG.UserWidget"), gi, uniqueName("HivemindMenu"))
    pcall(function() widget.bIsFocusable = true end)
    tree = StaticConstructObject(StaticFindObject("/Script/UMG.WidgetTree"), widget, uniqueName("HivemindTree"))
    widget.WidgetTree = tree

    local canvas = new("/Script/UMG.CanvasPanel", "HMCanvas")
    tree.RootWidget = canvas

    -- Dim the game behind the window.
    local dimmer = box("HMDim", hex("000000", 0.35), 0)
    local ds = canvas:AddChildToCanvas(dimmer)
    pcall(function() ds:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } }) end)
    pcall(function() ds:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 }) end)
    refs.dim = dimmer

    -- Soft drop shadow, then the window.
    local shadow = box("HMShadow", C.shadow, 24)
    local shadowS = sized("HMShadowS", UI.W + 24, UI.H + 24, shadow)
    local ss = canvas:AddChildToCanvas(shadowS)
    pcall(function() ss:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } }) end)
    pcall(function() ss:SetAlignment({ X = 0.5, Y = 0.5 }) end)
    ss:SetAutoSize(true)
    ss:SetPosition({ X = 0.0, Y = 8.0 })
    refs.shadow = shadowS

    local win = box("HMWin", C.window, 18, 0, 0)
    local frame = sized("HMFrame", UI.W, UI.H, win)
    local cs = canvas:AddChildToCanvas(frame)
    pcall(function() cs:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } }) end)
    pcall(function() cs:SetAlignment({ X = 0.5, Y = 0.5 }) end)
    cs:SetAutoSize(true)
    cs:SetPosition({ X = 0.0, Y = 0.0 })
    refs.frame = frame

    local hb = new("/Script/UMG.HorizontalBox", "HMBody")
    win:SetContent(hb)

    ---------------------------------------------------------------- sidebar
    local side = box("HMSide", C.side, 18, 18, 22, 18, 18)
    hb:AddChildToHorizontalBox(sized("HMSideS", UI.SIDEBAR, nil, side))
    local sv = new("/Script/UMG.VerticalBox", "HMSideV")
    side:SetContent(sv)

    -- Logo: glowing mark + wordmark.
    local logo = new("/Script/UMG.HorizontalBox", "HMLogo")
    sv:AddChildToVerticalBox(logo)
    local markOv = new("/Script/UMG.Overlay", "HMMarkOv")
    local glow = image("HMGlow", "glow.png", 64, 64, tint(C.accent, 0.5))
    local gs = markOv:AddChildToOverlay(glow); hcenter(gs); vcenter(gs)
    local mark = image("HMMark", "logo_mark.png", 44, 44)
    local ms = markOv:AddChildToOverlay(mark); hcenter(ms); vcenter(ms)
    vcenter(logo:AddChildToHorizontalBox(sized("HMMarkS", 52.0, 52.0, markOv)))
    refs.glow, refs.mark = glow, mark
    local word, okWord = image("HMWord", "logo_wordmark.png", 140, 35)
    local wsl = logo:AddChildToHorizontalBox(word)
    vcenter(wsl); pad(wsl, 6, 0, 0, 0)
    if not okWord then
        vis(word, false)
        local wt = text("HMWordText", 20, "Bold", C.text)
        setText(wt, "HIVEMIND")
        local wts = logo:AddChildToHorizontalBox(wt)
        vcenter(wts); pad(wts, 8, 0, 0, 0)
    end

    -- Nav with sliding indicator behind it.
    local navOv = new("/Script/UMG.Overlay", "HMNavOv")
    pad(sv:AddChildToVerticalBox(navOv), 0, 24, 0, 0)
    local navCanvas = new("/Script/UMG.CanvasPanel", "HMNavCanvas")
    local ncs = navOv:AddChildToOverlay(navCanvas)
    pcall(function() ncs:SetHorizontalAlignment(0); ncs:SetVerticalAlignment(0) end)
    local ind = box("HMInd", C.accentSoft, 10, 0, 0)
    local indH = new("/Script/UMG.HorizontalBox", "HMIndH")
    ind:SetContent(indH)
    local indBar = box("HMIndBar", C.accent, 2)
    vcenter(indH:AddChildToHorizontalBox(sized("HMIndBarS", 3.0, 20.0, indBar)))
    local indSlot = navCanvas:AddChildToCanvas(ind)
    indSlot:SetSize({ X = UI.SIDEBAR - 36.0, Y = UI.NAV_H })
    indSlot:SetPosition({ X = 0.0, Y = 0.0 })
    refs.ind, refs.indSlot, refs.indBar = ind, indSlot, indBar
    local navList = new("/Script/UMG.VerticalBox", "HMNavList")
    navOv:AddChildToOverlay(navList)
    for i = 1, UI.NAV do nav[i] = buildNav(i, navList) end

    -- Push footer to the bottom.
    local spacer = box("HMSideSpacer", C.none, 0)
    fill(sv:AddChildToVerticalBox(spacer))

    local foot = new("/Script/UMG.HorizontalBox", "HMSideFoot")
    sv:AddChildToVerticalBox(foot)
    local pill = box("HMPill", tint(C.good, 0.16), 11, 10, 4)
    local pillH = new("/Script/UMG.HorizontalBox", "HMPillH")
    pill:SetContent(pillH)
    local dot = image("HMPillDot", "icon_dot.png", 10, 10, C.good)
    vcenter(pillH:AddChildToHorizontalBox(dot))
    local pillText = text("HMPillText", 11, "Bold", C.good)
    local pts = pillH:AddChildToHorizontalBox(pillText)
    vcenter(pts); pad(pts, 6, 0, 0, 0)
    vcenter(foot:AddChildToHorizontalBox(pill))
    local ver = text("HMVersion", 11, "Regular", C.dim)
    local vsl = foot:AddChildToHorizontalBox(ver)
    vcenter(vsl); fill(vsl); pad(vsl, 10, 0, 0, 0)
    refs.pill, refs.pillDot, refs.pillText, refs.version = pill, dot, pillText, ver

    ---------------------------------------------------------------- content
    local content = box("HMContent", C.none, 0, 30, 24, 30, 20)
    fill(hb:AddChildToHorizontalBox(content))
    local cv = new("/Script/UMG.VerticalBox", "HMContentV")
    content:SetContent(cv)
    refs.contentV = cv

    local head = new("/Script/UMG.HorizontalBox", "HMHead")
    cv:AddChildToVerticalBox(head)
    local titles = new("/Script/UMG.VerticalBox", "HMTitles")
    fill(head:AddChildToHorizontalBox(titles))
    refs.title = text("HMTitle", 26, "Bold", C.text)
    titles:AddChildToVerticalBox(refs.title)
    refs.crumb = text("HMCrumb", 12, "Regular", C.muted)
    pad(titles:AddChildToVerticalBox(refs.crumb), 0, 2, 0, 0)

    local toast = box("HMToast", tint(C.good, 0.16), 14, 14, 6)
    local toastH = new("/Script/UMG.HorizontalBox", "HMToastH")
    toast:SetContent(toastH)
    refs.toastDot = image("HMToastDot", "icon_dot.png", 10, 10, C.good)
    vcenter(toastH:AddChildToHorizontalBox(refs.toastDot))
    refs.toastText = text("HMToastText", 13, "Bold", C.good)
    local tts = toastH:AddChildToHorizontalBox(refs.toastText)
    vcenter(tts); pad(tts, 8, 0, 0, 0)
    local tsl = head:AddChildToHorizontalBox(toast)
    pcall(function() tsl:SetVerticalAlignment(1) end)
    refs.toast = toast
    opacity(toast, 0)

    local divider = box("HMDivider", C.line, 0)
    pad(cv:AddChildToVerticalBox(sized("HMDividerS", nil, 1.0, divider)), 0, 14, 0, 4)

    refs.body = new("/Script/UMG.VerticalBox", "HMBodyV")
    cv:AddChildToVerticalBox(refs.body)
    refs.moreUp = text("HMMoreUp", 11, "Regular", C.dim)
    refs.body:AddChildToVerticalBox(refs.moreUp)
    for i = 1, UI.ROWS do rows[i] = buildRow(i, refs.body) end
    refs.moreDown = text("HMMoreDown", 11, "Regular", C.dim)
    pad(refs.body:AddChildToVerticalBox(refs.moreDown), 0, 4, 0, 0)

    local spacer2 = box("HMContentSpacer", C.none, 0)
    fill(cv:AddChildToVerticalBox(spacer2))

    local chips = new("/Script/UMG.HorizontalBox", "HMChips")
    pad(cv:AddChildToVerticalBox(chips), 0, 10, 0, 0)
    local keys = { { "F7", "Close" }, { "Q  E", "Sections" }, { "Up  Down", "Select" }, { "Left  Right", "Change" },
        { "Enter", "Run" }, { "Bksp", "Back" }, { "F", "Favourite" } }
    for i, k in ipairs(keys) do chip(chips, k[1], k[2], i) end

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
    -- Unwind every ignore-look / ignore-move increment, whoever made it.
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
    pcall(function() widgetLib():SetInputMode_GameOnly(pc, true) end)
    pcall(function() widgetLib():SetFocusToGameViewport() end)
    pcall(function() pc.bShowMouseCursor = false end)
end
UI.releaseInput = releaseInput

local blocked = false
local function blockInput(pc, on)
    if not U.valid(pc) then return end
    if on then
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
    local s = S.get("scale") or 1.0
    for _, w in ipairs({ refs.frame, refs.shadow }) do
        if U.valid(w) then w:SetRenderScale({ X = s * state.pop, Y = s * state.pop }) end
    end
end

state.pop = 1.0

function UI.show(on, pc)
    if not U.valid(widget) and not UI.build(pc) then return end
    state.open = on
    if on then
        widget:SetVisibility(0) -- Visible: receives mouse + wheel
        blockInput(pc, true)
        tween("win", 0.22, 0, 1, function(t)
            opacity(refs.frame, t); opacity(refs.shadow, t * 0.9); opacity(refs.dim, t)
            translate(refs.frame, (1 - t) * -28, 0); translate(refs.shadow, (1 - t) * -28, 8)
            state.pop = 0.97 + 0.03 * t
            applyScale()
        end)
    else
        blockInput(pc, false)
        tween("win", 0.14, 1, 0, function(t)
            opacity(refs.frame, t); opacity(refs.shadow, t * 0.9); opacity(refs.dim, t)
            state.pop = 0.98 + 0.02 * t
            applyScale()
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

-- Returns and clears { hoverRow, hoverNav, clickRow, clickNav }.
function UI.takeEvents()
    local e = events
    events = {}
    return e
end

function UI.hovered()
    for i, n in ipairs(nav) do if n.hovered then return "nav", i end end
    for i, r in ipairs(rows) do if r.hovered then return "row", i end end
    return nil
end

------------------------------------------------------------------------
-- Row visuals (driven by tweened selT / onT / hoverT)
------------------------------------------------------------------------

local function applyRow(r)
    if r.kind == "heading" then return end
    local base = U.lerpColor(C.card, C.cardHi, math.max(r.selT, r.hoverT * 0.5))
    r.tile:SetBrushColor(base)
    opacity(r.bar, r.selT)
    if U.valid(r.bar) then r.bar:SetRenderScale({ X = 1, Y = 0.3 + 0.7 * r.selT }) end
    if r.kind == "toggle" then
        r.track:SetBrushColor(U.lerpColor(C.track, C.accent, r.onT))
        translate(r.knob, 18 * r.onT, 0)
    end
end

local function rowTween(i, field, target, dur)
    local r = rows[i]
    if math.abs((r[field] or 0) - target) < 0.001 then return end
    tween("row" .. i .. field, dur, r[field], target, function(v) r[field] = v; applyRow(r) end)
end

------------------------------------------------------------------------
-- Render
-- model = {
--   role, version, nav = { { name, icon } }, tab, title, crumb, key,
--   rows = { { kind, label, value, on, selected, disabled, danger, fav, typing } },
--   above, below }
------------------------------------------------------------------------

function UI.render(m)
    if not U.valid(widget) then return end

    -- Role pill.
    local rc = m.role == "HOST" and C.good or (m.role == "GUEST" and C.accent or C.muted)
    refs.pill:SetBrushColor(tint(rc, 0.16))
    pcall(function() refs.pillDot:SetColorAndOpacity(rc) end)
    setText(refs.pillText, m.role, rc)
    setText(refs.version, m.version, C.dim)

    -- Nav.
    for i, n in ipairs(nav) do
        local item = m.nav[i]
        if item then
            visBtn(n.btn, true)
            if n.iconFile ~= item.icon then
                n.iconFile = item.icon
                local tex = texture("icon_" .. item.icon .. ".png")
                if tex then pcall(function() n.icon:SetBrushFromTexture(tex, false) end) end
            end
            local sel = i == m.tab
            local col = sel and C.text or (n.hovered and C.text or C.muted)
            setText(n.label, item.name, col)
            setFont(n.label, 14, sel and "Bold" or "Regular")
            pcall(function() n.icon:SetColorAndOpacity(sel and C.accent or col) end)
            n.bg:SetBrushColor((n.hovered and not sel) and tint(C.white, 0.04) or C.none)
        else
            visBtn(n.btn, false)
        end
    end
    if state.tab ~= m.tab then
        local target = (m.tab - 1) * (UI.NAV_H + UI.NAV_GAP)
        local from = state.navY
        state.tab = m.tab
        tween("nav", 0.2, from, target, function(y)
            state.navY = y
            refs.indSlot:SetPosition({ X = 0.0, Y = y })
        end)
    end

    -- Header.
    setText(refs.title, m.title, C.text)
    setText(refs.crumb, m.crumb, C.muted)

    -- Page change: fade + slide the body in, snap row states.
    local pageChanged = state.contentKey ~= m.key
    if pageChanged then
        state.contentKey = m.key
        tween("content", 0.18, 0, 1, function(t)
            opacity(refs.body, t); translate(refs.body, 0, (1 - t) * 12)
            opacity(refs.title, t); translate(refs.title, (1 - t) * 10, 0)
        end)
    end

    setText(refs.moreUp, (m.above or 0) > 0 and string.format("%d more above", m.above) or "", C.dim)
    setText(refs.moreDown, (m.below or 0) > 0 and string.format("%d more below", m.below) or "", C.dim)

    for i, r in ipairs(rows) do
        local row = m.rows[i]
        if not row then
            visBtn(r.btn, false)
            r.kind = nil
        elseif row.kind == "heading" then
            visBtn(r.btn, true)
            r.kind = "heading"
            r.tile:SetBrushColor(C.none)
            r.tile:SetPadding({ Left = 2, Top = 0, Right = 2, Bottom = 0 })
            r.tileS:SetHeightOverride(30.0)
            vis(r.bar, false); vis(r.trackS, false); vis(r.val, false); vis(r.fav, false)
            pad(r.ls, 0, 8, 0, 0)
            setFont(r.label, 11, "Bold")
            setText(r.label, string.upper(row.label or ""), C.accent)
        else
            visBtn(r.btn, true)
            local wasKind = r.kind
            r.kind = row.kind
            r.tile:SetPadding({ Left = 12, Top = 0, Right = 12, Bottom = 0 })
            r.tileS:SetHeightOverride(36.0)
            vis(r.bar, true)
            vis(r.fav, row.fav == true)
            setFont(r.label, 14, row.selected and "Bold" or "Regular")
            local lc = row.disabled and C.dim or (row.danger and C.bad or C.text)
            setText(r.label, row.label or "", lc)
            pad(r.ls, (row.kind == "toggle" or row.fav) and 10 or 12, 0, 0, 0)
            vis(r.trackS, row.kind == "toggle")

            -- Right-hand value pill.
            local v, vc, vb = row.value, C.accent, C.none
            if row.kind == "action" and row.selected and not row.disabled then
                v = row.verb or "RUN"
                vc = row.danger and C.bad or C.accent
                vb = tint(vc, 0.16)
            elseif row.kind == "page" then
                v, vc = (v and (v .. "   >") or ">"), C.muted
            elseif row.kind == "number" then
                vb = tint(C.accent, 0.12)
            elseif row.kind == "search" then
                local q = row.value or ""
                if row.typing then
                    v = q .. ((math.floor(U.now() * 2) % 2 == 0) and "|" or " ")
                    vc, vb = C.text, tint(C.accent, 0.16)
                else
                    v = q ~= "" and q or "Enter to type"
                    vc, vb = q ~= "" and C.text or C.dim, C.control
                end
            elseif row.kind == "info" then
                v = row.value
                vc = C.muted
            end
            if row.disabled then vc, vb = C.dim, C.none end
            if v and v ~= "" then
                vis(r.val, true)
                r.val:SetBrushColor(vb)
                setText(r.valText, v, vc)
            else
                vis(r.val, false)
            end

            -- Animated states.
            local selTarget = row.selected and 1 or 0
            local onTarget = row.on and 1 or 0
            local hoverTarget = r.hovered and 1 or 0
            if pageChanged or wasKind ~= row.kind then
                tweens["row" .. i .. "selT"], tweens["row" .. i .. "onT"] = nil, nil
                r.selT, r.onT, r.hoverT = selTarget, onTarget, hoverTarget
                applyRow(r)
            else
                rowTween(i, "selT", selTarget, 0.12)
                rowTween(i, "onT", onTarget, 0.14)
                rowTween(i, "hoverT", hoverTarget, 0.10)
                applyRow(r)
            end
        end
    end
end

-- Toast message in the header. good = true (green) / false (red).
function UI.toast(msg, good)
    if not U.valid(widget) then return end
    local c = good and C.good or C.bad
    refs.toast:SetBrushColor(tint(c, 0.16))
    pcall(function() refs.toastDot:SetColorAndOpacity(c) end)
    setText(refs.toastText, msg, c)
    state.toastUntil = U.now() + 3.0
    state.toastShown = true
    tween("toast", 0.18, 0, 1, function(t)
        opacity(refs.toast, t); translate(refs.toast, 0, (1 - t) * -8)
    end)
end

------------------------------------------------------------------------
-- Per-frame step: tweens, pulses, mouse polling, toast timeout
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

    if not state.open then return end

    -- Breathing glow on the logo and the role dot.
    if S.get("animations") then
        local p = 0.5 + 0.5 * math.sin(now * 2.4)
        opacity(refs.glow, 0.35 + 0.45 * p)
        opacity(refs.pillDot, 0.55 + 0.45 * p)
    end

    -- Toast timeout.
    if state.toastShown and now > state.toastUntil then
        state.toastShown = false
        tween("toast", 0.25, 1, 0, function(t) opacity(refs.toast, t) end)
    end

    -- Mouse.
    for i, n in ipairs(nav) do
        local entered, released = poll(n)
        if entered then events.hoverNav = i end
        if released then events.clickNav = i end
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

function UI.destroy()
    if U.valid(widget) then pcall(function() widget:RemoveFromParent() end) end
    widget, tree = nil, nil
    blocked = false
    rows, nav, refs, tweens = {}, {}, {}, {}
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
    esp = StaticConstructObject(StaticFindObject("/Script/UMG.UserWidget"), gi, uniqueName("HivemindESP"))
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
