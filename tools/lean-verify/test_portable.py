"""Read-only integration checks. Args: built bin-dir, Lean prefix, repo, task-dir."""
import json, os, pathlib, shutil, subprocess, sys
bins, lean, repo, task = map(pathlib.Path, sys.argv[1:5])
task.mkdir(parents=True, exist_ok=True)
relocated = task / 'relocated'
relocated.mkdir(exist_ok=True)
for name in ('verify-packages', 'retire-python'):
    shutil.copy2(bins / name, relocated / name)
env = dict(os.environ, LAKEPORT_LEAN_TOOLCHAIN=str(lean),
           LAKEPORT_LEAN_VERIFY_SCRATCH_BASE=str(task), TMPDIR=str(task))
for key in ('LAKEPORT_VERIFY_CLOSURE_LIB', 'LAKEPORT_VERIFY_CLOSURE_RECEIPT', 'LAKEPORT_VERIFY_LOCKS_HELD'):
    env.pop(key, None)
def run(name, args, expected, extra=None):
    p = subprocess.run([str(relocated/name), *args], cwd=task,
                       env=env | (extra or {}), text=True, capture_output=True)
    assert (p.returncode == 0) == (expected is None), p.stdout + p.stderr
    if expected: assert expected in p.stdout + p.stderr, p.stdout + p.stderr
    print(name, args, 'PASS', expected or '', flush=True)
for name in ('verify-packages', 'retire-python'):
    run(name, ['--help'], None)
    run(name, ['--self-test'], None)
args = ['--repo-root', str(repo)]
run('verify-packages', args, 'require LAKEPORT_VERIFY_CLOSURE_RECEIPT')
bad = task / 'bad.json'
bad.write_text('{}')
run('verify-packages', args, 'invalid closure receipt', {
    'LAKEPORT_VERIFY_CLOSURE_LIB': str(task), 'LAKEPORT_VERIFY_CLOSURE_RECEIPT': str(bad)})
for changed in ('bin/lean', 'lib/lean/libleanshared.so'):
    fake = task / ('fake-' + pathlib.Path(changed).name)
    for rel in ('bin/lean', 'lib/lean/libleanshared.so', 'lib/lean/libleanshared_1.so',
                'lib/lean/libleanshared_2.so', 'lib/lean/libInit_shared.so'):
        dst = fake / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        if dst.exists() or dst.is_symlink(): dst.unlink()
        if rel == changed: dst.write_bytes(b'tampered')
        else: dst.symlink_to(lean / rel)
    run('verify-packages', args, 'toolchain SHA-256 pin mismatch', {'LAKEPORT_LEAN_TOOLCHAIN': str(fake)})
if len(sys.argv) > 5:
    receipt = pathlib.Path(sys.argv[5])
    data = json.loads(receipt.read_text())
    # Derive the library prefix from the module path rather than a workstation convention.
    first = data['modules'][0]
    suffix = first['module'].replace('.', '/') + '.olean'
    lib = next(p[:-len(suffix)-1] for p in first['artifacts'] if p.endswith('/'+suffix))
    data['modules'][0]['source_sha256'] = '0'*64
    bad.write_text(json.dumps(data))
    run('verify-packages', args, 'closure SHA256 mismatch', {
        'LAKEPORT_VERIFY_CLOSURE_LIB': lib, 'LAKEPORT_VERIFY_CLOSURE_RECEIPT': str(bad)})
# An unrelated document in the selected checkout does not gate source-independent core verification.
docrepo = task / 'doc-repo'
docrepo.mkdir(exist_ok=True)
(docrepo / 'packages').symlink_to(repo / 'packages', target_is_directory=True) if not (docrepo / 'packages').exists() else None
for text in ('before', 'after'):
    (docrepo / 'README.md').write_text(text)
    run('verify-packages', ['--repo-root', str(docrepo), '--package', 'lakeport-codec'], None)
print('portable negative gates and document independence passed')
