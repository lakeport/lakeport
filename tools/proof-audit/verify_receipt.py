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

from ndjson_axioms import STANDARD_PERMITTED_AXIOMS, analyze_export

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
DEFAULT_TC = pathlib.Path(
    os.environ.get(
        "LAKEPORT_LEAN_TOOLCHAIN",
        "/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux",
    )
)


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
) -> dict[str, Any]:
    errors: list[dict[str, Any]] = []
    receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
    schema = receipt.get("schema", "")

    if require_sandbox:
        sb = receipt.get("sandbox") or {}
        if not sb.get("sandbox_usable", False):
            errors.append(
                {
                    "code": "FAIL_CLOSED_SANDBOX_REQUIRED",
                    "detail": f"Receipt sandbox_usable is {sb.get('sandbox_usable')!r} (status={sb.get('status')!r})",
                }
            )

    # 1. Toolchain checks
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

    # 2. Source binding checks
    source_entries: list[dict[str, Any]] = []
    if schema == "lakeport.proof-audit.bundle-receipt/1":
        source_entries = receipt.get("source_files") or []
    elif schema == "lakeport.proof-audit.package-receipt/1":
        source_entries = receipt.get("modules") or []
    else:
        errors.append({"code": "UNKNOWN_SCHEMA", "detail": schema})

    for entry in source_entries:
        rel_path = entry["path"]
        src_path = pathlib.Path(rel_path)
        if not src_path.is_absolute():
            src_path = repo_root / rel_path
        if not src_path.exists():
            errors.append({"code": "MISSING_SOURCE_FILE", "detail": str(src_path)})
            continue
        actual_sha = sha256_file(src_path)
        if actual_sha != entry["source_sha256"]:
            errors.append(
                {
                    "code": "STALE_SOURCE_SHA256",
                    "detail": f"{rel_path}: receipt={entry['source_sha256']}, disk={actual_sha}",
                }
            )

    # 3. Replay & NDJSON export binding checks
    replay = receipt.get("replay")
    if replay is None:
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
        if not kernels:
            errors.append({"code": "NO_INDEPENDENT_KERNELS", "detail": "empty kernels map"})
        for kname, kres in kernels.items():
            if not kres.get("ok"):
                errors.append({"code": "KERNEL_REJECTED", "detail": f"{kname}: rc={kres.get('rc')}"})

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
                recheck = analyze_export(
                    exp_path,
                    target_subjects=sorted(expected_subjects.keys()),
                    permitted_axioms=STANDARD_PERMITTED_AXIOMS,
                )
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
                    if got["axioms"] != sinfo["axioms"]:
                        errors.append(
                            {
                                "code": "SUBJECT_AXIOMS_MISMATCH",
                                "detail": f"{sname}: expected={sinfo['axioms']}, got={got['axioms']}",
                            }
                        )
        elif require_export_file:
            errors.append(
                {
                    "code": "MISSING_EXPORT_FILE",
                    "detail": str(exp_path),
                }
            )

    return {
        "receipt_path": str(receipt_path),
        "verified": len(errors) == 0,
        "error_count": len(errors),
        "errors": errors,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Offline verifier for Lakeport proof-audit receipts.")
    ap.add_argument("receipt", type=pathlib.Path)
    ap.add_argument("--repo-root", type=pathlib.Path, default=REPO_ROOT)
    ap.add_argument("--toolchain", type=pathlib.Path, default=DEFAULT_TC)
    ap.add_argument("--ndjson", type=pathlib.Path, default=None)
    ap.add_argument("--require-sandbox", action="store_true")
    ap.add_argument("--allow-pruned-export", action="store_true")
    args = ap.parse_args()

    res = verify_receipt(
        receipt_path=args.receipt,
        repo_root=args.repo_root,
        tc_dir=args.toolchain,
        ndjson_override=args.ndjson,
        require_sandbox=args.require_sandbox,
        require_export_file=not args.allow_pruned_export,
    )
    print(json.dumps(res, indent=2))
    return 0 if res["verified"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
