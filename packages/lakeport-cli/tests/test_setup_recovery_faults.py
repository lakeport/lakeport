import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import setup_recovery_faults as faults


class RecoveryFaultFixtureTests(unittest.TestCase):
    def restore_fixture(self, case):
        tc = case['tc']
        (tc / 'runtime').unlink()
        if case['runtime_kind'] == 'symlink':
            (tc / 'runtime').symlink_to('runtime-generations/gen-previous')
        elif case['runtime_kind'] == 'dir':
            case['prior'].rename(tc / 'runtime')
        (tc / 'repo').unlink()
        if case['repo_kind'] == 'symlink':
            (tc / 'repo').symlink_to('runtime/sdk')
        if case['config_existed']:
            (tc / 'toolchain.json').write_bytes(faults.OLD_CONFIG)
        else:
            (tc / 'toolchain.json').unlink()
        (case['root'] / 'rm-observed.json').write_text(json.dumps(['-rf', str(case['new'])]))

    def test_oracles_cover_all_prior_presence_combinations(self):
        import itertools
        with tempfile.TemporaryDirectory() as td:
            for i, values in enumerate(itertools.product(('symlink', 'dir', 'none'), ('symlink', 'none'), (True, False))):
                with self.subTest(values=values):
                    case = faults.seed(Path(td) / str(i), *values)
                    self.restore_fixture(case)
                    failure = {'ok': False, 'rc': 1, 'stdout': 'failed to remove uncommitted generation', 'stderr': ''}
                    faults.verify_first_failure(case, failure)
                    if case['config_existed']:
                        case['backup'].unlink()
                        with self.assertRaisesRegex(AssertionError, 'saved config'):
                            faults.verify_first_failure(case, failure)
                    shutil.rmtree(case['new'])
                    case['journal'].unlink()
                    faults.verify_retry(case, {'ok': False, 'rc': 1, 'stdout': 'deliberately-missing.tar.gz', 'stderr': ''})
                    (case['tc'] / 'toolchain.json').write_bytes(b'corrupt')
                    with self.assertRaises(AssertionError):
                        faults.verify_retry(case, {'ok': False, 'rc': 1, 'stdout': 'deliberately-missing.tar.gz', 'stderr': ''})

    def test_shim_fails_only_the_exact_owned_generation_and_executes_real_rm_on_retry(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            target = root / 'gen'
            target.mkdir()
            (target / 'marker').write_text('preserve until successful retry')
            (root / 'fail-rm').touch()
            shim = root / 'rm-shim'
            shim.write_text(faults.RM_SHIM)
            shim.chmod(0o755)
            env = {'LP_SETUP_TEST_REMOVE_TARGET': str(target), 'LP_SETUP_TEST_CASE': str(root)}
            first = subprocess.run([str(shim), '-rf', str(target)], env=env, capture_output=True, timeout=5)
            self.assertEqual(first.returncode, 73)
            self.assertTrue(target.is_dir())
            # An unrelated invocation still runs the real rm and never matches the fault.
            other = root / 'unrelated.tmp'
            other.write_text('owned scratch')
            subprocess.run([str(shim), '-f', str(other)], env=env, check=True, timeout=5)
            self.assertFalse(other.exists())
            (root / 'fail-rm').unlink()
            subprocess.run([str(shim), '-rf', str(target)], env=env, check=True, timeout=5)
            self.assertFalse(target.exists())

    def test_snapshot_preserves_dangling_link_identity_without_traversal(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / 'link'
            p.symlink_to('absent-parent/destination')
            self.assertEqual(faults.snapshot(p), {'kind': 'symlink', 'target': 'absent-parent/destination'})
            p.unlink()
            p.symlink_to('/dev/shm')
            self.assertEqual(faults.snapshot(p)['target'], '/dev/shm')
            with self.assertRaises(ValueError):
                faults.disk_path(p / 'would-be-output')

    def test_crash_or_timeout_cannot_count_as_expected_refusal(self):
        for result in ({'rc': -9, 'ok': False}, {'rc': 1, 'ok': False, 'killed_reason': 'timeout'}, {'rc': 0, 'ok': True}):
            with self.subTest(result=result), self.assertRaises(AssertionError):
                faults.assert_setup_failure(result)

    def test_missing_execution_bindings_fail_before_output_creation(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / 'not-created'
            with patch.object(faults, 'TASKS', Path(td)), contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                faults.main(['--out-dir', str(p)])
            self.assertFalse(p.exists())


if __name__ == '__main__':
    unittest.main()
