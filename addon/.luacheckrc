-- luacheck settings for Delphi. The game runs Lua 5.1.
std = "lua51"
max_line_length = 180
-- Generated files: compiled, and checked by the tests and by tools/locale.py, instead of linted.
exclude_files = { "Delphi/Data.lua", "Delphi/Locale-*.lua" }

-- Globals the addon defines.
globals = { "DelphiDB", "SLASH_DELPHI1", "SlashCmdList", "StaticPopupDialogs", "DelphiQuestListSkins" }

-- Game globals the addon reads. Every one of these is checked against the Forever export by tools/check_addon_api.py.
read_globals = {
    "AddonCompartmentFrame", "Settings", "C_Map", "C_QuestLine", "C_QuestLog", "C_Timer", "CreateFrame", "GetCursorPosition", "GetQuestLogRewardXP",
    "HaveQuestData", "UISpecialFrames", "EventRegistry", "GetLocale", "ObjectiveTrackerFrame", "LibStub", "EllesmereUI", "EnhancedQuestTrackerFrame", "C_TaskQuest", "C_QuestInfoSystem", "C_PlayerInfo", "C_TooltipInfo", "GetQuestFactionGroup", "GetQuestUiMapID",
    "C_GossipInfo", "C_Minimap", "StaticPopup_Show", "MenuUtil", "Enum", "C_SkillInfo", "C_TradeSkillUI", "C_SpellBook", "C_Spell", "C_Item", "ITEM_SPELL_KNOWN", "GetQuestID", "C_NamePlate", "Minimap", "CreateVector2D", "C_MapExplorationInfo", "GetPlayerFacing", "GetCVar", "UNKNOWNOBJECT", "UNKNOWN", "RETRIEVING_DATA", "GetNumAvailableQuests", "GetAvailableQuestInfo", "GetQuestLogRewardMoney", "GetNumQuestLogRewards", "GetNumQuestLogChoices", "GetQuestLink", "IsQuestSequenced", "DEFAULT_CHAT_FRAME", "GameTooltip", "GetBuildInfo", "InCombatLockdown",
    "OpenWorldMap", "UIParent", "UnitClass", "UnitFactionGroup", "UnitGUID", "UnitLevel", "UnitName", "UnitRace", "UnitXP", "UnitXPMax",
    "WorldMapFrame", "canaccessvalue", "hooksecurefunc", "issecretvalue", "strsplit", "time",
}

files["tests/"] = { std = "+lua51", globals = { "DelphiDB", "SLASH_DELPHI1", "SlashCmdList", "_G" }, read_globals = {}, allow_defined_top = true, ignore = { "111", "112", "113", "121", "122", "142", "143", "212", "631" } }
