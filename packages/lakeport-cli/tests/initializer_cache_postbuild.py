#!/usr/bin/env python3
"""Post-build checks only: consumes an observed CLI build, never builds/applies it."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shlex
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools/proof-audit'))
import audit

ALLOWED_AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}
RECORD = re.compile(r"^'([^'\n]+)' (?:depends on axioms:\s*\[([^\]]*)\]|does not depend on any axioms)\s*$", re.M)


def digest(path):
    with Path(path).open('rb') as file:
        return hashlib.file_digest(file, 'sha256').hexdigest()


def verify_object(path):
    audit.require_disk_backed_path(path)
    machine = {'x86_64': 62, 'aarch64': 183}.get(platform.machine())
    with path.open('rb') as file:
        header = file.read(20)
    if (machine is None or len(header) != 20 or header[:6] != b'\x7fELF\x02\x01' or
            int.from_bytes(header[16:18], 'little') != 1 or
            int.from_bytes(header[18:20], 'little') != machine):
        raise ValueError('expected current-host ELF64 relocatable CLI object: ' + str(path))


def verify_axioms(log, fixture):
    subjects = re.findall(r'^#print axioms\s+([A-Za-z0-9_.]+)\s*$', fixture, re.M)
    local = set(re.findall(r'^theorem\s+([A-Za-z0-9_]+)', fixture, re.M))
    if not subjects or len(set(subjects)) != len(subjects):
        raise ValueError('empty or duplicate proof audit subject list')
    expected = {s if '.' in s else 'LakeportCli.WasmCache.' +
                ('Proofs.' if s in local else '') + s for s in subjects}
    seen = {}
    for match in RECORD.finditer(log):
        name = match[1]
        axioms = [] if not match[2] else [s.strip() for s in match[2].split(',')]
        if name not in expected or name in seen or not set(axioms) <= ALLOWED_AXIOMS:
            raise ValueError('unexpected/duplicate subject or forbidden axiom: ' + name)
        seen[name] = axioms
    if set(seen) != expected:
        raise ValueError('missing or malformed axiom records: ' + ', '.join(sorted(expected - seen.keys())))
    return {'subjects': sorted(seen), 'axioms': sorted({x for xs in seen.values() for x in xs}),
            'boundary': 'fresh compiler-output policy check, not independent kernel replay'}


def build_objects(repo, build):
    script = (repo / 'packages/lakeport-cli/build.sh').read_text()
    match = re.search(r'^MODULES=\(\n(.*?)^\)', script, re.M | re.S)
    if not match:
        raise ValueError('cannot identify actual build.sh module inventory')
    modules = shlex.split(match[1], comments=True)
    if not modules or len(set(modules)) != len(modules):
        raise ValueError('empty/duplicate compiled module inventory')
    objects, manifest = [], {}
    for module in modules:
        if not re.fullmatch(r'[A-Za-z0-9_/]+', module):
            raise ValueError('invalid compiled module name')
        source = repo / 'packages/lakeport-cli/src/LakeportCli' / (module + '.lean')
        c = build / 'c' / (module + '.c')
        obj = build / 'obj' / (module + '.o')
        olean = build / 'olean/LakeportCli' / (module + '.olean')
        stamp = build / 'obj' / (module + '.sha')
        for path in [source, c, obj, olean, stamp]:
            audit.require_disk_backed_path(path)
        verify_object(obj)
        if stamp.read_text().strip() != digest(c):
            raise ValueError('generated-C stamp mismatch: ' + module)
        manifest[module] = {str(p): digest(p) for p in [source, c, obj, olean]}
        objects.append(str(obj))
    ffi = build / 'obj/cli_ffi.o'
    verify_object(ffi)
    manifest['cli_ffi'] = {str(ffi): digest(ffi)}
    objects.append(str(ffi))
    return objects, manifest  # Main.o deliberately excluded; the test supplies main.


def run(args):
    # All required inputs are validated before creating outputs or launching compilers.
    for name in ['cli_build_dir', 'cli_bin', 'cli_receipt', 'toolchain_config']:
        if not getattr(args, name):
            raise ValueError('requires --' + name.replace('_', '-'))
    out = audit.require_disk_backed_path(Path(args.out_dir))
    tasks_root = Path('/home/ubuntu/.cache/lakeport/tasks').resolve()
    if out != tasks_root and tasks_root not in out.parents:
        raise ValueError('output must stay under the owned disk-backed task root')
    build = audit.require_disk_backed_path(Path(args.cli_build_dir))
    resource = audit.check_resource_guard(baseline_oom_kill=None, disk_probe_dir=out)
    baseline = resource['cgroup_oom_kill']
    config = Path(args.toolchain_config).resolve()
    tc = Path(json.loads(config.read_text())['leanTcDir']).resolve()
    lean, leanc = tc / 'bin/lean', tc / 'bin/leanc'
    proof = ROOT / 'packages/lakeport-cli/tests/initializer_cache_admission_proofs.lean'
    runtime = ROOT / 'packages/lakeport-cli/tests/initializer_cache_runtime_test.lean'
    if not proof.is_file() or not runtime.is_file():
        raise ValueError('initializer Lean patch must be prepared and compiled before this wave')
    test_sources = {str(p): digest(p) for p in [proof, runtime]}
    objects, artifacts = build_objects(ROOT, build)
    env = {k: v for k, v in os.environ.items() if not k.startswith('LAKEPORT_')}
    for key in ['LEAN_PATH', 'LEAN_SYSROOT', 'LD_PRELOAD', 'LD_AUDIT', 'EMSDK', 'EM_CONFIG', 'EM_CACHE', 'LEAN_CC']:
        env.pop(key, None)
    # The small read-only Node preflight uses audit's existing disk-backed temp area.
    env['TMPDIR'] = str(tasks_root)
    validation = audit.run_bounded(['node', str(Path(__file__).with_name('check_initializer_cli_receipt.mjs')),
        str(ROOT), args.cli_bin, args.cli_receipt, str(config), str(build / 'build-objects-receipt.json')], env=env, timeout_s=60, rss_limit_mb=512)
    if not validation['ok']:
        raise ValueError('observed CLI binding refused: ' + validation['stderr'])
    receipt = json.loads(Path(args.cli_receipt).read_text())
    for role, binary_path in [('lean', lean), ('leanc', leanc)]:
        records = [r for r in receipt['toolchain']['compilerExecutables'] if r['role'] == role]
        if len(records) != 1 or digest(binary_path) != records[0]['sha256']:
            raise ValueError(role + ' differs from observed build tool')
    from initializer_cache_fixtures import extract_apple_shell_from_source
    awk = Path(args.awk_script or '')
    native_opt = ROOT / 'packages/lakeport-cli/src/LakeportCli/NativeOpt.lean'
    if not args.awk_script or not awk.is_file():
        raise ValueError('requires --awk-script from the matching patched generator')
    if awk.read_text() != extract_apple_shell_from_source(native_opt.read_text())[1]:
        raise ValueError('AWK planner differs from current NativeOpt source')
    awk_sha256 = digest(awk)
    audit.check_resource_guard(baseline_oom_kill=baseline, disk_probe_dir=out)
    out.mkdir(parents=True, exist_ok=True)
    tmp = audit.require_disk_backed_path(out / 'tmp')
    tmp.mkdir(exist_ok=True)
    env.update(TMPDIR=str(tmp), LEAN_PATH=str(build / 'olean'), LAKEPORT_TASK_DIR=str(out / 'runtime'),
               LAKEPORT_REPO=str(ROOT), LAKEPORT_CLI_DIR=str(ROOT / 'packages/lakeport-cli'),
               LAKEPORT_TOOLCHAIN_CONFIG=str(config), LAKEPORT_JOBS='1', LAKEPORT_LEAN_JOBS='1', EMCC_CORES='1')
    observations = []

    def checked(label, cmd):
        audit.check_resource_guard(baseline_oom_kill=baseline, disk_probe_dir=out)
        with audit.acquire_compile_locks_nonblocking(label):
            result = audit.run_bounded(cmd, env=env, timeout_s=180, rss_limit_mb=2048)
        (out / (label + '.stdout')).write_text(result['stdout'])
        (out / (label + '.stderr')).write_text(result['stderr'])
        observations.append({'label': label, **result})
        if not result['ok']:
            raise ValueError('compiled gate failed: ' + label)
        return result

    proof_result = checked('proof-axioms', [str(lean), '-j1', str(proof)])
    axioms = verify_axioms(proof_result['stdout'] + '\n' + proof_result['stderr'], proof.read_text())
    c = out / 'initializer-runtime.c'
    binary = out / 'initializer-runtime'
    checked('runtime-lean', [str(lean), '-j1', '-c', str(c), str(runtime)])
    # Snapshot/recheck every selected object; no .build/lib or invented CLI archive.
    if build_objects(ROOT, build)[1] != artifacts:
        raise ValueError('compiled inputs changed during proof/runtime compilation')
    checked('runtime-link', [str(leanc), '-O1', str(c), *objects, '-L' + str(tc / 'lib'),
                            '-lz', '-lpthread', '-Wl,-rpath,' + str(tc / 'lib/lean'),
                            '-Wl,-rpath,' + str(tc / 'lib'), '-o', str(binary)])
    checked('runtime-cache-io', [str(binary)])
    # The child owns its canonical lock acquisition; do not hold parent locks here.
    audit.check_resource_guard(baseline_oom_kill=baseline, disk_probe_dir=out)
    result = audit.run_bounded([sys.executable, str(Path(__file__).with_name('initializer_cache_fixtures.py')),
        '--run-differential', '--awk-script', str(awk.resolve()), '--out-dir', str(out / 'differential')],
        env=env, timeout_s=600, rss_limit_mb=2048)
    (out / 'differential.stdout').write_text(result['stdout'])
    (out / 'differential.stderr').write_text(result['stderr'])
    if not result['ok']:
        raise ValueError('synthetic differential gate failed; inspect retained receipt/logs')
    audit.check_resource_guard(baseline_oom_kill=baseline, disk_probe_dir=out)
    if build_objects(ROOT, build)[1] != artifacts:
        raise ValueError('compiled inputs changed during runtime/differential checks')
    if {str(p): digest(p) for p in [proof, runtime]} != test_sources or digest(awk) != awk_sha256:
        raise ValueError('proof/runtime/planner fixture changed during post-build wave')
    final_validation = audit.run_bounded(['node', str(Path(__file__).with_name('check_initializer_cli_receipt.mjs')),
        str(ROOT), args.cli_bin, args.cli_receipt, str(config), str(build / 'build-objects-receipt.json')], env=env, timeout_s=60, rss_limit_mb=512)
    if not final_validation['ok']:
        raise ValueError('CLI/source binding changed during post-build wave')
    report = {'ok': True, 'scope': 'post-build proof policy, mocked cache IO and extracted-AWK C corpus',
              'cliBinding': json.loads(validation['stdout']), 'axioms': axioms,
              'compiledArtifacts': artifacts, 'leanSha256': digest(lean), 'leancSha256': digest(leanc),
              'testSources': test_sources, 'awkSha256': awk_sha256, 'runtimeBinarySha256': digest(binary),
              'observations': observations,
              'remaining': ['real Wasm/native CLI differential against no-tree-shake oracle',
                            'macOS generated-planner acceptance', 'independent proof replay']}
    (out / 'postbuild-receipt.json').write_text(json.dumps(report, indent=2) + '\n')
    print('PASS: initializer post-build component gates; broader CLI/Mach-O differential gates remain')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out-dir', required=True)
    for name in ['cli-build-dir', 'cli-bin', 'cli-receipt', 'toolchain-config', 'awk-script']:
        parser.add_argument('--' + name)
    args = parser.parse_args()
    try:
        run(args)
    except (ValueError, OSError, KeyError, audit.ResourceGuardHalt, audit.LockBusyRefusal) as error:
        print('UNRUN/FAILED: ' + str(error), file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main())
