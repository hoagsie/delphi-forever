-- Reads QuestieDB's Forever data (data/raw/questiedb) and writes it as JSON lines: quests, NPCs and objects, each with
-- QuestieDB's own correction layers applied in its order (Classic fixes, generated Forever base, traces, Forever fixes).
-- Run by tools/build_questie.py:  lua5.1 tools/questie_dump.lua <data/raw/questiedb> <out folder>
--
-- QuestieDB's correction files are Lua source. They are run here in a closed environment: no io, os, require, load or
-- debug, and no real globals. A file that is compiled bytecode is refused. All they can do is build tables.
local root, outDir = arg[1], arg[2]
assert(root and outDir, "give the questiedb folder and the output folder")

---------------------------------------------------------------------------------------------------------------
-- The closed environment
---------------------------------------------------------------------------------------------------------------
local function copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
local universal
universal = function()                                           -- answers anything asked of it, harmlessly
    local mt = {}
    mt.__index = function(t, k) local v = universal() rawset(t, k, v) return v end
    mt.__call = function() return universal() end
    local zero = function() return 0 end
    mt.__add, mt.__sub, mt.__mul, mt.__div, mt.__unm, mt.__mod = zero, zero, zero, zero, zero, zero
    mt.__concat = function() return "" end
    return setmetatable({}, mt)
end

local namespace = {}                                             -- what QuestieDB's own files call LibQuestieDB
local modules, lastCreated = {}, nil
local loader = {}
function loader:ImportModule(name) modules[name] = modules[name] or universal() return modules[name] end
function loader:CreateModule(name) modules[name] = {} lastCreated = modules[name] return modules[name] end

local safe = { pairs = pairs, ipairs = ipairs, type = type, tostring = tostring, tonumber = tonumber, select = select, unpack = unpack, next = next, error = error,
    assert = assert, pcall = pcall, rawget = rawget, rawset = rawset, setmetatable = setmetatable, string = copy(string), table = copy(table), math = copy(math),
    QuestieLoader = loader }
local function closed()
    return setmetatable(copy(safe), { __index = function(t, k) local v = universal() rawset(t, k, v) return v end })
end

local function source(path)
    local f = assert(io.open(root .. "/" .. path, "rb"), "missing " .. path)
    local text = f:read("*a")
    f:close()
    assert(text:sub(1, 1) ~= "\27", path .. " is compiled bytecode; refused")
    return text
end
local function run(path, ...)
    local chunk = assert(loadstring(source(path), "@" .. path))
    setfenv(chunk, closed())
    return chunk(...)
end

---------------------------------------------------------------------------------------------------------------
-- Constants: zones and races as numbers, field names as their own names
---------------------------------------------------------------------------------------------------------------
for _, file in ipairs({ "constants", "zones", "expansions", "quests", "npcs", "factions" }) do
    run("src/corrections/enum/" .. file .. ".lua", "QuestieDB", namespace)
end
local Enum = assert(namespace.Enum, "no constants")
local forever
for name, set in pairs(Enum.byExpansion or {}) do
    if type(name) == "string" and name:lower():find("forever") then forever = set end
end
assert(forever and forever.raceKeys, "no Forever race constants")

local byName = { __index = function(_, k) return k end }
local function withConstants(extra)
    return setmetatable(extra, { __index = function(t, k)
        local v = forever[k]
        if v == nil then v = Enum[k] end
        if v == nil then v = universal() end
        rawset(t, k, v)
        return v
    end })
end
modules.QuestieDB = withConstants({ questKeys = setmetatable({}, byName), npcKeys = setmetatable({}, byName), objectKeys = setmetatable({}, byName),
    itemKeys = setmetatable({}, byName),
    raceKeys = forever.raceKeys })
modules.ZoneDB = withConstants({ zoneIDs = Enum.zoneIDs })

---------------------------------------------------------------------------------------------------------------
-- Raw rows: one table literal per line, read with nothing in reach
---------------------------------------------------------------------------------------------------------------
local function rows(path, names)
    local out, n = {}, 0
    for line in source(path):gmatch("[^\r\n]+") do
        local id, literal = line:match("^%[(%d+)%]%s*=%s*(%b{}),?%s*$")
        if id then
            local chunk = loadstring("return " .. literal)
            if chunk then
                setfenv(chunk, {})
                local ok, row = pcall(chunk)
                if ok and type(row) == "table" then
                    local named = {}
                    for index, name in pairs(names) do named[name] = row[index] end
                    out[tonumber(id)] = named
                    n = n + 1
                end
            end
        end
    end
    io.stderr:write(("%s: %d rows\n"):format(path, n))
    return out
end

local problems, oddKeys = {}, {}
local LISTS = { startedBy = 3, finishedBy = 3 }                 -- fields that are lists of lists (NPCs, objects, items)
local function layer(entities, path, tag)
    lastCreated = nil
    local ok, why = pcall(run, path, "QuestieDB", namespace)
    if not ok or not lastCreated then problems[#problems + 1] = tag .. " " .. path .. ": " .. tostring(why) return end
    local module = lastCreated
    local ok2, data = pcall(function() return module:Load() end)
    if not ok2 or type(data) ~= "table" then problems[#problems + 1] = tag .. " " .. path .. " Load: " .. tostring(data) return end
    local n = 0
    for id, changes in pairs(data) do
        if type(id) == "number" and type(changes) == "table" then
            n = n + 1
            local e = entities[id]
            if not e then e = { addedBy = tag } entities[id] = e end
            e.layers = (e.layers and e.layers .. "," or "") .. tag
            for key, value in pairs(changes) do
                if type(key) == "string" then
                    local base, how = key:match("^(.-)_(add)$")
                    if not base then base, how = key:match("^(.-)_(remove)$") end
                    if not base then
                        e[key] = value
                    elseif type(value) == "table" then
                        if LISTS[base] then
                            e[base] = type(e[base]) == "table" and e[base] or {}
                            for slot = 1, LISTS[base] do
                                if type(value[slot]) == "table" then
                                    local list = type(e[base][slot]) == "table" and e[base][slot] or {}
                                    e[base][slot] = list
                                    for _, x in pairs(value[slot]) do
                                        if how == "add" then
                                            list[#list + 1] = x
                                        else
                                            for i = #list, 1, -1 do if list[i] == x then table.remove(list, i) end end
                                        end
                                    end
                                end
                            end
                        elseif base == "spawns" then
                            e.spawns = type(e.spawns) == "table" and e.spawns or {}
                            for zone, points in pairs(value) do
                                if how == "add" and type(points) == "table" then
                                    e.spawns[zone] = type(e.spawns[zone]) == "table" and e.spawns[zone] or {}
                                    for _, p in ipairs(points) do table.insert(e.spawns[zone], p) end
                                elseif how == "remove" then
                                    e.spawns[zone] = nil
                                end
                            end
                        else                                      -- a plain list: questStarts, questEnds, breadcrumbs
                            local list = type(e[base]) == "table" and e[base] or {}
                            e[base] = list
                            for _, x in pairs(value) do
                                if how == "add" then
                                    list[#list + 1] = x
                                else
                                    for i = #list, 1, -1 do if list[i] == x then table.remove(list, i) end end
                                end
                            end
                        end
                    else
                        oddKeys[key] = (oddKeys[key] or 0) + 1
                    end
                end
            end
        end
    end
    io.stderr:write(("%s %s: %d entries\n"):format(tag, path, n))
end

local C = "src/corrections/Forever/"
local quests = rows("data/Forever/foreverQuestDB.lua", { "name", "startedBy", "finishedBy", "requiredLevel", "questLevel", "requiredRaces", "requiredClasses", [12] = "preQuestGroup",
    [13] = "preQuestSingle", [16] = "exclusiveTo", [17] = "zoneOrSort", [22] = "nextQuestInChain" })
layer(quests, C .. "legacy/classicQuestFixes.lua", "classic")
layer(quests, C .. "generated/foreverBaseQuest.lua", "base")
layer(quests, C .. "traces/foreverQuestTraces.lua", "traces")
layer(quests, C .. "foreverQuestFixes.lua", "fixes")

local npcs = rows("data/Forever/foreverNpcDB.lua", { "name", [4] = "minLevel", [5] = "maxLevel", [7] = "spawns", [9] = "zoneID", [10] = "questStarts", [11] = "questEnds",
    [12] = "factionID", [13] = "friendlyToFaction", [14] = "subName" })
layer(npcs, C .. "legacy/classicNPCFixes.lua", "classic")
layer(npcs, C .. "generated/foreverBaseNpc.lua", "base")
layer(npcs, C .. "traces/foreverNpcTraces.lua", "traces")
layer(npcs, C .. "foreverNPCFixes.lua", "fixes")

local objects = rows("data/Forever/foreverObjectDB.lua", { "name", "questStarts", "questEnds", "spawns", "zoneID" })
layer(objects, C .. "legacy/classicObjectFixes.lua", "classic")
layer(objects, C .. "generated/foreverBaseObject.lua", "base")
layer(objects, C .. "traces/foreverObjectTraces.lua", "traces")
layer(objects, C .. "foreverObjectFixes.lua", "fixes")

-- Items: recipes (item class 9) are written out for the profession table, and items that start a quest for pick-up spots.
local items = rows("data/Forever/foreverItemDB.lua", { "name", "npcDrops", "objectDrops", "itemDrops", [6] = "questRewards", [10] = "requiredLevel", [12] = "class",
    [13] = "subClass", [14] = "vendors", [16] = "teachesSpell" })
layer(items, C .. "legacy/classicItemFixes.lua", "classic")
layer(items, C .. "generated/foreverBaseItem.lua", "base")
layer(items, C .. "traces/foreverItemTraces.lua", "traces")
layer(items, C .. "foreverItemFixes.lua", "fixes")

---------------------------------------------------------------------------------------------------------------
-- Writing
---------------------------------------------------------------------------------------------------------------
local function str(v)
    if type(v) ~= "string" then return "null" end
    return '"' .. v:gsub('[%c"\\]', function(ch) return ("\\u%04x"):format(ch:byte()) end) .. '"'
end
local function num(v)
    if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return "null" end
    return v == math.floor(v) and ("%.0f"):format(v) or ("%.4f"):format(v)
end
local function list(t)
    local parts = {}
    if type(t) == "table" then
        for _, v in pairs(t) do if type(v) == "number" then parts[#parts + 1] = num(v) end end
    end
    return "[" .. table.concat(parts, ",") .. "]"
end
local function spawns(t)
    local zones = {}
    if type(t) == "table" then
        for zone, points in pairs(t) do
            if type(zone) == "number" and type(points) == "table" then
                local ps, x0, y0, x1, y1 = {}, nil, nil, nil, nil
                for _, p in ipairs(points) do
                    if type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" then
                        ps[#ps + 1] = "[" .. num(p[1]) .. "," .. num(p[2]) .. "]"  -- every spawn: where creatures gather is read from all of them
                        if p[1] >= 0 and p[2] >= 0 then
                            x0, y0 = math.min(x0 or p[1], p[1]), math.min(y0 or p[2], p[2])
                            x1, y1 = math.max(x1 or p[1], p[1]), math.max(y1 or p[2], p[2])
                        end
                    end
                end
                local box = x0 and ('[%s,%s,%s,%s]'):format(num(x0), num(y0), num(x1), num(y1)) or "null"
                zones[#zones + 1] = ('"%d":{"n":%d,"at":[%s],"box":%s}'):format(zone, #points, table.concat(ps, ","), box)
            end
        end
    end
    return "{" .. table.concat(zones, ",") .. "}"
end
local function slot(t, i) return type(t) == "table" and t[i] or nil end
local function write(name, entities, line)
    local ids = {}
    for id in pairs(entities) do ids[#ids + 1] = id end
    table.sort(ids)
    local out = assert(io.open(outDir .. "/" .. name, "wb"))
    for _, id in ipairs(ids) do out:write(line(id, entities[id]), "\n") end
    out:close()
    io.stderr:write(("%s: %d\n"):format(name, #ids))
end

write("quests.jsonl", quests, function(id, q)
    local pre = {}
    for _, field in ipairs({ "preQuestSingle", "preQuestGroup" }) do
        if type(q[field]) == "table" then for _, x in pairs(q[field]) do if type(x) == "number" then pre[#pre + 1] = x end end end
    end
    -- pre: both kinds together. pre_one: one of these must be done (preQuestSingle); pre_all: every one (preQuestGroup).
    return ('{"id":%d,"name":%s,"min":%s,"level":%s,"races":%s,"classes":%s,"s_npc":%s,"s_obj":%s,"s_item":%s,"e_npc":%s,"e_obj":%s,"next":%s,"pre":%s,"pre_one":%s,"pre_all":%s,"excl":%s,"zone":%s,"layers":%s,"added":%s}'):format(
        id, str(q.name), num(q.requiredLevel), num(q.questLevel), num(q.requiredRaces), num(q.requiredClasses), list(slot(q.startedBy, 1)), list(slot(q.startedBy, 2)),
        list(slot(q.startedBy, 3)), list(slot(q.finishedBy, 1)), list(slot(q.finishedBy, 2)), num(q.nextQuestInChain), list(pre), list(q.preQuestSingle), list(q.preQuestGroup),
        list(q.exclusiveTo), num(q.zoneOrSort), str(q.layers or ""), str(q.addedBy))
end)
write("npcs.jsonl", npcs, function(id, n)
    return ('{"id":%d,"name":%s,"sub":%s,"zone":%s,"friendly":%s,"faction":%s,"starts":%s,"ends":%s,"spawns":%s,"layers":%s,"added":%s}'):format(id, str(n.name), str(n.subName),
        num(n.zoneID), str(n.friendlyToFaction), num(n.factionID), list(n.questStarts), list(n.questEnds), spawns(n.spawns), str(n.layers or ""), str(n.addedBy))
end)
write("objects.jsonl", objects, function(id, o)
    return ('{"id":%d,"name":%s,"zone":%s,"starts":%s,"ends":%s,"spawns":%s,"layers":%s,"added":%s}'):format(id, str(o.name), num(o.zoneID), list(o.questStarts), list(o.questEnds),
        spawns(o.spawns), str(o.layers or ""), str(o.addedBy))
end)
local recipes = {}
for id, item in pairs(items) do if item.class == 9 then recipes[id] = item end end
write("recipe-items.jsonl", recipes, function(id, item)
    return ('{"id":%d,"name":%s,"sub":%s,"level":%s,"vendors":%s,"npc_drops":%s,"object_drops":%s,"item_drops":%s,"quests":%s,"teaches":%s,"layers":%s}'):format(id, str(item.name),
        num(item.subClass), num(item.requiredLevel), list(item.vendors), list(item.npcDrops), list(item.objectDrops), list(item.itemDrops), list(item.questRewards),
        num(item.teachesSpell), str(item.layers or ""))
end)
-- Items that start a quest: those QuestieDB's quests name, and those in the list given as the third argument (the ones
-- Efficient Games saw start a quest). With each, the items it comes inside and the quests that reward it; and each such
-- container item is written too, so where it drops is known.
local startItems = {}
for _, q in pairs(quests) do
    local si = slot(q.startedBy, 3)
    if type(si) == "table" then
        for _, itemId in pairs(si) do
            if type(itemId) == "number" and items[itemId] then startItems[itemId] = items[itemId] end
        end
    end
end
if arg[3] then
    local f = assert(io.open(arg[3], "rb"))
    for line in f:read("*a"):gmatch("%d+") do
        local itemId = tonumber(line)
        if items[itemId] then startItems[itemId] = items[itemId] end
    end
    f:close()
end
local containers = {}
for _, item in pairs(startItems) do
    if type(item.itemDrops) == "table" then
        for _, c in pairs(item.itemDrops) do
            if type(c) == "number" and items[c] and not startItems[c] then containers[c] = items[c] end
        end
    end
end
for id, item in pairs(containers) do startItems[id] = item end
write("start-items.jsonl", startItems, function(id, item)
    return ('{"id":%d,"name":%s,"npc_drops":%s,"object_drops":%s,"in_items":%s,"rewarded_by":%s,"container_only":%s}'):format(id, str(item.name),
        list(item.npcDrops), list(item.objectDrops), list(item.itemDrops), list(item.questRewards), containers[id] and "true" or "false")
end)
for _, p in ipairs(problems) do io.stderr:write("PROBLEM " .. p .. "\n") end
for k, n in pairs(oddKeys) do io.stderr:write("unhandled key " .. k .. " x" .. n .. "\n") end
os.exit(#problems > 0 and 3 or 0)
