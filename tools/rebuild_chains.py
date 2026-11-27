"""Build quest chains from the Efficient Games base, QuestieDB's quest order and our own link verdicts.

Evidence that joins quests into one chain:
  next       quest A's own next-quest pointer names B                               (Efficient Games, explicit)
  title      A and B share a title inside a series the game itself links            (our inference)
  reader     a reader confirmed from the text that B continues A                    (data/annotations/link-verdicts.jsonl)
  questie    QuestieDB's next-in-chain pointer from A names B                       (data/questie/quests.jsonl)
             Held against the game's own pointers, 2026-11-27: the same quest on 1,593 of the 1,618 quests where both
             have one; the 25 others are forks between class copies. It adds 478 pointers the game's record lacks.

  rebuild_chains.py                    build and write
  rebuild_chains.py --dry [options]    build, compare with the chains on disk, write nothing
  options: --questie=none|next|all     which QuestieDB links to use (default: see QUESTIE below)
           --hub=N                     a quest that N or more others require first is a gateway, not a story step

A join a reader has undone:
  joined     a second reader, shown a chain a first reader doubted, said it is two or more stories (or unrelated errands)
             and where it comes apart (data/annotations/chain-splits.jsonl). The links that cross from one part to
             another stop joining. Each part becomes its own chain, or its own quest; all of them carry the same
             `joined_group`, so the addon can still bring the parts in together if the player asks it to follow joins.

Kept as hints between chains, never used to join them:
  requires   QuestieDB says B cannot be taken until A is done. True of the game, but not a story link: with these as
             joins, a starting zone becomes one "story" of 75 quests and a library of 39 books another (dry run, 2026-11-27)
  handoff    A is handed in to whoever gives B, and every recording character had finished A before B
  related    a reader judged two quests part of the same story, but not back to back
  variant    a reader judged two quests the same quest for another class or side

Writes data/chains-clean/chains.jsonl, edges.jsonl, relations.jsonl and summary.json.
"""
import collections
import heapq
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import ANN, CHAINS, DATA, EG, JUNK, dump_jsonl, load_jsonl, norm  # noqa: E402

QUESTIE = 'next'    # 'none', 'next' (next-in-chain pointers only) or 'all' (also "requires first": for dry runs, see above)
HUB = 4             # a quest that this many others require first opens a zone or a hub; it joins nothing by that alone


def option(name, default):
    for a in sys.argv[1:]:
        if a.startswith(f'--{name}='):
            return a.split('=', 1)[1]
    return default


def components(nodes, edges):
    adj = collections.defaultdict(set)
    for a, b in edges:
        adj[a].add(b)
        adj[b].add(a)
    seen, out = set(), []
    for n in nodes:
        if n in seen:
            continue
        comp, stack = [], [n]
        seen.add(n)
        while stack:
            x = stack.pop()
            comp.append(x)
            for y in adj[x]:
                if y not in seen:
                    seen.add(y)
                    stack.append(y)
        out.append(sorted(comp))
    return out


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    q, gives, ends = {}, collections.defaultdict(set), collections.defaultdict(set)
    for r in load_jsonl(EG / 'quests.jsonl'):
        for g in r['givers']:
            gives[r['id']].add(g['key'])
        for g in r['enders']:
            ends[r['id']].add(g['key'])
        if r['live'] and r['in_quest_cache'] and not JUNK.search(r['title'] or ''):
            q[r['id']] = {'title': r['title'], 'level': r['level'] if r['level'] and r['level'] > 0 else None, 'min_level': r['min_level'],
                          'mask': int(r['race_mask'], 16) if r['race_mask'] else 0, 'next': r['next_quest_id']}
    before = {r['id']: set(r['before']) for r in load_jsonl(EG / 'played-before.jsonl')}
    use_questie, hub, dry = option('questie', QUESTIE), int(option('hub', HUB)), '--dry' in sys.argv
    questie = {r['id']: r for r in load_jsonl(DATA / 'questie' / 'quests.jsonl')} if use_questie != 'none' and (DATA / 'questie' / 'quests.jsonl').exists() else {}
    # Where the game's own record gives no race mask, QuestieDB's does: it stops a link from joining one side's quest to the other's.
    for i, r in questie.items():
        if i in q and not q[i]['mask'] and r.get('races'):
            q[i]['mask'] = r['races']
        if i in q:
            q[i]['classes'] = r.get('classes') or 0

    def compatible(a, b):
        ma, mb = q[a]['mask'], q[b]['mask']
        if ma and mb and (ma & mb) == 0:
            return False
        ca, cb = q[a].get('classes') or 0, q[b].get('classes') or 0
        return not ca or not cb or (ca & cb) != 0                    # nor one class's quest to another's

    edges = {}  # (a, b) -> evidence kinds

    def add(a, b, kind):
        if a != b and a in q and b in q:
            edges.setdefault((a, b), set()).add(kind)

    # A next-quest pointer from an Alliance-only quest to a Horde-only one (or back) is a slip in the game's data, not a story link.
    crossed = []
    for a, x in q.items():
        if x['next'] and x['next'] in q:
            if compatible(a, x['next']):
                add(a, x['next'], 'next')
            else:
                crossed.append([a, x['next']])
    tiers = {'next pointers': len(edges)}

    # Same title. A shared title means a series only when the game itself links two of its members
    # (Stalvan 66 -> 67). Without that, same-titled quests are usually the same quest for another class
    # or faction, and are left apart. Within a proven series, members the pointers miss are slotted in by id.
    by_title = collections.defaultdict(list)
    for a, x in q.items():
        if x['title']:
            by_title[norm(x['title'])].append(a)
    for ids in by_title.values():
        if len(ids) < 2:
            continue
        group = set(ids)
        if not any(a in group and b in group for (a, b) in edges):
            continue
        comp_of = {i: n for n, c in enumerate(components(sorted(ids), [(a, b) for (a, b) in edges if a in group and b in group])) for i in c}
        ids.sort()
        for a, b in zip(ids, ids[1:]):
            if comp_of[a] != comp_of[b] and compatible(a, b) and abs((q[a]['level'] or 0) - (q[b]['level'] or 0)) <= 12:
                add(a, b, 'title')
    tiers['+ same title in a linked series'] = len(edges)

    # Reader verdicts. "continues" joins chains; "same_story" and "variant" become relations between chains.
    relations = []
    for v in load_jsonl(ANN / 'link-verdicts.jsonl'):
        a, b = v['a'], v['b']
        if a not in q or b not in q or v.get('confidence') not in ('medium', 'high'):
            continue
        if v['verdict'] == 'continues' and v.get('first') in (a, b) and compatible(a, b):
            add(v['first'], b if v['first'] == a else a, 'reader')
        elif v['verdict'] in ('same_story', 'variant'):
            relations.append({'a': a, 'b': b, 'kind': v['verdict'], 'evidence': v.get('evidence', '')})
    tiers['+ reader-confirmed continuation'] = len(edges)

    # QuestieDB's quest order. "B is next in A's chain" is a story link outright. "B requires A first" is one too, unless A
    # is a gateway that many quests wait on (the first errand in a new town opens the whole town, and a town is not a story).
    crossed_q, gateways, requires = [], collections.Counter(), []
    if questie:
        waits_on = collections.Counter(p for i, r in questie.items() if i in q for p in set(r['pre']) if p in q)
        for a, r in questie.items():
            if a not in q:
                continue
            if r.get('next') and r['next'] in q:
                (add(a, r['next'], 'questie') if compatible(a, r['next']) else crossed_q.append([a, r['next']]))
            for p_ in set(r['pre']):
                if p_ in q and use_questie != 'all' and compatible(p_, a):
                    requires.append((p_, a))
            if use_questie == 'all':
                for p_ in set(r['pre']):
                    if p_ not in q:
                        continue
                    if waits_on[p_] >= hub and (p_, a) not in edges:
                        gateways[p_] += 1
                    elif compatible(p_, a):
                        add(p_, a, 'questie')
                    else:
                        crossed_q.append([p_, a])
        # A link the other way round from one we already hold would make a loop; ours stands (21 such, of 1,951).
        for (a, b) in [e for e, k in edges.items() if k == {'questie'}]:
            if (b, a) in edges:
                del edges[(a, b)]
    tiers['+ QuestieDB quest order'] = len(edges)

    # Handoff confirmed by what players had already finished. Weak (a handful of characters), so a hint only.
    membership = set(edges)
    for a, b in requires:
        add(a, b, 'requires')
    enders_of = collections.defaultdict(set)
    for a, who in ends.items():
        for w in who:
            enders_of[w].add(a)
    for b, givers in gives.items():
        if b not in q or b not in before:
            continue
        cands = {a for g in givers for a in enders_of[g] if a in q and a in before[b] and b not in before.get(a, ()) and compatible(a, b)}
        cands = {a for a in cands if (q[a]['level'] or 0) <= (q[b]['level'] or 99) + 2}
        if len(cands) == 1:  # a hub with several candidates is not evidence
            add(next(iter(cands)), b, 'handoff')
    hints = {e: k for e, k in edges.items() if e not in membership}
    edges = {e: k for e, k in edges.items() if e in membership}

    # Splits. A verdict applies to a chain only while the chain has exactly the quests the reader was shown.
    splits = {','.join(map(str, sorted(r['quest_ids']))): r for r in load_jsonl(ANN / 'chain-splits.jsonl')} if (ANN / 'chain-splits.jsonl').exists() else {}
    joined, group_of = [], {}
    for comp in [c for c in components(sorted(q), set(edges)) if len(c) > 1]:
        verdict = splits.get(','.join(map(str, comp)))
        if verdict and verdict['verdict'] == 'split':
            part = {i: n for n, ids in enumerate(verdict['parts']) for i in ids}
            for e in [e for e in edges if e[0] in part and e[1] in part and part[e[0]] != part[e[1]]]:
                hints[e] = edges.pop(e) | {'joined'}
            group = f'c:{min(comp)}'
            joined.append({'group': group, 'parts': verdict['parts'], 'reason': verdict.get('reason')})   # the reader's sentence is not in the public copy
            for i in comp:
                group_of[i] = group

    rows = []
    for comp in (c for c in components(sorted(q), set(edges)) if len(c) > 1):
        s = set(comp)
        indeg = {i: 0 for i in comp}
        for (a, b) in edges:
            if a in s and b in s:
                indeg[b] += 1
        heap = [((q[i]['level'] or 0, i), i) for i in comp if indeg[i] == 0]
        heapq.heapify(heap)
        order = []
        while heap:
            _, a = heapq.heappop(heap)
            order.append(a)
            for (x, b) in edges:
                if x == a and b in s:
                    indeg[b] -= 1
                    if indeg[b] == 0:
                        heapq.heappush(heap, ((q[b]['level'] or 0, b), b))
        order += sorted(s - set(order), key=lambda i: (q[i]['level'] or 0, i))
        kinds = collections.Counter(k for (a, b), ks in edges.items() if a in s and b in s for k in ks)
        variants = [[a, b] for i, a in enumerate(order) for b in order[i + 1:] if not compatible(a, b) and norm(q[a]['title']) == norm(q[b]['title'])]
        rows.append({'chain_id': f'c:{min(comp)}', 'quest_ids': order, 'titles': list(dict.fromkeys(q[i]['title'] for i in order))[:6],
                     'levels': [min((q[i]['level'] or 0) for i in comp), max((q[i]['level'] or 0) for i in comp)],
                     'evidence': dict(kinds), 'explicit_only': set(kinds) == {'next'}, 'variant_pairs': variants,
                     'may_continue_from': [], 'related': [], 'variant_of': [], 'joined_group': group_of.get(comp[0])})
    cid = {i: r['chain_id'] for r in rows for i in r['quest_ids']}
    byc = {r['chain_id']: r for r in rows}
    n_hint = 0
    for (a, b) in hints:
        ca, cb = cid.get(a, f'q:{a}'), cid.get(b, f'q:{b}')
        if ca != cb and cb in byc and ca not in byc[cb]['may_continue_from']:
            byc[cb]['may_continue_from'].append(ca)
            n_hint += 1
    rel_out = []
    for rel in relations:
        ca, cb = cid.get(rel['a'], f"q:{rel['a']}"), cid.get(rel['b'], f"q:{rel['b']}")
        if ca == cb:
            continue
        rel_out.append({'a': ca, 'b': cb, 'kind': rel['kind'], 'quests': [rel['a'], rel['b']], 'evidence': rel['evidence']})
        field = 'related' if rel['kind'] == 'same_story' else 'variant_of'
        for x, y in ((ca, cb), (cb, ca)):
            if x in byc and y not in byc[x][field]:
                byc[x][field].append(y)
    rows.sort(key=lambda r: (r['levels'][0], int(r['chain_id'].split(':')[1])))
    if dry:
        old = [frozenset(r['quest_ids']) for r in load_jsonl(CHAINS / 'chains.jsonl')]
        new = [frozenset(r['quest_ids']) for r in rows]
        old_set, in_old = set(old), {i for c in old for i in c}
        same = sum(1 for c in new if c in old_set)
        grown = [c for c in new if c not in old_set and any(o < c for o in old)]
        fresh = [c for c in new if c not in old_set and not (c & in_old)]
        other = len(new) - same - len(grown) - len(fresh)
        merged = sum(1 for c in grown if sum(1 for o in old if o < c) > 1)
        print(f'\nDRY RUN questie={use_questie} hub={hub}: {len(rows)} chains ({len(old)} on disk)')
        print(f'  the same as on disk {same}; an old chain grown {len(grown)} (of which {merged} join two or more old chains); wholly new {len(fresh)}; otherwise changed {other}')
        print(f'  old chains that no longer stand as they were: {sum(1 for o in old if o not in set(new))}')
        print(f'  quests in chains {sum(len(c) for c in new)} (was {len(in_old)}); QuestieDB links crossing sides or classes, ignored {len(crossed_q)}; gateway quests {len(gateways)} holding back {sum(gateways.values())} links')
        sizes = collections.Counter(min(len(c), 30) // 5 * 5 if len(c) >= 10 else len(c) for c in new)
        print('  sizes:', dict(sorted(sizes.items())))
        big = sorted(rows, key=lambda r: -len(r['quest_ids']))[:8]
        for r in big:
            print(f"  {len(r['quest_ids']):>3} quests, levels {r['levels']}, {r['evidence']}: {r['titles'][:5]}")
        changed = [r for r in rows if frozenset(r['quest_ids']) not in old_set]
        print(f'  to read: {len(changed)} chains, {sum(len(r["quest_ids"]) for r in changed)} quests in them')
        return
    dump_jsonl(CHAINS / 'chains.jsonl', rows)
    dump_jsonl(CHAINS / 'relations.jsonl', rel_out)
    dump_jsonl(CHAINS / 'joined.jsonl', joined)
    dump_jsonl(CHAINS / 'edges.jsonl', [{'from': a, 'to': b, 'evidence': sorted(k), 'membership': (a, b) in edges} for (a, b), k in sorted({**hints, **edges}.items())])
    in_chain = {i for r in rows for i in r['quest_ids']}
    summary = {'live_quests_considered': len(q), 'links_by_evidence_cumulative': tiers, 'next_pointers_ignored_for_crossing_sides': crossed,
               'questie_links_ignored_for_crossing_sides_or_classes': len(crossed_q), 'questie_gateway_quests': len(gateways),
               'questie_links_held_back_by_gateways': sum(gateways.values()),
               'chains': len(rows), 'quests_in_chains': len(in_chain), 'standalone_quests': len(q) - len(in_chain),
               'chains_from_explicit_pointers_only': sum(r['explicit_only'] for r in rows), 'chains_with_reader_links': sum('reader' in r['evidence'] for r in rows),
               'continuation_hints_between_chains': n_hint,
               'chains_split_by_a_reader': len(joined), 'parts_they_came_apart_into': sum(len(j['parts']) for j in joined),
               'same_story_relations': sum(r['kind'] == 'same_story' for r in rel_out), 'variant_relations': sum(r['kind'] == 'variant' for r in rel_out),
               'sizes': dict(sorted(collections.Counter(min(len(r['quest_ids']), 10) for r in rows).items()))}
    (CHAINS / 'summary.json').write_text(json.dumps(summary, indent=1), encoding='utf-8')
    for k, v in summary.items():
        print(f'{k}: {v}')


if __name__ == '__main__':
    main()
