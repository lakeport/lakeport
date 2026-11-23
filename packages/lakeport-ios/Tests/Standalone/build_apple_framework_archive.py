#!/usr/bin/env python3
"""Sequential (-j1), resource-guarded Apple Mach-O framework archive builder.

Compiles all 221 verified current Entry2+Style emitted C modules sequentially
into a NEW owned object directory + archive for either `macos`
(`x86_64-apple-macos14.0`) or `ios-sim` (`x86_64-apple-ios17.0-simulator`),
with per-child RSS watchdog (<= 3072 MiB), per-launch host resource checks
(>= 16 GiB conservative available RAM, >= 10 GiB free disk), canonical
disk-backed path guard BEFORE any directory creation, and strict Mach-O +
221-module bijection verification.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import os
import pathlib
import signal
import subprocess
import sys
import time
from typing import Any

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import apple_archive_verifier as av  # noqa: E402

DEFAULT_RSS_LIMIT_MIB = 3072.0
DEFAULT_WALLTIME_SEC = 180.0
RESOURCE_CHECK_INTERVAL = 1


import resource


def _read_pgid_rss_mib(pgid: int) -> float:
    try:
        out = subprocess.check_output(["ps", "-e", "-o", "pgid=,rss="], text=True)
        total_kb = 0
        for line in out.splitlines():
            parts = line.split()
            if len(parts) == 2 and parts[0].isdigit() and int(parts[0]) == pgid:
                total_kb += int(parts[1])
        return total_kb / 1024.0
    except Exception:
        return 0.0


def run_bounded_child(
    cmd: list[str],
    *,
    rss_limit_mib: float = DEFAULT_RSS_LIMIT_MIB,
    walltime_sec: float = DEFAULT_WALLTIME_SEC,
) -> dict[str, Any]:
    """Run one sequential compiler/archiver child in its own process group with RSS watchdog and walltime cap."""
    t0 = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        start_new_session=True,
    )
    pgid = proc.pid
    peak_rss_mib = 0.0
    killed_reason: str | None = None
    while True:
        rc = proc.poll()
        rss = _read_pgid_rss_mib(pgid)
        if rss > peak_rss_mib:
            peak_rss_mib = rss
        if rc is not None:
            break
        elapsed = time.monotonic() - t0
        if rss > rss_limit_mib:
            killed_reason = f"Process-group RSS limit exceeded: {rss:.1f} MiB > {rss_limit_mib:.1f} MiB"
            try:
                os.killpg(pgid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            break
        if elapsed > walltime_sec:
            killed_reason = f"Walltime exceeded: {elapsed:.1f}s > {walltime_sec:.1f}s"
            try:
                os.killpg(pgid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            break
        time.sleep(0.05)

    stdout, stderr = proc.communicate()
    elapsed = time.monotonic() - t0
    if killed_reason is not None:
        raise av.VerificationError(f"child killed ({killed_reason}): {' '.join(cmd)}\n{stderr[:500]}")
    if proc.returncode != 0:
        raise av.VerificationError(
            f"child exited rc={proc.returncode}: {' '.join(cmd)}\nstdout={stdout[:500]}\nstderr={stderr[:1000]}"
        )
    # On macOS, ru_maxrss is in bytes; on Linux, KiB.
    ru_max = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
    rusage_mib = (ru_max / (1024.0 * 1024.0)) if sys.platform == "darwin" else (ru_max / 1024.0)
    return {
        "rc": proc.returncode,
        "elapsed_sec": round(elapsed, 4),
        "peak_rss_mib": round(peak_rss_mib, 2),
        "cumulative_children_max_rss_mib": round(rusage_mib, 2),
    }


def hash_directory_files(root: pathlib.Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for p in sorted(root.rglob("*")):
        if p.is_file():
            out[str(p.relative_to(root))] = av.sha256_file(p)
    return out


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--platform", required=True, choices=["macos", "ios-sim"])
    p.add_argument("--closure-receipt", required=True)
    p.add_argument("--closure-c-dir", required=True)
    p.add_argument("--lean-runtime-dir", required=True)
    p.add_argument("--out-dir", required=True)
    p.add_argument("--archive-name", required=True)
    p.add_argument("--min-mem-gib", type=float, default=16.0)
    p.add_argument("--min-disk-gib", type=float, default=10.0)
    p.add_argument("--rss-limit-mib", type=float, default=DEFAULT_RSS_LIMIT_MIB)
    p.add_argument("--source-root", help="Optional repo root to verify source hashes before compile")
    args = p.parse_args(argv)
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*\.a", args.archive_name):
        p.error("--archive-name must be a direct .a basename")
    if not math.isfinite(args.rss_limit_mib) or not 0 < args.rss_limit_mib <= DEFAULT_RSS_LIMIT_MIB:
        p.error("--rss-limit-mib must be finite, positive and at most 3072")

    # 1. Canonical disk-backed path guard BEFORE any mkdir/mutation
    out_dir = av.assert_disk_backed_path(args.out_dir, check_tmpdir=True)
    closure_receipt_path = av.assert_disk_backed_path(args.closure_receipt, check_tmpdir=False)
    closure_c_dir = av.assert_disk_backed_path(args.closure_c_dir, check_tmpdir=False)
    lean_runtime_dir = av.assert_disk_backed_path(args.lean_runtime_dir, check_tmpdir=False)

    if out_dir.exists():
        raise av.VerificationError("output directory must be new; preserve prior archives and receipts")

    # 2. Initial resource guard BEFORE any directory creation or heavy work
    initial_res = av.check_resources(
        min_mem_gib=args.min_mem_gib,
        min_disk_gib=args.min_disk_gib,
        disk_path=out_dir,
    )

    if args.source_root:
        av.verify_closure_coherence(
            closure_receipt_path=closure_receipt_path,
            closure_c_dir=closure_c_dir,
            source_root=pathlib.Path(args.source_root),
            expected_module_count=221,
        )

    receipt = json.loads(closure_receipt_path.read_text())
    modules = receipt.get("modules", [])
    if len(modules) != 221:
        raise SystemExit(f"FAIL: expected 221 modules in closure receipt, got {len(modules)}")

    # Verify exact C file hashes before compiling
    c_hashes: dict[str, str] = {}
    for row in modules:
        mod = row["module"]
        c_matches = [(k, v) for k, v in row["artifacts"].items() if k.endswith(f"/c/{mod}.c")]
        if len(c_matches) != 1:
            raise SystemExit(f"FAIL: missing /c/{mod}.c artifact in receipt")
        want_c_sha = c_matches[0][1]
        c_path = closure_c_dir / f"{mod}.c"
        if not c_path.is_file():
            raise SystemExit(f"FAIL: missing staged C file {c_path}")
        got_c_sha = av.sha256_file(c_path)
        if got_c_sha != want_c_sha:
            raise SystemExit(f"FAIL: staged C hash mismatch for {mod}: got={got_c_sha} want={want_c_sha}")
        c_hashes[mod] = got_c_sha

    # Verify exact Xcode tools, SDK, and Lean 4.35.0 headers
    if args.platform == "macos":
        sdk_name = "macosx"
        target_triple = "x86_64-apple-macos14.0"
    else:
        sdk_name = "iphonesimulator"
        target_triple = "x86_64-apple-ios17.0-simulator"

    sdk_path = subprocess.check_output(["xcrun", "--sdk", sdk_name, "--show-sdk-path"], text=True).strip()
    clang_path = pathlib.Path(subprocess.check_output(["xcrun", "--find", "clang"], text=True).strip())
    ar_path = pathlib.Path(subprocess.check_output(["xcrun", "--find", "ar"], text=True).strip())
    ranlib_path = pathlib.Path(subprocess.check_output(["xcrun", "--find", "ranlib"], text=True).strip())
    clang_ver = subprocess.check_output([str(clang_path), "--version"], text=True).splitlines()[0]
    xcode_ver = subprocess.check_output(["xcodebuild", "-version"], text=True).strip()

    include_dir = lean_runtime_dir / "include"
    if not (include_dir / "lean/lean.h").is_file():
        raise SystemExit(f"FAIL: missing Lean header {include_dir / 'lean/lean.h'}")
    version_h_text = (include_dir / "lean/version.h").read_text()
    if 'LEAN_VERSION_STRING "4.35.0"' not in version_h_text:
        raise SystemExit(f"FAIL: Lean header version.h is not pinned 4.35.0: {include_dir / 'lean/version.h'}")
    header_hashes = hash_directory_files(include_dir)

    common_flags = [
        "-target", target_triple,
        "-isysroot", sdk_path,
        "-O1",
        "-ffunction-sections",
        "-fdata-sections",
        "-w",
        f"-I{include_dir}",
    ]

    obj_dir = out_dir / "obj"
    archive_path = out_dir / args.archive_name
    receipt_out_path = out_dir / f"{archive_path.stem}-receipt.json"
    partial_path = out_dir / f"{archive_path.stem}-partial-handoff.json"
    obj_dir.mkdir(parents=True, exist_ok=True)
    if archive_path.exists():
        archive_path.unlink()

    t_start = time.monotonic()
    compiled_records: list[dict[str, Any]] = []
    obj_paths: list[pathlib.Path] = []
    max_compile_rss_mib = 0.0
    resource_samples: list[dict[str, Any]] = [{"at_module": 0, **initial_res}]

    try:
        for idx, row in enumerate(modules, start=1):
            if (idx - 1) % RESOURCE_CHECK_INTERVAL == 0:
                res = av.check_resources(
                    min_mem_gib=args.min_mem_gib,
                    min_disk_gib=args.min_disk_gib,
                    disk_path=out_dir,
                )
                resource_samples.append({"at_module": idx - 1, **res})

            mod = row["module"]
            c_path = closure_c_dir / f"{mod}.c"
            obj_path = obj_dir / f"{mod}.o"
            cmd = [str(clang_path), *common_flags, "-c", str(c_path), "-o", str(obj_path)]
            stats = run_bounded_child(cmd, rss_limit_mib=args.rss_limit_mib)
            if stats["peak_rss_mib"] > max_compile_rss_mib:
                max_compile_rss_mib = stats["peak_rss_mib"]

            obj_bytes = obj_path.read_bytes()
            macho_info = av.inspect_macho_bytes(
                obj_bytes,
                expected_filetype=av.MH_OBJECT,
                expected_platform=args.platform,
                label=obj_path.name,
            )
            obj_paths.append(obj_path)
            compiled_records.append({
                "module": mod,
                "source_sha256": row["source_sha256"],
                "dependency_sha256": row.get("dependency_sha256", ""),
                "c_sha256": c_hashes[mod],
                "object_file": obj_path.name,
                "object_bytes": len(obj_bytes),
                "object_sha256": hashlib.sha256(obj_bytes).hexdigest(),
                "macho": macho_info,
                "compile_sec": stats["elapsed_sec"],
                "peak_rss_mib": stats["peak_rss_mib"],
            })
            if idx % 25 == 0 or idx == len(modules):
                print(
                    f"[{args.platform}] compiled {idx}/{len(modules)} "
                    f"(last={mod}, {stats['elapsed_sec']:.2f}s, peak_rss={max_compile_rss_mib:.1f} MiB)",
                    flush=True,
                )

        # Final resource check before archiving
        pre_ar_res = av.check_resources(
            min_mem_gib=args.min_mem_gib,
            min_disk_gib=args.min_disk_gib,
            disk_path=out_dir,
        )
        resource_samples.append({"at_module": "pre_archive", **pre_ar_res})

        ar_stats = run_bounded_child(
            [str(ar_path), "rcs", str(archive_path), *[str(op) for op in obj_paths]],
            rss_limit_mib=args.rss_limit_mib,
        )
        pre_ranlib_res = av.check_resources(
            min_mem_gib=args.min_mem_gib,
            min_disk_gib=args.min_disk_gib,
            disk_path=out_dir,
        )
        resource_samples.append({"at_module": "pre_ranlib", **pre_ranlib_res})
        ranlib_stats = run_bounded_child(
            [str(ranlib_path), str(archive_path)],
            rss_limit_mib=args.rss_limit_mib,
        )
    except av.VerificationError as err:
        partial_path.write_text(
            json.dumps(
                {
                    "status": "PARTIAL_HALT",
                    "platform": args.platform,
                    "error": str(err),
                    "completed_modules": len(compiled_records),
                    "total_modules": len(modules),
                    "max_compile_rss_mib": max_compile_rss_mib,
                    "resource_samples": resource_samples,
                },
                indent=2,
            )
            + "\n"
        )
        print(f"HALTED: {err} (partial handoff written to {partial_path})", file=sys.stderr)
        return 1

    # Strict archive verification (actual Mach-O x86_64 + platform + 221-module bijection)
    archive_verification = av.verify_archive(
        archive_path,
        platform=args.platform,
        closure_receipt_path=closure_receipt_path,
        expected_member_count=221,
        require_bijection=True,
    )
    total_elapsed = round(time.monotonic() - t_start, 3)

    final_receipt = {
        "schema": "lakeport.apple-framework-archive/1",
        "platform": args.platform,
        "target_triple": target_triple,
        "jobs": 1,
        "closure_receipt_sha256": av.sha256_file(closure_receipt_path),
        "module_count": len(compiled_records),
        "archive": {
            "path": str(archive_path),
            "sha256": archive_verification["archive_sha256"],
            "bytes": archive_verification["archive_bytes"],
            "member_count": archive_verification["member_count"],
            "arch": archive_verification["arch"],
            "platform": archive_verification["platform"],
            "minos_versions": archive_verification["minos_versions"],
            "sdk_versions": archive_verification["sdk_versions"],
            "exact_bijection": archive_verification["bijection"]["exact_bijection"],
        },
        "tools": {
            "xcode": xcode_ver,
            "clang_path": str(clang_path),
            "clang_version": clang_ver,
            "clang_sha256": av.sha256_file(clang_path),
            "ar_path": str(ar_path),
            "ar_sha256": av.sha256_file(ar_path),
            "ranlib_path": str(ranlib_path),
            "ranlib_sha256": av.sha256_file(ranlib_path),
            "sdk_path": sdk_path,
            "compiler_flags": common_flags,
        },
        "lean_headers": {
            "include_dir": str(include_dir),
            "files_sha256": header_hashes,
        },
        "telemetry": {
            "total_elapsed_sec": total_elapsed,
            "max_compile_rss_mib": round(max_compile_rss_mib, 2),
            "cumulative_children_max_rss_mib": ar_stats.get("cumulative_children_max_rss_mib"),
            "ar_elapsed_sec": ar_stats["elapsed_sec"],
            "ar_peak_rss_mib": ar_stats["peak_rss_mib"],
            "ranlib_elapsed_sec": ranlib_stats["elapsed_sec"],
            "resource_samples": resource_samples,
        },
        "modules": compiled_records,
    }
    receipt_out_path.write_text(json.dumps(final_receipt, indent=2) + "\n")
    print(
        json.dumps(
            {
                "status": "OK",
                "platform": args.platform,
                "archive": str(archive_path),
                "archive_sha256": archive_verification["archive_sha256"],
                "archive_bytes": archive_verification["archive_bytes"],
                "member_count": archive_verification["member_count"],
                "exact_bijection": archive_verification["bijection"]["exact_bijection"],
                "total_elapsed_sec": total_elapsed,
                "max_compile_rss_mib": round(max_compile_rss_mib, 2),
                "receipt": str(receipt_out_path),
            },
            indent=2,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
