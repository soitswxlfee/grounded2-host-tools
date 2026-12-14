-- Performance overlay: FPS, frame time and a frame-time graph in a screen
-- corner while the menu is closed. Never takes input.
local U = require("util")
local S = require("store")
local UI = require("ui")

local O = {}
local BARS, BAR_W, GRAPH_H = 40, 4.0, 28.0

local widget, tree
local refs = {}
local history = {}
local lastWritten = {}

local function new(path, name) return StaticConstructObject(StaticFindObject(path), tree, FName(name)) end
local function slate(c) return { SpecifiedColor = c, ColorUseRule = 0 } end

local serial = 0
local function uniq(base)
    serial = serial + 1
    return FName(string.format("%s_%d_%d", base, serial, math.floor(os.time() % 100000)))
end

local function text(name, size, weight, color)
    local tb = new("/Script/UMG.TextBlock", name)
    pcall(function() tb.Font.Size = size; tb.Font.TypefaceFontName = FName(weight) end)
    tb:SetText(FText(" "))
    tb:SetColorAndOpacity(slate(color))
    return tb
end

local function build()
    local gi = FindFirstOf("GameInstance")
    if not U.valid(gi) then return false end
    widget = StaticConstructObject(StaticFindObject("/Script/UMG.UserWidget"), gi, uniq("HivemindGfxOverlay"))
    if not U.valid(widget) then widget = nil; return false end
    tree = StaticConstructObject(StaticFindObject("/Script/UMG.WidgetTree"), widget, uniq("HivemindGfxOverlayTree"))
    widget.WidgetTree = tree
    local canvas = new("/Script/UMG.CanvasPanel", "HMOvCanvas")
    tree.RootWidget = canvas

    local C = UI.C
    local card = new("/Script/UMG.Border", "HMOvCard")
    pcall(function()
        local b = card.Background
        b.DrawAs = 4
        b.OutlineSettings.RoundingType = 0
        b.OutlineSettings.CornerRadii = { X = 8, Y = 8, Z = 8, W = 8 }
    end)
    card:SetBrushColor({ R = 0.004, G = 0.005, B = 0.008, A = 0.78 })
    card:SetPadding({ Left = 10, Top = 7, Right = 10, Bottom = 8 })
    local v = new("/Script/UMG.VerticalBox", "HMOvV")
    card:SetContent(v)
    refs.line = text("HMOvLine", 13, "Bold", C.text)
    v:AddChildToVerticalBox(refs.line)
    refs.sub = text("HMOvSub", 10, "Regular", C.muted)
    v:AddChildToVerticalBox(refs.sub)

    local graph = new("/Script/UMG.HorizontalBox", "HMOvGraph")
    local gs = new("/Script/UMG.SizeBox", "HMOvGraphS")
    gs:SetHeightOverride(GRAPH_H)
    gs:SetContent(graph)
    local gslot = v:AddChildToVerticalBox(gs)
    pcall(function() gslot:SetPadding({ Left = 0, Top = 5, Right = 0, Bottom = 0 }) end)
    refs.bars = {}
    for i = 1, BARS do
        local bar = new("/Script/UMG.Border", "HMOvBar" .. i)
        bar:SetBrushColor(C.good)
        local bs = new("/Script/UMG.SizeBox", "HMOvBarS" .. i)
        bs:SetWidthOverride(BAR_W - 1)
        bs:SetHeightOverride(1.0)
        bs:SetContent(bar)
        local slot = graph:AddChildToHorizontalBox(bs)
        pcall(function() slot:SetVerticalAlignment(3) end) -- bottom
        pcall(function() slot:SetPadding({ Left = 0, Top = 0, Right = 1, Bottom = 0 }) end)
        refs.bars[i] = { size = bs, fill = bar }
    end

    local slot = canvas:AddChildToCanvas(card)
    -- The menu docks right, so the overlay sits top left.
    pcall(function() slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } }) end)
    slot:SetAutoSize(true)
    slot:SetPosition({ X = 16.0, Y = 16.0 })

    widget:AddToViewport(8000)
    widget:SetVisibility(3) -- HitTestInvisible
    lastWritten = {}
    return true
end

function O.destroy()
    if U.valid(widget) then pcall(function() widget:RemoveFromParent() end) end
    widget, tree, refs, lastWritten = nil, nil, {}, {}
end

function O.hide() if U.valid(widget) then widget:SetVisibility(1) end end

-- dt: last frame time in seconds (real, not slowed by slow motion).
function O.push(dt)
    if not dt or dt <= 0 then return end
    history[#history + 1] = dt * 1000.0
    while #history > BARS do table.remove(history, 1) end
end

function O.update(fps, menuOpen)
    if not S.get("overlay") or menuOpen then O.hide(); return end
    if not U.valid(widget) and not build() then return end
    widget:SetVisibility(3)
    local C = UI.C
    local latest = history[#history] or 0
    local worst = 0
    for _, ms in ipairs(history) do if ms > worst then worst = ms end end
    local line = fps and string.format("%d FPS   %.1f ms", math.floor(fps + 0.5), 1000.0 / math.max(fps, 1)) or "measuring"
    if lastWritten.line ~= line then refs.line:SetText(FText(line)); lastWritten.line = line end
    local sub = string.format("worst %.1f ms in the last 10 s", worst)
    if lastWritten.sub ~= sub then refs.sub:SetText(FText(sub)); lastWritten.sub = sub end
    -- Scale: 33 ms (30 FPS) fills the graph; spikes above it clip to full.
    for i, b in ipairs(refs.bars) do
        local ms = history[#history - BARS + i] or 0
        local h = math.max(1.0, math.min(GRAPH_H, ms / 33.3 * GRAPH_H))
        h = math.floor(h + 0.5)
        if lastWritten[i] ~= h then
            pcall(function() b.size:SetHeightOverride(h) end)
            local col = ms > 25 and C.bad or (ms > 14 and C.accent or C.good)
            pcall(function() b.fill:SetBrushColor(col) end)
            lastWritten[i] = h
        end
    end
end

return O
