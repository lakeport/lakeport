#!/usr/bin/env python3
"""Sequential, lock-respecting, resource-guarded Lean 4.35.0 proof audit & multi-kernel replay runner.

Core guarantees:
- Pinned Lean 4.35.0 toolchain ONLY (no 4.36 upgrade, no mixed oleans).
- ONE Lean compiler OR external checker process at a time (`lean -j1`, `--jobs=1`, `num_threads=1`).
- Acquires existing `/home/ubuntu/.cache/lakeport/locks/pure-compile.lock` then
  `/home/ubuntu/.cache/lakeport/locks/lean-build.lock` in exact protocol order using non-blocking
  `flock -E 75 -n` (bounded refusal on contention, zero wait/poll loops).
- Enforces host MemAvailable >= 16 GiB, raw cgroup headroom >= 16 GiB, oom_kill unchanged, disk >= 10 GiB.
- Enforces owned-process-tree RSS limit (default 3072 MiB, tracking child processes under flock) and walltime
  timeout; records budget refusals explicitly and NEVER claims PASS on refusal/timeout/crash.
- All scratch/olean/export/log/TMPDIR paths are disk-backed under `/home/ubuntu/.cache/lakeport/tasks/...`
  (NEVER `/dev/shm`).
- Explicit sandbox status: NEVER pretends `bwrap` sandboxed when host AppArmor blocks userns;
  `--require-sandbox` fails closed.
- Independent logical replay does NOT claim runtime/C/Wasm conformance; `ndjson_axioms.py` is a
  policy/closure analyzer, NOT an independent type-checking kernel.
"""
from __future__ import annotations

import argparse
import contextlib
import datetime
import fcntl
import hashlib
import json
import math
import os
import pathlib
import shutil
import signal
import subprocess
import sys
import time
from typing import Any, Callable

from ndjson_axioms import STANDARD_PERMITTED_AXIOMS, analyze_export
from header_binding import admit_headers, admit_inspected_modules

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
FLOCK_BUSY_RC = 75


MIN_MEM_AVAIL_GIB = 16.0
MIN_CGROUP_HEADROOM_GIB = 16.0
MIN_DISK_FREE_GIB = 10.0
MAX_RSS_LIMIT_MB = 3072.0
DEFAULT_RSS_LIMIT_MB = MAX_RSS_LIMIT_MB

ALL_KERNELS = [
    "leanchecker",
    "leanchecker-paranoid",
    "lean4lean",
    "nanoda_bin",
    "con-leche",
    "con-ron",
]

SUPPORTED_BUNDLES = (
    "scheduler",
    "renderer_fast_placement",
    "renderer_indexed_base_diff",
    "initializer_semantics",
    "required_split_guards",
)
REQUIRED_SPLIT_GUARD_MODULES = ("LakeportCli.WasmSplit",)
REQUIRED_SPLIT_GUARD_SUBJECTS = (
    "LakeportCli.WasmSplit.admitSplitOutcome_required_failure",
    "LakeportCli.WasmSplit.admitSplitOutcome_required_success",
    "LakeportCli.WasmSplit.admitSplitOutcome_auto",
    "LakeportCli.WasmSplit.makeSplitStartupDescriptor_rejects_bad_digest",
    "LakeportCli.WasmSplit.makeSplitStartupDescriptorForMode_rejects_bad_digest",
    "LakeportCli.WasmSplit.admitSplitPlan_sound_roots_covered",
    "LakeportCli.WasmSplit.admitSplitPlan_sound_disjoint",
    "LakeportCli.WasmSplit.admitSplitPlan_sound_init_closed",
    "LakeportCli.WasmSplit.admitSplitPlan_sound_indirect_closed",
    "LakeportCli.WasmSplit.admitSplitPlan_sound_no_deferred_reachable",
    "LakeportCli.WasmSplit.admitSplitPlan_sound_placeholder_safe",
)
INITIALIZER_MODULES = (
    "LakeportCli.InitSemanticSpec",
    "LakeportCli.InitCParser",
    "LakeportCli.InitSemanticPlanner",
    "LakeportCli.InitObjectAudit",
    "LakeportCli.InitArtifactBridge",
    "LakeportCli.WasmCache",
    "LakeportCli.NativeOpt",
)
INITIALIZER_REQUIRED_SUBJECTS = (
    "LakeportCli.InitSemanticSpec.prunePreservesAdmissibleObservableTrace",
    "LakeportCli.InitSemanticPlanner.decideInitTreeshakeWith_sound",
)
INDEXED_RENDERER_MODULES = (
    "LakeportHost.Renderer.Operations",
    "LakeportHost.Renderer.Diff.Forest",
    "LakeportHost.Renderer.Diff.RemoveCreate",
    "LakeportHost.Renderer.Diff.BaseIndex",
    "LakeportHost.Renderer.Diff.FastPlacement",
    "LakeportHost.Renderer.Diff.FastPlacementProof",
    "LakeportHost.Renderer.Diff.Placement",
    "LakeportHost.Renderer.CompleteDiff",
    "LakeportHost.Renderer.Correctness",
    "FastInitialRegression",
)
INDEXED_REGRESSION_PATH = "packages/lakeport-host/tests/FastInitialRegression.lean"
MODULE_CACHE_SCHEMA = "lakeport.proof-audit.module-cache/2"

# Explicit finite Lean4Lean FuelConfig bounds: raises deterministic reduction
# budget (whnf/lazyDelta/recDepth/etc.) without weakening soundness checks so
# large structural rfl proofs (e.g. Lakeport.Web.Wire2.Reply2.Structural.op_tag)
# complete cleanly within the 3072 MiB RSS cap.
LEAN4LEAN_FUEL_CONFIG: dict[str, int] = {
    "whnf": 1_000_000,
    "whnfEager": 1_000_000,
    "lazyDelta": 1_000_000,
    "etaExpand": 100_000,
    "recDepth": 100_000,
    "inductiveFuel": 100_000,
}


def build_lean4lean_cmd(bin_path: pathlib.Path, export_path: pathlib.Path) -> list[str]:
    flags = [f"--config:{k}={v}" for k, v in LEAN4LEAN_FUEL_CONFIG.items()]
    return [str(bin_path), *flags, "--import", str(export_path)]


KERNEL_TO_TC_REL = {
    "leanchecker": "bin/leanchecker",
    "leanchecker-paranoid": "bin/leanchecker-paranoid",
    "lean4lean": "bin/lean4lean",
    "nanoda_bin": "bin/nanoda_bin",
    "con-leche": "bin/con-leche",
    "con-ron": "bin/con-ron",
}

PINNED_CHECKER_BINARY_RELS = [
    "bin/lean",
    "bin/leanexport",
    "bin/leanchecker",
    "bin/leanchecker-paranoid",
    "bin/lean4lean",
    "bin/nanoda_bin",
    "bin/con-leche",
    "bin/con-ron",
    "lib/lean/libleanshared.so",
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


class ResourceGuardHalt(RuntimeError):
    """Raised when the fail-closed host/cgroup/disk/oom guard halts a launch."""


class LockBusyRefusal(RuntimeError):
    """Raised when non-blocking flock cannot acquire pure-compile.lock -> lean-build.lock."""


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def sha256_json(obj: Any) -> str:
    raw = json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


def module_artifact_candidates(olean: pathlib.Path) -> dict[str, pathlib.Path]:
    return {
        "olean": olean,
        "ir": olean.with_suffix(".ir"),
        "ir.sig": olean.with_suffix(".ir.sig"),
        "olean.private": pathlib.Path(str(olean) + ".private"),
        "olean.server": pathlib.Path(str(olean) + ".server"),
    }


def module_artifact_paths(olean: pathlib.Path, is_split: bool) -> dict[str, pathlib.Path]:
    candidates = module_artifact_candidates(olean)
    companions = {name: path for name, path in candidates.items() if name != "olean"}
    for path in candidates.values():
        if path.is_symlink():
            raise ValueError(f"symlinked module artifact refused: {path}")
    if any(path.exists() != is_split for path in companions.values()):
        raise ValueError(f"incomplete or unexpected split-module companions: {olean}")
    return {"olean": olean, **(companions if is_split else {})}


def module_artifact_digests(olean: pathlib.Path, is_split: bool) -> dict[str, str]:
    paths = module_artifact_paths(olean, is_split)
    if any(not path.is_file() for path in paths.values()):
        raise ValueError(f"missing or non-regular module artifact: {olean}")
    return {name: sha256_file(path) for name, path in paths.items()}


def read_cgroup_resources(
    membership: pathlib.Path = pathlib.Path("/proc/self/cgroup"),
    mount: pathlib.Path = pathlib.Path("/sys/fs/cgroup"),
) -> dict[str, Any]:
    """Inspect the current unified cgroup and every ancestor; never substitute host memory."""
    entries = [line[3:] for line in membership.read_text().splitlines() if line.startswith("0::")]
    if len(entries) != 1:
        raise ValueError("cannot determine unified cgroup membership")
    root = mount.resolve()
    current = (root / entries[0].lstrip("/")).resolve()
    if current != root and root not in current.parents:
        raise ValueError("cgroup membership escapes mount")
    limits = []
    events = {}
    while True:
        # Linux's cgroup-v2 mount root may omit the memory controller files.
        if current == root and not (current / "memory.max").exists():
            break
        maximum = (current / "memory.max").read_text().strip()
        usage = int((current / "memory.current").read_text())
        stats = dict(line.split() for line in (current / "memory.stat").read_text().splitlines())
        event = dict(line.split() for line in (current / "memory.events").read_text().splitlines())
        events[str(current)] = int(event["oom_kill"])
        if maximum != "max":
            limits.append({"path": str(current), "headroom_bytes": int(maximum) - usage,
                           "inactive_file_bytes": int(stats.get("inactive_file", "0")),
                           "anon_bytes": int(stats.get("anon", "0"))})
        if current == root:
            break
        current = current.parent
    tightest = min(limits, key=lambda item: item["headroom_bytes"]) if limits else None
    return {
        "cgroup_headroom_gib": tightest["headroom_bytes"] / (1024 ** 3) if tightest else None,
        "cgroup_effective_headroom_gib":
            (tightest["headroom_bytes"] + tightest["inactive_file_bytes"]) / (1024 ** 3) if tightest else None,
        "cgroup_anon_gib": tightest["anon_bytes"] / (1024 ** 3) if tightest else None,
        "cgroup_oom_kill": max(events.values(), default=0),
        "cgroup_oom_kill_by_path": events,
        "cgroup_finite_limits": limits,
        "cgroup_membership": entries[0],
    }


def require_disk_backed_path(path: pathlib.Path) -> pathlib.Path:
    try:
        resolved = path.resolve()
        if resolved == pathlib.Path("/dev/shm") or pathlib.Path("/dev/shm") in resolved.parents:
            raise ValueError("path resolves into /dev/shm")
        return resolved
    except (OSError, ValueError, RuntimeError) as error:
        raise ResourceGuardHalt(f"Resource guard refuses artifact path {path}: {error}") from error


def read_resources(disk_probe_dir: pathlib.Path = CACHE_ROOT) -> dict[str, Any]:
    try:
        mem_avail_kb = 0
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("MemAvailable:"):
                    mem_avail_kb = int(line.split()[1])
                    break
        cgroup = read_cgroup_resources()
        probe = require_disk_backed_path(disk_probe_dir)
        # Resource observation does not create an output/cache directory.
        while not probe.exists():
            probe = probe.parent
        st = os.statvfs(probe)
        return {
            "mem_available_gib": mem_avail_kb / (1024 ** 2),
            "disk_free_gib": (st.f_bavail * st.f_frsize) / (1024 ** 3),
            **cgroup,
        }
    except (OSError, ValueError, KeyError, RuntimeError) as error:
        raise ResourceGuardHalt(f"Resource guard cannot read admission data: {error}") from error


def check_resource_guard(
    baseline_oom_kill: int | None, disk_probe_dir: pathlib.Path = CACHE_ROOT
) -> dict[str, Any]:
    """Fail-closed resource guard (no busy-poll/wait loops): requires BOTH host MemAvailable >= 16 GiB
    AND raw cgroup headroom (memory.max - memory.current) >= 16 GiB, unchanged oom_kill, and disk >= 10 GiB."""
    r = read_resources(disk_probe_dir=disk_probe_dir)
    if baseline_oom_kill is not None and r["cgroup_oom_kill"] is not None and r["cgroup_oom_kill"] != baseline_oom_kill:
        raise ResourceGuardHalt(
            f"Resource guard halt: cgroup oom_kill changed {baseline_oom_kill} -> {r['cgroup_oom_kill']}"
        )
    if r["disk_free_gib"] < MIN_DISK_FREE_GIB:
        raise ResourceGuardHalt(
            f"Resource guard halt: disk free {r['disk_free_gib']} GiB < {MIN_DISK_FREE_GIB} GiB"
        )
    if r["mem_available_gib"] < MIN_MEM_AVAIL_GIB:
        raise ResourceGuardHalt(
            f"Resource guard halt: host MemAvailable {r['mem_available_gib']} GiB < {MIN_MEM_AVAIL_GIB} GiB"
        )
    if r["cgroup_headroom_gib"] is not None and r["cgroup_headroom_gib"] < MIN_CGROUP_HEADROOM_GIB:
        raise ResourceGuardHalt(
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


def _read_proc_rss_mb(pid: int, *, strict: bool = False) -> float:
    try:
        with open(f"/proc/{pid}/status", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("VmRSS:"):
                    return int(line.split()[1]) / 1024.0
    except (FileNotFoundError, ProcessLookupError):
        return 0.0
    except OSError:
        if strict:
            raise
        return 0.0
    if strict:
        try:
            text = pathlib.Path(f"/proc/{pid}/stat").read_text()
        except (FileNotFoundError, ProcessLookupError):
            return 0.0
        fields = text[text.rfind(")") + 2:].split()
        try:
            # A transitioning task can have no VmRSS field. Use the kernel's
            # explicit stat RSS page count, rather than inventing a zero value.
            pages = int(fields[21])
            if pages < 0:
                raise ValueError("negative RSS")
        except (ValueError, IndexError) as error:
            raise OSError(f"owned process {pid} has no valid RSS observation") from error
        return pages * os.sysconf("SC_PAGE_SIZE") / (1024.0 ** 2)
    return 0.0


def _read_pgid_rss_mb(pgid: int) -> float:
    """Sum VmRSS (MiB) across all live processes in process group `pgid`.

    Crucial because compilation commands are wrapped in `/usr/bin/flock ... /usr/bin/flock ... lean`:
    checking only `proc.pid` would observe `flock` (~1 MiB) and miss `lean`'s RSS completely.
    """
    total_mb = 0.0
    found_any = False
    try:
        for entry in os.scandir("/proc"):
            if not entry.name.isdigit():
                continue
            try:
                with open(f"/proc/{entry.name}/stat", "r", encoding="utf-8") as sf:
                    stat_txt = sf.read()
                rparen = stat_txt.rfind(")")
                if rparen == -1:
                    continue
                fields = stat_txt[rparen + 2 :].split()
                if len(fields) >= 3 and int(fields[2]) == pgid:
                    found_any = True
                    total_mb += _read_proc_rss_mb(int(entry.name))
            except (OSError, ValueError):
                continue
    except OSError:
        pass
    if not found_any:
        return _read_proc_rss_mb(pgid)
    return total_mb


class OwnedProcessTree:
    """Track observed descendants by PID + start time, including new sessions.

    This is a trusted-build watchdog, not a sandbox against hostile fork/exit races.
    Never signal a reused PID or infer ownership from a command/name match.
    """
    def __init__(self, root_pid: int):
        self.root_pid = root_pid
        self.identities: dict[int, int] = {}

    @staticmethod
    def snapshot() -> dict[int, tuple[int, int, str]]:
        result = {}
        for entry in os.scandir("/proc"):
            if not entry.name.isdigit():
                continue
            try:
                text = pathlib.Path(entry.path, "stat").read_text()
                fields = text[text.rfind(")") + 2:].split()
                result[int(entry.name)] = (int(fields[1]), int(fields[19]), fields[0])
            except (OSError, ValueError, IndexError):
                continue
        return result

    def observe(self) -> dict[int, tuple[int, int, str]]:
        rows = self.snapshot()
        if not self.identities and self.root_pid in rows:
            self.identities[self.root_pid] = rows[self.root_pid][1]
        # Existing identities survive reparenting, but never PID reuse.
        owned = {pid for pid, start in self.identities.items()
                 if pid in rows and rows[pid][1] == start}
        changed = True
        while changed:
            changed = False
            for pid, (parent, start, _state) in rows.items():
                if parent in owned and pid not in owned:
                    self.identities[pid] = start
                    owned.add(pid)
                    changed = True
        return {pid: rows[pid] for pid in owned}

    def rss_mb(self) -> float:
        rows = self.observe()
        if self.root_pid not in self.identities:
            raise OSError("cannot establish owned process identity")
        return sum(_read_proc_rss_mb(pid, strict=True) for pid, row in rows.items() if row[2] != "Z")

    def signal_all(self, sig: int) -> None:
        rows = self.observe()
        errors = []
        for pid in reversed(list(self.identities)):
            row = rows.get(pid)
            if row is None or row[2] in ("Z", "X"):
                continue
            try:
                fd = os.pidfd_open(pid)
            except OSError as error:
                current = self.snapshot().get(pid)
                # A process can exit or change identity between the snapshot
                # and pidfd_open. Only demonstrated disappearance/reuse/death
                # is ignored; a live matching identity remains a refusal.
                if (current is None or current[1] != self.identities[pid]
                        or current[2] in ("Z", "X")):
                    continue
                try:
                    status = pathlib.Path(f"/proc/{pid}/status").read_text()
                    tgid = next((line for line in status.splitlines() if line.startswith("Tgid:")), "")
                except OSError:
                    tgid = "unreadable"
                errors.append({"pid": pid, "starttime": row[1], "errno": error.errno,
                               "current": current, "tgid": tgid})
                continue  # Still terminate other positively identified children.
            try:
                current = self.snapshot().get(pid)
                if current is not None and current[1] == self.identities[pid]:
                    try:
                        signal.pidfd_send_signal(fd, sig)
                    except ProcessLookupError:
                        pass
            finally:
                os.close(fd)
        if errors:
            raise OSError(f"owned pidfd termination failures: {errors!r}")

    def live_descendants(self) -> list[int]:
        return [pid for pid, row in self.observe().items()
                if pid != self.root_pid and row[2] != "Z"]


_LOCK_HOLD_DEPTH = 0


@contextlib.contextmanager
def acquire_compile_locks_nonblocking(label: str):
    """Acquire pure-compile.lock -> lean-build.lock in protocol order via non-blocking flock(2).
    Re-entrant within the same process. Never waits or polls; raises LockBusyRefusal immediately if busy.
    Releases both locks in reverse order on exit so other host processes get turns between units."""
    global _LOCK_HOLD_DEPTH
    if _LOCK_HOLD_DEPTH > 0:
        _LOCK_HOLD_DEPTH += 1
        try:
            yield
        finally:
            _LOCK_HOLD_DEPTH -= 1
        return

    LOCK_PURE.parent.mkdir(parents=True, exist_ok=True)
    fd_pure = os.open(str(LOCK_PURE), os.O_CREAT | os.O_RDWR, 0o644)
    fd_lean: int | None = None
    try:
        try:
            fcntl.flock(fd_pure, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise LockBusyRefusal(f"LOCK_BUSY_REFUSAL acquiring {LOCK_PURE.name} for {label}")
        fd_lean = os.open(str(LOCK_LEAN), os.O_CREAT | os.O_RDWR, 0o644)
        try:
            fcntl.flock(fd_lean, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise LockBusyRefusal(f"LOCK_BUSY_REFUSAL acquiring {LOCK_LEAN.name} for {label}")
        _LOCK_HOLD_DEPTH += 1
        try:
            yield
        finally:
            _LOCK_HOLD_DEPTH -= 1
    finally:
        if fd_lean is not None:
            try:
                fcntl.flock(fd_lean, fcntl.LOCK_UN)
            except OSError:
                pass
            os.close(fd_lean)
        try:
            fcntl.flock(fd_pure, fcntl.LOCK_UN)
        except OSError:
            pass
        os.close(fd_pure)


def _wrap_flock_nonblocking(inner_cmd: list[str]) -> list[str]:
    """Acquire existing pure-compile.lock -> lean-build.lock in exact protocol order without waiting.
    When already held in-process via acquire_compile_locks_nonblocking(), returns inner_cmd directly."""
    if _LOCK_HOLD_DEPTH > 0:
        return list(inner_cmd)
    return [
        "/usr/bin/flock",
        "-E",
        str(FLOCK_BUSY_RC),
        "-n",
        str(LOCK_PURE),
        "/usr/bin/flock",
        "-E",
        str(FLOCK_BUSY_RC),
        "-n",
        str(LOCK_LEAN),
        *inner_cmd,
    ]


def run_bounded(
    cmd: list[str],
    env: dict[str, str],
    timeout_s: int,
    rss_limit_mb: float = DEFAULT_RSS_LIMIT_MB,
    stdout_path: pathlib.Path | None = None,
    cwd: pathlib.Path = REPO_ROOT,
    flock_wrapped: bool = False,
    *,
    preserve_stack_limit: bool = False,
    resource_guard: Callable[[], bool] | None = None,
) -> dict[str, Any]:
    """Run a single owned subprocess with walltime + owned-process-tree RSS watchdog and os.wait4 peak RSS.
    Uses disk-backed temporary files under TMPDIR instead of pipes to prevent >64 KiB pipe deadlocks."""
    import resource
    import tempfile

    if not math.isfinite(rss_limit_mb) or not 0 < rss_limit_mb <= MAX_RSS_LIMIT_MB:
        raise ValueError("RSS limit must be finite, positive and at most 3072 MiB")
    if not hasattr(os, "pidfd_open") or not hasattr(signal, "pidfd_send_signal"):
        raise RuntimeError("owned-process watchdog requires Linux pidfd support")
    if resource_guard is not None and not resource_guard():
        raise ResourceGuardHalt("per-command resource guard refused before launch")
    t0 = time.monotonic()
    tmp_base = env.get("TMPDIR") or str(CACHE_ROOT / "tmp")
    pathlib.Path(tmp_base).mkdir(parents=True, exist_ok=True)
    stdout_f = stdout_path.open("wb") if stdout_path is not None else tempfile.TemporaryFile(dir=tmp_base)
    stderr_f = tempfile.TemporaryFile(dir=tmp_base)

    def _child_setup() -> None:
        os.setsid()
        if preserve_stack_limit:
            return
        try:
            soft, hard = resource.getrlimit(resource.RLIMIT_STACK)
            target = 64 * 1024 * 1024
            if hard == resource.RLIM_INFINITY or hard >= target:
                if soft != resource.RLIM_INFINITY and soft < target:
                    resource.setrlimit(resource.RLIMIT_STACK, (target, hard))
        except Exception:
            pass

    proc: subprocess.Popen[bytes] | None = None
    tree: OwnedProcessTree | None = None
    watchdog_info: dict[str, Any] = {"root_pid": None, "reason": None, "peak_sampled_rss_mb": 0.0}

    def terminate_owned(sig: int) -> None:
        if tree is not None:
            tree.signal_all(sig)
        elif proc is not None:
            try:
                os.killpg(proc.pid, sig)
            except ProcessLookupError:
                pass

    def _on_signal(signum: int, _frame: Any) -> None:
        if proc is not None and proc.poll() is None:
            try:
                terminate_owned(signal.SIGTERM)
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
        watchdog_info["root_pid"] = proc.pid
        tree = OwnedProcessTree(proc.pid)
        tree.observe()
        killed_reason: str | None = None
        peak_sampled_rss = 0.0
        rss_observation_error = None
        while True:
            pid, status, rusage = os.wait4(proc.pid, os.WNOHANG)
            if pid != 0:
                break
            elapsed = time.monotonic() - t0
            observation_reason = None
            try:
                rss = max(tree.rss_mb(), _read_pgid_rss_mb(proc.pid))
            except OSError as error:
                rss = 0.0
                rss_observation_error = repr(error)
                observation_reason = "owned_process_observation_failed"
            if rss > peak_sampled_rss:
                peak_sampled_rss = rss
                watchdog_info["peak_sampled_rss_mb"] = rss
            if elapsed > timeout_s:
                killed_reason = f"walltime_timeout_{timeout_s}s"
                watchdog_info["reason"] = killed_reason
                try:
                    terminate_owned(signal.SIGTERM)
                    time.sleep(0.5)
                    terminate_owned(signal.SIGKILL)
                except ProcessLookupError:
                    pass
                pid, status, rusage = os.wait4(proc.pid, 0)
                break
            guard_reason = observation_reason
            if resource_guard is not None:
                try:
                    if not resource_guard():
                        guard_reason = "resource_guard_refused"
                except Exception as error:
                    guard_reason = f"resource_guard_error_{type(error).__name__}"
            if rss > rss_limit_mb or guard_reason is not None:
                killed_reason = guard_reason or f"rss_limit_{int(rss_limit_mb)}MB_exceeded_{int(rss)}MB"
                watchdog_info["reason"] = killed_reason
                try:
                    terminate_owned(signal.SIGTERM)
                    time.sleep(0.5)
                    terminate_owned(signal.SIGKILL)
                except ProcessLookupError:
                    pass
                pid, status, rusage = os.wait4(proc.pid, 0)
                break
            time.sleep(0.15)
        if tree.live_descendants():
            killed_reason = killed_reason or "owned_descendants_outlived_root"
            watchdog_info["reason"] = killed_reason
            terminate_owned(signal.SIGTERM)
            time.sleep(0.5)
            terminate_owned(signal.SIGKILL)
        dt = time.monotonic() - t0
        out_txt = ""
        if stdout_path is None:
            stdout_f.seek(0)
            out_txt = stdout_f.read().decode("utf-8", "replace")
        stderr_f.seek(0)
        err_txt = stderr_f.read().decode("utf-8", "replace")
        rc = os.waitstatus_to_exitcode(status)
        # wait4 reaped the child outside Popen; retain its status so Popen does
        # not mistake the completed process for a live child during cleanup.
        proc.returncode = rc
        peak_rss_mb = max(rusage.ru_maxrss / 1024.0, peak_sampled_rss)
        if killed_reason is None and peak_rss_mb > rss_limit_mb:
            killed_reason = f"post_exit_rss_limit_{int(rss_limit_mb)}MB_exceeded_{int(peak_rss_mb)}MB"
        post_exit_guard_checked = False
        if killed_reason is None and resource_guard is not None:
            post_exit_guard_checked = True
            try:
                if not resource_guard():
                    killed_reason = "post_exit_resource_guard_refused"
            except Exception as error:
                killed_reason = f"post_exit_resource_guard_error_{type(error).__name__}"
        lock_busy = bool(flock_wrapped and killed_reason is None and rc == FLOCK_BUSY_RC)
        budget_refused = killed_reason is not None
        return {
            "rc": rc,
            "ok": (rc == 0 and killed_reason is None),
            "killed_reason": killed_reason,
            "budget_refused": budget_refused,
            "lock_busy": lock_busy,
            "wall_s": round(dt, 3),
            "peak_rss_mb": round(peak_rss_mb, 1),
            "rss_limit_mb": rss_limit_mb,
            "rss_scope": "observed_owned_descendants_with_pid_start_identity",
            "observed_owned_processes": len(tree.identities),
            "rss_observation_error": rss_observation_error,
            "preserve_stack_limit": preserve_stack_limit,
            "resource_guard_checked_after_exit": post_exit_guard_checked,
            "stdout": out_txt,
            "stderr": err_txt,
        }
    except BaseException as error:
        error.add_note("watchdog_context=" + json.dumps(watchdog_info, sort_keys=True))
        raise
    finally:
        if proc is not None and proc.returncode is None:
            # An unexpected observation/IO exception must not abandon the child.
            try:
                terminate_owned(signal.SIGTERM)
                time.sleep(0.05)
                terminate_owned(signal.SIGKILL)
                proc.wait(timeout=1)
            except (ProcessLookupError, ChildProcessError):
                pass
            except BaseException as cleanup_error:
                cleanup_error.add_note("watchdog_context=" + json.dumps(watchdog_info, sort_keys=True))
                raise
        signal.signal(signal.SIGTERM, prev_term)
        signal.signal(signal.SIGINT, prev_int)
        stdout_f.close()
        stderr_f.close()


def classify_kernel_status(kernel: str, kr: dict[str, Any]) -> str:
    if kr["ok"]:
        return "pass"
    if kr.get("budget_refused") or kr.get("killed_reason"):
        return "budget_refused"
    combined = f"{kr.get('stderr', '')}\n{kr.get('stdout', '')}"
    if (kernel == "nanoda_bin" and "has overflowed its stack" in combined
            and "fatal runtime error: stack overflow" in combined):
        return "checker_limit_stack_overflow"
    if kernel == "lean4lean" and "(kernel) deterministic timeout" in combined:
        return "checker_limit_deterministic_timeout"
    return "fail"


class ProofAuditor:
    def __init__(
        self,
        tc_dir: pathlib.Path,
        cache_dir: pathlib.Path,
        evidence_dir: pathlib.Path,
        inventory_path: pathlib.Path,
        compile_timeout: int,
        checker_timeout: int,
        rss_limit_mb: float,
        require_sandbox: bool,
        keep_all_exports: bool,
        borrow_olean_dir: pathlib.Path | None = None,
    ) -> None:
        # Refuse canonical shared-memory paths before creating any artifact directories.
        require_disk_backed_path(cache_dir)
        require_disk_backed_path(evidence_dir)
        if borrow_olean_dir is not None:
            require_disk_backed_path(borrow_olean_dir)
        self.tc_dir = tc_dir
        self.cache_dir = cache_dir
        self.evidence_dir = evidence_dir
        self.evidence_dir.mkdir(parents=True, exist_ok=True)
        self.olean_dir = cache_dir / "olean"
        self.export_dir = cache_dir / "exports"
        self.tmp_dir = cache_dir / "tmp"
        self.roots_dir = cache_dir / "roots"
        self.log_dir = cache_dir / "logs"
        for d in (self.olean_dir, self.export_dir, self.tmp_dir, self.roots_dir, self.log_dir):
            d.mkdir(parents=True, exist_ok=True)
        self.borrow_olean_dir = borrow_olean_dir
        self.compile_timeout = compile_timeout
        self.checker_timeout = checker_timeout
        self.rss_limit_mb = rss_limit_mb
        self.keep_all_exports = keep_all_exports

        self.bwrap = probe_bwrap()
        if require_sandbox and not self.bwrap["sandbox_usable"]:
            raise RuntimeError(
                "FAIL_CLOSED_SANDBOX_REQUIRED: bwrap sandbox is unavailable on this host "
                f"({self.bwrap['status']}: {self.bwrap.get('probe_unshare_user_stderr', '')})"
            )

        self.inventory = json.loads(inventory_path.read_text(encoding="utf-8"))
        self.git_head = self.inventory["git_head"]
        self.lean_sha = self.inventory["toolchain"]["binaries"]["bin/lean"]["sha256"]
        self.leanexport_sha = self.inventory["toolchain"]["binaries"]["bin/leanexport"]["sha256"]
        self.checker_binaries: dict[str, str] = {}
        for rel in PINNED_CHECKER_BINARY_RELS:
            binfo = self.inventory["toolchain"]["binaries"].get(rel) or {}
            if "sha256" in binfo:
                self.checker_binaries[rel] = binfo["sha256"]
            elif (self.tc_dir / rel).exists():
                self.checker_binaries[rel] = sha256_file(self.tc_dir / rel)

        self.baseline_res = read_resources(disk_probe_dir=self.cache_dir)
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
                regression = f["path"] == INDEXED_REGRESSION_PATH
                module = "FastInitialRegression" if regression else f["module"]
                if module and (regression or f["category"] in ("runtime_closure_library", "public_proof_library", "example_bound_library")):
                    self.mod_info[module] = {
                        **f,
                        "module": module,
                        "package": p["package"],
                        "abs_path": REPO_ROOT / f["path"],
                    }
        self.compiled_ok: dict[str, dict[str, Any]] = {}
        self.compile_failed: dict[str, dict[str, Any]] = {}
        with acquire_compile_locks_nonblocking("official-header-binding"):
            self._bind_official_headers()

    def _bind_official_headers(self) -> None:
        """Replace approximate inventory headers before any library cache key is used."""
        inspector = self._ensure_inspector_bin()
        modules = sorted(self.mod_info)
        for offset in range(0, len(modules), 80):
            chunk = modules[offset:offset + 80]
            paths = [str(self.mod_info[m]["abs_path"]) for m in chunk]
            for m in chunk:
                if sha256_file(self.mod_info[m]["abs_path"]) != self.mod_info[m]["sha256"]:
                    raise RuntimeError(f"Source changed before official header parse: {m}")
            check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
            result = run_bounded(
                _wrap_flock_nonblocking([str(inspector), "--headers", *paths]),
                self._base_env(), timeout_s=self.compile_timeout,
                rss_limit_mb=self.rss_limit_mb, flock_wrapped=True)
            if result.get("lock_busy"):
                raise LockBusyRefusal("LOCK_BUSY_REFUSAL parsing official headers")
            if not result["ok"]:
                raise RuntimeError(f"Official header parse failed: {result['stderr'][-1000:]}")
            rows = admit_headers(result["stdout"], set(paths))
            for m, path in zip(chunk, paths):
                info = self.mod_info[m]
                if sha256_file(info["abs_path"]) != info["sha256"]:
                    raise RuntimeError(f"Source changed during official header parse: {m}")
                info["imports"] = rows[path]["imports"]
                info["is_split_module"] = rows[path]["is_split_module"]
                # An ambient old cache must not supply an unindexed repository
                # dependency as if it were a toolchain module. Modules explicitly
                # classified as `example_bound_library` import out-of-package
                # example modules and are never compiled; `compile_module` still
                # refuses unaccounted dependencies unconditionally.
                unaccounted = [
                    imported for imported in info["imports"]
                    if imported not in self.mod_info
                    and not self._olean_path(imported, self.tc_dir / "lib/lean").is_file()
                ]
                if unaccounted and info.get("category") != "example_bound_library":
                    raise RuntimeError(f"Unaccounted header dependency: {m} imports {unaccounted[0]}")

    def _toolchain_receipt_block(self) -> dict[str, Any]:
        return {
            "lean_version": self.inventory["toolchain"]["lean_version"],
            "lean_sha256": self.lean_sha,
            "leanexport_sha256": self.leanexport_sha,
            "checker_binaries": dict(sorted(self.checker_binaries.items())),
        }

    def _base_env(self) -> dict[str, str]:
        env = os.environ.copy()
        env["PATH"] = f"{self.tc_dir / 'bin'}:{env.get('PATH', '')}"
        env["LEAN_PATH"] = f"{self.olean_dir}:{self.tc_dir / 'lib' / 'lean'}"
        env["TMPDIR"] = str(self.tmp_dir)
        return env

    def _olean_path(self, module: str, base_dir: pathlib.Path | None = None) -> pathlib.Path:
        root = base_dir if base_dir is not None else self.olean_dir
        return (root / pathlib.Path(*module.split("."))).with_suffix(".olean")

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

    def _clear_module_outputs(self, ole: pathlib.Path, meta_path: pathlib.Path) -> None:
        targets = [meta_path, *module_artifact_candidates(ole).values()]
        for path in targets:
            if path.is_symlink():
                raise ValueError(f"symlinked compiler output refused: {path}")
            if path.exists() and not path.is_file():
                raise ValueError(f"non-regular compiler output refused: {path}")
        for path in targets:
            if path.exists():
                path.unlink()

    def _cleanup_regular_outputs(self, ole: pathlib.Path, meta_path: pathlib.Path) -> None:
        for path in [meta_path, *module_artifact_candidates(ole).values()]:
            if not path.is_symlink() and path.is_file():
                path.unlink(missing_ok=True)

    def _verify_memoized(self, mod: str, seen: set[str]) -> None:
        if mod in seen:
            return
        seen.add(mod)
        info = self.mod_info[mod]
        result = self.compiled_ok[mod]
        if sha256_file(info["abs_path"]) != result["source_sha256"]:
            raise RuntimeError(f"Source file changed during audit: {info['path']}")
        actual = module_artifact_digests(self._olean_path(mod), bool(info.get("is_split_module")))
        if result.get("module_artifacts_sha256") != actual:
            raise RuntimeError(f"Compiled module artifacts changed during audit: {mod}")
        for imp in info["imports"]:
            if imp in self.mod_info:
                if imp not in self.compiled_ok:
                    raise RuntimeError(f"Memoized module missing dependency record: {mod} -> {imp}")
                self._verify_memoized(imp, seen)

    def _try_borrow_olean(
        self,
        mod: str,
        expected_key: str,
        is_split: bool,
        dest_ole: pathlib.Path,
        dest_meta: pathlib.Path,
    ) -> dict[str, Any] | None:
        """Borrow only v2 metadata bound to the complete module artifact set.
        Legacy metadata is a cache miss; the read-only source is never repaired in place."""
        if self.borrow_olean_dir is None:
            return None
        b_ole = self._olean_path(mod, base_dir=self.borrow_olean_dir)
        b_meta = pathlib.Path(str(b_ole) + ".audit_meta.json")
        if b_meta.is_symlink() or not b_meta.is_file():
            return None
        if b_ole.resolve() == dest_ole.resolve():
            return None
        copied = False
        try:
            cached = json.loads(b_meta.read_text(encoding="utf-8"))
            if (
                not isinstance(cached, dict)
                or cached.get("schema") != MODULE_CACHE_SCHEMA
                or cached.get("build_key") != expected_key
            ):
                return None
            src_paths = module_artifact_paths(b_ole, is_split)
            artifacts = module_artifact_digests(b_ole, is_split)
            if artifacts != cached.get("module_artifacts_sha256") or artifacts["olean"] != cached.get("olean_sha256"):
                return None
            dest_candidates = module_artifact_candidates(dest_ole)
            # Refuse any destination symlink or non-regular entry before modifying anything.
            for path in [dest_meta, *dest_candidates.values()]:
                if path.is_symlink() or (path.exists() and not path.is_file()):
                    return None
            dest_ole.parent.mkdir(parents=True, exist_ok=True)
            self._clear_module_outputs(dest_ole, dest_meta)
            copied = True
            for role, src in src_paths.items():
                shutil.copy2(src, dest_candidates[role])
            if module_artifact_digests(dest_ole, is_split) != artifacts or dest_meta.is_symlink():
                self._cleanup_regular_outputs(dest_ole, dest_meta)
                return None
            dest_meta.write_text(json.dumps(cached, indent=2) + "\n", encoding="utf-8")
            return cached
        except Exception:
            if copied:
                self._cleanup_regular_outputs(dest_ole, dest_meta)
            return None

    def compile_module(self, mod: str) -> dict[str, Any]:
        if mod in self.compiled_ok:
            self._verify_memoized(mod, set())
            return self.compiled_ok[mod]
        if mod in self.compile_failed:
            return self.compile_failed[mod]

        info = self.mod_info[mod]
        src: pathlib.Path = info["abs_path"]
        src_sha = sha256_file(src)
        if src_sha != info["sha256"]:
            raise RuntimeError(f"Source file changed since inventory manifest: {info['path']}")

        # Compile repo-internal dependencies first; refuse any unaccounted import.
        dep_shas: dict[str, str] = {}
        dep_artifacts: dict[str, dict[str, str]] = {}
        dep_build_keys: dict[str, str] = {}
        for imp in info["imports"]:
            if imp not in self.mod_info and not self._olean_path(imp, self.tc_dir / "lib/lean").is_file():
                raise RuntimeError(f"Unaccounted header dependency: {mod} imports {imp}")
            if imp in self.mod_info:
                dep_res = self.compile_module(imp)
                if not dep_res["ok"]:
                    res = {
                        "module": mod,
                        "path": info["path"],
                        "source_sha256": src_sha,
                        "ok": False,
                        "status": dep_res.get("status", "dependency_compile_failed"),
                        "error": f"dependency_compile_failed:{imp}",
                        "cached": False,
                    }
                    self.compile_failed[mod] = res
                    return res
                dep_shas[imp] = dep_res["olean_sha256"]
                dep_artifacts[imp] = dep_res["module_artifacts_sha256"]
                dep_build_keys[imp] = dep_res["build_key"]

        ole = self._olean_path(mod)
        meta_path = pathlib.Path(str(ole) + ".audit_meta.json")
        is_split = bool(info.get("is_split_module"))
        expected_key = sha256_json(
            {
                "schema": MODULE_CACHE_SCHEMA,
                "module": mod,
                "source_sha256": src_sha,
                "lean_sha256": self.lean_sha,
                "dep_olean_sha256": dep_shas,
                "dep_artifacts_sha256": dep_artifacts,
                "dep_build_keys": dep_build_keys,
            }
        )
        if meta_path.is_file() and not meta_path.is_symlink():
            try:
                cached = json.loads(meta_path.read_text(encoding="utf-8"))
                if (
                    isinstance(cached, dict)
                    and cached.get("schema") == MODULE_CACHE_SCHEMA
                    and cached.get("build_key") == expected_key
                    and module_artifact_digests(ole, is_split) == cached.get("module_artifacts_sha256")
                    and cached["module_artifacts_sha256"]["olean"] == cached.get("olean_sha256")
                ):
                    res = {
                        "module": mod,
                        "path": info["path"],
                        "source_sha256": src_sha,
                        "build_key": expected_key,
                        "olean_sha256": cached["olean_sha256"],
                        "module_artifacts_sha256": cached["module_artifacts_sha256"],
                        "ok": True,
                        "cached": True,
                        "borrowed_cache": False,
                        "wall_s": 0.0,
                        "peak_rss_mb": 0.0,
                    }
                    self.compiled_ok[mod] = res
                    return res
            except Exception:
                pass

        borrowed = self._try_borrow_olean(mod, expected_key, is_split, ole, meta_path)
        if borrowed is not None:
            res = {
                "module": mod,
                "path": info["path"],
                "source_sha256": src_sha,
                "build_key": expected_key,
                "olean_sha256": borrowed["olean_sha256"],
                "module_artifacts_sha256": borrowed["module_artifacts_sha256"],
                "ok": True,
                "cached": True,
                "borrowed_cache": True,
                "wall_s": 0.0,
                "peak_rss_mb": 0.0,
            }
            self.compiled_ok[mod] = res
            return res

        check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
        ole.parent.mkdir(parents=True, exist_ok=True)
        self._clear_module_outputs(ole, meta_path)
        root_dir = self._module_root_dir(mod, src)
        # Lock protocol: acquire pure-compile.lock then lean-build.lock via non-blocking flock
        cmd = _wrap_flock_nonblocking(
            [
                str(self.tc_dir / "bin/lean"),
                "-j1",
                f"--root={root_dir}",
                "-o",
                str(ole),
                str(src),
            ]
        )
        run_res = run_bounded(
            cmd,
            self._base_env(),
            timeout_s=self.compile_timeout,
            rss_limit_mb=self.rss_limit_mb,
            flock_wrapped=True,
        )
        if run_res["peak_rss_mb"] > self.peak_compile_rss_mb:
            self.peak_compile_rss_mb = run_res["peak_rss_mb"]

        # Verify source did not change during compilation
        if sha256_file(src) != src_sha:
            self._cleanup_regular_outputs(ole, meta_path)
            raise RuntimeError(f"Source file mutated during compilation: {info['path']}")

        if not run_res["ok"] or not ole.exists():
            self._cleanup_regular_outputs(ole, meta_path)
            status = (
                "lock_busy_refused"
                if run_res.get("lock_busy")
                else ("budget_refused" if run_res.get("budget_refused") else "compile_failed")
            )
            res = {
                "module": mod,
                "path": info["path"],
                "source_sha256": src_sha,
                "ok": False,
                "status": status,
                "cached": False,
                "rc": run_res["rc"],
                "killed_reason": run_res["killed_reason"],
                "budget_refused": run_res["budget_refused"],
                "lock_busy": run_res["lock_busy"],
                "wall_s": run_res["wall_s"],
                "peak_rss_mb": run_res["peak_rss_mb"],
                "error": (
                    "lock_busy_refusal: pure-compile.lock or lean-build.lock held by another process"
                    if run_res.get("lock_busy")
                    else (run_res["stderr"] or run_res["stdout"])[-2000:]
                ),
            }
            self.compile_failed[mod] = res
            return res

        try:
            artifacts = module_artifact_digests(ole, is_split)
        except Exception:
            self._cleanup_regular_outputs(ole, meta_path)
            raise
        ole_sha = artifacts["olean"]
        if meta_path.is_symlink():
            self._cleanup_regular_outputs(ole, meta_path)
            raise ValueError(f"symlinked module metadata refused: {meta_path}")
        meta_path.write_text(
            json.dumps(
                {
                    "schema": MODULE_CACHE_SCHEMA,
                    "module": mod,
                    "build_key": expected_key,
                    "source_sha256": src_sha,
                    "lean_sha256": self.lean_sha,
                    "olean_sha256": ole_sha,
                    "module_artifacts_sha256": artifacts,
                    "dep_olean_sha256": dep_shas,
                    "dep_artifacts_sha256": dep_artifacts,
                    "dep_build_keys": dep_build_keys,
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
            "build_key": expected_key,
            "olean_sha256": ole_sha,
            "module_artifacts_sha256": artifacts,
            "ok": True,
            "cached": False,
            "borrowed_cache": False,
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
                if (m.get("src_sha256") == src_sha and m.get("lean_sha256") == self.lean_sha
                        and m.get("binary_sha256") == sha256_file(bin_path)):
                    return bin_path
            except Exception:
                pass
        c_path = bin_dir / "inspect_module.c"
        check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
        r1 = run_bounded(
            _wrap_flock_nonblocking(
                [
                    str(self.tc_dir / "bin/lean"),
                    "-j1",
                    "-c",
                    str(c_path),
                    str(src_path),
                ]
            ),
            self._base_env(),
            timeout_s=180,
            rss_limit_mb=self.rss_limit_mb,
            flock_wrapped=True,
        )
        if r1.get("lock_busy"):
            raise LockBusyRefusal("LOCK_BUSY_REFUSAL compiling inspect_module.lean")
        if not r1["ok"]:
            raise RuntimeError(f"Failed compiling inspect_module.lean to C: {r1['stderr'][-1000:]}")
        check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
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
            rss_limit_mb=self.rss_limit_mb,
        )
        if not r2["ok"]:
            raise RuntimeError(f"Failed linking inspect_module binary: {r2['stderr'][-1000:]}")
        meta_path.write_text(
            json.dumps({"src_sha256": src_sha, "lean_sha256": self.lean_sha, "binary_sha256": sha256_file(bin_path)}, indent=2) + "\n",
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
            check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
            cmd = _wrap_flock_nonblocking([str(inspector), *chunk])
            r = run_bounded(
                cmd,
                self._base_env(),
                timeout_s=max(180, self.compile_timeout),
                rss_limit_mb=self.rss_limit_mb,
                flock_wrapped=True,
            )
            if r.get("lock_busy"):
                raise LockBusyRefusal("LOCK_BUSY_REFUSAL running inspect_module")
            if not r["ok"]:
                if len(chunk) > 1 and "environment already contains" in r["stderr"]:
                    for single in chunk:
                        check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
                        r1 = run_bounded(
                            _wrap_flock_nonblocking([str(inspector), single]),
                            self._base_env(),
                            timeout_s=max(180, self.compile_timeout),
                            rss_limit_mb=self.rss_limit_mb,
                            flock_wrapped=True,
                        )
                        if r1.get("lock_busy"):
                            raise LockBusyRefusal(f"LOCK_BUSY_REFUSAL running inspect_module on {single}")
                        if not r1["ok"]:
                            raise RuntimeError(
                                f"inspect_module failed on {single} (rc={r1['rc']}): {r1['stderr'][-1000:]}"
                            )
                        all_data.update(admit_inspected_modules(r1["stdout"], {single}, self.mod_info))
                    continue
                raise RuntimeError(
                    f"inspect_module failed (rc={r['rc']}): {r['stderr'][-1000:]}"
                )
            parsed = admit_inspected_modules(r["stdout"], set(chunk), self.mod_info)
            all_data.update(parsed)
        return all_data

    def compile_synthetic_root(self, root_name: str, imports: list[str]) -> pathlib.Path:
        root_src = self.roots_dir / f"{root_name}.lean"
        root_ole = self.olean_dir / f"{root_name}.olean"
        content = "\n".join(f"import {m}" for m in sorted(set(imports))) + "\n"
        root_src.write_text(content, encoding="utf-8")
        check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
        cmd = _wrap_flock_nonblocking(
            [
                str(self.tc_dir / "bin/lean"),
                "-j1",
                f"--root={self.roots_dir}",
                "-o",
                str(root_ole),
                str(root_src),
            ]
        )
        r = run_bounded(
            cmd,
            self._base_env(),
            timeout_s=self.compile_timeout,
            rss_limit_mb=self.rss_limit_mb,
            flock_wrapped=True,
        )
        if r.get("lock_busy"):
            raise LockBusyRefusal(f"LOCK_BUSY_REFUSAL compiling synthetic root {root_name}")
        if not r["ok"]:
            raise RuntimeError(f"Synthetic root {root_name} compile failed: {r['stderr'][-1000:]}")
        return root_ole

    def _collect_transitive_sources(self, target_mods: list[str]) -> list[dict[str, Any]]:
        """Return repo-internal transitive import source bindings for closure(target_mods) - target_mods."""
        target_set = set(target_mods)
        closure = self._topo_closure(target_mods)
        entries: list[dict[str, Any]] = []
        for m in closure:
            if m in target_set:
                continue
            cres = self.compiled_ok.get(m)
            if cres is None:
                continue
            entries.append(
                {
                    "module": m,
                    "path": self.mod_info[m]["path"],
                    "source_sha256": cres["source_sha256"],
                    "olean_sha256": cres["olean_sha256"],
                }
            )
        return entries

    def export_and_replay(
        self,
        bundle_id: str,
        root_module: str,
        target_decls: list[str],
        kernels: list[str],
        keep_export: bool,
    ) -> dict[str, Any]:
        check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
        export_path = self.export_dir / f"{bundle_id}.ndjson"
        cmd = _wrap_flock_nonblocking(
            [str(self.tc_dir / "bin/leanexport"), root_module, "--", *target_decls]
        )
        exp_res = run_bounded(
            cmd,
            self._base_env(),
            timeout_s=max(240, self.checker_timeout),
            rss_limit_mb=self.rss_limit_mb,
            stdout_path=export_path,
            flock_wrapped=True,
        )
        if exp_res.get("lock_busy"):
            if export_path.exists():
                export_path.unlink()
            raise LockBusyRefusal(f"LOCK_BUSY_REFUSAL exporting {bundle_id}")
        if exp_res["peak_rss_mb"] > self.peak_export_rss_mb:
            self.peak_export_rss_mb = exp_res["peak_rss_mb"]
        if not exp_res["ok"] or not export_path.exists() or export_path.stat().st_size == 0:
            return {
                "bundle_id": bundle_id,
                "export_ok": False,
                "export_rc": exp_res["rc"],
                "export_killed_reason": exp_res["killed_reason"],
                "export_budget_refused": exp_res["budget_refused"],
                "export_error": exp_res["stderr"][-1500:],
                "export_wall_s": exp_res["wall_s"],
                "export_peak_rss_mb": exp_res["peak_rss_mb"],
            }

        export_sha = sha256_file(export_path)
        export_bytes = export_path.stat().st_size

        # Independent pure-Python NDJSON policy & type-statement digest analyzer (NOT an independent kernel)
        t_nd = time.monotonic()
        nd_analysis = analyze_export(export_path, target_subjects=target_decls)
        nd_wall_s = round(time.monotonic() - t_nd, 3)

        # Sequential independent kernel replays
        kernel_results: dict[str, Any] = {}
        for k in kernels:
            check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
            rel = KERNEL_TO_TC_REL.get(k)
            if rel is None:
                raise ValueError(f"Unknown kernel: {k}")
            bin_path = self.tc_dir / rel
            if k == "leanchecker":
                kcmd = [str(bin_path), "--silent", "--from-export", str(export_path)]
            elif k == "leanchecker-paranoid":
                kcmd = [str(bin_path), "--silent", "--from-export", str(export_path)]
            elif k == "lean4lean":
                kcmd = build_lean4lean_cmd(bin_path, export_path)
            elif k == "con-leche":
                kcmd = [str(bin_path), "--verified", "--jobs=1", str(export_path)]
            elif k == "con-ron":
                kcmd = [str(bin_path), "--verified", "--jobs=1", str(export_path)]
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
                kcmd = [str(bin_path), str(cfg_path)]
            else:
                raise ValueError(f"Unknown kernel: {k}")

            kr = run_bounded(
                _wrap_flock_nonblocking(kcmd),
                self._base_env(),
                timeout_s=self.checker_timeout,
                rss_limit_mb=self.rss_limit_mb,
                flock_wrapped=True,
            )
            if kr.get("lock_busy"):
                raise LockBusyRefusal(f"LOCK_BUSY_REFUSAL running {k} on {bundle_id}")
            if kr["peak_rss_mb"] > self.peak_checker_rss_mb:
                self.peak_checker_rss_mb = kr["peak_rss_mb"]
            status = classify_kernel_status(k, kr)
            log_path = self.log_dir / f"{bundle_id}_{k}.log"
            log_path.write_text(
                f"cmd: {json.dumps(kcmd)}\n"
                f"rc: {kr['rc']}\n"
                f"status: {status}\n"
                f"killed_reason: {kr['killed_reason']}\n"
                f"wall_s: {kr['wall_s']}\n"
                f"peak_rss_mb: {kr['peak_rss_mb']}\n"
                f"--- stdout ---\n{kr['stdout']}\n"
                f"--- stderr ---\n{kr['stderr']}\n",
                encoding="utf-8",
            )
            print(
                f"    [{bundle_id}] {k}: {status.upper()} "
                f"(rc={kr['rc']}, {kr['wall_s']}s, {kr['peak_rss_mb']}MB)",
                flush=True,
            )
            kernel_results[k] = {
                "ok": kr["ok"],
                "status": status,
                "rc": kr["rc"],
                "killed_reason": kr["killed_reason"],
                "budget_refused": kr["budget_refused"],
                "wall_s": kr["wall_s"],
                "peak_rss_mb": kr["peak_rss_mb"],
                "binary": str(bin_path),
                "binary_sha256": self.checker_binaries.get(rel) or sha256_file(bin_path),
                "cmd": kcmd,
                "log_path": str(log_path),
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
            "ndjson_analyzer_role": "policy_and_digest_analyzer_not_independent_kernel",
            "ndjson_analysis_wall_s": nd_wall_s,
            "ndjson_meta": nd_analysis["meta"],
            "ndjson_counts": nd_analysis["counts"],
            "ndjson_all_axioms": nd_analysis["all_axioms_in_export"],
            "ndjson_extra_axioms": nd_analysis["extra_axioms_in_export"],
            "ndjson_unsafe_decls": nd_analysis["unsafe_decls_in_export"],
            "ndjson_dangling_const_refs": nd_analysis["dangling_const_refs"],
            "ndjson_missing_subjects": nd_analysis["missing_subjects"],
            "ndjson_forbidden_axiom_subjects": nd_analysis["forbidden_axiom_subjects"],
            "ndjson_union_subject_axioms": nd_analysis["union_subject_axioms"],
            "ndjson_policy_ok": nd_analysis["policy_ok"],
            "subjects_count": nd_analysis["subjects_verified"],
            "subjects": nd_analysis["subjects"],
            "kernels": kernel_results,
            "kernels_passed_count": sum(1 for v in kernel_results.values() if v["ok"]),
            "kernels_attempted_count": len(kernel_results),
            "all_kernels_ok": all(v["ok"] for v in kernel_results.values()) and len(kernel_results) > 0,
        }

    def _package_coverage_scope(self, pkg_name: str, lib_files: list[dict[str, Any]], p: dict[str, Any]) -> tuple[str, str]:
        if not lib_files:
            return (
                "no_library_modules_test_only",
                "Package contains no library Lean modules; all Lean files are standalone test/vector harnesses checked separately under test-harnesses.json.",
            )
        ex_count = (p.get("counts_by_category") or {}).get("example_bound_library", {}).get("files", 0)
        if ex_count > 0:
            return (
                "complete_library_excl_example_bound",
                f"All non-example library modules compiled/audited; {ex_count} example-bound modules importing examples/ excluded.",
            )
        return ("complete_library", "All package library modules compiled and audited.")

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
        coverage_scope, coverage_note = self._package_coverage_scope(pkg_name, lib_files, p)
        target_mods = [f["module"] for f in lib_files]
        excluded_cli_mods: list[str] = []

        print(f"\n=== Auditing package: {pkg_name} ({len(target_mods)} modules, scope={coverage_scope}) ===", flush=True)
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
                print(f"  [FAIL compile] {m} ({res.get('status')}): {res.get('error', '')[:160]}", flush=True)
            elif not res["cached"] and (idx % 25 == 0 or len(closure) <= 40):
                print(
                    f"  [{idx}/{len(closure)}] compiled {m} ({res['wall_s']}s, {res['peak_rss_mb']}MB)",
                    flush=True,
                )

        compiled_target_mods = [m for m in target_mods if compile_results.get(m, {}).get("ok")]
        transitive_sources = self._collect_transitive_sources(compiled_target_mods)

        # Kernel-level inspection of all compiled target modules (loadExts := false)
        inspected: dict[str, Any] = {}
        if compiled_target_mods:
            inspected = self.inspect_modules(compiled_target_mods)

        all_non_helper_thms: list[str] = []
        public_non_helper_thms: list[str] = []
        private_non_helper_thms: list[str] = []
        user_declared_thms: list[str] = []
        user_declared_pub_thms: list[str] = []
        user_declared_priv_thms: list[str] = []
        compiler_inj_or_proj_thms: list[str] = []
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
            mod_user_pub = 0
            mod_user_priv = 0
            mod_inj_proj = 0
            for t in md["theorems"]:
                t_ax = set(t["axioms"])
                union_axioms.update(t_ax)
                mod_axioms.update(t_ax)
                extra = sorted(t_ax - STANDARD_PERMITTED_AXIOMS)
                if extra:
                    extra_axiom_thms[t["name"]] = extra
                hkind = t.get("helper_kind", "compiler_helper" if t["helper"] else "user_theorem")
                if not t["helper"]:
                    all_non_helper_thms.append(t["name"])
                    if t["private"]:
                        private_non_helper_thms.append(t["name"])
                        mod_priv_thms.append(t["name"])
                    else:
                        public_non_helper_thms.append(t["name"])
                        mod_pub_thms.append(t["name"])
                    if hkind == "user_theorem":
                        user_declared_thms.append(t["name"])
                        if t["private"]:
                            user_declared_priv_thms.append(t["name"])
                            mod_user_priv += 1
                        else:
                            user_declared_pub_thms.append(t["name"])
                            mod_user_pub += 1
                    else:
                        compiler_inj_or_proj_thms.append(t["name"])
                        mod_inj_proj += 1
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
                    "user_declared_public_theorems": mod_user_pub,
                    "user_declared_private_theorems": mod_user_priv,
                    "compiler_inj_or_proj_theorems": mod_inj_proj,
                    "union_axioms": sorted(mod_axioms),
                }
            )

        # A shared elaborator-generated declaration can occur in multiple module
        # inventories. Replay every distinct name once while preserving occurrence
        # counts separately; per-module summaries still describe their inventories.
        non_helper_occurrences = len(all_non_helper_thms)
        duplicate_non_helper_subjects: dict[str, int] = {}
        for name in all_non_helper_thms:
            duplicate_non_helper_subjects[name] = duplicate_non_helper_subjects.get(name, 0) + 1
        duplicate_non_helper_subjects = {
            name: count for name, count in duplicate_non_helper_subjects.items() if count > 1
        }
        all_non_helper_thms = list(dict.fromkeys(all_non_helper_thms))
        public_non_helper_thms = list(dict.fromkeys(public_non_helper_thms))
        private_non_helper_thms = list(dict.fromkeys(private_non_helper_thms))
        user_declared_thms = list(dict.fromkeys(user_declared_thms))
        user_declared_pub_thms = list(dict.fromkeys(user_declared_pub_thms))
        user_declared_priv_thms = list(dict.fromkeys(user_declared_priv_thms))
        compiler_inj_or_proj_thms = list(dict.fromkeys(compiler_inj_or_proj_thms))

        # Export & multi-kernel replay if requested and theorems exist
        replay_res: dict[str, Any] | None = None
        if kernels and compiled_target_mods and all_non_helper_thms:
            replay_decls = all_non_helper_thms
            if max_replay_subjects is not None and len(replay_decls) > max_replay_subjects:
                replay_decls = replay_decls[:max_replay_subjects]
            safe_id = pkg_name.replace("-", "_")
            thm_mods = [
                row["module"]
                for row in per_module_summary
                if (row["non_helper_public_theorems"] + row["non_helper_private_theorems"]) > 0
            ]
            export_roots = thm_mods or compiled_target_mods
            if len(export_roots) == 1:
                root_mod = export_roots[0]
            else:
                root_mod = f"AuditRoot_{safe_id}"
                self.compile_synthetic_root(root_mod, export_roots)
            print(
                f"  Exporting & replaying {len(replay_decls)} non-helper theorems "
                f"({len(user_declared_thms)} user + {len(compiler_inj_or_proj_thms)} ctor_inj/struct_prop_proj) "
                f"for {pkg_name} across {kernels}...",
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
                    f"{k}={v['status'].upper()}({v['wall_s']}s/{v['peak_rss_mb']}MB)"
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

        static_target_thms = sum(
            self.mod_info[m]["theorems_total"] for m in target_mods if m in self.mod_info
        )
        receipt = {
            "schema": "lakeport.proof-audit.package-receipt/2",
            "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "git_head": self.git_head,
            "package": pkg_name,
            "in_doc263_historical_28": p["in_doc263_historical_28"],
            "coverage_scope": coverage_scope,
            "coverage_note": coverage_note,
            "toolchain": self._toolchain_receipt_block(),
            "sandbox": self.bwrap,
            "resource_limits": {
                "rss_limit_mb": self.rss_limit_mb,
                "compile_timeout_s": self.compile_timeout,
                "checker_timeout_s": self.checker_timeout,
                "min_mem_available_gib": MIN_MEM_AVAIL_GIB,
                "min_cgroup_headroom_gib": MIN_CGROUP_HEADROOM_GIB,
            },
            "scope_caveat": "Independent logical kernel replay verifies Lean proof terms and axiom closures only; it does NOT verify C/Wasm runtime conformance or FFI/extern/implemented_by implementations.",
            "modules_targeted": len(target_mods),
            "modules_compiled_ok": len(compiled_target_mods),
            "modules_failed": failed_mods,
            "excluded_cli_modules_count": len(excluded_cli_mods),
            "excluded_cli_modules": excluded_cli_mods,
            "excluded_cli_static_theorems_inventory": sum(
                f.get("theorems_total", 0) for f in lib_files if f["module"] in excluded_cli_mods
            ),
            "static_declared_theorems_inventory": static_target_thms,
            "elaborated_theorem_infos_total": total_elaborated_thm_infos,
            "non_helper_theorems_total": len(all_non_helper_thms),
            "non_helper_theorem_occurrences_total": non_helper_occurrences,
            "duplicate_non_helper_subject_occurrences": duplicate_non_helper_subjects,
            "non_helper_public_theorems": len(public_non_helper_thms),
            "non_helper_private_theorems": len(private_non_helper_thms),
            "user_declared_theorems_kernel": len(user_declared_thms),
            "user_declared_public_theorems_kernel": len(user_declared_pub_thms),
            "user_declared_private_theorems_kernel": len(user_declared_priv_thms),
            "compiler_inj_or_proj_theorems": len(compiler_inj_or_proj_thms),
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
            "transitive_source_files": transitive_sources,
        }
        pkg_out_dir = self.evidence_dir / "packages"
        pkg_out_dir.mkdir(parents=True, exist_ok=True)
        out_path = pkg_out_dir / f"{pkg_name}.json"
        out_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")

        if replay_res and replay_res.get("export_ok"):
            subj_out = pkg_out_dir / f"{pkg_name}.subjects.json"
            subj_out.write_text(
                json.dumps(
                    {
                        "package": pkg_name,
                        "git_head": self.git_head,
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
        """Audit exact named priority obligation bundles (six kernels by default),
        transitive source closure, full checker binary digests, and kept exports:
        1. `scheduler`: all user-declared + compiler-generated non-helper theorems of `LakeportCli.Build.LeanScheduler`
        2. `renderer_fast_placement`: all 48 `FastPlacementRegression` subjects + all theorems of
           `FastPlacement`, `FastPlacementProof`, `Placement`, `CompleteDiff`.
        3. `renderer_indexed_base_diff`: all non-helper theorems of the six indexed renderer
           library modules and FastInitialRegression, including all 48 placement subjects.
        """
        if selected is not None and (not selected or selected - set(SUPPORTED_BUNDLES)):
            raise ValueError(f"unsupported or empty priority bundle selection: {sorted(selected)}")
        bundles_dir = self.evidence_dir / "bundles"
        bundles_dir.mkdir(parents=True, exist_ok=True)
        results: dict[str, Any] = {}

        # 1. Scheduler bundle
        if selected is None or "scheduler" in selected:
            with acquire_compile_locks_nonblocking("bundle:scheduler"):
                print("\n=== Priority Bundle 1: scheduler (LakeportCli.Build.LeanScheduler) ===", flush=True)
                c_res = self.compile_module("LakeportCli.Build.LeanScheduler")
                if not c_res["ok"]:
                    raise RuntimeError(f"LeanScheduler failed to compile: {c_res}")
                insp = self.inspect_modules(["LakeportCli.Build.LeanScheduler"])["LakeportCli.Build.LeanScheduler"]
                non_helper = [t["name"] for t in insp["theorems"] if not t["helper"]]
                pub_thms = [t["name"] for t in insp["theorems"] if not t["helper"] and not t["private"]]
                priv_thms = [t["name"] for t in insp["theorems"] if not t["helper"] and t["private"]]
                user_pub = [t["name"] for t in insp["theorems"] if t.get("helper_kind") == "user_theorem" and not t["private"]]
                user_priv = [t["name"] for t in insp["theorems"] if t.get("helper_kind") == "user_theorem" and t["private"]]
                inj_proj = [t["name"] for t in insp["theorems"] if not t["helper"] and t.get("helper_kind") != "user_theorem"]
                trans_sources = self._collect_transitive_sources(["LakeportCli.Build.LeanScheduler"])
                rep = self.export_and_replay(
                    bundle_id="priority_scheduler",
                    root_module="LakeportCli.Build.LeanScheduler",
                    target_decls=non_helper,
                    kernels=kernels,
                    keep_export=True,
                )
                sched_info = self.mod_info["LakeportCli.Build.LeanScheduler"]
                sched_receipt = {
                    "schema": "lakeport.proof-audit.bundle-receipt/2",
                    "bundle": "scheduler",
                    "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                    "git_head": self.git_head,
                    "toolchain": self._toolchain_receipt_block(),
                    "sandbox": self.bwrap,
                    "resource_limits": {
                        "rss_limit_mb": self.rss_limit_mb,
                        "compile_timeout_s": self.compile_timeout,
                        "checker_timeout_s": self.checker_timeout,
                    },
                    "source_files": [
                        {
                            "module": "LakeportCli.Build.LeanScheduler",
                            "path": sched_info["path"],
                            "source_sha256": c_res["source_sha256"],
                            "olean_sha256": c_res["olean_sha256"],
                        }
                    ],
                    "transitive_source_files": trans_sources,
                    "static_declared_public_count": sched_info["theorems_public"],
                    "static_declared_private_count": sched_info["theorems_private"],
                    "static_declared_total_count": sched_info["theorems_total"],
                    "user_declared_public_count": len(user_pub),
                    "user_declared_private_count": len(user_priv),
                    "compiler_inj_or_proj_count": len(inj_proj),
                    "compiler_inj_or_proj_names": inj_proj,
                    "non_helper_public_count": len(pub_thms),
                    "non_helper_private_count": len(priv_thms),
                    "replay": rep,
                }
                (bundles_dir / "scheduler.json").write_text(json.dumps(sched_receipt, indent=2) + "\n", encoding="utf-8")
                results["scheduler"] = sched_receipt

        # 2. Renderer FastPlacement bundle (including exact 48 FastPlacementRegression subjects)
        if selected is None or "renderer_fast_placement" in selected:
            with acquire_compile_locks_nonblocking("bundle:renderer_fast_placement"):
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
                trans_sources = self._collect_transitive_sources(fp_mods)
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
                    "schema": "lakeport.proof-audit.bundle-receipt/2",
                    "bundle": "renderer_fast_placement",
                    "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                    "git_head": self.git_head,
                    "toolchain": self._toolchain_receipt_block(),
                    "sandbox": self.bwrap,
                    "resource_limits": {
                        "rss_limit_mb": self.rss_limit_mb,
                        "compile_timeout_s": self.compile_timeout,
                        "checker_timeout_s": self.checker_timeout,
                    },
                    "source_files": fp_sources,
                    "transitive_source_files": trans_sources,
                    "fast_placement_regression_48_count": len(fp_48),
                    "fast_placement_regression_48_missing": fp_48_missing,
                    "fast_placement_regression_48_axioms": fp_48_axioms,
                    "replay": fp_rep,
                }
                (bundles_dir / "renderer_fast_placement.json").write_text(json.dumps(fp_receipt, indent=2) + "\n", encoding="utf-8")
                results["renderer_fast_placement"] = fp_receipt
        if selected is None or "renderer_indexed_base_diff" in selected:
            results["renderer_indexed_base_diff"] = self.audit_indexed_renderer_bundle(kernels)
        if selected is None or "initializer_semantics" in selected:
            results["initializer_semantics"] = self.audit_initializer_bundle(kernels)
        if selected is None or "required_split_guards" in selected:
            results["required_split_guards"] = self.audit_required_split_guards_bundle(kernels)
        return results

    def audit_required_split_guards_bundle(self, kernels: list[str]) -> dict[str, Any]:
        """Replay the LakeportCli.WasmSplit guard theorems across independent kernels."""
        modules = list(REQUIRED_SPLIT_GUARD_MODULES)
        missing = [module for module in modules if module not in self.mod_info]
        if missing:
            raise RuntimeError(f"Required-split inventory missing modules: {missing}")
        with acquire_compile_locks_nonblocking("bundle:required_split_guards"):
            sources = []
            for module in modules:
                result = self.compile_module(module)
                if not result["ok"]:
                    raise RuntimeError(f"Required-split module {module} failed to compile: {result}")
                sources.append({"module": module, "path": self.mod_info[module]["path"],
                                "source_sha256": result["source_sha256"],
                                "olean_sha256": result["olean_sha256"]})
            inspected = self.inspect_modules(modules)
            if set(inspected) != set(modules):
                raise RuntimeError("Required-split inspector module inventory mismatch")
            by_module = {module: sorted({t["name"] for t in inspected[module]["theorems"]
                                        if not t["helper"]}) for module in modules}
            targets = sorted({name for names in by_module.values() for name in names})
            if not set(REQUIRED_SPLIT_GUARD_SUBJECTS) <= set(targets):
                raise RuntimeError("Required-split inspector omitted required guard subjects")
            root = "AuditRoot_required_split_guards"
            self.compile_synthetic_root(root, modules)
            replay = self.export_and_replay(bundle_id="required_split_guards", root_module=root,
                                            target_decls=targets, kernels=kernels, keep_export=True)
            if set(replay.get("subjects", {})) != set(targets):
                raise RuntimeError("Required-split export subject inventory mismatch")
            receipt = {
                "schema": "lakeport.proof-audit.bundle-receipt/2",
                "bundle": "required_split_guards",
                "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "git_head": self.git_head, "toolchain": self._toolchain_receipt_block(),
                "sandbox": self.bwrap,
                "resource_limits": {"rss_limit_mb": self.rss_limit_mb,
                                    "compile_timeout_s": self.compile_timeout,
                                    "checker_timeout_s": self.checker_timeout},
                "coverage_scope": "required_split_admission_guard_terms_and_descriptor_guard",
                "coverage_note": "Independent six-kernel replay of the pure WasmSplit admission/descriptor guard terms; Binaryen execution, browser instantiation and progressive delivery remain separate runtime gates.",
                "source_files": sources,
                "transitive_source_files": self._collect_transitive_sources(modules),
                "target_modules": modules, "theorem_subjects_by_module": by_module,
                "required_guard_subjects": list(REQUIRED_SPLIT_GUARD_SUBJECTS),
                "replay": replay,
            }
            destination = self.evidence_dir / "bundles" / "required_split_guards.json"
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
            return receipt

    def audit_initializer_bundle(self, kernels: list[str]) -> dict[str, Any]:
        """Replay all initializer theorem terms, including private non-helper subjects.

        ArtifactBridge has no declared theorem: including it binds its source/import
        closure, but does not turn its IO or the compiler into proved behavior.
        """
        modules = list(INITIALIZER_MODULES)
        missing = [module for module in modules if module not in self.mod_info]
        if missing:
            raise RuntimeError(f"Initializer inventory missing modules: {missing}")
        with acquire_compile_locks_nonblocking("bundle:initializer_semantics"):
            sources = []
            for module in modules:
                result = self.compile_module(module)
                if not result["ok"]:
                    raise RuntimeError(f"Initializer module {module} failed to compile: {result}")
                sources.append({"module": module, "path": self.mod_info[module]["path"],
                                "source_sha256": result["source_sha256"],
                                "olean_sha256": result["olean_sha256"]})
            inspected = self.inspect_modules(modules)
            if set(inspected) != set(modules):
                raise RuntimeError("Initializer inspector module inventory mismatch")
            by_module = {module: sorted({t["name"] for t in inspected[module]["theorems"]
                                        if not t["helper"]}) for module in modules}
            for module, names in by_module.items():
                if not names and module != "LakeportCli.InitArtifactBridge":
                    raise RuntimeError(f"Initializer module has no inspected theorem subjects: {module}")
            targets = sorted({name for names in by_module.values() for name in names})
            if not set(INITIALIZER_REQUIRED_SUBJECTS) <= set(targets):
                raise RuntimeError("Initializer inspector omitted required semantic soundness subjects")
            root = "AuditRoot_initializer_semantics"
            self.compile_synthetic_root(root, modules)
            replay = self.export_and_replay(bundle_id="initializer_semantics", root_module=root,
                                            target_decls=targets, kernels=kernels, keep_export=True)
            if set(replay.get("subjects", {})) != set(targets):
                raise RuntimeError("Initializer export subject inventory mismatch")
            receipt = {
                "schema": "lakeport.proof-audit.bundle-receipt/2",
                "bundle": "initializer_semantics",
                "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "git_head": self.git_head, "toolchain": self._toolchain_receipt_block(),
                "sandbox": self.bwrap,
                "resource_limits": {"rss_limit_mb": self.rss_limit_mb,
                                    "compile_timeout_s": self.compile_timeout,
                                    "checker_timeout_s": self.checker_timeout},
                "coverage_scope": "seven_initializer_production_modules_all_non_helper_theorems",
                "coverage_note": "Logical terms and named assumptions only; ArtifactBridge source binding is not an IO correctness theorem. C parsing adequacy, artifact association, compilation, native/Wasm behavior and host conformance need separate evidence.",
                "source_files": sources,
                "transitive_source_files": self._collect_transitive_sources(modules),
                "target_modules": modules, "theorem_subjects_by_module": by_module,
                "required_semantic_subjects": list(INITIALIZER_REQUIRED_SUBJECTS),
                "replay": replay,
            }
            destination = self.evidence_dir / "bundles" / "initializer_semantics.json"
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
            return receipt

    def audit_indexed_renderer_bundle(self, kernels: list[str]) -> dict[str, Any]:
        """Replay logical declarations, never benchmark or host runtime acceptance."""
        modules = list(INDEXED_RENDERER_MODULES)
        missing_modules = [m for m in modules if m not in self.mod_info]
        if missing_modules:
            raise RuntimeError(f"Indexed renderer inventory missing modules: {missing_modules}")
        required = list(self.inventory["priority_new_obligations"]["renderer_fast_placement"]["fast_placement_regression_subjects"])
        if len(required) != 48 or len(set(required)) != 48:
            raise RuntimeError("Indexed renderer requires the exact 48 placement subject inventory")
        with acquire_compile_locks_nonblocking("bundle:renderer_indexed_base_diff"):
            sources = []
            for module in modules:
                result = self.compile_module(module)
                if not result["ok"]:
                    raise RuntimeError(f"Indexed renderer module {module} failed to compile: {result}")
                sources.append({"module": module, "path": self.mod_info[module]["path"],
                                "source_sha256": result["source_sha256"],
                                "olean_sha256": result["olean_sha256"]})
            inspected = self.inspect_modules(modules)
            if set(inspected) != set(modules):
                raise RuntimeError("Indexed renderer inspector module inventory mismatch")
            by_module = {m: sorted({t["name"] for t in inspected[m]["theorems"] if not t["helper"]})
                         for m in modules}
            if any(not names for names in by_module.values()):
                raise RuntimeError("Indexed renderer module has no inspected theorem subjects")
            targets = sorted({name for names in by_module.values() for name in names})
            if not set(required) <= set(targets):
                raise RuntimeError("Indexed renderer inspector omitted placement subjects")
            root = "AuditRoot_renderer_indexed_base_diff"
            self.compile_synthetic_root(root, modules)
            replay = self.export_and_replay(bundle_id="renderer_indexed_base_diff", root_module=root,
                                            target_decls=targets, kernels=kernels, keep_export=True)
            if set(replay.get("subjects", {})) != set(targets):
                raise RuntimeError("Indexed renderer export subject inventory mismatch")
            receipt = {
                "schema": "lakeport.proof-audit.bundle-receipt/2",
                "bundle": "renderer_indexed_base_diff",
                "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "git_head": self.git_head, "toolchain": self._toolchain_receipt_block(),
                "sandbox": self.bwrap,
                "resource_limits": {"rss_limit_mb": self.rss_limit_mb,
                                    "compile_timeout_s": self.compile_timeout,
                                    "checker_timeout_s": self.checker_timeout},
                "coverage_scope": "ten_modules_including_operations_forest_remove_create_and_fast_initial_regression",
                "coverage_note": "All inspected non-helper theorems; no C/Wasm codegen, runtime stress, host conformance or benchmark claim. Standalone FastPlacementRegression execution is separate.",
                "source_files": sources,
                "transitive_source_files": self._collect_transitive_sources(modules),
                "target_modules": modules, "theorem_subjects_by_module": by_module,
                "fast_placement_regression_48_count": len(required),
                "fast_placement_regression_48_missing": [],
                "replay": replay,
            }
            destination = self.evidence_dir / "bundles" / "renderer_indexed_base_diff.json"
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
            return receipt

    def audit_test_harnesses(self) -> list[dict[str, Any]]:
        """Typecheck key current standalone test harnesses directly against compiled oleans
        (sequential, non-blocking flock, bounded RSS/timeout). Note: this runs the Lean 4.35.0
        kernel (and prints `#print axioms` output where present); it is not 6-kernel replay."""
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
            ("packages/lakeport-host/tests/RendererLayerB.lean", ["LakeportHost.Renderer.Diff"]),
            ("packages/lakeport-desktop/tests/http-spans/HttpSpanConsumer.lean", ["LakeportEffects.Codec"]),
            ("packages/lakeport-desktop/tests/ws-spans/SpanConsumer.lean", ["LakeportEffects.Codec"]),
            ("packages/lakeport-desktop/linux/tests/NativeEventVectors.lean", ["LakeportWeb.Wire2.Request2"]),
            ("packages/lakeport-effects/tests/TypedOutcomes.lean", ["LakeportEffects.Laws"]),
            ("packages/lakeport-effects/tests/OutcomeCodecVectors.lean", ["LakeportEffects.Codec"]),
            (
                "packages/lakeport-web/tests/KeyedReorderRoot.lean",
                [
                    "LakeportWeb.Entry2.Root",
                    "LakeportWeb.Session2.App",
                    "Lakeport.Producer.AppAdapter",
                    "LakeportDataCodec.Payload",
                ],
            ),
        ]
        out: list[dict[str, Any]] = []
        with acquire_compile_locks_nonblocking("test_harnesses"):
            for rel, deps in harnesses:
                p = REPO_ROOT / rel
                if not p.exists():
                    out.append({"path": rel, "ok": False, "status": "missing", "error": "missing"})
                    continue
                dep_failed = None
                for d in deps:
                    dr = self.compile_module(d)
                    if not dr["ok"]:
                        dep_failed = d
                        break
                if dep_failed is not None:
                    out.append(
                        {
                            "path": rel,
                            "source_sha256": sha256_file(p),
                            "ok": False,
                            "status": "dependency_compile_failed",
                            "error": f"dependency_compile_failed:{dep_failed}",
                        }
                    )
                    continue
                check_resource_guard(self.baseline_oom_kill, disk_probe_dir=self.cache_dir)
                cmd = _wrap_flock_nonblocking(
                    [
                        str(self.tc_dir / "bin/lean"),
                        "-j1",
                        str(p),
                    ]
                )
                r = run_bounded(
                    cmd,
                    self._base_env(),
                    timeout_s=self.compile_timeout,
                    rss_limit_mb=self.rss_limit_mb,
                    flock_wrapped=True,
                )
                if r["peak_rss_mb"] > self.peak_compile_rss_mb:
                    self.peak_compile_rss_mb = r["peak_rss_mb"]
                status = (
                    "pass"
                    if r["ok"]
                    else (
                        "lock_busy_refused"
                        if r.get("lock_busy")
                        else ("budget_refused" if r.get("budget_refused") else "fail")
                    )
                )
                log_path = self.log_dir / f"harness_{p.stem}.log"
                log_path.write_text(
                    f"path: {rel}\ncmd: {json.dumps(cmd)}\nrc: {r['rc']}\nstatus: {status}\n"
                    f"wall_s: {r['wall_s']}\npeak_rss_mb: {r['peak_rss_mb']}\n"
                    f"--- stdout ---\n{r['stdout']}\n--- stderr ---\n{r['stderr']}\n",
                    encoding="utf-8",
                )
                row = {
                    "path": rel,
                    "git_head": self.git_head,
                    "source_sha256": sha256_file(p),
                    "verification_layer": "lean_4_35_0_kernel_typecheck",
                    "ok": r["ok"],
                    "status": status,
                    "rc": r["rc"],
                    "killed_reason": r["killed_reason"],
                    "budget_refused": r["budget_refused"],
                    "wall_s": r["wall_s"],
                    "peak_rss_mb": r["peak_rss_mb"],
                    "log_path": str(log_path),
                    "stdout": r["stdout"].strip()[:2000],
                    "stderr": r["stderr"].strip()[:1000],
                }
                print(f"  [HARNESS {rel}] {status.upper()} ({r['wall_s']}s, {r['peak_rss_mb']}MB)", flush=True)
                out.append(row)
                (self.evidence_dir / "test-harnesses.json").write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
        (self.evidence_dir / "test-harnesses.json").write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
        return out


def parse_selector_list(raw: str, allowed: list[str] | tuple[str, ...], label: str) -> list[str]:
    values = [value.strip() for value in raw.split(",")]
    if not values or any(not value for value in values):
        raise ValueError(f"{label} must contain nonempty names")
    if len(values) != len(set(values)):
        raise ValueError(f"duplicate {label} names")
    unknown = sorted(set(values) - set(allowed))
    if unknown:
        raise ValueError(f"unknown {label}: {', '.join(unknown)}; supported: {', '.join(allowed)}")
    return values


def replay_errors(replay: dict[str, Any] | None, requested_kernels: list[str]) -> list[str]:
    if not isinstance(replay, dict):
        return ["missing requested proof replay"]
    errors = []
    if replay.get("export_ok") is not True:
        errors.append("proof export failed")
    if replay.get("ndjson_policy_ok") is not True:
        errors.append("export axiom/digest policy failed or was not completed")
    if type(replay.get("subjects_count")) is not int or replay["subjects_count"] <= 0:
        errors.append("proof replay has no theorem subjects")
    actual = replay.get("kernels", {})
    if not isinstance(actual, dict):
        return errors + ["malformed kernel result inventory"]
    if set(actual) != set(requested_kernels):
        errors.append("kernel result inventory differs from the requested kernels")
    for kernel in requested_kernels:
        row = actual.get(kernel, {})
        if row.get("ok") is not True or type(row.get("rc")) is not int or row["rc"] != 0:
            errors.append(f"requested kernel did not pass: {kernel}")
    return errors


def audit_unit_result(kind: str, name: str, receipt: Any, kernels: list[str]) -> dict[str, Any]:
    """Derive command success from executed unit results, not printed aggregate counters."""
    errors: list[str] = []
    if kind == "harnesses":
        if not isinstance(receipt, list) or not receipt or any(row.get("ok") is not True for row in receipt):
            errors.append("one or more standalone harnesses failed, were missing, or were not run")
    elif kind == "package":
        if receipt.get("kernel_compile_and_axiom_ok") is not True:
            errors.append("package compile or axiom audit failed")
        targeted = receipt.get("modules_targeted")
        compiled = receipt.get("modules_compiled_ok")
        if type(targeted) is not int or targeted < 0 or type(compiled) is not int or compiled != targeted:
            errors.append("not all targeted package modules compiled")
        replay = receipt.get("replay")
        if replay is not None or (kernels and receipt.get("non_helper_theorems_total", 0) > 0):
            errors.extend(replay_errors(replay, kernels))
    elif kind == "bundle":
        errors.extend(replay_errors(receipt.get("replay"), kernels))
    else:
        errors.append("unknown audit unit kind")
    result = {"kind": kind, "name": name, "ok": not errors, "errors": errors}
    if kind in ("package", "bundle"):
        replay = receipt.get("replay") or {}
        result["kernels_requested"] = list(kernels)
        result["kernels_executed"] = sorted(replay.get("kernels", {}))
        if kind == "package":
            result["coverage_scope"] = receipt.get("coverage_scope")
            result["modules_targeted"] = receipt.get("modules_targeted")
            result["theorem_subjects"] = receipt.get("non_helper_theorems_total")
    return result


def main(argv: list[str] | None = None) -> int:
    started_at = datetime.datetime.now(datetime.timezone.utc).isoformat()
    ap = argparse.ArgumentParser(description="Sequential Lean 4.35.0 proof audit & multi-kernel replay runner.")
    ap.add_argument("--toolchain", type=pathlib.Path, default=DEFAULT_TC)
    ap.add_argument("--cache-dir", type=pathlib.Path, default=CACHE_ROOT)
    ap.add_argument("--borrow-olean-dir", type=pathlib.Path, default=None, help="Optional read-only olean cache dir to borrow hash-verified oleans from")
    ap.add_argument("--evidence-dir", type=pathlib.Path, default=EVIDENCE_DIR)
    ap.add_argument("--inventory", type=pathlib.Path, default=None, help="Path to inventory.json (defaults to <evidence-dir>/inventory.json)")
    ap.add_argument("--packages", type=str, default="", help="Comma-separated packages, or 'all'")
    ap.add_argument("--priority-bundles", action="store_true")
    ap.add_argument("--bundle", type=str, default="", help=f"Comma-separated bundle names ({','.join(SUPPORTED_BUNDLES)})")
    ap.add_argument("--test-harnesses", action="store_true")
    ap.add_argument(
        "--kernels",
        type=str,
        default=",".join(ALL_KERNELS),
        help="Comma-separated independent kernels to run (or 'none')",
    )
    ap.add_argument("--compile-timeout", type=int, default=300)
    ap.add_argument("--checker-timeout", type=int, default=300)
    ap.add_argument("--rss-limit-mb", type=float, default=DEFAULT_RSS_LIMIT_MB)
    ap.add_argument("--require-sandbox", action="store_true", help="Fail closed if bwrap sandbox is unavailable")
    ap.add_argument("--keep-all-exports", action="store_true")
    args = ap.parse_args(argv)

    # Validate requests before creating directories, probing a sandbox, or launching tools.
    if not (args.priority_bundles or args.bundle or args.packages or args.test_harnesses):
        ap.error("select --bundle, --priority-bundles, --packages, or --test-harnesses")
    if args.compile_timeout <= 0 or args.checker_timeout <= 0:
        ap.error("compile and checker timeouts must be positive")
    if not math.isfinite(args.rss_limit_mb) or not 0 < args.rss_limit_mb <= MAX_RSS_LIMIT_MB:
        ap.error("--rss-limit-mb must be finite, positive and at most 3072")
    try:
        kernels = [] if args.kernels.strip().lower() == "none" else parse_selector_list(args.kernels, ALL_KERNELS, "kernel")
        selected_bundles = set(parse_selector_list(args.bundle, SUPPORTED_BUNDLES, "bundle")) if args.bundle else None
    except ValueError as error:
        ap.error(str(error))
    inv_path = args.inventory
    if inv_path is None:
        candidate = args.evidence_dir / "inventory.json"
        inv_path = candidate if candidate.exists() else (EVIDENCE_DIR / "inventory.json")

    packages: list[str] = []
    if args.packages:
        try:
            inventory = json.loads(inv_path.read_text(encoding="utf-8"))
            known_packages = [row["package"] for row in inventory["packages"]]
            if not known_packages or len(known_packages) != len(set(known_packages)):
                raise ValueError("empty or duplicate inventory package list")
            if args.packages.strip().lower() == "all":
                packages = [name for name in PRIORITY_PACKAGE_ORDER if name in known_packages]
                packages.extend(name for name in known_packages if name not in packages)
            else:
                packages = parse_selector_list(args.packages, known_packages, "package")
        except (OSError, ValueError, KeyError, TypeError) as error:
            ap.error(f"invalid package request/inventory: {error}")

    try:
        require_disk_backed_path(args.cache_dir)
        require_disk_backed_path(args.evidence_dir)
        if args.borrow_olean_dir is not None:
            require_disk_backed_path(args.borrow_olean_dir)
        preflight = check_resource_guard(None, disk_probe_dir=args.cache_dir)
        auditor = ProofAuditor(
            tc_dir=args.toolchain,
            cache_dir=args.cache_dir,
            evidence_dir=args.evidence_dir,
            inventory_path=inv_path,
            compile_timeout=args.compile_timeout,
            checker_timeout=args.checker_timeout,
            rss_limit_mb=args.rss_limit_mb,
            require_sandbox=args.require_sandbox,
            keep_all_exports=args.keep_all_exports,
            borrow_olean_dir=args.borrow_olean_dir,
        )
        check_resource_guard(preflight["cgroup_oom_kill"], disk_probe_dir=args.cache_dir)
    except ResourceGuardHalt as error:
        print(f"[RESOURCE_GUARD_HALT] {error}", file=sys.stderr, flush=True)
        return 2

    halted_reason: str | None = None
    halted_exit_code = 0
    units: list[dict[str, Any]] = []
    try:
        if args.priority_bundles or args.bundle:
            result = auditor.audit_priority_bundles(kernels=kernels, selected=selected_bundles)
            expected = set(SUPPORTED_BUNDLES) if selected_bundles is None else selected_bundles
            if set(result) != expected:
                units.append({"kind": "bundle_selection", "name": "requested bundles", "ok": False,
                              "errors": ["returned bundles differ from the requested bundles"]})
            for name, receipt in result.items():
                units.append(audit_unit_result("bundle", name, receipt, kernels))

        if args.test_harnesses:
            units.append(audit_unit_result("harnesses", "standalone harnesses", auditor.audit_test_harnesses(), []))

        if packages:
            for pkg in packages:
                with acquire_compile_locks_nonblocking(f"package:{pkg}"):
                    receipt = auditor.audit_package(
                        pkg_name=pkg,
                        kernels=kernels,
                        keep_export=(pkg in ("lakeport-cli", "lakeport-host", "lakeport-core")),
                    )
                    units.append(audit_unit_result("package", pkg, receipt, kernels))
    except ResourceGuardHalt as e:
        halted_reason = str(e)
        halted_exit_code = 2
        print(f"\n[RESOURCE_GUARD_HALT] {halted_reason}", file=sys.stderr, flush=True)
    except LockBusyRefusal as e:
        halted_reason = str(e)
        halted_exit_code = 3
        print(f"\n[LOCK_BUSY_REFUSAL] {halted_reason}", file=sys.stderr, flush=True)

    try:
        end_res = read_resources(disk_probe_dir=args.cache_dir)
    except ResourceGuardHalt as error:
        end_res = {"unavailable": str(error)}
        halted_reason = str(error)
        halted_exit_code = 2
        print(f"[RESOURCE_GUARD_HALT] {error}", file=sys.stderr, flush=True)
    if halted_exit_code == 0 and (not units or any(unit["ok"] is not True for unit in units)):
        halted_exit_code = 1
    stats = {
        "schema": "lakeport.proof-audit.run-result/1",
        "started_at_utc": started_at,
        "updated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "inventory_sha256": sha256_file(inv_path),
        "runner_sha256": sha256_file(pathlib.Path(__file__)),
        "baseline_resources": auditor.baseline_res,
        "end_resources": end_res,
        "peak_compile_rss_mb": round(auditor.peak_compile_rss_mb, 1),
        "peak_export_rss_mb": round(auditor.peak_export_rss_mb, 1),
        "peak_checker_rss_mb": round(auditor.peak_checker_rss_mb, 1),
        "halted_reason": halted_reason,
        "exit_code": halted_exit_code,
        "requested_kernels": kernels,
        "units": units,
        "requested_checks_passed": halted_exit_code == 0,
    }
    (auditor.evidence_dir / "run-result.json").write_text(json.dumps(stats, indent=2) + "\n", encoding="utf-8")
    print("\n=== Run resource telemetry ===")
    print(json.dumps(stats, indent=2))
    return halted_exit_code


if __name__ == "__main__":
    raise SystemExit(main())
