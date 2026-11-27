"""Packets for the facet-tagging pass (docs/FACETS.md): every chain, and every standalone quest that reads as a story.

  facet_packets.py <label> [--all]     --all also takes standalone quests that are work with flavour or plain work

Written under work/facets-<label>/: packets/F###-<zone>.md, tags/ (reader output goes here), manifest.json (what each packet
must return, and each chain's members so the tags stay tied to them). Anything already tagged in data/annotations is skipped.
Each run gets its own folder, so one run's reader output is never mistaken for another's.
Then: ingest.py facets work/facets-<label>
"""
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import ANN, FINAL, JUNK, WORK, load_jsonl  # noqa: E402
from ingest import chain_key  # noqa: E402
from questtext import Quests  # noqa: E402

MAX_QUESTS, MAX_WORDS = 40, 8000


def slug(s):
    return re.sub(r'[^a-z0-9]+', '-', (s or 'unknown').lower()).strip('-') or 'unknown'


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    label = [a for a in sys.argv[1:] if not a.startswith('--')]
    if not label:
        sys.exit(__doc__)
    OUT = WORK / f'facets-{slug(label[0])}'
    if (OUT / 'tags').exists() and any((OUT / 'tags').iterdir()):
        sys.exit(f'{OUT} already holds reader output; pick another label')
    weights = ('story', 'story_errand', 'flavored_work', 'plain_work') if '--all' in sys.argv else ('story', 'story_errand')
    Q = Quests()
    done = load_jsonl(ANN / 'facet-tags.jsonl')
    done_q = {r['id'] for r in done if r['kind'] == 'quest'}
    done_c = {chain_key(r['quest_ids']) for r in done if r['kind'] == 'chain'}
    units, members = [], {}
    for c in load_jsonl(FINAL / 'chains.jsonl'):
        ids = [i for i in c['quest_ids'] if i in Q.q]
        if not ids or chain_key(c['quest_ids']) in done_c:
            continue
        members[c['chain_id']] = c['quest_ids']
        text = '\n'.join([f"## CHAIN {c['chain_id']} — {len(ids)} quests, shown in play order"] + [Q.block(i) + '\n' for i in ids])
        units.append({'zone': Q.zone(ids[0]), 'level': Q.q[ids[0]]['level'] or 0, 'key': ids[0], 'text': text, 'words': len(text.split()), 'count': len(ids), 'chain': c['chain_id'], 'quest': None})
    for q in load_jsonl(FINAL / 'quests.jsonl'):
        i, r = q['id'], q['reading']
        if q['chain_id'] or not r or i not in Q.q or i in done_q or JUNK.search(q['title'] or '') or r.get('narrative_weight') not in weights:
            continue
        if not (Q.q[i]['offer'] or Q.q[i]['completion'] or Q.q[i]['objective']):
            continue
        text = '## QUEST\n' + Q.block(i) + '\n'
        units.append({'zone': Q.zone(i), 'level': Q.q[i]['level'] or 0, 'key': i, 'text': text, 'words': len(text.split()), 'count': 1, 'chain': None, 'quest': i})
    units.sort(key=lambda u: (u['zone'], u['level'], u['key']))
    packs, cur = [], []
    for u in units:
        if cur and (sum(x['count'] for x in cur) + u['count'] > MAX_QUESTS or sum(x['words'] for x in cur) + u['words'] > MAX_WORDS):
            packs.append(cur)
            cur = []
        cur.append(u)
    if cur:
        packs.append(cur)
    for sub in ('packets', 'tags'):
        (OUT / sub).mkdir(parents=True, exist_ok=True)
    for old in (OUT / 'packets').glob('*.md'):
        old.unlink()
    manifest = {'packets': [], 'chain_members': members}
    for n, p in enumerate(packs, 1):
        zones = list(dict.fromkeys(u['zone'] for u in p))
        pid = f"F{n:03d}-{slug(zones[0]) if len(zones) == 1 else 'mixed'}"
        (OUT / 'packets' / f'{pid}.md').write_text(f'# Facet packet {pid}\n\n' + '\n'.join(u['text'] for u in p), encoding='utf-8')
        manifest['packets'].append({'id': pid, 'chains': [u['chain'] for u in p if u['chain']], 'quest_ids': [u['quest'] for u in p if u['quest']],
                                    'quests_shown': sum(u['count'] for u in p), 'words': sum(u['words'] for u in p)})
    (OUT / 'manifest.json').write_text(json.dumps(manifest, indent=1), encoding='utf-8')
    (OUT / 'packet-ids.json').write_text(json.dumps([p['id'] for p in manifest['packets']]), encoding='utf-8')
    print(f"packets {len(packs)} | chains {sum(len(p['chains']) for p in manifest['packets'])} | standalone quests {sum(len(p['quest_ids']) for p in manifest['packets'])}"
          f" | quests shown {sum(p['quests_shown'] for p in manifest['packets'])} | words {sum(p['words'] for p in manifest['packets']):,}")
    print('largest packets:', sorted(((p['words'], p['id']) for p in manifest['packets']), reverse=True)[:4])


if __name__ == '__main__':
    main()
