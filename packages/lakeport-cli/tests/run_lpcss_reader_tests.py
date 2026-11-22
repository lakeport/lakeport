#!/usr/bin/env python3
"""Build an isolated current CLI and run binary-reader/admission regressions."""
from pathlib import Path
import hashlib
import json
import os
import shutil
import subprocess
import sys

root = Path(__file__).resolve().parents[3]
task = Path(sys.argv[1]).resolve()
if not str(task).startswith('/home/ubuntu/.cache/lakeport/tasks/'):
    raise SystemExit('Use a fresh disk-backed Lakeport task directory')
cli = task / 'source/packages/lakeport-cli'
cli.mkdir(parents=True, exist_ok=False)
for name in ['src', 'c']:
    shutil.copytree(root / 'packages/lakeport-cli' / name, cli / name)
shutil.copy2(root / 'packages/lakeport-cli/build.sh', cli / 'build.sh')
(task / 'tmp').mkdir()
build = task / 'build'
config = root / '.lakeport/toolchain.json'
tc = Path(json.loads(config.read_text())['leanTcDir'])
env = dict(os.environ, TMPDIR=str(task / 'tmp'),
           LAKEPORT_CLI_TMPDIR=str(task / 'tmp'),
           LAKEPORT_CLI_BUILD_DIR=str(build), KEEP_BUILD_DIR='1',
           LAKEPORT_TOOLCHAIN_CONFIG=str(config), LAKEPORT_REPO=str(root))
rows = []

def run(name, command):
    command = list(map(str, command))
    with (task / (name + '.log')).open('w') as log:
        result = subprocess.run(command, cwd=root, env=env, stdout=log, stderr=subprocess.STDOUT)
    rows.append(dict(name=name, command=command, exit=result.returncode))
    (task / 'commands.json').write_text(json.dumps(rows, indent=2) + '\n')
    print(name, result.returncode, flush=True)
    if result.returncode:
        raise SystemExit(result.returncode)

pins = {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
        for p in (root / 'packages/lakeport-cli/src').rglob('*.lean')}
(task / 'source-before.json').write_text(json.dumps(pins, indent=2) + '\n')
run('cli-build', ['bash', cli / 'build.sh'])
env['LEAN_PATH'] = str(build / 'olean')
test = root / 'packages/lakeport-cli/tests/LpcssReaderSpec.lean'
run('reader-lean', ['/usr/bin/flock', '/dev/shm/lakeport-pure-compile.lock',
    '/usr/bin/flock', '/tmp/lakeport-lean-build.lock', tc / 'bin/lean', '-j1',
    '--root=' + str(test.parent), '-o', task / 'LpcssReaderSpec.olean',
    '-c', task / 'LpcssReaderSpec.c', test])
run('reader-c', ['cc', '-O1', '-I' + str(tc / 'include'), '-c',
    task / 'LpcssReaderSpec.c', '-o', task / 'LpcssReaderSpec.o'])
run('reader-link', [tc / 'bin/leanc', '-O1', task / 'LpcssReaderSpec.o',
    *[build / 'obj' / name for name in ['Ffi.o', 'Types.o', 'Toolchain.o', 'LpCss.o', 'cli_ffi.o']],
    '-L' + str(tc / 'lib'), '-lz', '-lpthread', '-Wl,-rpath,' + str(tc / 'lib/lean'),
    '-o', task / 'reader-test'])
fixtures = sorted((test.parent / 'fixtures/lpcss-reader').glob('*.lpcss'))
run('reader-checks', [task / 'reader-test', *fixtures])
after = {name: hashlib.sha256((root / name).read_bytes()).hexdigest() for name in pins}
(task / 'source-after.json').write_text(json.dumps(after, indent=2) + '\n')
if pins != after:
    raise SystemExit('CLI source changed during verification; receipt not sealed')
print((task / 'reader-checks.log').read_text().strip())
