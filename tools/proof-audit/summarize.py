#!/usr/bin/env python3
"""Aggregate per-package receipts, priority bundles, test harnesses, and rejecting canaries
into `tools/proof-audit/evidence/audit-summary.json` with exact SHA-256 receipt index."""
from __future__ import annotations

import datetime
import hashlib
import json
import pathlib
from typing import Any

AUDIT_DIR = pathlib.Path(__file__).resolve().parent
EVIDENCE_DIR = AUDIT_DIR / "evidence"


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    inv = json.loads((EVIDENCE_DIR / "inventory.json").read_text(encoding="utf-8"))
    packages_dir = EVIDENCE_DIR / "packages"
    bundles_dir = EVIDENCE_DIR / "bundles"

    pkg_receipts: dict[str, Any] = {}
    if packages_dir.exists():
        for p in sorted(packages_dir.glob("*.json")):
            if p.name.endswith(".subjects.json"):
                continue
            data = json.loads(p.read_text(encoding="utf-8"))
            pkg_receipts[data["package"]] = {
                "receipt_file": str(p.relative_to(EVIDENCE_DIR.parent.parent)),
                "receipt_sha256": sha256_file(p),
                "data": data,
            }

    bundle_receipts: dict[str, Any] = {}
    if bundles_dir.exists():
        for p in sorted(bundles_dir.glob("*.json")):
            data = json.loads(p.read_text(encoding="utf-8"))
            bundle_receipts[data["bundle"]] = {
                "receipt_file": str(p.relative_to(EVIDENCE_DIR.parent.parent)),
                "receipt_sha256": sha256_file(p),
                "data": data,
            }

    harnesses = []
    h_path = EVIDENCE_DIR / "test-harnesses.json"
    if h_path.exists():
        harnesses = json.loads(h_path.read_text(encoding="utf-8"))

    canaries = None
    c_path = EVIDENCE_DIR / "canaries.json"
    if c_path.exists():
        canaries = json.loads(c_path.read_text(encoding="utf-8"))

    # Per-package coverage & summary table across ALL 30 packages
    pkg_rows: list[dict[str, Any]] = []
    total_lib_targeted = 0
    total_lib_compiled_ok = 0
    total_lib_failed = 0
    total_non_helper_thms_audited = 0
    total_elaborated_thms_audited = 0
    packages_with_6kernel_pass = 0
    packages_with_compile_or_axiom_failures: list[dict[str, Any]] = []
    packages_unrun: list[str] = []
    global_union_axioms: set[str] = set()
    global_extra_axioms: dict[str, Any] = {}

    for inv_pkg in inv["packages"]:
        name = inv_pkg["package"]
        inv_lib = inv_pkg["library_module_count"]
        inv_thm_total = sum(f["theorems_total"] for f in inv_pkg["files"])
        rec_entry = pkg_receipts.get(name)
        if rec_entry is None:
            packages_unrun.append(name)
            pkg_rows.append(
                {
                    "package": name,
                    "in_doc263_historical_28": inv_pkg["in_doc263_historical_28"],
                    "inventory_library_modules": inv_lib,
                    "inventory_static_theorems": inv_thm_total,
                    "status": "unrun",
                }
            )
            continue

        d = rec_entry["data"]
        total_lib_targeted += d["modules_targeted"]
        total_lib_compiled_ok += d["modules_compiled_ok"]
        total_lib_failed += len(d["modules_failed"])
        total_non_helper_thms_audited += d["non_helper_theorems_total"]
        total_elaborated_thms_audited += d["elaborated_theorem_infos_total"]
        global_union_axioms.update(d["union_axioms_kernel_walk"])
        if d["extra_axiom_theorems_kernel_walk"]:
            global_extra_axioms[name] = d["extra_axiom_theorems_kernel_walk"]

        rep = d.get("replay")
        kernel_outcomes = {}
        all_kernels_ok = None
        if rep is not None:
            if rep.get("export_ok"):
                kernel_outcomes = {k: v["ok"] for k, v in (rep.get("kernels") or {}).items()}
                all_kernels_ok = rep.get("all_kernels_ok", False)
                if all_kernels_ok and len(kernel_outcomes) == 6:
                    packages_with_6kernel_pass += 1
            else:
                all_kernels_ok = False

        if not d["kernel_compile_and_axiom_ok"]:
            packages_with_compile_or_axiom_failures.append(
                {
                    "package": name,
                    "modules_failed": [
                        {"module": fm["module"], "path": fm["path"], "error": fm.get("error", "")[:400]}
                        for fm in d["modules_failed"]
                    ],
                    "extra_axiom_theorems": d["extra_axiom_theorems_kernel_walk"],
                    "local_axioms_declared": d["local_axioms_declared"],
                }
            )

        pkg_rows.append(
            {
                "package": name,
                "in_doc263_historical_28": d["in_doc263_historical_28"],
                "inventory_library_modules": inv_lib,
                "inventory_static_theorems": inv_thm_total,
                "modules_targeted": d["modules_targeted"],
                "modules_compiled_ok": d["modules_compiled_ok"],
                "modules_failed_count": len(d["modules_failed"]),
                "elaborated_theorem_infos": d["elaborated_theorem_infos_total"],
                "non_helper_theorems": d["non_helper_theorems_total"],
                "non_helper_public_theorems": d["non_helper_public_theorems"],
                "non_helper_private_theorems": d["non_helper_private_theorems"],
                "union_axioms": d["union_axioms_kernel_walk"],
                "extra_axioms_count": len(d["extra_axiom_theorems_kernel_walk"]),
                "kernel_compile_and_axiom_ok": d["kernel_compile_and_axiom_ok"],
                "replay_export_ok": rep.get("export_ok") if rep else None,
                "replay_export_sha256": rep.get("export_sha256") if rep and rep.get("export_ok") else None,
                "replay_ndjson_policy_ok": rep.get("ndjson_policy_ok") if rep and rep.get("export_ok") else None,
                "replay_kernels": kernel_outcomes,
                "replay_all_kernels_ok": all_kernels_ok,
                "receipt_sha256": rec_entry["receipt_sha256"],
            }
        )

    bundle_summary: dict[str, Any] = {}
    for bname, bentry in bundle_receipts.items():
        bd = bentry["data"]
        rep = bd["replay"]
        bundle_summary[bname] = {
            "receipt_file": bentry["receipt_file"],
            "receipt_sha256": bentry["receipt_sha256"],
            "export_sha256": rep.get("export_sha256"),
            "export_bytes": rep.get("export_bytes"),
            "subjects_count": rep.get("subjects_count"),
            "ndjson_all_axioms": rep.get("ndjson_all_axioms"),
            "ndjson_extra_axioms": rep.get("ndjson_extra_axioms"),
            "ndjson_policy_ok": rep.get("ndjson_policy_ok"),
            "kernels": {
                k: {
                    "ok": v["ok"],
                    "wall_s": v["wall_s"],
                    "peak_rss_mb": v["peak_rss_mb"],
                    "stdout": v["stdout"],
                }
                for k, v in (rep.get("kernels") or {}).items()
            },
            "all_kernels_ok": rep.get("all_kernels_ok"),
        }
        if bname == "renderer_fast_placement":
            bundle_summary[bname]["fast_placement_regression_48_count"] = bd["fast_placement_regression_48_count"]
            bundle_summary[bname]["fast_placement_regression_48_missing"] = bd["fast_placement_regression_48_missing"]

    receipt_hashes: dict[str, str] = {}
    for p in sorted(EVIDENCE_DIR.rglob("*.json")):
        if p.name == "audit-summary.json":
            continue
        receipt_hashes[str(p.relative_to(EVIDENCE_DIR))] = sha256_file(p)

    summary = {
        "schema": "lakeport.proof-audit.summary/1",
        "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "git_head": inv["git_head"],
        "toolchain": {
            "lean_version": inv["toolchain"]["lean_version"],
            "lake_version": inv["toolchain"]["lake_version"],
            "lean_sha256": inv["toolchain"]["binaries"]["bin/lean"]["sha256"],
            "leanexport_sha256": inv["toolchain"]["binaries"]["bin/leanexport"]["sha256"],
            "bwrap": inv["toolchain"]["bwrap"],
        },
        "source_manifest_sha256": inv["source_manifest_sha256"],
        "scope_caveat": "Independent logical kernel replay verifies Lean proof terms and axiom closures only; it does NOT verify C/Wasm runtime conformance, FFI/extern/implemented_by implementations, or cross-platform native/iOS/Android/Web runtime behavior.",
        "totals": {
            "inventory_packages": inv["totals"]["lean_packages_total"],
            "inventory_doc263_28": inv["totals"]["doc263_historical_28_packages"],
            "packages_audited": len(pkg_receipts),
            "packages_unrun": len(packages_unrun),
            "packages_with_6kernel_pass": packages_with_6kernel_pass,
            "packages_with_compile_or_axiom_failures": len(packages_with_compile_or_axiom_failures),
            "modules_targeted": total_lib_targeted,
            "modules_compiled_ok": total_lib_compiled_ok,
            "modules_failed": total_lib_failed,
            "elaborated_theorem_infos_audited": total_elaborated_thms_audited,
            "non_helper_theorems_audited": total_non_helper_thms_audited,
            "global_union_axioms": sorted(global_union_axioms),
            "global_extra_axioms": global_extra_axioms,
        },
        "priority_bundles": bundle_summary,
        "test_harnesses": harnesses,
        "canaries_passed": canaries["all_canaries_rejected_as_expected"] if canaries else None,
        "packages_unrun": packages_unrun,
        "failures": packages_with_compile_or_axiom_failures,
        "packages": pkg_rows,
        "receipt_sha256_index": receipt_hashes,
    }
    out_path = EVIDENCE_DIR / "audit-summary.json"
    out_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {out_path} (sha256={sha256_file(out_path)})")
    print(json.dumps(summary["totals"], indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
