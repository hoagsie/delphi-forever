"""Heal the Efficient Games facts with the two other sources, in order of trust, and say where every healed fact came from.

Order of trust for any one fact:
  1. the game itself          data/game/quests.jsonl, read by /delphi scrape (names, levels, XP)
  2. observed by players      data/eg, Efficient Games (what is already in the facts), and its positions for any NPC
  3. QuestieDB                data/questie (who gives and takes a quest, where they stand, races, side)
A lower source only fills what a higher one left empty; it never overrides. Everything healed is listed in the quest's
`healed` map (field -> where it came from) and the value it replaced, if any, is kept beside it (`xp_eg`, `title_eg`).

Healing runs before the catalogue's own inferences (side from the rest of a chain, side hints from one-sided zones), so each
healed fact can seed those: a giver gives a position, a position gives a map, a side settles a chain, and so on. Only facts
from a source seed an inference; an inference is never used as the ground for another one here.

What counts as settled, and what is only a hint. Each sign was held against quests whose answer was already known
(2026-11-27; work/questie-eval/rungs.py), and only a sign that held is allowed to settle a fact:
  race mask says one side                 agrees on 2,367 of 2,401 settled quests           settles the side
  whoever takes the quest in is one-sided right 944 of 960 (Alliance), 1,130 of 1,136 (Horde) settles the side
  whoever takes it in is friendly to both right 494 of 722                                   not used at all
  who the giver is friendly to            agrees on 485 of 538                               a hint only (`side_hint`)
  class limit                             same class on all 482 quests both sources mark     settles the classes
  the game's class category               same class on all 480 quests that also have a limit settles the classes
  position of an NPC or object            98% within 1% of the map of the observed spot      places the giver
  exclusive pairs                         880 of 987 are plainly copies (same name, other side or race); the rest are
                                          real either-or choices                              closes one when the other is taken
A hint never seeds an inference, and the addon is told "unknown" for a hint that says "both sides".

From the in-game scrape (2,151 quests read by one character; work/questie-eval/scrape_checks.py):
  XP: the figure the game reports, against 1,011 figures Efficient Games observed being paid. Read by a character up to 5
      levels above the quest it is the paid figure over 1.03 (554 quests) or the paid figure itself (145); 6 levels above it
      is 0.80 of the paid figure (25 of 27 quests between 0.79 and 0.81), 7 above 0.60 (42 of 44 between 0.58 and 0.62), and
      8 to 14 above 0.50 (129 of 147 between 0.47 and 0.51). So the paid figure is the game's figure over that factor, and a
      figure of ours more than 8% from it (4.5% where no cut was undone) is a mistake in ours: nearly always a figure
      recorded from a character too high for the quest. The game's figure then replaces it.
  Side: the game writes a side on a quest exactly when its race mask is one-sided (507 of 507), so it settles nothing new.
      But it grades QuestieDB's giver sign: where the giver is friendly to one side, the quest was that side's on 324 of
      324, and on none of the 81 quests both sides are known to have handed in. That sign now settles a side. A giver
      friendly to both stays a hint: 77 such quests turned out to belong to one side.
  "No such quest" is NOT taken as fact. With the whole catalogue asked (5,168 quests, by a Horde character) the game
      gave that answer for 117, and Efficient Games records the server describing 108 of those very quests to Horde
      characters, most in the newest build: per-class copies, rank rewards, battleground quests. The server seems to
      answer by who is asking, so one character's "no" says nothing about whether a quest exists. Such a quest is marked
      `no_answer_to_our_character` and is otherwise treated as before; whether a quest is live is still decided by
      Efficient Games' scan (described to at least one side). A first version dropped these from the addon; that was a
      mistake, undone the same day.

Called by finalize.py. Reads nothing from the network.
"""
import collections
import json

from common import DATA, EG, load_jsonl, races_of
from required import CLASS_SORT  # noqa: E402

GAME = DATA / 'game' / 'quests.jsonl'
QUESTIE = DATA / 'questie'
ALLIANCE_BITS = sum(1 << b for b in (0, 2, 3, 6, 32))
HORDE_BITS = sum(1 << b for b in (1, 4, 5, 7, 33))
FRIENDLY = {'A': 'Alliance', 'H': 'Horde'}
CLASS_BITS = {0: 'Warrior', 1: 'Paladin', 2: 'Hunter', 3: 'Rogue', 4: 'Priest', 6: 'Shaman', 7: 'Mage', 8: 'Warlock', 10: 'Druid'}
PAID = 1.03                     # a character is paid 3% more than the base figure the game reports (seen in game, 2026-11-27)


def implied_paid(g):
    """What a quest pays a character of its own level, from the figure the game reported to a character of level g['at'].
    (figure, True if no cut had to be undone). None if the game gave no figure."""
    if not (g.get('x') and g.get('l') and g.get('at')):
        return None, False
    above = g['at'] - g['l']
    factor = 1 / PAID if above <= 5 else 0.80 if above == 6 else 0.60 if above == 7 else 0.50
    return int(round(g['x'] / factor)), above <= 5


def latin(name):
    return name if name and all(ord(ch) < 0x250 for ch in name) else None


def mask_side(mask):
    if not mask:
        return None
    a, h = mask & ALLIANCE_BITS, mask & HORDE_BITS
    return 'Alliance' if a and not h else 'Horde' if h and not a else None


class Sources:
    def __init__(self):
        self.game = {r['id']: r for r in load_jsonl(GAME)} if GAME.exists() else {}
        self.quests, self.npcs, self.objects, self.places = {}, {}, {}, {'npc': {}, 'object': {}}
        if (QUESTIE / 'quests.jsonl').exists():
            self.quests = {r['id']: r for r in load_jsonl(QUESTIE / 'quests.jsonl')}
            self.npcs = {r['id']: r for r in load_jsonl(QUESTIE / 'npcs.jsonl')}
            self.objects = {r['id']: r for r in load_jsonl(QUESTIE / 'objects.jsonl')}
            raw = json.loads((QUESTIE / 'places.json').read_text(encoding='utf-8'))
            self.places = {k: {int(i): v for i, v in d.items()} for k, d in raw.items()}
        # "Taking one closes the other", in both directions whichever quest QuestieDB wrote it on.
        self.excl = collections.defaultdict(set)
        for i, r in self.quests.items():
            for other in r.get('excl') or []:
                if other != i:
                    self.excl[i].add(other)
                    self.excl[other].add(i)
        self.rule = json.loads((EG / 'over-level-rules.json').read_text(encoding='utf-8'))['quest_xp']['used']
        # Every position Efficient Games recorded for an NPC or object, whatever it was recorded for (a vendor, a trainer).
        from build_questie import observed
        self.seen = observed() if self.quests else {'npc': {}, 'object': {}}

    def spot(self, kind, ident, prefer_map):
        """(position, basis, how many places) for an NPC or object: an observed position if there is one, else QuestieDB's."""
        for spots, basis in ((sorted(self.seen[kind].get(ident, ())), 'observed'), (self.places[kind].get(ident) or [], 'questie')):
            if spots:
                on_map = [s for s in spots if s[0] == prefer_map]
                m, x, y = (on_map or spots)[0]
                return [m, round(x, 4), round(y, 4)], basis, len({(s[0], round(s[1], 2), round(s[2], 2)) for s in spots})
        # It stands only inside a dungeon: the dungeon's way in, which is outdoors, is where a player has to go.
        door = (self.places.get(kind + '_door') or {}).get(ident)
        if door:
            m, x, y = ([s for s in door if s[0] == prefer_map] or door)[0]
            return [m, x, y], 'dungeon entrance', 1
        return None, None, 0


def people(src, row, ids_npc, ids_obj, existing, prefer_map, side):
    """The quest's givers (or enders): those already on record, their missing positions filled, then the ones QuestieDB adds."""
    out, have, added, placed = [], set(), 0, 0
    for p in existing or []:
        p = dict(p)
        p.setdefault('basis', 'observed')
        have.add(p['key'])
        if not (p.get('at') and p['at'][1] is not None):
            kind, _, num = str(p['key']).partition(':')
            if num.isdigit() and kind in ('npc', 'object'):
                at, basis, n = src.spot(kind, int(num), prefer_map)
                if at:
                    p['at'], p['at_basis'] = at, basis
                    if basis == 'dungeon entrance':
                        p['inside'] = True
                    placed += 1
        out.append(p)
    extra = []
    for kind, ids, table in (('npc', ids_npc, src.npcs), ('object', ids_obj, src.objects)):
        for ident in ids:
            key = f'{kind}:{ident}'
            if key in have:
                continue
            have.add(key)
            info = table.get(ident) or {}
            at, basis, n = src.spot(kind, ident, prefer_map)
            p = {'key': key, 'name': latin(info.get('name')), 'side': FRIENDLY.get(info.get('friendly')), 'at': at, 'basis': 'questie'}
            if at:
                p['at_basis'] = basis
                if basis == 'dungeon entrance':
                    p['inside'] = True                            # `at` is the dungeon's way in; the giver is inside
                if n > 1:
                    p['places'] = n                               # it stands (or walks) in several places; `at` is one of them
            extra.append(p)
            added += 1
            placed += bool(at)
    # Those we can place first; among them, one whose side is the quest's own before one of the other side.
    extra.sort(key=lambda p: (p['at'] is None, bool(p.get('inside')), p['side'] not in (None, side), p['key']))
    return out + extra, added, placed


def heal(facts):
    """Heals the rows of `facts` ({id: row}) in place and returns the counts for the summary."""
    src = Sources()
    c = collections.Counter()
    check = collections.Counter()
    for i, f in facts.items():
        healed = {}
        g = src.game.get(i)
        q = src.quests.get(i)

        # ---- 1. the game: names everywhere, XP where the figure it gave was not cut
        if g and g.get('none'):
            f['no_answer_to_our_character'] = True                # not proof of anything: see the notes at the top
            c['no answer to our character (kept all the same)'] += 1
        if g and not g.get('none'):
            if g.get('t') and g['t'] != f['title']:
                f['title_eg'], f['title'] = f['title'], g['t']
                healed['title'] = 'game'
                c['title from the game'] += 1
            if g.get('l') and not f.get('level'):
                f['level'] = g['l']
                healed['level'] = 'game'
                c['level from the game'] += 1
            elif g.get('l') and f['level'] != g['l'] and 'scales' not in str(f.get('xp_basis')):
                # The game is the authority on a quest's level (one quest of 4,388 differed, 2026-11-27). A quest whose
                # level follows the character is left alone: the game would only be telling us the scraper's level.
                f['level_eg'], f['level'] = f['level'], g['l']
                healed['level'] = 'game'
                c['level corrected from the game'] += 1
            paid, exact = implied_paid(g)
            if paid:
                basis = 'game figure plus 3%' if exact else 'game figure with the over-level cut undone'
                if not f.get('xp'):
                    f['xp'], f['xp_basis'] = paid, basis
                    healed['xp'] = 'game'
                    c['XP from the game: we had none'] += 1
                elif abs(f['xp'] / paid - 1) > (0.045 if exact else 0.08):
                    c['XP from the game: ours was too ' + ('low' if f['xp'] < paid else 'high')] += 1
                    c[f"XP from the game: replaced a figure that was '{f['xp_basis']}'"] += 1
                    f['xp_eg'], f['xp_basis_eg'] = f['xp'], f['xp_basis']
                    f['xp'], f['xp_basis'] = paid, basis
                    healed['xp'] = 'game'
                else:
                    c['XP: ours agrees with the game'] += 1

        # ---- 2 and 3. who gives it, who takes it, and where they stand
        if q:
            before = any(p.get('at') and p['at'][1] is not None for p in f.get('givers') or [])
            f['givers'], added, placed = people(src, f, q['s_npc'], q['s_obj'], f.get('givers'), f.get('map_id'), f.get('side'))
            c['givers added from QuestieDB'] += added
            after = any(p.get('at') and p['at'][1] is not None for p in f['givers'])
            if after and not before:
                first = next(p for p in f['givers'] if p.get('at') and p['at'][1] is not None)
                healed['pick-up spot'] = f"giver named by {first['basis']}, placed by {first.get('at_basis', 'observed')}" if not first.get('inside') \
                    else 'giver is inside a dungeon; its way in'    
                c[f"pick-up spot gained ({healed['pick-up spot']})"] += 1
            f['enders'], added, placed = people(src, f, q['e_npc'], q['e_obj'], f.get('enders'), f.get('map_id'), f.get('side'))
            c['enders added from QuestieDB'] += added
            if q['s_item'] and not f.get('start_item_id'):
                f['start_item_id'] = q['s_item'][0]
                healed['start_item_id'] = 'questie'
                c['start item from QuestieDB'] += 1
            if not f.get('map_id'):
                at = next((p['at'] for p in f['givers'] + f['enders'] if p.get('at') and p['at'][1] is not None), None)
                if at:
                    f['map_id'], f['map_basis'] = at[0], 'giver or ender (healed)'
                    healed['map_id'] = 'questie'
                    c['zone map gained'] += 1

            # ---- side and races
            mask = q.get('races') or 0
            said = mask_side(mask)
            def sign(ids):
                friendly = {(src.npcs.get(n) or {}).get('friendly') for n in ids} - {None}
                return 'Alliance' if friendly == {'A'} else 'Horde' if friendly == {'H'} else 'Both' if friendly else None
            by_giver, by_ender = sign(q['s_npc']), sign(q['e_npc'])
            # How good is each sign? Held against every quest whose side Efficient Games settled by itself. The module's
            # opening lines say which of them these counts have earned the right to settle a side.
            if f['side_basis'] != 'unknown' and f['side'] in ('Alliance', 'Horde', 'Both'):
                if said:
                    check['race mask', said == f['side']] += 1
                if by_ender in ('Alliance', 'Horde'):
                    check['taken in by one side', by_ender == f['side']] += 1
                elif by_ender:
                    check['taken in by someone friendly to both (not used)', by_ender == f['side']] += 1
                if by_giver and not said:
                    check['giver (a hint only)', by_giver == f['side']] += 1
            if f['side_basis'] == 'unknown':
                if said:
                    f['side'], f['side_basis'] = said, 'questie race mask'
                elif by_ender in ('Alliance', 'Horde') and by_giver in (None, by_ender):
                    f['side'], f['side_basis'] = by_ender, 'questie: taken in by one side only'
                elif by_giver in ('Alliance', 'Horde') and by_ender in (None, by_giver, 'Both'):
                    f['side'], f['side_basis'] = by_giver, 'questie: given by one side only'
                if f['side_basis'] != 'unknown':
                    healed['side'] = 'questie'
                    c[f"side settled ({f['side_basis']}): {f['side']}"] += 1
                elif by_giver:
                    f['side_hint'], f['side_hint_basis'] = by_giver, 'questie: who the giver is friendly to'
                    c[f'side hinted, not settled (who the giver is friendly to): {by_giver}'] += 1
            closes = sorted(x for x in src.excl.get(i, ()) if x in facts)
            if closes:
                f['exclusive_to'] = closes
                healed['exclusive_to'] = 'questie'
                c['quests with an either-or partner'] += 1
            scope, names = races_of(mask)
            if scope == 'races' and f.get('race_scope') in ('all', 'unknown', None) and not f.get('races'):
                f['race_scope'], f['races'] = 'races', names
                healed['races'] = 'questie'
                c['races narrowed from QuestieDB'] += 1
            # Which classes may take it. required.py makes a one-class quest that class's own quest; the addon keeps any
            # class-limited quest from a character of another class. (Checked 2026-11-27: on all 482 quests that both
            # QuestieDB limits to a class and the game files under a class category, the class is the same.)
            classes = [n for b, n in CLASS_BITS.items() if (q.get('classes') or 0) >> b & 1]
            if classes and len(classes) < len(CLASS_BITS):
                f['classes'] = classes
                healed['classes'] = 'questie'
                c['class limit from QuestieDB'] += 1
        elif src.quests:
            c['not in QuestieDB'] += 1
        # A quest the game files under a class's own category is that class's. On all 480 quests that have both a class
        # category and a class limit from QuestieDB the class is the same (2026-11-28), so the category settles the
        # quests that have no limit on record. Without it, a character of another class was offered them as steps of a story.
        if not f.get('classes') and f.get('category_id') in CLASS_SORT:
            f['classes'] = [CLASS_SORT[f['category_id']]]
            healed['classes'] = 'class category'
            c['class limit from the class category'] += 1
        f['healed'] = healed or None
        c['quests healed in some way'] += bool(healed)
    report = {k: v for k, v in sorted(c.items())}
    report['check of the side signs against settled quests'] = {f"{k}: {'agrees' if ok else 'disagrees'}": v for (k, ok), v in sorted(check.items())}
    report['sources'] = {'game': len(src.game), 'questie quests': len(src.quests), 'questie places': len(src.places['npc']) + len(src.places['object'])}
    return report
