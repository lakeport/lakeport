#!/usr/bin/env python3
"""Join isolated-rule runtime diagnostics to the exact compiler JSON sidecar.

This is an audit report, not a support classifier. An undiagnosed declaration may
lose within its rule, be deferred, or reach an incompletely diagnosed consumer.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def summarize(sidecar, execution):
    source = json.loads(sidecar.read_text())
    rows = [json.loads(line) for line in execution.read_text().splitlines()]
    scope = [row for row in rows if row['kind'] == 'scope']
    if len(scope) != 1 or scope[0]['schema'] != 'lakeport.isolated-rule-diagnostics/1':
        raise ValueError('missing or unsupported execution scope')
    if scope[0]['originalSelectorsAndGuardsEvaluated'] is not False:
        raise ValueError('execution must identify the synthetic scope')
    results = [row for row in rows if row['kind'] == 'rule']
    rules = source['rules']
    if [row['originalRule'] for row in results] != list(range(len(rules))):
        raise ValueError('sidecar rule count/order differs from execution')
    records = []
    by_rule = []
    for index, (rule, result) in enumerate(zip(rules, results)):
        if len(rule['decls']) != result['declarations']:
            raise ValueError(f'rule {index}: declaration count differs')
        declarations = [dict(index=di, property=d[0], value=d[1], diagnostics=[])
                        for di, d in enumerate(rule['decls'])]
        by_rule.append(declarations)
        records.append(dict(index=index, origin=rule.get('origin'),
                            originalSelectorsAndGuardsEvaluated=False,
                            computeStatus=result['status'], declarations=declarations))
    events = [row for row in rows if row['kind'] == 'diagnostic'
              and row['stage'] == 'isolated-rule']
    unmapped = []
    for event in events:
        ref = event['evaluationSource']
        if ref['kind'] != 1 or ref['container'] != 0:
            unmapped.append(event)
            continue
        ri, di = event['originalRule'], ref['declaration']
        if not (0 <= ri < len(rules) and 0 <= di < len(by_rule[ri])):
            raise ValueError('runtime source reference outside sidecar')
        declaration = by_rule[ri][di]
        if (event['originalProperty'], event['originalValue']) != (declaration['property'], declaration['value']):
            raise ValueError(f'rule {ri}, declaration {di}: original tokens differ')
        declaration['diagnostics'].append(event)
    for row in records:
        for declaration in row['declarations']:
            declaration['observation'] = ('diagnosed-in-synthetic-context' if declaration['diagnostics']
                                          else 'unclassified-no-diagnostic')
    summaries = [row for row in rows if row['kind'] == 'summary']
    if len(summaries) != 1 or summaries[0]['diagnostics'] != len(events):
        raise ValueError('execution summary differs from diagnostic events')
    if sum(row['diagnostics'] for row in results) != len(events):
        raise ValueError('per-rule diagnostic counts differ')
    total = sum(len(rule['decls']) for rule in rules)
    if summaries[0]['rules'] != len(rules) or summaries[0]['declarations'] != total:
        raise ValueError('execution summary differs from sidecar records')
    return dict(schema='lakeport.isolated-rule-diagnostic-report/1',
                scope='Shared C synthetic rule evaluation; no original selector/guard, layout, paint or platform-adoption claim',
                inputs={str(sidecar): digest(sidecar), str(execution): digest(execution)},
                compilerWarnings=source.get('warnings', []),
                compilerWarningsAreSeparateFromRuntimeDiagnostics=True,
                rootEnvironment=[row for row in rows if row['kind'] == 'root'
                                 or (row['kind'] == 'diagnostic' and row['stage'] != 'isolated-rule')],
                computeRefusals=summaries[0]['computeRefusals'],
                rulesEvaluated=len(rules), declarationsRetained=total,
                diagnosticEvents=len(events),
                diagnosticCodes=dict(sorted(Counter(row['code'] for row in events).items())),
                declarationsWithDiagnostics=sum(bool(d['diagnostics']) for ds in by_rule for d in ds),
                declarationsWithoutDiagnosticsAreUnclassified=True,
                unassociatedDiagnostics=unmapped, rules=records)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('sidecar', type=Path)
    parser.add_argument('execution', type=Path)
    args = parser.parse_args()
    try:
        result = summarize(args.sidecar, args.execution)
    except (KeyError, ValueError, IndexError) as exc:
        parser.exit(2, f'audit association failed: {exc}\n')
    print(json.dumps(result, indent=2, ensure_ascii=False))


if __name__ == '__main__':
    main()
