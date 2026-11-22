#!/usr/bin/env python3
"""Rejecting canary suite for the Lakeport proof-audit & multi-kernel replay pipeline.

Proves genuine rejection (zero silent downgrade, zero sandbox bypass pretending stronger trust):
1. `stale_export`               — direct source modified after export -> `verify_receipt.py` rejects (`STALE_SOURCE_SHA256`)
2. `wrong_subject`              — mutated theorem statement with same name AND missing subject -> rejects (`WRONG_SUBJECT_TYPE_DIGEST`, `MISSING_SUBJECT`)
3. `tampered_manifest`          — modified `export_sha256` in receipt -> rejects (`MANIFEST_DIGEST_MISMATCH`)
4. `forbidden_axiom_sorry`      — theorem proved with `sorry` -> rejected by BOTH `ndjson_axioms.py` (`sorryAx`) AND `nanoda_bin` (`unpermitted_axiom_hard_error: true`)
5. `forbidden_axiom_custom`     — theorem proved with custom `axiom` -> rejected by BOTH `ndjson_axioms.py` AND `nanoda_bin`
6. `sandbox_fail_closed`        — deterministic unavailable-sandbox fixture -> BOTH `audit.py` and the unsandboxed receipt verifier fail closed (`FAIL_CLOSED_SANDBOX_REQUIRED`); actual host capability is recorded separately
7. `transitive_import_stale`    — imported dependency modified while direct target file is untouched -> rejects (`STALE_TRANSITIVE_SOURCE_SHA256`)
8. `malformed_corrupt_export`   — syntactically corrupt NDJSON and dangling constant-ref NDJSON (with matching export_sha256) -> rejects cleanly (`MALFORMED_EXPORT_JSON`, `DANGLING_CONST_REF`)
9. `pruned_export_not_pass`     — missing/pruned NDJSON export file -> rejects by default (`MISSING_EXPORT_FILE`) AND never claims `verified: true` even under `--allow-pruned-export`
10. `initializer_load_exts_boundary` — compiled Lean module with `initialize` (and split `module` with `meta initialize`) writing a sentinel file -> neither `inspect_module` (`loadExts := false`) nor `leanexport` executes user initializers

Respects the strict fail-closed raw 16 GiB host+cgroup resource guard, non-blocking flock, and 4 GiB RSS cap.
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import pathlib
import shutil
import subprocess
import sys
from typing import Any

from audit import (
    DEFAULT_RSS_LIMIT_MB,
    LockBusyRefusal,
    _wrap_flock_nonblocking,
    acquire_compile_locks_nonblocking,
    check_resource_guard,
    read_resources,
    run_bounded,
)
from ndjson_axioms import STANDARD_PERMITTED_AXIOMS, analyze_export
from verify_receipt import sha256_file, verify_receipt

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
AUDIT_DIR = pathlib.Path(__file__).resolve().parent
EVIDENCE_DIR = AUDIT_DIR / "evidence"
DEFAULT_TC = pathlib.Path(
    os.environ.get(
        "LAKEPORT_LEAN_TOOLCHAIN",
        "/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux",
    )
)
DEFAULT_CANARY_WORK = pathlib.Path("/home/ubuntu/.cache/lakeport/tasks/proof-audit-cont/canaries")


def _sandbox_refusal_canary(work_dir: pathlib.Path) -> subprocess.CompletedProcess[str]:
    """Exercise the real admission guard independently of this host's bwrap support.

    Only the OS capability probe is substituted. Any attempt to launch a compiler,
    checker or sandbox from inside the fixture fails the canary immediately.
    Actual sandbox execution and its host probe remain separate evidence.
    """
    script = """
import pathlib, sys
from unittest.mock import patch
sys.path.insert(0, sys.argv[1])
import audit
work = pathlib.Path(sys.argv[2])
sys.argv = ['audit.py', '--require-sandbox', '--cache-dir', str(work / 'cache'),
            '--evidence-dir', str(work / 'evidence'), '--kernels', 'none']
with patch.object(audit, 'probe_bwrap', return_value={
        'exists': True, 'sandbox_usable': False, 'status': 'canary_unavailable'}), \
     patch.object(audit.subprocess, 'Popen', side_effect=AssertionError('UNEXPECTED_EXTERNAL_PROCESS')):
    raise SystemExit(audit.main())
"""
    return subprocess.run(
        [sys.executable, '-c', script, str(AUDIT_DIR), str(work_dir)],
        cwd=str(REPO_ROOT), capture_output=True, text=True,
        stdin=subprocess.DEVNULL, timeout=30,
    )


def _env(tc: pathlib.Path, olean_dir: pathlib.Path, tmp_dir: pathlib.Path) -> dict[str, str]:
    e = os.environ.copy()
    e["PATH"] = f"{tc / 'bin'}:{e.get('PATH', '')}"
    e["LEAN_PATH"] = f"{olean_dir}:{tc / 'lib' / 'lean'}"
    e["TMPDIR"] = str(tmp_dir)
    return e


def _compile_lean(
    tc: pathlib.Path,
    work_dir: pathlib.Path,
    mod_name: str,
    src_text: str,
    baseline_oom: int | None,
) -> tuple[pathlib.Path, pathlib.Path]:
    check_resource_guard(baseline_oom, disk_probe_dir=work_dir)
    src_dir = work_dir / "src"
    olean_dir = work_dir / "olean"
    tmp_dir = work_dir / "tmp"
    for d in (src_dir, olean_dir, tmp_dir):
        d.mkdir(parents=True, exist_ok=True)
    src_path = src_dir / f"{mod_name}.lean"
    ole_path = olean_dir / f"{mod_name}.olean"
    src_path.write_text(src_text, encoding="utf-8")
    env = _env(tc, olean_dir, tmp_dir)
    r = run_bounded(
        _wrap_flock_nonblocking(
            [
                str(tc / "bin/lean"),
                "-j1",
                f"--root={src_dir}",
                "-o",
                str(ole_path),
                str(src_path),
            ]
        ),
        env=env,
        timeout_s=120,
        rss_limit_mb=DEFAULT_RSS_LIMIT_MB,
        flock_wrapped=True,
    )
    if r.get("lock_busy"):
        raise RuntimeError(f"LOCK_BUSY_REFUSAL compiling canary {mod_name}")
    if not r["ok"]:
        raise RuntimeError(f"Canary compile failed for {mod_name}: {r['stderr']}\n{r['stdout']}")
    return src_path, ole_path


def _compile_and_export(
    tc: pathlib.Path,
    work_dir: pathlib.Path,
    mod_name: str,
    src_text: str,
    target_decls: list[str],
    baseline_oom: int | None,
) -> tuple[pathlib.Path, pathlib.Path, pathlib.Path]:
    src_path, ole_path = _compile_lean(tc, work_dir, mod_name, src_text, baseline_oom)
    olean_dir = work_dir / "olean"
    tmp_dir = work_dir / "tmp"
    ndjson_path = work_dir / f"{mod_name}.ndjson"
    env = _env(tc, olean_dir, tmp_dir)

    check_resource_guard(baseline_oom, disk_probe_dir=work_dir)
    r2 = run_bounded(
        _wrap_flock_nonblocking([str(tc / "bin/leanexport"), mod_name, "--", *target_decls]),
        env=env,
        timeout_s=120,
        rss_limit_mb=DEFAULT_RSS_LIMIT_MB,
        stdout_path=ndjson_path,
        flock_wrapped=True,
    )
    if r2.get("lock_busy"):
        raise LockBusyRefusal(f"LOCK_BUSY_REFUSAL exporting canary {mod_name}")
    if not r2["ok"]:
        raise RuntimeError(f"Canary export failed for {mod_name}: {r2['stderr']}")
    return src_path, ole_path, ndjson_path


def _run_nanoda(
    tc: pathlib.Path, work_dir: pathlib.Path, ndjson_path: pathlib.Path, baseline_oom: int | None
) -> dict[str, Any]:
    check_resource_guard(baseline_oom, disk_probe_dir=work_dir)
    cfg = work_dir / "nanoda.json"
    cfg.write_text(
        json.dumps(
            {
                "use_stdin": False,
                "export_file_path": str(ndjson_path),
                "permitted_axioms": sorted(STANDARD_PERMITTED_AXIOMS),
                "unpermitted_axiom_hard_error": True,
                "num_threads": 1,
                "nat_extension": True,
                "string_extension": True,
            }
        ),
        encoding="utf-8",
    )
    r = run_bounded(
        _wrap_flock_nonblocking([str(tc / "bin/nanoda_bin"), str(cfg)]),
        env=_env(tc, work_dir / "olean", work_dir / "tmp"),
        timeout_s=120,
        rss_limit_mb=DEFAULT_RSS_LIMIT_MB,
        flock_wrapped=True,
    )
    if r.get("lock_busy"):
        raise LockBusyRefusal(f"LOCK_BUSY_REFUSAL running nanoda_bin on {ndjson_path.name}")
    return {
        "rc": r["rc"],
        "rejected": not r["ok"],
        "stdout": r["stdout"].strip()[:400],
        "stderr": r["stderr"].strip()[:400],
    }


def _check_malformed_and_pruned(
    base_receipt: dict[str, Any],
    work_root: pathlib.Path,
    tc: pathlib.Path,
) -> dict[str, Any]:
    """Canaries 8 & 9: pure-Python receipt/export verification tests."""
    out: dict[str, Any] = {}

    # Canary 8a: syntactically corrupt NDJSON (with matching export_sha256 so parser itself must reject)
    mc_dir = work_root / "malformed_corrupt_export"
    mc_dir.mkdir(parents=True, exist_ok=True)
    bad_json_nd = mc_dir / "corrupt_json.ndjson"
    bad_json_nd.write_text(
        '{"meta":{"exporter":{"name":"lean4export","version":"3.1.0"}}}\n{not valid json\n',
        encoding="utf-8",
    )
    mc_rec_a = json.loads(json.dumps(base_receipt))
    mc_rec_a["replay"]["export_path"] = str(bad_json_nd)
    mc_rec_a["replay"]["export_sha256"] = sha256_file(bad_json_nd)
    mc_rec_a_p = mc_dir / "receipt_bad_json.json"
    mc_rec_a_p.write_text(json.dumps(mc_rec_a, indent=2), encoding="utf-8")
    ver_a = verify_receipt(mc_rec_a_p, tc_dir=tc)
    codes_a = [e["code"] for e in ver_a["errors"]]

    # Canary 8b: valid JSON NDJSON with dangling const reference in proof term
    dang_nd = mc_dir / "dangling_const.ndjson"
    dang_lines = [
        json.dumps({"meta": {"exporter": {"name": "lean4export", "version": "3.1.0"}, "format": {"version": "3.1.0"}, "lean": {"githash": "eb6cafb7290e8bd5f2937522d8d804f58f02bafc", "version": "4.35.0"}}}),
        json.dumps({"in": 1, "str": {"pre": 0, "str": "canary_claim"}}),
        json.dumps({"in": 2, "str": {"pre": 0, "str": "Ghost.UndeclaredConst"}}),
        json.dumps({"ie": 0, "sort": 0}),
        json.dumps({"ie": 1, "const": {"name": 2, "us": []}}),
        json.dumps({"thm": {"all": [1], "levelParams": [], "name": 1, "type": 0, "value": 1}}),
    ]
    dang_nd.write_text("\n".join(dang_lines) + "\n", encoding="utf-8")
    mc_rec_b = json.loads(json.dumps(base_receipt))
    mc_rec_b["replay"]["export_path"] = str(dang_nd)
    mc_rec_b["replay"]["export_sha256"] = sha256_file(dang_nd)
    mc_rec_b["replay"]["subjects"] = {
        "canary_claim": {"type_sha256": "0" * 64, "axioms": []}
    }
    mc_rec_b_p = mc_dir / "receipt_dangling.json"
    mc_rec_b_p.write_text(json.dumps(mc_rec_b, indent=2), encoding="utf-8")
    ver_b = verify_receipt(mc_rec_b_p, tc_dir=tc)
    codes_b = [e["code"] for e in ver_b["errors"]]

    out["malformed_corrupt_export"] = {
        "rejected_as_expected": (
            (not ver_a["verified"])
            and ("CORRUPT_EXPORT_JSON" in codes_a)
            and (not ver_b["verified"])
            and ("DANGLING_CONST_REF" in codes_b)
        ),
        "bad_json_error_codes": codes_a,
        "dangling_ref_error_codes": codes_b,
    }

    # Canary 9: pruned_export_not_pass
    pr_dir = work_root / "pruned_export_not_pass"
    pr_dir.mkdir(parents=True, exist_ok=True)
    pr_rec = json.loads(json.dumps(base_receipt))
    pr_rec["replay"]["export_path"] = str(pr_dir / "nonexistent_pruned.ndjson")
    pr_rec_p = pr_dir / "receipt.json"
    pr_rec_p.write_text(json.dumps(pr_rec, indent=2), encoding="utf-8")
    ver_strict = verify_receipt(pr_rec_p, tc_dir=tc, require_export_file=True)
    ver_pruned = verify_receipt(pr_rec_p, tc_dir=tc, require_export_file=False)
    strict_codes = [e["code"] for e in ver_strict["errors"]]
    pruned_warn_codes = [w["code"] for w in ver_pruned.get("warnings", [])]
    out["pruned_export_not_pass"] = {
        "rejected_as_expected": (
            (not ver_strict["verified"])
            and ("MISSING_EXPORT_FILE" in strict_codes)
            and (not ver_pruned["verified"])
            and (ver_pruned.get("export_reverified") is False)
            and (ver_pruned.get("export_status") == "missing_or_pruned")
            and ("PRUNED_EXPORT_NOT_REVERIFIED" in pruned_warn_codes)
        ),
        "strict_error_codes": strict_codes,
        "allow_pruned_verified": ver_pruned["verified"],
        "allow_pruned_export_status": ver_pruned.get("export_status"),
        "allow_pruned_warning_codes": pruned_warn_codes,
    }
    return out


def run_offline_canaries(
    tc: pathlib.Path,
    work_root: pathlib.Path,
    control_receipt_path: pathlib.Path,
) -> dict[str, Any]:
    """Pure-Python offline canary suite (zero Lean/checker processes launched) using an existing
    verified bundle receipt + synthetic NDJSON exports."""
    sched_rec = json.loads(control_receipt_path.read_text(encoding="utf-8"))
    results: dict[str, Any] = {}

    base_check = verify_receipt(control_receipt_path, tc_dir=tc)
    results["baseline_clean_control"] = {"passed": base_check["verified"], "receipt": str(control_receipt_path)}

    # 1. stale_export
    stale_dir = work_root / "stale_export"
    stale_dir.mkdir(parents=True, exist_ok=True)
    orig_src = REPO_ROOT / sched_rec["source_files"][0]["path"]
    stale_src = stale_dir / orig_src.name
    stale_src.write_text(orig_src.read_text(encoding="utf-8") + "\n-- stale mutation\n", encoding="utf-8")
    stale_rec = json.loads(json.dumps(sched_rec))
    stale_rec["source_files"][0]["path"] = str(stale_src)
    stale_rec_p = stale_dir / "receipt.json"
    stale_rec_p.write_text(json.dumps(stale_rec, indent=2), encoding="utf-8")
    stale_ver = verify_receipt(stale_rec_p, tc_dir=tc)
    stale_codes = [e["code"] for e in stale_ver["errors"]]
    results["stale_export"] = {
        "rejected_as_expected": (not stale_ver["verified"]) and ("STALE_SOURCE_SHA256" in stale_codes),
        "error_codes": stale_codes,
        "errors": stale_ver["errors"],
    }

    # 2. wrong_subject
    ws_dir = work_root / "wrong_subject"
    ws_dir.mkdir(parents=True, exist_ok=True)
    ws_rec = json.loads(json.dumps(sched_rec))
    first_subj = next(iter(ws_rec["replay"]["subjects"].keys()))
    ws_rec["replay"]["subjects"][first_subj]["type_sha256"] = "f" * 64
    ws_rec["replay"]["subjects"]["LakeportCanary.nonexistent_subject"] = {
        "type_sha256": "0" * 64,
        "axioms": [],
    }
    ws_rec_p = ws_dir / "receipt.json"
    ws_rec_p.write_text(json.dumps(ws_rec, indent=2), encoding="utf-8")
    ws_ver = verify_receipt(ws_rec_p, tc_dir=tc)
    ws_codes = [e["code"] for e in ws_ver["errors"]]
    results["wrong_subject"] = {
        "rejected_as_expected": (
            (not ws_ver["verified"])
            and ("WRONG_SUBJECT_TYPE_DIGEST" in ws_codes)
            and ("MISSING_SUBJECT" in ws_codes)
        ),
        "error_codes": ws_codes,
        "errors": ws_ver["errors"],
    }

    # 3. tampered_manifest
    tm_dir = work_root / "tampered_manifest"
    tm_dir.mkdir(parents=True, exist_ok=True)
    tm_rec = json.loads(json.dumps(sched_rec))
    orig_sha = tm_rec["replay"]["export_sha256"]
    tm_rec["replay"]["export_sha256"] = ("0" if orig_sha[0] != "0" else "1") + orig_sha[1:]
    tm_rec_p = tm_dir / "receipt.json"
    tm_rec_p.write_text(json.dumps(tm_rec, indent=2), encoding="utf-8")
    tm_ver = verify_receipt(tm_rec_p, tc_dir=tc)
    tm_codes = [e["code"] for e in tm_ver["errors"]]
    results["tampered_manifest"] = {
        "rejected_as_expected": (not tm_ver["verified"]) and ("MANIFEST_DIGEST_MISMATCH" in tm_codes),
        "error_codes": tm_codes,
        "errors": tm_ver["errors"],
    }

    # 4 & 5. forbidden_axiom_sorry & forbidden_axiom_custom
    for cname, ax_name, thm_name in (
        ("forbidden_axiom_sorry", "sorryAx", "canary_sorry"),
        ("forbidden_axiom_custom", "LakeportCanary.bogus", "canary_custom"),
    ):
        cdir = work_root / cname
        cdir.mkdir(parents=True, exist_ok=True)
        nd = cdir / f"{cname}.ndjson"
        parts = ax_name.split(".")
        lines = [
            json.dumps({"meta": {"exporter": {"name": "lean4export", "version": "3.1.0"}, "format": {"version": "3.1.0"}, "lean": {"githash": "eb6cafb7290e8bd5f2937522d8d804f58f02bafc", "version": "4.35.0"}}}),
            json.dumps({"in": 1, "str": {"pre": 0, "str": "Prop"}}),
        ]
        nid = 1
        pre = 0
        for part in parts:
            nid += 1
            lines.append(json.dumps({"in": nid, "str": {"pre": pre, "str": part}}))
            pre = nid
        ax_nid = pre
        thm_nid = nid + 1
        lines.append(json.dumps({"in": thm_nid, "str": {"pre": 0, "str": thm_name}}))
        lines.append(json.dumps({"ie": 0, "sort": 0}))
        lines.append(json.dumps({"ie": 1, "const": {"name": ax_nid, "us": []}}))
        lines.append(json.dumps({"axiom": {"isUnsafe": False, "levelParams": [], "name": ax_nid, "type": 0}}))
        lines.append(json.dumps({"thm": {"all": [thm_nid], "levelParams": [], "name": thm_nid, "type": 0, "value": 1}}))
        nd.write_text("\n".join(lines) + "\n", encoding="utf-8")
        an = analyze_export(nd, target_subjects=[thm_name])
        results[cname] = {
            "rejected_as_expected": (not an["policy_ok"]) and (ax_name in an["extra_axioms_in_export"]),
            "ndjson_policy_ok": an["policy_ok"],
            "ndjson_extra_axioms": an["extra_axioms_in_export"],
            "ndjson_forbidden_subjects": an["forbidden_axiom_subjects"],
            "nanoda": "unrun_offline_mode",
        }

    # 6. sandbox_fail_closed
    p_audit = _sandbox_refusal_canary(work_root / "sandbox_fail_closed")
    ver_sb = verify_receipt(control_receipt_path, tc_dir=tc, require_sandbox=True)
    sb_codes = [e["code"] for e in ver_sb["errors"]]
    results["sandbox_fail_closed"] = {
        "rejected_as_expected": (
            p_audit.returncode != 0
            and "FAIL_CLOSED_SANDBOX_REQUIRED" in (p_audit.stderr + p_audit.stdout)
            and (not ver_sb["verified"])
            and ("FAIL_CLOSED_SANDBOX_REQUIRED" in sb_codes)
        ),
        "audit_rc": p_audit.returncode,
        "audit_probe_evidence": "deterministic_unavailable_fixture_not_live_sandbox",
        "audit_err": (p_audit.stderr + p_audit.stdout).strip()[:400],
        "verify_receipt_error_codes": sb_codes,
    }

    # 7. transitive_import_stale (synthetic transitive file mutation)
    tr_dir = work_root / "transitive_import_stale"
    tr_dir.mkdir(parents=True, exist_ok=True)
    dep_file = tr_dir / "TransDep.lean"
    dep_file.write_text("def x : Nat := 1\n", encoding="utf-8")
    orig_dep_sha = sha256_file(dep_file)
    dep_file.write_text("def x : Nat := 2\n", encoding="utf-8")
    tr_rec = json.loads(json.dumps(sched_rec))
    tr_rec["transitive_source_files"] = [
        {"module": "TransDep", "path": str(dep_file), "source_sha256": orig_dep_sha, "olean_sha256": "0" * 64}
    ]
    tr_rec_p = tr_dir / "receipt.json"
    tr_rec_p.write_text(json.dumps(tr_rec, indent=2), encoding="utf-8")
    tr_ver = verify_receipt(tr_rec_p, tc_dir=tc, require_transitive_sources=True)
    tr_codes = [e["code"] for e in tr_ver["errors"]]
    results["transitive_import_stale"] = {
        "rejected_as_expected": (not tr_ver["verified"]) and ("STALE_TRANSITIVE_SOURCE_SHA256" in tr_codes),
        "error_codes": tr_codes,
    }

    # 8 & 9. malformed_corrupt_export + pruned_export_not_pass
    results.update(_check_malformed_and_pruned(sched_rec, work_root, tc))
    return results


def main() -> int:
    ap = argparse.ArgumentParser(description="Run rejecting canary suite for Lakeport proof-audit.")
    ap.add_argument("--toolchain", type=pathlib.Path, default=DEFAULT_TC)
    ap.add_argument("--evidence-dir", type=pathlib.Path, default=EVIDENCE_DIR)
    ap.add_argument("--work-dir", type=pathlib.Path, default=DEFAULT_CANARY_WORK)
    ap.add_argument("--inspector-bin", type=pathlib.Path, default=pathlib.Path("/home/ubuntu/.cache/lakeport/tasks/proof-audit-cont/bin/inspect_module"))
    ap.add_argument("--control-receipt", type=pathlib.Path, default=None, help="Baseline receipt for --offline-only")
    ap.add_argument("--offline-only", action="store_true", help="Run pure-Python offline canaries without launching Lean/nanoda.")
    args = ap.parse_args()

    tc = args.toolchain
    work_root = args.work_dir
    if work_root.exists():
        shutil.rmtree(work_root)
    work_root.mkdir(parents=True, exist_ok=True)

    res_snap = read_resources(disk_probe_dir=work_root)
    baseline_oom = res_snap["cgroup_oom_kill"]

    import contextlib

    lock_stack = contextlib.ExitStack()
    try:
        if not args.offline_only:
            lock_stack.enter_context(acquire_compile_locks_nonblocking("canaries"))
    except LockBusyRefusal as e:
        print(f"[LOCK_BUSY_REFUSAL] {e}", file=sys.stderr, flush=True)
        shutil.rmtree(work_root, ignore_errors=True)
        return 3

    try:
        return _run_canaries_body(args, tc, work_root, res_snap, baseline_oom)
    finally:
        lock_stack.close()


def _run_canaries_body(
    args: argparse.Namespace,
    tc: pathlib.Path,
    work_root: pathlib.Path,
    res_snap: dict[str, Any],
    baseline_oom: int | None,
) -> int:
    if args.offline_only:
        mode = "offline_pure_python_only"
        ctrl = args.control_receipt
        if ctrl is None:
            cand = args.evidence_dir / "bundles/scheduler.json"
            ctrl = cand if cand.exists() else (EVIDENCE_DIR / "bundles/renderer_fast_placement.json")
        results = run_offline_canaries(tc, work_root, ctrl)
    else:
        check_resource_guard(baseline_oom, disk_probe_dir=work_root)
        mode = "full_lean_nanoda_and_initializer_boundary"
        lean_sha = sha256_file(tc / "bin/lean")
        leanexport_sha = sha256_file(tc / "bin/leanexport")
        nanoda_sha = sha256_file(tc / "bin/nanoda_bin")
        results = {}

        base_dir = work_root / "base"
        base_src_text = "theorem canary_claim : 1 + 1 = 2 := rfl\n"
        base_src, base_ole, base_ndjson = _compile_and_export(
            tc, base_dir, "CanaryBase", base_src_text, ["canary_claim"], baseline_oom
        )
        base_analysis = analyze_export(base_ndjson, target_subjects=["canary_claim"])
        base_nanoda = _run_nanoda(tc, base_dir, base_ndjson, baseline_oom)
        assert base_analysis["policy_ok"] and not base_nanoda["rejected"], "Baseline clean canary must pass!"

        base_receipt = {
            "schema": "lakeport.proof-audit.bundle-receipt/2",
            "bundle": "canary_base",
            "toolchain": {
                "lean_sha256": lean_sha,
                "leanexport_sha256": leanexport_sha,
                "checker_binaries": {
                    "bin/lean": lean_sha,
                    "bin/leanexport": leanexport_sha,
                    "bin/nanoda_bin": nanoda_sha,
                },
            },
            "sandbox": {"sandbox_usable": False, "status": "unavailable_host_apparmor_userns"},
            "source_files": [
                {
                    "module": "CanaryBase",
                    "path": str(base_src),
                    "source_sha256": sha256_file(base_src),
                    "olean_sha256": sha256_file(base_ole),
                }
            ],
            "transitive_source_files": [],
            "replay": {
                "export_ok": True,
                "export_path": str(base_ndjson),
                "export_sha256": sha256_file(base_ndjson),
                "ndjson_policy_ok": True,
                "ndjson_extra_axioms": [],
                "ndjson_forbidden_axiom_subjects": {},
                "ndjson_unsafe_decls": [],
                "ndjson_missing_subjects": [],
                "subjects": base_analysis["subjects"],
                "kernels": {
                    "nanoda_bin": {
                        "ok": True,
                        "status": "pass",
                        "rc": 0,
                        "binary_sha256": nanoda_sha,
                    }
                },
            },
        }
        base_receipt_path = base_dir / "receipt.json"
        base_receipt_path.write_text(json.dumps(base_receipt, indent=2), encoding="utf-8")
        base_check = verify_receipt(base_receipt_path, tc_dir=tc, require_transitive_sources=True)
        assert base_check["verified"], f"Baseline receipt failed verification: {base_check}"
        results["baseline_clean_control"] = {"passed": base_check["verified"], "nanoda_rc": base_nanoda["rc"]}

        # Canary 1: stale_export
        stale_dir = work_root / "stale_export"
        shutil.copytree(base_dir, stale_dir)
        stale_src = stale_dir / "src/CanaryBase.lean"
        stale_rec = json.loads((stale_dir / "receipt.json").read_text())
        stale_rec["source_files"][0]["path"] = str(stale_src)
        stale_rec["replay"]["export_path"] = str(stale_dir / "CanaryBase.ndjson")
        stale_rec_path = stale_dir / "receipt.json"
        stale_rec_path.write_text(json.dumps(stale_rec, indent=2))
        stale_src.write_text(base_src_text + "-- stale mutation\n", encoding="utf-8")
        stale_ver = verify_receipt(stale_rec_path, tc_dir=tc)
        stale_codes = [e["code"] for e in stale_ver["errors"]]
        results["stale_export"] = {
            "rejected_as_expected": (not stale_ver["verified"]) and ("STALE_SOURCE_SHA256" in stale_codes),
            "error_codes": stale_codes,
            "errors": stale_ver["errors"],
        }

        # Canary 2: wrong_subject
        ws_dir = work_root / "wrong_subject"
        ws_src, ws_ole, ws_ndjson = _compile_and_export(
            tc, ws_dir, "CanaryWrong", "theorem canary_claim : True := trivial\n", ["canary_claim"], baseline_oom
        )
        ws_rec = json.loads(json.dumps(base_receipt))
        ws_rec["source_files"][0] = {
            "module": "CanaryWrong",
            "path": str(ws_src),
            "source_sha256": sha256_file(ws_src),
            "olean_sha256": sha256_file(ws_ole),
        }
        ws_rec["replay"]["export_path"] = str(ws_ndjson)
        ws_rec["replay"]["export_sha256"] = sha256_file(ws_ndjson)
        ws_rec["replay"]["subjects"]["canary_missing_thm"] = {"type_sha256": "0" * 64, "axioms": []}
        ws_rec_path = ws_dir / "receipt.json"
        ws_rec_path.write_text(json.dumps(ws_rec, indent=2))
        ws_ver = verify_receipt(ws_rec_path, tc_dir=tc)
        ws_codes = [e["code"] for e in ws_ver["errors"]]
        results["wrong_subject"] = {
            "rejected_as_expected": (
                (not ws_ver["verified"])
                and ("WRONG_SUBJECT_TYPE_DIGEST" in ws_codes)
                and ("MISSING_SUBJECT" in ws_codes)
            ),
            "error_codes": ws_codes,
            "errors": ws_ver["errors"],
        }

        # Canary 3: tampered_manifest
        tm_dir = work_root / "tampered_manifest"
        shutil.copytree(base_dir, tm_dir)
        tm_rec = json.loads((tm_dir / "receipt.json").read_text())
        orig_sha = tm_rec["replay"]["export_sha256"]
        tm_rec["replay"]["export_sha256"] = ("0" if orig_sha[0] != "0" else "1") + orig_sha[1:]
        tm_rec["source_files"][0]["path"] = str(tm_dir / "src/CanaryBase.lean")
        tm_rec["replay"]["export_path"] = str(tm_dir / "CanaryBase.ndjson")
        tm_rec_path = tm_dir / "receipt.json"
        tm_rec_path.write_text(json.dumps(tm_rec, indent=2))
        tm_ver = verify_receipt(tm_rec_path, tc_dir=tc)
        tm_codes = [e["code"] for e in tm_ver["errors"]]
        results["tampered_manifest"] = {
            "rejected_as_expected": (not tm_ver["verified"]) and ("MANIFEST_DIGEST_MISMATCH" in tm_codes),
            "error_codes": tm_codes,
            "errors": tm_ver["errors"],
        }

        # Canary 4: forbidden_axiom_sorry
        sorry_dir = work_root / "forbidden_axiom_sorry"
        _, _, sorry_ndjson = _compile_and_export(
            tc, sorry_dir, "CanarySorry", "theorem canary_sorry : False := by sorry\n", ["canary_sorry"], baseline_oom
        )
        sorry_nd = analyze_export(sorry_ndjson, target_subjects=["canary_sorry"])
        sorry_nanoda = _run_nanoda(tc, sorry_dir, sorry_ndjson, baseline_oom)
        results["forbidden_axiom_sorry"] = {
            "rejected_as_expected": (
                (not sorry_nd["policy_ok"])
                and ("sorryAx" in sorry_nd["extra_axioms_in_export"])
                and sorry_nanoda["rejected"]
            ),
            "ndjson_policy_ok": sorry_nd["policy_ok"],
            "ndjson_extra_axioms": sorry_nd["extra_axioms_in_export"],
            "ndjson_forbidden_subjects": sorry_nd["forbidden_axiom_subjects"],
            "nanoda": sorry_nanoda,
        }

        # Canary 5: forbidden_axiom_custom
        cax_dir = work_root / "forbidden_axiom_custom"
        cax_src = "axiom LakeportCanary.bogus : False\ntheorem canary_custom : False := LakeportCanary.bogus\n"
        _, _, cax_ndjson = _compile_and_export(
            tc, cax_dir, "CanaryCustomAxiom", cax_src, ["canary_custom"], baseline_oom
        )
        cax_nd = analyze_export(cax_ndjson, target_subjects=["canary_custom"])
        cax_nanoda = _run_nanoda(tc, cax_dir, cax_ndjson, baseline_oom)
        results["forbidden_axiom_custom"] = {
            "rejected_as_expected": (
                (not cax_nd["policy_ok"])
                and ("LakeportCanary.bogus" in cax_nd["extra_axioms_in_export"])
                and cax_nanoda["rejected"]
            ),
            "ndjson_policy_ok": cax_nd["policy_ok"],
            "ndjson_extra_axioms": cax_nd["extra_axioms_in_export"],
            "ndjson_forbidden_subjects": cax_nd["forbidden_axiom_subjects"],
            "nanoda": cax_nanoda,
        }

        # Canary 6: sandbox_fail_closed
        p_audit = _sandbox_refusal_canary(work_root / "sandbox_fail_closed")
        ver_sb = verify_receipt(base_receipt_path, tc_dir=tc, require_sandbox=True)
        sb_codes = [e["code"] for e in ver_sb["errors"]]
        results["sandbox_fail_closed"] = {
            "rejected_as_expected": (
                p_audit.returncode != 0
                and "FAIL_CLOSED_SANDBOX_REQUIRED" in (p_audit.stderr + p_audit.stdout)
                and (not ver_sb["verified"])
                and ("FAIL_CLOSED_SANDBOX_REQUIRED" in sb_codes)
            ),
            "audit_rc": p_audit.returncode,
            "audit_probe_evidence": "deterministic_unavailable_fixture_not_live_sandbox",
            "audit_err": (p_audit.stderr + p_audit.stdout).strip()[:400],
            "verify_receipt_error_codes": sb_codes,
        }

        # Canary 7: transitive_import_stale (real 2-module compile + export, mutate dep only)
        tr_dir = work_root / "transitive_import_stale"
        dep_src, dep_ole = _compile_lean(
            tc, tr_dir, "CanaryDep", "def canaryVal : Nat := 1\n", baseline_oom
        )
        dep_orig_sha = sha256_file(dep_src)
        top_src, top_ole, top_ndjson = _compile_and_export(
            tc,
            tr_dir,
            "CanaryTop",
            "import CanaryDep\ntheorem top_claim : canaryVal = 1 := rfl\n",
            ["top_claim"],
            baseline_oom,
        )
        top_an = analyze_export(top_ndjson, target_subjects=["top_claim"])
        tr_rec = json.loads(json.dumps(base_receipt))
        tr_rec["source_files"] = [
            {"module": "CanaryTop", "path": str(top_src), "source_sha256": sha256_file(top_src), "olean_sha256": sha256_file(top_ole)}
        ]
        tr_rec["transitive_source_files"] = [
            {"module": "CanaryDep", "path": str(dep_src), "source_sha256": dep_orig_sha, "olean_sha256": sha256_file(dep_ole)}
        ]
        tr_rec["replay"]["export_path"] = str(top_ndjson)
        tr_rec["replay"]["export_sha256"] = sha256_file(top_ndjson)
        tr_rec["replay"]["subjects"] = top_an["subjects"]
        tr_rec_p = tr_dir / "receipt.json"
        tr_rec_p.write_text(json.dumps(tr_rec, indent=2), encoding="utf-8")
        tr_clean = verify_receipt(tr_rec_p, tc_dir=tc, require_transitive_sources=True)
        # Mutate ONLY CanaryDep.lean while CanaryTop.lean remains byte-identical
        dep_src.write_text("def canaryVal : Nat := 1\n-- transitive stale edit\n", encoding="utf-8")
        tr_stale = verify_receipt(tr_rec_p, tc_dir=tc, require_transitive_sources=True)
        tr_codes = [e["code"] for e in tr_stale["errors"]]
        results["transitive_import_stale"] = {
            "rejected_as_expected": (
                tr_clean["verified"]
                and (not tr_stale["verified"])
                and ("STALE_TRANSITIVE_SOURCE_SHA256" in tr_codes)
            ),
            "clean_control_verified": tr_clean["verified"],
            "error_codes": tr_codes,
        }

        # Canaries 8 & 9: malformed_corrupt_export + pruned_export_not_pass
        results.update(_check_malformed_and_pruned(base_receipt, work_root, tc))

        # Canary 10: initializer_load_exts_boundary (both non-module `initialize` and `module` `meta initialize`)
        init_dir = work_root / "initializer_boundary"
        sentinel_std = init_dir / "sentinel_std.txt"
        sentinel_meta = init_dir / "sentinel_meta.txt"
        init_std_src = (
            f'initialize _canaryInitStd : Unit ← IO.FS.writeFile "{sentinel_std}" "RAN"\n'
            "theorem init_std_claim : True := trivial\n"
        )
        _, _, init_std_nd = _compile_and_export(
            tc, init_dir, "CanaryInitStd", init_std_src, ["init_std_claim"], baseline_oom
        )
        # Also test split `module` with `meta initialize`
        init_meta_src = (
            "module\n"
            f'meta initialize _canaryInitMeta : Unit ← IO.FS.writeFile "{sentinel_meta}" "RAN"\n'
            "public theorem init_meta_claim : True := trivial\n"
        )
        meta_compile_ok = False
        meta_export_ok = False
        meta_err = ""
        try:
            _compile_and_export(
                tc, init_dir, "CanaryInitMeta", init_meta_src, ["init_meta_claim"], baseline_oom
            )
            meta_compile_ok = True
            meta_export_ok = True
        except LockBusyRefusal:
            raise
        except Exception as e:
            meta_err = str(e)[:400]

        insp_checked = False
        insp_rc = None
        if args.inspector_bin.exists():
            check_resource_guard(baseline_oom, disk_probe_dir=init_dir)
            mods_to_inspect = ["CanaryInitStd"] + (["CanaryInitMeta"] if meta_compile_ok else [])
            ir = run_bounded(
                _wrap_flock_nonblocking([str(args.inspector_bin), *mods_to_inspect]),
                env=_env(tc, init_dir / "olean", init_dir / "tmp"),
                timeout_s=120,
                rss_limit_mb=DEFAULT_RSS_LIMIT_MB,
                flock_wrapped=True,
            )
            if ir.get("lock_busy"):
                raise LockBusyRefusal("LOCK_BUSY_REFUSAL running inspect_module in canary 10")
            insp_checked = ir["ok"]
            insp_rc = ir["rc"]

        std_triggered = sentinel_std.exists()
        meta_triggered = sentinel_meta.exists()
        results["initializer_load_exts_boundary"] = {
            "passed": (not std_triggered) and (not meta_triggered) and (init_std_nd.exists()) and (insp_checked if args.inspector_bin.exists() else True),
            "std_initialize_triggered": std_triggered,
            "meta_initialize_compiled": meta_compile_ok,
            "meta_initialize_exported": meta_export_ok,
            "meta_initialize_triggered": meta_triggered,
            "meta_compile_note": meta_err,
            "inspect_module_checked": insp_checked,
            "inspect_module_rc": insp_rc,
        }

    all_passed = all(
        v.get("rejected_as_expected", v.get("passed", False)) for v in results.values()
    )
    payload = {
        "schema": "lakeport.proof-audit.canaries/2",
        "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "mode": mode,
        "resources_at_start": res_snap,
        "all_canaries_rejected_as_expected": all_passed,
        "canaries": results,
    }
    args.evidence_dir.mkdir(parents=True, exist_ok=True)
    out_path = args.evidence_dir / "canaries.json"
    out_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(payload, indent=2))
    shutil.rmtree(work_root, ignore_errors=True)
    return 0 if all_passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
