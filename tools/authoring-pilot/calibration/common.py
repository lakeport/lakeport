"""Shared types, budget/timeout enforcement, and hashing helpers for S5 calibration."""
from __future__ import annotations

from dataclasses import dataclass, field
import hashlib
import json
import signal
import time
from typing import Any, Callable

MUTANT_KINDS: tuple[str, ...] = (
    "domain_exclusion",
    "weakened_result",
    "all_error",
    "wrong_effect_order",
    "task_specific",
)

DETERMINISTIC_SEED = 20261125
DEFAULT_MAX_STEPS_PER_CANDIDATE = 5000
DEFAULT_TIMEOUT_SECONDS_PER_CANDIDATE = 2.0


class BudgetExceededError(RuntimeError):
    """Raised when an evaluated candidate exceeds the frozen step budget."""


class CandidateTimeoutError(TimeoutError):
    """Raised when an evaluated candidate exceeds the frozen wall-clock timeout."""


class ExecutionBudget:
    """Deterministic step-count and wall-clock budget tracker for one oracle run."""

    def __init__(
        self,
        max_steps: int = DEFAULT_MAX_STEPS_PER_CANDIDATE,
        timeout_seconds: float = DEFAULT_TIMEOUT_SECONDS_PER_CANDIDATE,
    ) -> None:
        if max_steps <= 0:
            raise ValueError("max_steps must be positive")
        if timeout_seconds <= 0:
            raise ValueError("timeout_seconds must be positive")
        self.max_steps = max_steps
        self.timeout_seconds = timeout_seconds
        self.steps_used = 0
        self._start = time.monotonic()

    @property
    def elapsed_ms(self) -> float:
        return round((time.monotonic() - self._start) * 1000.0, 3)

    def tick(self, count: int = 1) -> None:
        self.steps_used += count
        if self.steps_used > self.max_steps:
            raise BudgetExceededError(
                f"candidate exceeded frozen step budget ({self.steps_used} > {self.max_steps})"
            )
        elapsed = time.monotonic() - self._start
        if elapsed > self.timeout_seconds:
            raise CandidateTimeoutError(
                f"candidate exceeded frozen timeout ({elapsed:.3f}s > {self.timeout_seconds:.3f}s)"
            )


@dataclass(frozen=True)
class ClauseFailure:
    clause: str
    scenario: str
    message: str

    def to_dict(self) -> dict[str, str]:
        return {
            "clause": self.clause,
            "scenario": self.scenario,
            "message": self.message,
        }


@dataclass
class OracleCollector:
    """Collects clause-attributed pass/fail checks across oracle scenarios."""

    task_id: str
    valid_clauses: frozenset[str]
    budget: ExecutionBudget
    scenarios_run: int = 0
    clauses_checked: set[str] = field(default_factory=set)
    failures: list[ClauseFailure] = field(default_factory=list)
    observations: dict[str, Any] = field(default_factory=dict)

    def start_scenario(self, name: str, clauses: tuple[str, ...]) -> None:
        self.budget.tick()
        for clause in clauses:
            if clause not in self.valid_clauses:
                raise ValueError(f"{self.task_id}: unknown clause {clause!r} in scenario {name!r}")
            self.clauses_checked.add(clause)
        self.scenarios_run += 1

    def check(self, condition: bool, clause: str, scenario: str, message: str) -> bool:
        self.budget.tick()
        if clause not in self.valid_clauses:
            raise ValueError(f"{self.task_id}: unknown clause {clause!r}")
        self.clauses_checked.add(clause)
        if not condition:
            self.failures.append(ClauseFailure(clause=clause, scenario=scenario, message=message))
            return False
        return True

    def record_failure(self, clause: str, scenario: str, message: str) -> None:
        self.check(False, clause, scenario, message)


@dataclass(frozen=True)
class CandidateSpec:
    candidate_id: str
    kind: str  # "alternative" or "mutant"
    description: str
    factory: Callable[[], Any]
    mutant_category: str | None = None
    expected_clauses: tuple[str, ...] = ()


@dataclass(frozen=True)
class TaskCalibrationSuite:
    task_id: str
    inspired_by: str
    title: str
    valid_clauses: frozenset[str]
    oracle_fn: Callable[[Callable[[], Any], OracleCollector], None]
    alternatives: tuple[CandidateSpec, ...]
    mutants: tuple[CandidateSpec, ...]


def evaluate_candidate(
    suite: TaskCalibrationSuite,
    candidate: CandidateSpec,
    max_steps: int = DEFAULT_MAX_STEPS_PER_CANDIDATE,
    timeout_seconds: float = DEFAULT_TIMEOUT_SECONDS_PER_CANDIDATE,
) -> dict[str, Any]:
    """Run the task oracle against a single candidate with frozen budget/timeout enforcement."""
    budget = ExecutionBudget(max_steps=max_steps, timeout_seconds=timeout_seconds)
    collector = OracleCollector(
        task_id=suite.task_id,
        valid_clauses=suite.valid_clauses,
        budget=budget,
    )
    timed_out = False
    budget_exceeded = False
    runtime_error: str | None = None

    use_sigalrm = hasattr(signal, "SIGALRM") and hasattr(signal, "setitimer")
    prev_handler = None

    def _handle_timeout(_signum: int, _frame: Any) -> None:
        raise CandidateTimeoutError(
            f"candidate exceeded frozen wall-clock timeout ({timeout_seconds:.3f}s)"
        )

    try:
        if use_sigalrm:
            prev_handler = signal.signal(signal.SIGALRM, _handle_timeout)
            signal.setitimer(signal.ITIMER_REAL, timeout_seconds)
        suite.oracle_fn(candidate.factory, collector)
    except CandidateTimeoutError as exc:
        timed_out = True
        runtime_error = str(exc)
    except BudgetExceededError as exc:
        budget_exceeded = True
        runtime_error = str(exc)
    except Exception as exc:  # pragma: no cover - defensive guard for broken candidates
        runtime_error = f"{type(exc).__name__}: {exc}"
    finally:
        if use_sigalrm:
            signal.setitimer(signal.ITIMER_REAL, 0.0)
            if prev_handler is not None:
                signal.signal(signal.SIGALRM, prev_handler)

    passed = (
        not collector.failures
        and not timed_out
        and not budget_exceeded
        and runtime_error is None
    )
    expected_pass = candidate.kind == "alternative"
    failing_clauses = sorted({f.clause for f in collector.failures})

    verdict_ok = (passed is True) if expected_pass else (passed is False)
    if candidate.kind == "mutant" and not timed_out and not budget_exceeded:
        # Mutants must fail via explicit oracle clause violations, not accidental crashes
        verdict_ok = (not passed) and bool(failing_clauses) and (runtime_error is None)

    result: dict[str, Any] = {
        "task_id": suite.task_id,
        "candidate_id": candidate.candidate_id,
        "kind": candidate.kind,
        "mutant_category": candidate.mutant_category,
        "description": candidate.description,
        "expected_pass": expected_pass,
        "passed": passed,
        "verdict_ok": verdict_ok,
        "killed": (not passed) if candidate.kind == "mutant" else None,
        "timed_out": timed_out,
        "budget_exceeded": budget_exceeded,
        "runtime_error": runtime_error,
        "steps_used": budget.steps_used,
        "elapsed_ms": budget.elapsed_ms,
        "scenarios_run": collector.scenarios_run,
        "clauses_checked": sorted(collector.clauses_checked),
        "failing_clauses": failing_clauses,
        "failures": [f.to_dict() for f in collector.failures],
    }
    return result


def canonical_json_bytes(payload: Any) -> bytes:
    return json.dumps(payload, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def sha256_canonical(payload: Any) -> str:
    return hashlib.sha256(canonical_json_bytes(payload)).hexdigest()
