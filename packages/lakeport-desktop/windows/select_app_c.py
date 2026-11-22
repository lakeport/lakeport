#!/usr/bin/env python3
"""Select compiler import closure; stale unrelated files are not app dependencies."""
import pathlib
import re
import sys
app, framework = map(pathlib.Path, sys.argv[1:])
seen = set()
pending = ['LakeportAppRoot']
while pending:
    module = pending.pop()
    if module in seen:
        continue
    seen.add(module)
    source = app / (module + '.c')
    if not source.exists():
        # Framework and stock Lean imports are linked by their validated archives.
        if (framework / (module + '.c')).exists() or module == 'Init' or module.startswith(('Init.', 'Lean.', 'Std.')):
            continue
        raise SystemExit('Missing reachable emitted C: ' + module)
    lines = source.read_text().splitlines()
    if len(lines) < 3 or not lines[2].startswith('// Imports:'):
        raise SystemExit('Missing compiler import inventory: ' + str(source))
    pending.extend(re.findall(r'\bimport ([A-Za-z0-9_.]+)', lines[2]))
for source in sorted(app.glob('*.c')):
    if source.stem not in seen and source.name != '9999_lp_app_root_bridge.c':
        print('Excluded unreachable emitted C: ' + source.name, file=sys.stderr)
        source.unlink()
