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
import math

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
        # Each map's width and height in yards: QuestieDB's map geometry, else measured from observed positions.
        from build_questie import map_sizes
        self.yards = map_sizes() if self.quests else {}
        self.start_items = {}
        if (QUESTIE / 'start-items.jsonl').exists():
            self.start_items = {r['id']: r for r in load_jsonl(QUESTIE / 'start-items.jsonl')}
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


DROP_SHARE = 0.75   # share of all the sources' spawns that must be on that one map
# How wide the sources' spawns on that map may be for a spot to stand for them. Both in yards, for how far a player has
# to look, and as a share of the zone, for whether it is the whole zone: a third of a small zone is under 1,000 yards.
AREA_YARDS = 1500   # wider than this, and the place is the zone
AREA_SHARE = 0.5    # more than half the zone's width or height, and the place is the zone
POINT_YARDS = 150   # no wider than this, and the spot alone says it; wider, and the area is kept with it to be shown
DROP_SPREAD = 0.3   # for a map whose size in yards is not on record: widest share of it for a spot
# Where the sources stand, as the game draws a quest's area: each group of spawns enveloped on its own, with nothing
# between groups. Spawns within GROUP_YARDS of one another (at least GROUP_MIN of them together) are a group; a lone
# spawn far from the rest is left out. The envelope runs ENVELOPE_YARDS outside a group's outermost spawns, round at
# the corners. Groups holding less than GROUP_KEEP of the zone's spawns are left out, and at most GROUPS_MOST are kept.
GROUP_YARDS, GROUP_MIN, GROUP_KEEP, GROUPS_MOST, ENVELOPE_YARDS = 200, 3, 0.05, 8, 80


def point_sized(yards):
    """Does the spot alone say where the sources are? Only a map whose size in yards is known gets an area at all."""
    return yards is None or yards <= POINT_YARDS


def hull(points):
    """The convex hull of (x, y) points, counter-clockwise, by the monotone chain."""
    pts = sorted(set(points))
    if len(pts) < 3:
        return pts
    def side(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and side(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and side(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def inside(poly, x, y):
    """Is (x, y) inside the polygon [x1, y1, x2, y2, ...]?"""
    n, hit = len(poly) // 2, False
    for i in range(n):
        x1, y1, x2, y2 = poly[2 * i], poly[2 * i + 1], poly[2 * ((i + 1) % n)], poly[2 * ((i + 1) % n) + 1]
        if (y1 > y) != (y2 > y) and x < x1 + (y - y1) * (x2 - x1) / (y2 - y1):
            hit = not hit
    return hit


def envelopes(spots, size):
    """The groups of `spots` ([map, x, y] on one map, whose size in yards is `size`) and an envelope around each, biggest
    group first: ([[x1, y1, x2, y2, ...] in map fractions, ...], the spawn where the biggest group stands thickest)."""
    w, h = size
    pts = [(s[1] * w, s[2] * h) for s in spots]
    cell = collections.defaultdict(list)
    for i, (x, y) in enumerate(pts):
        cell[(int(x // GROUP_YARDS), int(y // GROUP_YARDS))].append(i)
    near = []
    for x, y in pts:
        gx, gy = int(x // GROUP_YARDS), int(y // GROUP_YARDS)
        near.append([j for dx in (-1, 0, 1) for dy in (-1, 0, 1) for j in cell.get((gx + dx, gy + dy), ())
                     if (pts[j][0] - x) ** 2 + (pts[j][1] - y) ** 2 <= GROUP_YARDS ** 2])
    core = [len(n) >= GROUP_MIN for n in near]
    label, groups = [None] * len(pts), []
    for i in range(len(pts)):
        if label[i] is not None or not core[i]:
            continue
        label[i], members, stack = len(groups), [i], [i]
        while stack:
            a = stack.pop()
            if core[a]:
                for b in near[a]:
                    if label[b] is None:
                        label[b] = len(groups)
                        members.append(b)
                        stack.append(b)
        groups.append(members)
    if len(pts) < 10:                                         # a few spawns all told: a lone one is still a place
        groups += [[i] for i in range(len(pts)) if label[i] is None]
    groups.sort(key=lambda g: (-len(g), min(g)))
    kept = [g for g in groups if len(g) >= GROUP_KEEP * len(pts)][:GROUPS_MOST] or groups[:GROUPS_MOST]
    polys = []
    for g in kept:
        ring = []
        for i in g:                                           # every spawn widened to an octagon, then the hull of those
            x, y = pts[i]
            for k in range(8):
                a = math.pi * k / 4 + math.pi / 8
                ring.append((x + ENVELOPE_YARDS * math.cos(a), y + ENVELOPE_YARDS * math.sin(a)))
        polys.append([round(min(1.0, max(0.0, v)), 3) for px, py in hull(ring) for v in (px / w, py / h)])
    best = max(kept[0], key=lambda i: (len(near[i]), -pts[i][0], -pts[i][1]))
    return polys, [spots[best][0], round(spots[best][1], 4), round(spots[best][2], 4)]


def reward_spot(src, f, item, healed, c):
    """An item that starts a quest and is the reward of another: its spot is where that other quest is handed in."""
    for other in item.get('rewarded_by') or []:
        q = src.quests.get(other)
        if not q:
            continue
        for kind, ids in (('npc', q['e_npc']), ('object', q['e_obj'])):
            for ident in ids:
                at, basis, _ = src.spot(kind, ident, f.get('map_id'))
                if not at:
                    continue
                p = {'key': f'drop:reward:{other}', 'drop': 'reward', 'reward': other, 'at': at, 'basis': 'reward of another quest',
                     'at_basis': basis}
                if basis == 'dungeon entrance':
                    p['inside'] = True
                f['givers'] = (f.get('givers') or []) + [p]
                healed['pick-up spot'] = f'start item is the reward of quest {other}: where that is handed in, placed by {basis}'
                c['pick-up spot gained (start item: reward of another quest)'] += 1
                return
    c['pick-up spot: the start item comes from nothing with a place on record'] += 1


def drop_spot(src, f, healed, c):
    """A pick-up spot for a quest that starts from an item: where the item drops (creatures) or lies (objects).

    The spot is never a giver: it goes in `givers` under a `drop:` key with `drop` saying what it is ('creature': one named
    creature drops it, 'creatures': several kinds around one area, 'found': it lies in one or more objects). Spread and
    zone share are judged on every spawn (the boxes in places.json). Most sources inside one dungeon: its way in, marked
    `inside`. Otherwise the sources' spawns in the quest's own zone are used (or, for a quest with no zone holding any, the
    zone with most of them, if it has DROP_SHARE of them). A spread wider than POINT_YARDS keeps envelopes of its groups
    as `area`, for the map to show; wider than AREA_YARDS or AREA_SHARE of the zone, it is `wide` and the spot is where the
    sources stand thickest. Everything measured is kept in `drop_area`.
    An item nothing drops may come inside another item (`container`: placed by where that one drops), or be the reward of
    another quest ('reward': placed where that quest is handed in)."""
    item = src.start_items.get(f.get('start_item_id')) or {}

    def sources_of(it):
        return [('npc', i) for i in it.get('npc_drops') or []] + [('object', i) for i in it.get('object_drops') or []]
    sources, container = sources_of(item), None
    if not sources:
        for outer in item.get('in_items') or []:
            sources = sources_of(src.start_items.get(outer) or {})
            if sources:
                container = outer
                break
    if not sources:
        reward_spot(src, f, item, healed, c)
        return
    outdoor = [(k, i) for k, i in sources if src.places[k].get(i)]
    indoor = [(k, i) for k, i in sources if not src.places[k].get(i) and (src.places.get(k + '_door') or {}).get(i)]
    kinds = {k for k, _ in sources}
    what = 'found' if kinds == {'object'} else 'creature' if len(sources) == 1 else 'creatures'
    p = {'drop': what}
    if container:
        p['container'] = container
    if len(sources) == 1:
        k, i = sources[0]
        info = (src.npcs if k == 'npc' else src.objects).get(i) or {}
        p.update(key=f'drop:{k}:{i}', name=latin(info.get('name')), basis='item dropper' if k == 'npc' else 'item source object')
    else:
        p.update(key='drop:area', basis='item drop area')
    if not outdoor and not indoor:
        c['pick-up spot: the start item comes from nothing with a place on record'] += 1
        return
    if len(indoor) > len(outdoor):
        doors = {tuple(map(tuple, src.places[k + '_door'][i])) for k, i in indoor}
        if len(doors) > 1:
            c['pick-up spot: the start item drops in several dungeons (no spot)'] += 1
            return
        at, basis, _ = src.spot(*indoor[0], f.get('map_id'))
        p.update(at=at, at_basis=basis, inside=True)
        healed['pick-up spot'] = f'start item from {len(sources)} source(s) inside a dungeon; its way in'
    else:
        boxes = {}
        for k, i in outdoor:
            for m, b in ((src.places.get(k + '_box') or {}).get(i) or {}).items():
                t = boxes.get(int(m))
                boxes[int(m)] = list(b) if not t else [t[0] + b[0], min(t[1], b[1]), min(t[2], b[2]), max(t[3], b[3]), max(t[4], b[4])]
        if not boxes:
            raise SystemExit('places.json has no spawn boxes: rebuild it with build_questie.py')
        # The quest's own zone first: the game files it there, and that is where the player will look. Only a quest with no
        # zone of its own, or whose zone holds none of the sources, is placed by where most of the sources are.
        own = f.get('map_id') in boxes
        m, b = (f['map_id'], boxes[f['map_id']]) if own else max(boxes.items(), key=lambda mb: (mb[1][0], -mb[0]))
        share, spread = b[0] / sum(t[0] for t in boxes.values()), max(b[3] - b[1], b[4] - b[2])
        size = src.yards.get(m)
        yards = round(max((b[3] - b[1]) * size[0], (b[4] - b[2]) * size[1])) if size else None
        wide = (yards > AREA_YARDS or spread >= AREA_SHARE) if yards is not None else spread >= DROP_SPREAD
        f['drop_area'] = {'map': m, 'box': b[1:], 'spawns': b[0], 'sources': len(sources), 'spread': round(spread, 3), 'share': round(share, 3),
                          'yards': yards, 'own_zone': own, 'wide': wide}
        if not own and share < DROP_SHARE:
            c['pick-up spot: the start item drops across several zones, none the quest\'s own (area kept, no spot)'] += 1
            return
        spots = [s for k, i in outdoor for s in src.places[k][i] if s[0] == m]
        if size:
            polys, thickest = envelopes(spots, size)
        else:                                                         # no size: no groups, and the spot nearest the middle
            cx, cy = (b[1] + b[3]) / 2, (b[2] + b[4]) / 2
            s = min(spots, key=lambda s: ((s[1] - cx) ** 2 + (s[2] - cy) ** 2, s[1], s[2]))
            polys, thickest = [], [s[0], round(s[1], 4), round(s[2], 4)]
        if not point_sized(yards):
            p['area'] = polys                                         # the zone's map envelopes each group of spawns
        if wide:
            p['wide'] = True
        at, basis = thickest, 'questie'                               # where the biggest group stands thickest
        if len(sources) == 1 and not wide:
            seen, how, n = src.spot(*sources[0], m)                   # one source: where it was seen, if that is in a group
            if seen and (not p.get('area') or any(inside(poly, seen[1], seen[2]) for poly in polys)):
                at, basis = seen, how
            if n > 1:
                p['places'] = n
        p.update(at=at, at_basis=basis)
        healed['pick-up spot'] = (f'start item from {len(sources)} source(s), {b[0]} spawns within {yards if yards is not None else "?"} yards '
                                  f'({spread:.2f} of the map){", over most of the zone" if wide else ""}{"" if own else ", not the quest's own zone"}')
    f['givers'] = (f.get('givers') or []) + [p]
    c[f"pick-up spot gained (start item: {what}{', inside a dungeon' if p.get('inside') else ''})"] += 1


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
        if not q and f.get('start_item_id') and not any(p.get('at') and p['at'][1] is not None for p in f.get('givers') or []):
            drop_spot(src, f, healed, c)                          # a quest QuestieDB knows under another id, started by an item it knows
            at = next((p['at'] for p in f.get('givers') or [] if p.get('at') and p['at'][1] is not None), None)
            if at and not f.get('map_id'):
                f['map_id'], f['map_basis'] = at[0], 'start item spot (healed)'
                healed['map_id'] = 'questie'
                c['zone map gained'] += 1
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
            # What must be done before the game offers it, by quest id (a one-time quest and a repeatable one of the
            # same name are two ids): one of `pre_one`, every one of `pre_all`.
            for field in ('pre_one', 'pre_all'):
                ids = sorted({x for x in q.get(field) or [] if x > 0 and x != i})
                if ids:
                    f[field] = ids
                    c[f'prerequisites from QuestieDB ({field})'] += 1
                if any(x <= 0 for x in q.get(field) or []):
                    c[f'prerequisites: ids of 0 or less left out ({field})'] += 1
            if q['s_item'] and not f.get('start_item_id'):
                f['start_item_id'] = q['s_item'][0]
                healed['start_item_id'] = 'questie'
                c['start item from QuestieDB'] += 1
            if not after and f.get('start_item_id'):
                drop_spot(src, f, healed, c)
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
