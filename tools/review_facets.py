"""Apply the second reader's decisions (data/annotations/facet-review.json) to facet-tags.jsonl.

Each edited line keeps what it said before under `review.before`, so nothing a reader wrote is lost. Lines marked unsure
that the review left alone are marked as accepted. Safe to run again: a line already reviewed is skipped.
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from common import ANN, FACETS, dump_jsonl, load_jsonl  # noqa: E402


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    review = json.loads((ANN / 'facet-review.json').read_text(encoding='utf-8'))
    rows = load_jsonl(ANN / 'facet-tags.jsonl')
    by = {(r['chain_id_when_read'] if r['kind'] == 'chain' else r['id']): r for r in rows}
    changed = accepted = missing = 0
    for e in review['edits']:
        r = by.get(e['key'])
        if r is None:
            missing += 1
            print('  ! no line for', e['key'])
            continue
        if r.get('review'):
            continue
        before = {f: r['tags'][f] for f in e.get('facets', {})}
        for f, tags in e.get('facets', {}).items():
            assert f in FACETS and all(t['v'] in FACETS[f] for t in tags), (e['key'], f)
            r['tags'][f] = tags
        r['review'] = {'by': 'second reader', 'note': e['note'], 'before': before, 'first_reader_doubt': r.get('unsure')}
        if e.get('confidence'):
            r['review']['confidence_before'], r['confidence'] = r['confidence'], e['confidence']
        r['unsure'] = None
        changed += 1
    for r in rows:
        if r.get('unsure') and not r.get('review'):
            r['review'] = {'by': 'second reader', 'note': 'Stands as tagged.', 'before': {}, 'first_reader_doubt': r['unsure']}
            r['unsure'] = None
            accepted += 1
    dump_jsonl(ANN / 'facet-tags.jsonl', rows)
    print(f'review: {changed} lines changed, {accepted} accepted as tagged, {missing} not found | still unsure: {sum(bool(r.get("unsure")) for r in rows)}')


if __name__ == '__main__':
    main()
