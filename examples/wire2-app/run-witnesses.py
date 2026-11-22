#!/usr/bin/env python3
"""Compile current witness sources; failed Boolean assertions fail the process.

Uses a fresh disk-backed directory and never imports historical project oleans.
Pass --lean to select the installed compiler, and --out for retained evidence.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

repo = Path(__file__).resolve().parents[2]
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--lean', default='/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean')
p.add_argument('--out')
p.add_argument('--resume', action='store_true')
p.add_argument('modules', nargs='*')
a = p.parse_args()
base = Path('/home/ubuntu/.cache/lakeport/tasks')
base.mkdir(parents=True, exist_ok=True)
out = Path(a.out) if a.out else Path(tempfile.mkdtemp(prefix='wire-witnesses-', dir=base))
if out == Path('/dev/shm') or Path('/dev/shm') in out.parents:
    p.error('output must use disk-backed task storage')
out.mkdir(parents=True, exist_ok=True)
import fcntl
lock = (out/'runner.lock').open('a')
try:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    p.error('another witness run owns this output directory')
lib = out/'lib'
if lib.exists() and not a.resume:
    p.error('use a new output directory for a fresh source check')
lib.mkdir(parents=True, exist_ok=True)
(out/'tmp').mkdir(exist_ok=True)
env = dict(os.environ, LEAN_PATH=str(lib), TMPDIR=str(out/'tmp'))
sources = {}
for pkg in sorted((repo/'packages').iterdir()):
    for prefix in (pkg, pkg/'src'):
        if not prefix.is_dir():
            continue
        for top in prefix.glob('Lakeport*'):
            for src in ([top] if top.suffix == '.lean' else top.rglob('*.lean')):
                sources['.'.join(src.relative_to(prefix).with_suffix('').parts)] = src
    for src in (pkg/'tests').glob('*.lean'):
        sources.setdefault(src.stem, src)
for name in ('core-v0', 'reactive-app', 'web-host', 'session2-app', 'wire2-app', 'entry2-app'):
    for src in sorted((repo/'examples'/name).glob('*.lean')):
        sources[src.stem] = src
previous = json.loads((out/'receipt.json').read_text()).get('checked', {}) if a.resume and (out/'receipt.json').exists() else {}
# Owned root names override support examples explicitly (e.g. Witnesses).
for directory in ('session2-app', 'wire2-app'):
    for src in sorted((repo/'examples'/directory).glob('*.lean')):
        sources[src.stem] = src
checked = {}
attempts = {}
failed = set()
def build(name):
    if name in checked:
        return True
    if name in failed:
        return False
    src = sources.get(name)
    if src is None:
        return True  # Upstream Init/Std resolved by the compiler installation.
    imports = re.findall(r'^import (.*)$', src.read_text(), re.M)
    for line in imports:
        for dep in line.split():
            if not build(dep):
                failed.add(name)
                return False
    artifact = lib/Path(*name.split('.')).with_suffix('.olean')
    artifact.parent.mkdir(parents=True, exist_ok=True)
    source_before = src.read_bytes()
    signature = hashlib.sha256(source_before + ''.join(checked[d]['oleanSHA256'] for line in imports for d in line.split() if d in checked).encode()).hexdigest()
    old = previous.get(name, {})
    if (old.get('signature') == signature or (not old.get('signature') and old.get('sha256') == hashlib.sha256(src.read_bytes()).hexdigest() and all(previous.get(d, {}).get('oleanSHA256') == checked[d]['oleanSHA256'] for line in imports for d in line.split() if d in checked))) and artifact.exists() and old.get('oleanSHA256') == hashlib.sha256(artifact.read_bytes()).hexdigest():
        checked[name] = dict(old, signature=signature)
        return True
    result = subprocess.run([a.lean, '-j1', '-o', str(artifact), str(src)], env=env, cwd=repo, capture_output=True, text=True)
    log = out/(name+'.log')
    if log.exists():
        import time
        log.rename(out/(name+f'.{time.time_ns()}.log'))
    if src.read_bytes() != source_before:
        result = subprocess.CompletedProcess(result.args, 1, result.stdout, result.stderr+'\nSource changed during compilation; retry required.\n')
    log.write_text(result.stdout+result.stderr)
    attempts[name] = dict(source=str(src), sha256=hashlib.sha256(src.read_bytes()).hexdigest(), exitCode=result.returncode, cases=re.findall(r'^(.+) (true|false)$', result.stdout, re.M))
    print(name, result.returncode, flush=True)
    if result.returncode:
        failed.add(name)
        return False
    checked[name] = dict(signature=signature, source=str(src), sha256=hashlib.sha256(src.read_bytes()).hexdigest(), oleanSHA256=hashlib.sha256(artifact.read_bytes()).hexdigest())
    return True
targets = a.modules or [src.stem for directory in ('session2-app', 'wire2-app') for src in sorted((repo/'examples'/directory).glob('*.lean'))]
results = {name: build(name) for name in targets}
changedInputs = [name for name, item in checked.items() if hashlib.sha256(Path(item['source']).read_bytes()).hexdigest() != item['sha256']]
receipt = out/'receipt.json'
if receipt.exists():
    import time
    receipt.rename(out/f'receipt.{time.time_ns()}.json')
receipt.write_text(json.dumps(dict(changedInputs=changedInputs, results=results, checked=checked, attempts=attempts, moduleSources={k:str(v) for k,v in sources.items()}, failed=sorted(failed)), indent=2))
sys.exit(0 if all(results.values()) and not changedInputs else 1)
