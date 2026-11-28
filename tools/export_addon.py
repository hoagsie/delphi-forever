"""Write the addon's data file, addon/Delphi/Data.lua, from the catalogue.

Only facts and our own keys go in: levels, XP, sides, map ids and positions, chain order, and which picks a story matches.
No quest names, no zone names, no quest text: the game supplies names at run time. Reads data/final, data/eg, data/topics.json
and data/assumptions/xp-to-level.json.

Licence: the catalogue holds facts from QuestieDB (GPLv3) as well as Efficient Games (CC BY 4.0), so Data.lua and the addon
are GPLv3. Both credits are written into the file.
"""
import collections
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import BASE, CREDIT, DATA, EG, FINAL, JUNK, load_jsonl, norm  # noqa: E402

OUT = BASE / 'addon' / 'Delphi'
SIDE = {'Alliance': 'A', 'Horde': 'H', 'Both': 'B', 'Unknown': 'U'}
# One colour per mood, as in the mockup, as red, green, blue from 0 to 1.
MOOD_HEX = {'mystery': '5fb3a8', 'spooky': '9482dc', 'sad': '6f9fd6', 'heartwarming': 'e39770', 'funny': 'e2c355', 'dark_comedy': 'b9944a', 'heroic': 'dc7262',
            'trial': '9fb07e', 'romantic': 'dd88ad', 'twist': 'ae8bd8', 'villainous': 'b85a54'}
MOOD_COLOR = {'m:' + k: [round(int(h[i:i + 2], 16) / 255, 3) for i in (0, 2, 4)] for k, h in MOOD_HEX.items()}


def lua(v):
    if v is None:
        return 'nil'
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, float):
        return repr(round(v, 4))
    if isinstance(v, int):
        return str(v)
    if isinstance(v, str):
        s = json.dumps(v, ensure_ascii=False)
        assert all(ord(ch) < 128 for ch in s), f'non-ASCII string for Lua: {v!r}'
        return s
    if isinstance(v, (list, tuple)):
        return '{' + ','.join(lua(x) for x in v) + '}'
    if isinstance(v, dict):
        parts = []
        for k, x in v.items():
            if x is None:
                continue
            key = f'[{k}]' if isinstance(k, int) else (k if k.isidentifier() else f'[{json.dumps(k)}]')
            parts.append(f'{key}={lua(x)}')
        return '{' + ','.join(parts) + '}'
    raise TypeError(type(v))


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    quests = {q['id']: q for q in load_jsonl(FINAL / 'quests.jsonl')}
    chains = load_jsonl(FINAL / 'chains.jsonl')
    topics = json.loads((DATA / 'topics.json').read_text(encoding='utf-8'))
    curve = json.loads((DATA / 'assumptions/xp-to-level.json').read_text(encoding='utf-8'))
    rules = json.loads((EG / 'over-level-rules.json').read_text(encoding='utf-8'))
    starts = json.loads((EG / 'starts.json').read_text(encoding='utf-8'))['start_map']
    summary = json.loads((EG / 'summary.json').read_text(encoding='utf-8'))
    # Quests that hand out a recipe or teach a skill of a profession (tools/build_professions.py): on the road of a character
    # who has that profession, whatever their picks.
    prof_table = json.loads((FINAL / 'professions.json').read_text(encoding='utf-8')) if (FINAL / 'professions.json').exists() else {}
    quest_recipes = {int(k): v for k, v in (prof_table.get('quest_recipes') or {}).items()}

    def side(q):
        """A settled side as it is. A hint of one side is taken (the worst it can do is hide a quest); a hint of "both sides"
        is not, since a wrong one would send a character to a quest they cannot take: that stays unknown."""
        f = q['facts']
        if f['side'] != 'Unknown':
            return SIDE[f['side']]
        return SIDE[f['side_hint']] if f.get('side_hint') in ('Alliance', 'Horde') else 'U'

    def facet_keys(tags):
        out = []
        for facet, ts in (tags or {}).items():
            for t in ts:
                if t['w'] != 'main':
                    continue
                if facet == 'place':
                    out.append('place:' + t['name'].strip().lower())
                elif t['v'] != 'other':
                    out.append(f"{facet}:{t['v']}")
        return out

    # Only keys some pick can match are worth shipping.
    wanted = {k for _, k in topics['moods']} | {k for _, picks in topics['topics'] for _, ks in picks for k in ks}
    key_list = sorted(wanted)
    key_index = {k: n + 1 for n, k in enumerate(key_list)}
    idx = lambda keys: sorted({key_index[k] for k in keys if k in key_index}) or None

    # Copies of one quest for different races share a title; the addon shows one of them. `v` names the group.
    title_group = {}
    def group(q):
        return title_group.setdefault(norm(q['title']), len(title_group) + 1)

    out_chains, chain_of = {}, {}
    for c in chains:
        if not c['reading']:
            continue
        cid = int(c['chain_id'].split(':')[1])
        ids = c['quest_ids']
        classes = collections.Counter(quests[i]['required']['class']['classes'][0] for i in ids if 'class' in quests[i]['required'])
        keys = ['m:' + m for m, v in c['mood_profile'].items() if v['role'] != 'passing'] + ['s:' + s for s, v in c['subject_profile'].items() if v['role'] != 'passing'] + facet_keys(c['facets'])
        kinds = [k for k in c['required_kinds'] if k != 'access']
        # A story belongs to a side as a whole. One with Alliance steps and no Horde steps is an Alliance story, and its
        # either-side steps are not on offer to a Horde character, who could never reach them. M: steps for both sides.
        sides = {side(quests[i]) for i in ids}
        hard = sides & {'A', 'H'}
        # A class's own chain: one class has at least half its quests. (A chain whose steps come in a copy per class, as
        # the dungeon-set hand-ins do, is everyone's story; each copy carries its own class limit.)
        out_chains[cid] = {'k': idx(keys), 'cls': (classes.most_common(1)[0][0] if classes and classes.most_common(1)[0][1] * 2 >= len(ids) else None),
                           'skip': ('feature' in kinds or 'mount' in kinds) or None,
                           'sd': 'M' if len(hard) == 2 else next(iter(hard)) if hard else 'B' if 'B' in sides else 'U'}
        # A chain with a profession's quest in it is wanted whole by a character of that profession: the game will not
        # offer the quest without the steps before it.
        profs = sorted({quest_recipes.get(i) or (quests[i]['required'].get('profession') or {}).get('profession') for i in ids} - {None})
        out_chains[cid]['rr'] = profs or None
        for n, i in enumerate(ids, 1):
            chain_of[i] = (cid, n)

    def pickup(q):
        for g in q['facts']['givers']:
            at = g.get('at')
            if at and at[1] is not None:
                return [at[0], round(at[1], 4), round(at[2], 4)]          # the zone map and where on it, 0 to 1
        return None

    def inside(q):
        """True when the pick-up spot is a dungeon's way in and the giver stands inside."""
        for g in q['facts']['givers']:
            at = g.get('at')
            if at and at[1] is not None:
                return bool(g.get('inside'))
        return False

    def giver(q):
        """The id of the creature that gives the quest at its pick-up spot. Its name is not shipped; the game is asked for it."""
        for g in q['facts']['givers']:
            at = g.get('at')
            if at and at[1] is not None:
                kind, _, number = str(g.get('key') or '').partition(':')
                return int(number) if kind == 'npc' and number.isdigit() else None
        return None

    DROP = {'creature': 1, 'creatures': 2, 'found': 3, 'reward': 4}

    def spot_giver(q):
        return next((g for g in q['facts']['givers'] if g.get('at') and g['at'][1] is not None), None)

    def drop(q):
        """For a quest that starts from an item, what its pick-up spot is: (1 one creature drops it, 2 creatures around there
        drop it, 3 it lies there, 4 another quest rewards it and is handed in there; the creature's id for 1).
        (None, None) for a quest someone gives."""
        for g in q['facts']['givers']:
            at = g.get('at')
            if at and at[1] is not None:
                if not g.get('drop'):
                    return None, None
                kind, _, number = str(g['key']).partition(':')[2].partition(':')
                return DROP[g['drop']], int(number) if kind == 'npc' and number.isdigit() else None
        return None, None

    def area(q):
        """Where a start item drops, when it is wider than a spot: an envelope [x1, y1, x2, y2, ...] around each group of
        its sources, on the pick-up spot's map."""
        g = next((g for g in q['facts']['givers'] if g.get('at') and g['at'][1] is not None), None)
        return [[round(v, 3) for v in poly] for poly in g['area']] if g and g.get('area') else None

    # Craftsman's Writs are crafting orders for reputation at level 60, from a writ nothing on record says how to get: not
    # part of a road to 60. They stay in the catalogue; they are only left off the road.
    WRIT = re.compile(r"^Craftsman's Writ\b")
    out_quests, counts = {}, collections.Counter()
    for i, q in sorted(quests.items()):
        f, r, req = q['facts'], q['reading'], q['required']
        if JUNK.search(q['title'] or ''):
            continue
        if WRIT.match(q['title'] or ''):
            counts['left off: Craftsman\'s Writ'] += 1
            continue
        row = {'l': f['level'] or f['min_level'] or 0, 'm': f['min_level'] or None, 's': side(q), 'r': f['races'], 'x': f['xp'] or None,
               'k': (f['kill_estimate'] or {}).get('xp') or None, 'z': f['map_id'], 'p': pickup(q), 'gv': giver(q), 'v': group(q),
               'cl': f.get('classes') or None,                         # the classes that may take it, where it is limited
               'pi': 1 if inside(q) else None,                         # p is a dungeon's way in; the giver is inside
               'dr': drop(q)[0], 'dn': drop(q)[1],                     # p is where its start item drops or lies; dn drops it
               'ar': area(q),                                          # and the envelopes of where it drops, on p's map
               'dq': (spot_giver(q) or {}).get('reward'),             # dr=4: the quest that rewards the start item
               'dc': 1 if (spot_giver(q) or {}).get('container') else None,   # it comes inside another item, which drops at p
               'az': 1 if (q['facts'].get('drop_area') or {}).get('wide') and area(q) else None,   # that area is most of the zone
               'po': f.get('pre_one'), 'pa': f.get('pre_all'),         # done before it is offered: one of po, all of pa
               'ex': f.get('exclusive_to') or None}                    # taking any of these closes this one (trimmed below)
        kinds = {k: v for k, v in req.items() if k != 'access'}
        if i in quest_recipes and 'profession' not in req:
            row['rr'] = quest_recipes[i]                             # rewards a recipe of this profession
        if i in chain_of:
            row['c'], row['o'] = chain_of[i]
            counts['in a chain'] += 1
        if kinds:
            row.update({'rc': req['class']['classes'][0] if 'class' in req else None, 'rt': req.get('class', {}).get('tier'), 'rm': req.get('mount', {}).get('tier'),
                        'rp': req.get('profession', {}).get('profession'), 'ro': req.get('profession', {}).get('optional') or None, 'rf': req.get('feature', {}).get('step'),
                        # The quest the game says follows this one. Two same-named quests of one chain are parts of a series
                        # if one leads to the other, and copies for different races if neither does.
                        'n': f.get('next_quest_id') or None})
            counts['minimum bar'] += 1
        elif i not in chain_of:
            if not r or f['repeatable'] or f['quest_info_id'] == 41:
                continue
            weight = r.get('narrative_weight')
            keys = (['m:' + m for m in r.get('moods') or []] if weight in ('story', 'story_errand') else []) \
                + (['s:' + s for s in r.get('subjects') or []] if weight != 'plain_work' else []) + facet_keys(q['facets'])
            row['g'] = idx(keys)
            if not row['g'] and not f.get('joined_group') and not row.get('rr'):
                continue                                             # (a quest split out of a chain is kept: it may be followed)
            counts['standalone'] += 1
        if not row['l']:
            continue
        out_quests[i] = row

    # Joined stories: the parts a reader split one chain into. Each part is told the keys of the other parts (`jk`), so the
    # addon can bring it along when another part matches the picks and the player has asked it to follow joined stories.
    groups = collections.defaultdict(list)
    for c in chains:
        cid = int(c['chain_id'].split(':')[1])
        if c.get('joined_group') and cid in out_chains:
            groups[c['joined_group']].append((out_chains[cid], set(out_chains[cid]['k'] or [])))
    for i, row in out_quests.items():
        group = quests[i]['facts'].get('joined_group')
        if group and i not in chain_of:
            groups[group].append((row, set(row.get('g') or [])))
    for parts in groups.values():
        for n, (target, own) in enumerate(parts):
            others = set().union(*[k for m, (_, k) in enumerate(parts) if m != n]) - own
            target['jk'] = sorted(others) or None
    print('joined stories:', len(groups), 'groups,', sum(len(p) for p in groups.values()), 'parts shipped')
    for row in out_quests.values():
        if row.get('ex'):
            row['ex'] = [x for x in row['ex'] if x in out_quests] or None
    maps = {m['map_id']: [m['instance'], round(m['world_x']), round(m['world_y'])] for m in load_jsonl(EG / 'maps.jsonl')}
    # A zone no player's client has recorded a position in (Silithus) has no centre from Efficient Games. QuestieDB records
    # each zone map's edges in world yards; the middle of those stands in, so the route can tell how far away the zone is.
    used = {r['z'] for r in out_quests.values() if r.get('z')} | {r['p'][0] for r in out_quests.values() if r.get('p')}
    bounds = DATA / 'raw' / 'questiedb' / 'data' / 'Forever' / 'conversion.json'
    if bounds.exists():
        for t in json.loads(bounds.read_text(encoding='utf-8'))['geometry']['transforms']:
            b = t.get('target_bounds')
            if t['ui_map_id'] in used and t['ui_map_id'] not in maps and b:
                maps[t['ui_map_id']] = [t['map_id'], round((b['top'] + b['bottom']) / 2), round((b['left'] + b['right']) / 2)]
    print('zone maps quests are on but with no centre on record:', sorted(used - set(maps)))
    data = {
        'credit': CREDIT + ' Changed: merged across game builds and reduced to facts; classifications are our own.'
                  ' Quest givers, their positions, sides and races from QuestieDB (https://github.com/Questie/QuestieDB), GPLv3.'
                  ' Delphi is free software under the GNU General Public License, version 3.',
        'questieCommit': (DATA / 'raw' / 'questiedb' / 'COMMIT').read_text().strip()[:10] if (DATA / 'raw' / 'questiedb' / 'COMMIT').exists() else None,
        'gameBuild': summary['newest_build'], 'dataCommit': summary['commit'][:10],
        'need': [curve['xp_to_next'][str(l)] for l in range(1, 60)],
        'questRule': [rules['quest_xp']['used'][str(d)] for d in range(16)], 'killRule': [rules['kill_xp']['used'][str(d)] for d in range(16)],
        'starts': starts, 'maps': maps, 'keys': key_list,
        'moods': [[label, key_index[k], MOOD_COLOR.get(k)] for label, k in topics['moods']],
        'topics': [[title, [[label, [key_index[k] for k in ks]] for label, ks in picks]] for title, picks in topics['topics']],
        'chains': out_chains,
        # Quests in the catalogue that are not shipped (no level on record, or not yet read): ids only, so the scrape can ask
        # the game about them too.
        'others': sorted(i for i, q in quests.items() if i not in out_quests and not JUNK.search(q['title'] or '')),
    }
    # Where each tier of a profession is learned (tools/build_professions.py). Only sources we can place are shipped.
    prof_file = FINAL / 'professions.json'
    if prof_file.exists():
        table = json.loads(prof_file.read_text(encoding='utf-8'))
        how = {'trainer': 't', 'book': 'b', 'quest': 'q'}
        side_of = {'Alliance': 'A', 'Horde': 'H', 'Both': 'B'}
        data['professions'] = {}
        for name, v in table['professions'].items():
            tiers = []
            for tier in ('Journeyman', 'Expert', 'Artisan'):
                x = v['tiers'][tier]
                srcs = [{'s': side_of.get(s.get('side'), 'U'), 'h': how[s['how']], 'n': s['npc'] if isinstance(s.get('npc'), int) else None, 'q': s.get('quest'),
                         'c': s.get('cost'), 'p': [s['at'][0], round(s['at'][1], 4), round(s['at'][2], 4)], 'pi': 1 if s.get('at_basis') == 'dungeon entrance' else None}
                        for s in x['sources'] if s.get('at')]
                tiers.append({'t': tier, 'cap': table['caps'][tier], 'sk': x['needs_skill'], 'lv': x['needs_level'] or None, 'src': srcs})
            data['professions'][name] = tiers
        print('professions:', len(data['professions']), '| sources shipped:', sum(len(t['src']) for v in data['professions'].values() for t in v))
        # Recipes: what trainers teach (by spell id) and recipe items (by item id), each with where to get it. Quests are kept
        # only if the quest itself is shipped. `npcs` says where each trainer and seller stands and whose side they are on.
        side_code = {'Alliance': 'A', 'Horde': 'H', 'Both': 'B'}
        data['recipes'] = {}
        used_npcs = set()
        for name, rows in (table.get('recipes') or {}).items():
            out_rows = []
            for r in rows:
                qs = [q for q in r.get('quests') or [] if q in out_quests]
                row = {'i': r.get('spell'), 'it': r.get('item'), 'sk': r.get('skill'), 'lv': r.get('level'), 'c': r.get('cost'), 't': r.get('trainers') or None,
                       'v': r.get('vendors') or None, 'q': qs or None, 'd': 1 if r.get('drops') else None}
                if row['t'] or row['v'] or row['q']:
                    out_rows.append(row)
                    used_npcs |= set(row['t'] or []) | set(row['v'] or [])
            data['recipes'][name] = out_rows
        data['npcs'] = {int(i): [v['at'][0], round(v['at'][1], 4), round(v['at'][2], 4), side_code.get(v.get('side'), 'U'), 1 if v.get('inside') else 0]
                        for i, v in (table.get('npcs') or {}).items() if int(i) in used_npcs}
        print('recipes shipped:', sum(len(v) for v in data['recipes'].values()), '| trainers and sellers placed:', len(data['npcs']))
    OUT.mkdir(parents=True, exist_ok=True)
    lines = ['-- Generated by tools/export_addon.py. Do not edit by hand.', '-- ' + data['credit'], '-- See LICENSE.md and NOTICE.md.', 'local _, D = ...', 'D.data = ' + lua(data), 'D.data.quests = {']
    lines += [f'[{i}]={lua(row)},' for i, row in out_quests.items()]
    lines.append('}')
    (OUT / 'Data.lua').write_text('\n'.join(lines) + '\n', encoding='utf-8')
    size = (OUT / 'Data.lua').stat().st_size
    print(f"Data.lua: {len(out_quests)} quests ({dict(counts)}), {len(out_chains)} chains, {len(key_list)} keys, {len(maps)} maps, {size / 1024:.0f} KB")
    print('with a pick-up spot:', sum(bool(r.get('p')) for r in out_quests.values()), '| side', dict(collections.Counter(r['s'] for r in out_quests.values())))


if __name__ == '__main__':
    main()
