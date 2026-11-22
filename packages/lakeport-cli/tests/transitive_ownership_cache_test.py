#!/usr/bin/env python3
"""Real native builds: an import's ownership changes behind an identical .olean.

Usage: python3 transitive_ownership_cache_test.py /absolute/lakeport
Creates only a fresh disk-backed task. Does not replace the shared CLI or caches.
"""
from pathlib import Path
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile

if len(sys.argv) != 2:
    raise SystemExit(__doc__)
cli = Path(sys.argv[1]).resolve(strict=True)
parent = Path(os.environ.get('LAKEPORT_CACHE_REGRESSION_TASK_ROOT', str(Path.home()/'.cache/lakeport/tasks'))).resolve()
if str(parent).startswith('/dev/shm'):
    raise SystemExit('disk-backed task storage required')
parent.mkdir(parents=True, exist_ok=True)
if shutil.disk_usage(parent).free < 2*1024**3:
    raise SystemExit('insufficient disk space')
task = Path(tempfile.mkdtemp(prefix='transitive-ownership-', dir=parent))
print('Evidence:', task, flush=True)
app = task/'app'; (app/'src').mkdir(parents=True); (task/'tmp').mkdir(); (task/'stop').write_text('stop')
env = {**os.environ, 'TMPDIR': str(task/'tmp'), 'LAKEPORT_TASK_DIR': str(task/'driver')}
(app/'lakefile.toml').write_text('''name = "unit_cache"
version = "0.1.0"
[[lean_lib]]
name = "App"
srcDir = "src"
roots = ["App"]
[lakeport]
entry = "App"
app = "App.app"
hmrSave = "Hmr.save"
hmrLoad = "Hmr.load"
hmrLaw = "Hmr.law"
css = "src/app.css"
outDir = "dist"
''')
(app/'src/app.css').write_text('main { width: 100%; min-height: 100vh; background: white; }\n')
source = '''import Hmr
import LakeportStyle.App
namespace App
open Lakeport.Signals LakeportStyle
abbrev V := StyledView Unit Unit
def view (_ : Unit) : V :=
  <main><h1>Empty checkpoint v1</h1><button onClick={()}>Refresh</button></main>
def app : StyledApp Unit Empty Unit Unit Empty where
  initial := fun _ => ()
  view := view
  handleEvent := fun state _ event => match event with
    | ⟨.click, _⟩ => some (state, [])
    | _ => none
  edit := fun _ _ _ => none
  message := fun _ msg => nomatch msg
  decodeNamed := fun _ _ => .error (.codec .badTag)
  commandImage := fun _ cmd => nomatch cmd
  appCommit := fun _ => 0
  descriptor := "empty-checkpoint/1"
end App
'''
borrowed = '''namespace Hmr
def save (_ : Unit) : ByteArray := ByteArray.empty
def load (b : ByteArray) : Option Unit := if b.size == 0 then some () else none
theorem law (u : Unit) : load (save u) = some u := by
  cases u
  rfl
end Hmr
'''
owned = '''namespace Hmr
def save (_ : Unit) : ByteArray := ⟨#[0]⟩
def load (b : ByteArray) : Option Unit := if b.data == #[0] then some () else none
theorem law (u : Unit) : load (save u) = some u := by
  cases u
  rfl
end Hmr
'''
def digest(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def build(name, codec, view):
    (app/'src/Hmr.lean').write_text(codec); (app/'src/App.lp').write_text(view)
    result = subprocess.run([str(cli), 'dev', str(app), '--platform', 'linux', '--host', '127.0.0.1', '--port', '0',
                             '--no-mcp', '--stop-flag-file', str(task/'stop')], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (task/(name+'.log')).write_bytes(result.stdout)
    assert result.returncode == 0, result.stdout.decode(errors='replace')
    receipt = next(json.loads(s) for s in result.stdout.decode().splitlines() if s.startswith('{"distDir"'))
    dest = task/name; shutil.copytree(receipt['distDir'], dest)
    state = app/'.lakeport/build/linux'
    evidence = {p: digest(state/p) for p in ['olean/App.olean', 'olean/Hmr.olean', 'c/LakeportAppRoot.c']}
    stamp = json.loads((state/'stamps/LakeportAppRoot.json').read_text())
    evidence['stamp'] = stamp
    (dest/'root-stamp.json').write_text(json.dumps(stamp, indent=2)+'\n')
    shutil.copy2(state/'c/LakeportAppRoot.c', dest/'root.c')
    return dest, evidence

v1, first = build('v1', borrowed, source)
bad, changed = build('incompatible', owned, source)
assert first['olean/App.olean'] == changed['olean/App.olean'], 'fixture must preserve the intermediary .olean'
assert first['olean/Hmr.olean'] != changed['olean/Hmr.olean'], 'import changed'
assert first['c/LakeportAppRoot.c'] != changed['c/LakeportAppRoot.c'], 'consumer C must reflect changed ownership'
assert first['stamp']['dependency_build_keys']['App'] != changed['stamp']['dependency_build_keys']['App']
v2, final = build('v2', borrowed, source.replace('checkpoint v1', 'checkpoint v2'))
exe = next(p for p in v1.iterdir() if p.is_file() and p.suffix == '' and os.access(p, os.X_OK))
args = [str(exe), '--smoke', '--expect-text', 'Empty checkpoint v1', '--click-text', 'Refresh',
        '--dev-module', str(next(bad.glob('*.lpdev.so'))), '--expect-text', 'Empty checkpoint v1', '--click-text', 'Refresh',
        '--dev-module', str(next(v2.glob('*.lpdev.so'))), '--expect-text', 'Empty checkpoint v2', '--expect-stale-epoch',
        '--click-text', 'Refresh', '--expect-text', 'Empty checkpoint v2']
for i in range(12):
    run = subprocess.run(args, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (task/f'native-{i}.log').write_bytes(run.stdout)
    assert run.returncode == 0, run.stdout.decode(errors='replace')
    assert b'admitted reload=2' in run.stdout and b'refused:' in run.stdout
(task/'receipt.json').write_text(json.dumps({'schema': 'lakeport.transitive-ownership-cache/1', 'result': 'pass',
    'cliSha256': digest(cli), 'first': first, 'changed': changed, 'final': final, 'nativeProcesses': 12,
    'scope': 'Each actual Linux host replaces code in-process. Apple/Windows/Android execution not covered.'}, indent=2)+'\n')
print('PASS transitive ownership cache: identical intermediary .olean, changed consumer C, empty state, incompatible retention, 12 actual in-process native HMR runs')
