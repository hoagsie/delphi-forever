-- Delphi: the window, laid out like the mockup. Topics to pick from on the left; on the right the road to 60 as a bar of
-- levels ending in your faction's emblem, the world map of where the road takes you, and the next few quests.
-- The picker is in Picker.lua and the map in Map.lua.
local _, D = ...
local L = D.L
local UI = {}
D.UI = UI

UI.BRASS = { 0.80, 0.65, 0.34 }
UI.FULL = { 0.44, 0.83, 0.53 }
UI.EMPTY = { 0.10, 0.11, 0.13 }
UI.SIDE_COLOR = { Alliance = { 0.31, 0.56, 0.91 }, Horde = { 0.86, 0.29, 0.24 } }
local BRASS, FULL, EMPTY, SIDE_COLOR = UI.BRASS, UI.FULL, UI.EMPTY, UI.SIDE_COLOR
local OVER = { 1, 0.54, 0.24 }            -- a level holding more quests than can be done: orange, and always at the top of its cell
local LOGO = { Alliance = "Interface\\Timer\\Alliance-Logo", Horde = "Interface\\Timer\\Horde-Logo" }
local GLOW = "Interface\\Glues\\Models\\UI_Alliance\\GlowWhite32"         -- a soft round glow; tinted to the side's colour
local SHADE = { 0, 0.24, 0.46, 0.72, 1 }
local NEXT_SHOWN = 5
local W, H = 900, 698
UI.H = H
local LEFT_W = 236
local RIGHT_X = 14 + LEFT_W + 14
local RIGHT_W = W - RIGHT_X - 16
local MAP_H = 340
local CELL_W, CELL_GAP, DECADE_GAP, CELL_H = 8, 1, 4, 26

local main, pin
local cells, rows = {}, {}
local view, marked, markedItem

local function Text(parent, font, point, x, y, justify)
    local t = parent:CreateFontString(nil, "OVERLAY", font)
    t:SetPoint(point, parent, point, x, y)
    if justify then t:SetJustifyH(justify) end
    return t
end

-- A small heading, as in the mockup: brass capitals.
local function Head(parent, text, x, y)
    local t = Text(parent, "GameFontNormalSmall", "TOPLEFT", x, y, "LEFT")
    t:SetText(text:upper())
    t:SetTextColor(BRASS[1], BRASS[2], BRASS[3])
    return t
end
UI.Text = Text
UI.Head = Head

-- Delphi's own mark, from the game's art: used on nameplates, both maps, the minimap, the aside and the addon list.
-- To change it, change this one line (tools/icon_sheet.py draws candidates to choose from).
UI.ICON = "Interface\\Icons\\INV_Ability_OraclePriest_Clairvoyance"
-- How much of the picture a mark uses, as the share trimmed from each edge. A small mark (the minimap, the maps) uses
-- only the middle half, the eye itself; a larger one (a nameplate) has room for the eye inside its triangle.
UI.ICON_TIGHT = 0.25
UI.ICON_WIDE = 0.15
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Fill a frame with the mark as a round medallion: the icon cut to a circle inside a brass rim. `trim` is the share
-- of the picture left off at each edge (UI.ICON_TIGHT if not given).
local function Medallion(holder, trim)
    trim = trim or UI.ICON_TIGHT
    -- A thin dark edge behind the rim, so the mark stands out from grass, sand and sky alike.
    holder.edge = holder:CreateTexture(nil, "ARTWORK", nil, 0)
    holder.edge:SetPoint("TOPLEFT", holder, "TOPLEFT", -2, 2)
    holder.edge:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 2, -2)
    holder.edge:SetTexture(CIRCLE)
    holder.edge:SetVertexColor(0, 0, 0, 0.9)
    holder.rim = holder:CreateTexture(nil, "ARTWORK", nil, 1)
    holder.rim:SetAllPoints()
    holder.rim:SetTexture(CIRCLE)
    holder.rim:SetVertexColor(BRASS[1], BRASS[2], BRASS[3], 1)
    local icon = holder:CreateTexture(nil, "ARTWORK", nil, 2)
    icon:SetPoint("TOPLEFT", holder, "TOPLEFT", 1.5, -1.5)
    icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1.5, 1.5)
    icon:SetTexture(UI.ICON)
    -- Only the middle half of the picture: the eye itself. The game shrinks a 64-pixel icon to a mark this small by
    -- sampling it, with no smoothing, and the whole icon came out as speckle on a nameplate (seen in game). With half the
    -- picture there is half as much to throw away, and the eye reads. tools/icon_marks.py shows any icon drawn this way.
    icon:SetTexCoord(trim, 1 - trim, trim, 1 - trim)
    -- Cut to a circle with a mask of its own. The older Texture:SetMask overrides the part of the picture chosen above
    -- (Blizzard's own code warns "Masks may overwrite our tex coords"): seen in game as the picture squashed into the top
    -- half of the disc and smeared. A mask texture, as DialogueUI and ForeverDungeonJournal use, leaves it alone.
    local mask = holder:CreateMaskTexture()
    mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(icon)
    icon:AddMaskTexture(mask)
    holder.mask = mask
    holder.icon = icon
    return icon
end
UI.Medallion = Medallion

-- Let a mark be dismissed where it stands, as a map pin can be: point at it to see which quest it is for, right-click
-- to clear it. The
-- marks used to take no mouse input at all. Left-clicks are simply ignored; the call that would hand them on to the
-- map underneath (SetPassThroughButtons) is reserved to the game's own code, so it is not used.
local function Clearable(frame)
    frame:EnableMouse(true)
    frame:SetScript("OnEnter", function(self)
        local q = UI.MarkedQuest()
        if not q then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(q.title or D.QuestTitle(q.id))
        GameTooltip:AddLine(q.title and L["Delphi: where to get this."] or L["Delphi: where this quest starts."], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click to clear this mark."], 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame:SetScript("OnMouseUp", function(_, button)
        if button ~= "RightButton" then return end
        GameTooltip:Hide()
        UI.ClearMark()
        UI.Update()
    end)
end
UI.Clearable = Clearable

---------------------------------------------------------------------------------------------------------------
-- The pin on the game's own world map. Point at it for the quest's name; right-click clears it.
-- Delphi does not open the world map; the pin is simply there the next time the player does.
---------------------------------------------------------------------------------------------------------------
-- Where a quest's start item drops over an area, that area on the zone's own map, the way the game marks a quest's area:
-- each group of spawns enveloped on its own (the data's `ar`: one outline per group, [x1, y1, x2, y2, ...] on the map),
-- filled with the game's own fill (half seen) and edged with its own edge (three quarters seen). Each outline is convex,
-- so it is filled as a fan of triangles from its middle: a texture whose four corners are moved onto a triangle's
-- three points. The pin stands at one spawn within. A wider map (the continent) shows the pin alone.
local area
local AREA_FILL, AREA_EDGE = "Interface\\WorldMap\\UI-QuestBlob-Inside", "Interface\\WorldMap\\UI-QuestBlob-Outside"
local AREA_EDGE_W = 6                                            -- the edge's width, in pixels of the map
local UPPER_LEFT, LOWER_LEFT, UPPER_RIGHT, LOWER_RIGHT = 1, 2, 3, 4   -- the game's numbers for a texture's corners

local function EnsureArea(canvas)
    if area then return area end
    area = CreateFrame("Frame", nil, canvas)
    area:SetAllPoints(canvas)
    area.fills, area.edges = {}, {}
    area:EnableMouse(false)
    area:Hide()
    return area
end

-- One triangle (canvas points a, b, c, measured right and down from its top-left corner) as a texture stretched from
-- a 1-by-1 square there; t0..t2 are where each point falls in the fill picture.
local function Triangle(i, a, b, c, ta, tb, tc)
    local t = area.fills[i]
    if not t then
        t = area:CreateTexture(nil, "ARTWORK", nil, 1)
        t:SetTexture(AREA_FILL)
        t:SetAlpha(0.5)
        t:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
        t:SetSize(1, 1)
        area.fills[i] = t
    end
    t:SetVertexOffset(UPPER_LEFT, a[1], -a[2])
    t:SetVertexOffset(LOWER_LEFT, b[1], 1 - b[2])
    t:SetVertexOffset(UPPER_RIGHT, c[1] - 1, -c[2])
    t:SetVertexOffset(LOWER_RIGHT, c[1] - 1, 1 - c[2])
    t:SetTexCoord(ta[1], ta[2], tb[1], tb[2], tc[1], tc[2], tc[1], tc[2])
    t:Show()
end

local function Edge(i, a, b)
    local l = area.edges[i]
    if not l then
        l = area:CreateLine(nil, "ARTWORK", nil, 2)
        l:SetTexture(AREA_EDGE)
        l:SetAlpha(0.75)
        l:SetThickness(AREA_EDGE_W)
        area.edges[i] = l
    end
    l:SetStartPoint("TOPLEFT", area, a[1], -a[2])
    l:SetEndPoint("TOPLEFT", area, b[1], -b[2])
    l:Show()
end

local function PlaceArea(mapID, canvas)
    local q = markedItem and D.data.quests[markedItem.id]
    local outlines = q and q.ar
    if not outlines or mapID ~= pin.data.map then
        if area then area:Hide() end
        return
    end
    EnsureArea(canvas)
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local fills, edges = 0, 0
    for _, poly in ipairs(outlines) do
        local n = #poly / 2
        local x0, y0, x1, y1, cx, cy = 1, 1, 0, 0, 0, 0
        for k = 1, n do
            local x, y = poly[2 * k - 1], poly[2 * k]
            x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
            cx, cy = cx + x / n, cy + y / n
        end
        local function canvasAt(x, y) return { x * w, y * h } end
        local function picture(x, y) return { (x - x0) / math.max(x1 - x0, 1e-6), (y - y0) / math.max(y1 - y0, 1e-6) } end
        local middle, middleT = canvasAt(cx, cy), picture(cx, cy)
        for k = 1, n do
            local j = k % n + 1
            local ax, ay, bx, by = poly[2 * k - 1], poly[2 * k], poly[2 * j - 1], poly[2 * j]
            fills = fills + 1
            Triangle(fills, middle, canvasAt(ax, ay), canvasAt(bx, by), middleT, picture(ax, ay), picture(bx, by))
            edges = edges + 1
            Edge(edges, canvasAt(ax, ay), canvasAt(bx, by))
        end
    end
    for i = fills + 1, #area.fills do area.fills[i]:Hide() end
    for i = edges + 1, #area.edges do area.edges[i]:Hide() end
    area:SetFrameLevel(math.max(1, (pin:GetFrameLevel() or 2) - 1))
    area:Show()
end
UI.MarkedArea = function() return area end                    -- tests

-- Is (x, y) on the map inside one of a quest's outlines?
local function InOutlines(outlines, x, y)
    for _, poly in ipairs(outlines) do
        local n, hit = #poly / 2, false
        for k = 1, n do
            local j = k % n + 1
            local x1, y1, x2, y2 = poly[2 * k - 1], poly[2 * k], poly[2 * j - 1], poly[2 * j]
            if (y1 > y) ~= (y2 > y) and x < x1 + (y - y1) * (x2 - x1) / (y2 - y1) then hit = not hit end
        end
        if hit then return true end
    end
    return false
end
UI.InOutlines = InOutlines

local function PlacePin()
    if not pin then return end
    local function gone()
        pin:Hide()
        if area then area:Hide() end
    end
    if not pin.data or not WorldMapFrame or not WorldMapFrame:IsShown() then gone() return end
    local ok, mapID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
    if not ok or type(mapID) ~= "number" then gone() return end
    local x, y = pin.data.x, pin.data.y
    if mapID ~= pin.data.map then
        -- A wider map (the continent, the world): the game says where the quest's zone sits on it, and the spot goes with it.
        local minX, maxX, minY, maxY = D.call(C_Map.GetMapRectOnMap, pin.data.map, mapID)
        if type(minX) ~= "number" or type(maxX) ~= "number" or type(minY) ~= "number" or type(maxY) ~= "number" then gone() return end
        x, y = minX + x * (maxX - minX), minY + y * (maxY - minY)
        if x < 0 or x > 1 or y < 0 or y > 1 then gone() return end
    end
    local canvas = WorldMapFrame:GetCanvas()
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", canvas, "TOPLEFT", canvas:GetWidth() * x, -canvas:GetHeight() * y)
    -- Above the map's own pins. The pin keeps the map's strata (the game sets that by rule each time the map opens), and
    -- asks the map which level is topmost; if it will not say, 5000, above where the map's pins sit (they start at 2000).
    local level
    if type(WorldMapFrame.GetPinFrameLevelsManager) == "function" then
        local got, manager = pcall(WorldMapFrame.GetPinFrameLevelsManager, WorldMapFrame)
        if got and manager and type(manager.GetValidFrameLevel) == "function" then
            local fine, value = pcall(manager.GetValidFrameLevel, manager, "PIN_FRAME_LEVEL_TOPMOST")
            if fine and type(value) == "number" then level = value end
        end
    end
    pin:SetFrameLevel(math.min(9000, level or 5000))
    pin:Show()
    PlaceArea(mapID, canvas)
end

local function EnsurePin()
    if pin or not WorldMapFrame or type(WorldMapFrame.GetCanvas) ~= "function" then return pin end
    local ok, canvas = pcall(WorldMapFrame.GetCanvas, WorldMapFrame)
    if not ok or not canvas then return nil end
    pin = CreateFrame("Frame", nil, canvas)
    pin:SetSize(26, 26)
    Medallion(pin)
    Clearable(pin)
    pin:Hide()
    if type(hooksecurefunc) == "function" then pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", PlacePin) end
    WorldMapFrame:HookScript("OnShow", PlacePin)
    return pin
end

---------------------------------------------------------------------------------------------------------------
-- The marker on the minimap: the marked quest's pick-up spot, shown once it is within the minimap's reach. It is a
-- small mark and nothing more: no arrow at the edge, no sound, no flashing. Right-click clears it.
---------------------------------------------------------------------------------------------------------------
local mini

-- A mark that points at someone to talk to is done when they are talked to (UI.ArrivedAtMark). Any other mark with a
-- spot is done when the player comes this near it, in yards: an exact spot, or the area a start item drops in. The
-- player must have been farther than that since it was marked, so marking the spot one stands on does not clear it.
local REACH_SPOT, REACH_AREA = 20, 60
local function Reach(item)
    local q = D.data and D.data.quests[item.id]
    if item.npc or (q and q.gv and not q.pi) then return nil end
    return (q and q.dr == 2 and not q.pi) and REACH_AREA or REACH_SPOT
end

local function Reached(item)
    local q = D.data and D.data.quests[item.id]
    local title = item.title or D.QuestTitle(item.id)
    if q and q.pi then
        D.Print(L["You have reached the way in for %s. Mark cleared."]:format(title))
    elseif q and (q.dr == 2 or q.ar) then
        D.Print(L["You are in the area for %s. It might take some searching to find. Mark cleared."]:format(title))
    else
        D.Print(L["You have reached the spot for %s. Mark cleared."]:format(title))
    end
    UI.ClearMark()
    UI.Update()
end

local function PlaceMini()
    if not mini then return end
    local spot = markedItem and markedItem.pos
    local east, north = nil, nil
    if spot then east, north = D.Offset(spot) end
    local reach = east and Reach(markedItem)
    if reach then
        -- An area a start item drops in is reached by stepping into it; anything else, by coming near the spot.
        local row = D.data.quests[markedItem.id]
        local outlines, there = row and not row.pi and row.ar
        if outlines then
            local map, x, y = D.PlayerMap()
            there = map == spot[1] and x ~= nil and y ~= nil and InOutlines(outlines, x, y)
        else
            there = math.sqrt(east * east + north * north) <= reach
        end
        if not there then
            markedItem.away = true
        elseif markedItem.away then
            Reached(markedItem)
            return
        end
    end
    local radius = C_Minimap and D.call(C_Minimap.GetViewRadius)
    if not east or type(radius) ~= "number" or radius <= 0 or math.sqrt(east * east + north * north) > radius * 0.92 then
        mini:Hide()
        return
    end
    local x, y = east, north
    if type(GetCVar) == "function" and D.call(GetCVar, "rotateMinimap") == "1" then
        -- the map turns with the player: "up" is the way they face (measured anticlockwise from north)
        local facing = D.plain(D.call(GetPlayerFacing))
        if type(facing) ~= "number" then mini:Hide() return end
        x, y = east * math.cos(facing) + north * math.sin(facing), north * math.cos(facing) - east * math.sin(facing)
    end
    local half = Minimap:GetWidth() / 2
    mini:ClearAllPoints()
    mini:SetPoint("CENTER", Minimap, "CENTER", x / radius * half, y / radius * half)
    mini:Show()
end

local function EnsureMini()
    if mini or not Minimap then return mini end
    mini = CreateFrame("Frame", nil, Minimap)
    mini:SetSize(20, 20)
    mini:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
    Medallion(mini)
    Clearable(mini)
    mini:Hide()
    -- its own quiet clock, running only while a quest is marked
    mini.clock = CreateFrame("Frame")
    mini.clock:Hide()
    mini.clock:SetScript("OnUpdate", function(self, elapsed)
        self.wait = (self.wait or 0) + (elapsed or 0)
        if self.wait < 0.2 then return end
        self.wait = 0
        PlaceMini()
    end)
    return mini
end
UI.PlaceMinimapMark = PlaceMini

-- The quest whose pick-up spot is marked, if any.
function UI.MarkedQuest()
    return markedItem
end

function UI.ClearMark()
    marked, markedItem = nil, nil
    if pin then pin.data = nil pin:Hide() end
    if area then area:Hide() end
    if mini then mini:Hide() mini.clock:Hide() end
end

-- Mark a quest's pick-up spot, on Delphi's map and on the game's. Clicking the same quest again clears the mark.
function UI.Mark(q)
    if marked == q.id then
        UI.ClearMark()
        UI.Update()
        return
    end
    marked, markedItem = q.id, q
    if q.pos and EnsurePin() then
        pin.data = { map = q.pos[1], x = q.pos[2], y = q.pos[3] }
        PlacePin()
    elseif pin then
        pin.data = nil                                        -- never leave the last quest's pin standing in for this one
        pin:Hide()
        if area then area:Hide() end
    end
    if q.pos and EnsureMini() then
        mini.clock:Show()
        PlaceMini()
    elseif mini then
        mini:Hide()
        mini.clock:Hide()
    end
    -- One friendly line in chat: who to look for, where, how far. The giver's name is asked of the game first, and the
    -- line is said a moment later so the name has time to arrive. A mark that is not a quest (a trainer, a seller)
    -- brings its own line.
    local row = D.data.quests[q.id]
    local npc = q.npc or (row and (row.gv or row.dn))
    if npc then D.NpcName(npc) end
    if row and row.dq then D.QuestTitle(row.dq) end              -- the quest whose reward starts this one, named in the line
    local id = q.id
    C_Timer.After(0.6, function()
        if marked ~= id then return end
        if q.line then D.Print(type(q.line) == "function" and q.line() or q.line) else D.Print(D.LookoutLine(q)) end
    end)
    UI.Update()
end

-- Called when the game says a quest was accepted: its pick-up spot has done its job.
function UI.PickedUp(questID)
    if marked == questID then UI.ClearMark() end
end

-- Called when the player talks to an NPC: if it offers the marked quest, or is the trainer or seller a mark points at,
-- the pin has done its job. Being the quest's giver is not enough: the giver may not be offering it yet.
function UI.ArrivedAtMark(npcID, questIDs)
    if not markedItem then return end
    local hit = false
    if questIDs then
        for _, qid in ipairs(questIDs) do
            if qid == marked then hit = true break end
        end
    end
    if not hit and npcID and markedItem.npc and markedItem.npc == npcID then hit = true end
    if not hit then return end
    local title = markedItem.title or D.QuestTitle(markedItem.id)
    if markedItem.pos then
        D.Print(L["Found %s. Mark cleared."]:format(title))
    elseif markedItem.map and markedItem.map ~= 0 then
        D.Print(L["You are in the right zone for %s. It might take some searching to find."]:format(title))
    end
    UI.ClearMark()
    UI.Update()
end

-- Called when the player enters a zone: a mark that knows only the zone has done its job once the player is in it.
function UI.ZoneEntered()
    local item = markedItem
    if not item or item.pos or not item.map or item.map == 0 then return end
    local map = D.PlayerMap()
    for _ = 1, 8 do                                                -- a cave or a town has a map of its own within the zone's
        if not map or map == item.map then break end
        local info = C_Map and D.call(C_Map.GetMapInfo, map)
        map = type(info) == "table" and D.plain(info.parentMapID) or nil
    end
    if map ~= item.map then return end
    D.Print(L["You are in the right zone for %s. It might take some searching to find."]:format(item.title or D.QuestTitle(item.id)))
    UI.ClearMark()
    UI.Update()
end

---------------------------------------------------------------------------------------------------------------
-- The main window
---------------------------------------------------------------------------------------------------------------
local function CellX(level)
    return (level - 1) * (CELL_W + CELL_GAP) + math.floor((level - 1) / 10) * DECADE_GAP
end

-- Escape closes the window: the game hides every shown window named in UISpecialFrames when Escape finds nothing
-- else to close. EscapeCloses(false) takes the window's name off that list, EscapeCloses(true) puts it back (once).
local function EscapeCloses(on)
    if type(UISpecialFrames) ~= "table" then return end
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == "DelphiFrame" then
            if on then return end
            table.remove(UISpecialFrames, i)
        end
    end
    if on then table.insert(UISpecialFrames, "DelphiFrame") end
end

-- The game's Options, as they close, press Escape on the player's behalf: SettingsPanel hides itself and then calls
-- ToggleGameMenu(), which closes whatever windows are open (UISpecialFrames among them) and only if there were none
-- brings up the game menu. So a Delphi window opened from the Options page went away with the Options.
-- The Options announce their closing before that sweep, so for that one moment the window is not on the list. It is
-- back on it by the next frame, and Escape closes it as before.
-- Stepping off the list is not enough by itself: a sweep that finds nothing to close goes on to open the game menu,
-- over the window the player has just turned to.
-- So for that same moment a stand-in is on the list in the window's place: a frame with nothing in it, shown
-- only now. The sweep closes that, counts its Escape as spent, and opens no menu.
local standIn
local function StayThroughOptions()
    if not main or not main:IsShown() or type(UISpecialFrames) ~= "table" then return end
    if not standIn then
        standIn = CreateFrame("Frame", "DelphiEscapeStandIn", UIParent)
        standIn:Hide()
        table.insert(UISpecialFrames, "DelphiEscapeStandIn")      -- hidden, it is passed over; it stays listed
    end
    EscapeCloses(false)
    standIn:Show()
    C_Timer.After(0, function() standIn:Hide() EscapeCloses(true) end)
end

local function BuildMain()
    main = CreateFrame("Frame", "DelphiFrame", UIParent, "BackdropTemplate")
    main:SetSize(W, H)
    main:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    main:SetBackdropColor(0.07, 0.08, 0.09, 0.97)
    main:SetBackdropBorderColor(BRASS[1], BRASS[2], BRASS[3], 1)
    main:SetFrameStrata("MEDIUM")
    main:SetClampedToScreen(true)
    main:EnableMouse(true)
    main:SetMovable(true)
    main:RegisterForDrag("LeftButton")
    main:SetScript("OnDragStart", main.StartMoving)
    main:SetScript("OnDragStop", main.StopMovingOrSizing)
    main:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    main:Hide()
    local close = CreateFrame("Button", nil, main, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", main, "TOPRIGHT", -2, -2)
    EscapeCloses(true)
    main:SetScript("OnShow", function()      -- whatever happened in between, Escape closes it, and only it
        EscapeCloses(true)
        if standIn then standIn:Hide() end
    end)
    if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
        EventRegistry:RegisterCallback("SettingsPanel.OnHide", StayThroughOptions, main)
    end

    -- Shrink to fit a small screen or a large interface scale.
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    if sw and sh and sw > 0 and sh > 0 then
        local fit = math.min(1, sw * 0.96 / W, sh * 0.94 / H)
        if fit < 1 then main:SetScale(fit) end
    end

    -- Delphi's icon in a circle at the top left corner, where the game's own windows show who you are talking to. It is
    -- the same mark that sits on quest givers, the maps and the minimap, so the window says what that mark means.
    main.portrait = CreateFrame("Frame", nil, main)
    main.portrait:SetSize(58, 58)
    main.portrait:SetPoint("CENTER", main, "TOPLEFT", 18, -14)
    main.portrait:SetFrameLevel(main:GetFrameLevel() + 6)
    UI.Medallion(main.portrait, 0.1)
    main.title = Text(main, "GameFontNormalLarge", "TOPLEFT", 56, -13)
    main.title:SetText("Delphi")
    main.who = Text(main, "GameFontHighlightSmall", "TOPRIGHT", -40, -17, "RIGHT")
    if UI.BuildProfessions then UI.BuildProfessions(main, main.who) end      -- the profession panel, off the right edge
    local rule = main:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], 0.35)
    rule:SetPoint("TOPLEFT", main, "TOPLEFT", 50, -36)
    rule:SetPoint("TOPRIGHT", main, "TOPRIGHT", -10, -36)
    rule:SetHeight(1)

    -- Left: which journey this is, then what to pick from.
    -- The Odyssey bar: the name the picks are saved under, and a menu to save, load, reset or clear them.
    local odyssey = CreateFrame("Button", nil, main)
    odyssey:SetSize(LEFT_W, 22)
    odyssey:SetPoint("TOPLEFT", main, "TOPLEFT", 14, -44)
    local odysseyBack = odyssey:CreateTexture(nil, "BACKGROUND")
    odysseyBack:SetAllPoints()
    odysseyBack:SetColorTexture(0, 0, 0, 0.28)
    local odysseyHover = odyssey:CreateTexture(nil, "HIGHLIGHT")
    odysseyHover:SetAllPoints()
    odysseyHover:SetColorTexture(1, 1, 1, 0.07)
    odyssey.text = odyssey:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    odyssey.text:SetPoint("LEFT", odyssey, "LEFT", 8, 0)
    odyssey.text:SetWidth(LEFT_W - 30)
    odyssey.text:SetJustifyH("LEFT")
    odyssey.text:SetWordWrap(false)
    odyssey.arrow = odyssey:CreateTexture(nil, "ARTWORK")
    odyssey.arrow:SetSize(14, 14)
    odyssey.arrow:SetPoint("RIGHT", odyssey, "RIGHT", -4, 0)
    odyssey.arrow:SetTexture("Interface\\Buttons\\UI-PlusButton-Up")
    odyssey:SetScript("OnClick", function(self) UI.OdysseyMenu(self) end)
    odyssey:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Odyssey"])
        GameTooltip:AddLine(L["Your picks, kept under a name. Click to save them, load another, go back to how this one was saved, or clear every pick."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    odyssey:SetScript("OnLeave", function() GameTooltip:Hide() end)
    main.odyssey = odyssey
    UI.BuildPicker(main, 14, -70, LEFT_W, H - 70 - 46)
    local unknown = CreateFrame("CheckButton", nil, main, "UICheckButtonTemplate")
    unknown:SetSize(22, 22)
    unknown:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 14, 12)
    unknown:SetChecked(D.db.countUnknownSide ~= false)
    unknown.label = unknown:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    unknown.label:SetPoint("LEFT", unknown, "RIGHT", 2, 0)
    unknown.label:SetWidth(LEFT_W - 28)
    unknown.label:SetJustifyH("LEFT")
    unknown.label:SetText(L["Count quests whose side is not on record"])
    unknown:SetScript("OnClick", function(self)
        D.db.countUnknownSide = self:GetChecked() and true or false
        UI.Update()
    end)
    main.unknown = unknown

    -- Right: the journey.
    main.count = Text(main, "GameFontNormalHuge", "TOPLEFT", RIGHT_X, -44)
    main.total = main:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    main.total:SetPoint("BOTTOMLEFT", main.count, "BOTTOMRIGHT", 8, 2)
    main.split = Text(main, "GameFontHighlightSmall", "TOPLEFT", RIGHT_X, -72)

    Head(main, L["Your road to 60"], RIGHT_X, -94)
    local bar = CreateFrame("Frame", nil, main)
    bar:SetPoint("TOPLEFT", main, "TOPLEFT", RIGHT_X, -124)
    bar:SetSize(CellX(60) + CELL_W, CELL_H + 6)
    for level = 1, 60 do
        local cell = CreateFrame("Frame", nil, bar)
        cell:SetSize(CELL_W, CELL_H + 6)
        cell:SetPoint("TOPLEFT", bar, "TOPLEFT", CellX(level), 0)
        cell.fill = cell:CreateTexture(nil, "ARTWORK")
        cell.fill:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, 0)
        cell.fill:SetSize(CELL_W, CELL_H)
        cell.strip = cell:CreateTexture(nil, "OVERLAY")          -- how much of the level's XP is covered
        cell.strip:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, -(CELL_H + 1))
        cell.strip:SetSize(CELL_W, 3)
        cell.here = cell:CreateTexture(nil, "OVERLAY")           -- your level
        cell.here:SetPoint("BOTTOMLEFT", cell, "TOPLEFT", 0, 2)
        cell.here:SetSize(CELL_W, 2)
        cell.here:SetColorTexture(1, 1, 1, 1)
        cell.here:Hide()
        -- A cap across the top of the cell: this level holds more quests than can be done at full XP. (The green strip
        -- is at the bottom; the two are told apart by where they are as much as by colour.)
        cell.over = cell:CreateTexture(nil, "OVERLAY")
        cell.over:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, 0)
        cell.over:SetSize(CELL_W, 3)
        cell.over:SetColorTexture(OVER[1], OVER[2], OVER[3], 1)
        cell.over:Hide()
        cell.level = level
        cell:EnableMouse(true)
        cell:SetScript("OnEnter", function(self)
            if not view then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(L["Level %d"]:format(self.level))
            local n = view.counts[self.level] or 0
            if self.level == 60 then
                GameTooltip:AddLine((n == 1 and L["%d quest still waiting"] or L["%d quests still waiting"]):format(n), 1, 1, 1)
            else
                GameTooltip:AddLine((n == 1 and L["%d quest done here"] or L["%d quests done here"]):format(n), 1, 1, 1)
                if self.over:IsShown() then
                    -- Not the same count as the line above: that one is every quest done while the character is this level,
                    -- whatever the quest's own level. This is about the quests whose own level this is.
                    GameTooltip:AddLine(L["%d of the %d quests of this level come too late on your road for full XP, or not at all"]:format(
                        view.short[self.level] or 0, view.of[self.level] or 0), OVER[1], OVER[2], OVER[3], true)
                end
                if self.level >= view.start then
                    GameTooltip:AddLine(L["%d%% of the XP it needs"]:format(math.floor((view.pct[self.level] or 0) * 100 + 0.5)), 1, 1, 1)
                    -- What else there is around this level: the picks that are off, by how many quests each would add.
                    local more = D.PicksForLevel(D.Character(), self.level, 10)
                    if #more > 0 then
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine(L["Picks that would add the most quests here"], BRASS[1], BRASS[2], BRASS[3])
                        for _, pick in ipairs(more) do GameTooltip:AddDoubleLine(L[pick[1]], pick[2], 1, 1, 1, 1, 1, 1) end
                    end
                end
            end
            GameTooltip:Show()
        end)
        cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
        cells[level] = cell
    end
    for decade = 0, 5 do
        local label = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        label:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", CellX(decade * 10 + 1), 5)
        label:SetText((decade * 10 + 1) .. "-" .. (decade * 10 + 10))
    end
    -- The side's symbol at the end of the bar. It lights up when the road reaches 60: a soft glow behind it in the
    -- side's colour, and the symbol added to itself so it is brighter. The same for both sides. (The Horde's
    -- art is less than half as bright as the Alliance's to begin with.)
    main.emblem = main:CreateTexture(nil, "ARTWORK")
    main.emblem:SetSize(42, 42)
    main.emblem:SetPoint("LEFT", bar, "RIGHT", 10, 3)
    main.emblemGlow = main:CreateTexture(nil, "BORDER")
    main.emblemGlow:SetSize(84, 84)
    main.emblemGlow:SetPoint("CENTER", main.emblem, "CENTER", 0, 0)
    main.emblemGlow:SetTexture(GLOW)
    main.emblemGlow:SetDesaturated(true)
    main.emblemGlow:SetBlendMode("ADD")
    main.emblemGlow:Hide()
    main.emblemLight = main:CreateTexture(nil, "OVERLAY")
    main.emblemLight:SetSize(42, 42)
    main.emblemLight:SetPoint("CENTER", main.emblem, "CENTER", 0, 0)
    main.emblemLight:SetBlendMode("ADD")
    main.emblemLight:SetAlpha(0.5)
    main.emblemLight:Hide()

    main.verdict = Text(main, "GameFontNormal", "TOPLEFT", RIGHT_X, -160)
    main.legend = Text(main, "GameFontDisableSmall", "TOPRIGHT", -16, -162, "RIGHT")
    main.legend:SetText(L["brighter: more quests   |cff70d487green|r: enough XP for the level"])
    -- In the legend's place when the road is overfull: a line saying so, which can be pointed at for why and clicked
    -- for the offer (keep the givers of outgrown quests marked).
    main.over = CreateFrame("Button", nil, main)
    main.over:SetSize(400, 16)
    main.over:SetPoint("TOPRIGHT", main, "TOPRIGHT", -16, -159)
    main.over.text = main.over:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    main.over.text:SetPoint("RIGHT", main.over, "RIGHT", 0, 0)
    main.over.text:SetJustifyH("RIGHT")
    main.over.text:SetTextColor(OVER[1], OVER[2], OVER[3])
    main.over:SetScript("OnEnter", function(self)
        if not view or not view.over or #view.over == 0 then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Overfull levels: %s"]:format(D.Ranges(view.over)))
        GameTooltip:AddLine(L["You will outgrow some of their quests before you reach them. A quest more than five levels under you pays less, and Delphi leaves it off your road."],    -- luacheck: ignore 631
            1, 1, 1, true)
        GameTooltip:AddLine(L["Untick a pick to thin them out. Or click here, and the game will keep marking the givers of low level quests so you can still do them."],
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    main.over:SetScript("OnLeave", function() GameTooltip:Hide() end)
    main.over:SetScript("OnClick", function() UI.OfferLowLevel(true) end)
    main.over:Hide()

    Head(main, L["Where it takes you"], RIGHT_X, -184)
    main.map = UI.BuildMap(main, RIGHT_X, -200, RIGHT_W, MAP_H)
    main.mapnote = Text(main, "GameFontDisableSmall", "TOPLEFT", RIGHT_X, -(200 + MAP_H + 5), "LEFT")
    main.maphint = Text(main, "GameFontDisableSmall", "TOPRIGHT", -16, -(200 + MAP_H + 5), "RIGHT")
    main.maphint:SetText(L["numbered: your next stops   larger: more quests   point at a circle for what is there"])

    local nextY = 200 + MAP_H + 26
    Head(main, L["Next on your odyssey"], RIGHT_X, -nextY)
    main.stop = Text(main, "GameFontDisableSmall", "TOPRIGHT", -16, -nextY, "RIGHT")
    for i = 1, NEXT_SHOWN do
        local row = CreateFrame("Button", nil, main)
        row:SetSize(RIGHT_W, 20)
        row:SetPoint("TOPLEFT", main, "TOPLEFT", RIGHT_X, -(nextY + 16) - (i - 1) * 21)
        local hover = row:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.08)
        row.sel = row:CreateTexture(nil, "BACKGROUND")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(1, 1, 1, 0.12)
        row.sel:Hide()
        row.lv = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.lv:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.name:SetPoint("LEFT", row, "LEFT", 30, 0)
        row.name:SetJustifyH("LEFT")
        row.where = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.where:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.where:SetJustifyH("RIGHT")
        row:SetScript("OnClick", function(self) if self.quest then UI.Mark(self.quest) end end)
        rows[i] = row
    end
    main.none = Text(main, "GameFontDisable", "TOPLEFT", RIGHT_X + 4, -(nextY + 20))
    main.none:SetText(L["Nothing to pick up at this level. Open a topic on the left and add a pick."])
    main.none:Hide()
end

function UI.Update()
    if not main or not main:IsShown() then
        if UI.RefreshQuestList then UI.RefreshQuestList() end       -- the list by the quest tracker shows the road too
        return
    end
    local c = D.Character()
    main.who:SetText(L["Level %s %s %s"]:format(tostring(c.level), c.raceShown or c.raceBase or "?", c.classShown or c.class or "?"))
    if not c.sideCode then
        main.verdict:SetText(L["Waiting for the game to say which side you are on."])
        return
    end
    UI.SyncPicker(c)
    if main.odyssey then
        local _, current = D.Odysseys()
        local any = next(D.me.picks or {}) ~= nil
        main.odyssey.text:SetText("|cffcba657" .. L["Odyssey"] .. "|r  " .. (current and (current .. (D.OdysseyChanged() and "  (|cff9d9d9d" .. L["changed"] .. "|r)" or ""))
            or ("|cff9d9d9d" .. (any and L["not saved"] or L["none yet"]) .. "|r")))
    end
    view = D.Simulate(D.Journey(c), c)
    D.road, D.roadStale, D.roadView = {}, false, view
    for _, q in ipairs(view.used) do D.road[q.id] = true end
    UI.RefreshPlates()

    local mine = 0
    for _, q in ipairs(view.used) do if not q.kind then mine = mine + 1 end end
    main.count:SetText(#view.used)
    local replay = view.replay
    main.total:SetText(replay and L["quests in your picks, from the beginning"] or (view.complete and L["quests take you to 60"] or L["quests on your road so far"]))
    local split = L["%d from your picks  -  %d every %s does"]:format(mine, #view.used - mine, c.classShown or c.class or L["character"])
    if view.complete and view.spare > 0 and not replay then split = split .. "  -  " .. L["%d more waiting at 60"]:format(view.spare) end
    main.split:SetText(split)

    -- Shade each level by how many quests fall on it, by quartile, so one crowded level does not flatten the rest.
    local filled = {}
    for level = 1, 60 do if view.counts[level] > 0 then filled[#filled + 1] = view.counts[level] end end
    table.sort(filled)
    local cut = {}
    for i, p in ipairs({ 0.25, 0.5, 0.75 }) do cut[i] = filled[math.floor(p * (#filled - 1)) + 1] or 0 end
    local tone = (view.complete and not replay) and SIDE_COLOR[c.side] or BRASS
    local overfull = {}
    for _, level in ipairs(view.over or {}) do overfull[level] = true end
    for level = 1, 60 do
        local cell, n = cells[level], view.counts[level]
        local h = 1
        if n > 0 then
            h = 2
            for i = 1, 3 do if n > cut[i] then h = h + 1 end end
        end
        local s = SHADE[h]
        local base = (view.complete and not replay and level >= c.level) and 0.4 + s * 0.6 or s
        cell.fill:SetColorTexture(EMPTY[1] + (tone[1] - EMPTY[1]) * base, EMPTY[2] + (tone[2] - EMPTY[2]) * base, EMPTY[3] + (tone[3] - EMPTY[3]) * base, 1)
        local p = (not replay and level >= c.level and level < 60) and (view.pct[level] or 0) or 0      -- no XP while replaying
        if p > 0 then
            cell.strip:SetWidth(math.max(1, CELL_W * p))
            if view.complete then cell.strip:SetColorTexture(1, 1, 1, 0.7)
            elseif p >= 1 then cell.strip:SetColorTexture(FULL[1], FULL[2], FULL[3], 1)
            else cell.strip:SetColorTexture(0.5, 0.5, 0.45, 1) end
            cell.strip:Show()
        else
            cell.strip:Hide()
        end
        cell:SetAlpha((level < c.level and not replay) and 0.3 or 1)
        if overfull[level] then cell.over:Show() else cell.over:Hide() end
        if level == c.level and not replay then cell.here:Show() else cell.here:Hide() end
    end
    local lit = view.complete and not replay
    main.emblem:SetTexture(LOGO[c.side])
    main.emblem:SetDesaturated(not lit)
    main.emblem:SetAlpha(lit and 1 or 0.55)
    if lit then
        local side = SIDE_COLOR[c.side] or BRASS
        main.emblemLight:SetTexture(LOGO[c.side])
        main.emblemLight:Show()
        main.emblemGlow:SetVertexColor(side[1], side[2], side[3], 0.85)
        main.emblemGlow:Show()
    else
        main.emblemLight:Hide()
        main.emblemGlow:Hide()
    end
    if replay then
        main.verdict:SetText(L["Replaying from the beginning. XP is not tracked."])
    else
        main.verdict:SetText(view.complete and L["Enough to reach 60"] or L["Runs dry at %s"]:format(D.Ranges(view.dry)))
    end

    -- More quests than a level can hold: say so where the legend is, until there are none.
    local crowded = #(view.over or {})
    if crowded > 0 then
        main.over.text:SetText((crowded == 1 and L["%d level holds more quests than you can do at full XP"]
            or L["%d levels hold more quests than you can do at full XP"]):format(crowded))
        main.over:Show()
        main.legend:Hide()
    else
        main.over:Hide()
        main.legend:Show()
    end
    UI.OfferLowLevel(false)

    local leg = view.legs[1]
    main.stop:SetText(leg and L["%s  -  %d at this stop"]:format(D.MapName(leg.map) or L["Elsewhere"], leg.n) or "")
    for i = 1, NEXT_SHOWN do
        local row, q = rows[i], view.used[i]
        row.quest = q
        if q then
            row.lv:SetText(q.lv)
            local label = D.LabelShown(q.kind or q.tag)         -- Class, Mount, Camping, or the profession it serves
            row.name:SetText(D.QuestTitle(q.id) .. (label and ("  |cffcba657" .. label .. "|r") or ""))
            local where = D.MapName(q.map) or L["place not on record"]
            if D.InLog(q.id) then where = L["in your log  -  %s"]:format(where) end
            row.where:SetText(where)
            if q.id == marked then row.sel:Show() else row.sel:Hide() end
            row:Show()
        else
            row:Hide()
        end
    end
    -- The mark stays until the quest is picked up or done. It does not go just because the list above moved on.
    if type(marked) == "number" and D.IsDone(marked) then UI.ClearMark() end
    if view.used[1] then main.none:Hide() else main.none:Show() end

    main.mapnote:SetText(UI.DrawMap(view, c, markedItem) or "")
    if UI.RefreshProfessions then UI.RefreshProfessions() end
    if UI.RefreshQuestList then UI.RefreshQuestList() end
end

-- The offer that goes with an overfull road: have the game keep marking the givers of quests the character has
-- outgrown. It is put to the player plainly, in a panel over the window, the moment the road is overfull: yes, or no
-- and do not ask again. Nothing of the game's is changed without the yes. A "no" is remembered for the account; after
-- it the line under the bar still says the road is overfull, and a click on that line brings the offer back.
-- `asked` is that click. Without it this is the window noticing by itself, which a "no" silences.
local prompt
local function BuildPrompt()
    prompt = CreateFrame("Frame", "DelphiOverfull", main, "BackdropTemplate")
    prompt:SetSize(560, 270)
    prompt:SetPoint("CENTER", main, "CENTER", 0, 40)
    prompt:SetFrameStrata("DIALOG")
    prompt:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    prompt:SetBackdropColor(0.05, 0.06, 0.07, 0.98)
    prompt:SetBackdropBorderColor(OVER[1], OVER[2], OVER[3], 1)
    prompt:EnableMouse(true)                                       -- nothing under it is clicked by accident
    prompt.title = prompt:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    prompt.title:SetPoint("TOP", prompt, "TOP", 0, -20)
    prompt.title:SetWidth(510)
    prompt.title:SetTextColor(OVER[1], OVER[2], OVER[3])
    prompt.body = prompt:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    prompt.body:SetPoint("TOP", prompt.title, "BOTTOM", 0, -14)
    prompt.body:SetWidth(510)
    prompt.body:SetText(L["Some levels of your road hold more quests than you can do before you outgrow them. The game can keep marking the givers of quests far under your level, so you can still find them and do them, for less XP."])    -- luacheck: ignore 631
    prompt.ask = prompt:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    prompt.ask:SetPoint("TOP", prompt.body, "BOTTOM", 0, -14)
    prompt.ask:SetWidth(510)
    prompt.ask:SetText(L["Turn on the game's low level quests setting?"])
    prompt.yes = CreateFrame("Button", nil, prompt, "UIPanelButtonTemplate")
    prompt.yes:SetSize(220, 30)
    prompt.yes:SetPoint("BOTTOMRIGHT", prompt, "BOTTOM", -8, 20)
    prompt.yes:SetText(L["Yes, turn it on"])
    prompt.yes:SetScript("OnClick", function()
        prompt:Hide()
        D.ShowLowLevelQuests()
    end)
    prompt.no = CreateFrame("Button", nil, prompt, "UIPanelButtonTemplate")
    prompt.no:SetSize(220, 30)
    prompt.no:SetPoint("BOTTOMLEFT", prompt, "BOTTOM", 8, 20)
    prompt.no:SetText(L["No, and stop asking"])
    prompt.no:SetScript("OnClick", function()
        D.db.noLowLevelOffer = true
        prompt:Hide()
    end)
    prompt:Hide()
    UI.overfullPrompt = prompt
end

function UI.OfferLowLevel(asked)
    local crowded = main and view and view.over and #view.over > 0
    if not crowded then
        if prompt then prompt:Hide() end
        return
    end
    local found, shown = D.LowLevelQuestsShown()
    if not found or shown then
        if prompt then prompt:Hide() end
        if asked then D.ShowLowLevelQuests() end                   -- says which: already on, or not to be found
        return
    end
    if not asked and (D.db.noLowLevelOffer or (UI.welcome and UI.welcome:IsShown())) then return end
    if not prompt then
        local ok, err = pcall(BuildPrompt)
        if not ok then
            prompt = nil
            D.Print(L["could not build the window: %s"]:format(tostring(err)))
            return
        end
    end
    prompt.title:SetText(L["Overfull levels: %s"]:format(D.Ranges(view.over)))
    prompt:Show()
end

function UI.Toggle()
    if not D.db then return end
    if not main then
        local ok, err = pcall(BuildMain)
        if not ok then D.Print(L["could not build the window: %s"]:format(tostring(err))) main = nil return end
    end
    if main:IsShown() then
        main:Hide()
    else
        main:Show()
        if UI.WakeQuestList then UI.WakeQuestList(true) end      -- the player has turned to Delphi: the list may ask for names
        UI.Update()
    end
end

function UI.Open()
    if not main or not main:IsShown() then UI.Toggle() end
end

---------------------------------------------------------------------------------------------------------------
-- The aside: a small note beside a quest giver's list of quests naming which of them are on the player's journey.
-- It is there whenever the giver shows a list, even a list of one: that is the moment the player asks "is this the
-- one?". It is not there on a quest's own page: a giver with one quest often opens straight onto it, and then, or once
-- the player has opened a quest from the list, there is nothing left to pick out.
-- Nothing else is on it, it takes no mouse input, and it goes when the giver's window goes. It is Delphi's
-- own frame placed next to whichever quest window is showing - DialogueUI's if that addon is in use, else the game's -
-- so it works with either and touches neither.
---------------------------------------------------------------------------------------------------------------
local aside
local ASIDE_ROWS = 4
-- In a line of text: the same middle of the picture (the last six numbers: its size, then left, right, top, bottom).
local MARK_ICON = "|T" .. UI.ICON .. (":14:14:0:0:64:64:%d:%d:%d:%d|t "):format(UI.ICON_TIGHT * 64, 64 - UI.ICON_TIGHT * 64, UI.ICON_TIGHT * 64, 64 - UI.ICON_TIGHT * 64)

-- The quest window that is on screen, if any.
local function GiverWindow()
    for _, name in ipairs({ "DUIQuestFrame", "QuestFrame", "GossipFrame" }) do
        local frame = _G[name]
        if type(frame) == "table" and type(frame.IsShown) == "function" and frame:IsShown() then return frame end
    end
    return nil
end

local function HideNote()
    if aside then aside:Hide() end
end
UI.GiverWindow = GiverWindow

local function BuildAside()
    aside = CreateFrame("Frame", "DelphiAside", UIParent, "BackdropTemplate")
    aside:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    aside:SetBackdropColor(0.05, 0.06, 0.07, 0.92)
    aside:SetBackdropBorderColor(BRASS[1], BRASS[2], BRASS[3], 0.8)
    aside:SetFrameStrata("DIALOG")
    aside:EnableMouse(false)
    aside.head = aside:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    aside.head:SetPoint("TOPLEFT", aside, "TOPLEFT", 10, -8)
    aside.head:SetText(L["ON YOUR ODYSSEY"])
    aside.head:SetTextColor(BRASS[1], BRASS[2], BRASS[3])
    aside.rows = {}
    for i = 1, ASIDE_ROWS + 1 do
        local row = aside:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row:SetPoint("TOPLEFT", aside, "TOPLEFT", 10, -8 - i * 16)
        aside.rows[i] = row
    end
    aside:Hide()
    -- Go when the giver's window goes, even if the game sends no event for it.
    aside:SetScript("OnUpdate", function(self, elapsed)
        self.wait = (self.wait or 0) + (elapsed or 0)
        if self.wait < 0.25 then return end
        self.wait = 0
        if self.host and not self.host:IsShown() then self:Hide() end
    end)
end

-- Lay the note out for these journey quests and show it beside the giver's window.
local function ShowAside(mine, count)
    if not aside then
        local built, err = pcall(BuildAside)
        if not built then D.Print(L["could not build the aside: %s"]:format(tostring(err))) aside = nil return end
    end
    -- If every quest on a list of several is on the journey there is nothing to tell apart: one line says so.
    local all = count >= 2 and #mine == count
    aside.all = all
    aside.head:SetText(all and L["ALL ON YOUR ODYSSEY"] or L["ON YOUR ODYSSEY"])
    local width = aside.head:GetStringWidth() or 0
    for i, row in ipairs(aside.rows) do
        local id = (not all) and mine[i] or nil
        if id and i <= ASIDE_ROWS then
            row:SetText((id == marked and MARK_ICON or "") .. D.QuestTitle(id))
            row:Show()
        elseif not all and i == ASIDE_ROWS + 1 and #mine > ASIDE_ROWS then
            row:SetText("|cff999999" .. L["and %d more"]:format(#mine - ASIDE_ROWS) .. "|r")
            row:Show()
        else
            row:SetText("")
            row:Hide()
        end
        width = math.max(width, row:GetStringWidth() or 0)
    end
    local shown = all and 0 or (math.min(#mine, ASIDE_ROWS) + (#mine > ASIDE_ROWS and 1 or 0))
    aside:SetSize(width + 22, 18 + shown * 16 + 10)
    aside.quests = mine
    local host = GiverWindow()
    aside.host = host
    -- DialogueUI fades the whole of the game's own interface out while its window is up, and anything attached to that
    -- interface goes with it (seen in game: the note was there and invisible). Attached to DialogueUI's window instead,
    -- it is seen, and goes when that window goes. If DialogueUI is running but its window is not a frame Delphi can
    -- stand beside, the note is attached to nothing at all, which the fade does not reach either.
    local theirs, why = UI.DialogueWindow()
    if theirs and host == theirs then
        aside:SetParent(theirs)
        aside:SetScale(1)
    elseif not theirs and why ~= "absent" then
        aside:SetParent(nil)
        aside:SetScale(UIParent:GetEffectiveScale() or 1)
    else
        aside:SetParent(UIParent)
        aside:SetScale(1)
    end
    aside:SetFrameStrata("DIALOG")
    -- Beside the giver's window: on its left if the window is on the right half of the screen, else on its right.
    aside:ClearAllPoints()
    local left = host and host:GetLeft()
    if host and left and left > (UIParent:GetWidth() or 0) / 2 then
        aside:SetPoint("TOPRIGHT", host, "TOPLEFT", -10, -40)
    elseif host then
        aside:SetPoint("TOPLEFT", host, "TOPRIGHT", 10, -40)
    else
        aside:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
    aside:Show()
end

---------------------------------------------------------------------------------------------------------------
-- With DialogueUI: Delphi's mark beside the journey's quests on DialogueUI's own list, in place of the note.
--
-- This leans on how another addon happens to be built, so it checks before it touches anything, and falls back to the
-- plain note beside DialogueUI's window if the check fails. What Delphi expects, as it was when this was seen working
-- (2026-11-27):
--   1. a global frame, DUIQuestFrame: something that can be shown, measured and stood beside;
--   2. on it, ContentFrame: a frame whose children are the rows of the list;
--   3. each row that offers a quest carries `questID` (a number) and `type == "availableQuest"`;
--   4. the rows on show account for every quest the game itself has just said is on offer and on the journey.
-- Only when all four hold does Delphi put its own small frame just left of a row. It changes nothing of DialogueUI's.
-- If any fails, no row is touched: the journey's quests are named in Delphi's plain note beside DialogueUI's window
-- (expectation 1 alone), or, if even the window is not what it was, in the note at the top of the screen.
-- DialogueUI may draw its list a moment after the game's event, so the check is made again shortly after, and again
-- while the window stays up; the rows are re-used, so while trusted the marks are looked over several times a second.
---------------------------------------------------------------------------------------------------------------
local rowMarks = {}
local rowWatch
local dui = { trusted = false, mine = nil, told = false }
UI.dialogueUI = dui

local function IsFrame(x)
    return type(x) == "table" and type(x.IsShown) == "function" and type(x.GetLeft) == "function" and type(x.GetObjectType) == "function"
end

-- DialogueUI's window, if it is there and is a frame Delphi can stand beside; else nil and why ("absent": not installed).
local function DialogueWindow()
    local host = _G.DUIQuestFrame
    if host == nil then return nil, "absent" end
    if not IsFrame(host) then return nil, L["its window is no longer a frame"] end
    return host
end
UI.DialogueWindow = DialogueWindow

-- DialogueUI's rows that offer a quest. If its list is not built the way Delphi knows: nil, why, and whether that is a
-- change in DialogueUI itself (true) as against something that may come right by itself (false). With the rows: how
-- many rows are on show at all, and how many of those say which quest they are.
local function QuestRows()
    local host, why = DialogueWindow()
    if not host then return nil, why, why ~= "absent" end
    local content = host.ContentFrame
    if not IsFrame(content) or type(content.GetChildren) ~= "function" then return nil, L["its list is not where it was"], true end
    local ok, children = pcall(function() return { content:GetChildren() } end)
    if not ok or type(children) ~= "table" then return nil, L["its list could not be read"], true end
    local found, shown, withQuest = {}, 0, 0
    for _, child in ipairs(children) do
        if IsFrame(child) and child:IsShown() then
            shown = shown + 1
            if type(child.questID) == "number" then
                withQuest = withQuest + 1
                if child.type == "availableQuest" then found[#found + 1] = child end
            end
        end
    end
    return found, nil, false, shown, withQuest
end

-- May the rows be marked for these quests (the journey's quests the game has just said are on offer)? false comes with
-- why, and whether it is DialogueUI that has changed.
local function CanMark(mine)
    local offered, why, changed, shown, withQuest = QuestRows()
    if not offered then return false, why, changed end
    local have = {}
    for _, row in ipairs(offered) do have[row.questID] = true end
    for _, id in ipairs(mine) do
        if not have[id] then
            if shown == 0 then return false, "its list is not drawn yet", false end
            if withQuest == 0 then return false, L["its rows no longer say which quest they are"], true end
            if #offered == 0 then return false, L["its rows no longer say which quests are on offer"], true end
            return false, "its rows do not match the quests the game offered", false
        end
    end
    return true
end

-- Keep what was found, for the self-check; and say once, in chat, if DialogueUI itself has changed.
local function Remember(state, why, changed)
    if not D.db then return end
    D.db.interop = D.db.interop or {}
    D.db.interop.dialogueUI = { state = state, why = why, at = time() }
    if changed and not dui.told then
        dui.told = true
        D.Print(L["DialogueUI's quest list is not built the way Delphi knows (%s). Nothing of it is touched; your odyssey's quests are named beside its window instead."]:format(
            tostring(why)))
    end
end

-- Mark the rows whose quest is on the journey; unmark every other. Only once the list has passed the check. Returns
-- how many are marked (nil: not trusted, or the list has stopped being what it was).
function UI.MarkRows()
    for _, mark in pairs(rowMarks) do mark:Hide() end
    if not dui.trusted or not D.db then return nil end
    local offered = QuestRows()
    if not offered then
        dui.trusted = false
        return nil
    end
    local road, n = D.Road(), 0
    for _, row in ipairs(offered) do
        if road[row.questID] then
            local mark = rowMarks[row]
            if not mark then
                mark = CreateFrame("Frame", nil, row)
                mark:SetSize(22, 22)
                mark:SetPoint("RIGHT", row, "LEFT", -7, 0)
                Medallion(mark)
                rowMarks[row] = mark
            end
            mark:Show()
            n = n + 1
        end
    end
    return n
end

-- The giver's window has gone, or the player has opened one quest from the list: the note goes, the marks go, and the
-- list will have to pass the check again next time.
function UI.HideAside()
    HideNote()
    dui.mine, dui.trusted = nil, false
    for _, mark in pairs(rowMarks) do mark:Hide() end
end

-- A quiet clock that runs only while DialogueUI's window is on screen.
local function EnsureRowWatch()
    local host = DialogueWindow()
    if rowWatch or not host then return end
    rowWatch = CreateFrame("Frame", nil, host)
    UI.rowWatch = rowWatch
    rowWatch:SetScript("OnUpdate", function(self, elapsed)
        self.wait = (self.wait or 0) + (elapsed or 0)
        if self.wait < 0.2 then return end
        self.wait = 0
        if dui.trusted then
            pcall(UI.MarkRows)
        elseif dui.mine then
            -- The list did not pass when the game's event came. It may only have been late: look again.
            local ok, can = pcall(CanMark, dui.mine)
            if ok and can then
                dui.trusted = true
                Remember("marking its rows")
                HideNote()
                pcall(UI.MarkRows)
            end
        end
    end)
end
UI.EnsureRowWatch = EnsureRowWatch

-- Called when a quest giver's window shows a list of quests. `ids` are the ones the game named; `count` is how many
-- the list holds.
local offerToken
function UI.Offered(ids, count)
    if not D.db or type(ids) ~= "table" then return end
    count = tonumber(count) or #ids
    local c = D.Character()
    if not c.sideCode then return end
    local road = D.Road()
    local mine, seen = {}, {}
    for _, id in ipairs(ids) do
        if type(id) == "number" and road[id] and not seen[id] then
            seen[id] = true
            if id == marked then table.insert(mine, 1, id) else mine[#mine + 1] = id end      -- the marked quest first
        end
    end
    offerToken = nil
    UI.HideAside()
    if #mine == 0 then return end
    local theirs, why = DialogueWindow()
    if theirs or why ~= "absent" then
        -- DialogueUI is in use. Check its list before touching it; if it does not pass now it may only be late (it
        -- answers the same event we do), so check once more a moment later. Only then does the note stand in.
        dui.mine = mine
        if theirs then EnsureRowWatch() end
        if CanMark(mine) then
            dui.trusted = true
            Remember("marking its rows")
            UI.MarkRows()
            return
        end
        local token = {}
        offerToken = token
        C_Timer.After(0.3, function()
            if offerToken ~= token then return end
            local can, reason, changed = CanMark(mine)
            if can then
                dui.trusted = true
                Remember("marking its rows")
                UI.MarkRows()
            else
                Remember(theirs and "naming them beside its window" or "naming them at the top of the screen", reason, changed)
                ShowAside(mine, count)
            end
        end)
        return
    end
    ShowAside(mine, count)
end

---------------------------------------------------------------------------------------------------------------
-- The badge: Delphi's mark on the nameplate of a quest giver who has a quest on the player's journey that they have
-- not yet picked up. (The wish was to recolour the game's own "!" over such NPCs. That mark is drawn by the game's
-- world and no call lets an addon touch it; a nameplate is the nearest thing an addon may draw on.) It sits at the
-- nameplate's top right corner: the space above the middle of the name is where the game puts its own "!", and a first
-- version placed there sat on top of it. It shows only where the game shows a nameplate for the NPC, takes no
-- mouse input, and asks the server for nothing: it reads the id of a creature already on screen.
---------------------------------------------------------------------------------------------------------------
local BADGE_SIZE = 26                                           -- at 34 it nearly hid the name from a distance; a quarter smaller
local plates = {}                                                 -- nameplate unit -> the creature's id
local badges = {}                                                 -- nameplate unit -> our mark
local givers

-- Which quests each creature gives, from the data.
local function Givers()
    if not givers or givers.of ~= D.data.quests then
        givers = { of = D.data.quests, by = {} }
        for id, q in pairs(D.data.quests) do
            if q.gv then
                givers.by[q.gv] = givers.by[q.gv] or {}
                table.insert(givers.by[q.gv], id)
            end
        end
    end
    return givers.by
end

-- The quests on the road now, as a set. Worked out again only after something has changed. The road as laid out, in
-- order, is kept beside it (D.roadView) for the list by the quest tracker.
function D.Road()
    if not D.road or D.roadStale then
        local c = D.Character()
        local set, laid, steps = {}, nil, {}
        if c.sideCode then
            local ok, road = pcall(function() return D.Simulate(D.Journey(c), c) end)
            if ok then
                laid = road
                for _, q in ipairs(road.used) do set[q.id], steps[q.id] = true, q end
            end
        end
        D.road, D.roadStale, D.roadView, D.roadSteps, D.roadDone = set, false, laid, steps, D.CompletedSet()
    end
    return D.road
end

-- Has the game any reason to hold this quest back? Where QuestieDB says what must be done first (one of `po`, all of
-- `pa`), that decides it. Otherwise a later step of a run waits while the step before it is still on the road.
local function Unlocked(id, q, road)
    if q.po or q.pa then
        local done = D.roadDone or {}
        for _, p in ipairs(q.pa or {}) do if not done[p] then return false end end
        if q.po then
            for _, p in ipairs(q.po) do if done[p] then return true end end
            return false
        end
        return true
    end
    local step = D.roadSteps and D.roadSteps[id]
    return not (step and step.prev and road[step.prev.id])
end

-- Does this creature have a quest on the odyssey that the player can pick up now?
local function WantsBadge(npc, log, level)
    local quests = npc and Givers()[npc]
    if not quests then return false end
    local road = D.Road()
    local all = D.data and D.data.quests
    for _, id in ipairs(quests) do
        local q = all and all[id]
        if q and road[id] and not log[id] and Unlocked(id, q, road) then
            local min = q.m or math.max(1, q.l - 3)
            if min <= level and q.l <= level + 2 then return true end
        end
    end
    return false
end

local function ShowBadge(unit, on)
    local badge = badges[unit]
    if not on then
        if badge then badge:Hide() end
        return
    end
    local plate = C_NamePlate and D.call(C_NamePlate.GetNamePlateForUnit, unit)
    if type(plate) ~= "table" then return end
    if not badge or badge.plate ~= plate then
        if badge then badge:Hide() end
        badge = CreateFrame("Frame", nil, plate)
        badge.plate = plate
        -- About a third the height of the game's own "!": easy to see, never as loud. (A first size of 20 was too small.)
        badge:SetSize(BADGE_SIZE, BADGE_SIZE)
        badge:SetPoint("CENTER", plate, "TOPRIGHT", -6, 6)
        Medallion(badge, UI.ICON_WIDE)
        badges[unit] = badge
    end
    badge:Show()
end

-- Look again at every nameplate on screen: after the journey changes, a quest is picked up, or a pick is ticked.
function UI.RefreshPlates()
    if not D.db or next(plates) == nil then return end
    local log = D.LogSet()
    local level = tonumber(D.plain(D.call(UnitLevel, "player"))) or 0
    local shown = 0
    for unit, npc in pairs(plates) do
        local on = WantsBadge(npc, log, level)
        ShowBadge(unit, on)
        if on then shown = shown + 1 end
    end
    D.db.plates = D.db.plates or {}
    D.db.plates.badgesNow = shown
end

function UI.PlateAdded(unit)
    if not D.db or type(unit) ~= "string" then return end
    local seen = D.db.plates or {}
    D.db.plates = seen
    seen.seen = (seen.seen or 0) + 1
    local guid = D.plain(D.call(UnitGUID, unit))
    local kind, _, _, _, _, id = nil, nil, nil, nil, nil, nil
    if type(guid) == "string" then kind, _, _, _, _, id = strsplit("-", guid) end
    local npc = kind == "Creature" and tonumber(id) or nil
    if not npc then
        plates[unit] = nil
        ShowBadge(unit, false)
        return
    end
    seen.readable = (seen.readable or 0) + 1                      -- the game let us read which creature this is
    plates[unit] = npc
    local level = tonumber(D.plain(D.call(UnitLevel, "player"))) or 0
    local on = WantsBadge(npc, D.LogSet(), level)
    if on then seen.badged = (seen.badged or 0) + 1 end
    ShowBadge(unit, on)
end

function UI.PlateRemoved(unit)
    plates[unit] = nil
    ShowBadge(unit, false)
end

---------------------------------------------------------------------------------------------------------------
-- The welcome: a page laid over the window the first time Delphi is seen, saying what it is and what to do first.
-- It is shown once; /delphi welcome brings it back.
---------------------------------------------------------------------------------------------------------------
local welcome
local WELCOME = {
    L["Pick what you want on the left: a mood, or what the stories are about. Each pick says how many quests it would add."],
    L["The bar shows the levels your picks cover and whether your road reaches 60. The map shows where it takes you."],
    L["Click a quest in the list to mark where it starts: on your maps, and with one line in chat."],
    L["Save your picks as an Odyssey to use them on another character. Your professions are in the panel on the right."],
}

local function BuildWelcome()
    welcome = CreateFrame("Frame", "DelphiWelcome", main, "BackdropTemplate")
    welcome:SetAllPoints(main)
    welcome:SetFrameStrata("DIALOG")
    welcome:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    welcome:SetBackdropColor(0.05, 0.06, 0.07, 0.98)
    welcome:SetBackdropBorderColor(BRASS[1], BRASS[2], BRASS[3], 1)
    welcome:EnableMouse(true)                                      -- nothing under it can be clicked while it is up
    local eye = CreateFrame("Frame", nil, welcome)
    eye:SetSize(84, 84)
    eye:SetPoint("TOP", welcome, "TOP", 0, -70)
    UI.Medallion(eye, 0.1)
    local title = welcome:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("TOP", eye, "BOTTOM", 0, -18)
    title:SetText(L["Welcome to Delphi"])
    local lead = welcome:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    lead:SetPoint("TOP", title, "BOTTOM", 0, -12)
    lead:SetWidth(600)
    lead:SetText(L["A guide to 60 that starts from the stories you like."])
    local last = lead
    welcome.steps = {}
    for i, text in ipairs(WELCOME) do
        local number = welcome:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        number:SetPoint("TOPLEFT", welcome, "TOP", -300, i == 1 and -276 or 0)
        if i > 1 then
            number:ClearAllPoints()
            number:SetPoint("TOPLEFT", welcome.steps[i - 1], "BOTTOMLEFT", -28, -16)
        end
        number:SetText(tostring(i))
        local step = welcome:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        step:SetPoint("TOPLEFT", number, "TOPLEFT", 28, 0)
        step:SetWidth(572)
        step:SetJustifyH("LEFT")
        step:SetText(text)
        welcome.steps[i] = step
        last = step
    end
    local promise = welcome:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    promise:SetPoint("TOP", last, "BOTTOM", -14, -30)
    promise:SetWidth(600)
    promise:SetText(L["Delphi only advises. It never accepts, hands in or abandons a quest for you."])
    -- Where the choices are. The button opens the game's own Options at Delphi's page.
    local choices = welcome:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    choices:SetPoint("TOP", promise, "BOTTOM", 0, -16)
    choices:SetWidth(600)
    choices:SetText(L["In its options you can have joined stories come along, replay your picks from the beginning, and be told when a profession is ready for its next tier."])
    local begin = CreateFrame("Button", nil, welcome, "UIPanelButtonTemplate")
    begin:SetSize(170, 28)
    begin:SetPoint("TOPRIGHT", choices, "BOTTOM", -8, -22)
    begin:SetText(L["Begin"])
    begin:SetScript("OnClick", function() welcome:Hide() end)
    welcome.begin = begin
    local options = CreateFrame("Button", nil, welcome, "UIPanelButtonTemplate")
    options:SetSize(170, 28)
    options:SetPoint("TOPLEFT", choices, "BOTTOM", 8, -22)
    options:SetText(L["Delphi's options"])
    options:SetScript("OnClick", function()
        -- The welcome is drawn above the game's Options window, so it steps aside first.
        if UI.OpenOptions() then welcome:Hide() end
    end)
    welcome.options = options
    local hint = welcome:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOP", choices, "BOTTOM", 0, -62)
    hint:SetText(L["Type /delphi to open this window at any time, and /delphi welcome to read this again."])
    UI.welcome = welcome
end

-- Open the window with the welcome over it. Once shown it counts as seen, so it never comes up by itself again.
function UI.ShowWelcome()
    UI.Open()
    if not main then return end
    if not welcome then
        local built, err = pcall(BuildWelcome)
        if not built then
            D.Print(L["could not build the welcome: %s"]:format(tostring(err)))
            welcome = nil
            return
        end
    end
    D.db.welcomed = true
    welcome:Show()
end

---------------------------------------------------------------------------------------------------------------
-- The Odyssey menu: save, load, reset, clear. The game's own menu and its own "type a name" box are used, so it looks
-- and behaves like the rest of the interface. Without them (an older client) the same things are /delphi odyssey ...
---------------------------------------------------------------------------------------------------------------
local function AskOdysseyName()
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then
        D.Print(L["to save your picks under a name: /delphi odyssey save My Odyssey"])
        return
    end
    local function box(dialog) return (dialog.GetEditBox and dialog:GetEditBox()) or dialog.editBox end
    StaticPopupDialogs["DELPHI_ODYSSEY_SAVE"] = StaticPopupDialogs["DELPHI_ODYSSEY_SAVE"] or {
        text = L["Name this Odyssey"], button1 = L["Save"], button2 = L["Cancel"], hasEditBox = true, maxLetters = 40,
        timeout = 0, whileDead = true, hideOnEscape = true,
        OnShow = function(self)
            local edit = box(self)
            if edit then
                edit:SetText(D.me.odyssey or "")
                edit:HighlightText()
            end
        end,
        OnAccept = function(self)
            local edit = box(self)
            if edit and D.OdysseySave(edit:GetText()) then D.Print(L["saved your picks as the Odyssey \"%s\"."]:format(D.me.odyssey)) end
        end,
        EditBoxOnEnterPressed = function(self)
            if D.OdysseySave(self:GetText()) then D.Print(L["saved your picks as the Odyssey \"%s\"."]:format(D.me.odyssey)) end
            self:GetParent():Hide()
        end,
        EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    }
    StaticPopup_Show("DELPHI_ODYSSEY_SAVE")
end

function UI.OdysseyMenu(owner)
    if type(MenuUtil) ~= "table" or type(MenuUtil.CreateContextMenu) ~= "function" then
        SlashCmdList["DELPHI"]("odyssey")
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        local names, current = D.Odysseys()
        root:CreateTitle(L["Odyssey"])
        if current and D.OdysseyChanged() then
            root:CreateButton(L["Save changes to \"%s\""]:format(current), function() D.OdysseySave(current) end)
            root:CreateButton(L["Back to \"%s\" as saved"]:format(current), function() D.OdysseyReset() end)
        end
        root:CreateButton(current and L["Save as a new Odyssey..."] or L["Save these picks as an Odyssey..."], AskOdysseyName)
        root:CreateButton(L["Clear every pick"], function() D.ClearPicks() end)
        if #names > 0 then
            root:CreateDivider()
            root:CreateTitle(L["Load"])
            for _, name in ipairs(names) do
                root:CreateButton(name == current and ("|cffcba657" .. name .. "|r") or name, function() D.OdysseyLoad(name) end)
            end
        end
        if current then
            root:CreateDivider()
            root:CreateButton(L["Delete \"%s\""]:format(current), function() D.OdysseyDelete(current) end)
        end
    end)
end

---------------------------------------------------------------------------------------------------------------
-- Ways in: the minimap's addon list and the game's Options. Registered while the game runs, so a /reload is enough.
---------------------------------------------------------------------------------------------------------------
local registered = false

local function BuildOptions()
    if type(Settings) ~= "table" or type(Settings.RegisterCanvasLayoutCategory) ~= "function" or type(Settings.RegisterAddOnCategory) ~= "function" then return end
    local panel = CreateFrame("Frame")
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText("Delphi")
    local about = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetText(L["Pick the kind of odyssey you want. Delphi shows whether it reaches 60 and where to go next."] .. "\n"
        .. L["It never accepts or hands in quests for you."] .. "\n\n" .. L["Type /delphi to open it at any time."])
    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(140, 24)
    open:SetPoint("TOPLEFT", about, "BOTTOMLEFT", 0, -16)
    open:SetText(L["Open Delphi"])
    open:SetScript("OnClick", function() UI.Toggle() end)
    local check = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    check:SetSize(140, 24)
    check:SetPoint("LEFT", open, "RIGHT", 10, 0)
    check:SetText(L["Self-check"])
    check:SetScript("OnClick", function() D.Check(true) end)
    -- Two choices about how the journey is laid out. Each is a tick box with a line under it saying what it does.
    local function Option(anchor, gap, label, note, get, set)
        local box = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        box:SetSize(24, 24)
        -- Each box hangs from the note of the one above, which sits 28 to the right of its own box: step back by that
        -- much, or the boxes march off to the right. (Seen in game, 2026-11-27.)
        box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor.isNote and -28 or 0, gap)
        box.label = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        box.label:SetPoint("LEFT", box, "RIGHT", 4, 0)
        box.label:SetText(label)
        box.note = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        box.note:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 28, 0)
        box.note:SetWidth(500)
        box.note.isNote = true
        box.note:SetJustifyH("LEFT")
        box.note:SetText(note)
        box:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
        box.Sync = function(self) self:SetChecked(get()) end
        box:Sync()
        return box
    end
    panel.follow = Option(open, -22, L["Follow joined stories"],
        L["Some stories lead straight into another: hand in the last quest of one and the game offers the first of the next."] .. " "
        .. L["Off: your road holds only the stories that match your picks. On: a story also brings the ones it is joined to."],
        function() return D.db.followJoined == true end,
        function(on) D.db.followJoined = on or nil D.Refresh() end)
    panel.replay = Option(panel.follow.note, -14, L["Replay my picks from the beginning"],
        L["Lays out every quest of your picks from the lowest level up, whatever level you are now."] .. " "
        .. L["Turns on the game's own low level quests setting, so those quest givers show their marks, and stops tracking XP."] .. " "
        .. L["Untick it to come back to your own level; the game's setting goes back as it was."],
        function() return D.me.replay == true end,
        function(on) D.SetReplay(on) end)
    panel.professions = Option(panel.replay.note, -14, L["Tell me when a profession is ready for its next tier"],
        L["When a profession's skill is high enough for Journeyman, Expert or Artisan, one line in the chat window says where to learn it:"] .. " "
        .. L["the trainer, the book and who sells it, or the quest."] .. " " .. L["Type /delphi professions to see them all at any time."],
        function() return D.db.professions == true end,
        function(on) D.db.professions = on or nil if on then D.Professions(false) end end)
    panel.list = Option(panel.professions.note, -14, L["Show the quest list"],
        L["The next quests on your odyssey, in a short list under the game's quest tracker. Click one to mark where it starts."] .. " "
        .. L["Right-click its heading for more, or move it in the game's Edit Mode. /delphi list shows and hides it."],
        function() return type(D.db.list) ~= "table" or D.db.list.shown ~= false end,
        function(on) if UI.ShowQuestList then UI.ShowQuestList(on) end end)
    panel:SetScript("OnShow", function() panel.follow:Sync() panel.replay:Sync() panel.professions:Sync() panel.list:Sync() end)
    local category = Settings.RegisterCanvasLayoutCategory(panel, "Delphi")
    Settings.RegisterAddOnCategory(category)
    UI.options = panel
    UI.optionsCategory = category
end

-- Open the game's Options at Delphi's page. True if it opened. The game does not allow its Options to be opened by an
-- addon in the middle of a fight, so then it says so and waits to be asked again.
function UI.OpenOptions()
    local category = UI.optionsCategory
    local id = type(category) == "table" and type(category.GetID) == "function" and category:GetID() or nil
    if not id or type(Settings) ~= "table" or type(Settings.OpenToCategory) ~= "function" then
        D.Print(L["Delphi's options are in the game's Options, under AddOns."])
        return false
    end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        D.Print(L["the game's Options cannot be opened in the middle of a fight. Try again in a moment."])
        return false
    end
    local ok = pcall(Settings.OpenToCategory, id)
    if not ok then D.Print(L["Delphi's options are in the game's Options, under AddOns."]) end
    return ok
end

local function BuildDrawerEntry()
    if not AddonCompartmentFrame or type(AddonCompartmentFrame.RegisterAddon) ~= "function" then return end
    UI.drawer = {
        text = "Delphi",
        icon = UI.ICON,
        notCheckable = true,
        func = function() UI.Toggle() end,
        funcOnEnter = function(button)
            if not GameTooltip or not button then return end
            GameTooltip:SetOwner(button, "ANCHOR_LEFT")
            GameTooltip:AddLine("Delphi")
            GameTooltip:AddLine(L["Click to open your odyssey."], 1, 1, 1)
            GameTooltip:Show()
        end,
        funcOnLeave = function() if GameTooltip then GameTooltip:Hide() end end,
    }
    AddonCompartmentFrame:RegisterAddon(UI.drawer)
end

-- Called once at login. Each way in is built on its own, so one failing does not take the other with it.
function UI.Register()
    if registered then return end
    registered = true
    pcall(EnsureRowWatch)                                         -- if DialogueUI is installed
    local ok, err = pcall(BuildDrawerEntry)
    if not ok then D.Print(L["could not add Delphi to the minimap addon list: %s"]:format(tostring(err))) end
    ok, err = pcall(BuildOptions)
    if not ok then D.Print(L["could not add Delphi to Options: %s"]:format(tostring(err))) end
end
