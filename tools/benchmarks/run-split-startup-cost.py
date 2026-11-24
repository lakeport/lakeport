#!/usr/bin/env python3
"""Resource-guarded entry point for the actual emitted-page browser comparison."""
import argparse
import json
import os
from pathlib import Path
import shutil
import sys

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools/proof-audit'))
import audit


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reference', type=Path, required=True)
    parser.add_argument('--split', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--browser', type=Path, required=True)
    parser.add_argument('--samples', type=int, default=100)
    args = parser.parse_args()
    if not 1 <= args.samples <= 1000:
        parser.error('--samples must be in 1..1000')
    out = args.out.absolute()
    audit.require_disk_backed_path(out)
    if out.exists() or out.is_symlink():
        parser.error('--out must be new')
    initial = audit.read_resources(out.parent)
    audit.check_resource_guard(initial['cgroup_oom_kill'], out.parent)
    cap = 256 * 1024 ** 2
    if shutil.disk_usage(out.parent).free - cap < 10 * 1024 ** 3:
        parser.error('remaining growth reservation violates 10 GiB disk floor')
    out.mkdir()
    (out / 'tmp').mkdir()
    node = Path(shutil.which('node')).resolve()
    sources = [Path(__file__).resolve(), REPO / 'tools/benchmarks/run-split-startup-browser.mjs',
               *[REPO / f'tools/benchmarks/lib/{name}.mjs' for name in ['cdp', 'resources', 'stats']],
               node, args.browser.resolve()]
    pins = {str(p): audit.sha256_file(p) for p in sources}
    (out / 'wrapper-admission.json').write_text(json.dumps({'resources': initial,
        'pins': pins, 'allocation_cap_bytes': cap, 'rss_cap_mib': 3072}, indent=2) + '\n')
    env = os.environ.copy()
    for key in ['NODE_OPTIONS', 'LD_PRELOAD', 'LD_AUDIT']:
        env.pop(key, None)
    env['TMPDIR'] = str(out / 'tmp')

    def guard():
        audit.check_resource_guard(initial['cgroup_oom_kill'], out)
        used = sum(p.stat().st_blocks * 512 for p in out.rglob('*')
                   if p.is_file() and not p.is_symlink())
        if used > cap or shutil.disk_usage(out).free - (cap - used) < 10 * 1024 ** 3:
            raise RuntimeError('browser artifact reservation exceeded')
        return True

    command = [str(node), str(REPO / 'tools/benchmarks/run-split-startup-browser.mjs'),
               '--reference', str(args.reference.resolve()), '--split', str(args.split.resolve()),
               '--out', str(out / 'measurements'), '--browser', str(args.browser.resolve()),
               '--samples', str(args.samples)]
    result = audit.run_bounded(command, env, timeout_s=1800, rss_limit_mb=3072,
                               cwd=REPO, resource_guard=guard)
    (out / 'wrapper-result.json').write_text(json.dumps(result, indent=2) + '\n')
    print(result['stdout'][-5000:])
    print(result['stderr'][-3000:], file=sys.stderr)
    if not result['ok']:
        raise SystemExit(1)
    if any(audit.sha256_file(Path(path)) != digest for path, digest in pins.items()):
        raise RuntimeError('benchmark tool/source mutated during execution')
    (out / 'complete.json').write_text(json.dumps({'ok': True,
        'resources_after': audit.read_resources(out), 'samples_per_mode_cache': args.samples}, indent=2) + '\n')


if __name__ == '__main__':
    main()
