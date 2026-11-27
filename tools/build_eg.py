"""Build the base dataset from Efficient Games open data alone (CC BY 4.0). No other source is read.

Every client build in data/raw/eg-link is merged, newest build winning for facts. Output under data/eg/:
  quests.jsonl          one line per quest id: facts only (levels, side, zone, rewards, XP, who gives and ends it, where). Safe to derive shipped data from.
  quest-text.jsonl      the quest's own words, for readers. Blizzard's text: never ship it.
  played-before.jsonl   for each quest, the quests every recording character had already finished (used as a weak ordering hint)
  summary.json
"""
import collections
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))   # python -I does not add the script's folder
from common import ALLIANCE, CREDIT, EG, EG_RAW, HORDE, dump_jsonl, races_of, side_of, text_sig, ver

ROOT = EG_RAW / 'repo' / 'data'


def jload(p):
    return json.loads(p.read_text(encoding='utf-8'))


GRID = 50              # yards per cell for the world outline
DROP_FLOOR = 0.08      # a drop rate below this is treated as this, so one unlucky sample cannot ask for hundreds of kills
KILL_CAP = {'recorded drop rate': 80, 'typical drop rate assumed': 30}    # most kills one item objective may add to the estimate
GROUP_CONTENT = (41, 62, 81)   # quest info ids: PvP, Raid, Dungeon
RACE_TOKEN = {'NightElf': 'Night Elf', 'Scourge': 'Undead'}   # the game's race tokens that differ from the names players see


def spot(p):
    """[uiMap, mapX, mapY, instance, worldX, worldY]: where on the zone map, and where in the world (instance 0 Eastern Kingdoms, 1 Kalimdor)."""
    if not p.get('uiMap') or p.get('mapX') is None:
        return None
    return [p['uiMap'], p['mapX'], p['mapY'], p.get('instance'), p.get('worldX'), p.get('worldY')]


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    # oldest first; for the same build the live product ('wowf') is read last so it wins
    builds = sorted(((d.name, p) for d in ROOT.iterdir() if d.is_dir() for p in d.iterdir() if p.is_dir()), key=lambda x: (ver(x[1].name), x[0] == 'wowf'))
    quests, seen, first = {}, collections.Counter(), {}
    variants = {}                                    # (quest, kind, text) -> (sources, times, template)
    scan, nodata_later = {}, {}
    shareable, frequency, repeatable = {}, {}, set()
    before = {}
    turnins = collections.defaultdict(list)
    where = collections.defaultdict(set)             # quest -> {(uiMap, x, y)} where objectives moved
    people = {}                                      # 'npc:1' / 'object:1' -> {name, side, at}
    gives, ends = collections.defaultdict(set), collections.defaultdict(set)
    english = {}
    outline = {0: set(), 1: set()}                   # continent -> grid cells anyone recorded a position in
    on_map = collections.defaultdict(list)           # uiMap -> [(instance, worldX, worldY)]
    mobs = {}                                        # creature id -> {levels: Counter, cls: set}
    even_xp = collections.defaultdict(dict)          # creature level -> build order -> XP paid for a same-level kill of a normal creature
    kills_seen = collections.Counter()               # (character level, creature level, XP paid) -> kills, ordinary creatures
    starts = collections.defaultdict(collections.Counter)    # 'Race|Side' -> zone maps new characters first stood on
    drops = collections.defaultdict(collections.Counter)     # (quest, item) -> {creature: times it dropped}
    windows = collections.Counter()                  # (quest, creature) -> loot windows opened while on the quest
    looked, lootable = collections.Counter(), collections.Counter()   # (quest, creature) -> corpses checked / corpses that had loot
    item_mobs = collections.defaultdict(set)         # quest item -> creatures said to drop it

    def mark(positions):
        for p in positions or []:
            if p.get('instance') in outline and p.get('worldX') is not None:
                outline[p['instance']].add((round(p['worldX'] / GRID), round(p['worldY'] / GRID)))
                if p.get('uiMap'):
                    on_map[p['uiMap']].append((p['instance'], p['worldX'], p['worldY']))

    for order, (product, b) in enumerate(builds):       # `order` grows with the game build: Forever retunes XP between builds, so newer wins
        f = b / 'quests.enUS.json'
        if f.exists():
            for i, q in jload(f)['quests'].items():
                i = int(i)
                quests[i] = (q, b.name, product)
                seen[i] += 1
                first.setdefault(i, b.name)
        f = b / 'texts.enUS.json'
        if f.exists():
            for i, kinds in (jload(f).get('quests') or {}).items():
                for kind, rows in kinds.items():
                    for r in rows:
                        variants[(int(i), kind, r.get('text') or '')] = (r.get('sources') or 0, r.get('times') or 0, r.get('template'))
        f = b / 'quest_scan.json'
        if f.exists():
            s = jload(f)
            for i, v in (s.get('described') or {}).items():
                i = int(i)
                prev = scan.get(i, {}).get('sides', {})
                sides = {k: max(prev.get(k, 0), n) for k, n in {**prev, **(v.get('factions') or {})}.items()}
                refused = v.get('noDataFactions') or {}      # the newest scan's word on who gets no answer
                scan[i] = {'status': 'described', 'title': v.get('title'), 'sides': sides, 'refused': refused, 'last_build': b.name}
                nodata_later.pop(i, None)
            for i in s.get('noData') or []:
                i = int(i)
                if scan.get(i, {}).get('status') == 'described':
                    nodata_later[i] = b.name
                else:
                    scan[i] = {'status': 'noData', 'last_build': b.name}
            for i, v in (s.get('pushable') or {}).items():
                shareable[int(i)] = (v.get('true') or 0) >= (v.get('false') or 0)
            for i, v in (s.get('frequency') or {}).items():
                frequency[int(i)] = max(v, key=v.get)
            repeatable |= {int(i) for i in (s.get('repeatable') or {})}
        f = b / 'game_rules.json'
        if f.exists():
            for key, v in (jload(f).get('starts') or {}).items():
                race, side = key.split('|')[:2]
                for p in v.get('positions') or []:
                    if p.get('uiMap'):
                        starts[f"{RACE_TOKEN.get(race, race)}|{side}"][p['uiMap']] += 1
        f = b / 'quest_prerequisites.json'
        if f.exists():
            for i, v in (jload(f).get('quests') or {}).items():
                before[int(i)] = {'id': int(i), 'before': v.get('before') or [], 'characters': v.get('characters')}
        f = b / 'turn_ins.json'
        if f.exists():
            for i, rows in (jload(f).get('quests') or {}).items():
                turnins[int(i)] += [dict(r, build_order=order) for r in rows]
        f = b / 'objectives.json'
        if f.exists():
            d = jload(f)
            for i, objs in (d.get('quests') or {}).items():
                for o in objs.values():
                    where[int(i)] |= {tuple(s) for s in map(spot, o.get('positions') or []) if s}
                    mark(o.get('positions'))
            for i, o in (d.get('completed') or {}).items():
                where[int(i)] |= {tuple(s) for s in map(spot, o.get('positions') or []) if s}
                mark(o.get('positions'))
        f = b / 'creatures.json'
        if f.exists():
            for cid, c in (jload(f).get('creatures') or {}).items():
                m = mobs.setdefault(int(cid), {'levels': collections.Counter(), 'cls': set()})
                lv = c.get('levels') or {}
                m['levels'].update({int(k): v for k, v in lv.items()} if isinstance(lv, dict) else {int(k): 1 for k in lv})
                m['cls'] |= set(c.get('classifications') or [])
                mark(c.get('positions'))
                if c.get('classifications') == ['normal']:
                    for key, paid_xp in (c.get('xp') or {}).items():
                        cl, ml = (int(x) for x in key.split(':'))
                        if cl == ml:
                            even_xp[ml].setdefault(order, collections.Counter()).update({int(x): n for x, n in paid_xp.items()})
                        for x, n in paid_xp.items():
                            kills_seen[(cl, ml, int(x))] += n
        f = b / 'loot.json'
        if f.exists():
            d = jload(f)
            for key, s in (d.get('sources') or {}).items():
                parts = key.split('|')
                if not parts[0].startswith('npc:') or 'quest' not in parts or any(p.startswith('spell:') for p in parts):
                    continue                                    # corpses looted while on a quest; not skinning or pick-pocketing
                npc = int(parts[0][4:])
                for qid, qs in (s.get('quests') or {}).items():
                    windows[(int(qid), npc)] += qs.get('windows') or 0
                    for item, it in (qs.get('items') or {}).items():
                        drops[(int(qid), int(item))][npc] += it.get('drops') or 0
            for key, k in (d.get('kills') or {}).items():
                parts = key.split('|')
                if not parts[0].startswith('npc:') or 'quest' not in parts or 'group' in parts:
                    continue                                    # a group's "empty" corpses are overcounted, so solo kills only
                npc = int(parts[0][4:])
                for qid, qk in (k.get('quests') or {}).items():
                    n = (qk.get('deaths') or 0) - (qk.get('unknown') or 0)
                    looked[(int(qid), npc)] += n
                    lootable[(int(qid), npc)] += n - (qk.get('empty') or 0)
        # English names. `npcs` carries names in whatever language the recording player's client used.
        for fname, coll, kind in (('creature_details.enUS.json', 'creatures', 'npc'), ('object_details.enUS.json', 'objects', 'object')):
            f = b / fname
            if f.exists():
                for nid, n in (jload(f).get(coll) or {}).items():
                    if n.get('name'):
                        english[f'{kind}:{nid}'] = n['name']
                    if kind == 'npc':
                        if n.get('classification') in (1, 2):
                            mobs.setdefault(int(nid), {'levels': collections.Counter(), 'cls': set()})['cls'].add('elite')
                        for item in n.get('questItems') or []:
                            item_mobs[int(item['itemId'] if isinstance(item, dict) else item)].add(int(nid))
        f = b / 'npcs.json'
        if f.exists():
            d = jload(f)
            for kind in ('npcs', 'objects'):
                for nid, n in (d.get(kind) or {}).items():
                    key = f'{kind[:-1]}:{nid}'
                    at = next((s for s in map(spot, n.get('positions') or []) if s), None)
                    mark(n.get('positions'))
                    if kind == 'npcs' and n.get('levels'):
                        mobs.setdefault(int(nid), {'levels': collections.Counter(), 'cls': set()})['levels'].update({int(x): 1 for x in n['levels']})
                    old = people.get(key, {})
                    people[key] = {'name': n.get('name') or old.get('name'), 'side': n.get('side') or old.get('side'), 'at': at or old.get('at')}
                    for qid, o in (n.get('offers') or {}).items():
                        gives[int(qid)].add(key)
                        if o.get('repeatable'):
                            repeatable.add(int(qid))
                        if o.get('frequency'):
                            frequency.setdefault(int(qid), str(o['frequency']))
                    for qid in (n.get('takes') or {}):
                        ends[int(qid)].add(key)
            for n in (d.get('approached') or {}).values():
                mark(n.get('positions'))

    # ---- Kill XP. What a same-level kill of an ordinary creature pays, per creature level, from recorded kills.
    kill_xp = {}
    for lv, per_build in even_xp.items():
        recent = next((per_build[o] for o in sorted(per_build, reverse=True) if sum(per_build[o].values()) >= 3), None)   # newest build with a few kills
        pooled = sum(per_build.values(), collections.Counter())
        kill_xp[lv] = (recent or pooled).most_common(1)[0][0]

    def xp_per_kill(level):
        """Forever's own figures only: between recorded levels the value is interpolated, past them it follows the nearest recorded slope."""
        level = min(63, max(1, level))
        if level in kill_xp:
            return kill_xp[level]
        lo = max((l for l in kill_xp if l < level), default=None)
        hi = min((l for l in kill_xp if l > level), default=None)
        if lo is not None and hi is not None:
            return kill_xp[lo] + (kill_xp[hi] - kill_xp[lo]) * (level - lo) / (hi - lo)
        known = sorted(kill_xp)
        a, b = (known[-2], known[-1]) if lo is not None else (known[0], known[1])
        return kill_xp[b] + (kill_xp[b] - kill_xp[a]) / (b - a) * (level - b) if lo is not None else kill_xp[a] - (kill_xp[b] - kill_xp[a]) / (b - a) * (a - level)

    seen_rates = sorted(d / windows[(qi, npc)] for (qi, item), per in drops.items() for npc, d in per.items() if windows[(qi, npc)] >= 5 and d)
    typical_rate = seen_rates[len(seen_rates) // 2] if seen_rates else 0.35

    def kill_estimate(i, q):
        """Kills a quest's own objectives ask for, and the XP they pay. An estimate: travel and stray kills are not counted."""
        per_mob, basis = {}, set()
        for o in q.get('objectives') or []:
            amount = o.get('amount') or 0
            if amount <= 0 or not o.get('objectId'):
                continue
            if o.get('type') == 'monster':
                npc, kills, rate, how = o['objectId'], amount, None, 'kill count'
            elif o.get('type') == 'item':
                got = {n: (d, windows[(i, n)]) for n, d in drops.get((i, o['objectId']), {}).items() if windows[(i, n)]}
                if got:
                    npc = max(got, key=lambda n: got[n][1])
                    d, w = sum(v[0] for v in got.values()), sum(v[1] for v in got.values())
                    lk, lt = sum(looked[(i, n)] for n in got), sum(lootable[(i, n)] for n in got)
                    rate, how = (lt / lk if lk >= 10 else 1.0) * d / w, 'recorded drop rate'
                elif item_mobs.get(o['objectId']):
                    cands = item_mobs[o['objectId']]
                    npc = min(cands, key=lambda n: (abs((mobs.get(n, {}).get('levels') or collections.Counter({q.get('level') or 0: 1})).most_common(1)[0][0] - (q.get('level') or 0)), n))
                    rate, how = typical_rate, 'typical drop rate assumed'
                else:
                    continue                                   # not known to drop from a creature: a chest, a vendor, a gather
                rate = min(1.0, max(rate, DROP_FLOOR))
                kills = min(max(1.0, amount / rate), KILL_CAP[how])
            else:
                continue
            basis.add(how)
            if npc not in per_mob or kills > per_mob[npc]['kills']:     # "kill 10 and bring 5 of their hides": count the larger, not both
                per_mob[npc] = {'npc': npc, 'name': english.get(f'npc:{npc}'), 'kills': round(kills, 1), 'drop_rate': round(rate, 3) if rate else None, 'how': how}
        total = 0
        for npc, p in per_mob.items():
            m = mobs.get(npc, {})
            level = m['levels'].most_common(1)[0][0] if m.get('levels') else (q.get('level') or 1)
            p['level'], p['elite'] = level, 'elite' in m.get('cls', ())
            p['xp_each'] = round(xp_per_kill(level) * (2 if p['elite'] else 1))
            total += p['kills'] * p['xp_each']
        if not per_mob:
            return None
        # Dungeon, raid and battleground quests are done in a group, where kill XP is shared out; their kills are listed but not counted.
        solo = q.get('questInfoId') not in GROUP_CONTENT
        return {'kills': round(sum(p['kills'] for p in per_mob.values())), 'xp': int(round(total / 5.0)) * 5 if solo else 0, 'xp_if_solo': int(round(total / 5.0)) * 5,
                'counted': solo, 'basis': sorted(basis), 'creatures': list(per_mob.values())}

    # ---- XP, from what turn-ins actually paid. A quest nobody recorded takes the value seen for its level and XP difficulty.
    def paid(i):
        q = quests.get(i, ({},))[0]
        rows = [o for o in turnins.get(i, ()) if o.get('xp') and not o.get('xpDisabled') and not o.get('maxLevel')]
        if not rows:
            return None
        lvl = q.get('level') or 0
        full = [o for o in rows if lvl <= 0 or (o.get('level') or 0) <= lvl + 5]    # not yet reduced for out-levelling the quest
        if full:
            newest = max(o['build_order'] for o in full)                             # what the newest game build paid; older builds may be out of date
            now = collections.Counter(o['xp'] for o in full if o['build_order'] == newest).most_common(1)[0][0]
            ever = collections.Counter(o['xp'] for o in full).most_common(1)[0][0]
            if now != ever:
                retuned[i] = (ever, now)
            return now, True
        return max(o['xp'] for o in rows), False

    cells = collections.defaultdict(collections.Counter)
    retuned = {}                                     # quest -> (most common XP over all builds, XP on the newest build), where they differ
    observed = {}
    zero_difficulty_paid = 0
    for i in turnins:
        got = paid(i)
        if not got or i not in quests:
            continue
        observed[i] = got[0]
        q = quests[i][0]
        rw = q.get('rewards') or {}
        if not rw.get('xpDifficulty'):
            zero_difficulty_paid += 1
        if got[1] and (q.get('level') or 0) > 0 and rw.get('xpDifficulty'):
            cells[(q['level'], rw['xpDifficulty'])][round(got[0] / (rw.get('xpMultiplier') or 1.0))] += 1
    cell = {k: v.most_common(1)[0][0] for k, v in cells.items()}

    # ---- What being over-level costs, measured. Share of full XP by how many levels the character is above the quest (or creature).
    def weighted_middle(pairs):
        pairs = sorted(pairs)
        half, run = sum(n for _, n in pairs) / 2, 0
        for v, n in pairs:
            run += n
            if run >= half:
                return v

    def falloff(samples, trust=15, span=range(0, 16)):
        """samples: {difference: [(share, weight)]}. Returns the measured medians and a smoothed table that never rises with the difference."""
        seen = {d: {'share': round(weighted_middle(v), 3), 'samples': sum(n for _, n in v)} for d, v in sorted(samples.items())}
        table, last = {}, 1.0
        for d in span:
            if d in seen and seen[d]['samples'] >= trust:
                last = min(last, seen[d]['share'])
            table[d] = round(last, 2)
        return seen, table

    q_samples = collections.defaultdict(list)
    for i, rows in turnins.items():
        q = quests.get(i, ({},))[0]
        if i in observed and (q.get('level') or 0) > 0:
            for o in rows:
                if o.get('xp') and o.get('level') and not o.get('xpDisabled') and not o.get('maxLevel'):
                    q_samples[o['level'] - q['level']].append((o['xp'] / observed[i], 1))
    quest_seen, quest_falloff = falloff(q_samples)
    k_samples = collections.defaultdict(list)
    for (cl, ml, x), n in kills_seen.items():
        if ml in kill_xp:
            k_samples[cl - ml].append((x / kill_xp[ml], n))
    kill_seen, kill_falloff = falloff(k_samples, trust=30)
    # Nobody has recorded a paying kill further over-level than this; past it a kill is taken to pay nothing.
    furthest = max((d for d, v in kill_seen.items() if v['samples'] >= 30), default=0)
    kill_falloff = {d: (v if d <= furthest + 1 else 0.0) for d, v in kill_falloff.items()}

    def xp_of(i):
        q = quests[i][0]
        rw = q.get('rewards') or {}
        lvl, diff, mult = q.get('level') or 0, rw.get('xpDifficulty') or 0, rw.get('xpMultiplier') or 1.0
        if i in observed:
            return observed[i], 'observed'
        if not diff:
            return 0, 'none (XP difficulty 0)'
        if lvl <= 0:
            return None, 'unknown (level scales with the character)'
        if (lvl, diff) in cell:
            return int(round(cell[(lvl, diff)] * mult / 5.0)) * 5, 'same level and difficulty as observed quests'
        lo = max((l for (l, d) in cell if d == diff and l < lvl), default=None)
        hi = min((l for (l, d) in cell if d == diff and l > lvl), default=None)
        if lo is not None and hi is not None:
            est = cell[(lo, diff)] + (cell[(hi, diff)] - cell[(lo, diff)]) * (lvl - lo) / (hi - lo)
            return int(round(est * mult / 5.0)) * 5, 'estimated between neighbouring levels'
        return None, 'unknown'

    by_quest_text = collections.defaultdict(dict)
    for (qi, kind, text), v in variants.items():
        if text and (kind not in by_quest_text[qi] or (v[0], v[1]) > by_quest_text[qi][kind][0]):
            by_quest_text[qi][kind] = ((v[0], v[1]), text)

    def latin(name):
        return name if name and all(ord(ch) < 0x250 for ch in name) else None

    def who(keys):
        rows = []
        for k in sorted(keys):
            p = people.get(k, {})
            row = {'key': k, 'name': english.get(k) or latin(p.get('name')), 'side': p.get('side'), 'at': p.get('at')}
            if p.get('name') and p['name'] != row['name']:
                row['name_as_recorded'] = p['name']      # what a non-English client called it; kept, just not used as the name
            rows.append(row)
        return rows

    def areas(points):
        by = collections.defaultdict(list)
        for m, x, y, *_ in points:
            by[m].append((x, y))
        rows = [[m, round(sum(x for x, _ in ps) / len(ps), 4), round(sum(y for _, y in ps) / len(ps), 4), len(ps)] for m, ps in by.items()]
        return sorted(rows, key=lambda r: -r[3])[:4]

    def map_of(i):
        """The zone map a quest starts on: where its giver stands, else where it is handed in, else where its objectives moved."""
        for keys, how in ((gives.get(i, ()), 'giver'), (ends.get(i, ()), 'ender')):
            for k in sorted(keys):
                at = people.get(k, {}).get('at')
                if at:
                    return at[0], how
        a = areas(where.get(i, ()))
        return (a[0][0], 'objectives') if a else (None, None)

    facts, texts = [], []
    basis = collections.Counter()
    for i in sorted(set(quests) | set(scan)):
        q, last_build, product = quests.get(i, ({}, None, None))
        sc = scan.get(i, {})
        tv = by_quest_text.get(i, {})
        offer = q.get('description') or tv.get('accept', (0, ''))[1]
        objective = q.get('objectivesText') or tv.get('objectives', (0, ''))[1]
        progress = tv.get('progress', (0, ''))[1]
        completion = q.get('completionText') or tv.get('complete', (0, ''))[1]
        mask = int(q['raceMask'], 16) if q.get('raceMask') else 0
        side = side_of(mask)
        sides = sc.get('sides') or {}
        # Side. Most quests allow every race on paper and are kept to one side by who gives them, so the mask alone settles few.
        played = sorted({o['faction'] for o in turnins.get(i, ()) if o.get('faction')})
        npc_sides = {p['side'] for p in (people.get(k, {}) for k in gives.get(i, set()) | ends.get(i, set())) if p.get('side')}
        refused_only = set(sc.get('refused') or {}) - set(sides)
        if side != 'Both' or (mask and mask != 0xffffffffffffffff):
            side_basis = 'race mask'
        elif len(played) == 2:
            side_basis = 'turned in by both sides'
        elif len(npc_sides) == 1:
            side, side_basis = next(iter(npc_sides)), 'side of the giver or ender'
        elif len(sides) == 1 and refused_only:
            side, side_basis = next(iter(sides)), 'server answers one side only'
        elif len(npc_sides) == 2:
            side_basis = 'givers on both sides'
        elif gives.get(i):
            side_basis = 'giver belongs to neither side'       # a neutral giver's quest is open to both
        else:
            # Turn-ins by one side prove nothing: most recording players are on one side. `turned_in_by` keeps the raw fact.
            side, side_basis = 'Unknown', 'unknown'
        xp, xp_basis = xp_of(i) if q else (None, 'unknown')
        map_id, map_basis = map_of(i)
        live = sc.get('status') == 'described'
        if live and q:
            basis[xp_basis] += 1
        row = {
            'id': i, 'title': q.get('title') or sc.get('title'), 'live': live,
            'scan': {'status': sc.get('status'), 'answered_for': sides or None, 'no_answer_for': sc.get('refused') or None, 'last_build': sc.get('last_build'),
                     'no_answer_in_later_build': nodata_later.get(i)},
            'in_quest_cache': bool(q),
            'level': q.get('level'), 'min_level': q.get('minLevel'), 'side': side, 'side_basis': side_basis, 'turned_in_by': played or None, 'race_mask': q.get('raceMask'),
            'race_scope': races_of(mask)[0], 'races': races_of(mask)[1],
            'alliance_only': bool(mask and mask & ALLIANCE and not mask & HORDE), 'horde_only': bool(mask and mask & HORDE and not mask & ALLIANCE),
            'zone_area_id': q.get('zoneAreaId'), 'category_id': q.get('categoryId'), 'quest_info_id': q.get('questInfoId'), 'quest_type': q.get('questType'),
            'flags': q.get('flags'), 'next_quest_id': q.get('nextQuestId'), 'start_item_id': q.get('startItemId'), 'time_limit_seconds': q.get('timeLimitSeconds'),
            'shareable': shareable.get(i), 'repeatable': i in repeatable or None, 'frequency': frequency.get(i),
            'objectives': [{k: o.get(k) for k in ('type', 'objectId', 'amount') if o.get(k) is not None} for o in q.get('objectives') or []],
            'rewards': q.get('rewards'), 'xp': xp, 'xp_basis': xp_basis, 'kill_estimate': kill_estimate(i, q) if q else None,
            'map_id': map_id, 'map_basis': map_basis,
            'givers': who(gives.get(i, ())), 'enders': who(ends.get(i, ())), 'objective_areas': areas(where.get(i, ())),
            'text': {'offer': bool(offer), 'objective': bool(objective), 'progress': bool(progress), 'completion': bool(completion), 'sig': text_sig(offer, objective)},
            'eg': {'builds_seen': seen.get(i, 0), 'first_build': first.get(i), 'last_build': last_build, 'product': product},
        }
        facts.append(row)
        if offer or objective or progress or completion:
            texts.append({'id': i, 'title': row['title'], 'objective': objective, 'offer': offer, 'progress': progress, 'completion': completion})

    # A quest nobody recorded a position for takes the map most quests of its zone are on.
    zone_maps = collections.defaultdict(collections.Counter)
    for r in facts:
        if r['map_id'] and r['zone_area_id']:
            zone_maps[r['zone_area_id']][r['map_id']] += 1
    for r in facts:
        votes = zone_maps.get(r['zone_area_id'])
        if not r['map_id'] and votes:
            m, n = votes.most_common(1)[0]
            if n * 5 >= sum(votes.values()) * 3:
                r['map_id'], r['map_basis'] = m, 'same zone as placed quests'

    def middle(vals):
        vals = sorted(vals)
        return vals[len(vals) // 2]

    maps = []
    for m, pts in sorted(on_map.items()):
        inst = collections.Counter(p[0] for p in pts).most_common(1)[0][0]
        here = [p for p in pts if p[0] == inst]
        maps.append({'map_id': m, 'instance': inst, 'world_x': round(middle(p[1] for p in here), 1), 'world_y': round(middle(p[2] for p in here), 1), 'positions': len(here)})

    EG.mkdir(parents=True, exist_ok=True)
    dump_jsonl(EG / 'maps.jsonl', maps)
    (EG / 'world-outline.json').write_text(json.dumps({'note': 'Grid cells where any player recorded a position; together they trace the two continents.', 'yards_per_cell': GRID,
                                                       'eastern_kingdoms': sorted(outline[0]), 'kalimdor': sorted(outline[1])}), encoding='utf-8')
    (EG / 'kill-xp-by-level.json').write_text(json.dumps({'note': 'XP for killing an ordinary creature of your own level, most common recorded value per level.',
                                                          'recorded': {str(k): kill_xp[k] for k in sorted(kill_xp)},
                                                          'used': {str(l): round(xp_per_kill(l)) for l in range(1, 64)}, 'typical_quest_drop_rate': round(typical_rate, 3)}, indent=0), encoding='utf-8')
    (EG / 'starts.json').write_text(json.dumps({'note': 'The zone map new characters of each race and side first stood on, as recorded.',
                                                'start_map': {k: v.most_common(1)[0][0] for k, v in sorted(starts.items())}}, indent=1), encoding='utf-8')
    (EG / 'over-level-rules.json').write_text(json.dumps({
        'note': 'Share of full XP paid when the character is N levels above the quest (or the creature killed). Medians of recorded turn-ins and kills. '
                '"used" is the smoothed table: a difference with too few samples keeps the last trusted value.',
        'quest_xp': {'used': quest_falloff, 'measured': quest_seen}, 'kill_xp': {'used': kill_falloff, 'measured': kill_seen}}, indent=1), encoding='utf-8')
    dump_jsonl(EG / 'quests.jsonl', facts)
    dump_jsonl(EG / 'quest-text.jsonl', texts)
    dump_jsonl(EG / 'played-before.jsonl', [before[i] for i in sorted(before)])
    live = [r for r in facts if r['live']]
    summary = {
        'source': 'Efficient Games open data (EG Link output)', 'credit': CREDIT, 'changed': 'merged across client builds; XP worked out from observed turn-ins',
        'commit': (EG_RAW / 'COMMIT').read_text().strip(), 'client_builds': len(builds), 'newest_build': builds[-1][1].name,
        'quest_ids': len(facts), 'server_describes': len(live), 'server_gives_no_answer': sum(r['scan']['status'] == 'noData' for r in facts),
        'described_earlier_but_no_answer_in_a_later_build': len(nodata_later),
        'live_in_quest_cache': sum(r['in_quest_cache'] for r in live),
        'live_text': {k: sum(r['text'][k] for r in live) for k in ('offer', 'objective', 'progress', 'completion')},
        'live_with_no_dialogue': sum(not (r['text']['offer'] or r['text']['progress'] or r['text']['completion']) for r in live),
        'live_race_scope': dict(collections.Counter(r['race_scope'] for r in live)),
        'live_quests_per_race': dict(collections.Counter(n for r in live for n in r['races'] or []).most_common()),
        'live_side': dict(collections.Counter(r['side'] for r in live)), 'live_side_basis': dict(collections.Counter(r['side_basis'] for r in live)),
        'live_xp_basis': dict(basis), 'xp_cells_observed': len(cell), 'zero_difficulty_quests_that_paid_xp': zero_difficulty_paid,
        'live_with_a_known_giver': sum(bool(r['givers']) for r in live), 'live_with_a_giver_position': sum(any(g['at'] for g in r['givers']) for r in live),
        'live_with_a_known_ender': sum(bool(r['enders']) for r in live), 'live_with_objective_positions': sum(bool(r['objective_areas']) for r in live),
        'quests_with_play_order_observations': len(before),
        'quests_whose_xp_differs_on_the_newest_build': len(retuned),
        'retuned_examples': [{'id': i, 'title': quests[i][0].get('title'), 'was': a, 'now': b} for i, (a, b) in sorted(retuned.items())[:8]],
        'live_with_a_kill_estimate': sum(bool(r['kill_estimate']) for r in live),
        'kill_estimate_basis': dict(collections.Counter(b for r in live if r['kill_estimate'] for b in r['kill_estimate']['basis'])),
        'live_quest_xp_total': sum(r['xp'] or 0 for r in live), 'live_kill_xp_total': sum(r['kill_estimate']['xp'] for r in live if r['kill_estimate']),
        'kill_xp_levels_recorded': len(kill_xp), 'typical_quest_drop_rate': round(typical_rate, 3),
        'live_placed_on_a_map': dict(collections.Counter(r['map_basis'] or 'not placed' for r in live)),
        'maps': len(maps), 'outline_cells': {'eastern_kingdoms': len(outline[0]), 'kalimdor': len(outline[1])},
    }
    (EG / 'summary.json').write_text(json.dumps(summary, indent=1), encoding='utf-8')
    for k, v in summary.items():
        print(f'{k}: {v}')


if __name__ == '__main__':
    main()
