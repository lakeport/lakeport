#!/usr/bin/env python3
"""Check complete named axiom-output records; this is not an independent kernel."""
import argparse
import json
from pathlib import Path
import re

ALLOWED = frozenset({'propext', 'Classical.choice', 'Quot.sound'})
RECORD = re.compile(r"^'([^'\n]+)' (?:depends on axioms:\s*\[([^\]]*)\]|does not depend on any axioms)\s*$", re.M)
START = re.compile(r"^'([^'\n]+)' (?:depends on axioms|does not depend on any axioms)", re.M)


def verify(log, fixture):
    names = re.findall(r'^#print axioms\s+([A-Za-z0-9_.]+)\s*$', fixture, re.M)
    if not names or len(names) != len(set(names)) or any('.' not in name for name in names):
        raise ValueError('expected unique fully qualified #print axioms subjects')
    expected, records = set(names), {}
    matches = list(RECORD.finditer(log))
    if len(matches) != len(START.findall(log)):
        raise ValueError('malformed axiom record')
    for match in matches:
        subject = match[1]
        axioms = [] if not match[2] else [x.strip() for x in match[2].split(',')]
        if subject not in expected or subject in records or not set(axioms) <= ALLOWED:
            raise ValueError('unexpected/duplicate subject or forbidden axiom: ' + subject)
        records[subject] = axioms
    if set(records) != expected:
        raise ValueError('missing axiom subjects: ' + ', '.join(sorted(expected - records.keys())))
    return {'ok': True, 'subjects': sorted(records),
            'axioms': sorted({x for xs in records.values() for x in xs}),
            'boundary': 'Printed compiler-output policy check, not independent kernel replay'}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--log', required=True, type=Path)
    ap.add_argument('--fixture', required=True, type=Path)
    args = ap.parse_args()
    try:
        print(json.dumps(verify(args.log.read_text(), args.fixture.read_text())))
        return 0
    except (OSError, ValueError) as error:
        ap.exit(1, str(error) + '\n')


if __name__ == '__main__':
    raise SystemExit(main())
