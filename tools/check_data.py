"""Contract checks on the healed catalogue and the Data.lua made from it. Run by tools/addon.py check, after the export.

Pick-up spots taken from a quest's start item (heal.py, drop_spot):
  - they sit under a `drop:` key and say what they are (`drop`), so no creature that drops an item is shipped as a giver
  - one inside a dungeon is its way in and is marked `inside`
  - any other stands in the quest's own zone (or, for a quest whose zone holds no source, the map holding at least
    DROP_SHARE of the sources' spawns), inside the box around every spawn there; a box wider than POINT_YARDS is kept
    as its area, and one wider than AREA_YARDS or AREA_SHARE of the zone (DROP_SPREAD where the zone's size is not on
    record) is marked wide
  - an item another quest rewards is placed where that quest is handed in (`drop` 'reward', `dr=4`, `dq` that quest)
  - in Data.lua such a quest has `dr`, no `gv`, `dn` only when one creature drops the item, `ar` with its area, `az`
    when that area is most of the zone
"""
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import BASE, DATA, load_jsonl  # noqa: E402
from heal import AREA_SHARE, AREA_YARDS, DROP_SHARE, DROP_SPREAD, inside, point_sized  # noqa: E402

problems = []
quests = {r['id']: r for r in load_jsonl(DATA / 'final' / 'quests.jsonl')}
placed = {}
for i, q in quests.items():
    first = next((g for g in q['facts'].get('givers') or [] if g.get('at') and g['at'][1] is not None), None)
    for g in q['facts'].get('givers') or []:
        if str(g.get('key')).startswith('drop:') != bool(g.get('drop')):
            problems.append(f'{i}: giver {g.get("key")} is a drop spot under the wrong key')
    if not first or not first.get('drop'):
        continue
    placed[i] = first
    if first.get('inside'):
        if first.get('at_basis') != 'dungeon entrance':
            problems.append(f'{i}: marked inside but not placed at a way in')
        continue
    if first['drop'] == 'reward':                                 # where the quest that rewards the item is handed in
        if not first.get('reward') or first.get('area'):
            problems.append(f'{i}: a reward spot without its quest, or with an area')
        continue
    area = q['facts'].get('drop_area')
    if not area:
        problems.append(f'{i}: an outdoor drop spot with no drop_area')
        continue
    x0, y0, x1, y1 = area['box']
    m, x, y = first['at']
    yards = area.get('yards')
    wide = (yards > AREA_YARDS or area['spread'] >= AREA_SHARE) if yards is not None else area['spread'] >= DROP_SPREAD
    own = q['facts'].get('map_id') == area['map']
    if not own and area['share'] < DROP_SHARE:
        problems.append(f'{i}: placed outside its own zone though only {area["share"]} of its sources are on that map')
    if bool(first.get('wide')) != wide or bool(area.get('wide')) != wide:
        problems.append(f'{i}: wide or not, against AREA_YARDS and AREA_SHARE ({yards} yards, {area["spread"]} of the map)')
    if bool(first.get('area')) != (not point_sized(yards)):
        problems.append(f'{i}: an area kept or left out against POINT_YARDS ({yards} yards)')
    if m != area['map'] or not (x0 - 1e-4 <= x <= x1 + 1e-4 and y0 - 1e-4 <= y <= y1 + 1e-4):
        problems.append(f'{i}: spot {first["at"]} is outside the area {area}')
    polys = first.get('area') or []
    if polys and not any(inside(poly, x, y) for poly in polys):
        problems.append(f'{i}: spot {first["at"]} is in none of the envelopes')
    if any(len(poly) < 6 or len(poly) % 2 or not all(0 <= v <= 1 for v in poly) for poly in polys):
        problems.append(f'{i}: an envelope that is not a polygon on the map')

lua = (BASE / 'addon' / 'Delphi' / 'Data.lua').read_text(encoding='utf-8')
rows = {int(n): body for n, body in re.findall(r'^\[(\d+)\]=\{(.*)\},?\s*$', lua, re.M)}
for i, body in rows.items():
    dr = re.search(r'\bdr=(\d)', body)
    if bool(dr) != (i in placed):
        problems.append(f'{i}: Data.lua has dr={dr and dr.group(1)} but the catalogue says {"a drop spot" if i in placed else "no drop spot"}')
    if dr and re.search(r'\bgv=', body):
        problems.append(f'{i}: a drop spot shipped with a giver (gv)')
    if re.search(r'\bdn=', body) and not (dr and dr.group(1) == '1'):
        problems.append(f'{i}: dn without dr=1')
    if bool(re.search(r'\baz=1', body)) != bool(i in placed and placed[i].get('wide')):
        problems.append(f'{i}: Data.lua and the catalogue disagree on whether its area is most of the zone (az)')
    if bool(re.search(r'\bar=', body)) != bool(i in placed and placed[i].get('area')):
        problems.append(f'{i}: Data.lua and the catalogue disagree on its drop area (ar)')

print(f'drop spots: {len(placed)} in the catalogue, {sum(1 for i in placed if i in rows)} shipped')
for p in problems[:40]:
    print('  ' + p)
sys.exit(f'{len(problems)} problems' if problems else 0)
