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

    def test_detached_descendant_rss_is_bounded_and_terminated(self):
        # Small allocation only; a new session previously escaped group RSS.
        code = ("import subprocess,sys,time; "
                "p=subprocess.Popen([sys.executable,'-c',"
                "'import os,time; x=bytearray(32*1024*1024); print(os.getpid(),flush=True); time.sleep(20)'],"
                "start_new_session=True); time.sleep(20)")
        result = self.run_child(code, rss_limit_mb=24)
        self.assertFalse(result["ok"])
        self.assertIn("rss_limit_24MB_exceeded", result["killed_reason"])
        self.assertGreaterEqual(result["observed_owned_processes"], 2)
        for line in result["stdout"].splitlines():
            if line.isdigit():
                stat = Path('/proc') / line / 'stat'
                if stat.exists():
                    self.assertEqual(stat.read_text().rsplit(')', 1)[1].split()[0], 'Z')

    def test_detached_descendant_walltime_is_bounded(self):
        code = ("import subprocess,sys,time; "
                "p=subprocess.Popen([sys.executable,'-c',"
                "'import os,time; print(os.getpid(),flush=True); time.sleep(20)'],"
                "start_new_session=True); time.sleep(20)")
        result = self.run_child(code)
        self.assertEqual(result["killed_reason"], "walltime_timeout_2s")
        self.assertGreaterEqual(result["observed_owned_processes"], 2)
        for line in result["stdout"].splitlines():
            if line.isdigit():
                stat = Path('/proc') / line / 'stat'
                if stat.exists():
                    self.assertEqual(stat.read_text().rsplit(')', 1)[1].split()[0], 'Z')

    def test_owned_rss_read_cannot_silently_be_zero_on_permission_failure(self):
        with patch('builtins.open', side_effect=PermissionError('controlled')):
            with self.assertRaises(PermissionError):
                audit._read_proc_rss_mb(os.getpid(), strict=True)
            self.assertEqual(audit._read_proc_rss_mb(os.getpid()), 0)

    def test_missing_vmrss_uses_explicit_kernel_stat_pages(self):
        fields = ['R'] + ['0'] * 21
        fields[21] = '256'
        stat = '123 (controlled) ' + ' '.join(fields)
        from io import StringIO
        with patch('builtins.open', return_value=StringIO('Name: controlled\n')), \
             patch.object(Path, 'read_text', return_value=stat):
            self.assertEqual(audit._read_proc_rss_mb(123, strict=True),
                             256 * os.sysconf('SC_PAGE_SIZE') / 1024**2)

    def test_rapid_detached_lifecycle_is_observed_without_false_refusal(self):
        code = ("import subprocess; "
                "[(lambda ps: [p.wait() for p in ps])"
                "([subprocess.Popen(['/bin/sleep','0.03'],start_new_session=True) for _ in range(8)])"
                " for _ in range(10)]")
        result = self.run_child(code)
        self.assertTrue(result['ok'], result)

    def test_unreadable_owned_rss_fails_closed(self):
        with patch.object(audit.OwnedProcessTree, 'rss_mb', side_effect=OSError('controlled')):
            result = self.run_child()
        self.assertFalse(result['ok'])
        self.assertEqual(result['killed_reason'], 'owned_process_observation_failed')

    def test_root_exit_cannot_leave_observed_detached_child(self):
        code = ("import subprocess,sys,time; "
                "p=subprocess.Popen([sys.executable,'-c',"
                "'import os,time; print(os.getpid(),flush=True); time.sleep(20)'],"
                "start_new_session=True); time.sleep(0.5)")
        result = self.run_child(code)
        self.assertEqual(result['killed_reason'], 'owned_descendants_outlived_root')
        for line in result['stdout'].splitlines():
            if line.isdigit():
                stat = Path('/proc') / line / 'stat'
                if stat.exists():
                    self.assertEqual(stat.read_text().rsplit(')', 1)[1].split()[0], 'Z')

    def test_unexpected_observation_exception_reaps_owned_root(self):
        original = audit.subprocess.Popen
        children = []
        def spawn(*args, **kwargs):
            child = original(*args, **kwargs)
            children.append(child)
            return child
        with patch.object(audit.subprocess, 'Popen', side_effect=spawn), \
             patch.object(audit, '_read_pgid_rss_mb', side_effect=ValueError('controlled')):
            with self.assertRaises(ValueError):
                self.run_child()
        self.assertEqual(len(children), 1)
        self.assertIsNotNone(children[0].poll())

    def test_pidfd_error_for_demonstrably_exited_process_is_ignored(self):
        tree = audit.OwnedProcessTree(100)
        tree.identities = {100: 7}
        rows = {100: (1, 7, 'S')}
        with patch.object(tree, 'snapshot', side_effect=[rows, {}]), \
             patch.object(audit.os, 'pidfd_open', side_effect=OSError(22, 'controlled')):
            tree.signal_all(audit.signal.SIGKILL)

    def test_live_pidfd_error_is_diagnostic_and_other_children_are_terminated(self):
        tree = audit.OwnedProcessTree(100)
        tree.identities = {100: 7, 101: 8}
        rows = {100: (1, 7, 'S'), 101: (100, 8, 'S')}
        with patch.object(tree, 'snapshot', return_value=rows), \
             patch.object(audit.os, 'pidfd_open', side_effect=[OSError(22, 'controlled'), 999]), \
             patch.object(audit.signal, 'pidfd_send_signal') as sent, \
             patch.object(audit.os, 'close'):
            with self.assertRaisesRegex(OSError, '101.*errno.*22'):
                tree.signal_all(audit.signal.SIGKILL)
        sent.assert_called_once_with(999, audit.signal.SIGKILL)

    def test_reused_pid_is_never_signaled(self):
        tree = audit.OwnedProcessTree(100)
        tree.identities = {100: 7, 101: 8}
        rows = {100: (1, 70, 'S'), 101: (100, 80, 'S')}
        with patch.object(tree, 'snapshot', return_value=rows), \
             patch.object(audit.os, 'pidfd_open') as opened:
            tree.signal_all(audit.signal.SIGKILL)
        opened.assert_not_called()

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
