"""Exercise watchdog termination with small owned children, never large allocations."""
import os
from pathlib import Path
import resource
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit


class ProcessLimitTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.env = dict(os.environ, TMPDIR=str(self.root / "tmp"))

    def tearDown(self):
        self.temp.cleanup()

    def run_child(self, code="import time; time.sleep(5)", **kwargs):
        return audit.run_bounded([sys.executable, "-c", code], self.env, 2,
                                 cwd=self.root, **kwargs)

    def test_omitted_limit_kills_at_three_gib(self):
        # Synthetic RSS sampling exercises real process-group termination without
        # allocating gigabytes. The old 4096 default would instead reach timeout.
        with patch.object(audit, "_read_pgid_rss_mb", return_value=3500):
            result = self.run_child()
        self.assertFalse(result["ok"])
        self.assertEqual(result["rss_limit_mb"], 3072)
        self.assertEqual(result["killed_reason"], "rss_limit_3072MB_exceeded_3500MB")

    def test_invalid_limits_refused_before_child_or_output_creation(self):
        for limit in (0, -1, float("nan"), float("inf"), 3072.01, 4096):
            with self.subTest(limit=limit), patch.object(audit.subprocess, "Popen") as spawn:
                with self.assertRaises(ValueError):
                    self.run_child(rss_limit_mb=limit)
                spawn.assert_not_called()
                self.assertFalse((self.root / "tmp").exists())

    def test_recorded_peak_cannot_pass_when_sampling_misses_it(self):
        original_wait = audit.os.wait4

        def recorded_peak(pid, options):
            found, status, usage = original_wait(pid, options)
            if found:
                usage = SimpleNamespace(ru_maxrss=3500 * 1024)
            return found, status, usage

        with patch.object(audit.os, "wait4", side_effect=recorded_peak), \
             patch.object(audit, "_read_pgid_rss_mb", return_value=0):
            result = self.run_child("print('completed')")
        self.assertEqual(result["rc"], 0)
        self.assertFalse(result["ok"])
        self.assertTrue(result["budget_refused"])
        self.assertEqual(result["killed_reason"], "post_exit_rss_limit_3072MB_exceeded_3500MB")

    def test_late_resource_refusal_or_read_failure_cannot_pass(self):
        original_wait = audit.os.wait4
        for raises in (False, True):
            finished = False

            def reap(pid, options):
                nonlocal finished
                result = original_wait(pid, options)
                if result[0]:
                    finished = True
                return result

            def guard():
                if finished and raises:
                    raise OSError("controlled post-exit resource read failure")
                return not finished

            with self.subTest(raises=raises), patch.object(audit.os, "wait4", side_effect=reap):
                result = self.run_child("print('completed')", resource_guard=guard)
                self.assertEqual(result["rc"], 0)
                self.assertFalse(result["ok"])
                self.assertTrue(result["resource_guard_checked_after_exit"])
                self.assertEqual(result["killed_reason"],
                                 "post_exit_resource_guard_error_OSError" if raises
                                 else "post_exit_resource_guard_refused")

    def test_guard_refusal_before_launch(self):
        with patch.object(audit.subprocess, "Popen") as spawn:
            with self.assertRaises(audit.ResourceGuardHalt):
                self.run_child(resource_guard=lambda: False)
            spawn.assert_not_called()
            self.assertFalse((self.root / "tmp").exists())

    def test_guard_refusal_and_failure_terminate_running_child(self):
        for raises in (False, True):
            calls = 0

            def guard():
                nonlocal calls
                calls += 1
                if calls == 1:
                    return True
                if raises:
                    raise OSError("controlled resource read failure")
                return False

            with self.subTest(raises=raises):
                result = self.run_child(resource_guard=guard)
                self.assertFalse(result["ok"])
                self.assertEqual(result["killed_reason"],
                                 "resource_guard_error_OSError" if raises else "resource_guard_refused")

    def test_runtime_preserves_inherited_stack_and_spools_both_streams(self):
        original = resource.getrlimit(resource.RLIMIT_STACK)
        soft = 4 * 1024 * 1024
        if original[1] != resource.RLIM_INFINITY and original[1] < soft:
            self.skipTest("hard stack limit below test fixture")
        try:
            resource.setrlimit(resource.RLIMIT_STACK, (soft, original[1]))
            result = self.run_child(
                "import resource,sys; print(resource.getrlimit(resource.RLIMIT_STACK)[0]); "
                "sys.stderr.write('x' * 100000)", preserve_stack_limit=True)
        finally:
            resource.setrlimit(resource.RLIMIT_STACK, original)
        self.assertTrue(result["ok"], result)
        self.assertEqual(int(result["stdout"].strip()), soft)
        self.assertEqual(len(result["stderr"]), 100000)
        self.assertTrue(result["preserve_stack_limit"])


if __name__ == "__main__":
    unittest.main()
