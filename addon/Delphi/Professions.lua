-- Delphi: the profession tracker, a panel down the right of the window.
--
-- One heading per profession the character has: its rank as a bar, the next tier and where to learn it, then its recipes
-- in groups: what a trainer will teach now, what a trainer teaches later, what is sold, what a quest gives, and what is
-- already known. Clicking a recipe marks the nearest trainer or seller for the character's side on the maps, says so in
-- chat, and lights every other recipe on the list that the same trainer or seller has.
--
-- Nothing here asks the server about quests. A recipe's name comes from the game by its spell (the client knows its own
-- spells) or, for a recipe item the client has not met, by asking the game to load that item, as hovering over an item
-- does: once per item, and only for lines that are on screen in a group the player has opened.
local _, D = ...
local L = D.L
local UI = D.UI

local PANEL_W, HEAD_H, TIER_H, GROUP_H, ROW_H = 340, 34, 34, 20, 18
local panel, scroll, content, thumb, toggle
local pool = {}
local offset, range = 0, 0
local selected                                                   -- the trainer or seller whose recipes are lit (npc id)
local asked = {}                                                 -- recipe items whose name has been asked for
local names = {}                                                 -- recipe item -> its name, once the game has given it
local itemState = {}                                             -- recipe item -> { known = bool, skill = number }

local GROUPS = {                                                 -- key, label, open unless the player closed it
    { "now", L["A trainer will teach you now"], true },
    { "later", L["A trainer teaches these later"], false },
    { "sold", L["Sold by a vendor"], false },
    { "quest", L["From a quest"], true },
    { "known", L["You know"], false },
}
local TIERS = { Journeyman = L["Journeyman"], Expert = L["Expert"], Artisan = L["Artisan"] }    -- a tier as the data names it -> as shown

---------------------------------------------------------------------------------------------------------------
-- What to show: plain data, no frames
---------------------------------------------------------------------------------------------------------------
local function Open(key, default)
    local saved = D.db.profOpen[key]
    if saved == nil then return default end
    return saved
end

-- Which profession a recipe item belongs to: the data's name for it.
local itemProfession
local function ProfessionOfItem(item)
    if not itemProfession then
        itemProfession = {}
        for name, list in pairs(D.data.recipes or {}) do
            for _, recipe in ipairs(list) do
                if recipe.it then itemProfession[recipe.it] = name end
            end
        end
    end
    return itemProfession[item]
end

-- What a recipe item's own tooltip says: whether the character knows it already, and the skill it needs. Read only once
-- the client has the item (its name has arrived), so this never causes a request of its own.
local function ItemState(item)
    if itemState[item] then return itemState[item] end
    if type(C_TooltipInfo) ~= "table" or not C_TooltipInfo.GetItemByID then return nil end
    local data = D.call(C_TooltipInfo.GetItemByID, item)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local state, knownText = {}, type(ITEM_SPELL_KNOWN) == "string" and ITEM_SPELL_KNOWN or "Already known"
    -- The profession as the tooltip spells it: the game's own name for it, in the player's language.
    local profession = ProfessionOfItem(item)
    profession = profession and ((D.Skills()[profession] or {}).shown or profession)
    for _, line in ipairs(data.lines) do
        local text = type(line) == "table" and D.plain(line.leftText)
        if type(text) == "string" then
            if text == knownText then state.known = true end
            -- The skill it needs: the line that names its profession and ends in a number in brackets ("Requires Alchemy
            -- (190)"). A reagent line can end that way too, so the profession's name must be on the line. (Seen in game,
            -- 2026-11-27: a recipe showed skill 4, from a reagent count.)
            local skill = profession and text:find(profession, 1, true) and text:match("%((%d+)%)%s*$")
            if skill and not state.skill then state.skill = tonumber(skill) end
        end
    end
    itemState[item] = state
    return state
end

-- Where to go for a recipe: the nearest trainer seen teaching it or seller of it that this side can use; for a trainer's
-- recipe with no such trainer on record, the nearest trainer of the profession able to teach at that skill.
local function SourceOf(recipe, profession, c)
    local npc, at = D.NearestNpc(recipe.t or recipe.v, c)
    if npc then return npc, at, false end
    if not recipe.t then return nil end
    local tiers = D.data.professions and D.data.professions[profession]
    for _, tier in ipairs(tiers or {}) do
        if tier.cap >= (recipe.sk or 0) then
            local best, bestYards
            for _, source in ipairs(tier.src) do
                if source.h == "t" and source.n and (source.s == "B" or source.s == "U" or source.s == c.sideCode) then
                    local east, north = D.Offset(source.p)
                    local yards = (east and east ~= false) and math.sqrt(east * east + north * north) or nil
                    if not best or (yards and (not bestYards or yards < bestYards)) then best, bestYards = source, yards or bestYards end
                end
            end
            if best then return best.n, best.p, true end
        end
    end
    return nil
end
UI.RecipeSource = SourceOf
UI.RecipeItemState = ItemState

-- The rows of the panel, top to bottom, for the character as they are now.
function UI.ProfessionRows()
    D.db.profOpen = D.db.profOpen or {}
    local c, rows, recipes = D.Character(), {}, D.data.recipes or {}
    for _, step in ipairs(D.ProfessionSteps()) do
        local name = step.name
        local open = Open(name, false)
        rows[#rows + 1] = { kind = "head", key = name, name = step.shown or name, rank = step.rank, max = step.max, open = open }
        if open then
            rows[#rows + 1] = { kind = "tier", step = step }
            local groups = { now = {}, later = {}, sold = {}, quest = {}, known = {} }
            local loot = 0
            for _, recipe in ipairs(recipes[name] or {}) do
                local state = recipe.it and itemState[recipe.it]
                local known = (recipe.i and D.RecipeKnown(recipe.i)) or (state and state.known)
                local group
                if known then
                    group = "known"
                elseif recipe.t then
                    group = ((recipe.sk or 0) <= step.rank and (not recipe.lv or (c.level or 0) >= recipe.lv)) and "now" or "later"
                elseif recipe.v and D.NearestNpc(recipe.v, c) then
                    group = "sold"
                elseif recipe.q then
                    group = "quest"
                end
                if group then table.insert(groups[group], recipe) end
                if recipe.d and not known then loot = loot + 1 end
            end
            for _, g in ipairs(GROUPS) do
                local list = groups[g[1]]
                if #list > 0 then
                    local key = name .. ":" .. g[1]
                    local groupOpen = Open(key, g[3])
                    rows[#rows + 1] = { kind = "group", key = key, label = g[2], n = #list, open = groupOpen }
                    if groupOpen then
                        for _, recipe in ipairs(list) do
                            rows[#rows + 1] = { kind = "recipe", recipe = recipe, profession = name, group = g[1] }
                        end
                    end
                end
            end
            if step.rank > 1 and #groups.known == 0 and (#groups.now + #groups.later) > 0 then
                rows[#rows + 1] = { kind = "note", text = L["Open your %s window once so Delphi can see what you already know."]:format(step.shown or name) }
            end
        end
    end
    return rows
end

---------------------------------------------------------------------------------------------------------------
-- Clicking
---------------------------------------------------------------------------------------------------------------
local function NameOf(recipe)
    return (recipe.it and names[recipe.it]) or (recipe.i and D.RecipeName(recipe, true)) or L["Recipe %s"]:format(tostring(recipe.i or recipe.it))
end

-- Mark where to get a recipe, say so, and light the other recipes the same trainer or seller has.
function UI.SelectRecipe(row)
    local c, recipe = D.Character(), row.recipe
    local npc, at, anyTrainer = SourceOf(recipe, row.profession, c)
    if not npc then
        selected = nil
        local quest = recipe.q and recipe.q[1]
        local q = quest and D.data.quests[quest]
        if q then
            UI.Mark({ id = quest, pos = q.p, map = q.z or (q.p and q.p[1]) or 0 })
        else
            D.Print(L["%s: no trainer or seller your side can use is on record."]:format(NameOf(recipe)))
            UI.Update()
        end
        return
    end
    local others = 0
    for _, other in ipairs((D.data.recipes or {})[row.profession] or {}) do
        if other ~= recipe then
            for _, id in ipairs(other.t or other.v or {}) do if id == npc then others = others + 1 break end end
        end
    end
    local name = NameOf(recipe)
    UI.Mark({ id = "recipe:" .. tostring(recipe.i or recipe.it), pos = { at[1], at[2], at[3] }, map = at[1], npc = npc, title = name, line = function()
        local who = D.NpcName(npc) or (recipe.t and L["a trainer"] or L["a vendor"])
        local zone = D.MapName(at[1]) or L["a zone not on record"]
        local line
        -- No price here: the recipe's own tooltip shows what it costs, and the price on record did not always match it.
        if recipe.t then
            line = L["%s: %s in %s %s it."]:format(name, who, zone, anyTrainer and L["should teach"] or L["teaches"])
        else
            line = L["%s: %s in %s sells it."]:format(name, who, zone)
        end
        if others > 0 then line = line .. " " .. L["%d more on your list come from the same place."]:format(others) end
        local east, north = D.Offset(at)
        if east == false then
            line = line .. " " .. L["That is on another continent."]
        elseif east then
            line = line .. " " .. D.Bearing(east, north) .. "."
        end
        return line
    end })
    selected = UI.MarkedQuest() and npc or nil                    -- clicking the marked recipe again clears the mark
    UI.RefreshProfessions()
end

-- Mark where the next tier of a profession is learned.
function UI.SelectTier(step)
    local source = step.source
    if not source then return end
    selected = nil
    if source.h == "q" and source.q and D.data.quests[source.q] then
        local q = D.data.quests[source.q]
        UI.Mark({ id = source.q, pos = q.p or source.p, map = q.z or source.p[1] })
    else
        UI.Mark({ id = "tier:" .. step.name, pos = source.p, map = source.p[1], npc = source.n, title = (step.shown or step.name) .. ": " .. (TIERS[step.tier.t] or step.tier.t),
            line = function() return D.ProfessionLine(step) end })
    end
end

function UI.SelectedSeller() return selected end

---------------------------------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------------------------------
local function ApplyScroll()
    if offset > range then offset = range end
    if offset < 0 then offset = 0 end
    scroll:SetVerticalScroll(offset)
    if range > 0 then
        local h = scroll:GetHeight()
        local size = math.max(24, h * h / (h + range))
        thumb:SetHeight(size)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -3, -34 - (h - size) * offset / range)
        thumb:Show()
    else
        thumb:Hide()
    end
end

local function Has(list, id)
    for _, x in ipairs(list or {}) do if x == id then return true end end
    return false
end

local function Row(index)
    local row = pool[index]
    if row then return row end
    row = CreateFrame("Button", nil, content)
    row:SetSize(PANEL_W - 22, ROW_H)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.07)
    row.lit = row:CreateTexture(nil, "BACKGROUND")               -- another recipe from the trainer or seller that is marked
    row.lit:SetAllPoints()
    row.lit:SetColorTexture(UI.BRASS[1], UI.BRASS[2], UI.BRASS[3], 0.22)
    row.sign = row:CreateTexture(nil, "ARTWORK")
    row.sign:SetSize(14, 14)
    row.sign:SetPoint("TOPLEFT", row, "TOPLEFT", 3, -3)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetJustifyH("LEFT")
    row.right = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.right:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -3)
    row.barBack = row:CreateTexture(nil, "ARTWORK")
    row.barBack:SetColorTexture(UI.EMPTY[1], UI.EMPTY[2], UI.EMPTY[3], 1)
    row.barBack:SetHeight(5)
    row.barBack:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 22, 5)
    row.barBack:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 5)
    row.bar = row:CreateTexture(nil, "OVERLAY")
    row.bar:SetColorTexture(UI.BRASS[1], UI.BRASS[2], UI.BRASS[3], 1)
    row.bar:SetHeight(5)
    row.bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 22, 5)
    row:SetScript("OnClick", function(self)
        local data = self.data
        if not data then return end
        if data.kind == "head" or data.kind == "group" then
            D.db.profOpen[data.key] = not data.open
            UI.RefreshProfessions()
        elseif data.kind == "tier" then
            UI.SelectTier(data.step)
        elseif data.kind == "recipe" then
            UI.SelectRecipe(data)
        end
    end)
    row:SetScript("OnEnter", function(self)
        local data = self.data
        if not data or data.kind ~= "recipe" or not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if data.recipe.it and GameTooltip.SetItemByID then
            GameTooltip:SetItemByID(data.recipe.it)
        elseif data.recipe.i and GameTooltip.SetSpellByID then
            GameTooltip:SetSpellByID(data.recipe.i)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    pool[index] = row
    return row
end

-- A recipe item's name. A first build showed a list of "..." whose tooltips came up at once. Now the game
-- is told to load the item and says when it has it (ITEM_DATA_LOAD_RESULT), which is what a tooltip does. The first
-- build only asked for the name, and asking for a name does not make the game fetch an item it has not met, so the
-- names never came. An item is asked for once, and only when its line is on screen.
local function WantName(item)
    if names[item] or asked[item] then return names[item] end
    asked[item] = true
    if type(C_Item) ~= "table" or not C_Item.GetItemNameByID then return nil end
    local name = D.plain(D.call(C_Item.GetItemNameByID, item))
    if type(name) == "string" and name ~= "" then
        names[item] = name
        ItemState(item)                                           -- the client holds the item: read what its tooltip says
        return name
    end
    if C_Item.RequestLoadItemDataByID then D.call(C_Item.RequestLoadItemDataByID, item) end
    return nil
end

-- As shown in the list: the kind of recipe ("Recipe:", "Pattern:", "Plans:") is dropped, since the heading says it.
local function Short(name)
    return (name:gsub("^%a+:%s*", ""))
end

local function ListName(recipe, onScreen)
    if recipe.i then return D.RecipeName(recipe, true) or L["Recipe %s"]:format(tostring(recipe.i)) end
    local name = names[recipe.it] or (onScreen and WantName(recipe.it)) or nil
    return name and Short(name) or "..."
end

-- After scrolling: lines that have come on screen get their names asked for, or shown if the game has them already.
local function FillVisible()
    local viewH = scroll:GetHeight() or 0
    for _, row in ipairs(pool) do
        local data = row.data
        if row.y and row:IsShown() and data and data.kind == "recipe" and data.recipe.it and not data.recipe.i and not names[data.recipe.it]
            and row.y + ROW_H >= offset and row.y <= offset + viewH then
            local name = WantName(data.recipe.it)
            if name then row.label:SetText(Short(name)) end
        end
    end
end

function UI.RefreshProfessions()
    if not panel or not panel:IsShown() then return end
    local marked = UI.MarkedQuest()
    if selected and not (marked and tostring(marked.id):find("^recipe:")) then selected = nil end
    local rows, c, y, viewH = UI.ProfessionRows(), D.Character(), 0, scroll:GetHeight() or 0
    for index, data in ipairs(rows) do
        local row = Row(index)
        row.data = data
        row:ClearAllPoints()
        row.lit:Hide()
        row.sign:Hide()
        row.bar:Hide()
        row.barBack:Hide()
        row.right:SetText("")
        row.label:ClearAllPoints()
        row.label:SetWidth(PANEL_W - 22 - 70)
        row.label:SetWordWrap(true)
        row.y = y
        local h, indent = ROW_H, 0
        if data.kind == "head" then
            h = HEAD_H
            row.sign:SetTexture(data.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
            row.sign:Show()
            row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 22, -4)
            row.label:SetText("|cffcba657" .. data.name .. "|r")
            row.right:SetText(("|cffffffff%d|r / %d"):format(data.rank, data.max))
            row.barBack:Show()
            row.bar:SetWidth(math.max(1, (PANEL_W - 22 - 28) * math.min(1, data.rank / math.max(1, data.max))))
            row.bar:Show()
        elseif data.kind == "tier" then
            h, indent = TIER_H, 14
            local step = data.step
            local text
            if not step.tier then
                text = L["Nothing higher to learn."]
            else
                local tier = TIERS[step.tier.t] or step.tier.t
                local when = step.ready and L["%s can be learned now"]:format(tier)
                    or step.tier.lv and L["%s at skill %d, level %d"]:format(tier, step.tier.sk or 0, step.tier.lv)
                    or L["%s at skill %d"]:format(tier, step.tier.sk or 0)
                local source = step.source
                local where = source and (D.MapName(source.p[1]) or L["place not on record"]) or L["where is not on record"]
                local how = source and (source.h == "b" and L["a book"] or source.h == "q" and L["a quest"] or L["a trainer"]) or ""
                text = ("%s%s|n|cff9d9d9d%s%s%s|r"):format(step.ready and "|cff70d487" or "|cffffffff", when .. "|r", how, how ~= "" and " - " or "", where)
            end
            row.label:SetWidth(PANEL_W - 22 - 20)
            row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -3)
            row.label:SetText(text)
        elseif data.kind == "group" then
            h, indent = GROUP_H, 10
            row.sign:SetTexture(data.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
            row.sign:Show()
            row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 20, -4)
            row.label:SetText(data.label)
            row.right:SetText(tostring(data.n))
        elseif data.kind == "note" then
            h, indent = TIER_H, 14
            row.label:SetWidth(PANEL_W - 22 - 20)
            row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -3)
            row.label:SetText("|cff9d9d9d" .. data.text .. "|r")
        else
            indent = 26
            local recipe = data.recipe
            row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -3)
            row.label:SetWidth(PANEL_W - 22 - indent - 118)        -- one line, cut short if need be: the zone sits to its right
            row.label:SetWordWrap(false)
            row.label:SetText(ListName(recipe, y + ROW_H >= offset and y <= offset + viewH))
            local right = ""
            if data.group == "now" or data.group == "later" then
                right = recipe.sk and tostring(recipe.sk) or ""
            elseif data.group == "sold" then
                local _, at = D.NearestNpc(recipe.v, c)
                local state = recipe.it and itemState[recipe.it]
                right = ((state and state.skill) and (state.skill .. "  ") or "") .. (at and (D.MapName(at[1]) or "") or "")
            elseif data.group == "quest" then
                right = L["quest"]
            end
            row.right:SetText(right)
            if selected and (Has(recipe.t, selected) or Has(recipe.v, selected)) then row.lit:Show() end
        end
        row:SetSize(PANEL_W - 22 - indent, h)
        row:SetPoint("TOPLEFT", content, "TOPLEFT", indent, -y)
        row:Show()
        y = y + h
    end
    for index = #rows + 1, #pool do pool[index]:Hide() end
    if #rows == 0 then
        panel.none:Show()
    else
        panel.none:Hide()
    end
    content:SetHeight(math.max(1, y))
    range = math.max(0, y - scroll:GetHeight())
    ApplyScroll()
end

-- The game has loaded an item the panel asked for: keep its name and draw again shortly (once, however many arrive
-- together).
local waiting = false
function UI.ProfessionItemLoaded(item)
    if not item or not asked[item] or names[item] or type(C_Item) ~= "table" then return end
    local name = D.plain(D.call(C_Item.GetItemNameByID, item))
    if type(name) ~= "string" or name == "" then return end
    names[item] = name
    ItemState(item)
    if waiting or not panel or not panel:IsShown() then return end
    waiting = true
    C_Timer.After(0.3, function()
        waiting = false
        UI.RefreshProfessions()
    end)
end

function UI.ShowProfessions(show)
    D.db.profPanel = show and true or false
    if not panel then return end
    if show then panel:Show() else panel:Hide() end
    toggle:SetText(L["Professions"] .. (show and " <" or " >"))
    UI.RefreshProfessions()
end

-- Built with the main window: a panel that hangs off its right edge, and the button in the title bar that shows it.
function UI.BuildProfessions(main, beside)
    panel = CreateFrame("Frame", "DelphiProfessions", main, "BackdropTemplate")
    panel:SetSize(PANEL_W, UI.H)
    panel:SetPoint("TOPLEFT", main, "TOPRIGHT", -2, 0)
    panel:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    panel:SetBackdropColor(0.07, 0.08, 0.09, 0.97)
    panel:SetBackdropBorderColor(UI.BRASS[1], UI.BRASS[2], UI.BRASS[3], 1)
    panel:EnableMouse(true)
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -12)
    title:SetText(L["Your professions"])
    panel.none = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.none:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -40)
    panel.none:SetWidth(PANEL_W - 24)
    panel.none:SetJustifyH("LEFT")
    panel.none:SetText(L["No professions found. If a heading in your skills window is folded shut, open it once."])
    scroll = CreateFrame("ScrollFrame", nil, panel)
    scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -34)
    scroll:SetSize(PANEL_W - 18, UI.H - 44)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(PANEL_W - 18, 10)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 54
        ApplyScroll()
        FillVisible()
    end)
    thumb = panel:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(UI.BRASS[1], UI.BRASS[2], UI.BRASS[3], 0.55)
    thumb:SetWidth(3)
    thumb:Hide()

    toggle = CreateFrame("Button", nil, main, "UIPanelButtonTemplate")
    toggle:SetSize(104, 20)
    toggle:SetPoint("RIGHT", beside, "LEFT", -14, 0)
    toggle:SetScript("OnClick", function() UI.ShowProfessions(not panel:IsShown()) end)
    UI.professions = panel
    UI.ShowProfessions(D.db.profPanel ~= false)
end
