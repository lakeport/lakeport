#!/usr/bin/env python3
"""Offline Linux npm delivery smoke using explicit, already-built native binaries.

No compiler, SDK download or publication. Reused binaries retain their own provenance;
RPATH changes apply only to the task-owned package copy. Requires repository audit tools.
"""
import argparse
import hashlib
import json
import os
import platform
from pathlib import Path
import shutil
import sys
import tempfile

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools/proof-audit'))
from audit import check_resource_guard, read_resources, run_bounded


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--cli', type=Path, required=True)
    ap.add_argument('--init', type=Path, required=True)
    ap.add_argument('--evidence-file', type=Path, required=True)
    args = ap.parse_args()
    if sys.platform != 'linux' or platform.machine().lower() not in ('x86_64', 'amd64'):
        ap.error('this actual-package fixture covers Linux x64 only')
    args.evidence_file = args.evidence_file.resolve()
    if args.evidence_file == Path('/dev/shm') or Path('/dev/shm') in args.evidence_file.parents:
        ap.error('evidence must be disk-backed')
    for binary in (args.cli, args.init):
        if not binary.is_file():
            ap.error('explicit input binary does not exist: ' + str(binary))
    if args.evidence_file.exists():
        ap.error('evidence file already exists; preserve previous receipts')
    base = (Path.home() / '.cache/lakeport/tasks').resolve()
    if base == Path('/dev/shm') or Path('/dev/shm') in base.parents:
        ap.error('scratch must be disk-backed')
    base.mkdir(parents=True, exist_ok=True)
    task = Path(tempfile.mkdtemp(prefix='npm-delivery-', dir=base))
    sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    original = {'cli': sha(args.cli), 'init': sha(args.init)}
    records = []
    baseline_oom = read_resources(task)['cgroup_oom_kill']
    result = {'schema': 'lakeport-npm-offline-delivery-smoke/1', 'result': 'FAIL',
              'input_binary_sha256': original, 'records': records,
              'boundary': 'Actual Linux ELF npm launch/scaffold/checksum refusal; reused Init helper, no fresh SDK/bootstrap/build or non-Linux/publication claim'}
    try:
        for name in ['tmp', 'packs', 'project']:
            (task / name).mkdir()
        env = {k: v for k, v in os.environ.items() if not k.startswith('LAKEPORT_')}
        env.update(TMPDIR=str(task / 'tmp'), npm_config_cache=str(task / 'npm-cache'),
                   npm_config_ignore_scripts='true', npm_config_audit='false', npm_config_fund='false')

        def run(argv, cwd, expected=0, extra_env=None):
            guard = check_resource_guard(baseline_oom, task)
            r = run_bounded(argv, cwd=str(cwd), env={**env, **(extra_env or {})},
                            timeout_s=100, rss_limit_mb=1536)
            records.append({'argv': argv, 'cwd': str(cwd), 'guard': guard, **r})
            if r['rc'] != expected:
                raise RuntimeError(f"expected exit {expected}, got {r['rc']}: {argv}\n" + r.get('stdout', '')[-2000:] + r.get('stderr', '')[-1500:])
            return r

        for name in ['lakeport', 'create-lakeport', 'cli-linux-x64']:
            shutil.copytree(REPO / 'packages/lakeport-npm' / name, task / name)
        pkg = task / 'cli-linux-x64'
        (pkg / 'bin').mkdir(exist_ok=True)
        (pkg / 'lib').mkdir(exist_ok=True)
        shutil.copy2(args.cli, pkg / 'bin/lakeport')
        shutil.copy2(args.init, pkg / 'bin/lakeport-init')
        for name in ['libz.so.1', 'libgcc_s.so.1']:
            shutil.copy2(args.init.parent.parent / 'lib' / name, pkg / 'lib' / name, follow_symlinks=True)
        run(['patchelf', '--set-rpath', '$ORIGIN/../lib', str(pkg / 'bin/lakeport')], task)
        files = {str(p.relative_to(pkg)): sha(p) for d in ['bin', 'lib'] for p in (pkg / d).iterdir() if p.is_file()}
        (pkg / 'checksums.json').write_text(json.dumps({'schema': 'lakeport.cli-checksums/1', 'target': 'linux-x64', 'status': 'built', 'files': files}, indent=2) + '\n')
        for name in ['cli-linux-x64', 'lakeport', 'create-lakeport']:
            run(['npm', 'pack', '--ignore-scripts', '--pack-destination', str(task / 'packs')], task / name)
        packs = sorted(str(p) for p in (task / 'packs').glob('*.tgz'))
        run(['npm', 'install', '--offline', '--ignore-scripts', '--no-audit', '--no-fund', *packs], task / 'project')
        run(['npx', '--offline', 'lakeport', '--version'], task / 'project')
        flags = ['--yes', '--template', 'blank', '--name', 'delivery-smoke']
        run(['npx', '--offline', 'lakeport', 'init', 'npx-app', *flags], task / 'project')
        version = json.loads((task / 'create-lakeport/package.json').read_text())['version']
        run(['npm', 'create', '--offline', 'lakeport@' + version, 'create-app', '--', *flags], task / 'project')
        # The same explicit name avoids comparing intentionally different app titles/descriptors.
        for rel in ['src/App.lp', 'src/Counter.lean', 'src/CounterLaws.lean', 'src/Hmr.lean', 'lakefile.toml']:
            if (task / 'project/npx-app' / rel).read_bytes() != (task / 'project/create-app' / rel).read_bytes():
                raise AssertionError('scaffolds differ: ' + rel)
        installed = task / 'project/node_modules/@lakeport/cli-linux-x64'
        manifest = installed / 'checksums.json'
        saved = manifest.read_bytes()
        wrapper = task / 'project/node_modules/lakeport/cli.cjs'
        manifest.unlink()
        run(['node', str(wrapper), '--version'], task / 'project', 2)
        manifest.write_bytes(saved)
        altered = json.loads(saved)
        altered['files']['bin/lakeport'] = '0' * 64
        manifest.write_text(json.dumps(altered))
        run(['node', str(wrapper), '--version'], task / 'project', 2)
        manifest.write_bytes(saved)
        with (installed / 'bin/lakeport').open('ab') as f:
            f.write(b'checksum tamper canary')
        run(['node', str(wrapper), '--version'], task / 'project', 2)
        run(['node', str(wrapper), '--version'], task / 'project', 2,
            {'LAKEPORT_FORCE_PLATFORM': 'linux', 'LAKEPORT_FORCE_ARCH': 'unsupported-test-arch'})
        if sha(args.cli) != original['cli'] or sha(args.init) != original['init']:
            raise AssertionError('borrowed input binary changed')
        result.update(result='PASS', packaged_files_sha256=files,
                      packs_sha256={p.name: sha(p) for p in (task / 'packs').glob('*.tgz')})
    except Exception as exc:
        result['error'] = str(exc)
        raise
    finally:
        result['cleanup'] = 'Owned staging/node_modules/npm cache removed; borrowed binaries and package sources retained'
        args.evidence_file.parent.mkdir(parents=True, exist_ok=True)
        args.evidence_file.write_text(json.dumps(result, indent=2) + '\n')
        shutil.rmtree(task)
        print(json.dumps({'result': result['result'], 'steps': len(records), 'peak_rss_mb': max((r.get('peak_rss_mb', 0) for r in records), default=0)}))


if __name__ == '__main__':
    main()
