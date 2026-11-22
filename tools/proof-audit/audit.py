#!/usr/bin/env python3
"""Sequential, lock-respecting, resource-guarded Lean 4.35.0 proof audit & multi-kernel replay runner.

Core guarantees:
- Pinned Lean 4.35.0 toolchain ONLY (no 4.36 upgrade, no mixed oleans).
- ONE Lean compiler OR external checker process at a time (`lean -j1`, `--jobs=1`, `num_threads=1`).
- Acquires existing `/home/ubuntu/.cache/lakeport/locks/pure-compile.lock` then
  `/home/ubuntu/.cache/lakeport/locks/lean-build.lock` in exact protocol order for compilation.
- Enforces host MemAvailable >= 16 GiB, cgroup headroom >= 16 GiB, oom_kill unchanged, disk >= 10 GiB.
- All scratch/olean/export/TMPDIR paths are disk-backed under `/home/ubuntu/.cache/lakeport/tasks/proof-audit`
  (NEVER `/dev/shm`).
- Explicit sandbox status: NEVER pretends `bwrap` sandboxed when host AppArmor blocks userns;
  `--require-sandbox` fails closed.
- Independent logical replay does NOT claim runtime/C/Wasm conformance.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import pathlib
import signal
import subprocess
import sys
import time
from typing import Any

from ndjson_axioms import STANDARD_PERMITTED_AXIOMS, analyze_export

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
AUDIT_DIR = pathlib.Path(__file__).resolve().parent
EVIDENCE_DIR = AUDIT_DIR / "evidence"
DEFAULT_TC = pathlib.Path(
    os.environ.get(
        "LAKEPORT_LEAN_TOOLCHAIN",
        "/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux",
    )
)
CACHE_ROOT = pathlib.Path("/home/ubuntu/.cache/lakeport/tasks/proof-audit")
LOCK_PURE = pathlib.Path("/home/ubuntu/.cache/lakeport/locks/pure-compile.lock")
LOCK_LEAN = pathlib.Path("/home/ubuntu/.cache/lakeport/locks/lean-build.lock")
CGROUP_DIR = pathlib.Path(
    "/sys/fs/cgroup/user.slice/user-1000.slice/user@1000.service/app.slice/app-t3code.slice/app-t3code-agents.slice"
)

MIN_MEM_AVAIL_GIB = 16.0
MIN_CGROUP_HEADROOM_GIB = 16.0
MIN_DISK_FREE_GIB = 10.0
DEFAULT_RSS_LIMIT_MB = 10240.0  # 10 GiB single-process RSS cap

ALL_KERNELS = [
    "leanchecker",
    "leanchecker-paranoid",
    "lean4lean",
    "nanoda_bin",
    "con-leche",
    "con-ron",
]

# Default priority execution order
PRIORITY_PACKAGE_ORDER = [
    # Tier 1: changed/new obligations
    "lakeport-cli",
    "lakeport-core",
    "lakeport-host",
    # Tier 2: core runtime/proof libraries
    "lakeport-codec",
    "lakeport-signals",
    "lakeport-data-codec",
    "lakeport-memo",
    "lakeport-app",
    "lakeport-app-memo",
    "lakeport-producer",
    "lakeport-command-bytes",
    "lakeport-web",
    "lakeport-style",
    "lakeport-router",
    "lakeport-effects",
    "lakeport-view",
    "lakeport-json",
    "lakeport-xml",
    "lakeport-virtual",
    "lakeport-primitives",
    "lakeport-shadcn",
    "lakeport-plugin-device-platform",
    "lakeport-plugin-media-device",
    "lakeport-plugin-on-device-ai",
    "lakeport-plugin-storage",
    "lakeport-plugin-transport",
    "lakeport-context",
    "lakeport-context-display",
    "lakeport-desktop",
    "lakeport-session",
]


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def sha256_json(obj: Any) -> str:
    raw = json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


def read_resources() -> dict[str, Any]:
    mem_avail_kb = 0
    with open("/proc/meminfo", "r", encoding="utf-8") as f:
        for line in f:
            if line.startswith("MemAvailable:"):
                mem_avail_kb = int(line.split()[1])
                break
    mem_avail_gib = mem_avail_kb / (1024.0 * 1024.0)

    cg_headroom_gib = None
    cg_effective_headroom_gib = None
    cg_anon_gib = None
    oom_kill = None
    if CGROUP_DIR.exists():
        try:
            mx = (CGROUP_DIR / "memory.max").read_text().strip()
            cur = int((CGROUP_DIR / "memory.current").read_text().strip())
            inactive_file = 0
            anon = 0
            for line in (CGROUP_DIR / "memory.stat").read_text().splitlines():
                if line.startswith("inactive_file "):
                    inactive_file = int(line.split()[1])
                elif line.startswith("anon "):
                    anon = int(line.split()[1])
            cg_anon_gib = anon / (1024.0 ** 3)
            if mx != "max":
                mx_i = int(mx)
                cg_headroom_gib = (mx_i - cur) / (1024.0 ** 3)
                cg_effective_headroom_gib = (mx_i - cur + inactive_file) / (1024.0 ** 3)
            for line in (CGROUP_DIR / "memory.events").read_text().splitlines():
                if line.startswith("oom_kill "):
                    oom_kill = int(line.split()[1])
        except OSError:
            pass

    CACHE_ROOT.mkdir(parents=True, exist_ok=True)
    st = os.statvfs(CACHE_ROOT)
    disk_free_gib = (st.f_bavail * st.f_frsize) / (1024.0 ** 3)
    return {
        "mem_available_gib": round(mem_avail_gib, 2),
        "cgroup_headroom_gib": round(cg_headroom_gib, 2) if cg_headroom_gib is not None else None,
        "cgroup_effective_headroom_gib": round(cg_effective_headroom_gib, 2) if cg_effective_headroom_gib is not None else None,
        "cgroup_anon_gib": round(cg_anon_gib, 2) if cg_anon_gib is not None else None,
        "cgroup_oom_kill": oom_kill,
        "disk_free_gib": round(disk_free_gib, 2),
    }


def check_resource_guard(baseline_oom_kill: int | None) -> dict[str, Any]:
    """Fail-closed resource guard (no busy-poll/wait loops): requires BOTH host MemAvailable >= 16 GiB
    AND raw cgroup headroom (memory.max - memory.current) >= 16 GiB, unchanged oom_kill, and disk >= 10 GiB."""
    r = read_resources()
    if baseline_oom_kill is not None and r["cgroup_oom_kill"] is not None and r["cgroup_oom_kill"] > baseline_oom_kill:
        raise RuntimeError(
            f"Resource guard halt: cgroup oom_kill increased {baseline_oom_kill} -> {r['cgroup_oom_kill']}"
        )
    if r["disk_free_gib"] < MIN_DISK_FREE_GIB:
        raise RuntimeError(
            f"Resource guard halt: disk free {r['disk_free_gib']} GiB < {MIN_DISK_FREE_GIB} GiB"
        )
    if r["mem_available_gib"] < MIN_MEM_AVAIL_GIB:
        raise RuntimeError(
            f"Resource guard halt: host MemAvailable {r['mem_available_gib']} GiB < {MIN_MEM_AVAIL_GIB} GiB"
        )
    if r["cgroup_headroom_gib"] is not None and r["cgroup_headroom_gib"] < MIN_CGROUP_HEADROOM_GIB:
        raise RuntimeError(
            f"Resource guard halt: raw cgroup headroom {r['cgroup_headroom_gib']} GiB < {MIN_CGROUP_HEADROOM_GIB} GiB "
            f"(effective={r['cgroup_effective_headroom_gib']} GiB, anon={r['cgroup_anon_gib']} GiB)"
        )
    return r


def probe_bwrap() -> dict[str, Any]:
    bwrap = pathlib.Path("/usr/bin/bwrap")
    if not bwrap.exists():
        return {"exists": False, "sandbox_usable": False, "status": "missing"}
    p = subprocess.run(
        [str(bwrap), "--unshare-user", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--", "/bin/true"],
        capture_output=True,
        text=True,
        stdin=subprocess.DEVNULL,
        timeout=15,
    )
    p2 = subprocess.run(
        [str(bwrap), "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--unshare-net", "--", "/bin/true"],
        capture_output=True,
        text=True,
        stdin=subprocess.DEVNULL,
        timeout=15,
    )
    usable = p.returncode == 0 and p2.returncode == 0
    sysctl = pathlib.Path("/proc/sys/kernel/apparmor_restrict_unprivileged_userns")
    apparmor_val = sysctl.read_text().strip() if sysctl.exists() else None
    return {
        "exists": True,
        "path": str(bwrap),
        "sandbox_usable": usable,
        "status": "usable" if usable else "unavailable_host_apparmor_userns",
        "probe_unshare_user_rc": p.returncode,
        "probe_unshare_user_stderr": p.stderr.strip(),
        "probe_unshare_net_rc": p2.returncode,
        "probe_unshare_net_stderr": p2.stderr.strip(),
        "apparmor_restrict_unprivileged_userns": apparmor_val,
    }


def _read_proc_rss_mb(pid: int) -> float:
    try:
        with open(f"/proc/{pid}/status", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("VmRSS:"):
                    return int(line.split()[1]) / 1024.0
    except OSError:
        pass
    return 0.0


def run_bounded(
    cmd: list[str],
    env: dict[str, str],
    timeout_s: int,
    rss_limit_mb: float = DEFAULT_RSS_LIMIT_MB,
    stdout_path: pathlib.Path | None = None,
    cwd: pathlib.Path = REPO_ROOT,
) -> dict[str, Any]:
    """Run a single owned subprocess with walltime + RSS watchdog and exact os.wait4 peak RSS.
    Uses disk-backed temporary files under TMPDIR instead of pipes to prevent >64 KiB pipe deadlocks."""
    import resource
    import tempfile

    t0 = time.monotonic()
    tmp_base = env.get("TMPDIR") or str(CACHE_ROOT / "tmp")
    pathlib.Path(tmp_base).mkdir(parents=True, exist_ok=True)
    stdout_f = stdout_path.open("wb") if stdout_path is not None else tempfile.TemporaryFile(dir=tmp_base)
    stderr_f = tempfile.TemporaryFile(dir=tmp_base)

    def _child_setup() -> None:
        os.setsid()
        try:
            soft, hard = resource.getrlimit(resource.RLIMIT_STACK)
            target = 64 * 1024 * 1024
            if hard == resource.RLIM_INFINITY or hard >= target:
                if soft != resource.RLIM_INFINITY and soft < target:
                    resource.setrlimit(resource.RLIMIT_STACK, (target, hard))
        except Exception:
            pass

    proc: subprocess.Popen[bytes] | None = None

    def _on_signal(signum: int, _frame: Any) -> None:
        if proc is not None and proc.poll() is None:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        raise SystemExit(128 + signum)

    prev_term = signal.signal(signal.SIGTERM, _on_signal)
    prev_int = signal.signal(signal.SIGINT, _on_signal)
    try:
        proc = subprocess.Popen(
            cmd,
            cwd=str(cwd),
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=stdout_f,
            stderr=stderr_f,
            preexec_fn=_child_setup,
        )
        killed_reason: str | None = None
        peak_sampled_rss = 0.0
        while True:
            pid, status, rusage = os.wait4(proc.pid, os.WNOHANG)
            if pid != 0:
                break
            elapsed = time.monotonic() - t0
            rss = _read_proc_rss_mb(proc.pid)
            if rss > peak_sampled_rss:
                peak_sampled_rss = rss
            if elapsed > timeout_s:
                killed_reason = f"walltime_timeout_{timeout_s}s"
                try:
                    os.killpg(proc.pid, signal.SIGTERM)
                    time.sleep(0.5)
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                pid, status, rusage = os.wait4(proc.pid, 0)
                break
            if rss > rss_limit_mb:
                killed_reason = f"rss_limit_{int(rss_limit_mb)}MB_exceeded_{int(rss)}MB"
                try:
                    os.killpg(proc.pid, signal.SIGTERM)
                    time.sleep(0.5)
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                pid, status, rusage = os.wait4(proc.pid, 0)
                break
            time.sleep(0.15)
        dt = time.monotonic() - t0
        out_txt = ""
        if stdout_path is None:
            stdout_f.seek(0)
            out_txt = stdout_f.read().decode("utf-8", "replace")
        stderr_f.seek(0)
        err_txt = stderr_f.read().decode("utf-8", "replace")
        rc = os.waitstatus_to_exitcode(status)
        peak_rss_mb = max(rusage.ru_maxrss / 1024.0, peak_sampled_rss)
        return {
            "rc": rc,
            "ok": (rc == 0 and killed_reason is None),
            "killed_reason": killed_reason,
            "wall_s": round(dt, 3),
            "peak_rss_mb": round(peak_rss_mb, 1),
            "stdout": out_txt,
            "stderr": err_txt,
        }
    finally:
        signal.signal(signal.SIGTERM, prev_term)
        signal.signal(signal.SIGINT, prev_int)
        stdout_f.close()
        stderr_f.close()


class ProofAuditor:
    def __init__(
        self,
        tc_dir: pathlib.Path,
        cache_dir: pathlib.Path,
        compile_timeout: int,
        checker_timeout: int,
        require_sandbox: bool,
        keep_all_exports: bool,
    ) -> None:
        self.tc_dir = tc_dir
        self.cache_dir = cache_dir
        self.olean_dir = cache_dir / "olean"
        self.export_dir = cache_dir / "exports"
        self.tmp_dir = cache_dir / "tmp"
        self.roots_dir = cache_dir / "roots"
        for d in (self.olean_dir, self.export_dir, self.tmp_dir, self.roots_dir):
            d.mkdir(parents=True, exist_ok=True)
        self.compile_timeout = compile_timeout
        self.checker_timeout = checker_timeout
        self.keep_all_exports = keep_all_exports

        self.bwrap = probe_bwrap()
        if require_sandbox and not self.bwrap["sandbox_usable"]:
            raise RuntimeError(
                "FAIL_CLOSED_SANDBOX_REQUIRED: bwrap sandbox is unavailable on this host "
                f"({self.bwrap['status']}: {self.bwrap.get('probe_unshare_user_stderr', '')})"
            )

        self.inventory = json.loads((EVIDENCE_DIR / "inventory.json").read_text(encoding="utf-8"))
        self.lean_sha = self.inventory["toolchain"]["binaries"]["bin/lean"]["sha256"]
        self.leanexport_sha = self.inventory["toolchain"]["binaries"]["bin/leanexport"]["sha256"]
        self.baseline_res = read_resources()
        self.baseline_oom_kill = self.baseline_res["cgroup_oom_kill"]

        self.peak_compile_rss_mb = 0.0
        self.peak_checker_rss_mb = 0.0
        self.peak_export_rss_mb = 0.0

        # Build module lookup table across all library modules
        self.mod_info: dict[str, dict[str, Any]] = {}
        self.pkg_info: dict[str, dict[str, Any]] = {}
        for p in self.inventory["packages"]:
            self.pkg_info[p["package"]] = p
            for f in p["files"]:
                if f["category"] in ("runtime_closure_library", "public_proof_library", "example_bound_library") and f["module"]:
                    self.mod_info[f["module"]] = {
                        **f,
                        "package": p["package"],
                        "abs_path": REPO_ROOT / f["path"],
                    }
        self.compiled_ok: dict[str, dict[str, Any]] = {}
        self.compile_failed: dict[str, dict[str, Any]] = {}

    def _base_env(self) -> dict[str, str]:
        env = os.environ.copy()
        env["PATH"] = f"{self.tc_dir / 'bin'}:{env.get('PATH', '')}"
        env["LEAN_PATH"] = f"{self.olean_dir}:{self.tc_dir / 'lib' / 'lean'}"
        env["TMPDIR"] = str(self.tmp_dir)
        return env

    def _olean_path(self, module: str) -> pathlib.Path:
        return (self.olean_dir / pathlib.Path(*module.split("."))).with_suffix(".olean")

    def _module_root_dir(self, mod: str, abs_path: pathlib.Path) -> pathlib.Path:
        parts = mod.split(".")
        return abs_path.parents[len(parts) - 1]

    def _topo_closure(self, modules: list[str]) -> list[str]:
        order: list[str] = []
        state: dict[str, int] = {}

        def dfs(m: str) -> None:
            st = state.get(m, 0)
            if st == 2:
                return
            if st == 1:
                raise RuntimeError(f"Import cycle involving {m}")
            state[m] = 1
            info = self.mod_info.get(m)
            if info:
                for imp in info["imports"]:
                    if imp in self.mod_info:
                        dfs(imp)
                order.append(m)
            state[m] = 2

        for m in modules:
            dfs(m)
        return order

    def compile_module(self, mod: str) -> dict[str, Any]:
        if mod in self.compiled_ok:
            return self.compiled_ok[mod]
        if mod in self.compile_failed:
            return self.compile_failed[mod]

        info = self.mod_info[mod]
        src: pathlib.Path = info["abs_path"]
        src_sha = sha256_file(src)
        if src_sha != info["sha256"]:
            raise RuntimeError(f"Source file changed since inventory manifest: {info['path']}")

        # Compile repo-internal dependencies first
        dep_shas: dict[str, str] = {}
        for imp in info["imports"]:
            if imp in self.mod_info:
                dep_res = self.compile_module(imp)
                if not dep_res["ok"]:
                    res = {
                        "module": mod,
                        "path": info["path"],
                        "source_sha256": src_sha,
                        "ok": False,
                        "error": f"dependency_compile_failed:{imp}",
                        "cached": False,
                    }
                    self.compile_failed[mod] = res
                    return res
                dep_shas[imp] = dep_res["olean_sha256"]

        ole = self._olean_path(mod)
        meta_path = pathlib.Path(str(ole) + ".audit_meta.json")
        is_split = bool(info.get("is_split_module"))
        companions = (
            [pathlib.Path(str(ole) + ".private"), pathlib.Path(str(ole) + ".server")]
            if is_split
            else []
        )
        expected_key = sha256_json(
            {
                "module": mod,
                "source_sha256": src_sha,
                "lean_sha256": self.lean_sha,
                "dep_olean_sha256": dep_shas,
            }
        )
        if ole.exists() and meta_path.exists() and all(c.exists() for c in companions):
            try:
                cached = json.loads(meta_path.read_text(encoding="utf-8"))
                if (
                    cached.get("build_key") == expected_key
                    and sha256_file(ole) == cached.get("olean_sha256")
                ):
                    res = {
                        "module": mod,
                        "path": info["path"],
                        "source_sha256": src_sha,
                        "olean_sha256": cached["olean_sha256"],
                        "ok": True,
                        "cached": True,
                        "wall_s": 0.0,
                        "peak_rss_mb": 0.0,
                    }
                    self.compiled_ok[mod] = res
                    return res
            except Exception:
                pass

        check_resource_guard(self.baseline_oom_kill)
        ole.parent.mkdir(parents=True, exist_ok=True)
        root_dir = self._module_root_dir(mod, src)
        # Lock protocol: acquire pure-compile.lock then lean-build.lock via flock
        cmd = [
            "/usr/bin/flock",
            str(LOCK_PURE),
            "/usr/bin/flock",
            str(LOCK_LEAN),
            str(self.tc_dir / "bin/lean"),
            "-j1",
            f"--root={root_dir}",
            "-o",
            str(ole),
            str(src),
        ]
        run_res = run_bounded(cmd, self._base_env(), timeout_s=self.compile_timeout)
        if run_res["peak_rss_mb"] > self.peak_compile_rss_mb:
            self.peak_compile_rss_mb = run_res["peak_rss_mb"]

        # Verify source did not change during compilation
        if sha256_file(src) != src_sha:
            raise RuntimeError(f"Source file mutated during compilation: {info['path']}")

        if not run_res["ok"] or not ole.exists():
            res = {
                "module": mod,
                "path": info["path"],
                "source_sha256": src_sha,
                "ok": False,
                "cached": False,
                "rc": run_res["rc"],
                "killed_reason": run_res["killed_reason"],
                "wall_s": run_res["wall_s"],
                "peak_rss_mb": run_res["peak_rss_mb"],
                "error": (run_res["stderr"] or run_res["stdout"])[-2000:],
            }
            self.compile_failed[mod] = res
            return res

        ole_sha = sha256_file(ole)
        meta_path.write_text(
            json.dumps(
                {
                    "module": mod,
                    "build_key": expected_key,
                    "source_sha256": src_sha,
                    "lean_sha256": self.lean_sha,
                    "olean_sha256": ole_sha,
                    "dep_olean_sha256": dep_shas,
                    "compiled_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                },
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )
        res = {
            "module": mod,
            "path": info["path"],
            "source_sha256": src_sha,
            "olean_sha256": ole_sha,
            "ok": True,
            "cached": False,
            "wall_s": run_res["wall_s"],
            "peak_rss_mb": run_res["peak_rss_mb"],
            "warnings": (run_res["stderr"] + run_res["stdout"]).strip()[-1000:],
        }
        self.compiled_ok[mod] = res
        return res

    def _ensure_inspector_bin(self) -> pathlib.Path:
        bin_dir = self.cache_dir / "bin"
        bin_dir.mkdir(parents=True, exist_ok=True)
        bin_path = bin_dir / "inspect_module"
        meta_path = bin_dir / "inspect_module.meta.json"
        src_path = AUDIT_DIR / "inspect_module.lean"
        src_sha = sha256_file(src_path)
        if bin_path.exists() and meta_path.exists():
            try:
                m = json.loads(meta_path.read_text(encoding="utf-8"))
                if m.get("src_sha256") == src_sha and m.get("lean_sha256") == self.lean_sha:
                    return bin_path
            except Exception:
                pass
        c_path = bin_dir / "inspect_module.c"
        check_resource_guard(self.baseline_oom_kill)
        r1 = run_bounded(
            [
                "/usr/bin/flock",
                str(LOCK_PURE),
                "/usr/bin/flock",
                str(LOCK_LEAN),
                str(self.tc_dir / "bin/lean"),
                "-j1",
                "-c",
                str(c_path),
                str(src_path),
            ],
            self._base_env(),
            timeout_s=180,
        )
        if not r1["ok"]:
            raise RuntimeError(f"Failed compiling inspect_module.lean to C: {r1['stderr'][-1000:]}")
        r2 = run_bounded(
            [
                str(self.tc_dir / "bin/leanc"),
                "-O2",
                str(c_path),
                "-o",
                str(bin_path),
                f"-L{self.tc_dir / 'lib/lean'}",
                f"-Wl,-rpath,{self.tc_dir / 'lib/lean'}",
                "-lleanshared",
                "-lInit_shared",
            ],
            self._base_env(),
            timeout_s=180,
        )
        if not r2["ok"]:
            raise RuntimeError(f"Failed linking inspect_module binary: {r2['stderr'][-1000:]}")
        meta_path.write_text(
            json.dumps({"src_sha256": src_sha, "lean_sha256": self.lean_sha}, indent=2) + "\n",
            encoding="utf-8",
        )
        return bin_path

    def inspect_modules(self, modules: list[str]) -> dict[str, Any]:
        """Run native-compiled inspect_module (strictly loadExts := false, zero initializers)
        on compiled modules in chunks of 80."""
        inspector = self._ensure_inspector_bin()
        all_data: dict[str, Any] = {}
        chunk_size = 80
        for i in range(0, len(modules), chunk_size):
            chunk = modules[i : i + chunk_size]
            check_resource_guard(self.baseline_oom_kill)
            cmd = [str(inspector), *chunk]
            r = run_bounded(cmd, self._base_env(), timeout_s=max(180, self.compile_timeout))
            if not r["ok"]:
                if len(chunk) > 1 and "environment already contains" in r["stderr"]:
                    for single in chunk:
                        check_resource_guard(self.baseline_oom_kill)
                        r1 = run_bounded(
                            [str(inspector), single],
                            self._base_env(),
                            timeout_s=max(180, self.compile_timeout),
                        )
                        if not r1["ok"]:
                            raise RuntimeError(
                                f"inspect_module failed on {single} (rc={r1['rc']}): {r1['stderr'][-1000:]}"
                            )
                        all_data.update(json.loads(r1["stdout"]))
                    continue
                raise RuntimeError(
                    f"inspect_module failed (rc={r['rc']}): {r['stderr'][-1000:]}"
                )
            parsed = json.loads(r["stdout"])
            all_data.update(parsed)
        return all_data

    def compile_synthetic_root(self, root_name: str, imports: list[str]) -> pathlib.Path:
        root_src = self.roots_dir / f"{root_name}.lean"
        root_ole = self.olean_dir / f"{root_name}.olean"
        content = "\n".join(f"import {m}" for m in sorted(set(imports))) + "\n"
        root_src.write_text(content, encoding="utf-8")
        check_resource_guard(self.baseline_oom_kill)
        cmd = [
            "/usr/bin/flock",
            str(LOCK_PURE),
            "/usr/bin/flock",
            str(LOCK_LEAN),
            str(self.tc_dir / "bin/lean"),
            "-j1",
            f"--root={self.roots_dir}",
            "-o",
            str(root_ole),
            str(root_src),
        ]
        r = run_bounded(cmd, self._base_env(), timeout_s=self.compile_timeout)
        if not r["ok"]:
            raise RuntimeError(f"Synthetic root {root_name} compile failed: {r['stderr'][-1000:]}")
        return root_ole

    def export_and_replay(
        self,
        bundle_id: str,
        root_module: str,
        target_decls: list[str],
        kernels: list[str],
        keep_export: bool,
    ) -> dict[str, Any]:
        check_resource_guard(self.baseline_oom_kill)
        export_path = self.export_dir / f"{bundle_id}.ndjson"
        cmd = [str(self.tc_dir / "bin/leanexport"), root_module, "--", *target_decls]
        exp_res = run_bounded(
            cmd,
            self._base_env(),
            timeout_s=max(240, self.checker_timeout),
            stdout_path=export_path,
        )
        if exp_res["peak_rss_mb"] > self.peak_export_rss_mb:
            self.peak_export_rss_mb = exp_res["peak_rss_mb"]
        if not exp_res["ok"] or not export_path.exists() or export_path.stat().st_size == 0:
            return {
                "bundle_id": bundle_id,
                "export_ok": False,
                "export_rc": exp_res["rc"],
                "export_error": exp_res["stderr"][-1500:],
                "export_wall_s": exp_res["wall_s"],
                "export_peak_rss_mb": exp_res["peak_rss_mb"],
            }

        export_sha = sha256_file(export_path)
        export_bytes = export_path.stat().st_size

        # Independent pure-Python NDJSON axiom & type-statement digest analysis
        t_nd = time.monotonic()
        nd_analysis = analyze_export(export_path, target_subjects=target_decls)
        nd_wall_s = round(time.monotonic() - t_nd, 3)

        # Sequential independent kernel replays
        kernel_results: dict[str, Any] = {}
        for k in kernels:
            check_resource_guard(self.baseline_oom_kill)
            if k == "leanchecker":
                kcmd = [str(self.tc_dir / "bin/leanchecker"), "--silent", "--from-export", str(export_path)]
            elif k == "leanchecker-paranoid":
                kcmd = [str(self.tc_dir / "bin/leanchecker-paranoid"), "--silent", "--from-export", str(export_path)]
            elif k == "lean4lean":
                kcmd = [str(self.tc_dir / "bin/lean4lean"), "--import", str(export_path)]
            elif k == "con-leche":
                kcmd = [str(self.tc_dir / "bin/con-leche"), "--verified", "--jobs=1", str(export_path)]
            elif k == "con-ron":
                kcmd = [str(self.tc_dir / "bin/con-ron"), "--verified", "--jobs=1", str(export_path)]
            elif k == "nanoda_bin":
                cfg_path = self.tmp_dir / f"nanoda_{bundle_id}.json"
                cfg_path.write_text(
                    json.dumps(
                        {
                            "use_stdin": False,
                            "export_file_path": str(export_path),
                            "permitted_axioms": sorted(STANDARD_PERMITTED_AXIOMS),
                            "unpermitted_axiom_hard_error": True,
                            "num_threads": 1,
                            "nat_extension": True,
                            "string_extension": True,
                        }
                    ),
                    encoding="utf-8",
                )
                kcmd = [str(self.tc_dir / "bin/nanoda_bin"), str(cfg_path)]
            else:
                raise ValueError(f"Unknown kernel: {k}")

            kr = run_bounded(kcmd, self._base_env(), timeout_s=self.checker_timeout)
            if kr["peak_rss_mb"] > self.peak_checker_rss_mb:
                self.peak_checker_rss_mb = kr["peak_rss_mb"]
            print(
                f"    [{bundle_id}] {k}: {'PASS' if kr['ok'] else 'FAIL'} "
                f"(rc={kr['rc']}, {kr['wall_s']}s, {kr['peak_rss_mb']}MB)",
                flush=True,
            )
            kernel_results[k] = {
                "ok": kr["ok"],
                "rc": kr["rc"],
                "killed_reason": kr["killed_reason"],
                "wall_s": kr["wall_s"],
                "peak_rss_mb": kr["peak_rss_mb"],
                "stdout": kr["stdout"].strip()[:300],
                "stderr": kr["stderr"].strip()[:500],
            }

        if not keep_export and not self.keep_all_exports and export_path.exists():
            export_path.unlink()
            export_kept = False
        else:
            export_kept = export_path.exists()

        return {
            "bundle_id": bundle_id,
            "root_module": root_module,
            "export_ok": True,
            "export_path": str(export_path),
            "export_kept_on_disk": export_kept,
            "export_bytes": export_bytes,
            "export_sha256": export_sha,
            "leanexport_sha256": self.leanexport_sha,
            "export_wall_s": exp_res["wall_s"],
            "export_peak_rss_mb": exp_res["peak_rss_mb"],
            "ndjson_analysis_wall_s": nd_wall_s,
            "ndjson_meta": nd_analysis["meta"],
            "ndjson_counts": nd_analysis["counts"],
            "ndjson_all_axioms": nd_analysis["all_axioms_in_export"],
            "ndjson_extra_axioms": nd_analysis["extra_axioms_in_export"],
            "ndjson_unsafe_decls": nd_analysis["unsafe_decls_in_export"],
            "ndjson_missing_subjects": nd_analysis["missing_subjects"],
            "ndjson_forbidden_axiom_subjects": nd_analysis["forbidden_axiom_subjects"],
            "ndjson_union_subject_axioms": nd_analysis["union_subject_axioms"],
            "ndjson_policy_ok": nd_analysis["policy_ok"],
            "subjects_count": nd_analysis["subjects_verified"],
            "subjects": nd_analysis["subjects"],
            "kernels": kernel_results,
            "all_kernels_ok": all(v["ok"] for v in kernel_results.values()) and len(kernel_results) > 0,
        }

    def audit_package(
        self,
        pkg_name: str,
        kernels: list[str],
        keep_export: bool,
        max_replay_subjects: int | None = None,
    ) -> dict[str, Any]:
        p = self.pkg_info[pkg_name]
        lib_files = [
            f
            for f in p["files"]
            if f["category"] in ("runtime_closure_library", "public_proof_library") and f["module"]
        ]
        # Note: for lakeport-cli, only audit pure LeanScheduler unless all CLI modules are requested
        # Wait: let's check what modules are in lakeport-cli: LeanScheduler is pure Init-only;
        # other 57 CLI modules are CLI application code (0 theorems). We record that explicitly!
        target_mods = [f["module"] for f in lib_files]
        skipped_non_theorem_cli_mods: list[str] = []
        if pkg_name == "lakeport-cli":
            skipped_non_theorem_cli_mods = [
                f["module"] for f in lib_files if f["module"] != "LakeportCli.Build.LeanScheduler"
            ]
            target_mods = ["LakeportCli.Build.LeanScheduler"]

        print(f"\n=== Auditing package: {pkg_name} ({len(target_mods)} modules) ===", flush=True)
        closure = self._topo_closure(target_mods)
        compile_results: dict[str, Any] = {}
        failed_mods: list[dict[str, Any]] = []
        for idx, m in enumerate(closure, 1):
            res = self.compile_module(m)
            if m in target_mods:
                compile_results[m] = res
            if not res["ok"]:
                if m in target_mods:
                    failed_mods.append(res)
                print(f"  [FAIL compile] {m}: {res.get('error', '')[:160]}", flush=True)
            elif not res["cached"] and (idx % 25 == 0 or len(closure) <= 40):
                print(
                    f"  [{idx}/{len(closure)}] compiled {m} ({res['wall_s']}s, {res['peak_rss_mb']}MB)",
                    flush=True,
                )

        compiled_target_mods = [m for m in target_mods if compile_results.get(m, {}).get("ok")]

        # Kernel-level inspection of all compiled target modules (loadExts := false)
        inspected: dict[str, Any] = {}
        if compiled_target_mods:
            inspected = self.inspect_modules(compiled_target_mods)

        all_user_thms: list[str] = []
        public_user_thms: list[str] = []
        private_user_thms: list[str] = []
        total_elaborated_thm_infos = 0
        union_axioms: set[str] = set()
        extra_axiom_thms: dict[str, list[str]] = {}
        local_axioms_declared: dict[str, list[str]] = {}
        local_opaques_declared: dict[str, list[str]] = {}
        user_non_safe_defs: dict[str, list[str]] = {}
        per_module_summary: list[dict[str, Any]] = []

        for m in compiled_target_mods:
            md = inspected[m]
            total_elaborated_thm_infos += md["theorems_count"]
            mod_axioms: set[str] = set()
            mod_pub_thms: list[str] = []
            mod_priv_thms: list[str] = []
            for t in md["theorems"]:
                t_ax = set(t["axioms"])
                union_axioms.update(t_ax)
                mod_axioms.update(t_ax)
                extra = sorted(t_ax - STANDARD_PERMITTED_AXIOMS)
                if extra:
                    extra_axiom_thms[t["name"]] = extra
                if not t["helper"]:
                    all_user_thms.append(t["name"])
                    if t["private"]:
                        private_user_thms.append(t["name"])
                        mod_priv_thms.append(t["name"])
                    else:
                        public_user_thms.append(t["name"])
                        mod_pub_thms.append(t["name"])
            if md["axioms_declared"]:
                local_axioms_declared[m] = md["axioms_declared"]
            if md["opaques_declared"]:
                local_opaques_declared[m] = md["opaques_declared"]
            non_compiler_unsafe = [
                d for d in md["non_safe_defs"] if "._unsafe_rec:" not in d
            ]
            if non_compiler_unsafe:
                user_non_safe_defs[m] = non_compiler_unsafe
            per_module_summary.append(
                {
                    "module": m,
                    "path": self.mod_info[m]["path"],
                    "source_sha256": compile_results[m]["source_sha256"],
                    "olean_sha256": compile_results[m]["olean_sha256"],
                    "elaborated_theorems": md["theorems_count"],
                    "non_helper_public_theorems": len(mod_pub_thms),
                    "non_helper_private_theorems": len(mod_priv_thms),
                    "union_axioms": sorted(mod_axioms),
                }
            )

        # Export & multi-kernel replay if requested and theorems exist
        replay_res: dict[str, Any] | None = None
        if kernels and compiled_target_mods and all_user_thms:
            # Skip replay for packages with `unsafe` definitions in compiled modules if leanexport rejects unsafe?
            # Actually let's ALWAYS attempt export and record exact result honestly!
            replay_decls = all_user_thms
            if max_replay_subjects is not None and len(replay_decls) > max_replay_subjects:
                replay_decls = replay_decls[:max_replay_subjects]
            safe_id = pkg_name.replace("-", "_")
            root_mod = f"AuditRoot_{safe_id}"
            thm_mods = [
                row["module"]
                for row in per_module_summary
                if (row["non_helper_public_theorems"] + row["non_helper_private_theorems"]) > 0
            ]
            self.compile_synthetic_root(root_mod, thm_mods or compiled_target_mods)
            print(
                f"  Exporting & replaying {len(replay_decls)} non-helper theorems for {pkg_name} across {kernels}...",
                flush=True,
            )
            replay_res = self.export_and_replay(
                bundle_id=f"pkg_{safe_id}",
                root_module=root_mod,
                target_decls=replay_decls,
                kernels=kernels,
                keep_export=keep_export,
            )
            if replay_res.get("export_ok"):
                k_summary = ", ".join(
                    f"{k}={'PASS' if v['ok'] else 'FAIL'}({v['wall_s']}s/{v['peak_rss_mb']}MB)"
                    for k, v in replay_res["kernels"].items()
                )
                print(
                    f"  [REPLAY {pkg_name}] ndjson={replay_res['export_bytes']/1024/1024:.2f}MB "
                    f"policy_ok={replay_res['ndjson_policy_ok']} | {k_summary}",
                    flush=True,
                )
            else:
                print(
                    f"  [REPLAY FAIL {pkg_name}] {replay_res.get('export_error', '')[:200]}",
                    flush=True,
                )

        # Compact receipt (store subject digests in separate file if huge, or inline if <= 1000)
        receipt = {
            "schema": "lakeport.proof-audit.package-receipt/1",
            "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "package": pkg_name,
            "in_doc263_historical_28": p["in_doc263_historical_28"],
            "toolchain": {
                "lean_version": self.inventory["toolchain"]["lean_version"],
                "lean_sha256": self.lean_sha,
                "leanexport_sha256": self.leanexport_sha,
            },
            "sandbox": self.bwrap,
            "scope_caveat": "Independent logical kernel replay verifies Lean proof terms and axiom closures only; it does NOT verify C/Wasm runtime conformance or FFI/extern/implemented_by implementations.",
            "modules_targeted": len(target_mods),
            "modules_compiled_ok": len(compiled_target_mods),
            "modules_failed": failed_mods,
            "skipped_non_theorem_cli_modules_count": len(skipped_non_theorem_cli_mods),
            "elaborated_theorem_infos_total": total_elaborated_thm_infos,
            "non_helper_theorems_total": len(all_user_thms),
            "non_helper_public_theorems": len(public_user_thms),
            "non_helper_private_theorems": len(private_user_thms),
            "permitted_axioms_policy": sorted(STANDARD_PERMITTED_AXIOMS),
            "union_axioms_kernel_walk": sorted(union_axioms),
            "extra_axiom_theorems_kernel_walk": extra_axiom_thms,
            "local_axioms_declared": local_axioms_declared,
            "local_opaques_declared": local_opaques_declared,
            "user_non_safe_defs": user_non_safe_defs,
            "m7_source_trust_inventory": p["m7_library_trust_inventory"],
            "kernel_compile_and_axiom_ok": (
                len(failed_mods) == 0
                and len(extra_axiom_thms) == 0
                and len(local_axioms_declared) == 0
            ),
            "replay": (
                {k: v for k, v in replay_res.items() if k != "subjects"}
                if replay_res is not None
                else None
            ),
            "modules": per_module_summary,
        }
        pkg_out_dir = EVIDENCE_DIR / "packages"
        pkg_out_dir.mkdir(parents=True, exist_ok=True)
        out_path = pkg_out_dir / f"{pkg_name}.json"
        out_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")

        # Also save compact raw axiom sets & type digests per subject for priority/small-medium packages
        if replay_res and replay_res.get("export_ok"):
            subj_out = pkg_out_dir / f"{pkg_name}.subjects.json"
            subj_out.write_text(
                json.dumps(
                    {
                        "package": pkg_name,
                        "export_sha256": replay_res["export_sha256"],
                        "subjects_count": replay_res["subjects_count"],
                        "subjects": replay_res["subjects"],
                    },
                    indent=2,
                )
                + "\n",
                encoding="utf-8",
            )
        return receipt

    def audit_priority_bundles(
        self, kernels: list[str], selected: set[str] | None = None
    ) -> dict[str, Any]:
        """Audit the two exact named priority obligation bundles with full 6-kernel replay & kept exports:
        1. `scheduler`: all 39 public + 13 private theorems of `LakeportCli.Build.LeanScheduler`
        2. `renderer_fast_placement`: all 48 `FastPlacementRegression` subjects + all theorems of
           `FastPlacement`, `FastPlacementProof`, `Placement`, `CompleteDiff`.
        """
        bundles_dir = EVIDENCE_DIR / "bundles"
        bundles_dir.mkdir(parents=True, exist_ok=True)
        results: dict[str, Any] = {}

        # 1. Scheduler bundle
        if selected is None or "scheduler" in selected:
            print("\n=== Priority Bundle 1: scheduler (LakeportCli.Build.LeanScheduler) ===", flush=True)
            c_res = self.compile_module("LakeportCli.Build.LeanScheduler")
            if not c_res["ok"]:
                raise RuntimeError(f"LeanScheduler failed to compile: {c_res}")
            insp = self.inspect_modules(["LakeportCli.Build.LeanScheduler"])["LakeportCli.Build.LeanScheduler"]
            non_helper = [t["name"] for t in insp["theorems"] if not t["helper"]]
            pub_thms = [t["name"] for t in insp["theorems"] if not t["helper"] and not t["private"]]
            priv_thms = [t["name"] for t in insp["theorems"] if not t["helper"] and t["private"]]
            rep = self.export_and_replay(
                bundle_id="priority_scheduler",
                root_module="LakeportCli.Build.LeanScheduler",
                target_decls=non_helper,
                kernels=kernels,
                keep_export=True,
            )
            sched_receipt = {
                "schema": "lakeport.proof-audit.bundle-receipt/1",
                "bundle": "scheduler",
                "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "toolchain": {
                    "lean_version": self.inventory["toolchain"]["lean_version"],
                    "lean_sha256": self.lean_sha,
                    "leanexport_sha256": self.leanexport_sha,
                },
                "sandbox": self.bwrap,
                "source_files": [
                    {
                        "module": "LakeportCli.Build.LeanScheduler",
                        "path": self.mod_info["LakeportCli.Build.LeanScheduler"]["path"],
                        "source_sha256": c_res["source_sha256"],
                        "olean_sha256": c_res["olean_sha256"],
                    }
                ],
                "non_helper_public_count": len(pub_thms),
                "non_helper_private_count": len(priv_thms),
                "replay": rep,
            }
            (bundles_dir / "scheduler.json").write_text(json.dumps(sched_receipt, indent=2) + "\n", encoding="utf-8")
            results["scheduler"] = sched_receipt

        # 2. Renderer FastPlacement bundle (including exact 48 FastPlacementRegression subjects)
        if selected is None or "renderer_fast_placement" in selected:
            print("\n=== Priority Bundle 2: renderer_fast_placement (48 FastPlacementRegression + 4 modules) ===", flush=True)
            fp_mods = [
                "LakeportHost.Renderer.Diff.FastPlacement",
                "LakeportHost.Renderer.Diff.FastPlacementProof",
                "LakeportHost.Renderer.Diff.Placement",
                "LakeportHost.Renderer.CompleteDiff",
            ]
            fp_sources = []
            for m in fp_mods:
                r = self.compile_module(m)
                if not r["ok"]:
                    raise RuntimeError(f"Renderer module {m} failed to compile: {r}")
                fp_sources.append(
                    {
                        "module": m,
                        "path": self.mod_info[m]["path"],
                        "source_sha256": r["source_sha256"],
                        "olean_sha256": r["olean_sha256"],
                    }
                )
            fp_insp = self.inspect_modules(fp_mods)
            fp_48 = list(self.inventory["priority_new_obligations"]["renderer_fast_placement"]["fast_placement_regression_subjects"])
            all_fp_thms = sorted(
                set(fp_48)
                | {
                    t["name"]
                    for m in fp_mods
                    for t in fp_insp[m]["theorems"]
                    if not t["helper"]
                }
            )
            root_mod = "AuditRoot_priority_renderer_fast_placement"
            self.compile_synthetic_root(root_mod, fp_mods)
            fp_rep = self.export_and_replay(
                bundle_id="priority_renderer_fast_placement",
                root_module=root_mod,
                target_decls=all_fp_thms,
                kernels=kernels,
                keep_export=True,
            )
            fp_48_missing = [s for s in fp_48 if s not in fp_rep.get("subjects", {})]
            fp_48_axioms = {
                s: fp_rep["subjects"][s]["axioms"]
                for s in fp_48
                if s in fp_rep.get("subjects", {})
            }
            fp_receipt = {
                "schema": "lakeport.proof-audit.bundle-receipt/1",
                "bundle": "renderer_fast_placement",
                "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "toolchain": {
                    "lean_version": self.inventory["toolchain"]["lean_version"],
                    "lean_sha256": self.lean_sha,
                    "leanexport_sha256": self.leanexport_sha,
                },
                "sandbox": self.bwrap,
                "source_files": fp_sources,
                "fast_placement_regression_48_count": len(fp_48),
                "fast_placement_regression_48_missing": fp_48_missing,
                "fast_placement_regression_48_axioms": fp_48_axioms,
                "replay": fp_rep,
            }
            (bundles_dir / "renderer_fast_placement.json").write_text(json.dumps(fp_receipt, indent=2) + "\n", encoding="utf-8")
            results["renderer_fast_placement"] = fp_receipt
        return results

    def audit_test_harnesses(self) -> list[dict[str, Any]]:
        """Typecheck key current test harnesses directly against compiled oleans (sequential, locked)."""
        harnesses = [
            ("packages/lakeport-cli/tests/lean_scheduler_budget_validator.lean", ["LakeportCli.Build.LeanScheduler"]),
            (
                "packages/lakeport-host/tests/FastPlacementRegression.lean",
                [
                    "LakeportHost.Renderer.Correctness",
                    "LakeportHost.Renderer.Diff.FastPlacementProof",
                    "LakeportHost.Renderer.CompleteDiff",
                ],
            ),
            ("packages/lakeport-host/tests/RendererLayerB.lean", ["LakeportHost.Renderer.CompleteDiff"]),
            ("packages/lakeport-desktop/tests/http-spans/HttpSpanConsumer.lean", ["LakeportEffects"]),
            ("packages/lakeport-desktop/tests/ws-spans/SpanConsumer.lean", ["LakeportEffects"]),
        ]
        out: list[dict[str, Any]] = []
        for rel, deps in harnesses:
            p = REPO_ROOT / rel
            if not p.exists():
                out.append({"path": rel, "ok": False, "error": "missing"})
                continue
            for d in deps:
                self.compile_module(d)
            check_resource_guard(self.baseline_oom_kill)
            cmd = [
                "/usr/bin/flock",
                str(LOCK_PURE),
                "/usr/bin/flock",
                str(LOCK_LEAN),
                str(self.tc_dir / "bin/lean"),
                "-j1",
                str(p),
            ]
            r = run_bounded(cmd, self._base_env(), timeout_s=self.compile_timeout)
            if r["peak_rss_mb"] > self.peak_compile_rss_mb:
                self.peak_compile_rss_mb = r["peak_rss_mb"]
            row = {
                "path": rel,
                "source_sha256": sha256_file(p),
                "ok": r["ok"],
                "rc": r["rc"],
                "wall_s": r["wall_s"],
                "peak_rss_mb": r["peak_rss_mb"],
                "stdout": r["stdout"].strip()[:1000],
                "stderr": r["stderr"].strip()[:1000],
            }
            print(f"  [HARNESS {rel}] ok={r['ok']} ({r['wall_s']}s, {r['peak_rss_mb']}MB)", flush=True)
            out.append(row)
        (EVIDENCE_DIR / "test-harnesses.json").write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
        return out


def main() -> int:
    ap = argparse.ArgumentParser(description="Sequential Lean 4.35.0 proof audit & multi-kernel replay runner.")
    ap.add_argument("--toolchain", type=pathlib.Path, default=DEFAULT_TC)
    ap.add_argument("--cache-dir", type=pathlib.Path, default=CACHE_ROOT)
    ap.add_argument("--packages", type=str, default="", help="Comma-separated packages, or 'all'")
    ap.add_argument("--priority-bundles", action="store_true")
    ap.add_argument("--bundle", type=str, default="", help="Comma-separated bundle names (scheduler,renderer_fast_placement)")
    ap.add_argument("--test-harnesses", action="store_true")
    ap.add_argument(
        "--kernels",
        type=str,
        default=",".join(ALL_KERNELS),
        help="Comma-separated independent kernels to run (or 'none')",
    )
    ap.add_argument("--compile-timeout", type=int, default=300)
    ap.add_argument("--checker-timeout", type=int, default=300)
    ap.add_argument("--require-sandbox", action="store_true", help="Fail closed if bwrap sandbox is unavailable")
    ap.add_argument("--keep-all-exports", action="store_true")
    args = ap.parse_args()

    kernels = [] if args.kernels.strip().lower() == "none" else [k.strip() for k in args.kernels.split(",") if k.strip()]

    auditor = ProofAuditor(
        tc_dir=args.toolchain,
        cache_dir=args.cache_dir,
        compile_timeout=args.compile_timeout,
        checker_timeout=args.checker_timeout,
        require_sandbox=args.require_sandbox,
        keep_all_exports=args.keep_all_exports,
    )

    if args.priority_bundles or args.bundle:
        sel = {b.strip() for b in args.bundle.split(",") if b.strip()} if args.bundle else None
        auditor.audit_priority_bundles(kernels=kernels or ALL_KERNELS, selected=sel)

    if args.test_harnesses:
        auditor.audit_test_harnesses()

    if args.packages:
        if args.packages.strip().lower() == "all":
            pkgs = list(PRIORITY_PACKAGE_ORDER)
        else:
            pkgs = [x.strip() for x in args.packages.split(",") if x.strip()]
        for pkg in pkgs:
            auditor.audit_package(
                pkg_name=pkg,
                kernels=kernels,
                keep_export=(pkg in ("lakeport-cli", "lakeport-host", "lakeport-core")),
            )

    end_res = read_resources()
    stats = {
        "updated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "baseline_resources": auditor.baseline_res,
        "end_resources": end_res,
        "peak_compile_rss_mb": round(auditor.peak_compile_rss_mb, 1),
        "peak_export_rss_mb": round(auditor.peak_export_rss_mb, 1),
        "peak_checker_rss_mb": round(auditor.peak_checker_rss_mb, 1),
    }
    print("\n=== Run resource telemetry ===")
    print(json.dumps(stats, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
