"""Shortlist pairs of quests that may belong to one story but are not linked in the rebuilt chains, and write packets for readers to judge.

A pair is shortlisted only on Efficient Games signals: a handoff (one is handed in to whoever gives the other), a recorded play order,
or rare proper nouns that both texts share. Pairs already judged (data/annotations/link-verdicts.jsonl) are skipped.
Readers then decide from the text, using docs/LINK-RUBRIC.md. Output: work/links/pairs.jsonl and work/links/packets/L###.md.
Readers write work/links/verdicts/<packet>.jsonl; then: ingest.py verdicts work/links/verdicts
"""
import collections
import json
import math
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import ANN, CHAINS, JUNK, WORK, load_jsonl  # noqa: E402
from questtext import Quests  # noqa: E402

OUT = WORK / 'links'
PER_PACKET = 36
MAX_PER_QUEST = 3
NOUN = re.compile(r"(?<![.!?]\s)(?<!^)\b[A-Z][a-z']{2,}(?:[ -][A-Z][a-z']{2,})*\b", re.M)
STOP = {'The', 'You', 'Your', 'Alliance', 'Horde', 'Azeroth', 'Light', 'Stormwind', 'Orgrimmar', 'Ironforge', 'Darnassus', 'Undercity', 'Thunder Bluff', 'Kalimdor',
        'Eastern Kingdoms', 'Warchief', 'King', 'Lady', 'Lord', 'Master', 'Captain', 'Commander', 'Elune', 'Earthmother', 'Scourge', 'Forsaken'}


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    Q = Quests()
    chains = load_jsonl(CHAINS / 'chains.jsonl')
    cid = {i: c['chain_id'] for c in chains for i in c['quest_ids']}
    edges = load_jsonl(CHAINS / 'edges.jsonl')
    has_out = {e['from'] for e in edges if e['membership']}
    has_in = {e['to'] for e in edges if e['membership']}
    hinted = {(e['from'], e['to']) for e in edges if not e['membership']}
    judged = {(v['a'], v['b']) for v in load_jsonl(ANN / 'link-verdicts.jsonl')}
    live = [i for i in Q.q if i in Q.live and (Q.q[i]['offer'] or Q.q[i]['completion']) and not JUNK.search(Q.q[i]['title'] or '')]

    nouns, df = {}, collections.Counter()
    for i in live:
        x = Q.q[i]
        text = ' '.join((x['title'] or '', x['objective'], x['offer'], x['completion'])).replace('$B', ' ').replace('$N', ' ')
        ns = {n for n in NOUN.findall(text) if n not in STOP}
        ns |= {Q.npc_name[k] for k in Q.gives.get(i, set()) | Q.ends.get(i, set()) if k in Q.npc_name}
        nouns[i] = ns
        df.update(ns)
    rare = {n for n, c in df.items() if 2 <= c <= 12}
    by_noun = collections.defaultdict(set)
    for i, ns in nouns.items():
        for n in ns & rare:
            by_noun[n].add(i)
    enders_of = collections.defaultdict(set)
    for a in live:
        for k in Q.ends.get(a, ()):
            enders_of[k].add(a)

    def ok_pair(a, b):
        if a == b or cid.get(a, ('q', a)) == cid.get(b, ('q', b)) or (a, b) in judged or (b, a) in judged:
            return False
        ma, mb = Q.q[a]['mask'], Q.q[b]['mask']
        if ma and mb and not (ma & mb):
            return False
        la, lb = Q.q[a]['level'], Q.q[b]['level']
        return la is None or lb is None or -3 <= lb - la <= 12

    scored = {}
    for b in live:
        cands = collections.Counter()
        for k in Q.gives.get(b, ()):
            for a in enders_of[k]:
                if ok_pair(a, b) and a not in has_out and b not in has_in:
                    cands[a] += 2.0
        for n in nouns[b] & rare:
            for a in by_noun[n]:
                if a < b and ok_pair(a, b):
                    cands[a] += 1.0 / math.log(1 + df[n])
        for a, s in cands.items():
            shared = sorted(nouns[a] & nouns[b] & rare, key=lambda n: df[n])
            handoff = bool(Q.gives.get(b, set()) & Q.ends.get(a, set()))
            same_zone = Q.q[a]['zone_area'] and Q.q[a]['zone_area'] == Q.q[b]['zone_area']
            # Keep the strong candidates only: a handoff backed by a shared name, a recorded play order, or three shared rare names in one zone.
            if (handoff and shared) or (len(shared) >= 3 and same_zone) or (a, b) in hinted:
                scored[(a, b)] = (s + (1.5 if (a, b) in hinted else 0), handoff, shared[:5])
    per = collections.Counter()
    pairs = []
    for (a, b), (s, handoff, shared) in sorted(scored.items(), key=lambda kv: -kv[1][0]):
        if per[a] >= MAX_PER_QUEST or per[b] >= MAX_PER_QUEST:
            continue
        per[a] += 1
        per[b] += 1
        pairs.append({'pair': f'{a}-{b}', 'a': a, 'b': b, 'score': round(s, 2), 'handoff': handoff, 'shared': shared,
                      'a_chain': cid.get(a), 'b_chain': cid.get(b)})
    pairs.sort(key=lambda p: (Q.zone(p['a']), Q.q[p['a']]['level'] or 0, p['a'], p['b']))
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'packets').mkdir(exist_ok=True)
    for old in (OUT / 'packets').glob('*.md'):
        old.unlink()
    (OUT / 'pairs.jsonl').write_text(''.join(json.dumps(p, ensure_ascii=False) + '\n' for p in pairs), encoding='utf-8')
    ids = []
    for n in range(0, len(pairs), PER_PACKET):
        pid = f'L{n // PER_PACKET + 1:03d}'
        ids.append(pid)
        parts = [f'# Link packet {pid}', '']
        for p in pairs[n:n + PER_PACKET]:
            parts += [f"## PAIR {p['pair']}" + ('  (handed in to the giver of the other)' if p['handoff'] else ''), Q.block(p['a']), '', Q.block(p['b']), '']
        (OUT / 'packets' / f'{pid}.md').write_text('\n'.join(parts), encoding='utf-8')
    (OUT / 'packets.json').write_text(json.dumps(ids), encoding='utf-8')
    print(f'live quests with text {len(live)} | rare shared nouns {len(rare)} | candidate pairs {len(scored)} -> kept {len(pairs)} in {len(ids)} packets')
    print('kept with handoff', sum(p['handoff'] for p in pairs), '| both standalone', sum(not p['a_chain'] and not p['b_chain'] for p in pairs),
          '| chain to chain', sum(bool(p['a_chain']) and bool(p['b_chain']) for p in pairs))
    words = sum(len((OUT / 'packets' / f'{i}.md').read_text(encoding='utf-8').split()) for i in ids)
    print('packet words total', words, '| ids', ids[:3], '...', ids[-1] if ids else None)


if __name__ == '__main__':
    main()
