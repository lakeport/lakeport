#!/usr/bin/env python3
"""Relocated current validation; never modifies shared dependencies or receipts."""
import json, os, pathlib, shutil, subprocess
repo = pathlib.Path(__file__).resolve().parents[3]
work = pathlib.Path(os.environ['TMPDIR']) / 'portable-discovery-test'
work.mkdir(parents=True, exist_ok=True)
config = json.loads(pathlib.Path(os.environ.get('LAKEPORT_TOOLCHAIN_CONFIG', repo / '.lakeport/toolchain.json')).read_text())
relocated = work / 'relocated'
cli = relocated / 'packages/lakeport-cli'
(cli / 'src').mkdir(parents=True, exist_ok=True)
(cli / 'bin').mkdir(exist_ok=True)
(relocated / '.lakeport').mkdir(exist_ok=True)
shutil.copy2(repo / 'packages/lakeport-cli/bin/lakeport', cli / 'bin/lakeport')
local = relocated / '.lakeport/toolchain.json'
local.write_text(json.dumps(config))
home = work / 'empty-home'
home.mkdir(exist_ok=True)
env = {'HOME': str(home), 'PATH': '/usr/bin:/bin', 'TMPDIR': str(work)}
def run(expected, **extra):
    result = subprocess.run([str(cli / 'bin/lakeport'), 'doctor'], cwd=home,
                            env=env | extra, capture_output=True, text=True)
    assert (result.returncode == 0) == expected, result.stdout + result.stderr
    print(('PASS accepted' if expected else 'PASS rejected') + ': ' + (result.stdout + result.stderr).strip())
run(True)  # executable ancestors, clean HOME, no LAKEPORT_REPO
outside = work / 'outside-lakeport'
shutil.copy2(cli / 'bin/lakeport', outside)
result = subprocess.run([str(outside), 'doctor'], cwd=cli / 'src', env=env,
                        capture_output=True, text=True)
assert result.returncode == 0, result.stdout + result.stderr
print('PASS working-directory ancestor discovery')
(relocated / 'docs/implementation').mkdir(parents=True, exist_ok=True)
(relocated / 'docs/implementation/128-lp2-abi-v4-and-production-root-disposition.md').write_text('Changed governance is not a binary input.\n')
run(True)
# CWD discovery and explicit repository/config overrides.
run(True, LAKEPORT_REPO=str(relocated), LAKEPORT_TOOLCHAIN_CONFIG=str(local))
tampered = work / 'tampered-toolchain/bin'
tampered.mkdir(parents=True, exist_ok=True)
shutil.copy2(pathlib.Path(config['leanTcDir']) / 'bin/lean', tampered / 'lean')
if not (tampered.parent / 'lib').exists():
    (tampered.parent / 'lib').symlink_to(pathlib.Path(config['leanTcDir']) / 'lib', target_is_directory=True)
with (tampered / 'lean').open('ab') as f: f.write(b'tampered')
run(False, LAKEPORT_LEAN_TC=str(tampered.parent))
archive = work / 'tampered.a'
archive.write_bytes(b'tampered archive')
config['closureArchive'] = str(archive)
config['sha256'][str(archive)] = '0' * 64
local.write_text(json.dumps(config))
run(False)
print('6 portable discovery/document independence/tamper checks passed')
