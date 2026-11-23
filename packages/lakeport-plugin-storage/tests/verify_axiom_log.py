#!/usr/bin/env python3
"""Validate every named storage audit subject and its printed axiom allowlist.

This checks compiler-output evidence; it is not a separate logical kernel.
"""
import argparse
import json
from pathlib import Path
import re
import sys

ALLOWED = frozenset({'propext', 'Classical.choice', 'Quot.sound'})
SUBJECT_PREFIX = 'LakeportStorage.Sqlite.'
RECORD = re.compile(r"^'([^'\n]+)' (?:depends on axioms:\s*\[([^\]]*)\]|does not depend on any axioms)\s*$", re.MULTILINE)


def verify(log, fixture):
    declarations = re.findall(r'^#print axioms\s+([A-Za-z0-9_.]+)\s*$', fixture, re.MULTILINE)
    if not declarations or len(declarations) != len(set(declarations)):
        raise ValueError('empty or duplicate expected #print axioms subject list')
    expected = {name if name.startswith(SUBJECT_PREFIX) else SUBJECT_PREFIX + name for name in declarations}
    records = {}
    for match in RECORD.finditer(log):
        name = match[1]
        if name not in expected:
            raise ValueError('unexpected axiom subject: ' + name)
        if name in records:
            raise ValueError('duplicate axiom subject: ' + name)
        raw = match[2]
        axioms = [] if raw is None or not raw.strip() else [axiom.strip() for axiom in raw.split(',')]
        if any(axiom not in ALLOWED for axiom in axioms):
            raise ValueError('unexpected axiom for ' + name + ': ' + repr(axioms))
        records[name] = axioms
    missing = sorted(expected - records.keys())
    if missing:
        raise ValueError('missing or malformed axiom records: ' + ', '.join(missing))
    return {'ok': True, 'subject_count': len(records),
            'axiom_union': sorted({axiom for axioms in records.values() for axiom in axioms}),
            'boundary': 'Printed axiom policy check; not independent kernel replay'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log', type=Path)
    parser.add_argument('--fixture', type=Path, default=Path(__file__).with_name('lean_audit_and_fixtures.lean'))
    args = parser.parse_args()
    try:
        print(json.dumps(verify(args.log.read_text(), args.fixture.read_text())))
        return 0
    except (OSError, ValueError) as error:
        print('FAIL: ' + str(error), file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
