"""Executable oracle, 20-mutant kill, 8-alternative pass, and budget/timeout tests."""
from __future__ import annotations

import contextlib
import io
import json
from pathlib import Path
import tempfile
import time
import unittest

import check_preparation as prep_checker
import run_calibration as runner
from calibration import (
    CALIBRATION_SUITES,
    MUTANT_KINDS,
    CandidateSpec,
    evaluate_candidate,
)


class CalibrationOracleSuiteTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.manifest_path = Path(__file__).with_name("public-preparation.json")
        cls.manifest = json.loads(cls.manifest_path.read_text(encoding="utf-8"))
        cls.receipt = runner.run_calibration(manifest_path=cls.manifest_path)

    def test_public_preparation_alignment_and_honesty_tags(self) -> None:
        self.assertEqual(prep_checker.validate(self.manifest), [])
        self.assertEqual(self.receipt["schema"], "lakeport.authoring-pilot-calibration/1")
        self.assertEqual(self.receipt["scope"], "public_calibration_only")
        self.assertIs(self.receipt["confirmatory_eligible"], False)
        self.assertIs(self.receipt["protected_run_accepted"], False)
        self.assertEqual(self.receipt["hidden_oracles"], "not_created")
        self.assertEqual(self.receipt["isolation"], "not_established")
        self.assertEqual(self.receipt["alignment_errors"], [])
        self.assertTrue(self.receipt["remaining_confirmatory_gates"])

    def test_full_summary_counts_8_alternatives_and_20_mutants(self) -> None:
        summary = self.receipt["summary"]
        self.assertEqual(summary["tasks_total"], 4)
        self.assertEqual(summary["tasks_passed"], 4)
        self.assertEqual(summary["alternatives_total"], 8)
        self.assertEqual(summary["alternatives_passed"], 8)
        self.assertEqual(summary["mutants_total"], 20)
        self.assertEqual(summary["mutants_killed"], 20)
        self.assertEqual(summary["mutants_survived"], 0)
        self.assertTrue(summary["all_calibration_gates_passed"])

    def test_every_alternative_passes_and_covers_all_clauses(self) -> None:
        for tid, task_report in self.receipt["tasks"].items():
            self.assertTrue(task_report["all_clauses_covered"], f"{tid} missed clauses")
            self.assertEqual(len(task_report["alternatives"]), 2, f"{tid} must have 2 alternatives")
            for alt in task_report["alternatives"]:
                with self.subTest(task=tid, alternative=alt["candidate_id"]):
                    self.assertTrue(alt["passed"], f"alternative failed: {alt['failures']}")
                    self.assertTrue(alt["verdict_ok"])
                    self.assertEqual(alt["failures"], [])
                    self.assertIsNone(alt["runtime_error"])
                    self.assertFalse(alt["timed_out"])
                    self.assertFalse(alt["budget_exceeded"])
                    self.assertEqual(
                        set(alt["clauses_checked"]),
                        set(task_report["declared_clauses"]),
                    )

    def test_every_mutant_killed_with_clause_diagnostics(self) -> None:
        manifest_tasks = {t["id"]: t for t in self.manifest["tasks"]}
        for tid, task_report in self.receipt["tasks"].items():
            mutants = task_report["mutants"]
            self.assertEqual(len(mutants), 5, f"{tid} must have 5 mutants")
            seen_categories = {m["mutant_category"] for m in mutants}
            self.assertEqual(seen_categories, set(MUTANT_KINDS))
            declared_clauses = set(manifest_tasks[tid]["intent"].keys())
            for mut in mutants:
                with self.subTest(task=tid, mutant=mut["candidate_id"], category=mut["mutant_category"]):
                    self.assertEqual(
                        mut["description"],
                        manifest_tasks[tid]["bad_variant_outlines"][mut["mutant_category"]],
                    )
                    self.assertFalse(mut["passed"], f"mutant survived: {mut['candidate_id']}")
                    self.assertTrue(mut["killed"])
                    self.assertTrue(mut["verdict_ok"])
                    self.assertIsNone(mut["runtime_error"])
                    self.assertTrue(mut["failing_clauses"], "mutant must report specific failing clauses")
                    self.assertTrue(
                        set(mut["failing_clauses"]) <= declared_clauses,
                        f"unknown clause reported: {mut['failing_clauses']}",
                    )
                    self.assertTrue(
                        mut["expected_clauses_hit"],
                        f"expected {mut['expected_clauses']} in {mut['failing_clauses']}",
                    )

    def test_receipt_sha256_integrity_and_deterministic_verdict_reproducibility(self) -> None:
        self.assertTrue(runner.verify_receipt_digest(self.receipt))
        second_run = runner.run_calibration(manifest_path=self.manifest_path)
        self.assertTrue(runner.verify_receipt_digest(second_run))
        self.assertEqual(
            self.receipt["deterministic_verdict_sha256"],
            second_run["deterministic_verdict_sha256"],
        )
        # Tampering with a verdict invalidates receipt_sha256
        tampered = json.loads(json.dumps(self.receipt))
        tampered["confirmatory_eligible"] = True
        self.assertFalse(runner.verify_receipt_digest(tampered))

    def test_cli_require_protected_run_always_refuses_with_exit_2(self) -> None:
        with contextlib.redirect_stdout(io.StringIO()) as out:
            rc = runner.main(["--require-protected-run"])
        payload = json.loads(out.getvalue())
        self.assertEqual(rc, 2)
        self.assertEqual(payload["scope"], "public_calibration_only")
        self.assertIs(payload["confirmatory_eligible"], False)
        self.assertIs(payload["protected_run_accepted"], False)
        self.assertIn("protected_run_refusal", payload)
        self.assertTrue(runner.verify_receipt_digest(payload))

    def test_cli_writes_verified_receipt_to_out_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            out_path = Path(tmpdir) / "receipt.json"
            with contextlib.redirect_stdout(io.StringIO()):
                rc = runner.main(["--out", str(out_path)])
            self.assertEqual(rc, 0)
            written = json.loads(out_path.read_text(encoding="utf-8"))
            self.assertTrue(runner.verify_receipt_digest(written))
            self.assertEqual(written["summary"]["mutants_killed"], 20)
            self.assertEqual(written["summary"]["alternatives_passed"], 8)

    def test_frozen_step_budget_enforcement(self) -> None:
        suite = CALIBRATION_SUITES["P05"]
        alt = suite.alternatives[0]
        # Force a tiny step budget below what the P05 oracle requires
        res = evaluate_candidate(suite, alt, max_steps=5, timeout_seconds=2.0)
        self.assertFalse(res["passed"])
        self.assertTrue(res["budget_exceeded"])
        self.assertFalse(res["timed_out"])
        self.assertIn("step budget", res["runtime_error"])

    def test_frozen_timeout_enforcement(self) -> None:
        suite = CALIBRATION_SUITES["P20"]

        class _SlowSubmission:
            def create_wallet(self, initial_balance: int):
                time.sleep(0.25)
                raise AssertionError("should have timed out")

            def submission_artifact(self):
                return {}

        slow_candidate = CandidateSpec(
            candidate_id="P20_slow_timeout_canary",
            kind="alternative",
            description="Intentional slow candidate to verify timeout guard",
            factory=_SlowSubmission,
        )
        res = evaluate_candidate(suite, slow_candidate, max_steps=5000, timeout_seconds=0.05)
        self.assertFalse(res["passed"])
        self.assertTrue(res["timed_out"])
        self.assertFalse(res["budget_exceeded"])
        self.assertIn("timeout", res["runtime_error"])


if __name__ == "__main__":
    unittest.main()
