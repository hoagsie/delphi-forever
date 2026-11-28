"""Read QuestieDB's Forever data into data/questie, and say how its positions compare with what players' clients observed.

  python -I tools/build_questie.py           parse data/raw/questiedb (fetched by retrieve_questie.py) and report
  python -I tools/build_questie.py --test    only the comparison with Efficient Games' observed positions

Writes data/questie/quests.jsonl, npcs.jsonl, objects.jsonl (QuestieDB's rows with its own correction layers applied) and
data/questie/places.json: for every NPC and object, where it stands as [uiMap, x, y] with x and y from 0 to 1.
QuestieDB keys positions by zone area id and gives them in percent; places.json has them on the game's own map ids.

Licence of this data: GPLv3 (data/raw/questiedb/LICENSE.md). Delphi ships under GPLv3 because of it.
"""
import collections
import json
import re
import statistics
import subprocess
import sys

import pathlib
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import BASE, DATA, load_jsonl  # noqa: E402

RAW = DATA / 'raw' / 'questiedb'
OUT = DATA / 'questie'
LUA = BASE / 'devtools' / 'lua51' / 'lua5.1.exe'


def area_to_map():
    """QuestieDB's zone area id -> the game's map id. Later entries in its file are its own overrides, so they win."""
    text = (RAW / 'support/Forever/Zones/areaIdToUiMapId.lua').read_text(encoding='utf-8')
    return {int(a): int(m) for a, m in re.findall(r'^\s*\[(\d+)\]\s*=\s*(\d+)\s*,', text, flags=re.M)}


def dump():
    OUT.mkdir(parents=True, exist_ok=True)
    # The items Efficient Games saw start a quest: QuestieDB's quests do not name all of them, but its item list may
    # still say where they come from.
    wanted = sorted({r['start_item_id'] for r in load_jsonl(DATA / 'eg' / 'quests.jsonl') if r.get('start_item_id')})
    (OUT / 'wanted-items.txt').write_text(''.join(f'{i}\n' for i in wanted), encoding='utf-8')
    done = subprocess.run([str(LUA), 'tools/questie_dump.lua', str(RAW), str(OUT), str(OUT / 'wanted-items.txt')], cwd=BASE,
                          capture_output=True, text=True, encoding='utf-8', errors='replace')
    if done.returncode:
        sys.exit('the QuestieDB reader failed:\n' + done.stdout[-2000:] + done.stderr[-4000:])
    return [l for l in done.stderr.splitlines() if l.startswith(('PROBLEM', 'unhandled'))]


def dungeon_doors():
    """QuestieDB's dungeons: {area id (its own and its other names) -> [[uiMap, x, y], ...]}, where the way in is, outdoors."""
    amap = area_to_map()
    text = (RAW / 'support/Forever/Zones/dungeons.lua').read_text(encoding='utf-8')
    doors = {}
    for m in re.finditer(r'^\s*\[(\d+)\]\s*=\s*\{"[^"]*",\s*(nil|\{[\d,\s]*\}),\s*\d+,\s*\{((?:\s*\{[^{}]*\},?)+)\s*\}\}', text, flags=re.M):
        spots = []
        for zone, x, y in re.findall(r'\{\s*(\d+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*\}', m.group(3)):
            if amap.get(int(zone)):
                spots.append([amap[int(zone)], round(float(x) / 100, 4), round(float(y) / 100, 4)])
        if spots:
            for area in [int(m.group(1))] + [int(a) for a in re.findall(r'\d+', m.group(2))]:
                doors[area] = spots
    return doors


def places():
    """{'npc': {id: [[uiMap, x, y], ...]}, 'object': {...}} from the parsed rows. A thing with many spawns keeps them all.

    'npc_door' and 'object_door' hold the ones that stand only inside a dungeon: the dungeon's way in, which is outdoors.
    'npc_box' and 'object_box' hold, per map, how many spawns there are and the box around all of them:
    {id: {uiMap: [n, x0, y0, x1, y1]}}."""
    amap = area_to_map()
    doors = dungeon_doors()
    out, lost = {'npc': {}, 'object': {}, 'npc_door': {}, 'object_door': {}, 'npc_box': {}, 'object_box': {}}, collections.Counter()
    for kind, name in (('npc', 'npcs.jsonl'), ('object', 'objects.jsonl')):
        for row in load_jsonl(OUT / name):
            spots, boxes = [], {}
            for zone, s in row['spawns'].items():
                m = amap.get(int(zone))
                if not m:
                    lost[int(zone)] += 1                          # a dungeon, or a zone with no map of its own
                    continue
                for x, y in s['at']:
                    if x >= 0 and y >= 0:                         # QuestieDB marks "inside an instance" with -1, -1
                        spots.append([m, round(x / 100, 4), round(y / 100, 4)])
                if s.get('box'):
                    x0, y0, x1, y1 = (round(v / 100, 4) for v in s['box'])
                    b = boxes.get(m)
                    boxes[m] = [s['n'], x0, y0, x1, y1] if not b else [b[0] + s['n'], min(b[1], x0), min(b[2], y0), max(b[3], x1), max(b[4], y1)]
            if spots:
                out[kind][row['id']] = spots
                out[kind + '_box'][row['id']] = boxes
            else:
                inside = [doors[z] for z in [int(z) for z in row['spawns']] + ([row['zone']] if row.get('zone') else []) if z in doors]
                if inside:
                    out[kind + '_door'][row['id']] = inside[0]
    return out, lost


def map_sizes():
    """{uiMap: (width, height)} in yards. QuestieDB's map geometry gives a map's edges in world yards. For a map it has no
    edges for, the size is measured from Efficient Games' positions, which carry both the map and the world coordinates
    of each spot: the slope of world against map across all of them. Where QuestieDB has a size the measurement agrees
    to the yard (Arathi, the Barrens, Stranglethorn), so a measured size is taken only when every spot sits within
    5 yards of the fit and there are at least 20 of them. A map with neither has no size."""
    sizes = {}
    geometry = RAW / 'data' / 'Forever' / 'conversion.json'
    if geometry.exists():
        for t in json.loads(geometry.read_text(encoding='utf-8'))['geometry']['transforms']:
            b = t.get('target_bounds')
            if b and t.get('ui_map_id') not in sizes:
                sizes[t['ui_map_id']] = (abs(b['left'] - b['right']), abs(b['top'] - b['bottom']))
    spots = collections.defaultdict(set)

    def walk(o):
        if isinstance(o, dict):
            if {'mapX', 'mapY', 'worldX', 'worldY', 'uiMap'} <= o.keys():
                spots[o['uiMap']].add((o['mapX'], o['mapY'], o['worldX'], o['worldY']))
            for v in o.values():
                walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)
    for build in sorted((DATA / 'raw/eg-link/repo/data').glob('*/*')):
        for name in ('npcs.json', 'objectives.json'):
            if (build / name).exists():
                walk(json.loads((build / name).read_text(encoding='utf-8')))

    def slope(xs, ys):
        mx, my = sum(xs) / len(xs), sum(ys) / len(ys)
        sxx = sum((x - mx) ** 2 for x in xs)
        if not sxx:
            return None
        b = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sxx
        return abs(b) if max(abs(my + b * (x - mx) - y) for x, y in zip(xs, ys)) <= 5 else None
    for m, ps in spots.items():
        if m in sizes or len(ps) < 20:
            continue
        w, h = slope([p[0] for p in ps], [p[3] for p in ps]), slope([p[1] for p in ps], [p[2] for p in ps])
        if w and h:
            sizes[m] = (w, h)
    return sizes


def observed():
    """Every position Efficient Games recorded for an NPC or object, in any build: {'npc': {id: {(uiMap, x, y), ...}}, 'object': ...}."""
    seen = {'npc': collections.defaultdict(set), 'object': collections.defaultdict(set)}
    for build in sorted((DATA / 'raw/eg-link/repo/data').glob('*/*')):
        for name, sections in (('npcs.json', {'npcs': 'npc', 'objects': 'object'}), ('vendors.json', {'vendors': 'npc'}), ('trainers.json', {'trainers': 'npc'})):
            f = build / name
            if not f.exists():
                continue
            data = json.loads(f.read_text(encoding='utf-8'))
            for section, kind in sections.items():
                for key, row in (data.get(section) or {}).items():
                    if isinstance(row, dict) and key.isdigit():
                        for p in row.get('positions') or []:
                            if p.get('uiMap') and p.get('mapX') is not None:
                                seen[kind][int(key)].add((int(p['uiMap']), float(p['mapX']), float(p['mapY'])))
    return seen


def test(place):
    """How far is QuestieDB's position from the observed one, for everything both have placed?"""
    seen = observed()
    for kind in ('npc', 'object'):
        both = [i for i in seen[kind] if i in place[kind]]
        gaps, other_map, far = [], [], []
        for i in both:
            best = None
            for m, x, y in seen[kind][i]:
                for qm, qx, qy in place[kind][i]:
                    if qm == m:
                        d = ((qx - x) ** 2 + (qy - y) ** 2) ** 0.5
                        best = d if best is None or d < best else best
            if best is None:
                other_map.append(i)
            else:
                gaps.append(best)
                if best > 0.05:
                    far.append((i, round(best, 3)))
        n = len(both)
        print(f'\n{kind}s: Efficient Games observed {len(seen[kind])}; QuestieDB places {len(place[kind])}; both {n}; observed but not placed by QuestieDB {len(seen[kind]) - n}')
        if gaps:
            gaps.sort()
            print(f'  on the same map: {len(gaps)} ({len(gaps) / n:.0%}); on a different map only: {len(other_map)}')
            for limit in (0.01, 0.02, 0.05):
                k = sum(g <= limit for g in gaps)
                print(f'  within {limit:.0%} of the map: {k} ({k / n:.0%})')
            print(f'  median gap {statistics.median(gaps):.4f} of the map; 95th percentile {gaps[int(len(gaps) * 0.95)]:.4f}')
            print(f'  further than 5% of the map: {len(far)}; first few {far[:10]}')
            print(f'  different map only, first few: {other_map[:10]}')
    return seen


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    if '--test' not in sys.argv:
        problems = dump()
        for p in problems:
            print(p)
    place, lost = places()
    (OUT / 'places.json').write_text(json.dumps({k: {str(i): v for i, v in sorted(d.items())} for k, d in place.items()}, separators=(',', ':')), encoding='utf-8')
    counts = {name: sum(1 for _ in (OUT / name).open(encoding='utf-8')) for name in ('quests.jsonl', 'npcs.jsonl', 'objects.jsonl')}
    print(f"QuestieDB at commit {(RAW / 'COMMIT').read_text().strip()[:10]}: {counts}")
    print(f"inside a dungeon, placed at its way in: {len(place['npc_door'])} NPCs, {len(place['object_door'])} objects")
    print(f"placed on a map: {len(place['npc'])} NPCs, {len(place['object'])} objects | zones with no map (dungeons and the like): {len(lost)}, {sum(lost.values())} spawn sets")
    test(place)


if __name__ == '__main__':
    main()
