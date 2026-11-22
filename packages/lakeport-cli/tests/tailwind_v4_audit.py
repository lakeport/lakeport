#!/usr/bin/env python3
"""Compile real Tailwind output and retain complete gate diagnostics.

Usage: tailwind_v4_audit.py --tailwind /path/to/node_modules/.bin/tailwindcss
Outputs stay under a disk-backed task directory. A report is evidence of parser
coverage only, never native rendering parity. --strict fails on any warning.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--tailwind', required=True, type=Path)
p.add_argument('--lakeport', type=Path, default=Path(__file__).resolve().parents[1] / 'bin/lakeport')
p.add_argument('--output', type=Path, default=Path('/home/ubuntu/.cache/lakeport/tasks/css-tailwind-audit/broad'))
p.add_argument('--strict', action='store_true')
a = p.parse_args()
a.output.mkdir(parents=True, exist_ok=True)
fixture = Path(__file__).parent / 'fixtures/tailwind-v4'
for name in ('app.css', 'utilities.html'):
    shutil.copyfile(fixture / name, a.output / name)
# Resolve Tailwind's import using the explicitly selected project's dependency.
dependency_root = next((parent for parent in a.tailwind.absolute().parents if parent.name == 'node_modules'), None)
if dependency_root is None:
    p.error('--tailwind must name an executable inside the selected project node_modules')
mount = a.output / 'node_modules'
if mount.is_symlink() and mount.resolve() != dependency_root.resolve():
    mount.unlink()
if not mount.exists():
    mount.symlink_to(dependency_root, target_is_directory=True)
env = dict(os.environ, TMPDIR=str(a.output / 'tmp'))
Path(env['TMPDIR']).mkdir(exist_ok=True)
report = {}
for mode, extra in (('nested', []), ('optimized', ['--optimize'])):
    css = a.output / (mode + '.css')
    tw = subprocess.run([str(a.tailwind), '-i', str(a.output / 'app.css'), '-o', str(css), *extra], env=env, capture_output=True, text=True, timeout=60)
    (a.output / (mode + '-tailwind.log')).write_text(tw.stdout + tw.stderr)
    if tw.returncode:
        report[mode] = {'tailwindExit': tw.returncode}
        continue
    native = subprocess.run([str(a.lakeport.resolve()), 'compile-lpcss', str(css), str(a.output / (mode + '.lpcss')), '--json', str(a.output / (mode + '.json'))], env=env, capture_output=True, text=True, timeout=60)
    (a.output / (mode + '-native.log')).write_text(native.stdout + native.stderr)
    entry = {'tailwindExit': 0, 'nativeExit': native.returncode}
    if not native.returncode:
        result = json.loads((a.output / (mode + '.json')).read_text())
        entry.update(ruleCount=len(result['rules']), keyframeCount=result['keyframes'], warnings=result['warnings'])
    report[mode] = entry
(a.output / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps({mode: {k: (len(v) if k == 'warnings' else v) for k, v in entry.items()} for mode, entry in report.items()}, indent=2))
raise SystemExit(any(e.get('tailwindExit') or e.get('nativeExit') or (a.strict and e.get('warnings')) for e in report.values()))
