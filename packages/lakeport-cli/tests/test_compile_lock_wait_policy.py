#!/usr/bin/env python3
"""Comprehensive tests for the agreed compile-lock wait policy (items 1-12).

All tests use isolated temporary lock directories under the disk-backed task
directory (never `/dev/shm` and never the real `~/.cache/lakeport/locks`).
"""
from __future__ import annotations

import fcntl
import importlib.util
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unittest

REPO_ROOT = Path(__file__).resolve().parents[3]
BUILD_SH = REPO_ROOT / "packages/lakeport-cli/build.sh"
BUILD_PS1 = REPO_ROOT / "packages/lakeport-cli/build.ps1"
CLOSURE_PY = REPO_ROOT / "tools/build-runtime-closure.py"
CLI_BIN = Path(os.environ.get("LAKEPORT_CLI_BIN", str(REPO_ROOT / "packages/lakeport-cli/bin/lakeport")))
TASK_BASE = Path(os.environ.get("LAKEPORT_LOCK_TEST_DIR", "/home/ubuntu/.cache/lakeport/tasks/compile-lock-rollout-20261130/py-tests"))

DESKTOP_TEST_SCRIPTS = [
    REPO_ROOT / "packages/lakeport-desktop/linux/tests/run_password_accessibility_tests.sh",
    REPO_ROOT / "packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance.sh",
    REPO_ROOT / "packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_conformance_221.sh",
    REPO_ROOT / "packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_hmr_221.sh",
    REPO_ROOT / "packages/lakeport-plugin-storage/tests/run_all.sh",
]


def load_closure_module():
    spec = importlib.util.spec_from_file_location("build_runtime_closure", CLOSURE_PY)
    mod = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(mod)
    return mod


def make_build_sh_driver(root: Path, *, payload_sh: str = "printf 'ran\\n' >> \"$FIXTURE/ran\"\n") -> Path:
    source = BUILD_SH.read_text(encoding="utf-8")
    lock_tail = source[source.index("BUILD_START_EPOCH="):]
    (root / "locks").mkdir(parents=True, exist_ok=True)
    (root / "tmp").mkdir(parents=True, exist_ok=True)
    driver = root / "driver.sh"
    driver.write_text(
        "#!/usr/bin/env bash\n"
        "set -euo pipefail\n"
        "LOCK_DIR=\"$FIXTURE/locks\"\n"
        "CLI_DIR=\"$FIXTURE\"\n"
        "REPO_ROOT=\"$FIXTURE\"\n"
        "BUILD_DIR=\"$FIXTURE/build\"\n"
        "TC=\"$FIXTURE/tc\"\n"
        "HOST_OS=Linux\n"
        "CC_BIN=/usr/bin/false\n"
        "MODULES=(Setup)\n"
        "run_build() {\n"
        f"{payload_sh}"
        "}\n"
        "finalize_build() { :; }\n"
        + lock_tail,
        encoding="utf-8",
    )
    driver.chmod(0o755)
    return driver


def check_flock_free(lock_path: Path) -> bool:
    r = subprocess.run(["/usr/bin/flock", "-n", "-E", "75", str(lock_path), "-c", "true"],
                       capture_output=True, text=True)
    return r.returncode == 0


class BuildShWaitPolicyTests(unittest.TestCase):
    def setUp(self):
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        self.td = Path(tempfile.mkdtemp(prefix="buildsh-", dir=str(TASK_BASE)))
        self.addCleanup(shutil.rmtree, self.td, True)

    def _base_env(self, root: Path, **extra):
        env = {
            "PATH": "/usr/local/bin:/usr/bin:/bin",
            "HOME": str(root),
            "XDG_CACHE_HOME": str(root),
            "TMPDIR": str(root / "tmp"),
            "LC_ALL": "C",
            "FIXTURE": str(root),
        }
        env.update(extra)
        return env

    def test_starvation_flock_and_lockdir(self):
        for backend in ("flock", "lockdir"):
            with self.subTest(backend=backend):
                root = self.td / f"starve-{backend}"
                driver = make_build_sh_driver(root)
                stop_f = root / "stop"
                ready_f = root / "ready"
                locks = root / "locks"
                if backend == "flock":
                    holder_cmd = (
                        "L0=\"$1\"; L1=\"$2\"; STOP=\"$3\"; READY=\"$4\"; i=0; "
                        "while [ ! -f \"$STOP\" ] && [ \"$i\" -lt 80 ]; do "
                        "  ( exec 9>\"$L0\"; flock 9; exec 8>\"$L1\"; flock 8; touch \"$READY\"; sleep 0.05 ); "
                        "  i=$((i + 1)); if [ $((i % 3)) -eq 0 ]; then sleep 0.35; fi; "
                        "done"
                    )
                    args = ["/bin/sh", "-c", holder_cmd, "_",
                            str(locks / "pure-compile.lock"), str(locks / "lean-build.lock"),
                            str(stop_f), str(ready_f)]
                else:
                    holder_cmd = (
                        "LD0=\"$1\"; LD1=\"$2\"; STOP=\"$3\"; READY=\"$4\"; i=0; "
                        "ST=\"$(awk -F') ' '{split($2,a,\" \"); print a[20]}' /proc/$$/stat)\"; "
                        "while [ ! -f \"$STOP\" ] && [ \"$i\" -lt 80 ]; do "
                        "  if mkdir \"$LD0\" 2>/dev/null; then "
                        "    printf 'pid=%s\\nstart_time=%s\\ntoken=h0-%s\\ncmd=holder\\n' \"$$\" \"$ST\" \"$i\" > \"$LD0/.t\" && mv \"$LD0/.t\" \"$LD0/owner\"; "
                        "    if mkdir \"$LD1\" 2>/dev/null; then "
                        "      printf 'pid=%s\\nstart_time=%s\\ntoken=h1-%s\\ncmd=holder\\n' \"$$\" \"$ST\" \"$i\" > \"$LD1/.t\" && mv \"$LD1/.t\" \"$LD1/owner\"; "
                        "      touch \"$READY\"; sleep 0.05; rm -rf \"$LD1\"; "
                        "    fi; rm -rf \"$LD0\"; i=$((i + 1)); "
                        "    if [ $((i % 3)) -eq 0 ]; then sleep 0.45; fi; "
                        "  else sleep 0.05; fi; "
                        "done"
                    )
                    args = ["/bin/sh", "-c", holder_cmd, "_",
                            str(locks / "pure-compile.lockdir"), str(locks / "lean-build.lockdir"),
                            str(stop_f), str(ready_f)]
                holder = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                try:
                    for _ in range(40):
                        if ready_f.exists():
                            break
                        time.sleep(0.025)
                    res = subprocess.run(
                        ["bash", str(driver)],
                        env=self._base_env(
                            root,
                            LAKEPORT_COMPILE_LOCK_BACKEND=backend,
                            LAKEPORT_COMPILE_LOCK_WAIT_SEC="15",
                            LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC="0",
                        ),
                        capture_output=True,
                        text=True,
                        timeout=20,
                    )
                    self.assertEqual(res.returncode, 0, res.stderr)
                    self.assertTrue((root / "ran").exists())
                finally:
                    stop_f.write_text("stop\n")
                    holder.wait(timeout=5)

    def test_single_deadline_timeout_and_wait_reporting(self):
        root = self.td / "timeout-single-deadline"
        driver = make_build_sh_driver(root)
        l0 = root / "locks/pure-compile.lock"
        l1 = root / "locks/lean-build.lock"
        # Hold l0 for 0.7s and l1 for 5s; wait budget = 1s must cover BOTH locks together.
        h0 = subprocess.Popen(["/usr/bin/flock", "-n", str(l0), "/bin/sh", "-c", "echo READY; sleep 0.7"],
                              stdout=subprocess.PIPE, text=True)
        h1 = subprocess.Popen(["/usr/bin/flock", "-n", str(l1), "/bin/sh", "-c", "echo READY; read _"],
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        try:
            self.assertEqual(h0.stdout.readline().strip(), "READY")
            self.assertEqual(h1.stdout.readline().strip(), "READY")
            t0 = time.monotonic()
            res = subprocess.run(
                ["bash", str(driver)],
                env=self._base_env(root, LAKEPORT_COMPILE_LOCK_WAIT_SEC="1"),
                capture_output=True,
                text=True,
                timeout=10,
            )
            dt = time.monotonic() - t0
            self.assertEqual(res.returncode, 75, res.stderr)
            self.assertIn("blocked: compile lock timeout", res.stderr)
            self.assertLess(dt, 2.3, f"deadline doubled across both locks: {dt:.2f}s")
            self.assertTrue(check_flock_free(l0), "first lock retained after second lock timed out")
            self.assertFalse((root / "ran").exists())
        finally:
            if h1.stdin:
                h1.stdin.write("release\n")
                h1.stdin.flush()
                h1.stdin.close()
            for p in (h0, h1):
                if p.stdout:
                    p.stdout.close()
                p.wait(timeout=5)

        # Verify wait > threshold prints `waited Ns for compile locks (holder: ...)`
        h2 = subprocess.Popen(["/usr/bin/flock", "-n", str(l0), "/bin/sh", "-c", "echo READY; sleep 1.2"],
                              stdout=subprocess.PIPE, text=True)
        try:
            self.assertEqual(h2.stdout.readline().strip(), "READY")
            res2 = subprocess.run(
                ["bash", str(driver)],
                env=self._base_env(root, LAKEPORT_COMPILE_LOCK_WAIT_SEC="5", LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC="0"),
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(res2.returncode, 0, res2.stderr)
            self.assertRegex(res2.stderr, r"waited \d+s for compile locks \(holder: ")
        finally:
            if h2.stdout:
                h2.stdout.close()
            h2.wait(timeout=5)

    def test_stale_lockdir_reclaim_and_live_protection(self):
        root = self.td / "stale-lockdir"
        driver = make_build_sh_driver(root)
        ld0 = root / "locks/pure-compile.lockdir"
        ld1 = root / "locks/lean-build.lockdir"

        # Dead PID is reclaimed
        dead = subprocess.run(["/bin/sh", "-c", "echo $$"], capture_output=True, text=True, check=True)
        dead_pid = int(dead.stdout.strip())
        ld0.mkdir(parents=True)
        (ld0 / "owner").write_text(f"pid={dead_pid}\nstart_time=999999\ntoken=dead-tok\ncmd=dead\n")
        res = subprocess.run(
            ["bash", str(driver)],
            env=self._base_env(root, LAKEPORT_COMPILE_LOCK_BACKEND="lockdir", LAKEPORT_COMPILE_LOCK_WAIT_SEC="2"),
            capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertFalse(ld0.exists())
        self.assertFalse(ld1.exists())

        # Live PID with real start time is NEVER reclaimed
        my_pid = os.getpid()
        stat_txt = Path(f"/proc/{my_pid}/stat").read_text()
        my_start = stat_txt[stat_txt.rfind(")") + 2:].split()[19]
        ld0.mkdir(parents=True)
        (ld0 / "owner").write_text(f"pid={my_pid}\nstart_time={my_start}\ntoken=live-tok\ncmd=live\n")
        res_live = subprocess.run(
            ["bash", str(driver)],
            env=self._base_env(root, LAKEPORT_COMPILE_LOCK_BACKEND="lockdir", LAKEPORT_COMPILE_LOCK_WAIT_SEC="1"),
            capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(res_live.returncode, 75, res_live.stderr)
        self.assertIn("blocked: compile lock timeout", res_live.stderr)
        self.assertTrue((ld0 / "owner").exists(), "live owner lockdir was removed!")
        shutil.rmtree(ld0)

        # Missing owner file is unknown, NOT dead
        ld0.mkdir(parents=True)
        res_unk = subprocess.run(
            ["bash", str(driver)],
            env=self._base_env(root, LAKEPORT_COMPILE_LOCK_BACKEND="lockdir", LAKEPORT_COMPILE_LOCK_WAIT_SEC="1"),
            capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(res_unk.returncode, 75, res_unk.stderr)
        self.assertTrue(ld0.exists(), "lockdir with missing owner file was removed!")
        shutil.rmtree(ld0)

    def test_cancellation_mid_wait_releases_first_lock(self):
        root = self.td / "cancel-buildsh"
        driver = make_build_sh_driver(root)
        l0 = root / "locks/pure-compile.lock"
        l1 = root / "locks/lean-build.lock"
        h1 = subprocess.Popen(["/usr/bin/flock", "-n", str(l1), "/bin/sh", "-c", "echo READY; read _"],
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        try:
            self.assertEqual(h1.stdout.readline().strip(), "READY")
            waiter = subprocess.Popen(
                ["bash", str(driver)],
                env=self._base_env(root, LAKEPORT_COMPILE_LOCK_WAIT_SEC="60"),
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True,
            )
            try:
                for _ in range(40):
                    if not check_flock_free(l0):
                        break
                    time.sleep(0.025)
                self.assertFalse(check_flock_free(l0), "waiter never acquired lock0 before cancel")
                os.killpg(waiter.pid, signal.SIGTERM)
                waiter.wait(timeout=5)
                self.assertTrue(check_flock_free(l0), "first lock retained after SIGTERM cancellation")
            finally:
                if waiter.poll() is None:
                    os.killpg(waiter.pid, signal.SIGKILL)
                    waiter.wait(timeout=5)
                for s in (waiter.stdout, waiter.stderr):
                    if s:
                        s.close()
        finally:
            if h1.stdin:
                h1.stdin.write("release\n")
                h1.stdin.flush()
                h1.stdin.close()
            if h1.stdout:
                h1.stdout.close()
            h1.wait(timeout=5)


class RuntimeClosureAndScriptsTests(unittest.TestCase):
    def setUp(self):
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        self.td = Path(tempfile.mkdtemp(prefix="closure-", dir=str(TASK_BASE)))
        self.addCleanup(shutil.rmtree, self.td, True)

    def test_build_runtime_closure_single_deadline_and_yield_boundary(self):
        mod = load_closure_module()
        locks = (self.td / "locks/pure-compile.lock", self.td / "locks/lean-build.lock")
        locks[0].parent.mkdir(parents=True, exist_ok=True)

        # Single deadline timeout when lock1 is held
        with locks[1].open("w") as f1:
            fcntl.flock(f1, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaises(mod.CompileLockTimeout) as ctx:
                with mod.acquire_compile_locks_bounded(locks, wait_sec=0):
                    self.fail("entered critical section while lock1 held")
            self.assertIn("blocked: compile lock timeout", str(ctx.exception))
            self.assertTrue(check_flock_free(locks[0]), "lock0 retained after lock1 timeout")

        # Lockdir fallback stale reclaim + mutual exclusion
        ld0 = self.td / "locks/pure-compile.lockdir"
        dead = subprocess.run(["/bin/sh", "-c", "echo $$"], capture_output=True, text=True, check=True)
        ld0.mkdir(parents=True)
        (ld0 / "owner").write_text(f"pid={dead.stdout.strip()}\nstart_time=1\ntoken=stale1\ncmd=dead\n")
        entered = False
        with mod.acquire_compile_locks_bounded(locks, wait_sec=2, force_lockdir=True):
            entered = True
            self.assertTrue((ld0 / "owner").exists())
        self.assertTrue(entered)
        self.assertFalse(ld0.exists())

        # Yield strictly after every 10 independent module compiles, >= 1.0s unlocked
        sleeps = []
        for idx in range(1, 26):
            did = mod.maybe_yield_unlocked(idx, yield_every=10, yield_sec=1.0, sleep_fn=sleeps.append)
            self.assertEqual(did, idx in (10, 20))
        self.assertEqual(sleeps, [1.0, 1.0])
        # Never allows yielding < 1.0s even if smaller value passed
        sleeps2 = []
        mod.maybe_yield_unlocked(10, yield_every=10, yield_sec=0.1, sleep_fn=sleeps2.append)
        self.assertEqual(sleeps2, [1.0])

    def test_build_runtime_closure_lock_dir_override_and_refusals(self):
        mod = load_closure_module()
        private_xdg = self.td / "pipeline-private-xdg"
        shared_locks = self.td / "canonical-locks"
        shared_locks.mkdir(parents=True, exist_ok=True)

        # 1. LAKEPORT_LOCK_DIR overrides XDG_CACHE_HOME (including under LAKEPORT_HERMETIC=1),
        #    keeping exact file names/order and lockdir paths derived from it.
        env_override = {
            "XDG_CACHE_HOME": str(private_xdg),
            "LAKEPORT_LOCK_DIR": str(shared_locks),
            "LAKEPORT_HERMETIC": "1",
        }
        locks = mod.canonical_compile_locks(env_override)
        self.assertEqual(locks, (shared_locks / "pure-compile.lock", shared_locks / "lean-build.lock"))
        lockdirs = mod.canonical_compile_lockdirs(locks)
        self.assertEqual(lockdirs, (shared_locks / "pure-compile.lockdir", shared_locks / "lean-build.lockdir"))

        # Lockdir backend actually locks under LAKEPORT_LOCK_DIR, never XDG_CACHE_HOME
        with mod.acquire_compile_locks_bounded(locks, wait_sec=2, force_lockdir=True):
            self.assertTrue((shared_locks / "pure-compile.lockdir/owner").is_file())
            self.assertTrue((shared_locks / "lean-build.lockdir/owner").is_file())
            self.assertFalse((private_xdg / "lakeport/locks").exists())
        self.assertFalse((shared_locks / "pure-compile.lockdir").exists())

        # 2. Without LAKEPORT_LOCK_DIR, even under LAKEPORT_HERMETIC=1, uses XDG_CACHE_HOME — never /dev/shm + /tmp
        locks_herm = mod.canonical_compile_locks({"XDG_CACHE_HOME": str(private_xdg), "LAKEPORT_HERMETIC": "1"})
        self.assertEqual(locks_herm, (private_xdg / "lakeport/locks/pure-compile.lock", private_xdg / "lakeport/locks/lean-build.lock"))
        for lp in locks_herm:
            self.assertNotIn("/dev/shm", str(lp))
            self.assertNotIn("lakeport-pure-compile.lock", str(lp))
            self.assertNotIn("lakeport-lean-build.lock", str(lp))
        closure_src = CLOSURE_PY.read_text(encoding="utf-8")
        self.assertNotIn("lakeport-pure-compile.lock", closure_src)
        self.assertNotIn("lakeport-lean-build.lock", closure_src)

        # 3. Absolute paths only; refuse /dev/shm (lexical, subpath, live symlink, dangling symlink)
        with self.assertRaisesRegex(ValueError, "absolute"):
            mod.canonical_compile_locks({"LAKEPORT_LOCK_DIR": "relative/locks"})
        for bad in ("/dev/shm", "/dev/shm/locks"):
            with self.subTest(bad=bad), self.assertRaisesRegex(ValueError, "/dev/shm"):
                mod.canonical_compile_locks({"LAKEPORT_LOCK_DIR": bad})
            with self.subTest(bad_xdg=bad), self.assertRaisesRegex(ValueError, "/dev/shm"):
                mod.canonical_compile_locks({"XDG_CACHE_HOME": bad})
        shm_link = self.td / "shm-link"
        shm_link.symlink_to("/dev/shm")
        with self.assertRaisesRegex(ValueError, "/dev/shm"):
            mod.canonical_compile_locks({"LAKEPORT_LOCK_DIR": str(shm_link)})
        shm_dangling = self.td / "shm-dangling"
        shm_dangling.symlink_to("/dev/shm/nonexistent-lakeport-lockdir")
        with self.assertRaisesRegex(ValueError, "/dev/shm"):
            mod.canonical_compile_locks({"LAKEPORT_LOCK_DIR": str(shm_dangling)})

        # 4. Real builder subprocess timeout under LAKEPORT_LOCK_DIR + LAKEPORT_HERMETIC=1 exits 75 with blocked:
        tc_cfg = None
        for cand in [
            os.environ.get("LAKEPORT_TOOLCHAIN_CONFIG", ""),
            str(REPO_ROOT / ".lakeport/toolchain.json"),
        ]:
            if cand and Path(cand).is_file():
                tc_cfg = cand
                break
        if tc_cfg is None:
            r_git = subprocess.run(["git", "-C", str(REPO_ROOT), "rev-parse", "--git-common-dir"], capture_output=True, text=True)
            if r_git.returncode == 0 and r_git.stdout.strip():
                common = Path(r_git.stdout.strip())
                if not common.is_absolute():
                    common = (REPO_ROOT / common).resolve()
                main_cfg = common.parent / ".lakeport/toolchain.json"
                if main_cfg.is_file():
                    tc_cfg = str(main_cfg)
        self.assertIsNotNone(tc_cfg, "could not locate toolchain.json for closure builder timeout test")
        out_dir = self.td / "closure-out"
        with (shared_locks / "pure-compile.lock").open("w") as f0:
            fcntl.flock(f0, fcntl.LOCK_EX | fcntl.LOCK_NB)
            proc = subprocess.run(
                [
                    sys.executable, str(CLOSURE_PY),
                    "--config", tc_cfg,
                    "--out", str(out_dir),
                    "--olean-only",
                    "--root", "LakeportStyle",
                ],
                env={
                    **os.environ,
                    "XDG_CACHE_HOME": str(private_xdg),
                    "LAKEPORT_LOCK_DIR": str(shared_locks),
                    "LAKEPORT_HERMETIC": "1",
                    "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0",
                },
                capture_output=True, text=True, timeout=30,
            )
            fcntl.flock(f0, fcntl.LOCK_UN)
        self.assertEqual(proc.returncode, 75, f"expected 75, got {proc.returncode}\nSTDERR:\n{proc.stderr}")
        self.assertIn("blocked: compile lock timeout", proc.stderr)
        self.assertIn(str(shared_locks / "pure-compile.lock"), proc.stderr)
        self.assertFalse((private_xdg / "lakeport/locks").exists())

    def test_shell_scripts_syntax_and_bounded_wait(self):
        for script in [BUILD_SH, *DESKTOP_TEST_SCRIPTS]:
            with self.subTest(script=str(script.relative_to(REPO_ROOT))):
                r = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
                self.assertEqual(r.returncode, 0, r.stderr)
                txt = script.read_text(encoding="utf-8")
                self.assertNotIn("LOCK_BUSY_REFUSAL", txt)
                self.assertIn("blocked: compile lock timeout", txt)
                self.assertIn("LAKEPORT_COMPILE_LOCK_WAIT_SEC", txt)

        # Verify desktop acquire_compile_locks function enforces bounded wait and releases lock0 on lock1 timeout
        pw_txt = DESKTOP_TEST_SCRIPTS[0].read_text(encoding="utf-8")
        fn_start = pw_txt.index("acquire_compile_locks() {")
        fn_end = pw_txt.index("\nfor mode in plain sanitized;")
        fn_body = pw_txt[fn_start:fn_end]
        locks_dir = self.td / "desktop-locks"
        locks_dir.mkdir(parents=True, exist_ok=True)
        with (locks_dir / "lean-build.lock").open("w") as f1:
            fcntl.flock(f1, fcntl.LOCK_EX | fcntl.LOCK_NB)
            run = subprocess.run(
                ["bash", "-euo", "pipefail", "-c", fn_body + "\nLOCK_DIR=\"$1\"\nacquire_compile_locks\n", "_", str(locks_dir)],
                env={**os.environ, "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0"},
                capture_output=True, text=True, timeout=5,
            )
            self.assertEqual(run.returncode, 75, run.stderr)
            self.assertIn("blocked: compile lock timeout", run.stderr)
            self.assertTrue(check_flock_free(locks_dir / "pure-compile.lock"))

    def test_start_time_kind_identity_across_closure_build_sh_and_wrapper(self):
        """Canonical start-time kind rule across build-runtime-closure.py, build.sh, and lockedArgvWrapperSh:
        - mixed kinds (darwin sec.usec vs lstart, digits vs sec.usec/lstart) NEVER reclaim a live owner;
        - fallback values (mono-, ticks-, UNKNOWN) NEVER reclaim a live owner;
        - same kind with different value DOES reclaim;
        - build-runtime-closure.py never calls os.kill on Windows (os.name == 'nt')."""
        mod = load_closure_module()
        # 1. Closure builder unit tests of kind classification & reuse rule
        self.assertEqual(mod._classify_start_time("12345678"), "digits")
        self.assertEqual(mod._classify_start_time("133771234560000000"), "digits")
        self.assertEqual(mod._classify_start_time("1732998001.421005"), "sec_usec")
        self.assertEqual(mod._classify_start_time("Mon Dec  1 00:15:30 2026"), "lstart")
        self.assertEqual(mod._classify_start_time("mono-1732998001234"), "unknown")
        self.assertEqual(mod._classify_start_time("ticks-638685500000000000"), "unknown")
        self.assertEqual(mod._classify_start_time("UNKNOWN"), "unknown")

        self.assertTrue(mod._start_time_indicates_reuse("12345", "67890"))
        self.assertFalse(mod._start_time_indicates_reuse("12345", "12345"))
        self.assertTrue(mod._start_time_indicates_reuse("1732998001.100", "1732998001.200"))
        self.assertTrue(mod._start_time_indicates_reuse("Mon Dec 1 00:15:30 2026", "Mon Dec 1 00:16:00 2026"))
        self.assertFalse(mod._start_time_indicates_reuse("Mon Dec  1 00:15:30 2026", "Mon Dec 1 00:15:30 2026"))
        # Cross-format & fallback pairs MUST NOT reclaim
        for rec, probe in [
            ("1732998001.421005", "Mon Dec 1 00:15:30 2026"),
            ("Mon Dec 1 00:15:30 2026", "1732998001.421005"),
            ("1732998001.421005", "12345678"),
            ("Mon Dec 1 00:15:30 2026", "12345678"),
            ("mono-1732998001234", "12345678"),
            ("mono-1732998001234", "Mon Dec 1 00:15:30 2026"),
            ("ticks-638685500000000000", "133771234560000000"),
            ("mono-1", "mono-2"),
            ("UNKNOWN", "12345"),
        ]:
            with self.subTest(closure_rec=rec, closure_probe=probe):
                self.assertFalse(mod._start_time_indicates_reuse(rec, probe))

        # Simulated darwin lstart probe in _owner_verified_dead on live PID
        my_pid = os.getpid()
        orig_probe = mod._proc_start_time
        try:
            mod._proc_start_time = lambda _pid: "OK:Mon Dec 1 00:15:30 2026"
            self.assertFalse(mod._owner_verified_dead({"pid": my_pid, "start_time": "1732998001.421005", "token": "t", "pgids": []}))
            self.assertFalse(mod._owner_verified_dead({"pid": my_pid, "start_time": "mono-12345", "token": "t", "pgids": []}))
            self.assertFalse(mod._owner_verified_dead({"pid": my_pid, "start_time": "ticks-12345", "token": "t", "pgids": []}))
            self.assertFalse(mod._owner_verified_dead({"pid": my_pid, "start_time": "Mon Dec  1 00:15:30 2026", "token": "t", "pgids": []}))
            self.assertTrue(mod._owner_verified_dead({"pid": my_pid, "start_time": "Mon Dec 1 00:16:00 2026", "token": "t", "pgids": []}))
        finally:
            mod._proc_start_time = orig_probe

        # Windows branch in build-runtime-closure.py MUST NOT call os.kill
        orig_os_name = mod.os.name
        orig_win32 = mod._win32_pid_is_alive
        orig_kill = mod.os.kill
        try:
            def _forbid_kill(*_a, **_kw):
                raise AssertionError("os.kill must never be called on Windows!")
            mod.os.name = "nt"
            mod.os.kill = _forbid_kill
            mod._win32_pid_is_alive = lambda _pid: True
            self.assertFalse(mod._owner_verified_dead({"pid": my_pid, "start_time": "133771234560000000", "token": "t", "pgids": []}))
            mod._win32_pid_is_alive = lambda _pid: False
            self.assertTrue(mod._owner_verified_dead({"pid": my_pid, "start_time": "133771234560000000", "token": "t", "pgids": []}))
            # Non-empty pgids on Windows fails safe (returns False without os.kill)
            self.assertFalse(mod._owner_verified_dead({"pid": my_pid, "start_time": "133771234560000000", "token": "t", "pgids": [1234]}))
        finally:
            mod.os.name = orig_os_name
            mod._win32_pid_is_alive = orig_win32
            mod.os.kill = orig_kill

        # 2. build.sh lp_owner_is_verified_dead with simulated darwin lstart probe on live PID
        bsh_txt = BUILD_SH.read_text(encoding="utf-8")
        fn_start = bsh_txt.index("lp_uname_s() {")
        fn_end = bsh_txt.index("\nlp_lockdir_read_field() {")
        bsh_fns = bsh_txt[fn_start:fn_end]
        sim_script = (
            bsh_fns
            + "\nlp_proc_start_time() { printf 'OK:Mon Dec 1 00:15:30 2026\\n'; }\n"
            + "lp_owner_is_verified_dead \"$1\" \"$2\"\n"
        )
        for rec, expect_rc in [
            ("1732998001.421005", 1),          # sec.usec vs lstart -> NOT dead
            ("mono-1732998001234", 1),         # mono- vs lstart -> NOT dead
            ("ticks-638685500000000000", 1),   # ticks- vs lstart -> NOT dead
            ("Mon Dec  1 00:15:30 2026", 1),   # same lstart (ws normalized) -> NOT dead
            ("Mon Dec 1 00:16:00 2026", 0),    # same kind lstart, different value -> dead/reclaim
        ]:
            with self.subTest(build_sh_rec=rec, expect_rc=expect_rc):
                r = subprocess.run(["bash", "-c", sim_script, "_", str(my_pid), rec],
                                   capture_output=True, text=True, timeout=5)
                self.assertEqual(r.returncode, expect_rc, f"build.sh rec={rec}: rc={r.returncode} stderr={r.stderr}")

        # 3. lockedArgvWrapperSh (POSIX /bin/sh) with simulated darwin lstart probe on live PID
        wrapper = extract_locked_argv_wrapper_sh()
        w_top = wrapper[wrapper.index("lp_uname_s() {"):wrapper.index("lp_now_ms() {")]
        w_start = wrapper.index("  lp_norm_ws() {")
        w_end = wrapper.index("  lp_read_field() {")
        w_fns = w_top + "\n" + wrapper[w_start:w_end]
        w_sim = (
            w_fns
            + "\nlp_proc_start_time() { printf 'OK:Mon Dec 1 00:15:30 2026\\n'; }\n"
            + "lp_owner_is_verified_dead \"$1\" \"$2\"\n"
        )
        for rec, expect_rc in [
            ("1732998001.421005", 1),          # sec.usec vs lstart -> NOT dead
            ("mono-1732998001234", 1),         # mono- vs lstart -> NOT dead
            ("ticks-638685500000000000", 1),   # ticks- vs lstart -> NOT dead
            ("Mon Dec  1 00:15:30 2026", 1),   # same lstart -> NOT dead
            ("Mon Dec 1 00:16:00 2026", 0),    # same kind lstart, different value -> dead/reclaim
        ]:
            with self.subTest(wrapper_rec=rec, expect_rc=expect_rc):
                r = subprocess.run(["/bin/sh", "-c", w_sim, "_", str(my_pid), rec],
                                   capture_output=True, text=True, timeout=5)
                self.assertEqual(r.returncode, expect_rc, f"wrapper rec={rec}: rc={r.returncode} stderr={r.stderr}")


def extract_locked_argv_wrapper_sh() -> str:
    src = (REPO_ROOT / "packages/lakeport-cli/src/LakeportCli/Toolchain.lean").read_text(encoding="utf-8")
    marker = 'def lockedArgvWrapperSh : String := String.intercalate "\\n" ['
    start = src.index(marker) + len(marker)
    lines = []
    i = start
    while i < len(src):
        ch = src[i]
        if ch == ']':
            break
        if ch == '"':
            j = i + 1
            buf = []
            while j < len(src):
                c = src[j]
                if c == '\\' and j + 1 < len(src):
                    nxt = src[j + 1]
                    buf.append({'n': '\n', 'r': '\r', 't': '\t', '"': '"', '\\': '\\'}.get(nxt, '\\' + nxt))
                    j += 2
                    continue
                if c == '"':
                    j += 1
                    break
                buf.append(c)
                j += 1
            lines.append(''.join(buf))
            i = j
            continue
        i += 1
    assert lines, "failed to extract lockedArgvWrapperSh from Toolchain.lean"
    return "\n".join(lines)


class LockedArgvWrapperTests(unittest.TestCase):
    def setUp(self):
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        self.td = Path(tempfile.mkdtemp(prefix="wrapper-", dir=str(TASK_BASE)))
        self.addCleanup(shutil.rmtree, self.td, True)
        self.wrapper = extract_locked_argv_wrapper_sh()

    def _run_wrapper(self, l0: Path, l1: Path, cmd_args: list[str], *, wait_def: int = 2, exec_t: int = 30, extra_env=None):
        env = {
            "PATH": "/usr/local/bin:/usr/bin:/bin",
            "HOME": str(self.td),
            "TMPDIR": str(self.td),
            "LC_ALL": "C",
        }
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            ["/bin/sh", "-eu", "-c", self.wrapper, "_", str(l0), str(l1), str(wait_def), str(exec_t), *cmd_args],
            env=env, capture_output=True, text=True, timeout=20,
        )

    def test_wrapper_posix_sh_syntax(self):
        p = self.td / "wrapper.sh"
        p.write_text(self.wrapper + "\n", encoding="utf-8")
        r = subprocess.run(["/bin/sh", "-n", str(p)], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_wrapper_lockdir_stale_reclaim_live_protection_and_timeout(self):
        l0 = self.td / "locks/pure-compile.lock"
        l1 = self.td / "locks/lean-build.lock"
        ld0 = self.td / "locks/pure-compile.lockdir"
        ld1 = self.td / "locks/lean-build.lockdir"

        # 1. Dead-PID owner is reclaimed; owner file written by wrapper includes cmd=
        dead = subprocess.run(["/bin/sh", "-c", "echo $$"], capture_output=True, text=True, check=True)
        ld0.mkdir(parents=True)
        (ld0 / "owner").write_text(f"pid={dead.stdout.strip()}\nstart_time=99999\ntoken=dead-tok\ncmd=dead\n")
        owner_dump = self.td / "observed-owner.txt"
        r_reclaim = self._run_wrapper(
            l0, l1,
            ["/bin/sh", "-c", "cat \"$1/owner\" > \"$2\"", "_", str(ld0), str(owner_dump)],
            extra_env={"LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir"},
        )
        self.assertEqual(r_reclaim.returncode, 0, r_reclaim.stderr)
        dumped = owner_dump.read_text(encoding="utf-8")
        self.assertIn("cmd=", dumped)
        self.assertIn("pid=", dumped)
        self.assertIn("start_time=", dumped)
        self.assertIn("token=", dumped)
        self.assertFalse(ld0.exists())
        self.assertFalse(ld1.exists())

        # 2. Recycled PID (verified same-kind start-time mismatch) is reclaimed
        my_pid = os.getpid()
        stat_txt = Path(f"/proc/{my_pid}/stat").read_text()
        my_start = stat_txt[stat_txt.rfind(")") + 2:].split()[19]
        other_digits = "2" if my_start == "1" else "1"
        ld0.mkdir(parents=True)
        (ld0 / "owner").write_text(f"pid={my_pid}\nstart_time={other_digits}\ntoken=recycled\ncmd=old\n")
        r_rec = self._run_wrapper(l0, l1, ["/bin/sh", "-c", "true"], extra_env={"LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir"})
        self.assertEqual(r_rec.returncode, 0, r_rec.stderr)

        # 2b. Mixed-kind or fallback start_time on a LIVE PID is NEVER reclaimed
        for bad_start in ("1732998001.421005", "Mon Dec 1 00:15:30 2026", "mono-1732998001234", "ticks-638685500000000000"):
            with self.subTest(bad_start=bad_start):
                ld0.mkdir(parents=True)
                (ld0 / "owner").write_text(f"pid={my_pid}\nstart_time={bad_start}\ntoken=mixed-tok\ncmd=mixed\n")
                r_mix = self._run_wrapper(
                    l0, l1, ["/bin/sh", "-c", "true"], wait_def=0,
                    extra_env={"LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir"},
                )
                self.assertEqual(r_mix.returncode, 75, f"wrapper reclaimed live PID with {bad_start}: {r_mix.stderr}")
                self.assertIn("blocked: compile lock timeout", r_mix.stderr)
                self.assertTrue((ld0 / "owner").exists(), f"wrapper deleted live lockdir with {bad_start}")
                shutil.rmtree(ld0)

        # 3. Live-PID owner is NEVER reclaimed -> exit 75 + blocked: compile lock timeout + holder info
        ld0.mkdir(parents=True)
        (ld0 / "owner").write_text(f"pid={my_pid}\nstart_time={my_start}\ntoken=live-tok\ncmd=live-holder\n")
        r_live = self._run_wrapper(
            l0, l1, ["/bin/sh", "-c", "true"], wait_def=1,
            extra_env={"LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir"},
        )
        self.assertEqual(r_live.returncode, 75, r_live.stderr)
        self.assertIn("blocked: compile lock timeout", r_live.stderr)
        self.assertIn(f"holder: {my_pid} live-holder", r_live.stderr)
        self.assertTrue((ld0 / "owner").exists(), "live-PID lockdir was removed!")
        shutil.rmtree(ld0)

        # 4. Missing owner file means unknown (NOT dead), never reclaimed -> exit 75
        ld0.mkdir(parents=True)
        r_unk = self._run_wrapper(
            l0, l1, ["/bin/sh", "-c", "true"], wait_def=1,
            extra_env={"LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir"},
        )
        self.assertEqual(r_unk.returncode, 75, r_unk.stderr)
        self.assertIn("blocked: compile lock timeout", r_unk.stderr)
        self.assertTrue(ld0.exists(), "unknown lockdir without owner was removed!")
        shutil.rmtree(ld0)

    def test_wrapper_flock_holder_reporting_and_compiler_own_exit_75(self):
        l0 = self.td / "flock/pure-compile.lock"
        l1 = self.td / "flock/lean-build.lock"
        l0.parent.mkdir(parents=True, exist_ok=True)

        # Contended flock wait > threshold reports `(holder: ...)`
        h0 = subprocess.Popen(["/usr/bin/flock", "-n", str(l0), "/bin/sh", "-c", "echo READY; sleep 1.1"],
                              stdout=subprocess.PIPE, text=True)
        try:
            self.assertEqual(h0.stdout.readline().strip(), "READY")
            r_wait = self._run_wrapper(
                l0, l1, ["/bin/sh", "-c", "true"], wait_def=5,
                extra_env={"LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC": "0"},
            )
            self.assertEqual(r_wait.returncode, 0, r_wait.stderr)
            self.assertRegex(r_wait.stderr, r"waited \d+s for compile locks \(holder: ")
        finally:
            if h0.stdout:
                h0.stdout.close()
            h0.wait(timeout=5)

        # Wrapped compiler exiting 75 itself (without `blocked: compile lock timeout` marker) is NOT a lock timeout
        for backend in ("flock", "lockdir"):
            with self.subTest(backend=backend):
                r_75 = self._run_wrapper(
                    l0, l1, ["/bin/sh", "-c", "echo 'compiler custom exit 75' >&2; exit 75"],
                    extra_env={"LAKEPORT_COMPILE_LOCK_BACKEND": backend},
                )
                self.assertEqual(r_75.returncode, 75)
                self.assertIn("compiler custom exit 75", r_75.stderr)
                self.assertNotIn("blocked: compile lock timeout", r_75.stderr)


class MsysLockdirIdentitySimulationTests(unittest.TestCase):
    """Simulated MSYS/Cygwin lockdir tests run on Linux (NOT real Windows hardware).

    Verifies that under `MINGW*`/`MSYS*`/`CYGWIN*`, `build.sh` and `lockedArgvWrapperSh`:
    - record the native Windows PID from `/proc/$$/winpid` (never MSYS `$$`),
    - record FILETIME ticks when Win32 probe succeeds, otherwise `UNKNOWN` (death-only),
    - never use MSYS `kill -0` or `/proc/<pid>` for owner liveness/start-time checks,
    - skip `WindowsApps` and broken Python stubs, fall back to PowerShell, and fail closed
      (`UNKNOWN`, no reclaim) when neither usable native Win32 Python nor PowerShell exists,
    - leave Linux and darwin behavior unchanged.
    """

    def setUp(self):
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        self.td = Path(tempfile.mkdtemp(prefix="msys-sim-", dir=str(TASK_BASE)))
        self.addCleanup(shutil.rmtree, self.td, True)
        self.wrapper_sh = extract_locked_argv_wrapper_sh()

    def _make_minimal_posix_bin(self, name: str = "minbin") -> Path:
        """Create a PATH directory with core POSIX utilities only (no python/powershell)."""
        bin_dir = self.td / name
        bin_dir.mkdir(parents=True, exist_ok=True)
        tools = [
            "sh", "bash", "awk", "sed", "tr", "head", "cut", "mkdir", "mv", "rm",
            "sleep", "date", "uname", "dirname", "grep", "cat", "env", "true", "touch",
        ]
        for tool in tools:
            src = shutil.which(tool)
            if src:
                dst = bin_dir / tool
                if not dst.exists():
                    dst.symlink_to(src)
        return bin_dir

    def _run_wrapper(self, l0: Path, l1: Path, cmd: list[str], *, env: dict[str, str], wait_def: int = 0):
        return subprocess.run(
            ["/bin/sh", "-eu", "-c", self.wrapper_sh, "_", str(l0), str(l1), str(wait_def), "30", *cmd],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )

    def test_msys_records_winpid_and_filetime_or_unknown(self):
        # Guaranteed absent in Linux /proc and kill -0 so any accidental POSIX probe is caught.
        winpid = "9999999"
        winpid_file = self.td / "fake-winpid"
        winpid_file.write_text(f"{winpid}\r\n", encoding="utf-8")

        # 1. With Win32 FILETIME probe available: both build.sh and lockedArgvWrapperSh record winpid + FILETIME.
        for uname_mode in ("env_mingw", "stub_uname_msys"):
            with self.subTest(uname_mode=uname_mode):
                root = self.td / f"rec-{uname_mode}"
                owner_dump_bsh = root / "bsh-owner.txt"
                driver = make_build_sh_driver(
                    root,
                    payload_sh=f'cat "$FIXTURE/locks/pure-compile.lockdir/owner" > "{owner_dump_bsh}"\n',
                )
                extra_path = "/usr/local/bin:/usr/bin:/bin"
                env_base = {
                    "HOME": str(root),
                    "XDG_CACHE_HOME": str(root),
                    "TMPDIR": str(root / "tmp"),
                    "LC_ALL": "C",
                    "FIXTURE": str(root),
                    "LAKEPORT_TEST_WINPID_FILE": str(winpid_file),
                    "LAKEPORT_TEST_WIN32_PROBE_JSON": json.dumps({winpid: "ALIVE:133771234560000000"}),
                    "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "2",
                }
                if uname_mode == "env_mingw":
                    env_base["PATH"] = extra_path
                    env_base["LAKEPORT_TEST_UNAME_S"] = "MINGW64_NT-10.0-22631"
                else:
                    stub_dir = root / "stub-bin"
                    stub_dir.mkdir(parents=True, exist_ok=True)
                    uname_stub = stub_dir / "uname"
                    uname_stub.write_text("#!/bin/sh\necho MSYS_NT-10.0-22631\n", encoding="utf-8")
                    uname_stub.chmod(0o755)
                    env_base["PATH"] = f"{stub_dir}:{extra_path}"

                # Note: do NOT set LAKEPORT_COMPILE_LOCK_BACKEND=lockdir — MSYS must choose lockdir automatically.
                r_bsh = subprocess.run(["bash", str(driver)], env=env_base, capture_output=True, text=True, timeout=15)
                self.assertEqual(r_bsh.returncode, 0, r_bsh.stderr)
                bsh_owner = owner_dump_bsh.read_text(encoding="utf-8")
                self.assertIn(f"pid={winpid}\n", bsh_owner, bsh_owner)
                self.assertIn("start_time=133771234560000000\n", bsh_owner, bsh_owner)
                self.assertFalse((root / "locks/pure-compile.lockdir").exists())

                # lockedArgvWrapperSh
                l0 = root / "wlocks/pure-compile.lock"
                l1 = root / "wlocks/lean-build.lock"
                ld0 = root / "wlocks/pure-compile.lockdir"
                owner_dump_w = root / "w-owner.txt"
                r_w = self._run_wrapper(
                    l0, l1,
                    ["/bin/sh", "-c", 'cat "$1/owner" > "$2"', "_", str(ld0), str(owner_dump_w)],
                    env=env_base,
                    wait_def=2,
                )
                self.assertEqual(r_w.returncode, 0, r_w.stderr)
                w_owner = owner_dump_w.read_text(encoding="utf-8")
                self.assertIn(f"pid={winpid}\n", w_owner, w_owner)
                self.assertIn("start_time=133771234560000000\n", w_owner, w_owner)
                self.assertFalse(ld0.exists())

        # 2. When FILETIME cannot be read (ALIVE:UNKNOWN or UNKNOWN), record start_time=UNKNOWN (not mono-*).
        root_unk = self.td / "rec-unknown"
        owner_dump_unk = root_unk / "bsh-unk-owner.txt"
        driver_unk = make_build_sh_driver(
            root_unk,
            payload_sh=f'cat "$FIXTURE/locks/pure-compile.lockdir/owner" > "{owner_dump_unk}"\n',
        )
        env_unk = {
            "PATH": "/usr/local/bin:/usr/bin:/bin",
            "HOME": str(root_unk),
            "XDG_CACHE_HOME": str(root_unk),
            "TMPDIR": str(root_unk / "tmp"),
            "LC_ALL": "C",
            "FIXTURE": str(root_unk),
            "LAKEPORT_TEST_UNAME_S": "MINGW64_NT-10.0",
            "LAKEPORT_TEST_WINPID_FILE": str(winpid_file),
            "LAKEPORT_TEST_WIN32_PROBE_JSON": json.dumps({winpid: "ALIVE:UNKNOWN"}),
            "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "2",
        }
        r_bsh_u = subprocess.run(["bash", str(driver_unk)], env=env_unk, capture_output=True, text=True, timeout=15)
        self.assertEqual(r_bsh_u.returncode, 0, r_bsh_u.stderr)
        bsh_u_owner = owner_dump_unk.read_text(encoding="utf-8")
        self.assertIn(f"pid={winpid}\n", bsh_u_owner, bsh_u_owner)
        self.assertIn("start_time=UNKNOWN\n", bsh_u_owner, bsh_u_owner)

        l0_u = root_unk / "wlocks/pure-compile.lock"
        l1_u = root_unk / "wlocks/lean-build.lock"
        ld0_u = root_unk / "wlocks/pure-compile.lockdir"
        owner_dump_wu = root_unk / "w-unk-owner.txt"
        r_wu = self._run_wrapper(
            l0_u, l1_u,
            ["/bin/sh", "-c", 'cat "$1/owner" > "$2"', "_", str(ld0_u), str(owner_dump_wu)],
            env=env_unk,
            wait_def=2,
        )
        self.assertEqual(r_wu.returncode, 0, r_wu.stderr)
        wu_owner = owner_dump_wu.read_text(encoding="utf-8")
        self.assertIn(f"pid={winpid}\n", wu_owner, wu_owner)
        self.assertIn("start_time=UNKNOWN\n", wu_owner, wu_owner)

        # 3. Missing /proc/$$/winpid on MSYS fails cleanly instead of writing an MSYS PID.
        env_no_wp = {**env_unk, "LAKEPORT_TEST_WINPID_FILE": str(self.td / "does-not-exist-winpid")}
        r_fail_b = subprocess.run(["bash", str(driver_unk)], env=env_no_wp, capture_output=True, text=True, timeout=15)
        self.assertNotEqual(r_fail_b.returncode, 0)
        self.assertIn("winpid", r_fail_b.stderr)
        self.assertFalse((root_unk / "locks/pure-compile.lockdir").exists())

        r_fail_w = self._run_wrapper(l0_u, l1_u, ["/bin/sh", "-c", "true"], env=env_no_wp, wait_def=0)
        self.assertNotEqual(r_fail_w.returncode, 0)
        self.assertIn("winpid", r_fail_w.stderr)
        self.assertFalse(ld0_u.exists())

    def test_msys_live_owner_never_reclaimed_across_readers(self):
        # Owner PID 9999999 does NOT exist in Linux /proc or kill -0; only the Win32 probe knows it is alive.
        live_winpid = "9999999"
        self_winpid_file = self.td / "self-winpid"
        self_winpid_file.write_text("8888888\n", encoding="utf-8")

        root = self.td / "reclaim-matrix"
        driver = make_build_sh_driver(root, payload_sh="printf 'acquired\\n' > \"$FIXTURE/acquired\"\n")
        ld0 = root / "locks/pure-compile.lockdir"
        l0 = root / "locks/pure-compile.lock"
        l1 = root / "locks/lean-build.lock"

        base_env = {
            "PATH": "/usr/local/bin:/usr/bin:/bin",
            "HOME": str(root),
            "XDG_CACHE_HOME": str(root),
            "TMPDIR": str(root / "tmp"),
            "LC_ALL": "C",
            "FIXTURE": str(root),
            "LAKEPORT_TEST_UNAME_S": "MINGW64_NT-10.0",
            "LAKEPORT_TEST_WINPID_FILE": str(self_winpid_file),
            "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0",
        }

        # Cases that MUST NOT reclaim (return 75, owner file untouched)
        must_not_reclaim = [
            ("matching_filetime", f"pid={live_winpid}\nstart_time=133771234560000000\ntoken=live-ft\ncmd=lakeport.exe\n",
             {live_winpid: "ALIVE:133771234560000000", "8888888": "ALIVE:133771234570000000"}),
            ("matching_filetime_crlf", f"pid={live_winpid}\r\nstart_time=133771234560000000\r\ntoken=live-crlf\r\ncmd=build.ps1\r\n",
             {live_winpid: "ALIVE:133771234560000000", "8888888": "ALIVE:133771234570000000"}),
            ("unknown_start_time_death_only", f"pid={live_winpid}\nstart_time=UNKNOWN\ntoken=live-unk-st\ncmd=build.sh\n",
             {live_winpid: "ALIVE:133771234560000000", "8888888": "ALIVE:133771234570000000"}),
            ("probe_alive_unknown_ticks", f"pid={live_winpid}\nstart_time=133771234560000000\ntoken=live-au\ncmd=build.sh\n",
             {live_winpid: "ALIVE:UNKNOWN", "8888888": "ALIVE:133771234570000000"}),
            ("probe_unknown_access_denied", f"pid={live_winpid}\nstart_time=133771234560000000\ntoken=live-u\ncmd=build.sh\n",
             {live_winpid: "UNKNOWN", "8888888": "ALIVE:133771234570000000"}),
            ("nonempty_pgids_fails_closed", f"pid={live_winpid}\nstart_time=133771234560000000\ntoken=live-pg\ncmd=cli\npgids=1234\n",
             {live_winpid: "DEAD", "8888888": "ALIVE:133771234570000000"}),
        ]

        for label, owner_body, probe_map in must_not_reclaim:
            for caller in ("build_sh", "wrapper_sh"):
                with self.subTest(case=label, caller=caller):
                    shutil.rmtree(ld0, ignore_errors=True)
                    (root / "acquired").unlink(missing_ok=True)
                    ld0.mkdir(parents=True)
                    (ld0 / "owner").write_bytes(owner_body.encode("utf-8"))
                    env = {**base_env, "LAKEPORT_TEST_WIN32_PROBE_JSON": json.dumps(probe_map)}
                    if caller == "build_sh":
                        r = subprocess.run(["bash", str(driver)], env=env, capture_output=True, text=True, timeout=15)
                    else:
                        r = self._run_wrapper(l0, l1, ["/bin/sh", "-c", "true"], env=env, wait_def=0)
                    self.assertEqual(r.returncode, 75, f"{caller}/{label} reclaimed live MSYS owner! stderr={r.stderr}")
                    self.assertIn("blocked: compile lock timeout", r.stderr)
                    self.assertTrue((ld0 / "owner").is_file(), f"{caller}/{label} deleted live lockdir!")

        # Cases that MUST reclaim (return 0): Win32 DEAD, and Win32 same-kind FILETIME mismatch (PID reuse)
        must_reclaim = [
            ("win32_dead", f"pid={live_winpid}\nstart_time=UNKNOWN\ntoken=dead-unk\ncmd=build.sh\n",
             {live_winpid: "DEAD", "8888888": "ALIVE:133771234570000000"}),
            ("win32_filetime_reuse", f"pid={live_winpid}\nstart_time=133771234560000000\ntoken=reused-ft\ncmd=build.ps1\n",
             {live_winpid: "ALIVE:133779999990000000", "8888888": "ALIVE:133771234570000000"}),
        ]
        for label, owner_body, probe_map in must_reclaim:
            for caller in ("build_sh", "wrapper_sh"):
                with self.subTest(case=label, caller=caller):
                    shutil.rmtree(ld0, ignore_errors=True)
                    ld0.mkdir(parents=True)
                    (ld0 / "owner").write_text(owner_body, encoding="utf-8")
                    env = {**base_env, "LAKEPORT_TEST_WIN32_PROBE_JSON": json.dumps(probe_map)}
                    if caller == "build_sh":
                        r = subprocess.run(["bash", str(driver)], env=env, capture_output=True, text=True, timeout=15)
                    else:
                        r = self._run_wrapper(l0, l1, ["/bin/sh", "-c", "true"], env=env, wait_def=0)
                    self.assertEqual(r.returncode, 0, f"{caller}/{label} failed to reclaim! stderr={r.stderr}")
                    self.assertFalse(ld0.exists())

        # Verify build-runtime-closure.py (simulated Windows reader) respects MSYS winpid owner (FILETIME & UNKNOWN)
        mod = load_closure_module()
        orig_os_name = mod.os.name
        orig_win32 = mod._win32_pid_is_alive
        orig_kill = mod.os.kill
        try:
            def _forbid_kill(*_a, **_kw):
                raise AssertionError("os.kill must never be called on Windows")
            mod.os.name = "nt"
            mod.os.kill = _forbid_kill
            mod._win32_pid_is_alive = lambda p: p == int(live_winpid)
            for st in ("133771234560000000", "UNKNOWN"):
                self.assertFalse(
                    mod._owner_verified_dead({"pid": int(live_winpid), "start_time": st, "token": "t", "pgids": []}),
                    f"build-runtime-closure.py reclaimed live MSYS winpid with start_time={st}",
                )
            mod._win32_pid_is_alive = lambda _p: False
            self.assertTrue(
                mod._owner_verified_dead({"pid": int(live_winpid), "start_time": "UNKNOWN", "token": "t", "pgids": []})
            )
        finally:
            mod.os.name = orig_os_name
            mod._win32_pid_is_alive = orig_win32
            mod.os.kill = orig_kill

        # Verify build.ps1 treats UNKNOWN as kind 'unknown' (death-only) and FILETIME digits as kind 'digits'
        ps1_txt = BUILD_PS1.read_text(encoding="utf-8")
        self.assertIn("Get-LpStartTimeKind", ps1_txt)
        self.assertIn("Test-LpStartTimeIndicatesReuse", ps1_txt)
        self.assertIn("ToFileTimeUtc()", ps1_txt)

    def test_msys_python_discovery_windowsapps_stub_and_powershell_fallback(self):
        live_winpid = "9999999"
        self_winpid_file = self.td / "self-wp"
        self_winpid_file.write_text("7777777\n", encoding="utf-8")
        min_bin = self._make_minimal_posix_bin("minbin-py")

        # Fake WindowsApps stub that exits 49 and leaves a marker if EVER executed!
        winapps_dir = self.td / "Microsoft" / "WindowsApps"
        winapps_dir.mkdir(parents=True)
        stub_marker = self.td / "windowsapps-stub-was-executed"
        for stub_name in ("python3", "python"):
            stub = winapps_dir / stub_name
            stub.write_text(f"#!/bin/sh\necho RAN > '{stub_marker}'\nexit 49\n", encoding="utf-8")
            stub.chmod(0o755)

        # Case A: WindowsApps stub ONLY, no other Python, no PowerShell ->
        # stub is NEVER executed, self start_time=UNKNOWN, and live winpid 9999999 is NEVER reclaimed!
        root_a = self.td / "case-a"
        owner_a = root_a / "bsh-a-owner.txt"
        driver_a = make_build_sh_driver(
            root_a,
            payload_sh=f'cat "$FIXTURE/locks/pure-compile.lockdir/owner" > "{owner_a}"\n',
        )
        ld0_a = root_a / "locks/pure-compile.lockdir"
        l0_a = root_a / "locks/pure-compile.lock"
        l1_a = root_a / "locks/lean-build.lock"
        env_a = {
            "PATH": f"{winapps_dir}:{min_bin}",
            "HOME": str(root_a),
            "XDG_CACHE_HOME": str(root_a),
            "TMPDIR": str(root_a / "tmp"),
            "LC_ALL": "C",
            "FIXTURE": str(root_a),
            "LAKEPORT_TEST_UNAME_S": "MINGW64_NT-10.0",
            "LAKEPORT_TEST_WINPID_FILE": str(self_winpid_file),
            "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0",
        }

        # Free lockdir acquisition succeeds and writes pid=7777777, start_time=UNKNOWN
        r_free_b = subprocess.run(["bash", str(driver_a)], env=env_a, capture_output=True, text=True, timeout=15)
        self.assertEqual(r_free_b.returncode, 0, r_free_b.stderr)
        self.assertIn("pid=7777777\n", owner_a.read_text(encoding="utf-8"))
        self.assertIn("start_time=UNKNOWN\n", owner_a.read_text(encoding="utf-8"))
        self.assertFalse(stub_marker.exists(), "WindowsApps stub was invoked by build.sh!")

        # Contended lockdir with winpid 9999999 (absent from Linux /proc and kill -0) -> UNKNOWN -> exit 75 (NO reclaim!)
        for caller in ("build_sh", "wrapper_sh"):
            with self.subTest(case="windowsapps_only_no_reclaim", caller=caller):
                shutil.rmtree(ld0_a, ignore_errors=True)
                ld0_a.mkdir(parents=True)
                (ld0_a / "owner").write_text(f"pid={live_winpid}\nstart_time=133771234560000000\ntoken=tok-a\ncmd=cli\n")
                if caller == "build_sh":
                    r = subprocess.run(["bash", str(driver_a)], env=env_a, capture_output=True, text=True, timeout=15)
                else:
                    r = self._run_wrapper(l0_a, l1_a, ["/bin/sh", "-c", "true"], env=env_a, wait_def=0)
                self.assertEqual(r.returncode, 75, f"{caller} reclaimed under WindowsApps-only! stderr={r.stderr}")
                self.assertTrue((ld0_a / "owner").is_file())
                self.assertFalse(stub_marker.exists(), f"{caller} invoked WindowsApps stub!")

        # Case B: Broken non-WindowsApps python3 (rc=49) skipped -> falls back to `py -3`!
        broken_dir = self.td / "broken-py"
        broken_dir.mkdir()
        broken_py3 = broken_dir / "python3"
        broken_py3.write_text("#!/bin/sh\nexit 49\n", encoding="utf-8")
        broken_py3.chmod(0o755)
        py_launcher = broken_dir / "py"
        real_py3 = shutil.which("python3")
        assert real_py3 is not None
        py_launcher.write_text(
            f"#!/bin/sh\nif [ \"${{1:-}}\" = \"-3\" ]; then shift; exec '{real_py3}' \"$@\"; fi\nexit 2\n",
            encoding="utf-8",
        )
        py_launcher.chmod(0o755)

        root_b = self.td / "case-b"
        owner_b = root_b / "bsh-b-owner.txt"
        driver_b = make_build_sh_driver(
            root_b,
            payload_sh=f'cat "$FIXTURE/locks/pure-compile.lockdir/owner" > "{owner_b}"\n',
        )
        env_b = {
            **env_a,
            "PATH": f"{winapps_dir}:{broken_dir}:{min_bin}",
            "HOME": str(root_b),
            "XDG_CACHE_HOME": str(root_b),
            "TMPDIR": str(root_b / "tmp"),
            "FIXTURE": str(root_b),
            "LAKEPORT_TEST_WIN32_PROBE_JSON": json.dumps({"7777777": "ALIVE:133775555550000000"}),
        }
        r_b = subprocess.run(["bash", str(driver_b)], env=env_b, capture_output=True, text=True, timeout=15)
        self.assertEqual(r_b.returncode, 0, r_b.stderr)
        self.assertIn("start_time=133775555550000000\n", owner_b.read_text(encoding="utf-8"))
        self.assertFalse(stub_marker.exists(), "WindowsApps stub was invoked before py -3!")

        # Case C: WindowsApps stub only (no usable Python) + fake powershell.exe returning CRLF output
        ps_dir = self.td / "ps-bin"
        ps_dir.mkdir()
        ps_exe = ps_dir / "powershell.exe"
        ps_exe.write_text(
            "#!/bin/sh\n"
            "printf '%s\\r\\n' \"${FAKE_PS_PROBE_OUT:-UNKNOWN}\"\n",
            encoding="utf-8",
        )
        ps_exe.chmod(0o755)

        root_c = self.td / "case-c"
        owner_c = root_c / "bsh-c-owner.txt"
        driver_c = make_build_sh_driver(
            root_c,
            payload_sh=f'cat "$FIXTURE/locks/pure-compile.lockdir/owner" > "{owner_c}"\n',
        )
        ld0_c = root_c / "locks/pure-compile.lockdir"
        l0_c = root_c / "locks/pure-compile.lock"
        l1_c = root_c / "locks/lean-build.lock"
        env_c_base = {
            **env_a,
            "PATH": f"{winapps_dir}:{ps_dir}:{min_bin}",
            "HOME": str(root_c),
            "XDG_CACHE_HOME": str(root_c),
            "TMPDIR": str(root_c / "tmp"),
            "FIXTURE": str(root_c),
        }
        # Self FILETIME via PowerShell (with CRLF stripped)
        r_c_self = subprocess.run(
            ["bash", str(driver_c)],
            env={**env_c_base, "FAKE_PS_PROBE_OUT": "ALIVE:133778888880000000"},
            capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(r_c_self.returncode, 0, r_c_self.stderr)
        c_txt = owner_c.read_text(encoding="utf-8")
        self.assertIn("start_time=133778888880000000\n", c_txt)
        self.assertNotIn("\r", c_txt)

        # Live via PowerShell -> no reclaim (exit 75); DEAD via PowerShell -> reclaim (exit 0)
        for caller in ("build_sh", "wrapper_sh"):
            with self.subTest(case="ps_fallback_alive", caller=caller):
                shutil.rmtree(ld0_c, ignore_errors=True)
                ld0_c.mkdir(parents=True)
                (ld0_c / "owner").write_text(f"pid={live_winpid}\nstart_time=133778888880000000\ntoken=tok-c1\ncmd=ps\n")
                env_c_alive = {**env_c_base, "FAKE_PS_PROBE_OUT": "ALIVE:133778888880000000"}
                if caller == "build_sh":
                    r = subprocess.run(["bash", str(driver_c)], env=env_c_alive, capture_output=True, text=True, timeout=15)
                else:
                    r = self._run_wrapper(l0_c, l1_c, ["/bin/sh", "-c", "true"], env=env_c_alive, wait_def=0)
                self.assertEqual(r.returncode, 75, f"{caller} reclaimed live PowerShell owner: {r.stderr}")
                self.assertTrue((ld0_c / "owner").is_file())

            with self.subTest(case="ps_fallback_dead", caller=caller):
                shutil.rmtree(ld0_c, ignore_errors=True)
                ld0_c.mkdir(parents=True)
                (ld0_c / "owner").write_text(f"pid={live_winpid}\nstart_time=UNKNOWN\ntoken=tok-c2\ncmd=ps\n")
                env_c_dead = {**env_c_base, "FAKE_PS_PROBE_OUT": "DEAD"}
                if caller == "build_sh":
                    r = subprocess.run(["bash", str(driver_c)], env=env_c_dead, capture_output=True, text=True, timeout=15)
                else:
                    r = self._run_wrapper(l0_c, l1_c, ["/bin/sh", "-c", "true"], env=env_c_dead, wait_def=0)
                self.assertEqual(r.returncode, 0, f"{caller} failed to reclaim DEAD PowerShell owner: {r.stderr}")
                self.assertFalse(ld0_c.exists())

        # Case D: POSIX Python (os.name != 'nt', no LAKEPORT_TEST_WIN32_PROBE_JSON) and no PowerShell -> UNKNOWN -> no reclaim!
        root_d = self.td / "case-d"
        driver_d = make_build_sh_driver(root_d, payload_sh="true\n")
        ld0_d = root_d / "locks/pure-compile.lockdir"
        l0_d = root_d / "locks/pure-compile.lock"
        l1_d = root_d / "locks/lean-build.lock"
        env_d = {
            "PATH": "/usr/local/bin:/usr/bin:/bin",
            "HOME": str(root_d),
            "XDG_CACHE_HOME": str(root_d),
            "TMPDIR": str(root_d / "tmp"),
            "LC_ALL": "C",
            "FIXTURE": str(root_d),
            "LAKEPORT_TEST_UNAME_S": "MSYS_NT-10.0",
            "LAKEPORT_TEST_WINPID_FILE": str(self_winpid_file),
            "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0",
        }
        for caller in ("build_sh", "wrapper_sh"):
            with self.subTest(case="posix_python_no_ps_unknown", caller=caller):
                shutil.rmtree(ld0_d, ignore_errors=True)
                ld0_d.mkdir(parents=True)
                (ld0_d / "owner").write_text(f"pid={live_winpid}\nstart_time=133771234560000000\ntoken=tok-d\ncmd=cli\n")
                if caller == "build_sh":
                    r = subprocess.run(["bash", str(driver_d)], env=env_d, capture_output=True, text=True, timeout=15)
                else:
                    r = self._run_wrapper(l0_d, l1_d, ["/bin/sh", "-c", "true"], env=env_d, wait_def=0)
                self.assertEqual(r.returncode, 75, f"{caller} reclaimed under POSIX-python-only MSYS: {r.stderr}")
                self.assertTrue((ld0_d / "owner").is_file())

    def test_linux_and_darwin_paths_unchanged(self):
        # Verify darwin UTC/C lstart command is preserved verbatim in both scripts
        bsh_txt = BUILD_SH.read_text(encoding="utf-8")
        self.assertIn("TZ=UTC LC_ALL=C ps -o lstart= -p", bsh_txt)
        self.assertIn("TZ=UTC LC_ALL=C ps -o lstart= -p", self.wrapper_sh)

        # Verify Linux lockdir still records shell $$ and /proc/$$/stat ticks (untouched by MSYS branch)
        root = self.td / "linux-unchanged"
        owner_out = root / "linux-owner.txt"
        driver = make_build_sh_driver(
            root,
            payload_sh=f'printf "SELF_PID=%s\\n" "$$" > "{owner_out}"; cat "$FIXTURE/locks/pure-compile.lockdir/owner" >> "{owner_out}"\n',
        )
        r = subprocess.run(
            ["bash", str(driver)],
            env={
                "PATH": "/usr/local/bin:/usr/bin:/bin",
                "HOME": str(root),
                "XDG_CACHE_HOME": str(root),
                "TMPDIR": str(root / "tmp"),
                "LC_ALL": "C",
                "FIXTURE": str(root),
                "LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir",
                "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "2",
            },
            capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        lines = dict(ln.split("=", 1) for ln in owner_out.read_text(encoding="utf-8").splitlines() if "=" in ln)
        self.assertEqual(lines["pid"], lines["SELF_PID"])
        self.assertTrue(lines["start_time"].isdigit(), f"expected Linux /proc stat ticks, got {lines['start_time']}")


class CliBinaryWaitPolicyTests(unittest.TestCase):
    def setUp(self):
        if not CLI_BIN.is_file():
            self.skipTest(f"CLI binary not built at {CLI_BIN}")
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        self.td = Path(tempfile.mkdtemp(prefix="cli-bin-", dir=str(TASK_BASE)))
        self.addCleanup(shutil.rmtree, self.td, True)

    def _make_project(self, root: Path, *, broken: bool = False) -> Path:
        proj = root / "app"
        (proj / "src").mkdir(parents=True, exist_ok=True)
        (proj / "lakefile.toml").write_text(
            'name = "locktest"\ndefaultTargets = ["App"]\n\n'
            '[[lean_lib]]\nname = "App"\nsrcDir = "src"\nroots = ["App"]\n\n'
            '[lakeport]\nentry = "App"\n',
            encoding="utf-8",
        )
        if broken:
            (proj / "src/App.lean").write_text('def broken : Nat := "not a nat"\n', encoding="utf-8")
        else:
            (proj / "src/App.lean").write_text(
                "namespace App\n"
                "def answer : Nat := 42\n"
                "end App\n",
                encoding="utf-8",
            )
        return proj

    def test_cli_check_exit_75_and_json_flock_heartbeat_vs_compiler_error(self):
        xdg = self.td / "xdg"
        locks = xdg / "lakeport/locks"
        locks.mkdir(parents=True, exist_ok=True)
        tmp = self.td / "tmp"
        tmp.mkdir()
        task_dir = self.td / "task"
        task_dir.mkdir()
        proj = self._make_project(self.td / "ok-proj", broken=False)
        env = {
            **os.environ,
            "XDG_CACHE_HOME": str(xdg),
            "TMPDIR": str(tmp),
            "LAKEPORT_TASK_DIR": str(task_dir),
            "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "1",
            "LAKEPORT_HEARTBEAT_MS": "120",
        }

        # Hold private pure-compile.lock -> CLI must emit flock heartbeat JSON and exit 75
        with (locks / "pure-compile.lock").open("w") as lf:
            fcntl.flock(lf, fcntl.LOCK_EX | fcntl.LOCK_NB)
            p_blocked = subprocess.run(
                [str(CLI_BIN), "check", str(proj), "--no-daemon", "--progress=json"],
                env=env, capture_output=True, text=True, timeout=30,
            )
            fcntl.flock(lf, fcntl.LOCK_UN)
        self.assertEqual(p_blocked.returncode, 75, f"expected 75, got {p_blocked.returncode}\nSTDERR:\n{p_blocked.stderr}")
        events = [json.loads(ln) for ln in p_blocked.stderr.splitlines() if ln.strip()]
        self.assertTrue(
            any(ev.get("event") == "heartbeat" and ev.get("subprocess") == "flock" for ev in events),
            f"missing flock heartbeat in NDJSON: {events}",
        )
        self.assertTrue(
            any("blocked: compile lock timeout" in json.dumps(ev) for ev in events),
            f"missing blocked: compile lock timeout diagnostic in NDJSON: {events}",
        )

        # Compiler failure under free private locks -> must exit 1 (distinct from 75)
        broken_proj = self._make_project(self.td / "broken-proj", broken=True)
        p_fail = subprocess.run(
            [str(CLI_BIN), "check", str(broken_proj), "--no-daemon"],
            env={**env, "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "10"},
            capture_output=True, text=True, timeout=180,
        )
        self.assertEqual(p_fail.returncode, 1, f"expected compiler failure exit 1, got {p_fail.returncode}\nSTDERR:\n{p_fail.stderr}")
        self.assertNotIn("blocked: compile lock timeout", p_fail.stderr)

    def _make_fake_emsdk_driver(self, root: Path) -> Path:
        emsdk = root / "fake-emsdk"
        em_dir = emsdk / "upstream/emscripten"
        em_dir.mkdir(parents=True, exist_ok=True)
        (emsdk / "upstream/bin").mkdir(parents=True, exist_ok=True)
        emcc = em_dir / "emcc"
        # Real shell driver run via `Toolchain.runEm` -> `/usr/bin/timeout --kill-after=5` -> driver -> grandchild.
        # Both driver and grandchild ignore SIGTERM and preserve inherited lock FDs (>= 3).
        emcc.write_text(
            "#!/bin/sh\n"
            "trap '' TERM\n"
            "READY=\"$1\"; DRIVER_F=\"$2\"; GRAND_F=\"$3\"; MARKER=\"$4\"\n"
            "echo \"$$\" > \"$DRIVER_F\"\n"
            "/bin/sh -c \"trap '' TERM; echo \\$\\$ > \\\"\\$1\\\"; exec sleep 60\" \"$MARKER\" \"$GRAND_F\" &\n"
            "G_PID=$!\n"
            "for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do\n"
            "  [ -s \"$GRAND_F\" ] && break\n"
            "  sleep 0.05\n"
            "done\n"
            "echo \"ready\" > \"$READY\"\n"
            "wait \"$G_PID\" || sleep 60\n",
            encoding="utf-8",
        )
        emcc.chmod(0o755)
        return emsdk

    def _pid_alive(self, pid: int) -> bool:
        try:
            os.kill(pid, 0)
            return True
        except ProcessLookupError:
            return False
        except PermissionError:
            return True

    def _wait_pid_gone(self, pid: int, timeout_s: float = 5.0) -> None:
        deadline = time.monotonic() + timeout_s
        while time.monotonic() < deadline:
            if not self._pid_alive(pid):
                return
            time.sleep(0.05)

    def test_sigkill_cli_emscripten_python_close_fds_chain_past_kill_after(self):
        """Item C(a) real chain test:
        CLI -> lp_run_cancellable_pgroup -> timeout --kill-after=5 -> Python driver (default close_fds=True,
        matching emsdk shared.py run_process, NOT ignoring SIGTERM) -> TERM-ignoring writer child that has
        closed all lock FDs and runs past the 5s kill-after window (6.5s).
        SIGKILL ONLY the CLI (send no other signals). Contender must stay blocked past 5s until the
        writer actually finishes, and then acquire immediately."""
        sub = self.td / "sigkill-emscripten-closefds"
        xdg = sub / "xdg"
        locks = xdg / "lakeport/locks"
        locks.mkdir(parents=True, exist_ok=True)
        tmp = sub / "tmp"
        tmp.mkdir()
        task_dir = sub / "task"
        task_dir.mkdir()
        emsdk = sub / "py-emsdk"
        em_dir = emsdk / "upstream/emscripten"
        em_dir.mkdir(parents=True, exist_ok=True)
        (emsdk / "upstream/bin").mkdir(parents=True, exist_ok=True)
        emcc = em_dir / "emcc"
        # Python driver with default subprocess close_fds=True (identical to emsdk shared.py run_process),
        # default SIGTERM disposition (NOT ignoring SIGTERM!), waiting synchronously on a TERM-ignoring
        # writer child that runs for 6.5s (past timeout's 5s --kill-after window) with lock FDs closed.
        emcc.write_text(
            "#!/usr/bin/env python3\n"
            "import os, pathlib, subprocess, sys\n"
            "ready_f, driver_f, writer_f, done_f = sys.argv[1:5]\n"
            "pathlib.Path(driver_f).write_text(f'{os.getpid()}\\n', encoding='utf-8')\n"
            "writer_code = (\n"
            "    'import os, pathlib, signal, sys, time; '\n"
            "    'signal.signal(signal.SIGTERM, signal.SIG_IGN); '\n"
            "    'pathlib.Path(sys.argv[1]).write_text(f\"{os.getpid()}\\\\n\"); '\n"
            "    'pathlib.Path(sys.argv[2]).write_text(\"ready\\\\n\"); '\n"
            "    'time.sleep(6.5); '\n"
            "    'pathlib.Path(sys.argv[3]).write_text(\"done\\\\n\")'\n"
            ")\n"
            "# Default close_fds=True closes all FDs > 2 in the writer child.\n"
            "r = subprocess.run([sys.executable, '-c', writer_code, writer_f, ready_f, done_f])\n"
            "sys.exit(r.returncode)\n",
            encoding="utf-8",
        )
        emcc.chmod(0o755)

        ready_f = sub / "ready.txt"
        driver_f = sub / "driver.pid"
        writer_f = sub / "writer.pid"
        done_f = sub / "done.txt"
        env = {
            **os.environ,
            "XDG_CACHE_HOME": str(xdg),
            "TMPDIR": str(tmp),
            "LAKEPORT_TASK_DIR": str(task_dir),
            "EMSDK": str(emsdk),
            "LAKEPORT_EMSDK_DIR": str(emsdk),
            "LAKEPORT_COMPILE_LOCK_BACKEND": "flock",
            "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "10",
        }
        cli_proc = subprocess.Popen(
            [str(CLI_BIN), "__test-lock-run-em", str(ready_f), str(driver_f), str(writer_f), str(done_f)],
            env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        driver_pid = None
        writer_pid = None
        try:
            deadline = time.monotonic() + 15.0
            while time.monotonic() < deadline and not ready_f.is_file():
                if cli_proc.poll() is not None:
                    out, err = cli_proc.communicate(timeout=2)
                    self.fail(f"CLI exited early ({cli_proc.returncode}): {out}\n{err}")
                time.sleep(0.05)
            self.assertTrue(ready_f.is_file(), "Python driver + writer did not become ready")
            driver_pid = int(driver_f.read_text().strip())
            writer_pid = int(writer_f.read_text().strip())

            # SIGKILL ONLY the CLI — send NO other signals!
            t_kill = time.monotonic()
            os.kill(cli_proc.pid, signal.SIGKILL)
            cli_proc.wait(timeout=5)
            self.assertFalse(self._pid_alive(cli_proc.pid))

            # Observe past the 5s kill-after window while writer is still running:
            # surviving synchronous holders (timeout + Python driver) MUST keep both locks held!
            observed_past_5s = False
            while self._pid_alive(writer_pid):
                elapsed = time.monotonic() - t_kill
                if elapsed >= 5.3:
                    observed_past_5s = True
                self.assertFalse(
                    check_flock_free(locks / "pure-compile.lock"),
                    f"pure-compile.lock released at +{elapsed:.2f}s while writer still alive!",
                )
                self.assertFalse(
                    check_flock_free(locks / "lean-build.lock"),
                    f"lean-build.lock released at +{elapsed:.2f}s while writer still alive!",
                )
                if elapsed > 20.0:
                    self.fail("writer did not finish within 20s")
                time.sleep(0.25)

            self.assertTrue(observed_past_5s, "did not observe writer alive past the 5s kill-after window")
            self.assertTrue(done_f.is_file(), "writer did not run to completion after CLI-only SIGKILL")
            self._wait_pid_gone(driver_pid, 5.0)

            # Once writer + driver + timeout have exited, contender MUST acquire both locks immediately!
            deadline_free = time.monotonic() + 5.0
            while time.monotonic() < deadline_free:
                if check_flock_free(locks / "pure-compile.lock") and check_flock_free(locks / "lean-build.lock"):
                    break
                time.sleep(0.05)
            self.assertTrue(check_flock_free(locks / "pure-compile.lock"), "pure-compile.lock stayed stuck after writer finished")
            self.assertTrue(check_flock_free(locks / "lean-build.lock"), "lean-build.lock stayed stuck after writer finished")
        finally:
            for p in (writer_pid, driver_pid):
                if p:
                    try:
                        os.kill(p, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
            if cli_proc.poll() is None:
                cli_proc.kill()
                cli_proc.wait(timeout=5)
            for s in (cli_proc.stdout, cli_proc.stderr):
                if s:
                    s.close()

    def test_sigkill_shell_fd_propagation_and_lockdir_pgids(self):
        """FD-propagation & lockdir pgids= test using a POSIX shell driver that preserves inherited FDs:
        - On flock: verifies inherited lock FDs survive exec -> timeout -> shell driver -> grandchild.
          (Note: for real Emscripten Python drivers with close_fds=True, lock FDs stop at the driver;
          CLI-only SIGKILL coverage for that chain is tested in test_sigkill_cli_emscripten_python_close_fds_chain_past_kill_after.)
        - On lockdir: verifies pgids= in owner blocks reclaim by both CLI and build.sh until ESRCH."""
        emsdk = self._make_fake_emsdk_driver(self.td)
        for backend in ("flock", "lockdir"):
            with self.subTest(backend=backend):
                sub = self.td / f"sigkill-{backend}"
                xdg = sub / "xdg"
                locks = xdg / "lakeport/locks"
                locks.mkdir(parents=True, exist_ok=True)
                tmp = sub / "tmp"
                tmp.mkdir()
                task_dir = sub / "task"
                task_dir.mkdir()
                ready_f = sub / "ready.txt"
                driver_f = sub / "driver.pid"
                grand_f = sub / "grand.pid"
                marker = f"lp-sigkill-{backend}-{os.getpid()}-{int(time.monotonic() * 1000)}"

                env = {
                    **os.environ,
                    "XDG_CACHE_HOME": str(xdg),
                    "TMPDIR": str(tmp),
                    "LAKEPORT_TASK_DIR": str(task_dir),
                    "EMSDK": str(emsdk),
                    "LAKEPORT_EMSDK_DIR": str(emsdk),
                    "LAKEPORT_COMPILE_LOCK_BACKEND": backend,
                    "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "10",
                }
                cli_proc = subprocess.Popen(
                    [str(CLI_BIN), "__test-lock-run-em", str(ready_f), str(driver_f), str(grand_f), marker],
                    env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                )
                driver_pid = None
                grand_pid = None
                timeout_pgid = None
                try:
                    deadline = time.monotonic() + 15.0
                    while time.monotonic() < deadline:
                        if ready_f.is_file():
                            break
                        if cli_proc.poll() is not None:
                            out, err = cli_proc.communicate(timeout=2)
                            self.fail(f"CLI exited early ({cli_proc.returncode}): {out}\n{err}")
                        time.sleep(0.05)
                    self.assertTrue(ready_f.is_file(), "fake shell emcc driver did not become ready")
                    driver_pid = int(driver_f.read_text().strip())
                    grand_pid = int(grand_f.read_text().strip())
                    timeout_pgid = os.getpgid(driver_pid)

                    if backend == "lockdir":
                        owner_txt = (locks / "pure-compile.lockdir/owner").read_text(encoding="utf-8")
                        self.assertIn(f"pgids={timeout_pgid}", owner_txt, f"pgids missing from lockdir owner:\n{owner_txt}")

                    # Hard-kill the CLI with SIGKILL!
                    os.kill(cli_proc.pid, signal.SIGKILL)
                    cli_proc.wait(timeout=5)
                    self.assertFalse(self._pid_alive(cli_proc.pid))

                    # For this shell FD-propagation / lockdir pgids= test, also kill timeout + shell driver
                    # so ONLY the grandchild remains alive:
                    try:
                        os.kill(timeout_pgid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    try:
                        os.kill(driver_pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    self._wait_pid_gone(driver_pid, 3.0)
                    self.assertTrue(self._pid_alive(grand_pid), "grandchild unexpectedly died before lock check")

                    if backend == "flock":
                        self.assertFalse(check_flock_free(locks / "pure-compile.lock"),
                                         "pure-compile.lock released while shell grandchild still held inherited FD!")
                        self.assertFalse(check_flock_free(locks / "lean-build.lock"),
                                         "lean-build.lock released while shell grandchild still held inherited FD!")
                    else:
                        # Contender CLI with wait=0 must NOT reclaim while grandchild in recorded pgid is alive
                        cont = subprocess.run(
                            [str(CLI_BIN), "__test-lock-run-em", str(sub / "c-r"), str(sub / "c-d"), str(sub / "c-g"), "c"],
                            env={**env, "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0"},
                            capture_output=True, text=True, timeout=15,
                        )
                        self.assertEqual(cont.returncode, 75, f"lockdir contender reclaimed live pgid! rc={cont.returncode}\n{cont.stderr}")
                        self.assertIn("blocked: compile lock timeout", cont.stderr)

                        # build.sh lockdir contender must ALSO refuse to reclaim while recorded pgid is alive
                        b_drv = make_build_sh_driver(xdg / "lakeport", payload_sh="true\n")
                        b_cont = subprocess.run(
                            ["bash", str(b_drv)],
                            env={
                                "PATH": "/usr/local/bin:/usr/bin:/bin",
                                "HOME": str(sub),
                                "XDG_CACHE_HOME": str(xdg),
                                "TMPDIR": str(tmp),
                                "LC_ALL": "C",
                                "FIXTURE": str(xdg / "lakeport"),
                                "LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir",
                                "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0",
                            },
                            capture_output=True, text=True, timeout=10,
                        )
                        self.assertEqual(b_cont.returncode, 75, f"build.sh reclaimed live pgid! rc={b_cont.returncode}\n{b_cont.stderr}")
                        self.assertIn("blocked: compile lock timeout", b_cont.stderr)

                    # Now kill the last remaining writer (grandchild) -> contender MUST acquire both locks!
                    os.kill(grand_pid, signal.SIGKILL)
                    self._wait_pid_gone(grand_pid, 5.0)
                    self.assertFalse(self._pid_alive(grand_pid))

                    if backend == "flock":
                        self.assertTrue(check_flock_free(locks / "pure-compile.lock"),
                                        "pure-compile.lock stayed stuck after all writers died")
                        self.assertTrue(check_flock_free(locks / "lean-build.lock"),
                                        "lean-build.lock stayed stuck after all writers died")
                    else:
                        fast_emsdk = sub / "fast-emsdk"
                        (fast_emsdk / "upstream/emscripten").mkdir(parents=True, exist_ok=True)
                        (fast_emsdk / "upstream/bin").mkdir(parents=True, exist_ok=True)
                        fast_emcc = fast_emsdk / "upstream/emscripten/emcc"
                        fast_emcc.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
                        fast_emcc.chmod(0o755)
                        cont_ok = subprocess.run(
                            [str(CLI_BIN), "__test-lock-run-em"],
                            env={**env, "EMSDK": str(fast_emsdk), "LAKEPORT_EMSDK_DIR": str(fast_emsdk),
                                 "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "3"},
                            capture_output=True, text=True, timeout=15,
                        )
                        self.assertEqual(cont_ok.returncode, 0,
                                         f"lockdir contender failed to reclaim after all writers exited: {cont_ok.stderr}")
                finally:
                    for p in (grand_pid, driver_pid, timeout_pgid):
                        if p:
                            try:
                                os.kill(p, signal.SIGKILL)
                            except ProcessLookupError:
                                pass
                    if timeout_pgid:
                        try:
                            os.killpg(timeout_pgid, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
                    if cli_proc.poll() is None:
                        cli_proc.kill()
                        cli_proc.wait(timeout=5)
                    for s in (cli_proc.stdout, cli_proc.stderr):
                        if s:
                            s.close()

    def test_fail_closed_parent_death_before_publish_and_undrained_lockdir(self):
        """Items A & B deterministic subprocess tests:
        1. Parent dies before owner publication / ACK -> child NEVER execs; contender reclaims cleanly.
        2. Owner-publication failure -> child NEVER execs, explicit error, contender succeeds.
        3. Undrained group on lockdir -> pgid metadata & lockdirs retained; CLI & build.sh contenders
           stay excluded while sleeper survives, then reclaim once sleeper dies."""
        sub = self.td / "fail-closed"
        xdg = sub / "xdg"
        locks = xdg / "lakeport/locks"
        locks.mkdir(parents=True, exist_ok=True)
        tmp = sub / "tmp"
        tmp.mkdir()
        task_dir = sub / "task"
        task_dir.mkdir()

        emsdk = sub / "emsdk"
        em_dir = emsdk / "upstream/emscripten"
        em_dir.mkdir(parents=True, exist_ok=True)
        (emsdk / "upstream/bin").mkdir(parents=True, exist_ok=True)
        emcc = em_dir / "emcc"
        emcc.write_text("#!/bin/sh\necho EXECED > \"$1\"\nexit 0\n", encoding="utf-8")
        emcc.chmod(0o755)

        fast_emsdk = sub / "fast-emsdk"
        (fast_emsdk / "upstream/emscripten").mkdir(parents=True, exist_ok=True)
        (fast_emsdk / "upstream/bin").mkdir(parents=True, exist_ok=True)
        fast_emcc = fast_emsdk / "upstream/emscripten/emcc"
        fast_emcc.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        fast_emcc.chmod(0o755)

        base_env = {
            **os.environ,
            "XDG_CACHE_HOME": str(xdg),
            "TMPDIR": str(tmp),
            "LAKEPORT_TASK_DIR": str(task_dir),
            "EMSDK": str(emsdk),
            "LAKEPORT_EMSDK_DIR": str(emsdk),
            "LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir",
            "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "2",
        }

        # 1. Parent dies (SIGKILL) after fork() and BEFORE publication / ACK byte -> child MUST NOT exec!
        exec_marker1 = sub / "must-not-exec-die.txt"
        child_pid_f = sub / "child-die.pid"
        p_die = subprocess.run(
            [str(CLI_BIN), "__test-lock-run-em", str(exec_marker1)],
            env={
                **base_env,
                "LAKEPORT_TEST_DIE_BEFORE_PUBLISH": "1",
                "LAKEPORT_TEST_DIE_MARKER_FILE": str(child_pid_f),
            },
            capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(p_die.returncode, -signal.SIGKILL, f"expected -SIGKILL, got {p_die.returncode}")
        self.assertTrue(child_pid_f.is_file(), "test hook did not fire after fork()")
        forked_child_pid = int(child_pid_f.read_text().strip())
        self._wait_pid_gone(forked_child_pid, 3.0)
        self.assertFalse(self._pid_alive(forked_child_pid), "child stayed alive after parent died before ACK")
        self.assertFalse(exec_marker1.exists(), "child exec'd without ACK after parent died before publish!")
        # Contender reclaims dead CLI's lockdir cleanly (no live pgids were published)
        p_rec1 = subprocess.run(
            [str(CLI_BIN), "__test-lock-run-em"],
            env={**base_env, "EMSDK": str(fast_emsdk), "LAKEPORT_EMSDK_DIR": str(fast_emsdk)},
            capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(p_rec1.returncode, 0, f"contender failed to reclaim after parent died before publish: {p_rec1.stderr}")

        # 2. Owner publication failure -> no exec, explicit error, contender succeeds afterward
        exec_marker2 = sub / "must-not-exec-pubfail.txt"
        p_pub = subprocess.run(
            [str(CLI_BIN), "__test-lock-run-em", str(exec_marker2)],
            env={**base_env, "LAKEPORT_TEST_FAIL_OWNER_PUBLISH": "1"},
            capture_output=True, text=True, timeout=15,
        )
        self.assertNotEqual(p_pub.returncode, 0, "expected error on owner-publication failure")
        self.assertFalse(exec_marker2.exists(), "child exec'd despite owner-publication failure!")
        p_rec2 = subprocess.run(
            [str(CLI_BIN), "__test-lock-run-em"],
            env={**base_env, "EMSDK": str(fast_emsdk), "LAKEPORT_EMSDK_DIR": str(fast_emsdk)},
            capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(p_rec2.returncode, 0, f"contender failed after aborted publish failure: {p_rec2.stderr}")

        # 3. Undrained group on lockdir: sleeper survives in -pgid, drain probe injected as failed ->
        #    pgid metadata & lockdirs MUST be retained so CLI and build.sh contenders stay excluded!
        undr_emsdk = sub / "undr-emsdk"
        (undr_emsdk / "upstream/emscripten").mkdir(parents=True, exist_ok=True)
        (undr_emsdk / "upstream/bin").mkdir(parents=True, exist_ok=True)
        undr_emcc = undr_emsdk / "upstream/emscripten/emcc"
        undr_emcc.write_text(
            "#!/bin/sh\n"
            "/bin/sh -c \"trap '' TERM; echo \\$\\$ > \\\"\\$1\\\"; exec sleep 60\" _ \"$1\" &\n"
            "for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s \"$1\" ] && break; sleep 0.05; done\n"
            "exit 0\n",
            encoding="utf-8",
        )
        undr_emcc.chmod(0o755)
        sleeper_pid_f = sub / "undr-sleeper.pid"
        sleeper_pid = None
        try:
            p_undr = subprocess.run(
                [str(CLI_BIN), "__test-lock-run-em", str(sleeper_pid_f)],
                env={
                    **base_env,
                    "EMSDK": str(undr_emsdk),
                    "LAKEPORT_EMSDK_DIR": str(undr_emsdk),
                    "LAKEPORT_TEST_FAIL_GROUP_DRAIN": "1",
                },
                capture_output=True, text=True, timeout=15,
            )
            self.assertNotEqual(p_undr.returncode, 0, "undrained group unexpectedly exited 0")
            self.assertIn("undrained_process_group", p_undr.stderr)
            self.assertTrue(sleeper_pid_f.is_file(), "undrained sleeper did not start")
            sleeper_pid = int(sleeper_pid_f.read_text().strip())
            self.assertTrue(self._pid_alive(sleeper_pid), "undrained sleeper not alive")
            # Both lockdirs and pgids= metadata MUST have been retained!
            self.assertTrue((locks / "pure-compile.lockdir/owner").is_file(), "pure-compile.lockdir was removed on undrained group!")
            self.assertTrue((locks / "lean-build.lockdir/owner").is_file(), "lean-build.lockdir was removed on undrained group!")
            owner_txt = (locks / "pure-compile.lockdir/owner").read_text(encoding="utf-8")
            self.assertIn(f"pgids={os.getpgid(sleeper_pid)}", owner_txt, f"pgid lost from owner:\n{owner_txt}")

            # Contender CLI and build.sh MUST stay excluded while sleeper survives
            c_excl = subprocess.run(
                [str(CLI_BIN), "__test-lock-run-em"],
                env={**base_env, "EMSDK": str(fast_emsdk), "LAKEPORT_EMSDK_DIR": str(fast_emsdk),
                     "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0"},
                capture_output=True, text=True, timeout=15,
            )
            self.assertEqual(c_excl.returncode, 75, f"CLI contender breached undrained lockdir! {c_excl.stderr}")
            b_drv = make_build_sh_driver(xdg / "lakeport", payload_sh="true\n")
            b_excl = subprocess.run(
                ["bash", str(b_drv)],
                env={
                    "PATH": "/usr/local/bin:/usr/bin:/bin",
                    "HOME": str(sub),
                    "XDG_CACHE_HOME": str(xdg),
                    "TMPDIR": str(tmp),
                    "LC_ALL": "C",
                    "FIXTURE": str(xdg / "lakeport"),
                    "LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir",
                    "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0",
                },
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual(b_excl.returncode, 75, f"build.sh contender breached undrained lockdir! {b_excl.stderr}")

            # Kill sleeper -> ESRCH reached -> contender can now reclaim
            os.kill(sleeper_pid, signal.SIGKILL)
            self._wait_pid_gone(sleeper_pid, 5.0)
            c_ok = subprocess.run(
                [str(CLI_BIN), "__test-lock-run-em"],
                env={**base_env, "EMSDK": str(fast_emsdk), "LAKEPORT_EMSDK_DIR": str(fast_emsdk),
                     "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "3"},
                capture_output=True, text=True, timeout=15,
            )
            self.assertEqual(c_ok.returncode, 0, f"contender failed to reclaim after sleeper exited: {c_ok.stderr}")
        finally:
            if sleeper_pid:
                try:
                    os.kill(sleeper_pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass

    def test_mixed_caller_lockdir_build_sh_and_toolchain(self):
        """Mixed-caller lockdir coordination (darwin/forced-lockdir backend):
        1. build.sh holds lockdir -> Toolchain contender blocks/times out, then acquires on release.
        2. Toolchain holds lockdir -> build.sh contender blocks/times out, then acquires on release."""
        root = self.td / "mixed-lockdir"
        xdg = root / "xdg"
        locks = xdg / "lakeport/locks"
        locks.mkdir(parents=True, exist_ok=True)
        tmp = root / "tmp"
        tmp.mkdir()
        task_dir = root / "task"
        task_dir.mkdir()

        fast_emsdk = root / "fast-emsdk"
        (fast_emsdk / "upstream/emscripten").mkdir(parents=True, exist_ok=True)
        (fast_emsdk / "upstream/bin").mkdir(parents=True, exist_ok=True)
        fast_emcc = fast_emsdk / "upstream/emscripten/emcc"
        fast_emcc.write_text("#!/bin/sh\necho EMCC_OK\nexit 0\n", encoding="utf-8")
        fast_emcc.chmod(0o755)

        hold_emsdk = root / "hold-emsdk"
        (hold_emsdk / "upstream/emscripten").mkdir(parents=True, exist_ok=True)
        (hold_emsdk / "upstream/bin").mkdir(parents=True, exist_ok=True)
        hold_emcc = hold_emsdk / "upstream/emscripten/emcc"
        hold_emcc.write_text(
            "#!/bin/sh\n"
            "touch \"$1\"\n"
            "while [ ! -f \"$2\" ]; do sleep 0.05; done\n"
            "exit 0\n",
            encoding="utf-8",
        )
        hold_emcc.chmod(0o755)

        base_cli_env = {
            **os.environ,
            "XDG_CACHE_HOME": str(xdg),
            "TMPDIR": str(tmp),
            "LAKEPORT_TASK_DIR": str(task_dir),
            "LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir",
        }

        # Direction 1: build.sh holds lockdir -> Toolchain contends
        b_fixture = xdg / "lakeport"
        driver = make_build_sh_driver(b_fixture, payload_sh='eval "$TEST_PAYLOAD_CMD"\n')
        b_held = root / "held.flag"
        b_rel = root / "release.flag"
        b_env = {
            "PATH": "/usr/local/bin:/usr/bin:/bin",
            "HOME": str(root),
            "XDG_CACHE_HOME": str(xdg),
            "TMPDIR": str(tmp),
            "LC_ALL": "C",
            "FIXTURE": str(b_fixture),
            "LAKEPORT_COMPILE_LOCK_BACKEND": "lockdir",
            "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "10",
            "TEST_PAYLOAD_CMD": f"touch '{b_held}'; while [ ! -f '{b_rel}' ]; do sleep 0.05; done",
        }
        b_proc = subprocess.Popen(["bash", str(driver)], env=b_env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            deadline = time.monotonic() + 10.0
            while time.monotonic() < deadline and not b_held.is_file():
                time.sleep(0.05)
            self.assertTrue(b_held.is_file(), "build.sh lockdir holder did not enter critical section")

            # Toolchain contender with wait=0 must fail with 75 (not reclaim live build.sh lockdir)
            r_to = subprocess.run(
                [str(CLI_BIN), "__test-lock-run-em"],
                env={**base_cli_env, "EMSDK": str(fast_emsdk), "LAKEPORT_EMSDK_DIR": str(fast_emsdk),
                     "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0"},
                capture_output=True, text=True, timeout=15,
            )
            self.assertEqual(r_to.returncode, 75, f"Toolchain did not respect build.sh lockdir: {r_to.stderr}")
            self.assertIn("blocked: compile lock timeout", r_to.stderr)

            # Toolchain contender with wait=10 acquires once build.sh releases
            cli_waiter = subprocess.Popen(
                [str(CLI_BIN), "__test-lock-run-em"],
                env={**base_cli_env, "EMSDK": str(fast_emsdk), "LAKEPORT_EMSDK_DIR": str(fast_emsdk),
                     "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "10"},
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            )
            time.sleep(0.25)
            b_rel.write_text("go\n")
            b_out, b_err = b_proc.communicate(timeout=10)
            self.assertEqual(b_proc.returncode, 0, b_err)
            c_out, c_err = cli_waiter.communicate(timeout=15)
            self.assertEqual(cli_waiter.returncode, 0, c_err)
            self.assertIn("EMCC_OK", c_out)
        finally:
            b_rel.write_text("go\n")
            if b_proc.poll() is None:
                b_proc.kill()
                b_proc.wait(timeout=5)
            for s in (b_proc.stdout, b_proc.stderr):
                if s:
                    s.close()

        # Direction 2: Toolchain holds lockdir -> build.sh contends
        c_held = root / "cli-held.flag"
        c_rel = root / "cli-rel.flag"
        c_proc = subprocess.Popen(
            [str(CLI_BIN), "__test-lock-run-em", str(c_held), str(c_rel)],
            env={**base_cli_env, "EMSDK": str(hold_emsdk), "LAKEPORT_EMSDK_DIR": str(hold_emsdk),
                 "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "10"},
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        try:
            deadline = time.monotonic() + 10.0
            while time.monotonic() < deadline and not c_held.is_file():
                time.sleep(0.05)
            self.assertTrue(c_held.is_file(), "Toolchain lockdir holder did not enter critical section")

            # build.sh contender with wait=0 must fail with 75 (not reclaim live Toolchain lockdir)
            b_to = subprocess.run(
                ["bash", str(driver)],
                env={**b_env, "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "0", "TEST_PAYLOAD_CMD": "true"},
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual(b_to.returncode, 75, f"build.sh did not respect Toolchain lockdir: {b_to.stderr}")
            self.assertIn("blocked: compile lock timeout", b_to.stderr)

            # build.sh contender with wait=10 acquires once Toolchain releases
            b_ran = root / "bsh-after-cli.flag"
            b_waiter = subprocess.Popen(
                ["bash", str(driver)],
                env={**b_env, "LAKEPORT_COMPILE_LOCK_WAIT_SEC": "10", "TEST_PAYLOAD_CMD": f"touch '{b_ran}'"},
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            )
            time.sleep(0.25)
            c_rel.write_text("go\n")
            c_out2, c_err2 = c_proc.communicate(timeout=15)
            self.assertEqual(c_proc.returncode, 0, c_err2)
            bw_out, bw_err = b_waiter.communicate(timeout=15)
            self.assertEqual(b_waiter.returncode, 0, bw_err)
            self.assertTrue(b_ran.is_file(), "build.sh waiter did not execute after Toolchain released lockdir")
        finally:
            c_rel.write_text("go\n")
            if c_proc.poll() is None:
                c_proc.kill()
                c_proc.wait(timeout=5)
            for s in (c_proc.stdout, c_proc.stderr):
                if s:
                    s.close()


if __name__ == "__main__":
    unittest.main()
