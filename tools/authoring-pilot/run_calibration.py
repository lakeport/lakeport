#!/usr/bin/env python3
"""Deterministic public calibration runner for S5 authoring-pilot tasks (P05/P06/P18/P20).

Executes public calibration oracles against 2 distinct alternative correct implementations
and 5 executable mutants per task (8 alternatives + 20 mutants total), enforces frozen
step/wall-clock budgets, cross-validates against public-preparation.json, and emits a
SHA-256-bound JSON receipt explicitly tagged `scope: "public_calibration_only"` and
`confirmatory_eligible: false`.

This runner NEVER certifies hidden confirmatory runs or evaluator isolation.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import sys
from typing import Any

_SCRIPT_DIR = Path(__file__).resolve().parent
if str(_SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPT_DIR))

import check_preparation as prep_checker  # noqa: E402
from calibration import (  # noqa: E402
    CALIBRATION_SUITES,
    DEFAULT_MAX_STEPS_PER_CANDIDATE,
    DEFAULT_TIMEOUT_SECONDS_PER_CANDIDATE,
    DETERMINISTIC_SEED,
    MUTANT_KINDS,
    TaskCalibrationSuite,
    evaluate_candidate,
    sha256_canonical,
)

RECEIPT_SCHEMA = "lakeport.authoring-pilot-calibration/1"
REMAINING_CONFIRMATORY_GATES: tuple[str, ...] = (
    "Establish external evaluator isolation outside all agent-readable files, git history, and network access",
    "Independently transcribe hidden confirmatory oracles twice and reconcile disagreements outside the public repo",
    "Exclude P05/P06/P18/P20 calibration tasks from the later confirmatory benchmark task set",
    "Freeze matched starters, target browser/OS, toolchain/dependency hashes, model settings, and preregistered run budgets",
    "Execute cold repeated multi-model/agent runs capturing actual compiled UI/effect observations, proof/axiom audits, and total costs including failed attempts",
)


def _sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _collect_source_hashes(pilot_dir: Path) -> dict[str, str]:
    repo_root = pilot_dir.parent.parent
    files = [
        pilot_dir / "check_preparation.py",
        pilot_dir / "run_calibration.py",
        pilot_dir / "calibration" / "__init__.py",
        pilot_dir / "calibration" / "common.py",
        pilot_dir / "calibration" / "p05_search.py",
        pilot_dir / "calibration" / "p06_reservation.py",
        pilot_dir / "calibration" / "p18_adapter.py",
        pilot_dir / "calibration" / "p20_withdrawal.py",
    ]
    hashes: dict[str, str] = {}
    for file_path in files:
        try:
            rel = file_path.relative_to(repo_root).as_posix()
        except ValueError:
            rel = file_path.name
        hashes[rel] = _sha256_file(file_path)
    return hashes


def _validate_suite_against_manifest(
    suite: TaskCalibrationSuite, manifest_task: dict[str, Any]
) -> list[str]:
    errors: list[str] = []
    if suite.inspired_by != manifest_task.get("inspired_by"):
        errors.append(f"{suite.task_id}: inspired_by mismatch with manifest")
    if suite.title != manifest_task.get("title"):
        errors.append(f"{suite.task_id}: title mismatch with manifest")
    manifest_clauses = frozenset(manifest_task.get("intent", {}).keys())
    if suite.valid_clauses != manifest_clauses:
        errors.append(
            f"{suite.task_id}: clauses mismatch (suite={sorted(suite.valid_clauses)} vs manifest={sorted(manifest_clauses)})"
        )
    if len(suite.alternatives) < 2:
        errors.append(f"{suite.task_id}: require at least 2 distinct alternative correct implementations")
    mutant_by_cat = {m.mutant_category: m for m in suite.mutants}
    if len(suite.mutants) != len(MUTANT_KINDS) or set(mutant_by_cat) != set(MUTANT_KINDS):
        errors.append(f"{suite.task_id}: require exactly the 5 declared mutant categories")
    manifest_outlines = manifest_task.get("bad_variant_outlines", {})
    for cat in MUTANT_KINDS:
        mutant = mutant_by_cat.get(cat)
        if mutant is None:
            continue
        if mutant.description != manifest_outlines.get(cat):
            errors.append(
                f"{suite.task_id}/{cat}: mutant description differs from public-preparation.json outline"
            )
    return errors


def _strip_timing_for_deterministic_digest(task_reports: dict[str, Any]) -> dict[str, Any]:
    """Build timing-free canonical verdict structure for deterministic SHA-256 binding."""
    clean: dict[str, Any] = {}
    for tid, report in sorted(task_reports.items()):
        clean[tid] = {
            "task_id": report["task_id"],
            "inspired_by": report["inspired_by"],
            "all_clauses_covered": report["all_clauses_covered"],
            "alternatives_passed": report["alternatives_passed"],
            "alternatives_total": report["alternatives_total"],
            "mutants_killed": report["mutants_killed"],
            "mutants_total": report["mutants_total"],
            "task_passed": report["task_passed"],
            "alternatives": [
                {
                    "candidate_id": r["candidate_id"],
                    "passed": r["passed"],
                    "verdict_ok": r["verdict_ok"],
                    "steps_used": r["steps_used"],
                    "scenarios_run": r["scenarios_run"],
                    "clauses_checked": r["clauses_checked"],
                    "failing_clauses": r["failing_clauses"],
                }
                for r in report["alternatives"]
            ],
            "mutants": [
                {
                    "candidate_id": r["candidate_id"],
                    "mutant_category": r["mutant_category"],
                    "killed": r["killed"],
                    "verdict_ok": r["verdict_ok"],
                    "steps_used": r["steps_used"],
                    "scenarios_run": r["scenarios_run"],
                    "clauses_checked": r["clauses_checked"],
                    "failing_clauses": r["failing_clauses"],
                }
                for r in report["mutants"]
            ],
        }
    return clean


def run_calibration(
    manifest_path: Path | None = None,
    task_ids: list[str] | None = None,
    max_steps: int = DEFAULT_MAX_STEPS_PER_CANDIDATE,
    timeout_seconds: float = DEFAULT_TIMEOUT_SECONDS_PER_CANDIDATE,
) -> dict[str, Any]:
    """Execute public calibration oracles against all alternatives and mutants."""
    manifest_file = manifest_path or (_SCRIPT_DIR / "public-preparation.json")
    raw_manifest = manifest_file.read_bytes()
    manifest_sha256 = hashlib.sha256(raw_manifest).hexdigest()
    manifest = json.loads(raw_manifest, object_pairs_hook=prep_checker.unique_object)
    manifest_errors = prep_checker.validate(manifest)

    manifest_tasks_by_id = {
        t["id"]: t for t in manifest.get("tasks", []) if isinstance(t, dict) and "id" in t
    }
    selected_ids = task_ids or list(CALIBRATION_SUITES.keys())
    alignment_errors: list[str] = list(manifest_errors)

    for tid in selected_ids:
        if tid not in CALIBRATION_SUITES:
            alignment_errors.append(f"unknown calibration task ID: {tid}")
        elif tid not in manifest_tasks_by_id:
            alignment_errors.append(f"task {tid} missing from manifest")
        else:
            alignment_errors.extend(
                _validate_suite_against_manifest(CALIBRATION_SUITES[tid], manifest_tasks_by_id[tid])
            )

    task_reports: dict[str, Any] = {}
    total_alts = 0
    passed_alts = 0
    total_mutants = 0
    killed_mutants = 0
    tasks_passed = 0

    for tid in selected_ids:
        if tid not in CALIBRATION_SUITES:
            continue
        suite = CALIBRATION_SUITES[tid]
        alt_results = [
            evaluate_candidate(suite, alt, max_steps=max_steps, timeout_seconds=timeout_seconds)
            for alt in suite.alternatives
        ]
        mut_results = [
            evaluate_candidate(suite, mut, max_steps=max_steps, timeout_seconds=timeout_seconds)
            for mut in suite.mutants
        ]

        # Verify expected mutant clauses were observed in failing_clauses
        for mut_spec, mut_res in zip(suite.mutants, mut_results):
            expected = set(mut_spec.expected_clauses)
            observed = set(mut_res["failing_clauses"])
            mut_res["expected_clauses"] = sorted(expected)
            mut_res["expected_clauses_hit"] = expected <= observed
            if not mut_res["expected_clauses_hit"]:
                mut_res["verdict_ok"] = False

        alt_pass_count = sum(1 for r in alt_results if r["verdict_ok"] and r["passed"])
        mut_kill_count = sum(1 for r in mut_results if r["verdict_ok"] and r["killed"])
        covered_clauses = sorted(
            {clause for r in alt_results for clause in r["clauses_checked"]}
        )
        all_clauses_covered = set(covered_clauses) == set(suite.valid_clauses)
        task_ok = (
            alt_pass_count == len(alt_results)
            and mut_kill_count == len(mut_results)
            and all_clauses_covered
        )

        total_alts += len(alt_results)
        passed_alts += alt_pass_count
        total_mutants += len(mut_results)
        killed_mutants += mut_kill_count
        if task_ok:
            tasks_passed += 1

        task_reports[tid] = {
            "task_id": suite.task_id,
            "inspired_by": suite.inspired_by,
            "title": suite.title,
            "declared_clauses": sorted(suite.valid_clauses),
            "clauses_covered": covered_clauses,
            "all_clauses_covered": all_clauses_covered,
            "alternatives_total": len(alt_results),
            "alternatives_passed": alt_pass_count,
            "mutants_total": len(mut_results),
            "mutants_killed": mut_kill_count,
            "mutants_survived": len(mut_results) - mut_kill_count,
            "task_passed": task_ok,
            "alternatives": alt_results,
            "mutants": mut_results,
        }

    source_hashes = _collect_source_hashes(_SCRIPT_DIR)
    frozen_budget = {
        "deterministic_seed": DETERMINISTIC_SEED,
        "max_steps_per_candidate": max_steps,
        "timeout_seconds_per_candidate": timeout_seconds,
    }
    all_gates_passed = (
        not alignment_errors
        and tasks_passed == len(selected_ids)
        and passed_alts == total_alts
        and killed_mutants == total_mutants
        and total_alts >= 2 * len(selected_ids)
        and total_mutants == 5 * len(selected_ids)
    )

    deterministic_payload = {
        "schema": RECEIPT_SCHEMA,
        "scope": "public_calibration_only",
        "confirmatory_eligible": False,
        "manifest_sha256": manifest_sha256,
        "calibration_source_sha256": source_hashes,
        "frozen_calibration_budget": frozen_budget,
        "alignment_errors": alignment_errors,
        "verdicts": _strip_timing_for_deterministic_digest(task_reports),
    }
    deterministic_verdict_sha256 = sha256_canonical(deterministic_payload)

    try:
        rel_manifest = manifest_file.resolve().relative_to(_SCRIPT_DIR.parent.parent).as_posix()
    except ValueError:
        rel_manifest = str(manifest_file)

    receipt: dict[str, Any] = {
        "schema": RECEIPT_SCHEMA,
        "scope": "public_calibration_only",
        "confirmatory_eligible": False,
        "protected_run_accepted": False,
        "hidden_oracles": "not_created",
        "isolation": "not_established",
        "manifest_path": rel_manifest,
        "manifest_sha256": manifest_sha256,
        "calibration_source_sha256": source_hashes,
        "frozen_calibration_budget": frozen_budget,
        "alignment_errors": alignment_errors,
        "summary": {
            "tasks_total": len(selected_ids),
            "tasks_passed": tasks_passed,
            "alternatives_total": total_alts,
            "alternatives_passed": passed_alts,
            "mutants_total": total_mutants,
            "mutants_killed": killed_mutants,
            "mutants_survived": total_mutants - killed_mutants,
            "all_calibration_gates_passed": all_gates_passed,
        },
        "tasks": task_reports,
        "remaining_confirmatory_gates": list(REMAINING_CONFIRMATORY_GATES),
        "deterministic_verdict_sha256": deterministic_verdict_sha256,
    }
    receipt["receipt_sha256"] = sha256_canonical(receipt)
    return receipt


def verify_receipt_digest(receipt: dict[str, Any]) -> bool:
    """Recompute and verify receipt_sha256 over the receipt payload."""
    recorded = receipt.get("receipt_sha256")
    if not isinstance(recorded, str):
        return False
    body = {k: v for k, v in receipt.items() if k != "receipt_sha256"}
    return sha256_canonical(body) == recorded


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--manifest",
        type=Path,
        default=_SCRIPT_DIR / "public-preparation.json",
        help="Path to public-preparation.json manifest",
    )
    parser.add_argument(
        "--task",
        action="append",
        dest="tasks",
        choices=sorted(CALIBRATION_SUITES.keys()),
        help="Optional task ID filter (repeatable); defaults to all 4 tasks",
    )
    parser.add_argument(
        "--max-steps",
        type=int,
        default=DEFAULT_MAX_STEPS_PER_CANDIDATE,
        help="Frozen max oracle steps per candidate",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=DEFAULT_TIMEOUT_SECONDS_PER_CANDIDATE,
        help="Frozen wall-clock timeout in seconds per candidate",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=None,
        help="Optional output path to write the SHA-256-bound JSON receipt",
    )
    parser.add_argument(
        "--require-protected-run",
        action="store_true",
        help="Always refuses (exit 2): public calibration cannot certify a protected confirmatory run",
    )
    args = parser.parse_args(argv)

    receipt = run_calibration(
        manifest_path=args.manifest,
        task_ids=args.tasks,
        max_steps=args.max_steps,
        timeout_seconds=args.timeout,
    )
    if args.require_protected_run:
        receipt["protected_run_refusal"] = (
            "protected confirmatory acceptance unavailable: scope is public_calibration_only; "
            "hidden evaluator isolation, independent hidden oracles, and cold repeated agent runs are not established"
        )
        # Rebind receipt_sha256 after appending refusal explanation
        receipt.pop("receipt_sha256", None)
        receipt["receipt_sha256"] = sha256_canonical(receipt)

    serialized = json.dumps(receipt, indent=2, ensure_ascii=False) + "\n"
    if args.out is not None:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(serialized, encoding="utf-8")

    print(serialized, end="")
    if args.require_protected_run:
        return 2
    return 0 if receipt["summary"]["all_calibration_gates_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
