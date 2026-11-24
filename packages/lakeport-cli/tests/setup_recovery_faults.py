#!/usr/bin/env python3
"""Post-build recovery retry faults. No CLI build, network, or SDK extraction.

These are operational fault tests, not kernel proofs. --prepare-only creates
fixtures without executing a CLI; its receipt deliberately cannot report PASS.
"""
from __future__ import annotations
import argparse
import hashlib
import itertools
import json
import os
from pathlib import Path
import sys

REPO = Path(__file__).resolve().parents[3]
TASKS = Path('/home/ubuntu/.cache/lakeport/tasks')
OLD_CONFIG = b'{"operatorCustomKey":"preserve-exact-bytes","old":true}\n'
NEW_CONFIG = b'{"operatorCustomKey":"uncommitted","old":false}\n'


def disk_path(path):
    path = Path(path).resolve()
    if path == Path('/dev/shm') or Path('/dev/shm') in path.parents:
        raise ValueError('REFUSED: shared-memory path')
    return path


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def snapshot(path):
    """Record links without following them, including dangling links and raw bytes."""
    path = Path(path)
    if path.is_symlink():
        return {'kind': 'symlink', 'target': os.readlink(path)}
    if path.is_file():
        return {'kind': 'file', 'sha256': sha(path)}
    if path.is_dir():
        return {'kind': 'dir', 'entries': {p.name: snapshot(p) for p in sorted(path.iterdir())}}
    if not path.exists():
        return {'kind': 'absent'}
    raise ValueError(f'unsupported fixture path: {path}')


def seed(root, runtime_kind, repo_kind, config_existed):
    root = Path(root)
    tc = root / 'home/toolchains'
    gens = tc / 'runtime-generations'
    new = gens / 'gen-interrupted'
    (new / 'sdk').mkdir(parents=True)
    (new / 'sdk/new.txt').write_text('uncommitted\n')
    prior = gens / ('legacy-prev-fixture' if runtime_kind == 'dir' else 'gen-previous')
    if runtime_kind != 'none':
        (prior / 'sdk').mkdir(parents=True)
        (prior / 'sdk/previous.txt').write_text('old generation\n')
    (tc / 'runtime').symlink_to('runtime-generations/gen-interrupted')
    (tc / 'repo').symlink_to('runtime/sdk')
    (tc / 'toolchain.json').write_bytes(NEW_CONFIG)
    backup = tc / '.toolchain.json.backup.retry'
    if config_existed:
        backup.write_bytes(OLD_CONFIG)
    journal = {
        'schema': 'lakeport.runtime-tx-journal/2', 'phase': 'repo_swapped',
        'new_generation_name': new.name, 'prev_runtime_kind': runtime_kind,
        'prev_runtime_target': 'runtime-generations/gen-previous' if runtime_kind == 'symlink' else '',
        'prev_runtime_backup_name': prior.name if runtime_kind == 'dir' else '',
        'prev_repo_kind': repo_kind,
        'prev_repo_target': 'runtime/sdk' if repo_kind == 'symlink' else '',
        'prev_config_existed': config_existed,
        'prev_config_backup_name': backup.name if config_existed else '',
    }
    journal_path = tc / '.runtime-tx-journal.json'
    journal_path.write_text(json.dumps(journal, sort_keys=True) + '\n')
    (root / 'fail-rm').touch()
    return {'root': root, 'tc': tc, 'new': new, 'prior': prior, 'backup': backup,
            'journal': journal_path, 'journal_bytes': journal_path.read_bytes(),
            'runtime_kind': runtime_kind, 'repo_kind': repo_kind, 'config_existed': config_existed}


def assert_restored(case):
    tc = case['tc']
    kind = case['runtime_kind']
    runtime = tc / 'runtime'
    if kind == 'none':
        assert snapshot(runtime) == {'kind': 'absent'}, 'previously absent runtime survives rollback'
    elif kind == 'symlink':
        assert snapshot(runtime) == {'kind': 'symlink', 'target': 'runtime-generations/gen-previous'}
        assert (runtime / 'sdk/previous.txt').read_text() == 'old generation\n'
    else:
        assert not runtime.is_symlink() and runtime.is_dir(), 'legacy runtime directory not restored'
        assert (runtime / 'sdk/previous.txt').read_text() == 'old generation\n'
    expected_repo = ({'kind': 'symlink', 'target': 'runtime/sdk'} if case['repo_kind'] == 'symlink'
                     else {'kind': 'absent'})
    assert snapshot(tc / 'repo') == expected_repo, 'previous repo presence/target changed'
    if case['config_existed']:
        assert (tc / 'toolchain.json').read_bytes() == OLD_CONFIG, 'operator config bytes changed'
    else:
        assert snapshot(tc / 'toolchain.json') == {'kind': 'absent'}, 'previously absent config survives rollback'


def assert_setup_failure(result):
    assert result['rc'] == 1 and not result['ok'] and not result.get('killed_reason'), 'expected normal setup refusal, not a timeout, crash or watchdog kill'


def verify_first_failure(case, result):
    assert_setup_failure(result)
    assert 'failed to remove uncommitted generation' in result['stdout'] + result['stderr'], 'did not reach injected cleanup fault'
    assert (case['root'] / 'rm-observed.json').is_file(), 'fault shim was not called'
    observed = json.loads((case['root'] / 'rm-observed.json').read_text())
    assert observed == ['-rf', str(case['new'])], 'fault hit an unintended rm command'
    assert_restored(case)
    assert case['journal'].read_bytes() == case['journal_bytes'], 'unfinished restoration journal changed'
    assert case['new'].is_dir(), 'uncommitted generation removed despite failed rm'
    if case['config_existed']:
        assert case['backup'].is_file() and case['backup'].read_bytes() == OLD_CONFIG, 'retry lost its only saved config'


def verify_retry(case, result):
    # The tarball is deliberately absent: setup must recover, then fail installation.
    assert_setup_failure(result)
    assert 'deliberately-missing.tar.gz' in result['stdout'] + result['stderr'], 'retry did not reach the deliberate missing-tarball refusal'
    assert_restored(case)
    assert snapshot(case['new']) == {'kind': 'absent'}, 'retry did not clean uncommitted generation'
    assert snapshot(case['journal']) == {'kind': 'absent'}, 'successful recovery left an active journal'
    assert snapshot(case['backup']) == {'kind': 'absent'}, 'retired rollback backup not cleaned'


RM_SHIM = '''#!/usr/bin/python3
import json, os, pathlib, sys
args = sys.argv[1:]
if args == ['-rf', os.environ.get('LP_SETUP_TEST_REMOVE_TARGET')]:
    root = pathlib.Path(os.environ['LP_SETUP_TEST_CASE'])
    (root / 'rm-observed.json').write_text(json.dumps(args))
    if (root / 'fail-rm').is_file():
        sys.stderr.write('injected generation cleanup fault\\n')
        sys.exit(73)
os.execv('/usr/bin/rm', ['/usr/bin/rm', *args])
'''


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out-dir', required=True, type=Path)
    ap.add_argument('--cli-bin', type=Path)
    ap.add_argument('--cli-receipt', type=Path)
    ap.add_argument('--toolchain-config', type=Path)
    ap.add_argument('--prepare-only', action='store_true')
    args = ap.parse_args(argv)
    out = disk_path(args.out_dir)
    if TASKS.resolve() not in out.parents or out.exists():
        ap.error('output must be a new directory under disk-backed Lakeport tasks')
    if not args.prepare_only:
        for name in ('cli_bin', 'cli_receipt', 'toolchain_config'):
            value = getattr(args, name)
            if value is None or not disk_path(value).is_file():
                ap.error(f'--{name.replace("_", "-")} must be an existing disk-backed file')
    sys.path.insert(0, str(REPO / 'packages/lakeport-plugin-storage/tests'))
    import runner_safety as safety
    baseline = safety.resources(out)
    safety.admit(baseline)
    (out / 'tmp').mkdir(parents=True)
    shim = out / 'shims/rm'
    shim.parent.mkdir()
    shim.write_text(RM_SHIM)
    shim.chmod(0o755)
    summary = {'schema': 'lakeport.setup-recovery-faults/1', 'ok': False,
               'scope': 'fixture_preparation_only' if args.prepare_only else 'real_cli_recovery_faults',
               'cli_executed': False, 'cases': [], 'baseline': baseline,
               'harness_sha256': sha(Path(__file__))}
    summary_path = out / 'summary.json'
    def save():
        summary_path.write_text(json.dumps(summary, indent=2) + '\n')
    save()
    try:
        if not args.prepare_only:
            sys.path.insert(0, str(REPO / 'tools/proof-audit'))
            import audit
            def bounded(cmd, env):
                safety.admit(safety.resources(out), baseline)
                return audit.run_bounded(cmd, env, timeout_s=120, rss_limit_mb=2048, cwd=out)
            clean = {'PATH': '/usr/local/bin:/usr/bin:/bin', 'LC_ALL': 'C',
                     'LANG': 'C', 'TMPDIR': str(out / 'tmp'), 'HOME': str(out / 'empty-home')}
            proof = bounded(['node', str(REPO / 'packages/lakeport-cli/tests/check_initializer_cli_receipt.mjs'),
                             str(REPO), str(args.cli_bin.resolve()), str(args.cli_receipt.resolve()),
                             str(args.toolchain_config.resolve())], clean)
            assert proof['ok'], 'observed current-source CLI receipt refused: ' + proof['stderr']
            summary['build_binding'] = json.loads(proof['stdout'])
            summary['cli_executed'] = True
        for runtime_kind, repo_kind, config_existed in itertools.product(('symlink', 'dir', 'none'), ('symlink', 'none'), (True, False)):
            name = f'{runtime_kind}-{repo_kind}-config-{int(config_existed)}'
            case = seed(out / name, runtime_kind, repo_kind, config_existed)
            item = {'name': name, 'ok': False, 'fixture_snapshot': snapshot(case['tc'])}
            summary['cases'].append(item)
            if args.prepare_only:
                item['status'] = 'UNRUN'
                continue
            env = {**clean, 'PATH': str(shim.parent) + ':' + clean['PATH'],
                   'LAKEPORT_HOME': str(case['root'] / 'home'), 'XDG_CACHE_HOME': '/home/ubuntu/.cache',
                   'LAKEPORT_RUNTIME_TARBALL': str(out / 'deliberately-missing.tar.gz'),
                   'LAKEPORT_RUNTIME_SHA256': 'a' * 64,
                   'LP_SETUP_TEST_REMOVE_TARGET': str(case['new']), 'LP_SETUP_TEST_CASE': str(case['root'])}
            cmd = [str(args.cli_bin.resolve()), 'setup', '--web', '--offline', '--force', '--json']
            item['first'] = bounded(cmd, env)
            verify_first_failure(case, item['first'])
            (case['root'] / 'fail-rm').unlink()
            item['retry'] = bounded(cmd, env)
            verify_retry(case, item['retry'])
            item['final_snapshot'] = snapshot(case['tc'])
            item['ok'] = True
            save()
        # Crash after rollback retirement and backup deletion, before journal unlink.
        retired = seed(out / 'retired-cleanup', 'symlink', 'symlink', True)
        tc = retired['tc']
        (tc / 'runtime').unlink()
        (tc / 'runtime').symlink_to('runtime-generations/gen-previous')
        (tc / 'toolchain.json').write_bytes(OLD_CONFIG)
        import shutil
        shutil.rmtree(retired['new'])
        retired['backup'].unlink()
        retired_journal = json.loads(retired['journal'].read_text())
        retired_journal['phase'] = 'rolled_back'
        retired['journal'].write_text(json.dumps(retired_journal) + '\n')
        item = {'name': 'retired-cleanup', 'ok': False, 'fixture_snapshot': snapshot(tc)}
        summary['cases'].append(item)
        if args.prepare_only:
            item['status'] = 'UNRUN'
        else:
            env = {**clean, 'LAKEPORT_HOME': str(retired['root'] / 'home'),
                   'XDG_CACHE_HOME': '/home/ubuntu/.cache',
                   'LAKEPORT_RUNTIME_TARBALL': str(out / 'deliberately-missing.tar.gz'),
                   'LAKEPORT_RUNTIME_SHA256': 'a' * 64}
            item['retry'] = bounded(cmd, env)
            verify_retry(retired, item['retry'])
            item['ok'] = True
            save()
        # A safe basename must not allow deletion through a symlinked parent.
        escaped = seed(out / 'symlinked-generations-parent', 'symlink', 'symlink', True)
        gens = escaped['tc'] / 'runtime-generations'
        outside = escaped['root'] / 'outside-victim'
        gens.rename(outside)
        gens.symlink_to(outside)
        before_tc, before_outside = snapshot(escaped['tc']), snapshot(outside)
        item = {'name': 'symlinked-generations-parent', 'ok': False,
                'fixture_snapshot': before_tc, 'outside_snapshot': before_outside}
        summary['cases'].append(item)
        if args.prepare_only:
            item['status'] = 'UNRUN'
        else:
            env = {**clean, 'LAKEPORT_HOME': str(escaped['root'] / 'home'),
                   'XDG_CACHE_HOME': '/home/ubuntu/.cache',
                   'LAKEPORT_RUNTIME_TARBALL': str(out / 'deliberately-missing.tar.gz'),
                   'LAKEPORT_RUNTIME_SHA256': 'a' * 64}
            item['result'] = bounded(cmd, env)
            assert_setup_failure(item['result'])
            assert 'refusing symlink runtime-generations' in item['result']['stdout'] + item['result']['stderr']
            after_tc = snapshot(escaped['tc'])
            assert after_tc['kind'] == 'dir'
            for k, v in before_tc['entries'].items():
                assert after_tc['entries'].get(k) == v, f'prefix entry {k} mutated through symlinked generation parent'
            extra_entries = {k: v for k, v in after_tc['entries'].items() if k not in before_tc['entries']}
            allowed_extras = {
                '.setup-runtime.lock': {'kind': 'file', 'sha256': hashlib.sha256(b'').hexdigest()},
                'tailwind-4.3.5': {'kind': 'dir', 'entries': {}},
            }
            for k, v in extra_entries.items():
                assert allowed_extras.get(k) == v, f'unexpected prefix entry {k}={v} created through symlinked generation parent'
            assert snapshot(outside) == before_outside, 'outside generation data modified or deleted'
            item['ok'] = True
            save()
        safety.admit(safety.resources(out), baseline)
        if not args.prepare_only:
            summary['ok'] = len(summary['cases']) == 14 and all(row['ok'] for row in summary['cases'])
            assert summary['ok']
        save()
        print(json.dumps({'summary': str(summary_path), 'ok': summary['ok'], 'cli_executed': summary['cli_executed']}))
        return 0
    except BaseException as error:
        summary['error'] = str(error)
        save()
        raise


if __name__ == '__main__':
    raise SystemExit(main())
