-- Delphi. Copyright (C) 2026 hoagsie. Free software under the GNU General Public License, version 3: see LICENSE.md and
-- NOTICE.md beside this file. It comes with no warranty.
--
-- Delphi: core. Reads the character and the quest log, keeps saved settings, and records what it sees so the data can improve.
-- Delphi guides and tracks. It never accepts, hands in or abandons a quest.
local ADDON, D = ...
local L = D.L
D.VERSION = "0.1.5"                                               -- the .toc's; tools/addon.py check holds them together

-- Forever hides some values from addons in restricted situations ("secret values"). A secret value must not be
-- compared, stored or shown, so it is treated as missing.
local function plain(v)
    if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
    return v
end
D.plain = plain

-- Call a game function that may be missing or may fail, and keep only values we are allowed to use.
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    return plain(a), plain(b), plain(c), plain(d)
end
D.call = call

local RACE = { NightElf = "Night Elf", Scourge = "Undead" }
local CLASS = { DRUID = "Druid", HUNTER = "Hunter", MAGE = "Mage", PALADIN = "Paladin", PRIEST = "Priest", ROGUE = "Rogue",
    SHAMAN = "Shaman", WARLOCK = "Warlock", WARRIOR = "Warrior" }

function D.Print(text)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffcba657Delphi|r  " .. tostring(text)) end
end

-- Who the player is, as the data names things.
function D.Character()
    local c = {}
    c.side = call(UnitFactionGroup, "player")
    local raceName, raceToken = call(UnitRace, "player")
    local className, classToken = call(UnitClass, "player")
    c.raceToken, c.classToken = raceToken, classToken
    -- The game's own words for them, in the player's language, for showing. Everything else goes by the tokens.
    c.raceShown = type(raceName) == "string" and raceName or nil
    c.classShown = type(className) == "string" and className or nil
    c.raceBase = raceToken and (RACE[raceToken] or raceToken) or nil
    c.race = c.raceBase
    if c.raceBase == "Skyborne" and c.side then c.race = "Skyborne (" .. c.side .. ")" end
    c.class = classToken and (CLASS[classToken] or classToken) or nil
    c.level = call(UnitLevel, "player") or 1
    c.xp = call(UnitXP, "player") or 0
    c.xpMax = call(UnitXPMax, "player")
    c.sideCode = (c.side == "Alliance" and "A") or (c.side == "Horde" and "H") or nil
    c.map = D.PlayerMap()
    return c
end

-- The zone map the player stands on, and where on it (0 to 1 across and down).
function D.PlayerMap()
    if not C_Map then return nil end
    local map = call(C_Map.GetBestMapForUnit, "player")
    if not map then return nil end
    local pos = call(C_Map.GetPlayerMapPosition, map, "player")
    local x, y
    if pos and type(pos.GetXY) == "function" then
        local ok, px, py = pcall(pos.GetXY, pos)
        if ok then x, y = plain(px), plain(py) end
    end
    return map, x, y
end

function D.IsDone(questID)
    return C_QuestLog and call(C_QuestLog.IsQuestFlaggedCompleted, questID) == true
end

-- Every quest the game says this character has completed, as a set. One call, not one per quest.
-- This session's hand-ins. The game's list of completed quests can lag behind the hand-in, and a quest neither in the
-- log nor on that list would come straight back onto the road.
local handedIn = {}

function D.CompletedSet()
    local set = {}
    local list = C_QuestLog and call(C_QuestLog.GetAllCompletedQuestIDs)
    if type(list) == "table" then
        for _, id in ipairs(list) do set[id] = true end
    end
    for id in pairs(handedIn) do set[id] = true end
    return set
end

function D.ForgetHandIns() handedIn = {} end                     -- tests

function D.InLog(questID)
    return C_QuestLog and call(C_QuestLog.IsOnQuest, questID) == true
end

-- Every quest in the log, as a set. One pass over the log, not one call per quest.
function D.LogSet()
    local set = {}
    local shown = C_QuestLog and call(C_QuestLog.GetNumQuestLogEntries)
    for i = 1, tonumber(shown) or 0 do
        local info = call(C_QuestLog.GetInfo, i)
        if type(info) == "table" and not info.isHeader then
            local id = plain(info.questID)
            if type(id) == "number" then set[id] = true end
        end
    end
    return set
end

function D.LogSize()
    return (C_QuestLog and call(C_QuestLog.GetMaxNumQuestsCanAccept)) or 20
end

local titleAsked = {}
function D.ForgetTitles() titleAsked = {} end      -- which names have been asked for; the tests start each case afresh
-- The quest's name comes from the game, never from our data. Until the game has it, show the number. The second
-- answer says whether it is the name. `quiet` only reads what the client already holds: nothing is asked of the server.
function D.QuestTitle(questID, quiet)
    local title = C_QuestLog and call(C_QuestLog.GetTitleForQuestID, questID)
    if title and title ~= "" then return title, true end
    if C_QuestLog and not quiet and not titleAsked[questID] then  -- once per quest; the answer arrives as an event and the window refreshes
        titleAsked[questID] = true
        call(C_QuestLog.RequestLoadQuestByID, questID)
    end
    return L["Quest %s"]:format(questID), false
end

function D.MapName(map)
    if not map or not C_Map then return nil end
    local info = call(C_Map.GetMapInfo, map)
    return info and plain(info.name) or nil
end

---------------------------------------------------------------------------------------------------------------
-- Guiding the player back to where a quest starts: who to look for, in what part of the zone, how far and which way.
-- Every name here is the game's own, asked for when needed; our data holds only the giver's id and position.
---------------------------------------------------------------------------------------------------------------
-- A creature's name, from the game's own tooltip for it. Nil until the client has it (the first asking may fetch it).
local npcNames = {}
function D.NpcName(npcID)
    if type(npcID) ~= "number" then return nil end
    if npcNames[npcID] then return npcNames[npcID] end
    if not C_TooltipInfo or type(C_TooltipInfo.GetHyperlink) ~= "function" then return nil end
    local data = call(C_TooltipInfo.GetHyperlink, ("unit:Creature-0-0-0-0-%d-0000000000"):format(npcID))
    local line = type(data) == "table" and type(data.lines) == "table" and data.lines[1]
    if type(line) ~= "table" then return nil end
    local name = plain(line.leftText)
    if type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT or name == UNKNOWN or name == RETRIEVING_DATA then return nil end
    npcNames[npcID] = name
    return name
end

-- The named part of a zone a spot lies in ("Shadowprey Village"). The game says only for places the character has explored.
function D.AreaName(map, x, y)
    if not C_MapExplorationInfo or type(CreateVector2D) ~= "function" then return nil end
    local areas = call(C_MapExplorationInfo.GetExploredAreaIDsAtPosition, map, CreateVector2D(x, y))
    local id = type(areas) == "table" and plain(areas[1])
    if type(id) ~= "number" then return nil end
    local name = plain(call(C_Map.GetAreaInfo, id))
    return type(name) == "string" and name ~= "" and name or nil
end

-- A spot on a map as a place in the world: the continent, and yards north and west of the world's origin.
local function WorldSpot(map, x, y)
    if not C_Map or type(CreateVector2D) ~= "function" or not map or not x or not y then return nil end
    local continent, spot = call(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    continent = plain(continent)
    if type(continent) ~= "number" or type(spot) ~= "table" or type(spot.GetXY) ~= "function" then return nil end
    local ok, north, west = pcall(spot.GetXY, spot)
    north, west = plain(north), plain(west)
    if not ok or type(north) ~= "number" or type(west) ~= "number" then return nil end
    return continent, north, west
end

-- From where the player stands to a spot { map, x, y }: yards east and north (either may be negative), or nil if the game
-- will not say where the player is; `false` if the spot is on another continent.
function D.Offset(spot)
    local map, x, y = D.PlayerMap()
    if not map or not x or not y or type(spot) ~= "table" then return nil end
    local c1, n1, w1 = WorldSpot(map, x, y)
    local c2, n2, w2 = WorldSpot(spot[1], spot[2], spot[3])
    if not c1 or not c2 then return nil end
    if c1 ~= c2 then return false end
    return w1 - w2, n2 - n1
end

local COMPASS = { L["North"], L["North-east"], L["East"], L["South-east"], L["South"], L["South-west"], L["West"], L["North-west"] }
-- "South-west of you by 340 yards", from yards east and north.
function D.Bearing(east, north)
    local yards = math.sqrt(east * east + north * north)
    if yards < 15 then return L["Right where you stand"], yards end
    local turn = math.deg(math.atan2(east, north)) % 360                   -- 0 north, 90 east
    local shown = yards >= 100 and math.floor(yards / 10 + 0.5) * 10 or math.floor(yards + 0.5)
    return L["%s of you by %d yards"]:format(COMPASS[math.floor((turn + 22.5) / 45) % 8 + 1], shown), yards
end

-- The line for the chat window when a quest is marked: who to look for, where, how far.
function D.LookoutLine(item)
    local q = D.data.quests[item.id]
    local title, zone = D.QuestTitle(item.id), D.MapName(item.pos and item.pos[1] or item.map)
    if not item.pos then
        if item.map and item.map ~= 0 then return L["%s: the exact spot is not on record. It starts somewhere in %s."]:format(title, zone or L["that zone"]) end
        return L["%s: no place on record for this quest yet."]:format(title)
    end
    local area = D.AreaName(item.pos[1], item.pos[2], item.pos[3])
    local where = (area and area ~= zone) and (L["at %s in %s"]:format(area, zone or L["that zone"])) or L["in %s"]:format(zone or L["that zone"])
    local line
    if q and q.dr then
        -- It starts from an item: the spot is where the item drops (one creature, or creatures around there) or lies.
        local dropper = q.dr == 1 and q.dn and D.NpcName(q.dn)
        -- Over most of the zone: the zone is the place, and the spot only where they are thickest.
        if q.az then where = L["all over %s"]:format(zone or L["that zone"]) end
        if q.dr == 4 then
            line = L["%s: it starts from an item you get for handing in %s, %s."]:format(title, D.QuestTitle(q.dq), where)
        elseif q.pi then
            line = L["%s: it starts from an item found inside a dungeon. The way in is %s."]:format(title, where)
        elseif q.dr == 1 then
            line = L["%s: it starts from an item dropped by %s %s."]:format(title, dropper or L["a creature"], where)
        elseif q.dr == 2 then
            line = L["%s: it starts from an item that creatures drop %s. It might take some searching."]:format(title, where)
        else
            line = L["%s: it starts from an item found %s."]:format(title, where)
        end
        if q.az and q.dr ~= 2 then line = line .. " " .. L["It might take some searching."] end
        if q.dc then line = line .. " " .. L["The item comes inside another one that is found there."] end
    else
        local who = (q and q.gv and D.NpcName(q.gv)) or L["the quest giver"]
        line = L["%s: keep on the lookout for %s %s."]:format(title, who, where)
        -- The giver stands inside a dungeon; the spot on record is the way in.
        if q and q.pi then line = L["%s: %s is inside a dungeon. The way in is %s."]:format(title, who, where) end
    end
    local east, north = D.Offset(item.pos)
    if east == false then
        line = line .. " " .. L["That is on another continent."]
    elseif east then
        line = line .. " " .. D.Bearing(east, north) .. "."
    end
    return line
end

-- The creature or object the player is talking to: its kind and id, read from its GUID.
local function Speaker()
    local guid = call(UnitGUID, "npc")
    if type(guid) ~= "string" then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    return kind, tonumber(id), call(UnitName, "npc")
end

---------------------------------------------------------------------------------------------------------------
-- What Delphi records while you play. All of it is game facts, none of it is about the player beyond level,
-- side, race and class. It fills gaps in the data: XP needed per level, where quests are picked up, which
-- side can take them, what they pay.
---------------------------------------------------------------------------------------------------------------
local function Seen()
    return DelphiDB.seen
end

local function RecordXPMax()
    local level, max = call(UnitLevel, "player"), call(UnitXPMax, "player")
    if level and max and max > 0 then Seen().xpToNext[level] = max end
end

local function Where()
    local map, x, y = D.PlayerMap()
    return map, x and math.floor(x * 10000 + 0.5) / 10000 or nil, y and math.floor(y * 10000 + 0.5) / 10000 or nil
end

local function RecordQuest(list, questID, extra)
    local c = D.Character()
    local kind, id, name = Speaker()
    local map, x, y = Where()
    local row = { level = c.level, side = c.side, race = c.raceToken, class = c.classToken, map = map, x = x, y = y,
        speakerKind = kind, speakerID = id, speakerName = name, time = time() }
    if extra then for k, v in pairs(extra) do row[k] = v end end
    list[questID] = row
end

---------------------------------------------------------------------------------------------------------------
-- A self-check, saved so it can be read back from the saved-variables file: which game functions exist here and
-- what they returned.
---------------------------------------------------------------------------------------------------------------
function D.Check(say)
    local c = D.Character()
    local version, build, _, toc = call(GetBuildInfo)
    local report = { time = time(), version = version, build = build, toc = toc, character = c, has = {}, notes = {} }
    local wanted = {
        issecretvalue = issecretvalue, canaccessvalue = canaccessvalue, UnitXPMax = UnitXPMax,
        ["C_QuestLog.GetNumQuestLogEntries"] = C_QuestLog and C_QuestLog.GetNumQuestLogEntries,
        ["C_QuestLog.GetInfo"] = C_QuestLog and C_QuestLog.GetInfo,
        ["C_QuestLog.GetTitleForQuestID"] = C_QuestLog and C_QuestLog.GetTitleForQuestID,
        ["C_QuestLog.IsQuestFlaggedCompleted"] = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted,
        ["C_QuestLog.GetAllCompletedQuestIDs"] = C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs,
        ["C_QuestLog.GetMaxNumQuestsCanAccept"] = C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept,
        ["C_QuestLog.IsOnQuest"] = C_QuestLog and C_QuestLog.IsOnQuest,
        ["C_Map.GetBestMapForUnit"] = C_Map and C_Map.GetBestMapForUnit,
        ["C_Map.GetPlayerMapPosition"] = C_Map and C_Map.GetPlayerMapPosition,
        ["C_Map.GetMapInfo"] = C_Map and C_Map.GetMapInfo,
        ["WorldMapFrame.GetCanvas"] = WorldMapFrame and WorldMapFrame.GetCanvas,
        OpenWorldMap = OpenWorldMap,
    }
    for name, fn in pairs(wanted) do report.has[name] = type(fn) == "function" end

    local shown, total = nil, nil
    if C_QuestLog then shown, total = call(C_QuestLog.GetNumQuestLogEntries) end
    report.logEntries, report.logQuests, report.logSize = shown, total, D.LogSize()
    local done = C_QuestLog and call(C_QuestLog.GetAllCompletedQuestIDs)
    report.completed = type(done) == "table" and #done or nil
    local known, onJourney = 0, 0
    if type(done) == "table" then
        for _, id in ipairs(done) do if D.data.quests[id] then known = known + 1 end end
    end
    report.completedInOurData = known
    local inLog = {}
    if shown then
        for i = 1, shown do
            local info = call(C_QuestLog.GetInfo, i)
            if type(info) == "table" and not info.isHeader and info.questID then
                inLog[#inLog + 1] = info.questID
                if D.data.quests[info.questID] then onJourney = onJourney + 1 end
            end
        end
    end
    report.inLog, report.inLogInOurData = inLog, onJourney
    if not c.side then report.notes[#report.notes + 1] = "side not readable" end
    if not c.raceToken then report.notes[#report.notes + 1] = "race not readable" end
    if not c.classToken then report.notes[#report.notes + 1] = "class not readable" end
    if not c.xpMax then report.notes[#report.notes + 1] = "XP needed for this level not readable" end
    if not c.map then report.notes[#report.notes + 1] = "map position not readable" end
    DelphiDB.check = report

    if say then
        D.Print(("game %s build %s, interface %s"):format(tostring(version), tostring(build), tostring(toc)))
        D.Print(("you: level %s %s %s %s, %s of %s XP this level"):format(tostring(c.level), tostring(c.side), tostring(c.race), tostring(c.class),
            tostring(c.xp), tostring(c.xpMax)))
        D.Print(("quest log: %s quests, room for %s; completed quests the game reports: %s (%s in our data)"):format(tostring(total), tostring(report.logSize),
            tostring(report.completed), tostring(known)))
        local missing = {}
        for name, ok in pairs(report.has) do if not ok then missing[#missing + 1] = name end end
        table.sort(missing)
        D.Print(#missing == 0 and "every game function Delphi uses is present" or ("missing here: " .. table.concat(missing, ", ")))
        for _, note in ipairs(report.notes) do D.Print("note: " .. note) end
    end
    return report
end

---------------------------------------------------------------------------------------------------------------
-- Odysseys: a journey's picks, kept under a name, with controls to clear and reset them.
--
-- An Odyssey is the set of picks and nothing else: what is done, what is in the log and where the character stands
-- belong to the character, not to the journey, so the same Odyssey laid over another character gives that character's
-- road. Saved Odysseys are shared by every character on the account.
---------------------------------------------------------------------------------------------------------------
local function CopyPicks(from)
    local to = {}
    for label, on in pairs(from or {}) do if on then to[label] = true end end
    return to
end
local function SamePicks(a, b)
    for label, on in pairs(a) do if on and not b[label] then return false end end
    for label, on in pairs(b) do if on and not a[label] then return false end end
    return true
end
local function Store()
    if type(D.db.odysseys) ~= "table" then D.db.odysseys = {} end
    return D.db.odysseys
end

-- The saved names, in order; and the one the picks were loaded from or saved as, if any.
---------------------------------------------------------------------------------------------------------------
-- Whose journey this is. Delphi's saved data belongs to the account, so every character reads the same file. The
-- picks, though, are one character's journey: which stories it follows, which Odyssey they came from, whether it is
-- replaying from the beginning, which profession tiers it has been told about. Those are kept per character, under
-- the game's own id for the character (D.me). Odysseys stay with the account: an Odyssey is only a set of topics, and
-- the road it gives depends on who walks it, so a character of another side, race or class can load the same one.
--
-- Before 0.1.2 the picks were kept once for the account, and a new character came into the world with another's
-- journey. Those picks are still in the file (D.db.picks and its companions, no longer written). A character met for
-- the first time takes a copy of them if it is past its first few levels: it was most likely following them. A
-- character newer than that starts with no picks at all: the choosing is the player's, from the first one.
---------------------------------------------------------------------------------------------------------------
local FIRST_LEVELS = 5

-- Called when the saved data is loaded and again at login. The game may not say who the character is, or its level,
-- until login, so only then is it decided whether a character met for the first time takes the account's old picks.
function D.Enter(atLogin)
    local db = D.db
    db.chars = type(db.chars) == "table" and db.chars or {}
    local guid = plain(call(UnitGUID, "player"))
    if type(guid) ~= "string" then
        if not D.me then D.me = { picks = {} } end                -- not known yet: kept nowhere
        return
    end
    local mine = db.chars[guid]
    if type(mine) ~= "table" then
        mine = { fresh = true }
        db.chars[guid] = mine
    end
    if mine.fresh and atLogin then
        mine.fresh = nil
        local level = tonumber(plain(call(UnitLevel, "player"))) or 1
        if type(db.picks) == "table" and level > FIRST_LEVELS then
            mine.picks, mine.odyssey = CopyPicks(db.picks), type(db.odyssey) == "string" and db.odyssey or nil
            mine.replay, mine.lowLevelByDelphi = db.replay == true or nil, db.lowLevelByDelphi == true or nil
            if type(db.toldTier) == "table" then
                mine.toldTier = {}
                for key, told in pairs(db.toldTier) do mine.toldTier[key] = told end
            end
        end
    end
    if type(mine.picks) ~= "table" then mine.picks = {} end      -- no picks until the player makes one
    D.me = mine
end

function D.Odysseys()
    local names = {}
    for name in pairs(Store()) do names[#names + 1] = name end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    -- An Odyssey deleted on another character is no longer this one's either; its picks stay as they are.
    if D.me.odyssey and not Store()[D.me.odyssey] then D.me.odyssey = nil end
    return names, D.me.odyssey
end

-- Have the picks moved on from the Odyssey they came from?
function D.OdysseyChanged()
    local saved = D.me.odyssey and Store()[D.me.odyssey]
    return saved ~= nil and not SamePicks(saved.picks, D.me.picks or {})
end

function D.OdysseySave(name)
    name = type(name) == "string" and name:match("^%s*(.-)%s*$") or ""
    if name == "" then return false end
    if #name > 40 then name = name:sub(1, 40) end
    Store()[name] = { picks = CopyPicks(D.me.picks), saved = time() }
    D.me.odyssey = name
    D.Refresh()
    return true
end

-- Load by name; the name is matched without regard to capitals, so it can be typed.
function D.OdysseyLoad(name)
    local wanted = type(name) == "string" and name:match("^%s*(.-)%s*$"):lower() or ""
    for saved, odyssey in pairs(Store()) do
        if saved:lower() == wanted then
            D.me.picks = CopyPicks(odyssey.picks)
            D.me.odyssey = saved
            D.Refresh()
            return saved
        end
    end
    return nil
end

function D.OdysseyDelete(name)
    local wanted = type(name) == "string" and name:match("^%s*(.-)%s*$"):lower() or ""
    for saved in pairs(Store()) do
        if saved:lower() == wanted then
            Store()[saved] = nil
            if D.me.odyssey == saved then D.me.odyssey = nil end          -- the picks stay as they are, unsaved
            D.Refresh()
            return saved
        end
    end
    return nil
end

-- Back to the Odyssey as it was saved, dropping what has been ticked or unticked since.
function D.OdysseyReset()
    if not D.me.odyssey then return nil end
    return D.OdysseyLoad(D.me.odyssey)
end

-- Untick everything and start again from nothing. Saved Odysseys are untouched.
function D.ClearPicks()
    D.me.picks = {}
    D.me.odyssey = nil
    D.Refresh()
end

local function OdysseyCommand(text)
    local verb, rest = text:match("^(%a+)%s*(.-)%s*$")
    verb = verb and verb:lower()
    if verb == "save" then
        local name = rest ~= "" and rest or D.me.odyssey
        if name and D.OdysseySave(name) then
            D.Print(L["saved your picks as the Odyssey \"%s\"."]:format(D.me.odyssey))
        else
            D.Print(L["give it a name: /delphi odyssey save My Odyssey"])
        end
    elseif verb == "load" then
        local name = D.OdysseyLoad(rest)
        D.Print(name and L["your picks are now the Odyssey \"%s\"."]:format(name) or L["no Odyssey is saved as \"%s\"."]:format(rest))
    elseif verb == "delete" then
        local name = D.OdysseyDelete(rest)
        D.Print(name and L["the Odyssey \"%s\" is deleted. Your picks stay as they are."]:format(name) or L["no Odyssey is saved as \"%s\"."]:format(rest))
    elseif verb == "reset" then
        local name = D.OdysseyReset()
        D.Print(name and L["your picks are back to the Odyssey \"%s\" as saved."]:format(name) or L["your picks are not from a saved Odyssey, so there is nothing to go back to."])
    elseif verb == "clear" then
        D.ClearPicks()
        D.Print(L["every pick is unticked. Saved Odysseys are untouched."])
    else
        local names, current = D.Odysseys()
        if #names == 0 then
            D.Print(L["no Odyssey is saved yet. /delphi odyssey save My Odyssey keeps your picks under a name."])
        else
            local mine = "  " .. (D.OdysseyChanged() and L["(yours now, changed since saved)"] or L["(yours now)"])
            for _, name in ipairs(names) do D.Print(("  %s%s"):format(name, name == current and mine or "")) end
        end
        D.Print(L["/delphi odyssey save <name>, load <name>, delete <name>, reset, clear"])
    end
end

---------------------------------------------------------------------------------------------------------------
-- Professions: where the next tier is learned. For some professions an upper tier is a book bought from a vendor in
-- another zone, which nothing in the game points to.
--
-- What the data says (tools/build_professions.py): crafting professions rise by trainers, of which few teach Expert and
-- fewer Artisan; gathering trainers teach every tier; Cooking, First Aid and Fishing take a book for Expert and a quest
-- for Artisan. Delphi reads the character's skills (the game's own skill list; nothing is asked of the server) and says
-- where the next tier is, nearest first. It says so on /delphi professions, and by itself only if the player opted in.
---------------------------------------------------------------------------------------------------------------
-- Which skill line is which profession, in any language. The game names a skill line in the player's language, and the
-- data names professions in English, so matching by name only works on an English client. The game is asked instead,
-- two ways, and neither uses a number written down here. (The game does not keep to one number: it has listed Cooking
-- as skill line 185 at one time and as 2939, a line whose parent is 185, at another. Both were seen in game.)
--   * its list of professions (Enum.Profession) gives each one's skill line;
--   * a recipe of the profession, from the data, says which profession it belongs to.
-- A skill line whose own id or parent id is one of those is that profession. Failing both, the name is compared, as
-- before. Nothing here goes to the server. Seen working in game on 2026-11-27, on an English client: five professions,
-- three recognised by the first way and two by the second, none by name.
local ENUM_KEY = { ["First Aid"] = "FirstAid" }       -- the data's name for a profession, where the game's list spells it differently
local professionIds = {}
local function ProfessionIds(name)
    if professionIds[name] then return professionIds[name] end
    local ids, any = {}, false
    if type(C_TradeSkillUI) == "table" then
        local which = type(Enum) == "table" and type(Enum.Profession) == "table" and Enum.Profession[ENUM_KEY[name] or name]
        if type(which) == "number" and C_TradeSkillUI.GetProfessionSkillLineID then
            local id = plain(call(C_TradeSkillUI.GetProfessionSkillLineID, which))
            if type(id) == "number" and id > 0 then ids[id], any = "id", true end
        end
        if C_TradeSkillUI.GetProfessionInfoByRecipeID then
            for _, recipe in ipairs((type(D.data) == "table" and D.data.recipes or {})[name] or {}) do
                if recipe.i then
                    local info = call(C_TradeSkillUI.GetProfessionInfoByRecipeID, recipe.i)
                    if type(info) == "table" then
                        for _, field in ipairs({ "professionID", "parentProfessionID" }) do
                            local id = plain(info[field])
                            if type(id) == "number" and id > 0 and not ids[id] then ids[id], any = "recipe", true end
                        end
                    end
                    break
                end
            end
        end
    end
    if any then professionIds[name] = ids end          -- an empty answer is asked again: the game may not have been ready
    return ids
end
function D.ForgetProfessionIds() professionIds = {} end

-- The character's skill lines: { rank, max, id, parent, shown, by }. One of Delphi's professions is listed under the
-- data's name for it; `shown` is the game's name, in the player's language; `by` is how it was recognised ("id",
-- "recipe" or "name"). Any other skill line is listed under the game's name. A line under a collapsed heading is not
-- listed by the game.
function D.Skills()
    local out, rows = {}, {}
    if type(C_SkillInfo) ~= "table" or not C_SkillInfo.GetNumSkillLines or not C_SkillInfo.GetSkillLineInfo then return out end
    for index = 1, tonumber(plain(call(C_SkillInfo.GetNumSkillLines))) or 0 do
        local info = call(C_SkillInfo.GetSkillLineInfo, index)
        if type(info) == "table" and plain(info.isHeader) ~= true then
            local name, rank, max = plain(info.name), plain(info.rank), plain(info.maxRank)
            if type(name) == "string" and type(rank) == "number" and type(max) == "number" then
                rows[#rows + 1] = { name = name, rank = rank, max = max, id = plain(info.skillID), parent = plain(info.parentSkillLineID) }
            end
        end
    end
    local taken = {}
    for name in pairs(type(D.data) == "table" and type(D.data.professions) == "table" and D.data.professions or {}) do
        local ids = ProfessionIds(name)
        for _, row in ipairs(rows) do
            local by = (type(row.id) == "number" and ids[row.id]) or (type(row.parent) == "number" and ids[row.parent])
            if by and not taken[row] then
                taken[row] = true
                out[name] = { rank = row.rank, max = row.max, id = row.id, parent = row.parent, shown = row.name, by = by }
                break
            end
        end
    end
    for _, row in ipairs(rows) do
        if not taken[row] and not out[row.name] then
            out[row.name] = { rank = row.rank, max = row.max, id = row.id, parent = row.parent, shown = row.name, by = "name" }
        end
    end
    return out
end

-- Does the character know this recipe? true, false, or nil when the game will not say. The game is asked two ways; a
-- "yes" from either is remembered for this character, since some answers are only given while the profession's window is
-- open. Nothing here goes to the server: recipes are spells, and the client knows its own spells.
local function Me()
    local guid = plain(call(UnitGUID, "player"))
    return type(guid) == "string" and guid or "me"
end
local function KnownStore()
    D.db.known = D.db.known or {}
    local me = Me()
    D.db.known[me] = D.db.known[me] or {}
    return D.db.known[me]
end
function D.RecipeKnown(spell)
    if type(spell) ~= "number" then return nil end
    local store = KnownStore()
    if store[spell] then return true end
    local said
    if type(C_TradeSkillUI) == "table" and C_TradeSkillUI.GetRecipeInfo then
        local info = call(C_TradeSkillUI.GetRecipeInfo, spell)
        if type(info) == "table" and plain(info.learned) ~= nil then said = plain(info.learned) == true end
    end
    if said ~= true and type(C_SpellBook) == "table" and C_SpellBook.IsSpellKnown then
        local known = plain(call(C_SpellBook.IsSpellKnown, spell))
        if known ~= nil then said = said or (known == true) end
    end
    if said then store[spell] = true end
    return said
end
function D.RecipeLearned(spell)
    if type(spell) == "number" then KnownStore()[spell] = true end
end

-- A recipe's name, from the game: by its spell, or for a recipe item by the item. An item the client has not met yet is
-- asked for (one small request); its name arrives with GET_ITEM_INFO_RECEIVED. `quiet` only reads what is already here.
local itemAsked = {}
function D.RecipeName(recipe, quiet)
    if recipe.i and type(C_Spell) == "table" and C_Spell.GetSpellName then
        local name = plain(call(C_Spell.GetSpellName, recipe.i))
        if type(name) == "string" and name ~= "" then return name end
    end
    if recipe.it and type(C_Item) == "table" and C_Item.GetItemNameByID and (not quiet or itemAsked[recipe.it]) then
        itemAsked[recipe.it] = true
        local name = plain(call(C_Item.GetItemNameByID, recipe.it))
        if type(name) == "string" and name ~= "" then return name end
    end
    return nil
end

-- The nearest of a list of trainers or sellers this character's side can use: its id and its row in D.data.npcs.
function D.NearestNpc(list, c)
    local npcs, best, bestRow, bestYards = D.data.npcs or {}, nil, nil, nil
    for _, id in ipairs(list or {}) do
        local row = npcs[id]
        if row and (row[4] == "B" or row[4] == "U" or row[4] == c.sideCode) then
            local east, north = D.Offset(row)
            local yards = (east and east ~= false) and math.sqrt(east * east + north * north) or nil
            if not best or (yards and (not bestYards or yards < bestYards)) then best, bestRow, bestYards = id, row, yards or bestYards end
        end
    end
    return best, bestRow
end

-- For each profession the character has: the next tier, whether it can be learned yet, and the nearest place to learn it.
function D.ProfessionSteps()
    local table_, c, skills, steps = D.data.professions, D.Character(), D.Skills(), {}
    if type(table_) ~= "table" then return steps end
    local seen = D.db.seen
    seen.skills = seen.skills or {}
    for name, skill in pairs(skills) do
        -- kept, so the data can be checked against the game
        seen.skills[name] = { id = skill.id, parent = skill.parent, by = skill.by, rank = skill.rank, max = skill.max }
        local tiers = table_[name]
        if tiers then
            local step = { name = name, shown = skill.shown or name, rank = skill.rank, max = skill.max }
            for _, tier in ipairs(tiers) do
                if tier.cap > skill.max then
                    step.tier = tier
                    step.ready = skill.rank >= (tier.sk or 0) and (not tier.lv or (c.level or 0) >= tier.lv)
                    local best, bestYards
                    for _, source in ipairs(tier.src) do
                        if source.s == "B" or source.s == "U" or source.s == c.sideCode then
                            local east, north = D.Offset(source.p)
                            local yards = (east and east ~= false) and math.sqrt(east * east + north * north) or nil
                            if not best or (yards and (not bestYards or yards < bestYards)) then best, bestYards = source, yards or bestYards end
                        end
                    end
                    step.source = best
                    break
                end
            end
            steps[#steps + 1] = step
        end
    end
    table.sort(steps, function(a, b) return a.name < b.name end)
    return steps
end

-- One line for the chat window: what is next for this profession and where.
local TIER_SHOWN = { Journeyman = L["Journeyman"], Expert = L["Expert"], Artisan = L["Artisan"] }     -- a tier as the data names it
function D.ProfessionLine(step)
    local head = L["%s (%d of %d)"]:format(step.shown or step.name, step.rank, step.max)
    local tier = step.tier
    if not tier then return L["%s: nothing higher to learn."]:format(head) end
    local tierName = TIER_SHOWN[tier.t] or tier.t
    local when = step.ready and L["%s can be learned now"]:format(tierName) or (L["%s opens at skill %d"]:format(tierName, tier.sk or 0)
        .. (tier.lv and (" " .. L["and level %s"]:format(tier.lv)) or ""))
    local source = step.source
    if not source then return L["%s: %s. Where is not on record yet."]:format(head, when) end
    local who = (source.n and D.NpcName(source.n)) or (source.h == "q" and L["the quest giver"]) or L["the trainer"]
    local zone = D.MapName(source.p[1]) or L["a zone not on record"]
    local how
    if source.h == "b" then
        how = L["buy the book from %s in %s"]:format(who, zone)
        if source.c then
            local price = source.c >= 10000 and L["%d gold"]:format(math.floor(source.c / 10000 + 0.5)) or L["%d silver"]:format(math.floor(source.c / 100 + 0.5))
            how = how .. " " .. L["(about %s)"]:format(price)
        end
    elseif source.h == "q" then
        how = L["do the quest %s, from %s in %s"]:format(D.QuestTitle(source.q), who, zone)
    else
        how = L["train with %s in %s"]:format(who, zone)
    end
    local line = L["%s: %s. To learn it, %s."]:format(head, when, how)
    if source.pi then line = line .. " " .. L["They are inside a dungeon; that is its way in."] end
    local east, north = D.Offset(source.p)
    if east == false then
        line = line .. " " .. L["That is on another continent."]
    elseif east then
        line = line .. " " .. D.Bearing(east, north) .. "."
    end
    return line
end

-- say: print every profession (the player asked). Otherwise only what has just become learnable, once per tier, and only
-- for a player who opted in.
function D.Professions(say)
    local steps = D.ProfessionSteps()
    if say then
        if #steps == 0 then D.Print(L["no professions found. (Open your skills window once if a heading there is folded shut.)"]) end
        -- The trainers' and sellers' names are asked of the game first and the lines said a moment later, so the names have
        -- time to arrive. (Seen in game, 2026-11-27: said at once, the lines read "the trainer in" a zone.)
        for _, step in ipairs(steps) do
            if step.source and step.source.n then D.NpcName(step.source.n) end
        end
        C_Timer.After(0.6, function()
            for _, step in ipairs(steps) do D.Print(D.ProfessionLine(step)) end
        end)
        return steps
    end
    if D.db.professions ~= true then return steps end
    D.me.toldTier = D.me.toldTier or {}
    for _, step in ipairs(steps) do
        local key = step.tier and (step.name .. ":" .. step.tier.t)
        if key and step.ready and not D.me.toldTier[key] then
            D.me.toldTier[key] = true
            D.Print(D.ProfessionLine(step))
        end
    end
    return steps
end

---------------------------------------------------------------------------------------------------------------
-- Replaying from the beginning: an option that turns on the game's own "low level quests" setting and lays the picks
-- out from level 1, whatever level the character is. Experience is not counted while it is on.
--
-- The game hides the marks of quests far below the character unless its own "low level quests" setting is on. Turning
-- the replay on turns that setting on; turning it off turns the setting off again only if Delphi was what turned it on.
---------------------------------------------------------------------------------------------------------------
local function LowLevelSetting()
    local filter = type(Enum) == "table" and type(Enum.MinimapTrackingFilter) == "table" and Enum.MinimapTrackingFilter.TrivialQuests
    if not filter or type(C_Minimap) ~= "table" or not C_Minimap.GetNumTrackingTypes or not C_Minimap.SetTracking then return nil end
    for index = 1, tonumber(plain(call(C_Minimap.GetNumTrackingTypes))) or 0 do
        local info = call(C_Minimap.GetTrackingFilter, index)
        if type(info) == "table" and plain(info.filterID) == filter then
            return index, plain(call(C_Minimap.IsFilteredOut, filter)) == false
        end
    end
    return nil
end

-- The game's "low level quests" setting by itself, for a road with more quests than can be done at full pay: with it on,
-- the givers of quests the character has outgrown keep their marks, so those quests can still be found and done.
-- Is there such a setting, and is it on?
function D.LowLevelQuestsShown()
    local index, shown = LowLevelSetting()
    return index ~= nil, shown == true
end
-- Turn it on, and say what happened. It is the player's own setting from then on: Delphi does not turn it off again.
function D.ShowLowLevelQuests()
    local index, shown = LowLevelSetting()
    if not index then
        D.Print(L["could not find the game's low level quests setting:"] .. " "
            .. L["switch it on yourself (the game's Options, or the minimap's tracking menu) to see those quest givers' marks."])
        return nil
    end
    if shown then
        D.Print(L["the game's low level quests setting is already on."])
        return "already"
    end
    call(C_Minimap.SetTracking, index, true)
    D.Print(L["the game's low level quests setting is now on: the givers of quests far under your level keep their marks. The minimap's tracking menu turns it off."])
    return "on"
end

function D.SetReplay(on)
    D.me.replay = on and true or nil
    local index, shown = LowLevelSetting()
    if on then
        if not index then
            D.Print(L["replaying from the beginning. Delphi could not find the game's low level quests setting:"] .. " "
                .. L["switch it on yourself (the game's Options, or the minimap's tracking menu) to see those quest givers' marks."])
        elseif not shown then
            call(C_Minimap.SetTracking, index, true)
            D.me.lowLevelByDelphi = true
            D.Print(L["replaying from the beginning. The game's low level quests setting is now on, so those quest givers show their marks. XP is not tracked while this is on."])
        else
            D.Print(L["replaying from the beginning. XP is not tracked while this is on."])
        end
    else
        if index and D.me.lowLevelByDelphi then
            call(C_Minimap.SetTracking, index, false)
            D.Print(L["back to your own level. The game's low level quests setting is off again, as it was."])
        end
        D.me.lowLevelByDelphi = nil
    end
    D.Refresh()
end

---------------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------------
local pending = false
function D.Refresh()
    if pending then return end
    pending = true
    C_Timer.After(0.4, function()
        pending = false
        D.roadStale = true                                       -- something changed: the road is worked out afresh when next needed
        if D.UI and D.UI.Update then
            local ok, err = pcall(D.UI.Update)
            if not ok then D.Print(L["could not update: %s"]:format(tostring(err))) end
        end
        if D.UI and D.UI.RefreshPlates then pcall(D.UI.RefreshPlates) end
    end)
end

local events = {}

function events.ADDON_LOADED(name)
    if name ~= ADDON then return end
    DelphiDB = type(DelphiDB) == "table" and DelphiDB or {}
    DelphiDB.seen = type(DelphiDB.seen) == "table" and DelphiDB.seen or {}
    local seen = DelphiDB.seen
    seen.xpToNext = seen.xpToNext or {}
    seen.accepted = seen.accepted or {}
    seen.turnedIn = seen.turnedIn or {}
    seen.offered = seen.offered or {}
    if DelphiDB.countUnknownSide == nil then DelphiDB.countUnknownSide = true end
    D.db = DelphiDB
    D.Enter(false)
end

function events.PLAYER_LOGIN()
    D.Enter(true)
    RecordXPMax()
    pcall(D.Check, false)
    D.ready = true
    if D.UI and D.UI.Register then D.UI.Register() end
    if D.UI and D.UI.RegisterQuestList then D.UI.RegisterQuestList() end
    -- Say so, once, every login: an addon that loads in silence looks like one that did not load.
    D.Print(L["is loaded. Type /delphi to open it, or find Delphi in the addon list by the minimap."])
    -- The first time Delphi is seen (or the first time since the welcome was added), open the window with the welcome
    -- over it. Never again by itself.
    D.db.opened = true
    if not D.db.welcomed then
        C_Timer.After(2, function() if D.UI and D.UI.ShowWelcome and not D.db.welcomed then D.UI.ShowWelcome() end end)
    end
    D.Refresh()
end

-- Out of a fight: the list by the quest tracker catches up on what it put off.
function events.PLAYER_REGEN_ENABLED()
    if D.UI and D.UI.QuestListDue then D.UI.QuestListDue() end
end

function events.PLAYER_XP_UPDATE(unit)
    if unit == nil or unit == "player" then RecordXPMax() D.Refresh() end
end

-- A skill went up, or a profession was learned. Reading the skill list asks nothing of the server.
function events.SKILL_LINES_CHANGED()
    D.Professions(false)
    D.Refresh()
end
function events.NEW_RECIPE_LEARNED(recipeID)
    D.RecipeLearned(tonumber(plain(recipeID)))
    D.Refresh()
end
-- The profession's window is open: the game answers fully about what is known, so the panel is read again.
function events.TRADE_SKILL_SHOW() D.Refresh() end
-- The game has loaded an item the profession panel asked for. (Either event may be the one that says so.)
function events.ITEM_DATA_LOAD_RESULT(itemID)
    if D.UI and D.UI.ProfessionItemLoaded then D.UI.ProfessionItemLoaded(tonumber(plain(itemID))) end
end
events.GET_ITEM_INFO_RECEIVED = events.ITEM_DATA_LOAD_RESULT

function events.PLAYER_LEVEL_UP()
    C_Timer.After(1.5, function() RecordXPMax() D.Refresh() end)
end

function events.QUEST_ACCEPTED(questID)
    questID = tonumber(plain(questID))
    if questID then
        RecordQuest(Seen().accepted, questID)
        if D.UI and D.UI.PickedUp then D.UI.PickedUp(questID) end
    end
    D.Refresh()
end

-- When the player talks to a quest giver, the game has already sent what that giver offers this character. Reading it
-- asks the server for nothing. It tells us where a quest is picked up, from whom, and that this side and race can take
-- it, before the player decides anything; Delphi does not accept or choose for them.
local function RecordOffer(questID)
    questID = tonumber(plain(questID))
    if questID and questID > 0 and not Seen().accepted[questID] then RecordQuest(Seen().offered, questID) end
end

-- Tell the window which quests are on a giver's list, so it can say beside that window which are on the journey.
-- `count` is how many quests the list holds, including any whose id the game would not give.
local function Offered(ids, count)
    if D.UI and D.UI.Offered then
        local ok, err = pcall(D.UI.Offered, ids, count)
        if not ok then D.Print(L["could not show the aside: %s"]:format(tostring(err))) end
    end
end
local function OfferGone()
    if D.UI and D.UI.HideAside then D.UI.HideAside() end
    if D.UI and D.UI.MarkRows then pcall(D.UI.MarkRows) end      -- DialogueUI's rows are looked over again
end

local function CheckMarkArrival(questIDs)
    if D.UI and D.UI.ArrivedAtMark then
        local kind, npcID = Speaker()
        if kind == "Creature" then
            C_Timer.After(0.5, function() pcall(D.UI.ArrivedAtMark, npcID, questIDs) end)
        end
    end
end

function events.GOSSIP_SHOW()
    local offers = C_GossipInfo and call(C_GossipInfo.GetAvailableQuests)
    if type(offers) ~= "table" then offers = {} end
    local ids = {}
    for _, offer in ipairs(offers) do
        if type(offer) == "table" then
            RecordOffer(offer.questID)
            ids[#ids + 1] = tonumber(plain(offer.questID))
        end
    end
    Offered(ids, #offers)
    CheckMarkArrival(ids)
end

-- One quest's offer is on screen: either the player chose it from a list, or the giver has only this one and opened
-- straight onto it. Either way there is nothing left to choose between, so the aside has nothing to say.
function events.QUEST_DETAIL()
    local qid = tonumber(plain(call(GetQuestID)))
    CheckMarkArrival(qid and { qid } or nil)
    RecordOffer(call(GetQuestID))
    OfferGone()
end

-- A creature's nameplate has come onto the screen, or left it.
function events.NAME_PLATE_UNIT_ADDED(unit)
    if D.UI and D.UI.PlateAdded then pcall(D.UI.PlateAdded, plain(unit)) end
end
function events.NAME_PLATE_UNIT_REMOVED(unit)
    if D.UI and D.UI.PlateRemoved then pcall(D.UI.PlateRemoved, plain(unit)) end
end

-- A trainer or merchant window: the player may have been sent here by a profession mark.
function events.TRAINER_SHOW() CheckMarkArrival() end
function events.MERCHANT_SHOW() CheckMarkArrival() end

-- The giver's window has gone, or has moved on to something that is not an offer.
function events.GOSSIP_CLOSED() OfferGone() end
function events.QUEST_FINISHED() OfferGone() end
function events.QUEST_PROGRESS() OfferGone() end
function events.QUEST_COMPLETE() OfferGone() end

-- Some quest givers open straight onto a list of their quests instead of a conversation (first seen in game
-- at a giver whose three quests were recorded only as the player clicked into each). The game says which
-- quests are on that list, so all of them are recorded when it opens.
function events.QUEST_GREETING()
    local n = tonumber(plain(call(GetNumAvailableQuests))) or 0
    local ids = {}
    for i = 1, math.min(n, 40) do
        local ok, _, _, _, _, questID = pcall(GetAvailableQuestInfo, i)
        if ok then
            RecordOffer(questID)
            ids[#ids + 1] = tonumber(plain(questID))
        end
    end
    Offered(ids, n)
    CheckMarkArrival(ids)
end

function events.QUEST_TURNED_IN(questID, xp, money)
    questID = tonumber(plain(questID))
    if questID then
        RecordQuest(Seen().turnedIn, questID, { xp = plain(xp), money = plain(money) })
        handedIn[questID] = true
        if D.roadDone then D.roadDone[questID] = true end
        local q = D.data and D.data.quests[questID]
        if D.me and q and q.z and D.data.maps[q.z] then D.me.lastZone = q.z end      -- where the road picks up (D.Anchor)
        if D.road then D.road[questID] = nil end
        if D.roadView and D.roadView.used then
            for i = #D.roadView.used, 1, -1 do
                if D.roadView.used[i].id == questID then
                    table.remove(D.roadView.used, i)
                    break
                end
            end
        end
        if D.UI then
            if D.UI.RefreshQuestList then pcall(D.UI.RefreshQuestList) end
            if D.UI.RefreshPlates then pcall(D.UI.RefreshPlates) end
        end
    end
    D.Refresh()
end

function events.QUEST_REMOVED() D.Refresh() end
-- The game has answered a request for a quest (its name, for a line in the window).
function events.QUEST_DATA_LOAD_RESULT(...)
    -- A developer tool that asked the question itself takes its own answer (there is none in the packaged addon).
    if D.QuestAnswered and D.QuestAnswered(...) then return end
    D.Refresh()
end
function events.ZONE_CHANGED_NEW_AREA()
    if D.UI and D.UI.ZoneEntered then pcall(D.UI.ZoneEntered) end
    D.Refresh()
end

local frame = CreateFrame("Frame")
for name in pairs(events) do frame:RegisterEvent(name) end
frame:SetScript("OnEvent", function(_, event, ...)
    local handler = events[event]
    if handler then handler(...) end
end)

SLASH_DELPHI1 = "/delphi"
SlashCmdList["DELPHI"] = function(msg)
    local typed = (msg or ""):match("^%s*(.-)%s*$")                -- as typed: an Odyssey's name keeps its capitals
    msg = typed:lower()
    if msg == "odyssey" or msg:match("^odyssey%s") then
        OdysseyCommand(typed:sub(8):match("^%s*(.-)%s*$"))
    elseif msg == "check" then
        D.Check(true)
    elseif msg == "clear" then
        if D.UI and D.UI.ClearMark then
            D.UI.ClearMark()
            D.UI.Update()
            D.Print(L["mark cleared."])
        end
    elseif msg == "professions" or msg == "profession" then
        D.Professions(true)
    elseif msg == "list" then
        if D.UI and D.UI.ShowQuestList then D.UI.ShowQuestList(nil, true) end
    elseif msg == "options" then
        if D.UI and D.UI.OpenOptions then D.UI.OpenOptions() end
    elseif msg == "welcome" then
        if D.UI and D.UI.ShowWelcome then D.UI.ShowWelcome() end
    elseif msg == "about" then
        D.Print(L["version %s, data from game build %s"]:format(D.VERSION, D.data.gameBuild))
        D.Print(D.data.credit)
    elseif D.UI and D.UI.Toggle then
        D.UI.Toggle()
    end
end
