"""Assemble the catalogue from the Efficient Games base, the rebuilt chains and our annotations, healed by the game and QuestieDB.

Reads data/eg, data/chains-clean, data/annotations, and through heal.py data/game (the in-game scrape) and data/questie. Writes under data/final/:
  quests.jsonl     every quest the server describes: facts, minimum-bar tags, its reading if it has one
  chains.jsonl     every chain: members, reading, mood and subject profiles, related stories
  required.jsonl   the minimum-bar quests on their own
  to-read.json     what a future reading pass should pick up
  summary.json
A quest is in the catalogue only if the server describes it.
"""
import collections
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import ANN, CHAINS, CREDIT, EG, FACETS, FEEL, FINAL, JUNK, OTHER_ALIASES, dump_jsonl, load_jsonl, profile, promote_tags  # noqa: E402
from heal import heal  # noqa: E402
from ingest import chain_key  # noqa: E402
from required import tag_all  # noqa: E402


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    facts = {r['id']: r for r in load_jsonl(EG / 'quests.jsonl') if r['live']}
    # The game's own answers and QuestieDB fill what Efficient Games left empty, each healed fact marked with its source.
    # This runs first, so that the inferences further down (a chain's side, one-sided zones) start from the healed facts.
    healing = heal(facts)
    texts = {r['id']: r for r in load_jsonl(EG / 'quest-text.jsonl')}
    chains = load_jsonl(CHAINS / 'chains.jsonl')
    q_ann = {r['id']: r for r in load_jsonl(ANN / 'quest-readings.jsonl')}
    c_ann = {chain_key(r['quest_ids']): r for r in load_jsonl(ANN / 'chain-readings.jsonl')}
    f_ann = load_jsonl(ANN / 'facet-tags.jsonl')
    f_quest = {r['id']: r for r in f_ann if r['kind'] == 'quest'}
    f_chain = {chain_key(r['quest_ids']): r for r in f_ann if r['kind'] == 'chain'}
    required = tag_all(facts, texts, chains)
    # Quests that were one chain until a reader split it: they keep the name of that chain, so the parts can be followed together.
    joined = {i: j['group'] for j in load_jsonl(CHAINS / 'joined.jsonl') for part in j['parts'] for i in part} if (CHAINS / 'joined.jsonl').exists() else {}
    for i, group in joined.items():
        if i in facts:
            facts[i]['joined_group'] = group
    chain_of = {i: c['chain_id'] for c in chains for i in c['quest_ids']}

    quests, src, state = {}, collections.Counter(), collections.Counter()
    for i, r in facts.items():
        a = q_ann.get(i)
        reading_state = None
        if a:
            if not r['text']['sig']:
                reading_state = 'read from text Efficient Games does not have' if a['reading'].get('text_sufficiency') != 'none' else 'current'
            elif a['text_sig'] and a['text_sig'] != r['text']['sig']:
                reading_state = 'text changed since it was read'
            elif 'read before its offer text was on record' in a['notes']:
                reading_state = 'read before its offer text was on record'
            else:
                reading_state = 'current'
        src[a['source'] if a else 'none'] += 1
        state[reading_state or 'no reading'] += 1
        quests[i] = {'id': i, 'title': r['title'], 'chain_id': chain_of.get(i), 'required': required.get(i, {}),
                     'facts': {k: v for k, v in r.items() if k not in ('id', 'title', 'live')},
                     'reading_source': a['source'] if a else None, 'reading_state': reading_state, 'reading_notes': a['notes'] if a else [],
                     'reading': a['reading'] if a else None,
                     'facets': promote_tags(f_quest[i]['tags']) if i in f_quest else None}      # a quest inside a chain carries none of its own; see the chain

    # Side for quests whose own record does not settle it: a chain's quests share a side when its settled members agree.
    filled = 0
    for c in chains:
        ids = [i for i in c['quest_ids'] if i in quests]
        known = {quests[i]['facts']['side'] for i in ids if quests[i]['facts']['side_basis'] != 'unknown'}
        if len(known) == 1:
            for i in ids:
                f = quests[i]['facts']
                if f['side_basis'] == 'unknown':
                    f['side'], f['side_basis'] = next(iter(known)), 'same chain as quests of that side'
                    filled += 1

    # A hint, kept apart from `side`: an unsettled quest on a zone map where every settled quest belongs to one side (a starting
    # zone, a capital) most likely belongs to that side too. Contested zones never qualify, however lopsided the recordings are.
    tally = collections.defaultdict(collections.Counter)
    for q in quests.values():
        if q['facts']['map_id'] and q['facts']['side'] != 'Unknown':
            tally[q['facts']['map_id']][q['facts']['side']] += 1
    one_sided = {}
    for m, c in tally.items():
        big, small = max(c['Alliance'], c['Horde']), min(c['Alliance'], c['Horde'])
        if c['Both'] <= 0.15 * (big + small) and ((small == 0 and big >= 20) or (small <= 1 and big >= 50)):
            one_sided[m] = 'Alliance' if c['Alliance'] > c['Horde'] else 'Horde'
    hinted = 0
    for q in quests.values():
        f = q['facts']
        # heal.py may have left a hint of its own (who the giver is friendly to). A one-sided zone says more than a hint of
        # "both sides"; a hint of one side stands.
        if f['side'] != 'Unknown':
            f['side_hint'], f['side_hint_basis'] = None, None
        elif f.get('side_hint') not in ('Alliance', 'Horde') and one_sided.get(f['map_id']):
            f['side_hint'], f['side_hint_basis'] = one_sided[f['map_id']], 'every settled quest on its zone map is of that side'
        else:
            f.setdefault('side_hint', None)
        hinted += bool(f['side_hint'])

    out_chains, csrc = [], collections.Counter()
    for c in chains:
        ids = [i for i in c['quest_ids'] if i in quests]
        if len(ids) < 2:
            continue
        a = c_ann.get(chain_key(ids))
        csrc[a['source'] if a else 'none'] += 1
        reading = a['reading'] if a else None
        sides = {quests[i]['facts']['side'] for i in ids}
        row = {'chain_id': c['chain_id'], 'quest_ids': ids, 'levels': c['levels'], 'side': next(iter(sides)) if len(sides) == 1 else 'Mixed',
               'xp': sum(quests[i]['facts']['xp'] or 0 for i in ids),
               'kill_xp_estimate': sum((quests[i]['facts']['kill_estimate'] or {}).get('xp', 0) for i in ids), 'evidence': c['evidence'],
               'related': c['related'], 'variant_of': c['variant_of'], 'may_continue_from': c['may_continue_from'],
               'joined_group': c.get('joined_group'),
               'required_kinds': sorted({k for i in ids for k in quests[i]['required']}),
               'reading_source': a['source'] if a else None, 'reading': reading,
               'facets': promote_tags(f_chain[chain_key(ids)]['tags']) if chain_key(ids) in f_chain else None}
        own_m, own_s = (reading['moods'], reading['subjects']) if reading else ([], [])
        steps_m = [((quests[i]['reading'] or {}).get('moods') or []) for i in ids]
        steps_s = [((quests[i]['reading'] or {}).get('subjects') or []) for i in ids]
        for field, own, steps in (('mood', own_m, steps_m), ('subject', own_s, steps_s)):
            classes, counts = profile(own, steps)
            row[f'{field}_profile'] = {d: {'role': r, 'steps': counts[d]} for d, r in classes.items()}
            row[f'match_{field}s'] = [d for d, r in classes.items() if r != 'passing']
        out_chains.append(row)

    FINAL.mkdir(parents=True, exist_ok=True)
    dump_jsonl(FINAL / 'quests.jsonl', [quests[i] for i in sorted(quests)])
    dump_jsonl(FINAL / 'chains.jsonl', out_chains)
    dump_jsonl(FINAL / 'required.jsonl', [{'id': i, 'title': quests[i]['title'], 'level': quests[i]['facts']['level'], 'min_level': quests[i]['facts']['min_level'],
                                           'side': quests[i]['facts']['side'], 'races': quests[i]['facts']['races'], 'chain_id': quests[i]['chain_id'],
                                           'required': quests[i]['required']}
                                          for i in sorted(quests) if quests[i]['required']])
    readable = lambda q: q['facts']['text']['offer'] and not JUNK.search(q['title'] or '')
    to_read = {
        'quests_never_read': sorted(i for i, q in quests.items() if not q['reading'] and readable(q)),
        'quests_whose_text_changed': sorted(i for i, q in quests.items() if q['reading_state'] == 'text changed since it was read'),
        'quests_read_before_offer_text': sorted(i for i, q in quests.items() if q['reading_state'] == 'read before its offer text was on record'),
        'chains_without_a_reading': [c['chain_id'] for c in out_chains if not c['reading']],
    }
    (FINAL / 'to-read.json').write_text(json.dumps(to_read), encoding='utf-8')

    # Facet tags: how many stories (chains and standalone quests) carry each value, and how many quests that brings.
    facet_counts, facet_other = {f: collections.Counter() for f in FACETS}, {f: collections.Counter() for f in FACETS}
    facet_quests = {f: collections.Counter() for f in FACETS}
    tagged_things = [(c['facets'], len(c['quest_ids'])) for c in out_chains if c['facets']] + [(q['facets'], 1) for q in quests.values() if q['facets']]
    for tags, size in tagged_things:
        for f in FACETS:
            for t in tags.get(f) or []:
                label = (t.get('name') or '').strip() if f == 'place' else t['v']
                if t['v'] == 'other':
                    name = (t.get('name') or '?').strip().lower()
                    facet_other[f][OTHER_ALIASES.get(name, name)] += 1
                if label and t['w'] == 'main':
                    facet_counts[f][label] += 1
                    facet_quests[f][label] += size

    read = [q for q in quests.values() if q['reading']]
    in_chain = {i for c in out_chains for i in c['quest_ids']}
    req = [q for q in quests.values() if q['required']]
    summary = {
        'credit': CREDIT, 'changed': 'Efficient Games data merged across builds and reduced to facts; classifications, chains and tags are our own additions',
        'catalogue_quests': len(quests), 'with_reading': len(read), 'reading_source': dict(src), 'reading_state': dict(state),
        'chains': len(out_chains), 'chain_reading_source': dict(csrc), 'quests_in_chains': len(in_chain), 'standalone_quests': len(quests) - len(in_chain),
        'chains_with_a_mood': sum(bool(c['match_moods']) for c in out_chains), 'chains_with_a_subject': sum(bool(c['match_subjects']) for c in out_chains),
        'standalone_with_a_mood': sum(1 for q in read if q['id'] not in in_chain and q['reading'].get('moods')),
        'weight': dict(collections.Counter(q['reading'].get('narrative_weight') for q in read)),
        'quest_moods': dict(collections.Counter(m for q in read for m in q['reading'].get('moods') or []).most_common()),
        'chain_moods': dict(collections.Counter(m for c in out_chains if c['reading'] for m in c['reading']['moods']).most_common()),
        'chain_subjects': dict(collections.Counter(s for c in out_chains if c['reading'] for s in c['reading']['subjects']).most_common()),
        'required_quests': {'total': len(req), 'with_reading': sum(bool(q['reading']) for q in req),
                            'by_kind': dict(collections.Counter(k for q in req for k in q['required'])),
                            'class_core': dict(collections.Counter(q['required']['class']['classes'][0] for q in req if q['required'].get('class', {}).get('tier') == 'core').most_common()),
                            'class_by_how': dict(collections.Counter(q['required']['class']['how'] for q in req if 'class' in q['required']))},
        'race_scope': dict(collections.Counter(q['facts']['race_scope'] for q in quests.values())),
        'quests_per_race': dict(collections.Counter(n for q in quests.values() for n in q['facts']['races'] or []).most_common()),
        'race_limited_by_kind': dict(collections.Counter(k for q in quests.values() if q['facts']['races'] for k in (q['required'] or {'story or other': 1}))),
        'side': dict(collections.Counter(q['facts']['side'] for q in quests.values())),
        'side_basis': dict(collections.Counter(q['facts']['side_basis'] for q in quests.values())), 'side_filled_from_chain': filled,
        'side_unknown_with_a_hint': hinted, 'side_hints': dict(collections.Counter(f"{q['facts']['side_hint']}: {q['facts'].get('side_hint_basis')}" for q in quests.values() if q['facts'].get('side_hint'))),
        'one_sided_zone_maps': len(one_sided),
        'xp_basis': dict(collections.Counter(q['facts']['xp_basis'] for q in quests.values())),
        'healing': healing,
        'with_a_pick_up_spot': sum(any(g.get('at') and g['at'][1] is not None for g in q['facts']['givers'] or []) for q in quests.values()),
        'relations': {'chains_with_related_stories': sum(bool(c['related']) for c in out_chains), 'chains_with_variants': sum(bool(c['variant_of']) for c in out_chains)},
        'facets': {'chains_tagged': sum(bool(c['facets']) for c in out_chains), 'standalone_quests_tagged': sum(bool(q['facets']) for q in quests.values()),
                   'main_tags_by_value (stories, quests)': {f: {v: [n, facet_quests[f][v]] for v, n in facet_counts[f].most_common(40)} for f in FACETS},
                   'values_missing_from_the_lists': {f: dict(facet_other[f].most_common(25)) for f in FACETS if facet_other[f]}},
        'to_read': {k: len(v) for k, v in to_read.items()},
        'unused_annotations': {'quest_readings_for_quests_not_live': sum(1 for i in q_ann if i not in quests),
                               'chain_readings_matching_no_current_chain': len(c_ann) - sum(bool(c['reading']) for c in out_chains)},
    }
    (FINAL / 'summary.json').write_text(json.dumps(summary, indent=1), encoding='utf-8')
    for k, v in summary.items():
        print(f'{k}: {v}')
    feel = sum(sum((q['reading'].get('feel') or {}).get(k, 0) for k in FEEL) for q in read) / max(1, len(read))
    print('mean feel total per read quest:', round(feel, 2))


if __name__ == '__main__':
    main()
