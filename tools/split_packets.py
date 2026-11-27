"""Packets for a split pass: chains a reader doubted are one story, for a second reader to say where they come apart.

  split_packets.py <label> [--all]     chains whose reading says loosely_linked or not_really_a_story, or asks for review.
                                       Without --all only chains read in the newest pass (source in chain-readings) are taken.

Written under work/split-<label>/: packets/S###.md (each chain's steps with the notes readers already made, as in a
chain-line packet), manifest.json (the members of every chain shown). Readers write work/split-<label>/verdicts/S###.jsonl:
  {"chain_id": "c:5382", "verdict": "split", "parts": [[5382, 5515, ...], [5461, ...]], "reason": "..."}
  {"chain_id": "c:92640", "verdict": "keep", "reason": "..."}
Then: ingest.py splits work/split-<label>
"""
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import ANN, FINAL, WORK, load_jsonl  # noqa: E402

PER_PACKET = 14


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    if not args:
        sys.exit(__doc__)
    out = WORK / f'split-{args[0]}'
    quests = {q['id']: q for q in load_jsonl(FINAL / 'quests.jsonl')}
    newest = None
    if '--all' not in sys.argv:
        newest = load_jsonl(ANN / 'chain-readings.jsonl')[-1]['source'].split(',')[0]
        newest = max((r['source'].split(',')[0] for r in load_jsonl(ANN / 'chain-readings.jsonl') if r['source'].startswith(args[0])), default=newest)
    done = {','.join(map(str, sorted(r['quest_ids']))) for r in load_jsonl(ANN / 'chain-splits.jsonl')} if (ANN / 'chain-splits.jsonl').exists() else set()
    chosen = []
    for c in load_jsonl(FINAL / 'chains.jsonl'):
        r = c['reading']
        if not r or ','.join(map(str, sorted(c['quest_ids']))) in done:
            continue
        doubted = r.get('coherence') in ('loosely_linked', 'not_really_a_story') or (r.get('review') or {}).get('needed')
        if doubted and (newest is None or str(c.get('reading_source') or '').startswith(newest)):
            chosen.append(c)
    (out / 'packets').mkdir(parents=True, exist_ok=True)
    manifest = {'label': args[0], 'packets': [], 'chain_members': {}}
    for n in range(0, len(chosen), PER_PACKET):
        pid = f'S{n // PER_PACKET + 1:03d}'
        lines = [f'# Split packet {pid}', '']
        for c in chosen[n:n + PER_PACKET]:
            r = c['reading']
            manifest['chain_members'][c['chain_id']] = c['quest_ids']
            lines.append(f"## CHAIN {c['chain_id']} — {len(c['quest_ids'])} quests in play order")
            lines.append(f"first reader: coherence {r.get('coherence')}; arc: {r.get('arc')}")
            if (r.get('review') or {}).get('needed'):
                lines.append(f"first reader's doubt: {r['review'].get('reason')}")
            for i in c['quest_ids']:
                q = quests[i]
                f, rd = q['facts'], q['reading'] or {}
                giver = ', '.join(g.get('name') or g['key'] for g in (f['givers'] or [])[:2]) or 'unknown'
                lines.append(f"- Q{i} {q['title']} | level {f['level']} | side {f['side']} | given by {giver} | {rd.get('narrative_weight')} | {rd.get('arc_role')}"
                             f" | subjects {rd.get('subjects')}")
                lines.append(f"  what happens: {rd.get('synopsis') or '(no note)'}")
            lines.append('')
        (out / 'packets' / f'{pid}.md').write_text('\n'.join(lines), encoding='utf-8')
        manifest['packets'].append({'id': pid, 'chains': [c['chain_id'] for c in chosen[n:n + PER_PACKET]]})
    (out / 'manifest.json').write_text(json.dumps(manifest, indent=1), encoding='utf-8')
    print(f"{out}: {len(chosen)} chains in {len(manifest['packets'])} packets")


if __name__ == '__main__':
    main()
