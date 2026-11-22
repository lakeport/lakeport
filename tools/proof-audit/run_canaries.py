#!/usr/bin/env python3
"""Rejecting canary suite for the Lakeport proof-audit & multi-kernel replay pipeline.

Proves genuine rejection (zero silent downgrade, zero sandbox bypass pretending stronger trust):
1. `stale_export`            — source modified after export -> `verify_receipt.py` rejects (`STALE_SOURCE_SHA256`)
2. `wrong_subject`           — mutated theorem statement with same name AND missing subject -> rejects (`WRONG_SUBJECT_TYPE_DIGEST`, `MISSING_SUBJECT`)
3. `tampered_manifest`       — modified `export_sha256` in receipt -> rejects (`MANIFEST_DIGEST_MISMATCH`)
4. `forbidden_axiom_sorry`   — theorem proved with `sorry` -> rejected by BOTH `ndjson_axioms.py` (`sorryAx`) AND `nanoda_bin` (`unpermitted_axiom_hard_error: true`)
5. `forbidden_axiom_custom`  — theorem proved with custom `axiom` -> rejected by BOTH `ndjson_axioms.py` AND `nanoda_bin`
6. `sandbox_fail_closed`     — `--require-sandbox` on host where AppArmor blocks `bwrap` userns -> BOTH `audit.py` and `verify_receipt.py` fail closed (`FAIL_CLOSED_SANDBOX_REQUIRED`)

Respects the strict fail-closed raw 16 GiB host+cgroup resource guard before launching any Lean/checker process.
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

from audit import check_resource_guard, read_resources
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
CANARY_WORK = pathlib.Path("/home/ubuntu/.cache/lakeport/tasks/proof-audit/canaries")
LOCK_PURE = pathlib.Path("/home/ubuntu/.cache/lakeport/locks/pure-compile.lock")
LOCK_LEAN = pathlib.Path("/home/ubuntu/.cache/lakeport/locks/lean-build.lock")


def _env(tc: pathlib.Path, olean_dir: pathlib.Path, tmp_dir: pathlib.Path) -> dict[str, str]:
    e = os.environ.copy()
    e["PATH"] = f"{tc / 'bin'}:{e.get('PATH', '')}"
    e["LEAN_PATH"] = f"{olean_dir}:{tc / 'lib' / 'lean'}"
    e["TMPDIR"] = str(tmp_dir)
    return e


def _compile_and_export(
    tc: pathlib.Path,
    work_dir: pathlib.Path,
    mod_name: str,
    src_text: str,
    target_decls: list[str],
    baseline_oom: int | None,
) -> tuple[pathlib.Path, pathlib.Path, pathlib.Path]:
    check_resource_guard(baseline_oom)
    src_dir = work_dir / "src"
    olean_dir = work_dir / "olean"
    tmp_dir = work_dir / "tmp"
    for d in (src_dir, olean_dir, tmp_dir):
        d.mkdir(parents=True, exist_ok=True)
    src_path = src_dir / f"{mod_name}.lean"
    ole_path = olean_dir / f"{mod_name}.olean"
    ndjson_path = work_dir / f"{mod_name}.ndjson"
    src_path.write_text(src_text, encoding="utf-8")
    env = _env(tc, olean_dir, tmp_dir)

    p = subprocess.run(
        [
            "/usr/bin/flock",
            str(LOCK_PURE),
            "/usr/bin/flock",
            str(LOCK_LEAN),
            str(tc / "bin/lean"),
            "-j1",
            f"--root={src_dir}",
            "-o",
            str(ole_path),
            str(src_path),
        ],
        env=env,
        capture_output=True,
        text=True,
        stdin=subprocess.DEVNULL,
        timeout=120,
    )
    if p.returncode != 0:
        raise RuntimeError(f"Canary compile failed for {mod_name}: {p.stderr}\n{p.stdout}")

    check_resource_guard(baseline_oom)
    with ndjson_path.open("wb") as out_f:
        p2 = subprocess.run(
            [str(tc / "bin/leanexport"), mod_name, "--", *target_decls],
            env=env,
            stdout=out_f,
            stderr=subprocess.PIPE,
            stdin=subprocess.DEVNULL,
            timeout=120,
        )
    if p2.returncode != 0:
        raise RuntimeError(f"Canary export failed for {mod_name}: {p2.stderr.decode('utf-8', 'replace')}")
    return src_path, ole_path, ndjson_path


def _run_nanoda(
    tc: pathlib.Path, work_dir: pathlib.Path, ndjson_path: pathlib.Path, baseline_oom: int | None
) -> dict[str, Any]:
    check_resource_guard(baseline_oom)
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
    p = subprocess.run(
        [str(tc / "bin/nanoda_bin"), str(cfg)],
        capture_output=True,
        text=True,
        stdin=subprocess.DEVNULL,
        timeout=120,
    )
    return {
        "rc": p.returncode,
        "rejected": p.returncode != 0,
        "stdout": p.stdout.strip()[:400],
        "stderr": p.stderr.strip()[:400],
    }


def run_offline_canaries(tc: pathlib.Path) -> dict[str, Any]:
    """Pure-Python offline canary suite (zero Lean/checker processes launched) using existing
    kept `scheduler.json` receipt + synthetic NDJSON axiom exports."""
    sched_rec_path = EVIDENCE_DIR / "bundles/scheduler.json"
    sched_rec = json.loads(sched_rec_path.read_text(encoding="utf-8"))
    results: dict[str, Any] = {}

    base_check = verify_receipt(sched_rec_path, tc_dir=tc)
    results["baseline_clean_control"] = {"passed": base_check["verified"], "receipt": str(sched_rec_path)}

    # 1. stale_export: copy LeanScheduler.lean, mutate 1 line, verify against original receipt sha256
    stale_dir = CANARY_WORK / "stale_export"
    stale_dir.mkdir(parents=True, exist_ok=True)
    orig_src = REPO_ROOT / sched_rec["source_files"][0]["path"]
    stale_src = stale_dir / "LeanScheduler.lean"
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

    # 2. wrong_subject: mutate expected type_sha256 of a real subject + add missing subject
    ws_dir = CANARY_WORK / "wrong_subject"
    ws_dir.mkdir(parents=True, exist_ok=True)
    ws_rec = json.loads(json.dumps(sched_rec))
    first_subj = next(iter(ws_rec["replay"]["subjects"].keys()))
    ws_rec["replay"]["subjects"][first_subj]["type_sha256"] = "f" * 64
    ws_rec["replay"]["subjects"]["LakeportCli.Build.LeanScheduler.nonexistent_subject"] = {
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

    # 3. tampered_manifest: flip 1 hex char in export_sha256
    tm_dir = CANARY_WORK / "tampered_manifest"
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

    # 4 & 5. forbidden_axiom_sorry & forbidden_axiom_custom (synthetic lean4export 3.1.0 NDJSON analyzed by ndjson_axioms.py)
    for cname, ax_name, thm_name in (
        ("forbidden_axiom_sorry", "sorryAx", "canary_sorry"),
        ("forbidden_axiom_custom", "LakeportCanary.bogus", "canary_custom"),
    ):
        cdir = CANARY_WORK / cname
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
            "nanoda": "unrun_offline_mode_due_to_resource_guard",
        }

    # 6. sandbox_fail_closed
    p_audit = subprocess.run(
        [sys.executable, str(AUDIT_DIR / "audit.py"), "--require-sandbox"],
        cwd=str(REPO_ROOT),
        capture_output=True,
        text=True,
        stdin=subprocess.DEVNULL,
        timeout=30,
    )
    ver_sb = verify_receipt(sched_rec_path, tc_dir=tc, require_sandbox=True)
    sb_codes = [e["code"] for e in ver_sb["errors"]]
    results["sandbox_fail_closed"] = {
        "rejected_as_expected": (
            p_audit.returncode != 0
            and "FAIL_CLOSED_SANDBOX_REQUIRED" in (p_audit.stderr + p_audit.stdout)
            and (not ver_sb["verified"])
            and ("FAIL_CLOSED_SANDBOX_REQUIRED" in sb_codes)
        ),
        "audit_rc": p_audit.returncode,
        "audit_err": (p_audit.stderr + p_audit.stdout).strip()[:400],
        "verify_receipt_error_codes": sb_codes,
    }
    return results


def main() -> int:
    ap = argparse.ArgumentParser(description="Run rejecting canary suite for Lakeport proof-audit.")
    ap.add_argument("--offline-only", action="store_true", help="Run pure-Python offline canaries without launching Lean/nanoda.")
    args = ap.parse_args()

    tc = DEFAULT_TC
    if CANARY_WORK.exists():
        shutil.rmtree(CANARY_WORK)
    CANARY_WORK.mkdir(parents=True, exist_ok=True)

    res_snap = read_resources()
    baseline_oom = res_snap["cgroup_oom_kill"]

    if args.offline_only:
        mode = "offline_pure_python_only"
        results = run_offline_canaries(tc)
    else:
        check_resource_guard(baseline_oom)
        mode = "full_lean_and_nanoda"
        lean_sha = sha256_file(tc / "bin/lean")
        leanexport_sha = sha256_file(tc / "bin/leanexport")
        results = {}

        base_dir = CANARY_WORK / "base"
        base_src_text = "theorem canary_claim : 1 + 1 = 2 := rfl\n"
        base_src, base_ole, base_ndjson = _compile_and_export(
            tc, base_dir, "CanaryBase", base_src_text, ["canary_claim"], baseline_oom
        )
        base_analysis = analyze_export(base_ndjson, target_subjects=["canary_claim"])
        base_nanoda = _run_nanoda(tc, base_dir, base_ndjson, baseline_oom)
        assert base_analysis["policy_ok"] and not base_nanoda["rejected"], "Baseline clean canary must pass!"

        base_receipt = {
            "schema": "lakeport.proof-audit.bundle-receipt/1",
            "bundle": "canary_base",
            "toolchain": {"lean_sha256": lean_sha, "leanexport_sha256": leanexport_sha},
            "sandbox": {"sandbox_usable": False, "status": "unavailable_host_apparmor_userns"},
            "source_files": [
                {
                    "module": "CanaryBase",
                    "path": str(base_src),
                    "source_sha256": sha256_file(base_src),
                    "olean_sha256": sha256_file(base_ole),
                }
            ],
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
                "kernels": {"nanoda_bin": {"ok": True, "rc": 0}},
            },
        }
        base_receipt_path = base_dir / "receipt.json"
        base_receipt_path.write_text(json.dumps(base_receipt, indent=2), encoding="utf-8")
        base_check = verify_receipt(base_receipt_path, tc_dir=tc)
        assert base_check["verified"], f"Baseline receipt failed verification: {base_check}"
        results["baseline_clean_control"] = {"passed": base_check["verified"], "nanoda_rc": base_nanoda["rc"]}

        # Canary 1: stale_export
        stale_dir = CANARY_WORK / "stale_export"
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
        ws_dir = CANARY_WORK / "wrong_subject"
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
        tm_dir = CANARY_WORK / "tampered_manifest"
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
        sorry_dir = CANARY_WORK / "forbidden_axiom_sorry"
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
        cax_dir = CANARY_WORK / "forbidden_axiom_custom"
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
        p_audit = subprocess.run(
            [sys.executable, str(AUDIT_DIR / "audit.py"), "--require-sandbox"],
            cwd=str(REPO_ROOT),
            capture_output=True,
            text=True,
            stdin=subprocess.DEVNULL,
            timeout=30,
        )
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
            "audit_err": (p_audit.stderr + p_audit.stdout).strip()[:400],
            "verify_receipt_error_codes": sb_codes,
        }

    all_passed = all(
        v.get("rejected_as_expected", v.get("passed", False)) for v in results.values()
    )
    payload = {
        "schema": "lakeport.proof-audit.canaries/1",
        "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "mode": mode,
        "resources_at_start": res_snap,
        "all_canaries_rejected_as_expected": all_passed,
        "canaries": results,
    }
    EVIDENCE_DIR.mkdir(parents=True, exist_ok=True)
    out_path = EVIDENCE_DIR / "canaries.json"
    out_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(payload, indent=2))
    shutil.rmtree(CANARY_WORK, ignore_errors=True)
    return 0 if all_passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
