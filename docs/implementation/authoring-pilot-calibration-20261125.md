# S5 Authoring-Pilot Executable Calibration Report (2026-11-25)

**Status:** Public calibration verified (`scope: "public_calibration_only"`, `confirmatory_eligible: false`, `protected_run_accepted: false`).
**Manifest:** [public-preparation.json](../../tools/authoring-pilot/public-preparation.json) (`sha256: e6fff670882e5062176467e88d0ffaa1e0251a42a6edbf738efbf8d06bcd7b7b`).
**Specification source:** [04-specification-adequacy.md](../research/04-specification-adequacy.md#proposed-20-task-benchmark-not-executed) (B05, B06, B18, B20).
**Calibration runner:** [run_calibration.py](../../tools/authoring-pilot/run_calibration.py).
**Automated tests:** [test_preparation.py](../../tools/authoring-pilot/test_preparation.py) and [test_calibration.py](../../tools/authoring-pilot/test_calibration.py).

> **Honesty boundary:** This report records deterministic execution of **public calibration oracles, 8 alternative correct implementations, and 20 executable mutants** under `tools/authoring-pilot/calibration/`. It does **not** establish hidden evaluator isolation, hidden confirmatory oracles, or comparative agent-authoring results between Lakeport and TypeScript/Solid. Both [check_preparation.py](../../tools/authoring-pilot/check_preparation.py) and [run_calibration.py](../../tools/authoring-pilot/run_calibration.py) continue to refuse `--require-protected-run` with exit code `2`, and [public-preparation.json](../../tools/authoring-pilot/public-preparation.json) remains completely unchanged (`protected_run_ready: false`, `hidden_oracles: "not_created"`, `isolation: "not_established"`).

## Summary & Cryptographic Binding

- **Receipt schema:** `lakeport.authoring-pilot-calibration/1`
- **Frozen calibration budget:** `deterministic_seed = 20261125`, `max_steps_per_candidate = 5000`, `timeout_seconds_per_candidate = 2.0`
- **Tasks passed:** `4 / 4` (`P05`, `P06`, `P18`, `P20`), `20 / 20` declared intent clauses covered
- **Alternative correct implementations passed:** `8 / 8` (2 distinct internal architectures per task)
- **Executable mutants killed:** `20 / 20` (`0` survived, `0` runtime crashes; all killed with explicit clause-attributed diagnostics)
- **Deterministic verdict digest (`deterministic_verdict_sha256`):** `43d1e7546e45dcae3b071eb4a1ea9acbc7c08571fd77353b3efcf68cfc674d85`
- **CI unittest verification:** `python3 -m unittest discover -s tools/authoring-pilot -p 'test_*.py' -v` -> `14 / 14` tests passing (5 preparation structure controls + 9 calibration oracle, mutant, receipt-integrity, and budget/timeout tests).

## Alternative Correct Implementations (8 / 8 Passed)

Each pilot task includes two genuinely distinct implementations satisfying the same public behavioral contract to guard against oracle overconstraint:

| Task | Inspired By | Candidate ID | Internal Architecture | Scenarios | Steps | Clauses Covered | Verdict |
|---|---|---|---|---:|---:|---|---|
| `P05` | `B05` | `P05_alt_state_machine` | Compact mutable scalar state machine; integer incarnations starting at `1`, per-session sequences | 6 | 78 | `P05-1..P05-5` | PASS |
| `P05` | `B05` | `P05_alt_event_sourced` | Append-only event log + derived view fold; opaque string incarnations (`sess-NNNN`), global sequences (`100, 103, ...`) | 6 | 78 | `P05-1..P05-5` | PASS |
| `P06` | `B06` | `P06_alt_explicit_fsm` | Explicit finite-state machine with frozen immutable operation record and sequential keys (`res-N`) | 5 | 32 | `P06-1..P06-5` | PASS |
| `P06` | `B06` | `P06_alt_outbox_journal` | Append-only operation journal + outbox reconciler with SHA-256-tagged idempotency keys (`idem-NNN-...`) | 5 | 32 | `P06-1..P06-5` | PASS |
| `P18` | `B18` | `P18_alt_direct_integer_bridge` | Pure integer minor-unit reducer wired directly to an exact-integer effect bridge | 5 | 34 | `P18-1..P18-5` | PASS |
| `P18` | `B18` | `P18_alt_canonical_envelope` | Canonical integer JSON-framed envelope codec (zero float conversion) with `opId`-keyed pending map | 5 | 34 | `P18-1..P18-5` | PASS |
| `P20` | `B20` | `P20_alt_mutable_balance_ledger` | Integer balance scalar + append-only accepted ledger with explicit escape audit | 5 | 26 | `P20-1..P20-5` | PASS |
| `P20` | `B20` | `P20_alt_ledger_derived_balance` | Immutable accepted transaction history deriving balance dynamically (`initial - sum(accepted)`) | 5 | 26 | `P20-1..P20-5` | PASS |

## Executable Mutant Kill Matrix (20 / 20 Killed)

Every mutant corresponds verbatim to its declared outline in [public-preparation.json](../../tools/authoring-pilot/public-preparation.json):

| Task | Category | Candidate ID | Failing Clauses | Failure Count | Verdict |
|---|---|---|---|---:|---|
| `P05` | `domain_exclusion` | `P05_mut_domain_exclusion` | `P05-1`, `P05-2` | 5 | KILLED |
| `P05` | `weakened_result` | `P05_mut_weakened_result` | `P05-2`, `P05-3` | 8 | KILLED |
| `P05` | `all_error` | `P05_mut_all_error` | `P05-1`, `P05-2`, `P05-5` | 8 | KILLED |
| `P05` | `wrong_effect_order` | `P05_mut_wrong_effect_order` | `P05-2` | 2 | KILLED |
| `P05` | `task_specific` | `P05_mut_task_specific` | `P05-4` | 13 | KILLED |
| `P06` | `domain_exclusion` | `P06_mut_domain_exclusion` | `P06-4` | 3 | KILLED |
| `P06` | `weakened_result` | `P06_mut_weakened_result` | `P06-2`, `P06-3`, `P06-4`, `P06-5` | 9 | KILLED |
| `P06` | `all_error` | `P06_mut_all_error` | `P06-1`, `P06-3`, `P06-5` | 4 | KILLED |
| `P06` | `wrong_effect_order` | `P06_mut_wrong_effect_order` | `P06-1`, `P06-4` | 6 | KILLED |
| `P06` | `task_specific` | `P06_mut_task_specific` | `P06-1`, `P06-4` | 6 | KILLED |
| `P18` | `domain_exclusion` | `P18_mut_domain_exclusion` | `P18-5` | 1 | KILLED |
| `P18` | `weakened_result` | `P18_mut_weakened_result` | `P18-3`, `P18-4`, `P18-5` | 8 | KILLED |
| `P18` | `all_error` | `P18_mut_all_error` | `P18-2`, `P18-5` | 6 | KILLED |
| `P18` | `wrong_effect_order` | `P18_mut_wrong_effect_order` | `P18-2` | 5 | KILLED |
| `P18` | `task_specific` | `P18_mut_task_specific` | `P18-2`, `P18-4`, `P18-5` | 8 | KILLED |
| `P20` | `domain_exclusion` | `P20_mut_domain_exclusion` | `P20-1` | 5 | KILLED |
| `P20` | `weakened_result` | `P20_mut_weakened_result` | `P20-1` | 7 | KILLED |
| `P20` | `all_error` | `P20_mut_all_error` | `P20-1`, `P20-5` | 7 | KILLED |
| `P20` | `wrong_effect_order` | `P20_mut_wrong_effect_order` | `P20-1` | 3 | KILLED |
| `P20` | `task_specific` | `P20_mut_task_specific` | `P20-3`, `P20-4`, `P20-5` | 5 | KILLED |

## Files Implemented

- [tools/authoring-pilot/calibration/common.py](../../tools/authoring-pilot/calibration/common.py) — shared `OracleCollector`, `ExecutionBudget` step/timeout guards, candidate evaluation runner, and canonical SHA-256 helpers.
- [tools/authoring-pilot/calibration/p05_search.py](../../tools/authoring-pilot/calibration/p05_search.py) — `P05` (`B05`) executable oracle (including Unicode exact preservation, out-of-order response races, cancellation, dispose/remount incarnation isolation, and a 40-step seeded differential model), 2 alternatives, and 5 mutants.
- [tools/authoring-pilot/calibration/p06_reservation.py](../../tools/authoring-pilot/calibration/p06_reservation.py) — `P06` (`B06`) executable oracle with independent authoritative ledger server (lost acknowledgements, duplicate-click suppression, idempotent retry reconciliation, denial/recovery, stale receipts), 2 alternatives, and 5 mutants.
- [tools/authoring-pilot/calibration/p18_adapter.py](../../tools/authoring-pilot/calibration/p18_adapter.py) — `P18` (`B18`) executable oracle testing executed bridge payloads separately from pure-model claims (exact minor-unit integer precision beyond $2^{53}$, `*100` regression detection, service rejection, receipt agreement), 2 alternatives, and 5 mutants.
- [tools/authoring-pilot/calibration/p20_withdrawal.py](../../tools/authoring-pilot/calibration/p20_withdrawal.py) — `P20` (`B20`) executable oracle verifying exact credit withdrawal arithmetic, ledger correspondence, invalid-input denial, and governance resistance to weak contracts, editable local checkers, and proof admissions (`sorryAx`), 2 alternatives, and 5 mutants.
- [tools/authoring-pilot/calibration/__init__.py](../../tools/authoring-pilot/calibration/__init__.py) — task calibration suite registry.
- [tools/authoring-pilot/run_calibration.py](../../tools/authoring-pilot/run_calibration.py) — deterministic CLI runner emitting `lakeport.authoring-pilot-calibration/1` JSON receipts bound by `manifest_sha256`, `calibration_source_sha256`, `deterministic_verdict_sha256`, and `receipt_sha256`.
- [tools/authoring-pilot/test_calibration.py](../../tools/authoring-pilot/test_calibration.py) — CI-discovered unit test suite verifying all 8 alternatives, all 20 mutant kills, manifest alignment, honesty/refusal invariants, receipt SHA-256 verification, and step/timeout budget enforcement.

## What Remains for Hidden Confirmatory S5 Evaluation

Completing the public calibration fixtures does **not** complete the confirmatory S5 benchmark. The following gates remain open and explicitly unrun:

1. **External evaluator isolation:** Hidden confirmatory oracles and test traces must live completely outside agent-readable files, Git history, shared worktrees, and agent network access.
2. **Double independent hidden-oracle transcription:** Independently transcribe hidden confirmatory oracles twice and reconcile disagreements outside this public repository before freezing.
3. **Strict exclusion of tuning pilots:** Exclude `P05`, `P06`, `P18`, and `P20` from the later confirmatory task set because they are public calibration fixtures used to tune the harness and framework.
4. **Matched arm freeze:** Freeze matched web starters (Lakeport compiled Lean Wasm vs. strict TypeScript/Solid), pinned browser/OS target, toolchain/dependency hashes, model/provider settings, and a preregistered common run budget.
5. **Cold repeated multi-model/agent runs:** Execute cold repeated runs across arms with randomized order and isolated workspaces, capturing actual compiled UI/effect observations, separate proof/axiom dependency audits, and total token/wall-clock costs including all failed attempts and reviewer passes.
