#!/usr/bin/env python3
"""Run the production framework validator against isolated corrupt inputs.
Usage: python android_framework_tamper.py CHECKER RECEIPT TASK_DIRECTORY
No repository or selected release bytes are modified.
"""
import copy
import json
import os
from pathlib import Path
import subprocess
import sys

checker, receipt_path, output = map(Path, sys.argv[1:])
original = json.loads(receipt_path.read_text())
release = receipt_path.parent
output.mkdir(parents=True, exist_ok=True)
results = {}
for case in ('source-tamper', 'c-tamper', 'c-missing', 'module-missing'):
    root = output / case
    root.mkdir(parents=True, exist_ok=True)
    manifest = copy.deepcopy(original)
    for m in manifest['modules']:
        artifacts = {}
        for path, digest in m['artifacts'].items():
            p = Path(path)
            if p.is_relative_to(release / 'c') or p.is_relative_to(release / 'lib'):
                dest = root / p.relative_to(release)
                dest.parent.mkdir(parents=True, exist_ok=True)
                if not dest.exists():
                    dest.symlink_to(p)
                artifacts[str(dest)] = digest
            else:
                artifacts[path] = digest
        m['artifacts'] = artifacts
    first = manifest['modules'][0]
    if case == 'source-tamper':
        source = root / 'tampered.lean'
        source.write_text(Path(first['source']).read_text() + '\n-- tampered\n')
        first['source'] = str(source)
    if case in ('c-tamper', 'c-missing'):
        c = root / 'c' / (first['module'] + '.c')
        c.unlink()
        if case == 'c-tamper':
            c.write_text('/* tampered */\n')
    if case == 'module-missing':
        manifest['modules'].pop(0)
    (root / 'receipt.json').write_text(json.dumps(manifest))
    env = dict(os.environ, LAKEPORT_CLOSURE_RELEASE_DIR=str(root), TMPDIR=str(output))
    run = subprocess.run([str(checker), '/bin/false', '.', '.', str(root / 'build')],
                         env=env, text=True, capture_output=True)
    message = run.stdout + run.stderr
    assert run.returncode != 0 and ('framework source' in message or
        'framework artifact' in message or 'framework receipt missing dependency' in message), message
    results[case] = message.strip()
(output / 'results.json').write_text(json.dumps(results, indent=2) + '\n')
print('four production-validator tamper/missing checks passed')
