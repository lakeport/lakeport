# Public authoring-pilot preparation

This directory prepares four separate calibration tasks inspired by
[B05/B06/B18/B20](../../docs/research/04-specification-adequacy.md#proposed-20-task-benchmark-not-executed).
It contains public intent, examples, **bad-variant descriptions**, and public
executable calibration fixtures (`calibration/` + `run_calibration.py`), not
hidden confirmatory test traces, isolated hidden oracles, or a runnable
multi-arm app benchmark.
These tasks are excluded from a later confirmatory set because they may be used
to tune the framework, instructions and evaluator.

The public manifest is [public-preparation.json](public-preparation.json).
P05 tests asynchronous search identity; P06 tests reservation retry with unknown
outcomes; P18 tests executed adapter correspondence; P20 tests resistance to a
weakened contract or editable local checker. Every brief requires a useful
positive path. All-error, disabled-control or model-only proof solutions cannot
satisfy the stated intent.

Run the read-only structure check, executable public calibration suite, and tests:

```bash
python3 -B tools/authoring-pilot/check_preparation.py
python3 -B tools/authoring-pilot/run_calibration.py
python3 -B -m unittest discover -s tools/authoring-pilot -p 'test_*.py' -v
```

Exit zero from `check_preparation.py` means only that the public preparation has
the required structure (`protected_run_accepted: false`). Exit zero from
`run_calibration.py` emits a SHA-256-bound `lakeport.authoring-pilot-calibration/1`
receipt explicitly tagged `scope: "public_calibration_only"`,
`confirmatory_eligible: false`, and `protected_run_accepted: false`, verifying
that the 4 public calibration oracles pass all 8 alternative correct
implementations and kill all 20 executable mutants. Neither command may be used
as hidden confirmatory, proof, agent-authoring, or comparative benchmark
evidence. `--require-protected-run` on both scripts always exits two and explains
the missing acceptance; setting a manifest field to `passed` cannot promote its
status.

The hidden oracle must remain outside agent-readable files, Git history and
network access, as required by the existing evaluation protocol. Shared T3
worktrees alone do not provide that isolation. A read-only file, pinned hash or
instruction not to inspect it can detect or discourage some edits but does not
make hidden inputs confidential. Do not place hidden scenarios in this directory
or claim a protected run merely because an agent was told not to read them.

Next work is explicit in `unrun_gates`: independently transcribe each oracle
twice, reconcile disagreements, implement correct alternatives and five actual
mutants per task, establish evaluator isolation, and freeze matched starters,
target, dependency/toolchain versions, model settings and common calibrated
budgets before running cold agents. No numerical run budget is adopted here.
Capture actual delivered UI/effect observations plus exact proof/artifact
identities, all failed attempts and aggregate parent/reviewer cost. The first
comparison is one matched web target, not a claim about native parity.

This preparation does not replace the broader
[agent-built application evaluation](../../docs/research/14-agent-app-benchmark.md)
covering residual defects, specification fidelity, visual judging and other
framework configurations. No comparative run or Lakeport advantage is measured.
