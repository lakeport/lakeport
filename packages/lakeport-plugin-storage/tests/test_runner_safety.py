#!/usr/bin/env python3
"""Negative admission fixtures; no compiler, database, browser or shared lock use."""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from runner_safety import GIB, admit, disk_path, resources

HERE = Path(__file__).resolve().parent


class AdmissionTests(unittest.TestCase):
    def test_finite_ancestor_under_unlimited_leaf_and_root(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            proc = root / 'proc'
            (proc / 'self').mkdir(parents=True)
            (proc / 'meminfo').write_text(f'MemAvailable: {48 * 1024 * 1024} kB\n')
            (proc / 'self/cgroup').write_text('0::/agents/leaf\n')
            cg = root / 'cgroup'
            for rel, limit, used in [('', 'max', 0), ('agents', str(56 * GIB), 41 * GIB),
                                     ('agents/leaf', 'max', GIB)]:
                directory = cg / rel
                directory.mkdir(parents=True, exist_ok=True)
                (directory / 'memory.max').write_text(limit)
                (directory / 'memory.current').write_text(str(used))
                (directory / 'memory.events').write_text('oom_kill 11\n')
            result = resources(root, proc, cg)
            self.assertEqual(result['cgroup_headroom_bytes'], 15 * GIB)
            result['disk_free_bytes'] = 20 * GIB
            with self.assertRaisesRegex(ValueError, 'ancestor cgroup'):
                admit(result)
            (cg / 'agents/memory.current').write_text(str(35 * GIB))
            result = resources(root, proc, cg)
            result['disk_free_bytes'] = 20 * GIB
            admit(result)
            (cg / 'memory.max').unlink()
            self.assertEqual(resources(root, proc, cg)['cgroup_headroom_bytes'], 21 * GIB)
            baseline = json.loads(json.dumps(result))
            result['oom_kill_by_cgroup'][str(cg / 'agents')] += 1
            with self.assertRaisesRegex(ValueError, 'oom_kill increased'):
                admit(result, baseline)
            (cg / 'agents/memory.current').unlink()
            with self.assertRaises(OSError):
                resources(root, proc, cg)

    def test_host_disk_thresholds_do_not_round_up(self):
        good = {'mem_available_bytes': 16 * GIB, 'cgroup_headroom_bytes': 16 * GIB,
                'disk_free_bytes': 10 * GIB, 'oom_kill_by_cgroup': {}}
        admit(good)
        for field in ['mem_available_bytes', 'cgroup_headroom_bytes', 'disk_free_bytes']:
            with self.subTest(field=field), self.assertRaises(ValueError):
                admit({**good, field: good[field] - 1})

    def test_shm_and_dangling_symlink_refused_before_mutation(self):
        with tempfile.TemporaryDirectory() as name:
            path = Path(name) / 'link'
            path.symlink_to('/dev/shm/storage-runner-fixture-absent')
            target = path / 'new-cache'
            with self.assertRaisesRegex(ValueError, '/dev/shm'):
                disk_path(target)
            run = subprocess.run(['bash', str(HERE / 'run_all.sh'), 'resources'],
                                 env={**os.environ, 'LAKEPORT_STORAGE_TEST_CACHE': str(target)},
                                 capture_output=True, text=True)
            self.assertEqual(run.returncode, 75, run.stderr)
            self.assertFalse(target.exists())

    def test_lock_identity_override_refused(self):
        run = subprocess.run(['bash', str(HERE / 'run_all.sh'), 'resources'],
                             env={**os.environ, 'LAKEPORT_LOCK_DIR': '/tmp/alternate-locks'},
                             capture_output=True, text=True)
        self.assertEqual(run.returncode, 75, run.stderr)
        self.assertIn('lock identity', run.stderr)

    def test_each_busy_lock_refuses_without_executing_payload(self):
        script = (HERE / 'run_all.sh').read_text()
        function = script[script.index('with_compile_locks() ('):script.index('\nfind_lean_bin()')]
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            for lock in ['pure-compile.lock', 'lean-build.lock']:
                marker = root / 'executed'
                with (root / lock).open('w') as held:
                    fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    run = subprocess.run(['bash', '-euc', function + '\nLOCK_DIR="$1"\n'
                                          'check_resources() { :; }\n'
                                          'with_compile_locks touch "$2"', '_', name, str(marker)],
                                         env={**os.environ, 'LAKEPORT_COMPILE_LOCK_WAIT_SEC': '0'},
                                         timeout=5, capture_output=True, text=True)
                    self.assertEqual(run.returncode, 75, run.stderr)
                    self.assertIn('blocked: compile lock timeout', run.stderr)
                    self.assertFalse(marker.exists())
            run = subprocess.run(['bash', '-euc', function + '\nLOCK_DIR="$1"\n'
                                  'check_resources() { :; }\n'
                                  'with_compile_locks bash -c "exit 42"', '_', name],
                                 timeout=5, capture_output=True, text=True)
            self.assertEqual(run.returncode, 42, run.stderr)
            for lock in ['pure-compile.lock', 'lean-build.lock']:
                with (root / lock).open('w') as released:
                    fcntl.flock(released, fcntl.LOCK_EX | fcntl.LOCK_NB)


if __name__ == '__main__':
    unittest.main()
