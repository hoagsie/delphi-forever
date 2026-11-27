-- Delphi: the map of where the road takes you. The art is the game's own world map, asked for tile by tile; a zone's
-- place on it is asked of the game too (C_Map.GetMapRectOnMap), so nothing here depends on positions in our data.
-- On it: a circle per zone (larger: more quests; fainter: further off), a line through the stops in order, numbers on
-- the next five, and the marked quest's pick-up spot.
local _, D = ...
local L = D.L
local UI = D.UI

local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local MAX_LINES, MAX_LABELS = 20, 12
local m
local worldMap
local rects = {}

-- The map that shows the whole world: found by climbing from a zone we know to the first map the game calls a world.
function D.WorldMap()
    if worldMap ~= nil then return worldMap or nil end
    local found
    if C_Map then
        local World = 1                                           -- the game's map kinds: 0 cosmic, 1 world, 2 continent, 3 zone
        local id
        for map in pairs(D.data.maps) do if not id or map < id then id = map end end
        local guard = 0
        while type(id) == "number" and id > 0 and guard < 8 do
            guard = guard + 1
            local info = D.call(C_Map.GetMapInfo, id)
            if type(info) ~= "table" then break end
            if D.plain(info.mapType) == World then found = id break end
            id = D.plain(info.parentMapID)
        end
        if not found then found = D.call(C_Map.GetFallbackWorldMapID) end
    end
    worldMap = type(found) == "number" and found or false
    return worldMap or nil
end

-- Where a map sits on the world map, as shares of its width and height: { left, right, top, bottom }.
function D.MapRect(map)
    local r = rects[map]
    if r == nil then
        r = false
        local world = D.WorldMap()
        if world and type(map) == "number" and map > 0 then
            if map == world then
                r = { 0, 1, 0, 1 }
            else
                local minX, maxX, minY, maxY = D.call(C_Map.GetMapRectOnMap, map, world)
                if type(minX) == "number" and type(maxX) == "number" and type(minY) == "number" and type(maxY) == "number" and maxX >= minX and maxY >= minY then
                    r = { minX, maxX, minY, maxY }
                end
            end
        end
        rects[map] = r
    end
    return r or nil
end

-- Forget where zones sit, so they are asked of the game again.
function D.ForgetMaps()
    rects, worldMap = {}, nil
end

-- A point on a zone map (shares of its width and height; the middle if not given) as a point on Delphi's map.
local function At(map, px, py)
    local r = D.MapRect(map)
    if not r or not m.artW then return nil end
    return (r[1] + (px or 0.5) * (r[2] - r[1])) * m.artW, (r[3] + (py or 0.5) * (r[4] - r[3])) * m.artH
end

-- Lay the game's world-map tiles into the frame. Tried again on the next draw if the game is not ready.
local function LoadArt()
    if m.loaded then return true end
    local world = D.WorldMap()
    local layers = world and D.call(C_Map.GetMapArtLayers, world)
    local layer = type(layers) == "table" and layers[1]
    local textures = layer and D.call(C_Map.GetMapArtLayerTextures, world, 1)
    local check = { world = world, layers = type(layers) == "table" and #layers or nil, tiles = type(textures) == "table" and #textures or nil }
    m.check = check
    if type(layer) ~= "table" or type(textures) ~= "table" then return false end
    local lw, lh, tw, th = D.plain(layer.layerWidth), D.plain(layer.layerHeight), D.plain(layer.tileWidth), D.plain(layer.tileHeight)
    check.layerWidth, check.layerHeight, check.tileWidth, check.tileHeight = lw, lh, tw, th
    if not (type(lw) == "number" and type(lh) == "number" and type(tw) == "number" and type(th) == "number" and lw > 0 and lh > 0 and tw > 0 and th > 0) then return false end
    local scale = math.min(m.w / lw, m.h / lh)
    m.artW, m.artH = lw * scale, lh * scale
    m.art:SetSize(m.artW, m.artH)
    m.over:SetSize(m.artW, m.artH)
    local cols, tileRows = math.ceil(lw / tw), math.ceil(lh / th)
    for row = 1, tileRows do
        for col = 1, cols do
            local file = textures[(row - 1) * cols + col]
            if file then
                local tile = m.art:CreateTexture(nil, "BACKGROUND")
                tile:SetSize(tw * scale, th * scale)
                tile:SetPoint("TOPLEFT", m.art, "TOPLEFT", (col - 1) * tw * scale, -(row - 1) * th * scale)
                tile:SetTexture(file)
                -- In the map's own colours, a little dimmed. It used to be grey, which was hard to make out. What
                -- keeps the circles and the route readable on top of colour is their dark edge, not a washed-out map.
                tile:SetDesaturated(false)
                tile:SetVertexColor(0.84, 0.84, 0.84)
                m.tiles[#m.tiles + 1] = tile
            end
        end
    end
    -- How many of the zones in our data the game can place on this map: saved for reading back.
    local placed, unplaced = 0, {}
    for map in pairs(D.data.maps) do
        if D.MapRect(map) then placed = placed + 1 else unplaced[#unplaced + 1] = map end
    end
    table.sort(unplaced)
    check.zonesPlaced, check.zonesNotPlaced = placed, unplaced
    m.loaded = true
    m.none:Hide()
    return true
end

local function Acquire(pool, index, make)
    local item = pool[index]
    if not item then
        item = make()
        pool[index] = item
    end
    return item
end

local function HideFrom(pool, index)
    for i = index, #pool do pool[i]:Hide() end
end

-- Rings round the first stop and whatever the pointer is over. Kept apart from the rest so pointing redraws only these.
local function DrawRings()
    local n = 0
    for _, circle in ipairs(m.circles) do
        if circle.stop == 1 or (m.hover and m.hover[circle.map]) then
            n = n + 1
            local ring = Acquire(m.rings, n, function()
                local ring = {}
                ring.edge = m.over:CreateTexture(nil, "OVERLAY", nil, 1)
                ring.edge:SetTexture(CIRCLE)
                ring.fill = m.over:CreateTexture(nil, "OVERLAY", nil, 2)
                ring.fill:SetTexture(CIRCLE)
                function ring:Hide() self.edge:Hide() self.fill:Hide() end
                return ring
            end)
            ring.edge:SetSize(circle.r * 2 + 5, circle.r * 2 + 5)
            ring.edge:SetPoint("CENTER", m.over, "TOPLEFT", circle.x, -circle.y)
            ring.edge:SetVertexColor(1, 1, 1, 0.95)
            ring.edge:Show()
            ring.fill:SetSize(circle.r * 2, circle.r * 2)
            ring.fill:SetPoint("CENTER", m.over, "TOPLEFT", circle.x, -circle.y)
            ring.fill:SetVertexColor(m.tone[1], m.tone[2], m.tone[3], 1)
            ring.fill:Show()
        end
    end
    HideFrom(m.rings, n + 1)
end

-- What is under the pointer: every circle it is inside, nearest first, in one tooltip.
local function Hover(_, elapsed)
    m.wait = (m.wait or 0) + (elapsed or 0)
    if m.wait < 0.05 then return end
    m.wait = 0
    local hits = {}
    if m.circles and m:IsMouseOver() then
        local cx, cy = GetCursorPosition()
        local scale, left, top = m.over:GetEffectiveScale(), m.over:GetLeft(), m.over:GetTop()
        if cx and cy and scale and scale > 0 and left and top then
            local x, y = cx / scale - left, top - cy / scale
            for _, circle in ipairs(m.circles) do
                local d = math.sqrt((circle.x - x) ^ 2 + (circle.y - y) ^ 2)
                if d <= circle.r + 2 then hits[#hits + 1] = { d = d, circle = circle } end
            end
            table.sort(hits, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.circle.map < b.circle.map end)
        end
    end
    local ids = {}
    for i, hit in ipairs(hits) do ids[i] = hit.circle.map end
    local key = table.concat(ids, ",")
    if key == (m.hoverKey or "") then return end
    m.hoverKey = key
    m.hover = {}
    for _, id in ipairs(ids) do m.hover[id] = true end
    DrawRings()
    if #hits == 0 then
        if m.tip then GameTooltip:Hide() m.tip = false end
        return
    end
    GameTooltip:SetOwner(m, "ANCHOR_CURSOR")
    for i, hit in ipairs(hits) do
        local z = hit.circle.zone
        if i > 1 then GameTooltip:AddLine(" ") end
        GameTooltip:AddDoubleLine(z.name or L["Map %d"]:format(z.map), (z.n == 1 and L["%d quest"] or L["%d quests"]):format(z.n), UI.BRASS[1], UI.BRASS[2], UI.BRASS[3], 1, 1, 1)
        local lo, hi = z.lv[1], z.lv[#z.lv]
        local when = lo == hi and L["at level %d"]:format(lo) or L["levels %d-%d"]:format(lo, hi)
        GameTooltip:AddLine((hit.circle.stop and (L["Stop %d"]:format(hit.circle.stop) .. "  -  ") or "") .. when, 0.7, 0.7, 0.7)
        for _, hit2 in ipairs(z.hitList) do
            local color = hit2.color or { 1, 1, 1 }
            GameTooltip:AddDoubleLine("  " .. L[hit2.label], hit2.n, color[1], color[2], color[3], 1, 1, 1)
        end
        for _, kind in ipairs(z.kindList) do
            GameTooltip:AddDoubleLine("  " .. D.LabelShown(kind.label), kind.n, UI.BRASS[1], UI.BRASS[2], UI.BRASS[3], 1, 1, 1)
        end
    end
    GameTooltip:Show()
    m.tip = true
end

function UI.BuildMap(parent, x, y, w, h)
    m = CreateFrame("Frame", nil, parent)
    m.w, m.h = w, h
    m:SetSize(w, h)
    m:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    local back = m:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.03, 0.04, 0.05, 1)
    m.art = CreateFrame("Frame", nil, m)
    m.art:SetPoint("CENTER", m, "CENTER", 0, 0)
    m.art:SetSize(w, h)
    m.art:SetClipsChildren(true)                                  -- the last row and column of tiles run past the picture
    m.over = CreateFrame("Frame", nil, m)
    m.over:SetPoint("CENTER", m, "CENTER", 0, 0)
    m.over:SetSize(w, h)
    m.none = m:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    m.none:SetPoint("CENTER", m, "CENTER", 0, 0)
    m.none:SetText(L["The game has not handed over its world map yet."])
    m.tiles, m.lines, m.discs, m.rings, m.labels, m.circles = {}, {}, {}, {}, {}, {}
    m.mark = CreateFrame("Frame", nil, m.over)
    m.mark:SetSize(20, 20)
    UI.Medallion(m.mark)
    UI.Clearable(m.mark)
    m.mark:Hide()
    m.markBack = m.over:CreateTexture(nil, "OVERLAY", nil, 5)
    m.markBack:SetColorTexture(0.05, 0.06, 0.07, 0.92)
    m.markBack:Hide()
    m.markText = m.over:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    m.markText:Hide()
    m:SetScript("OnUpdate", Hover)
    m:SetScript("OnHide", function()
        if m.tip then GameTooltip:Hide() m.tip = false end
        m.hoverKey, m.hover = "", nil
    end)
    UI.mapFrame = m
    return m
end

-- Draw the journey. Returns the line to show under the map (quests with no place, or what the mark could not show).
function UI.DrawMap(view, c, marked)
    if not m then return nil end
    local ready = LoadArt()
    D.db.mapcheck = m.check                                       -- what the game handed over, saved for reading back
    if not ready then
        m.none:Show()
        return nil
    end
    local picks = D.ActivePicks()

    -- Where the quests ahead are, zone by zone: how many, at what levels, and which picks brought them.
    local zones, list, unplaced = {}, {}, 0
    for _, q in ipairs(view.used) do
        if q.map and q.map ~= 0 and D.MapRect(q.map) then
            local z = zones[q.map]
            if not z then
                z = { map = q.map, n = 0, lv = {}, hits = {}, kinds = {} }
                zones[q.map] = z
                list[#list + 1] = z
            end
            z.n = z.n + 1
            z.lv[#z.lv + 1] = q.at
            if q.kind then z.kinds[q.kind] = (z.kinds[q.kind] or 0) + 1 end
            if q.keys then
                for index, pick in ipairs(picks) do
                    for i = 1, #q.keys do
                        if pick[2][q.keys[i]] then z.hits[index] = (z.hits[index] or 0) + 1 break end
                    end
                end
            end
        else
            unplaced = unplaced + 1
        end
    end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.map < b.map end)
    for _, z in ipairs(list) do
        table.sort(z.lv)
        z.name = D.MapName(z.map)
        z.mid = z.lv[math.floor(#z.lv / 2) + 1]
        z.r = math.min(19, 3 + math.sqrt(z.n) * 1.7)
        z.x, z.y = At(z.map)
        z.hitList, z.kindList = {}, {}
        for index, n in pairs(z.hits) do z.hitList[#z.hitList + 1] = { label = picks[index][1], n = n, color = picks[index][3] } end
        table.sort(z.hitList, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.label < b.label end)
        for kind, n in pairs(z.kinds) do z.kindList[#z.kindList + 1] = { label = kind, n = n } end
        table.sort(z.kindList, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.label < b.label end)
    end

    -- The stops in the order the road takes them, and a number for each of the next five.
    local stops, order, ordered = {}, {}, 0
    for _, leg in ipairs(view.legs) do
        local z = zones[leg.map]
        if z and stops[#stops] ~= z then
            stops[#stops + 1] = z
            if not order[z.map] and ordered < 5 then
                ordered = ordered + 1
                order[z.map] = ordered
            end
        end
    end
    local tone = view.complete and UI.SIDE_COLOR[c.side] or UI.BRASS
    m.tone = tone

    local nLines = 0
    for i = 2, math.min(#stops, MAX_LINES + 1) do
        nLines = nLines + 1
        -- A light line on a slightly wider dark one, so it shows on any colour of ground.
        local line = Acquire(m.lines, nLines, function()
            local line = { back = m.over:CreateLine(nil, "ARTWORK", nil, -1), front = m.over:CreateLine(nil, "ARTWORK", nil, 0) }
            function line:Hide() self.back:Hide() self.front:Hide() end
            function line:IsShown() return self.front:IsShown() end
            return line
        end)
        local fade = math.max(0.12, 1 - (i - 1) / math.min(#stops, 14))                              -- fainter the further ahead
        for _, part in ipairs({ line.back, line.front }) do
            part:SetStartPoint("TOPLEFT", m.over, stops[i - 1].x, -stops[i - 1].y)
            part:SetEndPoint("TOPLEFT", m.over, stops[i].x, -stops[i].y)
            part:Show()
        end
        line.back:SetThickness(3.5)
        line.back:SetColorTexture(0.02, 0.02, 0.03, 0.75 * fade)
        line.front:SetThickness(1.5)
        line.front:SetColorTexture(1, 1, 1, 0.85 * fade)
    end
    HideFrom(m.lines, nLines + 1)

    local span = math.max(1, 60 - c.level)
    m.circles = {}
    for i, z in ipairs(list) do
        -- Each circle is two discs: a dark one, a little larger, and the coloured one on top. Every dark disc is drawn
        -- below every coloured one, so where circles overlap the dark shows only round the outside of the group: one
        -- outline for the cluster, not a tangle of rings. For that to work the coloured disc is solid; how soon a zone
        -- comes is told by how bright it is, not by how see-through.
        local disc = Acquire(m.discs, i, function()
            local disc = { edge = m.over:CreateTexture(nil, "ARTWORK", nil, 1), fill = m.over:CreateTexture(nil, "ARTWORK", nil, 2) }
            disc.edge:SetTexture(CIRCLE)
            disc.fill:SetTexture(CIRCLE)
            function disc:Hide() self.edge:Hide() self.fill:Hide() end
            return disc
        end)
        local soon = 1 - math.min(1, math.max(0, (z.mid - c.level) / span))                         -- 1 now, 0 at level 60
        local lift, shade = 0.28 * soon, 0.58 + 0.42 * soon                                         -- towards white, and how bright
        disc.edge:SetSize(z.r * 2 + 4.5, z.r * 2 + 4.5)
        disc.edge:ClearAllPoints()
        disc.edge:SetPoint("CENTER", m.over, "TOPLEFT", z.x, -z.y)
        disc.edge:SetVertexColor(0.02, 0.02, 0.03, 0.95)
        disc.edge:Show()
        disc.fill:SetSize(z.r * 2, z.r * 2)
        disc.fill:ClearAllPoints()
        disc.fill:SetPoint("CENTER", m.over, "TOPLEFT", z.x, -z.y)
        disc.fill:SetVertexColor((tone[1] + (1 - tone[1]) * lift) * shade, (tone[2] + (1 - tone[2]) * lift) * shade, (tone[3] + (1 - tone[3]) * lift) * shade, 1)
        disc.fill:Show()
        m.circles[i] = { x = z.x, y = z.y, r = z.r, map = z.map, zone = z, stop = order[z.map] }
    end
    HideFrom(m.discs, #list + 1)
    DrawRings()

    -- Name the next stops with their number, then the busiest zones, skipping any name that would sit on another.
    local named, taken, nLabels = {}, {}, 0
    for _, z in ipairs(stops) do
        if order[z.map] and not named[z.map] then named[z.map] = true named[#named + 1] = z end
    end
    for _, z in ipairs(list) do
        if not named[z.map] then named[z.map] = true named[#named + 1] = z end
    end
    for _, z in ipairs(named) do
        if nLabels >= MAX_LABELS then break end
        local n = order[z.map]
        local label = Acquire(m.labels, nLabels + 1, function()
            local label = m.over:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            label:SetShadowColor(0, 0, 0, 1)                      -- a hard shadow: the names sit on a coloured map now
            label:SetShadowOffset(1, -1)
            return label
        end)
        label:SetText((n and (n .. "  ") or "") .. (z.name or ""))
        local w = label:GetStringWidth() or 0
        -- Try beside the circle (right, then left), then above and below it. Take the first place that is on the picture and
        -- sits on no other name. A numbered stop is always named; if every place is taken it gets the first that is on the picture.
        local places = { { z.x + z.r + 5, z.y }, { z.x - z.r - 5 - w, z.y }, { z.x - w / 2, z.y - z.r - 9 }, { z.x - w / 2, z.y + z.r + 9 } }
        local lx, ly, box, fallback
        for _, place in ipairs(places) do
            local px, py = place[1], place[2]
            if px >= 2 and px + w <= m.artW - 2 and py >= 8 and py <= m.artH - 8 then
                local try = { px - 2, py - 8, px + w + 2, py + 8 }
                fallback = fallback or { px, py, try }
                local clash = false
                for _, t in ipairs(taken) do
                    if try[1] < t[3] and try[3] > t[1] and try[2] < t[4] and try[4] > t[2] then clash = true end
                end
                if not clash then lx, ly, box = px, py, try break end
            end
        end
        if not lx and n then
            fallback = fallback or { places[1][1], places[1][2], { places[1][1] - 2, places[1][2] - 8, places[1][1] + w + 2, places[1][2] + 8 } }
            lx, ly, box = fallback[1], fallback[2], fallback[3]
        end
        if lx then
            nLabels = nLabels + 1
            taken[#taken + 1] = box
            label.box, label.numbered = box, n ~= nil
            label:ClearAllPoints()
            label:SetPoint("LEFT", m.over, "TOPLEFT", lx, -ly)
            if n then label:SetTextColor(1, 1, 1) else label:SetTextColor(0.90, 0.88, 0.82) end
            label:Show()
        else
            label:Hide()
        end
    end
    HideFrom(m.labels, nLabels + 1)

    -- The marked quest's pick-up spot: where its giver stands if that is on record, else the middle of its zone.
    local note = unplaced > 0 and (unplaced == 1 and L["%d quest not placed on the map yet"] or L["%d quests not placed on the map yet"]):format(unplaced) or nil
    m.mark:Hide()
    m.markBack:Hide()
    m.markText:Hide()
    if marked then
        -- A mark that is not a quest (a recipe's seller, a trainer) brings its own name. (Seen in game, 2026-11-27: a
        -- recipe's mark read "Quest recipe:" and a number.)
        local title, x, y = marked.title or D.QuestTitle(marked.id), nil, nil
        local exact = false
        if marked.pos then
            x, y = At(marked.pos[1], marked.pos[2], marked.pos[3])
            exact = x ~= nil
        end
        if not x and marked.map and marked.map ~= 0 then x, y = At(marked.map) end
        if x then
            m.mark:ClearAllPoints()
            m.mark:SetPoint("CENTER", m.over, "TOPLEFT", x, -y)
            m.mark:SetAlpha(exact and 1 or 0.6)
            m.mark:Show()
            m.markText:SetText(title .. (exact and "" or ("  -  " .. L["somewhere in %s"]:format(D.MapName(marked.map) or L["this zone"]))))
            local w = m.markText:GetStringWidth() or 0
            local lx = (x + 16 + w < m.artW - 4) and (x + 16) or (x - 16 - w)
            m.markText:ClearAllPoints()
            m.markText:SetPoint("LEFT", m.over, "TOPLEFT", lx, -y)
            m.markText:Show()
            m.markBack:ClearAllPoints()
            m.markBack:SetPoint("TOPLEFT", m.over, "TOPLEFT", lx - 4, -y + 9)
            m.markBack:SetSize(w + 8, 18)
            m.markBack:Show()
            m.markAt = { x = x, y = y, exact = exact }
            if not exact then note = L["Pick-up spot not on record; marked in its zone"] end
        else
            m.markAt = nil
            note = L["No place on record for %s"]:format(title)
        end
    else
        m.markAt = nil
    end
    return note
end
