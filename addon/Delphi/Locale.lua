-- Delphi: its own words, in the player's language where a translation exists.
--
-- The game translates its own things: every name Delphi asks it for (quests, items, recipes, characters, zones, skills)
-- arrives in the player's language. Delphi's own sentences it has to carry itself. They are written in English in the
-- code, each wrapped as L["..."], and the English is the key: with no translation, L gives the English back. A
-- translation is one file, Locale-xxXX.lua, that calls D.AddLocale("xxXX", { ["English"] = "Translation", ... }) and
-- is listed in Delphi.toc after this file. Only the file for the game's own language is kept.
--
-- Words with %s or %d in them are patterns; a translation may reorder them as %1$s, %2$d (the game allows that).
-- tools/locale.py lists every key in the code and checks each translation against it.
local _, D = ...

local locale = type(GetLocale) == "function" and GetLocale() or "enUS"
if type(locale) ~= "string" then locale = "enUS" end
D.locale = locale

local L = setmetatable({}, { __index = function(_, key) return key end })
D.L = L

function D.AddLocale(code, words)
    if code ~= D.locale or type(words) ~= "table" then return end
    for english, translated in pairs(words) do
        if type(english) == "string" and type(translated) == "string" and translated ~= "" then rawset(L, english, translated) end
    end
end
