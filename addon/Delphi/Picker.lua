-- Delphi: the picker, down the left of the window. One list of topics; each opens to its picks. "Mood (overall)" sits
-- in the same list: a mood adds every story that has it, whatever the story is about.
local _, D = ...
local L = D.L
local UI = D.UI

local HEAD_H, ROW_H, HINT_H = 24, 20, 30
local pane, scroll, content, thumb
local heads = {}
local offset, range = 0, 0
local availableFor, available

local function Topics()
    local list = { { "Mood (overall)", D.data.moods, L["Adds every story with that mood, whatever it is about."], L["Mood (overall)"] } }
    for _, topic in ipairs(D.data.topics) do list[#list + 1] = { topic[1], topic[2] } end
    return list
end

local function ApplyScroll()
    if offset > range then offset = range end
    if offset < 0 then offset = 0 end
    scroll:SetVerticalScroll(offset)
    if range > 0 then
        local h = scroll:GetHeight()
        local size = math.max(24, h * h / (h + range))
        thumb:SetHeight(size)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -1, -2 - (h - size) * offset / range)
        thumb:Show()
    else
        thumb:Hide()
    end
end

-- Which topics are open is remembered. The first time, the topics that already hold a pick start open; with no pick
-- made yet, the first topic does, so there is something to choose from in view.
local function EnsureOpen()
    if type(D.db.open) == "table" then return end
    D.db.open = {}
    for _, head in ipairs(heads) do
        for _, row in ipairs(head.rows) do
            if D.me.picks[row.pick] then D.db.open[head.title] = true end
        end
    end
    if next(D.db.open) == nil and heads[1] then D.db.open[heads[1].title] = true end
end

-- Put every header and row where it belongs for what is open now.
local function Layout()
    EnsureOpen()
    local y = 0
    for _, head in ipairs(heads) do
        local open = D.db.open[head.title] and true or false
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        head.sign:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
        y = y + HEAD_H
        if head.hint then
            if open then
                head.hint:ClearAllPoints()
                head.hint:SetPoint("TOPLEFT", content, "TOPLEFT", 22, -y)
                head.hint:Show()
                y = y + HINT_H
            else
                head.hint:Hide()
            end
        end
        for _, row in ipairs(head.rows) do
            if open then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", content, "TOPLEFT", 14, -y)
                row:Show()
                y = y + ROW_H
            else
                row:Hide()
            end
        end
        y = y + 2
    end
    content:SetHeight(math.max(1, y))
    range = math.max(0, y - scroll:GetHeight())
    ApplyScroll()
end

function UI.BuildPicker(parent, x, y, w, h)
    pane = CreateFrame("Frame", nil, parent)
    pane:SetSize(w, h)
    pane:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    local back = pane:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.28)
    scroll = CreateFrame("ScrollFrame", nil, pane)
    scroll:SetPoint("TOPLEFT", pane, "TOPLEFT", 4, -4)
    scroll:SetSize(w - 10, h - 8)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(w - 10, 10)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 48
        ApplyScroll()
    end)
    thumb = pane:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(UI.BRASS[1], UI.BRASS[2], UI.BRASS[3], 0.55)
    thumb:SetWidth(3)
    thumb:Hide()

    for i, topic in ipairs(Topics()) do
        local head = CreateFrame("Button", nil, content)
        head:SetSize(w - 10, HEAD_H)
        head.title = topic[1]
        local hover = head:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.07)
        head.sign = head:CreateTexture(nil, "ARTWORK")
        head.sign:SetSize(14, 14)
        head.sign:SetPoint("LEFT", head, "LEFT", 3, 0)
        head.text = head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        head.text:SetPoint("LEFT", head, "LEFT", 22, 0)
        head.text:SetText(topic[4] or L[topic[1]])
        head.count = head:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        head.count:SetPoint("RIGHT", head, "RIGHT", -8, 0)
        head:SetScript("OnClick", function(self)
            EnsureOpen()
            D.db.open[self.title] = (not D.db.open[self.title]) or nil
            Layout()
        end)
        if topic[3] then
            head.hint = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            head.hint:SetWidth(w - 40)
            head.hint:SetJustifyH("LEFT")
            head.hint:SetText(topic[3])
            head.hint:Hide()
        end
        head.rows = {}
        for j, pick in ipairs(topic[2]) do
            local row = CreateFrame("Button", nil, content)
            row:SetSize(w - 26, ROW_H)
            row.pick, row.keys = pick[1], type(pick[2]) == "table" and pick[2] or { pick[2] }
            local rowHover = row:CreateTexture(nil, "HIGHLIGHT")
            rowHover:SetAllPoints()
            rowHover:SetColorTexture(1, 1, 1, 0.07)
            row.box = row:CreateTexture(nil, "ARTWORK")
            row.box:SetSize(18, 18)
            row.box:SetPoint("LEFT", row, "LEFT", 4, 0)
            row.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
            row.tick = row:CreateTexture(nil, "OVERLAY")
            row.tick:SetSize(18, 18)
            row.tick:SetPoint("LEFT", row, "LEFT", 4, 0)
            row.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            row.tick:Hide()
            local labelX = 26
            if type(pick[3]) == "table" then                     -- a mood has its own colour
                row.dot = row:CreateTexture(nil, "ARTWORK")
                row.dot:SetSize(8, 8)
                row.dot:SetPoint("LEFT", row, "LEFT", 27, 0)
                row.dot:SetColorTexture(pick[3][1], pick[3][2], pick[3][3], 1)
                labelX = 40
            end
            row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.label:SetPoint("LEFT", row, "LEFT", labelX, 0)
            row.label:SetText(L[pick[1]])
            -- What the pick is worth: for one that is off, how many quests ticking it would add; for one that is on, how many it matches.
            row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            row.count:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row:SetScript("OnEnter", function(self)
                local n = self.counts
                if not n then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(L[self.pick])
                GameTooltip:AddLine((n.total == 1 and L["%d quest ahead of you matches."] or L["%d quests ahead of you match."]):format(n.total), 1, 1, 1)
                if D.me.picks[self.pick] then
                    if n.only < n.total then
                        GameTooltip:AddLine(L["%d of them your other picks bring too."]:format(n.total - n.only), 0.7, 0.7, 0.7)
                    end
                    GameTooltip:AddLine(L["%d come from this pick alone."]:format(n.only), 1, 1, 1)
                else
                    if n.new < n.total then
                        GameTooltip:AddLine(L["%d are already on your road through other picks."]:format(n.total - n.new), 0.7, 0.7, 0.7)
                    end
                    GameTooltip:AddLine(L["Ticking it adds %d."]:format(n.new), UI.BRASS[1], UI.BRASS[2], UI.BRASS[3])
                end
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)
            row:SetScript("OnClick", function(self)
                D.me.picks[self.pick] = (not D.me.picks[self.pick]) or nil
                UI.Update()
            end)
            row:Hide()
            head.rows[j] = row
        end
        heads[i] = head
    end
    UI.pickerHeads = heads
    Layout()
end

-- Ticks, a count on each topic, and a faded look for picks that hold nothing for this character.
function UI.SyncPicker(c)
    if not pane then return end
    local who = tostring(c.sideCode) .. "|" .. tostring(c.race) .. "|" .. tostring(D.db.countUnknownSide)
    if availableFor ~= who then availableFor, available = who, D.AvailableKeys(c) end
    local counts = D.PickCounts(c)
    for _, head in ipairs(heads) do
        local on = 0
        for _, row in ipairs(head.rows) do
            local picked = D.me.picks[row.pick] and true or false
            if picked then on = on + 1 row.tick:Show() else row.tick:Hide() end
            local n = counts[row.pick]
            row.counts = n
            if not n then
                row.count:SetText("")
            elseif picked then
                row.count:SetText("|cffffffff" .. n.total .. "|r")
            else
                row.count:SetText(n.new > 0 and ("|cffcba657+" .. n.new .. "|r") or "+0")
            end
            local any = false
            for _, key in ipairs(row.keys) do if available[key] then any = true end end
            row.thin = not any
            row.label:SetAlpha((any or picked) and 1 or 0.4)
        end
        head.count:SetText(on > 0 and ("|cffcba657" .. on .. "|r") or "")
    end
    Layout()
end

-- Every name from the data that the picker shows through L (moods, topics and their groups), sorted, each once: the
-- list of what there is to translate that is not written out in the code.
function UI.LocaleDataKeys()
    local seen, out = {}, {}
    local function add(text)
        if type(text) == "string" and text ~= "" and not seen[text] then
            seen[text] = true
            out[#out + 1] = text
        end
    end
    for _, mood in ipairs(D.data.moods) do add(mood[1]) end
    for _, topic in ipairs(D.data.topics) do
        add(topic[1])
        for _, pick in ipairs(topic[2]) do add(pick[1]) end
    end
    table.sort(out)
    return out
end
