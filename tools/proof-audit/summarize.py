#!/usr/bin/env python3
"""Aggregate per-package receipts, priority bundles, test harnesses, and rejecting canaries
into `<evidence-dir>/audit-summary.json` with exact SHA-256 receipt index.

Supports `--evidence-dir` and optional `--historical-dir`: historical receipts are NEVER renamed
as current; they are explicitly tagged `historical_verified_unchanged` ONLY if every module digest
in the historical receipt matches the current `inventory.json` on disk.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import pathlib
from typing import Any

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
AUDIT_DIR = pathlib.Path(__file__).resolve().parent
EVIDENCE_DIR = AUDIT_DIR / "evidence"


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _infer_coverage_scope(pkg_name: str, data: dict[str, Any], inv_pkg: dict[str, Any]) -> str:
    if data.get("coverage_scope"):
        return data["coverage_scope"]
    if pkg_name == "lakeport-cli":
        return "selected_proof_module_only"
    if inv_pkg["library_module_count"] == 0:
        return "no_library_modules_test_only"
    ex_count = (inv_pkg.get("counts_by_category") or {}).get("example_bound_library", {}).get("files", 0)
    if ex_count > 0:
        return "complete_library_excl_example_bound"
    return "complete_library"


def _historical_receipt_matches_current(
    data: dict[str, Any], inv_pkg: dict[str, Any], current_manifest: dict[str, str]
) -> tuple[bool, list[str]]:
    reasons: list[str] = []
    rec_mods = data.get("modules") or []
    rec_paths = {m["path"]: m["source_sha256"] for m in rec_mods}
    for rel_path, rec_sha in rec_paths.items():
        cur_sha = current_manifest.get(rel_path)
        if cur_sha is None:
            reasons.append(f"missing_on_disk:{rel_path}")
        elif cur_sha != rec_sha:
            reasons.append(f"stale_source:{rel_path}")
    for tentry in data.get("transitive_source_files") or []:
        rel_path = tentry["path"]
        cur_sha = current_manifest.get(rel_path)
        if cur_sha is None:
            reasons.append(f"missing_transitive_on_disk:{rel_path}")
        elif cur_sha != tentry["source_sha256"]:
            reasons.append(f"stale_transitive_source:{rel_path}")
    # Also ensure no new non-example library modules appeared in this package since historical receipt
    if data["package"] != "lakeport-cli":
        expected_paths = {
            f["path"]
            for f in inv_pkg["files"]
            if f["category"] in ("runtime_closure_library", "public_proof_library") and f["module"]
        }
        missing_new = sorted(expected_paths - set(rec_paths.keys()))
        for p in missing_new:
            reasons.append(f"new_module_not_in_historical:{p}")
    return (len(reasons) == 0, reasons)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--evidence-dir", type=pathlib.Path, default=EVIDENCE_DIR)
    ap.add_argument(
        "--historical-dir",
        type=pathlib.Path,
        default=None,
        help="Optional historical evidence dir for verified-unchanged packages (explicitly tagged, never renamed as current)",
    )
    args = ap.parse_args()

    ev_dir = args.evidence_dir.resolve()
    hist_dir = args.historical_dir.resolve() if args.historical_dir else None

    inv = json.loads((ev_dir / "inventory.json").read_text(encoding="utf-8"))
    current_manifest: dict[str, str] = {}
    for p in inv["packages"]:
        for f in p["files"]:
            current_manifest[f["path"]] = f["sha256"]

    packages_dir = ev_dir / "packages"
    bundles_dir = ev_dir / "bundles"

    fresh_pkg_receipts: dict[str, Any] = {}
    if packages_dir.exists():
        for p in sorted(packages_dir.glob("*.json")):
            if p.name.endswith(".subjects.json"):
                continue
            data = json.loads(p.read_text(encoding="utf-8"))
            fresh_pkg_receipts[data["package"]] = {
                "origin": "fresh_current",
                "receipt_file": str(p.relative_to(REPO_ROOT)),
                "receipt_sha256": sha256_file(p),
                "data": data,
            }

    hist_pkg_receipts: dict[str, Any] = {}
    if hist_dir and (hist_dir / "packages").exists():
        for p in sorted((hist_dir / "packages").glob("*.json")):
            if p.name.endswith(".subjects.json"):
                continue
            data = json.loads(p.read_text(encoding="utf-8"))
            hist_pkg_receipts[data["package"]] = {
                "origin": "historical",
                "receipt_file": str(p.relative_to(REPO_ROOT)),
                "receipt_sha256": sha256_file(p),
                "data": data,
            }

    bundle_receipts: dict[str, Any] = {}
    if bundles_dir.exists():
        for p in sorted(bundles_dir.glob("*.json")):
            data = json.loads(p.read_text(encoding="utf-8"))
            bundle_receipts[data["bundle"]] = {
                "receipt_file": str(p.relative_to(REPO_ROOT)),
                "receipt_sha256": sha256_file(p),
                "data": data,
            }

    harnesses = []
    h_path = ev_dir / "test-harnesses.json"
    if h_path.exists():
        harnesses = json.loads(h_path.read_text(encoding="utf-8"))

    canaries = None
    c_path = ev_dir / "canaries.json"
    if c_path.exists():
        canaries = json.loads(c_path.read_text(encoding="utf-8"))

    # Per-package coverage & summary table across ALL 30 packages
    pkg_rows: list[dict[str, Any]] = []
    total_lib_targeted = 0
    total_lib_compiled_ok = 0
    total_lib_failed = 0
    total_non_helper_thms_audited = 0
    total_elaborated_thms_audited = 0
    packages_fresh = 0
    packages_hist_unchanged = 0
    packages_with_6kernel_pass = 0
    packages_with_checker_limits: list[dict[str, Any]] = []
    packages_with_compile_or_axiom_failures: list[dict[str, Any]] = []
    packages_unrun: list[str] = []
    scope_counts: dict[str, int] = {}
    global_union_axioms: set[str] = set()
    global_extra_axioms: dict[str, Any] = {}

    for inv_pkg in inv["packages"]:
        name = inv_pkg["package"]
        inv_lib = inv_pkg["library_module_count"]
        inv_thm_total = sum(f["theorems_total"] for f in inv_pkg["files"])

        rec_entry = fresh_pkg_receipts.get(name)
        origin = "fresh_current"
        if rec_entry is None and name in hist_pkg_receipts:
            cand = hist_pkg_receipts[name]
            matches, reasons = _historical_receipt_matches_current(cand["data"], inv_pkg, current_manifest)
            if matches:
                rec_entry = cand
                origin = "historical_verified_unchanged_549b9516"
            else:
                packages_unrun.append(name)
                pkg_rows.append(
                    {
                        "package": name,
                        "in_doc263_historical_28": inv_pkg["in_doc263_historical_28"],
                        "inventory_library_modules": inv_lib,
                        "inventory_static_theorems": inv_thm_total,
                        "status": "stale_historical_unrun",
                        "historical_mismatch_reasons": reasons[:10],
                    }
                )
                continue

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

        if origin == "fresh_current":
            packages_fresh += 1
        else:
            packages_hist_unchanged += 1

        d = rec_entry["data"]
        cov_scope = _infer_coverage_scope(name, d, inv_pkg)
        scope_counts[cov_scope] = scope_counts.get(cov_scope, 0) + 1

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
        kernel_statuses = {}
        all_kernels_ok = None
        if rep is not None:
            if rep.get("export_ok"):
                for k, v in (rep.get("kernels") or {}).items():
                    kernel_outcomes[k] = v["ok"]
                    st = v.get("status")
                    if not st:
                        if v["ok"]:
                            st = "pass"
                        elif v.get("killed_reason"):
                            st = "budget_refused"
                        elif k == "nanoda_bin" and (v.get("rc") == -6 or "overflowed its stack" in v.get("stderr", "")):
                            st = "checker_limit_stack_overflow"
                        elif k == "lean4lean" and "(kernel) deterministic timeout" in (v.get("stderr", "") + v.get("stdout", "")):
                            st = "checker_limit_deterministic_timeout"
                        else:
                            st = "fail"
                    kernel_statuses[k] = st
                all_kernels_ok = rep.get("all_kernels_ok", False)
                if all_kernels_ok and len(kernel_outcomes) == 6:
                    packages_with_6kernel_pass += 1
                elif any(st.startswith("checker_limit") or st == "budget_refused" for st in kernel_statuses.values()):
                    packages_with_checker_limits.append(
                        {
                            "package": name,
                            "origin": origin,
                            "non_pass_kernels": {k: st for k, st in kernel_statuses.items() if st != "pass"},
                        }
                    )
            else:
                all_kernels_ok = False

        if not d["kernel_compile_and_axiom_ok"]:
            packages_with_compile_or_axiom_failures.append(
                {
                    "package": name,
                    "origin": origin,
                    "modules_failed": [
                        {"module": fm["module"], "path": fm["path"], "status": fm.get("status"), "error": fm.get("error", "")[:400]}
                        for fm in d["modules_failed"]
                    ],
                    "extra_axiom_theorems": d["extra_axiom_theorems_kernel_walk"],
                    "local_axioms_declared": d["local_axioms_declared"],
                }
            )

        pkg_rows.append(
            {
                "package": name,
                "receipt_origin": origin,
                "receipt_file": rec_entry["receipt_file"],
                "coverage_scope": cov_scope,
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
                "user_declared_theorems_kernel": d.get("user_declared_theorems_kernel"),
                "compiler_inj_or_proj_theorems": d.get("compiler_inj_or_proj_theorems"),
                "union_axioms": d["union_axioms_kernel_walk"],
                "extra_axioms_count": len(d["extra_axiom_theorems_kernel_walk"]),
                "kernel_compile_and_axiom_ok": d["kernel_compile_and_axiom_ok"],
                "replay_export_ok": rep.get("export_ok") if rep else None,
                "replay_export_sha256": rep.get("export_sha256") if rep and rep.get("export_ok") else None,
                "replay_ndjson_policy_ok": rep.get("ndjson_policy_ok") if rep and rep.get("export_ok") else None,
                "replay_kernels": kernel_outcomes,
                "replay_kernel_statuses": kernel_statuses,
                "replay_all_kernels_ok": all_kernels_ok,
                "receipt_sha256": rec_entry["receipt_sha256"],
            }
        )

    bundle_summary: dict[str, Any] = {}
    for bname, bentry in bundle_receipts.items():
        bd = bentry["data"]
        rep = bd["replay"]
        bundle_summary[bname] = {
            "schema": bd.get("schema"),
            "git_head": bd.get("git_head"),
            "receipt_file": bentry["receipt_file"],
            "receipt_sha256": bentry["receipt_sha256"],
            "transitive_source_count": len(bd.get("transitive_source_files") or []),
            "export_sha256": rep.get("export_sha256"),
            "export_bytes": rep.get("export_bytes"),
            "subjects_count": rep.get("subjects_count"),
            "ndjson_all_axioms": rep.get("ndjson_all_axioms"),
            "ndjson_extra_axioms": rep.get("ndjson_extra_axioms"),
            "ndjson_policy_ok": rep.get("ndjson_policy_ok"),
            "kernels": {
                k: {
                    "ok": v["ok"],
                    "status": v.get("status", "pass" if v["ok"] else "fail"),
                    "wall_s": v["wall_s"],
                    "peak_rss_mb": v["peak_rss_mb"],
                    "binary_sha256": v.get("binary_sha256"),
                    "stdout": v["stdout"],
                }
                for k, v in (rep.get("kernels") or {}).items()
            },
            "all_kernels_ok": rep.get("all_kernels_ok"),
        }
        if bname == "scheduler":
            bundle_summary[bname]["static_declared_total_count"] = bd.get("static_declared_total_count")
            bundle_summary[bname]["user_declared_public_count"] = bd.get("user_declared_public_count")
            bundle_summary[bname]["user_declared_private_count"] = bd.get("user_declared_private_count")
            bundle_summary[bname]["compiler_inj_or_proj_count"] = bd.get("compiler_inj_or_proj_count")
        if bname == "renderer_fast_placement":
            bundle_summary[bname]["fast_placement_regression_48_count"] = bd["fast_placement_regression_48_count"]
            bundle_summary[bname]["fast_placement_regression_48_missing"] = bd["fast_placement_regression_48_missing"]

    receipt_hashes: dict[str, str] = {}
    for p in sorted(ev_dir.rglob("*.json")):
        if p.name == "audit-summary.json":
            continue
        receipt_hashes[str(p.relative_to(ev_dir))] = sha256_file(p)

    summary = {
        "schema": "lakeport.proof-audit.summary/2",
        "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "git_head": inv["git_head"],
        "historical_dir": str(hist_dir.relative_to(REPO_ROOT)) if hist_dir else None,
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
            "packages_audited_total": packages_fresh + packages_hist_unchanged,
            "packages_fresh_current_head": packages_fresh,
            "packages_historical_verified_unchanged": packages_hist_unchanged,
            "packages_unrun": len(packages_unrun),
            "packages_by_coverage_scope": scope_counts,
            "packages_with_6kernel_pass": packages_with_6kernel_pass,
            "packages_with_checker_limits_or_budget_refusals": len(packages_with_checker_limits),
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
        "checker_limits": packages_with_checker_limits,
        "failures": packages_with_compile_or_axiom_failures,
        "packages": pkg_rows,
        "receipt_sha256_index": receipt_hashes,
    }
    out_path = ev_dir / "audit-summary.json"
    out_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {out_path} (sha256={sha256_file(out_path)})")
    print(json.dumps(summary["totals"], indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
