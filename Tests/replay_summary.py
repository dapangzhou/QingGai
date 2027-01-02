"""Read two local replays of the same frozen synthetic corpus, and print a JSON comparison."""
import sys
from collections import Counter
import json
from pathlib import Path

GROUPS = ('live', 'hold', 'retest', 'formal', 'confirm')
SOURCE = "c2c218458b4273d37e42e5f256338729968e1e552aacd027cd6a52d03fc99dbc"
INPUTS = ('draft', 'first', 'turns', 'review', 'sourceVersion')
PATH = ('calls', 'usedReplies', 'missingReview', 'warnings', 'decision', 'result')


def check(value, error):
    if not value:
        raise ValueError(error)


def load(p):
    doc = json.loads(p.read_text(encoding='utf-8'))
    check(doc['profileDisabled'] is True and doc['liveRequests'] == 0, 'offline settings')
    check(doc['mode'] == 'smart/smart' and doc['archiveSHA256'] == SOURCE, 'mode or archive mismatch')
    rows = {}
    counts = Counter()
    for row in doc['rows']:
        tag, code = row['group'], row['id']
        check(tag in GROUPS and len(code) == 3 and code[2] in 'ABC', 'group / code')
        key = f'{tag}/{code}'
        check(key not in rows, 'duplicate ' + key)
        # JSONEncoder omits optional nils. Represent missing archive stages explicitly.
        row.setdefault('review', None)
        row.setdefault('finalResult', None)
        rows[key] = row
        counts[tag, code[:2], row['sourceVersion']] += 1
        count = row['calls']
        gap = row['missingReview']
        check(count in (1, 2) and row['usedReplies'] == count - int(gap), 'stage count ' + key)
        check(gap == (count == 2 and not row.get('review')), 'review coverage ' + key)
        check(row.get('finalResult') == (None if gap else row['result']), 'result status ' + key)
        check(bool(row['first']) and isinstance(row['warnings'], list), 'incomplete row ' + key)
    expected = Counter((g, f'{n:02d}', v) for g in GROUPS for n in range(1, 13) for v in ('25', '26'))
    check(counts == expected, 'expected 5 groups x 12 questions x 2 rewrites')
    return rows


def side(rows):
    return {
        'attemptedLocalStages': sum(x['calls'] for x in rows),
        'reviewRequested': sum(x['calls'] == 2 for x in rows),
        'reviewReplayed': sum(x['usedReplies'] == 2 for x in rows),
        'missingReview': sum(x['missingReview'] for x in rows),
        'withWarnings': sum(bool(x['warnings']) for x in rows),
        'warningCount': sum(len(x['warnings']) for x in rows),
        'decisions': dict(Counter(x['decision'] for x in rows)),
    }


def compare(old, new):
    check(old.keys() == new.keys(), 'case order or case identifiers do not agree')
    differences, gaps, changes = [], [], Counter()
    common, results, all_ids = [], [], []
    for key, a in old.items():
        b = new[key]
        check(all(a.get(k) == b.get(k) for k in INPUTS), 'input mismatch ' + key)
        fields = [k for k in PATH if a[k] != b[k]]
        changes.update(fields)
        unknown = a['missingReview'] or b['missingReview']
        if unknown:
            gaps.append(key)
        else:
            common.append(key)
            if a['result'] != b['result']:
                results.append(key)
        if fields:
            all_ids.append(key)
        if fields or unknown:
            differences.append({
                'case': key, 'sourceVersion': a['sourceVersion'], 'draft': a['draft'],
                'first': a['first'], 'availableReview': a.get('review'), 'turns': a['turns'],
                'changed': fields, 'finalComparison': 'unknown' if unknown else
                    ('different' if a['result'] != b['result'] else 'same'),
                'B26': {k: a[k] for k in PATH}, 'B27': {k: b[k] for k in PATH},
            })
    common_set = set(common)
    return {
        'archiveSHA256': SOURCE, 'liveRequests': 0,
        'note': '离线重放。calls 是本机尝试读取的阶段数。missingReview 为真时，result 仅为复核不可用时的临时结果，无法判断实际复核后的最终取舍。历史评分不变。',
        'compared': len(old), 'sameLocalPathAndOutput': len(old)-len(all_ids), 'differentLocalPathOrOutput': all_ids,
        'differentByField': dict(changes), 'missingInEither': gaps,
        'bothComplete': len(common), 'sameFinalTextWhenComplete': len(common)-len(results),
        'changedFinalTextWhenComplete': results,
        'warningOnlyWhenComplete': [x['case'] for x in differences if x['case'] in common_set and x['changed'] == ['warnings']],
        'allIncludingPending': {'B26': side(old.values()), 'B27': side(new.values())},
        'excludingMissingOnEitherSide': {'B26': side([old[k] for k in common]), 'B27': side([new[k] for k in common])},
        'details': differences,
        'rows': {key: {
            **{field: a[field] for field in INPUTS},
            'B26': {field: a[field] for field in PATH + ('finalResult',)},
            'B27': {field: new[key][field] for field in PATH + ('finalResult',)},
        } for key, a in old.items()},
    }


if __name__ == '__main__':
    report = compare(load(Path(sys.argv[1])), load(Path(sys.argv[2])))
    report['coreSHA256'] = {'B26': sys.argv[3], 'B27': sys.argv[4]}
    print(json.dumps(report, ensure_ascii=False, indent=2))
