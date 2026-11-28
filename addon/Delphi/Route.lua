-- Delphi: the route. Which quests are on the journey for this character and these picks, and in what order they would be done.
-- This is the same procedure as the mockup's: lowest-level quests in an area first, each paying what the game pays at the
-- level you would hand it in.
local _, D = ...
local L = D.L

local function hasAny(list, want)
    if not list then return false end
    for i = 1, #list do if want[list[i]] then return true end end
    return false
end

-- Stories a reader split out of one chain still hang together in the game: handing in the last quest of one offers the
-- first of the next. Each part knows the keys of the other parts (jk). With "follow joined stories" on, a part comes
-- along when any other part matches the picks; off, each part stands on its own keys.
local function following() return D.db ~= nil and D.db.followJoined == true end
local function matches(own, joined, want)
    return hasAny(own, want) or (joined ~= nil and following() and hasAny(joined, want))
end
local function withJoined(own, joined)
    if not joined or not following() then return own end
    local all = {}
    for i = 1, #(own or all) do all[#all + 1] = own[i] end
    for i = 1, #joined do all[#all + 1] = joined[i] end
    return all
end

-- A quest of a profession the character has: the profession's own quests (rp), and quests that hand out one of its
-- recipes or teach one of its skills (rr). A recipe that comes from a quest belongs on the journey.
-- Repeatable hand-ins are left out.
-- A label on a journey step, as the player should read it. Inside the addon a label is the data's English word, so that
-- nothing depends on the language; on screen a quest's kind is translated, and a profession goes by the game's own name.
local KIND_SHOWN = { Class = L["Class"], Mount = L["Mount"], Camping = L["Camping"] }
function D.LabelShown(label)
    if type(label) ~= "string" then return label end
    if KIND_SHOWN[label] then return KIND_SHOWN[label] end
    local skill = D.Skills()[label]
    return skill and skill.shown or label
end

local function professionOf(q, trained)
    local name = q.rp or q.rr
    if name and trained[name] and not q.ro then return name end
    return nil
end
local function anyTrained(list, trained)
    if not list then return false end
    for i = 1, #list do if trained[list[i]] then return true end end
    return false
end

-- "Replay my picks from the beginning": every quest of the picks is laid out from the lowest level up, whatever the
-- character's level, and XP is not tracked (a quest far below you pays next to nothing).
local function replaying() return D.me ~= nil and D.me.replay == true end

-- The picks the player has switched on, each with the data keys it stands for: { { label, { [key] = true } }, ... }.
function D.ActivePicks()
    local out, data, picks = {}, D.data, D.me.picks
    for _, mood in ipairs(data.moods) do
        if picks[mood[1]] then out[#out + 1] = { mood[1], { [mood[2]] = true }, mood[3] } end
    end
    for _, topic in ipairs(data.topics) do
        for _, pick in ipairs(topic[2]) do
            if picks[pick[1]] then
                local keys = {}
                for _, key in ipairs(pick[2]) do keys[key] = true end
                out[#out + 1] = { pick[1], keys }
            end
        end
    end
    return out
end

-- The data keys behind the picks the player has switched on.
function D.WantedKeys()
    local want = {}
    for _, pick in ipairs(D.ActivePicks()) do
        for key in pairs(pick[2]) do want[key] = true end
    end
    return want
end

local function sideOK(s, c)
    if s == "B" or s == "M" then return true end               -- M: a story with steps for both sides; each step is checked itself
    if s == "U" then return D.db.countUnknownSide ~= false end
    return s == c.sideCode
end

local function raceOK(q, c)
    if not q.r then return true end
    for i = 1, #q.r do if q.r[i] == c.race then return true end end
    return false
end

-- Some quests are kept to certain classes (q.cl lists them): a set piece's hand-in comes in one copy per class.
local function classOK(q, c)
    if not q.cl then return true end
    for i = 1, #q.cl do if q.cl[i] == c.class then return true end end
    return false
end

-- Some quests come as an either-or: taking one closes the others (q.ex lists them). Once the character has done one, or
-- holds one, the others are no longer theirs to take.
local function closed(q, done, log)
    if not q.ex then return false end
    for i = 1, #q.ex do
        local other = q.ex[i]
        if done[other] or log[other] then return true end
    end
    return false
end

-- A minimum-bar quest: what kind it is for this character, or nil if it is not theirs. The kind is also the label shown
-- beside the quest, so it is in the player's language: compare it with the wrapped word, never the bare English one.
local function requiredKind(q, c)
    if q.rm and (not q.rc or q.rc == c.class) then return "Mount" end
    if q.rc and q.rc == c.class and q.rt == "core" then return "Class" end
    if q.rf == "profession lesson" then return nil end        -- professions are read once trained; not in this build
    if q.rf then return "Camping" end
    return nil
end

-- Every data key some story open to this character carries. A pick none of whose keys is here holds nothing for them.
function D.AvailableKeys(c)
    local data, have = D.data, {}
    for _, q in pairs(data.quests) do
        if sideOK(q.s, c) and raceOK(q, c) and classOK(q, c) then
            local keys = withJoined(q.g, q.jk)
            if q.c then
                local chain = data.chains[q.c]
                keys = (chain and not chain.cls and not chain.skip and sideOK(chain.sd, c)) and withJoined(chain.k, chain.jk) or nil
            end
            if keys then
                for i = 1, #keys do have[keys[i]] = true end
            end
        end
    end
    return have
end

-- For every pick, among the stories still ahead of this character:
--   total  how many quests it matches;
--   new    for a pick that is off: how many of those no pick that is on already brings (what ticking it would add);
--   only   for a pick that is on: how many of those no other pick that is on brings (what unticking it would take away).
-- Two picks often share most of their quests (nearly every fel-magic story is also a demon story), so `new` can be far
-- smaller than `total`. "Ahead" is judged as the route judges it: within 5 levels under you, or part of a story that is.
function D.PickCounts(c)
    local data, done, log = D.data, D.CompletedSet(), D.LogSet()
    local byKey, on, counts = {}, {}, {}
    local function add(label, keys)
        counts[label] = { total = 0, new = 0, only = 0 }
        on[label] = D.me.picks[label] and true or false
        for _, key in ipairs(keys) do
            byKey[key] = byKey[key] or {}
            table.insert(byKey[key], label)
        end
    end
    for _, mood in ipairs(data.moods) do add(mood[1], { mood[2] }) end
    for _, topic in ipairs(data.topics) do
        for _, pick in ipairs(topic[2]) do add(pick[1], pick[2]) end
    end

    local ahead, top = {}, {}
    for id, q in pairs(data.quests) do
        if not done[id] and sideOK(q.s, c) and raceOK(q, c) and classOK(q, c) and not closed(q, done, log) and not requiredKind(q, c) then
            local keys = withJoined(q.g, q.jk)
            if q.c then
                local chain = data.chains[q.c]
                keys = (chain and not chain.cls and not chain.skip and sideOK(chain.sd, c)) and withJoined(chain.k, chain.jk) or nil
            end
            if keys then
                local lv = math.min(60, math.max(1, q.l))
                ahead[#ahead + 1] = { lv = lv, run = q.c, keys = keys }
                if q.c and (not top[q.c] or lv > top[q.c]) then top[q.c] = lv end
            end
        end
    end
    for _, quest in ipairs(ahead) do
        if replaying() or c.level - quest.lv <= 5 or (quest.run and top[quest.run] >= c.level - 5) then
            local matched, nOn = {}, 0
            for _, key in ipairs(quest.keys) do
                for _, label in ipairs(byKey[key] or {}) do
                    if not matched[label] then
                        matched[label] = true
                        if on[label] then nOn = nOn + 1 end
                    end
                end
            end
            for label in pairs(matched) do
                local count = counts[label]
                count.total = count.total + 1
                if on[label] then
                    if nOn == 1 then count.only = count.only + 1 end
                elseif nOn == 0 then
                    count.new = count.new + 1
                end
            end
        end
    end
    return counts
end

-- Yards between two zone maps, in thousands; crossing the sea counts as a long way; an unplaced map is "some way off".
local function dist(a, b)
    local maps = D.data.maps
    local A, B = maps[a], maps[b]
    if not A or not B then return 3 end
    local dx, dy = A[2] - B[2], A[3] - B[3]
    return (A[1] == B[1] and 0 or 8) + math.sqrt(dx * dx + dy * dy) / 1000
end

-- Quest ids in order, so nothing ever depends on how the game happens to store the table.
local function sortedIds()
    local data = D.data
    if not D.questIds or D.questIdsFor ~= data.quests then
        local ids, bar = {}, {}
        for id, q in pairs(data.quests) do
            ids[#ids + 1] = id
            if q.rc or q.rm or q.rf then bar[#bar + 1] = id end
        end
        table.sort(ids)
        table.sort(bar)
        D.questIds, D.barIds, D.questIdsFor = ids, bar, data.quests
    end
    return D.questIds, D.barIds
end

---------------------------------------------------------------------------------------------------------------
-- Class, mount and camping quests come in copies: one per race or per side, often with the same name and no word in
-- the data on whose copy is whose. The game does not say which side a quest is for either. What we can tell:
--   * Two runs (a chain, or a quest on its own) that share a quest of the same name at about the same level are copies.
--   * If the character has done or holds any quest of one copy, that copy is theirs and the others are not.
--   * Otherwise the best copy is kept: one known to be for their side or race, then the one nearest home.
-- Returns the set of minimum-bar quest ids still on offer for this character, each with its kind.
---------------------------------------------------------------------------------------------------------------
function D.MinimumBar(c, done, log)
    local data = D.data
    local _, barIds = sortedIds()
    -- "Home" is where the race starts, not where the character stands, so the choice between copies does not change as they travel.
    local home = (c.raceBase and c.side and data.starts[c.raceBase .. "|" .. c.side]) or ((c.map and data.maps[c.map]) and c.map) or nil
    local units, order, byName = {}, {}, {}
    for _, id in ipairs(barIds) do
        local q = data.quests[id]
        local kind = requiredKind(q, c)
        if kind then
            local key = q.c or -id
            local u = units[key]
            if not u then
                local chain = q.c and data.chains[q.c]
                u = { key = key, steps = {}, started = false, sure = false, open = not chain or sideOK(chain.sd, c) }
                units[key] = u
                order[#order + 1] = u
            end
            local mine = sideOK(q.s, c) and raceOK(q, c) and classOK(q, c)
            u.steps[#u.steps + 1] = { id = id, q = q, kind = kind, mine = mine }
            if not q.c and not mine then u.open = false end
            if done[id] or log[id] then u.started = true end
            if mine and (q.s == c.sideCode or q.r) then u.sure = true end
            if not u.map and q.z and data.maps[q.z] then u.map = q.z end
            local list = byName[q.v]
            if not list then list = {} byName[q.v] = list end
            list[#list + 1] = { u = u, l = q.l }
        end
    end

    -- Join the runs that are copies of one another.
    local parent = {}
    local function root(u)
        while parent[u] do u = parent[u] end
        return u
    end
    for _, list in pairs(byName) do
        for i = 1, #list do
            for j = i + 1, #list do
                local a, b = list[i], list[j]
                if a.u ~= b.u and math.abs(a.l - b.l) <= 2 then
                    local ra, rb = root(a.u), root(b.u)
                    if ra ~= rb then parent[ra] = rb end
                end
            end
        end
    end
    local groups = {}
    for _, u in ipairs(order) do
        local r = root(u)
        groups[r] = groups[r] or {}
        table.insert(groups[r], u)
    end
    for _, u in ipairs(order) do
        local members = groups[root(u)]
        if members and #members > 1 and not members.settled then
            members.settled = true
            local started = false
            for _, m in ipairs(members) do if m.started then started = true end end
            if started then
                for _, m in ipairs(members) do if not m.started then m.dead = true end end
            else
                table.sort(members, function(a, b)
                    if a.open ~= b.open then return a.open end
                    if a.sure ~= b.sure then return a.sure end
                    local da, db = home and a.map and dist(home, a.map) or 99, home and b.map and dist(home, b.map) or 99
                    if da ~= db then return da < db end
                    return a.key < b.key
                end)
                for i = 2, #members do members[i].dead = true end
            end
        end
    end

    -- Inside one run, same-named quests at one level are sorted out by what the game says each leads to:
    --   * quests joined by "leads to" are parts of one series, and all of them are wanted;
    --   * two such series side by side are copies (one per side or race), and one of them is wanted;
    --   * quests that lead to the same next quest are alternative ways in, and one of them is wanted.
    -- Where one must be chosen: the one the character has done or holds; failing that, one known to be for their side or
    -- race; failing that, the lowest id.
    local function held(step) return done[step.id] or log[step.id] end
    local function sure(step) return step.mine and (step.q.s == c.sideCode or step.q.r ~= nil) end
    local function better(a, b)                                  -- is group a a better choice than group b?
        if a.held ~= b.held then return a.held end
        if a.sure ~= b.sure then return a.sure end
        return a.low < b.low
    end
    local function summary(steps)
        local g = { steps = steps, held = false, sure = false, low = steps[1].id }
        for _, step in ipairs(steps) do
            if held(step) then g.held = true end
            if sure(step) then g.sure = true end
            if step.id < g.low then g.low = step.id end
        end
        return g
    end
    local alive = {}
    for _, u in ipairs(order) do
        if u.open and not u.dead then
            local sets, keys = {}, {}
            for _, step in ipairs(u.steps) do
                local key = step.q.v .. ":" .. step.q.l
                if not sets[key] then sets[key] = {} keys[#keys + 1] = key end
                table.insert(sets[key], step)
            end
            for _, key in ipairs(keys) do
                local set = sets[key]
                -- series: join the steps one of which leads to another
                local link = {}
                local function top(s)
                    while link[s] do s = link[s] end
                    return s
                end
                for _, a in ipairs(set) do
                    for _, b in ipairs(set) do
                        if a ~= b and a.q.n == b.id then
                            local ra, rb = top(a), top(b)
                            if ra ~= rb then link[ra] = rb end
                        end
                    end
                end
                local parts, list = {}, {}
                for _, step in ipairs(set) do
                    local r = top(step)
                    if not parts[r] then parts[r] = {} list[#list + 1] = parts[r] end
                    table.insert(parts[r], step)
                end
                local best
                for _, steps in ipairs(list) do
                    local g = summary(steps)
                    if not best or better(g, best) then best = g end
                end
                -- inside the chosen series: of the steps that lead to the same next quest, one
                local ways, kept = {}, {}
                for _, step in ipairs(best.steps) do
                    local n = step.q.n
                    if n then
                        local g = summary({ step })
                        if not ways[n] or better(g, ways[n]) then ways[n] = g end
                    else
                        kept[#kept + 1] = step
                    end
                end
                for _, step in ipairs(best.steps) do
                    if step.q.n and ways[step.q.n].steps[1] == step then kept[#kept + 1] = step end
                end
                for _, step in ipairs(kept) do
                    if step.mine and not done[step.id] then alive[step.id] = step.kind end
                end
            end
        end
    end
    return alive
end

-- Everything on the journey that is not already done.
function D.Journey(c)
    local data, want, done, log = D.data, D.WantedKeys(), D.CompletedSet(), D.LogSet()
    local trained = {}
    for name in pairs(D.Skills()) do trained[name] = true end
    local ids = sortedIds()
    local bar = D.MinimumBar(c, done, log)
    -- Stories the character has finished a copy of: the other side's copy has the same name and level, and where its side is
    -- not on record nothing else tells them apart.
    local doneNames = {}
    for id in pairs(done) do
        local q = data.quests[id]
        if q then
            doneNames[q.v] = doneNames[q.v] or {}
            table.insert(doneNames[q.v], q)
        end
    end
    local function copyOfDone(q)
        local list = doneNames[q.v]
        if not list then return false end
        for _, d in ipairs(list) do
            if math.abs(d.l - q.l) <= 2 and (not q.c or d.c ~= q.c) then return true end
        end
        return false
    end

    local items = {}
    for _, id in ipairs(ids) do
        local q = data.quests[id]
        if sideOK(q.s, c) and raceOK(q, c) and classOK(q, c) and not done[id] and not closed(q, done, log) then
            local kind, story = bar[id], false
            if not kind and not requiredKind(q, c) then      -- a minimum-bar quest that is not on offer does not come back as a story
                if q.c then
                    local chain = data.chains[q.c]
                    -- A story belongs to a side as a whole: the either-side steps of the other side's story are not yours.
                    story = chain ~= nil and not chain.cls and not chain.skip and sideOK(chain.sd, c)
                        and (matches(chain.k, chain.jk, want) or anyTrained(chain.rr, trained))
                elseif q.g or q.jk then
                    story = matches(q.g, q.jk, want)
                end
                if not story and not q.c and professionOf(q, trained) then story = true end
                if story and q.s == "U" and copyOfDone(q) then story = false end
            end
            if kind or story then
                items[#items + 1] = { id = id, lv = math.min(60, math.max(1, q.l)), min = q.m, xp = q.x or 0, kxp = q.k or 0, map = q.z or 0,
                    tag = professionOf(q, trained),
                    pos = q.p, chain = story and q.c or nil, series = q.c and (kind and -q.c or q.c) or nil, order = q.o or 0, kind = kind,
                    unsure = q.s == "U" or nil, keys = story and (q.c and data.chains[q.c].k or q.g) or nil }
                -- chain: the story this step stands or falls with. series: the run of quests it must be done in order with.
                -- Class and mount quests have a series too (negative, so they only wait on each other, never on a story step
                -- that may be let go). unsure: its side is not on record.
            end
        end
    end
    return items
end

-- Lower quests first. The road is laid for the most XP per quest handed in, and nothing promises the player keeps to it,
-- so a quest that is lower than the ones at hand is done before them if it is near enough: otherwise the player may
-- outgrow it while doing the higher ones. Each level lower is worth LOWER of journey (thousands of yards, times 0.8),
-- counted up to LOWER_MOST levels and past the first SLACK: a 34 at hand and a 33 next door are close enough, a 36 at
-- hand and a 33 next door are not. Levels never weigh against a boat to another continent.
local LOWER, LOWER_MOST, SLACK = 2.5, 3, 1

-- A quest pays in full until the character is more than FULL_PAY levels above it. A level is overfull when at least
-- OVERFULL of its quests cannot be done in time (see the end of D.Simulate).
local FULL_PAY, OVERFULL = 5, 15

-- Where the road picks up from: the zone of the last quest this character handed in, else the zone of most of the quests
-- it has done within the last five levels, else where its race begins.
function D.Anchor(c)
    local data = D.data
    local maps = data.maps
    local last = D.me and D.me.lastZone
    if last and maps[last] then return last end
    local count = {}
    for id in pairs(D.CompletedSet()) do
        local q = data.quests[id]
        if q and q.z and maps[q.z] and c.level and q.l and q.l <= c.level and q.l >= c.level - 5 then count[q.z] = (count[q.z] or 0) + 1 end
    end
    local best
    for map, n in pairs(count) do
        if not best or n > count[best] or (n == count[best] and map < best) then best = map end
    end
    if best then return best end
    return (c.raceBase and c.side) and data.starts[c.raceBase .. "|" .. c.side] or nil
end

function D.Simulate(items, c)
    local data = D.data
    local need, questRule, killRule, maps = data.need, data.questRule, data.killRule, data.maps
    local replay = replaying()
    local start, cap = replay and 1 or c.level, D.LogSize()
    -- The highest-level step of each run. A run is judged as a whole: its early steps stay on the road, however low,
    -- for as long as a later step is still worth doing, because the game will not offer the later step without them.
    local top = {}
    for _, q in ipairs(items) do
        local run = q.series or q.chain
        if run and (not top[run] or q.lv > top[run]) then top[run] = q.lv end
    end
    -- Is this quest still worth the trip at this level?
    --   * A one-off quest is let go once it is more than 5 levels under you; a run of quests, once all of it is.
    --   * A mount or a game feature (camping) is wanted however late.
    --   * A class quest is kept for 10 levels. One still undone 10 levels on is almost always another race's copy of one
    --     you did under a different name, which nothing in the data can tell us.
    --   * Any of these whose side is not on record gets no such grace: it is treated as a one-off.
    local function worth(q, level)
        if replay then return true end                           -- replaying: nothing is too low
        local reach = 5
        if q.kind and not q.unsure then
            if q.kind ~= "Class" then return true end
            reach = 10
        end
        if level - q.lv <= reach then return true end
        local run = q.series or q.chain
        return run ~= nil and top[run] >= level - reach
    end
    local pool = {}
    for _, q in ipairs(items) do
        if worth(q, start) then pool[#pool + 1] = q end
    end
    table.sort(pool, function(a, b)
        local ca, cb = a.series or a.chain or 0, b.series or b.chain or 0
        if ca ~= cb then return ca < cb end
        if a.order ~= b.order then return a.order < b.order end
        return a.id < b.id
    end)
    local last = {}
    for _, q in ipairs(pool) do
        q.at, q.prev, q.turn = nil, nil, nil
        local series = q.series or q.chain
        if series then
            q.prev = last[series]
            last[series] = q
        end
        if not (q.min and q.min >= 1 and q.min <= q.lv) then q.min = math.max(1, q.lv - 3) end
    end

    local counts, pct, dry, isDry, legs = {}, {}, {}, {}, {}
    for l = 1, 60 do counts[l], pct[l] = 0, 0 end
    local level, into, left, guard, turn = start, replay and 0 or (c.xp or 0), #pool, 0, 0
    -- The road picks up from D.Anchor, never from where the player happens to stand, so it does not reshuffle as they
    -- walk about. Before level 10 it keeps to the continent the race begins on.
    local first = (c.raceBase and c.side) and data.starts[c.raceBase .. "|" .. c.side] or nil
    local home = first and maps[first] or nil
    local here = replay and first or D.Anchor(c)
    local pos = here

    while (level < 60 or replay) and left > 0 and guard < 4000 do
        guard = guard + 1
        local areas, any = {}, false
        for _, q in ipairs(pool) do
            if q.at == nil and q.min <= level and q.lv <= level + 2 and (not q.prev or q.prev.at ~= nil) and worth(q, level)
                and (replay or level >= 10 or not home or not maps[q.map] or maps[q.map][1] == home[1]) then
                local list = areas[q.map]
                if not list then list = {} areas[q.map] = list end
                list[#list + 1] = q
                any = true
            end
        end
        if not any then
            if level >= 60 then break end                        -- replaying: nothing left that can be placed
            pct[level] = need[level] and math.min(1, into / need[level]) or 0
            if not isDry[level] then isDry[level] = true dry[#dry + 1] = level end
            level, into = level + 1, 0
        else
            -- Where next. Each stop is judged by its lowest quest against the lowest anywhere (LOWER a level), and by the
            -- journey there.
            --   * Standing in a zone with something to do, stay, unless another zone's lower quest is worth the journey.
            --   * Otherwise go where the journey is short, the quests are low and not above the character, and there are
            --     several to do.
            -- So a lower quest next door comes before the quests at hand, and one across the sea waits its turn.
            -- Levels are only weighed between zones on the continent the player is on: a quest across the sea is reached
            -- by the journey alone, however low it is.
            local near = pos and maps[pos] and maps[pos][1]
            local function sameShore(map) return maps[map] ~= nil and (near == nil or maps[map][1] == near) end
            local low, lowest = {}, nil
            for map, list in pairs(areas) do
                local l = list[1].lv
                for i = 2, #list do if list[i].lv < l then l = list[i].lv end end
                low[map] = l
                if sameShore(map) and (not lowest or l < lowest) then lowest = l end
            end
            -- How much higher a zone's lowest quest is than `than`, as journey. A zone whose place is not known counts as
            -- highest: with nothing to set the journey against, an old quest there would always win, and such a zone may
            -- be one this character cannot reach at all.
            local function higher(map, than)
                if not maps[map] or not than then return LOWER_MOST * LOWER end
                if not sameShore(map) then return 0 end
                return math.min(LOWER_MOST, math.max(0, low[map] - than - SLACK)) * LOWER
            end
            local function journey(map) return (not maps[map]) and 2 or (pos == nil and 0 or dist(pos, map) * 0.8) end
            local go, best
            if here ~= nil and areas[here] then
                go, best = here, 0
                for map in pairs(areas) do
                    if map ~= here and sameShore(map) and low[map] < low[here] then   -- only to a zone whose place is known
                        local score = journey(map) - higher(here, low[map])
                        if score < best or (score == best and go ~= here and map < go) then best, go = score, map end
                    end
                end
            else
                for map, list in pairs(areas) do
                    local sum = 0
                    for _, q in ipairs(list) do sum = sum + q.lv end
                    local mean = sum / #list
                    local score = journey(map) + math.max(0, mean - level) + higher(map, lowest) - math.min(#list, 10) * 0.15
                    if not best or score < best or (score == best and map < go) then best, go = score, map end   -- ties: lower map id, never chance
                end
            end
            local batch = areas[go]
            table.sort(batch, function(a, b) if a.lv ~= b.lv then return a.lv < b.lv end return a.id < b.id end)
            -- The stop ends where a lower quest in another zone on this continent becomes worth the walk: no quest here
            -- more than SLACK levels, plus the walk in levels, above it. At least one quest is done, so the road moves.
            local limit
            if maps[go] then
                for map in pairs(areas) do
                    if map ~= go and maps[map] and maps[map][1] == maps[go][1] then
                        local walk = dist(go, map) * 0.8 / LOWER
                        if walk < LOWER_MOST then
                            local most = low[map] + SLACK + walk
                            if not limit or most < limit then limit = most end
                        end
                    end
                end
            end
            local leg = legs[#legs]
            if not leg or leg.map ~= go then
                leg = { map = go, from = level, n = 0 }
                legs[#legs + 1] = leg
            end
            for i = 1, math.min(#batch, cap) do
                local q = batch[i]
                if i > 1 and limit and q.lv > limit then break end
                local over = math.min(15, math.max(0, level - q.lv)) + 1
                into = into + q.xp * questRule[over] + q.kxp * killRule[over]
                turn = turn + 1
                q.at, q.turn = level, turn
                counts[level] = counts[level] + 1
                leg.n = leg.n + 1
                left = left - 1
                while level < 60 and into >= need[level] do
                    into = into - need[level]
                    pct[level] = 1
                    level = level + 1
                end
                if level >= 60 and not replay then break end
            end
            leg.to = level
            here = go
            if maps[go] then pos = go end
        end
    end
    for l = level, 59 do
        pct[l] = (l == level) and math.min(1, into / need[l]) or 0
        if not isDry[l] then isDry[l] = true dry[#dry + 1] = l end
    end
    table.sort(dry)

    local used = {}
    for _, q in ipairs(pool) do if q.at ~= nil then used[#used + 1] = q end end
    table.sort(used, function(a, b) return a.turn < b.turn end)
    counts[60] = #pool - #used

    -- Levels that hold more quests than can be done. Enough picks, and a level has more quests than the XP it takes to
    -- pass it: the character outgrows the rest before reaching them. A quest more than FULL_PAY levels under the
    -- character pays less, and one that far under with no later step to wait for is let go. So, for the quests of each
    -- level (class and mount quests aside, which are wanted however late): how many the road gets to too late for
    -- full pay, or never gets to at all though the character passes them by. A level is overfull when that is at
    -- least OVERFULL quests and at least a third of what it holds. Nothing is overfull while replaying: nothing is
    -- outgrown then.
    local of, short, over = {}, {}, {}
    if not replay then
        for _, q in ipairs(pool) do
            if not q.kind then
                if q.at ~= nil then
                    of[q.lv] = (of[q.lv] or 0) + 1
                    if q.at - q.lv > FULL_PAY then short[q.lv] = (short[q.lv] or 0) + 1 end
                elseif level - q.lv > FULL_PAY then
                    of[q.lv] = (of[q.lv] or 0) + 1
                    short[q.lv] = (short[q.lv] or 0) + 1
                end
            end
        end
        for l = 1, 60 do
            if (short[l] or 0) >= OVERFULL and short[l] * 3 >= of[l] then over[#over + 1] = l end
        end
    end
    return { counts = counts, pct = pct, dry = dry, complete = level >= 60 and #dry == 0, reached = level, legs = legs, used = used,
        spare = #pool - #used, start = start, replay = replay, over = over, short = short, of = of }
end

-- For one level of the bar: the picks that are off, by how many quests each would add there, most first. It is for
-- filling a gap: the picks that matter are made, the road runs dry at some level, and the question is what else there
-- is around it. "There" is judged as the road judges it: a quest the character could take at that level (old enough
-- for it, not more than two levels above) that would still be worth the trip (not more than five under). A quest that
-- a pick already on brings is not counted, nor one done, nor one this character cannot take.
function D.PicksForLevel(c, level, most)
    local data, done, log = D.data, D.CompletedSet(), D.LogSet()
    local byKey, on, counts = {}, {}, {}
    local function add(label, keys)
        on[label] = D.me.picks[label] and true or false
        for _, key in ipairs(keys) do
            byKey[key] = byKey[key] or {}
            table.insert(byKey[key], label)
        end
    end
    for _, mood in ipairs(data.moods) do add(mood[1], { mood[2] }) end
    for _, topic in ipairs(data.topics) do
        for _, pick in ipairs(topic[2]) do add(pick[1], pick[2]) end
    end
    for id, q in pairs(data.quests) do
        local lv = math.min(60, math.max(1, q.l))
        local min = (q.m and q.m >= 1 and q.m <= lv) and q.m or math.max(1, lv - 3)
        if min <= level and lv <= level + 2 and level - lv <= 5 and not done[id]
            and sideOK(q.s, c) and raceOK(q, c) and classOK(q, c) and not closed(q, done, log) and not requiredKind(q, c) then
            local keys = withJoined(q.g, q.jk)
            if q.c then
                local chain = data.chains[q.c]
                keys = (chain and not chain.cls and not chain.skip and sideOK(chain.sd, c)) and withJoined(chain.k, chain.jk) or nil
            end
            if keys then
                local matched, brought = {}, false
                for _, key in ipairs(keys) do
                    for _, label in ipairs(byKey[key] or {}) do
                        matched[label] = true
                        if on[label] then brought = true end
                    end
                end
                if not brought then
                    for label in pairs(matched) do counts[label] = (counts[label] or 0) + 1 end
                end
            end
        end
    end
    local list = {}
    for label, n in pairs(counts) do list[#list + 1] = { label, n } end
    table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    for i = #list, (most or 10) + 1, -1 do list[i] = nil end
    return list
end

-- Levels written as ranges: {1,2,3,7} -> "1-3, 7".
function D.Ranges(levels)
    local parts, a, b = {}, nil, nil
    for _, l in ipairs(levels) do
        if b and l == b + 1 then
            b = l
        else
            if a then parts[#parts + 1] = (a == b) and tostring(a) or (a .. "-" .. b) end
            a, b = l, l
        end
    end
    if a then parts[#parts + 1] = (a == b) and tostring(a) or (a .. "-" .. b) end
    return table.concat(parts, ", ")
end
