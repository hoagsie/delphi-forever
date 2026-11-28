-- Delphi: the quest list, a small frame that stands under the game's own quest tracker.
--
-- It shows what the window shows under "Next on your journey", and a click on a line does what a click there does:
-- it marks where the quest starts. It is there so the journey stays in view while the window is shut. It never
-- touches the game's tracker or the quest log. It only stands under the tracker, and reads where that frame ends.
--
-- Where it stands. Snapped, which is how it starts, it hangs from the bottom of the game's tracker and follows it as
-- quests come and go. Unsnapped, it stays where it was dropped. It is moved in the game's Edit Mode: while Edit Mode
-- is on the list wears a blue cover that can be dragged, and dropped just under the tracker it snaps again. The game
-- gives addons no way to add a frame to Edit Mode's own list of things, so the list only listens for Edit Mode
-- starting and ending (two announcements the game makes for anyone).
--
-- What it asks of the game's servers. A quest's name comes from the game, and a name the client does not hold has to
-- be asked for. The list is on screen from login, and nothing of Delphi's asks the servers anything at login by
-- itself. So until the player turns to Delphi (opens the window, points at the list, shows or hides it) the list only
-- reads the names the client already holds, and shows a quest's number where it holds none. After that a missing name
-- is asked for once, when its line is on screen, and never in the middle of a fight.
--
-- How it looks. Like a part of the game's tracker: the tracker's own heading art, fonts and colours, laid out as it
-- lays out a quest, and as wide as the tracker it hangs from unless the player gives it a width. Addons that restyle the interface
-- can restyle it: every part has a name, and a skin can ask to be told as parts are made. docs/SKINNING.md says how.
-- Masque, if it is installed, is handed the list's two kinds of icon button.
local _, D = ...
local L = D.L
local UI = D.UI
local plain = D.plain

local WIDTH, MIN_WIDTH, MAX_WIDTH = 260, 180, 500
local HEADER_H, HEADER_GAP, ROW_GAP, LINE_GAP, INSET, GAP, MIN_LINE = 26, 6, 8, 3, 30, 4, 12
local ROWS, MOST_ROWS = 5, 10
local NEAR = 48              -- how close to its place under the tracker the list must be dropped to snap there
local AVAILABLE = "Interface\\GossipFrame\\AvailableQuestIcon"       -- the game's "!": not picked up yet
local IN_LOG = "Interface\\GossipFrame\\IncompleteQuestIcon"         -- the game's grey "?": in the log
local GEAR = "Interface\\WorldMap\\Gear_64Grey"                       -- the game's gear, for "options"
-- The art of the game's tracker: the bar behind a heading inside it, and the button that folds a heading shut.
local HEADER_ART = "UI-QuestTracker-Secondary-Objective-Header"
local FOLD_ART = { [false] = "ui-questtrackerbutton-secondary-collapse", [true] = "ui-questtrackerbutton-secondary-expand" }
local FOLD_PRESSED = { [false] = "ui-questtrackerbutton-secondary-collapse-pressed", [true] = "ui-questtrackerbutton-secondary-expand-pressed" }
local FOLD_LIT = "ui-questtrackerbutton-yellow-highlight"
local YELLOW, GREY = { 1, 0.82, 0 }, { 0.8, 0.8, 0.8 }               -- the tracker's colours for a quest's name and for a line under it

local list, cover
local editing, due, broken, hooked, awake = false, false, false, false, false
local placed                 -- how the list is anchored now, so it is only anchored again when that changes

-- Skins. An addon that wants to restyle the list adds a function to this table, before or after Delphi loads:
--     DelphiQuestListSkins = DelphiQuestListSkins or {}
--     table.insert(DelphiQuestListSkins, function(what, list, row) ... end)
-- It is called with "built" once the list exists, "row" for each line as it is made, and "updated" after every redraw.
-- A skin added late is told "built" and every "row" there is, the next time the list is drawn.
DelphiQuestListSkins = type(DelphiQuestListSkins) == "table" and DelphiQuestListSkins or {}
local told = {}
local function Skin(what, row)
    if not list then return end
    for _, skin in ipairs(DelphiQuestListSkins) do
        if type(skin) == "function" then
            if not told[skin] then
                told[skin] = true
                pcall(skin, "built", list)
                for _, made in ipairs(list.Rows) do pcall(skin, "row", list, made) end
                if what == "updated" then pcall(skin, what, list) end
            else
                pcall(skin, what, list, row)
            end
        end
    end
end

-- Masque skins buttons that hold an icon, and nothing else: the list's two kinds of icon button are handed to it, in
-- a group of their own ("Delphi", "Quest list") that the player can skin or switch off in Masque's options. Masque is
-- found through LibStub, the shared way libraries are handed out. If it is not installed, or says no, nothing happens.
-- (Its API as documented in its wiki: Masque:Group(addon, group), Group:AddButton(button, regions, type, strict).)
local masque
local function Masque()
    if masque == nil then
        masque = false
        if LibStub then
            local ok, lib = pcall(LibStub, "Masque", true)
            if ok and type(lib) == "table" and type(lib.Group) == "function" then
                local made, group = pcall(lib.Group, lib, "Delphi", "Quest list")
                if made and type(group) == "table" and type(group.AddButton) == "function" then masque = group end
            end
        end
    end
    return masque or nil
end

-- EllesmereUI publishes a way for an addon to skin its own frames (SKINNING_API.md in its repository): register a
-- function, be handed a set of tools, keep them for frames made later. Delphi asks only for the player's chosen font
-- on the list's text and a squared icon in its heading; the list keeps its shape. EllesmereUI runs the function at
-- login, and not at all if the player has switched Delphi's skin off in its options. The skin is added to the list of
-- skins like anyone else's.
if type(EllesmereUI) == "table" and type(EllesmereUI.RegisterSkin) == "function" then
    pcall(EllesmereUI.RegisterSkin, "Delphi", function(S)
        if type(S) ~= "table" then return end
        local function font(text) if type(S.Font) == "function" and text then pcall(S.Font, text) end end
        table.insert(DelphiQuestListSkins, function(what, made, row)
            if what == "built" then
                font(made.Header.Text)
                font(made.Empty)
                if type(S.SquareIcon) == "function" then pcall(S.SquareIcon, made.Header.Icon, made.Header.IconButton) end
            elseif what == "row" then
                font(row.Text)
                font(row.Detail)
            end
        end)
    end)
end

local function Kept()
    local s = D.db.list
    if type(s) ~= "table" then
        s = {}
        D.db.list = s
    end
    if s.shown == nil then s.shown = true end
    if s.snap == nil then s.snap = true end
    s.rows = math.max(1, math.min(MOST_ROWS, tonumber(s.rows) or ROWS))
    return s
end

local function IsFrame(f)
    return type(f) == "table" and type(f.IsShown) == "function" and type(f.GetLeft) == "function"
end

-- Where the list hangs when it is snapped: the frame it hangs from, which corner of it, how far right and down, and
-- the game's tracker itself. Nothing if the tracker is not there or has not been laid out.
--
-- This leans on how the game's tracker is built, so each part is looked for before it is used: its background
-- (NineSlice) ends where its last block ends; with the tracker folded shut only its heading (Header) is left; with
-- nothing tracked the tracker is hidden, and the list takes its place at the top.
--
-- Another addon may have put the game's tracker away and stand in its place (Enhanced Quest Tracker does: it moves
-- the game's tracker under a hidden frame, so the tracker is "shown" and yet not on screen). A tracker that is not on
-- screen is not hung from. Enhanced Quest Tracker's own frame is, by its bottom edge; nothing of it is touched.
local function OnScreen(f)
    return IsFrame(f) and type(f.IsVisible) == "function" and f:IsVisible() == true
end
local function Hang()
    local game = ObjectiveTrackerFrame
    local left = IsFrame(game) and plain(game:GetLeft())
    if type(left) == "number" then
        if OnScreen(game) then
            local folded = type(game.IsCollapsed) == "function" and game:IsCollapsed() == true
            local slice, header = game.NineSlice, game.Header
            if not folded and IsFrame(slice) and slice:IsShown() then
                local sliceLeft = plain(slice:GetLeft())
                if type(sliceLeft) == "number" then return slice, "BOTTOMLEFT", left - sliceLeft, -GAP, game end
            end
            if IsFrame(header) and header:IsShown() then return header, "BOTTOMLEFT", 0, -GAP, game end
            return game, "TOPLEFT", 0, 0, game
        elseif not game:IsShown() and type(game.GetParent) == "function" and OnScreen(game:GetParent()) then
            return game, "TOPLEFT", 0, 0, game          -- nothing is tracked: the list takes the tracker's place
        end
    end
    local other = EnhancedQuestTrackerFrame
    if OnScreen(other) and type(plain(other:GetLeft())) == "number" then return other, "BOTTOMLEFT", 0, -GAP, other end
    return nil
end

-- How many of the list's own units one of another frame's is: the two differ if something has scaled the tracker.
local function Ratio(other)
    local theirs = type(other.GetEffectiveScale) == "function" and plain(other:GetEffectiveScale())
    local ours = plain(list:GetEffectiveScale())
    if type(theirs) ~= "number" or type(ours) ~= "number" or ours <= 0 or theirs <= 0 then return 1 end
    return theirs / ours
end

local function Place()
    if not list then return end
    local s = Kept()
    local under, corner, x, y, game
    if s.snap then under, corner, x, y, game = Hang() end
    local ratio = under and Ratio(game) or 1
    -- As wide as the tracker it hangs from, unless the player has given it a width of its own (in Edit Mode).
    local width = type(s.width) == "number" and s.width or nil
    if not width and under then
        local theirs = plain(game:GetWidth())
        width = type(theirs) == "number" and theirs > 100 and theirs * ratio or nil
    end
    width = width or WIDTH
    local key = (under and ("%s %s %.1f %.3f"):format(tostring(under), corner, x, ratio) or ("free %s %s"):format(tostring(s.x), tostring(s.y))) .. (" %.1f"):format(width)
    if key == placed then return end
    placed = key
    list:ClearAllPoints()
    list:SetWidth(width)
    if under then
        list:SetPoint("TOPLEFT", under, corner, x * ratio, y)
    else
        if type(s.x) == "number" and type(s.y) == "number" then
            list:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", s.x, s.y)
        else
            list:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -110, -330)
        end
    end
    list.snapped = under ~= nil
end

-- Follow the game's tracker as it folds, empties and fills. These are hooks that run after the game's own code and
-- change nothing of its.
local function Follow()
    if hooked then return end
    local game = ObjectiveTrackerFrame
    if not IsFrame(game) then return end
    hooked = true
    if type(game.Update) == "function" then pcall(hooksecurefunc, game, "Update", Place) end
    pcall(game.HookScript, game, "OnShow", Place)
    pcall(game.HookScript, game, "OnHide", Place)
end

local function IconButton(parent, size)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button.Icon = button:CreateTexture(nil, "ARTWORK")
    button.Icon:SetAllPoints()
    local group = Masque()
    if group then pcall(group.AddButton, group, button, { Icon = button.Icon }, nil, true) end
    return button
end

-- A line of the list, laid out as the game's tracker lays out a quest: a mark in a margin at the left, the quest's name,
-- and a line under it. Both are in the tracker's line font, which follows the text size chosen for the tracker in Edit
-- Mode: the name in the tracker's yellow, the line under it in its grey. Each line hangs from the one above and is as
-- tall as its text, so a larger font makes the list longer and never crowds it.
local function Row(i)
    local row = CreateFrame("Button", nil, list)
    row:SetHeight(2 * MIN_LINE + LINE_GAP)
    local above = list.Rows[i - 1]
    if above then
        row:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -ROW_GAP)
        row:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -ROW_GAP)
    else
        row:SetPoint("TOPLEFT", list.Header, "BOTTOMLEFT", 0, -HEADER_GAP)
        row:SetPoint("TOPRIGHT", list.Header, "BOTTOMRIGHT", 0, -HEADER_GAP)
    end
    row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.Highlight:SetAllPoints()
    row.Highlight:SetColorTexture(1, 1, 1, 0.08)
    row.Selected = row:CreateTexture(nil, "BACKGROUND")
    row.Selected:SetAllPoints()
    row.Selected:SetColorTexture(UI.BRASS[1], UI.BRASS[2], UI.BRASS[3], 0.2)
    row.Selected:Hide()
    row.IconButton = IconButton(row, 16)
    row.IconButton:SetPoint("TOP", row, "TOPLEFT", INSET / 2, 1)
    row.Icon = row.IconButton.Icon
    row.Text = row:CreateFontString(nil, "OVERLAY", "ObjectiveTrackerLineFont")
    row.Text:SetPoint("TOPLEFT", row, "TOPLEFT", INSET, 0)
    row.Text:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, 0)
    row.Text:SetJustifyH("LEFT")
    row.Text:SetWordWrap(false)
    row.Text:SetTextColor(YELLOW[1], YELLOW[2], YELLOW[3])
    row.Detail = row:CreateFontString(nil, "OVERLAY", "ObjectiveTrackerLineFont")
    row.Detail:SetPoint("TOPLEFT", row.Text, "BOTTOMLEFT", 0, -LINE_GAP)
    row.Detail:SetPoint("TOPRIGHT", row.Text, "BOTTOMRIGHT", 0, -LINE_GAP)
    row.Detail:SetJustifyH("LEFT")
    row.Detail:SetWordWrap(false)
    row.Detail:SetTextColor(GREY[1], GREY[2], GREY[3])
    -- A click anywhere on the line, the icon included, is a click on the same quest in the window.
    local function click()
        UI.WakeQuestList(true)
        if row.quest then UI.Mark(row.quest) end
    end
    row:SetScript("OnClick", click)
    row.IconButton:SetScript("OnClick", click)
    row:SetScript("OnEnter", function(self)
        UI.WakeQuestList()
        if not self.quest then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText((D.QuestTitle(self.quest.id)))
        GameTooltip:AddLine(L["Click to mark where this quest starts."], 1, 1, 1)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    list.Rows[i] = row
    Skin("row", row)
    return row
end

-- A small button in the heading with a line of help when pointed at.
local function HeaderButton(header, size, tip, click)
    local button = CreateFrame("Button", nil, header)
    button:SetSize(size, size)
    button:SetScript("OnClick", click)
    button:SetScript("OnEnter", function(self)
        UI.WakeQuestList()
        if not tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(tip)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

local function Build()
    list = CreateFrame("Frame", "DelphiQuestList", UIParent)
    list:SetSize(WIDTH, HEADER_H)
    list:SetFrameStrata("LOW")                 -- where the game's tracker is
    list:SetClampedToScreen(true)
    list:SetMovable(true)
    list.Rows = {}
    list.Background = list:CreateTexture(nil, "BACKGROUND")
    list.Background:SetAllPoints()
    list.Background:SetColorTexture(0, 0, 0, 0)        -- nothing behind it, as shipped; there for a skin to fill

    -- The heading: the bar the game's tracker puts behind a heading, Delphi's icon in the margin, and at the right a
    -- gear for the options and the tracker's own button for folding shut.
    local header = CreateFrame("Button", nil, list)
    header:SetHeight(HEADER_H)
    header:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 0)
    header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    header:SetScript("OnClick", function(self, button) if button == "RightButton" then UI.QuestListMenu(self) end end)
    header:SetScript("OnEnter", function() UI.WakeQuestList() end)
    header.Background = header:CreateTexture(nil, "BACKGROUND")
    header.Background:SetAllPoints()
    header.Background:SetAtlas(HEADER_ART)
    header.IconButton = IconButton(header, 18)
    header.IconButton:SetPoint("CENTER", header, "LEFT", INSET / 2, 0)
    header.Icon = header.IconButton.Icon
    header.Icon:SetTexture(UI.ICON)
    header.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    header.IconButton:SetScript("OnClick", function() UI.Toggle() end)
    header.IconButton:SetScript("OnEnter", function(self)
        UI.WakeQuestList()
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Open Delphi"])
        GameTooltip:Show()
    end)
    header.IconButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    header.MinimizeButton = HeaderButton(header, 16, nil, function()
        local s = Kept()
        s.folded = not s.folded or nil
        UI.RefreshQuestList()
    end)
    header.MinimizeButton:SetPoint("RIGHT", header, "RIGHT", -2, 0)
    header.MinimizeButton:SetHighlightAtlas(FOLD_LIT, "ADD")
    header.SettingsButton = HeaderButton(header, 16, L["Delphi's options"], function() UI.OpenOptions() end)
    header.SettingsButton:SetPoint("RIGHT", header.MinimizeButton, "LEFT", -5, 0)
    header.SettingsButton.Icon = header.SettingsButton:CreateTexture(nil, "ARTWORK")
    header.SettingsButton.Icon:SetAllPoints()
    header.SettingsButton.Icon:SetTexture(GEAR)
    header.SettingsButton:SetHighlightTexture(GEAR, "ADD")
    header.Text = header:CreateFontString(nil, "OVERLAY", "ObjectiveTrackerHeaderFont")
    header.Text:SetPoint("LEFT", header, "LEFT", INSET, 0)
    header.Text:SetPoint("RIGHT", header.SettingsButton, "LEFT", -4, 0)
    header.Text:SetJustifyH("LEFT")
    header.Text:SetWordWrap(false)
    header.Text:SetTextColor(YELLOW[1], YELLOW[2], YELLOW[3])
    list.Header = header

    list.Empty = list:CreateFontString(nil, "OVERLAY", "ObjectiveTrackerLineFont")
    list.Empty:SetPoint("TOPLEFT", header, "BOTTOMLEFT", INSET, -HEADER_GAP)
    list.Empty:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -4, -HEADER_GAP)
    list.Empty:SetJustifyH("LEFT")
    list.Empty:SetTextColor(0.6, 0.6, 0.6)
    list.Empty:SetText(L["Nothing to pick up at this level."])
    Skin("built")
end

-- The cover the list wears while the game's Edit Mode is on: something to take hold of.
local function Cover()
    if cover then return cover end
    cover = CreateFrame("Button", nil, list)
    cover:SetPoint("TOPLEFT", list, "TOPLEFT", -4, 4)
    cover:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 4, -4)
    cover:SetFrameStrata("MEDIUM")
    cover:SetFrameLevel(1000)
    cover.Fill = cover:CreateTexture(nil, "BACKGROUND")
    cover.Fill:SetAllPoints()
    cover.Fill:SetColorTexture(0.10, 0.50, 0.95, 0.40)
    cover.Label = cover:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    cover.Label:SetPoint("TOP", cover, "TOP", 0, -6)
    cover.Label:SetText(L["Delphi's quest list"])
    cover.Hint = cover:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cover.Hint:SetPoint("TOP", cover.Label, "BOTTOM", 0, -3)
    cover.Hint:SetWidth(WIDTH - 16)
    cover:RegisterForDrag("LeftButton")
    cover:RegisterForClicks("RightButtonUp")
    cover:SetScript("OnClick", function(self, button) if button == "RightButton" then UI.QuestListMenu(self) end end)
    cover:SetScript("OnDragStart", function() UI.QuestListDrag(true) end)
    cover:SetScript("OnDragStop", function() UI.QuestListDrag(false) end)
    -- A grip down the right edge: drag it to give the list a width of its own.
    cover.Grip = CreateFrame("Button", nil, cover)
    cover.Grip:SetWidth(10)
    cover.Grip:SetPoint("TOPRIGHT", cover, "TOPRIGHT", 0, 0)
    cover.Grip:SetPoint("BOTTOMRIGHT", cover, "BOTTOMRIGHT", 0, 0)
    cover.Grip.Fill = cover.Grip:CreateTexture(nil, "ARTWORK")
    cover.Grip.Fill:SetAllPoints()
    cover.Grip.Fill:SetColorTexture(1, 1, 1, 0.55)
    cover.Grip:RegisterForDrag("LeftButton")
    cover.Grip:SetScript("OnDragStart", function() UI.QuestListSize(true) end)
    cover.Grip:SetScript("OnDragStop", function() UI.QuestListSize(false) end)
    cover.Grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Drag to change the width."])
        GameTooltip:Show()
    end)
    cover.Grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    list.EditModeCover = cover
    return cover
end

-- Draw the list: the first few quests of the road, as the window lists them.
function UI.RefreshQuestList()
    if not D.db or not D.ready or broken then return end
    local s = Kept()
    if not s.shown and not editing then
        if list then list:Hide() end
        return
    end
    if not list then
        local ok, err = pcall(Build)
        if not ok then
            broken, list = true, nil
            D.Print(L["could not build the quest list: %s"]:format(tostring(err)))
            return
        end
    end
    Follow()
    -- The road is worked out again only when something has changed, and not in the middle of a fight: until the
    -- fight is over the list shows the road as it was.
    if D.roadStale and D.roadView and type(InCombatLockdown) == "function" and InCombatLockdown() then
        due = true
    else
        D.Road()
        due = false
    end
    local used = D.roadView and D.roadView.used or {}
    local marked = UI.MarkedQuest()
    marked = marked and marked.id
    -- Names: only what the client holds, until the player has turned to Delphi, and while a fight is on.
    local fighting = type(InCombatLockdown) == "function" and InCombatLockdown()
    local quiet = not awake or fighting
    local function tall(text)
        local h = plain(text:GetStringHeight())
        return type(h) == "number" and h >= MIN_LINE and h or MIN_LINE
    end
    local shown, height = 0, HEADER_H
    if not s.folded then
        for i = 1, s.rows do
            local q = used[i]
            if not q then break end
            local row = list.Rows[i] or Row(i)
            row.quest = q
            local label = D.LabelShown(q.kind or q.tag)
            local title, named = D.QuestTitle(q.id, quiet)
            if not named and awake and fighting then due = true end        -- asked for when the fight is over
            row.Text:SetText(title .. (label and ("  |cffcba657" .. label .. "|r") or ""))
            local inLog = D.InLog(q.id)
            local where = D.MapName(q.map) or L["place not on record"]
            if inLog then where = L["in your log  -  %s"]:format(where) end
            row.Detail:SetText(("%s  %s"):format(tostring(q.lv), where))
            row.Icon:SetTexture(inLog and IN_LOG or AVAILABLE)
            if q.id == marked then row.Selected:Show() else row.Selected:Hide() end
            local rowHeight = tall(row.Text) + LINE_GAP + tall(row.Detail)
            row:SetHeight(rowHeight)
            height = height + (i == 1 and HEADER_GAP or ROW_GAP) + rowHeight
            row:Show()
            shown = i
        end
    end
    for i = shown + 1, #list.Rows do
        list.Rows[i].quest = nil
        list.Rows[i]:Hide()
    end
    local empty = shown == 0 and not s.folded
    if empty then list.Empty:Show() else list.Empty:Hide() end
    if empty then height = height + HEADER_GAP + tall(list.Empty) end
    list:SetHeight(height)
    local _, odyssey = D.Odysseys()
    list.Header.Text:SetText(odyssey or L["Next on your odyssey"])
    local folded = s.folded and true or false
    list.Header.MinimizeButton:SetNormalAtlas(FOLD_ART[folded])
    list.Header.MinimizeButton:SetPushedAtlas(FOLD_PRESSED[folded])
    list:SetAlpha(s.shown and 1 or 0.5)
    list:Show()
    Place()
    if cover then cover.Hint:SetText(s.shown and L["Drag to move. Drop it under the quest tracker to snap it there."] or L["Hidden. Right-click to show it."]) end
    Skin("updated")
end

-- The player has turned to Delphi: from now on the list may ask the game for a name it does not hold. `later` is for
-- a caller that is about to draw the list itself.
function UI.WakeQuestList(later)
    if awake then return end
    awake = true
    if not later then UI.RefreshQuestList() end
end

-- Start again from nothing. The tests do, between one case and the next.
function UI.ForgetQuestList()
    if list then list:Hide() end
    list, cover, placed, masque = nil, nil, nil, nil
    editing, due, broken, hooked, awake = false, false, false, false, false
    told = {}
end

-- Out of a fight: draw what was put off.
function UI.QuestListDue()
    if due then UI.RefreshQuestList() end
end

-- Show or hide the list (with nothing said, the other of what it is now). `say` puts a line in the chat window.
function UI.ShowQuestList(on, say)
    if not D.db then return end
    local s = Kept()
    if on == nil then on = not s.shown end
    s.shown = on and true or false
    awake = true
    UI.RefreshQuestList()
    if say then
        D.Print(s.shown and L["the quest list is shown. Right-click its heading for more."] or L["the quest list is hidden. /delphi list brings it back."])
    end
    if UI.options and UI.options.list then UI.options.list:Sync() end
end

-- Hang it under the game's tracker, or let go of it where it stands.
function UI.SnapQuestList(on)
    if not D.db then return end
    local s = Kept()
    on = on and true or false
    if not on and s.snap and list then
        local x, y = plain(list:GetLeft()), plain(list:GetTop())
        if type(x) == "number" and type(y) == "number" then s.x, s.y = x, y end
    end
    s.snap = on
    placed = nil
    UI.RefreshQuestList()
end

function UI.QuestListMenu(owner)
    if type(MenuUtil) ~= "table" or type(MenuUtil.CreateContextMenu) ~= "function" then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Delphi")
        root:CreateCheckbox(L["Show this list"], function() return Kept().shown end, function() UI.ShowQuestList(nil, not editing) end)
        root:CreateCheckbox(L["Keep it under the quest tracker"], function() return Kept().snap end, function() UI.SnapQuestList(not Kept().snap) end)
        if type(Kept().width) == "number" then
            root:CreateButton(L["Match the quest tracker's width"], function()
                Kept().width = nil
                placed = nil
                UI.RefreshQuestList()
            end)
        end
        root:CreateButton(L["Open Delphi"], function() UI.Open() end)
    end)
end

-- Dragging the cover in Edit Mode. Taking hold of a snapped list lets go of the tracker first, where it stands.
-- Dropped within reach of its place under the tracker, it snaps there again.
function UI.QuestListDrag(start)
    if not list then return end
    local s = Kept()
    if start then
        if s.snap then UI.SnapQuestList(false) end
        list:StartMoving()
        return
    end
    list:StopMovingOrSizing()
    list:SetUserPlaced(false)                   -- its place is kept in Delphi's own settings, not in the game's layout file
    placed = nil                                -- the game anchored the frame itself while it was dragged
    local x, y = plain(list:GetLeft()), plain(list:GetTop())
    if type(x) == "number" and type(y) == "number" then
        s.x, s.y = x, y
        local under, corner, dx, dy, game = Hang()
        if under then
            local ratio = Ratio(game)
            local hx = plain(under:GetLeft())
            local hy = corner == "TOPLEFT" and plain(under:GetTop()) or plain(under:GetBottom())
            if type(hx) == "number" and type(hy) == "number"
                and math.abs(x - (hx + dx) * ratio) <= NEAR and math.abs(y - (hy * ratio + dy)) <= NEAR then
                s.snap = true
            end
        end
    end
    UI.RefreshQuestList()
end

-- Dragging the grip in Edit Mode: the list keeps the width it is left with, snapped or not, until the player asks
-- for the tracker's width again (the menu).
function UI.QuestListSize(start)
    if not list then return end
    local s = Kept()
    if start then
        list:SetResizable(true)
        list:SetResizeBounds(MIN_WIDTH, 10, MAX_WIDTH, 2000)
        list:StartSizing("RIGHT")
        return
    end
    list:StopMovingOrSizing()
    list:SetUserPlaced(false)
    placed = nil
    local width = plain(list:GetWidth())
    if type(width) == "number" then s.width = math.max(MIN_WIDTH, math.min(MAX_WIDTH, math.floor(width + 0.5))) end
    UI.RefreshQuestList()
end

-- The game's Edit Mode has started or ended.
function UI.QuestListEditMode(on)
    editing = on and true or false
    if not D.db or not D.ready then return end
    UI.RefreshQuestList()
    if not list then return end
    if editing then
        Cover():Show()
        UI.RefreshQuestList()                   -- the cover's own line of text
    elseif cover then
        cover:Hide()
    end
end

-- Listen for Edit Mode. Called once, at login.
local listening = {}
function UI.RegisterQuestList()
    if listening.done or type(EventRegistry) ~= "table" or type(EventRegistry.RegisterCallback) ~= "function" then return end
    listening.done = true
    EventRegistry:RegisterCallback("EditMode.Enter", function() UI.QuestListEditMode(true) end, listening)
    EventRegistry:RegisterCallback("EditMode.Exit", function() UI.QuestListEditMode(false) end, listening)
end
