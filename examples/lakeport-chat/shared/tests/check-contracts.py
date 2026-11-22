#!/usr/bin/env python3
"""Compile shared/client contracts and laws; reject a future unhandled version.
Run under the existing repository Lean compile locks. All output stays on disk.
"""
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[4]
APP = ROOT / 'examples/lakeport-chat'
TC = Path(os.environ.get('LAKEPORT_LEAN_TC', '/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux'))
TASKS = Path('/home/ubuntu/.cache/lakeport/tasks')
TASKS.mkdir(parents=True, exist_ok=True)
TASK = Path(tempfile.mkdtemp(prefix='harbor-contract-', dir=TASKS))
(TASK / 'tmp').mkdir()
OUT = TASK / 'olean'
OUT.mkdir()
ENV = dict(os.environ, LEAN_PATH=str(OUT), TMPDIR=str(TASK / 'tmp'))
SOURCES = {}
for source in [ROOT / 'packages/lakeport-effects/src', APP / 'shared', APP / 'src']:
    for file in source.rglob('*.lean'):
        SOURCES['.'.join(file.relative_to(source).with_suffix('').parts)] = (file, source)
DONE = set()

def compile_module(module):
    if module in DONE or module not in SOURCES:
        return
    file, source = SOURCES[module]
    for imports in re.findall(r'^import\s+(.+)', file.read_text(), re.M):
        for dependency in imports.split():
            compile_module(dependency)
    output = OUT / (module.replace('.', '/') + '.olean')
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(TC / 'bin/lean'), '-j1', '--root=' + str(source), '-o', str(output), str(file)], env=ENV, check=True)
    DONE.add(module)

for module in ['Domain.ContractLaws', 'Domain.StateLaws']:
    compile_module(module)

# Update the shared inventory and its type families as a future publisher would.
# The unchanged real client must fail specifically on its exhaustive handler.
mutant = TASK / 'future'
(mutant / 'HarborContract').mkdir(parents=True)
versions = (APP / 'shared/HarborContract/Versions.lean').read_text()
versions = versions.replace('| v1 | v2', '| v1 | v2 | v3')
versions = versions.replace('| .v2 => "lp1v2"', '| .v2 => "lp1v2"\n  | .v3 => "lp1v3"')
versions = versions.replace('| "lp1v2" => some .v2', '| "lp1v2" => some .v2\n  | "lp1v3" => some .v3')
(mutant / 'HarborContract/Versions.lean').write_text(versions)
api = (APP / 'shared/HarborContract/Api.lean').read_text()
api = api.replace('| .v2 => V2.Request', '| .v2 => V2.Request\n  | .v3 => V2.Request')
api = api.replace('| .v2 => V2.Response', '| .v2 => V2.Response\n  | .v3 => V2.Response')
(mutant / 'HarborContract/Api.lean').write_text(api)
for name in ['Versions', 'Api']:
    file = mutant / f'HarborContract/{name}.lean'
    subprocess.run([str(TC / 'bin/lean'), '-j1', '--root=' + str(mutant), '-o', str(OUT / f'HarborContract/{name}.olean'), str(file)], env=ENV, check=True)
client = APP / 'src/Domain/ContractClient.lean'
result = subprocess.run([str(TC / 'bin/lean'), '-j1', '--root=' + str(APP / 'src'), str(client)], env=ENV, text=True, capture_output=True)
(TASK / 'future-version-client.log').write_text(result.stdout + result.stderr)
assert result.returncode != 0 and 'missing cases' in result.stdout.lower() and 'v3' in result.stdout, result.stdout + result.stderr
print('Contracts and laws passed; future version rejected by actual client handler.')
print('Evidence:', TASK)
