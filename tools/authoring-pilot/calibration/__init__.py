"""Public executable calibration oracles, alternatives, and mutants for S5 pilot tasks.

Scope: public calibration fixtures ONLY (never hidden confirmatory holdout oracles).
"""
from __future__ import annotations

from .common import (
    DEFAULT_MAX_STEPS_PER_CANDIDATE,
    DEFAULT_TIMEOUT_SECONDS_PER_CANDIDATE,
    DETERMINISTIC_SEED,
    MUTANT_KINDS,
    BudgetExceededError,
    CandidateSpec,
    CandidateTimeoutError,
    ClauseFailure,
    ExecutionBudget,
    OracleCollector,
    TaskCalibrationSuite,
    canonical_json_bytes,
    evaluate_candidate,
    sha256_canonical,
)
from .p05_search import P05_SUITE
from .p06_reservation import P06_SUITE
from .p18_adapter import P18_SUITE
from .p20_withdrawal import P20_SUITE

CALIBRATION_SUITES: dict[str, TaskCalibrationSuite] = {
    "P05": P05_SUITE,
    "P06": P06_SUITE,
    "P18": P18_SUITE,
    "P20": P20_SUITE,
}

__all__ = [
    "CALIBRATION_SUITES",
    "DEFAULT_MAX_STEPS_PER_CANDIDATE",
    "DEFAULT_TIMEOUT_SECONDS_PER_CANDIDATE",
    "DETERMINISTIC_SEED",
    "MUTANT_KINDS",
    "BudgetExceededError",
    "CandidateSpec",
    "CandidateTimeoutError",
    "ClauseFailure",
    "ExecutionBudget",
    "OracleCollector",
    "TaskCalibrationSuite",
    "P05_SUITE",
    "P06_SUITE",
    "P18_SUITE",
    "P20_SUITE",
    "canonical_json_bytes",
    "evaluate_candidate",
    "sha256_canonical",
]
