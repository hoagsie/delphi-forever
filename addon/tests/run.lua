-- Unit tests for Delphi. Run from the addon folder:  ..\devtools\lua51\lua5.1.exe tests\run.lua
package.path = "tests/?.lua;" .. package.path
local Stub = require("stub")
Stub.install()
local D = Stub.load("Delphi")

local passed, failed = 0, {}
local function test(name, fn)
    pcall(Stub.flush)        -- let the last test's timers run out; dropping them would leave the addon waiting on a refresh forever
    if DelphiFrame then DelphiFrame:Hide() end
    if D.UI and D.UI.welcome then D.UI.welcome:Hide() end      -- a welcome one test brought up is not in the next one's way
    if D.UI and D.UI.overfullPrompt then D.UI.overfullPrompt:Hide() end
    if D.ForgetMaps then D.ForgetMaps() end      -- where zones sit on the world map is remembered; each test starts fresh
    if D.ForgetProfessionIds then D.ForgetProfessionIds() end
    if D.UI and D.UI.ForgetQuestList then D.UI.ForgetQuestList() end
    if D.ForgetTitles then D.ForgetTitles() end
    if D.ForgetHandIns then D.ForgetHandIns() end
    if DelphiQuestListSkins then for i = #DelphiQuestListSkins, 1, -1 do DelphiQuestListSkins[i] = nil end end
    Stub.reset()
    DelphiDB = nil
    Stub.fire("ADDON_LOADED", "Delphi")
    D.roadStale = true       -- tests change picks and character directly; in the game every such change comes through an event
    local ok, err = pcall(fn)
    if ok then passed = passed + 1 else failed[#failed + 1] = name .. "\n      " .. tostring(err) end
end
local function eq(got, want, what)
    if got ~= want then error((what or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got), 2) end
end
local function truthy(v, what) if not v then error((what or "condition") .. " is false", 2) end end

local REAL = D.data
local function character(overrides)
    for k, v in pairs(overrides or {}) do Stub.player[k] = v end
    return D.Character()
end
local function pick(...)
    D.me.picks = {}
    for _, label in ipairs({ ... }) do D.me.picks[label] = true end
end
local function allPicks()
    D.me.picks = {}
    for _, mood in ipairs(REAL.moods) do D.me.picks[mood[1]] = true end
    for _, topic in ipairs(REAL.topics) do for _, p in ipairs(topic[2]) do D.me.picks[p[1]] = true end end
end

---------------------------------------------------------------------------------------------------------------
-- The data file: what the code is entitled to assume about it
---------------------------------------------------------------------------------------------------------------
test("data: the level curve has 59 rising steps", function()
    eq(#REAL.need, 59, "steps")
    for i = 2, 59 do truthy(REAL.need[i] > REAL.need[i - 1], "step " .. i .. " rises") end
end)

test("data: over-level rules are 16 shares that never rise", function()
    for _, rule in ipairs({ REAL.questRule, REAL.killRule }) do
        eq(#rule, 16, "entries")
        eq(rule[1], 1, "share at your own level")
        for i = 2, 16 do truthy(rule[i] <= rule[i - 1] and rule[i] >= 0, "share " .. i) end
    end
end)

test("data: every quest is well formed", function()
    local n = 0
    for id, q in pairs(REAL.quests) do
        n = n + 1
        truthy(type(id) == "number", "id is a number")
        truthy(q.l >= 1 and q.l <= 63, "level of " .. id)
        truthy(q.s == "A" or q.s == "H" or q.s == "B" or q.s == "U", "side of " .. id)
        truthy(type(q.v) == "number", "copy group of " .. id)
        if q.c then truthy(REAL.chains[q.c], "chain of " .. id .. " exists") truthy(q.o and q.o >= 1, "order of " .. id) end
        if q.g then for _, k in ipairs(q.g) do truthy(REAL.keys[k], "key " .. k .. " of " .. id) end end
        if q.p then
            eq(#q.p, 3, "pick-up spot of " .. id)
            truthy(q.p[2] >= 0 and q.p[2] <= 1 and q.p[3] >= 0 and q.p[3] <= 1, "pick-up spot of " .. id .. " is on its map")
        end
        if q.r then truthy(#q.r >= 1, "race list of " .. id) end
    end
    truthy(n > 4000, "more than 4,000 quests")
end)

test("data: every pick points at real keys and no two picks share a name", function()
    local seen = {}
    local function one(label, keys)
        truthy(not seen[label], "pick name '" .. label .. "' is unique")
        seen[label] = true
        for _, k in ipairs(keys) do truthy(REAL.keys[k], "key " .. tostring(k) .. " of " .. label) end
    end
    for _, mood in ipairs(REAL.moods) do one(mood[1], { mood[2] }) end
    for _, topic in ipairs(REAL.topics) do for _, p in ipairs(topic[2]) do one(p[1], p[2]) end end
end)

test("data: chains name real keys, start zones are known maps", function()
    for id, chain in pairs(REAL.chains) do
        if chain.k then for _, k in ipairs(chain.k) do truthy(REAL.keys[k], "key of chain " .. id) end end
        truthy(("AHBMU"):find(chain.sd, 1, true), "side of chain " .. id)
    end
    -- A chain's side follows from its steps: one-sided only if no step belongs to the other side.
    for id, q in pairs(REAL.quests) do
        local sd = q.c and REAL.chains[q.c].sd
        if sd == "A" or sd == "H" then truthy(q.s ~= (sd == "A" and "H" or "A"), "quest " .. id .. " fits its chain's side") end
    end
    -- A start zone need not have a place on the world map (the Skyborne one is its own instance), but it must have quests.
    local placed = {}
    for _, q in pairs(REAL.quests) do if q.z then placed[q.z] = true end end
    for who, map in pairs(REAL.starts) do truthy(REAL.maps[map] or placed[map], "start map of " .. who .. " is a known map or has quests on it") end
end)

test("data: holds no quest or zone names", function()
    for _, q in pairs(REAL.quests) do
        for k, v in pairs(q) do
            -- side, class, tier, mount, profession, feature, and the profession a rewarded recipe belongs to: our own words, no names from the game
            if type(v) == "string" then truthy(k == "s" or k == "rc" or k == "rt" or k == "rm" or k == "rp" or k == "rf" or k == "rr", "string field " .. k) end
        end
    end
    -- Recipes are carried by spell and item number, trainers and sellers by number and place: no names there either.
    for _, list in pairs(REAL.recipes) do
        for _, recipe in ipairs(list) do
            for k, v in pairs(recipe) do truthy(type(v) ~= "string", "a recipe holds no text: " .. k) end
        end
    end
    for id, row in pairs(REAL.npcs) do
        eq(type(row[1]), "number", "npc " .. id .. " has a map")
        truthy(row[4] == "A" or row[4] == "H" or row[4] == "B" or row[4] == "U", "npc " .. id .. " has a side code and no name")
    end
end)

---------------------------------------------------------------------------------------------------------------
-- Reading the character
---------------------------------------------------------------------------------------------------------------
test("secret values are treated as missing", function()
    eq(D.plain(Stub.SECRET), nil)
    eq(D.plain(5), 5)
    Stub.player.raceToken = Stub.SECRET
    local c = D.Character()
    eq(c.race, nil, "race")
    eq(c.side, "Alliance", "side still read")
end)

test("race and class are named as the data names them", function()
    eq(character({ raceToken = "NightElf" }).race, "Night Elf")
    eq(character({ raceToken = "Scourge", faction = "Horde" }).race, "Undead")
    local sky = character({ raceToken = "Skyborne", faction = "Horde" })
    eq(sky.race, "Skyborne (Horde)")
    eq(sky.raceBase, "Skyborne")
    eq(character({ classToken = "PALADIN" }).class, "Paladin")
    eq(character({ faction = "Horde" }).sideCode, "H")
end)

test("a failing game call does not break the addon", function()
    local real = UnitXPMax
    UnitXPMax = function() error("blocked") end
    local c = D.Character()
    UnitXPMax = real
    eq(c.xpMax, nil)
    eq(c.level, 1)
end)

---------------------------------------------------------------------------------------------------------------
-- Saved settings and what gets recorded
---------------------------------------------------------------------------------------------------------------
test("first load sets defaults and keeps existing settings", function()
    eq(next(D.me.picks), nil, "no picks to begin with: the choosing is the player's")
    eq(DelphiDB.countUnknownSide, true)
    D.me.picks = { ["Trolls"] = true }
    DelphiDB.countUnknownSide = false
    Stub.fire("ADDON_LOADED", "Delphi")
    truthy(D.me.picks["Trolls"] and not D.me.picks["Mystery"], "picks kept")
    eq(DelphiDB.countUnknownSide, false)
    Stub.fire("ADDON_LOADED", "SomeOtherAddon")
    truthy(D.me.picks["Trolls"], "another addon loading changes nothing")
end)

test("accepting a quest records who gave it and where", function()
    Stub.player.x, Stub.player.y = 0.41237, 0.65999
    Stub.fire("QUEST_ACCEPTED", 62)
    local row = DelphiDB.seen.accepted[62]
    truthy(row, "recorded")
    eq(row.speakerKind, "Creature")
    eq(row.speakerID, 240)
    eq(row.speakerName, "Marshal Dughan")
    eq(row.map, 1429)
    eq(row.x, 0.4124)
    eq(row.y, 0.66)
    eq(row.side, "Alliance")
    eq(row.level, 1)
end)

test("handing a quest in records what it paid", function()
    Stub.fire("QUEST_TURNED_IN", 62, 450, 75)
    eq(DelphiDB.seen.turnedIn[62].xp, 450)
    eq(DelphiDB.seen.turnedIn[62].money, 75)
end)

test("a secret quest id or speaker is skipped, not stored", function()
    Stub.fire("QUEST_ACCEPTED", Stub.SECRET)
    eq(next(DelphiDB.seen.accepted), nil, "nothing stored for a secret id")
    Stub.npc.guid = Stub.SECRET
    Stub.fire("QUEST_ACCEPTED", 63)
    eq(DelphiDB.seen.accepted[63].speakerID, nil)
end)

test("the XP a level needs is recorded as you play", function()
    Stub.player.level, Stub.player.xpMax = 30, 47400
    Stub.fire("PLAYER_XP_UPDATE", "player")
    eq(DelphiDB.seen.xpToNext[30], 47400)
    Stub.player.level, Stub.player.xpMax = 31, 50800
    Stub.fire("PLAYER_LEVEL_UP", 31)
    Stub.flush()
    eq(DelphiDB.seen.xpToNext[31], 50800)
end)

test("the self-check finds every function under the stub", function()
    Stub.completed[7] = true
    Stub.log = { 783 }
    local report = D.Check(false)
    for name, ok in pairs(report.has) do truthy(ok, name) end
    eq(#report.notes, 0, "notes")
    eq(report.completed, 1)
    eq(report.toc, 16001)
    eq(report.logSize, 20)
end)

---------------------------------------------------------------------------------------------------------------
-- The journey: who gets which quests
---------------------------------------------------------------------------------------------------------------
local function journeyIds(c)
    local set = {}
    for _, item in ipairs(D.Journey(c)) do set[item.id] = item end
    return set
end

test("picks turn into data keys", function()
    pick("Mystery", "Titans")
    local want, n = D.WantedKeys(), 0
    for _ in pairs(want) do n = n + 1 end
    eq(n, 3, "Mystery is one key, Titans is two")
end)

test("no quest of the other side, and none limited to another race", function()
    allPicks()
    local c = character({ faction = "Alliance", raceToken = "Human" })
    for id in pairs(journeyIds(c)) do
        local q = REAL.quests[id]
        truthy(q.s ~= "H", "quest " .. id .. " is not Horde")
        if q.r then
            local mine = false
            for _, race in ipairs(q.r) do if race == "Human" then mine = true end end
            truthy(mine, "quest " .. id .. " allows Humans")
        end
    end
end)

test("a story belongs to a side as a whole", function()
    -- Found by the cross-check against the mockup: "Discover Rolf's Fate" (45) is open to either side on paper, but it is
    -- a step of an Alliance story in Elwynn. A Horde character must not be sent to it.
    allPicks()
    eq(REAL.quests[45].s, "B", "the quest itself is either-side")
    eq(REAL.chains[REAL.quests[45].c].sd, "A", "its story is Alliance")
    truthy(not journeyIds(character({ faction = "Horde", raceToken = "Orc" }))[45], "not offered to Horde")
    truthy(journeyIds(character({ faction = "Alliance", raceToken = "Human" }))[45], "offered to Alliance")
    for _, who in ipairs({ { "Alliance", "Human", "H" }, { "Horde", "Orc", "A" } }) do
        for id in pairs(journeyIds(character({ faction = who[1], raceToken = who[2] }))) do
            local q = REAL.quests[id]
            if q.c and not q.rc and not q.rm and not q.rf and not q.rp then truthy(REAL.chains[q.c].sd ~= who[3], "story of quest " .. id .. " is not the other side's") end
        end
    end
end)

test("no quest is on the journey twice", function()
    allPicks()
    for _, who in ipairs({ { "Horde", "Skyborne", "HUNTER" }, { "Horde", "Scourge", "WARLOCK" }, { "Alliance", "Human", "WARRIOR" } }) do
        local seen = {}
        for _, item in ipairs(D.Journey(character({ faction = who[1], raceToken = who[2], classToken = who[3] }))) do
            truthy(not seen[item.id], "quest " .. item.id .. " once")
            seen[item.id] = true
        end
    end
end)

test("unknown-side quests can be left out", function()
    allPicks()
    local c = character()
    local with = journeyIds(c)
    DelphiDB.countUnknownSide = false
    local without = journeyIds(c)
    local n = 0
    for id in pairs(without) do n = n + 1 truthy(REAL.quests[id].s ~= "U", "quest " .. id) end
    local m = 0
    for _ in pairs(with) do m = m + 1 end
    truthy(m > n, "leaving them out makes the journey smaller")
end)

test("completed quests leave the journey", function()
    allPicks()
    local c = character()
    local before = journeyIds(c)
    local victim = next(before)
    Stub.completed[victim] = true
    truthy(not journeyIds(c)[victim], "quest " .. victim .. " is gone")
end)

test("class quests are only your own class's", function()
    pick()
    local c = character({ classToken = "WARRIOR" })
    for id, item in pairs(journeyIds(c)) do
        truthy(item.kind, "with no picks, only minimum-bar quests remain")
        if item.kind == "Class" then eq(REAL.quests[id].rc, "Warrior", "class of " .. id) end
    end
end)

test("class quests: never two runs that share a same-named quest at the same level", function()
    pick()
    for _, who in ipairs({ { "Horde", "Scourge", "WARLOCK" }, { "Alliance", "Human", "WARLOCK" }, { "Horde", "Orc", "WARRIOR" }, { "Alliance", "NightElf", "DRUID" },
        { "Horde", "Tauren", "SHAMAN" }, { "Alliance", "Dwarf", "PALADIN" }, { "Horde", "Troll", "MAGE" } }) do
        local seen = {}
        for id in pairs(journeyIds(character({ faction = who[1], raceToken = who[2], classToken = who[3], level = 1, map = 0 }))) do
            local q = REAL.quests[id]
            local run = q.c or -id
            for _, other in ipairs(seen[q.v] or {}) do
                truthy(other.run == run or math.abs(other.l - q.l) > 2, table.concat(who, " ") .. ": quests " .. id .. " and " .. other.id .. " are copies in different runs")
            end
            seen[q.v] = seen[q.v] or {}
            table.insert(seen[q.v], { run = run, l = q.l, id = id })
        end
    end
end)

test("class quests: a new character is offered the copy nearest home", function()
    pick()
    local undead = journeyIds(character({ faction = "Horde", raceToken = "Scourge", classToken = "WARLOCK" }))
    truthy(undead[1478] and undead[1473] and undead[1471], "an Undead Warlock gets the Undercity run")
    truthy(not undead[1506] and not undead[1501] and not undead[1504], "not the Orgrimmar copy of it")
    truthy(not undead[1685] and not undead[1688] and not undead[1689], "nor the copy whose side is not on record")
    local orc = journeyIds(character({ faction = "Horde", raceToken = "Orc", classToken = "WARLOCK" }))
    truthy(orc[1506] and orc[1501] and orc[1504] and not orc[1478], "an Orc Warlock gets the Orgrimmar run")
end)

test("class quests: what you have done settles which copy is yours", function()
    -- From the first in-game run: a character was shown the other side's class quests and other races' copies of quests
    -- already done, and their XP was counted toward the level.
    pick()
    for _, id in ipairs({ 1470, 1478, 1473, 1471, 1472, 1474, 1476 }) do Stub.completed[id] = true end
    local c = character({ faction = "Horde", raceToken = "Scourge", classToken = "WARLOCK", level = 32, map = 0 })
    local ids = journeyIds(c)
    for _, id in ipairs({ 1685, 1688, 1689, 1501, 1504, 1506, 1507, 1716, 1717, 1508, 1513, 1738, 1739 }) do truthy(not ids[id], "quest " .. id .. " is a copy of one already done") end
    local on = {}
    for _, q in ipairs(D.Simulate(D.Journey(c), c).used) do on[q.id] = true end
    truthy(not on[1598] and not on[1599] and not on[1715], "The Stolen Tome, Beginnings and The Slaughtered Lamb are off the road")
end)


-- A world of a few hand-made quests, for rules whose right answer has to be known.
local function withData(quests, chains, fn)
    D.data = { need = REAL.need, questRule = REAL.questRule, killRule = REAL.killRule, maps = {}, starts = {}, quests = quests, chains = chains,
        moods = {}, topics = { { "T", { { "P", { 1 } } } } }, keys = { "k" } }
    local ok, err = pcall(fn)
    D.data = REAL
    if not ok then error(err, 0) end
end

test("class quests: a quest in your log settles it too", function()
    -- Two runs that are copies of each other: different first steps, then the same two quests, and no race on record for
    -- either. (The Warlock runs from Orgrimmar and the Undercity were the example until their races came on record.)
    local function W(row) row.rc, row.rt = "Warlock", "core" return row end
    local quests = {
        [1] = W({ l = 10, s = "H", v = 10, c = 1, o = 1, n = 2 }), [2] = W({ l = 11, s = "H", v = 2, c = 1, o = 2, n = 3 }), [3] = W({ l = 11, s = "H", v = 3, c = 1, o = 3 }),
        [4] = W({ l = 10, s = "H", v = 11, c = 2, o = 1, n = 5 }), [5] = W({ l = 11, s = "H", v = 2, c = 2, o = 2, n = 6 }), [6] = W({ l = 11, s = "H", v = 3, c = 2, o = 3 }),
    }
    withData(quests, { [1] = { sd = "H" }, [2] = { sd = "H" } }, function()
        pick()
        Stub.log = { 4 }                              -- the first step of the second run is in the log
        local ids = journeyIds(character({ faction = "Horde", raceToken = "Scourge", classToken = "WARLOCK", level = 10 }))
        truthy(ids[5] and ids[6], "the rest of the run you started")
        truthy(not ids[1] and not ids[2] and not ids[3], "and not its copy")
    end)
end)

test("class quests: a copy kept to another race is not offered", function()
    -- Healed from QuestieDB (2026-11-27): the Orgrimmar steps are for Orcs, the Undercity steps for the Undead, and the
    -- Stormwind run is the Alliance's. Before that, neither race nor side was on record for most of them.
    pick()
    local undead = journeyIds(character({ faction = "Horde", raceToken = "Scourge", classToken = "WARLOCK", level = 10 }))
    truthy(undead[1473] and undead[1471], "an Undead Warlock gets the Undercity steps")
    truthy(not undead[1501] and not undead[1504], "not the Orc ones")
    truthy(not undead[1688] and not undead[1689] and not undead[1715], "nor the Alliance's")
    eq(REAL.quests[1501].r[1], "Orc")
    eq(REAL.quests[1715].s, "A", "The Slaughtered Lamb is an Alliance quest")
end)

test("class quests: same-named quests in one chain are sorted out by what each leads to", function()
    local function W(row) row.rc, row.rt = "Warrior", "core" return row end
    local quests = {
        -- a two-part quest
        [10] = W({ l = 4, s = "H", v = 1, c = 1, o = 1, n = 11 }), [11] = W({ l = 4, s = "H", v = 1, c = 1, o = 2 }),
        -- three copies with nothing joining them
        [20] = W({ l = 40, s = "U", v = 2, c = 2, o = 1 }), [21] = W({ l = 40, s = "U", v = 2, c = 2, o = 2 }), [22] = W({ l = 40, s = "H", v = 2, c = 2, o = 3 }),
        -- two three-part series side by side, one per side, as "Tome of the Cabal" is: 30>32>34 for the Alliance, 31>33>35 for the Horde
        [30] = W({ l = 30, s = "A", v = 3, c = 3, o = 1, n = 32 }), [31] = W({ l = 30, s = "H", v = 3, c = 3, o = 2, n = 33 }),
        [32] = W({ l = 30, s = "U", v = 3, c = 3, o = 3, n = 34 }), [33] = W({ l = 30, s = "U", v = 3, c = 3, o = 4, n = 35 }),
        [34] = W({ l = 30, s = "U", v = 3, c = 3, o = 5, n = 39 }), [35] = W({ l = 30, s = "U", v = 3, c = 3, o = 6, n = 39 }),
        -- four ways in to one last step, as "Summon Felsteed" is
        [40] = W({ l = 40, s = "U", v = 4, c = 4, o = 1, n = 44 }), [41] = W({ l = 40, s = "U", v = 4, c = 4, o = 2, n = 44 }),
        [42] = W({ l = 40, s = "U", v = 4, c = 4, o = 3, n = 44 }), [44] = W({ l = 40, s = "U", v = 4, c = 4, o = 4 }),
    }
    withData(quests, { [1] = { sd = "H" }, [2] = { sd = "H" }, [3] = { sd = "M" }, [4] = { sd = "U" } }, function()
        pick()
        local ids = journeyIds(character({ faction = "Horde", raceToken = "Orc", classToken = "WARRIOR" }))
        truthy(ids[10] and ids[11], "a two-part quest keeps both parts")
        truthy(ids[22] and not ids[20] and not ids[21], "of three copies, the one known to be for your side")
        truthy(ids[31] and ids[33] and ids[35], "the Horde series, whole")
        truthy(not ids[30] and not ids[32] and not ids[34], "and none of the Alliance one, though two of its parts have no side on record")
        truthy(ids[40] and ids[44] and not ids[41] and not ids[42], "one way in, and the step they all lead to")
        Stub.log = { 42 }
        ids = journeyIds(D.Character())
        truthy(ids[42] and not ids[40] and not ids[41], "the way in you hold is the one kept")
        Stub.log = {}
        Stub.completed[20] = true
        Stub.completed[41] = true
        ids = journeyIds(D.Character())
        truthy(not ids[20] and not ids[21] and not ids[22], "once one copy is done, none is offered")
        truthy(not ids[40] and not ids[42] and ids[44], "once one way in is done, only what follows is offered")
    end)
end)

test("a quest kept to certain classes is offered to those classes only", function()
    -- From QuestieDB's class limits (2026-11-27). A set piece's hand-in comes in one copy per class, all with one name;
    -- before the limit was on record every class was offered every copy.
    local quests = {
        [1] = { l = 20, s = "B", v = 1, g = { 1 }, cl = { "Druid" } },
        [2] = { l = 20, s = "B", v = 1, g = { 1 }, cl = { "Warrior" } },
        [3] = { l = 20, s = "B", v = 2, g = { 1 }, cl = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Druid" } },   -- all but Warlocks
        [4] = { l = 20, s = "B", v = 3, g = { 1 } },
        -- a story whose first step comes in a copy per class
        [10] = { l = 20, s = "B", v = 4, c = 1, o = 1, cl = { "Druid" } }, [11] = { l = 20, s = "B", v = 4, c = 1, o = 2, cl = { "Warrior" } },
        [12] = { l = 20, s = "B", v = 5, c = 1, o = 3 },
        -- a levelling quest of one class, known by its class limit alone
        [20] = { l = 20, s = "B", v = 6, cl = { "Warrior" }, rc = "Warrior", rt = "core" },
    }
    withData(quests, { [1] = { k = { 1 }, sd = "B" } }, function()
        pick("P")
        local warrior = journeyIds(character({ faction = "Horde", raceToken = "Orc", classToken = "WARRIOR", level = 20 }))
        truthy(warrior[2] and not warrior[1], "a Warrior gets the Warrior copy, not the Druid one")
        truthy(warrior[3] and warrior[4], "and what is open to Warriors among others, and what has no limit")
        truthy(warrior[11] and warrior[12] and not warrior[10], "in a story: their own copy of the step, and the steps all classes share")
        truthy(warrior[20], "and their own class quest")
        local warlock = journeyIds(character({ faction = "Horde", raceToken = "Orc", classToken = "WARLOCK", level = 20 }))
        truthy(not warlock[1] and not warlock[2] and not warlock[3] and warlock[4], "a Warlock gets none of the limited ones")
        truthy(not warlock[10] and not warlock[11] and warlock[12], "and of the story only the shared step")
        truthy(not warlock[20], "nor another class's quest")
        local counts = D.PickCounts(D.Character())
        eq(counts["P"].total, 2, "the pick's count leaves out what the class cannot take: quests 4 and 12")
    end)
    eq(REAL.quests[1782].rc, "Warrior", "Furen's Armor, filed under a zone, is a Warrior's quest")
    local limited = false
    for _, class in ipairs(REAL.quests[792].cl) do if class == "Warlock" then limited = true end end
    truthy(not limited and #REAL.quests[792].cl == 8, "Vile Familiars is for every class but Warlocks")
end)

test("an either-or quest is closed once its partner is done or in the log", function()
    -- From QuestieDB's "exclusive to" (2026-11-27): Goblin or Gnomish engineering, the Magram or the Gelkis, and the
    -- many quests that come in one copy per side or race.
    local quests = {
        [1] = { l = 20, s = "B", v = 1, g = { 1 }, ex = { 2 } }, [2] = { l = 20, s = "B", v = 2, g = { 1 }, ex = { 1 } },
        [3] = { l = 20, s = "B", v = 3, g = { 1 } },
        [4] = { l = 20, s = "B", v = 4, rf = "introduction", ex = { 5 } }, [5] = { l = 20, s = "B", v = 5, g = { 1 }, ex = { 4 } },
    }
    withData(quests, {}, function()
        pick("P")
        local c = character({ faction = "Horde", raceToken = "Orc", classToken = "WARRIOR", level = 20 })
        local ids = journeyIds(c)
        truthy(ids[1] and ids[2] and ids[3], "while neither is taken, both are on offer")
        eq(D.PickCounts(c)["P"].total, 4, "and both are counted")
        Stub.log = { 2 }
        ids = journeyIds(D.Character())
        truthy(ids[2] and not ids[1] and ids[3], "holding one closes the other, and nothing else")
        Stub.log = {}
        Stub.completed[1] = true
        ids = journeyIds(D.Character())
        truthy(not ids[2] and ids[3], "having done one closes the other for good")
        eq(D.PickCounts(D.Character())["P"].total, 2, "and the count follows: quests 3 and 5")
        Stub.completed[5] = true
        truthy(not journeyIds(D.Character())[4], "a minimum-bar quest is closed the same way")
    end)
    local pairs_, oneWay = 0, 0
    for id, q in pairs(REAL.quests) do
        for _, other in ipairs(q.ex or {}) do
            pairs_ = pairs_ + 1
            truthy(REAL.quests[other], "quest " .. id .. " names a partner that is not shipped: " .. other)
            local back = false
            for _, x in ipairs(REAL.quests[other].ex or {}) do if x == id then back = true end end
            if not back then oneWay = oneWay + 1 end
        end
    end
    truthy(pairs_ > 500, "the real data carries them: " .. pairs_)
    eq(oneWay, 0, "and every pair is written on both quests")
end)

test("a quest whose giver is inside a dungeon says so, and points at the way in", function()
    local id
    for i, q in pairs(REAL.quests) do if q.pi and q.p and q.gv and (not id or i < id) then id = i end end
    truthy(id, "the real data has such quests")
    local q = REAL.quests[id]
    local line = D.LookoutLine({ id = id, pos = q.p, map = q.z })
    truthy(line:find("is inside a dungeon. The way in is", 1, true), line)
    truthy(not line:find("keep on the lookout", 1, true), "and does not tell the player to look around outside")
    local outdoors
    for i, other in pairs(REAL.quests) do if other.p and other.gv and not other.pi and (not outdoors or i < outdoors) then outdoors = i end end
    truthy(D.LookoutLine({ id = outdoors, pos = REAL.quests[outdoors].p, map = REAL.quests[outdoors].z }):find("keep on the lookout", 1, true), "an outdoor giver reads as before")
end)

test("joined stories: strict by default, followed when the player asks", function()
    -- A reader split one chain into two stories and a stray errand. In the game the first still leads into the second.
    local quests = {
        [1] = { l = 20, s = "B", v = 1, c = 1, o = 1 }, [2] = { l = 20, s = "B", v = 2, c = 1, o = 2 },          -- matches the pick
        [3] = { l = 21, s = "B", v = 3, c = 2, o = 1 }, [4] = { l = 21, s = "B", v = 4, c = 2, o = 2 },          -- does not
        [5] = { l = 21, s = "B", v = 5, jk = { 1 } },                                                             -- the stray errand: no keys of its own
        [6] = { l = 21, s = "B", v = 6, c = 3, o = 1 }, [7] = { l = 21, s = "B", v = 7, c = 3, o = 2 },          -- an unrelated chain that does not match
    }
    local chains = { [1] = { k = { 1 }, jk = { 2 }, sd = "B" }, [2] = { k = { 2 }, jk = { 1 }, sd = "B" }, [3] = { k = { 2 }, sd = "B" } }
    D.data = { need = REAL.need, questRule = REAL.questRule, killRule = REAL.killRule, maps = {}, starts = {}, quests = quests, chains = chains,
        moods = {}, topics = { { "T", { { "P", { 1 } }, { "Other", { 2 } } } } }, keys = { "k", "k2" } }
    local ok, err = pcall(function()
        pick("P")
        local c = character({ faction = "Horde", raceToken = "Orc", classToken = "WARRIOR", level = 20 })
        local ids = journeyIds(c)
        truthy(ids[1] and ids[2], "the story that matches the pick")
        truthy(not ids[3] and not ids[4] and not ids[5], "strict: not the story it leads into, nor the stray errand")
        eq(D.PickCounts(c)["P"].total, 2)
        DelphiDB.followJoined = true
        ids = journeyIds(D.Character())
        truthy(ids[1] and ids[2] and ids[3] and ids[4] and ids[5], "following: every part of the joined chain comes along")
        truthy(not ids[6] and not ids[7], "but nothing that was never joined to it")
        eq(D.PickCounts(D.Character())["P"].total, 5, "and the pick's count says so")
        truthy(D.AvailableKeys(D.Character())[1], "the keys on offer include those reached through a join")
    end)
    DelphiDB.followJoined = nil
    D.data = REAL
    if not ok then error(err, 0) end
    local parts = 0
    for _, chain in pairs(REAL.chains) do if chain.jk then parts = parts + 1 end end
    for _, q in pairs(REAL.quests) do if q.jk then parts = parts + 1 end end
    truthy(parts >= 4, "the real data carries joined parts: " .. parts)
end)

test("replay from the beginning: every quest of the picks, whatever the level, and no XP", function()
    local quests = {
        [1] = { l = 5, s = "B", v = 1, g = { 1 }, x = 400 }, [2] = { l = 12, s = "B", v = 2, g = { 1 }, x = 900 },
        [3] = { l = 38, s = "B", v = 3, g = { 1 }, x = 3000 }, [4] = { l = 41, s = "B", v = 4, g = { 1 }, x = 3300 },
    }
    withData(quests, {}, function()
        pick("P")
        local c = character({ faction = "Horde", raceToken = "Orc", classToken = "WARRIOR", level = 40, xp = 5000 })
        local view = D.Simulate(D.Journey(c), c)
        local on = {}
        for _, q in ipairs(view.used) do on[q.id] = true end
        truthy(on[3] and on[4] and not on[1] and not on[2], "normally the road holds what is near your level")
        eq(D.PickCounts(c)["P"].total, 2)
        local ok, err = pcall(function()
            D.SetReplay(true)
            eq(D.me.replay, true)
            eq(#Stub.trackingCalls, 1, "the game's low level quests setting is switched on, once")
            eq(Stub.trackingCalls[1][1], 2, "the right filter")
            eq(Stub.trackingCalls[1][2], true)
            view = D.Simulate(D.Journey(D.Character()), D.Character())
            eq(#view.used, 4, "all four quests are on the road")
            eq(view.used[1].id, 1, "lowest first")
            eq(view.used[4].id, 4)
            truthy(view.replay, "and the view says XP is not being tracked")
            eq(D.PickCounts(D.Character())["P"].total, 4, "the counts cover them all")
            D.SetReplay(false)
            eq(D.me.replay, nil)
            eq(#Stub.trackingCalls, 2, "switched off again, because Delphi was what switched it on")
            eq(Stub.trackingCalls[2][2], false)
            -- a player who already had the setting on keeps it on
            Stub.lowLevelHidden, Stub.trackingCalls = false, {}
            D.SetReplay(true)
            D.SetReplay(false)
            eq(#Stub.trackingCalls, 0, "their own setting is left alone both ways")
            -- and a game without the setting does not stop the replay
            Stub.noTracking = true
            D.SetReplay(true)
            eq(D.me.replay, true)
            eq(#Stub.trackingCalls, 0)
        end)
        D.me.replay, D.me.lowLevelByDelphi = nil, nil
        if not ok then error(err, 0) end
    end)
end)

test("professions: the next tier and where to learn it", function()
    -- Hand-made table in the shape of D.data.professions: a book for Expert Cooking (one seller per side), a trainer for
    -- Expert Tailoring, a quest for Artisan Fishing.
    local real = REAL.professions
    REAL.professions = {
        Cooking = { { t = "Journeyman", cap = 150, sk = 50, src = { { s = "H", h = "t", n = 3026, p = { 1456, 0.5, 0.5 } } } },
            { t = "Expert", cap = 225, sk = 125, src = { { s = "A", h = "b", n = 3955, p = { 1440, 0.5, 0.6 } }, { s = "H", h = "b", n = 12033, c = 10000, p = { 1443, 0.26, 0.7 } } } },
            { t = "Artisan", cap = 300, sk = 200, lv = 35, src = { { s = "B", h = "q", q = 6610, n = 8125, p = { 1446, 0.52, 0.28 } } } } },
        Tailoring = { { t = "Journeyman", cap = 150, sk = 50, lv = 10, src = {} }, { t = "Expert", cap = 225, sk = 125, lv = 20, src = { { s = "H", h = "t", n = 4576, p = { 1458, 0.7, 0.3 } } } } },
        Fishing = { { t = "Artisan", cap = 300, sk = 200, lv = 35, src = { { s = "B", h = "q", q = 6607, n = 12919, p = { 1445, 0.59, 0.6 } } } } },
    }
    local ok, err = pcall(function()
        character({ faction = "Horde", raceToken = "Orc", classToken = "WARRIOR", level = 32 })
        Stub.skills = { { name = "Professions", isHeader = true, rank = 0, maxRank = 0 },
            { name = "Cooking", skillID = 185, rank = 140, maxRank = 150 }, { name = "Tailoring", skillID = 197, rank = 90, maxRank = 150 },
            { name = "Fishing", skillID = 356, rank = 300, maxRank = 300 }, { name = "Swords", skillID = 43, rank = 160, maxRank = 160 } }
        local steps = D.ProfessionSteps()
        eq(#steps, 3, "the three professions, not the heading or the weapon skill")
        eq(steps[1].name, "Cooking")
        eq(steps[1].tier.t, "Expert", "150 is the cap, so Expert is next")
        truthy(steps[1].ready, "140 is past the 125 it needs")
        eq(steps[1].source.n, 12033, "the Horde's seller, not the Alliance's")
        eq(steps[2].name, "Fishing")
        eq(steps[2].tier, nil, "nothing above 300")
        eq(steps[3].tier.t, "Expert")
        truthy(not steps[3].ready, "Tailoring at 90 is not ready for Expert")
        local line = D.ProfessionLine(steps[1])
        truthy(line:find("Cooking (140 of 150): Expert can be learned now", 1, true), line)
        truthy(line:find("buy the book from", 1, true) and line:find("about 1 gold", 1, true), line)
        truthy(D.ProfessionLine(steps[3]):find("Expert opens at skill 125 and level 20", 1, true), D.ProfessionLine(steps[3]))
        truthy(D.ProfessionLine(steps[2]):find("nothing higher to learn", 1, true))
        eq(DelphiDB.seen.skills.Cooking.id, 185, "what the game said is kept, to check the table against")
        -- by itself Delphi says nothing unless the player opted in, and then once per tier
        Stub.chat = {}
        Stub.fire("SKILL_LINES_CHANGED")
        eq(#Stub.chat, 0, "silent until opted in")
        DelphiDB.professions = true
        Stub.fire("SKILL_LINES_CHANGED")
        eq(#Stub.chat, 1, "one line: Cooking is ready; Tailoring is not, Fishing is finished")
        Stub.fire("SKILL_LINES_CHANGED")
        eq(#Stub.chat, 1, "and not again for the same tier")
        Stub.skills[3].rank = 130
        Stub.player.level = 19
        Stub.fire("SKILL_LINES_CHANGED")
        eq(#Stub.chat, 1, "Tailoring has the skill but not the level")
        Stub.player.level = 20
        Stub.fire("SKILL_LINES_CHANGED")
        eq(#Stub.chat, 2, "now it is said")
        Stub.chat = {}
        SlashCmdList["DELPHI"]("professions")
        eq(#Stub.chat, 0, "the lines wait a moment for the trainers' names to arrive")
        Stub.flush()
        eq(#Stub.chat, 3, "asked outright, every profession gets a line")
        eq(#Stub.requestLog, 0, "none of it asked the server about a quest")
    end)
    REAL.professions = real
    DelphiDB.professions, D.me.toldTier = nil, nil
    if not ok then error(err, 0) end
    truthy(real and real.Cooking and real.Cooking[2].t == "Expert", "the real data carries the table")
    local books = 0
    for _, source in ipairs(real.Cooking[2].src) do if source.h == "b" then books = books + 1 end end
    eq(books, 2, "Expert Cooking is a book with one seller on each side")
end)

test("profession quests are on the road of a character who has the profession", function()
    -- A recipe that comes from a quest belongs on the journey.
    local quests = {
        [1] = { l = 20, s = "B", v = 1, rp = "Cooking" },                       -- the profession's own quest
        [2] = { l = 20, s = "B", v = 2, rr = "Cooking" },                       -- a quest that hands out one of its recipes
        [3] = { l = 20, s = "B", v = 3, c = 1, o = 1 }, [4] = { l = 20, s = "B", v = 4, c = 1, o = 2, rr = "Cooking" },   -- a recipe at the end of a chain
        [5] = { l = 20, s = "B", v = 5, rp = "Tailoring" },                     -- another profession's
        [6] = { l = 20, s = "B", v = 6, rp = "Cooking", ro = true },            -- a repeatable hand-in
    }
    withData(quests, { [1] = { k = { 2 }, sd = "B", rr = { "Cooking" } } }, function()
        pick()
        local c = character({ faction = "Horde", raceToken = "Orc", classToken = "WARRIOR", level = 20 })
        local ids = journeyIds(c)
        truthy(not ids[1] and not ids[2] and not ids[4], "without the profession, none of them")
        Stub.skills = { { name = "Cooking", skillID = 185, rank = 100, maxRank = 150 } }
        ids = journeyIds(D.Character())
        truthy(ids[1] and ids[2], "with it: the profession's quest and the quest that gives a recipe")
        truthy(ids[3] and ids[4], "and the whole chain that ends in a recipe, since the game will not offer the last step alone")
        truthy(not ids[5], "not another profession's")
        truthy(not ids[6], "not a repeatable hand-in")
        eq(ids[1].tag, "Cooking", "and each says which profession it serves")
        eq(ids[2].tag, "Cooking")
    end)
    local n = 0
    for _, q in pairs(REAL.quests) do if q.rr then n = n + 1 end end
    truthy(n >= 50, "the real data marks quests that reward a recipe: " .. n)
end)

test("the profession panel: groups, known recipes, and what a click does", function()
    local realProf, realRec, realNpcs = REAL.professions, REAL.recipes, REAL.npcs
    REAL.professions = { Cooking = { { t = "Journeyman", cap = 150, sk = 50, src = { { s = "H", h = "t", n = 700, p = { 1429, 0.4, 0.4 } } } },
        { t = "Expert", cap = 225, sk = 125, src = { { s = "H", h = "b", n = 900, c = 10000, p = { 1429, 0.6, 0.6 } } } } } }
    REAL.recipes = { Cooking = {
        { i = 101, sk = 40, t = { 700 } }, { i = 102, sk = 90, c = 500, t = { 700 } }, { i = 103, sk = 140, t = { 700 } }, { i = 104, sk = 60, t = { 701 } },
        { it = 201, v = { 900 }, c = 2500 }, { it = 202, v = { 900, 901 } }, { it = 203, v = { 901 } }, { it = 204, q = { 62 } },
    } }
    REAL.npcs = { [700] = { 1429, 0.4, 0.4, "H", 0 }, [701] = { 1429, 0.1, 0.1, "A", 0 }, [900] = { 1429, 0.6, 0.6, "B", 0 }, [901] = { 1429, 0.9, 0.9, "A", 0 } }
    local ok, err = pcall(function()
        character({ faction = "Horde", raceToken = "Orc", classToken = "WARRIOR", level = 30, map = 1429, x = 0.5, y = 0.5 })
        Stub.skills = { { name = "Cooking", skillID = 185, rank = 100, maxRank = 150 } }
        Stub.learned[101] = true                                  -- the game says this one is known
        Stub.spellNames[102], Stub.itemNames[201] = "Crab Cake", "Recipe: Fish Stew"
        Stub.tooltips["item:201"] = { lines = { { leftText = "Recipe: Fish Stew" }, { leftText = "Requires Level 20" }, { leftText = "Spotted Fish (4)" },
            { leftText = "Requires Cooking (175)" } } }
        DelphiDB.profOpen = nil
        local rows = D.UI.ProfessionRows()
        eq(#rows, 1, "closed, a profession is one line")
        eq(rows[1].rank, 100)
        eq(rows[1].max, 150)
        DelphiDB.profOpen = { Cooking = true, ["Cooking:later"] = true, ["Cooking:sold"] = true, ["Cooking:known"] = true }
        rows = D.UI.ProfessionRows()
        local groups, by = {}, {}
        for _, row in ipairs(rows) do
            if row.kind == "group" then groups[row.key] = row.n end
            if row.kind == "recipe" then by[row.recipe.i or row.recipe.it] = row end
        end
        eq(rows[2].kind, "tier", "under the heading: the next tier")
        eq(rows[2].step.tier.t, "Expert")
        eq(groups["Cooking:now"], 2, "skill 90 and skill 60 can be trained at rank 100")
        eq(groups["Cooking:later"], 1, "skill 140 cannot yet")
        eq(groups["Cooking:known"], 1, "the one the game says is known")
        eq(groups["Cooking:sold"], 2, "two recipes this side can buy; the Alliance-only seller's is left out")
        eq(groups["Cooking:quest"], 1)
        eq(by[101].group, "known")
        eq(by[203], nil)
        -- the window, with the panel drawn
        D.UI.Open()
        truthy(D.UI.professions, "the panel is built with the window")
        D.UI.RefreshProfessions()
        -- click a recipe the seller has
        Stub.chat = {}
        D.UI.SelectRecipe(by[201])
        eq(D.UI.MarkedQuest().id, "recipe:201", "the seller is marked")
        eq(D.UI.MarkedQuest().title, "Recipe: Fish Stew", "and the mark on the map carries the recipe's own name")
        eq(D.UI.RecipeItemState(201).skill, 175, "the skill it needs is read from its own line, not from a reagent count")
        eq(D.UI.MarkedQuest().pos[2], 0.6)
        eq(D.UI.SelectedSeller(), 900, "and their other recipes are lit")
        Stub.flush()
        local line = Stub.chat[#Stub.chat]
        truthy(line:find("Recipe: Fish Stew", 1, true) and line:find("sells it.", 1, true), line)
        truthy(not line:find("silver", 1, true) and not line:find("gold", 1, true), "no price in the line; the tooltip has it: " .. line)
        truthy(line:find("1 more on your list come from the same place", 1, true), line)
        D.UI.SelectRecipe(by[201])
        eq(D.UI.MarkedQuest(), nil, "clicking it again clears the mark")
        eq(D.UI.SelectedSeller(), nil)
        -- a trainer recipe goes to the trainer this side can use; one seen only at the other side's trainer falls back to a trainer of the profession
        D.UI.SelectRecipe(by[102])
        eq(D.UI.MarkedQuest().npc, 700)
        Stub.flush()
        truthy(Stub.chat[#Stub.chat]:find("Crab Cake", 1, true) and Stub.chat[#Stub.chat]:find("teaches it", 1, true), Stub.chat[#Stub.chat])
        D.UI.SelectRecipe(by[104])
        eq(D.UI.MarkedQuest().npc, 700, "the Horde trainer, not the Alliance one who was seen teaching it")
        Stub.flush()
        truthy(Stub.chat[#Stub.chat]:find("should teach it", 1, true), "and the line does not claim more than is known: " .. Stub.chat[#Stub.chat])
        -- a recipe from a quest marks the quest
        D.UI.SelectRecipe(by[204])
        eq(D.UI.MarkedQuest().id, 62)
        D.UI.ClearMark()
        -- what the game says about a recipe is kept, since some answers only come while the profession's window is open
        Stub.learned[102] = true
        eq(D.RecipeKnown(102), true)
        Stub.learned[102] = nil
        eq(D.RecipeKnown(102), true, "remembered for this character")
        eq(D.RecipeKnown(103), false)
        Stub.fire("NEW_RECIPE_LEARNED", 103)
        eq(D.RecipeKnown(103), true)
        Stub.recipeInfo = false
        Stub.spellbook[140] = true
        eq(D.RecipeKnown(140), true, "the spell book is asked when the trade skill call says nothing")
        eq(#Stub.itemAsks, 2, "the two items the client did not hold were asked for, once each, however often the panel was drawn")
        -- the game says an item has loaded: its name is kept, and nothing is asked again
        Stub.itemNames[202] = "Recipe: Late Arrival"
        D.UI.RefreshProfessions()
        eq(#Stub.itemAsks, 2, "a redraw alone asks for nothing")
        Stub.fire("ITEM_DATA_LOAD_RESULT", 202, true)
        Stub.flush()
        eq(#Stub.itemAsks, 2, "nor does its arrival")
        Stub.chat = {}
        D.UI.SelectRecipe(by[202])
        Stub.flush()
        truthy(Stub.chat[#Stub.chat]:find("Recipe: Late Arrival", 1, true), "and the name that arrived is the one used: " .. tostring(Stub.chat[#Stub.chat]))
        D.UI.ClearMark()
    end)
    REAL.professions, REAL.recipes, REAL.npcs = realProf, realRec, realNpcs
    DelphiDB.profOpen, DelphiDB.known = nil, nil
    if not ok then error(err, 0) end
    truthy(realRec and realRec.Cooking and #realRec.Cooking > 20, "the real data carries recipes")
    for name, list in pairs(realRec) do
        for _, recipe in ipairs(list) do
            truthy(recipe.i or recipe.it, name .. ": a recipe has a spell or an item")
            for _, id in ipairs(recipe.t or recipe.v or {}) do truthy(realNpcs[id], name .. ": trainer or seller " .. id .. " is placed") end
            for _, id in ipairs(recipe.q or {}) do truthy(REAL.quests[id], name .. ": quest " .. id .. " is shipped") end
        end
    end
end)

test("Odysseys: picks saved under a name, loaded, reset, cleared and deleted", function()
    DelphiDB.odysseys, D.me.odyssey = nil, nil
    local ok, err = pcall(function()
        pick("Mystery", "Titans")
        local names, current = D.Odysseys()
        eq(#names, 0)
        eq(current, nil)
        eq(D.OdysseyChanged(), false, "nothing saved, so nothing has changed")
        eq(D.OdysseySave("   "), false, "a name is needed")
        truthy(D.OdysseySave("  The Long Way  "), "saved, with the spaces round the name trimmed")
        names, current = D.Odysseys()
        eq(names[1], "The Long Way")
        eq(current, "The Long Way")
        eq(D.OdysseyChanged(), false)
        -- the saved Odyssey is a copy: ticking more does not change it
        D.me.picks["Undead & plague"] = true
        eq(D.OdysseyChanged(), true, "the picks have moved on from what was saved")
        eq(DelphiDB.odysseys["The Long Way"].picks["Undead & plague"], nil)
        eq(D.OdysseyReset(), "The Long Way", "back to it as saved")
        eq(D.me.picks["Undead & plague"], nil)
        truthy(D.me.picks.Mystery and D.me.picks.Titans)
        -- a second one, then switching between them by name, however it is typed
        pick("Undead & plague")
        D.OdysseySave("Plague Road")
        eq(#(D.Odysseys()), 2)
        eq(D.OdysseyLoad("the long way"), "The Long Way", "found without regard to capitals")
        truthy(D.me.picks.Mystery and not D.me.picks["Undead & plague"])
        eq(D.OdysseyLoad("no such"), nil)
        truthy(D.me.picks.Mystery, "a name that is not there changes nothing")
        -- clearing unticks everything and lets go of the name; what is saved stays
        D.ClearPicks()
        eq(next(D.me.picks), nil)
        eq(select(2, D.Odysseys()), nil)
        truthy(DelphiDB.odysseys["The Long Way"] and DelphiDB.odysseys["Plague Road"], "saved Odysseys are untouched by a clear")
        -- deleting the one in use leaves the picks as they are
        D.OdysseyLoad("Plague Road")
        eq(D.OdysseyDelete("plague road"), "Plague Road")
        truthy(D.me.picks["Undead & plague"], "the picks stay")
        eq(select(2, D.Odysseys()), nil, "but they are no longer a named Odyssey")
        eq(#(D.Odysseys()), 1)
        -- the same by typing, with the name's capitals kept
        Stub.chat = {}
        SlashCmdList["DELPHI"]("odyssey save Second Wind")
        truthy(DelphiDB.odysseys["Second Wind"], "saved under the name as typed")
        SlashCmdList["DELPHI"]("odyssey load THE LONG WAY")
        eq(D.me.odyssey, "The Long Way")
        SlashCmdList["DELPHI"]("odyssey")
        local listed = table.concat(Stub.chat, "\n")
        truthy(listed:find("Second Wind", 1, true) and listed:find("The Long Way  (yours now)", 1, true), listed)
        SlashCmdList["DELPHI"]("odyssey clear")
        eq(next(D.me.picks), nil)
        -- the window, with the bar and its menu's owner in place
        D.UI.Open()
        D.OdysseySave("Shown")
        D.UI.Update()                                             -- the bar is drawn with the name without error
    end)
    DelphiDB.odysseys, D.me.odyssey = nil, nil
    if not ok then error(err, 0) end
end)

test("the welcome comes up once, by itself, the first time Delphi is seen", function()
    DelphiDB.welcomed, DelphiDB.opened = nil, nil
    if DelphiFrame then DelphiFrame:Hide() end
    if DelphiWelcome then DelphiWelcome:Hide() end
    Stub.fire("PLAYER_LOGIN")
    truthy(not (DelphiWelcome and DelphiWelcome:IsShown()), "not at the very moment of logging in")
    Stub.flush()
    truthy(DelphiFrame and DelphiFrame:IsShown(), "the window opens")
    truthy(DelphiWelcome and DelphiWelcome:IsShown(), "with the welcome over it")
    eq(DelphiWelcome._parent, DelphiFrame, "it belongs to the window, so it goes when the window goes")
    eq(DelphiDB.welcomed, true, "and it counts as seen")
    eq(#D.UI.welcome.steps, 4, "four things to know")
    -- "Begin" puts it away
    D.UI.welcome.begin._scripts.OnClick(D.UI.welcome.begin)
    truthy(not DelphiWelcome:IsShown(), "Begin closes it")
    truthy(DelphiFrame:IsShown(), "and leaves the window")
    -- the next time the game is started it does not come back, and the window does not open by itself either
    DelphiFrame:Hide()
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    truthy(not DelphiWelcome:IsShown(), "seen once: not shown again")
    truthy(not DelphiFrame:IsShown(), "and the window stays shut until asked for")
    -- but it can be asked for
    SlashCmdList["DELPHI"]("welcome")
    truthy(DelphiFrame:IsShown() and DelphiWelcome:IsShown(), "/delphi welcome brings it back")
    DelphiWelcome:Hide()
    DelphiFrame:Hide()
    -- the welcome points at the options: its button opens the game's Options at Delphi's page and steps out of the way
    SlashCmdList["DELPHI"]("welcome")
    Stub.optionsOpened = {}
    D.UI.welcome.options._scripts.OnClick(D.UI.welcome.options)
    eq(#Stub.optionsOpened, 1, "the game's Options are opened")
    eq(Stub.optionsOpened[1], 4242, "at Delphi's own page")
    truthy(not DelphiWelcome:IsShown(), "and the welcome, which is drawn above them, goes")
    -- not in the middle of a fight: the game would refuse, so it is not tried, and the welcome stays
    SlashCmdList["DELPHI"]("welcome")
    Stub.combat = true
    Stub.chat = {}
    D.UI.welcome.options._scripts.OnClick(D.UI.welcome.options)
    eq(#Stub.optionsOpened, 1, "not opened while fighting")
    truthy(DelphiWelcome:IsShown(), "the welcome stays")
    truthy(Stub.chat[#Stub.chat]:find("middle of a fight", 1, true), "and it says why")
    Stub.combat = false
    SlashCmdList["DELPHI"]("options")
    eq(#Stub.optionsOpened, 2, "/delphi options opens them too")
    DelphiWelcome:Hide()
    DelphiFrame:Hide()
    -- someone who had Delphi before the welcome existed sees it once too
    DelphiDB.welcomed, DelphiDB.opened = nil, true
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    truthy(DelphiWelcome:IsShown(), "shown once to a player from before it existed")
    DelphiWelcome:Hide()
    DelphiFrame:Hide()
end)

test("professions are recognised by what the game says they are, not by an English name", function()
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    -- a German client: the skill list names Cooking in German, and gives it a line of its own under the usual one
    Stub.skills = { { name = "Berufe", isHeader = true }, { name = "Kochkunst", skillID = 2939, parentSkillLineID = 185, rank = 183, maxRank = 225 },
        { name = "Stäbe", skillID = 136, parentSkillLineID = 0, rank = 37, maxRank = 160 } }
    -- with nothing to go on but the name, it is not found
    truthy(not D.Skills().Cooking, "by name alone a German Cooking is not recognised")
    eq(#D.ProfessionSteps(), 0)
    -- the game's own list of professions says which skill line Cooking is: here, the parent line
    D.ForgetProfessionIds()
    Stub.professionLine[Enum.Profession.Cooking] = 185
    local cooking = D.Skills().Cooking
    truthy(cooking, "recognised by the skill line the game gives for Cooking")
    eq(cooking.by, "id")
    eq(cooking.shown, "Kochkunst", "and shown under the game's name for it")
    eq(cooking.rank, 183)
    truthy(D.Skills()["Stäbe"] and not D.Skills()["Kochkunst"], "other skill lines keep the game's name; Cooking is listed once")
    local steps = D.ProfessionSteps()
    eq(#steps, 1)
    eq(steps[1].name, "Cooking", "the data's name is the key")
    truthy(D.ProfessionLine(steps[1]):find("Kochkunst (183 of 225)", 1, true), "the line says it in the player's language: " .. D.ProfessionLine(steps[1]))
    local rows = D.UI.ProfessionRows()
    eq(rows[1].key, "Cooking")
    eq(rows[1].name, "Kochkunst", "and so does the panel's heading")
    eq(DelphiDB.seen.skills.Cooking.by, "id", "how it was recognised is kept, to be checked against the game")
    -- or the line's own id
    D.ForgetProfessionIds()
    Stub.professionLine[Enum.Profession.Cooking] = 2939
    eq((D.Skills().Cooking or {}).by, "id", "the skill line's own id matches too")
    -- failing that list, a recipe of the profession says which profession it belongs to
    D.ForgetProfessionIds()
    Stub.professionLine = {}
    local spell
    for _, recipe in ipairs(D.data.recipes.Cooking) do if recipe.i then spell = recipe.i break end end
    truthy(spell, "the data has a Cooking recipe taught as a spell")
    Stub.recipeProfession[spell] = { professionID = 2939, parentProfessionID = 185 }
    eq((D.Skills().Cooking or {}).by, "recipe", "recognised through one of its recipes")
    -- First Aid is spelt differently in the game's list
    D.ForgetProfessionIds()
    Stub.skills = { { name = "Erste Hilfe", skillID = 2941, parentSkillLineID = 129, rank = 150, maxRank = 225 } }
    Stub.professionLine[Enum.Profession.FirstAid] = 129
    eq((D.Skills()["First Aid"] or {}).shown, "Erste Hilfe")
    -- an English client with a game that answers neither question still works, by name
    D.ForgetProfessionIds()
    Stub.professionLine, Stub.recipeProfession = {}, {}
    Stub.skills = { { name = "Cooking", skillID = 2939, rank = 10, maxRank = 75 } }
    eq((D.Skills().Cooking or {}).by, "name")
    eq(#D.ProfessionSteps(), 1)
end)

test("what the logic goes by stays English; what is shown is the game's or the translation's", function()
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    -- a quest's kind and a profession's name are compared inside the addon, so they are never translated there
    eq(D.LabelShown("Class"), "Class")
    D.AddLocale("enUS", { ["Class"] = "Klasse" })
    eq(D.LabelShown("Class"), "Class", "the shown word was looked up when the file loaded, like every other")
    rawset(D.L, "Class", nil)
    eq(D.LabelShown(nil), nil)
    eq(D.LabelShown("Something else"), "Something else")
    -- a profession on a journey step goes by the game's name for it
    Stub.skills = { { name = "Kochkunst", skillID = 2939, parentSkillLineID = 185, rank = 183, maxRank = 225 } }
    Stub.professionLine[Enum.Profession.Cooking] = 185
    eq(D.LabelShown("Cooking"), "Kochkunst")
    -- the character's race and class are shown in the game's words, and matched by its tokens
    Stub.player.raceToken, Stub.player.classToken = "Scourge", "WARLOCK"
    Stub.names = { Scourge = "Untoter", WARLOCK = "Hexenmeister" }
    local c = D.Character()
    eq(c.race, "Undead", "the data's name, from the token")
    eq(c.class, "Warlock")
    eq(c.raceShown, "Untoter", "the game's name, for showing")
    eq(c.classShown, "Hexenmeister")
end)

test("Delphi's own words go through a table that gives the English back when there is no translation", function()
    eq(D.locale, "enUS")
    eq(D.L["A line nobody has translated"], "A line nobody has translated")
    D.AddLocale("deDE", { ["Begin"] = "Los" })
    eq(D.L["Begin"], "Begin", "a translation for another language is not taken")
    D.AddLocale("enUS", { ["A line nobody has translated"] = "Now somebody has", ["Empty"] = "" })
    eq(D.L["A line nobody has translated"], "Now somebody has", "one for the game's own language is")
    eq(D.L["Empty"], "Empty", "an empty translation counts as none")
    rawset(D.L, "A line nobody has translated", nil)
end)

test("a window opened from the game's Options stays when the Options close", function()
    local function listed()
        local n = 0
        for _, name in ipairs(UISpecialFrames) do if name == "DelphiFrame" then n = n + 1 end end
        return n
    end
    SlashCmdList["DELPHI"]("")
    truthy(DelphiFrame:IsShown(), "open")
    eq(listed(), 1, "Escape closes it: on the game's list once")
    -- the Options close: they announce it and then sweep every open window away, as if Escape had been pressed
    local swept = Stub.closeOptions()
    truthy(DelphiFrame:IsShown(), "the window is still there")
    truthy(swept, "and the sweep found something to close all the same, so the game does not go on to open its menu")
    truthy(DelphiEscapeStandIn and not DelphiEscapeStandIn:IsShown(), "what it closed was a stand-in with nothing in it")
    -- by the next frame Escape closes it again
    Stub.flush()
    eq(listed(), 1, "back on the list, once")
    truthy(Stub.escapeSweep(), "Escape finds it")
    truthy(not DelphiFrame:IsShown(), "and closes it")
    -- with the window shut, the Options closing is none of Delphi's business: the game opens its menu as it always does
    truthy(not Stub.closeOptions(), "nothing of ours claims the Escape")
    Stub.flush()
    eq(listed(), 1, "still on the list, once")
    truthy(not DelphiFrame:IsShown(), "and it does not come up by itself")
    -- should the putting-back never run (an error elsewhere in that frame), showing the window puts it back
    SlashCmdList["DELPHI"]("")
    _G.EventRegistry:TriggerEvent("SettingsPanel.OnHide")
    eq(listed(), 0, "off the list for the moment of the sweep")
    Stub.timers = {}
    DelphiFrame:Hide()
    SlashCmdList["DELPHI"]("")
    eq(listed(), 1, "opening it again puts it back")
    Stub.flush()
    eq(listed(), 1, "never twice")
    truthy(not DelphiEscapeStandIn:IsShown(), "and the stand-in is put away")
    -- an ordinary Escape, later, closes the window and nothing else is in its way
    truthy(Stub.escapeSweep(), "Escape closes the window")
    truthy(not DelphiFrame:IsShown(), "closed")
    truthy(not Stub.escapeSweep(), "and the next Escape is the game's own")
end)

test("class quests: the other side's run is not offered, even its steps of unknown side", function()
    local quests = {
        [1] = { l = 10, s = "A", v = 1, c = 1, o = 1, rc = "Warrior", rt = "core" },
        [2] = { l = 10, s = "U", v = 2, c = 1, o = 2, rc = "Warrior", rt = "core" },
        [3] = { l = 10, s = "U", v = 3, rc = "Warrior", rt = "core" },
    }
    withData(quests, { [1] = { sd = "A" } }, function()
        pick()
        local ids = journeyIds(character({ faction = "Horde", raceToken = "Orc", classToken = "WARRIOR" }))
        truthy(not ids[1] and not ids[2], "an Alliance run")
        truthy(ids[3], "a quest on its own, side unknown, is still offered at its level")
        DelphiDB.countUnknownSide = false
        truthy(not journeyIds(D.Character())[3], "unless unknown-side quests are switched off")
    end)
end)

test("a story of unknown side that is a copy of one you finished is not offered", function()
    local quests = {
        [1] = { l = 10, s = "H", v = 1, g = { 1 } }, [2] = { l = 10, s = "U", v = 1, g = { 1 } },
        [3] = { l = 30, s = "U", v = 1, g = { 1 } }, [4] = { l = 10, s = "U", v = 2, g = { 1 } },
    }
    withData(quests, {}, function()
        D.me.picks = { P = true }
        Stub.completed[1] = true
        local ids = journeyIds(character({ faction = "Horde", raceToken = "Orc" }))
        truthy(not ids[2], "same name, same level, side unknown: the other side's copy")
        truthy(ids[3], "same name twenty levels on is a different quest")
        truthy(ids[4], "another name is another quest")
    end)
end)

---------------------------------------------------------------------------------------------------------------
-- The route, on small hand-made data where the right answer is known
---------------------------------------------------------------------------------------------------------------
local function tiny(quests)
    D.data = { need = REAL.need, questRule = REAL.questRule, killRule = REAL.killRule, maps = { [1] = { 0, 0, 0 }, [2] = { 0, 1000, 0 }, [3] = { 1, 0, 0 } },
        starts = { ["Human|Alliance"] = 1 }, quests = {}, chains = {}, moods = {}, topics = {}, keys = {} }
    local items = {}
    for i, q in ipairs(quests) do
        items[i] = { id = q.id or i, lv = q.lv, min = q.min, xp = q.xp or 0, kxp = q.kxp or 0, map = q.map or 1, chain = q.chain, series = q.series, order = q.order or 0,
            kind = q.kind }
    end
    return items
end
local function simulate(items, level, xp)
    Stub.player.level, Stub.player.xp, Stub.player.map = level or 1, xp or 0, 1
    local view = D.Simulate(items, D.Character())
    D.data = REAL
    return view
end

test("route: quests that pay exactly a level's worth fill it", function()
    local view = simulate(tiny({ { lv = 1, min = 1, xp = 250 }, { lv = 1, min = 1, xp = 150 } }))
    eq(view.reached, 2)
    eq(view.pct[1], 1)
    eq(view.counts[1], 2)
    eq(#view.used, 2)
    eq(view.complete, false, "it stops at 2, so the journey is not complete")
    eq(view.dry[1], 2, "level 2 onward runs dry")
end)

test("route: XP already earned this level counts", function()
    local view = simulate(tiny({ { lv = 1, min = 1, xp = 100 } }), 1, 300)
    eq(view.reached, 2)
end)

test("route: a quest far below you pays the reduced share", function()
    -- level 20 needs 23,200. A level 13 quest is 7 levels under: it pays 61%.
    local view = simulate(tiny({ { lv = 13, min = 10, xp = 10000, chain = 1, order = 1 }, { lv = 20, min = 18, xp = 1, chain = 1, order = 2 } }), 20)
    local expected = (10000 * REAL.questRule[8] + 1) / REAL.need[20]
    truthy(math.abs(view.pct[20] - expected) < 1e-9, "share of level 20 covered")
    eq(REAL.questRule[8], 0.61)
end)

test("route: kills pay by their own over-level rule", function()
    local view = simulate(tiny({ { lv = 19, min = 15, xp = 0, kxp = 1000 } }), 20)
    truthy(math.abs(view.pct[20] - 1000 * REAL.killRule[2] / REAL.need[20]) < 1e-9, "one level over a kill")
end)

test("route: a chain's steps wait for the step before", function()
    local view = simulate(tiny({ { id = 2, lv = 1, min = 1, xp = 10, chain = 9, order = 2 }, { id = 1, lv = 3, min = 1, xp = 10, chain = 9, order = 1 } }))
    eq(view.used[1].id, 1, "the first step is done first even though it is higher level")
    eq(view.used[2].id, 2)
end)

test("route: lowest-level quests in an area go first", function()
    local view = simulate(tiny({ { id = 1, lv = 3, min = 1, xp = 1 }, { id = 2, lv = 1, min = 1, xp = 1 }, { id = 3, lv = 2, min = 1, xp = 1 } }))
    eq(view.used[1].id, 2)
    eq(view.used[2].id, 3)
    eq(view.used[3].id, 1)
end)

test("route: nothing is taken below its minimum level or far above yours", function()
    local view = simulate(tiny({ { id = 1, lv = 5, min = 4, xp = 5000 }, { id = 2, lv = 1, min = 1, xp = 400 } }))
    eq(view.used[1].id, 2)
    eq(view.used[1].at, 1)
    eq(view.dry[1], 2, "at level 2 the level 5 quest is too far above: a dry level")
    eq(view.dry[2], 3, "at level 3 it is in reach but needs level 4: still dry")
    eq(view.used[2].id, 1)
    eq(view.used[2].at, 4, "taken at 4, the first level that may")
end)

test("route: a mid-level character still gets a story's early steps, in order", function()
    -- Found by these tests: the early steps used to be dropped as grey while the later ones stayed, as if the game would
    -- offer step 3 to someone who never did step 1.
    local view = simulate(tiny({ { id = 1, lv = 12, min = 10, xp = 10, chain = 7, order = 1 }, { id = 2, lv = 14, min = 10, xp = 10, chain = 7, order = 2 },
        { id = 3, lv = 28, min = 25, xp = 10, chain = 7, order = 3 } }), 30)
    eq(#view.used, 3)
    eq(view.used[1].id, 1)
    eq(view.used[3].id, 3)
end)

test("route: a story wholly outgrown is left out", function()
    local view = simulate(tiny({ { id = 1, lv = 12, min = 10, xp = 10, chain = 7, order = 1 }, { id = 2, lv = 14, min = 10, xp = 10, chain = 7, order = 2 } }), 30)
    eq(#view.used, 0)
    eq(view.spare, 0)
end)

test("route: a mount quest stays however low; class quests keep their own order", function()
    local view = simulate(tiny({ { id = 1, lv = 40, min = 40, xp = 10, kind = "Mount" } }), 58)
    eq(#view.used, 1, "a mount quest 18 levels under you is still wanted")
    view = simulate(tiny({ { id = 2, lv = 22, min = 10, xp = 10, kind = "Class", series = -5, order = 2, map = 2 },
        { id = 1, lv = 24, min = 10, xp = 10, kind = "Class", series = -5, order = 1 } }), 30)
    eq(#view.used, 2)
    eq(view.used[1].id, 1, "step 1 first, though step 2 is lower level and elsewhere")
end)

test("route: a class quest is kept for 10 levels, then let go", function()
    -- A class quest still undone 10 levels on is almost always another race's copy of one done under a different name
    -- (first in-game run: one race's copy shown to a character of another race who had done their own).
    local view = simulate(tiny({ { id = 1, lv = 4, min = 1, xp = 10, kind = "Class" }, { id = 2, lv = 23, min = 20, xp = 10, kind = "Class" },
        { id = 3, lv = 12, min = 10, xp = 10, kind = "Class", series = -9, order = 1 }, { id = 4, lv = 30, min = 28, xp = 10, kind = "Class", series = -9, order = 2 } }), 32)
    local on = {}
    for _, q in ipairs(view.used) do on[q.id] = true end
    truthy(not on[1], "28 levels under: let go")
    truthy(on[2], "9 levels under: kept")
    truthy(on[3] and on[4], "an early step of a run that is still in reach: kept")
end)

test("route: a class quest whose side is not on record gets no grace", function()
    local items = tiny({ { id = 1, lv = 24, min = 1, xp = 10, kind = "Class" }, { id = 2, lv = 24, min = 1, xp = 10, kind = "Class" },
        { id = 3, lv = 28, min = 20, xp = 10, kind = "Class" }, { id = 4, lv = 20, min = 20, xp = 10, kind = "Mount" } })
    items[2].unsure, items[3].unsure, items[4].unsure = true, true, true
    local view = simulate(items, 32)
    local on = {}
    for _, q in ipairs(view.used) do on[q.id] = true end
    truthy(on[1], "known to be yours, 8 levels under: kept")
    truthy(not on[2], "side unknown, 8 levels under: let go")
    truthy(on[3], "side unknown but within 5 levels: kept")
    truthy(not on[4], "even a mount quest, if its side is unknown and it is far below")
end)

test("route: two equally good areas are settled by map id, not by chance", function()
    Stub.player.level, Stub.player.xp, Stub.player.map = 1, 0, 0
    local items = tiny({ { id = 1, lv = 1, min = 1, xp = 1, map = 3 }, { id = 2, lv = 1, min = 1, xp = 1, map = 2 } })
    local view = D.Simulate(items, D.Character())
    D.data = REAL
    eq(view.legs[1].map, 2, "no known position, same score: the lower map id")
end)

test("route: a one-off quest you have outgrown is let go, a story is not", function()
    local view = simulate(tiny({ { id = 1, lv = 10, min = 8, xp = 50 }, { id = 2, lv = 10, min = 8, xp = 50, chain = 4, order = 1 }, { id = 3, lv = 18, min = 15, xp = 50, chain = 4, order = 2 } }), 16)
    local done = {}
    for _, q in ipairs(view.used) do done[q.id] = true end
    truthy(not done[1], "the one-off level 10 quest is dropped at level 16")
    truthy(done[2] and done[3], "the story is kept whole")
end)

test("route: stays in an area while it has quests, then goes to the nearer one", function()
    local view = simulate(tiny({ { id = 1, lv = 1, min = 1, xp = 1, map = 1 }, { id = 2, lv = 2, min = 1, xp = 1, map = 1 }, { id = 3, lv = 1, min = 1, xp = 1, map = 2 },
        { id = 4, lv = 1, min = 1, xp = 1, map = 3 } }))
    eq(view.legs[1].map, 1)
    eq(view.legs[1].n, 2)
    eq(view.legs[2].map, 2, "same continent before crossing the sea")
end)

test("route: the log's size limits one stop's batch", function()
    Stub.logSize = 2
    local view = simulate(tiny({ { id = 1, lv = 1, min = 1, xp = 1 }, { id = 2, lv = 1, min = 1, xp = 1 }, { id = 3, lv = 1, min = 1, xp = 1 } }))
    eq(#view.used, 3, "all three are still done, two at a time")
    eq(view.legs[1].n, 3)
end)

test("route: a character already at 60 has a complete journey", function()
    local view = simulate(tiny({ { lv = 60, min = 58, xp = 100 } }), 60)
    eq(view.complete, true)
    eq(view.reached, 60)
end)

test("ranges read as ranges", function()
    eq(D.Ranges({ 1, 2, 3, 7, 9, 10 }), "1-3, 7, 9-10")
    eq(D.Ranges({}), "")
    eq(D.Ranges({ 5 }), "5")
end)

---------------------------------------------------------------------------------------------------------------
-- The route on the real data: properties that must always hold
---------------------------------------------------------------------------------------------------------------
local function invariants(label, c)
    local view = D.Simulate(D.Journey(c), c)
    local sum = 0
    for level = 1, 59 do
        truthy(view.pct[level] >= 0 and view.pct[level] <= 1, label .. ": share at " .. level)
        sum = sum + view.counts[level]
    end
    eq(sum, #view.used, label .. ": quests counted on the bar")
    local lastTurn = 0
    for _, q in ipairs(view.used) do
        truthy(q.at >= c.level and q.at <= 60, label .. ": quest " .. q.id .. " done within the journey")
        truthy(q.min <= q.at, label .. ": quest " .. q.id .. " not before its minimum level")
        truthy(q.lv <= q.at + 2, label .. ": quest " .. q.id .. " not far above the character")
        truthy(q.turn > lastTurn, label .. ": order of play is strict")
        lastTurn = q.turn
        if q.prev then truthy(q.prev.at ~= nil and q.prev.turn < q.turn, label .. ": quest " .. q.id .. " after its previous step") end
    end
    eq(view.complete, view.reached >= 60 and #view.dry == 0, label .. ": complete means 60 with no dry level")
    return view
end

test("route on real data: properties hold for several characters", function()
    for _, who in ipairs({ { "Alliance", "Human", "WARRIOR", 1 }, { "Horde", "Orc", "WARRIOR", 1 }, { "Alliance", "NightElf", "DRUID", 1 }, { "Horde", "Tauren", "SHAMAN", 25 },
        { "Horde", "Skyborne", "HUNTER", 1 }, { "Alliance", "Dwarf", "PALADIN", 42 } }) do
        local c = character({ faction = who[1], raceToken = who[2], classToken = who[3], level = who[4], map = 0 })
        allPicks()
        local all = invariants(table.concat(who, " ") .. ", every pick", c)
        truthy(#all.used > 300, "a full journey has hundreds of quests")
        pick("Mystery", "Undead & plague")
        invariants(table.concat(who, " ") .. ", two picks", c)
    end
end)

test("route on real data: the same inputs give the same route", function()
    allPicks()
    local c = character({ map = 0 })
    local a, b = D.Simulate(D.Journey(c), c), D.Simulate(D.Journey(c), c)
    eq(#a.used, #b.used)
    for i = 1, #a.used do eq(a.used[i].id, b.used[i].id, "quest at turn " .. i) end
end)

---------------------------------------------------------------------------------------------------------------
-- The window: it builds, updates and reacts without error
---------------------------------------------------------------------------------------------------------------
test("the slash command opens the window and it fills in", function()
    Stub.fire("PLAYER_LOGIN")
    SlashCmdList["DELPHI"]("")
    truthy(DelphiFrame and DelphiFrame:IsShown(), "window shown")
    truthy(DelphiFrame.total:GetText():find("quests"), "total line: " .. tostring(DelphiFrame.total:GetText()))
    truthy(DelphiFrame.verdict:GetText():find("Runs dry at") or DelphiFrame.verdict:GetText() == "Enough to reach 60", "verdict")
    eq(DelphiFrame.who:GetText(), "Level 1 Human Warrior")
    SlashCmdList["DELPHI"]("")
    truthy(not DelphiFrame:IsShown(), "second call hides it")
end)

test("at login Delphi says it loaded and adds itself to the minimap list and to Options, once", function()
    -- Found in the first in-game run: it loaded in silence with no way in but a slash command nobody was told about.
    local hello = 0
    for _, line in ipairs(Stub.chat) do if line:find("is loaded", 1, true) then hello = hello + 1 end end
    eq(hello, 0, "nothing said before login")
    Stub.fire("PLAYER_LOGIN")
    Stub.fire("PLAYER_LOGIN")
    for _, line in ipairs(Stub.chat) do if line:find("is loaded", 1, true) and line:find("/delphi", 1, true) then hello = hello + 1 end end
    eq(hello, 2, "says so at each login")
    local mine = {}
    for _, entry in ipairs(AddonCompartmentFrame.registeredAddons) do if entry.text == "Delphi" then mine[#mine + 1] = entry end end
    eq(#mine, 1, "one entry in the minimap addon list, however many logins")
    truthy(type(mine[1].icon) == "string" and mine[1].icon:find("^Interface\\Icons\\"), "with an icon")
    local pages = 0
    for _, category in ipairs(Stub.categories) do if category.name == "Delphi" then pages = pages + 1 end end
    eq(pages, 1, "one page in Options")

    if DelphiFrame then DelphiFrame:Hide() end
    mine[1].func({}, { buttonName = "LeftButton" }, {})
    truthy(DelphiFrame and DelphiFrame:IsShown(), "clicking the entry opens the window")
    mine[1].func({}, { buttonName = "LeftButton" }, {})
    truthy(not DelphiFrame:IsShown(), "and again closes it")
    mine[1].funcOnEnter(Stub.new("Button"))
    mine[1].funcOnLeave(Stub.new("Button"))
    mine[1].funcOnEnter(nil)
end)

test("a game without the minimap list or the Options call still loads", function()
    -- A second, fresh copy of the addon, loaded into a game that has neither. Its event frame is taken out again
    -- afterwards so the other tests keep talking to one addon.
    local keepList, keepSettings, keepEvents, keepWindow, keepSlash = AddonCompartmentFrame, Settings, {}, DelphiFrame, SlashCmdList["DELPHI"]
    for event, frames in pairs(Stub.registered) do
        keepEvents[event] = {}
        for frame in pairs(frames) do keepEvents[event][frame] = true end
    end
    AddonCompartmentFrame, Settings, Stub.noArt = nil, nil, true        -- and one that will not hand over its map art either
    local ok, err = pcall(function()
        local fresh = Stub.load("Delphi")
        fresh.db = DelphiDB
        fresh.Enter(true)
        fresh.UI.Register()
        fresh.UI.Toggle()
        truthy(fresh.UI.drawer == nil and fresh.UI.options == nil, "nothing was registered")
        truthy(fresh.UI.mapFrame.none:IsShown() and #fresh.UI.mapFrame.tiles == 0, "the map says it has no art, and draws none")
        truthy(tonumber(DelphiFrame.count:GetText()), "the rest of the window still fills in")
    end)
    AddonCompartmentFrame, Settings, Stub.registered = keepList, keepSettings, keepEvents
    DelphiFrame, SlashCmdList["DELPHI"] = keepWindow, keepSlash        -- the fresh copy took the same names for its window and command
    truthy(ok, "no error: " .. tostring(err))
    local complaints = 0
    for _, line in ipairs(Stub.chat) do if line:find("could not", 1, true) then complaints = complaints + 1 end end
    eq(complaints, 0, "and no complaint in chat")
end)

test("the window tells you when the game has not said your side", function()
    Stub.player.faction = Stub.SECRET
    SlashCmdList["DELPHI"]("")
    truthy(DelphiFrame.verdict:GetText():find("Waiting"), "verdict: " .. tostring(DelphiFrame.verdict:GetText()))
    DelphiFrame:Hide()
end)

local function markable()
    for _, id in ipairs({ 783, 7, 15, 62 }) do
        local q = REAL.quests[id]
        if q and q.p then return { id = id, map = q.z, pos = q.p } end
    end
end

test("the first login ever opens the window; later logins do not", function()
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    truthy(DelphiFrame and DelphiFrame:IsShown(), "opened on the first login")
    DelphiFrame:Hide()
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    truthy(not DelphiFrame:IsShown(), "not again")
end)

test("the window is laid out like the mockup: picker, bar, map, next quests", function()
    D.UI.Open()
    truthy(tonumber(DelphiFrame.count:GetText()), "the big number")
    truthy(DelphiFrame.total:GetText():find("quests"), "what the number counts")
    truthy(DelphiFrame.map and D.UI.mapFrame == DelphiFrame.map, "a map")
    eq(#D.UI.pickerHeads, 1 + #REAL.topics, "a header per topic, and one for mood")
    eq(D.UI.pickerHeads[1].title, "Mood (overall)")
    eq(D.UI.pickerHeads[1].hint:GetText(), "Adds every story with that mood, whatever it is about.")
    local onEscapeList = 0
    for _, name in ipairs(UISpecialFrames) do if name == "DelphiFrame" then onEscapeList = onEscapeList + 1 end end
    eq(onEscapeList, 1, "Escape closes it")
    -- the window wears Delphi's mark at its top left corner, and the addon list shows the same icon
    eq(DelphiFrame.portrait.icon._texture, D.UI.ICON, "the window's portrait is Delphi's icon")
    eq(DelphiFrame.portrait._point[3], "TOPLEFT", "at the top left corner")
    truthy(DelphiFrame.portrait:GetWidth() >= 48, "large enough to read as the window's portrait")
    eq(DelphiFrame.title:GetText(), "Delphi", "and the name stays")
    local toc = assert(io.open("Delphi/Delphi.toc")):read("*a")
    truthy(toc:find("## IconTexture: " .. D.UI.ICON, 1, true), "the addon list's icon is the same one")
end)

test("the picker: topics open and close, a click picks, and the count follows", function()
    D.UI.Open()
    eq(next(D.me.picks), nil)
    truthy(D.UI.pickerHeads[1].rows[1]:IsShown(), "with no pick made yet, the first topic starts open: something to choose from")
    local closed
    for _, head in ipairs(D.UI.pickerHeads) do if not DelphiDB.open[head.title] then closed = head break end end
    truthy(closed and not closed.rows[1]:IsShown(), "a topic with no pick starts closed")
    closed:Click()
    truthy(closed.rows[1]:IsShown(), "a click opens it")
    local row = closed.rows[1]
    local before = tonumber(DelphiFrame.count:GetText())
    row:Click()
    truthy(D.me.picks[row.pick], "a click on a pick switches it on")
    truthy(row.tick:IsShown(), "and ticks it")
    truthy(closed.count:GetText():find("1"), "the topic shows how many are on")
    truthy(tonumber(DelphiFrame.count:GetText()) >= before, "the journey grows or stays")
    row:Click()
    truthy(not D.me.picks[row.pick] and not row.tick:IsShown(), "and off again")
    eq(closed.count:GetText(), "", "the count goes")
    closed:Click()
    truthy(not closed.rows[1]:IsShown(), "and the topic closes")
end)

test("the picker scrolls when everything is open, and never past its ends", function()
    D.UI.Open()
    for _, head in ipairs(D.UI.pickerHeads) do DelphiDB.open[head.title] = true end
    D.UI.Update()
    local content = D.UI.pickerHeads[1]._parent
    local scroll = content._parent
    truthy(content:GetHeight() > scroll:GetHeight(), "more picks than fit")
    for _ = 1, 200 do scroll._scripts.OnMouseWheel(scroll, -1) end
    eq(scroll:GetVerticalScroll(), content:GetHeight() - scroll:GetHeight(), "stops at the bottom")
    for _ = 1, 200 do scroll._scripts.OnMouseWheel(scroll, 1) end
    eq(scroll:GetVerticalScroll(), 0, "and at the top")
end)

test("the picker fades picks that hold nothing for this character", function()
    D.UI.Open()
    local thin, full = 0, 0
    for _, head in ipairs(D.UI.pickerHeads) do
        for _, row in ipairs(head.rows) do if row.thin then thin = thin + 1 else full = full + 1 end end
    end
    truthy(full > 50, "most picks hold something: " .. full)
    local have = D.AvailableKeys(D.Character())
    for _, head in ipairs(D.UI.pickerHeads) do
        for _, row in ipairs(head.rows) do
            local any = false
            for _, key in ipairs(row.keys) do if have[key] then any = true end end
            eq(row.thin, not any, "pick " .. row.pick)
        end
    end
    truthy(thin >= 0)
end)

test("the map is drawn from the game's own art: a circle per zone, the next stops numbered", function()
    allPicks()
    D.UI.Open()
    local m = D.UI.mapFrame
    eq(#m.tiles, 12, "four tiles across, three down")
    truthy(math.abs(m.artW / m.artH - 1002 / 668) < 1e-6, "the art keeps its shape")
    truthy(m.artW <= m.w + 1e-6 and m.artH <= m.h + 1e-6, "and fits the frame")
    truthy(#m.circles > 10, "circles: " .. #m.circles)
    local stops, maps = {}, {}
    for _, circle in ipairs(m.circles) do
        truthy(circle.x >= 0 and circle.x <= m.artW and circle.y >= 0 and circle.y <= m.artH, "circle " .. circle.map .. " is on the map")
        truthy(not maps[circle.map], "one circle per zone")
        maps[circle.map] = true
        if circle.stop then
            truthy(not stops[circle.stop], "one zone per number")
            stops[circle.stop] = circle
        end
    end
    truthy(stops[1], "a first stop")
    for n = 2, 5 do if stops[n] then truthy(stops[n - 1], "numbers run in order") end end
    eq(DelphiDB.mapcheck.world, 947, "the world map was found by climbing from a zone")
    eq(DelphiDB.mapcheck.tiles, 12)
    truthy(DelphiDB.mapcheck.zonesPlaced > 30, "zones placed")
    local lines = 0
    for _, line in ipairs(m.lines) do if line:IsShown() then lines = lines + 1 end end
    truthy(lines >= 1 and lines <= 20, "a line through the stops: " .. lines)
end)

test("names on the map do not sit on each other", function()
    -- From the first look in game: "1 Orgrimmar" and "4 Stonetalon Mountains" were printed on top of one another.
    allPicks()
    -- crowd a dozen zones into one corner of the map, close enough that names placed to the right would collide
    local n = 0
    for map in pairs(REAL.maps) do
        if n < 12 then
            Stub.rect[map] = { 0.40 + (n % 4) * 0.02, 0.42 + (n % 4) * 0.02, 0.40 + math.floor(n / 4) * 0.02, 0.42 + math.floor(n / 4) * 0.02 }
            n = n + 1
        end
    end
    D.ForgetMaps()
    D.UI.Open()
    local m, shown = D.UI.mapFrame, {}
    for _, label in ipairs(m.labels) do if label:IsShown() then shown[#shown + 1] = label end end
    truthy(#shown >= 3, "some names are shown: " .. #shown)
    local clashes, numberedClashes = 0, 0
    for i = 1, #shown do
        for j = i + 1, #shown do
            local a, b = shown[i].box, shown[j].box
            if a[1] < b[3] and a[3] > b[1] and a[2] < b[4] and a[4] > b[2] then
                if shown[i].numbered and shown[j].numbered then numberedClashes = numberedClashes + 1 else clashes = clashes + 1 end
            end
        end
        truthy(shown[i].box[1] >= 0 and shown[i].box[3] <= m.artW, "name " .. tostring(shown[i]:GetText()) .. " is on the picture")
    end
    eq(clashes, 0, "no name that could be left out sits on another")
    truthy(numberedClashes <= 1, "numbered stops find free places beside, above or below: " .. numberedClashes .. " still collide")
end)

test("each pick shows what it would add, and overlap between picks is counted once", function()
    local function K(row) row.g = row.g or { 1 } return row end
    local quests = {
        [1] = K({ l = 10, s = "H", v = 1, g = { 1, 2 } }),      -- demons and fel
        [2] = K({ l = 10, s = "H", v = 2, g = { 1, 2 } }),      -- demons and fel
        [3] = K({ l = 11, s = "H", v = 3, g = { 1 } }),         -- demons only
        [4] = K({ l = 12, s = "H", v = 4, g = { 2 } }),         -- fel only
        [5] = K({ l = 12, s = "A", v = 5, g = { 2 } }),         -- fel, but the other side's
        [6] = K({ l = 2, s = "H", v = 6, g = { 2 } }),          -- fel, but long outgrown
        [7] = K({ l = 12, s = "H", v = 7, g = { 2 } }),         -- fel, already done
    }
    D.data = { need = REAL.need, questRule = REAL.questRule, killRule = REAL.killRule, maps = {}, starts = {}, quests = quests, chains = {},
        moods = {}, topics = { { "T", { { "Demons", { 1 } }, { "Fel", { 2 } } } } }, keys = { "s:demons", "power:fel" } }
    local ok, err = pcall(function()
        Stub.completed[7] = true
        local c = character({ faction = "Horde", raceToken = "Orc", level = 10 })
        D.me.picks = {}
        local n = D.PickCounts(c)
        eq(n.Demons.total, 3) eq(n.Demons.new, 3)
        eq(n.Fel.total, 3) eq(n.Fel.new, 3)
        D.me.picks = { Demons = true }
        n = D.PickCounts(c)
        eq(n.Fel.total, 3, "fel matches three quests ahead")
        eq(n.Fel.new, 1, "but two are demon quests already on the road: it adds one")
        eq(n.Demons.only, 3, "with fel off, demons alone brings its three")
        D.me.picks = { Demons = true, Fel = true }
        n = D.PickCounts(c)
        eq(n.Demons.only, 1, "with both on, demons alone brings one")
        eq(n.Fel.only, 1, "and fel alone brings one")
    end)
    D.data = REAL
    if not ok then error(err, 0) end
end)

test("on real data, what a pick adds matches the growth of the road's candidates", function()
    -- The case from the game: "Demons & warlocks" on, then "Fel magic" added one quest. Nearly every fel story is a demon story.
    local c = character({ faction = "Horde", raceToken = "Scourge", classToken = "WARLOCK", level = 32, map = 0 })
    pick("Demons & warlocks")
    local n = D.PickCounts(c)
    truthy(n["Fel magic"].total > 10, "fel matches many quests ahead: " .. n["Fel magic"].total)
    truthy(n["Fel magic"].new <= 8 and n["Fel magic"].new < n["Fel magic"].total / 2, "but adds few: " .. n["Fel magic"].new)
    for label, count in pairs(n) do
        truthy(count.new <= count.total and count.only <= count.total, label)
        if D.me.picks[label] then eq(count.new, 0, label .. " is on") else eq(count.only, 0, label .. " is off") end
    end
    -- ticking a pick grows the set of stories ahead by exactly what it said it would add
    local function covered()
        local total, m = 0, D.PickCounts(c)
        for label, count in pairs(m) do if D.me.picks[label] then total = total + count.only end end
        return total, m
    end
    local before = n["Demons & warlocks"].only
    pick("Demons & warlocks", "Fel magic")
    local after = D.PickCounts(c)
    local shared = after["Fel magic"].total - after["Fel magic"].only
    eq(after["Demons & warlocks"].only + after["Fel magic"].only + shared, before + n["Fel magic"].new, "demons-only + fel-only + shared = before + added")
    truthy(covered() >= 0)
end)

test("the picker shows the counts and explains them on hover", function()
    pick("Demons & warlocks")
    D.UI.Open()
    local on, off
    for _, head in ipairs(D.UI.pickerHeads) do
        for _, row in ipairs(head.rows) do
            if row.pick == "Demons & warlocks" then on = row elseif row.pick == "Fel magic" then off = row end
        end
    end
    truthy(on and off, "both rows exist")
    truthy(on.count:GetText():find("%d") and not on.count:GetText():find("+", 1, true), "a pick that is on shows how many it matches: " .. on.count:GetText())
    truthy(off.count:GetText():find("+", 1, true), "a pick that is off shows what it would add: " .. off.count:GetText())
    off._scripts.OnEnter(off)
    local text = table.concat(Stub.tooltip, "\n")
    truthy(text:find("Fel magic", 1, true) and text:find("ahead of you match", 1, true) and text:find("Ticking it adds", 1, true), text)
    truthy(text:find("already on your road through other picks", 1, true), "the overlap is said in words:\n" .. text)
    on._scripts.OnEnter(on)
    text = table.concat(Stub.tooltip, "\n")
    truthy(text:find("come from this pick alone", 1, true), text)
end)

test("zones the game cannot place are counted, not drawn", function()
    allPicks()
    Stub.noRect[1429] = true                           -- Elwynn Forest, where a Human starts
    D.ForgetMaps()
    D.UI.Open()
    for _, circle in ipairs(D.UI.mapFrame.circles) do truthy(circle.map ~= 1429, "no circle for it") end
    truthy(DelphiFrame.mapnote:GetText():find("not placed on the map yet"), "said so: " .. tostring(DelphiFrame.mapnote:GetText()))
end)

test("pointing at overlapping circles lists every zone under the pointer", function()
    allPicks()
    Stub.rect[1429], Stub.rect[1436] = { 0.5, 0.6, 0.5, 0.6 }, { 0.5, 0.6, 0.5, 0.6 }       -- Elwynn and Westfall on one spot
    D.ForgetMaps()
    D.UI.Open()
    local m = D.UI.mapFrame
    local a, b
    for _, circle in ipairs(m.circles) do
        if circle.map == 1429 then a = circle elseif circle.map == 1436 then b = circle end
    end
    truthy(a and b, "both zones hold quests for a Human")
    Stub.mouseOver = m
    rawset(m.over, "_left", 100)
    rawset(m.over, "_top", 500)
    Stub.cursor = { 100 + a.x, 500 - a.y }
    m._scripts.OnUpdate(m, 1)
    local text = table.concat(Stub.tooltip, "\n")
    truthy(text:find("Map 1429", 1, true) and text:find("Map 1436", 1, true), "both zones named:\n" .. text)
    truthy(text:find("quests", 1, true) and text:find("level", 1, true), "with counts and levels")
    truthy(m.hover[1429] and m.hover[1436], "both ringed")
    eq(m.tip, true)
    Stub.cursor = { -500, -500 }
    m._scripts.OnUpdate(m, 1)
    eq(m.tip, false, "the card goes when the pointer leaves the circles")
    Stub.mouseOver = nil
end)

test("clicking a quest marks its pick-up spot on Delphi's map and on the game's", function()
    D.UI.Open()
    local q, m = markable(), D.UI.mapFrame
    truthy(q, "a quest with a known pick-up spot")
    Stub.worldMapID = q.pos[1]                         -- the player's own map happens to be open on that zone
    WorldMapFrame:Show()
    D.UI.Mark(q)
    truthy(m.mark:IsShown() and m.markAt and m.markAt.exact, "marked at the exact spot")
    local r = { C_Map.GetMapRectOnMap(q.pos[1], 947) }
    truthy(math.abs(m.markAt.x - (r[1] + q.pos[2] * (r[2] - r[1])) * m.artW) < 1e-6, "across")
    truthy(math.abs(m.markAt.y - (r[3] + q.pos[3] * (r[4] - r[3])) * m.artH) < 1e-6, "down")

    local canvas, pin = WorldMapFrame:GetCanvas(), nil
    for _, frame in ipairs(Stub.frames) do if frame._parent == canvas and frame ~= D.UI.MarkedArea() then pin = frame end end
    truthy(pin and pin:IsShown(), "and a pin on the game's map")
    eq(pin._point[1], "CENTER")
    eq(pin._point[2], canvas, "anchored to the canvas")
    eq(pin._point[3], "TOPLEFT")
    truthy(math.abs(pin._point[4] - 1000 * q.pos[2]) < 1e-9 and math.abs(pin._point[5] + 600 * q.pos[3]) < 1e-9, "at the pick-up spot's share of the canvas")
    eq(pin:GetFrameLevel(), 2600, "the level the map says is topmost")
    -- A mark can be dismissed where it stands.
    Stub.titles[q.id] = "A Marked Quest"
    pin._scripts.OnEnter(pin)
    local tip = table.concat(Stub.tooltip, " / ")
    truthy(tip:find("A Marked Quest", 1, true) and tip:find("Right-click to clear", 1, true), "pointing at it says which quest and how to clear it: " .. tip)
    pin._scripts.OnMouseUp(pin, "LeftButton")
    truthy(pin:IsShown() and m.mark:IsShown(), "a left-click leaves it")
    pin._scripts.OnMouseUp(pin, "RightButton")
    truthy(not pin:IsShown() and not m.mark:IsShown(), "a right-click clears the mark, on the game's map and on Delphi's")
    eq(D.UI.MarkedQuest(), nil)
    D.UI.Mark(q)
    truthy(pin:IsShown(), "and it can be marked again")
    m.mark._scripts.OnMouseUp(m.mark, "RightButton")
    truthy(not pin:IsShown() and not m.mark:IsShown(), "the mark on Delphi's own map clears it too")
    D.UI.Mark(q)
    SlashCmdList["DELPHI"]("clear")
    truthy(not pin:IsShown() and D.UI.MarkedQuest() == nil, "and so does /delphi clear")
    D.UI.Mark(q)
    Stub.worldMapID = 1
    Stub.runHooks(WorldMapFrame, "OnMapChanged")
    truthy(not pin:IsShown(), "hidden when the game's map shows another zone")
    Stub.worldMapID = q.pos[1]
    Stub.runHooks(WorldMapFrame, "OnMapChanged")
    truthy(pin:IsShown(), "back when it returns")
    D.UI.Mark(q)
    truthy(not pin:IsShown() and not m.mark:IsShown(), "both cleared by clicking the same quest again")

    -- The mark is for the pick-up spot: it outlives a refresh of the window, and goes when the quest is picked up or done.
    D.UI.Mark(q)
    Stub.fire("PLAYER_XP_UPDATE", "player")
    Stub.flush()
    truthy(pin:IsShown() and m.mark:IsShown(), "still there after the window refreshes")
    Stub.fire("QUEST_ACCEPTED", q.id + 100000)
    Stub.flush()
    truthy(pin:IsShown(), "accepting some other quest leaves it")
    Stub.fire("QUEST_ACCEPTED", q.id)
    Stub.flush()
    truthy(not pin:IsShown() and not m.mark:IsShown(), "gone once the quest is accepted")
    D.UI.Mark(q)
    Stub.completed[q.id] = true
    Stub.fire("QUEST_TURNED_IN", q.id, 100, 0)
    Stub.flush()
    truthy(not pin:IsShown() and not m.mark:IsShown(), "gone once the quest is done")
    Stub.completed[q.id] = nil

    D.UI.Mark(q)
    D.UI.Mark({ id = 999001, map = 1429 })
    truthy(m.mark:IsShown() and m.markAt and not m.markAt.exact, "a quest with only a zone is marked in the middle of it")
    truthy(DelphiFrame.mapnote:GetText():find("marked in its zone"), "and the window says so")
    truthy(not pin:IsShown(), "the old pin does not stand in for it on the game's map")
    D.UI.Mark({ id = 999002, map = 0 })
    truthy(not m.mark:IsShown() and DelphiFrame.mapnote:GetText():find("No place on record"), "a quest with no place says so")
    D.UI.Mark({ id = 999002, map = 0 })

    -- Talking to the giver NPC clears the mark, even when the quest has no gv in the data.
    D.UI.Mark(q)
    truthy(pin:IsShown(), "marked again for the arrival test")
    Stub.gossip = { { questID = q.id } }
    Stub.fire("GOSSIP_SHOW")
    Stub.flush()
    truthy(not pin:IsShown() and D.UI.MarkedQuest() == nil, "cleared when the NPC offers the marked quest")

    -- A zone-only mark clears with the right message.
    D.UI.Mark({ id = q.id, map = q.pos[1] })
    Stub.gossip = { { questID = q.id } }
    Stub.fire("GOSSIP_SHOW")
    Stub.flush()
    truthy(D.UI.MarkedQuest() == nil, "zone-level mark also cleared on arrival")

    -- QUEST_DETAIL clears it too (single-quest giver skips gossip).
    D.UI.Mark(q)
    Stub.offerOnScreen = q.id
    Stub.fire("QUEST_DETAIL")
    Stub.flush()
    truthy(not pin:IsShown() and D.UI.MarkedQuest() == nil, "cleared when QUEST_DETAIL shows the marked quest")
    Stub.offerOnScreen = nil
end)

test("which way and how far: yards and a compass point from where you stand", function()
    Stub.player.map, Stub.player.x, Stub.player.y = 1429, 0.5, 0.5
    local east, north = D.Offset({ 1429, 0.5, 0.84 })            -- 340 yards further down the map
    truthy(math.abs(east) < 1e-6 and math.abs(north + 340) < 1e-6, "340 yards south: " .. tostring(east) .. ", " .. tostring(north))
    eq((D.Bearing(east, north)), "South of you by 340 yards")
    eq((D.Bearing(100, 100)), "North-east of you by 140 yards")
    eq((D.Bearing(-50, 0)), "West of you by 50 yards")
    eq((D.Bearing(-300, -300)), "South-west of you by 420 yards")
    eq((D.Bearing(3, -4)), "Right where you stand")
    Stub.continent[1436] = 0
    eq(D.Offset({ 1436, 0.5, 0.5 }), false, "another continent")
    Stub.noWorld[1429] = true
    eq(D.Offset({ 1429, 0.5, 0.84 }), nil, "the game will not say where that is")
    Stub.noWorld[1429] = nil
    Stub.player.x = Stub.SECRET
    eq(D.Offset({ 1429, 0.5, 0.84 }), nil, "the game will not say where you are")
end)

-- A shipped quest whose pick-up spot comes from its start item, chosen by `want(row)`.
local function dropMark(want)
    local ids = {}
    for id, r in pairs(REAL.quests) do if r.dr and r.p and want(r) then ids[#ids + 1] = id end end
    table.sort(ids)
    local id = ids[1]
    return id and { id = id, map = REAL.quests[id].z, pos = REAL.quests[id].p } or nil
end

test("a quest that starts from an item: its spot is where the item drops or lies, and no one there is called its giver", function()
    for id, r in pairs(REAL.quests) do
        if r.dr then
            truthy(r.gv == nil, "a creature that drops a start item is not shipped as a giver: " .. id)
            truthy(r.dn == nil or r.dr == 1, "only one dropping creature is named: " .. id)
        end
    end
    local one = dropMark(function(r) return r.dr == 1 and r.dn and not r.pi and not r.az end)
    local many = dropMark(function(r) return r.dr == 2 and not r.pi and not r.az end)
    local found = dropMark(function(r) return r.dr == 3 and not r.pi and not r.az end)
    local inside = dropMark(function(r) return r.pi end)
    truthy(one and many and found and inside, "the data has each kind")
    Stub.player.map, Stub.player.x, Stub.player.y = one.pos[1], one.pos[2], one.pos[3]
    Stub.tooltips[("unit:Creature-0-0-0-0-%d-0000000000"):format(REAL.quests[one.id].dn)] = { lines = { { leftText = "Old Sharpclaw" } } }
    for _, case in ipairs({ { one, "it starts from an item dropped by Old Sharpclaw in Map " }, { many, "it starts from an item that creatures drop in Map " },
                            { found, "it starts from an item found in Map " }, { inside, "it starts from an item found inside a dungeon. The way in is in Map " } }) do
        local q = case[1]
        Stub.titles[q.id] = "Item Quest"
        Stub.chat = {}
        D.UI.Mark(q)
        Stub.flush()
        local said = Stub.chat[#Stub.chat] or ""
        truthy(said:find("Item Quest: " .. case[2], 1, true), said)
        truthy(not said:find("quest giver", 1, true), "no giver is spoken of: " .. said)
        D.UI.Mark(q)
    end
    local q = dropMark(function(r) return r.dr == 1 and not r.dn end)
    if q then
        Stub.titles[q.id] = "Item Quest"
        Stub.chat = {}
        D.UI.Mark(q)
        Stub.flush()
        truthy((Stub.chat[#Stub.chat] or ""):find("dropped by a creature", 1, true), "an object, not a creature, gets no made-up name")
        D.UI.Mark(q)
    end
end)

test("a start item that is another quest's reward, or comes inside another item, says so", function()
    local reward = dropMark(function(r) return r.dr == 4 and r.dq end)
    truthy(reward, "the data has a start item that another quest rewards")
    local dq = REAL.quests[reward.id].dq
    Stub.titles[reward.id], Stub.titles[dq] = "The Next Step", "The Step Before"
    Stub.player.map, Stub.player.x, Stub.player.y = reward.pos[1], reward.pos[2], reward.pos[3]
    Stub.chat = {}
    D.UI.Mark(reward)
    Stub.flush()
    local said = Stub.chat[#Stub.chat] or ""
    truthy(said:find("The Next Step: it starts from an item you get for handing in The Step Before, in Map " .. reward.pos[1] .. ".", 1, true), said)
    D.UI.Mark(reward)
    local inner = dropMark(function(r) return r.dc end)
    truthy(inner, "the data has a start item that comes inside another")
    Stub.titles[inner.id] = "Inside"
    Stub.chat = {}
    D.UI.Mark(inner)
    Stub.flush()
    said = Stub.chat[#Stub.chat] or ""
    truthy(said:find("The item comes inside another one that is found there.", 1, true), said)
    D.UI.Mark(inner)
    Stub.flush()
end)

test("a quest whose start item drops all over its own zone is placed in that zone, with the zone marked", function()
    -- Crystal in the Mountains: its pendant drops from creatures in a dozen zones, most of them in Stranglethorn, but the
    -- quest is Arathi's, so Arathi is where it is placed.
    local row = REAL.quests[635]
    truthy(row.p and row.p[1] == row.z and row.az and row.ar, "in its own zone, with the area most of that zone")
    local q = { id = 635, map = row.z, pos = row.p }
    Stub.titles[635] = "Crystal in the Mountains"
    Stub.chat = {}
    D.UI.Mark(q)
    Stub.flush()
    local said = Stub.chat[#Stub.chat] or ""
    truthy(said:find("Crystal in the Mountains: it starts from an item that creatures drop all over Map " .. row.z .. ". It might take some searching.", 1, true), said)
    Stub.worldMapID = row.z
    WorldMapFrame:Show()
    D.UI.Mark(q)
    D.UI.Mark(q)
    local area = D.UI.MarkedArea()
    truthy(area and area:IsShown(), "the zone's map marks the area")
    truthy(#row.ar >= 2, "each group of spawns enveloped on its own, not one shape over all of them: " .. #row.ar)
    truthy(D.UI.InOutlines(row.ar, row.p[2], row.p[3]), "the pin stands inside one of them")
    D.UI.Mark(q)
    WorldMapFrame:Hide()
    Stub.flush()
end)

test("where a start item drops over an area, the zone's map shows the area the game's way, with the pin inside it", function()
    local q = dropMark(function(r) return r.ar and not r.az and not r.pi end)
    truthy(q, "the data has such an area")
    local outlines = REAL.quests[q.id].ar
    truthy(D.UI.InOutlines(outlines, q.pos[2], q.pos[3]), "the spot is inside its area")
    Stub.worldMapID = q.pos[1]
    WorldMapFrame:Show()
    D.UI.Mark(q)
    local area = D.UI.MarkedArea()
    truthy(area and area:IsShown(), "shown on the zone's own map")
    local canvas = WorldMapFrame:GetCanvas()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local sides = 0
    for _, poly in ipairs(outlines) do sides = sides + #poly / 2 end
    local function shown(list) local n = 0 for _, r in ipairs(list) do if r:IsShown() then n = n + 1 end end return n end
    eq(shown(area.fills), sides, "one triangle of fill for each side of each outline")
    eq(shown(area.edges), sides, "and one stretch of edge")
    eq(area.fills[1]._texture, "Interface\\WorldMap\\UI-QuestBlob-Inside", "the game's own fill")
    eq(area.edges[1]._texture, "Interface\\WorldMap\\UI-QuestBlob-Outside", "and its own edge")
    -- The first triangle runs from the middle of the first outline to its first side, on the canvas (down is negative).
    local poly, n, cx, cy = outlines[1], #outlines[1] / 2, 0, 0
    for k = 1, n do cx, cy = cx + poly[2 * k - 1] / n, cy + poly[2 * k] / n end
    local v = area.fills[1]._vertices
    truthy(math.abs(v[1][1] - cx * w) < 1e-6 and math.abs(v[1][2] + cy * h) < 1e-6, "its first corner at the outline's middle")
    truthy(math.abs(v[2][1] - poly[1] * w) < 1e-6 and math.abs(v[2][2] - (1 - poly[2] * h)) < 1e-6, "its second at the outline's first point")
    truthy(v[3][1] == v[4][1] and v[3][2] + 1 == v[4][2], "its last two corners on one point: a triangle")
    eq(area.edges[1]._start[3], poly[1] * w, "the edge starts at the first point")
    Stub.worldMapID = 1414
    Stub.runHooks(WorldMapFrame, "OnMapChanged")
    truthy(not area:IsShown(), "the continent shows the pin alone")
    Stub.worldMapID = q.pos[1]
    Stub.runHooks(WorldMapFrame, "OnMapChanged")
    truthy(area:IsShown(), "back on the zone's map")
    D.UI.Mark(q)
    truthy(not area:IsShown(), "gone with the mark")
    local plain = markable()
    D.UI.Mark(plain)
    truthy(not area:IsShown(), "a quest someone gives has no area")
    D.UI.Mark(plain)
    WorldMapFrame:Hide()
    Stub.flush()
end)

test("a mark with no one to talk to clears when you reach it, after you have been away from it", function()
    D.UI.Open()
    local found = dropMark(function(r) return r.dr == 3 and not r.pi and not r.ar end)
    local many = dropMark(function(r) return r.dr == 2 and not r.pi and not r.ar end)
    local inside = dropMark(function(r) return r.pi end)
    Stub.titles[found.id], Stub.titles[many.id], Stub.titles[inside.id] = "A Chest", "A Pack", "A Door"
    -- marked while standing on the spot: it stays until the player has gone and come back
    Stub.player.map, Stub.player.x, Stub.player.y = found.pos[1], found.pos[2], found.pos[3]
    D.UI.Mark(found)
    D.UI.PlaceMinimapMark()
    truthy(D.UI.MarkedQuest() ~= nil, "not cleared at once when marked on the spot")
    Stub.player.x = found.pos[2] + 0.1                            -- 100 yards off
    D.UI.PlaceMinimapMark()
    truthy(D.UI.MarkedQuest() ~= nil, "still marked 100 yards off")
    Stub.chat = {}
    Stub.player.x = found.pos[2] + 0.015                          -- 15 yards off
    D.UI.PlaceMinimapMark()
    truthy(D.UI.MarkedQuest() == nil, "cleared within 20 yards")
    eq(Stub.chat[#Stub.chat], "|cffcba657Delphi|r  You have reached the spot for A Chest. Mark cleared.")
    -- a small cluster of creatures that drop the item is reached at 60 yards, with a word that it may take some looking
    Stub.player.map, Stub.player.x, Stub.player.y = many.pos[1], many.pos[2] + 0.2, many.pos[3]
    D.UI.Mark(many)
    D.UI.PlaceMinimapMark()
    Stub.player.x = many.pos[2] + 0.05
    D.UI.PlaceMinimapMark()
    truthy(D.UI.MarkedQuest() == nil, "a small cluster is reached within 60 yards")
    truthy(Stub.chat[#Stub.chat]:find("You are in the area for A Pack. It might take some searching to find.", 1, true), Stub.chat[#Stub.chat])
    -- a wide one is reached by stepping into its area, however far that is from the spot
    local wide = dropMark(function(r) return r.ar and not r.pi end)
    local outlines = REAL.quests[wide.id].ar
    Stub.titles[wide.id] = "A Valley"
    Stub.player.map, Stub.player.x, Stub.player.y = wide.pos[1], 0.002, 0.002
    truthy(not D.UI.InOutlines(outlines, 0.002, 0.002), "the map's corner is outside every outline")
    D.UI.Mark(wide)
    D.UI.PlaceMinimapMark()
    truthy(D.UI.MarkedQuest() ~= nil, "outside the area: still marked")
    Stub.player.x, Stub.player.y = wide.pos[2], wide.pos[3]
    D.UI.PlaceMinimapMark()
    truthy(D.UI.MarkedQuest() == nil, "inside an outline: reached")
    truthy(Stub.chat[#Stub.chat]:find("You are in the area for A Valley.", 1, true), Stub.chat[#Stub.chat])
    -- the way in of a dungeon
    Stub.player.map, Stub.player.x, Stub.player.y = inside.pos[1], inside.pos[2] + 0.2, inside.pos[3]
    D.UI.Mark(inside)
    D.UI.PlaceMinimapMark()
    Stub.player.x = inside.pos[2]
    D.UI.PlaceMinimapMark()
    truthy(Stub.chat[#Stub.chat]:find("You have reached the way in for A Door.", 1, true), Stub.chat[#Stub.chat])
    -- a quest given by someone is not done by standing beside them
    local q = markable()
    Stub.player.map, Stub.player.x, Stub.player.y = q.pos[1], q.pos[2] + 0.2, q.pos[3]
    D.UI.Mark(q)
    D.UI.PlaceMinimapMark()
    Stub.player.x = q.pos[2]
    D.UI.PlaceMinimapMark()
    truthy(D.UI.MarkedQuest() ~= nil, "a giver's mark waits for them to be talked to")
    D.UI.Mark(q)
    Stub.flush()
end)

test("a mark that knows only the zone clears when you enter the zone", function()
    Stub.titles[999001] = "Zone Only"
    Stub.player.map = 1430
    D.UI.Mark({ id = 999001, map = 1429 })
    Stub.flush()
    Stub.fire("ZONE_CHANGED_NEW_AREA")
    truthy(D.UI.MarkedQuest() ~= nil, "another zone leaves it")
    Stub.chat = {}
    Stub.player.map = 1429
    Stub.fire("ZONE_CHANGED_NEW_AREA")
    truthy(D.UI.MarkedQuest() == nil, "entering its zone clears it")
    eq(Stub.chat[#Stub.chat], "|cffcba657Delphi|r  You are in the right zone for Zone Only. It might take some searching to find.")
    D.UI.Mark({ id = 999001, map = 1415 })                         -- a map within the marked one counts as in it
    Stub.flush()
    Stub.fire("ZONE_CHANGED_NEW_AREA")
    truthy(D.UI.MarkedQuest() == nil, "a zone within the marked map counts")
    Stub.flush()
end)

test("talking to someone clears a mark only when they offer the marked quest, or are the marked trainer", function()
    local q = markable()
    local gv = REAL.quests[q.id].gv
    Stub.npc.guid = ("Creature-0-0-0-0-%d-0000000000"):format(gv)
    D.UI.Mark(q)
    Stub.gossip = {}
    Stub.fire("GOSSIP_SHOW")
    Stub.flush()
    truthy(D.UI.MarkedQuest() ~= nil, "the giver not offering it yet leaves the mark")
    Stub.gossip = { { questID = q.id } }
    Stub.fire("GOSSIP_SHOW")
    Stub.flush()
    truthy(D.UI.MarkedQuest() == nil, "offering it clears the mark")
    Stub.gossip = {}
    local trainer = { id = "recipe:1", pos = { q.pos[1], q.pos[2], q.pos[3] }, map = q.pos[1], npc = 4321, title = "Expert Herbalism" }
    D.UI.Mark(trainer)
    Stub.flush()
    Stub.npc.guid = "Creature-0-0-0-0-9999-0000000000"
    Stub.fire("TRAINER_SHOW")
    Stub.flush()
    truthy(D.UI.MarkedQuest() ~= nil, "another trainer leaves it")
    Stub.chat = {}
    Stub.npc.guid = "Creature-0-0-0-0-4321-0000000000"
    Stub.fire("MERCHANT_SHOW")
    Stub.flush()
    truthy(D.UI.MarkedQuest() == nil, "the marked one clears it")
    eq(Stub.chat[#Stub.chat], "|cffcba657Delphi|r  Found Expert Herbalism. Mark cleared.")
end)

test("a quest handed in stays done although the game is slow to list it, and the road picks up where it was", function()
    local q = markable()
    local row = REAL.quests[q.id]
    Stub.completed[q.id] = nil
    Stub.fire("QUEST_TURNED_IN", q.id, 100, 0)
    Stub.flush()
    truthy(D.CompletedSet()[q.id], "counted as done for the session")
    truthy(not D.Road()[q.id], "and not back on the road after the rebuild")
    eq(D.me.lastZone, row.z, "the zone it was in is kept")
    eq(D.Anchor(D.Character()), row.z, "and the road picks up from there")
    D.me.lastZone = nil
    D.ForgetHandIns()
    local c = D.Character()
    local first = D.data.starts[c.raceBase .. "|" .. c.side]
    eq(D.Anchor(c), first, "with nothing done, it starts where the race begins")
end)

test("marking a quest says who to look for, where, and how far, in the game's own names", function()
    D.UI.Open()
    local q = markable()
    local row = REAL.quests[q.id]
    truthy(row.gv, "the quest's giver is shipped as an id")
    Stub.player.map, Stub.player.x, Stub.player.y = q.pos[1], q.pos[2], q.pos[3] - 0.34
    Stub.titles[q.id] = "A Quest"
    Stub.tooltips[("unit:Creature-0-0-0-0-%d-0000000000"):format(row.gv)] = { lines = { { leftText = "Marshal Someone" } } }
    Stub.areas[q.pos[1]] = { 87 }
    Stub.chat = {}
    D.UI.Mark(q)
    eq(#Stub.chat, 0, "said a moment later, so the giver's name has time to arrive")
    Stub.flush()
    eq(Stub.chat[#Stub.chat], "|cffcba657Delphi|r  A Quest: keep on the lookout for Marshal Someone at Area 87 in Map " .. q.pos[1] .. ". South of you by 340 yards.")
    for _, line in ipairs(Stub.chat) do truthy(not line:find("Marshal Dughan"), "the name is the game's, not one from our data") end
    D.UI.Mark(q)

    -- the game has no name for the giver yet, and the spot is unexplored: say less, never something made up
    Stub.tooltips = {}
    Stub.areas = {}
    Stub.chat = {}
    local other
    for id, r in pairs(REAL.quests) do if r.p and r.gv and id ~= q.id and r.p[1] == q.pos[1] then other = { id = id, map = r.z, pos = r.p } break end end
    Stub.titles[other.id] = "Another Quest"
    Stub.player.x, Stub.player.y = other.pos[2], other.pos[3]
    D.UI.Mark(other)
    Stub.flush()
    eq(Stub.chat[#Stub.chat], "|cffcba657Delphi|r  Another Quest: keep on the lookout for the quest giver in Map " .. other.pos[1] .. ". Right where you stand.")
    D.UI.Mark(other)

    Stub.chat = {}
    Stub.titles[999001], Stub.titles[999002] = "Zone Only", "Nowhere"
    D.UI.Mark({ id = 999001, map = 1429 })
    Stub.flush()
    truthy(Stub.chat[#Stub.chat]:find("the exact spot is not on record. It starts somewhere in Map 1429", 1, true), Stub.chat[#Stub.chat])
    D.UI.Mark({ id = 999002, map = 0 })
    Stub.flush()
    truthy(Stub.chat[#Stub.chat]:find("no place on record", 1, true), Stub.chat[#Stub.chat])
    D.UI.Mark({ id = 999002, map = 0 })
    Stub.chat = {}
    D.UI.Mark(q)
    D.UI.Mark(q)
    Stub.flush()
    eq(#Stub.chat, 0, "a mark cleared before the line is said says nothing")
end)

test("the minimap marker appears when the spot is within reach, and sits the right way", function()
    D.UI.Open()
    local q = markable()
    local mark
    Stub.player.map, Stub.player.x, Stub.player.y = q.pos[1], q.pos[2] - 0.1, q.pos[3] - 0.05     -- the spot is 100 yards east, 50 south
    D.UI.Mark(q)
    for _, frame in ipairs(Stub.frames) do if frame._parent == Minimap then mark = frame end end
    truthy(mark and mark:IsShown(), "shown: the spot is inside the minimap's 200 yards")
    truthy(math.abs(mark._point[4] - 100 / 200 * 70) < 1e-6 and math.abs(mark._point[5] + 50 / 200 * 70) < 1e-6, "east is right, south is down: " .. mark._point[4] .. ", " .. mark._point[5])
    mark._scripts.OnMouseUp(mark, "LeftButton")
    truthy(mark:IsShown(), "a left-click on the minimap mark leaves it")
    mark._scripts.OnMouseUp(mark, "RightButton")
    truthy(not mark:IsShown() and D.UI.MarkedQuest() == nil, "a right-click clears it")
    D.UI.Mark(q)
    truthy(mark:IsShown(), "and marking again brings it back")
    -- a minimap that turns with the player: facing east, what lies east is straight up
    Stub.rotate, Stub.facing = true, -math.pi / 2
    D.UI.PlaceMinimapMark()
    truthy(math.abs(mark._point[4] - 50 / 200 * 70) < 1e-6 and math.abs(mark._point[5] - 100 / 200 * 70) < 1e-6, "facing east: " .. mark._point[4] .. ", " .. mark._point[5])
    Stub.facing = Stub.SECRET
    D.UI.PlaceMinimapMark()
    truthy(not mark:IsShown(), "hidden if the game will not say which way the player faces")
    Stub.rotate, Stub.facing = false, 0
    Stub.player.x = q.pos[2] - 0.5                                -- 500 yards off
    D.UI.PlaceMinimapMark()
    truthy(not mark:IsShown(), "hidden beyond the minimap's reach: no arrow at the edge")
    Stub.player.x = q.pos[2] - 0.1
    D.UI.PlaceMinimapMark()
    truthy(mark:IsShown(), "back when close again")
    D.UI.Mark(q)
    truthy(not mark:IsShown(), "gone when the mark is cleared")
    D.UI.Mark({ id = 999001, map = 1429 })
    truthy(not mark:IsShown(), "a quest with no spot has no minimap mark")
    D.UI.Mark({ id = 999001, map = 1429 })
    Stub.flush()
end)

test("the aside names the journey's quests a giver offers, sits beside the giver's window, and goes with it", function()
    allPicks()
    -- with DialogueUI present the note waits a moment for DialogueUI's own list first, so let that moment pass
    local function show(event) Stub.fire(event) Stub.flush() end
    local c = character({ map = 0 })
    local road = D.Simulate(D.Journey(c), c).used
    local first, second = road[1].id, road[2].id
    Stub.titles[first], Stub.titles[second], Stub.titles[999999] = "First On The Road", "Second On The Road", "Not Ours"
    -- nothing of ours on offer: no note at all
    Stub.gossip = { { questID = 999999 } }
    show("GOSSIP_SHOW")
    truthy(not (DelphiAside and DelphiAside:IsShown()), "no note when none of the quests is on the journey")

    -- DialogueUI's window is showing, on the right of the screen
    DUIQuestFrame = Stub.new("Frame")
    rawset(DUIQuestFrame, "_left", 900)
    Stub.gossip = { { questID = 999999 }, { questID = second }, { questID = first }, { questID = Stub.SECRET } }
    show("GOSSIP_SHOW")
    truthy(DelphiAside and DelphiAside:IsShown(), "shown")
    eq(#DelphiAside.quests, 2, "only the two that are on the journey")
    eq(DelphiAside.rows[1]:GetText(), "Second On The Road")
    eq(DelphiAside.rows[2]:GetText(), "First On The Road")
    truthy(not DelphiAside.rows[3]:IsShown(), "nothing else on it")
    for _, row in ipairs(DelphiAside.rows) do truthy(not tostring(row:GetText()):find("Not Ours"), "a quest that is not on the journey is not named") end
    eq(DelphiAside._point[2], DUIQuestFrame, "placed beside DialogueUI's window")
    -- Seen in game: DialogueUI fades the game's whole interface out, and the note, attached to it, was invisible.
    eq(DelphiAside._parent, DUIQuestFrame, "attached to DialogueUI's window, not to the interface DialogueUI fades out")
    eq(DelphiAside._point[1], "TOPRIGHT", "on its left, since that window is on the right of the screen")
    eq(rawget(DelphiAside, "_scripts").OnMouseDown, nil, "it takes no clicks")

    -- the quest the player marked comes first, with the mark
    DelphiFrame:Show()
    D.UI.Mark({ id = first, map = 0 })
    show("GOSSIP_SHOW")
    truthy(DelphiAside.rows[1]:GetText():find("First On The Road", 1, true) and DelphiAside.rows[1]:GetText():find("OraclePriest_Clairvoyance", 1, true), "the marked quest first, marked")
    D.UI.Mark({ id = first, map = 0 })
    Stub.flush()
    DelphiFrame:Hide()

    Stub.fire("GOSSIP_CLOSED")
    truthy(not DelphiAside:IsShown(), "gone when the giver's window closes")

    -- The rule: a giver with one quest often opens straight onto it, and then the note is not needed. Nor is it
    -- once the player has opened one quest from a list. It is for choosing, and there is nothing left to choose.
    Stub.offerOnScreen = first
    Stub.fire("QUEST_DETAIL")
    truthy(not DelphiAside:IsShown(), "no note on a single quest's own page, even one on the journey")
    truthy(DelphiDB.seen.offered[first], "though the offer is still recorded")
    -- But a selection window with one quest on it does get the note (seen in game: a giver's window listed
    -- only one quest, and the note was looked for and was not there).
    Stub.gossip = { { questID = first } }
    show("GOSSIP_SHOW")
    truthy(DelphiAside:IsShown(), "a list of one still gets the note")
    eq(DelphiAside.rows[1]:GetText(), "First On The Road", "naming the quest")
    eq(DelphiAside.head:GetText(), "ON YOUR ODYSSEY")
    Stub.gossip = { { questID = 999999 } }
    show("GOSSIP_SHOW")
    truthy(not DelphiAside:IsShown(), "and a list of one that is not on the journey gets none")
    Stub.gossip = { { questID = 999999 }, { questID = second }, { questID = first } }
    show("GOSSIP_SHOW")
    truthy(DelphiAside:IsShown(), "back on a list with a choice")
    Stub.fire("QUEST_DETAIL")
    truthy(not DelphiAside:IsShown(), "gone once the player opens one of them")

    -- every quest on the list is on the journey: nothing to tell apart, so one line and no names
    Stub.gossip = { { questID = second }, { questID = first } }
    show("GOSSIP_SHOW")
    truthy(DelphiAside:IsShown() and DelphiAside.all, "shown as one line")
    eq(DelphiAside.head:GetText(), "ALL ON YOUR ODYSSEY")
    truthy(not DelphiAside.rows[1]:IsShown(), "no names listed")
    Stub.fire("GOSSIP_CLOSED")
    Stub.gossip = { { questID = 999999 }, { questID = second }, { questID = first } }
    show("GOSSIP_SHOW")
    eq(DelphiAside.head:GetText(), "ON YOUR ODYSSEY", "and back to naming them when only some are")
    Stub.fire("GOSSIP_CLOSED")

    -- a giver that opens onto a list; and no event when its window goes
    Stub.greeting = { first, second, 999999 }
    show("QUEST_GREETING")
    truthy(DelphiAside:IsShown(), "shown for a list")
    DUIQuestFrame:Hide()
    DelphiAside._scripts.OnUpdate(DelphiAside, 1)
    truthy(not DelphiAside:IsShown(), "gone when the giver's window is no longer on screen, event or no event")

    -- the game's own window, on the left of the screen
    DUIQuestFrame = nil
    QuestFrame = Stub.new("Frame")
    rawset(QuestFrame, "_left", 20)
    show("QUEST_GREETING")
    eq(DelphiAside._point[2], QuestFrame, "beside the game's own window when DialogueUI is not there")
    eq(DelphiAside._parent, UIParent, "and attached to the game's interface again")
    eq(DelphiAside._point[1], "TOPLEFT", "on its right")
    Stub.fire("QUEST_FINISHED")

    -- many quests: four named, the rest counted
    local many = {}
    for i = 1, 7 do many[i] = road[i].id end
    Stub.greeting = many
    show("QUEST_GREETING")
    truthy(DelphiAside.all, "seven of seven: one line")
    many[8] = 999999
    show("QUEST_GREETING")
    eq(#DelphiAside.quests, 7)
    truthy(DelphiAside.rows[5]:GetText():find("and 3 more", 1, true), "the rest are counted, not listed")
    Stub.fire("QUEST_FINISHED")
    QuestFrame = nil
end)

test("with DialogueUI, the eye goes beside the journey's quests on DialogueUI's own list, and the note stays away", function()
    allPicks()
    local c = character({ map = 0 })
    local road = D.Simulate(D.Journey(c), c).used
    local first, second = road[1].id, road[2].id
    -- DialogueUI's window as its code builds it: a content frame whose children are the rows, each with a kind and a quest id
    DUIQuestFrame = Stub.new("Frame")
    rawset(DUIQuestFrame, "_left", 900)
    DUIQuestFrame.ContentFrame = CreateFrame("Frame", nil, DUIQuestFrame)
    local function row(kind, quest)
        local b = CreateFrame("Button", nil, DUIQuestFrame.ContentFrame)
        b.type, b.questID = kind, quest
        return b
    end
    local ours, theirs, turnIn, chat = row("availableQuest", first), row("availableQuest", 999999), row("activeQuest", second), row("gossip", nil)
    local function markOn(b)
        for _, frame in ipairs(Stub.frames) do if frame._parent == b and frame:IsShown() then return frame end end
    end
    Stub.gossip = { { questID = first }, { questID = 999999 } }
    Stub.fire("GOSSIP_SHOW")
    Stub.flush()
    local mark = markOn(ours)
    truthy(mark, "the journey's quest has the eye beside its row")
    eq(mark._point[1], "RIGHT")
    eq(mark._point[3], "LEFT", "just left of the row, wherever DialogueUI draws it")
    eq(mark.icon._texture, D.UI.ICON)
    truthy(mark.edge and mark.edge._vertex[1] == 0, "with its thin dark edge")
    truthy(not markOn(theirs), "a quest that is not on the journey has none")
    truthy(not markOn(turnIn), "nor a quest being handed in, even one on the journey")
    truthy(not markOn(chat), "nor a line of conversation")
    truthy(not (DelphiAside and DelphiAside:IsShown()), "and the note is not shown as well")
    eq(#Stub.requestLog, 0, "nothing was asked of the server")

    -- DialogueUI re-uses the row for something else: the mark must not stay on it
    ours.type, ours.questID = "gossip", nil
    theirs.type, theirs.questID = "availableQuest", second
    D.UI.EnsureRowWatch()
    local watch = D.UI.rowWatch
    truthy(watch and watch._scripts.OnUpdate, "a clock runs while DialogueUI's window is up")
    watch._scripts.OnUpdate(watch, 1)
    truthy(not markOn(ours), "gone from the re-used row")
    truthy(markOn(theirs), "and on the row that now offers a journey quest")
    theirs:Hide()
    watch._scripts.OnUpdate(watch, 1)
    truthy(not markOn(theirs) or not theirs:IsShown(), "a hidden row is not marked")

    -- DialogueUI's list cannot be read (a later version built differently): the note stands in, attached to its window
    DUIQuestFrame.ContentFrame = nil
    Stub.gossip = { { questID = first }, { questID = 999999 } }
    Stub.fire("GOSSIP_SHOW")
    truthy(not (DelphiAside and DelphiAside:IsShown()), "not at once: DialogueUI's list is given a moment first")
    Stub.flush()
    truthy(DelphiAside:IsShown(), "then the note stands in")
    eq(DelphiAside._parent, DUIQuestFrame)
    Stub.fire("GOSSIP_CLOSED")
    DUIQuestFrame = nil
end)

test("DialogueUI is checked before it is touched, and the plain note stands in when it has changed", function()
    -- What is expected of DialogueUI's frame is tested before anything is changed. If the test fails, the plain note
    -- is shown instead, still beside DialogueUI's window.
    allPicks()
    local c = character({ map = 0 })
    local road = D.Simulate(D.Journey(c), c).used
    local first, second = road[1].id, road[2].id
    Stub.titles[first], Stub.titles[second] = "First On The Road", "Second On The Road"
    local function window()
        DUIQuestFrame = Stub.new("Frame")
        rawset(DUIQuestFrame, "_left", 900)
        DUIQuestFrame.ContentFrame = CreateFrame("Frame", nil, DUIQuestFrame)
    end
    local function row(fields)
        local b = CreateFrame("Button", nil, DUIQuestFrame.ContentFrame)
        for k, v in pairs(fields) do b[k] = v end
        return b
    end
    local function touched(b)
        for _, frame in ipairs(Stub.frames) do if frame._parent == b then return true end end
        return false
    end
    local function offer()
        Stub.gossip = { { questID = first }, { questID = 999999 } }
        Stub.fire("GOSSIP_SHOW")
        Stub.flush()
    end
    local function said(text)
        for _, line in ipairs(Stub.chat) do if line:find(text, 1, true) then return true end end
        return false
    end
    D.UI.dialogueUI.told = false
    Stub.chat = {}

    -- 1. Its rows no longer say what kind they are (the field was renamed): nothing is attached to any row.
    window()
    local a, b = row({ kind = "availableQuest", questID = first }), row({ kind = "availableQuest", questID = 999999 })
    offer()
    truthy(not touched(a) and not touched(b), "no row is touched when the rows are not as expected")
    truthy(DelphiAside:IsShown(), "the plain note stands in")
    eq(DelphiAside._parent, DUIQuestFrame, "attached to DialogueUI's window, which is still what it was")
    eq(DelphiAside._point[2], DUIQuestFrame, "and placed beside it")
    eq(DelphiAside.rows[1]:GetText(), "First On The Road")
    truthy(said("DialogueUI's quest list is not built the way Delphi knows"), "and it says so, once")
    eq(DelphiDB.interop.dialogueUI.state, "naming them beside its window", "what was found is kept for the self-check")
    truthy(DelphiDB.interop.dialogueUI.why:find("on offer", 1, true), DelphiDB.interop.dialogueUI.why)
    Stub.fire("GOSSIP_CLOSED")

    -- 2. Its rows no longer carry the quest at all: the same, and it is not said a second time.
    Stub.chat = {}
    window()
    a = row({ type = "availableQuest", quest = first })
    offer()
    truthy(not touched(a), "no row is touched")
    truthy(DelphiAside:IsShown())
    truthy(not said("DialogueUI's quest list"), "said once a session, not every time")
    Stub.fire("GOSSIP_CLOSED")

    -- 3. Its rows are as expected but are not the quests the game offered: not trusted, and nothing said (it is not DialogueUI that changed).
    window()
    a = row({ type = "availableQuest", questID = 424242 })
    offer()
    truthy(not touched(a), "a list that does not account for the game's own offer is not marked")
    truthy(DelphiAside:IsShown())
    eq(DelphiDB.interop.dialogueUI.why, "its rows do not match the quests the game offered")
    Stub.fire("GOSSIP_CLOSED")

    -- 4. Its list is drawn late: the note stands in, then gives way once the rows are there and pass.
    window()
    a = row({ type = "availableQuest", questID = first })
    a:Hide()
    offer()
    truthy(DelphiAside:IsShown(), "not drawn yet: the note for now")
    truthy(not touched(a))
    a:Show()
    local watch = D.UI.rowWatch
    watch._scripts.OnUpdate(watch, 1)
    truthy(touched(a), "once the rows are there and pass the check, the row is marked")
    truthy(not DelphiAside:IsShown(), "and the note gives way")
    eq(DelphiDB.interop.dialogueUI.state, "marking its rows")
    Stub.fire("GOSSIP_CLOSED")
    truthy(not D.UI.dialogueUI.trusted, "when the window goes, the list must pass again next time")

    -- 5. Even its window is not a frame any more: the note still shows, attached to nothing, so DialogueUI's fade cannot hide it.
    DUIQuestFrame = { ContentFrame = {} }
    offer()
    truthy(DelphiAside:IsShown(), "the note still shows")
    eq(DelphiAside._parent, nil, "attached to nothing: the game's interface is faded out while DialogueUI is up")
    eq(DelphiDB.interop.dialogueUI.state, "naming them at the top of the screen")
    Stub.fire("GOSSIP_CLOSED")

    -- and without DialogueUI nothing of this applies
    DUIQuestFrame = nil
    QuestFrame = Stub.new("Frame")
    offer()
    eq(DelphiAside._parent, UIParent)
    Stub.fire("GOSSIP_CLOSED")
    QuestFrame = nil
    D.UI.dialogueUI.told = false
end)

test("the pin shows on the continent map too, where the game places the zone", function()
    D.UI.Open()
    local q = markable()
    Stub.worldMapID = 1414                                      -- the player's map is open on the continent
    WorldMapFrame:Show()
    Stub.rect[q.pos[1]] = { 0.2, 0.4, 0.5, 0.7 }                -- as GetMapRectOnMap answers for any wider map in the stand-in
    D.UI.Mark(q)
    local canvas, pin = WorldMapFrame:GetCanvas(), nil
    for _, frame in ipairs(Stub.frames) do if frame._parent == canvas and frame ~= D.UI.MarkedArea() then pin = frame end end
    truthy(pin and pin:IsShown(), "shown on the wider map")
    truthy(math.abs(pin._point[4] - 1000 * (0.2 + q.pos[2] * 0.2)) < 1e-9 and math.abs(pin._point[5] + 600 * (0.5 + q.pos[3] * 0.2)) < 1e-9, "inside the zone's place on it")
    Stub.noRect[q.pos[1]] = true
    Stub.runHooks(WorldMapFrame, "OnMapChanged")
    truthy(not pin:IsShown(), "hidden on a map the zone is not part of")
    D.UI.Mark(q)
    Stub.flush()
end)

test("a later step of a run gets no nameplate mark while the step before it is still to do", function()
    allPicks()
    Stub.player.level = 20
    D.roadStale = true
    local road = D.Road()
    local by = {}
    for id in pairs(road) do
        local g = REAL.quests[id].gv
        if g then by[g] = (by[g] or 0) + 1 end
    end
    local step
    for _, q in ipairs(D.roadView.used) do
        local r = REAL.quests[q.id]
        if q.prev and r.gv and not r.po and not r.pa and by[r.gv] == 1 and (r.m or r.l - 3) <= 20 and r.l <= 22 then step = q break end
    end
    truthy(step, "a later step within reach, with no prerequisites on record, whose giver gives nothing else on the road")
    local function badgeOn(plate)
        for _, frame in ipairs(Stub.frames) do if frame._parent == plate and frame:IsShown() then return frame end end
    end
    local plate = Stub.new("Frame")
    Stub.plates = { nameplate1 = plate }
    Stub.units = { nameplate1 = ("Creature-0-1-0-1-%d-00001"):format(REAL.quests[step.id].gv) }
    Stub.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    truthy(not badgeOn(plate), "not marked while the step before is to do: " .. step.id .. " after " .. step.prev.id)
    Stub.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    Stub.fire("QUEST_TURNED_IN", step.prev.id, 0, 0)
    Stub.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    truthy(badgeOn(plate), "marked once the step before is handed in")
    Stub.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    Stub.flush()
end)

test("where QuestieDB says what must be done first, the nameplate mark waits for exactly that", function()
    allPicks()
    Stub.player.level = 20
    D.roadStale = true
    local road = D.Road()
    local by = {}
    for id in pairs(road) do
        local g = REAL.quests[id].gv
        if g then by[g] = (by[g] or 0) + 1 end
    end
    local id, need
    for qid in pairs(road) do
        local r = REAL.quests[qid]
        local step = D.roadSteps[qid]
        if r.po and #r.po == 1 and not r.pa and r.gv and by[r.gv] == 1 and (r.m or r.l - 3) <= 20 and r.l <= 22
            and not (step and step.prev) and (not id or qid < id) then id, need = qid, r.po[1] end
    end
    truthy(id, "a quest within reach that waits on one other, which is not the step before it in a run")
    local function badgeOn(plate)
        for _, frame in ipairs(Stub.frames) do if frame._parent == plate and frame:IsShown() then return frame end end
    end
    local plate = Stub.new("Frame")
    Stub.plates = { nameplate1 = plate }
    Stub.units = { nameplate1 = ("Creature-0-1-0-1-%d-00001"):format(REAL.quests[id].gv) }
    Stub.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    truthy(not badgeOn(plate), "not marked before " .. need .. " is done: " .. id)
    Stub.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    Stub.completed[need] = true
    D.roadStale = true
    Stub.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    truthy(badgeOn(plate), "marked once it is")
    Stub.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    Stub.flush()
end)

test("a quest giver with a journey quest still to pick up gets Delphi's mark on its nameplate", function()
    allPicks()
    local c = character({ map = 0 })
    local road = D.Simulate(D.Journey(c), c).used
    local quest, npc
    for _, q in ipairs(road) do if REAL.quests[q.id].gv then quest, npc = q.id, REAL.quests[q.id].gv break end end
    truthy(npc, "a quest on the road whose giver is on record")
    local function badgeOn(plate)
        for _, frame in ipairs(Stub.frames) do if frame._parent == plate and frame:IsShown() then return frame end end
    end
    local plateA, plateB, plateC = Stub.new("Frame"), Stub.new("Frame"), Stub.new("Frame")
    Stub.plates = { nameplate1 = plateA, nameplate2 = plateB, nameplate3 = plateC }
    Stub.units = { nameplate1 = ("Creature-0-1-0-1-%d-00001"):format(npc), nameplate2 = "Creature-0-1-0-1-999999-00002", nameplate3 = Stub.SECRET }
    Stub.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    Stub.fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
    Stub.fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
    local badge = badgeOn(plateA)
    truthy(badge, "the giver is marked")
    eq(badge._point[2], plateA, "on its own nameplate")
    eq(badge.icon._texture, D.UI.ICON, "Delphi's own mark, not a recoloured copy of the game's")
    -- Seen in game as speckle when the whole icon was squeezed into the mark: only the middle of the picture is used.
    local coords = badge.icon._coords
    truthy(coords and coords[2] - coords[1] <= 0.75 and coords[4] - coords[3] <= 0.75, "the picture's border and corners are left off, so it reads")
    -- At 20 it was too small to see; at 34 it nearly hid the name from a distance. A quarter off 34.
    truthy(badge:GetWidth() >= 24 and badge:GetWidth() <= 28, "large enough to see, small enough not to crowd the name: " .. badge:GetWidth())
    truthy(math.abs((coords[1] + coords[2]) / 2 - 0.5) < 1e-9 and math.abs((coords[3] + coords[4]) / 2 - 0.5) < 1e-9, "and it is the middle")
    -- Seen in game squashed and smeared: the older SetMask call overrides the crop. The circle must come from a mask texture.
    eq(badge.icon._oldMask, nil, "the older mask call is not used")
    eq(badge.icon._masks, 1, "one mask texture cuts it to a circle")
    eq(badge.icon._mask._texture, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
    eq(badge.icon._mask._allPoints, badge.icon, "laid exactly over the picture")
    -- First seen in game sitting on top of the game's own "!", which floats over the middle of the name.
    eq(badge._point[1], "CENTER")
    eq(badge._point[3], "TOPRIGHT", "at the nameplate's corner, clear of the game's mark")
    truthy(badge._point[4] < 0 and badge._point[5] > 0, "tucked just inside the corner")
    eq(rawget(badge, "_scripts").OnMouseDown, nil, "it takes no clicks")
    truthy(not badgeOn(plateB), "a creature with nothing for the journey is not marked")
    truthy(not badgeOn(plateC), "nor one the game will not identify")
    eq(DelphiDB.plates.seen, 3)
    eq(DelphiDB.plates.readable, 2)
    eq(DelphiDB.plates.badged, 1)
    eq(#Stub.requestLog, 0, "nothing was asked of the server")

    -- picked up: the mark goes
    Stub.log = { quest }
    local others = 0
    for _, id in ipairs((function() local list = {} for qid, q in pairs(REAL.quests) do if q.gv == npc then list[#list + 1] = qid end end return list end)()) do
        if id ~= quest then Stub.log[#Stub.log + 1] = id others = others + 1 end
    end
    Stub.fire("QUEST_ACCEPTED", quest)
    Stub.flush()
    truthy(not badgeOn(plateA), "gone once its journey quests are in the log")
    Stub.log = {}
    Stub.fire("QUEST_REMOVED", quest)
    Stub.flush()
    truthy(badgeOn(plateA), "back if the quest is dropped")

    -- the picks change so that nothing of this giver's is on the journey
    pick()
    Stub.fire("QUEST_REMOVED", 1)
    Stub.flush()
    truthy(not badgeOn(plateA) or REAL.quests[quest].rc ~= nil, "gone when the journey no longer includes its quests")
    allPicks()
    Stub.fire("QUEST_REMOVED", 1)
    Stub.flush()
    truthy(badgeOn(plateA), "and back when it does")

    -- the nameplate leaves the screen and is handed to another creature
    Stub.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    truthy(not badgeOn(plateA), "gone with the nameplate")
    Stub.units.nameplate1 = "Creature-0-1-0-1-999998-00003"
    Stub.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    truthy(not badgeOn(plateA), "the next creature to use that nameplate does not inherit the mark")
    Stub.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    Stub.fire("NAME_PLATE_UNIT_REMOVED", "nameplate2")
    Stub.fire("NAME_PLATE_UNIT_REMOVED", "nameplate3")
end)

test("Delphi never opens the game's map itself", function()
    D.UI.Open()
    WorldMapFrame:Hide()
    Stub.worldMapID = nil
    local q = markable()
    D.UI.Mark(q)
    Stub.flush()
    truthy(not WorldMapFrame:IsShown(), "the game's map stays closed")
    eq(Stub.worldMapID, nil)
    D.UI.Mark(q)
end)




test("what a quest giver offers is recorded when you talk to them, and nothing is asked of the server for it", function()
    Stub.player.x, Stub.player.y = 0.3333, 0.4444
    -- The client knows the name of any quest a giver is offering, so showing one of them beside the window asks for nothing.
    for _, id in ipairs({ 62, 63, 64, 1221, 1069, 866 }) do Stub.titles[id] = "Quest " .. id end
    Stub.gossip = { { questID = 62, title = "Offered", questLevel = 7 }, { questID = Stub.SECRET }, { questID = 0 } }
    Stub.fire("GOSSIP_SHOW")
    local row = DelphiDB.seen.offered[62]
    truthy(row, "recorded")
    eq(row.speakerID, 240, "who offers it")
    eq(row.map, 1429)
    eq(row.x, 0.3333)
    eq(row.side, "Alliance", "and which side was offered it")
    local n = 0
    for _ in pairs(DelphiDB.seen.offered) do n = n + 1 end
    eq(n, 1, "a secret or empty id is skipped")
    Stub.offerOnScreen = 63
    Stub.fire("QUEST_DETAIL")
    truthy(DelphiDB.seen.offered[63], "the offer on screen is recorded too")
    Stub.fire("QUEST_ACCEPTED", 64)
    Stub.offerOnScreen = 64
    Stub.fire("QUEST_DETAIL")
    eq(DelphiDB.seen.offered[64], nil, "a quest already accepted is not recorded again as an offer")
    -- a giver that opens onto a list: every quest on it is recorded without the player clicking into any
    Stub.greeting = { 1221, 1069, Stub.SECRET, 866 }
    Stub.fire("QUEST_GREETING")
    truthy(DelphiDB.seen.offered[1221] and DelphiDB.seen.offered[1069] and DelphiDB.seen.offered[866], "all three of the giver's quests")
    eq(DelphiDB.seen.offered[866].speakerID, 240)
    eq(#Stub.requestLog, 0, "none of this asked the server for anything")
    eq(#Stub.asked, 0)
end)







test("the list of questions holds no call that changes the game", function()
    -- read the source: every C_QuestLog call the addon makes anywhere must be a question, never an instruction
    local banned = { "AddQuestWatch", "RemoveQuestWatch", "SetSelectedQuest", "AbandonQuest", "SetAbandonQuest", "AddWorldQuestWatch", "RemoveWorldQuestWatch",
        "SetSuperTrackedQuestID", "SetQuestIsSuperTracked", "SetSearchToQuestID", "DrawBlob", "ShowQuestOffer", "ShowQuestComplete", "AcceptQuest", "CompleteQuest",
        "SelectAvailableQuest", "SelectActiveQuest", "SelectGossipOption", "QuestLogPushQuest",
        -- calls the game reserves to its own code: using one gets the addon blocked with an error on the player's screen
        "SetPassThroughButtons", "SetPropagateMouseClicks", "SetMouseClickEnabled", "SetMouseMotionEnabled" }
    for _, file in ipairs({ "Core.lua", "Route.lua", "UI.lua", "Picker.lua", "Map.lua" }) do
        local f = assert(io.open("Delphi/" .. file))
        local source = f:read("*a"):gsub("%-%-[^\n]*", "")
        f:close()
        for _, name in ipairs(banned) do truthy(not source:find("[.:%s(]" .. name .. "%s*%("), file .. " calls " .. name) end
    end
end)


---------------------------------------------------------------------------------------------------------------
-- The quest list by the game's quest tracker
---------------------------------------------------------------------------------------------------------------
---------------------------------------------------------------------------------------------------------------
-- Whose journey it is
---------------------------------------------------------------------------------------------------------------
-- Log in as a character: the game's id for it, its level, and who it is.
local function enter(guid, level, faction, race, class)
    Stub.player.guid, Stub.player.level = guid, level
    Stub.player.faction, Stub.player.raceToken, Stub.player.classToken = faction or "Horde", race or "Scourge", class or "WARLOCK"
    Stub.fire("ADDON_LOADED", "Delphi")
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    D.roadStale = true
end
local function picked()
    local labels = {}
    for label, on in pairs(D.me.picks) do if on then labels[#labels + 1] = label end end
    table.sort(labels)
    return table.concat(labels, " + ")
end

test("picks belong to a character; a new character does not come into the world with another's journey", function()
    local A, B, C = "Player-1-0000AAAA", "Player-1-0000BBBB", "Player-1-0000CCCC"
    local mine, theirs = REAL.topics[1][2][1][1], REAL.topics[2][2][1][1]
    -- An account from before picks were kept per character: one set for everyone, an Odyssey they came from, and what
    -- one character had been told about its professions.
    DelphiDB = { picks = { [mine] = true }, odyssey = "The Long Way", odysseys = { ["The Long Way"] = { picks = { [mine] = true }, saved = 1 } },
        toldTier = { ["Cooking:Expert"] = true }, welcomed = true }
    -- The character who was following them (well past its first levels) keeps them.
    enter(A, 33)
    eq(picked(), mine, "the character who was on that journey keeps its picks")
    eq(D.me.odyssey, "The Long Way", "and the Odyssey they came from")
    truthy(D.me.toldTier and D.me.toldTier["Cooking:Expert"], "and is not told again of a profession tier it knows about")
    truthy(D.me.picks ~= DelphiDB.picks, "as a copy of its own")
    eq(DelphiDB.picks[mine], true, "(the account's old picks are left in the file, for the next old character)")
    -- A character just made starts with no picks, and not with another character's journey.
    enter(B, 1, "Alliance", "Human", "PALADIN")
    eq(picked(), "", "a new character starts with no picks")
    eq(D.me.odyssey, nil, "with no Odyssey")
    eq(D.me.toldTier, nil)
    -- What one character picks is nothing to the other.
    D.me.picks = { [theirs] = true }
    enter(A, 33)
    eq(picked(), mine, "the first character's picks are as it left them")
    D.me.picks[theirs] = true
    enter(B, 2, "Alliance", "Human", "PALADIN")
    eq(picked(), theirs, "and so are the second's, across logins")
    -- Replaying from the beginning is one character's choice too.
    D.SetReplay(true)
    eq(D.me.replay, true)
    enter(A, 33)
    eq(D.me.replay, nil, "one character replaying does not put another back at level 1")
    enter(B, 2, "Alliance", "Human", "PALADIN")
    eq(D.me.replay, true)
    D.SetReplay(false)
    -- An older character met for the first time takes the account's old picks too: it was following them.
    enter(C, 20, "Horde", "Orc", "WARRIOR")
    eq(picked(), mine, "an older character met for the first time takes the old picks")
    D.me.picks = {}
    enter(A, 33)
    truthy(picked():find(mine, 1, true), "as its own copy: clearing them there clears nothing here")
    -- On an account with no old picks, every character starts with none, whatever its level.
    DelphiDB = nil
    enter(A, 40)
    eq(picked(), "")
    -- If the game does not yet say who the character is when the saved data loads, nothing is decided until login.
    DelphiDB = { picks = { [mine] = true } }
    Stub.player.guid, Stub.player.level = Stub.SECRET, 33
    Stub.fire("ADDON_LOADED", "Delphi")
    truthy(D.me and D.me.picks, "there are picks to read meanwhile")
    eq(next(DelphiDB.chars), nil, "kept under no name")
    Stub.player.guid = A
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    eq(picked(), mine, "and at login the character is met properly")
end)

test("Odysseys belong to the account, and the same Odyssey gives each character its own road", function()
    local function has(list, value) for _, v in ipairs(list) do if v == value then return true end end return false end
    local WHO = { { "Player-1-0000AAAA", "Horde", "Scourge", "WARLOCK" }, { "Player-1-0000BBBB", "Alliance", "Human", "PALADIN" },
        { "Player-1-0000CCCC", "Horde", "Orc", "WARRIOR" } }
    DelphiDB = { welcomed = true }
    -- The first character makes an Odyssey of its picks.
    enter(WHO[1][1], 1, WHO[1][2], WHO[1][3], WHO[1][4])
    pick("Mystery", "Undead & plague", REAL.topics[1][2][1][1])
    SlashCmdList["DELPHI"]("odyssey save One For All")
    local roads = {}
    for i, who in ipairs(WHO) do
        enter(who[1], 1, who[2], who[3], who[4])
        if i > 1 then
            local names, current = D.Odysseys()
            truthy(has(names, "One For All") and current == nil, "another character sees the Odyssey, and is not on it until it says so")
            SlashCmdList["DELPHI"]("odyssey load One For All")
        end
        eq(D.me.odyssey, "One For All")
        local c = D.Character()
        local view = D.Simulate(D.Journey(c), c)
        truthy(#view.used > 300, who[3] .. " " .. who[4] .. " has a road")
        local set, classQuests = {}, 0
        for _, item in ipairs(view.used) do
            local q = REAL.quests[item.id]
            set[item.id] = true
            truthy(not ((q.s == "A" or q.s == "H") and q.s ~= c.sideCode), "no quest of the other side: " .. item.id)
            truthy(not q.r or has(q.r, c.race) or has(q.r, c.raceBase), "no quest kept for another race: " .. item.id)
            truthy(not q.cl or has(q.cl, c.class), "no quest kept for another class: " .. item.id)
            truthy(not q.rc or q.rc == c.class, "no other class's own quest: " .. item.id)
            if item.kind == "Class" then classQuests = classQuests + 1 end
        end
        truthy(classQuests > 0, who[4] .. " has its own class quests on the road")
        roads[i] = { set = set, n = #view.used, picks = picked() }
    end
    eq(roads[2].picks, roads[1].picks, "the same picks on each")
    eq(roads[3].picks, roads[1].picks)
    local function shared(a, b)
        local both, sided = 0, 0
        for id in pairs(a.set) do
            if b.set[id] then
                both = both + 1
                local side = REAL.quests[id].s
                if side == "A" or side == "H" then sided = sided + 1 end
            end
        end
        return both, sided
    end
    local both, sided = shared(roads[1], roads[2])
    truthy(both < roads[1].n / 2 and both < roads[2].n / 2, "Horde and Alliance share less than half a road: " .. both)
    eq(sided, 0, "and what they share is open to both sides")
    both = shared(roads[1], roads[3])
    truthy(both > roads[1].n / 2 and both < roads[1].n and both < roads[3].n, "two of one side share most of a road and not all of it: " .. both)
    -- Deleting the Odyssey on one character leaves the others' picks as they are, and they are simply on no Odyssey.
    SlashCmdList["DELPHI"]("odyssey delete One For All")
    enter(WHO[1][1], 1, WHO[1][2], WHO[1][3], WHO[1][4])
    local _, current = D.Odysseys()
    eq(current, nil, "deleted elsewhere: this character is on no Odyssey")
    eq(picked(), roads[1].picks, "and its picks stay")
end)

test("pointing at a level of the bar lists the picks that would add the most quests there", function()
    DelphiDB.welcomed = true
    character({ faction = "Alliance", raceToken = "Human", classToken = "WARRIOR", level = 20 })
    pick("Mystery")
    local c = D.Character()
    local more = D.PicksForLevel(c, 30, 10)
    truthy(#more > 0 and #more <= 10, "up to ten picks")
    for i, entry in ipairs(more) do
        truthy(entry[1] ~= "Mystery", "a pick that is on is not offered")
        truthy(entry[2] > 0 and (i == 1 or entry[2] <= more[i - 1][2]), "most quests first")
    end
    eq(#D.PicksForLevel(c, 30, 3), 3, "as many as asked for")
    -- what the count means: ticking the pick adds that many quests the character could take at that level
    local first, n = more[1][1], more[1][2]
    local function around(level)
        local count = 0
        for _, item in ipairs(D.Journey(D.Character())) do
            local min = (item.min and item.min >= 1 and item.min <= item.lv) and item.min or math.max(1, item.lv - 3)
            if not item.kind and min <= level and item.lv <= level + 2 and level - item.lv <= 5 then count = count + 1 end
        end
        return count
    end
    local before = around(30)
    D.me.picks[first] = true
    eq(around(30) - before, n, "ticking the first adds as many quests around that level as it said")
    for _, entry in ipairs(D.PicksForLevel(c, 30, 10)) do truthy(entry[1] ~= first, "and then it is no longer offered") end
    D.me.picks[first] = nil
    -- in the window: under the level's own lines
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    SlashCmdList["DELPHI"]("")
    Stub.flush()
    -- (the cells of this window: a test further up loads a second copy of the addon, with a bar of its own)
    local function cellFor(level)
        for _, frame in ipairs(Stub.frames) do
            local bar = rawget(frame, "_parent")
            if frame.level == level and frame.fill and bar and rawget(bar, "_parent") == DelphiFrame then return frame end
        end
    end
    local cell = cellFor(30)
    truthy(cell, "the bar has a cell for level 30")
    cell._scripts.OnEnter(cell)
    local tip = table.concat(Stub.tooltip, " / ")
    truthy(tip:find("Picks that would add the most quests here", 1, true), "the tooltip lists them: " .. tip)
    truthy(tip:find(first .. " | " .. n, 1, true), "the first with its count")
    -- a level already behind the character says only what was done there
    cell = cellFor(5)
    cell._scripts.OnEnter(cell)
    truthy(not table.concat(Stub.tooltip, " / "):find("Picks that would add", 1, true), "nothing is offered for a level already passed")
    -- with every pick on there is nothing left to offer
    allPicks()
    eq(#D.PicksForLevel(c, 30, 10), 0)
    DelphiFrame:Hide()
end)

test("the road: a level with more quests than can be done at full XP is overfull", function()
    -- Twenty-four quests of level 10, each worth several levels, for a character of level 10. The first is done at its
    -- own level; it carries the character past the rest, which are done later, for less, or never.
    local function many(n, xp, kind)
        local quests = {}
        for i = 1, n do quests[i] = { id = i, lv = 10, min = 8, xp = xp, map = 1, kind = kind, series = kind and -i or nil } end
        return quests
    end
    local view = simulate(tiny(many(24, 1000000)), 10)
    eq(#view.over, 1, "one level is overfull")
    eq(view.over[1], 10)
    eq(view.of[10], 24, "of the twenty-four quests of that level")
    eq(view.short[10], 23, "all but the first are done too late for full pay, or never")
    -- The same quests, each worth very little: the character does not outgrow them, and nothing is overfull.
    view = simulate(tiny(many(24, 10)), 10)
    eq(#view.over, 0, "quests that do not carry the character past them crowd nothing")
    -- A handful too many is not overfull: it takes fifteen, and a third of the level.
    view = simulate(tiny(many(12, 1000000)), 10)
    eq(#view.over, 0, "a few late quests are not a warning")
    -- Class quests are wanted however late, and are not counted.
    view = simulate(tiny(many(24, 1000000, "Class")), 10)
    eq(#view.over, 0, "class quests do not make a level overfull")
    -- Replaying from the beginning, nothing is outgrown.
    D.me.replay = true
    view = simulate(tiny(many(24, 1000000)), 10)
    D.me.replay = nil
    eq(#view.over, 0, "nothing is overfull while replaying")
end)

test("an overfull road says so, marks the levels, and offers the game's low level quests setting", function()
    DelphiDB.welcomed = true
    character({ faction = "Alliance", raceToken = "Human", classToken = "WARRIOR", level = 1 })
    allPicks()
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    SlashCmdList["DELPHI"]("")
    Stub.flush()
    local function cellFor(level)
        for _, frame in ipairs(Stub.frames) do
            local bar = rawget(frame, "_parent")
            if frame.level == level and frame.fill and bar and rawget(bar, "_parent") == DelphiFrame then return frame end
        end
    end
    local over = D.roadView.over
    truthy(#over > 3, "every pick at once crowds several levels: " .. #over)
    truthy(DelphiFrame.over:IsShown() and not DelphiFrame.legend:IsShown(), "the window says so, where the legend was")
    eq(DelphiFrame.over.text:GetText(), #over .. " levels hold more quests than you can do at full XP")
    local crowded, calm = {}, nil
    for _, level in ipairs(over) do crowded[level] = true end
    for level = 59, 1, -1 do if not crowded[level] then calm = level end end
    truthy(cellFor(over[1]).over:IsShown(), "an overfull level wears a cap")
    truthy(not cellFor(calm).over:IsShown(), "and a level that is not, does not")
    local cell = cellFor(over[1])
    cell._scripts.OnEnter(cell)
    local n, of = D.roadView.short[over[1]], D.roadView.of[over[1]]
    truthy(table.concat(Stub.tooltip, " / "):find(n .. " of the " .. of .. " quests of this level come too late on your road for full XP, or not at all", 1, true),
        "its tooltip says how many of that level's own quests")
    truthy(n >= 15 and n * 3 >= of, "at least fifteen, and a third of the level")
    -- pointing at the line says which levels, why, and what can be done
    DelphiFrame.over._scripts.OnEnter(DelphiFrame.over)
    local tip = table.concat(Stub.tooltip, " / ")
    truthy(tip:find("Overfull levels: " .. D.Ranges(over), 1, true), "which levels: " .. tip)
    truthy(tip:find("Untick a pick to thin them out", 1, true) and tip:find("low level quests", 1, true), "and what can be done")

    -- The offer comes up by itself, over the window: yes, or no and stop asking. Nothing is changed for the asking.
    local prompt = D.UI.overfullPrompt      -- (not by its global name: the second copy of the addon another test loads makes one too)
    truthy(prompt and prompt:IsShown(), "the offer is put to the player without being looked for")
    eq(prompt._parent, DelphiFrame, "over Delphi's own window")
    eq(prompt.title:GetText(), "Overfull levels: " .. D.Ranges(over))
    truthy(prompt.body:GetText():find("for less XP", 1, true) and prompt.ask:GetText():find("low level quests setting", 1, true), "it says what it means")
    eq(prompt.yes:GetText(), "Yes, turn it on")
    eq(prompt.no:GetText(), "No, and stop asking")
    eq(#Stub.trackingCalls, 0, "and the game's setting is as it was")
    -- no, and stop asking: it goes, and does not come back by itself, on this character or another
    prompt.no:Click()
    truthy(not prompt:IsShown() and DelphiDB.noLowLevelOffer == true, "a no is remembered")
    D.roadStale = true
    D.UI.Update()
    truthy(not prompt:IsShown(), "it does not come back as the road is drawn again")
    truthy(DelphiFrame.over:IsShown(), "the line under the bar still says the road is overfull")
    -- the line brings it back when the player asks
    Stub.chat = {}
    DelphiFrame.over:Click()
    truthy(prompt:IsShown(), "a click on the line is the player asking")
    prompt.yes:Click()
    truthy(not prompt:IsShown(), "a yes closes it")
    eq(#Stub.trackingCalls, 1, "and the setting is switched on")
    truthy(Stub.trackingCalls[1][1] == 2 and Stub.trackingCalls[1][2] == true and not Stub.lowLevelHidden, "the game's low level quests setting")
    truthy(Stub.chat[#Stub.chat]:find("is now on", 1, true), "and chat says so")
    eq(D.me.lowLevelByDelphi, nil, "it is the player's setting now: turning replay off later will not switch it off")
    -- with the setting on there is nothing to offer
    DelphiDB.noLowLevelOffer = nil
    D.roadStale = true
    D.UI.Update()
    truthy(not prompt:IsShown(), "not offered when it is on already")
    DelphiFrame.over:Click()
    truthy(not prompt:IsShown() and Stub.chat[#Stub.chat]:find("already on", 1, true), "a click then says it is on")
    eq(#Stub.trackingCalls, 1)
    -- a game with no such setting: nothing to offer; a click says so, and how to do it by hand
    Stub.noTracking = true
    DelphiFrame.over:Click()
    truthy(not prompt:IsShown() and Stub.chat[#Stub.chat]:find("could not find the game's low level quests setting", 1, true))
    Stub.noTracking = false
    -- with the setting off again and no "stop asking", it is offered; and it goes when the road is no longer overfull
    Stub.lowLevelHidden = true
    D.roadStale = true
    D.UI.Update()
    truthy(prompt:IsShown(), "offered again once the setting is off and nobody said stop")

    -- a road of two picks is not overfull: the legend is back and no level wears a cap
    pick("Mystery", "Undead & plague")
    D.roadStale = true
    D.UI.Update()
    eq(#D.roadView.over, 0)
    truthy(DelphiFrame.legend:IsShown() and not DelphiFrame.over:IsShown(), "no warning, and the legend is back")
    truthy(not cellFor(over[1]).over:IsShown(), "no cap")
    truthy(not prompt:IsShown(), "and the offer goes with the reason for it")
    DelphiFrame:Hide()
end)

test("the road: a lower quest next door comes before the quests at hand; one across the sea waits", function()
    -- Level 33, standing in zone 1 with two quests of that level. Zone 2 is next door, zone 3 across the sea; each
    -- holds an old step (27) of a story whose next step (33) is still wanted.
    local function road(old)
        return simulate(tiny({ { id = 1, lv = 33, map = 1 }, { id = 2, lv = 33, map = 1 },
            { id = 3, lv = old, map = 2, series = 1, order = 1 }, { id = 4, lv = 33, map = 2, series = 1, order = 2 },
            { id = 5, lv = old, map = 3, series = 2, order = 1 }, { id = 6, lv = 33, map = 3, series = 2, order = 2 } }), 33)
    end
    local view = road(27)
    eq(view.used[1].id, 3, "the old step next door is first on the road")
    eq(view.legs[1].map, 2)
    eq(view.used[2].id, 4, "and its story goes on while you are there")
    eq(view.legs[2].map, 1, "then the quests that were at hand")
    eq(view.legs[3].map, 3, "and last the old step across the sea: not worth the crossing while there is more to do here")
    eq(#view.used, 6, "all six are on the road")
    -- two levels lower next door is worth the walk; across the sea it still waits
    view = road(31)
    eq(view.legs[1].map, 2, "two levels lower next door comes first")
    eq(view.legs[#view.legs].map, 3, "the one across the sea still waits")
    -- one level lower is close enough: the quests at hand come first
    view = road(32)
    eq(view.legs[1].map, 1, "a level lower is no reason to leave")
    eq(view.used[1].lv, 33)
    eq(view.legs[2].map, 2)
end)

test("the road: a stop ends before its quests get well above a lower one next door", function()
    -- Level 34 in zone 1: a 34 and a 36 here, a 33 next door in zone 2. A level lower is no reason to leave, so the 34
    -- comes first; the 36 waits until the 33 next door is done.
    local view = simulate(tiny({ { id = 1, lv = 34, map = 1 }, { id = 3, lv = 36, map = 1 }, { id = 4, lv = 33, map = 2 } }), 34)
    local at = {}
    for i, q in ipairs(view.used) do at[q.id] = i end
    eq(at[1], 1, "the 34 at hand first")
    truthy(at[4] < at[3], "the 33 next door before the 36 here: " .. tostring(at[4]) .. ", " .. tostring(at[3]))
end)

-- The game's tracker as the list needs it: a frame, its background ending where its last block ends, its heading.
local function gameTracker()
    local game = Stub.new("Frame")
    game._parent, game._w = UIParent, 260
    rawset(game, "_left", 1000)
    game.NineSlice, game.Header = Stub.new("Frame"), Stub.new("Frame")
    game.NineSlice._parent, game.Header._parent = game, game
    rawset(game.NineSlice, "_left", 970)
    rawset(game.NineSlice, "_bottom", 500)
    game.folded = false
    game.IsCollapsed = function(self) return self.folded end
    _G.ObjectiveTrackerFrame = game
    return game
end
local function login()
    Stub.fire("PLAYER_LOGIN")
    Stub.flush()
    return DelphiQuestList
end
-- A stand-in for the game's context menu: what was put on it.
local function menus()
    local shown = {}
    _G.MenuUtil = { CreateContextMenu = function(owner, build)
        local root = { items = {} }
        function root:CreateTitle(text) self.title = text end
        function root:CreateCheckbox(text, get, set) self.items[#self.items + 1] = { text = text, get = get, set = set } end
        function root:CreateButton(text, fn) self.items[#self.items + 1] = { text = text, fn = fn } end
        build(owner, root)
        shown[#shown + 1] = root
    end }
    return shown
end

test("the quest list shows the next quests of the road, and a click marks one as a click in the window does", function()
    allPicks()
    local list = login()
    truthy(list and list:IsShown(), "it is there by itself, with the window shut")
    truthy(not (DelphiFrame and DelphiFrame:IsShown()) or DelphiDB.welcomed, "(the window is not what brought it)")
    if DelphiWelcome then DelphiWelcome:Hide() end
    if DelphiFrame then DelphiFrame:Hide() end
    local road = D.roadView.used
    truthy(#road >= 5, "the road has quests")
    eq(#list.Rows, 5, "five lines")
    for i = 1, 5 do
        local row = list.Rows[i]
        eq(row.quest.id, road[i].id, "line " .. i .. " is the road's quest " .. i)
        truthy(row:IsShown() and row.Detail:GetText():find(tostring(road[i].lv), 1, true), "with its level")
        eq(row.Icon._texture, "Interface\\GossipFrame\\AvailableQuestIcon", "not picked up yet: the game's own mark for that")
    end
    eq(list.Header.Text:GetText(), "Next on your odyssey")
    -- laid out as the game's tracker lays out a quest: each line hangs from the one above and is as tall as its text
    eq(list.Rows[1]._point[2], list.Header, "the first line hangs from the heading")
    eq(list.Rows[3]._point[2], list.Rows[2], "each other line from the line above")
    eq(list.Rows[1]:GetHeight(), 12 + 3 + 12, "a line is as tall as its two lines of text")
    eq(list:GetHeight(), 26 + 6 + 27 + 4 * (8 + 27), "and the list as tall as what it holds")
    -- a larger text size (the tracker's fonts follow the size chosen in Edit Mode) makes lines taller, never crowded
    rawset(list.Rows[2].Text, "_stringH", 18)
    rawset(list.Rows[2].Detail, "_stringH", 18)
    D.UI.RefreshQuestList()
    eq(list.Rows[2]:GetHeight(), 18 + 3 + 18, "taller text, taller line")
    eq(list:GetHeight(), 26 + 6 + 27 + 4 * (8 + 27) + 12, "and the lines under it move down with it")
    rawset(list.Rows[2].Text, "_stringH", nil)
    rawset(list.Rows[2].Detail, "_stringH", nil)

    -- the same quests the window lists
    SlashCmdList["DELPHI"]("")
    Stub.flush()
    for i = 1, 5 do eq(list.Rows[i].quest.id, D.roadView.used[i].id, "still the road's, with the window open") end
    DelphiFrame:Hide()

    -- a click marks where the quest starts; the same quest again clears the mark
    local second = list.Rows[2].quest
    list.Rows[2]:Click()
    Stub.flush()
    eq(D.UI.MarkedQuest() and D.UI.MarkedQuest().id, second.id, "marked")
    truthy(list.Rows[2].Selected:IsShown() and not list.Rows[1].Selected:IsShown(), "and its line is lit")
    list.Rows[2].IconButton:Click()
    eq(D.UI.MarkedQuest(), nil, "the icon is the same click: the mark is cleared")
    truthy(not list.Rows[2].Selected:IsShown())
    list.Rows[1]._scripts.OnEnter(list.Rows[1])
    truthy(table.concat(Stub.tooltip, " / "):find("Click to mark where this quest starts.", 1, true), "pointing at a line says what a click does")

    -- a quest in the log says so
    Stub.log = { road[1].id }
    D.Refresh()
    Stub.flush()
    local found
    for _, row in ipairs(list.Rows) do if row:IsShown() and row.quest.id == road[1].id then found = row end end
    if found then
        eq(found.Icon._texture, "Interface\\GossipFrame\\IncompleteQuestIcon")
        truthy(found.Detail:GetText():find("in your log", 1, true))
    end

    -- a saved Odyssey gives the list its name
    SlashCmdList["DELPHI"]("odyssey save The Long Way")
    Stub.flush()
    eq(list.Header.Text:GetText(), "The Long Way")

    -- folded shut, and open again
    list.Header.MinimizeButton:Click()
    truthy(DelphiDB.list.folded and not list.Rows[1]:IsShown(), "folded: only the heading")
    eq(list:GetHeight(), 26)
    eq(list.Header.MinimizeButton._atlas, "ui-questtrackerbutton-secondary-expand", "its button is the tracker's own, showing it can be opened")
    list.Header.MinimizeButton:Click()
    truthy(not DelphiDB.list.folded and list.Rows[1]:IsShown(), "and open again")
    eq(list.Header.MinimizeButton._atlas, "ui-questtrackerbutton-secondary-collapse")
    -- the gear opens Delphi's page in the game's Options
    Stub.optionsOpened = {}
    list.Header.SettingsButton:Click()
    eq(#Stub.optionsOpened, 1, "the gear opens the options")
    eq(Stub.optionsOpened[1], 4242, "at Delphi's own page")
    list.Header.SettingsButton._scripts.OnEnter(list.Header.SettingsButton)
    truthy(table.concat(Stub.tooltip, " / "):find("Delphi's options", 1, true), "and says so when pointed at")
    list.Header.IconButton:Click()
    truthy(DelphiFrame:IsShown(), "the heading's icon opens the window")
    DelphiFrame:Hide()
    eq(#Stub.changed, 0, "and none of it touched the quest log")
end)

test("the quest list asks the game for nothing until the player turns to Delphi, and never in a fight", function()
    allPicks()
    DelphiDB.welcomed = true
    local list = login()
    truthy(list:IsShown() and list.Rows[1]:IsShown())
    eq(#Stub.requestLog, 0, "at login the list is drawn and nothing is asked of the server")
    local first = list.Rows[1].quest.id
    eq(list.Rows[1].Text:GetText():match("^Quest %d+"), "Quest " .. first, "a name the client does not hold shows as the quest's number")
    -- a name the client does hold is shown without asking
    Stub.titles[list.Rows[2].quest.id] = "Already Known"
    D.Refresh()
    Stub.flush()
    truthy(list.Rows[2].Text:GetText():find("Already Known", 1, true))
    eq(#Stub.requestLog, 0, "still nothing asked")
    -- pointing at the list is the player turning to Delphi: now the missing names are asked for, once each
    list.Header._scripts.OnEnter(list.Header)
    local asked = #Stub.requestLog
    eq(asked, 4, "one request for each line without a name")
    D.Refresh()
    Stub.flush()
    eq(#Stub.requestLog, asked, "and not again")
    Stub.titles[first] = "Now It Has A Name"
    Stub.fire("QUEST_DATA_LOAD_RESULT", first, true)
    Stub.flush()
    truthy(list.Rows[1].Text:GetText():find("Now It Has A Name", 1, true), "the name arrives and the line shows it")

    -- in a fight the road is not worked out again and nothing is asked; both wait for the fight to end
    local before = D.roadView
    Stub.combat = true
    D.roadStale = true
    D.UI.RefreshQuestList()
    truthy(D.roadStale and D.roadView == before, "the road waits")
    Stub.combat = false
    Stub.fire("PLAYER_REGEN_ENABLED")
    truthy(not D.roadStale and D.roadView ~= before, "worked out when the fight is over")
end)

test("the quest list can be hidden, by a command, its menu or the options, and stays hidden", function()
    allPicks()
    DelphiDB.welcomed = true
    local list = login()
    local shown = menus()
    Stub.chat = {}
    SlashCmdList["DELPHI"]("list")
    truthy(not list:IsShown() and DelphiDB.list.shown == false, "/delphi list hides it")
    truthy(Stub.chat[#Stub.chat]:find("/delphi list brings it back", 1, true), "and says how to get it back")
    D.Refresh()
    Stub.flush()
    truthy(not list:IsShown(), "it stays hidden as the road changes")
    SlashCmdList["DELPHI"]("list")
    truthy(list:IsShown() and DelphiDB.list.shown == true, "and the same command brings it back")
    -- right-click the heading: a menu
    list.Header._scripts.OnClick(list.Header, "RightButton")
    local menu = shown[#shown]
    eq(menu.title, "Delphi")
    eq(menu.items[1].text, "Show this list")
    eq(menu.items[2].text, "Keep it under the quest tracker")
    truthy(menu.items[1].get() and menu.items[2].get(), "both ticked as it starts")
    menu.items[1].set()
    truthy(not list:IsShown(), "unticking the first hides it")
    list.Header._scripts.OnClick(list.Header, "LeftButton")
    eq(#shown, 1, "a left-click on the heading opens no menu")
    -- the options page has a tick box for it too
    local box = D.UI.options.list
    box.GetChecked = function() return true end
    box._scripts.OnClick(box)
    truthy(list:IsShown(), "ticked in the options: shown")
    box.GetChecked = function() return false end
    box._scripts.OnClick(box)
    truthy(not list:IsShown() and DelphiDB.list.shown == false, "unticked: hidden")
    _G.MenuUtil = nil
end)

test("snapped, the quest list hangs where the game's tracker ends, and follows it", function()
    allPicks()
    DelphiDB.welcomed = true
    local game = gameTracker()
    local list = login()
    eq(list._point[1], "TOPLEFT")
    eq(list._point[2], game.NineSlice, "it hangs from the tracker's background, which ends where its last block ends")
    eq(list._point[3], "BOTTOMLEFT")
    eq(list._point[4], 30, "set in to line up with the tracker's own left edge")
    eq(list:GetWidth(), 260, "as wide as the tracker")
    -- the tracker folded shut: under its heading
    game.folded = true
    Stub.runHooks(game, "Update")
    eq(list._point[2], game.Header, "folded: under the heading")
    game.folded = false
    -- nothing tracked: the tracker is hidden and the list takes its place
    game:Hide()
    game._scripts.OnHide(game)
    eq(list._point[2], game)
    eq(list._point[3], "TOPLEFT", "nothing tracked: where the tracker would start")
    game:Show()
    game._scripts.OnShow(game)
    eq(list._point[2], game.NineSlice, "and back under it")
    -- another addon has put the game's tracker away (it is "shown", under a hidden frame): not hung from
    local away = Stub.new("Frame")
    away:Hide()
    game._parent = away
    Stub.runHooks(game, "Update")
    eq(list._point[2], UIParent, "a tracker that is not on screen is not hung from")
    -- and stands in its place with a tracker of its own: the list hangs under that
    local other = Stub.new("Frame")
    other._parent, other._w = UIParent, 300
    _G.EnhancedQuestTrackerFrame = other
    D.Refresh()
    Stub.flush()
    eq(list._point[2], other, "under the other addon's tracker")
    eq(list._point[3], "BOTTOMLEFT")
    eq(list:GetWidth(), 300)
    _G.EnhancedQuestTrackerFrame = nil
    game._parent = UIParent
    -- its width is the tracker's until the player gives it one of its own, in Edit Mode, by the grip on its cover
    Stub.runHooks(game, "Update")
    eq(list._point[2], game.NineSlice, "back under the game's tracker")
    eq(list:GetWidth(), 260)
    local shown = menus()
    _G.EventRegistry:TriggerEvent("EditMode.Enter")
    local grip = list.EditModeCover.Grip
    truthy(grip, "the cover has a grip")
    grip._scripts.OnDragStart(grip)
    truthy(list._sizing, "taking the grip sizes the list")
    list._w = 333.4
    grip._scripts.OnDragStop(grip)
    truthy(not list._sizing and DelphiDB.list.width == 333, "the width it is left with is kept")
    eq(list:GetWidth(), 333)
    eq(list._point[2], game.NineSlice, "and it is still snapped")
    game._w = 280
    Stub.runHooks(game, "Update")
    eq(list:GetWidth(), 333, "the tracker changing its width no longer changes the list's")
    list._w = 20
    grip._scripts.OnDragStart(grip)
    grip._scripts.OnDragStop(grip)
    eq(DelphiDB.list.width, 180, "never narrower than it can be read")
    list.EditModeCover._scripts.OnClick(list.EditModeCover, "RightButton")
    local menu = shown[#shown]
    eq(menu.items[3].text, "Match the quest tracker's width", "the menu offers the tracker's width back")
    menu.items[3].fn()
    truthy(DelphiDB.list.width == nil and list:GetWidth() == 280, "and then it follows the tracker again")
    list.EditModeCover._scripts.OnClick(list.EditModeCover, "RightButton")
    eq(shown[#shown].items[3].text, "Open Delphi", "(the offer is only there when there is a width to give up)")
    _G.EventRegistry:TriggerEvent("EditMode.Exit")
    _G.MenuUtil = nil
    game._w = 260
    -- let go of the tracker: it stays where it stands
    rawset(list, "_left", 640)
    rawset(list, "_top", 420)
    D.UI.SnapQuestList(false)
    truthy(DelphiDB.list.snap == false and DelphiDB.list.x == 640 and DelphiDB.list.y == 420, "unsnapped: its place is kept")
    eq(list._point[2], UIParent)
    eq(list._point[4], 640)
    eq(list._point[5], 420)
    D.UI.SnapQuestList(true)
    eq(list._point[2], game.NineSlice, "and snapped again")
    -- with no tracker of any kind it has a place of its own
    _G.ObjectiveTrackerFrame = nil
    D.UI.ForgetQuestList()
    DelphiDB.list = nil
    D.Refresh()
    Stub.flush()
    eq(DelphiQuestList._point[2], UIParent, "no tracker at all: a place of its own")
    eq(#Stub.changed, 0)
end)

test("in the game's Edit Mode the quest list can be dragged, and dropped under the tracker it snaps", function()
    allPicks()
    DelphiDB.welcomed = true
    local game = gameTracker()
    local list = login()
    local shown = menus()
    SlashCmdList["DELPHI"]("list")
    truthy(not list:IsShown(), "hidden by the player")
    _G.EventRegistry:TriggerEvent("EditMode.Enter")
    local cover = list.EditModeCover
    truthy(list:IsShown() and cover and cover:IsShown(), "Edit Mode shows it all the same, under a cover to take hold of")
    eq(cover.Label:GetText(), "Delphi's quest list")
    eq(cover.Hint:GetText(), "Hidden. Right-click to show it.")
    eq(list._alpha, 0.5, "dimmed, since it is hidden outside Edit Mode")
    cover._scripts.OnClick(cover, "RightButton")
    shown[#shown].items[1].set()
    truthy(DelphiDB.list.shown and list._alpha == 1, "its menu shows it")
    eq(cover.Hint:GetText(), "Drag to move. Drop it under the quest tracker to snap it there.")
    -- take hold: it lets go of the tracker; drop it somewhere else: it stays there
    eq(list._point[2], game.NineSlice)
    cover._scripts.OnDragStart(cover)
    truthy(DelphiDB.list.snap == false and list._moving, "taken hold of: unsnapped and moving")
    rawset(list, "_left", 400)
    rawset(list, "_top", 300)
    cover._scripts.OnDragStop(cover)
    truthy(not list._moving and DelphiDB.list.snap == false, "dropped far from the tracker: free")
    eq(DelphiDB.list.x, 400)
    eq(DelphiDB.list.y, 300)
    eq(list._point[2], UIParent)
    eq(list._point[4], 400)
    -- drop it within reach of its place under the tracker (the tracker's left edge, just under where it ends): it snaps
    cover._scripts.OnDragStart(cover)
    rawset(list, "_left", 1012)
    rawset(list, "_top", 470)
    cover._scripts.OnDragStop(cover)
    truthy(DelphiDB.list.snap == true, "dropped under the tracker: snapped")
    eq(list._point[2], game.NineSlice)
    _G.EventRegistry:TriggerEvent("EditMode.Exit")
    truthy(not cover:IsShown() and list:IsShown(), "Edit Mode over: the cover goes, the list stays")
    SlashCmdList["DELPHI"]("list")
    _G.EventRegistry:TriggerEvent("EditMode.Enter")
    _G.EventRegistry:TriggerEvent("EditMode.Exit")
    truthy(not list:IsShown(), "a hidden list is hidden again when Edit Mode ends")
    _G.MenuUtil, _G.ObjectiveTrackerFrame = nil, nil
end)

test("skins: every part has a name, a skin is told as parts are made, and Masque is handed the icon buttons", function()
    allPicks()
    DelphiDB.welcomed = true
    local heard, added, group = {}, {}, nil
    table.insert(DelphiQuestListSkins, function(what, list, row)
        heard[#heard + 1] = what
        truthy(list == DelphiQuestList, "the list itself comes with every call")
        if what == "row" then truthy(row.Text and row.Detail and row.Icon and row.IconButton and row.Highlight and row.Selected, "a line's parts") end
    end)
    table.insert(DelphiQuestListSkins, function() error("a skin that goes wrong") end)
    table.insert(DelphiQuestListSkins, "not a function at all")
    _G.LibStub = function(name)
        if name ~= "Masque" then return nil end
        return { Group = function(_, addon, sub)
            group = { addon, sub }
            return { AddButton = function(_, button, regions, kind, strict) added[#added + 1] = { button = button, regions = regions, kind = kind, strict = strict } end }
        end }
    end
    local list = login()
    truthy(list:IsShown() and list.Rows[5]:IsShown(), "a skin that goes wrong does not stop the list")
    eq(table.concat(heard, " "), "built row row row row row updated", "told of the list, of each line as it is made, and of the redraw")
    for _, key in ipairs({ "Background", "Header", "Rows", "Empty" }) do truthy(list[key], "the list has a part named " .. key) end
    for _, key in ipairs({ "Text", "Icon", "IconButton", "MinimizeButton", "SettingsButton", "Background" }) do truthy(list.Header[key], "the heading has a part named " .. key) end
    -- Masque: one group, the heading's icon button and each line's
    eq(group[1], "Delphi")
    eq(group[2], "Quest list")
    eq(#added, 6, "six icon buttons")
    eq(added[1].button, list.Header.IconButton)
    eq(added[2].button, list.Rows[1].IconButton)
    truthy(added[2].regions.Icon == list.Rows[1].Icon and added[2].strict == true, "each with its icon named, and nothing else to be touched")
    -- a skin that arrives late is told of everything there is, once
    local late = {}
    table.insert(DelphiQuestListSkins, function(what) late[#late + 1] = what end)
    D.Refresh()
    Stub.flush()
    eq(table.concat(late, " "), "built row row row row row updated")
    eq(heard[#heard], "updated")
    eq(#heard, 8, "the first skin heard only of the redraw")
    _G.LibStub = nil
end)

test("EllesmereUI: Delphi registers a skin of its own frames and uses only the tools it is handed", function()
    allPicks()
    DelphiDB.welcomed = true
    local got = { fonts = {}, icons = {} }
    _G.EllesmereUI = { RegisterSkin = function(name, apply) got.name, got.apply = name, apply end }
    assert(loadfile("Delphi/QuestList.lua"))("Delphi", D)       -- as when the game loads Delphi after EllesmereUI
    eq(got.name, "Delphi", "registered under the addon's own name")
    eq(#DelphiQuestListSkins, 0, "nothing is done until EllesmereUI calls back: the player may have switched the skin off")
    got.apply({ Font = function(text) got.fonts[#got.fonts + 1] = text end, SquareIcon = function(icon, parent) got.icons[#got.icons + 1] = { icon, parent } end })
    local list = login()
    eq(#got.fonts, 2 + 2 * 5, "the player's font on the heading's text and on every line")
    eq(#got.icons, 1)
    truthy(got.icons[1][1] == list.Header.Icon and got.icons[1][2] == list.Header.IconButton, "the heading's icon squared")
    -- tools that are missing or go wrong do no harm
    D.UI.ForgetQuestList()
    for i = #DelphiQuestListSkins, 1, -1 do DelphiQuestListSkins[i] = nil end
    got.apply({ Font = function() error("no") end })
    D.Refresh()
    Stub.flush()
    truthy(DelphiQuestList:IsShown() and DelphiQuestList.Rows[1]:IsShown())
    _G.EllesmereUI = nil
    assert(loadfile("Delphi/QuestList.lua"))("Delphi", D)
end)

test("events that arrive before login do no harm", function()
    D.ready = nil
    Stub.fire("QUEST_REMOVED", 5)
    Stub.fire("ZONE_CHANGED_NEW_AREA")
    Stub.flush()
end)

---------------------------------------------------------------------------------------------------------------
print(("\n%d passed, %d failed"):format(passed, #failed))
for _, f in ipairs(failed) do print("  FAILED  " .. f) end
os.exit(#failed == 0 and 0 or 1)
