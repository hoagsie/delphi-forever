"""Where each tier of a profession is learned: data/final/professions.json.

  python -I tools/build_professions.py

Sources, in order of trust:
  observed   Efficient Games: the trainers players' Forever clients opened, what each offered to teach and for how much
             (trainers.json), and what vendors were seen selling (vendors.json), each with a position.
  questie    QuestieDB: who sells an item (its vendor lists name every one of the three book sellers that were observed),
             and trainers nobody has opened yet, known by their title. A title is used only by a rule the observed
             trainers bear out; the script prints how well each rule holds and uses none that fails once.

What the observations show (2026-11-27):
  * Crafting professions rise by trainers. A trainer's title runs one tier above what it teaches: a "Master Blacksmith"
    teaches up to Artisan, an "Artisan Blacksmith" up to Expert, an "Expert" up to Journeyman.
  * Gathering trainers teach every tier.
  * Cooking, First Aid and Fishing trainers stop at Journeyman. Expert is a book bought from one vendor per side, and
    Artisan comes from a quest (those quests are in the catalogue as profession quests).
Riding is left out: mounts have their own quests.

Recipes (2026-11-27), for a panel that breaks things down by profession, and so that a recipe that comes from a quest can be
put on the journey:
  * what trainers teach: every recipe a trainer was observed offering, with the skill and level it needs and its price;
  * recipe items (the game's item class 9; its sub-class says which profession): who sells each, from QuestieDB's vendor
    lists and from what vendors were observed selling; which quests give one; whether it also drops as loot;
  * quests that reward a recipe or teach a skill, and for which profession, so the addon can put them on the road of a
    character who has that profession.
Names are not kept for the addon: it asks the game for a recipe's name by its spell or item id.
"""
import collections
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import DATA, FINAL, load_jsonl  # noqa: E402
from heal import FRIENDLY, Sources  # noqa: E402

TIERS = ['Apprentice', 'Journeyman', 'Expert', 'Artisan']
CAP = {'Apprentice': 75, 'Journeyman': 150, 'Expert': 225, 'Artisan': 300}
# The word a trainer's service or title uses -> the profession's name as the game shows it.
WORD = {'Alchemist': 'Alchemy', 'Alchemy': 'Alchemy', 'Blacksmith': 'Blacksmithing', 'Blacksmithing': 'Blacksmithing', 'Cook': 'Cooking', 'Cooking': 'Cooking',
        'Enchanting': 'Enchanting', 'Enchanter': 'Enchanting', 'Engineer': 'Engineering', 'Engineering': 'Engineering', 'First Aid': 'First Aid',
        'Fishing': 'Fishing', 'Herbalism': 'Herbalism', 'Herbalist': 'Herbalism', 'Leatherworking': 'Leatherworking', 'Leatherworker': 'Leatherworking',
        'Mining': 'Mining', 'Miner': 'Mining', 'Skinning': 'Skinning', 'Skinner': 'Skinning', 'Tailoring': 'Tailoring', 'Tailor': 'Tailoring'}
CRAFT = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring'}
GATHER = {'Herbalism', 'Mining', 'Skinning'}
SECONDARY = {'Cooking', 'First Aid', 'Fishing'}
SERVICE = re.compile(r'^(Apprentice|Journeyman|Expert|Artisan) (.+)$')
CRAFT_TITLE = re.compile(r'^(Journeyman|Expert|Artisan|Master) (Alchemist|Blacksmith|Enchanter|Engineer|Leatherworker|Tailor)$')
GATHER_TITLE = re.compile(r'^(Herbalism Trainer|Herbalist|Mining Trainer|Miner|Skinning Trainer|Skinner)$')
BOOK = re.compile(r'^Expert (Cookbook|First Aid|Fishing)')
BOOK_OF = {'Cookbook': 'Cooking', 'First Aid': 'First Aid', 'Fishing': 'Fishing'}
# The game's sub-classes of a recipe item (item class 9).
ITEM_SUB = {1: 'Leatherworking', 2: 'Tailoring', 3: 'Engineering', 4: 'Blacksmithing', 5: 'Cooking', 6: 'Alchemy', 7: 'First Aid', 8: 'Enchanting', 9: 'Fishing'}


def services(row):
    sv = row.get('services') or []
    for s in (sv.values() if isinstance(sv, dict) else [e[1] if isinstance(e, list) else e for e in sv]):
        if isinstance(s, dict):
            yield s


def entries(row):
    ents = row.get('entries') or []
    for e in (ents.values() if isinstance(ents, dict) else [x[1] if isinstance(x, list) else x for x in ents]):
        if isinstance(e, dict):
            yield e


def build_recipes(src, newest_trainers, newest_vendors, place, side):
    """(recipes by profession, the NPCs they refer to, quests that give a recipe or teach a skill)."""
    people = {}

    def person(npc):
        """Remember where an NPC stands; False if we cannot place it (then it is no use as a place to go)."""
        if npc not in people:
            at, basis = place('npc', npc)
            people[npc] = {'at': at, 'side': side(npc), 'inside': basis == 'dungeon entrance'} if at else None
        return people[npc] is not None

    # ---- what trainers teach. Every build is read (a trainer's newest record may be from a client in another language),
    # and a recipe's profession is the one its English records name, else that of the trainers who teach it.
    by_spell = collections.defaultdict(lambda: {'skill': collections.Counter(), 'rank': collections.Counter(), 'level': collections.Counter(), 'cost': [], 'who': set()})
    trainer_prof = collections.defaultdict(collections.Counter)
    for b in sorted((DATA / 'raw/eg-link/repo/data').glob('*/*')):
        f = b / 'trainers.json'
        if not f.exists():
            continue
        for i, row in (json.loads(f.read_text(encoding='utf-8')).get('trainers') or {}).items():
            i = int(i)
            for s in services(row):
                name = s.get('name') or ''
                tier = SERVICE.match(name)
                prof = WORD.get(s.get('skill')) or (tier and WORD.get(tier.group(2)))
                if prof:
                    trainer_prof[i][prof] += 1
                if tier or not s.get('spellId') or 'Riding' in name:
                    continue
                r = by_spell[s['spellId']]
                r['who'].add(i)
                if prof:
                    r['skill'][prof] += 1
                if s.get('skillRank') is not None:
                    r['rank'][s['skillRank']] += 1
                r['level'][s.get('level') or 0] += 1
                if s.get('costs'):
                    r['cost'].append(max(s['costs'].values()))      # the price before any discount for standing
    out = collections.defaultdict(list)
    taught = {}
    for spell, r in by_spell.items():
        prof = r['skill'].most_common(1)[0][0] if r['skill'] else None
        if not prof:
            votes = collections.Counter(trainer_prof[i].most_common(1)[0][0] for i in r['who'] if trainer_prof[i])
            prof = votes.most_common(1)[0][0] if votes else None
        if not prof or not r['rank']:
            continue
        who = sorted(i for i in r['who'] if person(i))
        taught[spell] = prof
        out[prof].append({'spell': spell, 'skill': r['rank'].most_common(1)[0][0], 'level': r['level'].most_common(1)[0][0] or None,
                          'cost': max(r['cost']) if r['cost'] else None, 'trainers': who, 'basis': 'observed'})

    # ---- recipe items: who sells them, which quests give them, whether they drop
    seen_selling = collections.defaultdict(dict)                  # item -> npc -> price
    for b in sorted((DATA / 'raw/eg-link/repo/data').glob('*/*')):
        f = b / 'vendors.json'
        if f.exists():
            for v, row in (json.loads(f.read_text(encoding='utf-8')).get('vendors') or {}).items():
                for e in entries(row):
                    if e.get('itemId'):
                        seen_selling[e['itemId']][int(v)] = max((e.get('costs') or {'': None}).values()) if e.get('costs') else None
    quests = {q['id']: q for q in load_jsonl(FINAL / 'quests.jsonl')}
    gives = collections.defaultdict(set)                          # item -> quests of ours that hand it out
    for i, q in quests.items():
        rw = q['facts'].get('rewards') or {}
        for e in (rw.get('items') or []) + (rw.get('choices') or []):
            gives[e.get('itemId')].add(i)
    check, n_items, loot_only = collections.Counter(), 0, collections.Counter()
    quest_recipes = {}
    for it in load_jsonl(QUESTIE_ITEMS) if QUESTIE_ITEMS.exists() else []:
        prof = ITEM_SUB.get(it.get('sub'))
        if not prof or BOOK.match(it.get('name') or ''):
            continue                                              # the three Expert books are tiers, handled above
        observed = seen_selling.get(it['id'], {})
        for npc in observed:
            check[npc in it['vendors']] += 1                      # does QuestieDB's list name the sellers that were observed?
        sellers = sorted(n for n in set(it['vendors']) | set(observed) if person(n))
        from_quests = sorted(q for q in set(it['quests']) | gives.get(it['id'], set()) if q in quests)
        drops = bool(it['npc_drops'] or it['object_drops'] or it['item_drops'])
        for q in from_quests:
            quest_recipes[q] = prof
        if not sellers and not from_quests:
            loot_only[prof] += drops
            continue
        n_items += 1
        cost = [c for c in observed.values() if c]
        out[prof].append({'item': it['id'], 'vendors': sellers, 'quests': from_quests, 'drops': drops or None, 'cost': max(cost) if cost else None,
                          'basis': 'observed' if observed else 'vendor list (QuestieDB)'})
    # ---- quests whose reward teaches something of a profession (a recipe, or a tier)
    for i, q in quests.items():
        spell = (q['facts'].get('rewards') or {}).get('spellId')
        prof = (q['required'].get('profession') or {}).get('profession') or taught.get(spell)
        if spell and prof:
            quest_recipes.setdefault(i, prof)
    for prof in out:
        out[prof].sort(key=lambda r: (r.get('skill') is None, r.get('skill') or 0, r.get('spell') or r.get('item')))
    print(f"\nrecipes: {sum(1 for v in out.values() for r in v if r.get('spell'))} taught by trainers, {n_items} items with a seller or a quest; "
          f"{sum(loot_only.values())} more only drop as loot")
    print(f"  observed sellers that QuestieDB's vendor lists also name: {check[True]} of {check[True] + check[False]}")
    print('  per profession (trainer recipes, items):', {p: (sum(1 for r in v if r.get('spell')), sum(1 for r in v if r.get('item'))) for p, v in sorted(out.items())})
    print(f'  quests that give a recipe or teach a skill: {len(quest_recipes)}', dict(collections.Counter(quest_recipes.values()).most_common()))
    placed = {str(i): {'at': v['at'][:3], 'side': v['side'], 'inside': v['inside'] or None} for i, v in people.items() if v}
    print(f'  NPCs referred to and placed: {len(placed)}; not placed (left out): {sum(1 for v in people.values() if v is None)}')
    return {p: out[p] for p in sorted(out)}, placed, {str(k): v for k, v in sorted(quest_recipes.items())}


QUESTIE_ITEMS = DATA / 'questie' / 'recipe-items.jsonl'


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    src = Sources()
    trainers, vendors = {}, {}
    for b in sorted((DATA / 'raw/eg-link/repo/data').glob('*/*')):
        for name, key, store in (('trainers.json', 'trainers', trainers), ('vendors.json', 'vendors', vendors)):
            f = b / name
            if f.exists():
                for i, row in (json.loads(f.read_text(encoding='utf-8')).get(key) or {}).items():
                    store[int(i)] = row

    def place(kind, ident):
        at, basis, _ = src.spot(kind, ident, None)
        return at, basis

    def side(ident):
        return FRIENDLY.get((src.npcs.get(ident) or {}).get('friendly')) or ('Both' if (src.npcs.get(ident) or {}).get('friendly') == 'AH' else None)

    out = {p: {'tiers': {t: {'needs_skill': None, 'needs_level': None, 'sources': []} for t in TIERS[1:]}} for p in sorted(CRAFT | GATHER | SECONDARY)}
    seen_top, needs = {}, collections.defaultdict(collections.Counter)

    # ---- observed trainers
    for i, row in sorted(trainers.items()):
        for s in services(row):
            m = SERVICE.match(s.get('name') or '')
            prof = m and WORD.get(m.group(2))
            if not prof:
                continue
            tier = m.group(1)
            seen_top[i] = max(seen_top.get(i, 0), TIERS.index(tier))
            needs[prof, tier][(s.get('skillRank'), s.get('level'))] += 1
            if tier == 'Apprentice':
                continue
            at, basis = place('npc', i)
            cost = min((s.get('costs') or {'': None}).values()) if s.get('costs') else None
            out[prof]['tiers'][tier]['sources'].append({'how': 'trainer', 'npc': i, 'name': row.get('name'), 'side': side(i), 'at': at, 'at_basis': basis,
                                                       'cost': cost, 'basis': 'observed'})
    for (prof, tier), c in needs.items():
        if tier != 'Apprentice':
            (skill, level), _ = c.most_common(1)[0]
            out[prof]['tiers'][tier]['needs_skill'], out[prof]['tiers'][tier]['needs_level'] = skill, level

    # ---- the title rules, held against the observed trainers
    rule = collections.Counter()
    for i, top in seen_top.items():
        title = (src.npcs.get(i) or {}).get('sub') or ''
        m = CRAFT_TITLE.match(title)
        if m:
            titled = ['Journeyman', 'Expert', 'Artisan', 'Master'].index(m.group(1))        # one above what it teaches
            rule['a crafting trainer teaches up to the tier below its title', TIERS[top] == TIERS[titled]] += 1
        elif GATHER_TITLE.match(title):
            rule['a gathering trainer teaches every tier', TIERS[top] == 'Artisan'] += 1
    print('the title rules against observed trainers:')
    holds = {}
    for name in sorted({k for k, _ in rule}):
        good, bad = rule[name, True], rule[name, False]
        holds[name] = bad == 0 and good >= 10
        print(f"  {name}: holds for {good}, fails for {bad} -> {'used' if holds[name] else 'NOT used'}")

    # ---- trainers nobody has opened, by title
    have = {(p, t, s['npc']) for p, v in out.items() for t, x in v['tiers'].items() for s in x['sources']}
    added = collections.Counter()
    for i, n in src.npcs.items():
        title = n.get('sub') or ''
        m = CRAFT_TITLE.match(title)
        teaches = []
        if m and holds.get('a crafting trainer teaches up to the tier below its title'):
            top = ['Journeyman', 'Expert', 'Artisan', 'Master'].index(m.group(1))
            teaches = [(WORD[m.group(2)], t) for t in TIERS[1:top + 1]]
        elif GATHER_TITLE.match(title) and holds.get('a gathering trainer teaches every tier'):
            teaches = [(WORD[title.split()[0]], t) for t in TIERS[1:]]
        for prof, tier in teaches:
            if (prof, tier, i) in have:
                continue
            at, basis = place('npc', i)
            if not at:
                continue                                              # a trainer we cannot place guides nobody
            out[prof]['tiers'][tier]['sources'].append({'how': 'trainer', 'npc': i, 'name': n.get('name'), 'side': side(i), 'at': at, 'at_basis': basis,
                                                       'cost': None, 'basis': f'title "{title}" (QuestieDB), by the rule above'})
            added[tier] += 1
    print('trainers added by title:', dict(added))

    # ---- books: Expert for Cooking, First Aid and Fishing
    items = DATA / 'raw/questiedb/data/Forever/foreverItemDB.lua'
    sellers = collections.defaultdict(dict)               # profession -> npc -> source row
    book_item = {}
    for i, row in sorted(vendors.items()):
        ents = row.get('entries') or []
        for e in (ents.values() if isinstance(ents, dict) else [x[1] if isinstance(x, list) else x for x in ents]):
            m = isinstance(e, dict) and BOOK.match(e.get('name') or '')
            if m:
                prof = BOOK_OF[m.group(1)]
                at, basis = place('npc', i)
                book_item[prof] = e.get('itemId')
                sellers[prof][i] = {'how': 'book', 'item': e.get('itemId'), 'npc': i, 'name': row.get('name'), 'side': side(i), 'at': at, 'at_basis': basis,
                                    'cost': min((e.get('costs') or {'': None}).values()) if e.get('costs') else None, 'basis': 'observed'}
    checked = collections.Counter()
    if items.exists():
        for m in re.finditer(r"^\[(\d+)\] = \{'(Expert [^']*)',(.*)\},?\s*$", items.read_text(encoding='utf-8'), flags=re.M):
            b = BOOK.match(m.group(2))
            lists = re.findall(r'\{([\d,]+)\}', m.group(3))
            if not b or not lists:
                continue
            prof = BOOK_OF[b.group(1)]
            listed = [int(x) for x in lists[-1].split(',')]            # the vendors are the last list in the row
            for npc in sellers[prof]:
                checked[npc in listed] += 1                           # is every observed seller in QuestieDB's list?
            for npc in listed:
                if npc not in sellers[prof]:
                    at, basis = place('npc', npc)
                    sellers[prof][npc] = {'how': 'book', 'item': int(m.group(1)), 'npc': npc, 'name': (src.npcs.get(npc) or {}).get('name'), 'side': side(npc),
                                          'at': at, 'at_basis': basis, 'cost': None, 'basis': 'vendor list (QuestieDB)'}
    print(f'books: observed sellers that QuestieDB also lists: {checked[True]} of {checked[True] + checked[False]}')
    for prof, by in sellers.items():
        out[prof]['tiers']['Expert']['sources'] += list(by.values())
        out[prof]['tiers']['Expert']['needs_skill'] = out[prof]['tiers']['Expert']['needs_skill'] or 125

    # ---- Artisan for the three: the quests that teach it. Named by the catalogue's own profession tag and their level.
    # The quest is the profession's own quest whose reward teaches something, at the lowest level such a quest is offered
    # (level 35 for all three: "Clamlette Surprise", "Triage", "Nat Pagle, Angler Extreme"). Later teaching quests of the
    # same profession hand out single recipes, not a tier.
    teaching = collections.defaultdict(list)
    for q in load_jsonl(FINAL / 'quests.jsonl'):
        prof = (q['required'].get('profession') or {}).get('profession')
        f = q['facts']
        if prof in SECONDARY and (f.get('rewards') or {}).get('spellId') and not f.get('repeatable') and (f['min_level'] or 0) >= 20:
            teaching[prof].append(q)
    for prof, qs in teaching.items():
        first = min(q['facts']['min_level'] for q in qs)
        for q in qs:
            f = q['facts']
            if f['min_level'] != first:
                continue
            giver = next((g for g in f['givers'] or [] if g.get('at') and g['at'][1] is not None), None)
            out[prof]['tiers']['Artisan']['needs_level'] = first
            out[prof]['tiers']['Artisan']['sources'].append({'how': 'quest', 'quest': q['id'], 'name': q['title'], 'side': f['side'], 'at': giver and giver['at'][:3],
                                                            'at_basis': giver and giver.get('at_basis', 'observed'), 'npc': giver and giver['key'], 'cost': None,
                                                            'basis': "a profession quest whose reward teaches a skill; offered from level %s" % first})

    for prof, v in out.items():
        for tier, x in v['tiers'].items():
            x['needs_skill'] = x['needs_skill'] if x['needs_skill'] is not None else CAP[TIERS[TIERS.index(tier) - 1]] - 25
            x['sources'].sort(key=lambda s: (s['basis'] != 'observed', str(s.get('side')), s.get('npc') or 0 if isinstance(s.get('npc'), int) else 0))
    recipes, people, quest_recipes = build_recipes(src, trainers, vendors, place, side)
    (FINAL / 'professions.json').write_text(json.dumps({'caps': CAP, 'professions': out, 'recipes': recipes, 'npcs': people, 'quest_recipes': quest_recipes},
                                                       indent=1, ensure_ascii=False), encoding='utf-8')

    print(f"\n{'profession':<15} {'tier':<11} {'needs':<14} sources (side: how, who)")
    for prof, v in out.items():
        for tier, x in v['tiers'].items():
            by_side = collections.defaultdict(list)
            for s in x['sources']:
                by_side[s.get('side') or '?'].append(f"{s['how']} {s.get('name')}{'' if s['basis'] == 'observed' else '*'}{'' if s.get('at') else ' (no place)'}")
            shown = ' | '.join(f"{k}: {', '.join(names[:3])}{' +%d' % (len(names) - 3) if len(names) > 3 else ''}" for k, names in sorted(by_side.items()))
            print(f"{prof:<15} {tier:<11} skill {x['needs_skill']!s:<4} L{x['needs_level']!s:<4} {shown or 'NO SOURCE KNOWN'}")
    print('(* = not observed in Forever: from QuestieDB by a rule or its vendor list)')


if __name__ == '__main__':
    main()
