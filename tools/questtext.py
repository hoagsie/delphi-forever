"""Quest text and facts for reader packets, from the Efficient Games base (data/eg) only.

Text is shown to readers only; it is never written into anything meant to ship.
"""
import collections
import json

from common import DATA, EG, load_jsonl, render


class Quests:
    def __init__(self):
        text = {r['id']: r for r in load_jsonl(EG / 'quest-text.jsonl')}
        self.q, self.live = {}, set()
        self.gives, self.ends, self.npc_name = collections.defaultdict(set), collections.defaultdict(set), {}
        for r in load_jsonl(EG / 'quests.jsonl'):
            i = r['id']
            if r['live']:
                self.live.add(i)
            if not r['in_quest_cache']:
                continue
            t = text.get(i, {})
            mask = int(r['race_mask'], 16) if r.get('race_mask') else 0
            self.q[i] = {'id': i, 'title': r['title'], 'level': r['level'] if r['level'] and r['level'] > 0 else None, 'min_level': r['min_level'], 'mask': mask,
                         'side': r['side'] if r['side'] != 'Unknown' else 'side not on record', 'next': r['next_quest_id'], 'zone_area': r['zone_area_id'], 'category': r['category_id'],
                         'objective': t.get('objective', ''), 'offer': t.get('offer', ''), 'progress': t.get('progress', ''), 'completion': t.get('completion', '')}
            for field, store in (('givers', self.gives), ('enders', self.ends)):
                for g in r[field]:
                    store[i].add(g['key'])
                    if g.get('name'):
                        self.npc_name[g['key']] = g['name']
        # Names for zone and category ids, for people reading packets. Optional: without the file, ids are shown.
        labels = DATA / 'labels.json'
        names = json.loads(labels.read_text(encoding='utf-8')) if labels.exists() else {}
        self.area, self.sort = names.get('area', {}), names.get('category', {})

    def zone(self, i):
        x = self.q[i]
        if x['zone_area']:
            return self.area.get(str(x['zone_area'])) or f"area {x['zone_area']}"
        if x['category']:
            return self.sort.get(str(x['category'])) or f"category {x['category']}"
        return 'unknown'

    def names(self, keys):
        return ', '.join(sorted({self.npc_name.get(k, k) for k in keys})) or 'unknown'

    def block(self, i, note=''):
        x = self.q[i]
        lines = [f"### Q{i} — {x['title']}" + (f'  [{note}]' if note else ''),
                 f"level {x['level'] or '?'} | {x['side']} | zone: {self.zone(i)} | given by: {self.names(self.gives.get(i, ()))} | turned in to: {self.names(self.ends.get(i, ()))}"]
        for label, k in (('OBJECTIVE', 'objective'), ('OFFER TEXT', 'offer'), ('IN-PROGRESS TEXT', 'progress'), ('COMPLETION TEXT', 'completion')):
            if x[k]:
                lines.append(f'{label}: {render(x[k])}')
        if not (x['offer'] or x['progress'] or x['completion']):
            lines.append('(no dialogue on record)')
        return '\n'.join(lines)
