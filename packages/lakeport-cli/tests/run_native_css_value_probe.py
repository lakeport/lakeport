#!/usr/bin/env python3
"""Snapshot and numerically probe the shared C CSS evaluator under sanitizers.

This runner binds observations to copied source hashes. It does not execute
Windows, Android or Apple hosts and does not produce a rendering-parity receipt.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[3]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--lpcss', type=Path, required=True)
parser.add_argument('--output', type=Path, required=True)
args = parser.parse_args()
if str(args.output.resolve()).startswith('/dev/shm/'):
    parser.error('output must be disk backed')
args.output.mkdir(parents=True, exist_ok=True)
paths = ['packages/lakeport-cli/tests/native_css_value_probe.c']
paths += ['packages/lakeport-desktop/linux/' + name + ext
          for name in ('lpcss_native', 'lp_native_pure', 'lp2_wire_native') for ext in ('.c', '.h')]
snapshot = args.output / 'snapshot'
for rel in paths:
    target = snapshot / rel
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ROOT / rel, target)
shutil.copyfile(args.lpcss, args.output / 'input.lpcss')
tmp = args.output / 'tmp'
tmp.mkdir(exist_ok=True)
binary = args.output / 'native_css_value_probe'
command = [os.environ.get('CC', 'gcc'), '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror',
           '-fsanitize=address,undefined', str(snapshot / paths[0])]
command += [str(snapshot / p) for p in paths[1:] if p.endswith('.c')]
command += ['-lm', '-o', str(binary)]
env = dict(os.environ, TMPDIR=str(tmp))
compiled = subprocess.run(command, capture_output=True, text=True, env=env)
(args.output / 'compile.log').write_text(compiled.stdout + compiled.stderr)
receipt = {'schema': 'lakeport.native-css-value-probe.v1', 'target': 'linux_shared_c_numeric_only',
           'compileCommand': command, 'compileExit': compiled.returncode,
           'inputSha256': hashlib.sha256((args.output / 'input.lpcss').read_bytes()).hexdigest(),
           'sourceHashes': {p: hashlib.sha256((snapshot / p).read_bytes()).hexdigest() for p in paths}}
if compiled.returncode == 0:
    ran = subprocess.run([str(binary), str(args.output / 'input.lpcss')], capture_output=True, text=True, env=env)
    (args.output / 'run.stderr.log').write_text(ran.stderr)
    (args.output / 'values.json').write_text(ran.stdout)
    receipt.update(runExit=ran.returncode, observations=json.loads(ran.stdout) if ran.returncode == 0 else None)
(args.output / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
print(json.dumps({k: v for k, v in receipt.items() if k in ('compileExit', 'runExit', 'observations')}, indent=2))
raise SystemExit(receipt.get('compileExit') or receipt.get('runExit', 1))
