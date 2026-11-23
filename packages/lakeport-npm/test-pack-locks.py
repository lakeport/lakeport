#!/usr/bin/env python3
"""Exercise npm pack-helper lock ordering and scratch refusal without compiling."""
import fcntl
import os
from pathlib import Path
import select
import shutil
import signal
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).with_name('pack-linux.sh')


class PackLocksTest(unittest.TestCase):
    def setUp(self):
        base = Path(os.environ.get('LAKEPORT_TEST_SCRATCH', str(Path.home() / '.cache/lakeport/tasks'))).resolve()
        if base == Path('/dev/shm') or Path('/dev/shm') in base.parents:
            raise RuntimeError('test scratch must be disk-backed')
        base.mkdir(parents=True, exist_ok=True)
        self.tmp = tempfile.TemporaryDirectory(prefix='npm-pack-lock-test-', dir=base)
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)
        self.repo = self.work / 'repo with spaces'
        self.script = self.repo / 'packages/lakeport-npm/pack-linux.sh'
        self.script.parent.mkdir(parents=True)
        shutil.copy2(SCRIPT, self.script)
        cli = self.repo / 'packages/lakeport-cli/bin/lakeport'
        cli.parent.mkdir(parents=True)
        cli.write_text('not executed by this fixture\n')
        self.marker = self.work / 'compiler-reached'
        self.tc = self.work / 'toolchain'
        (self.tc / 'bin').mkdir(parents=True)
        lean = self.tc / 'bin/lean'
        lean.write_text('#!/bin/sh\nprintf reached > "$PACK_TEST_COMPILER_MARKER"\nexit 23\n')
        lean.chmod(0o755)
        shim = self.work / 'shims'
        shim.mkdir()
        flock = shim / 'flock'
        actual_flock = shutil.which('flock')
        if not actual_flock:
            self.skipTest('Linux flock required')
        flock.write_text('#!/bin/bash\nprintf "LOCK:%s\\n" "$1"\nexec "' + actual_flock + '" "$@"\n')
        flock.chmod(0o755)
        self.cache = self.work / 'cache'
        self.locks = self.cache / 'lakeport/locks'
        self.locks.mkdir(parents=True)
        self.env = {**os.environ, 'PATH': str(shim) + ':/usr/bin:/bin',
                    'XDG_CACHE_HOME': str(self.cache), 'LAKEPORT_LEAN_TC': str(self.tc),
                    'PACK_TEST_COMPILER_MARKER': str(self.marker)}

    def next_line(self, proc):
        ready, _, _ = select.select([proc.stdout], [], [], 5)
        self.assertTrue(ready, 'helper did not reach lock attempt within bounded timeout')
        return proc.stdout.readline().strip()

    def assert_lock_protocol(self):
        with (self.locks / 'pure-compile.lock').open('w') as pure, \
                (self.locks / 'lean-build.lock').open('w') as build:
            fcntl.flock(pure, fcntl.LOCK_EX)
            fcntl.flock(build, fcntl.LOCK_EX)
            proc = subprocess.Popen(['bash', str(self.script), str(self.work / 'out')],
                                    env=self.env, text=True, stdout=subprocess.PIPE,
                                    stderr=subprocess.PIPE, start_new_session=True)
            try:
                self.assertEqual(self.next_line(proc), 'LOCK:' + str(self.locks / 'pure-compile.lock'))
                self.assertFalse(self.marker.exists(), 'compiler ran while pure lock was held')
                fcntl.flock(pure, fcntl.LOCK_UN)
                self.assertEqual(self.next_line(proc), 'LOCK:' + str(self.locks / 'lean-build.lock'))
                self.assertFalse(self.marker.exists(), 'compiler ran while build lock was held')
                fcntl.flock(build, fcntl.LOCK_UN)
                _, err = proc.communicate(timeout=5)
                self.assertEqual(proc.returncode, 23, err)
                self.assertTrue(self.marker.exists(), 'productive control never reached compiler shim')
            finally:
                fcntl.flock(pure, fcntl.LOCK_UN)
                fcntl.flock(build, fcntl.LOCK_UN)
                try:
                    os.killpg(proc.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                proc.communicate(timeout=5)

    def test_shared_pair_blocks_compilation_in_order(self):
        self.assert_lock_protocol()

    def test_legacy_lock_mutant_is_rejected(self):
        text = self.script.read_text()
        text = text.replace('flock "$LOCK_DIR/pure-compile.lock" \\\n  flock "$LOCK_DIR/lean-build.lock" \\\n', 'flock "$LOCK_DIR/lakeport-lean-build.lock" \\\n')
        self.script.write_text(text)
        with self.assertRaises(AssertionError):
            self.assert_lock_protocol()

    def test_symlinked_shm_output_is_refused_before_output(self):
        alias = self.work / 'shm-alias'
        alias.symlink_to('/dev/shm', target_is_directory=True)
        proc = subprocess.run(['bash', str(self.script), str(alias / 'never-created')],
                              env=self.env, text=True, capture_output=True, timeout=5)
        self.assertEqual(proc.returncode, 2, proc.stderr)
        self.assertIn('refusing /dev/shm output', proc.stderr)
        self.assertFalse((self.repo / 'packages/lakeport-npm/cli-linux-x64').exists())
        self.assertFalse(self.marker.exists())

    def test_symlinked_shm_cache_is_refused_before_compiler(self):
        alias = self.work / 'cache-alias'
        alias.symlink_to('/dev/shm', target_is_directory=True)
        proc = subprocess.run(['bash', str(self.script), str(self.work / 'out')],
                              env={**self.env, 'XDG_CACHE_HOME': str(alias)},
                              text=True, capture_output=True, timeout=5)
        self.assertEqual(proc.returncode, 2, proc.stderr)
        self.assertIn('refusing /dev/shm cache', proc.stderr)
        self.assertFalse(self.marker.exists())


if __name__ == '__main__':
    unittest.main()
