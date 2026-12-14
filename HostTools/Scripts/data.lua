-- Reads the game's own data tables at runtime, so lists stay current after updates.
local U = require("util")

local D = {}
local cache = {}

local function prettyTable(name)
    local n = name
    for _, p in ipairs({ "^Table_Items_", "^DT_Items_", "^Table_StatusEffects_", "^StatusEffects_",
        "^DT_StatusEffects_", "^Table_Quests_", "^Table_", "^DT_" }) do
        n = n:gsub(p, "")
    end
    if n == "" or n == "StatusEffects" then n = "General" end
    return (n:gsub("_", " "))
end

-- All loaded DataTables whose row struct is one of `structs`.
-- Returns { { name, table, rows = { "RowA", ... } }, ... } sorted by name.
local function tablesByStruct(structs)
    local want = {}
    for _, s in ipairs(structs) do want[s] = true end
    local lib = StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary")
    local cats = {}
    for _, dt in ipairs(FindAllOf("DataTable") or {}) do
        local okS, sname = pcall(function() return U.str(dt.RowStruct:GetFName()) end)
        if okS and want[sname] then
            local rows = {}
            pcall(function()
                local out = {}
                lib:GetDataTableRowNames(dt, out)
                for i = 1, #out do rows[#rows + 1] = U.str(out[i]) end
            end)
            if #rows > 0 then
                table.sort(rows)
                cats[#cats + 1] = { name = prettyTable(U.str(dt:GetFName())), table = dt, rows = rows }
            end
        end
    end
    table.sort(cats, function(a, b) return a.name < b.name end)
    return cats
end

function D.items()
    if not cache.items then
        cache.items = tablesByStruct({ "BaseItemData" })
        U.log("items: %d tables", #cache.items)
    end
    return cache.items
end

function D.buffs()
    if not cache.buffs then
        cache.buffs = tablesByStruct({ "StatusEffectData" })
        U.log("buffs: %d tables", #cache.buffs)
    end
    return cache.buffs
end

local rowNames -- defined below

-- Quest row names (unique), from every quest table.
function D.quests()
    if not cache.quests then cache.quests = rowNames({ "QuestData" }) end
    return cache.quests
end

-- Creature row names from Table_CharacterData (used by ride/mount cheats).
function D.characterRows()
    if not cache.chars then
        local list = {}
        for _, cat in ipairs(tablesByStruct({ "SurvivalCharacterData" })) do
            for _, r in ipairs(cat.rows) do list[#list + 1] = r end
        end
        table.sort(list)
        cache.chars = list
    end
    return cache.chars
end

-- Unique row names from every table with one of `structs`, sorted.
rowNames = function(structs)
    local seen, list = {}, {}
    for _, cat in ipairs(tablesByStruct(structs)) do
        for _, r in ipairs(cat.rows) do
            if not seen[r] then seen[r] = true; list[#list + 1] = r end
        end
    end
    table.sort(list)
    return list
end

function D.perks()
    if not cache.perks then cache.perks = rowNames({ "PerkData" }) end
    return cache.perks
end

function D.playerUpgrades()
    if not cache.upgrades then cache.upgrades = rowNames({ "PlayerUpgradeData" }) end
    return cache.upgrades
end

function D.tutorials()
    if not cache.tutorials then cache.tutorials = rowNames({ "TutorialData" }) end
    return cache.tutorials
end

-- Story and world flags ("global variables") from the game's variable bundles.
-- Returns { { tag, guid, default }, ... } sorted by tag.
function D.globals()
    if cache.globals then return cache.globals end
    local list, seen = {}, {}
    for _, bundle in ipairs(FindAllOf("GlobalVariableBundle") or {}) do
        pcall(function()
            bundle.GlobalVariableValues:ForEach(function(k, v)
                pcall(function()
                    local key, entry = k:get(), v:get()
                    local tag = U.str(entry.Tag)
                    if tag ~= "" and not seen[tag] then
                        seen[tag] = true
                        list[#list + 1] = {
                            tag = tag, default = entry.DefaultValue,
                            guid = { A = key.A, B = key.B, C = key.C, D = key.D },
                        }
                    end
                end)
            end)
        end)
    end
    table.sort(list, function(a, b) return a.tag:lower() < b.tag:lower() end)
    U.log("globals: %d", #list)
    cache.globals = list
    return list
end

-- Current value of a global, or nil if it can't be read.
function D.globalValue(g)
    local lib = StaticFindObject("/Script/OEIGlobalVariables.Default__GlobalVariableConditionalsBP")
    if not U.valid(lib) then return nil end
    local ok, v = pcall(function() return lib:GetGlobalValue(g.guid) end)
    if ok and type(v) == "number" then return v end
    return nil
end

-- Creature Blueprint classes that are loaded right now (spawnable with SpawnAI).
-- Not cached: more classes load as you explore.
local creatureCache, creatureAt = nil, -100
function D.creatureClasses()
    if creatureCache and U.now() - creatureAt < 10 then return creatureCache end
    local base = StaticFindObject("/Script/Maine.SurvivalCreature")
    local out, seen = {}, {}
    if not U.valid(base) then return out end
    for _, cls in ipairs(FindAllOf("BlueprintGeneratedClass") or {}) do
        local name = U.str(cls:GetFName())
        if not seen[name] and not name:find("^SKEL_") and not name:find("^REINST_")
            and not name:upper():find("BASE") and not name:find("^TRASH") then
            local ok, isCreature = pcall(function() return cls:GetCDO():IsA(base) end)
            if ok and isCreature then
                seen[name] = true
                out[#out + 1] = { name = U.pretty(name), cls = cls }
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    creatureCache, creatureAt = out, U.now()
    return out
end

------------------------------------------------------------------------
-- Real item names, descriptions and icons, from the game's own helpers.
-- Cached: names for search, icons only for tiles that are on screen.
------------------------------------------------------------------------

local rowLib = nil
local function lib()
    if not U.valid(rowLib) then rowLib = StaticFindObject("/Script/Maine.Default__SurvivalRowHandleLibrary") end
    return rowLib
end
local function handle(cat, row) return { DataTable = cat.table, RowName = FName(row) } end

local names, descs, icons = {}, {}, {}

function D.name(cat, row)
    local k = cat.name .. ":" .. row
    local n = names[k]
    if n == nil then
        local ok, v = pcall(function() return lib():GetDisplayNameAsString(handle(cat, row)) end)
        n = ok and U.str(v) or ""
        if n == "" then n = U.pretty(row) end
        names[k] = n
    end
    return n
end

function D.desc(cat, row)
    local k = cat.name .. ":" .. row
    local d = descs[k]
    if d == nil then
        local ok, v = pcall(function() return lib():GetDisplayDescriptionAsString(handle(cat, row)) end)
        d = ok and U.str(v) or ""
        descs[k] = d
    end
    return d
end

-- The item's icon texture (loads it if needed), or nil.
function D.icon(cat, row)
    local k = cat.name .. ":" .. row
    local ic = icons[k]
    if ic ~= nil then
        if ic == false then return nil end
        if U.valid(ic) then return ic end
    end
    local ok, v = pcall(function() return lib():GetIcon(handle(cat, row)) end)
    if ok and U.valid(v) then icons[k] = v; return v end
    icons[k] = false
    return nil
end

-- Icons for tiles load in the background: D.peekIcon never loads, it only
-- queues; D.pumpIcons loads a few per frame. Scrolling never waits on disk.
local iconQueue = {}

function D.peekIcon(cat, row)
    local k = cat.name .. ":" .. row
    local ic = icons[k]
    if ic == false then return nil, true end
    if ic ~= nil and U.valid(ic) then return ic, true end
    iconQueue[#iconQueue + 1] = { cat = cat, row = row }
    return nil, false
end

-- Only the tiles on screen matter: each redraw replaces the queue.
function D.clearIconQueue() iconQueue = {} end

-- Loads up to n queued icons. Returns true if any arrived.
function D.pumpIcons(n)
    local got = false
    for _ = 1, n do
        local q = table.remove(iconQueue, 1)
        if not q then break end
        if D.icon(q.cat, q.row) then got = true end
    end
    return got
end

------------------------------------------------------------------------
-- Item categories: the game keeps items in ~45 tables, with separate copies
-- per expansion area (Garden, Spring, Summer, Tarantula). These merge them
-- into categories a player recognises. Table_AllItems is a catch-all that
-- duplicates everything, so it only feeds "Other" with rows no table has.
------------------------------------------------------------------------

local GROUPS = {
    { "Weapons and armour", { "Equipment" } },
    { "Tools", { "Tools", "OmniTool" } },
    { "Ammo", { "Ammo" } },
    { "Trinkets and accessories", { "Accessories" } },
    { "Food, drinks and smoothies", { "Consumables", "Meals", "Smoothies" } },
    { "Resources and materials", { "NaturalResources", "Resources", "IntermediateMaterials" } },
    { "Deployables", { "Deployables" } },
    { "Eggs and hatchery", { "Eggs", "Hatchery" } },
    { "Buggies and pets", { "PetEquipment", "BuggyBuffing", "RacingBuggies", "Baits" } },
    { "Key items", { "KeyItems" } },
    { "Cosmetics", { "Customization" } },
    { "Holiday", { "HolidayMisc" } },
    { "Playgrounds and creative", { "PlaygroundBestiary", "UGC" } },
}

local function groupOf(tableName)
    local n = tableName:gsub("^Table_Items_", ""):gsub("^DT_Items_", "")
    for i, g in ipairs(GROUPS) do
        for _, key in ipairs(g[2]) do
            if n == key or n:find("^" .. key .. "_") or n:find("^" .. key .. "%d") then return i end
        end
    end
    return nil
end

-- { { name, entries = { { cat, row } }, sorted = bool }, ... } in GROUPS order.
function D.itemGroups()
    if cache.groups then return cache.groups end
    local groups = {}
    for i, g in ipairs(GROUPS) do groups[i] = { name = g[1], entries = {}, seen = {} } end
    local other = { name = "Other", entries = {}, seen = {} }
    local allItems
    for _, cat in ipairs(D.items()) do
        local raw = U.str(cat.table:GetFName())
        if raw == "Table_AllItems" then
            allItems = cat
        else
            local gi = groupOf(raw)
            local grp = gi and groups[gi] or other
            for _, row in ipairs(cat.rows) do
                if not grp.seen[row] then
                    grp.seen[row] = true
                    grp.entries[#grp.entries + 1] = { cat = cat, row = row }
                end
            end
        end
    end
    -- Rows only the catch-all table has.
    if allItems then
        local known = {}
        for _, g in ipairs(groups) do for r in pairs(g.seen) do known[r] = true end end
        for r in pairs(other.seen) do known[r] = true end
        for _, row in ipairs(allItems.rows) do
            if not known[row] then other.entries[#other.entries + 1] = { cat = allItems, row = row } end
        end
    end
    local out = {}
    for _, g in ipairs(groups) do if #g.entries > 0 then out[#out + 1] = g end end
    if #other.entries > 0 then out[#out + 1] = other end
    cache.groups = out
    return out
end

-- Sorted by real name the first time a category is opened.
function D.groupEntries(g)
    if not g.sorted then
        for _, e in ipairs(g.entries) do e.name = D.name(e.cat, e.row) end
        table.sort(g.entries, function(a, b) return a.name:lower() < b.name:lower() end)
        g.sorted = true
    end
    return g.entries
end

-- Search every category by real name and row name, without duplicates.
function D.searchItems(query, limit)
    local res, seen = {}, {}
    for _, g in ipairs(D.itemGroups()) do
        for _, e in ipairs(g.entries) do
            if not seen[e.row] then
                if U.matches(e.row, query) or U.matches(D.name(e.cat, e.row), query) then
                    seen[e.row] = true
                    res[#res + 1] = { cat = e.cat, row = e.row, group = g.name }
                    if #res >= (limit or 150) then return res end
                end
            end
        end
    end
    return res
end

-- Flattened search across categories. Returns { { cat, row }, ... } (max `limit`).
function D.search(cats, query, limit)
    local res = {}
    limit = limit or 150
    for _, cat in ipairs(cats) do
        for _, row in ipairs(cat.rows) do
            if U.matches(row, query) or U.matches(U.pretty(row), query) or (cats.withNames and U.matches(D.name(cat, row), query)) then
                res[#res + 1] = { cat = cat, row = row }
                if #res >= limit then return res end
            end
        end
    end
    return res
end

function D.findCat(cats, name)
    for _, c in ipairs(cats) do if c.name == name then return c end end
    return nil
end

function D.reset() cache = {}; creatureCache = nil; icons = {} end

return D
