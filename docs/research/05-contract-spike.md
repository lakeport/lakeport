# Contract spike: recovered and checked

Date: 2026-11-10 UTC. Status: completed bounded experiment. This recovery resumed
persisted artifacts after a provider stream failure; that terminal failure was
not a compiler result. No production framework, host access, commits or PRs were
part of this work.

## Scope and result

Five Lean modules compile on Linux using Lean 4.35.0, commit
eb6cafb7290e8bd5f2937522d8d804f58f02bafc, and Lake 5.0.0-src+eb6cafb.
Only Std is imported externally; the Lake manifest has no packages.
The local toolchain was found at
/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin.
Recovery reused it without installation or global configuration changes.

| Artifact | Checked claim | Boundary |
|---|---|---|
| State.lean | Wallet available + reserved = 10; reserve moves exactly n into reserved, preserves total, and keeps reserved ≤ 6 | Caller supplies availability and cap proofs; fixed natural-number budget |
| Effects.lean | Stale request IDs and already-settled replies leave state unchanged; current pending reply settles with its typed result | Pure command/reply model; no I/O interpreter, cancellation, timeout or liveness proof |
| Signals.lean | Every modeled before/after read is coherent when the old snapshot is coherent | Fixed diamond, atomic publication assumed; no general graph engine or concurrent scheduler |
| View.lean | One Panel syntax macro expands to a typed View tree with Props | TSX-like Lean syntax demonstration, no TSX parser or renderer |
| Audit.lean | Ten axiom dependency outputs plus executable/proof examples | Lean checking, not independent compiler or kernel verification |

The signal statement is about observations, not merely graph acyclicity:
observe old x before returns old; after returns transaction old x. Coherent means
left = source + 1, right = 2 * source, and sink = left + right.
observations_coherent quantifies over both read phases. A read cannot see
intermediate recomputation because the observation function excludes it. This
assumption must eventually be justified by a real runtime. A deliberately staged
badPublish at source 1 from commit 0 is proved incoherent.

Non-vacuity examples show sink changing from 1 to 16 for source 0 to 5 and
distinct before/after snapshots; a reservation reaches the cap 6, another leaves
available 5; start emits fetch 1; a fresh success is stored, an offline error
settles, and a stale success is ignored. These witnesses challenge selected
degenerate implementations; they do not establish specification completeness.

## Contract-change evidence

The persisted baseline State had only conservation. baseline/State.lean,
View.lean and Audit.lean and baseline-checks.json retain that interface and its
passing checks (four negative fixtures). Effects and Signals were not baseline
snapshotted; recovery strengthened Signals, so this is not a complete immutable
baseline checkout.

Adding reserved ≤ 6 produced meaningful propagation:
contract-change-failed.log rejects the old three-field Wallet constructor in
State; cap-proof-failed.log shows conservation and availability alone cannot
prove the cap; consumer-breakage.log shows View's old constructor breaking after
State was repaired. contract-change-timing.json records one failed lake build
at 0.772015 seconds. These are historical failed drafts, not current failures.

At recovery, State already accepted the explicit cap proof. Repair supplied the
new Wallet field in View/Audit and negative fixtures, and the reserve cap
argument in Audit; reserve_capped now exposes the new guarantee. A new OverCap
fixture reserves 4 from reserved 3 despite sufficient available funds and is
rejected. No contract was weakened to close the proof. The preserved logs
demonstrate dependency breakage and repair, not a measured end-to-end agent
repair cost: original edit time, tokens and failed-attempt durations are
incomplete.

## Reproduction and measurements

From the repository root:

```sh
PATH=/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin:$PATH \
  python3 experiments/contracts/check.py
```

Use the same pinned version on PATH elsewhere; /dev/shm is ephemeral. See the
experiment README. The script executes lean --version, lake --version,
lake build, lake env lean Audit.lean, and lake env lean negative/<fixture>.lean.
Python uses subprocess capture and time.monotonic; logs are inspectable under
experiments/contracts/evidence/. No benchmark dependencies are installed.

| Run | Build seconds | Audit seconds | Interpretation |
|---|---:|---:|---|
| Persisted baseline | 0.675521 | 0.619177 | Prior passing run; cache state not recorded |
| First recovery | 1.660003 | 0.650822 | Changed modules rebuilt with existing cache |
| Final checks | 0.166960 | 0.669896 | Warm incremental build; standalone audit rerun |

Final negative compile times: InvalidWallet 0.551326 s, OverCap 0.604563 s,
Overdraw 0.631305 s, WrongProps 0.612565 s, WrongReply 0.508720 s.
These are single wall-time observations on the shared machine, not clean-build,
proof-only, runtime latency or statistical performance estimates. No toolchain
download/setup cost or full recovery elapsed time is claimed.

| Invalid fixture | Intended rejection verified in final log |
|---|---|
| InvalidWallet | decide rejects 9 + 0 = 10; cap proof itself is valid |
| Overdraw | decide rejects 8 ≤ available 7 |
| OverCap | decide rejects reserved 3 + 4 ≤ 6; availability proof is valid |
| WrongProps | OfNat Props 42 cannot be synthesized through Panel macro |
| WrongReply | Nat 42 supplied where Failure is required |

Overdraw takes an assumed cap argument to isolate the impossible availability
proof; it does not demonstrate a reachable cap premise. OverCap independently
tests that new premise. All five compile commands exit 1. The runner also
requires fixture-specific diagnostic markers and rejects missing imports,
unknown names, missing object files and incomplete constructor fields. Thus
nonzero exit alone is not counted as a successful negative check.

## Proof trust and retained failures

The ten audited declarations report only the standard foundational dependencies:
reserve, reserve_total, reserve_movement and reserve_capped use propext and
Quot.sound; stale_ignored, settled_ignored, current_settles, commit_coherent,
observed_after_transaction and observations_coherent use propext.
No sorry, custom axioms or unsafe declarations occur in the experiment sources.
The runner requires ten parsed outputs and rejects dependencies outside that
allowlist. This is a narrow audit of named declarations, not a hardened
adversarial-source policy or independent checker run.

first-failed-build.log and second-failed-build.log retain early syntax,
Repr and decidability mistakes. initial-build.log records missing /usr/bin/time.
The three cap-refactor failure logs above are also historical.
Current build.log, audit.log, fixture logs and checks.json supersede them.
baseline-checks.json and recovery-first-checks.json preserve prior measurements.
Build products and Python caches are scoped out by experiments/contracts/.gitignore;
the downloaded toolchain remains outside the repository.

## Lakeport implications and remaining limits

This supports the narrow feasibility of Lean-authored typed contracts, a small
syntax extension, pure effect descriptions and local proof propagation after a
contract change. It does not establish an AI-first authoring advantage or
production readiness. The toy wallet, typed command/reply/stale async model and
fixed diamond atomic-publish model are not a full signal runtime.

Lakeport's Lean-only all-platform goal, signals, HMR and explicit effects remain
the target. Compiled Lean Wasm is the preferred web route; this spike neither
builds it nor establishes that generated JS is necessary or viable. There is no
browser/native rendering, platform adapter, HMR behavior, persistence boundary,
real async transport or scheduling evidence here. Those are concrete untested
areas, not blockers to reproducing this completed contract experiment.
