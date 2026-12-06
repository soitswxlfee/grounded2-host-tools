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

-- Quest row names (unique), from every quest table.
function D.quests()
    if not cache.quests then
        local seen, list = {}, {}
        for _, cat in ipairs(tablesByStruct({ "QuestData" })) do
            for _, r in ipairs(cat.rows) do
                if not seen[r] then seen[r] = true; list[#list + 1] = r end
            end
        end
        table.sort(list)
        cache.quests = list
    end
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

-- Flattened search across categories. Returns { { cat, row }, ... } (max `limit`).
function D.search(cats, query, limit)
    local res = {}
    limit = limit or 150
    for _, cat in ipairs(cats) do
        for _, row in ipairs(cat.rows) do
            if U.matches(row, query) or U.matches(U.pretty(row), query) then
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

function D.reset() cache = {}; creatureCache = nil end

return D
