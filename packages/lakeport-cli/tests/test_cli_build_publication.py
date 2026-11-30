"""Execute production locking/finalization with synthetic artifacts, never compilers.

All locks and processes belong to a fresh disk task fixture. This does not acquire
the real compile locks, run build.sh's compilation body, or verify native macOS.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import select
import signal
import subprocess
import tempfile
import unittest

BUILD = Path(__file__).resolve().parents[1] / 'build.sh'


class CliBuildPublicationTests(unittest.TestCase):
    def fixture(self, root):
        source = BUILD.read_text()
        finalizer = source[source.index('finalize_build() {'):source.index('\nBUILD_START_EPOCH=')]
        locks = source[source.index('BUILD_START_EPOCH='):]
        cli, build = root / 'cli', root / 'build'
        for path in [cli / 'src/LakeportCli', cli / 'c', cli / 'bin',
                     build / 'olean/LakeportCli', build / 'obj', build / 'c', root / 'tmp', root / 'locks']:
            path.mkdir(parents=True, exist_ok=True)
        for path in [cli / 'src/LakeportCli/Setup.lean', cli / 'c/cli_ffi.c',
                     build / 'olean/LakeportCli/Setup.olean', build / 'c/Setup.c',
                     build / 'obj/Setup.o', build / 'obj/cli_ffi.o']:
            path.write_text('synthetic artifact: ' + path.name)
        driver = root / 'driver.sh'
        driver.write_text('''set -euo pipefail
exec 3<&0
CLI_DIR="$FIXTURE/cli"
REPO_ROOT="$FIXTURE"
BUILD_DIR="$FIXTURE/build"
LOCK_DIR="$FIXTURE/locks"
TC="$FIXTURE/no-real-toolchain"
HOST_OS=Linux
CC_BIN=/usr/bin/false
MODULES=(Setup)
run_build() {
  printf 'synthetic-build\\n' >> "$FIXTURE/build-calls"
  printf 'synthetic-generation\\n' > "$CLI_DIR/bin/lakeport.new"
  if [[ "${FAIL_MANIFEST:-0}" == 1 ]]; then
    command rm "$BUILD_DIR/obj/Setup.o"
  fi
}
sha256_file() { sha256sum "$1" | awk '{print $1}'; }
publication_barrier() {
  printf 'BARRIER_READY\\n'
  local response
  IFS= read -r response <&3
  [[ "$response" == release ]]
}
strip() { :; }
mv() {
  if [[ "$PAUSE_PHASE" == publish ]]; then publication_barrier; fi
  command mv "$@"
}
python3() {
  if [[ "$PAUSE_PHASE" == manifest && "${1:-}" == - && "${2:-}" == "$BUILD_DIR" ]]; then
    publication_barrier
  fi
  command python3 "$@"
}
rm() {
  if [[ "$PAUSE_PHASE" == cleanup ]]; then publication_barrier; fi
  command rm "$@"
}
if [[ "$NO_FLOCK" == 1 ]]; then
  command() {
    if [[ "${1:-}" == -v && "${2:-}" == flock ]]; then return 1; fi
    builtin command "$@"
  }
fi
export -f publication_barrier strip mv python3 rm
''' + finalizer + locks)
        return driver

    def environment(self, root, phase, no_flock=False, keep=True):
        return {'PATH': '/usr/local/bin:/usr/bin:/bin', 'HOME': str(root), 'LC_ALL': 'C',
                'TMPDIR': str(root / 'tmp'), 'FIXTURE': str(root), 'PAUSE_PHASE': phase,
                'NO_FLOCK': '1' if no_flock else '0', 'KEEP_BUILD_DIR': '1' if keep else '0'}

    def cleanup_child(self, proc):
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait(timeout=5)
        for stream in [proc.stdin, proc.stdout, proc.stderr]:
            if stream:
                stream.close()

    def check_blocked_publication(self, root, phase, no_flock=False, keep=True):
        driver = self.fixture(root)
        env = self.environment(root, phase, no_flock, keep)
        proc = subprocess.Popen(['bash', str(driver)], env=env, stdin=subprocess.PIPE,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                text=True, start_new_session=True)
        self.addCleanup(self.cleanup_child, proc)
        self.assertTrue(select.select([proc.stdout], [], [], 5)[0], 'publication barrier timed out')
        self.assertEqual(proc.stdout.readline(), 'BARRIER_READY\n')
        # The owner is live at the publication barrier. A second production lock
        # sequence with bounded wait 0 must time out with exit 75 before calling the synthetic build body.
        contender_env = {**env, 'LAKEPORT_COMPILE_LOCK_WAIT_SEC': '0'}
        contender = subprocess.run(['bash', str(driver)], env=contender_env, input='',
                                   capture_output=True, text=True, timeout=5)
        self.assertEqual(contender.returncode, 75, contender.stderr)
        self.assertIn('blocked: compile lock timeout', contender.stderr)
        self.assertEqual((root / 'build-calls').read_text().splitlines(), ['synthetic-build'])
        stdout, stderr = proc.communicate('release\n', timeout=5)
        self.assertEqual(proc.returncode, 0, stderr)
        self.assertFalse((root / 'locks/pure-compile.lockdir').exists())
        self.assertFalse((root / 'locks/lean-build.lockdir').exists())
        payload = (root / 'cli/bin/lakeport').read_bytes()
        self.assertEqual(payload, b'synthetic-generation\n')
        if keep:
            manifest = json.loads((root / 'build/build-objects-receipt.json').read_text())
            self.assertEqual(manifest['cli_sha256'], hashlib.sha256(payload).hexdigest())
            self.assertEqual(set(manifest['modules']), {'Setup'})
            for key, path in [('source_sha256', root / 'cli/src/LakeportCli/Setup.lean'),
                              ('obj_sha256', root / 'build/obj/Setup.o')]:
                self.assertEqual(manifest['modules']['Setup'][key], hashlib.sha256(path.read_bytes()).hexdigest())
        else:
            self.assertFalse((root / 'build').exists())

    def test_binary_and_manifest_publication_hold_locks(self):
        with tempfile.TemporaryDirectory(prefix='cli-publication-', dir='/home/ubuntu/.cache/lakeport/tasks') as td:
            for no_flock in [False, True]:
                for phase in ['publish', 'manifest']:
                    with self.subTest(no_flock=no_flock, phase=phase):
                        self.check_blocked_publication(Path(td) / f'{no_flock}-{phase}', phase, no_flock)

    def test_cleanup_remains_inside_critical_section(self):
        with tempfile.TemporaryDirectory(prefix='cli-cleanup-lock-', dir='/home/ubuntu/.cache/lakeport/tasks') as td:
            for no_flock in [False, True]:
                with self.subTest(no_flock=no_flock):
                    self.check_blocked_publication(Path(td) / str(no_flock), 'cleanup', no_flock, keep=False)

    def test_manifest_failure_propagates_and_releases_lock(self):
        with tempfile.TemporaryDirectory(prefix='cli-manifest-fail-', dir='/home/ubuntu/.cache/lakeport/tasks') as td:
            for no_flock in [False, True]:
                root = Path(td) / str(no_flock)
                driver = self.fixture(root)
                env = {**self.environment(root, 'none', no_flock), 'FAIL_MANIFEST': '1'}
                proc = subprocess.run(['bash', str(driver)], env=env, capture_output=True, text=True, timeout=5)
                self.assertNotEqual(proc.returncode, 0)
                self.assertIn('FileNotFoundError', proc.stderr)
                self.assertFalse((root / 'build/build-objects-receipt.json').exists())
                # A further attempt reaches its build body, proving the failed
                # owner did not leave a held lock or owned portable sentinel.
                self.assertFalse((root / 'locks/pure-compile.lockdir').exists())
                self.assertFalse((root / 'locks/lean-build.lockdir').exists())
                retry = subprocess.run(['bash', str(driver)], env={**env, 'LAKEPORT_COMPILE_LOCK_WAIT_SEC': '0'},
                                       capture_output=True, text=True, timeout=5)
                self.assertNotEqual(retry.returncode, 75, retry.stderr)
                self.assertEqual(len((root / 'build-calls').read_text().splitlines()), 2)


if __name__ == '__main__':
    unittest.main()
