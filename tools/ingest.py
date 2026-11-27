"""Take reader output into data/annotations, the one place our own work lives.

  ingest.py readings <pass folder> <label>    a reading pass: <folder>/manifest.json and <folder>/readings/*.jsonl
  ingest.py verdicts <folder>                 link verdicts: <folder>/*.jsonl
  ingest.py facets <folder>                   facet tags: <folder>/manifest.json and <folder>/tags/*.jsonl
  ingest.py splits <folder>                   split verdicts: <folder>/manifest.json and <folder>/verdicts/*.jsonl

Annotation files (one JSON object per line):
  quest-readings.jsonl   keyed by quest id. A later reading of the same quest replaces the earlier one.
  chain-readings.jsonl   keyed by the exact set of quests the reader was shown. It applies to a chain only while the chain
                         still has exactly those quests; if chains are rebuilt differently, the reading waits unused.
  link-verdicts.jsonl    keyed by quest pair.
  facet-tags.jsonl       people, place, conflict, order, craft, power: per chain (keyed like chain readings) or per standalone quest.
  chain-splits.jsonl     a second reader's verdict on a chain a first reader doubted is one story: keep it whole, or the
                         parts it comes apart into. Keyed like chain readings, so it applies only while the chain has
                         exactly those quests. rebuild_chains.py cuts the chain along the parts.
A second reader's file (<packet>.review.jsonl) replaces the first reader's lines for the same quest or chain.
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import ANN, CHAINS, EG, FACETS, MOODS, SUBJECTS, dump_jsonl, load_jsonl, read_reader_file  # noqa: E402

DROP = ('kind', 'packet', 'auto', 'required', 'id', 'chain_id', 'quest_ids', 'step_moods', 'any_moods', 'step_subjects', 'any_subjects', 'mood_profile',
        'match_moods', 'passing_moods', 'subject_profile', 'match_subjects', 'passing_subjects', 'from_step_readings')


def tidy(o):
    r = {k: v for k, v in o.items() if k not in DROP}
    r['moods'] = [m for m in (r.get('moods') or []) if m in MOODS]
    r['subjects'] = [s for s in (r.get('subjects') or []) if s in SUBJECTS][:2]
    return r


def chain_key(ids):
    return ','.join(map(str, sorted(ids)))


class Store:
    def __init__(self):
        self.quests = {r['id']: r for r in load_jsonl(ANN / 'quest-readings.jsonl')}
        self.chains = {chain_key(r['quest_ids']): r for r in load_jsonl(ANN / 'chain-readings.jsonl')}
        self.verdicts = {(r['a'], r['b']): r for r in load_jsonl(ANN / 'link-verdicts.jsonl')}
        self.sig = {r['id']: r['text'] for r in load_jsonl(EG / 'quests.jsonl')}

    def add_quest(self, qid, reading, source, packet=None, notes=()):
        t = self.sig.get(qid) or {}
        notes = list(notes)
        if not t.get('offer') and reading.get('text_sufficiency') not in (None, 'none'):
            notes.append('read from text Efficient Games does not have')
        self.quests[qid] = {'id': qid, 'source': source, 'packet': packet, 'text_sig': t.get('sig'), 'notes': notes, 'reading': tidy(reading)}

    def add_chain(self, ids, reading, source, packet=None, chain_id=None):
        self.chains[chain_key(ids)] = {'quest_ids': list(ids), 'chain_id_when_read': chain_id, 'source': source, 'packet': packet, 'reading': tidy(reading)}

    def save(self):
        dump_jsonl(ANN / 'quest-readings.jsonl', [self.quests[k] for k in sorted(self.quests)])
        dump_jsonl(ANN / 'chain-readings.jsonl', sorted(self.chains.values(), key=lambda r: (min(r['quest_ids']), len(r['quest_ids']))))
        dump_jsonl(ANN / 'link-verdicts.jsonl', [self.verdicts[k] for k in sorted(self.verdicts)])


def ingest_readings(store, folder, label):
    folder = pathlib.Path(folder)
    manifest = json.loads((folder / 'manifest.json').read_text(encoding='utf-8'))
    members = manifest.get('chain_members') or {}
    current = {c['chain_id']: c['quest_ids'] for c in load_jsonl(CHAINS / 'chains.jsonl')}
    problems, n_q, n_c, reviewed = [], 0, 0, 0
    for p in manifest['packets'] + manifest.get('chainlines', []):
        files = sorted((folder / 'readings').glob(f"{p['id']}*.jsonl"), key=lambda f: ('.review' in f.name, f.name))
        if not files:
            problems.append(f"{p['id']}: no output")
            continue
        got_q, got_c = {}, {}
        for f in files:
            for o in read_reader_file(f, problems):
                reviewed += '.review' in f.name
                (got_q if o['kind'] == 'quest' else got_c)[o.get('id') if o['kind'] == 'quest' else o.get('chain_id')] = o
        want_q, want_c = set(p.get('quest_ids', [])), set(p.get('chains', []))
        if want_q - got_q.keys():
            problems.append(f"{p['id']}: missing quests {sorted(want_q - got_q.keys())[:12]}")
        if want_c - got_c.keys():
            problems.append(f"{p['id']}: missing chains {sorted(want_c - got_c.keys())[:12]}")
        for qid in want_q & got_q.keys():
            store.add_quest(qid, got_q[qid], label, p['id'])
            n_q += 1
        for c in want_c & got_c.keys():
            ids = members.get(c) or current.get(c)
            if not ids:
                problems.append(f"{p['id']}: chain {c} is not in the manifest or the current chains")
                continue
            from_notes = bool(got_c[c].get('from_step_readings')) or p in manifest.get('chainlines', [])
            store.add_chain(ids, got_c[c], label + (', from step notes' if from_notes else ''), p['id'], c)
            n_c += 1
    print(f'{label}: {n_q} quest readings, {n_c} chain readings, {reviewed} second-reader lines, {len(problems)} problems')
    for p in problems[:25]:
        print('  !', p)
    return problems


def ingest_verdicts(store, folder):
    n = bad = 0
    for f in sorted(pathlib.Path(folder).glob('*.jsonl')):
        for line in f.read_text(encoding='utf-8').splitlines():
            line = line.strip()
            if not line.startswith('{'):
                continue
            try:
                v = json.loads(line)
                a, b = (int(x) for x in str(v['pair']).split('-'))
            except (ValueError, KeyError):
                bad += 1
                continue
            if v.get('verdict') not in ('continues', 'same_story', 'variant', 'unrelated'):
                bad += 1
                continue
            store.verdicts[(a, b)] = {'a': a, 'b': b, 'verdict': v['verdict'], 'first': v.get('first'), 'confidence': v.get('confidence'),
                                      'evidence': v.get('evidence', ''), 'packet': f.stem}
            n += 1
    print(f'verdicts: {n} taken, {bad} unreadable lines')


def ingest_splits(folder):
    """Split verdicts from <folder>/manifest.json and <folder>/verdicts/*.jsonl into annotations/chain-splits.jsonl."""
    folder = pathlib.Path(folder)
    manifest = json.loads((folder / 'manifest.json').read_text(encoding='utf-8'))
    members = manifest['chain_members']
    store = {chain_key(r['quest_ids']): r for r in load_jsonl(ANN / 'chain-splits.jsonl')} if (ANN / 'chain-splits.jsonl').exists() else {}
    problems, kept, split = [], 0, 0
    for p in manifest['packets']:
        f = folder / 'verdicts' / f"{p['id']}.jsonl"
        if not f.exists():
            problems.append(f"{p['id']}: no output")
            continue
        got = {}
        for n, line in enumerate(f.read_text(encoding='utf-8').splitlines(), 1):
            if line.strip().startswith('{'):
                try:
                    o = json.loads(line)
                    got[o['chain_id']] = o
                except (ValueError, KeyError):
                    problems.append(f'{f.name}:{n}: unreadable')
        for c in p['chains']:
            o, ids = got.get(c), members[c]
            if not o or o.get('verdict') not in ('keep', 'split'):
                problems.append(f"{p['id']}: no verdict for {c}")
                continue
            row = {'quest_ids': ids, 'chain_id_when_read': c, 'verdict': o['verdict'], 'reason': str(o.get('reason') or ''), 'packet': p['id'], 'source': manifest.get('label')}
            if o['verdict'] == 'split':
                parts = o.get('parts')
                flat = [i for part in parts or [] for i in part] if isinstance(parts, list) and all(isinstance(x, list) for x in parts) else None
                if not flat or sorted(flat) != sorted(ids) or len(parts) < 2:
                    problems.append(f"{p['id']}: {c}: the parts do not use each of the chain's quests exactly once; not taken")
                    continue
                order = {i: n for n, i in enumerate(ids)}
                row['parts'] = [sorted(part, key=order.get) for part in parts]
                split += 1
            else:
                kept += 1
            store[chain_key(ids)] = row
    dump_jsonl(ANN / 'chain-splits.jsonl', sorted(store.values(), key=lambda r: (min(r['quest_ids']), len(r['quest_ids']))))
    print(f'splits: {split} chains to split, {kept} to keep whole | {len(store)} verdicts in annotations | {len(problems)} problems')
    for p in problems[:25]:
        print('  !', p)
    return problems


def clean_tag(facet, t, problems, where):
    """One facet tag, checked against the fixed list. A value the list lacks is kept as 'other' with its name, never dropped."""
    if not isinstance(t, dict) or not t.get('v'):
        problems.append(f'{where}: {facet} tag is not an object with "v"')
        return None
    v = str(t['v']).strip().lower().replace(' ', '_')
    out = {'v': v, 'w': t.get('w') if t.get('w') in ('main', 'minor') else 'minor'}
    for extra in ('name', 'front', 'view'):
        if t.get(extra):
            out[extra] = str(t[extra]).strip()
    if v not in FACETS[facet]:
        out['v'], out['name'] = ('landmark' if facet == 'place' else 'other'), out.get('name') or str(t['v'])
        if facet != 'place':
            problems.append(f"{where}: {facet} value {t['v']!r} is not in the list; kept as other")
    if facet == 'place' and not out.get('name'):
        return None
    return out


def ingest_facets(folder):
    """Facet tags (docs/FACETS.md) from <folder>/manifest.json and <folder>/tags/*.jsonl into annotations/facet-tags.jsonl."""
    folder = pathlib.Path(folder)
    manifest = json.loads((folder / 'manifest.json').read_text(encoding='utf-8'))
    members = manifest['chain_members']
    have = load_jsonl(ANN / 'facet-tags.jsonl')
    store = {('chain', chain_key(r['quest_ids'])) if r['kind'] == 'chain' else ('quest', r['id']): r for r in have}
    problems, n_c, n_q = [], 0, 0
    for p in manifest['packets']:
        files = sorted((folder / 'tags').glob(f"{p['id']}*.jsonl"))
        if not files:
            problems.append(f"{p['id']}: no output")
            continue
        got = {}
        for f in files:
            for n, line in enumerate(f.read_text(encoding='utf-8').splitlines(), 1):
                line = line.strip()
                if not line.startswith('{'):
                    continue
                try:
                    o = json.loads(line)
                except json.JSONDecodeError as e:
                    problems.append(f'{f.name}:{n} bad JSON ({e.msg})')
                    continue
                key = str(o.get('id')) if o.get('kind') == 'chain' else o.get('id')
                if isinstance(key, str) and key.isdigit() and o.get('kind') == 'quest':
                    key = int(key)
                got[(o.get('kind'), key)] = (o, f'{f.name}:{n}')
        want = [('chain', c) for c in p['chains']] + [('quest', q) for q in p['quest_ids']]
        missing = [k[1] for k in want if k not in got]
        if missing:
            problems.append(f"{p['id']}: missing {missing[:12]}")
        for kind, key in want:
            if (kind, key) not in got:
                continue
            o, where = got[(kind, key)]
            tags = {}
            for facet in FACETS:
                cleaned = [clean_tag(facet, t, problems, where) for t in (o.get(facet) or [])]
                tags[facet] = [t for t in cleaned if t]
            row = {'kind': kind, 'packet': p['id'], 'tags': tags, 'evidence': o.get('evidence') or '', 'confidence': o.get('confidence'), 'unsure': o.get('unsure')}
            if kind == 'chain':
                row = {'kind': 'chain', 'quest_ids': members[key], 'chain_id_when_read': key, **{k: v for k, v in row.items() if k != 'kind'}}
                store[('chain', chain_key(members[key]))] = row
                n_c += 1
            else:
                row = {'kind': 'quest', 'id': key, **{k: v for k, v in row.items() if k != 'kind'}}
                store[('quest', key)] = row
                n_q += 1
    rows = sorted(store.values(), key=lambda r: (r['kind'], min(r['quest_ids']) if r['kind'] == 'chain' else r['id']))
    dump_jsonl(ANN / 'facet-tags.jsonl', rows)
    print(f'facets: {n_c} chain lines, {n_q} quest lines taken | {len(rows)} in annotations | {len(problems)} problems')
    for p in problems[:40]:
        print('  !', p)
    return problems


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    if len(sys.argv) < 3 or sys.argv[1] not in ('readings', 'verdicts', 'facets', 'splits') or (sys.argv[1] == 'readings' and len(sys.argv) < 4):
        sys.exit(__doc__)
    if sys.argv[1] == 'splits':
        ingest_splits(sys.argv[2])
        sys.exit()
    if sys.argv[1] == 'facets':
        ingest_facets(sys.argv[2])
        sys.exit()
    s = Store()
    if sys.argv[1] == 'readings':
        ingest_readings(s, sys.argv[2], sys.argv[3])
    else:
        ingest_verdicts(s, sys.argv[2])
    s.save()
