#!/usr/bin/env python3
"""Strict Apple Mach-O archive, 221-module closure coherence, resource guard,
canonical disk-path guard, and post-link ld64 map/callchain verifier.

Uses Python 3 standard library only (no local C/Lean compilers required).
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import math
import os
import pathlib
import posixpath
import re
import resource
import signal
import struct
import subprocess
import sys
import tempfile
import time
from typing import Any, Iterable

DEFAULT_RSS_LIMIT_MIB = 3072.0
DEFAULT_WALLTIME_SEC = 180.0
AR_MAGIC = b"!<arch>\n"
MH_MAGIC_64 = 0xFEEDFACF
MH_CIGAM_64 = 0xCFFAEDFE
MH_MAGIC = 0xFEEDFACE
MH_CIGAM = 0xCEFAEDFE
FAT_MAGIC = 0xCAFEBABE
FAT_CIGAM = 0xBEBAFECA
FAT_MAGIC_64 = 0xCAFEBABF
FAT_CIGAM_64 = 0xBFBAFECA

CPU_TYPE_X86_64 = 0x01000007
CPU_TYPE_ARM64 = 0x0100000C
MH_OBJECT = 1
MH_EXECUTE = 2

LC_VERSION_MIN_MACOSX = 0x24
LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32

PLATFORM_MACOS = 1
PLATFORM_IOS = 2
PLATFORM_IOSSIMULATOR = 7

PLATFORM_NAMES = {
    1: "MACOS",
    2: "IOS",
    3: "TVOS",
    4: "WATCHOS",
    5: "BRIDGEOS",
    6: "MACCATALYST",
    7: "IOSSIMULATOR",
    8: "TVOSSIMULATOR",
    9: "WATCHOSSIMULATOR",
    10: "DRIVERKIT",
    11: "VISIONOS",
    12: "VISIONOSSIMULATOR",
}

EXPECTED_PLATFORM_ID = {
    "macos": PLATFORM_MACOS,
    "ios-sim": PLATFORM_IOSSIMULATOR,
}

REQUIRED_BASE_SYMBOLS = [
    "_lp_dev_module_api",
    "_lakeport_create",
    "_lakeport_step",
    "_lp_native_frame_build",
    "_lpam_create",
    "_lpai_open",
]

FORBIDDEN_SYMBOL_PATTERNS = [
    "lp_dev_module_load",
    "dlopen",
    "lean_mini",
    "LpstIosDemoRoot",
    "lp2i_",
    "_lp_native_render_step",
    "_lp_native_frame_emit_legacy",
    "_lp_sim_fake",
]

REQUIRED_INDEXED_RENDERER_SYMBOLS = [
    "_l_Lakeport_Host_Renderer_emitPresented___redArg",
    "_l_Lakeport_Host_Renderer_Complete_emit",
    "_l_Lakeport_Host_Renderer_Complete_emitFastCore",
    "_l_Lakeport_Host_Renderer_placeFast",
    "_l_Lakeport_Host_Renderer_indexForest",
    "_l_Lakeport_Host_Renderer_indexForestCount",
    "_l_Lakeport_Host_Renderer_trimCheckedIndexed",
    "_l_Lakeport_Host_Renderer_updatePropsIndexed",
    "_l_Lakeport_Host_Renderer_Complete_setKeptCheckedRev",
]

REQUIRED_CALLCHAIN_EDGES = [
    ("_lakeport_step", "_l_LakeportStyle_StyledApp_step___redArg"),
    ("_l_Lakeport_Host_Renderer_emitPresented___redArg", "_l_Lakeport_Host_Renderer_Complete_emit"),
    ("_l_Lakeport_Host_Renderer_Complete_emit", "_l_Lakeport_Host_Renderer_Complete_emitFastCore"),
    ("_l_Lakeport_Host_Renderer_Complete_emit", "_l_Lakeport_Host_Renderer_placeFast"),
    ("_l_Lakeport_Host_Renderer_Complete_emitFastCore", "_l_Lakeport_Host_Renderer_indexForest"),
    ("_l_Lakeport_Host_Renderer_Complete_emitFastCore", "_l_Lakeport_Host_Renderer_trimCheckedIndexed"),
    ("_l_Lakeport_Host_Renderer_Complete_emitFastCore", "_l_Lakeport_Host_Renderer_updatePropsIndexed"),
    ("_l_Lakeport_Host_Renderer_Complete_emitFastCore", "_l_Lakeport_Host_Renderer_Complete_setKeptCheckedRev"),
]


class VerificationError(RuntimeError):
    """Raised when any fail-closed verification check fails."""


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def resolve_canonical_without_mkdir(raw_path: str | pathlib.Path) -> pathlib.Path:
    """Resolve a path (including symlinks on any existing prefix) without creating directories."""
    p = pathlib.Path(raw_path).expanduser()
    if not p.is_absolute():
        p = pathlib.Path.cwd() / p
    # Walk upward until we hit an existing path or symlink, resolve it, then rejoin tail.
    tail: list[str] = []
    cur = p
    while not cur.exists() and not cur.is_symlink():
        parent = cur.parent
        if parent == cur:
            break
        tail.append(cur.name)
        cur = parent
    resolved = cur.resolve()
    for part in reversed(tail):
        resolved = resolved / part
    return resolved


def assert_disk_backed_path(raw_path: str | pathlib.Path, *, check_tmpdir: bool = True) -> pathlib.Path:
    """Fail closed if raw_path or TMPDIR resolves into /dev/shm (including symlinks)."""
    shm = pathlib.Path("/dev/shm")
    resolved = resolve_canonical_without_mkdir(raw_path)
    if resolved == shm or shm in resolved.parents:
        raise VerificationError(f"path resolves into forbidden /dev/shm: {raw_path} -> {resolved}")
    # Also check every existing ancestor symlink explicitly.
    cur = pathlib.Path(raw_path).expanduser()
    if not cur.is_absolute():
        cur = pathlib.Path.cwd() / cur
    for ancestor in (cur, *cur.parents):
        if ancestor.is_symlink():
            target = ancestor.resolve()
            if target == shm or shm in target.parents:
                raise VerificationError(f"symlink ancestor resolves into /dev/shm: {ancestor} -> {target}")
    if check_tmpdir:
        tmpdir = os.environ.get("TMPDIR")
        if tmpdir:
            res_tmp = resolve_canonical_without_mkdir(tmpdir)
            if res_tmp == shm or shm in res_tmp.parents:
                raise VerificationError(f"TMPDIR resolves into forbidden /dev/shm: {tmpdir} -> {res_tmp}")
    return resolved


def check_resources(
    *,
    min_mem_gib: float = 16.0,
    min_disk_gib: float = 10.0,
    disk_path: str | pathlib.Path = ".",
    baseline_oom_kill: int | None = None,
) -> dict[str, Any]:
    """Fail-closed resource guard for macOS and Linux (no wait/poll/retry loops)."""
    if not math.isfinite(min_mem_gib) or min_mem_gib < 16 or not math.isfinite(min_disk_gib) or min_disk_gib < 10:
        raise VerificationError("resource floors must remain at least 16 GiB RAM and 10 GiB disk")
    probe = resolve_canonical_without_mkdir(disk_path)
    while not probe.exists():
        if probe.parent == probe:
            break
        probe = probe.parent
    st = os.statvfs(probe)
    disk_free_gib = (st.f_bavail * st.f_frsize) / (1024 ** 3)
    if disk_free_gib < min_disk_gib:
        raise VerificationError(
            f"Resource guard halt: disk free {disk_free_gib:.2f} GiB < {min_disk_gib:.2f} GiB at {probe}"
        )

    if sys.platform == "darwin":
        total_bytes = int(subprocess.check_output(["sysctl", "-n", "hw.memsize"], text=True).strip())
        mp_out = subprocess.check_output(["memory_pressure", "-Q"], text=True)
        m = re.search(r"System-wide memory free percentage:\s*(\d+)%", mp_out)
        if not m:
            raise VerificationError(f"Resource guard halt: cannot parse memory_pressure -Q output: {mp_out!r}")
        free_pct = int(m.group(1))
        total_gib = total_bytes / (1024 ** 3)
        avail_gib = total_gib * (free_pct / 100.0)
        info = {
            "platform": "darwin",
            "total_ram_gib": round(total_gib, 3),
            "memory_pressure_free_pct": free_pct,
            "conservative_available_gib": round(avail_gib, 3),
            "disk_free_gib": round(disk_free_gib, 3),
            "disk_probe_path": str(probe),
        }
        if avail_gib < min_mem_gib:
            raise VerificationError(
                f"Resource guard halt: macOS conservative available RAM {avail_gib:.2f} GiB "
                f"({free_pct}% of {total_gib:.1f} GiB) < {min_mem_gib:.2f} GiB"
            )
        return info

    # Linux path: check host MemAvailable + all unified cgroup v2 ancestors raw headroom
    mem_avail_kb = 0
    with open("/proc/meminfo", "r", encoding="utf-8") as f:
        for line in f:
            if line.startswith("MemAvailable:"):
                mem_avail_kb = int(line.split()[1])
                break
    mem_avail_gib = mem_avail_kb / (1024 ** 2)
    entries = [line[3:] for line in pathlib.Path("/proc/self/cgroup").read_text().splitlines() if line.startswith("0::")]
    if len(entries) != 1:
        raise VerificationError("Resource guard halt: cannot determine unified cgroup membership")
    mount = pathlib.Path("/sys/fs/cgroup").resolve()
    cur = (mount / entries[0].lstrip("/")).resolve()
    limits = []
    oom_kills: dict[str, int] = {}
    while True:
        if cur == mount and not (cur / "memory.max").exists():
            break
        maximum = (cur / "memory.max").read_text().strip()
        usage = int((cur / "memory.current").read_text())
        ev = dict(line.split() for line in (cur / "memory.events").read_text().splitlines())
        oom_kills[str(cur)] = int(ev["oom_kill"])
        if maximum != "max":
            limits.append({"path": str(cur), "headroom_bytes": int(maximum) - usage})
        if cur == mount:
            break
        cur = cur.parent
    tightest = min(limits, key=lambda x: x["headroom_bytes"]) if limits else None
    cg_headroom_gib = (tightest["headroom_bytes"] / (1024 ** 3)) if tightest else None
    max_oom = max(oom_kills.values(), default=0)
    info = {
        "platform": "linux",
        "mem_available_gib": round(mem_avail_gib, 3),
        "cgroup_headroom_gib": round(cg_headroom_gib, 3) if cg_headroom_gib is not None else None,
        "cgroup_oom_kill": max_oom,
        "disk_free_gib": round(disk_free_gib, 3),
        "disk_probe_path": str(probe),
    }
    if baseline_oom_kill is not None and max_oom != baseline_oom_kill:
        raise VerificationError(f"Resource guard halt: cgroup oom_kill changed {baseline_oom_kill} -> {max_oom}")
    if mem_avail_gib < min_mem_gib:
        raise VerificationError(f"Resource guard halt: MemAvailable {mem_avail_gib:.2f} GiB < {min_mem_gib:.2f} GiB")
    if cg_headroom_gib is not None and cg_headroom_gib < min_mem_gib:
        raise VerificationError(
            f"Resource guard halt: raw cgroup headroom {cg_headroom_gib:.2f} GiB < {min_mem_gib:.2f} GiB"
        )
    return info


def read_pgid_rss_mib(pgid: int) -> float:
    """Sample an owned group; unavailable or malformed measurements fail closed.

    `ps` exit 1 with no output means the group disappeared. The caller must
    separately confirm that its leader exited before accepting zero RSS.
    """
    try:
        res = subprocess.run(
            ["ps", "-g", str(pgid), "-o", "pgid=,rss="],
            capture_output=True, text=True, timeout=5, check=False,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        raise VerificationError(f"Process-group RSS observation failed: {exc}") from exc
    if res.returncode == 1 and not res.stdout.strip() and not res.stderr.strip():
        return 0.0
    if res.returncode != 0 or res.stderr.strip():
        raise VerificationError(f"Process-group RSS observation failed: ps rc={res.returncode}: {res.stderr[:500]}")
    total_kb = 0
    for line in res.stdout.splitlines():
        parts = line.split()
        if len(parts) != 2 or not all(p.isdigit() for p in parts) or int(parts[0]) != pgid:
            raise VerificationError(f"Malformed process-group RSS observation: {line[:200]!r}")
        total_kb += int(parts[1])
    return total_kb / 1024.0


def _read_bounded_excerpt(path: pathlib.Path, max_bytes: int = 2048) -> str:
    try:
        size = path.stat().st_size
        with path.open("rb") as f:
            if size <= max_bytes:
                return f.read().decode("utf-8", errors="replace")
            head = f.read(max_bytes // 2).decode("utf-8", errors="replace")
            f.seek(max(0, size - (max_bytes // 2)))
            tail = f.read(max_bytes // 2).decode("utf-8", errors="replace")
            return f"{head}\n...[truncated {size - max_bytes} bytes]...\n{tail}"
    except Exception:
        return ""


def _kill_owned_pgid(proc: subprocess.Popen[Any], pgid: int) -> None:
    """Terminate only our own un-reaped child's process group before reaping."""
    # The leader may have exited while descendants remain in our new group.
    # Call only for the group created by this invocation, never an ambient PID.
    killpg_perm_err: PermissionError | None = None
    try:
        os.killpg(pgid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    except PermissionError as exc:
        # On Darwin (XNU killpg1), signaling an owned session-leader process
        # group whose only remaining members are un-reaped zombies raises EPERM
        # instead of ESRCH. Reap our leader first, then verify the group is gone.
        if sys.platform != "darwin":
            raise
        killpg_perm_err = exc
    try:
        proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        try:
            proc.kill()
        except ProcessLookupError:
            pass
        proc.wait()
    if killpg_perm_err is not None and read_pgid_rss_mib(pgid) > 0:
        raise killpg_perm_err


def run_bounded_child(
    cmd: list[str],
    *,
    rss_limit_mib: float = DEFAULT_RSS_LIMIT_MIB,
    walltime_sec: float = DEFAULT_WALLTIME_SEC,
    stdout_path: str | pathlib.Path | None = None,
    stderr_path: str | pathlib.Path | None = None,
    spool_dir: str | pathlib.Path | None = None,
    cwd: str | pathlib.Path | None = None,
    env: dict[str, str] | None = None,
    poll_interval_sec: float = 0.05,
) -> dict[str, Any]:
    """Run one child command in a new owned process group with disk-spooled stdout/stderr,
    per-process-group RSS limit (<= 3072 MiB), and bounded walltime.

    Never uses undrained subprocess PIPEs (eliminates large-output pipe deadlock) and
    refuses /dev/shm paths before creating any spool files.
    """
    if not cmd:
        raise VerificationError("run_bounded_child requires a non-empty command")
    if not math.isfinite(rss_limit_mib) or not (0 < rss_limit_mib <= DEFAULT_RSS_LIMIT_MIB):
        raise VerificationError(
            f"rss_limit_mib must be finite, positive, and <= {DEFAULT_RSS_LIMIT_MIB}: got {rss_limit_mib!r}"
        )
    if not math.isfinite(walltime_sec) or walltime_sec <= 0:
        raise VerificationError(f"walltime_sec must be finite and positive: got {walltime_sec!r}")
    if not math.isfinite(poll_interval_sec) or poll_interval_sec <= 0:
        raise VerificationError(f"poll_interval_sec must be finite and positive: got {poll_interval_sec!r}")

    temp_files: list[pathlib.Path] = []
    if stdout_path is not None:
        resolved_out = assert_disk_backed_path(stdout_path, check_tmpdir=True)
    else:
        base_spool = assert_disk_backed_path(
            spool_dir if spool_dir is not None else tempfile.gettempdir(),
            check_tmpdir=True,
        )
        base_spool.mkdir(parents=True, exist_ok=True)
        fd, name = tempfile.mkstemp(prefix="lp-stdout-", suffix=".log", dir=str(base_spool))
        os.close(fd)
        resolved_out = pathlib.Path(name)
        temp_files.append(resolved_out)

    if stderr_path is not None:
        resolved_err = assert_disk_backed_path(stderr_path, check_tmpdir=True)
    else:
        base_spool = assert_disk_backed_path(
            spool_dir if spool_dir is not None else tempfile.gettempdir(),
            check_tmpdir=True,
        )
        base_spool.mkdir(parents=True, exist_ok=True)
        fd, name = tempfile.mkstemp(prefix="lp-stderr-", suffix=".log", dir=str(base_spool))
        os.close(fd)
        resolved_err = pathlib.Path(name)
        temp_files.append(resolved_err)

    resolved_out.parent.mkdir(parents=True, exist_ok=True)
    resolved_err.parent.mkdir(parents=True, exist_ok=True)

    t0 = time.monotonic()
    peak_rss_mib = 0.0
    killed_reason: str | None = None
    proc: subprocess.Popen[Any] | None = None
    pgid: int | None = None
    cleanup_attempted = False

    def cleanup_owned_group() -> None:
        nonlocal cleanup_attempted
        if not cleanup_attempted and proc is not None and pgid is not None:
            # Mark before signaling: an error must not trigger a second kill of
            # a group that may already have disappeared or been reused.
            cleanup_attempted = True
            _kill_owned_pgid(proc, pgid)

    try:
        with contextlib.ExitStack() as stack:
            out_f = stack.enter_context(resolved_out.open("wb"))
            err_f = out_f if resolved_out == resolved_err else stack.enter_context(resolved_err.open("wb"))
            proc = subprocess.Popen(
                cmd, stdin=subprocess.DEVNULL, stdout=out_f, stderr=err_f,
                start_new_session=True, cwd=str(cwd) if cwd is not None else None, env=env,
            )
            pgid = proc.pid
            zero_rss_streak = 0
            while True:
                rss = read_pgid_rss_mib(pgid)
                rc = proc.poll()
                peak_rss_mib = max(peak_rss_mib, rss)
                if rc is not None:
                    # A finished group leader cannot authorize an unmonitored
                    # background descendant. Recheck after reaping to avoid
                    # treating the sampled leader's own RSS as a descendant.
                    if read_pgid_rss_mib(pgid) > 0:
                        killed_reason = "Command exited with live process-group descendants"
                        cleanup_owned_group()
                    else:
                        cleanup_attempted = True  # Group was observed gone.
                    break
                elapsed = time.monotonic() - t0
                if elapsed > walltime_sec:
                    killed_reason = f"Walltime exceeded: {elapsed:.1f}s > {walltime_sec:.1f}s"
                    cleanup_owned_group()
                    break
                if rss <= 0:
                    # On Darwin (XNU), a child briefly reports rss=0 in `ps -g`
                    # during initial posix_spawn page-in or during exit1() VM-map
                    # teardown milliseconds before wait4(WNOHANG) observes SZOMB.
                    # Allow a bounded 3-sample grace (~60ms) before failing closed.
                    zero_rss_streak += 1
                    if zero_rss_streak > 3:
                        raise VerificationError("Process-group RSS unavailable while child is running")
                    time.sleep(min(poll_interval_sec, 0.02))
                    continue
                zero_rss_streak = 0
                if rss > rss_limit_mib:
                    killed_reason = f"Process-group RSS limit exceeded: {rss:.1f} MiB > {rss_limit_mib:.1f} MiB"
                    cleanup_owned_group()
                    break
                time.sleep(poll_interval_sec)

        elapsed = time.monotonic() - t0
        out_bytes = resolved_out.stat().st_size if resolved_out.exists() else 0
        err_bytes = resolved_err.stat().st_size if resolved_err.exists() else 0
        if killed_reason is not None:
            err_excerpt = _read_bounded_excerpt(resolved_err, 1000)
            raise VerificationError(f"child killed ({killed_reason}): {' '.join(cmd)}\n{err_excerpt}")
        assert proc is not None
        if proc.returncode != 0:
            out_excerpt = _read_bounded_excerpt(resolved_out, 800)
            err_excerpt = _read_bounded_excerpt(resolved_err, 1200)
            raise VerificationError(
                f"child exited rc={proc.returncode}: {' '.join(cmd)}\n"
                f"stdout={out_excerpt}\nstderr={err_excerpt}"
            )
        ru_max = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
        rusage_mib = (ru_max / (1024.0 * 1024.0)) if sys.platform == "darwin" else (ru_max / 1024.0)
        return {
            "rc": proc.returncode,
            "elapsed_sec": round(elapsed, 4),
            "peak_rss_mib": round(peak_rss_mib, 2),
            "cumulative_children_max_rss_mib": round(rusage_mib, 2),
            "stdout_bytes": out_bytes,
            "stderr_bytes": err_bytes,
            "stdout_path": None if resolved_out in temp_files else str(resolved_out),
            "stderr_path": None if resolved_err in temp_files else str(resolved_err),
        }
    except BaseException:
        cleanup_owned_group()
        raise
    finally:
        for tf in temp_files:
            try:
                tf.unlink(missing_ok=True)
            except OSError:
                pass


def _decode_version(packed: int) -> str:
    return f"{(packed >> 16) & 0xFFFF}.{(packed >> 8) & 0xFF}.{packed & 0xFF}"


def inspect_macho_bytes(data: bytes, *, expected_filetype: int, expected_platform: str, label: str = "<bytes>") -> dict[str, Any]:
    """Strictly parse Mach-O 64-bit header and platform load commands from raw bytes.

    Explicitly rejects ELF, Wasm, COFF/PE, universal/fat, 32-bit, non-x86_64,
    wrong filetype, and wrong/missing platform load commands.
    """
    if len(data) < 32:
        raise VerificationError(f"{label}: truncated object ({len(data)} bytes)")
    if data[:4] == b"\x7fELF":
        raise VerificationError(f"{label}: rejected ELF binary (expected Mach-O x86_64 {expected_platform})")
    if data[:4] == b"\x00asm":
        raise VerificationError(f"{label}: rejected WebAssembly binary (expected Mach-O x86_64 {expected_platform})")
    if data[:2] == b"MZ":
        raise VerificationError(f"{label}: rejected PE/MZ binary (expected Mach-O x86_64 {expected_platform})")
    coff_machine = struct.unpack_from("<H", data, 0)[0]
    if coff_machine in (0x014C, 0x8664, 0xAA64):
        raise VerificationError(
            f"{label}: rejected COFF object (machine=0x{coff_machine:04x}; expected Mach-O x86_64 {expected_platform})"
        )

    magic = struct.unpack_from("<I", data, 0)[0]
    if magic in (FAT_MAGIC, FAT_CIGAM, FAT_MAGIC_64, FAT_CIGAM_64):
        raise VerificationError(f"{label}: rejected universal/fat Mach-O (expected thin x86_64 {expected_platform})")
    if magic in (MH_MAGIC, MH_CIGAM):
        raise VerificationError(f"{label}: rejected 32-bit Mach-O (expected 64-bit x86_64)")
    if magic == MH_CIGAM_64:
        raise VerificationError(f"{label}: rejected big-endian Mach-O 64-bit")
    if magic != MH_MAGIC_64:
        raise VerificationError(f"{label}: invalid binary magic 0x{magic:08x} (expected MH_MAGIC_64 0x{MH_MAGIC_64:08x})")

    _, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, _reserved = struct.unpack_from("<8I", data, 0)
    if cputype != CPU_TYPE_X86_64:
        raise VerificationError(
            f"{label}: wrong Mach-O cputype 0x{cputype:08x} (expected CPU_TYPE_X86_64 0x{CPU_TYPE_X86_64:08x})"
        )
    if filetype != expected_filetype:
        raise VerificationError(
            f"{label}: wrong Mach-O filetype {filetype} (expected {expected_filetype})"
        )
    if 32 + sizeofcmds > len(data):
        raise VerificationError(f"{label}: truncated Mach-O load commands (sizeofcmds={sizeofcmds}, len={len(data)})")

    platforms_found: list[dict[str, Any]] = []
    offset = 32
    end = 32 + sizeofcmds
    for _ in range(ncmds):
        if offset + 8 > end:
            raise VerificationError(f"{label}: truncated Mach-O load command header at offset {offset}")
        cmd, cmdsize = struct.unpack_from("<2I", data, offset)
        if cmdsize < 8 or offset + cmdsize > end:
            raise VerificationError(f"{label}: invalid load command size {cmdsize} at offset {offset}")
        if cmd == LC_BUILD_VERSION:
            if cmdsize < 24:
                raise VerificationError(f"{label}: truncated LC_BUILD_VERSION ({cmdsize} bytes)")
            plat, minos, sdk = struct.unpack_from("<3I", data, offset + 8)
            platforms_found.append({
                "cmd": "LC_BUILD_VERSION",
                "platform_id": plat,
                "platform_name": PLATFORM_NAMES.get(plat, f"UNKNOWN_{plat}"),
                "minos": _decode_version(minos),
                "sdk": _decode_version(sdk),
            })
        elif cmd == LC_VERSION_MIN_MACOSX:
            if cmdsize < 16:
                raise VerificationError(f"{label}: truncated LC_VERSION_MIN_MACOSX")
            ver, sdk = struct.unpack_from("<2I", data, offset + 8)
            platforms_found.append({
                "cmd": "LC_VERSION_MIN_MACOSX",
                "platform_id": PLATFORM_MACOS,
                "platform_name": "MACOS",
                "minos": _decode_version(ver),
                "sdk": _decode_version(sdk),
            })
        elif cmd == LC_VERSION_MIN_IPHONEOS:
            if cmdsize < 16:
                raise VerificationError(f"{label}: truncated LC_VERSION_MIN_IPHONEOS")
            ver, sdk = struct.unpack_from("<2I", data, offset + 8)
            platforms_found.append({
                "cmd": "LC_VERSION_MIN_IPHONEOS",
                "platform_id": PLATFORM_IOS,
                "platform_name": "IOS",
                "minos": _decode_version(ver),
                "sdk": _decode_version(sdk),
            })
        offset += cmdsize

    if not platforms_found:
        raise VerificationError(f"{label}: missing Mach-O platform load command (LC_BUILD_VERSION)")
    want_id = EXPECTED_PLATFORM_ID[expected_platform]
    bad = [p for p in platforms_found if p["platform_id"] != want_id]
    if bad:
        raise VerificationError(
            f"{label}: wrong Mach-O platform {bad[0]['platform_name']} (id={bad[0]['platform_id']}), "
            f"expected {PLATFORM_NAMES[want_id]} (id={want_id})"
        )

    return {
        "magic": "MH_MAGIC_64",
        "arch": "x86_64",
        "filetype": "MH_OBJECT" if filetype == MH_OBJECT else "MH_EXECUTE",
        "platform_id": want_id,
        "platform_name": PLATFORM_NAMES[want_id],
        "minos": platforms_found[0]["minos"],
        "sdk": platforms_found[0]["sdk"],
    }


def parse_ar_members(data: bytes, label: str = "<archive>") -> list[tuple[str, bytes]]:
    """Parse BSD and GNU `ar` archive members cleanly in pure Python."""
    if not data.startswith(AR_MAGIC):
        if data[:4] == b"\x7fELF":
            raise VerificationError(f"{label}: file is ELF, not an ar archive")
        if data[:4] == b"\x00asm":
            raise VerificationError(f"{label}: file is WebAssembly, not an ar archive")
        raise VerificationError(f"{label}: invalid ar magic (got {data[:8]!r})")

    pos = len(AR_MAGIC)
    gnu_strtab: bytes | None = None
    members: list[tuple[str, bytes]] = []
    n = len(data)
    while pos < n:
        if pos + 60 > n:
            raise VerificationError(f"{label}: truncated ar member header at offset {pos}")
        hdr = data[pos : pos + 60]
        if hdr[58:60] != b"`\n":
            raise VerificationError(f"{label}: invalid ar member trailer at offset {pos}: {hdr[58:60]!r}")
        raw_name = hdr[0:16].decode("latin1")
        try:
            size = int(hdr[48:58].decode("ascii").strip())
        except ValueError as exc:
            raise VerificationError(f"{label}: invalid ar member size at offset {pos}") from exc
        pos += 60
        if pos + size > n:
            raise VerificationError(f"{label}: truncated ar member payload at offset {pos} (size={size})")
        payload = data[pos : pos + size]
        pos += size
        if pos % 2 == 1:
            pos += 1

        if raw_name.startswith("#1/"):
            name_len = int(raw_name[3:].strip())
            if name_len > len(payload):
                raise VerificationError(f"{label}: BSD extended name len {name_len} exceeds payload")
            name = payload[:name_len].rstrip(b"\x00").decode("utf-8", errors="replace")
            payload = payload[name_len:]
        elif raw_name.strip() == "//":
            gnu_strtab = payload
            continue
        elif raw_name.strip() in ("/", "/SYM64/"):
            continue
        elif raw_name.startswith("/") and raw_name[1:].strip().isdigit():
            if gnu_strtab is None:
                raise VerificationError(f"{label}: GNU extended name without // string table")
            off = int(raw_name[1:].strip())
            end_nl = gnu_strtab.find(b"\n", off)
            if end_nl == -1:
                end_nl = len(gnu_strtab)
            name = gnu_strtab[off:end_nl].rstrip(b"/\r").decode("utf-8", errors="replace")
        else:
            name = raw_name.rstrip(" ").rstrip("/")

        if name in ("__.SYMDEF", "__.SYMDEF SORTED", "__.SYMDEF_64", "__.SYMDEF_64 SORTED"):
            continue
        members.append((name, payload))
    return members


def verify_archive(
    archive_path: pathlib.Path,
    *,
    platform: str,
    closure_receipt_path: pathlib.Path | None = None,
    expected_member_count: int | None = None,
    require_bijection: bool = False,
    allow_duplicate_basenames: bool = False,
) -> dict[str, Any]:
    """Verify every member of an `ar` archive is Mach-O x86_64 for the exact platform,
    with optional strict 1:1 bijection against a closure receipt."""
    if require_bijection and closure_receipt_path is None:
        raise VerificationError("archive bijection requires a closure receipt")
    if platform not in EXPECTED_PLATFORM_ID:
        raise VerificationError(f"unsupported platform {platform!r}; expected 'macos' or 'ios-sim'")
    if not archive_path.is_file():
        raise VerificationError(f"archive does not exist: {archive_path}")

    raw = archive_path.read_bytes()
    archive_sha = hashlib.sha256(raw).hexdigest()
    members = parse_ar_members(raw, label=str(archive_path))
    if not members:
        raise VerificationError(f"{archive_path}: archive contains zero object members")

    seen_names: set[str] = set()
    duplicate_basenames = 0
    member_records: list[dict[str, Any]] = []
    minos_set: set[str] = set()
    sdk_set: set[str] = set()
    for name, payload in members:
        if name in seen_names:
            if not allow_duplicate_basenames or require_bijection:
                raise VerificationError(f"{archive_path}: duplicate archive member {name!r}")
            duplicate_basenames += 1
        seen_names.add(name)
        info = inspect_macho_bytes(
            payload,
            expected_filetype=MH_OBJECT,
            expected_platform=platform,
            label=f"{archive_path.name}({name})",
        )
        minos_set.add(info["minos"])
        sdk_set.add(info["sdk"])
        member_records.append({
            "member": name,
            "bytes": len(payload),
            "sha256": hashlib.sha256(payload).hexdigest(),
            "arch": info["arch"],
            "platform": info["platform_name"],
            "minos": info["minos"],
            "sdk": info["sdk"],
        })

    if expected_member_count is not None and len(members) != expected_member_count:
        raise VerificationError(
            f"{archive_path}: member count {len(members)} != expected {expected_member_count}"
        )

    bijection_summary: dict[str, Any] | None = None
    if closure_receipt_path is not None:
        receipt = json.loads(closure_receipt_path.read_text())
        rows = receipt.get("modules", [])
        expected_mods = {row["module"] for row in rows}
        if require_bijection and (not rows or len(rows) != len(expected_mods)):
            raise VerificationError("empty or duplicate closure module inventory")
        # Normalize member name: strip trailing `.c.o` or `.o`
        actual_mods: set[str] = set()
        for name in seen_names:
            if name.endswith(".c.o"):
                actual_mods.add(name[:-4])
            elif name.endswith(".o"):
                actual_mods.add(name[:-2])
            else:
                raise VerificationError(f"{archive_path}: non-object member name {name!r}")
        if require_bijection and len(actual_mods) != len(members):
            raise VerificationError("multiple archive members normalize to the same closure module")
        missing = sorted(expected_mods - actual_mods)
        extra = sorted(actual_mods - expected_mods)
        if require_bijection and (missing or extra):
            raise VerificationError(
                f"{archive_path}: archive/closure bijection failed: "
                f"missing={len(missing)} ({missing[:5]}), extra={len(extra)} ({extra[:5]})"
            )
        bijection_summary = {
            "closure_receipt_sha256": sha256_file(closure_receipt_path),
            "expected_modules": len(expected_mods),
            "actual_members": len(actual_mods),
            "missing": missing,
            "extra": extra,
            "exact_bijection": not missing and not extra,
        }

    return {
        "archive": str(archive_path),
        "archive_sha256": archive_sha,
        "archive_bytes": len(raw),
        "platform": PLATFORM_NAMES[EXPECTED_PLATFORM_ID[platform]],
        "arch": "x86_64",
        "member_count": len(members),
        "minos_versions": sorted(minos_set),
        "sdk_versions": sorted(sdk_set),
        "bijection": bijection_summary,
        "members": member_records,
    }


def verify_closure_coherence(
    *,
    closure_receipt_path: pathlib.Path,
    closure_c_dir: pathlib.Path,
    source_root: pathlib.Path,
    expected_module_count: int = 221,
    required_modules: list[str] | None = None,
    required_source_shas: dict[str, str] | None = None,
    verify_local_artifacts: bool = False,
) -> dict[str, Any]:
    """Verify exact source/C/receipt coherence for all closure modules against source_root."""
    receipt_sha = sha256_file(closure_receipt_path)
    receipt = json.loads(closure_receipt_path.read_text())
    if receipt.get("schema") != "lakeport.current-runtime-closure/1":
        raise VerificationError(f"unexpected closure receipt schema: {receipt.get('schema')!r}")
    if receipt.get("lean_imports"):
        raise VerificationError(f"runtime closure has forbidden Lean imports: {receipt.get('lean_imports')}")
    modules = receipt.get("modules", [])
    if len(modules) != expected_module_count:
        raise VerificationError(f"closure module count {len(modules)} != expected {expected_module_count}")

    mod_names = [row["module"] for row in modules]
    if len(set(mod_names)) != len(mod_names):
        raise VerificationError("duplicate module entry in closure receipt")

    req_mods = required_modules or [
        "LakeportHost.Renderer.Diff.BaseIndex",
        "LakeportHost.Renderer.Diff.FastPlacement",
        "LakeportHost.Renderer.CompleteDiff",
        "LakeportWeb.Entry2.Root",
        "LakeportStyle",
    ]
    mod_set = set(mod_names)
    for rm in req_mods:
        if rm not in mod_set:
            raise VerificationError(f"required current module missing from closure receipt: {rm}")

    if not closure_c_dir.is_dir():
        raise VerificationError(f"closure C dir does not exist: {closure_c_dir}")
    actual_c_files = sorted(p.name for p in closure_c_dir.iterdir() if p.is_file() and p.suffix == ".c")
    expected_c_files = sorted(f"{m}.c" for m in mod_names)
    if actual_c_files != expected_c_files:
        missing_c = sorted(set(expected_c_files) - set(actual_c_files))
        extra_c = sorted(set(actual_c_files) - set(expected_c_files))
        raise VerificationError(
            f"closure C dir bijection mismatch: missing={len(missing_c)} ({missing_c[:5]}), "
            f"extra={len(extra_c)} ({extra_c[:5]})"
        )

    module_bindings: list[dict[str, str]] = []
    for row in modules:
        mod = row["module"]
        rec_src = row["source"]
        if "/packages/" not in rec_src:
            raise VerificationError(f"module {mod}: unexpected source path {rec_src}")
        rel_src = "packages/" + rec_src.split("/packages/", 1)[1]
        cur_src = source_root / rel_src
        if not cur_src.is_file():
            raise VerificationError(f"source_root missing module source {rel_src} (checked {cur_src})")
        actual_src_sha = sha256_file(cur_src)
        if actual_src_sha != row["source_sha256"]:
            raise VerificationError(
                f"source SHA-256 mismatch for {mod} ({rel_src}): "
                f"source_root={actual_src_sha} receipt={row['source_sha256']}"
            )
        # Find recorded C artifact hash in row['artifacts']
        c_matches = [(k, v) for k, v in row["artifacts"].items() if k.endswith(f"/c/{mod}.c")]
        if len(c_matches) != 1:
            raise VerificationError(f"module {mod}: expected 1 recorded /c/{mod}.c artifact, found {len(c_matches)}")
        rec_c_path, rec_c_sha = c_matches[0]
        actual_c_path = closure_c_dir / f"{mod}.c"
        actual_c_sha = sha256_file(actual_c_path)
        if actual_c_sha != rec_c_sha:
            raise VerificationError(
                f"emitted C SHA-256 mismatch for {mod}: actual={actual_c_sha} receipt={rec_c_sha}"
            )
        if verify_local_artifacts:
            for art_path, art_sha in row["artifacts"].items():
                p = pathlib.Path(art_path)
                if not p.is_file() or sha256_file(p) != art_sha:
                    raise VerificationError(f"recorded closure artifact mismatch: {art_path}")
        module_bindings.append({
            "module": mod,
            "relative_source": rel_src,
            "source_sha256": actual_src_sha,
            "c_file": f"{mod}.c",
            "c_sha256": actual_c_sha,
            "dependency_sha256": row.get("dependency_sha256", ""),
        })

    if required_source_shas:
        for rel_path, want_sha in required_source_shas.items():
            p = source_root / rel_path
            if not p.is_file():
                raise VerificationError(f"required source file missing in source_root: {rel_path}")
            got_sha = sha256_file(p)
            if got_sha != want_sha:
                raise VerificationError(
                    f"required source pin mismatch for {rel_path}: got={got_sha} want={want_sha}"
                )

    return {
        "schema": receipt["schema"],
        "roots": receipt.get("roots", []),
        "closure_receipt_sha256": receipt_sha,
        "source_root": str(source_root),
        "closure_c_dir": str(closure_c_dir),
        "module_count": len(modules),
        "lean_imports": receipt["lean_imports"],
        "modules": module_bindings,
    }


def parse_ld64_map(map_text: str) -> dict[str, Any]:
    """Parse Apple ld64 `-map` output into object-file index and per-archive symbol counts."""
    obj_by_idx: dict[int, dict[str, str]] = {}
    archive_members: dict[str, list[str]] = {}
    archive_symbol_counts: dict[str, int] = {}
    symbol_to_archive: dict[str, str] = {}
    symbol_to_member: dict[str, str] = {}
    symbol_occurrences: dict[str, int] = {}

    section = None
    obj_re = re.compile(r"^\[\s*(\d+)\]\s+(.+)$")
    arch_member_re = re.compile(r"^(.+\.a)\(([^)]+)\)$")
    sym_re = re.compile(r"^0x[0-9a-fA-F]+\s+0x[0-9a-fA-F]+\s+\[\s*(\d+)\]\s+(.+)$")

    for line in map_text.splitlines():
        if line.startswith("# Object files:"):
            section = "objects"
            continue
        if line.startswith("# Sections:"):
            section = "sections"
            continue
        if line.startswith("# Symbols:"):
            section = "symbols"
            continue
        if line.startswith("# Dead Stripped Symbols:"):
            section = "dead"
            continue
        if line.startswith("#"):
            continue

        if section == "objects":
            m = obj_re.match(line)
            if not m:
                continue
            idx = int(m.group(1))
            if idx in obj_by_idx:
                raise VerificationError(f"duplicate linker-map object index: {idx}")
            spec = m.group(2).strip()
            am = arch_member_re.match(spec)
            if am:
                arch_path, mem = am.group(1), am.group(2)
                obj_by_idx[idx] = {"spec": spec, "archive": arch_path, "member": mem}
                archive_members.setdefault(arch_path, []).append(mem)
            else:
                obj_by_idx[idx] = {"spec": spec, "archive": "", "member": spec}
        elif section == "symbols":
            m = sym_re.match(line)
            if not m:
                continue
            idx = int(m.group(1))
            sym = m.group(2).strip()
            symbol_occurrences[sym] = symbol_occurrences.get(sym, 0) + 1
            entry = obj_by_idx.get(idx)
            if not entry:
                continue
            arch = entry["archive"]
            if arch:
                archive_symbol_counts[arch] = archive_symbol_counts.get(arch, 0) + 1
                symbol_to_archive[sym] = arch
                symbol_to_member[sym] = entry["member"]

    return {
        "object_count": len(obj_by_idx),
        "archives": {
            arch: {
                "basename": pathlib.Path(arch).name,
                "linked_member_count": len(mems),
                "linked_symbol_count": archive_symbol_counts.get(arch, 0),
                "sample_members": sorted(mems)[:10],
            }
            for arch, mems in sorted(archive_members.items())
        },
        "symbol_to_archive": symbol_to_archive,
        "symbol_to_member": symbol_to_member,
        "symbol_occurrences": symbol_occurrences,
    }


def verify_disasm_callchain_lines(lines: Iterable[str]) -> dict[str, Any]:
    """Verify exact direct call/jump edges from an iterable of `otool -tV` disassembly lines.

    Only retains instructions for the required caller functions so multi-hundred-MiB
    raw disassembly files verify in constant (<10 MiB) memory.
    """
    required_callers = {caller for caller, _ in REQUIRED_CALLCHAIN_EDGES}
    func_bodies: dict[str, list[str]] = {}
    current_fn: str | None = None
    label_re = re.compile(r"^([A-Za-z0-9_$.]+):$")
    for line in lines:
        stripped = line.strip()
        if stripped.endswith(":"):
            m = label_re.match(stripped)
            if m:
                current_fn = m.group(1)
                if current_fn in required_callers:
                    func_bodies.setdefault(current_fn, [])
                continue
        if current_fn in required_callers:
            func_bodies[current_fn].append(line)

    edges: list[dict[str, Any]] = []
    missing_edges: list[str] = []
    for caller, callee in REQUIRED_CALLCHAIN_EDGES:
        body = func_bodies.get(caller)
        if body is None:
            missing_edges.append(f"{caller} (caller not found)")
            edges.append({"caller": caller, "callee": callee, "found": False, "evidence": None})
            continue
        # Match callq/jmp/jmpq referencing callee symbol
        pat = re.compile(rf"\b(callq?|jmpq?|j[a-z]+)\b.*\b{re.escape(callee)}\b")
        matched_line = next((ln.strip() for ln in body if pat.search(ln)), None)
        if matched_line is None:
            missing_edges.append(f"{caller} -> {callee}")
            edges.append({"caller": caller, "callee": callee, "found": False, "evidence": None})
        else:
            edges.append({"caller": caller, "callee": callee, "found": True, "evidence": matched_line})

    if missing_edges:
        raise VerificationError(f"missing post-link callchain edges in disassembly: {missing_edges}")
    return {"verified": True, "edge_count": len(edges), "edges": edges}


def verify_disasm_callchain(disasm_text: str) -> dict[str, Any]:
    """Verify exact direct call/jump edges in `otool -tV` disassembly of the linked executable."""
    return verify_disasm_callchain_lines(disasm_text.splitlines())


def _validate_raw_posix_archive_path(raw_path: str) -> str:
    """Validate a canonical absolute POSIX archive path without touching the local host filesystem."""
    if not raw_path or not raw_path.startswith("/") or raw_path == "/":
        raise VerificationError(
            f"expected_fw_archive_raw must be an absolute non-root POSIX path: {raw_path!r}"
        )
    if "//" in raw_path or "\x00" in raw_path:
        raise VerificationError(
            f"expected_fw_archive_raw must not contain repeated slashes or NUL bytes: {raw_path!r}"
        )
    if posixpath.normpath(raw_path) != raw_path:
        raise VerificationError(
            f"expected_fw_archive_raw must be normalized (no '.', '..', or trailing slash): {raw_path!r}"
        )
    return raw_path


def verify_linked_binary(
    *,
    binary_path: pathlib.Path,
    platform: str,
    label: str,
    link_map_path: pathlib.Path,
    expected_fw_archive: pathlib.Path | None = None,
    expected_fw_archive_raw: str | None = None,
    symbols_text: str,
    disasm_text: str | None = None,
    disasm_path: pathlib.Path | None = None,
    forbidden_archive_substrings: list[str] | None = None,
) -> dict[str, Any]:
    """Verify Mach-O executable target, defined symbols, ld64 map archive provenance,
    zero secondary old framework archive usage, and post-link indexed-renderer callchain."""
    if (expected_fw_archive is None) == (expected_fw_archive_raw is None):
        raise VerificationError(
            "verify_linked_binary requires exactly one of expected_fw_archive or expected_fw_archive_raw"
        )
    if expected_fw_archive_raw is not None:
        expected_fw_raw = _validate_raw_posix_archive_path(expected_fw_archive_raw)
        expected_fw_display = expected_fw_raw
        match_mode = "raw"

        def _matches_expected_fw(arch_path: str) -> bool:
            return arch_path == expected_fw_raw
    else:
        assert expected_fw_archive is not None
        expected_fw_resolved_path = expected_fw_archive.resolve()
        expected_fw_resolved = str(expected_fw_resolved_path)
        expected_fw_display = str(expected_fw_archive)
        match_mode = "resolved"

        def _matches_expected_fw(arch_path: str) -> bool:
            return arch_path == expected_fw_resolved or pathlib.Path(arch_path).resolve() == expected_fw_resolved_path

    bin_bytes = binary_path.read_bytes()
    macho = inspect_macho_bytes(
        bin_bytes,
        expected_filetype=MH_EXECUTE,
        expected_platform=platform,
        label=f"{label}:{binary_path.name}",
    )

    sym_names = set()
    all_symbol_names = set()
    for line in symbols_text.splitlines():
        parts = line.strip().split()
        if parts:
            all_symbol_names.add(parts[-1])
        # nm -gU emits an address, definition type, and name. Undefined or
        # malformed records must never establish a required definition.
        if len(parts) >= 3 and re.fullmatch(r"[0-9a-fA-F]+", parts[-3]) and parts[-2] in {"T", "D", "B", "S", "A", "W", "V"}:
            sym_names.add(parts[-1])

    for pat in FORBIDDEN_SYMBOL_PATTERNS:
        hits = [s for s in all_symbol_names if pat in s]
        if hits:
            raise VerificationError(f"{label}: forbidden symbol(s) matching {pat!r}: {hits[:5]}")

    required = list(REQUIRED_BASE_SYMBOLS)
    if label == "ios":
        required.append("_lakeport_autolink_register_plugins")
    missing_base = [s for s in required if s not in sym_names]
    if missing_base:
        raise VerificationError(f"{label}: missing required symbols: {missing_base}")

    missing_indexed = [s for s in REQUIRED_INDEXED_RENDERER_SYMBOLS if s not in sym_names]
    if missing_indexed:
        raise VerificationError(f"{label}: missing current-221 indexed renderer symbols: {missing_indexed}")

    parsed_map = parse_ld64_map(link_map_path.read_text(encoding="utf-8", errors="replace"))

    forb_subs = forbidden_archive_substrings or [
        "libComponentEntry2Closure_macos.a",
        "libComponentEntry2Closure_ios.a",
        "apple-conformance-20261122",
    ]
    for arch_path in parsed_map["archives"]:
        if _matches_expected_fw(arch_path):
            continue
        for bad_sub in forb_subs:
            if bad_sub in arch_path:
                raise VerificationError(
                    f"{label}: forbidden/old framework archive contributed to link: {arch_path} "
                    f"(matched {bad_sub!r})"
                )

    indexed_attribution: dict[str, dict[str, str]] = {}
    for sym in REQUIRED_INDEXED_RENDERER_SYMBOLS:
        if parsed_map["symbol_occurrences"].get(sym) != 1:
            raise VerificationError(f"{label}: missing/duplicate linker-map definition for {sym}")
        arch = parsed_map["symbol_to_archive"].get(sym)
        mem = parsed_map["symbol_to_member"].get(sym)
        if not arch:
            raise VerificationError(f"{label}: linker map has no archive attribution for {sym}")
        if not _matches_expected_fw(arch):
            raise VerificationError(
                f"{label}: indexed renderer symbol {sym} came from {arch!r}, expected {expected_fw_display}"
            )
        indexed_attribution[sym] = {"archive": arch, "member": mem or ""}

    if disasm_path is not None:
        with disasm_path.open("r", encoding="utf-8", errors="replace") as df:
            callchain = verify_disasm_callchain_lines(df)
    elif disasm_text is not None:
        callchain = verify_disasm_callchain(disasm_text)
    else:
        callchain = None

    return {
        "label": label,
        "binary": str(binary_path),
        "binary_sha256": hashlib.sha256(bin_bytes).hexdigest(),
        "macho": macho,
        "required_base_symbols_ok": True,
        "forbidden_symbols_ok": True,
        "indexed_renderer_symbols_ok": True,
        "secondary_framework_archive_linked": False,
        "expected_fw_archive": expected_fw_display,
        "expected_fw_archive_match_mode": match_mode,
        "linked_archives": parsed_map["archives"],
        "indexed_renderer_attribution": indexed_attribution,
        "callchain": callchain,
    }


def _cmd_check_path(args: argparse.Namespace) -> int:
    res = assert_disk_backed_path(args.path, check_tmpdir=not args.no_check_tmpdir)
    print(json.dumps({"ok": True, "canonical_path": str(res)}, indent=2))
    return 0


def _cmd_check_resources(args: argparse.Namespace) -> int:
    info = check_resources(
        min_mem_gib=args.min_mem_gib,
        min_disk_gib=args.min_disk_gib,
        disk_path=args.disk_path,
        baseline_oom_kill=args.baseline_oom_kill,
    )
    print(json.dumps({"ok": True, **info}, indent=2))
    return 0


def _cmd_run_bounded(args: argparse.Namespace) -> int:
    cmd = list(args.command)
    if cmd and cmd[0] == "--":
        cmd = cmd[1:]
    if not cmd:
        raise VerificationError("run-bounded requires a command after `--`")
    if args.json_out:
        assert_disk_backed_path(args.json_out, check_tmpdir=True)
    res_info: dict[str, Any] | None = None
    if args.check_resources:
        res_info = check_resources(
            min_mem_gib=args.min_mem_gib,
            min_disk_gib=args.min_disk_gib,
            disk_path=args.disk_path,
            baseline_oom_kill=args.baseline_oom_kill,
        )
    stats = run_bounded_child(
        cmd,
        rss_limit_mib=args.rss_limit_mib,
        walltime_sec=args.walltime_sec,
        stdout_path=args.stdout_log,
        stderr_path=args.stderr_log,
        spool_dir=args.spool_dir,
    )
    payload: dict[str, Any] = {"ok": True, "cmd": cmd, **stats}
    if res_info is not None:
        payload["pre_launch_resources"] = res_info
    if args.json_out:
        json_p = pathlib.Path(args.json_out)
        json_p.parent.mkdir(parents=True, exist_ok=True)
        json_p.write_text(json.dumps(payload, indent=2) + "\n")
    print(json.dumps(payload, indent=2))
    return 0


def _cmd_verify_closure(args: argparse.Namespace) -> int:
    req_shas: dict[str, str] = {}
    for item in args.require_source_sha or []:
        rel, digest = item.split("=", 1)
        req_shas[rel] = digest
    out = verify_closure_coherence(
        closure_receipt_path=pathlib.Path(args.closure_receipt),
        closure_c_dir=pathlib.Path(args.closure_c_dir),
        source_root=pathlib.Path(args.source_root),
        expected_module_count=args.expected_module_count,
        required_source_shas=req_shas or None,
        verify_local_artifacts=args.verify_local_artifacts,
    )
    if args.json_out:
        assert_disk_backed_path(args.json_out)
        pathlib.Path(args.json_out).write_text(json.dumps(out, indent=2) + "\n")
    summary = {k: v for k, v in out.items() if k != "modules"}
    print(json.dumps({"ok": True, **summary}, indent=2))
    return 0


def _cmd_verify_archive(args: argparse.Namespace) -> int:
    out = verify_archive(
        pathlib.Path(args.archive),
        platform=args.platform,
        closure_receipt_path=pathlib.Path(args.closure_receipt) if args.closure_receipt else None,
        expected_member_count=args.expected_members,
        require_bijection=args.require_bijection,
        allow_duplicate_basenames=args.allow_duplicate_basenames,
    )
    if args.json_out:
        assert_disk_backed_path(args.json_out)
        pathlib.Path(args.json_out).write_text(json.dumps(out, indent=2) + "\n")
    summary = {k: v for k, v in out.items() if k != "members"}
    print(json.dumps({"ok": True, **summary}, indent=2))
    return 0


def _cmd_verify_linked_binary(args: argparse.Namespace) -> int:
    bin_path = pathlib.Path(args.binary)
    if args.symbols_file:
        symbols_text = pathlib.Path(args.symbols_file).read_text(encoding="utf-8", errors="replace")
    else:
        symbols_text = subprocess.check_output(["nm", "-gU", str(bin_path)], text=True)
    disasm_text: str | None = None
    disasm_path: pathlib.Path | None = None
    if args.disasm_file:
        disasm_path = pathlib.Path(args.disasm_file)
    elif args.run_otool_disasm:
        disasm_text = subprocess.check_output(["otool", "-tV", str(bin_path)], text=True)
    out = verify_linked_binary(
        binary_path=bin_path,
        platform=args.platform,
        label=args.label,
        link_map_path=pathlib.Path(args.link_map),
        expected_fw_archive=pathlib.Path(args.expected_fw_archive) if args.expected_fw_archive else None,
        expected_fw_archive_raw=args.expected_fw_archive_raw,
        symbols_text=symbols_text,
        disasm_text=disasm_text,
        disasm_path=disasm_path,
    )
    if args.json_out:
        assert_disk_backed_path(args.json_out)
        pathlib.Path(args.json_out).write_text(json.dumps(out, indent=2) + "\n")
    print(json.dumps({"ok": True, **out}, indent=2))
    return 0


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="cmd", required=True)

    p_path = sub.add_parser("check-path")
    p_path.add_argument("--path", required=True)
    p_path.add_argument("--no-check-tmpdir", action="store_true")
    p_path.set_defaults(func=_cmd_check_path)

    p_res = sub.add_parser("check-resources")
    p_res.add_argument("--min-mem-gib", type=float, default=16.0)
    p_res.add_argument("--min-disk-gib", type=float, default=10.0)
    p_res.add_argument("--disk-path", default=".")
    p_res.add_argument("--baseline-oom-kill", type=int, default=None)
    p_res.set_defaults(func=_cmd_check_resources)

    p_run = sub.add_parser("run-bounded")
    p_run.add_argument("--stdout-log")
    p_run.add_argument("--stderr-log")
    p_run.add_argument("--spool-dir")
    p_run.add_argument("--rss-limit-mib", type=float, default=DEFAULT_RSS_LIMIT_MIB)
    p_run.add_argument("--walltime-sec", type=float, default=DEFAULT_WALLTIME_SEC)
    p_run.add_argument("--check-resources", action="store_true")
    p_run.add_argument("--min-mem-gib", type=float, default=16.0)
    p_run.add_argument("--min-disk-gib", type=float, default=10.0)
    p_run.add_argument("--disk-path", default=".")
    p_run.add_argument("--baseline-oom-kill", type=int, default=None)
    p_run.add_argument("--json-out")
    p_run.add_argument("command", nargs=argparse.REMAINDER)
    p_run.set_defaults(func=_cmd_run_bounded)

    p_clo = sub.add_parser("verify-closure")
    p_clo.add_argument("--closure-receipt", required=True)
    p_clo.add_argument("--closure-c-dir", required=True)
    p_clo.add_argument("--source-root", required=True)
    p_clo.add_argument("--expected-module-count", type=int, default=221)
    p_clo.add_argument("--require-source-sha", action="append")
    p_clo.add_argument("--verify-local-artifacts", action="store_true")
    p_clo.add_argument("--json-out")
    p_clo.set_defaults(func=_cmd_verify_closure)

    p_arc = sub.add_parser("verify-archive")
    p_arc.add_argument("--archive", required=True)
    p_arc.add_argument("--platform", required=True, choices=["macos", "ios-sim"])
    p_arc.add_argument("--closure-receipt")
    p_arc.add_argument("--expected-members", type=int)
    p_arc.add_argument("--require-bijection", action="store_true")
    p_arc.add_argument("--allow-duplicate-basenames", action="store_true")
    p_arc.add_argument("--json-out")
    p_arc.set_defaults(func=_cmd_verify_archive)

    p_bin = sub.add_parser("verify-linked-binary")
    p_bin.add_argument("--binary", required=True)
    p_bin.add_argument("--platform", required=True, choices=["macos", "ios-sim"])
    p_bin.add_argument("--label", required=True, choices=["appkit", "ios"])
    p_bin.add_argument("--link-map", required=True)
    fw_group = p_bin.add_mutually_exclusive_group(required=True)
    fw_group.add_argument("--expected-fw-archive")
    fw_group.add_argument(
        "--expected-fw-archive-raw",
        help="Exact canonical absolute POSIX archive path recorded in ld64 -map (for cross-host offline replay without host symlink resolution)",
    )
    p_bin.add_argument("--symbols-file")
    p_bin.add_argument("--disasm-file")
    p_bin.add_argument("--run-otool-disasm", action="store_true")
    p_bin.add_argument("--json-out")
    p_bin.set_defaults(func=_cmd_verify_linked_binary)

    args = p.parse_args(argv)
    try:
        return args.func(args)
    except VerificationError as err:
        print(json.dumps({"ok": False, "error": str(err)}, indent=2), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
