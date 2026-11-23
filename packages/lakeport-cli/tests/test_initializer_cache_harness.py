"""No compilers: challenge rejection, trace comparison and safe runner entry."""
import argparse
import contextlib
import io
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import initializer_cache_fixtures as fixtures


class InitializerHarnessTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(
            dir='/home/ubuntu/.cache/lakeport/tasks', prefix='initializer-harness-test-')
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_missing_optimized_planner_refuses_before_outputs_or_compiler(self):
        out = self.root / 'must-not-exist'
        args = argparse.Namespace(awk_script=None, out_dir=str(out))
        with patch.object(fixtures, 'guarded_run') as run:
            with self.assertRaisesRegex(ValueError, '--awk-script'):
                fixtures.run_differential_wave(args)
            run.assert_not_called()
        self.assertFalse(out.exists())

    def test_equal_exit_does_not_hide_stdout_stderr_or_order_change(self):
        reference = subprocess.CompletedProcess([], 0, 'first\nsecond\n', '')
        for optimized in [subprocess.CompletedProcess([], 0, 'second\nfirst\n', ''),
                          subprocess.CompletedProcess([], 0, reference.stdout, 'lost-effect'),
                          subprocess.CompletedProcess([], 1, reference.stdout, '')]:
            self.assertFalse(fixtures.trace_matches(reference, optimized))
        self.assertTrue(fixtures.trace_matches(reference, reference))
        for status in [1, -11]:
            failed = subprocess.CompletedProcess([], status, '', '')
            self.assertFalse(fixtures.trace_matches(failed, failed))

    def test_all_corpus_categories_reject_trace_drift_with_equal_exits(self):
        # Exercise the real corpus loop, with recording tool doubles; no C runs.
        awk = self.root / 'planner.awk'
        awk.write_text('fixture')
        args = argparse.Namespace(out_dir=str(self.root), awk_script=str(awk),
                                  cc='recording-cc', ar='recording-ar', nm='recording-nm')

        def recorded(cmd, **kwargs):
            parts = [str(x) for x in cmd]
            if '-o' in parts:
                Path(parts[parts.index('-o') + 1]).write_text('tool-double')
            if parts[0] == 'recording-ar':
                Path(parts[2]).write_text('archive-double')
            stdout = 'changed-trace' if Path(parts[0]).name == 'pruned' else 'reference-trace'
            return subprocess.CompletedProcess(cmd, 0, stdout, '')

        with patch.object(fixtures, 'guarded_run', side_effect=recorded), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(fixtures._run_differential_locked(args), 1)
        import json
        receipt = json.loads((self.root / 'differential-wave-receipt.json').read_text())
        self.assertFalse(receipt['ok'])
        self.assertEqual(len(receipt['results']), 7)
        self.assertTrue(all(not item['trace_matches'] for item in receipt['results']))
        self.assertIn('documented_soundness_boundary', {r['category'] for r in receipt['results']})

    def test_compiler_helper_cannot_run_without_guarded_entry(self):
        with self.assertRaisesRegex(RuntimeError, 'guarded differential'):
            fixtures.guarded_run(['must-not-execute'])

    def test_nested_output_alias_cannot_escape_owned_task(self):
        alias = self.root / 'diff-build'
        alias.symlink_to('/dev/shm')
        with self.assertRaises(ValueError):
            fixtures.owned_output_path(self.root, alias / 'must-not-exist')
        alias.unlink()
        other = self.root / 'outside'
        other.mkdir()
        owned = self.root / 'owned'
        owned.mkdir()
        (owned / 'diff-build').symlink_to(other)
        with self.assertRaisesRegex(ValueError, 'escapes owned'):
            fixtures.owned_output_path(owned, owned / 'diff-build' / 'case')

    def test_full_wave_requires_bound_inputs_and_never_applies_source_patch(self):
        script = Path(__file__).with_name('run_initializer_cache_wave.sh')
        out = self.root / 'must-not-exist'
        for extra in [[], ['--apply-patch']]:
            result = subprocess.run(['bash', str(script), '--mode', 'full-wave',
                                     '--task-dir', str(out), *extra],
                                    capture_output=True, text=True, timeout=5)
            self.assertEqual(result.returncode, 2)
            self.assertIn('UNRUN', result.stderr)
            self.assertFalse(out.exists())

    def test_symlink_shared_memory_refuses_before_target_creation(self):
        script = Path(__file__).with_name('run_initializer_cache_wave.sh')
        link = self.root / 'alias'
        link.symlink_to('/dev/shm')
        out = link / ('lakeport-should-not-exist-' + self.root.name)
        result = subprocess.run(['bash', str(script), '--task-dir', str(out)],
                                capture_output=True, text=True, timeout=5)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(out.exists())


if __name__ == '__main__':
    unittest.main()
