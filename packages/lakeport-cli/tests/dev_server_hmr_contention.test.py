#!/usr/bin/env python3
"""HMR under compile-lock contention (spec item 12).

Uses an isolated XDG_CACHE_HOME lock directory so it never contends with host builds:
1. Starts `lakeport dev --platform web` on a disposable copy of a tiny Counter app.
2. Holds the private `pure-compile.lock` and triggers an edit with a short wait budget:
   - verifies HTTP stays interactive and the old generation stays active (no unproved gen activated);
   - verifies wait timeout retains the current generation and records an explicit diagnostic.
3. Releases the private lock and edits again:
   - verifies the next edit recovers normally and publishes the updated generation.
4. Holds the private `lean-build.lock` (leaving `pure-compile.lock` free), triggers an edit with
   a long wait budget, and cancels the dev server mid-wait:
   - verifies clean shutdown with no orphan holder child and no retained first lock.

Usage: dev_server_hmr_contention.test.py <lakeport-binary> <task-dir>
"""
from __future__ import annotations

import fcntl
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import urllib.request


def make_counter_app(app: Path) -> None:
    (app / "src").mkdir(parents=True, exist_ok=True)
    (app / "lakefile.toml").write_text(
        'name = "hmrlock"\ndefaultTargets = ["App"]\n\n'
        '[[lean_lib]]\nname = "App"\nsrcDir = "src"\nroots = ["App"]\n\n'
        '[lakeport]\nentry = "App"\n',
        encoding="utf-8",
    )
    (app / "src/App.lp").write_text(
        "import LakeportStyle.App\n"
        "namespace App\n"
        "open LakeportStyle\n"
        "def view (_ : Unit) : StyledView Empty Unit :=\n"
        "  <div><h1>Counter</h1></div>\n"
        "def app : StyledApp Unit Empty Empty Unit Empty where\n"
        "  initial := fun _ => ()\n"
        "  view := view\n"
        "  handleEvent := fun _ ev _ => nomatch ev\n"
        "  edit := fun _ _ _ => none\n"
        "  message := fun _ msg => nomatch msg\n"
        "  decodeNamed := fun _ _ => .error (.codec .badTag)\n"
        "  commandImage := fun _ cmd => nomatch cmd\n"
        "  appCommit := fun _ => 1\n"
        "  descriptor := \"hmrlock/1\"\n"
        "end App\n",
        encoding="utf-8",
    )


def check_flock_free(lock_path: Path) -> bool:
    r = subprocess.run(["/usr/bin/flock", "-n", "-E", "75", str(lock_path), "-c", "true"],
                       capture_output=True, text=True)
    return r.returncode == 0


def main() -> None:
    cli = Path(sys.argv[1]).resolve()
    task = Path(sys.argv[2]).resolve()
    work = task / "hmr-contention"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    app = work / "app"
    make_counter_app(app)
    (work / "tmp").mkdir()
    xdg = work / "xdg"
    locks_dir = xdg / "lakeport/locks"
    locks_dir.mkdir(parents=True)
    pure_lock = locks_dir / "pure-compile.lock"
    lean_lock = locks_dir / "lean-build.lock"

    def run_server(wait_sec: int, suffix: str):
        port_file = work / f"port-{suffix}"
        stop_file = work / f"stop-{suffix}"
        log = work / f"dev-{suffix}.log"
        env = dict(
            os.environ,
            XDG_CACHE_HOME=str(xdg),
            TMPDIR=str(work / "tmp"),
            LAKEPORT_TASK_DIR=str(work / "target"),
            LAKEPORT_DISABLE_MCP="1",
            LAKEPORT_DEV_POLL_MS="100",
            LAKEPORT_COMPILE_LOCK_WAIT_SEC=str(wait_sec),
        )
        proc = subprocess.Popen(
            [
                str(cli), "dev", ".", "--platform", "web", "--host", "127.0.0.1", "--port", "0",
                "--ready-port-file", str(port_file), "--stop-flag-file", str(stop_file), "--no-mcp",
            ],
            cwd=app,
            env=env,
            stdout=open(log, "w"),
            stderr=subprocess.STDOUT,
        )
        return proc, port_file, stop_file, log

    def wait_for(proc, pred, secs: float, what: str) -> None:
        end = time.monotonic() + secs
        while time.monotonic() < end:
            if proc.poll() is not None:
                raise AssertionError(f"dev server exited ({proc.returncode}) while waiting for {what}")
            if pred():
                return
            time.sleep(0.1)
        raise AssertionError(f"timeout waiting for {what}")

    def stop_server(proc, stop_file: Path, timeout_s: float = 30.0) -> None:
        stop_file.write_text("stop\n")
        try:
            proc.wait(timeout=timeout_s)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=5)
            raise AssertionError(f"dev server did not stop within {timeout_s}s")

    # Phase 1: contention timeout retains old gen + diagnostic, then recovery on next edit
    proc, port_file, stop_file, log = run_server(wait_sec=2, suffix="p1")
    try:
        wait_for(proc, lambda: port_file.exists() and bool(port_file.read_text().strip()), 600, "initial dev build")
        origin = f"http://127.0.0.1:{port_file.read_text().strip()}"

        def probe() -> float:
            t0 = time.monotonic()
            with urllib.request.urlopen(origin + "/index.html", timeout=5) as r:
                body = r.read()
                assert b"<!doctype html>" in body.lower() or b"<html" in body.lower()
            return time.monotonic() - t0

        probe()
        counter = app / "src/App.lp"
        original = counter.read_text()
        candidates0 = log.read_text(errors="replace").count("[hmr] web candidate")

        # Hold pure-compile.lock while editing -> server stays responsive, times out with explicit diagnostic
        with pure_lock.open("w") as lf:
            fcntl.flock(lf, fcntl.LOCK_EX | fcntl.LOCK_NB)
            counter.write_text(original.replace("<h1>Counter</h1>", "<h1>Counter blocked</h1>"))
            latencies = []
            t_edit = time.monotonic()
            while "blocked: compile lock timeout" not in log.read_text(errors="replace"):
                if time.monotonic() - t_edit > 30:
                    raise AssertionError("did not observe blocked: compile lock timeout in dev log:\n" + log.read_text(errors="replace"))
                latencies.append(probe())
                time.sleep(0.15)
            fcntl.flock(lf, fcntl.LOCK_UN)

        assert latencies and max(latencies) < 2.0, f"HTTP blocked under contention: worst {max(latencies):.2f}s"
        assert log.read_text(errors="replace").count("[hmr] web candidate") == candidates0, \
            "unproved/blocked generation was erroneously activated"
        with urllib.request.urlopen(origin + "/_lakeport/bench-telemetry", timeout=5) as r:
            bt = json.loads(r.read().decode("utf-8"))
        assert bt["lastRebuild"]["ok"] is False and bt["lastRebuild"]["kind"] == "lock-timeout", bt

        # Release done: next edit must recover normally and publish a new generation
        counter.write_text(original.replace("<h1>Counter</h1>", "<h1>Counter recovered</h1>"))
        wait_for(
            proc,
            lambda: log.read_text(errors="replace").count("[hmr] web candidate") >= candidates0 + 1,
            600,
            "recovered HMR candidate",
        )
        probe()
    finally:
        stop_server(proc, stop_file)

    # Phase 2: cancelling dev server mid-wait (lock0 acquired, lock1 busy) leaves no orphan holder and no retained lock0
    proc2, port_file2, stop_file2, log2 = run_server(wait_sec=60, suffix="p2")
    try:
        wait_for(proc2, lambda: port_file2.exists() and bool(port_file2.read_text().strip()), 600, "phase2 dev build")
        counter = app / "src/App.lp"
        cur = counter.read_text()
        with lean_lock.open("w") as lf1:
            fcntl.flock(lf1, fcntl.LOCK_EX | fcntl.LOCK_NB)
            counter.write_text(cur.replace("<h1>Counter recovered</h1>", "<h1>Counter cancel</h1>"))
            # Wait until dev server's background rebuild acquires pure-compile.lock and blocks on lean-build.lock
            deadline = time.monotonic() + 30
            while time.monotonic() < deadline:
                if not check_flock_free(pure_lock):
                    break
                time.sleep(0.1)
            assert not check_flock_free(pure_lock), "dev server did not enter mid-wait holding pure-compile.lock"
            t_cancel = time.monotonic()
            stop_server(proc2, stop_file2, timeout_s=15.0)
            cancel_s = time.monotonic() - t_cancel
            fcntl.flock(lf1, fcntl.LOCK_UN)
        assert cancel_s < 10.0, f"dev server cancellation took too long ({cancel_s:.2f}s)"
        assert check_flock_free(pure_lock), "first lock (pure-compile.lock) retained after dev server cancellation!"
        orphan = subprocess.run(
            ["/bin/sh", "-c", "ps -eo args= | grep -F \"$1\" | grep -v grep || true", "_", str(pure_lock)],
            capture_output=True, text=True,
        )
        assert not orphan.stdout.strip(), f"orphan holder child left behind: {orphan.stdout}"
    finally:
        if proc2.poll() is None:
            stop_server(proc2, stop_file2)

    print("PASS HMR under compile-lock contention: old gen retained, explicit diagnostic on timeout, recovery on release, clean cancellation")


if __name__ == "__main__":
    main()
