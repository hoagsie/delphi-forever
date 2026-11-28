-- Does Delphi still work when its words are not English? Run from the addon folder, once per language:
--     ..\devtools\lua51\lua5.1.exe tests\locale_smoke.lua deDE
-- With a language the addon has a file for, that file is what is tested. With "xxXX" every one of Delphi's own words is
-- put in brackets instead, which no file is needed for: if anything in the addon compares or saves a word it also
-- shows, this is where it breaks.
package.path = "tests/?.lua;" .. package.path
local Stub = require("stub")
local lang = arg and arg[1] or "xxXX"
Stub.install()
Stub.locale = lang

local D, translated = {}, 0
for line in io.lines("Delphi/Delphi.toc") do
    line = line:gsub("%s+$", "")
    if line ~= "" and line:sub(1, 2) ~= "##" then
        assert(loadfile("Delphi/" .. line))("Delphi", D)
        if line == "Locale.lua" and lang == "xxXX" then
            setmetatable(D.L, { __index = function(_, key) return "[" .. key .. "]" end })
        end
    end
end
for _ in pairs(D.L) do translated = translated + 1 end

local function check(ok, what)
    if not ok then
        print("FAILED in " .. lang .. ": " .. what)
        os.exit(1)
    end
end
check(D.locale == lang, "the addon did not take the game's language")
if lang ~= "xxXX" then check(translated > 100, "only " .. translated .. " translations were loaded for " .. lang) end

-- A German-speaking game for the things the game names itself.
Stub.player = { faction = "Horde", raceToken = "Scourge", classToken = "WARLOCK", level = 32, xp = 0, xpMax = 400, map = 1429, x = 0.5, y = 0.5 }
Stub.names = { Scourge = "Untoter", WARLOCK = "Hexenmeister" }
Stub.skills = { { name = "Kochkunst", skillID = 2939, parentSkillLineID = 185, rank = 183, maxRank = 225 },
    { name = "Erste Hilfe", skillID = 2941, parentSkillLineID = 129, rank = 150, maxRank = 225 } }
Stub.professionLine[Enum.Profession.Cooking], Stub.professionLine[Enum.Profession.FirstAid] = 185, 129

local function step(what, fn)
    local ok, err = pcall(fn)
    check(ok, what .. ": " .. tostring(err))
    Stub.flush()
end
step("logging in", function()
    Stub.fire("ADDON_LOADED", "Delphi")
    Stub.fire("PLAYER_LOGIN")
end)
check(type(SlashCmdList) == "table" and SlashCmdList["DELPHI"], "the slash command is not there")
local function say(text) SlashCmdList["DELPHI"](text) end
step("opening the window", function() if not (DelphiFrame and DelphiFrame:IsShown()) then say("") end end)      -- a first login opens it by itself
check(DelphiFrame and DelphiFrame:IsShown(), "the window did not open")
step("the welcome", function() say("welcome") end)
step("every pick ticked", function()
    for _, group in ipairs(D.data.topics or {}) do
        if type(group) == "table" and type(group[2]) == "table" then
            for _, pick in ipairs(group[2]) do if type(pick) == "table" and type(pick[1]) == "string" then DelphiDB.picks[pick[1]] = true end end
        end
    end
    D.UI.Update()
end)
step("the profession panel", function()
    local rows = D.UI.ProfessionRows()
    check(#rows >= 2, "the panel found no professions")
    check(rows[1].key == "Cooking" or rows[1].key == "First Aid", "a profession is not listed under the data's name: " .. tostring(rows[1].key))
end)
step("the professions in chat", function() say("professions") end)
step("Odysseys", function()
    say("odyssey save A Long Road")
    say("odyssey")
    say("odyssey load A Long Road")
    say("odyssey reset")
    say("odyssey delete A Long Road")
    say("odyssey clear")
end)
step("replaying from the beginning", function()
    DelphiDB.replay = true
    D.UI.Update()
    DelphiDB.replay = false
    D.UI.Update()
end)
step("the quest list", function()
    check(DelphiQuestList and DelphiQuestList:IsShown(), "the quest list is not there")
    check(type(DelphiQuestList.Header.Text:GetText()) == "string", "the quest list has no heading")
    say("list")
    check(not DelphiQuestList:IsShown(), "the quest list did not hide")
    say("list")
    EventRegistry:TriggerEvent("EditMode.Enter")
    EventRegistry:TriggerEvent("EditMode.Exit")
end)
step("about, options, clear", function()
    say("about")
    say("options")
    say("clear")
end)
step("the self-check", function() say("check") end)
step("closing", function() say("") end)

-- What was said: every line begins with the addon's name, and no pattern was left unfilled.
check(#Stub.chat > 5, "almost nothing was said in chat")
for _, line in ipairs(Stub.chat) do
    check(line:find("Delphi", 1, true), "a chat line without the addon's name: " .. line)
    check(not line:find("%%[sd]") and not line:find("%%%d%$"), "a pattern was left unfilled: " .. line)
end
-- What the logic goes by is still English, whatever was shown.
check(D.Skills().Cooking and D.Skills().Cooking.shown == "Kochkunst", "Cooking was not recognised")
check(DelphiDB.picks and next(DelphiDB.picks) == nil or type(next(DelphiDB.picks)) == "string", "the picks are not saved under their names")
print(("%s: ok, %d of Delphi's own lines translated, %d chat lines said"):format(lang, translated, #Stub.chat))
