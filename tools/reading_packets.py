"""Packets for a reading pass over whatever data/final/to-read.json lists. Run finalize.py first.

  reading_packets.py <label> [--early]     --early also re-reads quests that were read before their offer text was on record

Written under work/reading-<label>/:
  packets/R###-<zone>.md   quest text. A chain with any quest to read is shown whole; steps already read are marked as context.
                            Standalone quests follow, grouped by zone.
  chainlines/C###.md        chains whose steps are all read but which have no chain reading. These show our step notes, not quest text.
  manifest.json             what each packet must return, and the members of every chain shown (so the reading stays tied to them)
Readers write to work/reading-<label>/readings/<packet id>.jsonl using docs/RUBRIC.md. Then: ingest.py readings work/reading-<label> "<label>"
"""
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import ANN, CHAINS, FINAL, WORK, load_jsonl  # noqa: E402
from questtext import Quests  # noqa: E402

MAX_QUESTS, MAX_WORDS, CHAINS_PER_CL = 36, 7500, 30


def slug(s):
    return re.sub(r'[^a-z0-9]+', '-', (s or 'unknown').lower()).strip('-') or 'unknown'


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    if not args:
        sys.exit(__doc__)
    out = WORK / f'reading-{slug(args[0])}'
    Q = Quests()
    todo = json.loads((FINAL / 'to-read.json').read_text(encoding='utf-8'))
    need = set(todo['quests_never_read']) | set(todo['quests_whose_text_changed'])
    if '--early' in sys.argv:
        need |= set(todo['quests_read_before_offer_text'])
    need &= set(Q.q)
    no_reading = set(todo['chains_without_a_reading'])
    chains = load_jsonl(CHAINS / 'chains.jsonl')
    in_chain = {i for c in chains for i in c['quest_ids']}
    notes = {r['id']: r['reading'] for r in load_jsonl(ANN / 'quest-readings.jsonl')}

    units, chainline, members = [], [], {}
    for c in chains:
        ids = [i for i in c['quest_ids'] if i in Q.q]
        mine = [i for i in ids if i in need]
        if not mine:
            if c['chain_id'] in no_reading:
                chainline.append(c)
                members[c['chain_id']] = c['quest_ids']
            continue
        members[c['chain_id']] = c['quest_ids']
        text = '\n'.join([f"## CHAIN {c['chain_id']} — {len(ids)} quests, shown in play order"] + [Q.block(i, 'NEEDS READING' if i in need else 'ALREADY READ') + '\n' for i in ids])
        units.append({'zone': Q.zone(ids[0]), 'level': Q.q[ids[0]]['level'] or 0, 'key': ids[0], 'text': text, 'words': len(text.split()), 'count': len(ids),
                      'todo': mine, 'chain': c['chain_id']})
    for i in sorted(need - in_chain):
        text = '## STANDALONE QUEST\n' + Q.block(i, 'NEEDS READING') + '\n'
        units.append({'zone': Q.zone(i), 'level': Q.q[i]['level'] or 0, 'key': i, 'text': text, 'words': len(text.split()), 'count': 1, 'todo': [i], 'chain': None})
    units.sort(key=lambda u: (u['zone'], u['level'], u['key']))

    packs, cur = [], []
    for u in units:
        if cur and (sum(x['count'] for x in cur) + u['count'] > MAX_QUESTS or sum(x['words'] for x in cur) + u['words'] > MAX_WORDS):
            packs.append(cur)
            cur = []
        cur.append(u)
    if cur:
        packs.append(cur)

    for sub in ('packets', 'chainlines', 'readings'):
        (out / sub).mkdir(parents=True, exist_ok=True)
    for sub in ('packets', 'chainlines'):
        for old in (out / sub).glob('*.md'):
            old.unlink()
    manifest = {'label': args[0], 'packets': [], 'chainlines': [], 'chain_members': members}
    for n, p in enumerate(packs, 1):
        zones = list(dict.fromkeys(u['zone'] for u in p))
        pid = f"R{n:03d}-{slug(zones[0]) if len(zones) == 1 else 'mixed'}"
        (out / 'packets' / f'{pid}.md').write_text(f'# Reading packet {pid}\n\n' + '\n'.join(u['text'] for u in p), encoding='utf-8')
        manifest['packets'].append({'id': pid, 'quest_ids': [i for u in p for i in u['todo']], 'chains': [u['chain'] for u in p if u['chain']],
                                    'quests_shown': sum(u['count'] for u in p), 'words': sum(u['words'] for u in p)})

    def step(i):
        r = notes.get(i) or {}
        feel = ' '.join(f'{k}{v}' for k, v in (r.get('feel') or {}).items() if v)
        return (f"- Q{i} {Q.q[i]['title'] if i in Q.q else r.get('name')} | level {Q.q[i]['level'] if i in Q.q else '?'} | {r.get('narrative_weight')} | {r.get('arc_role')}"
                f" | moods {r.get('moods')} | subjects {r.get('subjects')} | feel {feel or 'none'} | told-vs-plays {(r.get('dissonance') or {}).get('type')}\n"
                f"  what happens: {r.get('synopsis')}")

    for n in range(0, len(chainline), CHAINS_PER_CL):
        pid = f'C{n // CHAINS_PER_CL + 1:03d}'
        parts = [f'# Chain-line packet {pid}', '']
        for c in chainline[n:n + CHAINS_PER_CL]:
            parts += [f"## CHAIN {c['chain_id']} — {len(c['quest_ids'])} quests in play order"] + [step(i) for i in c['quest_ids']] + ['']
        (out / 'chainlines' / f'{pid}.md').write_text('\n'.join(parts), encoding='utf-8')
        manifest['chainlines'].append({'id': pid, 'chains': [c['chain_id'] for c in chainline[n:n + CHAINS_PER_CL]]})
    (out / 'manifest.json').write_text(json.dumps(manifest, indent=1), encoding='utf-8')
    print(f"{out}")
    print(f"text packets {len(manifest['packets'])}: quests to read {sum(len(p['quest_ids']) for p in manifest['packets'])}, shown {sum(p['quests_shown'] for p in manifest['packets'])},"
          f" chains {sum(len(p['chains']) for p in manifest['packets'])}, words {sum(p['words'] for p in manifest['packets']):,}")
    print(f"chain-line packets {len(manifest['chainlines'])}: chains {len(chainline)}")


if __name__ == '__main__':
    main()
