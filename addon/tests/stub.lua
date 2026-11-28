-- A stand-in for the game, so the addon can be loaded and exercised under plain Lua 5.1.
-- Only what Delphi uses is modelled. Widget methods the stub does not model are accepted and do nothing; whether a
-- method really exists in Forever is checked separately by tools/check_addon_api.py.
local Stub = { chat = {}, timers = {}, registered = {}, hooks = {}, requested = {}, frames = {}, regions = {}, tooltip = {} }

-- Run what the addon hooked onto a game method, as the game would after calling that method.
function Stub.runHooks(object, name)
    for _, hook in ipairs(Stub.hooks) do
        if hook[1] == object and hook[2] == name then hook[3](object) end
    end
end
local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
Stub.SECRET = SECRET

function Stub.reset()
    Stub.player = { faction = "Alliance", raceToken = "Human", classToken = "WARRIOR", level = 1, xp = 0, xpMax = 400, map = 1429, x = 0.5, y = 0.5 }
    Stub.completed, Stub.log, Stub.titles = {}, {}, {}
    Stub.npc = { guid = "Creature-0-4444-0-11-240-0000ABCDEF", name = "Marshal Dughan" }
    Stub.combat, Stub.worldMapID, Stub.logSize, Stub.topPinLevel = false, nil, 20, 2600
    -- The world map: which zones the game can place on it (all, unless listed in noRect; rect overrides one), and its art.
    Stub.noRect, Stub.rect, Stub.noArt, Stub.cursor, Stub.mouseOver = {}, {}, false, { 0, 0 }, nil
    -- Quests: what the game lists as on offer per map, its own quest lines, levels and pay.
    Stub.offers, Stub.lineQuests, Stub.levels, Stub.pays, Stub.asked = {}, {}, {}, {}, {}
    -- Answers to any other question about a quest, by the game call's name (or "side", "map") and quest id.
    Stub.answers, Stub.tooltips, Stub.changed = {}, {}, {}
    Stub.requested, Stub.requestLog, Stub.held = {}, {}, {}
    Stub.skills = {}
    Stub.professionLine, Stub.recipeProfession = {}, {}
    Stub.names = nil
    Stub.optionsOpened = {}
    Stub.spellNames, Stub.itemNames, Stub.itemAsks, Stub.learned, Stub.spellbook, Stub.recipeInfo = {}, {}, {}, {}, {}, true
    Stub.lowLevelHidden, Stub.trackingCalls, Stub.noTracking = true, {}, false    -- the game's "low level quests" setting, off as shipped
    Stub.answering, Stub.unknown = false, {}              -- does the server answer requests for quests, and which quests it does not know
    Stub.gossip, Stub.offerOnScreen, Stub.greeting = {}, 0, {}
    Stub.units, Stub.plates = {}, {}
    Stub.facing, Stub.rotate, Stub.viewRadius, Stub.areas, Stub.noWorld, Stub.continent = 0, false, 200, {}, {}, {}
    Stub.chat, Stub.timers = {}, {}
end

---------------------------------------------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------------------------------------------
local Widget = {}
Widget.__index = function(_, key)
    local method = rawget(Widget, key)
    if method ~= nil then return method end
    if type(key) == "string" and key:match("^%u") then return function() end end
    return nil
end
local function new(kind)
    return setmetatable({ _kind = kind, _shown = true, _scripts = {}, _w = 100, _h = 100 }, Widget)
end
Stub.new = new

function Widget:SetText(text) rawset(self, "_text", text) end
function Widget:GetText() return rawget(self, "_text") end
function Widget:SetScript(name, fn) self._scripts[name] = fn end
function Widget:GetScript(name) return self._scripts[name] end
function Widget:HookScript(name, fn)
    local old = self._scripts[name]
    self._scripts[name] = old and function(...) old(...) fn(...) end or fn
end
function Widget:Show()
    local was = self._shown
    rawset(self, "_shown", true)
    if not was and self._scripts.OnShow then self._scripts.OnShow(self) end
end
function Widget:Hide() rawset(self, "_shown", false) end
function Widget:IsShown() return self._shown end
function Widget:SetSize(w, h) self._w, self._h = w, h end
function Widget:SetWidth(w) self._w = w end
function Widget:GetWidth() return self._w end
function Widget:GetHeight() return self._h end
function Widget:SetPoint(...) rawset(self, "_point", { ... }) end
function Widget:SetChecked(v) rawset(self, "_checked", v and true or false) end
function Widget:GetChecked() return rawget(self, "_checked") or false end
function Widget:SetAlpha(a) rawset(self, "_alpha", a) end
function Widget:SetDesaturated(v) rawset(self, "_desaturated", v) end
function Widget:SetTexture(t) rawset(self, "_texture", t) end
function Widget:SetColorTexture(r, g, b, a) rawset(self, "_color", { r, g, b, a }) end
local function region(kind, parent)
    local r = new(kind)
    r._parent = parent
    Stub.regions[#Stub.regions + 1] = r
    return r
end
function Widget:CreateFontString() return region("FontString", self) end
function Widget:CreateTexture() return region("Texture", self) end
function Widget:CreateLine() return region("Line", self) end
function Widget:SetParent(parent) rawset(self, "_parent", parent) end
function Widget:GetChildren()
    local kids = {}
    for _, frame in ipairs(Stub.frames) do if frame._parent == self then kids[#kids + 1] = frame end end
    return unpack(kids)
end
function Widget:CreateMaskTexture() return region("MaskTexture", self) end
function Widget:AddMaskTexture(mask) rawset(self, "_masks", (rawget(self, "_masks") or 0) + 1) rawset(self, "_mask", mask) end
function Widget:SetMask(file) rawset(self, "_oldMask", file) end       -- the older call; it must not be used on a cropped picture
function Widget:SetAllPoints(other) rawset(self, "_allPoints", other or true) end
function Widget:GetStringWidth() return #tostring(rawget(self, "_text") or "") * 6 end
function Widget:GetEffectiveScale() return 1 end
function Widget:GetLeft() return rawget(self, "_left") or 0 end
function Widget:GetBottom() return rawget(self, "_bottom") end
function Widget:GetStringHeight() return rawget(self, "_stringH") or 12 end
function Widget:StartSizing() rawset(self, "_sizing", true) end
function Widget:SetNormalAtlas(name) rawset(self, "_atlas", name) end
function Widget:GetParent() return rawget(self, "_parent") end
-- On screen: shown, and so is everything it stands in.
function Widget:IsVisible()
    local f = self
    while type(f) == "table" do
        if not f._shown then return false end
        f = rawget(f, "_parent")
    end
    return true
end
function Widget:SetParent(parent) rawset(self, "_parent", parent) end
function Widget:StartMoving() rawset(self, "_moving", true) end
function Widget:StopMovingOrSizing() rawset(self, "_moving", false) rawset(self, "_sizing", false) end
function Widget:GetTop() return rawget(self, "_top") or self._h end
function Widget:IsMouseOver() return Stub.mouseOver == self end
function Widget:SetHeight(h) self._h = h end
function Widget:SetVerticalScroll(v) rawset(self, "_scroll", v) end
function Widget:GetVerticalScroll() return rawget(self, "_scroll") or 0 end
function Widget:SetShown(v) if v then self:Show() else self:Hide() end end
function Widget:SetVertexColor(r, g, b, a) rawset(self, "_vertex", { r, g, b, a }) end
function Widget:SetTexCoord(...) rawset(self, "_coords", { ... }) end
function Widget:SetStartPoint(...) rawset(self, "_start", { ... }) end
function Widget:SetEndPoint(...) rawset(self, "_end", { ... }) end
function Widget:SetVertexOffset(i, x, y)
    local v = rawget(self, "_vertices") or {}
    v[i] = { x, y }
    rawset(self, "_vertices", v)
end
function Widget:RegisterEvent(event)
    Stub.registered[event] = Stub.registered[event] or {}
    Stub.registered[event][self] = true
end
function Widget:GetCanvas()
    if not rawget(self, "_canvas") then
        local canvas = new("Frame")
        canvas._w, canvas._h = 1000, 600
        rawset(self, "_canvas", canvas)
    end
    return self._canvas
end
function Widget:GetMapID() return Stub.worldMapID end
function Widget:SetFrameLevel(level) rawset(self, "_level", level) end
function Widget:GetFrameLevel() return rawget(self, "_level") or 1 end
-- The world map's own answer to "which frame level is on top of every pin".
function Widget:GetPinFrameLevelsManager()
    return { GetValidFrameLevel = function(_, kind) return kind == "PIN_FRAME_LEVEL_TOPMOST" and Stub.topPinLevel or 2000 end }
end
function Widget:AddMessage(text) Stub.chat[#Stub.chat + 1] = text end
function Widget:Click() if self._scripts.OnClick then self._scripts.OnClick(self) end end

function Stub.fire(event, ...)
    for frame in pairs(Stub.registered[event] or {}) do
        local handler = frame._scripts.OnEvent
        if handler then handler(frame, event, ...) end
    end
end

function Stub.flush()
    local guard = 0
    while #Stub.timers > 0 and guard < 500 do
        guard = guard + 1
        Stub.tick = (Stub.tick or 0) + 1                  -- one turn of the game's clock: everything due now runs together
        local batch = Stub.timers
        Stub.timers = {}
        for _, fn in ipairs(batch) do fn() end
    end
end

---------------------------------------------------------------------------------------------------------------
-- Globals
---------------------------------------------------------------------------------------------------------------
-- The game's string.format takes numbered patterns (%1$s, %2$d), which a translation uses to change the word order.
-- Plain Lua 5.1 does not, so the stand-in teaches it.
local plainFormat = string.format
function string.format(pattern, ...)
    if type(pattern) == "string" and pattern:find("%%%d+%$") then
        local args, order = { ... }, {}
        pattern = pattern:gsub("%%(%d+)%$", function(n) order[#order + 1] = tonumber(n) return "%" end)
        local picked = {}
        for i, n in ipairs(order) do picked[i] = args[n] end
        return plainFormat(pattern, unpack(picked, 1, #order))
    end
    return plainFormat(pattern, ...)
end

function Stub.install()
    Stub.reset()
    _G.UIParent, _G.GameTooltip, _G.DEFAULT_CHAT_FRAME = new("Frame"), new("GameTooltip"), new("ScrollingMessageFrame")
    _G.UIParent._w, _G.UIParent._h = 1365, 768
    _G.UISpecialFrames = {}
    -- The game's own announcements (EventRegistry). A callback is called with its owner first, as the game does.
    _G.EventRegistry = { _callbacks = {} }
    function _G.EventRegistry:RegisterCallback(event, fn, owner)
        self._callbacks[event] = self._callbacks[event] or {}
        self._callbacks[event][owner or fn] = fn
    end
    function _G.EventRegistry:TriggerEvent(event, ...)
        for owner, fn in pairs(self._callbacks[event] or {}) do fn(owner, ...) end
    end
    -- What Escape does when nothing else claims it (CloseSpecialWindows): hide every shown window on the list.
    function Stub.escapeSweep()
        local found = false
        for _, name in pairs(_G.UISpecialFrames) do
            local frame = _G[name]
            if frame and frame:IsShown() then frame:Hide() found = true end
        end
        return found
    end
    -- The game's Options closing: they announce it, then press Escape on the player's behalf (ToggleGameMenu).
    function Stub.closeOptions()
        _G.EventRegistry:TriggerEvent("SettingsPanel.OnHide")
        return Stub.escapeSweep()
    end
    -- The tooltip keeps its lines so tests can read what was shown.
    function _G.GameTooltip:SetOwner() Stub.tooltip = {} end
    function _G.GameTooltip:SetText(text) Stub.tooltip[#Stub.tooltip + 1] = tostring(text) end
    function _G.GameTooltip:AddLine(text) Stub.tooltip[#Stub.tooltip + 1] = tostring(text) end
    function _G.GameTooltip:AddDoubleLine(left, right) Stub.tooltip[#Stub.tooltip + 1] = tostring(left) .. " | " .. tostring(right) end
    function _G.GetCursorPosition() return Stub.cursor[1], Stub.cursor[2] end
    function _G.GetQuestLogRewardXP(id) return Stub.pays[id] or 0 end
    function _G.HaveQuestData(id) return Stub.held[id] == true end      -- does the client already hold this quest's data?
    _G.C_QuestLine = {
        RequestQuestLinesForMap = function(map) Stub.asked[#Stub.asked + 1] = map end,
        GetAvailableQuestLines = function(map) return Stub.offers[map] or {} end,
        GetQuestLineQuests = function(line) return Stub.lineQuests[line] or {} end,
        GetQuestLineInfo = function() return nil end,
    }
    _G.WorldMapFrame = new("Frame")
    _G.WorldMapFrame._shown = false
    _G.SlashCmdList = {}
    _G.DelphiDB = nil
    -- The minimap's addon list and the game's Options, as far as an addon registers with them.
    _G.AddonCompartmentFrame = new("Frame")
    _G.AddonCompartmentFrame.registeredAddons = {}
    function _G.AddonCompartmentFrame:RegisterAddon(entry) table.insert(self.registeredAddons, entry) end
    Stub.categories = {}
    _G.Settings = {
        RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name, ID = 4242, GetID = function(self) return self.ID end } end,
        OpenToCategory = function(id) Stub.optionsOpened[#Stub.optionsOpened + 1] = id end,
        RegisterAddOnCategory = function(category) Stub.categories[#Stub.categories + 1] = category end,
    }

    function _G.CreateFrame(kind, name, parent, template)
        local w = new(kind)
        w._template, w._parent = template, parent
        Stub.frames[#Stub.frames + 1] = w
        if template == "UICheckButtonTemplate" then w.Text = new("FontString") end
        if name then _G[name] = w end
        return w
    end
    function _G.issecretvalue(v) return v == SECRET end
    function _G.canaccessvalue(v) return v ~= SECRET end
    function _G.hooksecurefunc(object, name, fn) Stub.hooks[#Stub.hooks + 1] = { object, name, fn } end
    function _G.InCombatLockdown() return Stub.combat end
    function _G.GetBuildInfo() return "1.60.1", "71139", "Nov 26 2026", 16001 end
    function _G.OpenWorldMap(map) Stub.worldMapID = map _G.WorldMapFrame:Show() end
    _G.time = os.time
    function _G.strsplit(sep, text)
        local parts = {}
        for piece in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do parts[#parts + 1] = piece end
        return unpack(parts)
    end

    function _G.UnitFactionGroup() return Stub.player.faction, Stub.player.faction end
    -- A name in the player's language, then the token that is the same in every language. Stub.names stands for a
    -- client in another language; without it the names are the English ones.
    local ENGLISH = { Scourge = "Undead", NightElf = "Night Elf" }
    local function named(token)
        if type(token) ~= "string" then return token end
        if Stub.names and Stub.names[token] then return Stub.names[token] end
        if token == token:upper() then return token:sub(1, 1) .. token:sub(2):lower() end
        return ENGLISH[token] or token
    end
    function _G.UnitRace() return named(Stub.player.raceToken), Stub.player.raceToken, 1 end
    function _G.UnitClass() return named(Stub.player.classToken), Stub.player.classToken, 1 end
    function _G.UnitLevel() return Stub.player.level end
    function _G.UnitXP() return Stub.player.xp end
    function _G.UnitXPMax() return Stub.player.xpMax end
    function _G.UnitGUID(unit)
        if unit == "npc" then return Stub.npc.guid end
        if Stub.units[unit] ~= nil then return Stub.units[unit] end        -- a creature whose nameplate is on screen
        return Stub.player.guid or "Player-1-00000001"      -- a test sets guid to be another character
    end
    _G.C_NamePlate = { GetNamePlateForUnit = function(unit) return Stub.plates[unit] end }
    function _G.UnitName(unit) if unit == "npc" then return Stub.npc.name end return "Tester" end

    _G.C_Timer = { After = function(_, fn) Stub.timers[#Stub.timers + 1] = fn end }
    _G.C_QuestLog = {
        IsQuestFlaggedCompleted = function(id) return Stub.completed[id] == true end,
        GetAllCompletedQuestIDs = function()
            local list = {}
            for id in pairs(Stub.completed) do list[#list + 1] = id end
            table.sort(list)
            return list
        end,
        IsOnQuest = function(id)
            for _, q in ipairs(Stub.log) do if q == id then return true end end
            return false
        end,
        GetMaxNumQuestsCanAccept = function() return Stub.logSize end,
        GetTitleForQuestID = function(id) return Stub.titles[id] end,
        -- A request to the server. Each is logged with the clock turn it was made on, so tests can check the pacing.
        RequestLoadQuestByID = function(id)
            Stub.requested[id] = true
            Stub.requestLog[#Stub.requestLog + 1] = { id = id, tick = Stub.tick or 0, combat = Stub.combat }
            -- If the test says the server is answering, its answer arrives a moment later, as in the game.
            if Stub.answering then
                Stub.timers[#Stub.timers + 1] = function() Stub.fire("QUEST_DATA_LOAD_RESULT", id, Stub.unknown[id] ~= true) end
            end
        end,
        GetNumQuestLogEntries = function() return #Stub.log, #Stub.log end,
        GetInfo = function(i) return Stub.log[i] and { questID = Stub.log[i], isHeader = false, title = Stub.titles[Stub.log[i]] } or nil end,
        GetQuestDifficultyLevel = function(id) return Stub.levels[id] end,
    }
    -- Any other quest-log question gets an empty answer unless a test says otherwise; the ones that would change
    -- something in the game are counted, so a test can prove none was called.
    Stub.changed = {}
    local CHANGES = { AddQuestWatch = true, RemoveQuestWatch = true, SetSelectedQuest = true, AbandonQuest = true, SetAbandonQuest = true, AddWorldQuestWatch = true,
        RemoveWorldQuestWatch = true, SetMapForQuestPOIs = true, SortQuestWatches = true }
    setmetatable(_G.C_QuestLog, { __index = function(_, name)
        if CHANGES[name] then return function() Stub.changed[#Stub.changed + 1] = name end end
        return function(id) return Stub.answers[name] and Stub.answers[name][id] end
    end })
    local function namespace()
        return setmetatable({}, { __index = function(_, name) return function(id) return Stub.answers[name] and Stub.answers[name][id] end end })
    end
    _G.C_TaskQuest, _G.C_QuestInfoSystem, _G.C_PlayerInfo, _G.C_Minimap = namespace(), namespace(), namespace(), namespace()
    -- What the creature the player is talking to offers, and the quest whose offer is on screen.
    _G.C_GossipInfo = { GetAvailableQuests = function() return Stub.gossip end, GetActiveQuests = function() return {} end }
    function _G.GetQuestID() return Stub.offerOnScreen end
    -- The minimap, and the world as the stand-in has it: every map is a square 1,000 yards on a side, map N's north-west
    -- corner N x 10,000 yards west of the origin, all on one continent unless a test says otherwise.
    _G.Minimap = new("Frame")
    _G.Minimap._w, _G.Minimap._h = 140, 140
    _G.UNKNOWNOBJECT, _G.UNKNOWN, _G.RETRIEVING_DATA = "Unknown", "Unknown", "Retrieving data"
    function _G.CreateVector2D(x, y) return { x = x, y = y, GetXY = function(self) return self.x, self.y end } end
    function _G.GetPlayerFacing() return Stub.facing end
    function _G.GetCVar(name) if name == "rotateMinimap" then return Stub.rotate and "1" or "0" end end
    _G.C_Minimap.GetViewRadius = function() return Stub.viewRadius end
    -- Recipes: names by spell or item, and what the character knows.
    _G.C_Spell = { GetSpellName = function(id) return Stub.spellNames[id] end }
    -- Reading a name the client holds costs nothing; asking the game to load an item is a request, and is counted.
    _G.C_Item = { GetItemNameByID = function(id) return Stub.itemNames[id] end,
        RequestLoadItemDataByID = function(id) Stub.itemAsks[#Stub.itemAsks + 1] = id end }
    _G.C_TradeSkillUI = {
        GetRecipeInfo = function(id) if Stub.recipeInfo then return { learned = Stub.learned[id] == true } end end,
        -- Which skill line a profession is, and which profession a recipe belongs to. Empty unless a test fills them in.
        GetProfessionSkillLineID = function(which) return Stub.professionLine[which] or 0 end,
        GetProfessionInfoByRecipeID = function(id) return Stub.recipeProfession[id] or { professionID = 0 } end,
    }
    _G.C_SpellBook = { IsSpellKnown = function(id) return Stub.spellbook[id] == true end }
    -- The character's skill list, as the game gives it: headings and lines.
    _G.C_SkillInfo = {
        GetNumSkillLines = function() return #Stub.skills end,
        GetSkillLineInfo = function(index) return Stub.skills[index] end,
    }
    -- The game's tracking filters: the second of three is "low level quests".
    _G.Enum = { MinimapTrackingFilter = { TrivialQuests = 1024 },
        Profession = { FirstAid = 0, Blacksmithing = 1, Leatherworking = 2, Alchemy = 3, Herbalism = 4, Cooking = 5, Mining = 6, Tailoring = 7,
            Engineering = 8, Enchanting = 9, Fishing = 10, Skinning = 11 } }
    _G.GetLocale = function() return Stub.locale or "enUS" end
    _G.C_Minimap.GetNumTrackingTypes = function() return Stub.noTracking and 0 or 3 end
    _G.C_Minimap.GetTrackingFilter = function(index) return { filterID = ({ 1, 1024, 4 })[index] } end
    _G.C_Minimap.IsFilteredOut = function(filter) return filter == 1024 and Stub.lowLevelHidden end
    _G.C_Minimap.SetTracking = function(index, on)
        Stub.trackingCalls[#Stub.trackingCalls + 1] = { index, on }
        if index == 2 then Stub.lowLevelHidden = not on end
    end
    _G.C_MapExplorationInfo = { GetExploredAreaIDsAtPosition = function(map) return Stub.areas[map] end }
    -- A quest giver that opens onto a list of quests: how many, and for each (trivial, frequency, repeatable, legendary, quest id).
    function _G.GetNumAvailableQuests() return #Stub.greeting end
    function _G.GetAvailableQuestInfo(i) return true, 0, false, false, Stub.greeting[i] end
    _G.C_TooltipInfo = { GetHyperlink = function(link) return Stub.tooltips[link] end, GetItemByID = function(id) return Stub.tooltips["item:" .. id] end }
    function _G.GetQuestFactionGroup(id) return Stub.answers.side and Stub.answers.side[id] end
    function _G.GetQuestUiMapID(id) return Stub.answers.map and Stub.answers.map[id] or 0 end
    function _G.GetQuestLogRewardMoney() return 0 end
    function _G.GetNumQuestLogRewards() return 0 end
    function _G.GetNumQuestLogChoices() return 0 end
    function _G.GetQuestLink(id) return "|cffffff00|Hquest:" .. id .. "|h[Quest " .. id .. "]|h|r" end
    -- IsQuestSequenced is left out on purpose: a call the stub does not have stands for one this game does not have.

    _G.C_Map = {
        GetBestMapForUnit = function() return Stub.player.map end,
        GetPlayerMapPosition = function()
            local x, y = Stub.player.x, Stub.player.y
            return { GetXY = function() return x, y end }
        end,
        -- 946 cosmic > 947 the world > 1414 and 1415 the continents > every other map, a zone.
        GetMapInfo = function(id)
            local kind, parent = 3, 1415
            if id == 946 then kind, parent = 0, 0 elseif id == 947 then kind, parent = 1, 946 elseif id == 1414 or id == 1415 then kind, parent = 2, 947 end
            return { mapID = id, name = "Map " .. id, mapType = kind, parentMapID = parent }
        end,
        GetFallbackWorldMapID = function() return 947 end,
        GetWorldPosFromMapPos = function(map, v)
            if type(map) ~= "number" or Stub.noWorld[map] then return nil end
            return Stub.continent[map] or 1, _G.CreateVector2D(-v.y * 1000, map * 10000 - v.x * 1000)       -- yards north, yards west
        end,
        GetAreaInfo = function(id) return "Area " .. id end,
        GetMapRectOnMap = function(id, top)
            if (top ~= 947 and top ~= 1414 and top ~= 1415) or Stub.noRect[id] then return nil end
            if Stub.rect[id] then return unpack(Stub.rect[id]) end
            local x, y = ((id * 37) % 80) / 100, ((id * 53) % 80) / 100
            return x, x + 0.1, y, y + 0.1
        end,
        GetMapArtLayers = function(id)
            if id ~= 947 or Stub.noArt then return nil end
            return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256, minScale = 1, maxScale = 1, additionalZoomSteps = 0 } }
        end,
        GetMapArtLayerTextures = function(id)
            if id ~= 947 or Stub.noArt then return nil end
            local files = {}
            for i = 1, 12 do files[i] = 1000 + i end
            return files
        end,
        OpenWorldMap = function(map) Stub.worldMapID = map _G.WorldMapFrame:Show() end,
    }
end

-- Load the addon the way the game does: every file listed in the .toc, each given the addon name and one shared table.
function Stub.load(dir)
    local ns = {}
    for line in io.lines(dir .. "/Delphi.toc") do
        line = line:gsub("%s+$", "")
        if line ~= "" and line:sub(1, 2) ~= "##" then
            local chunk = assert(loadfile(dir .. "/" .. line))
            chunk("Delphi", ns)
        end
    end
    return ns
end

return Stub
