#!/usr/bin/env python3
"""Offline verifier for Lakeport proof-audit receipts and source/export bindings.

Checks:
1. Toolchain binary digests (`bin/lean`, `bin/leanexport`) match receipt.
2. Source `.lean` file SHA-256 digests match receipt (rejects stale exports).
3. Export `.ndjson` SHA-256 digest matches receipt (rejects tampered exports/manifests).
4. Independent NDJSON re-analysis confirms:
   - zero missing subjects,
   - exact alpha-invariant `type_sha256` match for every subject (rejects wrong/weakened statements),
   - zero axioms outside `["propext", "Quot.sound", "Classical.choice"]` (rejects sorryAx / custom axioms),
   - zero unsafe declarations in the export.
5. All independent kernel checks in the receipt passed (`ok == true`).
6. Fail-closed sandbox check when `--require-sandbox` is specified.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import sys
from typing import Any

from ndjson_axioms import MalformedExportError, STANDARD_PERMITTED_AXIOMS, analyze_export

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
DEFAULT_TC = pathlib.Path(
    os.environ.get(
        "LAKEPORT_LEAN_TOOLCHAIN",
        "/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux",
    )
)

KERNEL_TO_TC_REL = {
    "leanchecker": "bin/leanchecker",
    "leanchecker-paranoid": "bin/leanchecker-paranoid",
    "lean4lean": "bin/lean4lean",
    "nanoda_bin": "bin/nanoda_bin",
    "con-leche": "bin/con-leche",
    "con-ron": "bin/con-ron",
}


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_receipt(
    receipt_path: pathlib.Path,
    repo_root: pathlib.Path = REPO_ROOT,
    tc_dir: pathlib.Path = DEFAULT_TC,
    ndjson_override: pathlib.Path | None = None,
    require_sandbox: bool = False,
    require_export_file: bool = True,
    require_transitive_sources: bool = False,
) -> dict[str, Any]:
    errors: list[dict[str, Any]] = []
    warnings: list[dict[str, Any]] = []
    try:
        receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as e:
        return {
            "receipt_path": str(receipt_path),
            "verified": False,
            "source_and_metadata_ok": False,
            "export_reverified": False,
            "export_status": "receipt_unreadable",
            "error_count": 1,
            "errors": [{"code": "CORRUPT_RECEIPT_JSON", "detail": str(e)}],
            "warnings": [],
        }

    schema = receipt.get("schema", "")
    is_v2 = schema.endswith("/2")

    if require_sandbox:
        sb = receipt.get("sandbox") or {}
        if not sb.get("sandbox_usable", False):
            errors.append(
                {
                    "code": "FAIL_CLOSED_SANDBOX_REQUIRED",
                    "detail": f"Receipt sandbox_usable is {sb.get('sandbox_usable')!r} (status={sb.get('status')!r})",
                }
            )

    # 1. Toolchain & checker binary checks
    tc = receipt.get("toolchain") or {}
    for key, rel in (("lean_sha256", "bin/lean"), ("leanexport_sha256", "bin/leanexport")):
        expected = tc.get(key)
        p = tc_dir / rel
        if not expected:
            errors.append({"code": "MISSING_TOOLCHAIN_DIGEST", "detail": key})
        elif not p.exists():
            errors.append({"code": "MISSING_TOOLCHAIN_BINARY", "detail": str(p)})
        else:
            actual = sha256_file(p)
            if actual != expected:
                errors.append(
                    {
                        "code": "TOOLCHAIN_DIGEST_MISMATCH",
                        "detail": f"{rel}: expected={expected}, actual={actual}",
                    }
                )

    checker_bins = tc.get("checker_binaries") or {}
    for rel, expected in sorted(checker_bins.items()):
        p = tc_dir / rel
        if not expected:
            errors.append({"code": "MISSING_CHECKER_DIGEST", "detail": rel})
        elif not p.exists():
            errors.append({"code": "MISSING_TOOLCHAIN_BINARY", "detail": str(p)})
        else:
            actual = sha256_file(p)
            if actual != expected:
                errors.append(
                    {
                        "code": "CHECKER_BINARY_DIGEST_MISMATCH",
                        "detail": f"{rel}: expected={expected}, actual={actual}",
                    }
                )

    # 2. Direct & transitive source binding checks
    source_entries: list[dict[str, Any]] = []
    if schema in ("lakeport.proof-audit.bundle-receipt/1", "lakeport.proof-audit.bundle-receipt/2"):
        source_entries = receipt.get("source_files") or []
    elif schema in ("lakeport.proof-audit.package-receipt/1", "lakeport.proof-audit.package-receipt/2"):
        source_entries = receipt.get("modules") or []
    else:
        errors.append({"code": "UNKNOWN_SCHEMA", "detail": schema})

    def _check_source_list(entries: list[dict[str, Any]], stale_code: str, missing_code: str) -> None:
        for entry in entries:
            rel_path = entry["path"]
            src_path = pathlib.Path(rel_path)
            if not src_path.is_absolute():
                src_path = repo_root / rel_path
            if not src_path.exists():
                errors.append({"code": missing_code, "detail": str(src_path)})
                continue
            actual_sha = sha256_file(src_path)
            if actual_sha != entry["source_sha256"]:
                errors.append(
                    {
                        "code": stale_code,
                        "detail": f"{rel_path}: receipt={entry['source_sha256']}, disk={actual_sha}",
                    }
                )

    _check_source_list(source_entries, "STALE_SOURCE_SHA256", "MISSING_SOURCE_FILE")

    transitive_entries = receipt.get("transitive_source_files")
    if transitive_entries is None:
        if is_v2 or require_transitive_sources:
            errors.append(
                {
                    "code": "MISSING_TRANSITIVE_SOURCE_BINDING",
                    "detail": "receipt lacks transitive_source_files closure",
                }
            )
        else:
            warnings.append(
                {
                    "code": "V1_NO_TRANSITIVE_SOURCE_CLOSURE",
                    "detail": "historical v1 receipt binds direct sources only (no transitive_source_files field)",
                }
            )
    else:
        _check_source_list(
            transitive_entries,
            "STALE_TRANSITIVE_SOURCE_SHA256",
            "MISSING_TRANSITIVE_SOURCE_FILE",
        )

    # 3. Replay & NDJSON export binding checks
    replay = receipt.get("replay")
    export_reverified = False
    export_status = "not_applicable"
    kernels_passed = 0
    kernels_total = 0

    if replay is None:
        if receipt.get("non_helper_theorems_total", 1) != 0:
            errors.append({"code": "MISSING_REPLAY_SECTION", "detail": "receipt has no replay section"})
    else:
        if not replay.get("export_ok"):
            errors.append({"code": "EXPORT_FAILED", "detail": replay.get("export_error", "")})
        if not replay.get("ndjson_policy_ok"):
            errors.append(
                {
                    "code": "FORBIDDEN_AXIOM_OR_POLICY_FAILURE",
                    "detail": {
                        "extra_axioms": replay.get("ndjson_extra_axioms"),
                        "forbidden_subjects": replay.get("ndjson_forbidden_axiom_subjects"),
                        "unsafe_decls": replay.get("ndjson_unsafe_decls"),
                        "missing_subjects": replay.get("ndjson_missing_subjects"),
                    },
                }
            )
        kernels = replay.get("kernels") or {}
        kernels_total = len(kernels)
        if not kernels:
            errors.append({"code": "NO_INDEPENDENT_KERNELS", "detail": "empty kernels map"})
        for kname, kres in kernels.items():
            if kres.get("ok"):
                kernels_passed += 1
            else:
                kstatus = kres.get("status") or ("budget_refused" if kres.get("killed_reason") else "rejected")
                errors.append(
                    {
                        "code": "KERNEL_REJECTED",
                        "detail": f"{kname}: status={kstatus}, rc={kres.get('rc')}, killed={kres.get('killed_reason')}",
                    }
                )
            # Verify per-kernel binary digest when present (and require it for v2)
            kbin_sha = kres.get("binary_sha256")
            rel = KERNEL_TO_TC_REL.get(kname)
            if kbin_sha and rel:
                kp = tc_dir / rel
                if not kp.exists():
                    errors.append({"code": "MISSING_TOOLCHAIN_BINARY", "detail": str(kp)})
                else:
                    actual_ksha = sha256_file(kp)
                    if actual_ksha != kbin_sha:
                        errors.append(
                            {
                                "code": "CHECKER_BINARY_DIGEST_MISMATCH",
                                "detail": f"{kname} ({rel}): receipt={kbin_sha}, disk={actual_ksha}",
                            }
                        )
            elif is_v2:
                errors.append(
                    {
                        "code": "MISSING_CHECKER_DIGEST",
                        "detail": f"v2 kernel result {kname!r} missing binary_sha256",
                    }
                )

        exp_path = ndjson_override or (
            pathlib.Path(replay["export_path"]) if replay.get("export_path") else None
        )
        if exp_path and exp_path.exists():
            actual_exp_sha = sha256_file(exp_path)
            if actual_exp_sha != replay.get("export_sha256"):
                errors.append(
                    {
                        "code": "MANIFEST_DIGEST_MISMATCH",
                        "detail": f"export_sha256 mismatch: receipt={replay.get('export_sha256')}, disk={actual_exp_sha}",
                    }
                )
            # Re-analyze NDJSON directly and compare subject set + type_sha256 + axioms
            expected_subjects: dict[str, Any] | None = replay.get("subjects")
            if expected_subjects is None:
                subj_sidecar = receipt_path.with_suffix(".subjects.json")
                if subj_sidecar.exists():
                    sc = json.loads(subj_sidecar.read_text(encoding="utf-8"))
                    expected_subjects = sc.get("subjects")
            if expected_subjects is not None:
                try:
                    recheck = analyze_export(
                        exp_path,
                        target_subjects=sorted(expected_subjects.keys()),
                        permitted_axioms=STANDARD_PERMITTED_AXIOMS,
                    )
                except MalformedExportError as e:
                    export_status = "malformed"
                    errors.append({"code": e.code, "detail": e.detail})
                    recheck = None
                except (OSError, ValueError, KeyError) as e:
                    export_status = "malformed"
                    errors.append({"code": "MALFORMED_EXPORT", "detail": str(e)})
                    recheck = None

                if recheck is not None:
                    export_reverified = True
                    export_status = "reverified"
                    if recheck["missing_subjects"]:
                        errors.append(
                            {
                                "code": "MISSING_SUBJECT",
                                "detail": recheck["missing_subjects"][:10],
                            }
                        )
                    if recheck["forbidden_axiom_subjects"] or recheck["extra_axioms_in_export"]:
                        errors.append(
                            {
                                "code": "FORBIDDEN_AXIOM",
                                "detail": {
                                    "extra_export_axioms": recheck["extra_axioms_in_export"],
                                    "forbidden_subjects": recheck["forbidden_axiom_subjects"],
                                },
                            }
                        )
                    if recheck["unsafe_decls_in_export"]:
                        errors.append(
                            {
                                "code": "UNSAFE_DECL_IN_EXPORT",
                                "detail": recheck["unsafe_decls_in_export"][:10],
                            }
                        )
                    if recheck.get("dangling_const_refs"):
                        errors.append(
                            {
                                "code": "DANGLING_CONST_REF",
                                "detail": recheck["dangling_const_refs"][:10],
                            }
                        )
                    for sname, sinfo in expected_subjects.items():
                        got = recheck["subjects"].get(sname)
                        if got is None:
                            continue
                        if got["type_sha256"] != sinfo["type_sha256"]:
                            errors.append(
                                {
                                    "code": "WRONG_SUBJECT_TYPE_DIGEST",
                                    "detail": f"{sname}: expected={sinfo['type_sha256']}, got={got['type_sha256']}",
                                }
                            )
                        if "type_alpha_u_sha256" in sinfo and got["type_alpha_u_sha256"] != sinfo["type_alpha_u_sha256"]:
                            errors.append(
                                {
                                    "code": "WRONG_SUBJECT_ALPHA_U_DIGEST",
                                    "detail": f"{sname}: expected={sinfo['type_alpha_u_sha256']}, got={got['type_alpha_u_sha256']}",
                                }
                            )
                        if got["axioms"] != sinfo["axioms"]:
                            errors.append(
                                {
                                    "code": "SUBJECT_AXIOMS_MISMATCH",
                                    "detail": f"{sname}: expected={sinfo['axioms']}, got={got['axioms']}",
                                }
                            )
            else:
                export_status = "missing_subject_manifest"
                errors.append(
                    {
                        "code": "MISSING_SUBJECT_MANIFEST",
                        "detail": "neither inline replay.subjects nor .subjects.json sidecar found",
                    }
                )
        else:
            export_status = "missing_or_pruned"
            if require_export_file:
                errors.append(
                    {
                        "code": "MISSING_EXPORT_FILE",
                        "detail": str(exp_path),
                    }
                )
            else:
                warnings.append(
                    {
                        "code": "PRUNED_EXPORT_NOT_REVERIFIED",
                        "detail": f"export file absent on disk ({exp_path}); cannot claim full verified PASS",
                    }
                )

    source_and_metadata_ok = len(errors) == 0
    # NEVER report verified=True if a replay receipt's export file was missing/pruned!
    full_verified = source_and_metadata_ok and (replay is None or export_reverified)

    return {
        "receipt_path": str(receipt_path),
        "schema": schema,
        "verified": full_verified,
        "source_and_metadata_ok": source_and_metadata_ok,
        "export_reverified": export_reverified,
        "export_status": export_status,
        "kernels_passed": kernels_passed,
        "kernels_total": kernels_total,
        "error_count": len(errors),
        "errors": errors,
        "warnings": warnings,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Offline verifier for Lakeport proof-audit receipts.")
    ap.add_argument("receipt", type=pathlib.Path)
    ap.add_argument("--repo-root", type=pathlib.Path, default=REPO_ROOT)
    ap.add_argument("--toolchain", type=pathlib.Path, default=DEFAULT_TC)
    ap.add_argument("--ndjson", type=pathlib.Path, default=None)
    ap.add_argument("--require-sandbox", action="store_true")
    ap.add_argument("--require-transitive-sources", action="store_true")
    ap.add_argument(
        "--allow-pruned-export",
        action="store_true",
        help="Record missing export as warning instead of error, while still setting verified=false and export_reverified=false (never reports full PASS).",
    )
    args = ap.parse_args()

    res = verify_receipt(
        receipt_path=args.receipt,
        repo_root=args.repo_root,
        tc_dir=args.toolchain,
        ndjson_override=args.ndjson,
        require_sandbox=args.require_sandbox,
        require_export_file=not args.allow_pruned_export,
        require_transitive_sources=args.require_transitive_sources,
    )
    print(json.dumps(res, indent=2))
    return 0 if res["verified"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
